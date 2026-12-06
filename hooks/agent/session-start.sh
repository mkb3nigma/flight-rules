#!/bin/bash
# Agent hook: Worktree Cleanup Reminder
# Wire as a Claude Code SessionStart hook, and as a UserPromptSubmit one with --prompt
# (see hooks/README.md). Runs the stale-worktree check at most once per day (flag file);
# --prompt only says when this session's plugin version has changed.
#
# Output is one JSON object (plain text only when neither jq nor python3 can build it,
# see the end). What the PERSON must act on — doctor's ❌ problems, a hook
# sync — goes in `systemMessage`, which Claude Code shows the user; everything goes in
# `additionalContext` for the assistant. Doctor's ⚠️ warnings stay off the screen: some
# are true by choice (no conf in a main-only project) and could only be silenced by
# changing the project, so on screen they would repeat daily until the plugin was
# switched off (review, 2026-10-13). Plain stdout reaches the assistant only, so a
# fresh plugin user was never shown the install command doctor printed (measured in a
# live 2.1.296 session, 2026-10-13: a plain-stdout marker reached the model and not the
# screen, a systemMessage the screen and not the model).
#
# The screen is for projects that use flight-rules — a .flight-rules/conf at the
# repo root, flight-rules' gate where git runs hooks from, or its gate committed in
# .flight-rules/hooks/ where this clone runs no hooks: core.hooksPath unset at every
# scope, or a local one naming a folder that is gone (#201, runs 4 and 5). Beside a
# hooks folder that is there, or another tool's global hooksPath, the committed folder
# is not adoption: it put a daily `cp` into that tool's directory on screen (fix review,
# 2026-10-13; #111 V4). (Until #202, a conf or skill extension left in the folder
# flight-rules read before 0.30.0 is adoption too.) A plugin
# enabled for the whole account opens every repo, and a daily ❌ there, or in a
# directory that is no repo at all, is the nag that gets it switched off (fix review,
# 2026-10-13). Any core.hooksPath counted as adoption at first, and a husky repo got
# eight ❌ a day and a command that wrote the gates into .husky/ (fix review, same
# day). A repo with no core.hooksPath at any scope and no gate committed is shown the
# install hint once, ever; one whose hooks are someone else's, or no repo, is shown nothing. The
# assistant gets all of it daily.

# An exported CDPATH holding `.` makes cd print where it went, so a $(cd … && pwd -P)
# came back as two lines and named no directory: the guard's project comparison never
# matched and its branch policy was off (third fix review). Nothing here wants it.
unset CDPATH
# The checkout's top, as the guard and doctor find the conf: from a session started in
# a subdirectory, $(pwd) found none, and HOOK_SYNC, the open-branch count and the
# branch parameters went quietly to their defaults (full release review, S2).
PROJECT_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || PROJECT_ROOT=$(pwd)

# Parameters: .flight-rules/conf when it has them (parsed as data, never
# sourced), else the defaults on the right.
# read_conf <key> <file>: pre-commit-check.sh's, verbatim — quotes, trailing comments —
# so a key reads here as the guard and the doctor read it (session-start.test.sh and
# flight-rules-doctor.test.sh compare).
read_conf() {
  local key="$1" file="$2"
  [ -r "$file" ] || return 1
  sed -n -E "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*(.*)$/\1/p" "$file" \
    | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/' \
    | tail -1
}
# conf_get <key>: read_conf on this project's conf. It had its own sed, which kept
# single quotes: INTEGRATION_BRANCH='dev' counted open branches against a branch named
# 'dev', quotes and all, while doctor showed ✅ (0.27.0 release review).
conf_get() { read_conf "$1" "$PROJECT_ROOT/$CONF_REL"; }
CONF_REL=.flight-rules/conf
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
INTEGRATION_BRANCH="$(conf_get INTEGRATION_BRANCH)"; INTEGRATION_BRANCH="${INTEGRATION_BRANCH:-main}"  # {INTEGRATION_BRANCH}
# The environment first, as the guard reads it: the conf alone, the stale-worktree
# reminder looked where the guard did not send them (full release review, S6).
WORKTREE_DIR="${FLIGHT_RULES_WORKTREE_DIR:-$(conf_get WORKTREE_DIR)}"; WORKTREE_DIR="${WORKTREE_DIR:-.flight-rules/worktrees}"     # {WORKTREE_DIR}

# Once a day PER PROJECT. The flag used to carry only the date, so the first
# project opened each day took the reminder for all of them; and nothing pruned
# the flags, so they accumulated one per day forever.
FLAG_DIR="$HOME/.claude/hooks"
# The plugin version is in the name too, so an update re-runs doctor that day: it is
# where an upgrade's missing git hook is reported, and a flag touched that morning made
# the report wait a day (/dg, 2026-10-08). Hand-wired, there is no plugin.json and no
# version, and the flag is per day only.
PLUGIN_VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
  "$(dirname "${BASH_SOURCE[0]}")/../../.claude-plugin/plugin.json" 2>/dev/null | head -1)

# The version this session started on, recorded at SessionStart under the session id
# Claude Code passes on stdin, and compared by --prompt (#94). /plugin update then
# /reload-plugins loads the new version's hooks, but no hook event fires on a reload
# and SessionStart does not fire again, so nothing said the session's rules, and the
# project's git hooks, were still the old version's: three hooks stayed stale under
# 0.26.0 (AppliHawk, 2026-10-21). --prompt only says so; the new session it asks for
# runs the sync and doctor. It once ran them itself, keyed on the per-project daily
# flag, and the batch review (2026-10-24) found what that flag cannot tell apart: an
# older session left open past midnight re-synced the hooks back to its own version
# and called itself updated, a reloaded session missed the notice whenever another
# had run the new version first, and a prompt from a subdirectory or worktree ran
# everything again. Keyed on the session, none of the three can happen. Only
# characters a session id has: the id names a file. A session started before this was
# recorded, or with no id on stdin, is never told. Only as the plugin, which hooks.json
# says with --plugin: /reload-plugins swaps only the plugin's copy, and a session
# running two copies (the plugin and a hand-wired one, or this repo's own wiring, which
# follows the cwd into a release worktree's bumped plugin.json) recorded whichever ran
# last and flipped the notice on every prompt (fix review, 2026-10-24: six notices in
# three prompts). A flag, not CLAUDE_PLUGIN_ROOT in the environment: that the loader
# exports it to a hook was never shown, and the notice would have failed silently;
# hooks.json's ${CLAUDE_PLUGIN_ROOT} substitution is what every plugin hook runs on,
# and wiring.test.sh checks the flag is there. Hand-wired, it is never told.
# `read -t`, not `cat`: Claude Code closes stdin after the JSON, but a caller that
# leaves it open (a test runner's socket did, 2026-10-24) would hold the hook until
# its timeout, and a timed-out run's whole output is dropped — the day's doctor with it.
# What a timed-out read keeps differs: bash 4+ leaves the partial line in _l, bash 3.2
# drops it, so there JSON with no final newline on a stdin held open gives no session
# id and no notice. Claude Code closes stdin, so that is a test runner's case, not a
# session's.
SESSION_FILE=""; _in=""
_as_plugin=""; _prompt=""
for _a in "$@"; do
  case "$_a" in --plugin) _as_plugin=1 ;; --prompt) _prompt=1 ;; esac
done
if [ -n "$_as_plugin" ] && [ -n "$PLUGIN_VERSION" ] && [ ! -t 0 ]; then
  while IFS= read -r -t 2 _l; do _in="$_in$_l"; done; _in="$_in${_l-}"
  _sid=$(printf '%s' "$_in" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9-]\{1,64\}\)".*/\1/p' | head -1)
  [ -n "$_sid" ] && SESSION_FILE="$FLAG_DIR/.session-version-$_sid"
fi
# On a prompt, not on PreToolUse, which fires mid-turn. Not headless: `claude -p` does
# not reload. Every other prompt costs the reads above and one of the record (about
# 15 ms, measured 2026-10-24).
if [ -n "$_prompt" ]; then
  [ "${CLAUDE_CODE_SESSION_ATTENDED-}" = "0" ] && exit 0
  [ -n "$SESSION_FILE" ] && [ -f "$SESSION_FILE" ] || exit 0
  _was=$(head -1 "$SESSION_FILE" 2>/dev/null)
  [ -n "$_was" ] && [ "$_was" != "$PLUGIN_VERSION" ] || exit 0
  printf '%s\n' "$PLUGIN_VERSION" > "$SESSION_FILE" 2>/dev/null
  # Said rather than injected a second time beside the first copy (owner, 2026-10-24).
  MSG="🔄 flight-rules is now $PLUGIN_VERSION in this session (it was $_was). Its agent hooks are running; its rules are not — the ones injected when this session started are the old version's — and the git hook sync and doctor checks for $PLUGIN_VERSION run at session start. Start a new session to get both."
  CTX="$MSG

(Already on the user's screen with this prompt.)"
  if command -v jq >/dev/null 2>&1; then
    jq -n --arg u "$MSG" --arg c "$CTX" \
      '{systemMessage: $u, hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $c}}'
  elif command -v python3 >/dev/null 2>&1; then
    python3 -I -c 'import json, sys
print(json.dumps({"systemMessage": sys.argv[1], "hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "additionalContext": sys.argv[2]}}))' "$MSG" "$CTX" 2>/dev/null \
      || printf '%s\n' "$MSG"
  else
    printf '%s\n' "$MSG"
  fi
  exit 0
fi
mkdir -p "$FLAG_DIR"
# Attended only: the record exists for --prompt, which a headless session never runs.
# Every SessionStart (startup, resume, clear, compact) rewrites it: each one injects
# the running version's rules. Pruned at a week, so a session open longer is not told.
if [ -n "$SESSION_FILE" ] && [ "${CLAUDE_CODE_SESSION_ATTENDED-}" != "0" ]; then
  printf '%s\n' "$PLUGIN_VERSION" > "$SESSION_FILE" 2>/dev/null
fi
find "$FLAG_DIR" -maxdepth 1 -name '.worktree-check-*' -mtime +1 -delete 2>/dev/null
find "$FLAG_DIR" -maxdepth 1 -name '.session-version-*' -mtime +7 -delete 2>/dev/null
LAST_RUN_FILE="$FLAG_DIR/.worktree-check-$(printf '%s' "$PROJECT_ROOT" | tr '/' '-')-$(date +%Y%m%d)${PLUGIN_VERSION:+-$PLUGIN_VERSION}"

if [ -f "$LAST_RUN_FILE" ]; then
  exit 0
fi

# Protected as pre-commit-check.sh decides it: the environment first, then the conf
# read by the same read_conf, the same default (session-start.test.sh compares them).
# Read once, for the sync and the open-branch count below.
PROT="${FLIGHT_RULES_PROTECTED_BRANCHES:-$(conf_get PROTECTED_BRANCHES)}"
PROT="${PROT:-^(main|master|dev|develop|development|staging|stage|qa|uat|prod|production)$|^release(/|$)}"

# A headless session (`claude -p`, observed; other callers only if they set the variable
# below) has no screen. Spending the flag on
# it hid that day's ❌ from every attended session after it, and silently — the miss
# could never surface as an incident (owner, 2026-10-17). It still runs, for its own
# assistant's context. Claude Code sets CLAUDE_CODE_SESSION_ATTENDED=0 for `claude -p`
# (probe on 2.1.301, 2026-10-17); the variable is undocumented, so only an exact 0
# counts — unset, or renamed away, is the old once-a-day behaviour, never worse.
[ "${CLAUDE_CODE_SESSION_ATTENDED-}" = "0" ] || touch "$LAST_RUN_FILE"

# HOOK_SYNC=auto: before asking whether the git hooks are current, make them so — for
# the copies that are provably unmodified (byte-identical to some release in the
# plugin cache) or missing. A plugin update cannot touch the project's committed hooks,
# so AppliHawk ran 0.22.0 hooks under a 0.23.0 plugin and the only signal was a
# CHANGELOG paragraph (2026-10-12). The owner opts in through the conf — a hook
# rewriting committed files unasked is the surprise that gets guards switched off —
# and still commits the result. A hook that matches no release is left alone: it may
# be the project's own adaptation, and doctor names it below. Nothing runs when no
# hooks are installed (that is the owner's install step, not an update) or when this
# script was copied in by hand and has no git/ beside it to sync from. LOCAL config
# only: a global core.hooksPath names a directory outside every repo, and following it
# wrote the hooks there (review, 2026-10-12). Nor mid-merge, -rebase, -cherry-pick or -revert (review, 2026-10-12), where an
# unattended write to a tracked file is what makes `--continue` refuse — and that skip
# is said, with the command for afterwards: silent, it read as "current". A rebase is
# in progress when git's rebase-merge or rebase-apply directory exists, as git status
# decides it; REBASE_HEAD is not a test of that, and one left over from March 2026 kept
# AppliHawk's hooks at 0.22.0 under 0.24.1 with nothing said (2026-10-17). git status
# also counts a stopped `git am` (rebase-apply/applying, named as such so nobody runs
# `rebase --continue` on it) and a multi-commit cherry-pick or revert whose conflict
# was committed by hand — CHERRY_PICK_HEAD gone, sequencer/todo left, and a later pick
# touching the synced hooks makes `--continue` refuse (review, 2026-10-17). And a
# `git bisect`, which git status also reports: a synced hook on the commit under test
# made the next `bisect good` refuse to check out (final release /dg, 2026-10-17).
#
# A headless session syncs too: the synced hook protects the clone at once, which a
# headless-only setup would otherwise never get. Its "commit them all" reaches no
# screen, though, so an attended session that finds the hook directory changed and
# uncommitted says so (final release /dg, 2026-10-17).
HOOK_SYNC="$(conf_get HOOK_SYNC)"
GIT_HOOKS_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../git" 2>/dev/null && pwd)"
in_progress() {
  # Files, not refs: `rev-parse --verify MERGE_HEAD` also resolves a branch or tag of
  # that name (AppliHawk review, 2026-10-17).
  [ -f "$(git rev-parse --git-path MERGE_HEAD 2>/dev/null)" ] && { echo merge; return; }
  [ -f "$(git rev-parse --git-path CHERRY_PICK_HEAD 2>/dev/null)" ] && { echo cherry-pick; return; }
  [ -f "$(git rev-parse --git-path REVERT_HEAD 2>/dev/null)" ] && { echo revert; return; }
  [ -f "$(git rev-parse --git-path rebase-apply/applying 2>/dev/null)" ] && { echo "git am session"; return; }
  { [ -d "$(git rev-parse --git-path rebase-merge 2>/dev/null)" ] \
    || [ -d "$(git rev-parse --git-path rebase-apply 2>/dev/null)" ]; } && { echo rebase; return; }
  [ -f "$(git rev-parse --git-path sequencer/todo 2>/dev/null)" ] && { echo "cherry-pick or revert"; return; }
  [ -f "$(git rev-parse --git-path BISECT_LOG 2>/dev/null)" ] && echo bisect
}
# The whole route, for a person to run where the sync cannot write (#179, owner
# 2026-11-25). In the worktree workflow the main checkout rests on the protected
# integration branch, so `auto` never wrote there, and one line — "run this in a worktree
# on a branch, then commit and merge it" — left AppliHawk's copies three releases behind
# while the notice showed daily (2026-11-09 to 11-17). It prints, never runs: making the
# branch or worktree for the developer is what principle 5 rules out. The paths are this
# plugin version's, said so: a command copied from an older notice named a release the
# cache may no longer hold. Base: the branch this checkout is on. No merge command: a note
# gate, a PR-only branch and a plain merge differ, and the project's rules say which.
# <base branch> <hooks folder, absolute>
sync_route() {
  local name wt rel br msg w hp top
  name="flight-rules-hooks${PLUGIN_VERSION:+-$PLUGIN_VERSION}"; br="chore/$name"
  msg="chore: flight-rules git hooks${PLUGIN_VERSION:+ $PLUGIN_VERSION}"
  wt="$WORKTREE_DIR"; [ "${wt#/}" != "$wt" ] || wt="$PROJECT_ROOT/$wt"; wt="${wt%/}/$name"
  # The folder the commit takes, as the new worktree has it: relative to the top of the
  # checkout that holds it — this one, or the main checkout, from a linked worktree whose
  # git runs the main checkout's copy — both resolved, as install.sh's --this-checkout
  # resolves it (/dg of 6455659, F5). One neither names (an outside folder never reaches
  # here: install.sh refuses it before the route) takes everything the run changed in
  # the new worktree, which holds nothing else.
  hp=$(cd -P "$2" 2>/dev/null && pwd -P); rel=""
  for top in "$PROJECT_ROOT" "$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"; do
    top=$(cd -P "$top" 2>/dev/null && pwd -P) || continue
    [ -n "$hp" ] && [ "${hp#"$top"/}" != "$hp" ] && { rel=${hp#"$top"/}; break; }
  done
  # Already cut, from an earlier day's notice: the route again would fail at its first
  # line, every day until the merge (/dg of 6455659, D2, Y4, F3). Not merged yet, it is
  # the one to merge; merged and still here (hand-wired, the name never changes), the one
  # to remove — from the project's top, as the route runs (fix review run 2, Y2), and its
  # worktree first: git will not delete a branch a worktree holds (fix review run 3, V1).
  if git rev-parse -q --verify "refs/heads/$br" >/dev/null 2>&1; then
    if ! git merge-base --is-ancestor "refs/heads/$br" "refs/heads/$1" 2>/dev/null; then
      # Merged upstream, a pull brings the copies and this notice goes; squash-merged here,
      # they are current and it never prints. Only an abandoned one is deleted: deleted
      # instead of pulled, the next route cut a second branch (fix review run 3, V2). The
      # pull is a line to paste: `pull "dev"` in prose, typed as `git pull dev`, names a
      # remote and fails (fix review run 4, C1). This checkout is on "$1", so the bare pull
      # is its own; --ff-only, as the gates print, since under merge.ff false a plain one
      # is a merge commit they refuse.
      echo "$br, made to update them, is not merged into \"$1\" yet: merge it the way this project merges into it. If it was merged upstream, pull it, and this notice goes:"
      printf '  cd %s && git pull --ff-only\n' "$(shq "$PROJECT_ROOT")"   # shq: it is pasted
      echo "If it is abandoned, delete it, and the next session prints the route again:"
      printf '  cd %s &&\n' "$(shq "$PROJECT_ROOT")"
      [ ! -d "$wt" ] || printf '  git worktree remove %s &&\n' "$(shq "$wt")"
      printf '  git branch -D %s\n' "$(shq "$br")"
      return 0
    fi
    # Its worktree holding the update uncommitted (the chain stopped at the commit — a
    # signing failure, the project's own pre-commit.local): the step left is the commit,
    # not the removal, which refuses a dirty worktree anyway (fix review run 2, Fable F2).
    # Only the folder the commit takes: a stray file elsewhere is not the update (fix
    # review run 3, V3).
    if [ -d "$wt" ] && [ -n "$(git -C "$wt" status --porcelain -- "${rel:-.}" 2>/dev/null)" ]; then
      echo "$br, made to update them, has the update uncommitted in its worktree. Commit it there, then merge it into \"$1\" the way this project merges into it:"
      printf '  cd %s && git add %s && git commit -m %s\n' "$(shq "$wt")" "$(shq "${rel:--A}")" "$(shq "$msg")"   # shq: it is pasted
      return 0
    fi
    echo "$br, made to update them, holds nothing \"$1\" lacks. Remove it, and the next session prints the route again:"
    printf '  cd %s &&\n' "$(shq "$PROJECT_ROOT")"   # shq: it is pasted
    [ ! -d "$wt" ] || printf '  git worktree remove %s &&\n' "$(shq "$wt")"
    printf '  git branch -d %s\n' "$(shq "$br")"
    return 0
  fi
  # An older version's branch, never merged, does not hold this route back: it may be
  # abandoned, and "merge it" would bring older hooks (fix review run 2, Y3). It is named.
  w=$(git for-each-ref --format='%(refname)' 'refs/heads/chore/flight-rules-hooks*' 2>/dev/null \
      | while IFS= read -r r; do git merge-base --is-ancestor "$r" "refs/heads/$1" 2>/dev/null || echo "${r#refs/heads/}"; done | head -1)
  [ -z "$w" ] || echo "$w, from an earlier update, is not merged into \"$1\"; this route replaces it, so it can go once this one merges."
  if [ -n "$PLUGIN_VERSION" ]; then
    echo "To update them, paste this whole; it stops at the first command that fails (the paths are flight-rules $PLUGIN_VERSION's; after a plugin update, use the ones printed then):"
  else
    echo "To update them, paste this whole; it stops at the first command that fails:"
  fi
  # One && chain from the project's own top: pasted as separate lines, a failed
  # `worktree add` or `cd` let the install write into this checkout on the protected
  # branch and the commit land there — the #99 state (/dg of 6455659, F1, Y3).
  printf '  cd %s &&\n' "$(shq "$PROJECT_ROOT")"   # shq: it is pasted
  printf '  git worktree add %s -b %s %s &&\n' "$(shq "$wt")" "$(shq "$br")" "$(shq "$1")"
  printf '  cd %s &&\n' "$(shq "$wt")"
  printf '  bash %s --from %s --stale-only --this-checkout &&\n' "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")"
  printf '  git add %s && git commit -m %s\n' "$(shq "${rel:--A}")" "$(shq "$msg")"
  echo "Then merge $br into \"$1\" the way this project merges into it."
}
# fr_rules_in <folder>: status 0 when <folder>/rules/ holds a file by a name flight-rules'
# own rules/ has held. The doctor's, verbatim (session-start.test.sh compares), so what
# counts as adoption here is what its ❌ names (0.30.0 release review, B3/G4).
fr_rules_in() {
  local n
  for n in engineering-principles git-worktree-workflow multi-ai-setup dependency-lockfile opt-in/code-design opt-in/communication-style-sbar; do
    [ -f "$1/rules/$n.md" ] && return 0
  done
  return 1
}
# old_conf_only_on <branch> <old conf> <new conf>: the integration branch's tip has the
# old conf and not the new one: its ref, short, printed (status 0); else nothing, status 1.
# Status 2: held, and the branch may be behind or diverged from its remote — diverged
# from it, its configured upstream not fetched, or only a remote-tracking ref read. A
# local branch behind an upstream that has the new conf is not held: a fully moved
# project whose local branch was stale was (Fable's review of fix/release-2b, F3). Only
# behind, only with the new conf there, and only an upstream that is the same branch
# on the branch's own remote (or the one remote): any of them dropped let a branch that
# had not landed lift the hold (Fable's review of fix/doctor-session, F1–F3). In doubt,
# it holds. A never-pushed branch, with no upstream and none on the remote, is held with
# no word of pulling (F4). The local
# branch, else the remote's where there is no local one: a fresh clone often has only
# origin/<branch>, and the hold lifted there (0.30.0 release review, U4). The doctor's,
# verbatim (session-start.test.sh compares), so its wait and this hold read one tip.
old_conf_only_on() {
  local r="refs/heads/$1" rem up u
  rem=$(git config "branch.$1.remote" 2>/dev/null)
  [ -n "$rem" ] || [ "$(git remote 2>/dev/null | grep -c .)" != 1 ] || rem=$(git remote 2>/dev/null)
  if ! git rev-parse -q --verify "$r^{commit}" >/dev/null 2>&1; then
    for r in $(git for-each-ref --format='%(refname)' "refs/remotes/${rem:-*}/$1" 2>/dev/null); do
      git cat-file -e "$r:$2" 2>/dev/null && ! git cat-file -e "$r:$3" 2>/dev/null || continue
      printf '%s' "${r#refs/remotes/}"; return 2
    done
    return 1
  fi
  git cat-file -e "$r:$2" 2>/dev/null && ! git cat-file -e "$r:$3" 2>/dev/null || return 1
  printf '%s' "$1"
  up=$(git for-each-ref --format='%(upstream)' "$r" 2>/dev/null); u="refs/remotes/$rem/$1"
  [ -n "$rem" ] && [ "${up:-$u}" = "$u" ] || return 0
  git rev-parse -q --verify "$u^{commit}" >/dev/null 2>&1 || { [ -z "$up" ] || return 2; return 0; }
  git merge-base --is-ancestor "$r" "$u" 2>/dev/null || return 2
  git cat-file -e "$u:$3" 2>/dev/null && return 1
  return 0
}
# old_layout <top> [conf <integration branch>] (with conf, status 2 where the branch may be
# stale, as old_conf_only_on says): a conf, a skill extension or a rule file
# of flight-rules' still in the folder flight-rules reads no more (#201): adoption, so the
# doctor's ❌ for them is on screen daily, as it was while the old conf was read (/dg of
# #201, runs one and two). Only flight-rules' own names: any rules/*.md or design.md took
# a repo that never adopted flight-rules for one, the 2026-10-13 bug back (run three,
# D-1). With `conf`, the old conf alone, where HOOK_SYNC=auto holds back (run 5, F1): in
# the checkout, its path printed; else where the integration branch's tip has it and not
# .flight-rules/conf, as <branch>:<path> (origin/<branch> where there is no local one). A branch that moved it with git mv has none in
# the checkout, so the hold lifted there, auto synced 0.30.0's hooks onto it, and the
# merge that landed both ran on the target's defaults (0.30.0 release review, 2b: G1).
# Temporary: #202 removes it with that
# ❌. Without its folder line it stops, not passes.
old_layout() {
  local s
  local x old=.ai   # old_layout: docs-consistency.test.sh lists this line; #202 removes it
  : "${old:?old_layout: no folder named}"
  if [ "${2:-}" = conf ]; then
    if [ -f "$1/$old/flight-rules.conf" ]; then printf '%s' "$old/flight-rules.conf"
    else
      x=$(old_conf_only_on "$3" "$old/flight-rules.conf" "$CONF_REL"); s=$?
      [ "$s" -eq 1 ] && return 0
      printf '%s' "$x:$old/flight-rules.conf"; return "$s"
    fi
    return 0
  fi
  for x in "$1/$old/flight-rules.conf" "$1/$old"/skills/*/EXTENSIONS.md; do
    [ -f "$x" ] && return 0
  done
  fr_rules_in "$1/$old"
}
# install.sh's line for a copy behind this release, stale or missing: one pattern for the
# three reads of it below, which were typed out each time (code-design review, K16).
BEHIND_RE='^   [a-z.-]+: (missing|.* — stale)$'
# hook_marker and ours_folder: the doctor's, verbatim (session-start.test.sh compares), so
# the folder the sync takes for flight-rules' is the one the doctor does. Written inline
# here before, a third time beside the doctor's and install.sh's (code-design review, K2).
# Defined outside the $( … ) below: a case pattern's `)` inside it is a syntax error to
# bash 3.2.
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
    # Not a hook either: the secret scan over a range of commits (#114).
    secret-scan-range.sh)   printf 'the secret scan over a range of commits' ;;
    applypatch-msg|pre-applypatch|post-applypatch|prepare-commit-msg|post-commit|post-checkout|post-rewrite|pre-auto-gc)
                            printf 'flight-rules pass-through' ;;
    *)                      printf 'flight-rules' ;;
  esac
}
ours_folder() {
  local d="$1" r c f
  [ -d "$d" ] || return 0
  r=$(cd -P "$d" && pwd -P)
  [ -d "$2/.flight-rules/hooks" ] && [ "$r" = "$(cd -P "$2/.flight-rules/hooks" && pwd -P)" ] && return 0
  for c in pre-merge-commit pre-rebase reference-transaction post-merge commit-msg pre-push flight-rules-chain.sh; do
    grep -qF "$(hook_marker "$c")" "$d/$c" 2>/dev/null && return 0
  done
  for f in "$d"/*; do
    [ -f "$f" ] && [ -x "$f" ] && [ "${f%.sample}" = "$f" ] && return 1
  done
  return 0
}
SYNC_MSG=$(
if [ "$HOOK_SYNC" = "auto" ] && [ -f "$GIT_HOOKS_SRC/install.sh" ] \
   && [ -n "$(git config --local core.hooksPath 2>/dev/null)" ]; then
  # core.hooksPath as a path from /, /./ folded; the pattern in a variable for bash 3.2.
  _ohp=$(git config --path core.hooksPath 2>/dev/null)
  [ "${_ohp#/}" != "$_ohp" ] || _ohp="$PROJECT_ROOT/$_ohp"
  _ohp="${_ohp%/}"; _dot='/./'; _ohp="${_ohp//"$_dot"//}"
  # A folder of the project's own hooks or a hook manager's (.githooks, husky's .husky/_)
  # that took core.hooksPath back after the install: not flight-rules' to sync, and not
  # its changes to report. Nothing said; doctor's ❌ on this run gives the command
  # (#111).
  ours_folder "$_ohp" "$PROJECT_ROOT" || exit 0
  # On a protected branch nothing is written: the diff could not be committed there,
  # and `git restore` to clear it is refused as discarding work, so it sat in the
  # checkout blocking the very merge that would land it (AppliHawk, 2026-10-21, #99).
  # Compared only, and said when something is behind, with the command for a branch.
  # Not a worktree made on the developer's behalf (owner, 2026-10-21): they choose
  # where to run it. Protected is decided as pre-commit-check.sh decides it: PROT above,
  # and bash's =~ case-insensitively. Its own parse, grep and case missed `'^trunk$'`,
  # `QA` and the environment, and wrote where the guard refuses (fix review, F1).
  _prot="$PROT"
  OP=$(in_progress)
  _br=$(git branch --show-current 2>/dev/null)
  # Mid-rebase or -bisect HEAD is detached and the line above is empty; the branch it
  # will land on is in git's own state, so the mid-op line below still knows whether it
  # is protected (fix review, 2026-10-26, G2).
  if [ -z "$_br" ] && [ -n "$OP" ]; then
    for _f in rebase-merge/head-name rebase-apply/head-name; do
      _p=$(git rev-parse --git-path "$_f" 2>/dev/null) && [ -f "$_p" ] || continue
      _br=$(sed -n '1s|^refs/heads/||p' "$_p"); break
    done
    _p=$(git rev-parse --git-path BISECT_START 2>/dev/null)
    if [ -z "$_br" ] && [ -f "$_p" ]; then
      _br=$(head -1 "$_p")
      git rev-parse -q --verify "refs/heads/$_br" >/dev/null 2>&1 || _br=""   # a commit, not a branch
    fi
  fi
  _check=""; _bad=""
  if [ -n "$_br" ] && [ "$_prot" != off ] && [ "$_prot" != none ]; then
    # 2>/dev/null: bash 5.3 prints its own warning for a pattern that does not compile,
    # ahead of the hook's own words for it (Ubuntu 26.04 CI, 0.29.0); the ref gate's greps
    # are silenced the same way.
    shopt -s nocasematch; [[ "$_br" =~ $_prot ]] 2>/dev/null; _m=$?; shopt -u nocasematch
    [ "$_m" -eq 0 ] && _check=--check-only
    # 2: a pattern bash cannot compile. Taken as protected, and said — writing is the
    # failure that costs work (fix review, F5).
    [ "$_m" -eq 2 ] && { _check=--check-only; _bad=1; }
  fi
  # While the old conf is still in the checkout, or the integration branch has it and not
  # the new one (a git mv, G1), nothing is written. It is step 1 of the move:
  # .flight-rules/conf added beside it and landed first, then the copies updated.
  # Its copy carries HOOK_SYNC=auto, and the next session rewrote the copies on that
  # branch, so conf and hooks landed together and the merge that carried them ran
  # unchecked — a PR-only branch moved without review (run 5, F1). Read before the
  # in-progress paths, which said the plain command "once it is finished" with no word of
  # it on step 1's own branch mid-merge (0.30.0 release review, B2). _holdwait is the one
  # line each route says it in, before the commands it applies to (run 8). Temporary:
  # #202 removes it.
  _oldconf=$(old_layout "$PROJECT_ROOT" conf "$INTEGRATION_BRANCH"); _doubt=$?
  # The integration branch here may be behind one that has the new conf (F3): said, and
  # held all the same.
  _stale=""; [ "$_doubt" -ne 2 ] || _stale=" Your local $INTEGRATION_BRANCH may be behind or diverged from its remote: fetch and pull it."
  # Read from the branch, not the checkout: this branch may have moved it with git mv,
  # where step 1 asks for a copy that keeps the old one; said, in a few words, where
  # "once it has landed" alone left that unsaid (Fable's review of fix/release-2b, F6).
  _mv=""; [ "${_oldconf#*:}" = "$_oldconf" ] || _mv=" If this branch moved it with git mv, make that a copy: put the old conf back beside the new one, and keep both."
  _holdwait=""; [ -z "$_oldconf" ] || _holdwait="Not before $CONF_REL has landed beside $_oldconf: HOOK_SYNC=auto does not update the copies while that file is still there.$_stale$_mv"
  # Decided before this exit: mid-merge on a protected branch, the plain command for
  # afterwards wrote there once the merge was done, the #99 state (full release
  # review, S5). A branch that could not be read gets the worktree form too: it is
  # right from anywhere, and the plain one is right only off a protected branch.
  if [ -n "$OP" ]; then
    _where=""
    if [ -n "$_bad" ]; then
      _where=", on \"$_br\", taken as protected because PROTECTED_BRANCHES ($_prot) is not a pattern bash can read"
    elif [ -n "$_check" ]; then
      _where=", on \"$_br\", a protected branch"
    elif [ -z "$_br" ] && [ "$_prot" != off ] && [ "$_prot" != none ]; then
      _where=", on a detached HEAD whose branch could not be read"
    fi
    # Compared first where a route or the hold would print: held off a protected branch it
    # was not, and a project whose copies were all current got the hold every session
    # until the merge ended (Fable's review of fix/doctor-session, F7).
    _cmp=""
    if [ "$OP" != bisect ] && { { [ -n "$_where" ] && [ -n "$_br" ]; } || { [ -z "$_where" ] && [ -n "$_holdwait" ]; }; }; then _cmp=1; fi
    if [ -n "$_cmp" ]; then
      # Compared first: --check-only writes nothing, so the reason the sync waits mid-op
      # (a write to a tracked file makes --continue refuse) does not hold for it. Printed
      # uncompared, the route sent a project whose copies were all current through a
      # worktree and a branch to "nothing to commit", and one whose hooks lie outside
      # the checkout to an install that refuses (/dg of 6455659, Y1, F2, C1). Not mid-bisect:
      # the working tree is an old commit there, and its copies read as behind when the
      # branch's are current (fix review run 2, D2) — that keeps the one line below.
      _mo=$(bash "$GIT_HOOKS_SRC/install.sh" --from "$GIT_HOOKS_SRC" --stale-only --check-only 2>&1); _mrc=$?
      if [ "$_mrc" -eq 0 ]; then
        # Every copy current — but one the check could not read is said, as outside a
        # merge: silent, it read as current (group A fix review, F4; fix review run 2, Y1).
        if echo "$_mo" | grep -q 'could not check it'; then
          echo "⚠️ flight-rules HOOK_SYNC=auto could not check every git hook:"
          echo "$_mo" | grep 'could not check it' | sed 's/^  //'
          echo ""
        fi
        exit 0
      fi
      if [ "$_mrc" -ne 3 ]; then
        echo "⚠️ flight-rules HOOK_SYNC=auto could not check the git hooks (a $OP is in progress$_where):"
        echo "$_mo" | sed 's/^/  /'
        echo ""
        exit 0
      fi
    fi
    if [ -n "$_where" ] && [ -n "$_br" ] && [ "$OP" != bisect ]; then
      echo "⏸️ flight-rules HOOK_SYNC=auto skipped the git hooks: a $OP is in progress$_where. Behind or missing:"
      echo "$_mo" | grep -E "$BEHIND_RE" | sed 's/^  //'
      echo "Once it is finished:"
      [ -z "$_holdwait" ] || echo "$_holdwait"
      sync_route "$_br" "$_ohp"
    elif [ -n "$_where" ]; then
      # No branch to cut the route from, or mid-bisect (above): the one line, as before.
      echo "⏸️ flight-rules HOOK_SYNC=auto skipped the git hooks: a $OP is in progress$_where. Once it is finished, run this in a worktree on a branch, then commit and merge it:"
      [ -z "$_holdwait" ] || echo "$_holdwait"
      printf '  bash %s --from %s --stale-only --this-checkout\n' "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")"   # shq: it is pasted
    elif [ -n "$_holdwait" ]; then
      # Held: the copies are updated on a branch, never on step 1's, so the worktree form.
      echo "⏸️ flight-rules HOOK_SYNC=auto skipped the git hooks: a $OP is in progress. Once it is finished, run this on a branch, then commit and merge it:"
      echo "$_holdwait"
      printf '  bash %s --from %s --stale-only --this-checkout\n' "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")"   # shq: it is pasted
    else
      echo "⏸️ flight-rules HOOK_SYNC=auto skipped the git hooks: a $OP is in progress. Once it is finished:"
      printf '  bash %s --from %s --stale-only\n' "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")"   # shq: it is pasted
    fi
    echo "Not doing one? A leftover never finishes: \`git status\` names it and the command that clears it."
    echo ""
    exit 0
  fi
  # Held (_oldconf, above): compared only, as on a protected branch, so a copy it could
  # not read, a check that failed and uncommitted changes are still said (run 6, F1);
  # behind, in one line of its own.
  _onprot="$_check"   # a protected branch's own report, with the hold said in it (run 7)
  [ -z "$_oldconf" ] || _check=--check-only
  SYNC_OUT=$(bash "$GIT_HOOKS_SRC/install.sh" --from "$GIT_HOOKS_SRC" --stale-only $_check 2>&1); SYNC_RC=$?
  # Behind is stale or missing; the rest — adapted, differing, unreadable — the command
  # leaves alone, and listing them as behind beside it misled (fix review, F3).
  _behind=$(echo "$SYNC_OUT" | grep -E "$BEHIND_RE" | sed 's/^  //')
  _left=$(echo "$SYNC_OUT" | grep -E '^   [a-z.-]+: ' | grep -vE "$BEHIND_RE" | sed 's/^  //')
  # A hook the sync could not read, with nothing else to say: silent, the check that
  # could not run read as "current" (group A fix review, F4). Its own if, before the chain: an
  # elif in it, it kept the uncommitted-changes check below from ever running while
  # any hook was unreadable (group A fix review, F2).
  if [ "$SYNC_RC" -eq 0 ] && ! echo "$SYNC_OUT" | grep -q '^   synced ' \
     && echo "$_left" | grep -q 'could not check it'; then
    echo "⚠️ flight-rules HOOK_SYNC=auto could not check every git hook:"
    echo "$_left" | grep 'could not check it'
    echo ""
  fi
  # What the command leaves alone, said beside each report of what is behind: under the
  # hold, one line alone dropped an unreadable or adapted copy (run 7, F1).
  left_alone() { [ -z "$_left" ] || { echo "Left alone (the command does not touch these):"; echo "$_left"; }; }
  if [ -n "$_check" ] && [ "$SYNC_RC" -eq 3 ] && [ -z "$_onprot" ]; then
    printf '⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies while %s is still there.%s On a branch, once %s has landed: bash %s --from %s --stale-only --this-checkout\n' \
      "$_oldconf" "$_stale$_mv" "$CONF_REL" "$(shq "$GIT_HOOKS_SRC/install.sh")" "$(shq "$GIT_HOOKS_SRC")"   # shq: it is pasted
    left_alone
    echo ""
  elif [ -n "$_check" ] && [ "$SYNC_RC" -eq 3 ]; then
    # On a protected branch the hold is said here, beside the branch and its route: in its
    # own line, it named neither (run 7).
    if [ -n "$_bad" ]; then
      echo "⏸️ flight-rules HOOK_SYNC=auto did not update the git hooks: PROTECTED_BRANCHES ($_prot) is not a pattern bash can read, so \"$_br\" is taken as protected. It is the project owner's to fix, in $CONF_REL (or FLIGHT_RULES_PROTECTED_BRANCHES); an assistant does not edit it. Behind or missing:"
    else
      echo "⏸️ flight-rules HOOK_SYNC=auto cannot update the git hooks here: this checkout is on \"$_br\", a protected branch, where the change could not be committed. While it stays on one, \`auto\` only reports, and these copies change when a person runs the commands below. Behind or missing:"
    fi
    echo "$_behind"
    # The wait before the commands it applies to, not after them (run 8).
    [ -z "$_holdwait" ] || echo "$_holdwait"
    # --this-checkout: from a worktree whose git runs the hooks from this checkout, the
    # plain form refused and sent the user back here (#99 review, 2026-10-21).
    sync_route "$_br" "$_ohp"
    left_alone
    echo ""
  elif [ "$SYNC_RC" -ne 0 ]; then
    # Only compared, nothing would have been written: "check", not "update" (run 7).
    if [ -n "$_check" ]; then echo "⚠️ flight-rules HOOK_SYNC=auto could not check the git hooks:"
    else echo "⚠️ flight-rules HOOK_SYNC=auto could not update the git hooks:"; fi
    echo "$SYNC_OUT" | sed 's/^/  /'
    echo ""
  elif echo "$SYNC_OUT" | grep -q '^   synced '; then
    # Install's own closing lines go through: a file the sync adds is not in `git diff`,
    # and told to review the diff, an adopter committed the hooks without the chain file,
    # so every new clone's install stopped on it (0.30.0 release review, 2026-12-06).
    echo "🔁 flight-rules HOOK_SYNC=auto updated git hooks in this project — commit them all:"
    echo "$SYNC_OUT" | grep -E '^   (synced |[a-z.-]+: |[0-9]+ file\(s\) updated |git add )' | sed 's/^  //'
    echo ""
  elif [ "${CLAUDE_CODE_SESSION_ATTENDED-}" != "0" ]; then
    # Asked from the directory that holds the hooks, not this checkout's top: from a
    # worktree whose hooks are in the main checkout, `status -- <that path>` is refused
    # (exit 128), and with 2>/dev/null that read as "no changes" (#93 batch review, B8).
    # A check that could not run is "could not check", with git's reason — never clean,
    # never "changed" (the rule each review of #93 found another case of: the third,
    # 2026-10-21). One run, both streams: a status line is two status letters and a
    # space; anything else is git saying something, a warning on a status that still
    # succeeded included. Read apart, the warning was either shown as a change (C2) or
    # dropped (E1), and a failed status asked again lost its reason (E2).
    _top=$(git rev-parse --show-toplevel 2>/dev/null)
    _hp=$(git config --local --path core.hooksPath)
    # if, not case: a case pattern's `)` inside this $( … ) is a syntax error to bash 3.2.
    if [ "${_hp#/}" != "$_hp" ]; then _hd="$_hp"; else _hd="$_top/$_hp"; fi
    _own=$(git -C "$_hd" rev-parse --show-toplevel 2>/dev/null)
    _in=""; [ "$_own" = "$_top" ] || _in=" in $_own"
    # status.branch=false: set true, it adds a `## <branch>` line that is not a status
    # line, and every session said the hooks could not be checked (#93 fix review, F2).
    # --untracked-files=all: status.showUntrackedFiles=no hid a hook the sync copied in
    # (group A fix review, F12).
    _all=$(git -C "$_hd" -c status.relativePaths=false -c color.status=false -c status.branch=false status --short --untracked-files=all -- . 2>&1); _st=$?
    _changed=$(printf '%s\n' "$_all" | grep -E '^[ MADRCUT?!]{2} ')
    _said=$(printf '%s\n' "$_all" | grep -vE '^[ MADRCUT?!]{2} ' | grep .)
    if [ "$_st" -ne 0 ] || [ -n "$_said" ]; then
      echo "⚠️ flight-rules could not fully check the git hooks$_in for uncommitted changes — git said:"
      printf '%s\n' "${_said:-(nothing; git status exited $_st)}" | sed 's/^/  /'
      [ -n "$_changed" ] && printf '%s\n' "$_changed" | sed 's/^/  /'
      echo ""
    elif [ -n "$_changed" ]; then
      echo "📝 flight-rules: the git hooks have uncommitted changes$_in — yours, or a headless session's HOOK_SYNC=auto, whose notice no one saw. \`git status\` and \`git diff HEAD\` there show them; commit what should stay:"
      printf '%s\n' "$_changed" | sed 's/^/  /'
      echo ""
    fi
  fi
fi
)

# Is the enforcement actually installed? Silent when it is.
DOCTOR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/flight-rules-doctor.sh"
DOCTOR_HEAD="🩺 flight-rules doctor — the enforcement is not fully installed here:"
DOCTOR_MSG=""; DOCTOR_SCREEN=""
if [ -x "$DOCTOR" ]; then
  PROBLEMS=$("$DOCTOR" --problems-only 2>/dev/null)
  [ -n "$PROBLEMS" ] && DOCTOR_MSG="$DOCTOR_HEAD
$PROBLEMS"
  # On screen: the ❌ lines, and the sync command only beside a ❌ about a hook copy —
  # the ⚠️ that also asks for it is not shown, and a bare command next to an unrelated
  # ❌ read as an instruction with no reason (fix review, 2026-10-13).
  if printf '%s\n' "$PROBLEMS" | grep -q '❌'; then
    _show='❌'
    printf '%s\n' "$PROBLEMS" | grep -qE '❌ .*(copy —|missing from)' && _show='❌|^[[:space:]]+to update:'
    DOCTOR_SCREEN="$DOCTOR_HEAD
$(printf '%s\n' "$PROBLEMS" | grep -E "$_show")"
  fi
fi
# fr_hooks <dir>: does it hold flight-rules' gate? By its marker.
fr_hooks() { [ -f "$1/pre-merge-commit" ] && grep -q "$(hook_marker pre-merge-commit)" "$1/pre-merge-commit" 2>/dev/null; }
HINT_FILE=""
if [ -n "$DOCTOR_SCREEN" ]; then
  TOP=$(git rev-parse --show-toplevel 2>/dev/null)
  HP=$(git config --path core.hooksPath 2>/dev/null)   # --path: git expands a leading ~
  case "$HP" in ""|/*) HP_DIR="$HP" ;; *) HP_DIR="$TOP/$HP" ;; esac
  # flight-rules' gate committed in .flight-rules/hooks/ is adoption too where this clone
  # runs no hooks: core.hooksPath unset at every scope, or a local one naming a folder
  # that is gone (run 4, F6). Not beside a folder that is there — a project's .githooks
  # got the doctor's daily cp into it (#111 V4), husky's the same — nor another tool's
  # global or system hooksPath (run 5, F3/D-2).
  _committed=""
  # A local value: this clone's own config, or this worktree's (extensions.worktreeConfig),
  # which --local does not read (/dg of #201, run 5). --worktree first, as git ranks it;
  # without the extension it exits 128 where the repo has worktrees, and --local is read.
  local_hp() { git config --worktree --get core.hooksPath 2>/dev/null || git config --local --get core.hooksPath 2>/dev/null; }
  fr_hooks "$TOP/.flight-rules/hooks" && { [ -z "$HP" ] || { [ -n "$(local_hp)" ] && [ ! -d "$HP_DIR" ]; }; } && _committed=1
  if [ -z "$TOP" ]; then
    DOCTOR_SCREEN=""
  elif [ -f "$TOP/$CONF_REL" ] || { [ -n "$HP_DIR" ] && fr_hooks "$HP_DIR"; } || [ -n "$_committed" ] || old_layout "$TOP"; then
    :   # adopted: shown daily
  elif [ -n "$HP" ]; then
    DOCTOR_SCREEN=""   # another tool's hooks; adopting flight-rules there is a choice
  else
    # Keyed on the repository, not the worktree: per-session worktrees each got the
    # "once-ever" hint (fix review, 2026-10-13).
    _common=$(cd -P "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)
    HINT_FILE="$FLAG_DIR/.flight-rules-hinted-$(printf '%s' "${_common:-$TOP}" | tr '/' '-')"
    [ -f "$HINT_FILE" ] && { DOCTOR_SCREEN=""; HINT_FILE=""; }
  fi
fi

# OPEN_BRANCH_LIMIT: how many branches are open at once, warned at the limit and never
# refused (#108). More than ten sat unmerged in this repo (2026-10-20 to 10-23), each
# small alone, and the owner saw the backlog only once they had begun to depend on each
# other. Open is a worktree's branch with commits not in the integration branch, a
# protected one aside; waiting is one whose tip has a passing pre-merge-check note.
# Default 5, warning only (owner, 2026-10-24); `off` stands it down; anything but a
# positive whole number is 5, which doctor says. Only where the project uses
# flight-rules: a repo without the conf is not told how to run its branches. The key
# is read as doctor reads it (read_conf strips the quotes doctor strips): `'2'` was
# ✅ to doctor and 5 here (batch review, G6). Merged means in the local integration
# branch or in origin's: a clone with only origin/dev was silently never counted (P1),
# and against local dev alone every branch merged by PR stayed open, because
# /feature-start fetches origin and never moves local dev (full release review, A2). A count that cannot be made is said, to the assistant only, as
# "?" lines split off below: a missed reminder, but never one that reads as "under
# the limit".
OPEN_MSG=$(
  [ -f "$PROJECT_ROOT/$CONF_REL" ] || exit 0
  _lim="${FLIGHT_RULES_OPEN_BRANCH_LIMIT:-$(conf_get OPEN_BRANCH_LIMIT)}"
  # Where it came from, said: raising it in the conf does nothing when the environment set it.
  _src="in $CONF_REL"; [ -n "${FLIGHT_RULES_OPEN_BRANCH_LIMIT-}" ] && _src="from FLIGHT_RULES_OPEN_BRANCH_LIMIT"
  [ "$_lim" = off ] && exit 0
  [[ "$_lim" =~ ^0*[1-9][0-9]*$ ]] && _lim=$((10#$_lim)) || _lim=5
  _base=""; _into=""
  for _r in "refs/heads/$INTEGRATION_BRANCH" "refs/remotes/origin/$INTEGRATION_BRANCH"; do
    git rev-parse --verify -q "$_r" >/dev/null || continue
    _base="$_base $_r"; _into="${_into:+$_into or }${_r#refs/*/}"
  done
  [ -n "$_base" ] \
    || { echo "?OPEN_BRANCH_LIMIT: no $INTEGRATION_BRANCH here, local or origin/ — open branches not counted"; exit 0; }
  _list=$(git worktree list --porcelain 2>/dev/null) \
    || { echo "?OPEN_BRANCH_LIMIT: git worktree list failed — open branches not counted"; exit 0; }
  _prot="$PROT"
  _n=0; _wait=""; _work=""; _fail=""
  while IFS= read -r _b; do
    [ "$_b" = "$INTEGRATION_BRANCH" ] && continue
    # A pattern that does not compile (2) protects, as the sync above takes it — and the
    # count is then not made, said so: silent, it read as under the limit (fourth review).
    if [ "$_prot" != off ] && [ "$_prot" != none ]; then
      shopt -s nocasematch; [[ "$_b" =~ $_prot ]] 2>/dev/null; _m=$?; shopt -u nocasematch
      [ "$_m" -eq 2 ] && { echo "?OPEN_BRANCH_LIMIT: the protected pattern does not compile — open branches not counted"; exit 0; }
      [ "$_m" -eq 1 ] || continue
    fi
    # $_base unquoted: one or two refs that exist, so no spaces or glob characters.
    _ahead=$(git rev-list --count "refs/heads/$_b" --not $_base 2>/dev/null) || { _fail="$_fail $_b"; continue; }
    [ "$_ahead" -gt 0 ] || continue
    _n=$((_n+1))
    # Waiting only if the gate would take its note: the tip's tree, and a ran: line (#107).
    _nt=$(git notes --ref=pre-merge-check show "refs/heads/$_b" 2>/dev/null)
    _tr=$(printf '%s\n' "$_nt" | sed -n 's/^passed:.* tree:\([0-9a-f]\{40,64\}\).*$/\1/p' | head -1)
    if [ -n "$_tr" ] && [ "$_tr" = "$(git rev-parse -q --verify "refs/heads/$_b^{tree}" 2>/dev/null)" ] \
       && printf '%s\n' "$_nt" | grep -q '^ran:[[:space:]]*[^[:space:]]'; then
      _wait="$_wait $_b"
    else
      _work="$_work $_b"
    fi
  done < <(printf '%s\n' "$_list" | sed -n 's|^branch refs/heads/||p')
  [ -z "$_fail" ] || echo "?OPEN_BRANCH_LIMIT: could not compare with $_into:$_fail — not counted"
  [ "$_n" -ge "$_lim" ] || exit 0
  echo "⏳ flight-rules: $_n branches are open and not yet merged into $_into (OPEN_BRANCH_LIMIT is $_lim, $_src). /feature-start asks before it opens another; merging some first keeps them from depending on each other."
  [ -z "$_wait" ] || echo "  Passed pre-merge-check, waiting to merge:$_wait"
  [ -z "$_work" ] || echo "  Not yet passed:$_work"
)
OPEN_NOTE=$(printf '%s\n' "$OPEN_MSG" | sed -n 's/^?//p')
OPEN_MSG=$(printf '%s\n' "$OPEN_MSG" | grep -v '^?')

FOR_USER="$SYNC_MSG${SYNC_MSG:+${DOCTOR_SCREEN:+
}}$DOCTOR_SCREEN"
FOR_USER="$FOR_USER${FOR_USER:+${OPEN_MSG:+

}}$OPEN_MSG"

WORKTREES_DIR="$PROJECT_ROOT/$WORKTREE_DIR"

REMINDER=$(
# Find worktrees whose branches have been merged into the integration branch
STALE=""
for WORKTREE_PATH in "$WORKTREES_DIR"/*/; do
  [ -d "$WORKTREE_PATH" ] || continue

  BRANCH=$(git -C "$WORKTREE_PATH" branch --show-current 2>/dev/null)
  [ -z "$BRANCH" ] && continue

  # for-each-ref + an exact whole-line match, not `git branch --merged | grep -w`.
  # grep -w counts `-` as a word boundary, so with fix/a merged a worktree on
  # fix/a-x was reported merged — and the reminder's whole job is to say which
  # worktrees are safe to remove. -F matters too: a branch named fix/a.b is a
  # BRE that matches fix/axb. for-each-ref also emits undecorated names.
  # `lstrip=2`, not `short`: `short` abbreviates against ALL refs, so a tag sharing a
  # branch's name yields `heads/<name>` and the whole-line match below never fires —
  # the reminder silently stops reporting. `refs/heads/` on --merged for the same
  # reason: a bare name there resolves to the tag. (Found by review, 2026-09-12.)
  if git for-each-ref --format='%(refname:lstrip=2)' --merged "refs/heads/$INTEGRATION_BRANCH" refs/heads 2>/dev/null \
       | grep -qxF "$BRANCH"; then
    WORKTREE_REL="${WORKTREE_PATH#"$PROJECT_ROOT"/}"
    STALE="$STALE\n  Branch: $BRANCH  →  ${WORKTREE_REL%/}"
  fi
done

if [ -n "$STALE" ]; then
  echo "🧹 Worktree cleanup reminder: the following branches are merged into $INTEGRATION_BRANCH but worktrees still exist:"
  echo -e "$STALE"
  echo ""
  echo "Clean up with:"
  echo "  git worktree remove <the folder named above>"
  echo "  git branch -d <branch-name>"
fi
)

FOR_ASSISTANT="$SYNC_MSG${SYNC_MSG:+${DOCTOR_MSG:+
}}$DOCTOR_MSG"
FOR_ASSISTANT="$FOR_ASSISTANT${FOR_ASSISTANT:+${OPEN_MSG:+

}}$OPEN_MSG"
FOR_ASSISTANT="$FOR_ASSISTANT${FOR_ASSISTANT:+${OPEN_NOTE:+

}}$OPEN_NOTE"
[ -n "$FOR_ASSISTANT$REMINDER" ] || exit 0
PLAIN="$FOR_ASSISTANT${FOR_ASSISTANT:+${REMINDER:+

}}$REMINDER"
# Said only on the JSON branches: with plain text the user saw nothing, and the
# assistant is the relay (pre-review, 2026-10-13).
SHOWN=""
[ -n "$SYNC_MSG" ] && SHOWN="the hook-sync result"
[ -n "$DOCTOR_SCREEN" ] && SHOWN="${SHOWN:+$SHOWN and }doctor's ❌ lines"
[ -n "$OPEN_MSG" ] && SHOWN="${SHOWN:+$SHOWN and }the open-branch warning"
NOTE=""
[ -n "$SHOWN" ] && NOTE="

(Already on the user's screen at session start: $SHOWN. Anything else above was not shown to them.)"
CONTEXT="$FOR_ASSISTANT$NOTE${FOR_ASSISTANT:+${REMINDER:+

}}$REMINDER"
# JSON built by jq or python3, as session-start-rules.sh does. With neither, plain
# stdout: the assistant still gets it, and the assistant is who relays it. `-I`: this
# runs in the project, and without it a json.py there is imported and run (security
# review, 2026-10-13 — reproduced). The once-ever hint is spent only when it went out
# as JSON, i.e. reached the screen. A python3 that fails — macOS's stub without the
# Command Line Tools exits non-zero with no output — falls back to plain text, not
# to silence.
if command -v jq >/dev/null 2>&1; then
  jq -n --arg u "$FOR_USER" --arg c "$CONTEXT" \
    '(if $u == "" then {} else {systemMessage: $u} end)
     + {hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}' \
    && { [ -z "$HINT_FILE" ] || touch "$HINT_FILE" 2>/dev/null; true; }
elif command -v python3 >/dev/null 2>&1; then
  python3 -I -c 'import json, sys
out = {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": sys.argv[2]}}
if sys.argv[1]: out["systemMessage"] = sys.argv[1]
print(json.dumps(out))' "$FOR_USER" "$CONTEXT" 2>/dev/null \
    && { [ -z "$HINT_FILE" ] || touch "$HINT_FILE" 2>/dev/null; true; } || printf '%s\n' "$PLAIN"
else
  printf '%s\n' "$PLAIN"
fi
exit 0
