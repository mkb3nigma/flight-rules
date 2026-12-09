#!/bin/bash
# Agent hook: Branch Policy Enforcer + Secret Leak Watcher
# Wire as a Claude Code PreToolUse hook on the Bash tool (see hooks/README.md).
# Fires on every Bash tool use; only acts on git commands that could damage a
# protected branch — the commit itself, a working-tree mutation that would land
# there without ever reaching a commit, or a force-push that rewrites it.
#
# I/O protocol is Claude Code's: tool input as JSON on stdin, a structured
# permissionDecision on stdout. Another assistant needs a thin adapter around the
# same checks.

# ── Project configuration ────────────────────────────────────────────────────
# Override per project WITHOUT forking this file. Resolution order, first match wins:
#
#   1. Environment             FLIGHT_RULES_PROTECTED_BRANCHES=...   (override)
#   2. .flight-rules/conf   PROTECTED_BRANCHES=^(main|dev)$       (the normal home)
#   3. The defaults below
#
# Put the policy in .flight-rules/conf, a file no one tool owns, so a git hook, a
# Claude Code hook and any other assistant's adapter read one list instead of each
# restating it in its own settings. (Where this SCRIPT lives varies: the plugin directory with the plugin,
# .flight-rules/hooks/agent/ hand-wired, hooks/agent/ in the playbook repo itself.)
# The environment is for a one-off, or a policy meant for one tool only.
#
# It is parsed as DATA — matched with sed, never sourced — so a hostile repository
# cannot execute code through it. Do not "simplify" this to `source`.
read_conf() {
  local key="$1" file="$2"
  [ -r "$file" ] || return 1
  sed -n -E "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*(.*)$/\1/p" "$file" \
    | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/' \
    | tail -1
}
# shq <s>: <s> quoted for a shell to paste — install.sh's, verbatim, and the reasons
# are there (install.test.sh compares). A worktree directory holding a space printed
# a route that split when pasted (fix review, 2026-10-26).
shq() {
  local q="'\\''"
  case "$1" in
    ''|=*|'~'*|*[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/@+,:-]*) printf "'%s'" "${1//\'/$q}" ;;
    *) printf '%s' "$1" ;;
  esac
}
# change_types <CHANGE_TYPES value>: the project's change types, the words a branch name
# (<type>/<slug>) and a commit subject (<type>:) start with (#235). Sets CT_WORDS (the
# list, single-spaced; the default where the value is empty), CT_OFF (1 for `off` or
# `none` alone) and CT_BAD (the words that are not a change type); returns 1 when CT_BAD
# is not empty, so under set -e it is called only inside an `if`. One bad word breaks the
# whole value: a list missing the word its owner meant to add is a guess, not the
# project's rule. Letters spelled out, as shq's are: a range follows the locale. set -f:
# a `*` in the value stays a word, not file names. The one definition of the default
# list; commit-msg and the doctor carry this function verbatim (merge-gate.test.sh and
# flight-rules-doctor.test.sh compare), and docs-consistency.test.sh ties the prose
# copies of the default to the def= line.
change_types() {
  local def='feature fix refactor test docs chore' w IFS=$' \t\n'
  CT_WORDS=""; CT_OFF=0; CT_BAD=""
  set -f; set -- ${1//,/ }; [ $# -gt 0 ] || set -- $def; set +f
  if [ $# -eq 1 ]; then case "$1" in off|none) CT_OFF=1; return 0 ;; esac; fi
  for w in "$@"; do
    case "$w" in
      off|none|[!abcdefghijklmnopqrstuvwxyz]*|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*) CT_BAD="$CT_BAD $w" ;;
      *) CT_WORDS="$CT_WORDS $w" ;;
    esac
  done
  CT_WORDS="${CT_WORDS# }"; CT_BAD="${CT_BAD# }"
  [ -z "$CT_BAD" ]
}
#
# The default covers the branch names teams protect in practice, across the common
# conventions (git-flow's develop, release trains, QA/UAT gates), because the guard
# should fail safe. Being stopped on a branch you did not mean to protect costs one
# message; NOT being stopped on one you did costs work. Matching is
# case-insensitive, so QA, Qa and qa are all the same branch to this check.
#
# ⚠️  Either source *REPLACES* the default list below — it does not
#     add to it. "^(integration)$" protects that branch and NOTHING ELSE: main and dev
#     become unguarded. To keep the defaults and add your own, copy the whole pattern
#     and extend the first group:
#       ^(main|master|dev|develop|development|staging|stage|qa|uat|prod|production|integration)$|^release(/|$)
# `^release(/|$)` covers both a bare `release` branch and a `release/1.0` train.
# hotfix/* is deliberately absent: you commit to a hotfix branch, so it is a working
# branch, not one to defend.
# An exported CDPATH holding `.` makes cd print where it went, so a $(cd … && pwd -P)
# came back as two lines and named no directory: the guard's project comparison never
# matched and its branch policy was off (third fix review). Nothing here wants it.
unset CDPATH
DEFAULT_PROTECTED='^(main|master|dev|develop|development|staging|stage|qa|uat|prod|production)$|^release(/|$)'
DEFAULT_WORKTREE_DIR='.flight-rules/worktrees'

# Resolution happens further down, once the command has told us which repo is
# being acted on — the conf file is read from that repo, not from wherever the
# shell happens to be.

# ── Input / output ───────────────────────────────────────────────────────────
# jq is preferred, python3 is the fallback. With neither, the hook cannot see the
# command at all — and the first version then exited 0, so a missing jq switched the
# guard off without a word. A guard that fails silent is the worst kind. Now: a
# payload that does not even mention git has nothing to guard and passes; anything
# else is refused with a message that says what to install.
# python3 -I: the hook runs in the project, and without it a json.py there is imported
# and run in place of the standard library's (as session-start's was: security review,
# 2026-10-13).
json_command() {
  if command -v jq >/dev/null 2>&1; then
    jq -r '.tool_input.command // ""'
  elif command -v python3 >/dev/null 2>&1; then
    python3 -I -c 'import json,sys; d=json.load(sys.stdin); print((d.get("tool_input") or {}).get("command") or "")'
  else
    return 1
  fi
}
deny() {  # deny <reason> — emit the PreToolUse deny decision
  local reason="$1"
  if command -v jq >/dev/null 2>&1; then
    jq -n --arg r "$reason" \
      '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  else
    python3 -I -c 'import json,sys; print(json.dumps({"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":sys.argv[1]}}))' "$reason"
  fi
}

INPUT=$(cat)
if ! COMMAND=$(printf '%s' "$INPUT" | json_command); then
  [[ "$INPUT" == *git* ]] || exit 0
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"⛔ BLOCKED: the flight-rules guard cannot read the tool input — neither jq nor python3 is on PATH. Install jq (brew install jq / apt install jq). The guard refuses git commands rather than silently waving them through."}}'
  exit 0
fi

# ── The way through every stop is the person's (#155) ─────────────────────────
# Every git hook that stops prints `FLIGHT_RULES_GO_AHEAD=1 <the command>`, and an assistant
# reads the same box. Going ahead is the person's decision (MISSION.md): an assistant
# that sets the variable is refused, wherever the command is aimed and whatever the
# branch policy, since it also passes the secret scan, which stays on everywhere. The
# person runs the command themselves. Matched anywhere in the command, as an assignment
# of anything but nothing or 0, `+=` as `=` — after `env`, `export`, `declare`, or in
# front of a command alike
# — so text that names it with a value is refused too: the prose trade the guard
# already accepts (hooks/README.md). A name built at run time is reached only on purpose.
GO_AHEAD_RE='FLIGHT_RULES_GO_AHEAD[+]?=([^0[:space:];&|)]|0[^[:space:];&|)])'
if [[ "$COMMAND" =~ $GO_AHEAD_RE ]]; then
  deny "⛔ BLOCKED: this command sets FLIGHT_RULES_GO_AHEAD.

That variable is the way through a flight-rules stop, and going ahead is the person's decision, not an assistant's — even when they tell you to go ahead. Tell them what the stop said and what it would pass, and give them the command to run themselves:
  FLIGHT_RULES_GO_AHEAD=1 <the command that was stopped>

Or take the route the stop printed instead (a worktree, a PR, /pre-merge-check), which leaves the work checked."
  exit 0
fi

# ── What kind of command is this? ────────────────────────────────────────────
# `git -C <dir>` and `git -c key=val` (both repeatable) sit between `git` and its
# verb. Normalise them away once so every matcher below sees `git <verb>`. The
# first version matched the literal substring "git commit", so `git -C /x commit`
# and `git -c user.name=x commit` walked straight past the branch guard.
# Everything git accepts BETWEEN the word `git` and its verb is normalised away, so a
# matcher only ever has to recognise `git <verb>`. This used to strip `-C <dir>` and
# `-c key=val` only, and every other global option carried the verb straight past every
# matcher: measured 2026-09-11, `git --no-pager commit` on a protected branch was ALLOWED.
#
# The first draft of the fix enumerated the flags. A reviewer broke it in five characters
# with `git --no-advice commit`, which the list did not have — and the list also carried
# `--super-prefix`, removed from git in 2.46. Enumerating a documented set is the same
# losing game the ref gate was built to leave, so the last alternative is generic: ANY
# dash-leading token before the verb. The named ones are listed only because they take a
# VALUE, which must be consumed with them (`--git-dir /x commit` would otherwise leave
# `/x` sitting where the verb should be).
#
# Nothing AFTER the verb is touched: `git log -p` and `git push --force` are untouched,
# because the run must begin immediately after `git`.
NORM_SED='s/git([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|--(git-dir|work-tree|namespace|exec-path|super-prefix|config-env|attr-source)([=][^[:space:]]*|[[:space:]]+[^[:space:]]+)|-[^[:space:]]+))+/git/g'
NORM=$(printf '%s' "$COMMAND" | sed -E "$NORM_SED")

# $B is what may precede the `git` word. It is a NEGATED class rather than a list
# of separators: the first version enumerated space/;/&/| and so missed `(git rm)`
# and `x=$(git rm)`, letting a subshell or command substitution walk straight past
# the guard. Enumerating metacharacters means the next unlisted one is another hole,
# so anything that cannot continue a command word counts as a boundary. Excluding
# alnum/_/-/. keeps `mygit`, `legit` and `git-foo` from matching.
B='(^|[^[:alnum:]_.-])'
# The token that ENDS a git command: whitespace or the end of the segment. On
# 2026-09-10 E was whitespace only, and the matchers then read the whole command, so
# `git rebase`, `git push --mirror`, `git switch -f`, `git stash drop|clear`,
# `git checkout --` and `git restore` were denied bare and ALLOWED inside `( … )` or
# `{ …; }` on a protected branch; `;)&|` were added to E for it (6c88a27). Since 926f884
# (2026-09-14) every matcher reads one segment of command_segments, which has split on
# all four first, so they could never reach E and were dropped (test sweep, 2026-11-02). The wrapper × core product
# in pre-commit-check.test.sh is what proves the split still covers those shapes. A
# redirect written against the word (`git commit>/dev/null`) is neither whitespace nor a
# split point, so that word is not read as `commit`: an open gap, #138.
E='([[:space:]]|$)'

is_commit() { [[ "$1" =~ ${B}git[[:space:]]+commit${E} ]]; }

# Does this command destroy work in the tree without going through a commit?
# Gating only on `git commit` leaves the branch policy bypassable: `git rm`,
# `git reset --hard`, `git clean -f` and `git checkout -- .` all mutate a
# protected branch's tree, and the guard never sees them because no commit
# follows. `git clean -n` and a bare `git checkout <branch>` are not destructive
# and stay allowed.
# plain_unstage <segment>: 0 when it is exactly `git restore --staged …` or `git rm
# --cached …` — the word git, the verb, then only options from a short list that touch no
# file in the tree, and plain paths. Anything else — another option (`--no-cached`,
# `--worktree` or a prefix of it, `--end-of-options`), a quote, `$`, a backtick, `#`, a
# redirection or a glob, a shell wrapper — is not plainly that, and is judged as before.
# Global options git knows (`--no-pager`, `-C <dir>`) are normalised away before this
# runs, as for every matcher. An allowlist, not a list of what to refuse: each
# refuse-list fix opened the next shape (two commit security reviews, 2026-10-29).
# A subshell with nocasematch off: the caller matches branch names case-insensitively, and
# with it on here `-s` (restore's --source, which writes the tree) passed as `-S`.
plain_unstage() (
  shopt -u nocasematch
  local w i verb have=0
  case "$1" in *[\'\"\`\$\\\#\;\&\|\<\>\(\)\{\}\*\?\[]*) return 1 ;; esac
  read -r -a w <<<"$1"
  [ "${#w[@]}" -ge 3 ] && [ "${w[0]}" = git ] || return 1
  verb=${w[1]}
  for (( i = 2; i < ${#w[@]}; i++ )); do
    case "$verb:${w[$i]}" in
      rm:--cached|restore:--staged|restore:-S) have=1 ;;
      rm:-r|rm:-q|rm:--quiet|restore:-q|restore:--quiet|restore:--source=?*) ;;
      # The value as its own word: the next one, and never an option, or `--source
      # --staged` would pass with git reading --staged as the source (0.28.0 release
      # review: the spaced form was refused as discarding work).
      restore:--source|restore:-s)
        i=$((i+1))
        [ "$i" -lt "${#w[@]}" ] && [ "${w[$i]#-}" = "${w[$i]}" ] || return 1 ;;
      *:-*) return 1 ;;
    esac
  done
  [ "$have" -eq 1 ]
)

is_destructive() {
  # `restore --staged` only unstages and `rm --cached` only untracks: neither touches a
  # file in the tree, and both are everyday on the main checkout (mission review H4,
  # 2026-10-29) — in their plain form only (plain_unstage).
  if [[ "$1" =~ ${B}git[[:space:]]+(rm|restore)${E} ]]; then
    plain_unstage "$1" || return 0
  fi
  [[ "$1" =~ ${B}git[[:space:]]+reset[[:space:]]+.*--(hard|merge) ]] && return 0
  [[ "$1" =~ ${B}git[[:space:]]+clean[[:space:]]+.*-[a-zA-Z]*f ]] && return 0
  [[ "$1" =~ ${B}git[[:space:]]+checkout[[:space:]]+(--|\.)${E} ]] && return 0
  # `git checkout <rev> -- <path>` overwrites the path from <rev>; `git switch
  # --discard-changes`/`-f` throws local edits away; `git rebase` rewrites the
  # branch in place (its --abort/--quit/--continue are the way OUT of one and stay
  # allowed). Not `git stash drop|clear`: a stash belongs to the repository, not to the
  # branch, so standing on a protected one makes a drop no riskier (#118).
  [[ "$1" =~ ${B}git[[:space:]]+checkout[[:space:]]+[^[:space:]-][^[:space:]]*[[:space:]]+--${E} ]] && return 0
  [[ "$1" =~ ${B}git[[:space:]]+switch[[:space:]]+.*(--discard-changes|--force|-[a-zA-Z]*f[a-zA-Z]*)${E} ]] && return 0
  if [[ "$1" =~ ${B}git[[:space:]]+rebase${E} ]]; then
    [[ "$1" =~ ${B}git[[:space:]]+rebase[[:space:]]+.*--(abort|quit|continue|skip)${E} ]] || return 0
  fi
  return 1
}

# A force-push rewrites the branch on the remote for everyone. The workflow rule
# ("never force-push a protected branch") was advisory until this matcher existed.
is_force_push() {
  [[ "$1" =~ ${B}git[[:space:]]+push${E} ]] || return 1
  [[ "$1" =~ [[:space:]](-[a-zA-Z]*f[a-zA-Z]*|--force|--force-with-lease(=[^[:space:]]*)?)${E} ]] && return 0
  # A leading "+" on a refspec (`+src:dst`) forces that one ref without any flag.
  # The BARE form (`git push origin +main`) is deliberately NOT matched. Trying it cost
  # more than the hole: ` +token` appears in 37% of the real pushes in this project's
  # transcripts — `chmod +x … && git push`, `tail -n +2`, and every `git notes add -m
  # "passed: $(date -u +%Y-%m-%dT%H:%M:%SZ)"` stamp — and one pair of quotes
  # (`origin "+main"`) walks through it anyway. Typing `+` to force is deliberate, not a
  # slip, and this guard closes accidents.
  [[ "$1" =~ [[:space:]]\+[^[:space:]]*:[^[:space:]]+ ]] && return 0
  # Deleting a branch on the remote is the most destructive push of all: `--delete`,
  # `-d`, an empty-source refspec (`origin :main`), or `--mirror` (which deletes
  # everything the remote has that you do not).
  [[ "$1" =~ [[:space:]](--delete|-d|--mirror)${E} ]] && return 0
  [[ "$1" =~ [[:space:]]:[^[:space:]]+ ]]
}
# One simple command per line. Every target parser below runs per SEGMENT, because a
# parser that looks at the whole string gets both directions wrong (both reproduced
# 2026-09-10, both were live):
#
#   - `.*git[[:space:]]+push` is GREEDY, so it found only the LAST occurrence. That
#     made `git branch -d main && git branch -d feature/x` read as a feature-branch
#     deletion, and `git push --force origin main && git push --force origin feature/x`
#     read as a feature push. The protected target in the earlier command escaped
#     entirely — a bypass, not a nuisance.
#   - Reading to the end of the string swallowed the following commands, so a later
#     word became a "target": `git branch -d feature/x` followed by `echo "=== main"`
#     was refused as a deletion of main.
#
# `&` and `(` `)` split too: a background job or a subshell is its own command.
# The trailing newline is load-bearing: `while read` returns non-zero on a final line
# without one, so the loop body never runs for it — and a bare `git branch -d main`,
# the whole point of the check, is a single segment with nothing after it.
# Pure bash, no `tr`, no `sed`. It used to pipe through both, and `tr` in particular is
# load-bearing in a way nothing announced: push_targets and branch_delete_targets are
# built on this, and without `tr` the split returned NOTHING — so `git branch -D main`
# was not even classified as a branch deletion, and `git push --force origin main` from
# a feature branch resolved its target to "none named" and fell back to the branch you
# stand on. Measured 2026-09-12 on a PATH without `tr`: both ALLOWED, silently. A guard
# whose verdict depends on an unstated dependency is a guard that fails open.
# `set -f` because unquoted expansion is how the split is done, and a segment
# containing `*` would otherwise be replaced by matching filenames.
command_segments() {
  local s="$1" w oldopts
  s=${s//&&/;}; s=${s//||/;}
  oldopts=$-
  set -f
  local IFS=$';&|()\n'
  for w in $s; do printf '%s\n' "$w"; done
  case "$oldopts" in *f*) ;; *) set +f ;; esac
}

# The same split, with every `(` and `)` kept as a segment of its own, so the target loop
# below can see where a subshell opens and closes: a `cd` inside `( … )` or `$( … )` ends
# at the `)` (#70). The matchers keep the plain split — to them a paren is a separator.
# A walk from paren to paren, in the C locale. The first version marked the parens with
# `${s//(/…}`, which bash 3.2 runs super-linearly under a UTF-8 locale: 188s on a 25KB
# paren-heavy command against 0.01s for the plain split (/dg of #69/#70, 2026-10-05) —
# and a hook killed by its timeout lets the command run unchecked. This takes 0.7s there.
command_segments_marked() {
  local LC_ALL=C s="$1" pre
  while [[ -n "$s" ]]; do
    pre=${s%%[()]*}
    [[ -n "$pre" ]] && command_segments "$pre"
    [[ ${#pre} -eq ${#s} ]] && break
    printf '%s\n' "${s:${#pre}:1}"; s=${s:${#pre}+1}
  done
}

# The branches a `git push` names. `git push --force origin main` from a feature
# branch still rewrites main, so the target is checked as well as the current
# branch. A refspec `+src:dst` pushes to dst. The first non-flag word after `push`
# is the remote and is skipped — so a deploy remote named `production` is not
# mistaken for the branch. Empty output means the push named no ref, so the target
# is the current branch and the caller falls back to checking that.
push_targets() {
  local seg rest w words
  while IFS= read -r seg; do
    [[ "$seg" =~ ${B}git[[:space:]]+push${E} ]] || continue
    rest=$(printf '%s' "$seg" | sed -E "s/.*${B}git[[:space:]]+push//")
    words=()
    for w in $rest; do
      case "$w" in -*) continue ;; esac
      w="${w#+}"; w="${w##*:}"; w="${w#refs/heads/}"
      words+=("$w")
    done
    [[ ${#words[@]} -ge 1 ]] && unset 'words[0]'
    printf '%s\n' "${words[@]+"${words[@]}"}"
  done < <(command_segments "$1")
}

# The repository a directory belongs to, as an absolute, symlink-resolved path.
# Every worktree of a repo reports the same `--git-common-dir` (the main
# checkout's .git), which is what makes a worktree recognisable as this project
# rather than a foreign one. The path can come back relative to the directory
# asked about, so it is resolved from there — by cd -P, as git walked it: the project
# dir is the harness's spelling, and through a symlink plain cd applied git's `../.git`
# to the link's parent, another repo, so the guard allowed a commit on main (third fix
# review). `pwd -P` settles /tmp vs macOS's /private/tmp. Empty output means "not a git repo", and the caller treats an
# unanswerable comparison as "not this project".
common_repo_dir() {
  local dir="$1" d
  d=$(cd -P "$dir" 2>/dev/null && git rev-parse --git-common-dir 2>/dev/null)
  [ -z "$d" ] && return 0
  (cd -P "$dir" 2>/dev/null && cd -P "$d" 2>/dev/null && pwd -P)
}

# Workflow rule 6: branches are created as worktrees, never with `checkout -b` /
# `switch -c`. A branch created in place puts feature work in the main checkout —
# the drift the whole worktree workflow exists to prevent — so it is denied while you
# stand on a protected branch, which is when that drift can happen. `git worktree add
# … -b` is the sanctioned form and contains neither verb. (Denied on every branch until
# 2026-09-14; see the narrowing note in judge_segment for why that changed.)
is_branch_create() {
  [[ "$1" =~ ${B}git[[:space:]]+checkout[[:space:]]+([^[:space:]]+[[:space:]]+)*-[bB]${E} ]] && return 0
  [[ "$1" =~ ${B}git[[:space:]]+switch[[:space:]]+([^[:space:]]+[[:space:]]+)*(-[cC]|--create|--force-create)${E} ]] && return 0
  return 1
}

# The branches a `git branch -d/-D/--delete` names. Deleting a protected branch
# locally was left to Forbidden 5's remote scope on the reasoning that a local ref is
# recoverable from origin. That held until `post-merge` was found listing protected
# branches under "safe to delete" in the note the next session is told to act on
# (2026-09-10): the tooling was recommending the command and no layer objected.
# `-r`/`--remotes` deletes remote-TRACKING refs, which is a local cache and not a
# branch, so it is left alone.
branch_delete_targets() {
  local seg rest w
  while IFS= read -r seg; do
    [[ "$seg" =~ ${B}git[[:space:]]+branch${E} ]] || continue
    # Per segment, so a `-r` or a `-d` belonging to a DIFFERENT command in the same
    # compound cannot change how this one is read.
    [[ "$seg" =~ [[:space:]](-r|--remotes)${E} ]] && continue
    [[ "$seg" =~ [[:space:]](-[dD]|--delete)${E} ]] || continue
    rest=$(printf '%s' "$seg" | sed -E "s/.*${B}git[[:space:]]+branch//")
    for w in $rest; do
      case "$w" in -*) continue ;; esac
      printf '%s\n' "${w#refs/heads/}"
    done
  done < <(command_segments "$1")
}
# The regex first, so the subshell runs only for a `git branch`: forked for every segment,
# it was most of the guard's time on a long heredoc (#73).
is_branch_delete() { [[ "$1" =~ ${B}git[[:space:]]+branch${E} ]] && [[ -n "$(branch_delete_targets "$1")" ]]; }

# Classify per SEGMENT. The target parsers have run per segment since 2026-09-10, for
# the reason spelled out above them; the CLASSIFIERS did not, so a flag belonging to one
# command was read as though it belonged to another. Measured 2026-09-13: an ordinary
#
#   git push -q origin dev && … | tr -d ' '
#
# was refused as a remote branch DELETION, because `-d` appears somewhere in the string
# and the delete clause looked at the string. The same shape hides in is_destructive,
# where `.*` spans segment boundaries: `git clean -n && rm -f x` reads as `git clean -f`,
# and `git switch main && chmod -f 644 x` as `git switch -f`.
#
# There is no longer a single elected action: every segment is judged on its own further
# down, and the first that must be refused decides the command. `git rm x && git commit
# -m y` is therefore still scanned for secrets — HAS_COMMIT, set here, is what the scan
# keys off, not which segment happened to be refused.
_any_segment() {
  local fn="$1" seg
  while IFS= read -r seg; do
    "$fn" "$seg" && return 0
  done < <(command_segments "$NORM")
  return 1
}
# Is there anything here to judge at all, and is any part of it a commit? The verdict
# itself is decided per segment further down — this pass only decides whether to keep
# going, and whether a staged diff will need scanning.
HAS_COMMIT=0
_any_segment is_commit && HAS_COMMIT=1
ACTION=""
if [[ $HAS_COMMIT -eq 0 ]] \
   && ! _any_segment is_force_push && ! _any_segment is_branch_delete \
   && ! _any_segment is_branch_create && ! _any_segment is_destructive; then
  exit 0
fi

# ─────────────────────────────────────────────
# 1. BRANCH POLICY CHECK
# ─────────────────────────────────────────────
# Which repo is a segment aimed at? A `cd` changes the directory for every segment AFTER
# it (`cd /a && cd /b && git …` acts in /b; quotes around the path are tolerated), and a
# `git -C <dir>` retargets the one segment it sits in. Without this the guard resolves the
# branch from the shell's cwd and can clear a command that is actually aimed at a
# protected branch in another checkout.
#
# Resolved ONCE PER COMMAND until #61 — the last `cd` anywhere, else the first `git -C`
# anywhere — and then used for every segment. Probed 2026-09-17 on dev at c3a708e:
# `git -C /tmp/somewhere status && git commit -m x` was ALLOWED, because the `-C` on the
# harmless status retargeted the branch check for the commit; `git commit -m x && cd
# /other` likewise. The secret scan read the same wrong repo, so a key staged where the
# commit was actually going was never looked at. Each segment is now resolved on its own,
# in the loop below.
# A path: quoted either way, or a bare token.
PATH_RE="(\"[^\"]+\"|'[^']+'|[^[:space:]&;|)]+)"
# `cd` counts only as the COMMAND of its segment — first word, or first after the `{`,
# `then`, `do` or `else` a segment can open with. Matched anywhere, the word inside
# `git commit -m "cd /tmp"` retargeted the commit to /tmp, where there is no branch to
# protect, and the commit was allowed (pre-review of this change, 2026-10-04; the
# per-command version had the same hole, over the whole command).
CD_RE="^[[:space:]]*([{]|then|do|else)?[[:space:]]*cd[[:space:]]+${PATH_RE}"
# `-C <dir>` wherever git accepts it before the verb: other flags may precede it
# (`git --no-pager -C /x commit`); a flag that takes a separate value (`-c k=v`) is not
# understood here and leaves the segment on the directory in effect, as before.
DASH_C_RE="${B}git([[:space:]]+-[^C[:space:]][^[:space:]]*)*[[:space:]]+-C[[:space:]]+${PATH_RE}"
unquote() { local p="$1"; p="${p#\"}"; p="${p%\"}"; p="${p#\'}"; p="${p%\'}"; printf '%s' "$p"; }
# target_path <word> — a cd or -C target as the shell would read it, as far as this hook
# can: unquoted, `~` (unquoted) and `$HOME`/`${HOME}` (not single-quoted) expanded. Left
# unexpanded, `cd ~/r && git commit` from outside every repo scanned nothing (/dg,
# 2026-10-12). Any other `$VAR` stays as written.
target_path() {
  local p="$1"
  case "$p" in "'"*) unquote "$p"; return ;; '"'*) p=$(unquote "$p") ;; "~"|"~/"*) p="$HOME${p#\~}" ;; esac
  case "$p" in '$HOME'|'$HOME/'*) p="$HOME${p#\$HOME}" ;; '${HOME}'|'${HOME}/'*) p="$HOME${p#\$\{HOME\}}" ;; esac
  printf '%s' "$p"
}

# resolve_target <dir> — "" is the shell's own cwd. Sets GIT and CURRENT_BRANCH for that
# repo, the policy read from THAT repo (environment first, then its .flight-rules/conf,
# then the built-in defaults), whether a merge is in progress there, and whether it is
# this project at all. Cached on the directory: nearly every command names one.
RESOLVED_DIR=""; RESOLVED=0
# worktree_route <-b branch>: the by-hand route to a new worktree, as Required 8 and
# /feature-start 4 and 6 have it — the local integration branch, the authoritative base
# every new branch is cut from, a revert aside, with origin's commits it lacks brought
# in, then the add from the repo root (rules/git-worktree-workflow.md → *Which branch
# new work starts from*). Where a live worktree holds it, the pull runs there, and
# merges if the two diverged. If it fails, the prose says to stop and ask and leave what
# it left: it says to abort nothing, since a merge in progress there may be the person's.
# Each way tried to tell one a failed pull left from theirs misread one — git's words
# after the pull, a check for MERGE_HEAD before it (S-1, Q-1, Q-2, P-1, O-1; owner,
# 2026-11-09). Where none does: missing, it is made from origin's, tracking it; local,
# origin's is brought in only if it has anything new, by fast-forward, refused if the
# two diverged. The whole route is one chain, from the first `cd` to the last, so a
# failure anywhere — the `cd`, offline, never pushed — stops it before a branch is cut
# off a stale base, or in the wrong repo. A worktree that held it and is gone from its
# path still holds the branch to git until pruned, but git cannot tell one deleted from
# one moved or on a disk not mounted, and a prune clears every worktree it cannot find,
# past repair: the prose names the path, says to stop and ask, and gives both, so the
# person picks (B-1). After a repair the branch is held again, so the prose names the
# pull to run there, not "run it again", which a merge the ref gate refused blocks
# (C-1). Its folder still there and only its .git file gone, repair restores it, staged
# work included, and a prune would drop that (C-2). Each layout the route once missed is in the 0.29.0
# release-fix review (X-1, Z-1..3, W-1..3, V-1..3, U-1, T-1, T-2, S-1, Q-1, B-1); a switch to origin's
# branch is #141. No command row
# carries a `#` or an apostrophe: interactive zsh, the macOS default, reads `#` as an
# argument unless `interactivecomments` is set, and an apostrophe as an open quote that
# swallowed the rest of the pasted block (V-1); what the rows need said goes on a prose
# line above them.
worktree_route() {
  local int root="" holder="" cur="" stale="" gone="" l remotes
  int=$(read_conf INTEGRATION_BRANCH "$CONF_FILE"); int="${int:-main}"
  while IFS= read -r l; do
    case "$l" in
      "worktree "*) cur="${l#worktree }"; [ -n "$root" ] || root="$cur" ;;
      "branch refs/heads/$int") holder="$cur" ;;
      prunable*) [ "$cur" = "$holder" ] && stale=1 ;;
    esac
  done < <("${GIT[@]}" worktree list --porcelain 2>/dev/null)
  # git's own mark first; the .git file for a git too old to print it. Not the folder:
  # one left without its .git under the repo's own tree reads as live, and the pull,
  # sent there, ran in the checkout above it (C-3).
  [ -n "$holder" ] && { [ -n "$stale" ] || [ ! -e "$holder/.git" ]; } && { gone="$holder"; holder=""; }
  # A repository with no remote has nothing to pull or fetch: the route's first step
  # failed there, and stopped the chain before the add (0.29.0 release review, second
  # pass, V15). It cuts the branch from the local one as it stands.
  remotes=$("${GIT[@]}" remote 2>/dev/null) || remotes=""
  if [ -z "$remotes" ]; then
    printf 'This repository has no remote, so nothing is pulled: the branch is cut from the local %s as it stands.\n' "$int"
  elif [ -n "$holder" ]; then
    printf '%s is checked out at %s, so the pull runs there: it brings in the commits origin/%s has that it lacks, if any, merging them if the two diverged. If it fails, stop and ask, and leave whatever it left there to the person.\n' \
      "$int" "$(shq "$holder")" "$int"
  elif "${GIT[@]}" show-ref --verify --quiet "refs/heads/$int"; then
    if [ -d "$gone" ]; then
      printf '%s was checked out at %s, whose .git file is missing or broken, so stop and ask. This restores it, staged work included, though git prints an error as it does: git worktree repair %s. Then pull in it, and run the add below: git -C %s pull --ff --no-rebase origin %s.\n' \
        "$int" "$(shq "$gone")" "$(shq "$gone")" "$(shq "$gone")" "$int"
    elif [ -n "$gone" ]; then
      printf '%s was checked out at %s, which is gone: moved, on a disk not mounted, or deleted, which git cannot tell apart, so stop and ask. If it was moved, repair it, then pull in it, and run the add below: git worktree repair <new path>, then git -C <new path> pull --ff --no-rebase origin %s. If it was deleted, prune, which clears every worktree git cannot find, then run the commands below: git worktree prune.\n' \
        "$int" "$(shq "$gone")" "$int"
    fi
    printf '%s is checked out in no live worktree. These bring in the commits origin/%s has that it lacks, if any; if git refuses, read its message (diverged, never pushed, or unreachable) and stop and ask.\n' \
      "$int" "$int"
  fi
  printf '  cd %s && \\\n' "$(shq "${root:-.}")"
  if [ -z "$remotes" ]; then
    :
  elif [ -n "$holder" ] && [ "$holder" = "$root" ]; then
    printf '    git pull --ff --no-rebase origin %s && \\\n' "$(shq "$int")"
  elif [ -n "$holder" ]; then
    printf '    git -C %s pull --ff --no-rebase origin %s && \\\n' "$(shq "$holder")" "$(shq "$int")"
  elif ! "${GIT[@]}" show-ref --verify --quiet "refs/heads/$int"; then
    printf '    git fetch origin && \\\n    git branch --track %s origin/%s && \\\n' "$(shq "$int")" "$(shq "$int")"
  else
    printf '    git fetch origin && \\\n'
    printf '    { git merge-base --is-ancestor origin/%s %s || git fetch origin %s:%s; } && \\\n' \
      "$(shq "$int")" "$(shq "$int")" "$(shq "$int")" "$(shq "$int")"
  fi
  printf '    git worktree add %s/<name> -b %s %s && \\\n' "$(shq "$WORKTREE_DIR")" "$1" "$(shq "$int")"
  printf '    cd %s/<name>' "$(shq "$WORKTREE_DIR")"
}
resolve_target() {
  local dir="$1" target_root target_repo project_repo
  [[ $RESOLVED -eq 1 && "$dir" == "$RESOLVED_DIR" ]] && return
  RESOLVED=1; RESOLVED_DIR="$dir"
  GIT=(git); [[ -n "$dir" ]] && GIT=(git -C "$dir")
  CURRENT_BRANCH=$("${GIT[@]}" branch --show-current 2>/dev/null)
  target_root=$("${GIT[@]}" rev-parse --show-toplevel 2>/dev/null)
  CONF_NAME='.flight-rules/conf'
  CONF_FILE="${target_root:-${CLAUDE_PROJECT_DIR:-.}}/$CONF_NAME"
  PROTECTED_RE="${FLIGHT_RULES_PROTECTED_BRANCHES:-$(read_conf PROTECTED_BRANCHES "$CONF_FILE")}"
  PROTECTED_RE="${PROTECTED_RE:-$DEFAULT_PROTECTED}"
  # The working tree's, as PROTECTED_BRANCHES is read, and with no environment variable:
  # the skills read the list from the conf alone, and a variable would let the hooks and
  # the skills disagree about it (#235).
  CT_RAW=$(read_conf CHANGE_TYPES "$CONF_FILE")
  TARGET_ROOT=$target_root
  WORKTREE_DIR="${FLIGHT_RULES_WORKTREE_DIR:-$(read_conf WORKTREE_DIR "$CONF_FILE")}"
  WORKTREE_DIR="${WORKTREE_DIR:-$DEFAULT_WORKTREE_DIR}"
  # Escape hatch. Installing the plugin now activates this guard, so a project whose
  # normal working branch IS main (or one that simply does not want the worktree
  # workflow) needs a way out that is not "uninstall the plugin". PROTECTED_BRANCHES=off
  # turns the branch policy off. The secret scan below still runs — leaking a key is
  # not a workflow preference.
  GUARD_OFF=0
  [[ "$PROTECTED_RE" == "off" || "$PROTECTED_RE" == "none" ]] && GUARD_OFF=1
  # A pattern bash cannot compile makes =~ return 2, which read as "no match": a typo
  # such as `^(trunk` turned the branch policy off with nothing said (#103). Fail
  # closed: every branch is protected, and the block names the pattern (owner,
  # 2026-10-21). `.`, not `.*`: a detached HEAD has no branch to protect.
  # 2>/dev/null: bash 5.3 prints its own warning for a pattern that does not compile,
  # ahead of the hook's own words for it (Ubuntu 26.04 CI, 0.29.0); the ref gate's greps
  # are silenced the same way.
  PATTERN_BAD=""
  if [[ $GUARD_OFF -eq 0 ]]; then
    [[ "" =~ $PROTECTED_RE ]] 2>/dev/null
    [[ $? -eq 2 ]] && { PATTERN_BAD="$PROTECTED_RE"; PROTECTED_RE='.'; }
  fi
  # A PR-only branch is not deleted either, whatever PROTECTED_BRANCHES names: the ref
  # gate keeps main PR-only by default, and a project that left main out of
  # PROTECTED_BRANCHES had it offered for deletion by post-merge and let through here
  # (#128). Only the deletion: a move of it is the ref gate's. Matched as PROTECTED_RE
  # is, case-insensitively. A pattern bash cannot read fails closed, as a broken
  # PROTECTED_BRANCHES does: no branch is deleted until it is fixed, and the block names
  # it (security review of #128: left out, it let main be deleted).
  DELETE_RE="$PROTECTED_RE"; PRONLY_BAD=""
  if [[ $GUARD_OFF -eq 0 ]]; then
    _pro="${FLIGHT_RULES_PR_ONLY_BRANCHES:-$(read_conf PR_ONLY_BRANCHES "$CONF_FILE")}"
    _pro="${_pro:-^main\$}"
    if [[ "$_pro" != off && "$_pro" != none ]]; then
      [[ "" =~ $_pro ]] 2>/dev/null
      if [[ $? -eq 2 ]]; then PRONLY_BAD="$_pro"; DELETE_RE='.'; else DELETE_RE="($PROTECTED_RE)|($_pro)"; fi
    fi
  fi
  MERGE_IN_PROGRESS=0
  # Absolute: `--git-dir` prints `.git` relative to the -C target, and `-f` resolved it
  # from this hook's cwd — refusing a merge commit from a worktree, waiving a direct
  # commit when the cwd's repo was mid-merge (#98).
  [[ -f "$("${GIT[@]}" rev-parse --absolute-git-dir 2>/dev/null)/MERGE_HEAD" ]] && MERGE_IN_PROGRESS=1
  # Scope the branch policy to the project this hook belongs to. Without this, the
  # guard applies the project's branch rules to every repo the session touches —
  # including a sibling repo whose normal working branch IS main. (The secret scan
  # below stays global on purpose: secrets are bad in any repo.)
  #
  # The comparison is between REPOSITORIES, not working trees. A worktree's toplevel
  # is never the project dir ($WORKTREE_DIR/<name> by construction), so comparing
  # toplevels switched the whole branch policy off inside the very worktrees the
  # workflow tells you to work in — every rule below went unenforced there for the
  # life of this hook. `--git-common-dir` is the shared repo: identical from the main
  # checkout and from every worktree of it, different for a genuine sibling repo.
  IN_THIS_PROJECT=1
  if [[ -n "${CLAUDE_PROJECT_DIR:-}" && -n "$target_root" && "$target_root" != "$CLAUDE_PROJECT_DIR" ]]; then
    target_repo=$(common_repo_dir "$target_root")
    project_repo=$(common_repo_dir "$CLAUDE_PROJECT_DIR")
    [[ -z "$target_repo" || "$target_repo" != "$project_repo" ]] && IN_THIS_PROJECT=0
  fi
  return 0
}

# Case-insensitively, so QA/Qa/qa and Main/main are each one branch to this check.
# Scoped to judge_segment: the command-matching regexes above and the path comparisons
# in resolve_target must stay case-sensitive, or `git RM` style false matches creep in.
IS_PROTECTED=0
BLOCKED_BRANCH=""

# A command is allowed only if EVERY part of it is allowed. Each segment is classified
# and judged on its own; the first one that must be refused decides the verdict for the
# whole command, and nothing runs.
#
# This used to elect one ACTION for the whole command and judge only that, which meant
# the target check — the thing that notices `main` — ran only for the action that won.
# Measured 2026-09-14 on a feature branch, each of these ALLOWED while either half alone
# was denied:
#
#   git commit -m x && git push --force origin main
#   git commit -m x && git branch -D main
#   git commit -m x && git push --mirror origin
#   git push --force origin feature/x && git branch -D main
#
# Not a security hole — typing `--force origin main` is deliberate, and this guard is
# explicitly not a security boundary. It is a coherence one: the same operation got a
# different verdict because of what sat next to it, and a guard that inconsistent is one
# people learn to ignore.
#
# Why each action is judged the way it is, unchanged from before:
#   * a push is judged on the ref it NAMES, not the branch you stand on — deleting a
#     merged feature branch's remote ref is normal cleanup, done FROM the protected
#     branch. The current branch counts only when the push names no ref of its own.
#   * a branch deletion likewise: `git branch -d feature/old` from main is the cleanup
#     step, `git branch -D main` from a feature branch is the harm.
#   * a commit or a destructive command acts on the checkout, so the current branch is
#     the subject.
judge_segment() {   # sets ACTION/BLOCKED_BRANCH; returns 0 if this segment must be refused
  local seg="$1" a t targets
  if is_commit "$seg";          then a="commit"
  elif is_force_push "$seg";    then a="force-push"
  elif is_branch_delete "$seg"; then a="branch-delete"
  elif is_branch_create "$seg"; then a="branch-create"
  elif is_destructive "$seg";   then a="destructive"
  else return 1
  fi
  if [[ "$a" == "force-push" ]]; then
    targets=$(push_targets "$seg")
    while IFS= read -r t; do
      [[ -n "$t" && "$t" =~ $PROTECTED_RE ]] && { ACTION="$a"; BLOCKED_BRANCH="$t"; return 0; }
    done <<<"$targets"
    # `--mirror` names no branch and touches all of them, protected ones included.
    if [[ "$seg" =~ [[:space:]]--mirror${E} ]]; then
      ACTION="$a"; BLOCKED_BRANCH="every branch (--mirror)"; return 0
    fi
    # No ref named: the target is the branch you are on.
    if [[ -z "${targets//[[:space:]]/}" && "$CURRENT_BRANCH" =~ $PROTECTED_RE ]]; then
      ACTION="$a"; BLOCKED_BRANCH="$CURRENT_BRANCH"; return 0
    fi
    return 1
  fi
  if [[ "$a" == "branch-delete" ]]; then
    while IFS= read -r t; do
      [[ -n "$t" && "$t" =~ $DELETE_RE ]] && { ACTION="$a"; BLOCKED_BRANCH="$t"; return 0; }
    done <<<"$(branch_delete_targets "$seg")"
    return 1
  fi
  # Branch creation is judged on the branch you stand on, like a commit. The harm rule 6
  # prevents is feature work drifting into the MAIN checkout, and that only arises when
  # you are on the integration branch; making a scratch branch while already on a feature
  # branch is not that failure.
  #
  # It used to be refused on every branch of the project — except when a `git commit`
  # shared the command, because the elected action was `commit` and branch creation was
  # never judged at all. Measured 2026-09-14, standing on a feature branch: bare, in a
  # subshell, after `git status` and after `git stash list` it was refused; after a
  # commit, or before one, it was allowed. Judging every segment made the rule consistent
  # for the first time, and consistent-and-universal refused 7 of 405 real commands from
  # this project's own transcripts — test harnesses making a branch in a throwaway repo,
  # and the verb appearing as text in a file being edited. Narrowed deliberately rather
  # than left inconsistent.
  if [[ "$CURRENT_BRANCH" =~ $PROTECTED_RE ]]; then
    ACTION="$a"; BLOCKED_BRANCH="$CURRENT_BRANCH"; return 0
  fi
  return 1
}

# A merge in progress waives some refusals — committing the merge is the whole point of
# being on the branch — but the waiver belongs to the SEGMENT it applies to, not to the
# command. Applied after the loop, as it was, the first refused segment both stopped the
# scan and carried the waiver, so anything after it was never judged. Measured 2026-09-14
# on a protected branch mid-merge: `git commit -m x` waived (right), branch creation on
# its own refused (right), and the two together ALLOWED (wrong). A waived segment is
# skipped and the scan continues.
#
# The loop walks the RAW command, not NORM: a segment's `-C <dir>` has to be read before
# the segment is normalised to `git <verb>` for the matchers — normalising the whole
# command first is also how the per-segment `-C` was lost (#61). A `cd` is honoured only
# for the segments after it; a `-C` only for its own.
# A relative path — `cd .`, `cd ..`, `-C sub` — is relative to the directory in effect
# when it runs, not to the shell's cwd. Taken literally, `cd /wt && git -C . commit` would
# judge the cwd's branch for a commit aimed at /wt, and the corpus read for this change
# found exactly that shape (a relative `-C` after a `cd`) flipping to a false deny.
rel_to() { case "$2" in /*|'') printf '%s' "$2" ;; *) printf '%s' "${1:+$1/}$2" ;; esac; }
# A `cd` inside `( … )` or `$( … )` ends at the `)`, as in the shell (#70). It used to
# persist, so `(cd sub && make) && git commit` was judged — branch and secret scan — in
# sub; probed 2026-10-05 on dev at 85df164, a key staged in the cwd was let through.
#
# The splitter cannot tell a real paren from one inside quotes, a heredoc body or a
# `case` pattern, so the scope is a best guess, and it is wrong in BOTH directions:
# `(echo "a ) b" && cd o) && git commit` leaks the cd, and a heredoc's `(see below …
# :)` around a real cd undoes it (/dg of this change, 2026-10-05). That is acceptable
# for the branch half, which the ref gate backstops, and not for the scan, which nothing
# does. So the scan does not rely on it: SCAN_ALSO collects the cwd and every directory
# any `cd` names, under both readings, and every one of those repos is scanned too. A
# key staged in a repo the command visits blocks the commit — a false deny at worst, and
# the deny names the repo.
CWD_NOW=""                      # the directory in effect: the `cd`s seen so far, chained
CWD_STACK=()                    # CWD_NOW at each open `(`, restored at its `)`
CWD_NAIVE=""                    # the same, with every `cd` lasting forever (the old reading)
SCAN_DIRS=()                    # where every commit is aimed, under the scoped reading
SCAN_ALSO=("")                  # every other directory the command could be committing in
# Each directory once, by its spelling — every entry costs git calls in the scan, and a
# heredoc'd script can carry hundreds of `cd` lines (/dg security pass, 2026-10-05).
also() { local d; for d in "$@"; do
  case "$ALSO_SEEN" in *"|$d|"*) ;; *) ALSO_SEEN="$ALSO_SEEN$d|"; SCAN_ALSO+=("$d") ;; esac
done; }
ALSO_SEEN="||"
while IFS= read -r _raw; do
  case "$_raw" in
    "(") CWD_STACK+=("$CWD_NOW"); continue ;;
    ")") if [[ ${#CWD_STACK[@]} -gt 0 ]]; then
           CWD_NOW="${CWD_STACK[${#CWD_STACK[@]}-1]}"; unset "CWD_STACK[${#CWD_STACK[@]}-1]"
         fi
         continue ;;
  esac
  if [[ "$_raw" =~ $CD_RE ]]; then
    _to=$(target_path "${BASH_REMATCH[2]}")
    CWD_NOW=$(rel_to "$CWD_NOW" "$_to"); CWD_NAIVE=$(rel_to "$CWD_NAIVE" "$_to")
    also "$CWD_NOW" "$CWD_NAIVE"
  fi
  _dir="$CWD_NOW"; _ndir="$CWD_NAIVE"
  if [[ "$_raw" =~ $DASH_C_RE ]]; then
    _to=$(target_path "${BASH_REMATCH[3]}")
    _dir=$(rel_to "$CWD_NOW" "$_to"); _ndir=$(rel_to "$CWD_NAIVE" "$_to")
  fi
  # NORM_SED only rewrites text after a literal `git`, so a segment without one is left
  # as it is — and skipping the fork is what keeps a heredoc that splits into a segment
  # per line inside the hook's timeout (#73).
  case "$_raw" in *git*) _seg=$(printf '%s' "$_raw" | sed -E "$NORM_SED") ;; *) _seg=$_raw ;; esac
  is_commit "$_seg" && { SCAN_DIRS+=("$_dir"); also "$_ndir"; }
  resolve_target "$_dir"
  # Another repo's branches are not ours to police, and a repo that turned the policy off
  # has none — but only for the segment aimed there, not for its neighbours.
  [[ $IN_THIS_PROJECT -eq 0 || $GUARD_OFF -eq 1 ]] && continue
  shopt -s nocasematch
  judge_segment "$_seg"; _refused=$?
  shopt -u nocasematch
  [[ $_refused -eq 0 ]] || continue
  # Waived: the merge commit itself, and the working-tree commands that resolve a
  # conflict (`git rm`, `git checkout -- <path>`). Nothing else. The list used to be
  # stated as an exclusion — everything except force-push and branch-create — which
  # quietly waived a local delete of a protected branch, something no part of
  # committing a merge requires.
  if [[ $MERGE_IN_PROGRESS -eq 1 && ( "$ACTION" == "commit" || "$ACTION" == "destructive" ) ]]; then
    ACTION=""; BLOCKED_BRANCH="$CURRENT_BRANCH"; continue
  fi
  IS_PROTECTED=1; break
done < <(command_segments_marked "$COMMAND")

# A broken pattern's refusal comes first: a branch create is refused only on a branch
# the pattern matches, and the worktree block it fell to offered PROTECTED_BRANCHES=off
# and never named the pattern (group A fix review, F3; round 3, 2026-10-22, V1). Not for
# a mirror push, which any pattern but off refuses: "until it is fixed" was false there
# (group A fix review round 2, F7).
if [[ -n "$PATTERN_BAD" && "$IS_PROTECTED" == "1" && "$BLOCKED_BRANCH" != "every branch (--mirror)" ]]; then
  _every="every branch"
  [[ -n "$BLOCKED_BRANCH" ]] && _every="every branch, \"$BLOCKED_BRANCH\" included,"
  deny "⛔ BLOCKED: PROTECTED_BRANCHES ($PATTERN_BAD) is not a pattern bash can read, so $_every is treated as protected until it is fixed.

The pattern is set in $CONF_NAME, or in FLIGHT_RULES_PROTECTED_BRANCHES. Tell the project owner what is wrong with it; fixing it is their call — do not edit it yourself to get past this block."
  exit 0
elif [[ "$ACTION" == "branch-create" ]]; then
  # The prefixes are the project's change types, from the conf of the repository the
  # command is aimed at, then hotfix/; none with CHANGE_TYPES=off (#235).
  _prefixes=""
  if ! change_types "$CT_RAW"; then
    _prefixes="Prefixes: CHANGE_TYPES in $CONF_NAME holds what is not a change type ($CT_BAD), so they cannot be listed — tell the project owner."
  elif [[ $CT_OFF -eq 0 ]]; then
    _prefixes="Prefixes: "; for _w in $CT_WORDS; do _prefixes="$_prefixes$_w/ "; done; _prefixes="${_prefixes}hotfix/."
  fi
  deny "⛔ BLOCKED: branches are created as worktrees, not with checkout -b / switch -c.

A branch created in place puts feature work in this checkout — the drift the worktree workflow exists to prevent.

Instead, run /feature-start <prefix>/<name>: it checks how many branches are already open (OPEN_BRANCH_LIMIT) and asks at the limit, which a raw worktree add skips. By hand — from the local integration branch, origin's work brought into it, since it also holds merges not yet pushed:
$(worktree_route "<prefix>/<name>")
${_prefixes:+
$_prefixes
}
If this project does not use the worktree workflow, the owner can set PROTECTED_BRANCHES=off in $CONF_NAME. That is the owner's call — do not add it yourself to get past this block; ask."
  exit 0
elif [[ "$IS_PROTECTED" == "1" ]]; then
  case "$ACTION" in
    commit)      VERB="You are on it. Never commit directly to a protected branch." ;;
    destructive) VERB="You are on it. This command would rewrite it or discard work in its working tree." ;;
    force-push)  VERB="This command would force-push, delete or overwrite it on the remote, destroying history others have built on." ;;
    branch-delete) VERB="This command would delete it locally. If a cleanup note offered this branch as \"safe to delete\", that note is wrong — report it rather than following it."
                   [[ -n "$PRONLY_BAD" ]] && VERB="$VERB

PR_ONLY_BRANCHES ($PRONLY_BAD) is not a pattern bash can read, so every branch is kept from deletion until it is fixed. It is set in $CONF_NAME, or in FLIGHT_RULES_PR_ONLY_BRANCHES. Tell the project owner; fixing it is their call." ;;
  esac
  # The message names the opt-out so a project that never wanted the worktree
  # workflow can find the way out without reading hooks/README.md — but it is
  # addressed to the project owner, not to the agent that just got blocked. An
  # assistant editing the conf to get past its own block is exactly the accidental
  # bypass the README's threat model says to close, so the wording says "ask".
  # "Work somewhere else instead" is the right next step for a commit or a destructive
  # command, and nonsense for a deletion — there is nothing to move to a worktree.
  if [[ "$ACTION" == "branch-delete" ]]; then
    REMEDY="Leave it alone. If the branch really is finished with, the person who owns
the project decides that — not the session that happened to merge something."
  else
    REMEDY="Create a feature worktree instead, with /feature-start feature/<name> (it checks the open-branch limit first), or by hand, which skips that check — from the local integration branch, origin's work brought into it:
$(worktree_route "feature/<name>")

Use absolute paths in the same command as every git operation — a drifting cwd is how the wrong repo gets modified."
  fi

  deny "⛔ BLOCKED: protected branch \"$BLOCKED_BRANCH\".

$VERB

$REMEDY

If this project deliberately works on \"$BLOCKED_BRANCH\" and does not use the worktree workflow, the project owner can turn the branch policy off with PROTECTED_BRANCHES=off in $CONF_NAME (the secret scan stays on). That is the owner's call — do not add it yourself to get past this block; ask."
  exit 0
fi

# Only a commit has a staged diff to scan; the other actions end here. HAS_COMMIT, not
# ACTION: ACTION now names the segment that was REFUSED, and is empty when none was.
[[ $HAS_COMMIT -eq 1 ]] || exit 0

# ─────────────────────────────────────────────
# 2. SECRET LEAK CHECK
# ─────────────────────────────────────────────
# read_failed <status> <what> <command…> — a read of the staged diff failed. Its output
# was taken without its status, so a git that failed was an empty diff and the commit was
# allowed unscanned (2026-10-12). Records the failure, with git's own error from a second
# run of the command, for a deny; the caller returns, scanning nothing more there.
read_failed() {
  local rc=$1 what=$2 err; shift 2
  err=$("$@" 2>&1 >/dev/null | tail -n 3 | sed 's/^.*pre-commit-check\.sh: line [0-9]*: //' | tr '\n' ' ')
  err=${err% }
  READ_FAILS="$READ_FAILS
  In ${_top:-$(pwd)}: $what exited $rc${err:+ — $err}"
}

# merge_tree <git command…> — when the repo is concluding a merge that brings in a
# commit HEAD lacks, sets SCAN_MERGING=1, and MERGED_TREE to the tree git's own merge
# made, for scan_repo to diff against: what is staged beyond it is the resolution, as the git
# pre-commit hook scans it (#101). MERGED_TREE is empty when no tree can be had, and the
# scan reads everything against HEAD. Against HEAD always, the guard refused the commit
# #100's box prints to conclude a merge whose incoming key had been reviewed, while
# git's hook let it through (0.27.0 release review). The checks are the git hook's: the
# MERGE_HEAD and AUTO_MERGE files, not names a branch or tag could take, and a merge
# that brings nothing in is an ordinary commit. Where git wrote no AUTO_MERGE (before
# 2.42), `merge-tree --write-tree` (2.38) works the same merge out; an octopus is read
# in full.
merge_tree() {
  local gd m merged="" n=0 auto=""
  MERGED_TREE=""
  gd=$("$@" rev-parse --absolute-git-dir 2>/dev/null) || return 0
  [[ -f "$gd/MERGE_HEAD" ]] || return 0
  while read -r m; do
    [[ -n "$m" ]] || continue
    n=$((n+1))
    # Exit 1 is "not an ancestor"; any other failure is no proof of a merge.
    "$@" merge-base --is-ancestor "$m" HEAD 2>/dev/null; [[ $? -eq 1 && -z "$merged" ]] && merged=$m
  done < "$gd/MERGE_HEAD"
  [[ -n "$merged" ]] || return 0
  SCAN_MERGING=1
  if [[ -f "$gd/AUTO_MERGE" ]]; then
    read -r auto < "$gd/AUTO_MERGE"
  elif [[ "$("$@" rev-parse --symbolic-full-name AUTO_MERGE 2>/dev/null)" == AUTO_MERGE ]]; then
    auto=$("$@" rev-parse --verify -q AUTO_MERGE 2>/dev/null)
  fi
  # Not an elif: --symbolic-full-name prints the name back even when git has no such ref.
  [[ -z "$auto" && $n -eq 1 ]] && auto=$("$@" merge-tree --write-tree HEAD "$merged" 2>/dev/null | head -n 1)
  [[ -n "$auto" && "$("$@" cat-file -t "$auto" 2>/dev/null)" == tree ]] && MERGED_TREE=$auto
  return 0
}

# scan_repo — the checks, over the staged diff of the repo SCAN_GIT names. Appends to
# FINDINGS; run once per repo a commit in this command is aimed at. Every git read is
# checked, and one that fails goes to read_failed: a read loop's status arrives as a last
# record, `/rc=N` after a NUL that ends any record git left half-written (no path git
# prints starts with `/`), and a capture runs under pipefail. No read takes one argument
# per staged file: 14,000 of them overran the argument limit and denied a legitimate
# commit (/dg, 2026-10-12).
scan_repo() {
  # The repo's own diff settings must not shape what is scanned: color.ui=always put an
  # escape code before every "+", diff.external or a textconv could print anything, and
  # a -diff attribute reduced the file to "Binary files differ" — each let a staged key
  # through (2026-10-05); so did diff.relative, which cut the diff down to the
  # subdirectory a commit was run from. DIFF_RAW is the diff as git stores it.
  # The prefixes too: the credential filter reads a file's name from `+++ b/<path>`, and
  # diff.dstPrefix or diff.noprefix moved a test fixture out from under the test-file
  # exemption (/dg, 2026-10-12).
  local DIFF_RAW=(-c diff.relative=false diff --cached --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/)
  merge_tree "${SCAN_GIT[@]}"
  [[ -n "$MERGED_TREE" ]] && DIFF_RAW+=("$MERGED_TREE")
  # Every staged file is read as text, except a real binary over BINARY_SCAN_MAX bytes.
  # Scanned whole, a 30 MB asset took 16s and a 100 MB one 52s, and a hook killed by its
  # timeout lets the commit through unscanned; the git pre-commit hook, which has no
  # timeout, reads those whole. Size and "real binary" are the content's call — a NUL in
  # the first 8000 bytes, git's own test — never the repo's attributes: the limit once
  # followed git's binary flag, so a `diff` attribute had a 40 MB binary read whole, past
  # the timeout (security review, 2026-10-12), and a `-diff` one makes a large text file
  # (a lockfile) look binary, which must still be read. Every staged file's size comes
  # from one `cat-file --batch-check`; only those over the limit are opened.
  # In the diff a NUL becomes \001, which a shell variable can hold: both scans below
  # drop it from the line and read the rest (the credential check once told a binary by
  # it and skipped the file — one planted byte, #76). Every tool that reads those
  # bytes runs in the C locale (as the git pre-commit hook does throughout): under UTF-8,
  # macOS tr stops at the first invalid byte and grep skips the line holding one (/dg,
  # 2026-10-05).
  local BINARY_SCAN_MAX=1048576 rec meta p skip_big=() paths=() blobs=() sizes rc="" i=0
  local RAW=("${SCAN_GIT[@]}" "${DIFF_RAW[@]}" --raw -z --no-abbrev --no-renames --diff-filter=d)
  # Records alternate, `:oldmode newmode oldblob newblob status` then the path, and are
  # told apart by position, not by the leading `:` — a path may start with one too.
  meta=""
  while IFS= read -r -d '' rec; do
    # The status record is never a path (no path starts with `/`) nor a status line; an
    # empty record ends one git left half-written.
    case "$rec" in "/rc="*) rc=${rec#/rc=}; continue ;; "") meta=""; continue ;; esac
    if [[ -z "$meta" ]]; then meta=$rec; continue; fi
    set -f; set -- $meta; set +f
    [[ "$2" == 160000 ]] || { paths+=("$rec"); blobs+=("$4"); }
    meta=""
  done < <("${RAW[@]}" 2>/dev/null; printf '\0/rc=%s\0' "$?")
  [[ "$rc" == 0 ]] || { read_failed "${rc:-?}" "git diff --cached --raw" "${RAW[@]}"; return; }
  if [[ ${#blobs[@]} -gt 0 ]]; then
    sizes=$(set -o pipefail; printf '%s\n' "${blobs[@]}" | "${SCAN_GIT[@]}" cat-file --batch-check='%(objectsize)' 2>/dev/null) \
      || { read_failed $? "git cat-file --batch-check"; return; }
    while IFS= read -r rec; do
      if [[ "$rec" =~ ^[0-9]+$ && $rec -gt $BINARY_SCAN_MAX ]] \
         && [[ $("${SCAN_GIT[@]}" cat-file blob "${blobs[$i]}" 2>/dev/null | head -c 8000 | LC_ALL=C tr -dc '\000' | wc -c) -gt 0 ]]; then
        skip_big+=(":(top,exclude,literal)${paths[$i]}")
      fi
      i=$((i+1))
    done <<<"$sizes"
  fi
  # One read, --text, of everything but the large real binaries — excluded by name, and
  # there are few of those, where the files read as text could be thousands.
  local TEXT_DIFF=("${SCAN_GIT[@]}" -c core.quotePath=false "${DIFF_RAW[@]}" --text -- ":(top)" "${skip_big[@]}")
  STAGED_DIFF=$(set -o pipefail; "${TEXT_DIFF[@]}" 2>/dev/null | LC_ALL=C tr '\000' '\001') \
    || { read_failed $? "git diff --cached --text | tr" "${TEXT_DIFF[@]}"; return; }
  # core.quotePath=false: by default git prints a non-ASCII name as "c\303\266nfig.py"
  # in quotes, and feeding that back to `git diff -- <path>` matches nothing — so the
  # file was silently never scanned for credential literals.
  # --diff-filter=d: every change to a .env except removing it, as in the git pre-commit
  # hook. Deleting or untracking one is how a leak is cleaned up, and that was refused;
  # adding or editing one stays refused (owner's call, 2026-10-05). A rename or copy is
  # listed under its new name only, so its source is added: `git mv .env config.txt`
  # keeps the secrets tracked under a name nothing watches. -M because diff.renames=false
  # lists a rename as a delete and an add, and the delete is filtered out.
  local NAMES=("${SCAN_GIT[@]}" -c core.quotePath=false "${DIFF_RAW[@]}" --name-only --diff-filter=d)
  local RENAMES=("${SCAN_GIT[@]}" -c core.quotePath=false "${DIFF_RAW[@]}" --name-status -M --diff-filter=RC)
  STAGED_FILES=$(set -o pipefail
                 "${NAMES[@]}" 2>/dev/null && "${RENAMES[@]}" 2>/dev/null | LC_ALL=C awk -F '\t' '{print $2}') || { rc=$?
    if "${NAMES[@]}" >/dev/null 2>&1; then read_failed "$rc" "git diff --cached --name-status | awk" "${RENAMES[@]}"
    else read_failed "$rc" "git diff --cached --name-only" "${NAMES[@]}"; fi
    return; }

  # Added lines only, leading "+" stripped: the `+` lines inside a hunk. Everything from
  # `diff --git` to the first `@@` is header, as in the git pre-commit hook. A filter on
  # `^+++ ` instead also dropped an added line whose own text began `++ `, so a key on
  # it was never scanned (#77). Nor `^\+[^+]` in every pattern, the first version: that
  # demanded a character between the "+" and the secret, and missed column zero.
  ADDED=$(set -o pipefail; printf '%s\n' "$STAGED_DIFF" \
          | LC_ALL=C awk '/^diff --git /{h=1; next} /^@@/{h=0; next} !h && /^\+/{print substr($0,2)}' \
          | LC_ALL=C tr -d '\001') \
    || { read_failed $? "reading the added lines (awk | tr)"; return; }
  hit() { printf '%s\n' "$ADDED" | LC_ALL=C grep -aqE "$1"; }

  # .env file staged (matches .env, .env.local, path/.env — but not the documented
  # templates: .env.example/.sample/.template/.dist, or a docs page named .env.md)
  if printf '%s\n' "$STAGED_FILES" | LC_ALL=C grep -aE '(^|/)\.env(\.|$)' | LC_ALL=C grep -aqvE '\.env\.(example|sample|template|dist|md)$'; then
    FINDINGS="$FINDINGS\n  • .env file is staged for commit"
  fi

  # These six patterns are also in the git pre-commit hook and in
  # hooks/git/secret-scan-range.sh, the scan over a range of commits (#114). Change one
  # here and catalogue.test.sh fails until all three match.
  # Provider key formats. Each is a fixed prefix plus a run of the provider's own
  # alphabet; the prefixes are the stable part, so keep the runs generous rather than
  # exact. `sk-` keys now carry hyphens and underscores (sk-ant-…, sk-proj-…) — the
  # first version required 32 unbroken alphanumerics and missed both.
  if hit 'AKIA[A-Z0-9]{16}'; then
    FINDINGS="$FINDINGS\n  • AWS access key pattern detected (AKIA...)"
  fi
  if hit '(^|[^A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}'; then
    FINDINGS="$FINDINGS\n  • API key pattern detected (sk-... — OpenAI/Anthropic style)"
  fi
  if hit 'gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,}'; then
    FINDINGS="$FINDINGS\n  • GitHub token pattern detected (ghp_/gho_/github_pat_...)"
  fi
  if hit 'xox[baprs]-[A-Za-z0-9-]{10,}'; then
    FINDINGS="$FINDINGS\n  • Slack token pattern detected (xox...)"
  fi
  if hit 'AIza[0-9A-Za-z_-]{35}'; then
    FINDINGS="$FINDINGS\n  • Google API key pattern detected (AIza...)"
  fi
  # Any PEM private key: RSA, EC, DSA, OPENSSH, ENCRYPTED, or the bare PKCS#8 header.
  if hit 'BEGIN [A-Z ]*PRIVATE KEY'; then
    FINDINGS="$FINDINGS\n  • Private key header detected"
  fi

  # Hardcoded credential literals in non-test source files only. Test fixtures
  # legitimately use literal passwords, so test files are excluded by the common
  # naming conventions: tests/ and __tests__/ dirs, pytest's test_*.py, Go/Python
  # *_test.*, Jest/Vitest *.test.* and *.spec.*, conftest.py.
  TEST_FILE_RE='(^|/)(tests?|__tests__|spec|fixtures)/|(^|/)test_[^/]*\.py$|_test\.(py|go|ts|tsx|js|jsx)$|\.(test|spec)\.(ts|tsx|js|jsx|mjs|cjs)$|conftest\.py$'
  # Prose and UI strings are not credentials either: a docs page's `secret = "your-…"`
  # or a locale file's "Password must be 8 characters" is the commonest false block.
  # Provider-key patterns above still scan these files — a real key is a leak anywhere.
  PROSE_FILE_RE='(^|/)(docs?|locales?|i18n|translations?)/|\.(md|rst|txt)$'
  # The added lines of source files only, from the diff already read: each file's
  # `+++ b/<path>` names it (quoted when git escapes the name; a name with a space ends
  # in a tab, which kept, broke every `$`-anchored rule). Which files are excluded is
  # decided by NAME alone. A file was also left out when its diff held a NUL (read as
  # \001) — "a binary" — first by git's flag, which a `-diff` attribute set, then by
  # content; either way one planted control byte exempted a source file from this
  # check while the key patterns above still saw it (#76, confirmed against the running
  # hook 2026-10-12). Now the byte is dropped from the line and the line is scanned: a
  # small binary with a credential-shaped string in it is reported like any other file,
  # and nothing a file contains can switch its own scan off.
  NON_TEST_ADDED=$(set -o pipefail; printf '%s\n' "$STAGED_DIFF" \
    | TRE="$TEST_FILE_RE" PRE="$PROSE_FILE_RE" LC_ALL=C awk '
    /^diff --git / { h = 1; keep = 0; next }
    h && /^\+\+\+ / { p = substr($0, 5); sub(/\t$/, "", p); if (p ~ /^".*"$/) p = substr(p, 2, length(p) - 2)
                      sub(/^b\//, "", p); keep = p !~ ENVIRON["TRE"] && p !~ ENVIRON["PRE"]; next }
    /^@@/ { h = 0; next }
    h { next }
    keep && /^\+/ { l = substr($0, 2); gsub("\001", "", l); print l }') \
    || { read_failed $? "filtering the staged diff (awk)"; return; }
  if [[ -n "$NON_TEST_ADDED" ]]; then
    # Case-insensitive (PASSWORD, ApiKey), `=` or `:` (YAML/JSON), quoted key tolerated
    # ("password": "…"). Obvious placeholders are let through so an example does not
    # block a commit: <angle-bracket>, REDACTED, CHANGEME, EXAMPLE, your-…, …-here,
    # xxxxxxxx. A line carrying `flight-rules: allow` is a reviewed, deliberate
    # exception — it is greppable, so it is also auditable.
    if printf '%s\n' "$NON_TEST_ADDED" \
        | LC_ALL=C grep -aiE '(password|passwd|secret|token|api_?key)["'"'"']?[[:space:]]*[=:][[:space:]]*["'"'"'][^"'"'"'$\{]{8,}' \
        | LC_ALL=C grep -av 'flight-rules: allow' \
        | LC_ALL=C grep -aqviE '<[^>]*>|redacted|changeme|example|placeholder|your[-_ ]|[-_ ]here["'"'"']|x{8,}|\*{8,}'; then
      FINDINGS="$FINDINGS\n  • Possible hardcoded credential (password/secret/token/api_key assigned to a string literal)"
    fi
  fi
}

# Every commit's repo, not only the first one's (#69): `git -C other commit -m a && git
# commit -m b` scanned `other` and never looked at the key staged here. Probed 2026-10-05
# on dev at 85df164. Then every repo the command visits (SCAN_ALSO, above). Deduplicated
# by toplevel, so one repo named two ways is scanned once.
#
# A target that cannot be resolved falls back to the cwd. A `cd "$(git rev-parse
# --show-toplevel)"` or `cd "$VAR"` reaches here unexpanded, so `git -C` on it resolves
# nothing — and that emptied the STAGED DIFF as well as the branch, silently skipping the
# scan. The branch half is backstopped by the ref gate and by being a guard, not a
# boundary; a leaked key is backstopped by nothing. So the scan falls back to the shell's
# own cwd, which is the repo being committed to in every realistic version of this.
# Deliberately NOT applied to the branch policy: falling back there would judge the wrong
# repo and deny legitimate work in the other direction.
SCANNED="|"; N_SCANNED=0; ALL_FINDINGS=""; LABELLED_FINDINGS=""; SCAN_FELL_BACK=0; READ_FAILS=""; SCAN_MERGING=0; MERGED_TREE=""
_n_targets=${#SCAN_DIRS[@]}
# Bounded, and closed when the bound is hit: a scan that runs past the hook's timeout is
# killed, and a killed hook lets the command through unchecked. Of the 949 commands in
# this machine's transcripts that mention a commit, none cds to more than 6 places
# (2026-10-05); each can add two entries here, so 24 leaves room.
MAX_SCAN_DIRS=24
if [[ ${#SCAN_ALSO[@]} -gt $MAX_SCAN_DIRS ]]; then
  deny "🔐 BLOCKED: this command commits and changes directory into ${#SCAN_ALSO[@]} places — more than the secret scan will check ($MAX_SCAN_DIRS).

Split it: run the commit in its own command, from the repo it belongs to."
  exit 0
fi
for _sd in "${SCAN_DIRS[@]}" "${SCAN_ALSO[@]}"; do
  SCAN_GIT=(git); [[ -n "$_sd" ]] && SCAN_GIT=(git -C "$_sd")
  _is_target=0; [[ $_n_targets -gt 0 ]] && _is_target=1; _n_targets=$((_n_targets-1))
  if ! "${SCAN_GIT[@]}" rev-parse --git-dir >/dev/null 2>&1; then
    SCAN_GIT=(git)
    # The note is about the COMMIT's target; a visited directory that resolves nowhere
    # adds nothing, the cwd is scanned anyway.
    [[ $_is_target -eq 1 ]] && SCAN_FELL_BACK=1
    # No repo at all, not even the cwd: nothing here to read. A commit aimed at a path
    # this hook cannot expand (`cd "$PROJECT" && git commit`), typed from outside every
    # repo, is not scanned by the guard — that repo's own git pre-commit hook scans it, if
    # it runs one. Denying it was weighed and dropped (owner's call, 2026-10-12): it is a
    # deliberate shape, and the guard assumes a competent developer, not an adversary.
    "${SCAN_GIT[@]}" rev-parse --git-dir >/dev/null 2>&1 || continue
  fi
  _top=$("${SCAN_GIT[@]}" rev-parse --show-toplevel 2>/dev/null)
  case "$SCANNED" in *"|$_top|"*) continue ;; esac
  SCANNED="$SCANNED$_top|"; N_SCANNED=$((N_SCANNED+1))
  FINDINGS=""; scan_repo
  [[ -n "$FINDINGS" ]] || continue
  ALL_FINDINGS="$ALL_FINDINGS$FINDINGS"
  LABELLED_FINDINGS="$LABELLED_FINDINGS\n  In ${_top:-$(pwd)}:$FINDINGS"
done
# Name the repo when more than one was scanned, or the agent cannot tell which to fix.
[[ $N_SCANNED -gt 1 ]] && ALL_FINDINGS="$LABELLED_FINDINGS"

if [[ -n "$READ_FAILS" ]]; then
  deny "🔐 BLOCKED: the secret scan could not read what is staged, so the scan stopped there:$READ_FAILS
${LABELLED_FINDINGS:+
In the repos it could read, it found:$(echo -e "$LABELLED_FINDINGS")
}
Fix the cause, then run the command again. Committing unscanned is the repo owner's
decision, not an agent's: stop and ask them."
  exit 0
fi

if [ -n "$ALL_FINDINGS" ]; then
SCAN_NOTE=""
# If the command named a target this hook could not resolve, say which repo was actually
# scanned. Without it the agent is told "a staged secret" with no file and no repo, for a
# commit aimed somewhere else, and has no way to act on it.
[[ "$SCAN_FELL_BACK" == "1" ]] && SCAN_NOTE="⚠️  The target repo in this command could not be resolved, so the scan below is of the CURRENT directory ($(pwd)), which may not be the repo you are committing to.

"
# Concluding a merge, "unstage" is the wrong advice: an unstaged file is committed as
# HEAD had it, so the merge records the other side as merged without its change, and a
# later merge never brings it back (0.27.0 release review).
WHAT_NOW="Remove these before committing. If this is a false positive, unstage and re-check."
[[ $SCAN_MERGING -eq 1 ]] && WHAT_NOW="Remove these before committing. This commit concludes a merge, so do not unstage
a file to get past this: the merge commit would keep HEAD's copy of it and drop the
incoming change, with nothing said. Edit the secret out of the file and stage it
again, or undo the whole merge with git merge --abort (which also drops what you
staged). A false positive is the repo owner's call: stop and ask them."
  deny "${SCAN_NOTE}🔐 BLOCKED: Possible secret detected in staged files:
$(echo -e "$ALL_FINDINGS")

${WHAT_NOW}"
  exit 0
fi

# ─────────────────────────────────────────────
# 3. COMMIT SUBJECT CHECK (#235)
# ─────────────────────────────────────────────
# An assistant's commit whose message is written in the command, and whose subject does
# not start with one of the project's change types (CHANGE_TYPES; change_types above) or
# ci:, is refused here: once it is on the branch, /pre-merge-check item 8 refuses the
# branch and the remedy is a history rewrite (15 feat subjects reached dev). Last, so
# the branch policy and the secret scan speak first: the catastrophe before the word. A
# person's commit is never stopped: git's commit-msg reminds them, and reads what this
# cannot see (-F, the editor, --amend).
#
# The subject is read by one pass of awk over the raw command (COMMAND, not NORM: NORM's
# option stripping is blind to quotes, and `"git -C"` inside a quoted string swallowed
# its closing quote — #235's /dg, run 2: R1), as a shell reads it: single-quoted,
# double-quoted (with \" and \\), $'...' and backtick words are stepped over whole, a
# $( ) is read as commands of its own, a $(( )) or (( )) as arithmetic when a )) closes
# it, else as a subshell in a subshell (run 3: AD1), and a heredoc's
# body (<<EOF, <<'EOF', <<-EOF) is skipped to its terminator — so a `git commit` named
# inside quoted text, a gh body or a file being written is not taken for one (run 1:
# Z1). A commit is read only where `git commit` is the command of its simple command:
# at the start, after ; & | ( ) or a newline, a { or } word, inside $( ) or backticks,
# behind if/then/else/elif/do/while/until/!/{ and VAR=value words (quoted values too),
# git's own options and redirections between git and commit stepped over (-C <dir> or
# -C<dir>, -c <k=v>, --git-dir and the other options that take a value, any other
# -word); a backslash-newline is a blank. Its words are walked to the first message option (-m, a short cluster holding m
# with none of C c F t S u before it, --message, --message=); --fixup or --squash
# anywhere means git writes the subject (fixup!/squash!), so there is none in the
# command. The value's first line that is not blank is the subject, as far as it is
# literal: a value that starts with a variable, a command substitution or a backtick, or
# whose literal head before one holds no blank or colon, is unreadable; `"$(cat <<EOF`
# gives its body's first line that is not blank (where the delimiter is unquoted, as far
# as its first $ or backtick); an empty value (`-m ""`) has no subject to judge, and git
# refuses it unless --allow-empty-message. Each commit is reported with the directory it
# is aimed at, as the scan followed it: each `cd`, `pushd` or `builtin cd` (its
# options, -- and redirections before the path stepped over; ending at the ) of a
# subshell), and the commit's own -C, relative to the one before; ~, $HOME and ${HOME}
# are expanded there, and the path is read whole, past the 256-character cap on other
# words (run 3: AD2). Any other variable, `cd -`, `pushd +N` or a `popd` makes the
# directory unknown. Not read: a commit
# run through another command (env, time, command, sudo, nohup, bash -c '...', eval, or
# a script fed to a shell through a heredoc), and text after an unclosed quote. One
# linear pass: the per-word string slicing it replaces took 8s on 114 KB and 31s on 228
# KB (run 1: Z3), and a hook killed by its timeout lets the command through. Output, one
# line per commit read: N (no message in the command), U (unreadable) or S, then a tab
# and the directory (empty for the shell's own, \001 in it where unknown), then for S a
# tab and the subject. Kept free of the single quote so it can sit in one here.
SUBJECT_SCAN='function cut(x) { return x == ";" || x == "&" || x == "|" || x == "\n" || x == "(" || x == ")" }
function endw(x) { return x == " " || x == "\t" || cut(x) || x == "<" || x == ">" }
function add(x) { if (LN < CAP) { L = L x; LN++ } }
function skipbl() {
  while (i <= n) {
    if (c[i] == " " || c[i] == "\t") i++
    else if (c[i] == "\\" && c[i+1] == "\n") i += 2
    else break
  }
}
function atend(stop) {
  if (i > n || cut(c[i]) || (stop != "" && c[i] == stop)) return 1
  if (c[i] == "#") { while (i <= n && c[i] != "\n") i++; return 1 }
  return 0
}
function nest(stop,   sL, sN, sQ, sC, sM) {
  sL = L; sN = LN; sQ = QUOTED; sC = CAP; sM = MSG
  scan(stop)
  L = sL; LN = sN; QUOTED = sQ; CAP = sC; MSG = sM
}
function catdoc(   k) {
  k = i; while (c[k] == " " || c[k] == "\t") k++
  if (c[k] c[k+1] c[k+2] != "cat") return 0
  k += 3; if (c[k] != " " && c[k] != "\t" && c[k] != "<") return 0
  while (c[k] == " " || c[k] == "\t") k++
  return c[k] c[k+1] == "<<" && c[k+2] != "<"
}
function isarith(k,   depth, last1) {
  depth = 0; last1 = 0
  while (k <= n) {
    if (c[k] == "\047") { k++; while (k <= n && c[k] != "\047") k++; k++; continue }
    if (c[k] == "\"") { k++; while (k <= n && c[k] != "\"") { if (c[k] == "\\") k++; k++ } k++; continue }
    if (c[k] == "\\") { k += 2; continue }
    if (c[k] == "(") depth++
    else if (c[k] == ")") { depth--; if (depth == 1) last1 = k; if (depth == 0) return last1 == k - 1 }
    k++
  }
  return 0
}
function isredir() { return c[i] == "<" || c[i] == ">" || (c[i] ~ /^[0-9]$/ && (c[i+1] == "<" || c[i+1] == ">")) }
function arith(   depth) {
  depth = 0
  while (i <= n) { if (c[i] == "(") depth++; else if (c[i] == ")") { depth--; if (depth == 0) { i++; return } } i++ }
}
function home(   p, h) { h = ENVIRON["HOME"]; for (p = 1; p <= length(h); p++) add(substr(h, p, 1)) }
function dollar(indq,   d, depth, mine, p) {
  d = c[i+1]
  if (d == "(" && c[i+2] == "(" && isarith(i + 1)) { i++; arith(); add("\001"); return }
  if (PATHW && (c[i+1] c[i+2] c[i+3] c[i+4] == "HOME" && c[i+5] !~ /^[A-Za-z0-9_]$/)) { i += 5; home(); return }
  if (PATHW && c[i+1] c[i+2] c[i+3] c[i+4] c[i+5] c[i+6] == "{HOME}") { i += 7; home(); return }
  if (d == "(") {
    i += 2; mine = 0
    if (MSG && LN == 0 && !CAPTURE && catdoc()) { mine = 1; CAPTURE = 1; HD = ""; HDQ = 0 }
    nest(")")
    if (!mine) { add("\001"); return }
    if (CAPTURE == 2 && !HDQ) { p = match(HD, /[$`]/); if (p) HD = substr(HD, 1, p - 1) "\001" }
    if (CAPTURE == 2) { for (p = 1; p <= length(HD); p++) add(substr(HD, p, 1)) }
    add("\n"); CAPTURE = 0; return
  }
  if (d == "{") {
    i += 2; depth = 1
    while (i <= n && depth > 0) { if (c[i] == "{") depth++; else if (c[i] == "}") depth--; i++ }
    add("\001"); return
  }
  if (d == "\047" && !indq) {
    i += 2; QUOTED = 1
    while (i <= n && c[i] != "\047") {
      if (c[i] == "\\") { if (c[i+1] == "n") add("\n"); else if (c[i+1] == "t") add("\t"); else add(c[i+1]); i += 2 }
      else { add(c[i]); i++ }
    }
    i++; return
  }
  if (d ~ /^[A-Za-z_]$/) { i++; while (c[i] ~ /^[A-Za-z0-9_]$/) i++; add("\001"); return }
  if (d ~ /^[0-9@*#?$!-]$/) { i += 2; add("\001"); return }
  add("$"); i++
}
function dq(stop,   d) {
  while (i <= n) {
    if (c[i] == "\"") { i++; return }
    if (c[i] == "\\") {
      d = c[i+1]
      if (d == "\n") { i += 2; continue }
      if (d == "\"" || d == "\\" || d == "$" || d == "`") { add(d); i += 2; continue }
      add("\\"); i++; continue
    }
    if (c[i] == "`") { i++; nest("`"); add("\001"); continue }
    if (c[i] == "$") { dollar(1); continue }
    add(c[i]); i++
  }
}
function word(stop) {
  L = ""; LN = 0; QUOTED = 0
  if (PATHW && c[i] == "~" && (c[i+1] == "/" || endw(c[i+1]) || i == n)) { i++; home() }
  while (i <= n) {
    if (endw(c[i]) || (stop != "" && c[i] == stop)) return
    if (c[i] == "`") { i++; QUOTED = 1; nest("`"); add("\001"); continue }
    if (c[i] == "\\") { if (c[i+1] == "\n") { i += 2; continue } QUOTED = 1; add(c[i+1]); i += 2; continue }
    if (c[i] == "\047") { QUOTED = 1; i++; while (i <= n && c[i] != "\047") { add(c[i]); i++ } i++; continue }
    if (c[i] == "\"") { QUOTED = 1; i++; dq(stop); continue }
    if (c[i] == "$") { dollar(0); continue }
    add(c[i]); i++
  }
}
function redir(stop,   strip) {
  if (c[i] == "<" && c[i+1] == "<" && c[i+2] == "<") { i += 3; skipbl(); if (!atend(stop)) word(stop); return }
  if (c[i] == "<" && c[i+1] == "<") {
    i += 2; strip = 0; if (c[i] == "-") { strip = 1; i++ }
    skipbl(); if (atend(stop)) return
    MSG = 0; word(stop)
    HN++; HQ_D[HN] = L; HQ_S[HN] = strip; HQ_Q[HN] = QUOTED
    return
  }
  i++; while (c[i] == "<" || c[i] == ">" || c[i] == "&" || c[i] == "|") i++
  if (c[i] == "(") return
  skipbl(); if (!atend(stop)) { MSG = 0; word(stop) }
}
function bodies(   k, d, s, m, j, q, ok, line) {
  for (k = 1; k <= HN; k++) {
    d = HQ_D[k]; s = HQ_S[k]; m = length(d)
    while (i <= n) {
      j = i; if (s) while (c[j] == "\t") j++
      ok = 1; for (q = 1; q <= m; q++) if (c[j+q-1] != substr(d, q, 1)) { ok = 0; break }
      if (ok && (j + m > n || c[j+m] == "\n")) { i = j + m + 1; break }
      if (CAPTURE == 1) {
        line = ""; q = j
        while (q <= n && c[q] != "\n" && length(line) < 4096) { line = line c[q]; q++ }
        if (line ~ /[^ \t]/) { HD = line; HDQ = HQ_Q[k]; CAPTURE = 2 }
      }
      while (i <= n && c[i] != "\n") i++
      i++
    }
  }
  HN = 0
}
function judge(v,   line, p, h) {
  while (match(v, /^[ \t]*\n/)) v = substr(v, RLENGTH + 1)
  p = index(v, "\n"); line = p ? substr(v, 1, p - 1) : v
  p = index(line, "\001")
  if (p) {
    line = substr(line, 1, p - 1); h = line; sub(/^[ \t]+/, "", h)
    return (h == "" || h !~ /[ \t:]/) ? "U" : "S\t" line
  }
  return line == "" ? "N" : "S\t" line
}
function value(stop) {
  skipbl(); if (atend(stop) || c[i] == "<" || c[i] == ">") return "N"
  MSG = 1; CAP = 4096; word(stop); MSG = 0; CAP = 256
  return judge(L)
}
function rel(b, p) { return (p ~ /^\// || b == "") ? p : b "/" p }
function pathword(stop,   sc) { sc = CAP; CAP = 4096; PATHW = 1; MSG = 0; word(stop); PATHW = 0; CAP = sc; return L }
function commit(stop, dir,   res, fix, k, pre, r) {
  res = ""; fix = 0
  while (1) {
    skipbl(); if (atend(stop)) break
    if (c[i] == "<" || c[i] == ">") { redir(stop); continue }
    if (res == "" && c[i] == "-") {
      if (c[i+1] c[i+2] c[i+3] c[i+4] c[i+5] c[i+6] c[i+7] c[i+8] c[i+9] == "-message=") { i += 10; res = value(stop); continue }
      if (c[i+1] c[i+2] c[i+3] c[i+4] c[i+5] c[i+6] c[i+7] c[i+8] == "-message" && (endw(c[i+9]) || i + 9 > n)) { i += 9; res = value(stop); continue }
      if (c[i+1] != "-") {
        k = i + 1; pre = ""
        while (c[k] ~ /^[A-Za-z]$/ && c[k] != "m") { pre = pre c[k]; k++ }
        if (c[k] == "m" && pre !~ /[CcFtSu]/) { i = k + 1; r = endw(c[i]) || i > n; if (r) res = value(stop); else { MSG = 1; CAP = 4096; word(stop); MSG = 0; CAP = 256; res = judge(L) } continue }
      }
    }
    MSG = 0; word(stop)
    if (L ~ /^--(fixup|squash)(=|$)/) fix = 1
  }
  if (fix || res == "") res = "N"
  print substr(res, 1, 1) "\t" dir (length(res) > 2 ? "\t" substr(res, 3) : "")
}
function command(stop,   t, dir, k, w) {
  while (1) {
    skipbl(); if (atend(stop)) return
    if (isredir()) { if (c[i] ~ /^[0-9]$/) i++; redir(stop); continue }
    MSG = 0; word(stop)
    if (!QUOTED && L ~ /^(if|then|else|elif|do|while|until|!|[{])$/) continue
    if (L ~ /^[A-Za-z_][A-Za-z0-9_]*=/) continue
    break
  }
  if (L == "builtin" && !QUOTED) { skipbl(); if (atend(stop)) return; MSG = 0; word(stop) }
  if (L == "popd" && !QUOTED) { CWD = "\001"; rest(stop); return }
  if ((L == "cd" || L == "pushd") && !QUOTED) {
    w = L; skipbl()
    while (!atend(stop)) {
      if (isredir()) { if (c[i] ~ /^[0-9]$/) i++; redir(stop); skipbl(); continue }
      if (c[i] == "-" && c[i+1] == "-" && (endw(c[i+2]) || i + 2 > n)) { i += 2; skipbl(); break }
      if (c[i] == "-" && c[i+1] ~ /^[LPe@]$/) { k = i + 1; while (c[k] ~ /^[LPe@]$/) k++; if (endw(c[k]) || k > n) { i = k; skipbl(); continue } }
      break
    }
    if (atend(stop)) { L = ""; LN = 0; PATHW = 1; home(); PATHW = 0; CWD = (w == "pushd") ? "\001" : L }
    else { t = pathword(stop); CWD = (t == "-" || t == "" || t ~ /^[+-]/) ? "\001" : rel(CWD, t) }
    rest(stop); return
  }
  if (L != "git" || QUOTED) { rest(stop); return }
  dir = CWD
  while (1) {
    skipbl(); if (atend(stop)) return
    if (isredir()) { if (c[i] ~ /^[0-9]$/) i++; redir(stop); continue }
    if (c[i] == "-" && c[i+1] == "C" && !endw(c[i+2]) && i + 2 <= n) { i += 2; t = pathword(stop); dir = (t == "") ? "\001" : rel(dir, t); continue }
    MSG = 0; word(stop)
    if (L == "-C") { skipbl(); if (atend(stop)) return; t = pathword(stop); dir = (t == "") ? "\001" : rel(dir, t); continue }
    if (L == "-c" || L ~ /^--(git-dir|work-tree|namespace|exec-path|super-prefix|config-env|attr-source)$/) { skipbl(); if (atend(stop)) return; MSG = 0; word(stop); continue }
    if (L ~ /^-/) continue
    break
  }
  if (L != "commit" || QUOTED) { rest(stop); return }
  commit(stop, dir)
}
function rest(stop) {
  while (1) {
    skipbl(); if (atend(stop)) return
    if (c[i] == "<" || c[i] == ">") { redir(stop); continue }
    MSG = 0; word(stop)
  }
}
function scan(stop,   at, cwd) {
  at = 1; cwd = CWD
  while (i <= n) {
    if (stop != "" && c[i] == stop) { i++; CWD = cwd; return }
    if (c[i] == " " || c[i] == "\t") { i++; continue }
    if (c[i] == "\\" && c[i+1] == "\n") { i += 2; continue }
    if (c[i] == "\n") { i++; bodies(); at = 1; continue }
    if (c[i] == ";" || c[i] == "&" || c[i] == "|" || c[i] == ")") { i++; at = 1; continue }
    if (c[i] == "(" && c[i+1] == "(" && isarith(i)) { arith(); at = 0; continue }
    if (c[i] == "(") { i++; scan(")"); at = 0; continue }
    if (c[i] == "#") { while (i <= n && c[i] != "\n") i++; continue }
    if ((c[i] == "{" || c[i] == "}") && (i == n || c[i+1] == " " || c[i+1] == "\t" || c[i+1] == "\n" || c[i+1] == ";")) { i++; at = 1; continue }
    if (at) { command(stop); at = 0; continue }
    rest(stop)
  }
}
{ k = split($0, t, ""); for (j = 1; j <= k; j++) c[++n] = t[j]; c[++n] = "\n" }
END { CAP = 256; i = 1; scan("") }'
# A scan that could not run fails loud (engineering-principles.md §2): read as "nothing
# found", it would let every subject through.
scan_failed() {
  deny "⛔ BLOCKED: the commit subject check could not read this command — awk exited $SCAN_RC — so the commit is refused rather than let through unchecked.

Nothing was committed. Check that awk runs here (the secret scan needs it too), then run the command again. A person who means this commit runs it themselves: this guard reads only an assistant's commands."
  exit 0
}
# CHANGE_TYPES=off is the owner's "no naming rule anywhere" (D35 a): the scan does not
# run at all, so not even its own failure stops a commit (#235's /dg, run 3: AD3). Read
# from the project's conf, which its worktrees carry as committed. Otherwise a scan
# that cannot run is a refusal, a commit aimed at another repository included: until
# the scan has read the command, the guard cannot tell where a commit is aimed.
case "$(read_conf CHANGE_TYPES "${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || echo .)}/.flight-rules/conf")" in
  off|none) exit 0 ;;
esac
SCAN_RC=0
SUBJ_RECS=$(printf '%s\n' "$COMMAND" | LC_ALL=C awk "$SUBJECT_SCAN") || { SCAN_RC=$?; scan_failed; }
# Which list judges them, from the commits the scan read and nothing else (run 2: R4a —
# the quote-blind segment loop let a `git -C "$d" commit` named in a heredoc body turn
# the check off for the real commit). Each is resolved where it is aimed. One aimed at
# another repository, at a directory the guard cannot resolve, at a repository
# concluding a merge, or two aimed at worktrees whose confs set different lists, and the
# check stands down for the whole command: the records do not say which subject is
# whose. commit-msg and item 8 read those. PROTECTED_BRANCHES=off is no worktree
# workflow, not no commit words, so it is not consulted here.
SUBJ_N=0; SUBJ_SKIP=0; SUBJ_CT=""
while IFS= read -r _rec; do
  [ -n "$_rec" ] || continue
  _rest=${_rec#?$'\t'}; _dir=${_rest%%$'\t'*}
  case "$_dir" in *$'\001'*) SUBJ_SKIP=1; break ;; esac
  resolve_target "$_dir"
  if [[ $IN_THIS_PROJECT -eq 0 || -z "$TARGET_ROOT" || $MERGE_IN_PROGRESS -eq 1 ]]; then SUBJ_SKIP=1; break; fi
  SUBJ_N=$((SUBJ_N+1))
  if [[ $SUBJ_N -eq 1 ]]; then SUBJ_CT=$CT_RAW
  elif [[ "$CT_RAW" != "$SUBJ_CT" ]]; then SUBJ_SKIP=1; break; fi
done <<<"$SUBJ_RECS"
[[ $SUBJ_N -gt 0 && $SUBJ_SKIP -eq 0 ]] || exit 0
# judge_subjects: 0 with BAD_SUBJ, the first subject SUBJECT_OK_RE refuses; 1 when there
# is none. UNREADABLE is 1 if a message could not be read, MSG_SEEN 1 if any is there.
judge_subjects() {
  local rec rest subj
  BAD_SUBJ=""; UNREADABLE=0; MSG_SEEN=0
  while IFS= read -r rec; do
    rest=${rec#?$'\t'}
    case "$rec" in
      U*) MSG_SEEN=1; UNREADABLE=1 ;;
      S*) MSG_SEEN=1; subj=${rest#*$'\t'}
          [[ "$subj" =~ $SUBJECT_OK_RE || -n "$BAD_SUBJ" ]] || BAD_SUBJ=$subj ;;
    esac
  done <<<"$SUBJ_RECS"
  [ -n "$BAD_SUBJ" ]
}
if ! change_types "$SUBJ_CT"; then
  # The list cannot be read, so no subject can be judged: a commit that carries its
  # message is stopped, naming the value, never checked against a guess (owner, D37 a).
  SUBJECT_OK_RE='^'                       # every subject passes: only MSG_SEEN is wanted
  judge_subjects
  if [[ $MSG_SEEN -eq 1 ]]; then
    deny "⛔ BLOCKED: CHANGE_TYPES in $CONF_NAME holds what is not a change type: $CT_BAD. A change type is a word of lowercase letters, digits and hyphens that starts with a letter (CHANGE_TYPES=feature fix feat; or off, alone), so this commit's subject cannot be checked until the value is fixed.

Nothing was committed. Tell the project owner what is wrong with the value; fixing it is their call — do not edit it yourself to get past this block.

A person who means this commit runs it themselves: this guard reads only an assistant's commands, and git's commit-msg hook warns them of the value and stops nothing."
    exit 0
  fi
elif [[ $CT_OFF -eq 0 ]]; then
  # The pattern is commit-msg's, byte for byte (merge-gate.test.sh compares).
  SUBJECT_TYPES="$CT_WORDS ci"
  SUBJECT_OK_RE="^((${SUBJECT_TYPES// /|})(\\([^()]+\\))?!?:|Merge ((remote-tracking )?branch(es)? '|tags? '|commits? '|pull request #|[^ ]*[/:][^ ]*( into [^ ]+)?$)|Revert \"|Reapply \"|(fixup|squash|amend)! )"
  _words=""; for _w in $SUBJECT_TYPES; do _words="$_words  $_w:"; done
  if judge_subjects; then
    _hint=""
    case "$BAD_SUBJ" in feat:*|feat\(*|feat!*)
      case " $CT_WORDS " in *" feature "*) case " $CT_WORDS " in *" feat "*) ;; *) _hint=" For feat, write feature." ;; esac ;; esac ;;
    esac
    deny "⛔ BLOCKED: this commit's subject starts \"${BAD_SUBJ:0:60}\", and a subject here starts with one of:
$_words
A scope and a ! may sit between the word and its colon: fix(hooks):  refactor(hooks)!:  — the ! marks a change that those who use the project must act on when they take it.$_hint

Nothing was committed. Run the command again with the subject's first word changed to the one that fits the change.

It is refused now because, once the commit is on the branch, renaming it means rewriting the branch: /pre-merge-check item 8 refuses a branch that carries it.

A person who means this subject runs the commit themselves: this guard reads only an assistant's commands, and git's commit-msg hook reminds them and stops nothing. If this project uses another word, the project owner can add it to CHANGE_TYPES in $CONF_NAME. That is the owner's call — do not add it yourself to get past this block; ask."
    exit 0
  elif [[ $UNREADABLE -eq 1 ]]; then
    deny "⛔ BLOCKED: this commit's message is in the command, but its first line is not written out there — it starts with a variable or a command substitution — so the guard cannot read the subject's first word, which must be one of:
$_words

Nothing was committed. Write the first line out — git commit -m \"<type>: <what changed>\" -m \"\$BODY\" — or put the message in a file and commit with -F <file>: git's commit-msg hook reads that one.

A person runs the commit themselves if they mean it as written: this guard reads only an assistant's commands. If this project uses another word, the project owner can add it to CHANGE_TYPES in $CONF_NAME. That is the owner's call — do not add it yourself to get past this block; ask."
    exit 0
  fi
fi
exit 0
