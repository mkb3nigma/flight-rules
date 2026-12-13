# flight-rules-chain.sh — sourced, never run. It runs the project's own git hook of the
# same name after flight-rules' own check: install adds, never displaces (#111).
#
# git reads hooks from one folder, core.hooksPath, and installing flight-rules points it
# at flight-rules' folder. A project's own hooks — in .git/hooks, in a global or system
# core.hooksPath, or in a local one flight-rules took the place of (.githooks, husky's
# .husky/_) — then stopped running, with exit 0 and nothing said (probe 2026-10-24,
# repeated 2026-11-25). So each hook that sources this, after its own check passes, runs
# the hook git would have run had flight-rules not been installed: same name, same
# arguments, same input, same working directory, the environment git gave. Its exit
# status is the command's.
#
# Where that hook lives is worked out each time a hook runs, never at install, from one
# per-clone setting, `git config flight-rules.projectHooks`:
#   unset, or off   nothing is chained. Unset is a clone installed before 0.30.0: a hook
#                   dead since the install is not revived unasked (owner, 2026-11-25, D1).
#   default         where git looks with no local core.hooksPath: a global or system
#                   core.hooksPath, as set when the hook runs, else <git common dir>/hooks.
#   anything else   a folder, read as core.hooksPath is: absolute, ~, or relative to the
#                   checkout's top — the local core.hooksPath install.sh took over.
# A folder or hook that is not there, or not executable, chains nothing and says nothing,
# as git runs nothing from a core.hooksPath that names nothing; flight-rules-doctor.sh
# names it. Nothing per machine goes into a committed file.
#
# Six of flight-rules' hooks source this on their second line, after the shebang:
#   [ "${FLIGHT_RULES_OWN_CHECK:-}" = <name> ] || { [ -r <this file> ] && . <this file>; } || echo "flight-rules: … is missing or unreadable, …" >&2; unset FLIGHT_RULES_OWN_CHECK
# and the pass-throughs (post-checkout, prepare-commit-msg, …: names git runs that
# flight-rules has no check for) are nothing else. Without the chain file a hook says so
# in one line and goes on with its own check, the project's hook not run. It once failed
# instead: the file left uncommitted, every other clone's commits and pull-merges failed
# on a raw bash error with no way through, and prepare-commit-msg has no --no-verify
# (#111 review, V1). Read only once it is readable: sourced bare, bash printed its own
# error beside the line, and in POSIX mode exited (fix review run 2, W9). Doctor names
# the missing file with the cp that restores it.
# reference-transaction does not source it: it fires 7 times a commit and 22 times a
# rebase pick, and chained it took a 30-commit rebase from 3.4 s to 10.5 s, for a hook no
# known project has (owner, 2026-11-25, D2).
#
# With nothing to chain it returns, having set nothing, and the hook goes on as its own
# check in the same process: one `git config` call. With a hook to chain it runs the own
# check as a child (FLIGHT_RULES_OWN_CHECK=<name>, so the child skips this), and the
# project's hook only if that passed — except after post-merge, whose status git
# ignores: both run, and the first failure is the status. Run as a child, the own
# check's own settings (pre-commit's LC_ALL=C, set -e) never reach the project's hook.
# pre-push is the one chained hook git feeds lines to: they are read once and given to
# both. A pass-through execs the project's hook, so its input is git's, untouched.
#
# No loops: nothing is chained when the folder is flight-rules' own, when the project's
# hook is flight-rules' (a link), or when this hook is not the one git ran (a hook
# manager in front, calling flight-rules' by path). A project hook that calls back into
# flight-rules' is stopped with one line on stderr: the first time where the process
# check below finds it, else at depth 5. Stopped at depth 5 alone, a global hook that
# runs the repository's hooks by `git rev-parse --git-path hooks` ran 5 times a commit
# and flight-rules' check 6 (0.30.0 release review, A3). Each hop adds this hook's path and its process id to
# FLIGHT_RULES_CHAIN_SEEN. A hook that finds its own path there is a loop only when that
# process is its own or an ancestor with no git process between: called back by path,
# the project's hook is all that stands between them. A nested git command (a pre-push
# that pushes to a mirror, a post-checkout that runs `git checkout -- f` or `git worktree
# add`) has git between, and chains as it did before; keyed on the path alone, each of
# those was taken for a loop and its project hook skipped (review of A3, F1). Where ps
# gives no parent (no ps, or one that refuses these options or cannot run), only this
# process is checked: a pass-through's project hook, exec'd, that execs flight-rules'
# back keeps the recorded process and is still caught; any other call back (an
# own-check hook's project hook is a child) chains until FLIGHT_RULES_CHAIN_DEPTH stops
# it at 5 hops, as it stops any chain. The two are the variables a project's hook sees
# that git did not set.
_frc() {
  local hook="$0" name="${0##*/}" dir="${0%/*}" own=0 want="" eff="" outer="" sc=0 out scope kv key val t rel top th me n seen loop nl=$'\n' pids e p i pp cm rc=0 rc2=0 IN="" fed=0
  [ "$dir" != "$0" ] || dir=.
  case " pre-merge-commit post-merge commit-msg pre-rebase pre-commit pre-push " in *" $name "*) own=1 ;; esac
  # One git call: every scope's core.hooksPath, and flight-rules.projectHooks. --path, as
  # git expands a leading ~ in a hooks path.
  out=$(git config --show-scope --path --get-regexp '^(core\.hookspath|flight-rules\.projecthooks)$' 2>/dev/null) || sc=$?
  if [ "$sc" -le 1 ]; then
    while IFS=$'\t' read -r scope kv; do
      [ -n "$scope" ] || continue
      key=${kv%% *}; val=""; [ "$kv" = "$key" ] || val=${kv#* }
      case "$key" in
        flight-rules.projecthooks) want=$val ;;
        core.hookspath) eff=$val; case "$scope" in local|worktree|command) ;; *) outer=$val ;; esac ;;
      esac
    done <<<"$out"
  else
    # git before 2.26 has no --show-scope (it exits 129): each scope is asked by name, the
    # global value before the system one, as git itself prefers them (install.sh does the same).
    # Asked by name, the system file is read even under GIT_CONFIG_NOSYSTEM, so that is
    # read here, by git, as git reads it: a boolean, 00 and 0x0 false (0.30.0 release
    # review, F6; Codex C2). The same line as install.sh's (chain.test.sh compares).
    want=$(git config --path flight-rules.projectHooks 2>/dev/null) || want=""
    case "$want" in ''|off) return 0 ;; esac
    eff=$(git config --path core.hooksPath 2>/dev/null) || eff=""
    outer=$(git config --global --path core.hooksPath 2>/dev/null) || outer=""
    case "$(git -c flight-rules.nosystem="${GIT_CONFIG_NOSYSTEM:-}" config --bool flight-rules.nosystem 2>/dev/null)" in true) ;; *)
      [ -n "$outer" ] || outer=$(git config --system --path core.hooksPath 2>/dev/null) || outer="" ;; esac
  fi
  case "$want" in ''|off) return 0 ;; esac
  me=$(cd -P "$dir" 2>/dev/null && pwd -P) || return 0
  # Run by something other than git — a manager's hook calling this one by path: the
  # caller is the project's hook, so there is nothing to chain back to. A relative
  # core.hooksPath, and a relative folder in the key, are git's from the top of the
  # checkout git ran in, which is not always the working directory: `git worktree add`
  # runs the main checkout's hook by its full path from the new worktree, where the same
  # path names another folder, and the project's post-checkout never ran (#111 review,
  # V3). That top is the one this hook's folder is in.
  [ -n "$eff" ] || return 0
  top=""
  if [ "$(cd -P "$eff" 2>/dev/null && pwd -P)" != "$me" ]; then
    case "$eff" in /*) return 0 ;; esac
    rel=${eff#./}; rel=${rel%/}
    case "$me" in */"$rel") top=${me%/"$rel"} ;; *) return 0 ;; esac
    # Only where that is a checkout's top: a manager's folder named `hooks` in front,
    # calling .flight-rules/hooks/<name> by path, ended the same and was taken for git's
    # run (fix review run 2, W4). One git call, on this path only.
    [ "$(cd -P "$(git -C "$top" rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null && pwd -P)" = "$top" ] || return 0
  fi
  case "$want" in
    default) t=${outer:-$(git rev-parse --git-common-dir 2>/dev/null)/hooks} ;;
    /*) t=$want ;;
    *) t=${top:+$top/}$want ;;
  esac
  th="$t/$name"
  [ -f "$th" ] && [ -x "$th" ] || return 0
  # The folder is flight-rules' own, or the hook is a link to this one: the same file.
  ! [ "$th" -ef "$hook" ] || return 0
  n=${FLIGHT_RULES_CHAIN_DEPTH:-0}; case "$n" in ''|*[!0-9]*) n=0 ;; esac
  seen=${FLIGHT_RULES_CHAIN_SEEN:-}; loop=0; pids=" "
  while IFS= read -r e; do [ "${e% *}" != "$me/$name" ] || pids="$pids${e##* } "; done <<<"$seen"
  if [ "$pids" != " " ]; then
    # Up from this process, at most 32 steps, to a recorded one (a loop) or to git (a
    # nested command, chained).
    p=$$; i=0
    while [ "$i" -lt 32 ]; do
      case "$pids" in *" $p "*) loop=1; break ;; esac
      read -r pp cm <<<"$(ps -o ppid=,ucomm= -p "$p" 2>/dev/null)"
      case "$cm" in git|git-*) break ;; esac
      case "$pp" in ''|*[!0-9]*|0|1) break ;; esac
      p=$pp; i=$((i + 1))
    done
  fi
  if [ "$loop" -eq 1 ]; then
    echo "flight-rules: $th not run — it leads back to flight-rules' own $name (a loop). \`git config flight-rules.projectHooks off\` stops chaining in this clone." >&2
    return 0
  fi
  # Five hops with no loop seen: stopped, and not called a loop, which it may not be
  # (D2 of #224, S3). Asked as "under 5?", so a depth bash cannot compare (more digits
  # than it holds) is stopped too: asked the other way, it ran the project's hook and
  # passed on a wrapped depth (review of D2, F4).
  [ "$n" -lt 5 ] 2>/dev/null || {
    echo "flight-rules: $th not run — the chain is already $n hops deep, where flight-rules stops it. \`git config flight-rules.projectHooks off\` stops chaining in this clone." >&2
    return 0
  }
  seen="${seen:+$seen$nl}$me/$name $$"
  if [ "$own" -eq 0 ]; then export FLIGHT_RULES_CHAIN_DEPTH=$((n + 1)) FLIGHT_RULES_CHAIN_SEEN="$seen"; exec "$th" "$@"; fi
  [ "$name" != pre-push ] || { IN=$(cat); fed=1; }
  _frc_feed() { if [ "$fed" -eq 0 ]; then "$@"; elif [ -n "$IN" ]; then "$@" <<<"$IN"; else "$@" </dev/null; fi; }
  _frc_feed env FLIGHT_RULES_OWN_CHECK="$name" bash "$hook" "$@" || rc=$?
  [ "$name" = post-merge ] || [ "$rc" -eq 0 ] || exit "$rc"
  export FLIGHT_RULES_CHAIN_DEPTH=$((n + 1)) FLIGHT_RULES_CHAIN_SEEN="$seen"
  _frc_feed "$th" "$@" || rc2=$?
  [ "$rc" -eq 0 ] || exit "$rc"
  exit "$rc2"
}
_frc "$@"; unset -f _frc
