#!/usr/bin/env bash
# flight-rules doctor — is the enforcement actually installed, or does it just look
# installed? Every check here is a state that has silently failed at least once:
# a hook tracked without its executable bit, hooksPath pointing at a directory that
# no longer exists, merge.ff left at git's default so a fast-forward skips the gate,
# a conf key misspelled so the hook falls back to its default without a word, a
# local copy of the guard running beside the plugin's.
#
# Usage: hooks/flight-rules-doctor.sh [--problems-only]
#   Prints one line per check (✅ / ⚠️ / ❌). Exit 1 if any ❌. --problems-only
#   suppresses the ✅ lines (what session-start.sh uses, so a healthy repo is silent).
#
# Run from anywhere inside the repo. Reads the same conf the hooks read.

set -uo pipefail
# An exported CDPATH holding `.` makes cd print where it went, so a $(cd … && pwd -P)
# came back as two lines and named no directory: the guard's project comparison never
# matched and its branch policy was off (third fix review). Nothing here wants it.
unset CDPATH
QUIET=0; [[ "${1:-}" == "--problems-only" ]] && QUIET=1
FAIL=0; WARN=0
ok()   { [[ $QUIET -eq 1 ]] || printf '  ✅ %s\n' "$1"; }
warn() { WARN=$((WARN+1)); printf '  ⚠️  %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  ❌ %s\n' "$1"; }
# shq <s>: <s> quoted for a shell to paste, bare when it is plain, else in '…' with each
# ' written '\''. Not printf %q: macOS bash 3.2's splits a multibyte character and
# leaves a raw byte, so `fix/ü-ß` printed as invalid UTF-8 (fix review, 2026-10-24).
# Nor sed: BSD sed stops on bytes that are not UTF-8 and printed '' (fourth review).
# Leading = and ~ are quoted too: zsh expands both. The letters are spelled out: a
# range like A-Z follows the locale's collation. Kept verbatim in step across
# post-merge, install.sh, flight-rules-doctor.sh, session-start.sh, the agent guard
# and the ref gate (tested).
shq() {
  local q="'\\''"
  case "$1" in
    ''|=*|'~'*|*[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/@+,:-]*) printf "'%s'" "${1//\'/$q}" ;;
    *) printf '%s' "$1" ;;
  esac
}

GIT_HOOKS_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/git"   # the copies shipped beside this script
SRC_VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
  "$(dirname "${BASH_SOURCE[0]}")/../.claude-plugin/plugin.json" 2>/dev/null | head -1)
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { bad "not inside a git repository"; exit 1; }
cd "$ROOT" || exit 1
# The conf the hooks read: .flight-rules/conf, or .ai/flight-rules.conf, its place before
# 0.29.0, where the new one is absent (#153). Set here, before any line names it: the
# update hint below named the new path in a project on the old one, and following it
# made a one-line conf that hid the whole old one (0.29.0 release review, D4).
CONF=".flight-rules/conf"; [[ ! -f "$CONF" && -f .ai/flight-rules.conf ]] && CONF=".ai/flight-rules.conf"
# read_conf <key> <file>: pre-commit-check.sh's, verbatim (flight-rules-doctor.test.sh
# compares), so a value reads here as the hooks read it. Three sed parsers of this
# script's own took `off  # trunk only` and 'off' for patterns, and printed a ✅ about a
# note gate beside the ⚠️ that said protection was off (#127).
read_conf() {
  local key="$1" file="$2"
  [ -r "$file" ] || return 1
  sed -n -E "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*(.*)$/\1/p" "$file" \
    | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/' \
    | tail -1
}

# Which flight-rules release shipped this exact file? Searches the plugin cache and
# prints the version directory's name, or nothing. The same function sits in
# hooks/git/install.sh, which repairs what this one reports; keep them in step.
release_of() {
  local f="$1" c found=""
  for c in "${HOME:-}"/.claude/plugins/cache/*/flight-rules/*/hooks/git/"$(basename "$f")"; do
    [[ -f "$c" ]] || continue
    cmp -s "$f" "$c" && found="$found$(basename "$(cd "$(dirname "$c")/../.." && pwd)")
"
  done
  [[ -n "$found" ]] || return 1
  # A hook unchanged across releases matches several; the newest is the honest answer
  # (AppliHawk's pre-merge-commit was 0.20.1's, 0.21.1's and 0.22.0's at once). Only
  # dotted-numeric names are ordered — a sha or "latest" as a directory name is not a
  # number and must not sort as the largest one.
  local best; best=$(printf '%s' "$found" | grep -E '^[0-9]+(\.[0-9]+)+$' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)
  if [[ -n "$best" ]]; then printf '%s' "$best"; else printf '%s' "$found" | head -1; fi
}

# newer_than <a> <b>: a is a later release than b. Both dotted-numeric, or no answer
# (false): a sha or "latest" as a cache directory, or a source with no plugin.json,
# orders nothing, and the copy is reported behind as before. install.sh's, verbatim.
newer_than() {
    printf '%s\n%s\n' "$1" "$2" | grep -cE '^[0-9]+(\.[0-9]+)+$' | grep -qx 2 || return 1
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$1" ]
}

# A hook that is present, executable and EMPTY passes every other check here while
# enforcing nothing. doctor already content-checks the agent guard (for a pre-conf copy);
# these are the same idea for the seven git hooks — one string each that a real copy must
# contain. It is a grep, so a determined edit defeats it; it catches the stub, the
# truncated copy and the wrong-file-name, which is what actually happens.
hook_marker() {
  case "$1" in
    pre-merge-commit)       printf 'PR_ONLY' ;;
    commit-msg)             printf 'pre-merge-check' ;;
    pre-rebase)             printf 'PR_ONLY' ;;
    post-merge)             printf 'post-merge-note' ;;
    reference-transaction)  printf 'PR_ONLY' ;;   # not is-ancestor, a common idiom (#97 review)
    pre-commit)             printf 'PRIVATE KEY' ;;
    pre-push)               printf 'pre-push.local' ;;
    # Not a hook: tells flight-rules' install.sh from a project's own — a heuristic,
    # like the rest. The phrase is in the header comment of every revision since it was
    # added (7b7f968, 2026-07-19). merge.ff and core.hooksPath would not do: every
    # flight-rules project is told to set both, so its own installer would match (second
    # review, 2026-10-21). install.sh's hook_marker holds the same table; keep them in
    # step (install.test.sh compares them).
    install.sh)             printf 'committed git hooks into git' ;;
    # The file six hooks source, and the pass-throughs (#111).
    flight-rules-chain.sh)  printf 'flight-rules.projectHooks' ;;
    applypatch-msg|pre-applypatch|post-applypatch|prepare-commit-msg|post-commit|post-checkout|post-rewrite|pre-auto-gc)
                            printf 'flight-rules pass-through' ;;
    *)                      printf 'flight-rules' ;;
  esac
}

# ── 1. Git hooks: path set, directory present, every bare-named hook executable ──
# What flight-rules ships beside the seven (#111): the file six of them source, which
# runs the project's own hook of the same name, and the pass-throughs.
CHAIN=flight-rules-chain.sh
PASSTHRU='applypatch-msg pre-applypatch post-applypatch prepare-commit-msg post-commit post-checkout post-rewrite pre-auto-gc'
# ours_folder <dir>: install.sh's, kept in step — flight-rules' folder is .flight-rules/hooks
# or .ai/hooks, or holds one of flight-rules' hooks (not pre-commit) or its chain file, by
# its marker, or holds nothing git would run.
ours_folder() {
  local d="$1" r c f
  [[ -d "$d" ]] || return 0
  r=$(cd -P "$d" && pwd -P)
  for c in .flight-rules/hooks .ai/hooks; do
    [[ -d "$ROOT/$c" && "$r" == "$(cd -P "$ROOT/$c" && pwd -P)" ]] && return 0
  done
  for c in pre-merge-commit pre-rebase reference-transaction post-merge commit-msg pre-push "$CHAIN"; do
    grep -qF "$(hook_marker "$c")" "$d/$c" 2>/dev/null && return 0
  done
  for f in "$d"/*; do
    [[ -f "$f" && -x "$f" && "$f" != *.sample ]] && return 1
  done
  return 0
}
# A local core.hooksPath on a folder that is not flight-rules': a hook manager's own
# install step sets it (husky's, on every npm install, probed 2026-11-25) — on a fresh
# clone too, before flight-rules' install ever ran there, so the ❌ does not say "after
# the install" (#111 review, V19) — or it is the project's own folder flight-rules has
# not been put in front of yet (#97's .githooks).
# One ❌ with the command, in place of a ❌ per hook calling the folder's hooks stale
# copies with a cp into it (seven of them, probed with husky 9.1.7). It needed
# flight-rules' hooks committed beside it once: without them, a project's own .githooks
# got a cp per hook into it and an update line that wrote nothing (#111 review, V4).
displaced() {
  local c
  [[ -n "$(git config --local core.hooksPath 2>/dev/null)" ]] || return 1
  _frd=""
  for c in .flight-rules/hooks .ai/hooks; do [[ -f "$ROOT/$c/pre-merge-commit" ]] && { _frd=$c; break; }; done
  ! ours_folder "$HOOKS_DIR"
}
# --path: git expands a leading ~ in this value. Read raw, ~/x was joined to the repo
# root and a working gate reported as "does not exist".
HOOKS_PATH=$(git config --path core.hooksPath 2>/dev/null || true)
if [[ -z "$HOOKS_PATH" ]]; then
  # A fresh plugin install lands here, and the bare "hooks/git/install.sh" this used to
  # print named a path inside the plugin that the user had no way to find (2026-10-13).
  # With the plugin's own copy beside this script, print the command that installs.
  # A clone of a project that already committed its hooks needs them wired, not
  # replaced: --from would overwrite hooks the project adapted (pre-review, 2026-10-13).
  # The PLUGIN's install.sh does it, never the repo's own copy — a cloned repo can
  # commit any script under that name, and this line is on the user's screen in
  # flight-rules' voice (security review, 2026-10-13). core.hooksPath and merge.ff are
  # per-clone config.
  # .ai/hooks is where a project committed its copies before 0.29.0: install.sh wires
  # those where the new folder is not there, so the lines below name them (#153).
  _hd=.flight-rules/hooks; [[ ! -d "$ROOT/$_hd" && -d "$ROOT/.ai/hooks" ]] && _hd=.ai/hooks
  if [[ -f "$ROOT/$_hd/pre-merge-commit" && -f "$GIT_HOOKS_SRC/install.sh" ]]; then
    # install.sh refuses a set missing any of the seven (a 0.22.0 one has no pre-commit),
    # so name the copy first rather than print a command that fails (fix review).
    _cp=""
    for h in pre-merge-commit commit-msg pre-rebase post-merge reference-transaction pre-commit pre-push; do
      [[ -f "$ROOT/$_hd/$h" ]] || _cp="$_cp$(printf 'cp %s %s/ && ' "$(shq "$GIT_HOOKS_SRC/$h")" "$(shq "$ROOT/$_hd")")"
    done
    [[ -n "$_cp" ]] && _cp_note=" Commit the hooks it copies in, so the next clone has them."
    bad "$(printf 'core.hooksPath is not set — this clone is not running the hooks committed in %s/. To wire them up: %sbash %s   (git config is per clone; it also sets merge.ff false.%s Those hooks then run on your git commands — in a repo you do not trust, read them first)' "$_hd" "$_cp" "$(shq "$GIT_HOOKS_SRC/install.sh")" "${_cp_note:-}")"
  elif [[ -f "$GIT_HOOKS_SRC/install.sh" ]]; then
    # Into $_hd, the folder install.sh uses: an .ai/hooks/ holding no git hooks drew
    # .flight-rules/hooks/ here while the command installed into .ai/hooks (V16).
    bad "$(printf 'core.hooksPath is not set — the git hooks are not installed. To install them into %s/: bash %s --from %s   (it also sets merge.ff false; then commit %s/)' "$_hd" "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")" "$_hd")"
  else
    bad "core.hooksPath is not set — the merge gate is not installed (flight-rules' hooks/git/install.sh, or: git config core.hooksPath <dir>)"
  fi
elif HOOKS_DIR="$HOOKS_PATH"; [[ "$HOOKS_DIR" = /* ]] || HOOKS_DIR="$ROOT/$HOOKS_DIR"; displaced && [[ -z "$_frd" ]]; then
  # Not committed yet: install.sh needs --from to put them in .flight-rules/hooks.
  if [[ -f "$GIT_HOOKS_SRC/install.sh" ]]; then
    bad "$(printf 'core.hooksPath=%s holds hooks that are not flight-rules'"'"', so none of flight-rules'"'"' run here — not the merge gate, not the secret scan. To put flight-rules'"'"' in front of them, in .flight-rules/hooks, and run those after its own checks: bash %s --from %s   (then commit .flight-rules/hooks)' "$HOOKS_PATH" "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")")"
  else
    bad "core.hooksPath=$HOOKS_PATH holds hooks that are not flight-rules', so none of flight-rules' run here — flight-rules' hooks/git/install.sh --from <that folder> puts them in front"
  fi
elif displaced; then
  # The command copies in each file the install needs that is missing — the chain file,
  # a hook, a pass-through, install.sh — and replaces install.sh only where it is an
  # older release's copy byte for byte: the setup line below runs the folder's copy, and
  # 0.29.0's left core.hooksPath to the manager (G4). Nothing else there is touched:
  # --from made it a full install, which overwrote an adapted hook as "synced" (fix
  # review run 3, X4), and copying install.sh over any flight-rules copy that differed
  # overwrote an adapted or newer one (run 4, Z1). Nothing is copied through a link
  # (Z5). With install.sh alone copied in, a folder missing the chain file too failed
  # the install it printed (Z2). The plugin's install.sh runs, never the folder's.
  _cpl=""; _new=""; _left=""
  if [[ -f "$GIT_HOOKS_SRC/install.sh" && ! -L "$ROOT/$_frd" ]]; then
    for f in "$CHAIN" pre-merge-commit commit-msg pre-rebase post-merge reference-transaction pre-commit pre-push $PASSTHRU install.sh; do
      [[ -f "$GIT_HOOKS_SRC/$f" ]] || continue
      _d="$ROOT/$_frd/$f"
      if [[ ! -e "$_d" && ! -L "$_d" ]]; then :
      elif [[ "$f" = install.sh && ! -L "$_d" ]] && _ver=$(release_of "$_d") && newer_than "$SRC_VERSION" "$_ver"; then :
      else
        if [[ "$f" = install.sh ]] && ! cmp -s "$_d" "$GIT_HOOKS_SRC/install.sh"; then
          _left=" $_frd/install.sh differs from $(shq "$GIT_HOOKS_SRC/install.sh") and is left as it is (adapted, newer, or your project's own): the setup line runs that copy, so compare the two."
        fi
        continue
      fi
      _new="$_new $f"
    done
  fi
  # One cp from the plugin's folder: a 0.29.0 folder lacks the chain file and the eight
  # pass-throughs, and a cp per file with both paths in full ran to ten lines.
  [[ -z "$_new" ]] || _cpl="(cd $(shq "$GIT_HOOKS_SRC") && cp$_new $(shq "$ROOT/$_frd/")) && "
  _icmd="${_cpl}bash $(shq "$GIT_HOOKS_SRC/install.sh")"; _nofr=""
  [[ -z "$_new" ]] || _nofr=" (the first command copies$_new into $_frd first; commit them)"
  _nofr="$_nofr$_left"
  bad "$(printf 'core.hooksPath=%s is not flight-rules'"'"' folder, so none of flight-rules'"'"' hooks run here — not the merge gate, not the secret scan. A hook manager'"'"'s own install step sets it (husky'"'"'s, on every npm install). To run both, flight-rules'"'"' hooks first and that folder'"'"'s after them: %s   — then add bash %s after the manager'"'"'s step in your project'"'"'s own setup script, so the next run of it does not undo this%s' "$HOOKS_PATH" "$_icmd" "$(shq "$_frd/install.sh")" "$_nofr")"
else
  # The folder moved in 0.29.0, and git config is per clone: a clone that pulls the move
  # still names the old one (#153). Read as written — `./.ai/hooks`, `.ai/hooks/` — and
  # whether or not the old folder is still there: a stray file keeping it alive, or half
  # the hooks left in it, drew one `cp … .ai/hooks/` per hook, back into the folder the
  # project left (0.29.0 release review, D3).
  # The pattern in a variable: bash 3.2 keeps the backslash of `\/` in the replacement.
  _old_named=""; _old_run=""; _hp="${HOOKS_DIR%/}"; _dot='/./'; _hp="${_hp//"$_dot"//}"
  if [[ "$_hp" == "$ROOT/.ai/hooks" ]]; then
    for h in pre-merge-commit commit-msg pre-rebase post-merge reference-transaction pre-commit pre-push; do
      [[ -f "$ROOT/.flight-rules/hooks/$h" ]] && { _old_named=1; break; }
    done
  fi
  # core.hooksPath is one setting for a clone and every worktree of it, and a relative
  # value resolves in each. Judged from this checkout alone, the command below, followed
  # in a worktree holding the unmerged copy, left the main checkout running no hooks: a
  # staged AWS key committed with exit 0 (0.29.0 release review, second pass, V1). Judged
  # from the checkouts alone, it was printed in a single checkout on the branch that
  # holds the move, and a switch to the integration branch, which lacks it, ran none;
  # with the setting changed, a worktree on a branch cut before the move ran none and
  # nothing said so (third pass, W1). So every checkout and the local integration branch
  # are judged by one test, and what would lose its hooks is named. A bare entry runs no
  # hooks, and a worktree whose folder is gone is not there to run any.
  # would_lose <dir|ref> <place>: <place> holds one of the seven in .ai/hooks/ and none in
  # .flight-rules/hooks/. One with neither folder (an orphan docs branch) loses nothing.
  would_lose() {
    local h old=""
    for h in pre-merge-commit commit-msg pre-rebase post-merge reference-transaction pre-commit pre-push; do
      if [[ "$1" == ref ]]; then
        git cat-file -e "$2:.flight-rules/hooks/$h" 2>/dev/null && return 1
        [[ -z "$old" ]] && git cat-file -e "$2:.ai/hooks/$h" 2>/dev/null && old=1
      else
        [[ -f "$2/.flight-rules/hooks/$h" ]] && return 1
        [[ -f "$2/.ai/hooks/$h" ]] && old=1
      fi
    done
    [[ -n "$old" ]]
  }
  _int=$(read_conf INTEGRATION_BRANCH "$CONF"); _int="${_int:-main}"
  # lagging: _lacking, the checkouts that would lose their hooks (or why they could not be
  # read), one per line in _lacking_l, and _int_lacks, set when the local integration
  # branch would; absent, skipped.
  lagging() {
    local _wl _p
    _lacking=""; _lacking_l=""; _int_lacks=""
    if _wl=$(git worktree list --porcelain 2>/dev/null \
        | awk '/^worktree /{ if (p != "") print p; p = substr($0, 10); next } /^bare$/{ p = "" } END { if (p != "") print p }'); then
      while IFS= read -r _p; do
        [[ -n "$_p" && -d "$_p" ]] || continue
        would_lose dir "$_p" || continue
        _lacking="$_lacking${_lacking:+, }$_p"; _lacking_l="$_lacking_l$_p
"
      done <<<"$_wl"
    else
      _lacking="(the other checkouts: git worktree list failed, so they could not be checked)"
    fi
    git rev-parse -q --verify "refs/heads/$_int" >/dev/null 2>&1 \
      && would_lose ref "refs/heads/$_int" && _int_lacks=1
    return 0
  }
  _lacking=""; _int_lacks=""
  [[ -n "$_old_named" ]] && lagging
  # How the move reaches a branch, and what runs the hooks meanwhile: written once, for
  # every message below. A merge or pull command printed for another branch or checkout
  # was wrong where the local integration branch lagged origin's, and on a branch that
  # moves only by PR, where the hooks refuse the merge (0.29.0 release review, fourth
  # pass, X1/X2); the doctor names the fault and the kinds of route, not a command.
  _route="The move reaches a branch by that branch's usual route: a pull where origin has it, a merge of $_int on a work branch, its PR where the branch moves only by PR, and $_int itself, where neither it nor origin has the move, by the merge or PR of the branch that carries it"
  _meantime="Until then, git config core.hooksPath .ai/hooks runs the old folder's hooks; it is one setting for the whole clone, and a checkout that has already removed .ai/hooks/ runs no hooks under it until it is changed back"
  _named="$_lacking${_int_lacks:+${_lacking:+, }the local integration branch $_int}"
  _wait="core.hooksPath is one setting for every checkout of this clone, and these have no copy in .flight-rules/hooks/ yet: $_named. Changed now, git runs no hooks in them. Change it once each has the copy; this line then prints the command. $_route; a checkout on a branch that moves only by PR can instead be switched to a branch that has the copy"
  if [[ -n "$_old_named" ]]; then
    if [[ -d "$HOOKS_DIR" ]]; then
      if [[ -n "$_named" ]]; then
        bad "core.hooksPath=$HOOKS_PATH, the folder before 0.29.0, and this checkout has the moved hooks in .flight-rules/hooks/ — git runs the old folder's, so leave it there for now: $_wait"
      else
        bad "core.hooksPath=$HOOKS_PATH, the folder before 0.29.0, but the hooks moved to .flight-rules/hooks/ — git runs whatever is left in the old one. To run the moved ones: git config core.hooksPath .flight-rules/hooks"
      fi
      # The copies checked below are the old folder's, which git runs: checked in the
      # new one, a stub left in the old passed as installed (R1, #160).
      _old_run=1
    else
      if [[ -n "$_named" ]]; then
        bad "core.hooksPath=$HOOKS_PATH but that directory does not exist here — git runs NO hooks in this checkout, whose hooks moved to .flight-rules/hooks/. Yet $_wait"
      else
        bad "core.hooksPath=$HOOKS_PATH but that directory does not exist — git runs NO hooks — the hooks moved to .flight-rules/hooks/: git config core.hooksPath .flight-rules/hooks"
      fi
      # The copies checked below are the moved ones, which run once the line above is.
      HOOKS_PATH=.flight-rules/hooks; HOOKS_DIR="$ROOT/.flight-rules/hooks"
    fi
  fi
  if [[ ! -d "$HOOKS_DIR" ]]; then
    # The setting changed once every checkout had the copy, then a branch cut before the
    # move checked out: it has only the old folder, so git runs no hooks there (V1). Where
    # the local integration branch lacks the move too, that is said (W1); a pull or merge
    # is not printed, since which one fits depends on the branch and on origin, which the
    # doctor does not read (fourth pass, X1/X2). The .ai/hooks setting offered meanwhile
    # is the whole clone's, so the message says what it costs a checkout past step 3.
    if [[ "$_hp" == "$ROOT/.flight-rules/hooks" && -d "$ROOT/.ai/hooks" ]]; then
      _fix=""
      if git rev-parse -q --verify "refs/heads/$_int" >/dev/null 2>&1 && would_lose ref "refs/heads/$_int"; then
        _fix="The move is not in the local $_int either. "
      fi
      bad "core.hooksPath=$HOOKS_PATH but that directory does not exist in this checkout — this branch predates the hooks' move from .ai/hooks/, so git runs NO hooks here. $_fix$_route. $_meantime"
    else
      bad "core.hooksPath=$HOOKS_PATH but that directory does not exist — git runs NO hooks"
    fi
  else
    # The setting on the new folder, and this checkout has it: a worktree on a branch cut
    # before the move, or an integration branch without it, runs no hooks, and only a
    # doctor run there said so (W1). A value that is not relative resolves to this
    # checkout's folder everywhere, so nothing else is read. No merge is printed for the
    # integration branch or another checkout (fourth pass, X1/X2), and a ✅ on the setting
    # follows only when nothing lags: beside a ❌ on it, it was a second verdict (X3).
    if [[ "$_hp" == "$ROOT/.flight-rules/hooks" && "$HOOKS_PATH" != /* ]]; then
      lagging
      if [[ -n "$_int_lacks" ]]; then
        bad "core.hooksPath=$HOOKS_PATH, but the local integration branch, $_int, has no copy in .flight-rules/hooks/ — git runs NO hooks in a checkout of it. $_route"
      fi
      if [[ -n "$_lacking" && -z "$_lacking_l" ]]; then
        warn "core.hooksPath is one setting for every checkout of this clone, and $_lacking"
      else
        while IFS= read -r _w; do
          [[ -n "$_w" ]] || continue
          bad "core.hooksPath=$HOOKS_PATH is one setting for every checkout of this clone, and $_w has no copy in .flight-rules/hooks/ — git runs NO hooks there. $_route. $_meantime"
        done <<<"$_lacking_l"
      fi
    fi
    # Not where the other checkouts could not be read either: unknown is not healthy (Y4).
    [[ -n "$_old_named$_int_lacks$_lacking" ]] || ok "core.hooksPath=$HOOKS_PATH"
    for h in pre-merge-commit commit-msg pre-rebase post-merge reference-transaction pre-commit pre-push; do
      if [[ ! -f "$HOOKS_DIR/$h" ]]; then
        # A plugin upgrade cannot copy git hooks into a project, so a hook added in a
        # release (pre-commit, 0.23.0) arrives as this line; say where to copy it from.
        # A flight-rules-doctor.sh copied in by hand has no git/ beside it to copy from.
        # Not one gone from the folder before 0.29.0, the moved set beside it: the move's
        # ❌ covers it, and a cp would put it back in the folder left (D3, R1).
        if [[ -n "$_old_run" ]]; then
          :
        elif [[ -f "$GIT_HOOKS_SRC/$h" ]]; then
          # Where to run it, as the update line below says: copied in on a protected
          # branch, it could not be committed there (full release review, S5; #99).
          bad "$h missing from $HOOKS_PATH — the gate is half built. On a branch (in a worktree when this checkout is on a protected branch), then commit it. Copy it in from this flight-rules: cp $(shq "$GIT_HOOKS_SRC/$h") $(shq "$HOOKS_PATH/") && chmod +x $(shq "$HOOKS_PATH/$h")"
          NEEDS_SYNC=1
        else
          bad "$h missing from $HOOKS_PATH — the gate is half built. Copy it in from flight-rules' hooks/git/ and chmod +x it"
        fi
      elif [[ ! -x "$HOOKS_DIR/$h" ]]; then
        bad "$h is not executable — git ignores it silently (chmod +x, and commit the mode)"
      # Unreadable, or a grep that errors, is a check that could not run — not "no
      # marker", which called the hook a stub and leaked grep's error (fix review, F15).
      # Unreadable is a problem on its own: git cannot run it, so a command it gates
      # fails, and what post-merge does just does not happen (group A fix review, F5).
      elif [[ ! -r "$HOOKS_DIR/$h" ]]; then
        bad "$h is unreadable — git cannot run it, so what it checks does not happen and a command it gates fails; doctor could not check it either (chmod +r, and commit the mode)"
      elif { grep -q "$(hook_marker "$h")" "$HOOKS_DIR/$h" 2>/dev/null; _m=$?; [[ $_m -ne 0 ]]; }; then
        if [[ $_m -ne 1 ]]; then
          warn "$h could not be read (grep exited $_m) — could not check it"
        else
          # pre-commit is the one hook a project is likely to have had already (a linter),
          # and the upgrade to 0.23.0 is when it meets this line; say where it goes.
          # pre-push likewise (git-lfs installs one), from 0.29.0.
          _own=""; [[ "$h" == pre-commit || "$h" == pre-push ]] && _own=". If it is your project's own $h, rename it $h.local (the flight-rules one runs it after its own check) and copy flight-rules' hooks/git/$h in beside it"
          bad "$h does not look like the flight-rules hook — it is present and executable but has no '$(hook_marker "$h")' in it, so it may be a stub or a stale copy that silently allows everything$_own"
        fi
      # The status is kept, as in install.sh: a grep that errors could not check it, and
      # read as "not adapted", its error on screen (group A fix review, F13).
      elif { grep -qE '^[[:space:]]*#[[:space:]]*flight-rules: adapted' "$HOOKS_DIR/$h" 2>/dev/null; _a=$?; [[ $_a -eq 0 ]]; }; then
        # The project's own version, said so in the file: not compared with the release,
        # and never replaced by HOOK_SYNC=auto. Without the mark, an adapted hook drew a
        # ⚠️ into every session's context with no way to accept it (review, 2026-10-12).
        # One of the six that chain, adapted from a copy before 0.30.0, does not run the
        # project's hook of its name: said on the line that accepts it (#111).
        _nochain=""
        case " pre-merge-commit post-merge commit-msg pre-rebase pre-commit pre-push " in
          *" $h "*) grep -qF "$CHAIN" "$HOOKS_DIR/$h" 2>/dev/null || _nochain="; it has no $CHAIN line, so it does not run the project's own $h" ;;
        esac
        ok "$h adapted here (marked flight-rules: adapted) — not compared with this release; /rules-sync shows its diff against each new one$_nochain"
      elif [[ $_a -ne 1 ]]; then
        warn "$h could not be read (grep exited $_a) — could not check it"
      elif [[ -f "$GIT_HOOKS_SRC/$h" ]] && ! cmp -s "$HOOKS_DIR/$h" "$GIT_HOOKS_SRC/$h"; then
        # Present, executable, the right hook — and not this release's. A plugin update
        # cannot touch it, so four hooks sat at 0.22.0 under a 0.23.0 plugin with every
        # line above green (AppliHawk, 2026-10-12). Byte-identical to an older cached
        # release is a stale copy, no doubt about it; matching no release may be the
        # project's own adaptation, which is a question, not a problem.
        _newer=0
        if _ver=$(release_of "$HOOKS_DIR/$h"); then
          if [[ -n "$SRC_VERSION" && "$_ver" == "$SRC_VERSION" ]]; then
            # The copy IS the current release's; this doctor runs from a checkout whose
            # hooks/git has moved on since. Only a checkout can show this, never the plugin.
            warn "$h is the released $_ver copy, and this flight-rules checkout carries unreleased changes to it"
          # A later release's copy is not behind: a session on that release wrote it, and
          # this one runs the older plugin. A ❌ and a sync hint here pointed at a full
          # install that downgraded it (fix review, 2026-10-24). install.sh's newer_than,
          # verbatim (flight-rules-doctor.test.sh compares them).
          elif newer_than "$_ver" "$SRC_VERSION"; then
            warn "$h is the flight-rules $_ver copy, newer than this flight-rules ($SRC_VERSION) — a session on $_ver wrote it; start a new session to run $_ver here too"
            _newer=1
          else
            bad "$h is the flight-rules $_ver copy — this flight-rules is ${SRC_VERSION:-newer}, so the hook running here is behind the one you installed"
          fi
        else
          warn "$h differs from this flight-rules' copy (${SRC_VERSION:-hooks/git/$h}) — adapted here on purpose, or a stale copy? diff it against $GIT_HOOKS_SRC/$h; if adapted, add a line '# flight-rules: adapted' to it and this stops"
        fi
        [[ $_newer -eq 1 ]] || NEEDS_SYNC=1
      else
        ok "$h installed and executable"
      fi
    done
    # The chain file and the pass-throughs (#111). A hook that sources the chain file
    # fails without it, so every command it gates fails: a ❌, with the cp. A missing
    # pass-through leaves a project's hook of its name unrun: a ⚠️. Behind a release, each
    # is named as a hook is, so the update line below is printed. Not in the folder
    # before 0.29.0, the moved set beside it: the move's ❌ covers it (R1).
    if [[ -z "$_old_run" ]]; then
      _src=""
      if (cd "$HOOKS_DIR" && grep -qF "$CHAIN" pre-merge-commit post-merge commit-msg pre-rebase pre-commit pre-push 2>/dev/null); then _src=1; fi
      if [[ -n "$_src" && ! -f "$HOOKS_DIR/$CHAIN" ]]; then
        if [[ -f "$GIT_HOOKS_SRC/$CHAIN" ]]; then
          bad "$CHAIN missing from $HOOKS_PATH — the hooks there source it as their first line, so no project hook runs after flight-rules' own, each saying so. On a branch (in a worktree when this checkout is on a protected branch), then commit it: cp $(shq "$GIT_HOOKS_SRC/$CHAIN") $(shq "$HOOKS_PATH/")"
          NEEDS_SYNC=1
        else
          bad "$CHAIN missing from $HOOKS_PATH — the hooks there source it as their first line, so no project hook runs after flight-rules' own; copy it in from flight-rules' hooks/git/"
        fi
      elif [[ -n "$_src" && ! -r "$HOOKS_DIR/$CHAIN" ]]; then
        bad "$CHAIN is unreadable — the hooks in $HOOKS_PATH source it as their first line, so no project hook runs after flight-rules' own (chmod +r, and commit the mode)"
      fi
      _miss=""
      for h in $CHAIN $PASSTHRU; do
        [[ "$h" == "$CHAIN" && ! -f "$HOOKS_DIR/$h" ]] && continue
        if [[ ! -f "$HOOKS_DIR/$h" ]]; then
          [[ -f "$GIT_HOOKS_SRC/$h" ]] && _miss="$_miss $h"
        elif [[ "$h" != "$CHAIN" && ! -x "$HOOKS_DIR/$h" ]]; then
          warn "$h is not executable — git ignores it, so a project's own $h does not run (chmod +x, and commit the mode)"
        elif [[ -r "$HOOKS_DIR/$h" && -f "$GIT_HOOKS_SRC/$h" ]] && ! cmp -s "$HOOKS_DIR/$h" "$GIT_HOOKS_SRC/$h" \
             && _ver=$(release_of "$HOOKS_DIR/$h") && [[ "$_ver" != "$SRC_VERSION" ]] && ! newer_than "$_ver" "$SRC_VERSION"; then
          bad "$h is the flight-rules $_ver copy — this flight-rules is ${SRC_VERSION:-newer}, so the copy here is behind the one you installed"
          NEEDS_SYNC=1
        fi
      done
      # One line for all of them: a 0.29.0 folder lacks all eight.
      if [[ -n "$_miss" ]]; then
        warn "not in $HOOKS_PATH:$_miss — git runs a project's own hook of these names (in .git/hooks, or the folder flight-rules.projectHooks names) only through flight-rules' file of that name. The update line below copies them in"
        NEEDS_SYNC=1
      fi
    fi
    # The sync updates install.sh with the hooks, so a stale copy is named too: 0.26.0
    # changed only it, and under HOOK_SYNC=report nothing said so (#90). A warning, not a
    # problem — it guards nothing, an old copy works as it did, and the commands printed
    # here run this flight-rules' own. Not one that differs and lacks the marker: it is
    # the project's own installer, and the hint below would have replaced it (batch
    # review, 2026-10-21; install.sh leaves it alone since #97). A check that could not
    # run says so — an unreadable file, or a grep that errors rather than answering,
    # which read as "no marker" and left the file unmentioned (second and third reviews,
    # 2026-10-21).
    # Missing is noted on the full report only, with the cp that restores it: nothing
    # needs it to run the hooks, the sync no longer puts it back unattended, and a
    # project that removed it on purpose would get a warning every day (owner,
    # 2026-10-21).
    # In the folder before 0.29.0, the moved set beside it, neither is offered: both the
    # cp and the sync write into the folder core.hooksPath names, the one left (R1).
    if [[ -n "$_old_run" ]]; then
      NEEDS_SYNC=0
    elif [[ ! -e "$HOOKS_DIR/install.sh" && -f "$GIT_HOOKS_SRC/install.sh" ]]; then
      # From a worktree whose hooks are in another checkout, the cp lands at the same
      # path in this one: written into that checkout, it was an untracked file there that
      # a later merge bringing install.sh in refused to overwrite (#90 fix review, F9).
      # Only when that directory is in this checkout too — untracked there, it is not,
      # and the cp failed (group A fix review, F9) — and resolves inside it: a link back
      # to the other checkout's copy took the cp there (group A fix review round 2, F0).
      _dst="$HOOKS_DIR/install.sh"
      _own=$(cd -P "$HOOKS_DIR" && git rev-parse --show-toplevel 2>/dev/null)
      _hd=$(cd -P "$HOOKS_DIR" && pwd -P)
      _cd1=$(cd -P "$HOOKS_DIR" && cd -P "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)
      _cd2=$(cd -P "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)
      _wd=$(cd -P "$ROOT/${_hd#"$_own"/}" 2>/dev/null && pwd -P)
      if [[ -n "$_own" && "$_own" != "$ROOT" && -n "$_cd1" && "$_cd1" == "$_cd2" && "$_hd" == "$_own"/* \
            && -n "$_wd" && "$_wd" == "$(cd -P "$ROOT" && pwd -P)"/* ]]; then
        _dst="$ROOT/${_hd#"$_own"/}/install.sh"
      fi
      ok "$(printf 'install.sh is not in %s — nothing needs it to run the hooks; to restore it, on a branch: cp %s %s' "$HOOKS_PATH" "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$_dst")")"
    elif [[ -f "$HOOKS_DIR/install.sh" && ! -r "$HOOKS_DIR/install.sh" ]]; then
      warn "$HOOKS_PATH/install.sh is unreadable — could not check it"
    # The adapted grep keeps its status, as the hooks' does above: an error read as "not
    # marked" (group A fix review round 2, F1).
    elif [[ -f "$HOOKS_DIR/install.sh" && -f "$GIT_HOOKS_SRC/install.sh" ]] \
       && ! cmp -s "$HOOKS_DIR/install.sh" "$GIT_HOOKS_SRC/install.sh" \
       && { grep -qE '^[[:space:]]*#[[:space:]]*flight-rules: adapted' "$HOOKS_DIR/install.sh" 2>/dev/null; _a=$?; [[ $_a -ne 0 ]]; }; then
      if [[ $_a -ne 1 ]]; then
        warn "$HOOKS_PATH/install.sh could not be read (grep exited $_a) — could not check it"
      elif _ver=$(release_of "$HOOKS_DIR/install.sh"); then
        if [[ -n "$SRC_VERSION" && "$_ver" == "$SRC_VERSION" ]]; then
          warn "install.sh is the released $_ver copy, and this flight-rules checkout carries unreleased changes to it"
          NEEDS_SYNC=1
        elif newer_than "$_ver" "$SRC_VERSION"; then
          warn "install.sh is the flight-rules $_ver copy, newer than this flight-rules ($SRC_VERSION) — a session on $_ver wrote it; start a new session to run $_ver here too"
        else
          warn "install.sh is the flight-rules $_ver copy — this flight-rules is ${SRC_VERSION:-newer}; only running $HOOKS_PATH/install.sh by hand gets the old one"
          NEEDS_SYNC=1
        fi
      else
        grep -qF "$(hook_marker install.sh)" "$HOOKS_DIR/install.sh"; _m=$?
        if [[ $_m -eq 0 ]]; then
          warn "install.sh differs from this flight-rules' copy (${SRC_VERSION:-hooks/git/install.sh}) — adapted here on purpose, or a stale copy? diff it against $GIT_HOOKS_SRC/install.sh; if adapted, add a line '# flight-rules: adapted' to it and this stops"
          NEEDS_SYNC=1
        elif [[ $_m -ne 1 ]]; then
          warn "$HOOKS_PATH/install.sh could not be read (grep exited $_m) — could not check it"
        fi
      fi
    fi
    if [[ "${NEEDS_SYNC:-0}" -eq 1 ]]; then
      # The --stale-only form is the one printed: this line reaches the user's screen
      # without the ⚠️ beside it, and the bare form overwrote an unmarked adapted hook
      # when run as printed (fix review, 2026-10-13 — reproduced).
      # --this-checkout and "on a branch": the plain form, run in a main checkout on a
      # protected branch, left a diff that could not be committed or cleared there, and
      # from a worktree it sent the user back to that checkout (#99, 2026-10-21).
      # The path is this version's, said so: copied from an older day's report it named
      # a release the cache may no longer hold (#179). Hand-wired, there is no version.
      _vnote=""; [ -z "$SRC_VERSION" ] || _vnote="The path is flight-rules $SRC_VERSION's; after a plugin update, use the one printed then. "
      printf '     to update: bash %s --from %s --stale-only --this-checkout   (%sRun it on a branch — in a worktree when this checkout is on a protected branch — then commit and merge it; replaces only copies identical to an older release, and copies in missing ones; a hook that differs is left alone and named — diff it, then mark it '"'"'# flight-rules: adapted'"'"' or re-run without --stale-only to replace every copy that differs, adapted ones included. HOOK_SYNC=auto in %s runs this in the first session each day and after an update, except in a checkout on a protected branch, where it only reports)\n' \
        "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")" "$_vnote" "$CONF"
    fi
    # pre-commit and pre-push run their .local only if it is executable, and skip it
    # without a word otherwise — a project's linter, or git-lfs, would stop unnoticed.
    for h in pre-commit pre-push; do
      if [[ -f "$HOOKS_DIR/$h.local" && ! -x "$HOOKS_DIR/$h.local" ]]; then
        bad "$h.local is not executable — $h skips it silently, so your own $h no longer runs (chmod +x)"
      fi
    done
    # The project's own hooks (#111): flight-rules' hooks run them after their own
    # checks from where flight-rules.projectHooks says, read as flight-rules-chain.sh
    # reads it when a hook runs. Quiet when there is nothing to run.
    if [[ -z "$_old_run" ]]; then
      _key=$(git config --path flight-rules.projectHooks 2>/dev/null || true)
      case "$_key" in
        ''|off|default)
          # Where git looks with no local core.hooksPath: a global or system one, else
          # the repository's own hooks/. Each scope by name: --show-scope is git 2.26+.
          _pt=$(git config --global --path core.hooksPath 2>/dev/null || git config --system --path core.hooksPath 2>/dev/null || true)
          [[ -n "$_pt" ]] || _pt="$(cd -P "$(git rev-parse --git-common-dir)" 2>/dev/null && pwd -P)/hooks" ;;
        *) _pt="$_key" ;;
      esac
      [[ "$_pt" == /* ]] || _pt="$ROOT/$_pt"
      _run=""; _none=""; _rt=""; _nox=""; _twice=""; _unw=""; _own=""
      if [[ -d "$_pt" && "$(cd -P "$_pt" && pwd -P)" != "$(cd -P "$HOOKS_DIR" && pwd -P)" ]]; then
        for f in "$_pt"/*; do
          [[ -f "$f" && "$f" != *.sample ]] || continue
          h=${f##*/}
          case " pre-merge-commit post-merge commit-msg pre-rebase pre-commit pre-push $PASSTHRU " in
            # Run only where flight-rules' hook of that name sources the chain file: an
            # adapted one from before 0.30.0 does not, and was listed ✅ as running the
            # project's (#111 review, V5).
            *" $h "*) if [[ ! -x "$f" ]]; then _nox="$_nox $h"
                      # Under a pass-through's name, a file without its marker is the
                      # project's own, which git runs in its place: told to add "line 2",
                      # the marker went in and the next full install overwrote it as
                      # flight-rules' (fix review run 2, W5).
                      elif [[ " $PASSTHRU " == *" $h "* && -f "$HOOKS_DIR/$h" ]] && ! grep -qF "$(hook_marker "$h")" "$HOOKS_DIR/$h" 2>/dev/null; then _own="$_own $h"
                      elif ! grep -qF "$CHAIN" "$HOOKS_DIR/$h" 2>/dev/null; then _unw="$_unw $h"
                      else _run="$_run $h"; [[ -x "$HOOKS_DIR/$h.local" ]] && _twice="$_twice $h"; fi ;;
            *) [[ -x "$f" ]] || continue
               if [[ "$h" == reference-transaction ]]; then _rt=1; else _none="$_none $h"; fi ;;
          esac
        done
      fi
      case "$_key" in
        '')
          if [[ -n "$_run$_unw$_own$_none$_rt" ]]; then
            _tw=""; [[ -z "$_twice" ]] || _tw=". Already copied in as .local beside flight-rules':$_twice — that one would then run twice; remove one"
            # The default line promises only what it runs: it named reference-transaction
            # and names with no pass-through too, which it never runs (#111 review, V17).
            _nr=""; [[ -z "$_unw$_own$_none$_rt" ]] || _nr=". Not run even then:$_unw$_own$_none${_rt:+ reference-transaction} (with it set, doctor says why for each)"
            # The line that turns the chain on is always given: with every copy from
            # before 0.30.0 it was dropped, and the 0.29.0 clone it is for was told only
            # how to say no (fix review run 2, W3).
            if [[ -n "$_run" ]]; then _on="To run$_run after flight-rules' own checks: git config flight-rules.projectHooks default   "
            # Only for what it would run, as install offers it (W10): offered for a
            # reference-transaction alone, it took the line back in the same breath (fix
            # review run 3, X5).
            elif [[ -n "$_unw" ]]; then _on="To run$_unw after flight-rules' own checks, once the hooks here are this release's: git config flight-rules.projectHooks default   "
            else _on=""; fi
            warn "git no longer runs these since flight-rules was installed, from $_pt:$_run$_unw$_own$_none${_rt:+ reference-transaction}. $_on(to say no, and stop this line: git config flight-rules.projectHooks off)$_nr$_tw"
          fi ;;
        off) : ;;
        *)
          # A recorded folder that is gone runs nothing, as git runs nothing from a
          # core.hooksPath that names nothing. Not in a linked worktree whose main
          # checkout has it: husky's .husky/_ lives only where node_modules is.
          if [[ "$_key" != default && ! -d "$_pt" ]]; then
            _mc=$(git worktree list --porcelain 2>/dev/null | awk 'NR==1 && /^worktree /{print substr($0,10); exit}')
            if [[ "$_key" == /* || -z "$_mc" || "$(cd -P "$_mc" 2>/dev/null && pwd -P)" == "$(cd -P "$ROOT" && pwd -P)" || ! -d "$_mc/$_key" ]]; then
              warn "flight-rules.projectHooks=$_key names a folder that is not there — no project hook runs after flight-rules' own checks. If it moved: git config flight-rules.projectHooks <the folder>; if it is gone for good: git config flight-rules.projectHooks off"
            fi
          fi
          [[ -z "$_run" ]] || ok "project hooks: $_pt — run after flight-rules' own checks:$_run"
          for h in $_own; do
            warn "$h in $_pt is not run: $HOOKS_PATH/$h is your project's own $h, which git runs in place of flight-rules' pass-through. If both should run, merge the two into that one"
          done
          for h in $_unw; do
            if [[ -f "$HOOKS_DIR/$h" ]]; then warn "$h in $_pt is not run: flight-rules' $h in $HOOKS_PATH has no $CHAIN line (adapted, or from before 0.30.0) — give it line 2 of this release's $h, and commit it"
            else warn "$h in $_pt is not run: flight-rules' folder has no $h for git to run it from (the update line copies it in)"; fi
          done
          for h in $_none; do
            warn "$h in $_pt is not run: flight-rules' folder has no $h for git to run it from. To run it, copy a pass-through under its name, on a branch, then commit it: cp $(shq "$HOOKS_PATH/post-commit") $(shq "$HOOKS_PATH/$h")"
          done
          [[ -z "$_rt" ]] || warn "reference-transaction in $_pt is not run: flight-rules' own runs no other — it fires several times for every ref a command moves, and chaining it would slow every commit"
          for h in $_nox; do warn "$h in $_pt is not executable — neither git nor flight-rules' $h runs it (chmod +x)"; done
          for h in $_twice; do warn "$h runs twice: from $_pt, and as $h.local beside flight-rules' — remove one"; done ;;
      esac
    fi
  fi
fi
MERGE_FF=$(git config merge.ff 2>/dev/null || true)
if [[ "$MERGE_FF" == "false" ]]; then
  ok "merge.ff=false (every real merge creates a commit, so the gate fires)"
else
  bad "merge.ff is '${MERGE_FF:-unset}' — a fast-forward merge creates no commit and no gate hook fires (git config merge.ff false)"
fi

# ── 2. The agent guard's parser ───────────────────────────────────────────────
if command -v jq >/dev/null 2>&1; then ok "jq on PATH"
elif command -v python3 >/dev/null 2>&1; then ok "python3 on PATH (jq fallback)"
else bad "neither jq nor python3 on PATH — the agent guard will deny every git command"; fi

# FLIGHT_RULES_GO_AHEAD=1 is the way through one stop, typed in front of one command
# (#151). Exported, or set in a tool's settings, it passes every stop there is.
if [[ "${FLIGHT_RULES_GO_AHEAD-}" == 1 ]]; then
  bad "FLIGHT_RULES_GO_AHEAD=1 is set in this environment — every stop of every git hook is passed, not one command's. Unset it; it goes in front of a single command"
fi

# ── 3. The conf: known keys only, values that compile ─────────────────────────
# The conf in its place before 0.29.0 ($CONF, set at the top). The move is a commit, so
# it is made on a branch. A copy first, not a git mv: a 0.28.0 hook or plugin reads only
# the old file, and with it moved fell back to its defaults without a word — a custom
# branch pattern undone, reproduced (0.29.0 release review, second pass, V3). So the old
# file stays until nothing on 0.28.0 is left to read it, and while both are there, a
# difference between them is a policy that depends on which release reads it (V30).
if [[ "$CONF" == .ai/flight-rules.conf ]]; then
  warn "the conf is at .ai/flight-rules.conf, its place before 0.29.0 — still read there. To move it, on a branch: mkdir -p .flight-rules && cp .ai/flight-rules.conf .flight-rules/conf, and commit both. Leave the old file for now: a 0.28.0 hook or plugin reads only that one, and without it falls back to its built-in defaults"
elif [[ -f .ai/flight-rules.conf ]]; then
  cmp -s .ai/flight-rules.conf "$CONF"; _c=$?
  case $_c in
    0) _diff="" ;;
    1) _diff=" — the two files differ, so a 0.28.0 reader follows another policy than this one: make them the same until the old one goes" ;;
    *) _diff=" — could not compare the two (cmp exited $_c)" ;;
  esac
  warn ".ai/flight-rules.conf is not read: .flight-rules/conf is there, and wins. Only a 0.28.0 hook or plugin reads the old one; once every committed hook copy is 0.29.0's and every clone's plugin is on 0.29.0, on a branch: git rm .ai/flight-rules.conf$_diff"
fi
# The default worktree folder moved with it, and has no fallback (owner, 2026-11-11). A
# project that never set WORKTREE_DIR puts its next worktree in .flight-rules/worktrees/;
# un-ignored, that checkout shows in `git status` and goes in with a `git add -A`. Said
# whenever the folder is not ignored — not only while .ai/worktrees/ held worktrees,
# which left a project that had none untold (0.29.0 release review, D1). Read as the
# hooks read it: `WORKTREE_DIR=`, set empty, is the default, and its mere presence
# silenced this. Only where flight-rules was adopted — a conf, or core.hooksPath running
# its hooks: in any other repository the plugin met, it was said every day (second
# pass, V17).
_wtd="${FLIGHT_RULES_WORKTREE_DIR:-$(read_conf WORKTREE_DIR "$CONF")}"
_adopted=""; [[ -f "$CONF" ]] && _adopted=1
[[ -n "${HOOKS_DIR:-}" ]] && grep -q "$(hook_marker pre-merge-commit)" "$HOOKS_DIR/pre-merge-commit" 2>/dev/null && _adopted=1
if [[ -z "$_wtd" && -n "$_adopted" ]]; then
  git check-ignore -q .flight-rules/worktrees/x 2>/dev/null; _ig=$?
  if [[ $_ig -eq 1 ]]; then
    _old=""; [[ -n "$(ls -A .ai/worktrees 2>/dev/null)" ]] && _old=" The worktrees in .ai/worktrees/ stay where they are until they are removed."
    warn "WORKTREE_DIR is not set, so new worktrees go to .flight-rules/worktrees/, which .gitignore does not cover. On a branch, add the line .flight-rules/worktrees/ to .gitignore — or set WORKTREE_DIR in $CONF to use another folder.$_old"
  elif [[ $_ig -ne 0 ]]; then
    warn "could not ask git whether .flight-rules/worktrees/ is ignored (git check-ignore exited $_ig)"
  fi
fi
KNOWN='PROTECTED_BRANCHES PR_ONLY_BRANCHES NOTE_GATED_BRANCHES INTEGRATION_BRANCH WORKTREE_DIR MERGE_NEEDS_INSTRUCTION HOOK_SYNC OPEN_BRANCH_LIMIT DG_COMIC DG_COMIC_PR DG_WAIT_MINUTES OPT_IN_RULES'
if [[ ! -f "$CONF" ]]; then
  warn "$CONF absent — every hook and skill is on its built-in default (fine for main-only trunk; otherwise create it). A first install writes it from flight-rules' template, every setting commented out at its default; to write it now, and nothing else: bash $(shq "$GIT_HOOKS_SRC/install.sh") --conf"
else
  ok "$CONF present"
  while IFS= read -r line; do
    line="${line%%#*}"; [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    key=$(printf '%s' "$line" | sed -E 's/^[[:space:]]*([A-Za-z_]+)[[:space:]]*=.*/\1/')
    val=$(printf '%s' "$line" | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/')
    if [[ " $KNOWN " != *" $key "* ]]; then
      warn "$CONF: unknown key '$key' — every hook ignores it and uses its default (typo?)"
      continue
    fi
    case "$key" in
      PROTECTED_BRANCHES|PR_ONLY_BRANCHES|NOTE_GATED_BRANCHES)
        # NOTE_GATED_BRANCHES= with nothing after it is unset to commit-msg, which reads an
        # empty value as no value. The template shows it so, and uncommenting it drew a
        # false ❌, on screen every day (review, 2026-11-17).
        if [[ "$key" == NOTE_GATED_BRANCHES && -z "$val" ]]; then
          ok "$key is empty — read as unset"
        elif [[ "$val" == "off" || "$val" == "none" ]]; then
          # All three are honoured, by three different layers: the agent guard reads
          # PROTECTED_BRANCHES, reference-transaction reads PROTECTED_BRANCHES and
          # PR_ONLY_BRANCHES, commit-msg reads NOTE_GATED_BRANCHES. Calling the latter
          # two errors was false, and it made this script report a problem every day
          # about a correctly configured project.
          case "$key" in
            PROTECTED_BRANCHES)
              warn "$key=$val — no protected branches in the agent guard, branch creation is no longer routed through a worktree, pre-rebase refuses only PR-only branches, and the ref gate stands down (the secret scan stays on, and PR_ONLY_BRANCHES still refuses local merges and rebases into a PR-only branch)"
              # The note gate's default set is DERIVED from this key — "protected but
              # not PR-only" — so turning protection off empties it. Measured
              # 2026-09-13: a merge landed on an integration branch with no note and
              # nothing said a word. Only worth saying when the project actually
              # integrates somewhere other than the branch it releases from; a
              # trunk-only project has no note-gated branch either way.
              _ib=$(read_conf INTEGRATION_BRANCH "$CONF")
              # …unless the integration branch is itself PR-only, in which case local
              # merges into it are refused outright and there is no note gate to lose.
              _pr=$(read_conf PR_ONLY_BRANCHES "$CONF")
              _ib_is_pr_only=0
              if [[ -n "$_pr" && "$_pr" != "off" && "$_pr" != "none" && -n "$_ib" ]]; then
                ( shopt -s nocasematch; [[ "$_ib" =~ $_pr ]] ) 2>/dev/null && _ib_is_pr_only=1
              fi
              if ! [[ -n "$(read_conf NOTE_GATED_BRANCHES "$CONF")" ]] \
                 && [[ -n "$_ib" && "$_ib" != "main" && "$_ib_is_pr_only" -eq 0 ]]; then
                warn "…and with NOTE_GATED_BRANCHES unset, that empties the note gate as well — a merge into $_ib needs no pre-merge-check note. Name NOTE_GATED_BRANCHES to keep it"
              fi
              ;;
            PR_ONLY_BRANCHES)    warn "$key=$val — no branch is PR-only: the ref gate, the local merge and rebase gates and the squash guard stand down (PROTECTED_BRANCHES still applies)" ;;
            NOTE_GATED_BRANCHES) warn "$key=$val — no branch requires a pre-merge-check note" ;;
          esac
        elif ( [[ "x" =~ $val ]] ) 2>/dev/null; [[ $? -eq 2 ]]; then
          bad "$key='$val' is not a valid regex — every branch is taken as matching it, so each gate it sets is closed on every branch until it is fixed"
        elif [[ "$val" != ^* ]]; then
          warn "$key='$val' is unanchored — 'main' also matches 'maintenance'; use ^main\$"
        else ok "$key=$val"; fi ;;
      MERGE_NEEDS_INSTRUCTION)
        [[ "$val" == "off" ]] && warn "$key=off — a merge into a protected branch no longer needs the user's say-so (recorded in each merge commit's Merge-authorisation trailer)" \
                              || ok "$key=$val" ;;
      HOOK_SYNC)
        case "$val" in
          auto)   ok "$key=auto — the first session each day, and after a plugin update, replaces git hooks that are byte-identical to an older release, and leaves the diff for you to commit" ;;
          report) ok "$key=report" ;;
          *)      warn "$key='$val' is neither auto nor report — session-start treats it as report and syncs nothing" ;;
        esac ;;
      OPEN_BRANCH_LIMIT)
        if [[ "$val" =~ ^0*[1-9][0-9]*$ || "$val" == off ]]; then ok "$key=$val"
        else warn "$key='$val' is neither a positive whole number nor off — session-start treats it as 5 and warns when that many branches are open"; fi ;;
      DG_COMIC)
        case "$val" in
          always|never) ok "$key=$val" ;;
          *) warn "$key='$val' is neither always nor never — /dg treats it as always and opens every verdict with the comic" ;;
        esac ;;
      DG_COMIC_PR)
        case "$val" in
          never|ask|always) ok "$key=$val" ;;
          *) warn "$key='$val' is not never, ask or always — /dg treats it as never and keeps the comic out of PRs" ;;
        esac ;;
      DG_WAIT_MINUTES)
        if [[ "$val" =~ ^0*[1-9][0-9]*$ ]]; then ok "$key=$val"
        else warn "$key='$val' is not a positive whole number of minutes — /dg treats it as 15 and stops waiting for a pre-review after that"; fi ;;
      OPT_IN_RULES)
        # Read as the session-start hook reads it — read_conf: a `#` only after a space
        # starts a comment, and the last line wins — so a ✅ here is a rule the hook
        # injects (review, 2026-11-17: `name#x` passed here and missed there). Once,
        # however many lines name the key.
        [[ -n "${_oir_seen:-}" ]] && continue; _oir_seen=1
        val=$(read_conf OPT_IN_RULES "$CONF" || true)
        # The names the hook injects from rules/opt-in/ beside the principles it injects:
        # the plugin's, else a hand-wired project's .ai/rules/opt-in/.
        _od="$(dirname "${BASH_SOURCE[0]}")/../rules/opt-in"; [[ -d "$_od" ]] || _od=".ai/rules/opt-in"
        _avail=$( (ls "$_od" 2>/dev/null || true) | sed -n 's/\.md$//p' | tr '\n' ' ' | sed 's/ $//')
        _bad=""; _uncopied=""
        set -f   # a name is a word, never a glob
        for _n in $(printf '%s' "$val" | tr ',' ' '); do
          # Spelled out: a-z follows the locale, and let capitals through (review, 2026-11-17).
          case "$_n" in ''|-*|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*) _bad="$_bad $_n"; continue ;; esac
          [[ -f "$_od/$_n.md" ]] || { _bad="$_bad $_n"; continue; }
          # A hook hand-wired in .flight-rules/hooks/ reads .ai/rules/opt-in/, not this one.
          [[ -f .flight-rules/hooks/session-start-rules.sh && ! -f ".ai/rules/opt-in/$_n.md" ]] && _uncopied="$_uncopied $_n"
        done
        set +f
        if [[ -n "$_bad" ]]; then warn "$key names opt-in rules this flight-rules does not have:$_bad — the session-start hook skips them and tells the assistant. Available: ${_avail:-none}"
        elif [[ -n "$_uncopied" ]]; then warn "$key names opt-in rules that .ai/rules/opt-in/ does not hold:$_uncopied — the session-start hook hand-wired in .flight-rules/hooks/ reads the project's copies of the rules. Copy each in: mkdir -p .ai/rules/opt-in && cp $(shq "$_od")/<name>.md .ai/rules/opt-in/"
        else ok "$key=${val:-(none)}"; fi ;;
      *) ok "$key=$val" ;;
    esac
  done < "$CONF"
  # NOTE_GATED_BRANCHES is the one key with no default names — unset, the gated set
  # is "protected but not PR-only". That is the right default, and it is invisible:
  # an owner cannot tell from the conf whether their second protected branch needs a
  # stamp. Silence about a rule that IS in force is the "looks installed" failure
  # this script exists to catch, so say what the derivation came to.
  if ! [[ -n "$(read_conf NOTE_GATED_BRANCHES "$CONF")" ]]; then
    _prot=$(read_conf PROTECTED_BRANCHES "$CONF")
    _pronly=$(read_conf PR_ONLY_BRANCHES "$CONF")
    if [[ -z "$_prot" || "$_prot" == "off" || "$_prot" == "none" ]]; then
      ok "NOTE_GATED_BRANCHES unset — nothing is note-gated (no protected set)"
    elif [[ "$_prot" == "$_pronly" ]]; then
      ok "NOTE_GATED_BRANCHES unset — nothing is note-gated (every protected branch is PR-only)"
    else
      ok "NOTE_GATED_BRANCHES unset — derived: protected ($_prot) minus PR-only ($_pronly) needs a pre-merge-check note"
    fi
  fi
fi

# ── 4. The guard is wired once, not twice ─────────────────────────────────────
PLUGIN_ON=0
# `"flight-rules@x": false` contains the name too. Match the VALUE, or a disabled plugin
# reports as a wired guard. Claude Code writes `enabledPlugins` to the user-level file
# for a user-scope install and to the repo's .claude/settings.json or
# .claude/settings.local.json for a project-scope one (#67): reading only ~/.claude
# declared the guard absent in a repo where it was running.
# settings.local.json is git-ignored, so only the checkout that wrote it has one, and
# Claude Code applies the MAIN worktree's to a session in any linked worktree (probe,
# 2026-10-19: a plugin enabled only there loaded in a nested and a sibling worktree, and
# not in an unrelated repo). Reading only this checkout's warned "no agent guard" in
# every worktree of such a project (#88). `worktree list` names the main worktree first.
MAIN_LOCAL=/dev/null
MAIN_WT=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
[[ -n "$MAIN_WT" && "$MAIN_WT" != "$ROOT" ]] && MAIN_LOCAL="$MAIN_WT/.claude/settings.local.json"
grep -qsE '"flight-rules@[^"]*"[[:space:]]*:[[:space:]]*true' \
  "$HOME/.claude/settings.json" .claude/settings.json .claude/settings.local.json "$MAIN_LOCAL" 2>/dev/null && PLUGIN_ON=1
LOCAL_WIRED=0
grep -qs 'pre-commit-check.sh' .claude/settings.json 2>/dev/null && LOCAL_WIRED=1
# Wiring a path is not the same as wiring a FILE. Every script named in the settings is
# checked for existence — a dangling path satisfies the grep above just as well as a real
# one, and the hook then silently never runs.
# A captured path, with its root marker, as a file to test and as a name to report.
wired_file() { case "$1" in @ROOT@/*) printf '%s' "$ROOT/${1#@ROOT@/}" ;; @HOME@/*) printf '%s' "$HOME/${1#@HOME@/}" ;;
                            /*) printf '%s' "$1" ;; *) printf '%s' "$ROOT/$1" ;; esac; }
wired_name() { printf '%s' "$1" | sed 's#@ROOT@/##g; s#@HOME@/#~/#g'; }
if [[ -f .claude/settings.json ]]; then
  while IFS= read -r cap; do
    [[ -z "$cap" ]] && continue
    case "$cap" in *@LITERAL@/*)
      bad ".claude/settings.json wires …/${cap#*@LITERAL@/} under a quoted \$VAR or ~, which the shell never expands — that hook never runs"
      continue ;; esac
    # A quoted capture with a space is a path with a space in it, or a wrapper and its
    # hook (`bash -c '/usr/bin/env bash ./hooks/x.sh'`); the text cannot tell them apart,
    # so either one existing is enough. Missing, the hook is named: the last word when it
    # starts like a path, else the whole.
    tail="${cap##* }"
    [[ "$tail" = @PLUGIN@/* ]] && continue
    [[ -f "$(wired_file "$cap")" || -f "$(wired_file "$tail")" ]] && continue
    case "$tail" in /*|.*|@*) [[ "$tail" = "$cap" ]] || cap="$tail" ;; esac
    bad ".claude/settings.json wires $(wired_name "$cap"), which does not exist — that hook never runs"
    # The whole path before `hooks/` is captured, not a list of known prefixes: the list
    # knew `.ai/` and missed `.claude/`, so `.claude/hooks/x.sh` was tested as `hooks/x.sh`
    # and reported missing while it ran (#66). A root prefix is marked first, then
    # captured with the path: `$(git rev-parse --show-toplevel)` IS $ROOT, and so is any
    # `$VAR` or `${VAR}` — $CLAUDE_PROJECT_DIR, Claude Code's documented form, or the
    # `R=$(git rev-parse --show-toplevel); … "$R/hooks/x.sh"` idiom this repo's own wiring
    # uses. ${CLAUDE_PLUGIN_ROOT} lives in the installed plugin, not here, and is dropped
    # rather than reported as missing. A closing quote may sit between the prefix and
    # its `/` (`"$CLAUDE_PROJECT_DIR"/.claude/hooks/x.sh`); unmarked, those captured as
    # the absolute `/.claude/hooks/x.sh` and were reported missing (/dg, 2026-10-08).
    # `$HOME`, `${HOME}` and a `~` the shell expands (unquoted, starting a word) are the
    # home directory; tested under the repo, a hook missing from home passed whenever the
    # repo held the same path. A `$VAR` or `~` inside single quotes, or `~` inside double
    # quotes, is never expanded — except a `bash -c '…'` script, which its own shell
    # expands — so that hook never runs, and is reported whatever exists. A quoted capture
    # runs quote to quote, spaces included; unquoted, a space ends it, as it does for the
    # shell (/dg G2-5, 2026-10-08; reviewed 2026-10-12).
  done < <(sed -E 's#\$\{?CLAUDE_PLUGIN_ROOT\}?(\\")?/#@PLUGIN@/#g
                   s#-c '"'"'\$#-c '"'"'@DOLLAR@#g
                   s#'"'"'\$\{?[A-Za-z_][A-Za-z0-9_]*\}?'"'"'?/#'"'"'@LITERAL@/#g
                   s#@DOLLAR@#$#g
                   s#(\\"|'"'"')~/#\1@LITERAL@/#g
                   s#\$\{?HOME\}?(\\")?/#@HOME@/#g
                   s#(^|[^\\])"~/#\1"@HOME@/#g
                   s#([ =;(|&])~/#\1@HOME@/#g
                   s#\$\(git rev-parse --show-toplevel\)(\\")?/#@ROOT@/#g
                   s#\$\{?[A-Za-z_][A-Za-z0-9_]*\}?(\\")?/#@ROOT@/#g' .claude/settings.json \
           | grep -oE '\\"[A-Za-z0-9_./@ -]*hooks/[A-Za-z0-9_/ -]*\.sh\\"|'"'"'[A-Za-z0-9_./@ -]*hooks/[A-Za-z0-9_/ -]*\.sh'"'"'|(@[A-Z]+@/)?[A-Za-z0-9_./-]*hooks/[A-Za-z0-9_/-]*\.sh' \
           | sed -E 's#^(\\"|'"'"')##; s#(\\"|'"'"')$##' \
           | grep -v '^@PLUGIN@' | sort -u)
fi
if [[ $PLUGIN_ON -eq 1 && $LOCAL_WIRED -eq 1 ]]; then
  warn "the flight-rules plugin is enabled AND .claude/settings.json wires a pre-commit-check.sh — the guard runs twice (drop the local wiring)"
elif [[ $PLUGIN_ON -eq 1 ]]; then ok "agent guard via the plugin"
elif [[ $LOCAL_WIRED -eq 1 ]]; then
  ok "agent guard via .claude/settings.json"
  # Both folders: such a copy predates 0.29.0, so it sits in .ai/hooks/agent/; checked
  # in the new folder alone, the check could not fire (0.29.0 release review, D2).
  for _g in .ai/hooks/agent/pre-commit-check.sh .flight-rules/hooks/agent/pre-commit-check.sh; do
    if [[ -f "$_g" ]] && ! grep -q 'read_conf' "$_g"; then
      bad "$_g is a pre-conf copy of the guard — it matches 'git commit' as a substring and knows no other command; replace it with the current hooks/agent/ version"
    fi
  done
else
  warn "no agent guard wired: neither the plugin nor .claude/settings.json runs pre-commit-check.sh — only the git hooks are protecting you"
fi

# ── 5. No command or skill of the user's or project's own shadows a plugin skill ──
# One named like a plugin skill is what `/dg` runs, and the plugin's stays unreached:
# AppliHawk's ~/.claude/commands/dg.md, a copy from 2026-06-11, ran in place of every
# release's /dg after it with nothing said (2026-10-13). A file whose line STARTS with a
# pointer at a skills/<name>/SKILL.md (a project's copy-in, or this repo's own pointers:
# "Read and follow `…skills/<name>/SKILL.md`") or a handover to the plugin's skill
# (AppliHawk's wrappers, flagged on the first real run, 2026-10-17: "Use the
# `flight-rules:<name>` skill") is no shadow. The string anywhere else is not enough: a
# full copy that mentions it in passing still runs its own steps (#82). A command nested
# in commands/<dir>/ registers as /<dir>:<name> and leaves /<name> to the plugin, so it
# is not checked (probe, 2026-10-19, #85). Only with the plugin on: off, its skills are
# not in use.
SKILLS_SRC="$(cd "${GIT_HOOKS_SRC%/git}/../skills" 2>/dev/null && pwd)"   # GIT_HOOKS_SRC was made absolute before the cd to $ROOT
if [[ $PLUGIN_ON -eq 1 && -n "$SKILLS_SRC" ]]; then
  for _s in "$SKILLS_SRC"/*/SKILL.md; do
    [[ -f "$_s" ]] || continue
    _n=$(basename "$(dirname "$_s")")
    for _f in "$HOME/.claude/commands/$_n.md" "$HOME/.claude/skills/$_n/SKILL.md" \
              ".claude/commands/$_n.md" ".claude/skills/$_n/SKILL.md"; do
      [[ -f "$_f" ]] || continue
      grep -qE -e '^Read and follow `([^`]*/)?skills/'"$_n"'/SKILL\.md`' \
               -e '^Use the `flight-rules:'"$_n"'` skill' "$_f" && continue
      # Not ${_f/#$HOME/~}: bash 5 tilde-expands that replacement back to $HOME, and
      # escaping it prints "\~" on bash 3.2 (Ubuntu CI, 2026-10-17).
      case "$_f" in "$HOME"/*) _f="~/${_f#"$HOME"/}" ;; esac
      warn "$_f shadows flight-rules' /$_n — /$_n runs that file, not this release's skill; delete or rename it if it is an old copy (/flight-rules:$_n reaches the plugin's either way)"
    done
  done
fi

echo
if [[ $FAIL -gt 0 ]]; then printf '%d problem(s), %d warning(s)\n' "$FAIL" "$WARN"; exit 1; fi
[[ $QUIET -eq 1 && $WARN -eq 0 ]] || printf 'enforcement installed: %d warning(s)\n' "$WARN"
exit 0
