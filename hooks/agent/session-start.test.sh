#!/usr/bin/env bash
# Tests for agent/session-start.sh — the stale-worktree reminder injected into every
# session. Its output is advice the next session acts on, so a wrong name here is a
# worktree removed for nothing. wiring.test.sh only proves the hook RUNS; this proves
# what it says. Run: ./session-start.test.sh (no args, no network; throwaway repos).
set -uo pipefail
H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$H/session-start.sh"
# The hook reads the session id from stdin (#94). A runner's stdin left open is a case
# of its own, below; everywhere else the runs see what Claude Code gives — a closed one.
exec </dev/null
# The hook's own shq, for the commands it prints: built with printf %q, the expected
# lines matched only while TMPDIR held nothing to quote (fourth review, G6).
eval "$(sed -n '/^shq() {/,/^}/p' "$HOOK")"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../test-lib.sh" || exit 2
# The machine's own git config is not under test: a system core.hooksPath made seven
# cases read wrong (Fable's review of the CI fixes, 2026-12-06). The global scope is the
# fake HOME's .gitconfig, which several cases below write, so GIT_CONFIG_GLOBAL, which
# would override it, is unset, and XDG_CONFIG_HOME, whose git/config git reads as global
# beside it wherever HOME points (review 1, F1). GIT_CONFIG_SYSTEM as well as NOSYSTEM:
# doctor asks `git config --system` by name, which reads the file whatever NOSYSTEM says.
unset GIT_CONFIG_GLOBAL XDG_CONFIG_HOME; export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null

command -v jq >/dev/null 2>&1 || { echo "  ❌ harness: jq is required to read the hook's JSON" >&2; exit 2; }

# The hook prints one JSON object: systemMessage for the person, additionalContext for
# the assistant. ctx reads the assistant's text out of it, usr the person's; an `rc=N`
# line a caller appends passes through. Output that is not exactly one JSON object —
# trailing text, two objects — is what Claude Code would not parse, and becomes a
# HARNESS line WITHOUT the text, so no presence assertion can match on it (pre-review,
# 2026-10-13: `jq -e .` accepted two concatenated objects).
one_object() { [ "$(jq -s 'length == 1 and (.[0] | type == "object")' <<<"$1" 2>/dev/null)" = true ]; }
decode() {
  local in body; in=$(cat); body=$(grep -v '^rc=' <<<"$in")
  if [ -n "$body" ]; then
    if one_object "$body"; then jq -r "$1 // empty" <<<"$body"
    else echo 'HARNESS: the hook printed something that is not one JSON object'; fi
  fi
  grep '^rc=' <<<"$in"; return 0
}
ctx() { decode '.hookSpecificOutput.additionalContext'; }
usr() { decode '.systemMessage'; }

# A project with an integration branch, a worktree dir, and the enforcement installed
# far enough to keep doctor quiet — session-start runs doctor first, and its findings
# are flight-rules-doctor.test.sh's business, not this suite's. They would drown every assertion here.
mkrepo() {
  local d; d=$(tmpd)
  git -C "$d" init -q -b trunk || die "git init failed in $d"
  git -C "$d" config user.email t@t.t; git -C "$d" config user.name t
  git -C "$d" config merge.ff false
  mkdir -p "$d/.flight-rules/hooks" "$d/.flight-rules/worktrees"
  cp "$H/../git/pre-merge-commit" "$H/../git/commit-msg" "$H/../git/pre-rebase" \
     "$H/../git/post-merge" "$H/../git/reference-transaction" "$H/../git/pre-commit" "$H/../git/pre-push" "$H/../git/flight-rules-chain.sh" "$H/../git/secret-scan-range.sh" "$d/.flight-rules/hooks/" \
     && for h in applypatch-msg pre-applypatch post-applypatch prepare-commit-msg post-commit post-checkout post-rewrite pre-auto-gc; do cp "$H/../git/$h" "$d/.flight-rules/hooks/" || die "could not copy $h"; done
  chmod +x "$d"/.flight-rules/hooks/*
  git -C "$d" config core.hooksPath .flight-rules/hooks
  printf 'INTEGRATION_BRANCH=trunk\nWORKTREE_DIR=.flight-rules/worktrees\nPROTECTED_BRANCHES=^trunk$\n' \
    > "$d/.flight-rules/conf"
  mkdir -p "$d/.claude"
  printf '{"hooks":{"PreToolUse":[{"hooks":[{"command":"bash .flight-rules/hooks/agent/pre-commit-check.sh"}]}]}}' \
    > "$d/.claude/settings.json"
  mkdir -p "$d/.flight-rules/hooks/agent"; cp "$H/pre-commit-check.sh" "$d/.flight-rules/hooks/agent/"
  echo base > "$d/f.txt"; git -C "$d" add -A
  git -C "$d" commit -qm "chore: base" >/dev/null || die "the base commit failed in $d"
  # What every assertion assumes: trunk exists, and there is a worktree dir to scan.
  git -C "$d" rev-parse --verify -q trunk >/dev/null || die "no trunk in the fixture"
  [ -d "$d/.flight-rules/worktrees" ] || die "no worktree directory in the fixture"
  printf '%s' "$d"
}
# branch <dir> <name> [merge]  — create a branch with a commit; merge it if asked.
branch() {
  git -C "$1" checkout -qb "$2" 2>/dev/null || die "could not create branch $2 in $1"
  echo "$2" > "$1/${2//\//_}.txt"; git -C "$1" add -A
  git -C "$1" commit -qm "chore: on $2"
  git -C "$1" checkout -q trunk
  [ "${3:-}" = merge ] && git -C "$1" merge --no-verify --no-edit "$2" >/dev/null 2>&1
  return 0
}
# run <dir> → the hook's stdout. HOME is redirected so the once-a-day flag is fresh.
# Half the assertions below are satisfied by NO output, which is also what a hook that
# died produces — so a non-zero exit is turned into a line, and those assertions fail.
run() {
  local out rc
  out=$( (cd "$1" && HOME="$1/fakehome" bash "$HOOK" 2>/dev/null) ); rc=$?
  # The real output is DISCARDED on a non-zero exit, not appended to: a hook that
  # printed the expected line and then died would otherwise satisfy every presence
  # assertion. Nothing a crashed run said is evidence of anything.
  if [ $rc -ne 0 ]; then
    printf 'HARNESS: the hook exited %s — nothing below was tested\n' "$rc"
    return
  fi
  printf '%s' "$out" | ctx
}
# raw <dir> → the hook's stdout as it is, for the JSON assertions.
raw() { (cd "$1" && HOME="$1/fakehome" bash "$HOOK" 2>/dev/null); }
# The folder flight-rules read until 0.30.0, for the doctor's ❌ about a project still on
# it (#201). Temporary: #202 removes this line with those cases (docs-consistency.test.sh
# lists it).
OLD_DIR=.ai

echo "Stale-worktree reminder names the worktrees that are actually merged:"
D=$(mkrepo)
branch "$D" fix/merged merge
branch "$D" fix/open
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/merged" fix/merged
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/open" fix/open
OUT=$(run "$D")
say "$(grep -c 'Branch: fix/merged' <<<"$OUT")" "1" "a merged branch's worktree is reported"
say "$(grep -c 'Branch: fix/open' <<<"$OUT")"   "0" "an unmerged branch's worktree is not"
rm -rf "$D"
# FLIGHT_RULES_WORKTREE_DIR first, as the guard reads it: read from the conf alone, the
# reminder looked in .flight-rules/worktrees while the guard sent worktrees elsewhere (full
# release review, S6).
D=$(mkrepo); branch "$D" fix/merged merge
git -C "$D" worktree add -q "$D/elsewhere/merged" fix/merged
OUT=$( (cd "$D" && FLIGHT_RULES_WORKTREE_DIR=elsewhere HOME="$D/fakehome" bash "$HOOK" 2>/dev/null) | ctx)
say "$(grep -c 'Branch: fix/merged  →  elsewhere/merged' <<<"$OUT")" "1" "FLIGHT_RULES_WORKTREE_DIR: the merged worktree there is reported"
rm -rf "$D"
# WORKTREE_DIR unset: the default folder.
D=$(mkrepo); sed -i.bak '/^WORKTREE_DIR=/d' "$D/.flight-rules/conf" && rm "$D/.flight-rules/conf.bak"
branch "$D" fix/new merge
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/new" fix/new
OUT=$(run "$D")
say "$(grep -c 'Branch: fix/new  →  .flight-rules/worktrees/new$' <<<"$OUT")" "1" "WORKTREE_DIR unset: a merged worktree in .flight-rules/worktrees/ is reported"
rm -rf "$D"

echo "A longer branch name is not the merged one (regression 2026-09-12):"
# The hook looks for the WORKTREE's branch inside the merged list, and the match was
# `grep -w`, which counts `-` as a word boundary. So with fix/auth-tokens merged, the
# line `fix/auth-tokens` contains a word-match for `fix/auth`, and a worktree on the
# unmerged fix/auth was reported safe to remove. That pair is an ordinary one.
D=$(mkrepo)
branch "$D" fix/auth-tokens merge
branch "$D" fix/auth
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/tokens" fix/auth-tokens
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/auth" fix/auth
OUT=$(run "$D")
# Paired: an "X is absent" assertion is also satisfied by a hook that printed nothing,
# so each one runs beside a "Y is present" assertion over the same output.
say "$(grep -cE 'Branch: fix/auth-tokens[[:space:]]' <<<"$OUT")" "1" "the merged fix/auth-tokens is reported"
say "$(grep -cE 'Branch: fix/auth[[:space:]]' <<<"$OUT")" "0" "an unmerged fix/auth is not reported because fix/auth-tokens is merged"
rm -rf "$D"

echo "A branch name is a name, not a pattern:"
# grep without -F reads the name as a BRE: `.` matched any character.
D=$(mkrepo)
branch "$D" fix/axb merge
branch "$D" fix/a.b
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/axb" fix/axb
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/dotted" fix/a.b
OUT=$(run "$D")
say "$(grep -c 'fix/axb' <<<"$OUT")" "1" "the merged fix/axb is reported"
say "$(grep -c 'fix/a\.b' <<<"$OUT")" "0" "fix/a.b is not matched by the merged fix/axb"
rm -rf "$D"

echo "A tag sharing a branch name does not hide the branch:"
# Regression 2026-09-12 (adversarial review): `%(refname:short)` abbreviates against ALL
# refs. With a tag named `trunk`, every branch merged into it comes back as
# `heads/<name>`, the whole-line match never fires, and the reminder silently stops
# reporting — the failure mode with no symptom. A bare `--merged trunk` resolves to the
# tag as well, so the merged set is computed against the wrong commit.
D=$(mkrepo)
branch "$D" fix/merged merge
# the tag has to shadow the branch being MATCHED for `short` to mangle it, and one on
# the integration branch for the `--merged` argument to resolve to the wrong object.
git -C "$D" tag fix/merged
# trunk~1, before the merge: a `--merged` that resolved to the tag would then not see it.
git -C "$D" tag trunk trunk~1
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/merged" fix/merged
OUT=$(run "$D")
say "$(grep -c 'Branch: fix/merged' <<<"$OUT")" "1" "a merged worktree is still reported when tags shadow the branch names"
say "$(grep -c 'heads/' <<<"$OUT")" "0" "no \`heads/\` prefix appears in the reminder"
rm -rf "$D"

echo "Nothing to say, nothing said:"
# The raw output, not the decoded context: an empty JSON object every session decodes to
# nothing too. Any line but `rc=0` — output, or a hook that died — is counted.
quiet() { { raw "$1"; echo "rc=$?"; } | grep -vc '^rc=0$'; }
D=$(mkrepo)
branch "$D" fix/open
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/open" fix/open
say "$(quiet "$D")" "0" "no merged worktrees → no output at all"
rm -rf "$D"

D=$(mkrepo)
say "$(quiet "$D")" "0" "an empty worktree directory → no output"
rm -rf "$D"

D=$(mkrepo); rmdir "$D/.flight-rules/worktrees"
say "$(quiet "$D")" "0" "no worktree directory at all → no output"
rm -rf "$D"

echo "Once a day, per project:"
D=$(mkrepo)
branch "$D" fix/merged merge
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/merged" fix/merged
FIRST=$(run "$D")
SECOND=$(run "$D")
say "$(grep -c 'Branch: fix/merged' <<<"$FIRST")" "1" "the first run of the day reports"
say "$(grep -c . <<<"$SECOND" | tr -d ' ')" "0" "the second run of the day is silent"
# The flag used to carry only the date, so the first project opened each day took the
# reminder for every other project too.
E=$(mkrepo)
branch "$E" fix/merged merge
git -C "$E" worktree add -q "$E/.flight-rules/worktrees/merged" fix/merged
# deliberately the FIRST project's HOME, so the flag is the one already touched
OTHER=$( (cd "$E" && HOME="$D/fakehome" bash "$HOOK" 2>/dev/null) ); OTHER_RC=$?; OTHER=$(ctx <<<"$OTHER")
[ $OTHER_RC -ne 0 ] && OTHER="HARNESS: the hook exited $OTHER_RC"
say "$(grep -c 'Branch: fix/merged' <<<"$OTHER")" "1" "a different project the same day still reports"
rm -rf "$D" "$E"

echo "A plugin update is checked the same day, not the next:"
# The once-a-day flag carried no version, so a session started after an update that day
# found it touched and skipped doctor — the one place an upgrade's missing git hook is
# reported (/dg, 2026-10-08). The flag now names the plugin version.
T=$(tmpd); mkdir -p "$T/.claude-plugin" "$T/hooks/agent"
cp "$HOOK" "$T/hooks/agent/" && cp "$H/../flight-rules-doctor.sh" "$T/hooks/" || die "could not lay out the fake plugin"
printf '{ "name": "flight-rules", "version": "1.0.0" }\n' > "$T/.claude-plugin/plugin.json"
D=$(mkrepo); git -C "$D" config --unset merge.ff   # a problem for doctor to report
PRUN() { (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>/dev/null) | ctx; }
say "$(PRUN | grep -c 'flight-rules doctor')" "1" "the first session of the day runs doctor"
# Paired with the exit status: "does not" is also what a hook that died prints.
SECOND=$( { (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>/dev/null); echo "rc=$?"; } | ctx)
say "$(grep -c 'flight-rules doctor' <<<"$SECOND")" "0" "…the second, same version, does not"
say "$(grep -c '^rc=0$' <<<"$SECOND")" "1" "…and exits 0 doing so"
printf '{ "name": "flight-rules", "version": "1.0.1" }\n' > "$T/.claude-plugin/plugin.json"
say "$(PRUN | grep -c 'flight-rules doctor')" "1" "…the first after an update, same day, does"
# A headless session (`claude -p`, observed) has no screen, and spending the day's
# flag on it hid that day's ❌ from every attended session after it — silently, so it
# could never show up as an incident. Claude Code 2.1.301 sets CLAUDE_CODE_SESSION_ATTENDED=0
# for `claude -p` (probe, 2026-10-17; undocumented). Exactly 0 only: unset is today's flag.
printf '{ "name": "flight-rules", "version": "1.0.2" }\n' > "$T/.claude-plugin/plugin.json"
HRUN() { { (cd "$D" && CLAUDE_CODE_SESSION_ATTENDED=0 HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>/dev/null); echo "rc=$?"; } | ctx; }
OUT=$(HRUN)
say "$(grep -c 'flight-rules doctor' <<<"$OUT")" "1" "headless: doctor still runs, for the headless assistant's context"
say "$(grep -c '^rc=0$' <<<"$OUT")" "1" "…and exits 0"
say "$(ls -a "$D/fakehome/.claude/hooks" | grep -c -- '-1.0.2$')" "0" "…without spending the day's flag"
say "$(HRUN | grep -c 'flight-rules doctor')" "1" "…so a second headless session runs it too"
say "$( (cd "$D" && env -u CLAUDE_CODE_SESSION_ATTENDED HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>/dev/null) | ctx | grep -c 'flight-rules doctor')" "1" "the first attended session after them still gets doctor"
say "$( (cd "$D" && CLAUDE_CODE_SESSION_ATTENDED=1 HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>/dev/null) | ctx | grep -c 'flight-rules doctor')" "0" "…and spends the flag as before"
say "$(ls -a "$D/fakehome/.claude/hooks" | grep -c -- '-1.0.2$')" "1" "…the flag file now there (so the check above can see one)"
rm -rf "$D" "$T"

echo "HOOK_SYNC=auto brings a provably stale git hook up to date; anything else only reports:"
# A plugin update cannot touch the project's committed git hooks: AppliHawk ran four
# 0.22.0 hooks under a 0.23.0 plugin and the only signal was a CHANGELOG paragraph
# (2026-10-12). Opted in through the conf, the first session after an update replaces a
# copy that is byte-identical to an older release in the plugin cache and leaves the
# diff to commit; a copy matching no release may be the project's own and is left to
# doctor to name. The fake plugin is laid out as the cache has it, so session-start can
# find hooks/git/ and the version beside itself.
mkplugin() {
  local t; t=$(tmpd); mkdir -p "$t/.claude-plugin" "$t/hooks/agent" "$t/hooks/git"
  cp "$HOOK" "$t/hooks/agent/" && cp "$H/../flight-rules-doctor.sh" "$t/hooks/" \
    && cp "$H"/../git/* "$t/hooks/git/" && rm "$t"/hooks/git/*.test.sh \
    || die "could not lay out the fake plugin"
  printf '{ "name": "flight-rules", "version": "9.9.9" }\n' > "$t/.claude-plugin/plugin.json"
  printf '%s' "$t"
}
# stale <repo> <hook>: the project's copy is an older release's, and that release is in the cache.
stale() {
  mkdir -p "$1/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git"
  { cat "$H/../git/$2"; echo "# flight-rules 0.0.1"; } > "$1/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/$2"
  cp "$1/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/$2" "$1/.flight-rules/hooks/$2"
}
PRUN() { { (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; } | ctx; }
T=$(mkplugin); D=$(mkrepo); stale "$D" commit-msg; echo "# own" >> "$D/.flight-rules/hooks/post-merge"
printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
OUT=$(ctx <<<"$J")
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "the hook exits 0"
say "$(grep -c 'HOOK_SYNC=auto updated git hooks' <<<"$OUT")" "1" "says it updated hooks"
say "$(usr <<<"$J" | grep -c 'synced commit-msg')" "1" "…on the user's screen too, since the diff is theirs to commit"
say "$(grep -c 'synced commit-msg (flight-rules 9.9.9)' <<<"$OUT")" "1" "…names the hook and the release"
say "$(cmp -s "$D/.flight-rules/hooks/commit-msg" "$T/hooks/git/commit-msg" && echo same)" "same" "the stale commit-msg is now the plugin's"
say "$(grep -c '# own' "$D/.flight-rules/hooks/post-merge")" "1" "the adapted post-merge is untouched"
say "$(grep -c 'git hooks have uncommitted changes' <<<"$OUT")" "0" "…and the sync's own notice is not repeated as uncommitted changes"
say "$(grep -c 'post-merge differs from this' <<<"$OUT")" "1" "…and doctor names it on the same run"
say "$(grep -c 'commit-msg is the flight-rules' <<<"$OUT")" "0" "doctor no longer reports the synced hook stale"
rm -rf "$D"
# A file the sync adds is not in `git diff`: told to review the diff, an adopter left the
# chain file out of the commit, and every new clone's install stopped on it (0.30.0
# release review, 2026-12-06). The notice passes on install's line naming the new files
# and its `git add`.
D=$(mkrepo); stale "$D" commit-msg; rm -f "$D/.flight-rules/hooks/secret-scan-range.sh"
printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -c 'new: secret-scan-range.sh')$(usr <<<"$J" | grep -c '^ *git add -- ')$(usr <<<"$J" | grep -c 'review the diff')" "110" "a sync that adds a file: the notice names it and prints the git add, not \"review the diff\""
rm -rf "$D"
# Quoted, as doctor accepts it: doctor said ✅ auto and the hook only reported (0.27.0
# release review).
T2=$(mkplugin); D2=$(mkrepo); stale "$D2" commit-msg
printf "HOOK_SYNC='auto'\nPROTECTED_BRANCHES=^main\$\n" >> "$D2/.flight-rules/conf"
J=$( (cd "$D2" && HOME="$D2/fakehome" bash "$T2/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c 'HOOK_SYNC=auto updated git hooks')" "1" "HOOK_SYNC='auto', quoted, syncs as doctor reads it"
rm -rf "$D2" "$T2"
# core.hooksPath spelled ./.flight-rules/hooks/ is .flight-rules/hooks, folded as git
# resolves it, and flight-rules' by name: with no marker hook left in it, the sync puts
# the gate back rather than take it for the project's own folder (run one, F6).
D=$(mkrepo); printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
for h in pre-merge-commit pre-rebase reference-transaction post-merge commit-msg pre-push flight-rules-chain.sh; do rm -f "$D/.flight-rules/hooks/$h"; done
git -C "$D" config core.hooksPath ./.flight-rules/hooks/
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')/$(cmp -s "$D/.flight-rules/hooks/pre-merge-commit" "$T/hooks/git/pre-merge-commit" && echo back)" "1/back" "core.hooksPath=./.flight-rules/hooks/, no marker hook in it, auto: the sync puts the gate back"
rm -rf "$D"
# While the old conf is still in the checkout, auto writes nothing: step 1 of the move
# carries HOOK_SYNC=auto, and the copies rewritten on its branch landed with the conf,
# unchecked (run 5, F1). Reported in one line, with the command for once it has landed.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
mkdir -p "$D/$OLD_DIR"; cp "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not copy the conf in $D"
B=$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')/$( [ "$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )" = "$B" ] && echo same)" "1/same" "auto, the old conf still there, a stale copy: exit 0, and no hook copy changed"
say "$(ctx <<<"$J" | grep -c "^⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies while $OLD_DIR/flight-rules.conf is still there. On a branch, once .flight-rules/conf has landed: bash .* --stale-only --this-checkout$")$(ctx <<<"$J" | grep -c '🔁\|cannot update the git hooks here\|git mv')" "10" "…said in one line, with the command for once the conf has landed, and not as a protected branch"
# Every copy current: the hold says nothing (run 6).
cp "$T/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')$(ctx <<<"$J" | grep -c 'HOOK_SYNC')$(ctx <<<"$J" | grep -c 'no longer reads')" "101" "auto, the old conf still there, every copy current: exit 0, nothing from the sync, beside the doctor's ❌"
# …and what the sync says elsewhere it says here too: a copy it could not read, and
# uncommitted changes (run 6, F1). Root reads a mode-000 file: skipped there.
chmod 000 "$D/.flight-rules/hooks/post-merge"; : > "$D/.flight-rules/hooks/notes.txt"
if [ -r "$D/.flight-rules/hooks/post-merge" ]; then
  echo "  ⏭️  the hold, an unreadable hook: skipped — running as root, a mode-000 file is readable"
else
  rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
  J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  say "$(ctx <<<"$J" | grep -c '^rc=0$')$(usr <<<"$J" | grep -c 'HOOK_SYNC=auto could not check every git hook')$(usr <<<"$J" | grep -c 'post-merge: unreadable — could not check it')$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "1111" "auto, the old conf still there, an unreadable copy and an uncommitted file: exit 0, both said"
fi
# …and with a copy behind as well, the usual state during the move: the one line, and
# the copy it could not read still named (run 7, F1).
if [ ! -r "$D/.flight-rules/hooks/post-merge" ]; then
  rm -f "$D/.flight-rules/hooks/notes.txt"; stale "$D" commit-msg; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
  J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  say "$(ctx <<<"$J" | grep -c '^rc=0$')$(usr <<<"$J" | grep -c '^⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies while')$(usr <<<"$J" | grep -c 'post-merge: unreadable — could not check it')" "111" "auto, the old conf still there, a copy behind and one unreadable: exit 0, the one line, and the unreadable copy named"
fi
chmod 644 "$D/.flight-rules/hooks/post-merge"
# …and a check that failed: core.hooksPath outside the repository (run 6, F1).
X=$(tmpd); cp -R "$D/.flight-rules/hooks/." "$X/"; rm -f "$X/notes.txt"; git -C "$D" config core.hooksPath "$X"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')$(ctx <<<"$J" | grep -c 'HOOK_SYNC=auto could not check the git hooks:')$(ctx <<<"$J" | grep -c 'could not update the git hooks')" "110" "auto, the old conf still there, core.hooksPath outside the repository: exit 0, the failed check said as a check, not an update (run 7)"
rm -rf "$D" "$X"
# A branch that moves the old conf with git mv, not a copy: no old conf in the checkout,
# and the integration branch's only conf still the old one. Read in the checkout alone,
# the hold lifted, auto synced 0.30.0's hooks onto the branch that moves the conf, and the
# merge that landed both ran the incoming hooks on the target's defaults: an unstamped
# merge landed on a protected trunk (0.30.0 release review, 2b: G1). Held while the
# integration branch named in the conf (trunk) has the old conf and not the new one.
D=$(mkrepo); GD=(git -C "$D" -c core.hooksPath=/dev/null)
mkdir -p "$D/$OLD_DIR"; "${GD[@]}" mv .flight-rules/conf "$OLD_DIR/flight-rules.conf" && "${GD[@]}" commit -qm "chore: the old layout's conf" || die "could not commit the old conf on trunk in $D"
"${GD[@]}" checkout -qb chore/move-conf && "${GD[@]}" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf || die "could not move the conf in $D"
printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"; stale "$D" commit-msg; "${GD[@]}" add -A && "${GD[@]}" commit -qm "chore: move the conf" || die "could not commit the move in $D"
B=$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')/$( [ "$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )" = "$B" ] && echo same)" "1/same" "auto, a branch that moved the old conf with git mv, trunk's only conf still the old one: exit 0, and no hook copy changed"
say "$(ctx <<<"$J" | grep -c "^⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies while trunk:$OLD_DIR/flight-rules.conf is still there. If this branch moved it with git mv, make that a copy: put the old conf back beside the new one, and keep both. On a branch, once .flight-rules/conf has landed: bash .* --stale-only --this-checkout$")$(ctx <<<"$J" | grep -c '🔁')" "10" "…said in the hold's one line, naming trunk's old conf, and that a git mv is made a copy (F6)"
# Once trunk has the new conf beside the old one (step 1 landed), the hold lifts.
# -f: where the hold failed, the sync's rewrite would otherwise stop the checkout.
"${GD[@]}" checkout -qf trunk && cp "$D/$OLD_DIR/flight-rules.conf" "$D/.flight-rules/conf" && "${GD[@]}" add -A && "${GD[@]}" commit -qm "chore: add the new conf" && "${GD[@]}" checkout -q chore/move-conf || die "could not land the new conf on trunk in $D"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')$(ctx <<<"$J" | grep -c 'HOOK_SYNC=auto updated git hooks')$(ctx <<<"$J" | grep -c 'does not update the git hook copies while')" "110" "…and once trunk has the new conf beside it, auto syncs"
rm -rf "$D"
# On a protected branch the hold is said in that branch's own report, beside its name and
# its route: in a line of its own it named neither (run 7). The fixture's trunk is protected.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
mkdir -p "$D/$OLD_DIR"; cp "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not copy the conf in $D"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: stale" --no-verify
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'cannot update the git hooks here: this checkout is on "trunk", a protected branch')$(usr <<<"$J" | grep -c 'git worktree add')$(usr <<<"$J" | grep -cx "Not before .flight-rules/conf has landed beside $OLD_DIR/flight-rules.conf: HOOK_SYNC=auto does not update the copies while that file is still there.")$(usr <<<"$J" | grep -c '^⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies')" "11110" "auto, the old conf still there, on a protected branch: the branch, its route and the hold said together, not the hold's line alone"
say "$(usr <<<"$J" | grep -n "^Not before \|git worktree add" | head -1 | grep -c 'Not before')" "1" "…the wait said before the commands it applies to (run 8)"
# …and a check that failed there is a check, not an update (run 7).
X=$(tmpd); cp -R "$D/.flight-rules/hooks/." "$X/"; git -C "$D" config core.hooksPath "$X"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'HOOK_SYNC=auto could not check the git hooks:')$(usr <<<"$J" | grep -c 'could not update the git hooks')" "110" "…core.hooksPath outside the repository there: the failed check said as a check"
rm -rf "$D" "$X"
# Mid-merge, the hold holds and is said, in each route: on step 1's own branch, not
# protected, the plain command "once it is finished" came with no word of it, and run
# there it landed the copies with the conf in one unchecked merge (0.30.0 release review,
# B2). The wait comes before the command it applies to, as outside a merge (run 8). From
# a plugin path with ß and a space, so each command is matched as shq quotes it.
U8B=$(utf8_locale); U2=$(tmpd)/"Stra ße"; mkdir -p "$U2" && cp -R "$T/." "$U2/" || die "could not lay out the ß plugin"
WAIT="Not before .flight-rules/conf has landed beside $OLD_DIR/flight-rules.conf: HOOK_SYNC=auto does not update the copies while that file is still there."
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
mkdir -p "$D/$OLD_DIR"; cp "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not copy the conf in $D"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: step 1" --no-verify
git -C "$D" checkout -qb feature/c; echo c > "$D/f.txt"; git -C "$D" commit -qam "chore: c" --no-verify
git -C "$D" checkout -q trunk; echo t > "$D/f.txt"; git -C "$D" commit -qam "chore: t" --no-verify
git -C "$D" merge --no-verify feature/c >/dev/null 2>&1
[ -f "$(git -C "$D" rev-parse --absolute-git-dir)/MERGE_HEAD" ] || die "the merge did not stop on a conflict in $D"
PLAIN="  bash $(shq "$U2/hooks/git/install.sh") --from $(shq "$U2/hooks/git") --stale-only"
J=$( (cd "$D" && FLIGHT_RULES_PROTECTED_BRANCHES='^main$' LC_ALL=$U8B HOME="$D/fakehome" bash "$U2/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'skipped the git hooks: a merge is in progress. Once it is finished, run this on a branch')$(usr <<<"$J" | grep -cxF "$WAIT")$(usr <<<"$J" | grep -cxF "$PLAIN --this-checkout")$(usr <<<"$J" | grep -cxF "$PLAIN")" "11110" "auto, the old conf still there, mid-merge on a branch not protected: the hold said, the worktree form, not the plain one"
say "$(usr <<<"$J" | grep -n "^Not before \|^  bash " | head -1 | grep -c 'Not before')" "1" "…the wait before the command"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && LC_ALL=$U8B HOME="$D/fakehome" bash "$U2/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'a merge is in progress, on "trunk", a protected branch')$(usr <<<"$J" | grep -cxF "$WAIT")$(usr <<<"$J" | grep -c 'git worktree add')" "1111" "…mid-merge on a protected branch: the route, with the hold said"
say "$(usr <<<"$J" | grep -n "^Not before \|git worktree add" | head -1 | grep -c 'Not before')" "1" "…the wait before the route's commands"
git -C "$D" merge --abort >/dev/null 2>&1 || die "could not abort the merge in $D"
git -C "$D" bisect start trunk trunk~2 >/dev/null 2>&1 || die "could not start a bisect in $D"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && LC_ALL=$U8B HOME="$D/fakehome" bash "$U2/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'a bisect is in progress, on "trunk", a protected branch')$(usr <<<"$J" | grep -cxF "$WAIT")$(usr <<<"$J" | grep -cxF "$PLAIN --this-checkout")" "1111" "…mid-bisect on a protected branch: the one line, with the hold said"
say "$(usr <<<"$J" | grep -n "^Not before \|^  bash " | head -1 | grep -c 'Not before')" "1" "…the wait before the command"
rm -rf "$D" "$(dirname "$U2")"
# …and, every copy current, compared first and nothing said, as outside a merge: it
# printed the hold every session until the merge ended (Fable's review of
# fix/doctor-session, F7).
D=$(mkrepo); printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
mkdir -p "$D/$OLD_DIR"; cp "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not copy the conf in $D"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: step 1" --no-verify
git -C "$D" checkout -qb feature/c; echo c > "$D/f.txt"; git -C "$D" commit -qam "chore: c" --no-verify
git -C "$D" checkout -q trunk; echo t > "$D/f.txt"; git -C "$D" commit -qam "chore: t" --no-verify
git -C "$D" merge --no-verify feature/c >/dev/null 2>&1
[ -f "$(git -C "$D" rev-parse --absolute-git-dir)/MERGE_HEAD" ] || die "the merge did not stop on a conflict in $D"
J=$( (cd "$D" && FLIGHT_RULES_PROTECTED_BRANCHES='^main$' HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(grep -c 'HOOK_SYNC' <<<"$J")$(ctx <<<"$J" | grep -c 'flight-rules doctor')" "101" "auto, the old conf still there, mid-merge off a protected branch, every copy current: exit 0, nothing from the sync, beside the doctor's ❌"
rm -rf "$D"
# A fresh clone has origin's integration branch and often no local one: the hold read
# only refs/heads/, so on a branch that moved the conf with git mv it lifted there, and
# auto synced (0.30.0 release review, U4). Read from origin's where there is no local one.
say "$(sed -n '/^old_conf_only_on() {/,/^}/p' "$HOOK")" "$(sed -n '/^old_conf_only_on() {/,/^}/p' "$H/../flight-rules-doctor.sh")" "old_conf_only_on is the doctor's, verbatim"
say "$(sed -n '/^old_conf_only_on() {/,/^}/p' "$HOOK" | grep -c .)" "20" "…and is there to compare (20 lines)"
A=$(mkrepo); GA=(git -C "$A" -c core.hooksPath=/dev/null)
mkdir -p "$A/$OLD_DIR"; "${GA[@]}" mv .flight-rules/conf "$OLD_DIR/flight-rules.conf" && "${GA[@]}" commit -qm "chore: the old layout's conf" || die "could not commit the old conf in $A"
D=$(tmpd)/clone; git -c core.hooksPath=/dev/null clone -q "$A" "$D" || die "could not clone $A"
GD=(git -C "$D" -c core.hooksPath=/dev/null); git -C "$D" config user.email t@t.t; git -C "$D" config user.name t
git -C "$D" config core.hooksPath .flight-rules/hooks; git -C "$D" config merge.ff false
"${GD[@]}" checkout -qb chore/move-conf && "${GD[@]}" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf || die "could not move the conf in $D"
printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"; stale "$D" commit-msg; "${GD[@]}" add -A && "${GD[@]}" commit -qm "chore: move the conf" && "${GD[@]}" branch -qD trunk || die "could not commit the move in $D"
[ -z "$(git -C "$D" rev-parse -q --verify refs/heads/trunk)" ] && git -C "$D" rev-parse -q --verify refs/remotes/origin/trunk >/dev/null || die "the clone does not have origin/trunk alone"
B=$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')/$( [ "$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )" = "$B" ] && echo same)" "1/same" "auto, a clone with origin/trunk and no local trunk, the old conf moved with git mv: exit 0, and no hook copy changed"
say "$(ctx <<<"$J" | grep -c "^⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies while origin/trunk:$OLD_DIR/flight-rules.conf is still there. Your local trunk may be behind or diverged from its remote: fetch and pull it. If this branch moved it with git mv, make that a copy: put the old conf back beside the new one, and keep both. On a branch, once .flight-rules/conf has landed: bash .* --stale-only --this-checkout$")$(ctx <<<"$J" | grep -c '🔁')" "10" "…said in the hold's one line, naming origin/trunk's old conf, and that it may be behind (F4)"
rm -rf "$A" "$(dirname "$D")"
# A fully moved project whose local integration branch is behind, still at an old-layout
# commit: held, and told nothing of why (Fable's review of fix/release-2b, F3). Not held
# where the upstream it is behind has the new conf; held where the upstream cannot be
# read, and said to be perhaps behind.
A=$(mkrepo); GA=(git -C "$A" -c core.hooksPath=/dev/null)
mkdir -p "$A/$OLD_DIR"; "${GA[@]}" mv .flight-rules/conf "$OLD_DIR/flight-rules.conf" && "${GA[@]}" commit -qm "chore: the old layout's conf" || die "could not commit the old conf in $A"
D=$(tmpd)/clone; git -c core.hooksPath=/dev/null clone -q "$A" "$D" || die "could not clone $A"
"${GA[@]}" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GA[@]}" commit -qm "chore: moved" || die "could not move the conf in $A"
GD=(git -C "$D" -c core.hooksPath=/dev/null); git -C "$D" config user.email t@t.t; git -C "$D" config user.name t
git -C "$D" config core.hooksPath .flight-rules/hooks; git -C "$D" config merge.ff false
"${GD[@]}" fetch -q origin && "${GD[@]}" checkout -qb feature/x origin/trunk || die "could not branch from origin/trunk in $D"
printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"; stale "$D" commit-msg; "${GD[@]}" add -A && "${GD[@]}" commit -qm "chore: on x" || die "could not commit in $D"
[ "$(git -C "$D" rev-parse trunk)" != "$(git -C "$D" rev-parse origin/trunk)" ] && git -C "$D" cat-file -e "trunk:$OLD_DIR/flight-rules.conf" || die "the clone's trunk is not behind at the old layout"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')$(ctx <<<"$J" | grep -c 'HOOK_SYNC=auto updated git hooks')$(ctx <<<"$J" | grep -c 'does not update the git hook copies while')" "110" "auto, moved, the local trunk behind an origin/trunk that has the new conf: not held, it syncs"
git -C "$D" update-ref -d refs/remotes/origin/trunk || die "could not drop origin/trunk in $D"
stale "$D" commit-msg; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
B=$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')/$( [ "$( (cd "$D/.flight-rules/hooks" && cksum * 2>/dev/null) )" = "$B" ] && echo same)" "1/same" "…its upstream unreadable: exit 0, held, no hook copy changed"
say "$(ctx <<<"$J" | grep -c "^⏸️ flight-rules HOOK_SYNC=auto does not update the git hook copies while trunk:$OLD_DIR/flight-rules.conf is still there. Your local trunk may be behind or diverged from its remote: fetch and pull it. If this branch moved it with git mv, make that a copy: put the old conf back beside the new one, and keep both.")" "1" "…and said to be perhaps behind, to pull it"
rm -rf "$A" "$(dirname "$D")"
# What lifts the hold is narrow, and each condition is held here (Fable's review of
# fix/doctor-session, F1–F4): the local integration branch behind (not diverged from)
# an upstream that has the new conf, and that upstream the same branch on the branch's
# own remote. A diverged branch, an upstream without the new conf, or one that is another
# branch holds; so does a clone whose one remote is not named origin. Where the branch
# may be behind or diverged, the hold says to fetch and pull it; a never-pushed one is
# not told to.
# hold_clone [git clone options]: an origin whose trunk has only the old conf, and a clone
# of it on feature/x, the conf moved there with git mv, HOOK_SYNC=auto, a copy behind.
hold_clone() {
  local a d; a=$(mkrepo); d=$(tmpd)/clone
  mkdir -p "$a/$OLD_DIR"; git -C "$a" -c core.hooksPath=/dev/null mv .flight-rules/conf "$OLD_DIR/flight-rules.conf" \
    && git -C "$a" -c core.hooksPath=/dev/null commit -qm "chore: the old layout's conf" || die "could not commit the old conf in $a"
  git -c core.hooksPath=/dev/null clone -q "$@" "$a" "$d" || die "could not clone $a"
  git -C "$d" config user.email t@t.t; git -C "$d" config user.name t; git -C "$d" config core.hooksPath .flight-rules/hooks; git -C "$d" config merge.ff false
  git -C "$d" -c core.hooksPath=/dev/null checkout -qb feature/x && git -C "$d" -c core.hooksPath=/dev/null mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf || die "could not move the conf in $d"
  printf 'HOOK_SYNC=auto\n' >> "$d/.flight-rules/conf"; stale "$d" commit-msg
  git -C "$d" -c core.hooksPath=/dev/null add -A && git -C "$d" -c core.hooksPath=/dev/null commit -qm "chore: moved here" || die "could not commit in $d"
  printf '%s\n%s' "$a" "$d"
}
# held <clone>: "<held><note>": 1 where the hold line is said, 1 where it says to fetch and pull.
held() {
  local j; j=$( (cd "$1" && HOME="$1/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  printf '%s%s%s' "$(ctx <<<"$j" | grep -c '^rc=0$')" "$(ctx <<<"$j" | grep -c 'does not update the git hook copies while')" "$(ctx <<<"$j" | grep -c '^⏸️ .*may be behind or diverged from its remote: fetch and pull it')"
}
GC=(-c core.hooksPath=/dev/null)
# Diverged: origin's trunk has the new conf, and the local trunk a commit origin lacks.
P=$(hold_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$A" "${GC[@]}" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && git -C "$A" "${GC[@]}" commit -qm "chore: moved" || die "could not move the conf in $A"
git -C "$D" "${GC[@]}" fetch -q origin && git -C "$D" update-ref refs/heads/trunk "$(git -C "$D" commit-tree -p trunk -m "chore: local" "trunk^{tree}")" || die "could not diverge trunk in $D"
say "$(held "$D")" "111" "auto, the local trunk diverged from an origin/trunk that has the new conf: held, and told to fetch and pull it"
rm -rf "$A" "$(dirname "$D")"
# Behind an upstream that has not got the new conf either: held, and nothing to pull.
P=$(hold_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$A" "${GC[@]}" commit -q --allow-empty -m "chore: more" && git -C "$D" "${GC[@]}" fetch -q origin || die "could not move origin's trunk on in $D"
say "$(held "$D")" "110" "…behind an origin/trunk that has not got the new conf: held, no word of pulling"
rm -rf "$A" "$(dirname "$D")"
# Tracking another branch (checkout -b trunk origin/main): held, even where trunk on the
# remote has the new conf, for the branch it tracks is not the integration branch (F2).
P=$(hold_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$A" "${GC[@]}" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && git -C "$A" "${GC[@]}" commit -qm "chore: moved" && git -C "$A" "${GC[@]}" branch main || die "could not move the conf, and branch main, in $A"
git -C "$D" "${GC[@]}" fetch -q origin && git -C "$D" branch -q -u origin/main trunk || die "could not point trunk at origin/main in $D"
say "$(held "$D")" "110" "…the local trunk tracking origin/main, though origin/trunk and origin/main both have the new conf: held"
rm -rf "$A" "$(dirname "$D")"
# The one remote named upstream, no local trunk: read there, held, and told to fetch.
P=$(hold_clone -o upstream); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$D" branch -qD trunk || die "could not drop trunk in $D"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')$(ctx <<<"$J" | grep -c "while upstream/trunk:$OLD_DIR/flight-rules.conf is still there. Your local trunk may be behind or diverged from its remote: fetch and pull it.")" "11" "…the one remote named upstream and no local trunk: held, read from upstream/trunk"
rm -rf "$A" "$(dirname "$D")"
# Never pushed: no upstream, and none on the remote: held, and not told to pull.
P=$(hold_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$D" branch -q --unset-upstream trunk && git -C "$D" update-ref -d refs/remotes/origin/trunk || die "could not unpush trunk in $D"
say "$(held "$D")" "110" "…a never-pushed trunk: held, no word of pulling"
rm -rf "$A" "$(dirname "$D")"
# One table of folders, through the doctor and session start (code-design review, K2): is
# the folder core.hooksPath names flight-rules'? Both scripts hold one ours_folder and
# hook_marker, verbatim (install.sh holds the same test, compared in its own suite).
# Flight-rules' — a ❌ from neither for the folder, and session start's sync writes into
# it; not — the doctor's ❌ that it is not flight-rules' folder, and no sync.
say "$(sed -n '/^ours_folder() {/,/^}/p' "$HOOK")" "$(sed -n '/^ours_folder() {/,/^}/p' "$H/../flight-rules-doctor.sh")" "ours_folder is the doctor's, verbatim"
say "$(sed -n '/^hook_marker() {/,/^}/p' "$HOOK")" "$(sed -n '/^hook_marker() {/,/^}/p' "$H/../flight-rules-doctor.sh")" "…and so is hook_marker"
say "$(sed -n '/^ours_folder() {/,/^}/p' "$HOOK" | grep -c .):$(sed -n '/^hook_marker() {/,/^}/p' "$HOOK" | grep -c .)" "13:25" "…both there to compare"
# The shared table: fix/git-hooks (c0b1b03) put ours_folder_cases in test-lib.sh and runs
# install.sh's ours_folder over every row. This branch does not have that commit, so its
# rows are copied here as k2_cases, verbatim but for the name; the doctor's and session
# start's ours_folder are run over every row, so all three agree on one table. Unified
# into test-lib.sh's when the branches merge (coordinator, 2026-12-06).
k2_cases() {
  local d="$1" g="$2" f
  mkdir -p "$d/.flight-rules/hooks" "$d/empty" "$d/samples" "$d/project" "$d/fr-hook" "$d/chain-only" \
    "$d/scan-pre-commit" "$d/not-exec" "$d/.husky/_" || die "could not make the ours_folder fixtures in $d"
  printf '#!/bin/sh\n' > "$d/.flight-rules/hooks/commit-msg"; chmod +x "$d/.flight-rules/hooks/commit-msg"
  printf '#!/bin/sh\n' > "$d/samples/commit-msg.sample"; chmod +x "$d/samples/commit-msg.sample"
  printf '#!/bin/sh\necho ours\n' > "$d/project/commit-msg"; chmod +x "$d/project/commit-msg"
  cp "$g/pre-merge-commit" "$d/fr-hook/" && cp "$d/project/commit-msg" "$d/fr-hook/" || die "could not copy into $d/fr-hook"
  cp "$g/flight-rules-chain.sh" "$d/project/commit-msg" "$d/chain-only/" || die "could not copy into $d/chain-only"
  printf '#!/bin/sh\n# our own scan: it refuses a PRIVATE %s line\n' KEY > "$d/scan-pre-commit/pre-commit"; chmod +x "$d/scan-pre-commit/pre-commit"
  printf '#!/bin/sh\n' > "$d/not-exec/commit-msg"
  for f in h commit-msg pre-commit; do printf '#!/bin/sh\n. "$(dirname "$0")/h"\n' > "$d/.husky/_/$f"; chmod +x "$d/.husky/_/$f"; done
  printf '%s\n' \
    "ours $d/.flight-rules/hooks .flight-rules/hooks, whatever it holds" \
    "ours $d/missing a folder not made yet" \
    "ours $d/empty an empty folder" \
    "ours $d/samples only a .sample" \
    "theirs $d/project a project's own commit-msg" \
    "ours $d/fr-hook flight-rules' pre-merge-commit beside a project's hook" \
    "ours $d/chain-only flight-rules' chain file beside a project's hook" \
    "theirs $d/scan-pre-commit a project's pre-commit that names a private key" \
    "ours $d/not-exec a hook that is not executable" \
    "theirs $d/.husky/_ husky's stubs"
}
K2D=$(tmpd); K2ROWS=$(k2_cases "$K2D" "$H/../git")
[ "$(grep -c . <<<"$K2ROWS")" = 10 ] || die "the shared ours_folder table did not build ten rows"
for side in "$HOOK" "$H/../flight-rules-doctor.sh"; do
  wrong=$( eval "$(sed -n '/^hook_marker() {/,/^}/p' "$side")"; eval "$(sed -n '/^ours_folder() {/,/^}/p' "$side")"
           while read -r want path what; do
             if ours_folder "$path" "$K2D"; then got=ours; else got=theirs; fi
             [ "$got" = "$want" ] || printf '%s (%s); ' "$what" "$got"
           done <<<"$K2ROWS"; echo end )
  say "$wrong" "end" "every row of the shared table: $(basename "$side")'s ours_folder answers as install.sh's does"
done
rm -rf "$K2D"
k2_fr() { cp "$H/../git/$1" "$2/" || die "could not copy $1 into $2"; }
k2_own() { printf '#!/bin/sh\nexit 0\n' > "$2/$1" && chmod +x "$2/$1" || die "could not write $1 in $2"; }
# k2_fold <row> <repo>: lays out the row's folder, and prints the core.hooksPath to set.
k2_fold() {
  local F="$2/hk" h; mkdir -p "$F"
  case "$1" in
    its-own-path) for h in pre-merge-commit pre-rebase reference-transaction post-merge commit-msg pre-push flight-rules-chain.sh; do rm -f "$2/.flight-rules/hooks/$h"; done
                  k2_own lint "$2/.flight-rules/hooks"; printf '.flight-rules/hooks' ;;
    the-gate)     k2_fr pre-merge-commit "$F"; k2_own commit-msg "$F"; printf hk ;;
    post-merge)   k2_fr post-merge "$F"; k2_own commit-msg "$F"; printf hk ;;
    the-chain)    k2_fr flight-rules-chain.sh "$F"; k2_own pre-commit "$F"; printf hk ;;
    pre-commit)   k2_fr pre-commit "$F"; chmod +x "$F/pre-commit"; printf hk ;;
    projects-own) k2_own commit-msg "$F"; printf hk ;;
    samples)      k2_own commit-msg.sample "$F"; printf 'x\n' > "$F/notes"; printf hk ;;
    empty)        printf hk ;;
    *)            die "no such row: $1" ;;
  esac
}
for row in its-own-path:1 the-gate:1 post-merge:1 the-chain:1 pre-commit:0 projects-own:0 samples:1 empty:1; do
  name=${row%:*}; want=${row##*:}
  D=$(mkrepo); printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
  git -C "$D" config core.hooksPath "$(k2_fold "$name" "$D")"
  DOC=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/flight-rules-doctor.sh" 2>&1) )
  J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  d=1; grep -q "is not flight-rules' folder\|holds hooks that are not flight-rules'" <<<"$DOC" && d=0
  say "$(grep -c '^rc=0$' <<<"$J")$(grep -c 'core.hooksPath' <<<"$DOC" | sed 's/^[1-9][0-9]*$/ran/'):$d:$(ctx <<<"$J" | grep -c 'HOOK_SYNC=auto updated git hooks')" "1ran:$want:$want" "the folder ($name): $([ "$want" = 1 ] && echo "flight-rules'" || echo "not flight-rules'"), to the doctor and to session start alike"
  rm -rf "$D"
done
# T45 (#111): core.hooksPath taken back by the project's own folder (a hook manager's
# install does this): not flight-rules' to sync, nor its changes to report.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
mkdir -p "$D/.githooks" && printf '#!/bin/sh\nexit 0\n' > "$D/.githooks/commit-msg" && chmod +x "$D/.githooks/commit-msg" || die "could not lay out .githooks"
git -C "$D" config core.hooksPath .githooks; B1=$( (cd "$D/.githooks" && cksum *) ); B2=$(cksum < "$D/.flight-rules/hooks/commit-msg")
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "T45: core.hooksPath=.githooks, the project's own, auto: the hook exits 0"
say "$(ctx <<<"$J" | grep -c '🔁\|flight-rules HOOK_SYNC=auto\|uncommitted changes')" "0" "…the sync says nothing, and reports no changes in the project's folder"
say "$( (cd "$D/.githooks" && cksum *) )|$(cksum < "$D/.flight-rules/hooks/commit-msg")" "$B1|$B2" "…and writes nothing, in either folder"
say "$(usr <<<"$J" | grep -c "core.hooksPath=.githooks is not flight-rules' folder")" "1" "…while doctor's one ❌ for it is on screen, with the command"
rm -rf "$D"
# A custom flight-rules folder that lost pre-merge-commit is still flight-rules', by its
# other hooks: the sync puts the merge gate back, as 0.29.0's did (#111 review, V7).
D=$(mkrepo); printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^nope$\n' >> "$D/.flight-rules/conf"
mv "$D/.flight-rules/hooks" "$D/tools-hk" && mkdir -p "$D/.flight-rules/hooks/agent" && mv "$D/tools-hk/agent" "$D/.flight-rules/hooks/" || die "could not lay out tools-hk"
git -C "$D" config core.hooksPath tools-hk; rm "$D/tools-hk/pre-merge-commit"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')/$(cmp -s "$D/tools-hk/pre-merge-commit" "$T/hooks/git/pre-merge-commit" && echo back)" "1/back" "a custom folder missing pre-merge-commit, auto: the sync copies it back in"
rm -rf "$D"
# A headless session syncs (the clone is protected at once) but its notice reaches no
# screen, and the next attended session found the hooks current and said nothing of the
# uncommitted diff (final release /dg, 2026-10-17). It now says so, on screen.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: hooks" --no-verify
OUT=$( { (cd "$D" && CLAUDE_CODE_SESSION_ATTENDED=0 HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; } | ctx)
say "$(grep -c 'synced commit-msg' <<<"$OUT")" "1" "headless, auto: the stale hook is synced"
say "$(grep -c 'git hooks have uncommitted changes' <<<"$OUT")" "0" "…and headless is not told twice"
J=$( (cd "$D" && env -u CLAUDE_CODE_SESSION_ATTENDED HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c 'rc=0')" "1" "the attended session after it exits 0"
say "$(ctx <<<"$J" | grep -c 'updated git hooks')" "0" "…finds nothing left to sync"
say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "1" "…and says on screen the hooks have uncommitted changes"
say "$(usr <<<"$J" | grep -c 'M .flight-rules/hooks/commit-msg')" "1" "…naming the file"
git -C "$D" add .flight-rules/hooks && git -C "$D" commit -qm "chore: synced" --no-verify
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "0" "…and once committed, says nothing"
say "$(grep -c '^rc=0$' <<<"$J")" "1" "…exiting 0"
rm -rf "$D"
# Without the key: reported, not written.
D=$(mkrepo); stale "$D" commit-msg
OUT=$(PRUN)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "unset: the hook exits 0"
say "$(grep -c 'updated git hooks' <<<"$OUT")" "0" "unset: nothing is synced"
say "$(grep -c 'commit-msg is the flight-rules 0.0.1 copy' <<<"$OUT")" "1" "…and doctor reports the stale hook instead"
rm -rf "$D"
# auto with no hooks installed at all: that is the owner's install step, not a sync.
D=$(mkrepo); git -C "$D" config --unset core.hooksPath; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
OUT=$(PRUN)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, no core.hooksPath: the hook exits 0"
say "$(grep -c 'updated git hooks\|could not update' <<<"$OUT")" "0" "…syncs nothing and reports no failure"
say "$(grep -c 'core.hooksPath is not set' <<<"$OUT")" "1" "…doctor says the hooks are not installed"
rm -rf "$D"
# A GLOBAL core.hooksPath only: `git config core.hooksPath` said "set", and the sync
# wrote the hooks into ~/.githooks (review, 2026-10-12). Local config is the gate.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" config --unset core.hooksPath; mkdir -p "$D/fakehome/githooks"
printf '[core]\n\thooksPath = %s\n' "$D/fakehome/githooks" > "$D/fakehome/.gitconfig"
OUT=$(PRUN)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, global hooksPath only: the hook exits 0"
say "$(grep -c 'updated git hooks\|could not update' <<<"$OUT")" "0" "…syncs nothing and reports no failure"
say "$(ls "$D/fakehome/githooks" | wc -l | tr -d ' ')" "0" "…and writes nothing into the global directory"
# Doctor reads git's EFFECTIVE config, as git does: the global directory is where git
# runs hooks from, and it lacks the flight-rules ones — the honest diagnosis.
say "$(grep -c 'missing from' <<<"$OUT")" "7" "…while doctor reports the global directory as missing every hook"
rm -rf "$D"
# A session in a linked worktree, with the usual install: an absolute core.hooksPath into
# the main checkout, shared by every worktree. Not synced from here, and said as such
# with the command for the main checkout — it read "outside this repository; sync it by
# hand", and a downstream project's worktree sessions never synced (#87, 2026-10-18).
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: auto" --no-verify
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b fix/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
OUT=$( { (cd "$D/.flight-rules/worktrees/wt" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; } | ctx)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, in a worktree, hooks in the main checkout: the hook exits 0"
say "$(grep -c 'could not update the git hooks' <<<"$OUT")" "1" "…says it did not sync"
say "$(grep -cF "is in the main checkout, $D," <<<"$OUT")" "1" "…because the hooks are the main checkout's"
say "$(grep -c 'outside this repository' <<<"$OUT")" "0" "…not because they are outside the repository"
say "$(grep -E '^[[:space:]]+bash ' <<<"$OUT" | grep -cF "bash $(shq "$T/hooks/git/install.sh") --from $(shq "$T/hooks/git") --stale-only --this-checkout")" "1" "…and gives the command for this worktree's copy, its paths shell-quoted"
say "$(cmp -s "$D/.flight-rules/hooks/commit-msg" "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" && echo stale)" "stale" "…leaving the main checkout's copy as it was"
rm -rf "$D"
# …and with every copy there current, nothing to say: the warning came every day
# regardless (#93, 2026-10-21).
D=$(mkrepo); cp "$H/../git/install.sh" "$D/.flight-rules/hooks/"; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: auto" --no-verify
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b fix/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
WT() { (cd "$D/.flight-rules/worktrees/wt" && rm -f "$D"/fakehome/.claude/hooks/.worktree-check-* && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; }
J=$(WT)
say "$(grep -c 'could not update the git hooks\|main checkout' <<<"$J")" "0" "auto, in a worktree, current hooks in the main checkout: says nothing about the sync"
say "$(grep -c '^rc=0$' <<<"$J")" "1" "…exiting 0"
# The silence is a decision, not a path never reached (#93 batch review, B4; the exit
# status above says only that the hook did not die): the same fixture with one stale copy
# gets the main-checkout command on screen.
stale "$D" commit-msg; git -C "$D" commit -qam "chore: stale" --no-verify
say "$(WT | usr | grep -c 'is in the main checkout')" "1" "…while one stale copy there, same fixture, gets the main-checkout command on screen"
# A worktree session asked `git status` about a path in the main checkout, which git
# refuses (exit 128); 2>/dev/null made that "no uncommitted changes" (#93 batch review,
# B8). It now asks from the directory that holds the hooks.
cp "$H/../git/commit-msg" "$D/.flight-rules/hooks/commit-msg"; git -C "$D" commit -qam "chore: current" --no-verify
echo '# flight-rules: adapted' >> "$D/.flight-rules/hooks/post-merge"
J=$(WT)
say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "1" "…an uncommitted change to a hook in the main checkout: said on screen from the worktree"
say "$(usr <<<"$J" | grep -c 'M .flight-rules/hooks/post-merge')" "1" "…naming the file"
say "$(usr <<<"$J" | grep -cF "in $D")" "1" "…and the checkout it is in"
# A status git cannot answer is said, with git's reason, not read as clean (second
# review, C3): the main checkout's index corrupted, asked from the worktree.
git -C "$D" checkout -q -- .flight-rules/hooks/post-merge; cp "$D/.git/index" "$D/index.bak"; printf 'x' > "$D/.git/index"
J=$(WT)
mv "$D/index.bak" "$D/.git/index"
say "$(usr <<<"$J" | grep -c "could not fully check the git hooks in $D for uncommitted changes")" "1" "…a status that fails: said on screen as not checked, naming the checkout"
say "$(usr <<<"$J" | grep -c 'fatal:')" "1" "…with git's reason"
say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "0" "…and not as uncommitted changes"
rm -rf "$D"
# No install.sh in the main checkout at all — nothing needs it, and doctor does not
# name it — was a "could not update" every day from every worktree (second review, C1).
D=$(mkrepo); rm -f "$D/.flight-rules/hooks/install.sh"; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: auto" --no-verify
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b fix/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
J=$(WT)
say "$(grep -c 'could not update the git hooks\|main checkout\|install.sh: missing' <<<"$J")" "0" "auto, in a worktree, no install.sh in the main checkout, hooks current: says nothing about the sync"
say "$(grep -c '^rc=0$' <<<"$J")" "1" "…exiting 0"
stale "$D" commit-msg; git -C "$D" commit -qam "chore: stale" --no-verify
J=$(WT)
say "$(usr <<<"$J" | grep -c 'is in the main checkout')" "1" "…while a stale hook there, same fixture, still gets the main-checkout command"
say "$(usr <<<"$J" | grep -c 'install.sh: missing')" "0" "…without naming install.sh as missing"
rm -rf "$D"
# A status that succeeds but warns — an unreadable directory among the hooks — is a
# check that did not see everything: said as such, with the warning. Read with stdout it
# was shown as "uncommitted changes" (second review, C2); dropped, it was silence the
# suite pinned (third review, E1). Root reads a mode-000 directory, so git never warns.
D=$(mkrepo); cp "$H/../git/install.sh" "$D/.flight-rules/hooks/"; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: auto" --no-verify
mkdir -p "$D/.flight-rules/hooks/sub"; : > "$D/.flight-rules/hooks/sub/x"; chmod 000 "$D/.flight-rules/hooks/sub"
if [ -r "$D/.flight-rules/hooks/sub" ]; then
  chmod 755 "$D/.flight-rules/hooks/sub"
  echo "  ⏭️  a status that warns: skipped — running as root, a mode-000 directory is readable"
else
  J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?" )
  chmod 755 "$D/.flight-rules/hooks/sub"
  say "$(grep -c '^rc=0$' <<<"$J")" "1" "a status that warns but succeeds: session-start exits 0"
  say "$(usr <<<"$J" | grep -c 'could not fully check the git hooks for uncommitted changes')" "1" "…and says the hooks could not be fully checked"
  say "$(usr <<<"$J" | grep -c 'warning:')" "1" "…with git's warning"
  say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "0" "…not as uncommitted changes"
fi
rm -rf "$D/.flight-rules/hooks/sub"; echo '# flight-rules: adapted' >> "$D/.flight-rules/hooks/post-merge"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1) | usr | grep -c 'git hooks have uncommitted changes')" "1" "…while a real uncommitted change, same fixture, is still said"
# status.branch=true adds a `## trunk` line to --short: taken for git saying something,
# it was a false "could not fully check" every session (fix review, F2).
git -C "$D" config status.branch true
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?" )
say "$(grep -c '^rc=0$' <<<"$J")" "1" "status.branch=true: session-start exits 0"
say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "1" "…still says the uncommitted change"
say "$(usr <<<"$J" | grep -c 'could not fully check')" "0" "…and not that the hooks could not be checked"
# status.showUntrackedFiles=no hid an untracked file there — a hook the sync copied in
# (group A fix review, F12).
git -C "$D" config status.branch false; git -C "$D" checkout -q -- .flight-rules/hooks/post-merge
git -C "$D" config status.showUntrackedFiles no; : > "$D/.flight-rules/hooks/lint"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?" )
say "$(grep -c '^rc=0$' <<<"$J")" "1" "status.showUntrackedFiles=no: session-start exits 0"
say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "1" "…still says the hooks directory has changes"
say "$(usr <<<"$J" | grep -c '?? .flight-rules/hooks/lint')" "1" "…naming the untracked file"
rm -rf "$D"
# On a protected branch nothing is written: the diff could not be committed there, and
# `git restore` was refused as discarding work, so it blocked the merge that would land
# it (AppliHawk, 2026-10-21, #99). Compared only; behind is said, with the command for a
# branch; current is silent. The fixture's trunk is protected (PROTECTED_BRANCHES=^trunk$).
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: stale" --no-verify
BEFORE=$(cksum < "$D/.flight-rules/hooks/commit-msg")
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")" "1" "auto on a protected branch, a stale hook: exits 0"
say "$(usr <<<"$J" | grep -c 'cannot update the git hooks here: this checkout is on "trunk", a protected branch')" "1" "…says on screen it did not update them, and why"
# #179: in the worktree workflow the main checkout rests on the protected integration
# branch, so `auto` never wrote there and the one-line hint left AppliHawk's copies three
# releases behind (2026-11-09 to 11-17). Now it says `auto` cannot act here, prints the
# whole route, and says the paths are this version's (owner, 2026-11-25).
say "$(usr <<<"$J" | grep -c 'While it stays on one, `auto` only reports, and these copies change when a person runs the commands below')" "1" "…and that \`auto\` only reports while the checkout stays on one (#179)"
say "$(usr <<<"$J" | grep -c 'commit-msg: the flight-rules 0.0.1 copy — stale')" "1" "…naming the stale hook"
say "$(usr <<<"$J" | grep -c -- '--stale-only --this-checkout &&$')" "1" "…with the command for a worktree's branch"
say "$(usr <<<"$J" | grep -cxF "To update them, paste this whole; it stops at the first command that fails (the paths are flight-rules 9.9.9's; after a plugin update, use the ones printed then):")" "1" "…saying the paths are this plugin version's (#179)"
ROUTE=$(usr <<<"$J" | sed -n '/^To update them/,/^Then merge/p' | sed -n 's/^  //p')
WT="$D/.flight-rules/worktrees/flight-rules-hooks-9.9.9"
say "$(sed -n 1p <<<"$ROUTE")" "cd $(shq "$D") &&" "…the route: from the project's own top (#179; /dg of 6455659, Y3)"
say "$(sed -n 2p <<<"$ROUTE")" "git worktree add $(shq "$WT") -b chore/flight-rules-hooks-9.9.9 trunk &&" "…a worktree on a new branch, cut from this checkout's"
say "$(sed -n 3p <<<"$ROUTE")" "cd $(shq "$WT") &&" "…then into it"
say "$(sed -n 4p <<<"$ROUTE")" "bash $(shq "$T/hooks/git/install.sh") --from $(shq "$T/hooks/git") --stale-only --this-checkout &&" "…then the update there"
say "$(sed -n 5p <<<"$ROUTE")" "git add .flight-rules/hooks && git commit -m 'chore: flight-rules git hooks 9.9.9'" "…then the commit of the hooks folder"
say "$(grep -c . <<<"$ROUTE")" "5" "…five commands, one chain"
say "$(usr <<<"$J" | grep -cxF 'Then merge chore/flight-rules-hooks-9.9.9 into "trunk" the way this project merges into it.')" "1" "…and the merge, in the project's own way"
# Pasted as a person pastes it — plain bash, no -e, from a directory outside the project —
# it works: the branch holds the current hook, nothing else moved. Under bash -e the
# test hid that separate lines ran on past a failure (/dg of 6455659, F1).
TIP=$(git -C "$D" rev-parse trunk)
(cd / && HOME="$D/fakehome" bash -c "$ROUTE") >/dev/null 2>&1; RC=$?
say "$RC" "0" "…pasted from outside the project, without -e, the chain exits 0"
say "$(git -C "$D" show chore/flight-rules-hooks-9.9.9:.flight-rules/hooks/commit-msg 2>/dev/null | cksum)" "$(cksum < "$T/hooks/git/commit-msg")" "…the new branch holds the current commit-msg"
say "$(git -C "$D" diff --name-only trunk chore/flight-rules-hooks-9.9.9 2>&1)" ".flight-rules/hooks/commit-msg" "…and changes nothing else"
say "$(git -C "$D" rev-parse trunk)$(cksum < "$D/.flight-rules/hooks/commit-msg")" "$TIP$BEFORE" "…while trunk and this checkout's copy are untouched"
git -C "$D" worktree remove --force "$WT" >/dev/null 2>&1
# Pasted again once its worktree is gone (the branch waits on review): the worktree line
# fails, and nothing after it runs. As separate lines, the install wrote this checkout's
# copy and the commit landed on trunk, a protected branch (/dg of 6455659, F1, critical).
(cd / && HOME="$D/fakehome" bash -c "$ROUTE") >/dev/null 2>&1; RC=$?
say "$([ "$RC" -ne 0 ] && echo failed)$(git -C "$D" rev-parse trunk)$(cksum < "$D/.flight-rules/hooks/commit-msg")" "failed$TIP$BEFORE" "…pasted again with the branch already there: it stops, trunk and this checkout's copy untouched"
say "$(git -C "$D" status --porcelain -- . ':!fakehome' | grep -c .)" "0" "…and nothing is left changed in this checkout (the fixture's fake home aside)"
# The next session does not print the route again: the branch is cut and waits to merge
# (/dg of 6455659, D2, Y4, F3).
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -cF 'chore/flight-rules-hooks-9.9.9, made to update them, is not merged into "trunk" yet: merge it the way this project merges into it.')" "11" "…the next session says the branch waits to merge"
# Abandoned, it never becomes an ancestor: the way out is printed, from the project's top
# (fix review run 2, Dinesh D1); merged upstream, the pull (fix review run 3, V2). Its
# worktree is gone here, so no removal line; with it, below.
DEL=$(usr <<<"$J" | awk '/^If it is abandoned, delete it/ { on = 1; next } on && /^  / { print substr($0, 3); next } on { exit }')
say "$DEL" "cd $(shq "$D") &&
git branch -D chore/flight-rules-hooks-9.9.9" "…with the delete, for one abandoned"
say "$(usr <<<"$J" | grep -c 'git worktree add')" "0" "…and prints no route"
# Merged upstream, the pull is a line to paste, not prose: `pull "trunk"` typed as `git
# pull trunk` names a remote and fails (fix review run 4, C1). --ff-only: under merge.ff
# false a plain pull is a merge commit the gates refuse.
PULL=$(usr <<<"$J" | awk '/is not merged into "trunk" yet/ { on = 1; next } on && /^  / { print substr($0, 3); next } on { exit }')
say "$PULL" "cd $(shq "$D") && git pull --ff-only" "…and the pull, for one merged upstream"
# Pasted from outside the project once origin has merged the branch: trunk fast-forwards
# to the merge, the copy is current, and the notice goes.
OLD=$(git -C "$D" rev-parse trunk); UP=$(tmpd)
git clone -q --bare "$D" "$UP/up.git" || die "could not make the upstream"
git -C "$D" remote add origin "$UP/up.git" && git -C "$D" fetch -q origin && git -C "$D" branch -q -u origin/trunk trunk || die "could not track the upstream"
MU=$(git -C "$UP/up.git" -c user.email=t@t.t -c user.name=t commit-tree -p trunk -p chore/flight-rules-hooks-9.9.9 -m "Merge pull request #3" 'chore/flight-rules-hooks-9.9.9^{tree}') || die "could not make the upstream merge"
git -C "$UP/up.git" update-ref refs/heads/trunk "$MU"
(cd / && HOME="$D/fakehome" bash -c "$PULL") >/dev/null 2>&1; RC=$?
say "$RC$(git -C "$D" rev-parse trunk)$(cksum < "$D/.flight-rules/hooks/commit-msg")" "0$MU$(cksum < "$T/hooks/git/commit-msg")" "…pasted from outside it, trunk takes the upstream merge, and the copy is current"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'flight-rules-hooks-9.9.9')" "10" "…and the next session exits 0 and names the branch no more"
git -C "$D" -c core.hooksPath=/dev/null reset -q --hard "$OLD" && git -C "$D" remote remove origin || die "could not undo the upstream merge"
rm -rf "$UP"
# An older version's branch that never merged does not hold this version's route back:
# it may be abandoned, and merging it would bring older hooks (fix review run 2, Y3). It
# is named, and the route printed.
git -C "$D" branch -m chore/flight-rules-hooks-9.9.9 chore/flight-rules-hooks-0.0.1
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -cxF 'chore/flight-rules-hooks-0.0.1, from an earlier update, is not merged into "trunk"; this route replaces it, so it can go once this one merges.')$(usr <<<"$J" | grep -c 'git worktree add .* -b chore/flight-rules-hooks-9.9.9 trunk &&$')" "11" "…an older version's unmerged branch is named, and this version's route printed"
git -C "$D" branch -D chore/flight-rules-hooks-0.0.1 >/dev/null
say "$(cksum < "$D/.flight-rules/hooks/commit-msg")" "$BEFORE" "…writing nothing"
say "$(git -C "$D" status --porcelain -- .flight-rules/hooks | grep -c .)" "0" "…so the hooks have no uncommitted change"
# Hand-wired, there is no plugin version: the names carry none, and the sentence about
# the version is left out. Such a branch merged and left here (the name never changes) is
# the one to remove, not a reason to print a route that would collide with it.
U=$(mkplugin); rm -f "$U/.claude-plugin/plugin.json"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$U/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -cx 'To update them, paste this whole; it stops at the first command that fails:')" "11" "no plugin version: exits 0, and the route has no version sentence"
say "$(usr <<<"$J" | grep -c -- '-b chore/flight-rules-hooks trunk &&$')$(usr <<<"$J" | grep -c "git commit -m 'chore: flight-rules git hooks'$")" "11" "…and its branch and commit carry no version"
git -C "$D" branch chore/flight-rules-hooks trunk; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$U/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -cxF 'chore/flight-rules-hooks, made to update them, holds nothing "trunk" lacks. Remove it, and the next session prints the route again:')$(usr <<<"$J" | grep -cx '  git branch -d chore/flight-rules-hooks')$(usr <<<"$J" | grep -c 'git worktree add')" "110" "…its merged branch left here: says to remove it, and prints no route"
# Pasted from outside the project, as the route is: it starts at the project's top
# (fix review run 2, Y2).
RM=$(usr <<<"$J" | awk '/holds nothing "trunk" lacks/ { on = 1; next } on && /^  / { print substr($0, 3); next } on { exit }')
say "$(sed -n 1p <<<"$RM")" "cd $(shq "$D") &&" "…the removal starts at the project's top"
(cd / && bash -c "$RM") >/dev/null 2>&1; RC=$?
say "$RC$(git -C "$D" rev-parse -q --verify refs/heads/chore/flight-rules-hooks >/dev/null && echo kept || echo gone)" "0gone" "…and, pasted from outside it, removes the branch"
rm -rf "$U"
# An absolute WORKTREE_DIR is used as it is (/dg of 6455659, Y5, G3).
AW=$(tmpd); printf 'WORKTREE_DIR=%s\n' "$AW" >> "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -cxF "  git worktree add $(shq "$AW/flight-rules-hooks-9.9.9") -b chore/flight-rules-hooks-9.9.9 trunk &&")" "1" "an absolute WORKTREE_DIR: the route's worktree is under it"
rm -rf "$AW"
# From a linked worktree on a protected branch whose git runs the main checkout's copy
# (an absolute core.hooksPath into it), the commit names the hooks folder as the new
# worktree has it, resolved against the main checkout as install.sh does (/dg of
# 6455659, F5): run as printed, the branch holds only the updated hook.
L=$(mkrepo); stale "$L" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^(trunk|rel)$\n' >> "$L/.flight-rules/conf"
git -C "$L" add -A >/dev/null; git -C "$L" commit -qm "chore: stale" --no-verify
git -C "$L" config core.hooksPath "$L/.flight-rules/hooks"
LW=$(tmpd); git -C "$L" worktree add -q "$LW/rel" -b rel >/dev/null 2>&1 || die "could not add the linked worktree"
J=$( (cd "$LW/rel" && HOME="$L/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
ROUTE=$(usr <<<"$J" | sed -n '/^To update them/,/^Then merge/p' | sed -n 's/^  //p')
say "$(grep -c '^rc=0$' <<<"$J")$(sed -n 5p <<<"$ROUTE")" "1git add .flight-rules/hooks && git commit -m 'chore: flight-rules git hooks 9.9.9'" "a linked worktree running the main checkout's hooks: the route commits the hooks folder"
(cd / && HOME="$L/fakehome" bash -c "$ROUTE") >/dev/null 2>&1; RC=$?
say "$RC$(git -C "$L" diff --name-only rel chore/flight-rules-hooks-9.9.9 2>&1)" "0.flight-rules/hooks/commit-msg" "…and, run as printed, its branch holds only the updated hook"
rm -rf "$L" "$LW"
# Mid-merge on a protected branch with every copy current: compared first (writing
# nothing), and nothing is said — no route to a branch with nothing to commit (/dg of
# 6455659, Y1, F2).
M=$(mkrepo); printf 'HOOK_SYNC=auto\n' >> "$M/.flight-rules/conf"
git -C "$M" add -A >/dev/null; git -C "$M" commit -qm "chore: base" --no-verify
git -C "$M" checkout -qb feature/m; echo m > "$M/f.txt"; git -C "$M" add f.txt; git -C "$M" commit -qm "chore: m" --no-verify
git -C "$M" checkout -q trunk; echo t > "$M/f.txt"; git -C "$M" add f.txt; git -C "$M" commit -qm "chore: t" --no-verify
git -C "$M" merge feature/m >/dev/null 2>&1
[ -f "$(git -C "$M" rev-parse --absolute-git-dir)/MERGE_HEAD" ] || die "the merge did not stop on a conflict"
J=$( (cd "$M" && HOME="$M/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(grep -c 'HOOK_SYNC' <<<"$J")" "10" "mid-merge on a protected branch, every copy current: exits 0, says nothing about the sync"
# …but a copy the check could not read is said, as it is outside a merge: silent, it read
# as current (fix review run 2, Y1).
if [ "$(id -u)" -ne 0 ]; then
  chmod 000 "$M/.flight-rules/hooks/post-merge"; rm -f "$M"/fakehome/.claude/hooks/.worktree-check-*
  J=$( (cd "$M" && HOME="$M/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'could not check every git hook')$(usr <<<"$J" | grep -c 'post-merge: .*could not check it')" "111" "…a copy it could not read: exits 0, and says so, naming it"
  chmod 755 "$M/.flight-rules/hooks/post-merge"
fi
# …and hooks outside the checkout, which install.sh refuses: it says it could not check,
# with install.sh's reason, and prints no route (fix review run 2, Fable F3a).
X=$(tmpd); for f in "$M"/.flight-rules/hooks/*; do [ ! -f "$f" ] || cp "$f" "$X/"; done; git -C "$M" config core.hooksPath "$X"; rm -f "$M"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$M" && HOME="$M/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -c 'could not check the git hooks (a merge is in progress, on "trunk", a protected branch)')$(usr <<<"$J" | grep -c 'git worktree add')" "110" "…hooks outside the checkout: says it could not check them, no route"
rm -rf "$M" "$X"
# The chain stopped at its commit (a signing failure, the project's own pre-commit.local):
# the branch sits at the base with the update uncommitted in its worktree. The step left
# is the commit, not the removal (fix review run 2, Fable F2).
K=$(mkrepo); stale "$K" commit-msg; printf 'HOOK_SYNC=auto\n' >> "$K/.flight-rules/conf"
git -C "$K" add -A >/dev/null; git -C "$K" commit -qm "chore: stale" --no-verify
J=$( (cd "$K" && HOME="$K/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
ROUTE=$(usr <<<"$J" | sed -n '/^To update them/,/^Then merge/p' | sed -n 's/^  //p' | sed -n '1,4p'); ROUTE=${ROUTE% &&}
(cd / && HOME="$K/fakehome" bash -c "$ROUTE") >/dev/null 2>&1
KW="$K/.flight-rules/worktrees/flight-rules-hooks-9.9.9"
[ -n "$(git -C "$KW" status --porcelain 2>/dev/null)" ] || die "the route's first four commands left no update in the worktree"
rm -f "$K"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$K" && HOME="$K/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -cF 'chore/flight-rules-hooks-9.9.9, made to update them, has the update uncommitted in its worktree. Commit it there')$(usr <<<"$J" | grep -c 'holds nothing')" "10" "the route stopped at its commit: the next session says to commit it there, not to remove it"
CMD=$(usr <<<"$J" | grep -A1 'has the update uncommitted' | sed -n '2s/^  //p')
say "$CMD" "cd $(shq "$KW") && git add .flight-rules/hooks && git commit -m 'chore: flight-rules git hooks 9.9.9'" "…with the commit, in its worktree"
(cd / && bash -c "$CMD") >/dev/null 2>&1; RC=$?
say "$RC$(git -C "$K" diff --name-only trunk chore/flight-rules-hooks-9.9.9 2>&1)" "0.flight-rules/hooks/commit-msg" "…which, pasted, commits the update on its branch"
git -C "$K" worktree remove --force "$KW" >/dev/null 2>&1; git -C "$K" branch -D chore/flight-rules-hooks-9.9.9 >/dev/null 2>&1
# Merged and still here, its worktree clean: removed, worktree first (Fable F3c).
git -C "$K" worktree add -q "$KW" -b chore/flight-rules-hooks-9.9.9 trunk >/dev/null 2>&1 || die "could not add the clean worktree"
rm -f "$K"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$K" && HOME="$K/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
RM=$(usr <<<"$J" | awk '/holds nothing "trunk" lacks/ { on = 1; next } on && /^  / { print substr($0, 3); next } on { exit }')
say "$(sed -n 2p <<<"$RM")" "git worktree remove $(shq "$KW") &&" "a merged branch with its clean worktree: the worktree is removed first"
(cd / && bash -c "$RM") >/dev/null 2>&1; RC=$?
say "$RC$([ -d "$KW" ] && echo kept)$(git -C "$K" rev-parse -q --verify refs/heads/chore/flight-rules-hooks-9.9.9 >/dev/null && echo kept)" "0" "…and, pasted, both go"
# A stray file in that worktree, outside the hooks folder, is not the update: it is still
# the removal that is printed, not a commit that would fail (fix review run 3, V3).
git -C "$K" worktree add -q "$KW" -b chore/flight-rules-hooks-9.9.9 trunk >/dev/null 2>&1 || die "could not add the worktree again"
printf 'note\n' > "$KW/stray.txt"; rm -f "$K"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$K" && HOME="$K/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | grep -c 'holds nothing "trunk" lacks')$(usr <<<"$J" | grep -c 'has the update uncommitted')" "10" "…a stray file outside the hooks folder in it: still the removal, not a commit"
git -C "$K" worktree remove --force "$KW" >/dev/null 2>&1; git -C "$K" branch -D chore/flight-rules-hooks-9.9.9 >/dev/null 2>&1
# Not merged, its worktree still there — the state the route leaves: the delete removes
# the worktree first, and, pasted from outside, both go. Git refuses -D on a branch a
# worktree holds, and the test that removed the worktree first hid it (fix review run 3, V1).
git -C "$K" worktree add -q "$KW" -b chore/flight-rules-hooks-9.9.9 trunk >/dev/null 2>&1 || die "could not add the unmerged worktree"
printf 'x\n' > "$KW/abandoned.txt"; git -C "$KW" add abandoned.txt >/dev/null; git -C "$KW" commit -qm "chore: abandoned" --no-verify
rm -f "$K"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$K" && HOME="$K/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
DEL=$(usr <<<"$J" | awk '/^If it is abandoned, delete it/ { on = 1; next } on && /^  / { print substr($0, 3); next } on { exit }')
say "$DEL" "cd $(shq "$K") &&
git worktree remove $(shq "$KW") &&
git branch -D chore/flight-rules-hooks-9.9.9" "an unmerged branch with its worktree: the delete removes the worktree first"
(cd / && bash -c "$DEL") >/dev/null 2>&1; RC=$?
say "$RC$([ -d "$KW" ] && echo kept)$(git -C "$K" rev-parse -q --verify refs/heads/chore/flight-rules-hooks-9.9.9 >/dev/null && echo kept)" "0" "…and, pasted from outside the project, both go"
# core.hooksPath spelled through a link: resolved, the commit still names the hooks
# folder, not everything (Fable F3d).
LK=$(tmpd); ln -s "$K" "$LK/link"; git -C "$K" config core.hooksPath "$LK/link/.flight-rules/hooks"
rm -f "$K"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$K" && HOME="$K/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(usr <<<"$J" | sed -n '/^To update them/,/^Then merge/p' | grep -c "^  git add .flight-rules/hooks && git commit")" "1" "core.hooksPath through a link: the commit names the hooks folder"
rm -rf "$K" "$LK"
cp "$T/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"; git -C "$D" commit -qam "chore: current" --no-verify
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")" "1" "…every hook current: exits 0"
say "$(grep -c 'HOOK_SYNC' <<<"$J")" "0" "…and says nothing about the sync"
rm -rf "$D"
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=off\n' >> "$D/.flight-rules/conf"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c 'HOOK_SYNC=auto updated git hooks')" "1" "PROTECTED_BRANCHES=off: the branch policy is off, and the sync writes"
rm -rf "$D"
# The default set is pre-commit-check.sh's; a copy that drifts protects a different set.
say "$(sed -n 's/^PROT="\${PROT:-\(.*\)}"$/\1/p' "$H/session-start.sh")" \
    "$(sed -n "s/^DEFAULT_PROTECTED='\(.*\)'$/\1/p" "$H/pre-commit-check.sh")" "the protected-branch default matches pre-commit-check.sh's"
say "$(sed -n '/^read_conf() {/,/^}/p' "$H/session-start.sh")" \
    "$(sed -n '/^read_conf() {/,/^}/p' "$H/pre-commit-check.sh")" "read_conf is pre-commit-check.sh's, verbatim"
say "$(sed -n '/^read_conf() {/,/^}/p' "$H/../git/post-merge")" \
    "$(sed -n '/^read_conf() {/,/^}/p' "$H/pre-commit-check.sh")" "…and post-merge's, verbatim (full release review, S1)"
# Protected as the guard decides it, crossed through both hooks: a single-quoted value,
# a branch in another case, the environment over the conf. The sync's own parse, grep
# and case wrote on each while the guard refused the commit (fix review, F1/D7).
# <description> % <conf line> % <branch> % <env>
# Counted: a command in the loop that reads stdin eats the cases after it, and the
# suite still says "passed" — the hook's stdin read did, 2026-10-24, three of four.
NCASE=0
while IFS='%' read -r desc line br envv; do
  NCASE=$((NCASE+1))
  D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\n%s\n' "$line" >> "$D/.flight-rules/conf"
  git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: stale" --no-verify
  [ "$br" = trunk ] || git -C "$D" checkout -qb "$br"
  BEFORE=$(cksum < "$D/.flight-rules/hooks/commit-msg")
  J=$( (cd "$D" && env $envv HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  say "$(grep -c '^rc=0$' <<<"$J")" "1" "$desc: session-start exits 0"
  say "$(usr <<<"$J" | grep -c "this checkout is on \"$br\", a protected branch")" "1" "…the sync says the branch is protected"
  say "$(cksum < "$D/.flight-rules/hooks/commit-msg")" "$BEFORE" "…and writes nothing"
  G=$(cd "$D" && env $envv CLAUDE_PROJECT_DIR="$D" bash "$H/pre-commit-check.sh" <<<'{"tool_input":{"command":"git commit -m x"}}' 2>/dev/null)
  say "$(grep -c '"permissionDecision": *"deny"' <<<"$G")" "1" "…as the guard refuses a commit there"
  rm -rf "$D"
done <<'CASES'
a single-quoted pattern%PROTECTED_BRANCHES='^trunk$'%trunk%
a double-quoted pattern with a comment%PROTECTED_BRANCHES="^trunk$"   # the trunk%trunk%
a branch in another case than the pattern%PROTECTED_BRANCHES=^(main|qa)$%QA%
the environment over the conf%PROTECTED_BRANCHES=^main$%trunk%FLIGHT_RULES_PROTECTED_BRANCHES=^trunk$
CASES
say "$NCASE" "4" "…all four protected-branch cases ran"
# A pattern bash cannot compile protects nothing to =~; the sync takes the branch as
# protected and says the pattern is broken, rather than writing (fix review, F5).
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^(trunk\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: stale" --no-verify
BEFORE=$(cksum < "$D/.flight-rules/hooks/commit-msg")
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")" "1" "a pattern that does not compile: session-start exits 0"
say "$(usr <<<"$J" | grep -c 'PROTECTED_BRANCHES (^(trunk) is not a pattern bash can read, so "trunk" is taken as protected')" "1" "…says the pattern is broken and the branch taken as protected"
say "$(cksum < "$D/.flight-rules/hooks/commit-msg")" "$BEFORE" "…and writes nothing"
# The fix is the owner's, as the guard says: "fix the pattern" told the assistant to edit
# the setting the guard tells it not to (group A fix review, F10).
say "$(usr <<<"$J" | grep -c "It is the project owner's to fix, in .flight-rules/conf (or FLIGHT_RULES_PROTECTED_BRANCHES); an assistant does not edit it")" "1" "…leaves the fix to the project owner, in words that read right to them on screen"
say "$(usr <<<"$J" | grep -c 'Fix the pattern')" "0" "…not to the assistant"
rm -rf "$D"
# Behind is stale or missing; what the command leaves alone is listed apart, not as
# behind beside a command that will not touch it (fix review, F3).
D=$(mkrepo); stale "$D" commit-msg; echo "# own" >> "$D/.flight-rules/hooks/post-merge"; printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: stale" --no-verify
J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
SEC=$(usr <<<"$J" | sed -n '/Behind or missing:$/,/^To update them/p')
say "$(grep -c 'commit-msg: the flight-rules 0.0.1 copy — stale' <<<"$SEC")" "1" "protected, stale and differing: the stale hook is behind"
say "$(grep -c 'post-merge' <<<"$SEC")" "0" "…the differing one is not listed as behind"
say "$(usr <<<"$J" | sed -n '/^Left alone/,$p' | grep -c 'post-merge: differs')" "1" "…but under what the command leaves alone"
rm -rf "$D"
# A hook the sync could not read, nothing else to say: said, not silence that reads as
# "current" (fix review, F4; Codex P2). Root reads a mode-000 file: skipped there.
D=$(mkrepo); echo "# own" >> "$D/.flight-rules/hooks/post-merge"; printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: own" --no-verify
chmod 000 "$D/.flight-rules/hooks/post-merge"
if [ -r "$D/.flight-rules/hooks/post-merge" ]; then
  echo "  ⏭️  an unreadable hook: skipped — running as root, a mode-000 file is readable"
else
  for br in trunk feature/x; do
    [ "$br" = trunk ] || git -C "$D" checkout -qb "$br"
    rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
    J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
    say "$(grep -c '^rc=0$' <<<"$J")" "1" "an unreadable hook, on $br: session-start exits 0"
    say "$(usr <<<"$J" | grep -c 'HOOK_SYNC=auto could not check every git hook')" "1" "…says a hook could not be checked"
    say "$(usr <<<"$J" | grep -c 'post-merge: unreadable — could not check it')" "1" "…naming it"
  done
  # …and the uncommitted-changes check still runs beside it: an elif in the same chain,
  # the notice hid it (group A fix review, F2).
  : > "$D/.flight-rules/hooks/notes.txt"
  rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
  J=$( (cd "$D" && HOME="$D/fakehome" bash "$T/hooks/agent/session-start.sh" 2>&1); echo "rc=$?")
  say "$(grep -c '^rc=0$' <<<"$J")" "1" "an unreadable hook and an uncommitted file: session-start exits 0"
  say "$(usr <<<"$J" | grep -c 'HOOK_SYNC=auto could not check every git hook')" "1" "…says a hook could not be checked"
  say "$(usr <<<"$J" | grep -c 'git hooks have uncommitted changes')" "1" "…and the uncommitted change too"
fi
chmod 644 "$D/.flight-rules/hooks/post-merge"; rm -rf "$D"
# Mid-merge: an unattended write to a tracked file is what makes --continue refuse.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: hooks" --no-verify
git -C "$D" checkout -qb feature/c; echo c > "$D/f.txt"; git -C "$D" commit -qam "chore: c" --no-verify
git -C "$D" checkout -q trunk; echo t > "$D/f.txt"; git -C "$D" commit -qam "chore: t" --no-verify
git -C "$D" merge --no-verify feature/c >/dev/null 2>&1   # conflicts on f.txt, MERGE_HEAD stays
[ -n "$(git -C "$D" rev-parse -q --verify MERGE_HEAD)" ] || die "the merge did not stop on a conflict"
OUT=$(PRUN)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, mid-merge: the hook exits 0"
say "$(grep -c 'skipped the git hooks: a merge is in progress' <<<"$OUT")" "1" "…says the sync was skipped and why"
say "$(grep -c 'A leftover never finishes: `git status`' <<<"$OUT")" "1" "…and how to clear one left behind"
# The command is pasted, so its paths are quoted for the shell, not wrapped in "…": a
# path holding `$(…)` or `"` ran or broke when pasted (0.26.0 release review, P2).
say "$(grep -cxF "  bash $(shq "$T/hooks/git/install.sh") --from $(shq "$T/hooks/git") --stale-only" <<<"$OUT")" "1" "…with the command to run once it is finished, its paths shell-quoted"
say "$(grep -c 'updated git hooks' <<<"$OUT")" "0" "…and syncs nothing"
# On a protected branch, the command for afterwards is the worktree form: the plain one,
# run as printed once the merge was done, wrote on the protected branch — the #99 state
# (full release review, S5).
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
OUT=$(export FLIGHT_RULES_PROTECTED_BRANCHES='^(main|trunk)$'; PRUN)
say "$(grep -c 'a merge is in progress, on "trunk", a protected branch' <<<"$OUT")" "1" "mid-merge on a protected branch: says so"
say "$(grep -c 'commit-msg: the flight-rules 0.0.1 copy — stale' <<<"$OUT")" "1" "…naming what is behind, from the compare (fix review run 2, Fable F3b)"
say "$(grep -c '^  git worktree add .* -b chore/flight-rules-hooks-9.9.9 trunk &&$' <<<"$OUT")" "1" "…with the whole route for once it is finished (#179)"
say "$(grep -cxF "  bash $(shq "$T/hooks/git/install.sh") --from $(shq "$T/hooks/git") --stale-only --this-checkout &&" <<<"$OUT")" "1" "…with the command for a worktree on a branch"
say "$(grep -cxF "  bash $(shq "$T/hooks/git/install.sh") --from $(shq "$T/hooks/git") --stale-only" <<<"$OUT")" "0" "…and not the plain one"
# Mid-bisect HEAD is detached, so the current branch reads as none and the plain command
# came back on a protected branch: the branch is read from git's own state (fix review,
# 2026-10-26, G2). Its own repo; the mid-merge one above is used below.
MD=$D; D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^(main|trunk)$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: hooks" --no-verify
for i in 1 2 3; do git -C "$D" commit -q --allow-empty -m "chore: $i" --no-verify; done
git -C "$D" bisect start trunk trunk~3 >/dev/null 2>&1 || die "could not start a bisect"
[ -z "$(git -C "$D" branch --show-current)" ] || die "the bisect left HEAD on a branch"
OUT=$(PRUN)
say "$(grep -c 'a bisect is in progress, on "trunk", a protected branch' <<<"$OUT")" "1" "mid-bisect on a protected branch, HEAD detached: says so"
say "$(grep -cxF "  bash $(shq "$T/hooks/git/install.sh") --from $(shq "$T/hooks/git") --stale-only --this-checkout" <<<"$OUT")" "1" "…with the command for a worktree on a branch"
# Mid-bisect the working tree is an old commit: compared there, the branch's current
# copies read as behind. The one line, not the route (fix review run 2, D2).
say "$(grep -c 'git worktree add' <<<"$OUT")" "0" "…the one line, not the route: the working tree is an old commit"
# A pattern that does not compile is said as such, not as "a protected branch" (G2).
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
OUT=$(export FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk'; PRUN)
say "$(grep -c 'taken as protected because PROTECTED_BRANCHES (^(trunk) is not a pattern bash can read' <<<"$OUT")" "1" "…a pattern that does not compile: says that is why"
# Started from a detached HEAD, there is no branch to read: the worktree form, right
# from anywhere.
git -C "$D" bisect reset >/dev/null 2>&1 || die "could not end the bisect"; git -C "$D" checkout -q --detach trunk
git -C "$D" bisect start HEAD HEAD~3 >/dev/null 2>&1 || die "could not start a detached bisect"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
OUT=$(PRUN)
say "$(grep -c 'a bisect is in progress, on a detached HEAD whose branch could not be read' <<<"$OUT")" "1" "…from a detached HEAD: says the branch could not be read"
say "$(grep -c -- '--stale-only --this-checkout$' <<<"$OUT")" "1" "…and gives the worktree form"
say "$(grep -c 'git worktree add' <<<"$OUT")" "0" "…but no route: there is no branch to cut it from"
# A rebase of the protected branch, stopped on a conflict: HEAD detached the same way.
git -C "$D" bisect reset >/dev/null 2>&1 || die "could not end the bisect"; git -C "$D" checkout -q trunk
git -C "$D" checkout -qb feature/r trunk~1; echo r > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" commit -qm "chore: r" --no-verify
git -C "$D" checkout -q trunk; echo t > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" commit -qm "chore: t" --no-verify
git -C "$D" rebase --no-verify feature/r >/dev/null 2>&1
[ -d "$(git -C "$D" rev-parse --absolute-git-dir)/rebase-merge" ] || die "the rebase did not stop on a conflict"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
OUT=$(PRUN)
say "$(grep -c 'a rebase is in progress, on "trunk", a protected branch' <<<"$OUT")" "1" "mid-rebase of a protected branch: says so, with the worktree form"
say "$(grep -c '^  git worktree add .* -b chore/flight-rules-hooks-9.9.9 trunk &&$' <<<"$OUT")" "1" "…the whole route, cut from the branch git's state names (#179)"
git -C "$D" rebase --abort >/dev/null 2>&1
rm -rf "$D"; D=$MD
# A plugin under a path with a multibyte character and a space (a home directory named
# so): printf %q under macOS bash 3.2 split the ß and left a raw byte, so the pasted
# command named a path that does not exist (fix review, 2026-10-24). shq quotes it whole.
U=$(tmpd)/"Stra ße"; mkdir -p "$U" && cp -R "$T/." "$U/" || die "could not lay out the ß plugin"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*   # the day's run was spent above
# A UTF-8 locale, as the install and doctor cases pin: under C, %q left the ß alone and
# the case passed against the bug (fourth review, G1).
U8=$(utf8_locale)
OUT=$( { (cd "$D" && LC_ALL=$U8 HOME="$D/fakehome" bash "$U/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; } | ctx)
CMD=$(grep -E '^  bash .*--stale-only$' <<<"$OUT" | head -1)
say "$(grep -cE '^  bash .*--stale-only$' <<<"$OUT")" "1" "a plugin path with ß and a space: the sync command is printed"
# jq turns a stray byte into U+FFFD, so the check is for that, not for valid UTF-8, which
# jq's output always is (fourth review, D6b).
say "$(grep -c "$(printf '\357\277\275')" <<<"$CMD")" "0" "…with no byte replaced on the way"
say "$(bash() { printf '%s|' "$@"; }; eval "$CMD")" "$U/hooks/git/install.sh|--from|$U/hooks/git|--stale-only|" "…and, pasted, hands bash the exact paths"
# …and so do the two worktree forms: mid-merge on a protected branch, and on a protected
# branch with a stale hook.
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
OUT=$( { (cd "$D" && LC_ALL=$U8 FLIGHT_RULES_PROTECTED_BRANCHES='^(main|trunk)$' HOME="$D/fakehome" bash "$U/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; } | ctx)
CMD=$(grep -E '^  bash .*--stale-only --this-checkout &&$' <<<"$OUT" | head -1); CMD=${CMD% &&}
say "$(bash() { printf '%s|' "$@"; }; eval "$CMD")" "$U/hooks/git/install.sh|--from|$U/hooks/git|--stale-only|--this-checkout|" "…the mid-merge worktree form, pasted, too"
P2=$(mkrepo); stale "$P2" commit-msg; printf 'HOOK_SYNC=auto\n' >> "$P2/.flight-rules/conf"
git -C "$P2" add -A >/dev/null; git -C "$P2" commit -qm "chore: stale" --no-verify
CMD=$( (cd "$P2" && LC_ALL=$U8 HOME="$P2/fakehome" bash "$U/hooks/agent/session-start.sh" 2>&1) | usr | grep -E '^  bash .*--stale-only --this-checkout &&$' | head -1); CMD=${CMD% &&}
say "$(bash() { printf '%s|' "$@"; }; eval "$CMD")" "$U/hooks/git/install.sh|--from|$U/hooks/git|--stale-only|--this-checkout|" "…and the protected-branch form"
# The route's own paths are the project's (#179): a project under ß and a space gets its
# worktree path whole, in the worktree line and the cd.
P3=$(tmpd)/"Pro jeß"; mv "$P2" "$P3" || die "could not move the repo under a ß path"; P2=""
OUT=$( (cd "$P3" && LC_ALL=$U8 HOME="$P3/fakehome" bash "$U/hooks/agent/session-start.sh" 2>&1) | usr)
CMD=$(grep -E '^  git worktree add ' <<<"$OUT" | head -1); CMD=${CMD% &&}
say "$(git() { printf '%s|' "$@"; }; eval "$CMD")" "worktree|add|$P3/.flight-rules/worktrees/flight-rules-hooks-9.9.9|-b|chore/flight-rules-hooks-9.9.9|trunk|" "…the route's worktree line, pasted, names the project path whole"
CMD=$(grep -E '^  cd ' <<<"$OUT" | sed -n 2p); CMD=${CMD% &&}
say "$(cd() { printf '%s|' "$@"; }; eval "$CMD")" "$P3/.flight-rules/worktrees/flight-rules-hooks-9.9.9|" "…and so does its cd"
rm -rf "$D" "$(dirname "$P3")" "$(dirname "$U")"
# Mid-cherry-pick too, not only merge and rebase (release review, 2026-10-12).
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: hooks" --no-verify
git -C "$D" checkout -qb feature/p; echo p > "$D/f.txt"; git -C "$D" commit -qam "chore: p" --no-verify
git -C "$D" checkout -q trunk; echo t > "$D/f.txt"; git -C "$D" commit -qam "chore: t" --no-verify
git -C "$D" cherry-pick feature/p >/dev/null 2>&1
[ -n "$(git -C "$D" rev-parse -q --verify CHERRY_PICK_HEAD)" ] || die "the cherry-pick did not stop on a conflict"
OUT=$(PRUN)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, mid-cherry-pick: the hook exits 0"
say "$(grep -c 'skipped the git hooks: a cherry-pick is in progress' <<<"$OUT")" "1" "…says the sync was skipped and why"
say "$(grep -c 'updated git hooks' <<<"$OUT")" "0" "…and syncs nothing"
rm -rf "$D"
# The other three in-progress states, each alone (fix review, 2026-10-12): a revert
# stopped on a conflict, and the rebase directories git leaves — rebase-merge is the
# interactive stop REBASE_HEAD misses, rebase-apply the am/apply one.
for state in revert rebase-merge rebase-apply am sequencer bisect; do
  D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
  git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: hooks" --no-verify
  case "$state" in
    revert)
      echo r > "$D/f.txt"; git -C "$D" commit -qam "chore: r" --no-verify
      echo s > "$D/f.txt"; git -C "$D" commit -qam "chore: s" --no-verify
      git -C "$D" revert --no-edit HEAD~1 >/dev/null 2>&1
      [ -n "$(git -C "$D" rev-parse -q --verify REVERT_HEAD)" ] || die "the revert did not stop on a conflict" ;;
    # A stopped `git am` keeps rebase-apply/ with an `applying` marker; git status calls
    # it an am session, and "a rebase" sent the reader to `rebase --continue` (review,
    # 2026-10-17).
    am) mkdir -p "$(git -C "$D" rev-parse --absolute-git-dir)/rebase-apply" \
          && touch "$(git -C "$D" rev-parse --absolute-git-dir)/rebase-apply/applying" || die "could not fake am" ;;
    # A multi-commit cherry-pick stopped on a conflict that was then committed by hand:
    # CHERRY_PICK_HEAD is gone, sequencer/todo remains, git status says in progress, and
    # a later pick touching the synced hooks makes --continue refuse (review, 2026-10-17).
    sequencer)
      git -C "$D" checkout -qb feature/s; echo s1 > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" commit -qm "chore: s1" --no-verify
      echo s2 > "$D/g.txt"; git -C "$D" add g.txt; git -C "$D" commit -qm "chore: s2" --no-verify
      git -C "$D" checkout -qb feature/w trunk; echo t > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" commit -qm "chore: t" --no-verify
      git -C "$D" cherry-pick trunk..feature/s >/dev/null 2>&1
      echo resolved > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" commit -qm "chore: resolved" --no-verify
      [ -z "$(git -C "$D" rev-parse -q --verify CHERRY_PICK_HEAD)" ] \
        && [ -f "$(git -C "$D" rev-parse --absolute-git-dir)/sequencer/todo" ] || die "no sequencer-only state" ;;
    # A bisect: a synced hook on the commit under test made `bisect good` refuse to
    # check out (final release /dg, 2026-10-17).
    bisect) git -C "$D" bisect start >/dev/null 2>&1 \
      && [ -f "$(git -C "$D" rev-parse --absolute-git-dir)/BISECT_LOG" ] || die "no bisect started" ;;
    *) mkdir -p "$(git -C "$D" rev-parse --absolute-git-dir)/$state" || die "could not make $state" ;;
  esac
  OUT=$(PRUN)
  say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, mid-$state: the hook exits 0"
  case "$state" in am) op="git am session" ;; sequencer) op="cherry-pick or revert" ;; *) op="${state%%-*}" ;; esac
  say "$(grep -c "skipped the git hooks: a $op is in progress" <<<"$OUT")" "1" "…says the sync was skipped and why"
  say "$(grep -c 'updated git hooks' <<<"$OUT")" "0" "…and syncs nothing"
  rm -rf "$D"
done
# A REBASE_HEAD with no rebase directory is not a rebase: git leaves the file behind,
# and one from March 2026 kept AppliHawk's hooks at 0.22.0 under 0.24.1, unsynced and
# unsaid (2026-10-17). git status calls that state clean, and so does the sync.
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" rev-parse HEAD > "$(git -C "$D" rev-parse --absolute-git-dir)/REBASE_HEAD"
[ -n "$(git -C "$D" rev-parse -q --verify REBASE_HEAD)" ] || die "could not leave a REBASE_HEAD"
OUT=$(PRUN)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "auto, leftover REBASE_HEAD: the hook exits 0"
say "$(grep -c 'synced commit-msg' <<<"$OUT")" "1" "…and syncs the stale hook"
say "$(grep -c 'skipped the git hooks' <<<"$OUT")" "0" "…without calling it mid-rebase"
rm -rf "$D"
# Nor is a branch or tag named MERGE_HEAD, CHERRY_PICK_HEAD or REVERT_HEAD an operation
# in progress: rev-parse --verify resolved them and the sync skipped (AppliHawk review,
# 2026-10-17). The markers are files.
for ref in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do
  D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
  git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: hooks" --no-verify
  git -C "$D" branch "$ref" >/dev/null 2>&1; git -C "$D" rev-parse -q --verify "$ref" >/dev/null || die "no branch $ref"
  OUT=$(PRUN)
  say "$(grep -c 'rc=0' <<<"$OUT")" "1" "a branch named $ref: the hook exits 0"
  say "$(grep -c 'synced commit-msg' <<<"$OUT")" "1" "…and syncs, not taking it for an operation in progress"
  rm -rf "$D"
done
# A session-start.sh copied in by hand has no git/ beside it: silent on sync, still runs doctor.
L=$(tmpd); mkdir -p "$L/hooks/agent"; cp "$HOOK" "$L/hooks/agent/"; cp "$H/../flight-rules-doctor.sh" "$L/hooks/"
D=$(mkrepo); stale "$D" commit-msg; printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"; git -C "$D" config --unset merge.ff
OUT=$( { (cd "$D" && HOME="$D/fakehome" bash "$L/hooks/agent/session-start.sh" 2>&1); echo "rc=$?"; } | ctx)
say "$(grep -c 'rc=0' <<<"$OUT")" "1" "hand-wired, auto: the hook exits 0"
say "$(grep -c 'updated git hooks\|could not update' <<<"$OUT")" "0" "…and says nothing about syncing"
say "$(grep -c 'flight-rules doctor' <<<"$OUT")" "1" "…while doctor still runs"
rm -rf "$D" "$L" "$T"

echo "What the person must act on is shown to them, not only to the assistant:"
# Plain stdout reaches the assistant alone, so a fresh plugin user never saw doctor's
# install command (live 2.1.296 session, 2026-10-13). systemMessage is what the screen shows.
D=$(mkrepo); git -C "$D" config --unset merge.ff
J=$(raw "$D")
say "$(one_object "$J" && echo json)" "json" "the output is one JSON object"
say "$(usr <<<"$J" | grep -c 'flight-rules doctor')" "1" "doctor's finding is in the user's message"
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "…with the problem line itself"
say "$(ctx <<<"$J" | grep -c 'merge.ff')" "1" "…and in the assistant's context"
say "$(ctx <<<"$J" | grep -c "Already on the user's screen at session start: doctor's ❌ lines")" "1" "…which says the user has already seen it"
rm -rf "$D"
# A conf left in the folder flight-rules no longer reads (#201; temporary, #202): the
# project is on the built-in defaults, so the person is told, not only the assistant.
OLD_RE="flight-rules no longer reads $OLD_DIR/, and this project still has what it read there — each goes to its new home: $OLD_DIR/flight-rules.conf → copy it to .flight-rules/conf"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
J=$(raw "$D")
say "$(usr <<<"$J" | grep -cF "$OLD_RE")" "1" "a conf left in the old folder, flight-rules' hooks installed: doctor's ❌ for it is on screen"
rm -rf "$D"
# It is adoption, as the old conf was while it was read: with no core.hooksPath the ❌ was
# on screen once, as the install hint, then never; beside a hook manager's folder, never
# (/dg of #201, run one: H1, F1, D-1, G-4).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
git -C "$D" config --unset core.hooksPath; rm "$D/.flight-rules/hooks/pre-merge-commit"   # not adopted by the committed gate
say "$(raw "$D" | usr | grep -cF "$OLD_RE")" "1" "the old conf, no core.hooksPath: the ❌ is on screen"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*    # the next day; any hint flag is kept
say "$(raw "$D" | usr | grep -cF "$OLD_RE")" "1" "…and again the next day"
rm -rf "$D"
# A fresh clone with the hooks committed in the old folder as well: the doctor's route that
# wires them there, 0.29.0's, is on screen beside it, daily, as that ❌ is (0.30.0 release
# review, 2b: A1, B1, E1).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" && mv "$D/.flight-rules/hooks" "$D/$OLD_DIR/hooks" || die "could not lay out the old folder in $D"
git -C "$D" config --unset core.hooksPath
OLD_WIRE="git config core.hooksPath $OLD_DIR/hooks && git config merge.ff false"
J=$(raw "$D")
say "$(usr <<<"$J" | grep -cF "$OLD_WIRE")$(usr <<<"$J" | grep -cF "$OLD_RE")$(usr <<<"$J" | grep -c 'To install them into')" "110" "a fresh clone, the hooks and the conf in the old folder: the git config route on screen, beside the old-layout ❌, and no install"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*    # the next day; any hint flag is kept
say "$(raw "$D" | usr | grep -cF "$OLD_WIRE")" "1" "…and again the next day"
rm -rf "$D"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
mkdir -p "$D/.husky"; printf '#!/bin/sh\nnpx lint-staged\n' > "$D/.husky/pre-commit"; chmod +x "$D/.husky/pre-commit"; git -C "$D" config core.hooksPath .husky; rm "$D/.flight-rules/hooks/pre-merge-commit"   # not adopted by the committed gate
say "$(raw "$D" | usr | grep -cF "$OLD_RE")" "1" "the old conf, core.hooksPath on a hook manager's folder: the ❌ is on screen"
rm -rf "$D"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/skills/x"; printf 'An extra check.\n' > "$D/$OLD_DIR/skills/x/EXTENSIONS.md"; rm "$D/.flight-rules/conf"; git -C "$D" config --unset core.hooksPath; rm "$D/.flight-rules/hooks/pre-merge-commit"   # not adopted by the committed gate
say "$(raw "$D" | usr | grep -cF "$OLD_DIR/skills/x/EXTENSIONS.md → copy it to .flight-rules/skills/x/")" "1" "an extension left in the old folder, no conf, no core.hooksPath: the ❌ is on screen"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*    # the next day; the hint flag kept
J=$(raw "$D")
say "$(usr <<<"$J" | grep -cF "$OLD_DIR/skills/x/EXTENSIONS.md → copy it to .flight-rules/skills/x/")$(ctx <<<"$J" | grep -c 'flight-rules doctor')" "11" "…and again the next day (run 4, F4)"
rm -rf "$D"
# flight-rules' gate committed in .flight-rules/hooks/ is adoption, whatever this clone's
# core.hooksPath says: on one left naming the old folder, gone, git runs no hooks, and
# that ❌ stayed off the screen (run 4, F6).
D=$(mkrepo); rm "$D/.flight-rules/conf"; git -C "$D" config core.hooksPath "$OLD_DIR/hooks"
J=$(raw "$D")
say "$(usr <<<"$J" | grep -c "core.hooksPath=$OLD_DIR/hooks but that directory does not exist")$(ctx <<<"$J" | grep -c 'flight-rules doctor')" "11" "no conf, core.hooksPath on a missing old folder, the gate committed in .flight-rules/hooks: the hooks-path ❌ is on screen"
rm -rf "$D"
# …and the same set in this worktree's own config (extensions.worktreeConfig), which
# --local does not read (run 5, Antigravity).
D=$(mkrepo); rm "$D/.flight-rules/conf"; git -C "$D" config --unset core.hooksPath; git -C "$D" config extensions.worktreeConfig true; git -C "$D" config --worktree core.hooksPath "$OLD_DIR/hooks"
J=$(raw "$D")
say "$(usr <<<"$J" | grep -c "core.hooksPath=$OLD_DIR/hooks but that directory does not exist")$(ctx <<<"$J" | grep -c 'flight-rules doctor')" "11" "…set in the worktree's config: the hooks-path ❌ is on screen"
rm -rf "$D"
# Only flight-rules' own names count as adoption: a design record, or any rules/*.md, may be
# another tool's, and counted, a repo that never adopted flight-rules got the doctor's ❌
# on screen daily — with husky's hooks, eleven of them (2026-10-13; run three, D-1, G-1).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; printf 'the record\n' > "$D/$OLD_DIR/design.md"; rm "$D/.flight-rules/conf"; git -C "$D" config --unset core.hooksPath; rm "$D/.flight-rules/hooks/pre-merge-commit"   # not adopted by the committed gate
raw "$D" >/dev/null; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*    # the next day; the hint flag kept
J=$(raw "$D")
say "$(ctx <<<"$J" | grep -c "$OLD_DIR/design.md is where /ux kept its design record")$(jq -r 'has("systemMessage")' <<<"$J")" "1false" "only an old design record, no conf, no core.hooksPath: the assistant is told, the screen is not, the next day"
rm -rf "$D"
F=$(tmpd); git -C "$F" init -q || die "git init failed in $F"
mkdir -p "$F/.husky" "$F/fakehome" "$F/$OLD_DIR/rules"; printf '#!/bin/sh\nnpx lint-staged\n' > "$F/.husky/pre-commit"; chmod +x "$F/.husky/pre-commit"
printf 'x\n' > "$F/$OLD_DIR/rules/x.md"; git -C "$F" config core.hooksPath .husky
J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
say "$(ctx <<<"$J" | grep -c 'flight-rules doctor')$(jq -r 'has("systemMessage")' <<<"$J")" "1false" "husky's core.hooksPath and a rules/x.md in the old folder: the doctor runs for the assistant, nothing on screen"
rm -rf "$F"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/rules"; printf '# Engineering Principles\n' > "$D/$OLD_DIR/rules/engineering-principles.md"; rm "$D/.flight-rules/conf"; git -C "$D" config --unset core.hooksPath; rm "$D/.flight-rules/hooks/pre-merge-commit"   # not adopted by the committed gate
raw "$D" >/dev/null; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*    # the next day; the hint flag kept
say "$(raw "$D" | usr | grep -cF "$OLD_DIR/rules/ → .flight-rules/rules/")" "1" "the principles' copy in the old folder, no conf, no core.hooksPath: on screen the next day too"
rm -rf "$D"
# Any rule file by a name flight-rules shipped is adoption, as the doctor's ❌ names it:
# the two read one list (0.30.0 release review, B3/G4).
say "$(sed -n '/^fr_rules_in() {/,/^}/p' "$HOOK")" "$(sed -n '/^fr_rules_in() {/,/^}/p' "$H/../flight-rules-doctor.sh")" "fr_rules_in is the doctor's, verbatim"
say "$(sed -n '/^fr_rules_in() {/,/^}/p' "$HOOK" | grep -c .)" "7" "…and is there to compare (7 lines)"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/rules"; printf 'x\n' > "$D/$OLD_DIR/rules/git-worktree-workflow.md"; rm "$D/.flight-rules/conf"; git -C "$D" config --unset core.hooksPath; rm "$D/.flight-rules/hooks/pre-merge-commit"   # not adopted by the committed gate
raw "$D" >/dev/null; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*    # the next day; the hint flag kept
say "$(raw "$D" | usr | grep -cF "$OLD_DIR/rules/ → .flight-rules/rules/")" "1" "another of flight-rules' rule files in the old folder, no conf, no core.hooksPath: on screen the next day too"
rm -rf "$D"
# An extension copied, the same, and kept for clones still on 0.29.0 (the CHANGELOG's
# step 1): the doctor's ✅, so nothing on screen (0.30.0 release review, N1).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/skills/x" "$D/.flight-rules/skills/x"; printf 'An extra check.\n' > "$D/$OLD_DIR/skills/x/EXTENSIONS.md"; cp "$D/$OLD_DIR/skills/x/EXTENSIONS.md" "$D/.flight-rules/skills/x/"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$HOOK" 2>/dev/null); echo "rc=$?")
say "$(grep -c '^rc=0$' <<<"$J")$(usr <<<"$J" | grep -vc '^rc=')$(ctx <<<"$J" | grep -c 'skills/x\|HARNESS')" "100" "an extension copied and kept, the same: exit 0, nothing on screen, nothing to the assistant"
rm -rf "$D"
# A ⚠️ alone stays off the screen: no conf is a choice in a main-only project, and a
# warning only the project can silence would repeat every day (review, 2026-10-13).
D=$(mkrepo); rm "$D/.flight-rules/conf"
J=$(raw "$D")
say "$(ctx <<<"$J" | grep -cF '.flight-rules/conf absent')" "1" "a ⚠️ warning reaches the assistant"
say "$(jq -r 'has("systemMessage")' <<<"$J")" "false" "…and nothing is put on the user's screen for it"
rm -rf "$D"
# Beside a ❌, the ⚠️ is still kept off the screen.
D=$(mkrepo); rm "$D/.flight-rules/conf"; git -C "$D" config --unset merge.ff
J=$(raw "$D")
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "with a ❌ as well: the ❌ is on screen"
say "$(usr <<<"$J" | grep -cF '.flight-rules/conf absent')" "0" "…the ⚠️ is not"
say "$(ctx <<<"$J" | grep -cF '.flight-rules/conf absent')" "1" "…and the assistant has both"
rm -rf "$D"
D=$(mkrepo); branch "$D" fix/merged merge
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/merged" fix/merged
J=$(raw "$D")
say "$(ctx <<<"$J" | grep -c 'Branch: fix/merged')" "1" "the worktree reminder is in the assistant's context"
say "$(jq -r 'has("systemMessage")' <<<"$J")" "false" "…and nothing is put on the user's screen for it"
rm -rf "$D"

echo "The screen is for projects that use flight-rules:"
# A plugin enabled for the whole account opens every repo; a daily ❌ there, or in a
# directory that is no repo, is the nag that gets it switched off (fix review, 2026-10-13).
N=$(tmpd)
J=$( (cd "$N" && HOME="$N/fakehome" bash "$HOOK" 2>/dev/null) )
say "$(ctx <<<"$J" | grep -c 'not inside a git repository')" "1" "outside a repo: the assistant is told"
say "$(jq -r 'has("systemMessage")' <<<"$J")" "false" "…and nothing is put on screen"
rm -rf "$N"
F=$(tmpd); git -C "$F" init -q || die "git init failed in $F"
J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
say "$(usr <<<"$J" | grep -c 'core.hooksPath is not set')" "1" "a repo without flight-rules: the install hint is shown once"
rm -f "$F"/fakehome/.claude/hooks/.worktree-check-*    # the next day
J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
say "$(ctx <<<"$J" | grep -c 'core.hooksPath is not set')" "1" "…the next day the assistant is still told"
say "$(jq -r 'has("systemMessage")' <<<"$J")" "false" "…and the screen is not"
rm -rf "$F"
D=$(mkrepo); git -C "$D" config --unset merge.ff
raw "$D" >/dev/null; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$(raw "$D" | usr | grep -c 'merge.ff')" "1" "a project using flight-rules: a ❌ is on screen again the next day"
# From a subdirectory too: adoption is judged at the repo root, not the cwd.
mkdir -p "$D/sub"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$( (cd "$D/sub" && HOME="$D/fakehome" bash "$HOOK" 2>/dev/null) | usr | grep -c 'merge.ff')" "1" "…and from a subdirectory of it"
rm -rf "$D"
# The conf alone is adoption: with the git hooks not installed yet, that ❌ is on screen
# every day, not once as the hint is. Every fixture above also has the gate installed.
D=$(mkrepo); git -C "$D" config --unset core.hooksPath
raw "$D" >/dev/null; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$(raw "$D" | usr | grep -c 'core.hooksPath is not set')" "1" "a conf and no git hooks installed: the ❌ is on screen again the next day"
rm -rf "$D"
# Another tool's hooks (husky): any core.hooksPath counted as adoption, and the repo
# got eight ❌ a day plus a command that wrote the gates into .husky/ (fix review,
# 2026-10-13). The assistant is told; the screen never is.
for scope in local global; do
  F=$(tmpd); git -C "$F" init -q || die "git init failed in $F"
  mkdir -p "$F/.husky" "$F/fakehome"; printf '#!/bin/sh\nnpx lint-staged\n' > "$F/.husky/pre-commit"
  if [ "$scope" = local ]; then git -C "$F" config core.hooksPath .husky
  else printf '[core]\n\thooksPath = %s\n' "$F/.husky" > "$F/fakehome/.gitconfig"; fi
  J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
  say "$(ctx <<<"$J" | grep -c 'missing from')" "6" "husky as $scope core.hooksPath: the assistant is told"
  say "$(jq -r 'has("systemMessage")' <<<"$J")" "false" "…and nothing is put on screen"
  rm -f "$F"/fakehome/.claude/hooks/.worktree-check-*
  say "$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) | jq -r 'has("systemMessage")')" "false" "…the next day either"
  rm -rf "$F"
done
# flight-rules' hooks at core.hooksPath = ~/…: read raw, the path was joined to the repo
# root, the gate was not found there, and an adopted project got no screen.
F=$(mkrepo); rm "$F/.flight-rules/conf"; git -C "$F" config --unset merge.ff
mkdir -p "$F/fakehome/hk"; cp "$F"/.flight-rules/hooks/pre-* "$F"/.flight-rules/hooks/commit-msg "$F"/.flight-rules/hooks/post-merge "$F"/.flight-rules/hooks/reference-transaction "$F/fakehome/hk/"
git -C "$F" config core.hooksPath '~/hk'
J=$(raw "$F")
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "flight-rules' hooks at ~/hk: adopted, the ❌ is on screen"
say "$(ctx <<<"$J" | grep -c 'does not exist')" "0" "…and the assistant is not told the path is missing"
rm -rf "$F"
# Committed flight-rules hooks beside another tool's GLOBAL hooksPath: counting
# .flight-rules/hooks/ as adoption put a daily `cp` into that tool's directory on screen.
F=$(mkrepo); git -C "$F" config --unset core.hooksPath; rm "$F/.flight-rules/conf"
mkdir -p "$F/fakehome/githooks"; printf '[core]\n\thooksPath = %s\n' "$F/fakehome/githooks" > "$F/fakehome/.gitconfig"
J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
say "$(ctx <<<"$J" | grep -c 'missing from')" "7" "committed hooks + a foreign global hooksPath: the assistant is told"
say "$(jq -r 'has("systemMessage")' <<<"$J")" "false" "…and nothing is put on screen"
rm -rf "$F"
# The gate committed is adoption only where this clone runs no hooks (run 4, F6; run 5,
# F3/D-2): core.hooksPath unset at every scope — on screen daily, not once — but beside a
# local folder that is there, a project's own or husky's, nothing on screen, as before.
F=$(mkrepo); git -C "$F" config --unset core.hooksPath; rm "$F/.flight-rules/conf"
raw "$F" >/dev/null; rm -f "$F"/fakehome/.claude/hooks/.worktree-check-*    # the next day; the hint flag kept
J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
say "$(usr <<<"$J" | grep -c 'core.hooksPath is not set')$(ctx <<<"$J" | grep -c 'flight-rules doctor')" "11" "the gate committed, no conf, no core.hooksPath at any scope: on screen the next day"
rm -rf "$F"
for own in githooks husky; do
  F=$(mkrepo); rm "$F/.flight-rules/conf"; mkdir -p "$F/.$own"
  if [ "$own" = husky ]; then printf '#!/bin/sh\nnpx lint-staged\n' > "$F/.husky/pre-commit"; chmod +x "$F/.husky/pre-commit"
  else printf 'notes\n' > "$F/.githooks/README"; fi
  git -C "$F" config core.hooksPath ".$own"
  J=$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) )
  say "$(ctx <<<"$J" | grep -c 'flight-rules doctor')$(jq -r 'has("systemMessage")' <<<"$J")" "1false" "the gate committed beside a local .$own that is there: the assistant is told, nothing on screen"
  rm -rf "$F"
done
# The hint is once per repository, not per worktree.
F=$(tmpd); git -C "$F" init -q -b trunk && git -C "$F" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m base || die "repo in $F"
git -C "$F" worktree add -q "$F/wt" -b other || die "worktree in $F"
say "$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) | usr | grep -c 'core.hooksPath is not set')" "1" "the hint is shown in the main checkout"
say "$( (cd "$F/wt" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) | jq -r 'has("systemMessage")')" "false" "…and not again in a worktree of it"
rm -rf "$F"

echo "The sync command reaches the screen only beside a ❌ about a hook copy:"
# The ⚠️ that also asks for it is not shown, and a command next to an unrelated ❌ read
# as an instruction with no reason (fix review, 2026-10-13).
D=$(mkrepo); git -C "$D" config --unset merge.ff; echo "# my own tweak" >> "$D/.flight-rules/hooks/post-merge"
J=$(raw "$D")
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "unrelated ❌ beside an adapted ⚠️: the ❌ is on screen"
say "$(usr <<<"$J" | grep -c 'to update:')" "0" "…the sync command is not"
say "$(ctx <<<"$J" | grep -c 'to update:')" "1" "…the assistant has it"
rm -rf "$D"
D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-commit"
say "$(raw "$D" | usr | grep -c 'to update: .*--stale-only')" "1" "a missing hook: the --stale-only sync command is on screen"
rm -rf "$D"
# The stale copy is the case this exists for (AppliHawk); the filter matches doctor's
# wording, so a rewording that drops it fails here (fix review, 2026-10-13).
D=$(mkrepo); stale "$D" commit-msg
J=$(raw "$D")
say "$(usr <<<"$J" | grep -c 'commit-msg is the flight-rules 0.0.1 copy')" "1" "a stale hook copy: the ❌ is on screen"
say "$(usr <<<"$J" | grep -c 'to update: .*--stale-only')" "1" "…with the sync command"
rm -rf "$D"

echo "Without jq or python3, plain text for the assistant, and no claim the user saw it:"
NJ=$(tmpd); mkdir -p "$NJ/hooks/agent"; cp "$H/../flight-rules-doctor.sh" "$NJ/hooks/"
sed 's/command -v jq >/command -v no-such-jq >/; s/command -v python3 >/command -v no-such-py >/' "$HOOK" > "$NJ/hooks/agent/session-start.sh" || die "no-tools copy"
D=$(mkrepo); git -C "$D" config --unset merge.ff
OUT=$( { (cd "$D" && HOME="$D/fakehome" bash "$NJ/hooks/agent/session-start.sh" 2>/dev/null); echo "rc=$?"; } )
say "$(grep -c "merge.ff is 'unset'" <<<"$OUT")" "1" "the doctor line is in the plain text"
say "$(grep -cE "Already on the user's screen|user was shown" <<<"$OUT")" "0" "…without saying the user saw it"
say "$(grep -c '^rc=0$' <<<"$OUT")" "1" "…and the hook exits 0"
rm -rf "$D"
# The once-ever hint is not spent by output that never reached the screen.
F=$(tmpd); git -C "$F" init -q || die "git init failed in $F"
FIRST=$( { (cd "$F" && HOME="$F/fakehome" bash "$NJ/hooks/agent/session-start.sh" 2>/dev/null); echo "rc=$?"; } )
say "$(grep -c 'core.hooksPath is not set' <<<"$FIRST")" "1" "the plain-text run carried the hint"
say "$(grep -c '^rc=0$' <<<"$FIRST")" "1" "…and exited 0"
rm -f "$F"/fakehome/.claude/hooks/.worktree-check-*
say "$( (cd "$F" && HOME="$F/fakehome" bash "$HOOK" 2>/dev/null) | usr | grep -c 'core.hooksPath is not set')" "1" "a hint given as plain text is shown on the next JSON run"
rm -rf "$F"
# A python3 that fails — the macOS stub without Command Line Tools — falls back too.
sed 's/command -v jq >/command -v no-such-jq >/; s/python3 -I -c /false /' "$HOOK" > "$NJ/hooks/agent/session-start.sh" || die "stub copy"
D=$(mkrepo); git -C "$D" config --unset merge.ff
OUT=$( { (cd "$D" && HOME="$D/fakehome" bash "$NJ/hooks/agent/session-start.sh" 2>/dev/null); echo "rc=$?"; } )
say "$(grep -c "merge.ff is 'unset'" <<<"$OUT")" "1" "a failing python3: the plain text still comes out"
say "$(grep -c '^rc=0$' <<<"$OUT")" "1" "…and the hook exits 0"
rm -rf "$D" "$NJ"

echo "Without jq, the python3 fallback does not run the project's own json.py:"
# python3 puts the working directory — the project — first on its import path, so a
# json.py there ran at session start (security review, 2026-10-13). Both SessionStart
# hooks, each with the jq branch disabled in a copy so the fallback is what runs.
NJ=$(tmpd); mkdir -p "$NJ/hooks/agent" "$NJ/rules"
sed 's/command -v jq >/command -v no-such-jq >/' "$HOOK" > "$NJ/hooks/agent/session-start.sh" \
  && sed 's/command -v jq >/command -v no-such-jq >/' "$H/../session-start-rules.sh" > "$NJ/hooks/session-start-rules.sh" \
  && cp "$H/../flight-rules-doctor.sh" "$NJ/hooks/" && cp "$H/../../rules/engineering-principles.md" "$NJ/rules/" \
  || die "could not lay out the no-jq copy"
D=$(mkrepo); git -C "$D" config --unset merge.ff
printf 'open("%s/PWNED", "w").write("x")\nfrom json import *\n' "$D" > "$D/json.py"
J=$( (cd "$D" && HOME="$D/fakehome" bash "$NJ/hooks/agent/session-start.sh" 2>/dev/null) )
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "session-start.sh: the python3 fallback still prints the JSON"
say "$([ -e "$D/PWNED" ] && echo ran || echo not)" "not" "…and the project's json.py did not run"
J=$( (cd "$D" && bash "$NJ/hooks/session-start-rules.sh" 2>/dev/null) )
say "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$J" 2>/dev/null | grep -c 'Engineering Principles')" "1" "session-start-rules.sh: the fallback still injects the rules"
say "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$J" 2>/dev/null | grep -c 'trigger: always_on')" "0" "…without the front-matter header Antigravity reads"
say "$([ -e "$D/PWNED" ] && echo ran || echo not)" "not" "…and the project's json.py did not run"
rm -rf "$D" "$NJ"

echo "A detached-HEAD worktree has no branch and is skipped:"
D=$(mkrepo)
branch "$D" fix/merged merge
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/merged" fix/merged
git -C "$D" worktree add -q --detach "$D/.flight-rules/worktrees/detached"
OUT=$(run "$D")
say "$(grep -c 'Branch: fix/merged' <<<"$OUT")" "1" "the merged worktree beside it is reported"
say "$(grep -c 'detached' <<<"$OUT")" "0" "a detached worktree is not reported stale"
rm -rf "$D"

echo "After /reload-plugins, the next prompt says the session's version changed (#94):"
# No hook event fires on a reload, and SessionStart does not fire again, so a project
# kept three stale hooks under 0.26.0 and nothing said a new session was needed
# (AppliHawk, 2026-10-21). SessionStart records the version under the session id on
# stdin; UserPromptSubmit runs the hook with --prompt, which compares and does nothing
# else (batch review, 2026-10-24: a prompt that ran the sync downgraded hooks from an
# older session, and re-ran everything from a subdirectory).
T=$(mkplugin); printf '{ "name": "flight-rules", "version": "1.0.0" }\n' > "$T/.claude-plugin/plugin.json"
D=$(mkrepo); printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: conf" --no-verify
SF="$D/fakehome/.claude/hooks/.session-version-"
# SS <session id> [dir] [plugin] [flag, default --plugin; "" for a hand-wired run]:
# SessionStart; UP: the same as a prompt. rc on the last line.
SS() { (cd "${2:-$D}" && env -u CLAUDE_CODE_SESSION_ATTENDED HOME="$D/fakehome" bash "${3:-$T}/hooks/agent/session-start.sh" ${4---plugin} 2>&1 <<<"{\"session_id\":\"$1\",\"hook_event_name\":\"SessionStart\"}"); echo "rc=$?"; }
UP() { (cd "${2:-$D}" && env -u CLAUDE_CODE_SESSION_ATTENDED HOME="$D/fakehome" bash "${3:-$T}/hooks/agent/session-start.sh" --prompt ${4---plugin} 2>&1 <<<"{\"session_id\":\"$1\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"hi\"}"); echo "rc=$?"; }
body() { grep -v '^rc=' <<<"$1" | grep -c .; }
rc() { tail -1 <<<"$1"; }
J=$(SS s-a)
say "$(rc "$J")" "rc=0" "SessionStart with a session id exits 0"
say "$(cat "${SF}s-a" 2>/dev/null)" "1.0.0" "…and records the version it started on"
J=$(UP s-a)
say "$(rc "$J")" "rc=0" "a prompt in that session, same version: exits 0"
say "$(body "$J")" "0" "…saying nothing"
say "$(cat "${SF}s-a" 2>/dev/null)" "1.0.0" "…and leaving the record as it was"
# The update and reload: this session's hooks are now 1.0.1's; a git hook is behind.
printf '{ "name": "flight-rules", "version": "1.0.1" }\n' > "$T/.claude-plugin/plugin.json"; stale "$D" commit-msg
cp "$D/.flight-rules/hooks/commit-msg" "$D/before-commit-msg"
J=$(UP s-a)
say "$(rc "$J")" "rc=0" "the first prompt after the reload exits 0"
say "$(grep -v '^rc=' <<<"$J" | jq -r '.hookSpecificOutput.hookEventName')" "UserPromptSubmit" "…answering as UserPromptSubmit"
say "$(usr <<<"$J" | grep -c 'flight-rules is now 1.0.1 in this session (it was 1.0.0)')" "1" "…says on screen the plugin changed under the session"
say "$(usr <<<"$J" | grep -c 'Start a new session to get both')" "1" "…and that a new session loads the rules and runs the checks"
say "$(ctx <<<"$J" | grep -c 'its rules are not')" "1" "…telling the assistant too"
say "$(ctx <<<"$J" | grep -c "Already on the user's screen with this prompt")" "1" "…which is told the user saw it"
say "$(cmp -s "$D/.flight-rules/hooks/commit-msg" "$D/before-commit-msg" && echo same)" "same" "…and syncs nothing: the stale hook waits for the new session"
say "$(usr <<<"$J" | grep -c 'merge.ff\|synced')" "0" "…nor runs doctor or the sync"
say "$(cat "${SF}s-a" 2>/dev/null)" "1.0.1" "…and records the new version"
J=$(UP s-a)
say "$(rc "$J")" "rc=0" "the prompt after that exits 0"
say "$(body "$J")" "0" "…saying nothing: it was said once"
# Another session that already ran the new version must not hide the notice from this
# one (the per-project flag did).
printf '{ "name": "flight-rules", "version": "1.0.0" }\n' > "$T/.claude-plugin/plugin.json"; SS s-b >/dev/null
printf '{ "name": "flight-rules", "version": "1.0.1" }\n' > "$T/.claude-plugin/plugin.json"; SS s-c >/dev/null
J=$(UP s-b)
say "$(usr <<<"$J" | grep -c 'now 1.0.1 in this session (it was 1.0.0)')" "1" "a reloaded session is told even when another ran the new version first"
rm -rf "$D" "$T"
# An older session left open, on the older plugin, after a newer one synced the hooks:
# its prompts, on any day, change nothing and say nothing (it used to sync back down).
T0=$(mkplugin); printf '{ "name": "flight-rules", "version": "1.0.0" }\n' > "$T0/.claude-plugin/plugin.json"
T1=$(mkplugin); printf '{ "name": "flight-rules", "version": "1.0.1" }\n' > "$T1/.claude-plugin/plugin.json"
D=$(mkrepo); printf 'HOOK_SYNC=auto\nPROTECTED_BRANCHES=^main$\n' >> "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: conf" --no-verify
SF="$D/fakehome/.claude/hooks/.session-version-"
SS old "$D" "$T0" >/dev/null; SS new "$D" "$T1" >/dev/null
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*   # the next day: no daily flag
before=$(git -C "$D" status --porcelain; find "$D/.flight-rules/hooks" -type f -exec cksum {} + | sort)
J=$(UP old "$D" "$T0")
say "$(rc "$J")" "rc=0" "an older session's prompt the next day exits 0"
say "$(body "$J")" "0" "…saying nothing: its own version has not changed"
say "$( [ "$(git -C "$D" status --porcelain; find "$D/.flight-rules/hooks" -type f -exec cksum {} + | sort)" = "$before" ] && echo same)" "same" "…and writing nothing in the project"
say "$(ls -a "$D"/fakehome/.claude/hooks/ | grep -c '^\.worktree-check-')" "0" "…nor running the day's checks"
# From a subdirectory or a worktree: the session is the same, and so is the answer.
mkdir -p "$D/sub"; git -C "$D" worktree add -q "$D/.flight-rules/worktrees/w" -b feat/w 2>/dev/null
J=$(UP new "$D/sub" "$T1")
say "$(rc "$J")" "rc=0" "a prompt from a subdirectory exits 0"
say "$(body "$J")" "0" "…saying nothing, running nothing"
J=$(UP new "$D/.flight-rules/worktrees/w" "$T1")
say "$(rc "$J")" "rc=0" "a prompt from a worktree exits 0"
say "$(body "$J")" "0" "…saying nothing, running nothing"
say "$(ls -a "$D"/fakehome/.claude/hooks/ | grep -c '^\.worktree-check-')" "0" "…neither one spending a day's flag"
# A session with no record (it started before versions were recorded): never told.
J=$(UP never-started "$D" "$T1")
say "$(rc "$J")" "rc=0" "a session with no record: exits 0"
say "$(body "$J")" "0" "…saying nothing"
say "$(ls -a "$D"/fakehome/.claude/hooks/ | grep -c '^\.session-version-never-started')" "0" "…and recording nothing"
# An id with characters a session id does not have names no file.
J=$(SS 'a*b c' "$D" "$T1")
say "$(rc "$J")" "rc=0" "a session id with * and a space: SessionStart exits 0"
say "$(ls -a "$D/fakehome/.claude/hooks" | grep -c 'session-version-a')" "0" "…and no file is made from it"
say "$(usr <<<"$J" | grep -c 'merge.ff')" "0" "…the day's run having been spent above"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
# stdin left open with nothing on it: the read gives up, and the run goes on (a test
# runner's socket held it until killed, 2026-10-24; Claude Code's timeout drops the output).
# With --plugin, the only run that reads stdin: without it this passed with the read
# untimed (0.27.0 release review).
t0=$(date +%s)
J=$( { sleep 20 & echo $! > "$D/sleeper"; } | (cd "$D" && env -u CLAUDE_CODE_SESSION_ATTENDED HOME="$D/fakehome" bash "$T1/hooks/agent/session-start.sh" --plugin 2>&1); echo "rc=$?")
kill "$(cat "$D/sleeper")" 2>/dev/null; t1=$(date +%s)
say "$(rc "$J")" "rc=0" "stdin left open: SessionStart exits 0"
say "$([ $((t1 - t0)) -lt 10 ] && echo bounded)" "bounded" "…within seconds, not when stdin closes (took $((t1 - t0))s)"
rm -rf "$D" "$T0"
# Headless: no record at SessionStart, and a prompt is skipped outright.
D=$(mkrepo); git -C "$D" config --unset merge.ff
J=$( (cd "$D" && CLAUDE_CODE_SESSION_ATTENDED=0 HOME="$D/fakehome" bash "$T1/hooks/agent/session-start.sh" --plugin 2>&1 <<<'{"session_id":"h1"}'); echo "rc=$?")
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "headless SessionStart still runs"
say "$(ls -a "$D/fakehome/.claude/hooks" 2>/dev/null | grep -c 'session-version')" "0" "…recording no session version"
# Even with a record from another version (a session id seen attended before).
printf '0.0.1\n' > "$D/fakehome/.claude/hooks/.session-version-h1"
J=$( (cd "$D" && CLAUDE_CODE_SESSION_ATTENDED=0 HOME="$D/fakehome" bash "$T1/hooks/agent/session-start.sh" --prompt --plugin 2>&1 <<<'{"session_id":"h1"}'); echo "rc=$?")
say "$(rc "$J")" "rc=0" "headless, a prompt: exits 0"
say "$(body "$J")" "0" "…saying nothing, though the record is another version's"
say "$(cat "$D/fakehome/.claude/hooks/.session-version-h1")" "0.0.1" "…and leaving the record alone"
rm -rf "$D" "$T1"
# Two copies in one session — the plugin and a hand-wired copy that has a plugin.json
# (a vendored tree, or this repo's own wiring in a release worktree): only the plugin's
# records, so prompts through both never flip the notice (fix review: six in three).
T2=$(mkplugin); printf '{ "name": "flight-rules", "version": "1.0.0" }\n' > "$T2/.claude-plugin/plugin.json"
V=$(mkplugin); printf '{ "name": "flight-rules", "version": "1.0.1" }\n' > "$V/.claude-plugin/plugin.json"
D=$(mkrepo); SF="$D/fakehome/.claude/hooks/.session-version-"
SS two "$D" "$T2" >/dev/null; SS two "$D" "$V" "" >/dev/null
say "$(cat "${SF}two" 2>/dev/null)" "1.0.0" "two copies: SessionStart records the plugin's version only"
n=0; for c in "$T2" "$V" "$T2" "$V"; do
  [ "$c" = "$V" ] && J=$(UP two "$D" "$V" "") || J=$(UP two "$D" "$c")
  [ "$(rc "$J")" = rc=0 ] || n=$((n+100)); n=$((n + $(usr <<<"$J" | grep -c 'flight-rules is now')))
done
say "$n" "0" "…and four prompts through both copies: exit 0, no notice"
# The environment does not make a copy the plugin: only the flag hooks.json passes.
(cd "$D" && env -u CLAUDE_CODE_SESSION_ATTENDED CLAUDE_PLUGIN_ROOT="$V" HOME="$D/fakehome" bash "$V/hooks/agent/session-start.sh" <<<'{"session_id":"envonly"}' >/dev/null 2>&1)
say "$?" "0" "CLAUDE_PLUGIN_ROOT set, no --plugin: SessionStart exits 0"
say "$(ls -a "$D/fakehome/.claude/hooks" | grep -c 'session-version-envonly')" "0" "CLAUDE_PLUGIN_ROOT set, no --plugin: nothing recorded"
rm -rf "$D" "$T2" "$V"
# Hand-wired, with no plugin.json beside the hook: no version, so no record and no
# notice — the hook copied where ../../.claude-plugin does not exist.
L=$(tmpd); mkdir -p "$L/x/hooks/agent"; cp "$HOOK" "$L/x/hooks/agent/"; cp "$H/../flight-rules-doctor.sh" "$L/x/hooks/"
[ ! -e "$L/x/.claude-plugin" ] || die "hand-wired copy has a plugin.json"
D=$(mkrepo); git -C "$D" config --unset merge.ff
J=$(SS hw "$D" "$L/x")
say "$(usr <<<"$J" | grep -c 'merge.ff')" "1" "hand-wired, SessionStart runs doctor"
say "$(ls -a "$D/fakehome/.claude/hooks" | grep -c 'session-version')" "0" "…and records no version, having none"
J=$(UP hw "$D" "$L/x")
say "$(rc "$J")" "rc=0" "hand-wired, a prompt: exits 0"
say "$(body "$J")" "0" "…saying nothing"
rm -rf "$D" "$L"

echo
echo "OPEN_BRANCH_LIMIT warns when that many branches are open, and never blocks (#108):"
# More than ten branches sat unmerged in this repo (2026-10-20 to 10-23) and the owner
# saw the backlog only once they depended on each other. Open: a worktree's branch with
# commits not in the integration branch. Waiting: one with a passing note on its tip.
# open <repo> <name>: a worktree on a new branch off trunk, with a commit made there —
# not branch(), whose `add -A` in the main checkout would commit the conf edits below.
open() {
  local w="$1/.flight-rules/worktrees/${2//\//_}"
  git -C "$1" worktree add -q -b "$2" "$w" trunk 2>/dev/null || die "could not add a worktree for $2"
  echo "$2" > "$w/open.txt"; git -C "$w" add open.txt
  git -C "$w" commit -qm "chore: on $2" --no-verify >/dev/null || die "could not commit on $2"
}
OB() { (cd "$D" && HOME="$D/fakehome" bash "$HOOK" 2>/dev/null); echo "rc=$?"; }
D=$(mkrepo); open "$D" fix/a; open "$D" fix/b; printf 'OPEN_BRANCH_LIMIT=2\n' >> "$D/.flight-rules/conf"
git -C "$D" notes --ref=pre-merge-check add -m "passed: 2026-10-24T00:00:00Z branch:fix/a tree:$(git -C "$D" rev-parse 'fix/a^{tree}')" \
  -m "ran: ./test.sh → exit 0, 3 passed" fix/a || die "could not stamp fix/a"
# A bare passed: is what the gate refuses (#107), so it is not waiting either.
git -C "$D" notes --ref=pre-merge-check add -m "passed: 2026-10-24T00:00:00Z branch:fix/b" fix/b || die "could not stamp fix/b"
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "at the limit: exits 0"
say "$(usr <<<"$J" | grep -c '2 branches are open and not yet merged into trunk (OPEN_BRANCH_LIMIT is 2, in .flight-rules/conf)')" "1" "…warns on screen, with the count, the limit and where it is set"
say "$(usr <<<"$J" | grep -c '/feature-start asks before it opens another')" "1" "…saying /feature-start asks before opening more"
say "$(usr <<<"$J" | grep -c 'waiting to merge: fix/a$')" "1" "…naming the stamped one as waiting to merge"
say "$(usr <<<"$J" | grep -c 'Not yet passed: fix/b$')" "1" "…and the other, whose bare passed: note the gate refuses, as not yet passed"
say "$(ctx <<<"$J" | grep -c 'OPEN_BRANCH_LIMIT is 2')" "1" "…telling the assistant too"
say "$(ctx <<<"$J" | grep -c "Already on the user's screen at session start: the open-branch warning")" "1" "…which is told the user saw it"
# From a subdirectory, the same conf: read from $(pwd), there was none, and the warning
# went with nothing said (full release review, S2).
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*; mkdir -p "$D/sub"
J=$( (cd "$D/sub" && HOME="$D/fakehome" bash "$HOOK" 2>/dev/null); echo "rc=$?")
say "$(usr <<<"$J" | grep -c '2 branches are open and not yet merged into trunk (OPEN_BRANCH_LIMIT is 2, in .flight-rules/conf)')" "1" "…the same warning from a subdirectory of the project"
# Set from the environment, it says so: raising the conf's value would change nothing.
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && FLIGHT_RULES_OPEN_BRANCH_LIMIT=2 HOME="$D/fakehome" bash "$HOOK" 2>/dev/null); echo "rc=$?")
say "$(usr <<<"$J" | grep -c '(OPEN_BRANCH_LIMIT is 2, from FLIGHT_RULES_OPEN_BRANCH_LIMIT)')" "1" "…set by FLIGHT_RULES_OPEN_BRANCH_LIMIT, the warning names it, not the conf"
rm -rf "$D"
# Waiting needs both halves of what the gate takes (#107): a note on the tip's tree with no
# ran: line, and a ran: line on a note for an older tree, are each not yet passed.
D=$(mkrepo); open "$D" fix/a; open "$D" fix/b; printf 'OPEN_BRANCH_LIMIT=2\n' >> "$D/.flight-rules/conf"
git -C "$D" notes --ref=pre-merge-check add -m "passed: 2026-10-24T00:00:00Z branch:fix/a tree:$(git -C "$D" rev-parse 'fix/a^{tree}')" fix/a || die "could not stamp fix/a"
git -C "$D" notes --ref=pre-merge-check add -m "passed: 2026-10-24T00:00:00Z branch:fix/b tree:$(git -C "$D" rev-parse 'trunk^{tree}')" \
  -m "ran: ./test.sh → exit 0, 3 passed" fix/b || die "could not stamp fix/b"
J=$(OB)
say "$(usr <<<"$J" | grep -c 'Not yet passed: fix/a fix/b$')" "1" "no ran: line, or a note on an older tree: neither is waiting to merge"
rm -rf "$D"
# Below the limit, nothing — paired with the exit status and with the same run's
# reminder, so a hook that died cannot pass it. A merged branch is not open.
D=$(mkrepo); branch "$D" fix/m merge; git -C "$D" worktree add -q "$D/.flight-rules/worktrees/m" fix/m
open "$D" fix/a; printf 'OPEN_BRANCH_LIMIT=2\n' >> "$D/.flight-rules/conf"
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "one open and one merged, limit 2: exits 0"
say "$(ctx <<<"$J" | grep -c 'Branch: fix/m')" "1" "…the run reports (the merged worktree's reminder)"
say "$(ctx <<<"$J" | grep -c 'branches are open')" "0" "…and gives no open-branch warning"
# The default is 5; the environment comes first; off stands it down.
open "$D" fix/b; open "$D" fix/c; open "$D" fix/d
sed -i.bak '/OPEN_BRANCH_LIMIT/d' "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "four open, no setting: exits 0"
say "$(ctx <<<"$J" | grep -c 'Branch: fix/m')" "1" "…the run reports (the merged worktree's reminder)"
say "$(ctx <<<"$J" | grep -c 'branches are open')" "0" "…and gives no warning (default 5)"
open "$D" fix/e; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$(OB | usr | grep -c '5 branches are open and not yet merged into trunk (OPEN_BRANCH_LIMIT is 5, in .flight-rules/conf)')" "1" "…five: the warning"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$( (cd "$D" && FLIGHT_RULES_OPEN_BRANCH_LIMIT=9 HOME="$D/fakehome" bash "$HOOK" 2>/dev/null); echo "rc=$?")
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "…FLIGHT_RULES_OPEN_BRANCH_LIMIT=9: exits 0"
say "$(ctx <<<"$J" | grep -c 'Branch: fix/m')" "1" "…the run reports"
say "$(ctx <<<"$J" | grep -c 'branches are open')" "0" "…and the environment overrides the default"
printf 'OPEN_BRANCH_LIMIT=off\n' >> "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "OPEN_BRANCH_LIMIT=off: exits 0"
say "$(ctx <<<"$J" | grep -c 'branches are open')" "0" "…and gives no warning"
sed -i.bak 's/OPEN_BRANCH_LIMIT=off/OPEN_BRANCH_LIMIT=lots/' "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$(OB | usr | grep -c 'OPEN_BRANCH_LIMIT is 5,')" "1" "…a value that is not a number is taken as 5"
# Quoted, as doctor accepts it: doctor said ✅ 2 and the hook ran at 5 (batch review).
sed -i.bak "s/OPEN_BRANCH_LIMIT=lots/OPEN_BRANCH_LIMIT='3'/" "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$(OB | usr | grep -c '5 branches are open and not yet merged into trunk (OPEN_BRANCH_LIMIT is 3,')" "1" "…a quoted '3' is read as 3, as doctor reads it"
# …and so is a quoted INTEGRATION_BRANCH: kept with its quotes, it named no branch, and
# the count was "not made" while doctor showed ✅ (0.27.0 release review).
printf "INTEGRATION_BRANCH='trunk'\n" >> "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
say "$(OB | usr | grep -c '5 branches are open and not yet merged into trunk (OPEN_BRANCH_LIMIT is 3,')" "1" "…a quoted INTEGRATION_BRANCH is read as doctor reads it"
# A protected branch is not open work: main ahead of trunk after a release is not.
printf 'PROTECTED_BRANCHES=^(trunk|rel)$\nOPEN_BRANCH_LIMIT=5\n' >> "$D/.flight-rules/conf"; open "$D" rel
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$(OB)
say "$(usr <<<"$J" | grep -c '5 branches are open')" "1" "a protected branch is not counted: five open, not six"
say "$(usr <<<"$J" | grep -cE ' rel( |$)')" "0" "…and it is not named"
# A protected pattern that does not compile protects, as the sync takes it; doctor's ❌
# says so on the same run.
sed -i.bak '/^PROTECTED_BRANCHES=/d' "$D/.flight-rules/conf"; printf 'PROTECTED_BRANCHES=^(trunk\n' >> "$D/.flight-rules/conf"
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "PROTECTED_BRANCHES that does not compile: exits 0"
say "$(usr <<<"$J" | grep -c 'PROTECTED_BRANCHES')" "1" "…doctor's ❌ names it"
say "$(usr <<<"$J" | grep -c 'branches are open')" "0" "…and no branch is counted as open"
say "$(ctx <<<"$J" | grep -c 'OPEN_BRANCH_LIMIT: the protected pattern does not compile — open branches not counted')" "1" "…and the assistant is told the count was not made"
# bash 5.3 prints its own warning for the pattern; the count keeps it off stderr. OB()
# drops stderr, so one run keeps it apart, paired with the line above (Ubuntu 26.04 CI).
rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
E=$( (cd "$D" && HOME="$D/fakehome" bash "$HOOK" 2>&1 >"$D.ob") )
say "$(ctx <"$D.ob" | grep -c 'OPEN_BRANCH_LIMIT: the protected pattern does not compile — open branches not counted')$(grep -c 'invalid regular expression' <<<"$E")" "10" "…with no warning of bash's own on stderr (bash 5.3)"
rm -f "$D.ob"
# Without the conf, the project does not use flight-rules: not told how to run branches.
# A main for the default INTEGRATION_BRANCH to find, so it is the conf that silences it.
git -C "$D" branch main trunk || die "could not make main"
rm "$D/.flight-rules/conf"; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "no conf: exits 0"
say "$(ctx <<<"$J" | grep -cF '.flight-rules/conf absent')" "1" "…the run reports (doctor's warning)"
say "$(ctx <<<"$J" | grep -c 'branches are open')" "0" "…and gives no open-branch warning"
rm -rf "$D"
# A clone with no local integration branch counts against origin's; with neither, the
# assistant is told the count was not made — never silence that reads as "under".
D=$(mkrepo); open "$D" fix/a; open "$D" fix/b; printf 'OPEN_BRANCH_LIMIT=2\n' >> "$D/.flight-rules/conf"
git -C "$D" update-ref refs/remotes/origin/trunk trunk; git -C "$D" checkout -q -b elsewhere
git -C "$D" branch -D trunk >/dev/null || die "could not drop the local trunk"
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "only origin/trunk: exits 0"
say "$(usr <<<"$J" | grep -c '2 branches are open and not yet merged into origin/trunk')" "1" "…counts against origin/trunk"
git -C "$D" update-ref -d refs/remotes/origin/trunk; rm -f "$D"/fakehome/.claude/hooks/.worktree-check-*
J=$(OB)
say "$(ctx <<<"$J" | grep -c '^rc=0$')" "1" "no trunk, local or origin: exits 0"
say "$(ctx <<<"$J" | grep -c 'OPEN_BRANCH_LIMIT: no trunk here, local or origin/ — open branches not counted')" "1" "…the assistant is told the count was not made"
say "$(usr <<<"$J" | grep -c 'not counted')" "0" "…off the screen"
rm -rf "$D"

echo "/feature-start step 5 counts what session-start counts (0.27.0 release review):"
# The skill's snippet, run as written. With the pattern unset it used a bare `main`, or
# grepped an empty pattern that left out every branch; with `off` it grepped for "off".
FS_SKILL="$H/../../skills/feature-start/SKILL.md"
SNIP=$(awk '/^5\. \*\*Count the open branches/{s=1} s && /^   ```bash$/{b=1; next} b && /^   ```$/{exit} b{sub(/^   /, ""); print}' "$FS_SKILL")
[ -n "$SNIP" ] || die "no bash block in step 5 of $FS_SKILL"
# The skill's snippets run in whichever shell the assistant has, zsh on macOS. Run under
# bash alone, a ref list split only by bash passed here and counted nothing in zsh (fix
# review, 2026-10-26). in_shells <cmd>: its output in bash, and in zsh where there is one;
# when the two differ, both, so an assertion on it fails.
# zsh -f: no ~/.zshenv, which could set SH_WORD_SPLIT and hide the very regression,
# or print and fail the comparison. No zsh here is said, once: silent, the suite read as
# having checked both (fix review, 2026-10-26). CI's macOS run always has zsh.
# Decided here, not in the function: it runs in $(…) subshells, where a flag set to
# say it once would be lost.
HAVE_ZSH=1; command -v zsh >/dev/null 2>&1 || { HAVE_ZSH=""; echo "  (no zsh here: the skill's snippets run in bash only)"; }
in_shells() {
  local b z; b=$(bash -c "$1" 2>&1)
  [ -n "$HAVE_ZSH" ] || { printf '%s' "$b"; return; }
  z=$(zsh -f -c "$1" 2>&1)
  if [ "$b" = "$z" ]; then printf '%s' "$b"; else printf 'bash: %s | zsh: %s' "$b" "$z"; fi
}
fs_count() {   # fs_count <repo> <{PROTECTED_BRANCHES} as substituted>: the branches the snippet lists, sorted, space-separated
  local s="${SNIP//'{INTEGRATION_BRANCH}'/trunk}"; s="${s//'{PROTECTED_BRANCHES}'/$2}"
  (cd "$1" && unset FLIGHT_RULES_PROTECTED_BRANCHES && in_shells "$s") | sort | tr '\n' ' '
}
D=$(mkrepo); open "$D" fix/domain-model; open "$D" staging; open "$D" fix/turn-off-x
sed -i.bak '/^PROTECTED_BRANCHES=/d' "$D/.flight-rules/conf"; printf 'OPEN_BRANCH_LIMIT=2\n' >> "$D/.flight-rules/conf"
say "$(fs_count "$D" '')" "fix/domain-model fix/turn-off-x " "unset: the hooks' anchored default leaves out staging, and only staging"
J=$(OB)
say "$(usr <<<"$J" | grep -c '2 branches are open')" "1" "…the two session-start counts"
say "$(fs_count "$D" off)" "fix/domain-model fix/turn-off-x staging " "off: nothing is left out, a name holding \"off\" included"
rm -rf "$D"
# Merged by PR: in origin's integration branch, not yet in the local one, which
# /feature-start fetches past and never moves. Counted against local trunk alone, every
# such branch stayed open, and five of them stopped /feature-start (full release review, A2).
D=$(mkrepo); open "$D" fix/a; open "$D" fix/b; printf 'OPEN_BRANCH_LIMIT=1\n' >> "$D/.flight-rules/conf"
PR=$(git -C "$D" commit-tree -p trunk -p fix/a -m "Merge pull request #1" 'fix/a^{tree}') || die "could not make the PR merge"
git -C "$D" update-ref refs/remotes/origin/trunk "$PR" || die "could not set origin/trunk"
J=$(OB)
say "$(usr <<<"$J" | grep -c '1 branches are open and not yet merged into trunk or origin/trunk')" "1" "merged on origin only: counted against trunk and origin/trunk"
say "$(usr <<<"$J" | grep -c 'Not yet passed: fix/b$')" "1" "…and only the unmerged branch is open"
say "$(fs_count "$D" '^trunk$')" "fix/b " "…as /feature-start step 5 counts it"
rm -rf "$D"

echo "/feature-start step 4: main's PR merge commits are not a divergence (0.27.0 release review):"
# A PR merged into main leaves a merge commit there and nowhere else, so origin/dev..origin/main
# is never empty in a project that promotes by PR, and step 4 stopped every branch as
# "diverged". The skill's check, run as written: content main lacks in trunk, or nothing.
S4=$(awk '/^     ```bash$/{b=1; s=""; next} b && /^     ```$/{b=0; if (s ~ /NOTHING TO RECONCILE/) {printf "%s", s; exit} next} b{sub(/^     /, ""); s=s $0 "\n"}' "$FS_SKILL")
[ -n "$S4" ] || die "no reconcile check in step 4 of $FS_SKILL"
fs_reconcile() { (cd "$1" && in_shells "${S4//'{INTEGRATION_BRANCH}'/trunk}"); }
# The probe runs in a fixture: run in the caller's folder, one with no commit skipped
# these cases on any git (Fable's review of the CI fixes, 2026-12-06).
D=$(mkrepo)
if git -C "$D" merge-tree --write-tree HEAD HEAD >/dev/null 2>&1; then
  open "$D" hot/x
  git -C "$D" update-ref refs/remotes/origin/trunk trunk || die "could not set origin/trunk"
  OLD=$(git -C "$D" commit-tree -p trunk -m "main before the release" 'trunk^{tree}') || die "could not make main"
  M=$(git -C "$D" commit-tree -p "$OLD" -p trunk -m "Merge pull request #2" 'trunk^{tree}') || die "could not make the release merge"
  git -C "$D" update-ref refs/remotes/origin/main "$M" || die "could not set origin/main"
  say "$(git -C "$D" log --oneline origin/trunk..origin/main | wc -l | tr -d ' ')" "2" "main holds two commits trunk lacks, a merge among them"
  say "$(fs_reconcile "$D")" "NOTHING TO RECONCILE" "…which brings no content: nothing to reconcile"
  HF=$(git -C "$D" commit-tree -p "$M" -m "hotfix" 'hot/x^{tree}') || die "could not make the hotfix"
  git -C "$D" update-ref refs/remotes/origin/main "$HF" || die "could not move origin/main"
  # Nothing printed, in either shell, errors included: in_shells keeps stderr, so a check
  # that died is not silent here, and the run above printed its line.
  say "$(fs_reconcile "$D")" "" "a hotfix on main: no line, so the reverse range is checked"
  rm -rf "$D"
else
  rm -rf "$D"; echo "  (skipped: git merge-tree --write-tree needs git 2.38)"
fi

finish
