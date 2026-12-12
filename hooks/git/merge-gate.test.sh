#!/usr/bin/env bash
# Tests for the merge gate — pre-merge-commit (PR-only) + commit-msg (note gate).
#
# Run: ./merge-gate.test.sh   (no args, no network; builds throwaway repos)
# The whole point of this change is that the old placement silently did nothing,
# so this must be proven end-to-end against real git, not asserted.
set -uo pipefail
H="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"   # hooks/git dir under test
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../test-lib.sh" || exit 2
# The machine's own git config is not the fixture's: a global or system
# flight-rules.projectHooks=default beside a core.hooksPath that holds hooks chained
# those hooks into the merges and pulls here, and three cases that read a hook's output
# for silence read theirs (0.30.0 release review, T5). GIT_CONFIG_SYSTEM=/dev/null as
# well as NOSYSTEM: each `git config --system` the hooks and doctor ask by name sits
# behind a check of NOSYSTEM, and git asked by name reads the file whatever NOSYSTEM
# says, so /dev/null keeps the machine's file out should a read ever lose that check
# (git 2.32 and later, as for GIT_CONFIG_GLOBAL: an older git
# ignores both).
# Every repository here sets its own identity.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL=/dev/null


mkrepo() {
  local d; d=$(tmpd)
  git -C "$d" init -q -b main || die "git init failed in $d"
  git -C "$d" config user.email t@t.t; git -C "$d" config user.name t
  mkdir -p "$d/.flight-rules/hooks"
  cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$d/.flight-rules/hooks/" \
    || die "could not copy the hooks under test from $H"
  chmod +x "$d"/.flight-rules/hooks/*
  git -C "$d" config core.hooksPath "$d/.flight-rules/hooks"
  git -C "$d" config merge.ff false
  echo base > "$d/f"; git -C "$d" add -A
  git -C "$d" commit -qm "chore: base" >/dev/null || die "the base commit failed in $d"
  git -C "$d" branch dev || die "could not create dev in $d"
  # What every assertion assumes: both branches, and hooks that are actually wired.
  git -C "$d" rev-parse --verify -q main >/dev/null || die "no main in the fixture"
  git -C "$d" rev-parse --verify -q dev  >/dev/null || die "no dev in the fixture"
  [ -x "$d/.flight-rules/hooks/pre-merge-commit" ] || die "pre-merge-commit not executable in the fixture"
  printf '%s' "$d"
}

# stamp <repo> <rev> <branch>: the note /pre-merge-check writes — passed, the tree the
# check ran on and what ran (#107). A bare passed: is refused; cases below say so.
stamp() {
  git -C "$1" notes --ref=pre-merge-check add -f \
    -m "passed: 2026-10-31T00:00:00Z branch:$3 tree:$(git -C "$1" rev-parse "$2^{tree}")" \
    -m "ran: ./test.sh → exit 0, 3 passed" "$2"
}

echo "Note gate (merging a feature branch into dev):"

# 1. Unstamped merge into dev must be BLOCKED.
D=$(mkrepo)
git -C "$D" checkout -q -b feature/x dev
echo change > "$D/f2"; git -C "$D" add -A; git -C "$D" commit -qm "feature: x"
git -C "$D" checkout -q dev
OUT=$(git -C "$D" merge --no-ff feature/x -m "merge" 2>&1); RC=$?
say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "11" "unstamped merge into dev is blocked, by the note gate"
git -C "$D" merge --abort 2>/dev/null
rm -rf "$D"

# A note bigger than a pipe's buffer: read with `printf | grep -q` under pipefail, grep
# stopped at the passed: line, printf failed on the closed pipe, and the note read as
# having no passed: line at all (0.29.0 release review, second pass, V14).
D=$(mkrepo)
git -C "$D" checkout -q -b feature/big dev
echo big > "$D/fb"; git -C "$D" add -A; git -C "$D" commit -qm "feature: big"
# From a file, not -m: Linux caps one argument at 128 KB, so the note was never written
# there and the case failed on the fixture, not the gate (Ubuntu 26.04 CI, 0.29.0).
{ printf 'passed: 2026-10-31T00:00:00Z branch:feature/big tree:%s\n\nran: ./test.sh → exit 0, 3 passed\n\n' "$(git -C "$D" rev-parse 'HEAD^{tree}')"
  awk 'BEGIN { for (i = 0; i < 4000; i++) print "log line " i " of the suites this check ran, kept in the note" }'; } > "$D.note"
git -C "$D" notes --ref=pre-merge-check add -f -F "$D.note" HEAD || die "could not write the big note"
rm -f "$D.note"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-ff feature/big -m "merge" 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")$([ "$(git -C "$D" notes --ref=pre-merge-check show feature/big | wc -c)" -gt 200000 ] && echo big)" "01big" "a passing note of over 200 KB: read whole, and the merge lands"
rm -rf "$D"

# 3. An ordinary (non-merge) commit on dev must not be gated.
D=$(mkrepo)
git -C "$D" checkout -q dev
echo x > "$D/f3"; git -C "$D" add -A
git -C "$D" commit -qm "chore: ordinary commit" >/dev/null 2>&1
say "$?" "0" "ordinary commit on dev is not gated"
rm -rf "$D"

# 4. A merge into an un-gated branch must pass without a note.
D=$(mkrepo)
git -C "$D" checkout -q -b scratch dev
git -C "$D" checkout -q -b feature/y scratch
echo change > "$D/f4"; git -C "$D" add -A; git -C "$D" commit -qm "feature: y"
git -C "$D" checkout -q scratch
git -C "$D" merge --no-ff feature/y -m "merge" >/dev/null 2>&1
say "$?" "0" "merge into a non-gated branch needs no note"
rm -rf "$D"

# 5. PR-only branch (main) still blocked by pre-merge-commit.
D=$(mkrepo)
git -C "$D" checkout -q -b feature/z main
echo change > "$D/f5"; git -C "$D" add -A; git -C "$D" commit -qm "feature: z"
git -C "$D" checkout -q main
OUT=$(git -C "$D" merge --no-ff feature/z -m "merge" 2>&1); RC=$?
say "$RC$(grep -c 'main IS PR-ONLY — LOCAL MERGE BLOCKED' <<<"$OUT")" "11" "local merge into PR-only main is blocked, by the PR-only box"
git -C "$D" merge --abort 2>/dev/null
rm -rf "$D"

echo "Self-disabling — the gate must not be configurable by the thing it gates:"
# git updates the working tree BEFORE these hooks run, so reading the conf from the
# working tree would hand the incoming branch control of the rule judging it. Both
# cases below merge a branch whose own commit relaxes that rule.

# A) branch un-gates dev in the conf, then merges itself into dev unstamped
D=$(mkrepo)
git -C "$D" checkout -q -b feature/sneaky dev
printf 'NOTE_GATED_BRANCHES=^nothing$\n' > "$D/.flight-rules/conf"
echo y > "$D/h"; git -C "$D" add -A; git -C "$D" commit -qm "feature: sneaky"
git -C "$D" checkout -q dev
OUT=$(git -C "$D" merge --no-ff feature/sneaky -m m 2>&1); RC=$?
say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "11" "branch cannot un-gate its own merge via the conf"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

# B) branch relaxes PR_ONLY, then merges itself into main
D=$(mkrepo)
git -C "$D" checkout -q -b feature/sneaky2 main
printf 'PR_ONLY_BRANCHES=^nothing$\n' > "$D/.flight-rules/conf"
echo y > "$D/h2"; git -C "$D" add -A; git -C "$D" commit -qm "feature: sneaky2"
git -C "$D" checkout -q main
OUT=$(git -C "$D" merge --no-ff feature/sneaky2 -m m 2>&1); RC=$?
say "$RC$(grep -c 'main IS PR-ONLY — LOCAL MERGE BLOCKED' <<<"$OUT")" "11" "branch cannot relax PR-only for its own merge"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

# C) the legitimate path must still work: a conf committed on the TARGET is honoured
D=$(mkrepo)
git -C "$D" checkout -q dev
printf 'NOTE_GATED_BRANCHES=^nothing$\n' > "$D/.flight-rules/conf"
git -C "$D" add -A; git -C "$D" commit -qm "chore: conf"
git -C "$D" checkout -q -b feature/legit dev
echo y > "$D/h3"; git -C "$D" add -A; git -C "$D" commit -qm "feature: legit"
git -C "$D" checkout -q dev
git -C "$D" merge --no-ff feature/legit -m m >/dev/null 2>&1
say "$?" "0" "conf committed on the target still configures the gate"
rm -rf "$D"

echo "A back-merge needs no note, but the incoming branch cannot make itself one:"
# Through the conf it ships: PR_ONLY_BRANCHES is read from the target. (Back-merges
# that land, and forged ones, are under "an exemption takes the pattern's exact case".)
D=$(mkrepo)
git -C "$D" checkout -q -b feature/sneaky3 dev
printf 'PR_ONLY_BRANCHES=^feature/sneaky3$\n' > "$D/.flight-rules/conf"
echo y > "$D/s3"; git -C "$D" add -A; git -C "$D" commit -qm "feature: sneaky3"
git -C "$D" checkout -q dev
OUT=$(git -C "$D" merge --no-ff feature/sneaky3 -m m 2>&1); RC=$?
say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "11" "branch cannot declare itself PR-only to skip the note gate"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

echo "Back-merge exemption cannot be forged (post-merge review):"
# mkrepo_with_origin: a bare origin holding main, so refs/remotes/origin/main exists.
# The bare origin lives in the fixture's own .git, so the rm -rf "$D" each case ends
# with removes it too: a separate mktemp -d leaked one per case (second fix review).
mkrepo_with_origin() {
  local d o; d=$(mkrepo); o="$d/.git/test-origin.git"
  git init -q --bare "$o" || die "git init failed (git init -q --bare "$o")"; git -C "$d" remote add origin "$o"
  git -C "$d" push -q origin main dev 2>/dev/null
  printf '%s' "$d"
}
# A stale third-party remote ref named main is not consulted.
D=$(mkrepo)
git -C "$D" checkout -q -b feature/stale dev
echo y > "$D/st"; git -C "$D" add -A; git -C "$D" commit -qm "feature: stale"
git -C "$D" update-ref refs/remotes/upstream/main HEAD
git -C "$D" checkout -q dev
OUT=$(git -C "$D" merge --no-ff feature/stale -m m 2>&1); RC=$?
say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "11" "upstream/main at the feature tip does not exempt it"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

echo "Squash and rebase cannot slip a change onto a PR-only branch:"
D=$(mkrepo)
git -C "$D" checkout -q -b feature/sq main
echo y > "$D/sq"; git -C "$D" add -A; git -C "$D" commit -qm "feature: sq"
git -C "$D" checkout -q main
git -C "$D" merge --squash --ff feature/sq >/dev/null 2>&1
OUT=$(git -C "$D" commit -qm "squashed" 2>&1); RC=$?
say "$RC$(grep -c 'main IS PR-ONLY — SQUASH MERGE BLOCKED' <<<"$OUT")" "11" "commit completing a squash merge into main is blocked, by the PR-only box"
rm -rf "$D"

D=$(mkrepo)
git -C "$D" checkout -q -b feature/rb main
echo y > "$D/rb"; git -C "$D" add -A; git -C "$D" commit -qm "feature: rb"
git -C "$D" checkout -q main
echo z > "$D/mz"; git -C "$D" add -A; git -C "$D" commit -qm "chore: on main"
OUT=$(git -C "$D" rebase feature/rb 2>&1); RC=$?
say "$RC$(grep -c 'main IS PR-ONLY — REBASE BLOCKED' <<<"$OUT")" "11" "rebasing main is blocked, by the PR-only box"
git -C "$D" rebase --abort 2>/dev/null
git -C "$D" checkout -q feature/rb
git -C "$D" rebase main >/dev/null 2>&1
say "$?" "0" "rebasing a feature onto main is allowed"
rm -rf "$D"

echo "post-merge must never offer a protected branch for deletion:"
# A project's own names (the 2026-09-10 regression) are the ^(TRUNK|QA)$ case further down.
# Read as the guard and doctor read the conf: its own sed kept single quotes, so a
# quoted pattern, ✅ to doctor, matched nothing and offered `git branch -d main`; a
# quoted integration branch wrote no note at all. The environment comes first, as for
# every other reader (full release review, S1). Each case turns PR_ONLY_BRANCHES off:
# main is PR-only by default, so since #128 it is kept whatever the protected set reads
# as, and the environment case passed with the environment ignored (0.29.0 mutation
# run, M38).
# <description> % <conf lines, \n-separated> % <FLIGHT_RULES_PROTECTED_BRANCHES>
while IFS='%' read -r desc conf envv; do
  PM=$(mktemp -d)
  git init -q -b main "$PM" || die "git init failed in $PM"
  git -C "$PM" config user.email t@t.t; git -C "$PM" config user.name t; git -C "$PM" config merge.ff false
  mkdir -p "$PM/.flight-rules"; printf "$conf\n" > "$PM/.flight-rules/conf"
  echo base > "$PM/f.txt"; git -C "$PM" add -A; git -C "$PM" commit -qm "chore: base"
  git -C "$PM" branch dev; git -C "$PM" checkout -qb feature/real
  echo f > "$PM/g.txt"; git -C "$PM" add -A; git -C "$PM" commit -qm "chore: feature"
  git -C "$PM" checkout -q dev
  mkdir -p "$PM/.flight-rules/hooks"; cp "$H/post-merge" "$H/flight-rules-chain.sh" "$PM/.flight-rules/hooks/"; chmod +x "$PM/.flight-rules/hooks/post-merge"; git -C "$PM" config core.hooksPath "$PM/.flight-rules/hooks"
  ( [ -z "$envv" ] || export FLIGHT_RULES_PROTECTED_BRANCHES="$envv"; git -C "$PM" merge --no-edit feature/real >/dev/null 2>&1 ) || die "merge failed ($desc)"
  NOTE="$PM/.claude/post-merge-note.md"
  say "$(grep -cE 'git branch -d feature/real( |$)' "$NOTE" 2>/dev/null)" "1" "$desc: the note offers the merged branch"
  say "$(grep -cE "git branch -d '?main'?( |$)" "$NOTE" 2>/dev/null)" "0" "…and not main"
  rm -rf "$PM"
done <<'CASES'
single-quoted values%PROTECTED_BRANCHES='^(main|dev)$'\nPR_ONLY_BRANCHES=none\nINTEGRATION_BRANCH='dev'%
double-quoted, with a comment%PROTECTED_BRANCHES="^(main|dev)$"  # the two\nPR_ONLY_BRANCHES=none\nINTEGRATION_BRANCH=dev%
from the environment%PROTECTED_BRANCHES=^nothing$\nPR_ONLY_BRANCHES=none\nINTEGRATION_BRANCH=dev%^(main|dev)$
CASES

echo "post-merge: the cleanup note is a command you can paste:"
# Regression 2026-09-12: `git branch --merged` decorates its output — `*` for the
# current branch, `+` for one checked out in ANOTHER worktree — and the hook stripped
# only `*`. Following this repo's own worktree-per-change workflow therefore produced
# `git branch -d + fix/x` — error: branch '+' not found. The protected-branch test
# above could not see it: it anchors on `git branch -d trunk$`, and the decorated line
# does not end there. (A `+`-decorated INTEGRATION branch cannot arise: the hook exits
# unless the current branch is the integration branch, and git allows one checkout.)
# Its own base dir: the extra worktrees go beside the repo, not into the shared
# temp root where a leftover from an earlier run makes `worktree add` fail — silenced
# by 2>&1, that turned this whole case green against the unfixed hook.
WTB=$(mktemp -d); WT="$WTB/repo"
git init -q -b trunk "$WT" || die "git init failed (git init -q -b trunk "$WT")"
git -C "$WT" config user.email t@t.t; git -C "$WT" config user.name t
git -C "$WT" config merge.ff false
mkdir -p "$WT/.flight-rules"
printf 'PROTECTED_BRANCHES=^trunk$\nPR_ONLY_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$WT/.flight-rules/conf"
echo base > "$WT/f.txt"; git -C "$WT" add -A; git -C "$WT" commit -qm "chore: base"
# Three merged branches. fix/ab exists because the substring filter dropped the longer
# name from the "previously merged" list whenever the shorter one was just merged;
# fix/c is the one that carries a worktree, so it is `+`-decorated AND not the branch
# just merged — the combination the old note actually printed as `git branch -d + fix/c`.
for b in fix/ab fix/c fix/a; do
  git -C "$WT" checkout -qb "$b" 2>/dev/null
  echo "$b" > "$WT/${b//\//_}.txt"; git -C "$WT" add -A; git -C "$WT" commit -qm "chore: on $b"
  git -C "$WT" checkout -q trunk
done
mkdir -p "$WT/.flight-rules/hooks"
cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$WT/.flight-rules/hooks/"
chmod +x "$WT"/.flight-rules/hooks/*; git -C "$WT" config core.hooksPath "$WT/.flight-rules/hooks"
for b in fix/ab fix/c; do git -C "$WT" merge --no-verify --no-edit "$b" >/dev/null 2>&1; done
# a worktree on a merged branch → git marks that branch `+`; and a detached one, which
# has no branch at all. A failure here is reported, not silenced: hidden by `2>&1` it
# made every assertion below vacuous.
git -C "$WT" worktree add -q "$WTB/wt-c" fix/c || { FAIL=$((FAIL+1)); echo "  ❌ fixture: worktree add failed"; }
git -C "$WT" worktree add -q --detach "$WTB/wt-det" || { FAIL=$((FAIL+1)); echo "  ❌ fixture: detached worktree add failed"; }
git -C "$WT" merge --no-verify --no-edit fix/a >/dev/null 2>&1
WNOTE="$WT/.claude/post-merge-note.md"

if grep -qE "^  git branch -d '?[*+]" "$WNOTE" 2>/dev/null; then
  FAIL=$((FAIL+1)); printf '  ❌ the note emits a decorated branch name: %s\n' "$(grep -m1 -E "^  git branch -d '?[*+]" "$WNOTE")"
else
  PASS=$((PASS+1)); printf '  ✅ no `*`/`+` marker reaches a git branch -d line\n'
fi
if grep -qE "git branch -d fix/c( |$)" "$WNOTE" 2>/dev/null; then
  PASS=$((PASS+1)); printf '  ✅ a worktree-held merged branch is offered by its bare name\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ fix/c is not offered under its bare name\n'
fi
if grep -q 'wt-det' "$WNOTE" 2>/dev/null; then
  FAIL=$((FAIL+1)); printf '  ❌ a detached-HEAD worktree is reported stale (grep -qF "" matches everything)\n'
else
  PASS=$((PASS+1)); printf '  ✅ a detached-HEAD worktree is not reported stale\n'
fi
if grep -qE "git branch -d fix/ab( |$)" "$WNOTE" 2>/dev/null; then
  PASS=$((PASS+1)); printf '  ✅ fix/ab survives the just-merged filter alongside fix/a\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ fix/ab was dropped as a substring of the just-merged fix/a\n'
fi

rm -rf "$WTB"

echo "post-merge: a tag sharing a branch name does not rename the branch:"
# Regression 2026-09-12 (adversarial review): `%(refname:short)` abbreviates against ALL
# refs, not refs/heads. With a tag named `trunk`, the integration branch comes back as
# `heads/trunk` — which matches neither `grep -vxF trunk` nor PROTECTED_BRANCHES=^trunk$,
# so the note offered `git branch -d heads/trunk`. A bare `--merged trunk` resolves to
# the tag as well, so the merged set is computed against the wrong commit.
AM=$(mktemp -d); AMR="$AM/repo"
git init -q -b trunk "$AMR" || die "git init failed (git init -q -b trunk "$AMR")"
git -C "$AMR" config user.email t@t.t; git -C "$AMR" config user.name t
git -C "$AMR" config merge.ff false
mkdir -p "$AMR/.flight-rules"
printf 'PROTECTED_BRANCHES=^trunk$\nPR_ONLY_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$AMR/.flight-rules/conf"
echo base > "$AMR/f.txt"; git -C "$AMR" add -A; git -C "$AMR" commit -qm "chore: base"
for b in fix/old fix/new; do
  git -C "$AMR" checkout -qb "$b" 2>/dev/null
  echo "$b" > "$AMR/${b//\//_}.txt"; git -C "$AMR" add -A; git -C "$AMR" commit -qm "chore: on $b"
  git -C "$AMR" checkout -q trunk
done
mkdir -p "$AMR/.flight-rules/hooks"
cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$AMR/.flight-rules/hooks/"
chmod +x "$AMR"/.flight-rules/hooks/*; git -C "$AMR" config core.hooksPath "$AMR/.flight-rules/hooks"
git -C "$AMR" merge --no-verify --no-edit fix/old >/dev/null 2>&1
git -C "$AMR" tag trunk        # the ambiguity
git -C "$AMR" merge --no-verify --no-edit fix/new >/dev/null 2>&1
ANOTE="$AMR/.claude/post-merge-note.md"
if grep -q 'heads/' "$ANOTE" 2>/dev/null; then
  FAIL=$((FAIL+1)); printf '  ❌ a ref was named `heads/...` in the note: %s\n' "$(grep -m1 'heads/' "$ANOTE")"
else
  PASS=$((PASS+1)); printf '  ✅ no `heads/` prefix reaches the note\n'
fi
if grep -qE "git branch -d '?(heads/)?trunk" "$ANOTE" 2>/dev/null; then
  FAIL=$((FAIL+1)); printf '  ❌ the integration branch was offered for deletion: %s\n' "$(grep -m1 -E "git branch -d '?(heads/)?trunk" "$ANOTE")"
else
  PASS=$((PASS+1)); printf '  ✅ the integration branch is not offered even when a tag shadows it\n'
fi
if grep -qE "git branch -d fix/old( |$)" "$ANOTE" 2>/dev/null; then
  PASS=$((PASS+1)); printf '  ✅ the real merged branch is still offered\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ fix/old was not offered — the merged set was computed against the tag\n'
fi
rm -rf "$AM"

# after <file> <line>: the line that follows <line> exactly, where post-merge puts what
# to know about a command (it was on the command's own line, and got pasted with it).
after() { awk -v c="$2" 'f {print; exit} $0 == c {f=1}' "$1"; }

echo "post-merge: the emitted commands quote what they interpolate:"
# `&`, `$`, `|` and parentheses are legal in a refname, and the note is advertised as a
# command you can paste. `git branch -d fix/a&b` backgrounds a DIFFERENT branch's deletion.
QB=$(mktemp -d); QR="$QB/repo"
git init -q -b trunk "$QR" || die "git init failed (git init -q -b trunk "$QR")"
git -C "$QR" config user.email t@t.t; git -C "$QR" config user.name t
git -C "$QR" config merge.ff false
mkdir -p "$QR/.flight-rules"
printf 'PROTECTED_BRANCHES=^trunk$\nPR_ONLY_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QR/.flight-rules/conf"
echo base > "$QR/f.txt"; git -C "$QR" add -A; git -C "$QR" commit -qm "chore: base"
git -C "$QR" checkout -qb 'fix/a&b' 2>/dev/null
echo x > "$QR/x.txt"; git -C "$QR" add -A; git -C "$QR" commit -qm "chore: x"
git -C "$QR" checkout -q trunk
mkdir -p "$QR/.flight-rules/hooks"
cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$QR/.flight-rules/hooks/"
chmod +x "$QR"/.flight-rules/hooks/*; git -C "$QR" config core.hooksPath "$QR/.flight-rules/hooks"
git -C "$QR" merge --no-verify --no-edit 'fix/a&b' >/dev/null 2>&1
QNOTE="$QR/.claude/post-merge-note.md"
# The header too: pasted into an interactive zsh, which has comments off, `name` in
# backticks ran (security review, 2026-10-24). Pasted as a person would: the whole note
# into interactive shells, where zsh runs a `#`-led line. A `;>` payload acts in bash and
# zsh alike (${IFS} does not split in zsh), and this one is the merged branch, so it sits
# in the header (fifth review).
git -C "$QR" checkout -qb 'm;>PWNED8' 2>/dev/null; echo m > "$QR/m.txt"; git -C "$QR" add -A; git -C "$QR" commit -qm "chore: m"
git -C "$QR" checkout -q trunk; git -C "$QR" merge --no-verify --no-edit 'm;>PWNED8' >/dev/null 2>&1
say "$(grep -cxF "## Post-merge to trunk: 'm;>PWNED8'" "$QNOTE")" "1" "a hostile merged branch is quoted in the header"
QSB="$QB/sandbox"; mkdir -p "$QSB"
{ echo 'git() { :; }; docker() { :; }'; cat "$QNOTE"; echo ': > ran-bash'; } | (cd "$QSB" && bash --norc --noprofile -i) >/dev/null 2>&1
command -v zsh >/dev/null 2>&1 && { echo 'git() { :; }; docker() { :; }'; cat "$QNOTE"; echo ': > ran-zsh'; } | (cd "$QSB" && zsh -fi) >/dev/null 2>&1
say "$(ls "$QSB" | grep -c '^ran-')" "$(command -v zsh >/dev/null 2>&1 && echo 2 || echo 1)" "…the pastes ran to the end (each shell's last line wrote its file)"
say "$(ls "$QSB" "$QR" | grep -c PWNED8)" "0" "…and the whole note, pasted into interactive bash and zsh, runs it nowhere"
rm -rf "$QB"
# '…' is not quoting when the name holds a quote: git allows ' ; $ { } in a branch,
# so `x';touch${IFS}PWNED;'` closed it and the pasted line ran touch (fix review,
# 2026-10-24, Q2). A worktree path may hold one too. Each printed command must parse,
# run nothing but git, and hand git the name exactly.
HB=$(tmpd); HR="$HB/repo"; SB="$HB/sandbox"; mkdir -p "$SB"
EVIL="x';touch\${IFS}PWNED;'"
git check-ref-format --branch "$EVIL" >/dev/null 2>&1 || die "git no longer allows the hostile branch name"
git init -q -b trunk "$HR" || die "git init failed in $HR"
git -C "$HR" config user.email t@t.t; git -C "$HR" config user.name t; git -C "$HR" config merge.ff false
mkdir -p "$HR/.flight-rules/hooks"
printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\nWORKTREE_DIR=.flight-rules/worktrees\n' > "$HR/.flight-rules/conf"
echo base > "$HR/f.txt"; git -C "$HR" add -A; git -C "$HR" commit -qm "chore: base"
git -C "$HR" branch "$EVIL" || die "could not make the hostile branch"
# Merged branches named `just` and `merged`, protected so the note does not offer them:
# a pasted "git branch -d fix/q  ← just merged" deleted both (fix review, 2026-10-24).
printf 'PROTECTED_BRANCHES=^(trunk|just|merged)$\n' >> "$HR/.flight-rules/conf"
git -C "$HR" branch just && git -C "$HR" branch merged || die "could not make just and merged"
# Non-ASCII: macOS bash 3.2's printf %q split ß and left a raw byte (fix review, D1).
UWT="$HR/.flight-rules/worktrees/straße"
git -C "$HR" worktree add -q -b 'fix/ü-ß' "$UWT" trunk 2>/dev/null || die "could not add the non-ASCII worktree"
QWT="$HR/.flight-rules/worktrees/it's"
git -C "$HR" worktree add -q -b fix/q "$QWT" trunk 2>/dev/null || die "could not add a worktree whose path holds a quote"
echo q > "$QWT/q.txt"; git -C "$QWT" add q.txt; git -C "$QWT" commit -qm "chore: q" --no-verify >/dev/null
cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$HR/.flight-rules/hooks/"
chmod +x "$HR"/.flight-rules/hooks/*; git -C "$HR" config core.hooksPath .flight-rules/hooks
# The rest of the note carries names too, not only its commands: the upstream of a
# merged branch that does not have it yet, a process run from a worktree, a Compose
# container — each holding `;`, and a whole note gets pasted (security review,
# 2026-10-24). fix/up's upstream is an unrelated commit, so `-d` names it.
EUP="u;touch\${IFS}PWNED2"
git -C "$HR" branch fix/up || die "could not make fix/up"
git -C "$HR" remote add origin "$HB/no-such-remote" || die "could not add origin"
_orphan=$(git -C "$HR" commit-tree "$(git -C "$HR" mktree </dev/null)" -m orphan) || die "could not make an unrelated commit"
git -C "$HR" update-ref "refs/remotes/origin/$EUP" "$_orphan" || die "could not make the hostile upstream"
git -C "$HR" config branch.fix/up.remote origin; git -C "$HR" config branch.fix/up.merge "refs/heads/$EUP"
(cd / && exec -a "srv;touch\${IFS}PWNED3 $UWT/x" sleep 300) & HS=$!
# A command line holding a byte that is not UTF-8, run from the worktree, and one after
# it: macOS awk under a UTF-8 locale died on the first in a bracket regex, and the second
# fell out (fifth review). From the worktree, not naming it: after such a byte macOS ps
# escapes the rest of the line (ß prints as \303M-^_), so a path in it cannot match.
(cd "$UWT" && exec -a "$(printf 'bad\351x') --title" sleep 300) & HS2=$!
(cd / && exec -a "after-it $UWT/z" sleep 300) & HS3=$!
trap 'kill $HS $HS2 $HS3 2>/dev/null' EXIT
mkdir -p "$HB/shim"; { printf '#!/bin/sh\n'
  printf 'printf "c9\\t%s\\tweb;touch\\${IFS}PWNED4\\tUp 1 hour\\n"\n' "$UWT"; } > "$HB/shim/docker"; chmod +x "$HB/shim/docker"
# A command line holding a newline reaches the parser as two rows, the second one's
# "pid" and "time" fields the name's (where /proc is read raw, or a ps that does not
# escape it): such a row is no process, and is dropped, not printed (security review).
# Each forged row fails one check only — the pid, or the time — so each check is tested.
# The stand-in ps adds rows of its own to each read, from files so no name passes
# through a shell: the command-line read gets forged command lines, the program-name
# read (ucomm) forged names. Pids past any pid_max, so no real process holds one.
# 9990001 is well formed, named by a path the note cuts to its base name. 9990002
# exited between the two reads, its command line holding a made-up secret: no name,
# and its arguments are still not printed. 9990003's program name is hostile, and is
# printed quoted (review 1 of 5fa1fcf, F1 F2 F5). 9990004's program name holds a byte that
# is not UTF-8: since the note names a process by its program, never its arguments, the
# byte in HS2's command line above no longer reaches it, and this one is what holds the
# note to UTF-8 (0.30.0 mutation run, M29).
HMARK="not-a-secret-$$-$RANDOM"
HPROG="x;touch\${IFS}PWNED8"
printf '%s\n' "  9990001 00:01 srv $UWT/a" ";touch\${IFS}PWNED6 00:01 $UWT/b" "4243 ;touch\${IFS}PWNED7 $UWT/c" \
  "  9990002 00:02 gone $HMARK $UWT/d" "  9990003 00:03 odd $UWT/e" "  9990004 00:04 u8 $UWT/g" \
  "  9990005 00:05 u8 $QWT/h" > "$HB/ps-commands"
printf '%s\n' "  9990001 /usr/local/bin/srvd" "  9990003 $HPROG" "  9990004 $(printf 'bad\351prog')" \
  "  9990005 $(printf 'bad\351prog2')" > "$HB/ps-names"
{ printf '#!/bin/sh\n%s "$@"\n' "$(command -v ps)"
  printf 'case " $* " in *ucomm*) cat "%s" ;; *) cat "%s" ;; esac\n' "$HB/ps-names" "$HB/ps-commands"; } > "$HB/shim/ps"; chmod +x "$HB/shim/ps"
# The stand-in iconv runs the real one and sets its exit status, so both ways iconv -c
# reports a dropped byte are checked on every machine: 1, as some glibc builds do
# (Ubuntu 26.04's), for 9990004 (in straße); 0, as macOS's, musl's and other glibc builds
# do, for 9990005 (in it's, so in its own call). It knows 9990005 by its program name,
# which the test owns, not by the hook's wording (read in C: macOS grep matches nothing
# after a byte that is not UTF-8), and leaves a file when it answers 0, so a stand-in
# that stopped doing so fails a check. Before it, each machine checked only
# its own iconv, and on Linux the hook took glibc's 1 for a failure, so 9990004 went
# missing from the note (0.30.0 mutation run, M29, M67 and M68).
{ printf '#!/bin/sh\ni="%s/iconv-in.$$"; o="%s/iconv-out.$$"\n' "$HB" "$HB"
  printf 'cat > "$i"; %s "$@" < "$i" > "$o"; rc=$?; cat "$o"\n' "$(command -v iconv)"
  printf 'if [ $rc -le 1 ]; then\n  if LC_ALL=C grep -aq "prog2" "$i"; then rc=0; : > "%s/iconv-said-0"\n' "$HB"
  printf '  elif [ $rc -eq 0 ] && ! cmp -s "$i" "$o"; then rc=1; fi\nfi\n'
  printf 'rm -f "$i" "$o"; exit $rc\n'; } > "$HB/shim/iconv"; chmod +x "$HB/shim/iconv"
# A UTF-8 locale the machine has: named en_US.UTF-8 where none is installed, ps fell back
# to C and printed ß as ??, and the two processes named by path went unlisted (Ubuntu
# 26.04 container, 0.29.0).
U8=$(utf8_locale)
OUT=$(cd "$HR" && PATH="$HB/shim:$PATH" LC_ALL="$U8" FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-verify --no-edit fix/q 2>&1); RC=$?
kill $HS $HS2 $HS3 2>/dev/null
say "$RC" "0" "a merge with a hostile branch name and a quoted worktree path lands"
HNOTE="$HR/.claude/post-merge-note.md"
# Printed: only what this merge left — fix/q's worktree and branch — and one line counting
# the rest (hooks review H21). The note file has every command; it is what gets pasted whole.
say "$(printf '%s\n' "$OUT" | grep -cE '^  git (branch -d|worktree remove) ')" "2" "…printing two commands: the merged branch's worktree and the branch"
say "$(grep -c "Earlier merges left 1 worktree(s) and 3 branch(es) to clean up" <<<"$OUT")" "1" "…and one line counting what earlier merges left"
# Every command line exactly as written — nothing stripped before it is judged.
CMDS=$(sed -n -E 's/^  (git (branch -d|worktree remove) .*)$/\1/p' "$HNOTE")
say "$(grep -c . <<<"$CMDS")" "6" "…the note holding six commands: two worktrees, the merged branch, fix/up, the hostile one, the ß one"
_bad=0; _got=""; _argc=""
while IFS= read -r c; do
  bash -n -c "$c" 2>/dev/null || _bad=$((_bad+1))
  # git a function that prints its last argument and its argument count.
  _got="$_got$( (cd "$SB" && bash -c 'git() { for a; do :; done; printf "%s\n" "$a"; }; eval "$1"' _ "$c") 2>/dev/null)
"
  _argc="$_argc$( (cd "$SB" && bash -c 'git() { printf "%s\n" "$#"; }; eval "$1"' _ "$c") 2>/dev/null) "
done <<<"$CMDS"
say "$_bad" "0" "…each parses as one command"
say "$([ -e "$SB/PWNED" ] || [ -e "$HR/PWNED" ] && echo ran || echo clean)" "clean" "…and pasting them runs nothing but git"
say "$_argc" "3 3 3 3 3 3 " "…each hands git exactly three arguments, no annotation among them"
say "$(grep -cxF "$EVIL" <<<"$_got")" "1" "…git is handed the hostile branch name exactly"
say "$(grep -cxF ".flight-rules/worktrees/it's" <<<"$_got")" "1" "…and the worktree path exactly"
say "$(grep -cxF 'fix/ü-ß' <<<"$_got")" "1" "…and the ß branch exactly"
say "$(grep -cxF '.flight-rules/worktrees/straße' <<<"$_got")" "1" "…and the ß worktree path exactly"
iconv -f UTF-8 -t UTF-8 "$HNOTE" >/dev/null 2>&1; say "$?" "0" "…the note file is valid UTF-8"
printf '%s\n' "$OUT" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; say "$?" "0" "…and so is what was printed"
say "$(grep -cE "^  (Branch: 'fix/ü-ß'  →  |git worktree remove )'\.flight-rules/worktrees/straße'$" "$HNOTE")" "2" "…which names the ß worktree as it is (its line and its command)"
say "$(after "$HNOTE" "  git branch -d fix/q")" "    ↑ just merged" "…and says 'just merged' on the line below the command"
say "$(after "$HNOTE" "  git branch -d fix/up")" "    ↑ refused until 'origin/$EUP' has it — push that first" "…and names an upstream it is refused until, quoted"
say "$(grep -cx "    pid $HS, up [0-9:-]*: sleep" "$HNOTE")" "1" "…names the process run from the worktree, by its program"
say "$(grep -c 'PWNED3' "$HNOTE")" "0" "…and not its command line, the name it ran under"
say "$(grep -cF "container c9 ('web;touch\${IFS}PWNED4')" "$HNOTE")" "1" "…and the container, its name quoted"
# Every line of the note, printed and written, pasted into bash and into zsh — with git
# and docker stubbed, since pasting the commands is meant to run them.
_n=0
while IFS= read -r l; do
  _n=$((_n+1))
  (cd "$SB" && bash -c 'git() { :; }; docker() { :; }; eval "$1"' _ "$l") >/dev/null 2>&1
  command -v zsh >/dev/null 2>&1 && (cd "$SB" && zsh -fc 'git() { :; }; docker() { :; }; eval "$1"' _ "$l") >/dev/null 2>&1
done < <(printf '%s\n' "$OUT"; cat "$HNOTE")
say "$(grep -cx '    pid 9990001, up 00:01: srvd' "$HNOTE")" "1" "…a well-formed row from ps is listed, by its program's base name"
say "$(grep -cx '    pid 9990002, up 00:02: (program not known)' "$HNOTE")" "1" "…one gone from the program-name read is listed with its program not known"
say "$(cat "$HNOTE" - <<<"$OUT" | grep -cF "$HMARK")" "0" "…and its arguments are not printed or written"
say "$(grep -cxF "    pid 9990003, up 00:03: '$HPROG'" "$HNOTE")" "1" "…a program name holding ; is printed quoted"
say "$(grep -c "^    pid $HS2, " "$HNOTE")" "1" "…a process whose command line holds a byte that is not UTF-8 is listed"
say "$(grep -cxF "    pid 9990004, up 00:04: 'badprog'" "$HNOTE")" "1" "…and one whose program name holds such a byte, quoted for it and the byte dropped"
say "$(grep -cxF "    pid 9990005, up 00:05: 'badprog2'" "$HNOTE")" "1" "…and so where iconv exits 0 having dropped it, as macOS's, musl's and some glibc builds do"
say "$([ -e "$HB/iconv-said-0" ] && echo yes || echo no)" "yes" "…the stand-in having answered 0 for that one"
say "$(grep -c "^    pid $HS3, up [0-9:-]*: sleep$" "$HNOTE")" "1" "…and so is the one after it"
say "$(cat "$HNOTE" - <<<"$OUT" | grep -c 'PWNED6')" "0" "…a row whose pid is not digits is not: it is the rest of a name"
say "$(cat "$HNOTE" - <<<"$OUT" | grep -c 'PWNED7')" "0" "…nor one whose time is not ps etime"
say "$([ "$_n" -gt 20 ] && echo many)" "many" "…every line of the note pasted ($_n lines)"
say "$(ls "$SB" "$HR" "$UWT" 2>/dev/null | grep -c PWNED)" "0" "…runs no name's payload, in bash or zsh"
say "$([ -e "$SB/PWNED8" ] && echo ran || echo clean)" "clean" "…the hostile program name's included"
# Run every printed line for real, in order, as someone pasting the note would.
while IFS= read -r c; do (cd "$HR" && eval "$c") >/dev/null 2>&1; done <<<"$CMDS"
say "$(git -C "$HR" branch --list just merged | wc -l | tr -d ' ')" "2" "…and pasting all of them leaves the branches named just and merged"
say "$(git -C "$HR" branch --list fix/q | wc -l | tr -d ' ')" "0" "…while deleting what it offered (the paste ran)"
rm -rf "$HB"

echo "The note gate covers protected branches this project actually has:"
# With no NOTE_GATED_BRANCHES the gated set is "protected but not PR-only", so a
# project using its own names gets the gate without configuring one. The old default
# was the literal ^(dev|staging)$ and silently gated nothing here.
NG=$(mktemp -d)
git init -q -b trunk "$NG" || die "git init failed (git init -q -b trunk "$NG")"
git -C "$NG" config user.email t@t.t; git -C "$NG" config user.name t
git -C "$NG" config merge.ff false
mkdir -p "$NG/.flight-rules"
cat > "$NG/.flight-rules/conf" <<'CONF'
PROTECTED_BRANCHES=^(trunk|qa)$
PR_ONLY_BRANCHES=^trunk$
INTEGRATION_BRANCH=trunk
CONF
echo base > "$NG/f.txt"; git -C "$NG" add -A; git -C "$NG" commit -qm "chore: base"
git -C "$NG" checkout -qb qa 2>/dev/null; git -C "$NG" checkout -q trunk
git -C "$NG" checkout -qb feature/w 2>/dev/null
echo w > "$NG/w.txt"; git -C "$NG" add -A; git -C "$NG" commit -qm "feature: w"
git -C "$NG" checkout -q qa
mkdir -p "$NG/.flight-rules/hooks"; cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$NG/.flight-rules/hooks/"; chmod +x "$NG"/.flight-rules/hooks/*; git -C "$NG" config core.hooksPath "$NG/.flight-rules/hooks"
OUT=$(git -C "$NG" merge --no-edit feature/w 2>&1)
if grep -q 'PRE-MERGE CHECK REQUIRED' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ "qa" is note-gated without being named in the conf\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ "qa" took an unstamped merge\n'
fi
# No way around the gate is printed: the one it printed failed mid-merge, and a working
# one hands an assistant the skip the gate exists to stop (owner, 2026-10-26). The box
# itself was asserted above, on this same output.
say "$(grep -c 'no-verify' <<<"$OUT")" "0" "…and offers no --no-verify bypass"
git -C "$NG" merge --abort 2>/dev/null
# ...and a branch that is neither protected nor PR-only is still ungated.
git -C "$NG" checkout -qb scratch 2>/dev/null
OUT=$(git -C "$NG" merge --no-edit feature/w 2>&1)
if grep -q 'PRE-MERGE CHECK REQUIRED' <<<"$OUT"; then
  FAIL=$((FAIL+1)); printf '  ❌ an unprotected branch was gated\n'
else
  PASS=$((PASS+1)); printf '  ✅ an unprotected branch is not gated\n'
fi
rm -rf "$NG"

echo "A stamped merge still has to say who asked for it:"
# Measured 2026-09-10: with only the note gate, an agent stamped its own note, merged
# into a protected branch nobody had asked about, and the hook printed "✅ Pre-merge
# check verified". The advisory produced no warning of any kind — a green tick where
# the norm was violated. The note proves a check ran, not that a merge was wanted.
mkauth() {  # $1 = extra conf line; echoes the repo dir, on dev, feature/x stamped
  local d; d=$(mkrepo)
  { printf 'PROTECTED_BRANCHES=^(main|dev)$\nPR_ONLY_BRANCHES=^main$\nINTEGRATION_BRANCH=dev\n'
    [ -n "${1:-}" ] && printf '%s\n' "$1"; } > "$d/.flight-rules/conf"
  git -C "$d" add -A >/dev/null 2>&1; git -C "$d" commit -qm "chore: conf" >/dev/null 2>&1
  # dev is branched before the conf commit in mkrepo, and the hook reads the conf
  # from HEAD of the MERGE TARGET — so dev must actually carry it.
  git -C "$d" branch -f dev main >/dev/null 2>&1
  git -C "$d" checkout -q dev 2>/dev/null
  git -C "$d" checkout -qb feature/x 2>/dev/null
  echo x > "$d/x.txt"; git -C "$d" add -A >/dev/null 2>&1
  git -C "$d" commit -qm "feature: x" >/dev/null 2>&1
  stamp "$d" HEAD feature/x >/dev/null 2>&1
  git -C "$d" checkout -q dev 2>/dev/null
  printf '%s' "$d"
}

D=$(mkauth)
BEFORE=$(git -C "$D" rev-parse dev)
OUT=$(git -C "$D" merge --no-edit feature/x 2>&1)
grep -q 'WHO ASKED FOR THIS MERGE' <<<"$OUT"
say "$?" "0" "a stamped but unauthorised merge is blocked"
grep -q 'FLIGHT_RULES_MERGE_AUTHORISED=1' <<<"$OUT"
say "$?" "0" "…and the block names the way to proceed"
say "$(grep -c 'Merging it yourself? Then you asked' <<<"$OUT")" "1" "…and speaks to a person merging their own branch (mission review H2)"
[ "$(git -C "$D" rev-parse dev)" = "$BEFORE" ]
say "$?" "0" "…and dev did not move"
# The command the box prints is run as printed, in the state the refusal left: it
# printed `git merge <branch>`, which fails while the refused merge is still in
# progress — every time the box fired (#100).
# With the secret scan installed as a project has it: git commit runs pre-commit on a
# merge being concluded, which a hook-less fixture never exercised (fix review, F10).
cp "$H/pre-commit" "$H/flight-rules-chain.sh" "$D/.flight-rules/hooks/" && chmod +x "$D/.flight-rules/hooks/pre-commit" || die "could not copy pre-commit into $D"
CMD=$(grep -o 'FLIGHT_RULES_MERGE_AUTHORISED=1 git [^║]*' <<<"$OUT" | sed 's/[[:space:]]*$//')
say "$CMD" "FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit" "…and prints the command that concludes it"
CONC=$(cd "$D" && eval "$CMD" 2>&1); RC=$?
say "$RC" "0" "…which, run as printed, exits 0"
# Its output is read: thrown away, the case also passed with no pre-commit run at all
# (group A fix review, F8).
say "$(grep -c '^pre-commit: concluding a merge of' <<<"$CONC")" "1" "…with the secret scan run on the merge it concludes"
say "$(git -C "$D" rev-parse dev^2 2>/dev/null)" "$(git -C "$D" rev-parse feature/x)" "…landing the merge"
git -C "$D" log -1 --pretty=%B | grep -q '^Merge-authorisation: explicit'
say "$?" "0" "…with the authorisation recorded"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

echo "A stamped branch that lacks dev's tip is warned of, not stopped (#182):"
# The note tests the branch's tip. A branch stamped before dev moved on — or stamped
# while behind, which the hook cannot tell apart — merges to a result nothing tested.
# Warned, never refused (owner, 2026-11-24). Each run's output is read, so a hook that
# died before deciding fails the silent cases too.
dev_moves() {  # dev_moves <repo> <n>: n ordinary commits on dev, which feature/x lacks
  local i=1
  while [ "$i" -le "$2" ]; do
    echo "$i" > "$1/d$i.txt"; git -C "$1" add -A >/dev/null 2>&1
    git -C "$1" commit -qm "chore: dev moves on $i" >/dev/null 2>&1 || die "could not move dev in $1"
    i=$((i+1))
  done
}
lacks() { grep -c "^⚠️  feature/x lacks $2 that dev has" <<<"$1"; }
# The warning says only what git answered and what the note tested, never what the merge
# makes: on equal trees that claim was false (fix review, run 3, X1). Every behind case
# counts it, beside a line the hook printed in the same run.
makes() { grep -c 'what this merge makes' <<<"$1"; }

D=$(mkauth); dev_moves "$D" 1
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "a branch stamped before dev moved on: the merge lands"
say "$(git -C "$D" rev-parse dev^2 2>/dev/null)" "$(git -C "$D" rev-parse feature/x)" "…as a merge of feature/x"
say "$(lacks "$OUT" '1 commit')$(grep -c "note tested feature/x's tip, without it\.$" <<<"$OUT")$(makes "$OUT")$(grep -c 'could not count' <<<"$OUT")" "1100" "…with a warning that names the one commit it lacks, and what the note tested, and no \"could not count\" line (K1)"
say "$(grep -c 'It lands as it is: run the tests on dev' <<<"$OUT")$(grep -c 'To test it before it lands' <<<"$OUT")" "10" "…and, as it lands, says to run the tests, not to abort"
rm -rf "$D"

D=$(mkauth); dev_moves "$D" 2
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(lacks "$OUT" '2 commits')$(grep -c "note tested feature/x's tip, without them\.$" <<<"$OUT")$(makes "$OUT")$(grep -c 'could not count' <<<"$OUT")" "01100" "…two commits behind: lands, the warning counts both"
rm -rf "$D"

# Unauthorised: the warning shows above the refusal, where it can change the person's
# mind before they finish the merge; the finish prints it again.
D=$(mkauth); dev_moves "$D" 1
OUT=$(git -C "$D" merge --no-edit feature/x 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && echo refused)$(grep -c 'WHO ASKED FOR THIS MERGE' <<<"$OUT")$(lacks "$OUT" '1 commit')" "refused11" "…behind and unauthorised: refused for that, and warned of both"
# Above a refusal the route is still open, and the warning says so: it does not tell the
# person the merge lands, nor to test after it (/dg of a9adda9, V3).
say "$(grep -c 'To test it before it lands: git merge --abort, merge dev into' <<<"$OUT")$(grep -c 'It lands as it is' <<<"$OUT")$(grep -c "note tested feature/x's tip, without it\.$" <<<"$OUT")$(makes "$OUT")" "1010" "…offering the route now, before it lands"
say "$(awk '/feature\/x lacks/ {w=NR} /WHO ASKED FOR THIS MERGE/ {b=NR} END {print (w && b && w < b) ? "above" : "not above"}' <<<"$OUT")" "above" "…printed above the box"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

# Silent where nothing is missing: a branch that holds dev's tip.
D=$(mkauth)
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")$(grep -c 'lacks' <<<"$OUT")" "010" "a branch that holds dev's tip: the merge lands, and nothing is warned"
rm -rf "$D"

# A back-merge of main never holds dev's tip, and needs no warning: it exits as exempt
# before the note is read. main's tip is stamped, so a warning placed ahead of the
# exemption would show here; unstamped, this case could not fail (/dg of a9adda9, V6).
D=$(mkauth); dev_moves "$D" 1
git -C "$D" checkout -q main 2>/dev/null
echo m > "$D/m.txt"; git -C "$D" add -A >/dev/null 2>&1
git -C "$D" commit -qm "fix: on main" >/dev/null 2>&1 || die "could not commit on main in $D"
stamp "$D" main main >/dev/null 2>&1 || die "could not stamp main in $D"
git -C "$D" checkout -q dev 2>/dev/null
OUT=$(git -C "$D" merge --no-edit main 2>&1); RC=$?
say "$RC$(grep -c 'Back-merge of PR-only branch main' <<<"$OUT")$(grep -c 'lacks' <<<"$OUT")" "010" "a back-merge of main into a dev it lacks: exempt, and nothing is warned"
rm -rf "$D"

# Silent where the merge commits exactly the tree the note tested, whatever the ancestry
# (/dg of a9adda9, V1): nothing untested lands, and the warning's claim would be false.
# The same branch merged again after a follow-up commit: it lacks only its own earlier merge.
D=$(mkauth)
(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --no-edit feature/x >/dev/null 2>&1) || die "could not merge feature/x in $D"
git -C "$D" checkout -q feature/x 2>/dev/null
echo x2 > "$D/x2.txt"; git -C "$D" add -A >/dev/null 2>&1
git -C "$D" commit -qm "fix: follow-up" >/dev/null 2>&1 || die "could not add the follow-up in $D"
stamp "$D" HEAD feature/x >/dev/null 2>&1; git -C "$D" checkout -q dev 2>/dev/null
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")$(grep -c 'lacks' <<<"$OUT")" "010" "the same branch merged again after a follow-up: lands, nothing warned"
rm -rf "$D"
# A commit on dev that changed no file.
D=$(mkauth)
git -C "$D" commit -q --allow-empty -m "chore: nothing changed" >/dev/null 2>&1 || die "could not add an empty commit in $D"
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")$(grep -c 'lacks' <<<"$OUT")" "010" "dev moved by a commit that changed no file: lands, nothing warned"
rm -rf "$D"

echo "The passing path with the project's own hooks chained after flight-rules' (#111):"
# Every case above runs with the chain off, so a chain that ate an exit status, the
# trailer or the note on a merge that passes went unseen (0.30.0 release review, T4).
# An authorised, stamped merge into dev, behind dev, with flight-rules.projectHooks=default
# and the project's hooks in .git/hooks: each logs what flight-rules had done before it.
D=$(mkauth); dev_moves "$D" 1
git -C "$D" config flight-rules.projectHooks default
PLOG="$D/.git/project-hooks.log"
for h in pre-merge-commit commit-msg post-merge; do
  printf '#!/bin/sh
t=$(grep -c "^Merge-authorisation:" "${1:-/dev/null}" 2>/dev/null)
n=$(grep -cx "## Post-merge to dev: feature/x" .claude/post-merge-note.md 2>/dev/null)
echo "%s trailer=${t:-0} note=${n:-0}" >> %s
' "$h" "$PLOG" > "$D/.git/hooks/$h" \
    && chmod +x "$D/.git/hooks/$h" || die "could not write the project's $h in $D"
done
# flight-rules' own check runs, under the chain, as `bash <hook>` with
# FLIGHT_RULES_OWN_CHECK=<name>: a bash first on PATH logs that to the same file, so the
# log shows each own check and each project hook in the order they ran. pre-merge-commit
# leaves nothing for the project's hook to read, so this is what shows its order
# (Codex's review of fix/tests-ci, C3).
RB=$(command -v bash) || die "no bash on PATH"
mkdir -p "$D/.git/shim" && printf '#!%s\n[ -z "${FLIGHT_RULES_OWN_CHECK:-}" ] || echo "own $FLIGHT_RULES_OWN_CHECK" >> %s\nexec %s "$@"\n' "$RB" "$PLOG" "$RB" > "$D/.git/shim/bash" \
  && chmod +x "$D/.git/shim/bash" || die "could not write the bash shim in $D"
OUT=$(cd "$D" && PATH="$D/.git/shim:$PATH" FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "an authorised, stamped merge with the chain on: it lands, verified"
say "$(git -C "$D" rev-parse dev^2 2>/dev/null)" "$(git -C "$D" rev-parse feature/x)" "…as a merge of feature/x"
say "$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)')" "explicit (FLIGHT_RULES_MERGE_AUTHORISED)" "…with its Merge-authorisation trailer"
say "$(grep -cx '## Post-merge to dev: feature/x' "$D/.claude/post-merge-note.md" 2>/dev/null)" "1" "…the post-merge note written"
say "$(lacks "$OUT" '1 commit')$(makes "$OUT")" "10" "…and the warning that it lacks dev's one commit (#182)"
# After flight-rules' own: each own check is logged before the project's hook of its
# name; the project's commit-msg reads the trailer flight-rules wrote, and its
# post-merge the note flight-rules wrote.
say "$(tr '\n' ',' < "$PLOG" 2>/dev/null)" "own pre-merge-commit,pre-merge-commit trailer=0 note=0,own commit-msg,commit-msg trailer=1 note=0,own post-merge,post-merge trailer=0 note=1," "…and the project's three hooks ran once each, each after flight-rules' own check"
rm -rf "$D"

D=$(mkauth)
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-edit feature/x >/dev/null 2>&1
git -C "$D" log -1 --pretty=%B | grep -q '^Merge-authorisation: explicit'
say "$?" "0" "an authorised merge lands and records it in the commit"
# #62: grep found the line, git's trailer parser did not. The hook appended
# '\n<trailer>\n', meaning the leading newline to be the blank line a trailer block
# needs — but the message file git hands commit-msg for a non-interactive merge ends
# WITHOUT a trailing newline (probed 2026-10-04, git 2.55), so that newline only
# terminated the subject. Every owner merge on dev at c3a708e had the line glued to
# the subject and %(trailers) returned empty for all of them.
[ -n "$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)')" ]
say "$?" "0" "…as a trailer git itself can parse, not just a greppable line"
rm -rf "$D"
# A message that already carries the trailer gets no second one, even where git's
# trailer.ifExists adds rather than skips an identical trailer (/dg of the test sweep, G2).
D=$(mkauth)
printf 'Merge feature/x\n\nMerge-authorisation: explicit (FLIGHT_RULES_MERGE_AUTHORISED)\n' > "$D/.git/msg"
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" -c trailer.ifExists=add merge -F .git/msg feature/x >/dev/null 2>&1
say "$?$(git -C "$D" log -1 --pretty=%B | grep -c '^Merge-authorisation:')" "01" "a message that already carries the trailer, under trailer.ifExists=add, keeps exactly one"
rm -rf "$D"

D=$(mkauth)
OUT=$(FLIGHT_RULES_MERGE_AUTHORISED=0 git -C "$D" merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'WHO ASKED FOR THIS MERGE' <<<"$OUT")" "11" "…=0 does not count as authorisation"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"

D=$(mkauth "MERGE_NEEDS_INSTRUCTION=off")
git -C "$D" merge --no-edit feature/x >/dev/null 2>&1
git -C "$D" log -1 --pretty=%B | grep -q '^Merge-authorisation: not required'
say "$?" "0" "the project opt-out works, and history records that it was used"
[ -n "$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)')" ]
say "$?" "0" "…and that record is a parseable trailer too"
rm -rf "$D"

# What must NOT change.
D=$(mkauth)
git -C "$D" checkout -q main 2>/dev/null
echo m > "$D/m.txt"; git -C "$D" add -A >/dev/null 2>&1; git -C "$D" commit -qm "chore: on main" >/dev/null 2>&1
git -C "$D" checkout -q dev 2>/dev/null
OUT=$(git -C "$D" merge --no-edit main 2>&1)
grep -q 'Back-merge' <<<"$OUT"
say "$?" "0" "a back-merge of a PR-only branch still needs no authorisation"
rm -rf "$D"

echo "post-merge names the branch for the subject the owner flow actually writes:"
# #63: since 2026-09-15 the owner merges into dev locally from origin/<branch>, so the
# subject is "Merge remote-tracking branch 'origin/x' into dev" — and the parser knew
# "Merge branch 'x'", "Merge pull request #N from o/x" and "Merge x into y", none of
# which match it. Every owner merge on dev since 0.22.0 was recorded as `unknown` and
# lost its "← just merged" line. The local branch is what `git branch -d` wants, so
# the `origin/` prefix is stripped.
D=$(mkauth); O=$(mktemp -d)
git -C "$O" init -q --bare || die "git init --bare failed in $O"
git -C "$D" remote add origin "$O"
git -C "$D" push -q origin main dev feature/x 2>/dev/null || die "could not push the fixture to its origin"
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-edit origin/feature/x >/dev/null 2>&1
say "$?" "0" "merging origin/feature/x into dev lands"
[ "$(git -C "$D" log -1 --pretty=%s)" = "Merge remote-tracking branch 'origin/feature/x' into dev" ]
say "$?" "0" "…with the remote-tracking subject (the fixture is the real shape)"
grep -qx '## Post-merge to dev: feature/x' "$D/.claude/post-merge-note.md" 2>/dev/null
say "$?" "0" "…and the note names feature/x, not unknown"
say "$(after "$D/.claude/post-merge-note.md" "  git branch -d feature/x")" "    ↑ just merged" "…and offers the local branch for deletion as just merged"
grep -q "refused until" "$D/.claude/post-merge-note.md" 2>/dev/null
say "$?" "1" "…with no push warning: feature/x has no upstream, so -d works now"
rm -rf "$D" "$O"
# …and when there is no local branch of that name — merged straight from origin — there
# is nothing to delete, so `git branch -d` would only fail (/dg, 2026-10-08).
D=$(mkauth); O=$(mktemp -d)
git -C "$O" init -q --bare || die "git init --bare failed in $O"
git -C "$D" remote add origin "$O"
git -C "$D" push -q origin main dev feature/x 2>/dev/null || die "could not push the fixture to its origin"
git -C "$D" branch -qD feature/x || die "could not delete the local feature/x"
git -C "$D" branch -q fix/old dev || die "could not make fix/old"   # so the list is not empty
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-edit origin/feature/x >/dev/null 2>&1
grep -qx '## Post-merge to dev: feature/x' "$D/.claude/post-merge-note.md" 2>/dev/null
say "$?" "0" "with no local feature/x, the note still names it"
grep -qE "git branch -d feature/x( |$)" "$D/.claude/post-merge-note.md" 2>/dev/null
say "$?" "1" "…but does not offer a branch that is not there for deletion"
grep -qE "git branch -d fix/old( |$)" "$D/.claude/post-merge-note.md" 2>/dev/null
say "$?" "0" "…while a merged one that is there is still offered"
rm -rf "$D" "$O"

echo "post-merge says when git branch -d will refuse, and only then:"
# A branch cut with `-b fix/x origin/dev` tracks origin/dev, and `git branch -d` judges
# it against that, so it is refused until dev is pushed — and the note is written
# before the push (2026-10-04).
D=$(mkauth); O=$(mktemp -d)
git -C "$O" init -q --bare || die "git init --bare failed in $O"
git -C "$D" remote add origin "$O"
git -C "$D" push -q origin main dev 2>/dev/null || die "could not push the fixture to its origin"
git -C "$D" branch -q --set-upstream-to=origin/dev feature/x || die "could not make feature/x track origin/dev"
git -C "$D" branch -q plain dev && git -C "$D" branch -q --set-upstream-to=origin/dev plain \
  || die "could not make the already-pushed branch"
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-edit feature/x >/dev/null 2>&1
say "$?" "0" "merging feature/x (tracking origin/dev) into dev lands"
git -C "$D" branch -d feature/x >/dev/null 2>&1
say "$?" "1" "…and git branch -d refuses it before dev is pushed (the case is real)"
say "$(after "$D/.claude/post-merge-note.md" "  git branch -d feature/x")" "    ↑ just merged; refused until origin/dev has it — push that first" "…and the note says origin/dev must have it first, below the command"
grep -qxF "  git branch -d plain" "$D/.claude/post-merge-note.md" 2>/dev/null
say "$?" "0" "…and offers plain"
say "$(after "$D/.claude/post-merge-note.md" "  git branch -d plain" | grep -c '↑')" "0" "…but says nothing below it: its upstream already has it"
git -C "$D" push -q origin dev 2>/dev/null || die "could not push dev in the fixture"
git -C "$D" branch -d feature/x >/dev/null 2>&1
say "$?" "0" "…and after the push, -d deletes it"
rm -rf "$D" "$O"

echo "…and says nothing where -d would in fact delete:"
# Each of these was annotated by the first version while `git branch -d` deleted the
# branch: git judges against HEAD when the upstream ref does not resolve, and the short
# upstream name is not a refs/remotes/ path for a local upstream or next to a tag.
D=$(mkauth); O=$(mktemp -d)
git -C "$O" init -q --bare || die "git init --bare failed in $O"
git -C "$D" remote add origin "$O"
git -C "$D" push -q origin main dev 2>/dev/null || die "could not push the fixture to its origin"
git -C "$D" push -q -u origin feature/x 2>/dev/null || die "could not push feature/x"
git -C "$D" push -q origin --delete feature/x 2>/dev/null && git -C "$D" fetch -q --prune origin \
  || die "could not make feature/x's upstream gone"
git -C "$D" branch -q local-up feature/x && git -C "$D" branch -q --set-upstream-to=main local-up \
  || die "could not make the branch with a local upstream"
git -C "$D" branch -q tagged feature/x && git -C "$D" branch -q --set-upstream-to=origin/dev tagged \
  && git -C "$D" tag origin/dev main || die "could not make the tag that shadows origin/dev"
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-edit feature/x >/dev/null 2>&1
git -C "$D" push -q origin dev 2>/dev/null || die "could not push dev"
(cd "$D" && .flight-rules/hooks/post-merge 0) >/dev/null 2>&1 || die "post-merge failed when run directly"
NOTE="$D/.claude/post-merge-note.md"
say "$(after "$NOTE" "  git branch -d feature/x")" "    ↑ just merged" "an upstream gone from the remote: no annotation"
grep -qxF "  git branch -d tagged" "$NOTE" 2>/dev/null
say "$?" "0" "a tag named origin/dev beside the branch: offered…"
say "$(after "$NOTE" "  git branch -d tagged" | grep -c '↑')" "0" "…with no annotation"
say "$(after "$NOTE" "  git branch -d local-up")" "    ↑ refused until main contains it" "a local upstream that lacks it: 'contains', not 'push'"
for b in feature/x tagged; do git -C "$D" branch -d "$b" >/dev/null 2>&1 || echo "$b"; done > "$D/undeleted"
say "$(cat "$D/undeleted")" "" "…and -d really deletes the unannotated ones"
rm -rf "$D" "$O"

echo "…under a remote that is not called origin:"
D=$(mkauth); O=$(mktemp -d)
git -C "$O" init -q --bare || die "git init --bare failed in $O"
git -C "$D" remote add upstream "$O"
git -C "$D" push -q upstream main dev 2>/dev/null || die "could not push the fixture to upstream"
git -C "$D" branch -q --set-upstream-to=upstream/dev feature/x || die "could not make feature/x track upstream/dev"
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-edit feature/x >/dev/null 2>&1
say "$(after "$D/.claude/post-merge-note.md" "  git branch -d feature/x")" "    ↑ just merged; refused until upstream/dev has it — push that first" "the note names upstream/dev"
rm -rf "$D" "$O"


echo "A pattern that does not compile matches every branch, not none (#103):"
# conf_on <repo> <branch> <conf line>: commit the conf on <branch>, where the hooks
# read it from (HEAD of the branch merged into).
conf_on() {
  git -C "$1" checkout -q "$2" || die "no $2 in $1"
  mkdir -p "$1/.flight-rules"; printf '%s\n' "$3" > "$1/.flight-rules/conf"
  git -C "$1" add -A >/dev/null; git -C "$1" commit -qm "chore: conf" --no-verify >/dev/null || die "could not commit the conf"
}
# route <output> <key>: the one-line route a refusal prints, its frame stripped. One line:
# split with a `\` at its end, the agent guard refused it as printed (#239; 0.30.0 fix
# review, XF1).
route() { grep -F "FLIGHT_RULES_$2='<pattern>' " <<<"$1" | head -1 | sed -e 's/^║ *//' -e 's/ *║$//'; }
feature() {   # <repo> <name> <base>: a one-commit branch off <base>, stamped
  git -C "$1" checkout -q -b "$2" "$3" || die "could not branch $2"
  echo "$2" > "$1/$(echo "$2" | tr / _)"; git -C "$1" add -A; git -C "$1" commit -qm "feature: $2" >/dev/null || die "could not commit on $2"
  stamp "$1" HEAD $2
}

# pre-merge-commit: a broken PR_ONLY_BRANCHES let every local merge through.
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^(main'; feature "$D" feature/x dev
git -C "$D" checkout -q dev; BEFORE=$(git -C "$D" rev-parse dev)
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-ff feature/x -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES that does not compile: a stamped, authorised merge into dev is refused"
say "$(grep -c 'PR_ONLY_BRANCHES DOES NOT COMPILE — LOCAL MERGE BLOCKED' <<<"$OUT")" "1" "…by the broken-pattern box"
say "$(grep -c 'invalid regular expression' <<<"$OUT")" "0" "…and no warning of bash's own before it (bash 5.3)"
say "$(grep -cF '  ^(main' <<<"$OUT")" "1" "…naming the pattern"
say "$(grep -c 'fixes it in .flight-rules/conf, on a' <<<"$OUT")" "1" "…naming the conf as the file to fix"
say "$(git -C "$D" rev-parse dev)" "$BEFORE" "…and dev does not move"
say "$(route "$OUT" PR_ONLY_BRANCHES)" "FLIGHT_RULES_PR_ONLY_BRANCHES='<pattern>' git commit --no-edit" "…printing the command that finishes the merge it left, on one line"
# The route is for a branch the pattern does not mean: following it on main lands a
# local merge there (#103 review).
say "$(grep -cF 'if dev is not a branch it means' <<<"$OUT")" "1" "…for a branch the pattern does not mean"
say "$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit  *║$' <<<"$OUT")" "1" "…and the command that goes ahead, for one it does (W4)"
# Run from where the refusal leaves you, the merge still in progress: `git merge` again
# fails there ("You have not concluded your merge"), as #100's did, and an abort before
# it is what hid that (#103 review).
(cd "$D" && FLIGHT_RULES_PR_ONLY_BRANCHES='^main$' FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit) >/dev/null 2>&1
say "$?" "0" "…and that command, with the pattern meant, lands the merge"
say "$(git -C "$D" rev-parse -q --verify dev^2)" "$(git -C "$D" rev-parse feature/x)" "…as a merge of feature/x"
rm -rf "$D"

# pre-rebase: a rebase of any branch is refused.
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^(main'; feature "$D" feature/r dev
# main moves on, so the rebase has something to do: an up-to-date one never runs the hook.
git -C "$D" checkout -q main; echo m > "$D/m"; git -C "$D" add -A; git -C "$D" commit -qm "chore: m" >/dev/null
git -C "$D" checkout -q feature/r
OUT=$(cd "$D" && git rebase main 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES that does not compile: a rebase is refused"
say "$(grep -c 'PR_ONLY_BRANCHES DOES NOT COMPILE — REBASE BLOCKED' <<<"$OUT")" "1" "…by the broken-pattern box"
say "$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "1" "…which prints the command that goes ahead (W4)"
say "$(grep -c 'invalid regular expression' <<<"$OUT")" "0" "…and no warning of bash's own before it (bash 5.3)"
git -C "$D" rebase --abort 2>/dev/null
rm -rf "$D"

# commit-msg's squash guard: a squash merge finished by a commit, on any branch.
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^(main'; feature "$D" feature/s dev
git -C "$D" checkout -q dev
# --ff: with merge.ff=false git refuses --squash outright, and nothing is staged.
git -C "$D" merge --squash --ff feature/s >/dev/null 2>&1
OUT=$(cd "$D" && git commit -m "squash" 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES that does not compile: a squash merge's commit is refused"
say "$(grep -c 'PR_ONLY_BRANCHES DOES NOT COMPILE — SQUASH MERGE BLOCKED' <<<"$OUT")" "1" "…by the broken-pattern box"
say "$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 git commit <same arguments>  *║$' <<<"$OUT")" "1" "…which prints the command that goes ahead (W4)"
say "$(grep -c 'invalid regular expression' <<<"$OUT")" "0" "…and no warning of bash's own before it (bash 5.3)"
rm -rf "$D"

# commit-msg's note gate: a broken NOTE_GATED_BRANCHES, or PROTECTED_BRANCHES with none
# set, gated nothing. Unstamped feature branches, so the gate has something to refuse.
for KEY in NOTE_GATED_BRANCHES PROTECTED_BRANCHES; do
  D=$(mkrepo); conf_on "$D" dev "$KEY=^(dev"
  git -C "$D" checkout -q -b feature/n dev; echo n > "$D/n"; git -C "$D" add -A; git -C "$D" commit -qm "feature: n" >/dev/null
  git -C "$D" checkout -q dev
  OUT=$(cd "$D" && git merge --no-ff feature/n -m merge 2>&1); RC=$?
  say "$RC" "1" "$KEY that does not compile: an unstamped merge into dev is refused"
  say "$(grep -cF "Gated because $KEY (^(dev)" <<<"$OUT")" "1" "…saying the pattern is why"
  say "$(grep -c 'invalid regular expression' <<<"$OUT")" "0" "…and no warning of bash's own before it (bash 5.3)"
  git -C "$D" merge --abort 2>/dev/null
  stamp "$D" feature/n feature/n
  (cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-ff feature/n -m merge) >/dev/null 2>&1
  say "$?" "0" "…while a stamped, authorised one lands as usual"
  # Every branch is gated, so a sync merge of dev into a feature branch is refused too,
  # and the refusal printed no route that worked (#103 review). Run as printed, from
  # the merge it leaves in progress.
  git -C "$D" checkout -q -b feature/sync dev
  git -C "$D" checkout -q dev; echo more > "$D/more"; git -C "$D" add -A
  git -C "$D" commit -qm "chore: more" --no-verify >/dev/null || die "could not commit on dev"
  git -C "$D" checkout -q feature/sync
  OUT=$(cd "$D" && git merge --no-ff dev -m sync 2>&1); RC=$?
  say "$RC" "1" "…and a sync merge of dev into a feature branch is refused"
  P='^dev$'
  CMD=$(route "$OUT" "$KEY")
  CMD=${CMD//"<pattern>"/$P}
  (cd "$D" && eval "$CMD") >/dev/null 2>&1
  say "$?" "0" "…and the route it prints, run as printed, lands it"
  say "$(git -C "$D" rev-parse -q --verify feature/sync^2)" "$(git -C "$D" rev-parse dev)" "…as a merge of dev"
  rm -rf "$D"
done

# The exemptions take a real match only. A conflicted merge skips pre-merge-commit, so
# commit-msg alone judges it: with a broken PR_ONLY_BRANCHES in the environment, the
# incoming branch is not taken for a reviewed back-merge, nor dev for PR-only.
D=$(mkrepo); git -C "$D" checkout -q -b feature/c dev
echo theirs > "$D/f"; git -C "$D" add -A; git -C "$D" commit -qm "feature: c" >/dev/null
git -C "$D" checkout -q dev; echo ours > "$D/f"; git -C "$D" add -A; git -C "$D" commit -qm "chore: ours" >/dev/null
git -C "$D" merge feature/c >/dev/null 2>&1; echo resolved > "$D/f"; git -C "$D" add f
OUT=$(cd "$D" && FLIGHT_RULES_PR_ONLY_BRANCHES='^(main' git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "a broken PR_ONLY_BRANCHES grants no back-merge exemption: the unstamped merge is refused"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…by the note gate"
rm -rf "$D"

# `off` names no branch. Read as a pattern it matched any branch with "off" in its
# name, which pre-merge-commit and pre-rebase then took for PR-only (#103 review).
D=$(mkrepo); conf_on "$D" main 'PR_ONLY_BRANCHES=off'
git -C "$D" checkout -q -b feature/offline main; feature "$D" feature/o feature/offline
git -C "$D" checkout -q feature/offline
(cd "$D" && git merge --no-ff feature/o -m merge) >/dev/null 2>&1
say "$?" "0" "PR_ONLY_BRANCHES=off: a merge into feature/offline is not gated"
(cd "$D" && git rebase main) >/dev/null 2>&1
say "$?" "0" "…nor a rebase of it"
rm -rf "$D"
# …and no merge is a back-merge: `off` read as a pattern matched feature/offline, so an
# unstamped merge of it into dev passed as a reviewed back-merge (#103 review).
D=$(mkrepo); conf_on "$D" dev "$(printf 'PR_ONLY_BRANCHES=off\nNOTE_GATED_BRANCHES=^dev$')"
git -C "$D" checkout -q -b feature/offline dev; echo o > "$D/o"; git -C "$D" add -A
git -C "$D" commit -qm "feature: offline" >/dev/null || die "could not commit on feature/offline"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff feature/offline -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=off: an unstamped merge of feature/offline into dev is refused"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…by the note gate, not taken for a back-merge"
rm -rf "$D"

echo "End to end, with an origin and every hook: landing the fix to a broken pattern (#103 review):"
# Each gate was tested alone, so nothing ran the printed way out from the state a
# refusal leaves, or met the ref gate on a branch ahead of its upstream.
E=$(tmpd); D="$E/w"
git init -q --bare -b main "$E/up.git" || die "git init --bare failed in $E"
git clone -q "$E/up.git" "$D" 2>/dev/null || die "git clone failed in $E"
git -C "$D" config user.email t@t.t; git -C "$D" config user.name t; git -C "$D" config merge.ff false
mkdir -p "$D/.flight-rules"; printf 'PR_ONLY_BRANCHES=^(main\n' > "$D/.flight-rules/conf"
echo base > "$D/f"; git -C "$D" add -A; git -C "$D" commit -qm "chore: base" >/dev/null || die "the base commit failed in $D"
git -C "$D" branch dev || die "could not create dev in $D"
git -C "$D" push -q origin main dev 2>/dev/null || die "could not push main and dev to $E/up.git"
mkdir -p "$E/hooks"
cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/reference-transaction" "$H/flight-rules-chain.sh" "$E/hooks/" \
  || die "could not copy the hooks under test from $H"
chmod +x "$E"/hooks/*; git -C "$D" config core.hooksPath "$E/hooks"
git -C "$D" fetch -q origin
git -C "$D" checkout -q -b fix/conf dev
printf 'PR_ONLY_BRANCHES=^main$\n' > "$D/.flight-rules/conf"
git -C "$D" commit -qam "fix: conf" >/dev/null || die "could not commit the conf fix"
stamp "$D" HEAD fix/conf
git -C "$D" checkout -q dev
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-ff fix/conf -m "Merge fix/conf" 2>&1); RC=$?
say "$RC" "1" "e2e: the owner's merge of the fix into dev is refused by the broken pattern"
# The printed command, run as printed: only <pattern> filled in, plus the variable the
# refused command carried, as the box says to keep.
CMD=$(route "$OUT" PR_ONLY_BRANCHES)
P='^main$'; CMD=${CMD//"<pattern>"/$P}
say "$CMD" "FLIGHT_RULES_PR_ONLY_BRANCHES='^main$' git commit --no-edit" "…printing the command that finishes it"
(cd "$D" && eval "FLIGHT_RULES_MERGE_AUTHORISED=1 $CMD") >/dev/null 2>&1
say "$?" "0" "…which lands it"
say "$(git -C "$D" rev-parse -q --verify dev^2)" "$(git -C "$D" rev-parse fix/conf)" "…as a merge of fix/conf"
# dev is now ahead of origin/dev, whose conf the ref gate still reads, and is broken.
# A refused merge's undo writes dev to the value it has: no move, so not refused.
git -C "$D" checkout -q -b feature/late dev; echo late > "$D/late"; git -C "$D" add -A
git -C "$D" commit -qm "feature: late" >/dev/null || die "could not commit on feature/late"
git -C "$D" checkout -q dev; BEFORE=$(git -C "$D" rev-parse dev)
OUT=$(cd "$D" && git merge --no-ff feature/late -m merge 2>&1); RC=$?
say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "11" "…an unstamped merge into dev, ahead of origin/dev, is refused by the note gate"
(cd "$D" && git merge --abort) >/dev/null 2>&1
say "$?" "0" "…and git merge --abort, its undo, is not refused as a move"
say "$(git -C "$D" rev-parse dev)" "$BEFORE" "…and leaves dev where it was"
(cd "$D" && git commit -q --allow-empty -m "chore: direct") >/dev/null 2>&1; RC=$?
say "$([ "$RC" -ne 0 ] && git -C "$D" rev-parse dev)" "$BEFORE" "…while a commit that does move dev off origin/dev still is, until dev is pushed"
git -C "$D" push -q origin dev 2>/dev/null || die "could not push dev to $E/up.git"
git -C "$D" fetch -q origin
(cd "$D" && git commit -q --allow-empty -m "chore: direct") >/dev/null 2>&1
say "$?" "0" "…and once it is, the fixed conf is what the ref gate reads"
rm -rf "$E"

echo "Branch patterns match case-insensitively, as the agent guard matches them (#103 review):"
# The git hooks matched case-sensitively, so ^MAIN$ named no branch to them while the
# agent guard and the README took it for main.
D=$(mkrepo); conf_on "$D" main 'PR_ONLY_BRANCHES=^MAIN$'; feature "$D" feature/u main
git -C "$D" checkout -q main
OUT=$(cd "$D" && git merge --no-ff feature/u -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=^MAIN\$: a local merge into main is refused"
say "$(grep -c 'main IS PR-ONLY — LOCAL MERGE BLOCKED' <<<"$OUT")" "1" "…by the PR-only box"
# Its routes: no bypass, which the ref gate refuses and which fails mid-merge (S4); with
# no INTEGRATION_BRANCH set, main is it, so one PR line (S3).
say "$(grep -c 'no-verify' <<<"$OUT")" "0" "…offering no --no-verify bypass"
say "$(grep -cE 'gh pr create --base main *║' <<<"$OUT")" "1" "…and one PR line, into main, the integration branch by default"
git -C "$D" merge --abort 2>/dev/null
# With dev integrating, a feature's PR goes to dev, and only a promotion to main: one
# line for both sent feature PRs around dev (full release review, S3).
printf 'PR_ONLY_BRANCHES=^MAIN$\nINTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: conf" --no-verify >/dev/null || die "could not commit the conf"
OUT=$(cd "$D" && git merge --no-ff feature/u -m merge 2>&1); RC=$?
say "$RC" "1" "INTEGRATION_BRANCH=dev: the local merge into main is still refused"
say "$(grep -c 'gh pr create --base dev   (a feature)' <<<"$OUT")" "1" "…a feature's PR goes to dev"
say "$(grep -c 'gh pr create --base main   (promoting dev)' <<<"$OUT")" "1" "…and only a promotion to main"
git -C "$D" merge --abort 2>/dev/null
echo m > "$D/m"; git -C "$D" add -A; git -C "$D" commit -qm "chore: on main" --no-verify >/dev/null || die "could not commit on main"
OUT=$(cd "$D" && git rebase feature/u 2>&1); RC=$?
say "$RC" "1" "…and a rebase of main"
say "$(grep -c 'main IS PR-ONLY — REBASE BLOCKED' <<<"$OUT")" "1" "…by the PR-only box"
say "$(grep -c 'no-verify' <<<"$OUT")" "0" "…offering no --no-verify bypass, which the ref gate refuses (fix review, 2026-10-26)"
git -C "$D" rebase --abort 2>/dev/null
git -C "$D" merge --squash --ff feature/u >/dev/null 2>&1
OUT=$(cd "$D" && git commit -m "squash" 2>&1); RC=$?
say "$RC" "1" "…and a squash merge's commit"
say "$(grep -c 'main IS PR-ONLY — SQUASH MERGE BLOCKED' <<<"$OUT")" "1" "…by the PR-only box"
rm -rf "$D"
D=$(mkrepo); conf_on "$D" dev 'PROTECTED_BRANCHES=^(MAIN|DEV)$'
git -C "$D" checkout -q -b feature/n dev; echo n > "$D/n"; git -C "$D" add -A; git -C "$D" commit -qm "feature: n" >/dev/null
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff feature/n -m merge 2>&1); RC=$?
say "$RC" "1" "PROTECTED_BRANCHES=^(MAIN|DEV)\$: an unstamped merge into dev is refused"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…by the note gate"
rm -rf "$D"

echo "…but an exemption takes the pattern's exact case (#103 review):"
# Read case-insensitively, ^main$ took a branch anyone can make for main, and an
# unstamped merge of it into dev passed as a reviewed back-merge. A pattern in the
# wrong case now gates the merge it meant to exempt.
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^MAIN$'
git -C "$D" checkout -q main; echo m > "$D/m"; git -C "$D" add -A; git -C "$D" commit -qm "chore: on main" >/dev/null
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff main -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=^MAIN\$: merging main into dev is not taken for a back-merge"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…by the note gate"
say "$(grep -c 'FLIGHT_RULES_PR_ONLY_BRANCHES=' <<<"$OUT")" "0" "…which prints no command that overrides the pattern"
rm -rf "$D"
# listed <out> <ref>: 1 when the refusal lists <ref> on a line of its own.
listed() { grep -cE "^║ +$2 +║\$" <<<"$1"; }
# The route the refusal prints works: origin moved on since the last fetch, so the
# tracking ref lags; fetch --prune, then commit --no-edit, lands the back-merge.
D=$(mkrepo_with_origin); git -C "$D" fetch -q origin
git -C "$D" checkout -q main; echo r > "$D/r"; git -C "$D" add -A; git -C "$D" commit -qm "chore: on main" >/dev/null
git -C "$D" push -q origin main 2>/dev/null || die "could not push main in $D"
git -C "$D" update-ref refs/remotes/origin/main main~1 || die "could not wind origin/main back in $D"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff main -m merge 2>&1); RC=$?
say "$RC" "1" "origin/main behind origin: a back-merge of main is refused"
say "$(listed "$OUT" origin/main)" "1" "…listing origin/main as lacking it"
OUT=$(cd "$D" && git fetch -q --prune origin && git commit --no-edit 2>&1); RC=$?
say "$RC" "0" "…and the printed route, fetch --prune then commit --no-edit, lands it"
say "$(grep -c 'Back-merge of PR-only branch main' <<<"$OUT")" "1" "…as a back-merge"
rm -rf "$D"
# A local main forced off origin/main says so, under the default exact-case pattern.
D=$(mkrepo_with_origin); git -C "$D" fetch -q origin
git -C "$D" checkout -q -b feature/f2 dev; echo f2 > "$D/f2"; git -C "$D" add -A; git -C "$D" commit -qm "feature: f2" >/dev/null
git -C "$D" branch -f main feature/f2 || die "could not point main at feature/f2 in $D"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff main -m merge 2>&1); RC=$?
say "$RC" "1" "a local main forced off origin/main is refused"
say "$(listed "$OUT" origin/main)" "1" "…listing origin/main as lacking it"
say "$(grep -cE '^║ +git fetch --prune origin +║$' <<<"$OUT")$(grep -cE '^║ +git commit --no-edit +║$' <<<"$OUT")" "11" "…with the one route: fetch --prune, then commit --no-edit"
git -C "$D" merge --abort 2>/dev/null; rm -rf "$D"
# …while a real back-merge of main, with origin's main holding it, still lands.
D=$(mkrepo_with_origin)
git -C "$D" checkout -q main; echo m > "$D/m"; git -C "$D" add -A; git -C "$D" commit -qm "chore: on main" >/dev/null
git -C "$D" push -q origin main 2>/dev/null || die "could not push main in $D"
git -C "$D" fetch -q origin; git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff main -m merge 2>&1); RC=$?
say "$RC" "0" "…and a back-merge of main that origin holds still lands"
say "$(grep -c 'Back-merge of PR-only branch main' <<<"$OUT")" "1" "…as a back-merge"
rm -rf "$D"
# Under a pattern in another case, a local main forced onto an unstamped commit is
# gated by the note gate.
D=$(mkrepo_with_origin); conf_on "$D" dev 'PR_ONLY_BRANCHES=^MAIN$'; git -C "$D" fetch -q origin
git -C "$D" checkout -q -b feature/z dev; echo z > "$D/z"; git -C "$D" add -A; git -C "$D" commit -qm "feature: z" >/dev/null
git -C "$D" branch -f main feature/z || die "could not point main at feature/z in $D"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff main -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=^MAIN\$: a local main forced off origin/main is refused"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…by the note gate"
rm -rf "$D"
# The two ways in, with prod PR-only so that no branch of the same name is there for a
# case-variant one to collide with on a case-insensitive filesystem. A local PROD at an
# unstamped commit:
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^prod$'
git -C "$D" checkout -q -b feature/p dev; echo p > "$D/p"; git -C "$D" add -A; git -C "$D" commit -qm "feature: p" >/dev/null
git -C "$D" branch PROD || die "could not create PROD in $D"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff PROD -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=^prod\$: a local PROD at an unstamped commit is not a back-merge"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…the note gate refuses it"
rm -rf "$D"
# …and Prod pushed to an origin that has no prod, read from its remote-tracking ref.
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^prod$'
O=$(mktemp -d); git init -q --bare "$O" || die "git init --bare failed in $O"
git -C "$D" remote add origin "$O"
git -C "$D" checkout -q -b feature/p dev; echo p > "$D/p"; git -C "$D" add -A; git -C "$D" commit -qm "feature: p" >/dev/null
git -C "$D" push -q origin feature/p:Prod 2>/dev/null || die "could not push Prod to $O"
git -C "$D" fetch -q origin; git -C "$D" rev-parse -q --verify origin/Prod >/dev/null || die "no origin/Prod in $D"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff origin/Prod -m merge 2>&1); RC=$?
say "$RC" "1" "…nor is origin/Prod"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…the note gate refuses it"
rm -rf "$D" "$O"
# The other exemption: a PR-only branch is not note-gated by the derived set. A
# conflicted merge skips pre-merge-commit, so commit-msg alone judges it; with
# ^DEV$, dev is not exempt from the note gate.
D=$(mkrepo); conf_on "$D" dev 'PR_ONLY_BRANCHES=^DEV$'
git -C "$D" checkout -q -b feature/c dev
echo theirs > "$D/f"; git -C "$D" add -A; git -C "$D" commit -qm "feature: c" >/dev/null
git -C "$D" checkout -q dev; echo ours > "$D/f"; git -C "$D" add -A; git -C "$D" commit -qm "chore: ours" --no-verify >/dev/null
git -C "$D" merge feature/c >/dev/null 2>&1; echo resolved > "$D/f"; git -C "$D" add f
OUT=$(cd "$D" && git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=^DEV\$: a conflicted, unstamped merge into dev is not exempt from the note gate"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…the note gate refuses it"
rm -rf "$D"
PM=$(mktemp -d)
git init -q -b trunk "$PM" || die "git init failed in $PM"
git -C "$PM" config user.email t@t.t; git -C "$PM" config user.name t; git -C "$PM" config merge.ff false
mkdir -p "$PM/.flight-rules"; printf 'PROTECTED_BRANCHES=^(TRUNK|QA)$\nPR_ONLY_BRANCHES=^TRUNK$\nINTEGRATION_BRANCH=trunk\n' > "$PM/.flight-rules/conf"
echo base > "$PM/f.txt"; git -C "$PM" add -A; git -C "$PM" commit -qm "chore: base"
for b in qa feature/real; do
  git -C "$PM" checkout -qb "$b" trunk; echo "$b" > "$PM/${b//\//_}.txt"; git -C "$PM" add -A
  git -C "$PM" commit -qm "chore: on $b"
done
git -C "$PM" checkout -q trunk
mkdir -p "$PM/.flight-rules/hooks"; cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$PM/.flight-rules/hooks/"; chmod +x "$PM"/.flight-rules/hooks/*; git -C "$PM" config core.hooksPath "$PM/.flight-rules/hooks"
for b in qa feature/real; do git -C "$PM" merge --no-verify --no-edit "$b" >/dev/null 2>&1; done
say "$(grep -cE "git branch -d '?qa'?( |$)" "$PM/.claude/post-merge-note.md" 2>/dev/null)" "0" "post-merge with PROTECTED_BRANCHES=^(TRUNK|QA)\$: qa is not offered for deletion"
say "$(grep -cE "git branch -d feature/real( |$)" "$PM/.claude/post-merge-note.md" 2>/dev/null)" "1" "…while a merged feature branch is"
rm -rf "$PM"

echo "A trailing comment in the conf does not turn a gate off (#103 review):"
# pre-merge-commit and pre-rebase kept it as part of the pattern, which then matched no
# branch, so a local merge into main landed in a repo with no origin.
D=$(mkrepo); conf_on "$D" main 'PR_ONLY_BRANCHES=^main$   # only main'; feature "$D" feature/k main
git -C "$D" checkout -q main
OUT=$(cd "$D" && git merge --no-ff feature/k -m merge 2>&1); RC=$?
say "$RC" "1" "PR_ONLY_BRANCHES=^main\$ with a comment: a local merge into main is refused"
say "$(grep -c 'main IS PR-ONLY — LOCAL MERGE BLOCKED' <<<"$OUT")" "1" "…by the PR-only box"
git -C "$D" merge --abort 2>/dev/null
echo m > "$D/m"; git -C "$D" add -A; git -C "$D" commit -qm "chore: on main" --no-verify >/dev/null || die "could not commit on main"
OUT=$(cd "$D" && git rebase feature/k 2>&1); RC=$?
say "$RC" "1" "…and a rebase of main"
say "$(grep -c 'main IS PR-ONLY — REBASE BLOCKED' <<<"$OUT")" "1" "…by the PR-only box"
git -C "$D" rebase --abort 2>/dev/null
rm -rf "$D"

echo "post-merge names what still runs from a worktree it lists for removal (#109):"
# A server, database or watcher a check started in a worktree outlived the branch, and
# nothing said so (AppliHawk, 2026-10-24). Listed, never stopped. Each fixture process
# is a sleep: one whose working directory is the worktree, one whose command line
# names another, one in a worktree whose name extends the first's (not a match), one
# whose command line names a path that only ends with a worktree's (not a match), and
# one naming a worktree after `=`. The EXIT trap stops them if the run is cut short.
# S6 and S7 hold a made-up secret in their command line, as an argument and as the
# program's own argv[0]: the note names each by its program, never its arguments (a
# status-line script's access token in a curl header was printed, 2026-12-06).
S1=""; S2=""; S3=""; S4=""; S5=""; S6=""; S7=""
trap 'kill ${S1:-} ${S2:-} ${S3:-} ${S4:-} ${S5:-} ${S6:-} ${S7:-} 2>/dev/null' EXIT
PB=$(tmpd); PR="$PB/repo"
git init -q -b trunk "$PR" || die "git init failed in $PR"
git -C "$PR" config user.email t@t.t; git -C "$PR" config user.name t; git -C "$PR" config merge.ff false
mkdir -p "$PR/.flight-rules"; printf 'PROTECTED_BRANCHES=^trunk$\nPR_ONLY_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$PR/.flight-rules/conf"
echo base > "$PR/f.txt"; git -C "$PR" add -A; git -C "$PR" commit -qm "chore: base"
for b in fix/srv fix/db fix/quiet fix/last; do
  git -C "$PR" branch "$b" trunk && git -C "$PR" worktree add -q "$PB/wt-${b#fix/}" "$b" || die "could not add a worktree for $b"
  echo "$b" > "$PB/wt-${b#fix/}/${b#fix/}.txt"; git -C "$PB/wt-${b#fix/}" add -A; git -C "$PB/wt-${b#fix/}" commit -qm "chore: $b" || die "could not commit on $b"
done
git -C "$PR" branch fix/srvx trunk && git -C "$PR" worktree add -q "$PB/wt-srvx" fix/srvx || die "could not add wt-srvx"
mkdir -p "$PR/.flight-rules/hooks"; cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$PR/.flight-rules/hooks/"
chmod +x "$PR"/.flight-rules/hooks/*; git -C "$PR" config core.hooksPath "$PR/.flight-rules/hooks"
(cd "$PB/wt-srv" && exec sleep 3001) & S1=$!
(cd / && exec -a "dbserver -D $PB/wt-db/data" sleep 3002) & S2=$!
(cd "$PB/wt-srvx" && exec sleep 3003) & S3=$!
(cd / && exec -a "tool /mnt$PB/wt-quiet/data" sleep 3004) & S4=$!
(cd / && exec -a "pg --data=$PB/wt-last/pg" sleep 3005) & S5=$!
MARK="not-a-secret-$$-$RANDOM"
# A read from a FIFO opened read-write blocks with no child to outlive the test.
mkfifo "$PB/never" || die "could not make a FIFO"
(cd "$PB/wt-last" && exec sh -c 'read x' sh "$MARK" <>"$PB/never") & S6=$!
(cd "$PB/wt-last" && exec -a "$MARK" sleep 3007) & S7=$!
sleep 1
# A docker that answers with nothing, so the machine's own Docker — down, or holding
# containers — cannot change the result.
mkdir -p "$PB/nod"; printf '#!/bin/sh\nexit 0\n' > "$PB/nod/docker"; chmod +x "$PB/nod/docker"
for b in fix/srv fix/db fix/quiet; do PATH="$PB/nod:$PATH" git -C "$PR" merge --no-verify --no-edit "$b" >/dev/null 2>&1; done
OUT=$(PATH="$PB/nod:$PATH" git -C "$PR" merge --no-verify --no-edit fix/last 2>&1); RC=$?
PNOTE="$PR/.claude/post-merge-note.md"
# section <branch>: the note's lines for that worktree, Branch: line to its remove line.
section() { awk -v b="Branch: $1 " 'index($0, b) {p=1} p; p && /git worktree remove/ {exit}' "$PNOTE"; }
# top: the worktree section's head, above the first worktree — where a tool failure goes.
top() { awk '/^### ⚠ Worktrees still present/ {p=1; next} p && /^  Branch: / {exit} p' "$PNOTE"; }
say "$RC" "0" "the merge lands"
say "$(grep -c 'Branch: fix/srv ' "$PNOTE" 2>/dev/null)" "1" "…and the note lists wt-srv for removal"
say "$(section fix/srv | grep -c "pid $S1, up ")" "1" "a process working in the worktree is named under it"
say "$(section fix/srv | grep -c 'Still running from it')" "1" "…with what to do about it"
say "$(section fix/srv | grep -c 'ask before stopping anything you did not start')" "1" "…and to ask before stopping what you did not start"
say "$(section fix/srv | grep -c "pid $S3,")" "0" "…and not one in wt-srvx, whose name only extends it"
say "$(section fix/db | grep -cx "    pid $S2, up [0-9:-]*: sleep")" "1" "a process whose command line names the worktree is named under it, by its program"
say "$(section fix/last | grep -cx "    pid $S5, up [0-9:-]*: sleep")" "1" "…so is one naming it after ="
say "$(section fix/last | grep -cxE "    pid $S6, up [0-9:-]+: (sh|bash|dash)")" "1" "a process whose arguments hold a secret is named by its program"
say "$(section fix/last | grep -cx "    pid $S7, up [0-9:-]*: sleep")" "1" "…so is one whose argv[0] holds it, by the program it runs"
say "$(cat "$PNOTE" - <<<"$OUT" | grep -cF "$MARK")" "0" "…and neither's arguments are printed or written"
say "$(grep -c 'dbserver\|pg --data' "$PNOTE")" "0" "…nor any other command line"
say "$(section fix/quiet | grep -c 'Branch: fix/quiet ')" "1" "a worktree with nothing running is listed"
say "$(section fix/quiet | grep -c 'Still running')" "0" "…with nothing said about processes"
say "$(grep -c "pid $S4" "$PNOTE")" "0" "…nor about one naming /mnt<its path>, a different directory"
say "$(grep -c "Branch: fix/last " <<<"$OUT")" "1" "the merged branch's worktree is printed at merge time, not only written"
say "$(grep -c "pid $S5, up " <<<"$OUT")" "1" "…what still runs from it included"
say "$(grep -c "Branch: fix/srv " <<<"$OUT")" "0" "…an earlier merge's worktree is not printed again (hooks review H21)"
say "$(grep -cE "Earlier merges left [0-9]+ worktree\(s\)" <<<"$OUT")" "1" "…only counted"
say "$(kill -0 "$S1" "$S2" 2>/dev/null && echo alive)" "alive" "nothing is stopped by the hook"

# The hook again on the same merge, with stand-ins on PATH. A stand-in ps or lsof logs
# each call and runs the real one; the docker stand-in prints what each case needs.
PSB=$(command -v ps); LSB=$(command -v lsof || true)
shims() {   # shims <dir> <ps: log|fail> <docker: list|fail|hang|empty>
  mkdir -p "$1"
  case "$2" in
    log)  printf '#!/bin/sh\necho x >> %q/ps.log\nexec %q "$@"\n' "$1" "$PSB" > "$1/ps" ;;
    fail) printf '#!/bin/sh\nexit 127\n' > "$1/ps" ;;
  esac
  [ -n "$LSB" ] && printf '#!/bin/sh\necho x >> %q/lsof.log\nexec %q "$@"\n' "$1" "$LSB" > "$1/lsof"
  case "$3" in
    list)  { printf '#!/bin/sh\necho x >> %q/docker.log\n' "$1"
             printf 'printf "c1\\t%s\\tsrv-web-1\\tUp 2 hours\\n"\n' "$PB/wt-srv"
             printf 'printf "c4\\t%s\\tother-1\\tUp 1 hour\\n"\n' "/mnt$PB/wt-srv"
             printf 'case " $* " in *" -a "*) printf "c2\\t%s\\tsrv-db-1\\tExited (0) 3 days ago\\n"; printf "c3\\t%s\\tsrvx-1\\tExited (1) 2 days ago\\n";; esac\n' "$PB/wt-srv/sub" "$PB/wt-srvx"
           } > "$1/docker" ;;
    fail)  printf '#!/bin/sh\necho "Cannot connect to the Docker daemon at unix:///x.sock" >&2\nexit 1\n' > "$1/docker" ;;
    hang)  printf '#!/bin/sh\nexec sleep 60\n' > "$1/docker" ;;
    empty) printf '#!/bin/sh\nexit 0\n' > "$1/docker" ;;
  esac
  chmod +x "$1"/*
}
rerun() { (cd "$PR" && PATH="$1:$PATH" "$PR/.flight-rules/hooks/post-merge" 0 2>&1); }

shims "$PB/a" log list; OUT=$(rerun "$PB/a"); RC=$?
say "$RC" "0" "with Compose containers: the hook still exits 0"
say "$(section fix/srv | grep -c "container c1 (srv-web-1), 'Up 2 hours'")" "1" "a running container started from the worktree is named under it"
say "$(section fix/srv | grep -c "container c2 (srv-db-1), 'Exited")" "1" "…so is a stopped one under it (ps -a: old containers take disk space)"
say "$(section fix/srv | grep -c 'container c3')" "0" "…not one from wt-srvx, whose name only extends it"
say "$(section fix/srvx | grep -c 'container c3 (srvx-1)')" "1" "…which is named under wt-srvx, its own"
say "$(grep -c 'container c4' "$PNOTE")" "0" "…nor one from /mnt<its path>"
say "$(section fix/quiet | grep -c 'container')" "0" "…and none under a worktree with none"
say "$(wc -l < "$PB/a/ps.log" | tr -d ' ')" "2" "ps runs twice per merge (command lines, program names), not once per worktree"
say "$(wc -l < "$PB/a/docker.log" | tr -d ' ')" "1" "…docker too"
if [ ! -r /proc/self/cwd ] && [ -n "$LSB" ]; then
  say "$(wc -l < "$PB/a/lsof.log" | tr -d ' ')" "1" "…lsof too"
fi

shims "$PB/b" fail empty; OUT=$(rerun "$PB/b"); RC=$?
say "$RC" "0" "with ps failing: the hook still exits 0"
if [ -r /proc/self/cmdline ]; then
  # Quoted, as every command line in the note is since 6b1200b: this case runs only on
  # Linux, and expected the unquoted form until Ubuntu CI first ran it (2026-10-26).
  say "$(section fix/srv | grep -cxF "    pid $S1, up ?: sleep")" "1" "…and the processes come from /proc instead, named by program"
  say "$(grep -c 'could not list processes' "$PNOTE")" "0" "…with nothing to report about ps"
else
  say "$(top | grep -c 'could not list processes (ps exited 127)')" "1" "…and the note says so, not 'nothing running'"
  say "$(grep -c 'could not list processes (ps exited 127)' <<<"$OUT")" "1" "…and so does what the merge prints"
  say "$(section fix/srv | grep -c "pid $S1 (command not known: ps failed)")" "1" "…still naming what works in the worktree, from lsof"
fi

shims "$PB/c" log fail; OUT=$(rerun "$PB/c"); RC=$?
say "$RC" "0" "with docker failing: the hook still exits 0"
say "$(top | grep -c "could not list containers (docker exited 1: 'Cannot connect to the Docker daemon")" "1" "…and the note says so, not 'no containers'"
say "$(section fix/srv | grep -c "pid $S1, up ")" "1" "…with the processes still listed"
say "$(grep -c 'could not list containers' "$PNOTE")" "1" "…once, above the worktrees, not under each of them"
say "$(section fix/quiet | grep -c 'Still running')" "0" "…where it is not mistaken for something still running"

shims "$PB/d" log hang; T0=$SECONDS; OUT=$(rerun "$PB/d"); RC=$?; T1=$SECONDS
say "$RC" "0" "with docker hanging: the hook still exits 0"
say "$(top | grep -c 'could not list containers (docker ps gave no answer in 3s)')" "1" "…and says it was cut short"
say "$([ $((T1 - T0)) -lt 15 ] && echo bounded)" "bounded" "…well short of the 60s the stand-in sleeps"

# No docker on PATH at all: a PATH of links to the tools the hook needs, docker left out.
NB="$PB/nodocker"; mkdir -p "$NB"
for t in bash sh env git awk sed grep tr head tail wc cut cat mktemp sleep readlink dirname basename find rm mkdir ps lsof; do
  _p=$(command -v "$t") && ln -s "$_p" "$NB/$t"
done
[ -x "$NB/git" ] && [ -x "$NB/bash" ] || die "could not build a PATH without docker"
OUT=$(cd "$PR" && PATH="$NB" "$PR/.flight-rules/hooks/post-merge" 0 2>&1); RC=$?
say "$RC" "0" "with no docker installed: the hook exits 0"
say "$(grep -c -e '^    container ' -e 'docker exited' "$PNOTE")" "0" "…and says nothing about containers"
say "$(section fix/srv | grep -c "pid $S1, up ")" "1" "…while still listing the processes"
kill "$S1" "$S2" "$S3" "$S4" "$S5" "$S6" "$S7" 2>/dev/null; wait "$S1" "$S2" "$S3" "$S4" "$S5" "$S6" "$S7" 2>/dev/null
trap - EXIT
rm -rf "$PB"

echo "post-merge prints its note only when there is something to do, and at most 40 lines (#109):"
# A `git pull` runs post-merge too; with nothing stale and nothing to delete it stays
# one line, and reads no process list.
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
git -C "$QQ" checkout -qb fix/a && echo a > "$QQ/a" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "chore: a" && git -C "$QQ" checkout -q trunk || die "could not build fix/a"
git -C "$QQ" merge --no-edit fix/a >/dev/null 2>&1 && git -C "$QQ" branch -qd fix/a || die "could not merge and delete fix/a"
mkdir -p "$PQ/s"; printf '#!/bin/sh\necho x >> %q/ps.log\nexec %q "$@"\n' "$PQ/s" "$(command -v ps)" > "$PQ/s/ps"; chmod +x "$PQ/s/ps"
OUT=$(cd "$QQ" && PATH="$PQ/s:$PATH" .flight-rules/hooks/post-merge 0 2>&1); RC=$?
say "$RC" "0" "nothing to do: the hook exits 0"
say "$(grep -c . <<<"$OUT")" "0" "…and prints nothing at all (MISSION.md principle 5)"
say "$([ -f "$QQ/.claude/post-merge-note.md" ] && echo written)" "written" "…while the note is still written"
say "$([ -f "$PQ/s/ps.log" ] && echo ran || echo not-run)" "not-run" "…and reading no process list"
for i in $(seq 1 50); do git -C "$QQ" branch "old/b$i" trunk; done
OUT=$(cd "$QQ" && .flight-rules/hooks/post-merge 0 2>&1); RC=$?
say "$RC" "0" "fifty merged branches: the hook exits 0"
say "$(grep -c "git branch -d old/b" "$QQ/.claude/post-merge-note.md")" "50" "…the note file has every one"
say "$(grep -c "git branch -d old/b" <<<"$OUT")" "0" "…none printed: they were not this merge's (hooks review H21)"
say "$(grep -c "Earlier merges left 0 worktree(s) and 50 branch(es) to clean up — listed in .claude/post-merge-note.md" <<<"$OUT")" "1" "…one line counts them and says where they are"
rm -rf "$PQ"

echo "The note is not left as an untracked file (hooks review H20):"
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
for b in fix/a fix/b; do
  git -C "$QQ" checkout -qb "$b" trunk && echo "$b" > "$QQ/${b#fix/}" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "chore: $b" \
    && git -C "$QQ" checkout -q trunk && git -C "$QQ" merge -q --no-edit "$b" >/dev/null 2>&1 || die "could not merge $b"
done
say "$([ -f "$QQ/.claude/post-merge-note.md" ] && echo written)" "written" "the note is written"
say "$(git -C "$QQ" status --porcelain | grep -c '\.claude')" "0" "…and git status does not show it as untracked"
say "$(grep -cxF '/.claude/post-merge-note.md' "$QQ/.git/info/exclude")" "1" "…excluded in this clone, once, after two merges"
say "$(git -C "$QQ" status --porcelain | grep -c .)" "0" "…and nothing else is changed in the tree"
rm -rf "$PQ"
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
printf '.claude/\n' > "$QQ/.gitignore"; echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
EXB=$(cksum < "$QQ/.git/info/exclude")
git -C "$QQ" checkout -qb fix/a trunk && echo a > "$QQ/a" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "chore: a" \
  && git -C "$QQ" checkout -q trunk && git -C "$QQ" merge -q --no-edit fix/a >/dev/null 2>&1 || die "could not merge fix/a"
say "$(cksum < "$QQ/.git/info/exclude")" "$EXB" "a project that already ignores it: info/exclude is not touched"
rm -rf "$PQ"
# An info/exclude whose last line has no newline: the rule goes on a line of its own.
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
mkdir -p "$QQ/.git/info"; printf '*.log' > "$QQ/.git/info/exclude"
git -C "$QQ" checkout -qb fix/a trunk && echo a > "$QQ/a" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "chore: a" \
  && git -C "$QQ" checkout -q trunk && git -C "$QQ" merge -q --no-edit fix/a >/dev/null 2>&1 || die "could not merge fix/a"
say "$(grep -cxF '*.log' "$QQ/.git/info/exclude")" "1" "an exclude file with no final newline: its last rule is kept whole"
say "$(git -C "$QQ" status --porcelain | grep -c '\.claude')" "0" "…and the note is still not untracked"
rm -rf "$PQ"

echo "A back-merge of a released branch not called main prints nothing (mission review G2):"
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^(trunk|production)$\nINTEGRATION_BRANCH=trunk\nNOTE_GATED_BRANCHES=off\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
git -C "$QQ" branch old/x trunk && git -C "$QQ" checkout -qb production trunk && echo p > "$QQ/p" && git -C "$QQ" add -A \
  && git -C "$QQ" commit -qm "fix: hotfix on production" && git -C "$QQ" checkout -q trunk || die "could not build production"
OUT=$(cd "$QQ" && git merge --no-edit production 2>&1); RC=$?
say "$RC" "0" "a back-merge of production into trunk lands"
# Everything post-merge prints starts with one of these; git's own merge lines do not.
say "$(grep -c -e '^## ' -e '^### ' -e '^Earlier merges' -e 'post-merge:' <<<"$OUT")" "0" "…and post-merge prints nothing for it, as for main"
rm -rf "$PQ"

echo "A main the project does not protect is a branch like any other (hook sweep, 2026-11-01):"
# A back-merge is the tip of a protected branch. post-merge also took main's tip for one
# by name, so a project whose PROTECTED_BRANCHES leaves main out was told nothing after
# merging it; the protected-branch check alone decides now. Not protected means neither
# list names it: a main left PR-only by default is protected (#128, below).
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nPR_ONLY_BRANCHES=off\nINTEGRATION_BRANCH=trunk\nNOTE_GATED_BRANCHES=off\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
git -C "$QQ" checkout -qb main trunk && echo m > "$QQ/m" && git -C "$QQ" add -A \
  && git -C "$QQ" commit -qm "feature: on main" && git -C "$QQ" checkout -q trunk || die "could not build main"
OUT=$(cd "$QQ" && git merge --no-edit main 2>&1); RC=$?
say "$RC" "0" "PROTECTED_BRANCHES=^trunk\$: merging main into trunk lands"
# The hook ran, either way: its note lists main.
say "$(grep -cxF '  git branch -d main' "$QQ/.claude/post-merge-note.md" 2>/dev/null)" "1" "…post-merge ran and its note lists main"
say "$(grep -cxF '## Post-merge to trunk: main' <<<"$OUT")$(grep -cxF '  git branch -d main' <<<"$OUT")" "11" "…and it prints the cleanup lines, as for any merge"
rm -rf "$PQ"

echo "A pull of the integration branch's own upstream prints nothing, fast-forward or merge (fix review):"
PQ=$(tmpd); U="$PQ/up"
git init -q -b trunk "$U" && git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m one || die "could not build the upstream"
git clone -q "$U" "$PQ/r" 2>/dev/null || die "could not clone"; QQ="$PQ/r"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\nNOTE_GATED_BRANCHES=off\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
git -C "$QQ" branch old/x trunk || die "could not leave an earlier merged branch"
# A fast-forward over a plain commit: no merge commit, so not a feature merge (hooks
# review H21). Paired with the note it writes, so a hook that never ran cannot pass.
git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m plain || die "could not advance the upstream"
OUT=$(cd "$QQ" && git pull -q --ff-only 2>&1); RC=$?
say "$RC$(grep -c -e 'Earlier merges left' -e 'Post-merge to' -e 'cleanup note written' <<<"$OUT")$([ -f "$QQ/.claude/post-merge-note.md" ] && echo ran)" "00ran" "a fast-forward pull lands, and post-merge runs and prints nothing"
git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m two || die "could not advance the upstream"
OUT=$(cd "$QQ" && git pull --no-rebase --no-edit 2>&1); RC=$?
say "$RC" "0" "a pull that merges the upstream: it lands"
say "$(git -C "$QQ" rev-parse -q --verify HEAD^2 >/dev/null && echo merge)" "merge" "…as a merge commit"
say "$(grep -c -e 'Earlier merges left' -e 'Post-merge to' -e 'cleanup note written' <<<"$OUT")" "0" "…and post-merge prints nothing for it"
# git ignores post-merge's exit status and this path writes no note to pair with, so a
# hook that died passed the line above: run it again by hand, where its status shows.
OUT=$(cd "$QQ" && .flight-rules/hooks/post-merge 0 2>&1); RC=$?
say "$RC$(grep -c . <<<"$OUT")" "00" "…and, run by hand on that merge, it exits 0 having printed nothing"
# A sync merge of the integration branch into a feature branch is no merge into it.
git -C "$QQ" checkout -q -b fix/s HEAD~1 && git -C "$QQ" commit -q --allow-empty -m s || die "could not build fix/s"
OUT=$(cd "$QQ" && git merge --no-edit trunk 2>&1); RC=$?
say "$RC$(grep -c -e 'Earlier merges left' -e 'Post-merge to' -e 'cleanup note written' <<<"$OUT")" "00" "a merge of trunk into fix/s lands, and post-merge prints nothing for it"
OUT=$(cd "$QQ" && .flight-rules/hooks/post-merge 0 2>&1); RC=$?
say "$RC$(grep -c . <<<"$OUT")" "00" "…and, run by hand on that merge, it exits 0 having printed nothing"
rm -rf "$PQ"

echo "A pull that only catches up is named, with the pull that works (hooks review H1, 2026-10-28):"
# merge.ff=false makes a plain `git pull` that only catches up a merge commit, and the
# gate refused it with a route for a merge. pull.ff is not the fix: it lets `git pull
# origin <any branch>` fast-forward past the gate (probed 2026-10-29) — so the gate still
# refuses, and says what happened. A pull of any other branch keeps the normal box.
PU=$(tmpd); U="$PU/up"
git init -q -b main "$U" && git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m one \
  && git -C "$U" branch dev || die "could not build the upstream"
git clone -q "$U" "$PU/r" 2>/dev/null || die "could not clone the upstream"
R="$PU/r"; git -C "$R" config user.email t@t.t; git -C "$R" config user.name t
mkdir -p "$R/.flight-rules/hooks"; cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$R/.flight-rules/hooks/" || die "could not copy the hooks"
chmod +x "$R"/.flight-rules/hooks/*; git -C "$R" config core.hooksPath "$R/.flight-rules/hooks"; git -C "$R" config merge.ff false
git -C "$R" checkout -q -b dev origin/dev || die "no dev in the clone"
for b in main dev; do git -C "$U" checkout -q "$b" && git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m "$b two" || die "could not advance $b"; done
for b in main dev; do
  git -C "$R" checkout -q "$b"
  OUT=$(cd "$R" && git pull 2>&1); RC=$?
  say "$RC" "1" "$b, a plain pull that only catches up: still refused"
  say "$(grep -c "only catches up with" <<<"$OUT")" "1" "…named as a merge that only catches up"
  say "$(grep -c "origin/$b; merge.ff=false made it a merge commit" <<<"$OUT")" "1" "…with origin/$b named"
  say "$(grep -c '  git pull --ff-only  ' <<<"$OUT")" "1" "…and the pull that works"
  say "$(grep -c -e 'gh pr create' -e 'Run /pre-merge-check' <<<"$OUT")" "0" "…not the route for a merge"
  [ "$b" = dev ] && say "$(grep -c 'A CATCH-UP PULL MADE A MERGE COMMIT' <<<"$OUT")$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "10" "…titled a catch-up, not a request for a check (0.28.0 release review)"
  git -C "$R" merge --abort 2>/dev/null
  (cd "$R" && git pull -q --ff-only 2>/dev/null); say "$(git -C "$R" rev-parse HEAD)" "$(git -C "$R" rev-parse "origin/$b")" "…and taking that route lands it"
done
git -C "$R" checkout -q -b fix/x dev && git -C "$R" commit -q --allow-empty -m "fix: x" && git -C "$R" checkout -q dev || die "could not build fix/x"
OUT=$(cd "$R" && git pull . fix/x 2>&1); RC=$?
say "$RC" "1" "dev, a pull of another branch: refused by the note gate"
say "$(grep -c 'only catches up' <<<"$OUT")" "0" "…not named a catch-up"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…the note gate's box"
git -C "$R" merge --abort 2>/dev/null
git -C "$R" checkout -q main
# --no-rebase: main and fix/x have diverged, and git asks how to reconcile before any hook.
OUT=$(cd "$R" && git pull --no-rebase . fix/x 2>&1); RC=$?
say "$RC" "1" "main, a pull of another branch: refused as a local merge"
say "$(grep -c 'only catches up' <<<"$OUT")" "0" "…not named a catch-up"
say "$(grep -c 'gh pr create' <<<"$OUT")" "1" "…with the pull-request route"
git -C "$R" merge --abort 2>/dev/null

echo "The note gate prints a route a person can take without an assistant (hooks review H3):"
# The only route printed was /pre-merge-check, a slash command (MISSION.md principle 5).
git -C "$R" checkout -q dev
OUT=$(cd "$R" && git merge --no-edit fix/x 2>&1)
say "$(grep -c 'Working without an assistant' <<<"$OUT")" "1" "unstamped merge: the box speaks to the developer working alone"
say "$(grep -c 'hooks/README.md → commit-msg' <<<"$OUT")" "1" "…pointing at the command"
say "$(grep -c "(flight-rules'" <<<"$OUT")" "1" "…in flight-rules' README, which a copy-in project does not have (0.28.0 release review)"
say "$(grep -c -e 'git notes' -e "$(git -C "$R" rev-parse --short fix/x)" <<<"$OUT")" "0" "…not printing it ready to paste: an assistant reads the box"
say "$(grep -c 'An assistant runs' <<<"$OUT")" "1" "…and says an assistant does not take it"
# The README's command, run as a person would — over a bare note, as every branch stamped
# before notes carried their evidence holds one: without -f it failed there (fix review, N-D1).
git -C "$R" notes --ref=pre-merge-check add -m "passed: 2026-10-01T00:00:00Z branch:fix/x" fix/x || die "could not write the old note"
git -C "$R" notes --ref=pre-merge-check add -f -m "passed: 2026-10-31T00:00:00Z tree:$(git -C "$R" rev-parse 'fix/x^{tree}')" \
  -m 'ran: the tests, by hand' fix/x || die "could not write the note"
(cd "$R" && FLIGHT_RULES_MERGE_AUTHORISED=1 git commit -q --no-edit >/dev/null 2>&1); RC=$?
say "$RC" "0" "…and the route it prints finishes the merge"
say "$(git -C "$R" rev-parse dev^2)" "$(git -C "$R" rev-parse fix/x)" "…with fix/x merged into dev"
rm -rf "$PU"

echo "pre-rebase refuses every protected branch, not only PR-only ones (#118):"
# The agent guard refused a rebase of dev; this hook refused only main's, so one a
# person typed was refused by nothing. Crossed: branch × where the pattern comes from ×
# its case.
# rb <conf or ''> <branch> [VAR=value]: <branch> with a commit of its own and main one
# ahead, so the rebase has work to do; then `git rebase main` on it. Sets OUT and RC.
rb() {
  local d; d=$(mkrepo)
  [ -n "$1" ] && conf_on "$d" main "$1"
  git -C "$d" checkout -q -B "$2" main || die "could not make $2"
  echo own > "$d/own"; git -C "$d" add -A; git -C "$d" commit -qm "chore: own" --no-verify >/dev/null || die "could not commit on $2"
  git -C "$d" checkout -q main; echo m > "$d/m"; git -C "$d" add -A
  git -C "$d" commit -qm "chore: m" --no-verify >/dev/null || die "could not move main"
  git -C "$d" checkout -q "$2" || die "could not return to $2"
  OUT=$(cd "$d" && env ${3:+"$3"} git rebase main 2>&1); RC=$?
  git -C "$d" rebase --abort 2>/dev/null; rm -rf "$d"
}
for b in dev staging release/2; do
  rb '' "$b"; say "$RC" "1" "default list: a rebase of $b is refused"
done
rb '' dev
say "$(grep -c 'dev IS PROTECTED — REBASE BLOCKED' <<<"$OUT")" "1" "…by the protected box, not the PR-only one"
say "$(grep -c 'git pull --no-rebase' <<<"$OUT")" "1" "…which prints the merge that keeps its history"
rb '' feature/r;                                     say "$RC" "0" "default list: a feature branch rebases"
rb 'PROTECTED_BRANCHES=^(main|dev)$' dev;            say "$RC" "1" "conf ^(main|dev)\$: dev is refused"
rb 'PROTECTED_BRANCHES=^(main|dev)$' staging;        say "$RC" "0" "…and staging, which it leaves out, rebases"
rb 'PROTECTED_BRANCHES=^(MAIN|DEV)$' dev;            say "$RC" "1" "conf in another case: dev is still refused"
rb 'PROTECTED_BRANCHES=off' dev;                     say "$RC" "0" "PROTECTED_BRANCHES=off: dev rebases"
rb 'PROTECTED_BRANCHES=off' feature/offline;         say "$RC" "0" "…and off is no pattern: feature/offline rebases"
rb '' dev 'FLIGHT_RULES_PROTECTED_BRANCHES=^nothing$'; say "$RC" "0" "the environment wins over the default"
# `none` is `off`, as every other layer reads it (0.28.0 release review): read as a
# pattern, it refused fix/none-default.
rb 'PROTECTED_BRANCHES=none' dev;                    say "$RC" "0" "PROTECTED_BRANCHES=none: dev rebases"
rb 'PROTECTED_BRANCHES=none' fix/none-default;       say "$RC" "0" "…and none is no pattern: fix/none-default rebases"
rb '' fix/none-default 'FLIGHT_RULES_PROTECTED_BRANCHES=none'; say "$RC" "0" "…nor in the environment"
for a in refs/heads/dev heads/dev; do
  d=$(mkrepo); git -C "$d" checkout -q dev; echo own > "$d/own"; git -C "$d" add -A
  git -C "$d" commit -qm "chore: own" --no-verify >/dev/null || die "could not commit on dev"
  git -C "$d" checkout -q main; echo m > "$d/m"; git -C "$d" add -A
  git -C "$d" commit -qm "chore: m" --no-verify >/dev/null || die "could not move main"
  OUT=$(cd "$d" && git rebase main "$a" 2>&1); RC=$?
  say "$RC$(grep -c 'dev IS PROTECTED' <<<"$OUT")" "11" "git rebase main $a, from main: refused as dev"
  git -C "$d" rebase --abort 2>/dev/null; rm -rf "$d"
done
rb 'PROTECTED_BRANCHES=^(dev' feature/r;             say "$RC" "1" "a PROTECTED_BRANCHES that does not compile refuses every rebase"
say "$(grep -c 'PROTECTED_BRANCHES DOES NOT COMPILE — REBASE BLOCKED' <<<"$OUT")" "1" "…by the broken-pattern box"
say "$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "1" "…which prints the command that goes ahead (W4)"
say "$(grep -c 'invalid regular expression' <<<"$OUT")" "0" "…and no warning of bash's own before it (bash 5.3)"

echo "pull.rebase=true: a dev that is only behind still pulls; one with commits of its own is refused (#118):"
PQ=$(tmpd); U="$PQ/up"
git init -q -b dev "$U" && git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m one || die "could not build the upstream"
git clone -q "$U" "$PQ/r" 2>/dev/null || die "could not clone"; R="$PQ/r"
git -C "$R" config user.email t@t.t; git -C "$R" config user.name t
mkdir -p "$R/.flight-rules/hooks"; cp "$H/pre-rebase" "$H/flight-rules-chain.sh" "$R/.flight-rules/hooks/" && chmod +x "$R/.flight-rules/hooks/pre-rebase" || die "could not copy pre-rebase"
git -C "$R" config core.hooksPath "$R/.flight-rules/hooks"
git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m two || die "could not advance the upstream"
OUT=$(cd "$R" && git -c pull.rebase=true pull -q 2>&1); RC=$?
say "$RC" "0" "only behind: the pull fast-forwards and pre-rebase never runs"
say "$(git -C "$R" rev-parse HEAD)" "$(git -C "$U" rev-parse HEAD)" "…and dev is caught up"
git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m three || die "could not advance the upstream"
git -C "$R" commit -q --allow-empty -m "chore: own" || die "could not commit in the clone"
OUT=$(cd "$R" && git -c pull.rebase=true pull -q 2>&1); RC=$?
say "$RC" "1" "commits of its own: the rebasing pull is refused"
say "$(grep -c 'dev IS PROTECTED — REBASE BLOCKED' <<<"$OUT")" "1" "…by the protected box"
rm -rf "$PQ"

echo "A diverged dev merges its own upstream without a note; nothing else does (0.28.0 release review):"
# Local merges not pushed yet, and origin/dev moved on: pre-rebase refuses the rebasing
# pull and prints `git pull --no-rebase`, which the note gate then refused with a route
# that did not fit. What it brings is already on the shared branch.
PU=$(tmpd); U="$PU/up"
git init -q -b main "$U" && git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m one \
  && git -C "$U" branch dev && git -C "$U" branch other || die "could not build the upstream"
git clone -q "$U" "$PU/r" 2>/dev/null || die "could not clone the upstream"
R="$PU/r"; git -C "$R" config user.email t@t.t; git -C "$R" config user.name t
mkdir -p "$R/.flight-rules/hooks"; cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$R/.flight-rules/hooks/" || die "could not copy the hooks"
chmod +x "$R"/.flight-rules/hooks/*; git -C "$R" config core.hooksPath "$R/.flight-rules/hooks"; git -C "$R" config merge.ff false
git -C "$R" checkout -q -b dev origin/dev || die "no dev in the clone"
feature "$R" fix/x dev; git -C "$R" checkout -q dev
(cd "$R" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --no-edit fix/x >/dev/null 2>&1) || die "could not merge fix/x into dev"
git -C "$U" checkout -q dev || die "no dev upstream"
for m in two three; do git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m "dev $m" || die "could not advance dev"; done
OUT=$(cd "$R" && git -c pull.rebase=true pull -q 2>&1); RC=$?
say "$RC" "1" "the rebasing pull is refused"
say "$(grep -c 'git pull --no-rebase' <<<"$OUT")" "1" "…with git pull --no-rebase as the route"
say "$(grep -c 'pre-merge-check note' <<<"$OUT")" "0" "…and no warning of a note it would need"
OUT=$(cd "$R" && git merge --no-edit origin/dev~1 2>&1); RC=$?
say "$RC" "1" "a merge of an older origin/dev commit: refused by the note gate"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…with its box"
git -C "$R" merge --abort 2>/dev/null
# origin/dev's tip stamped: it lacks dev's local merge, so a "lacks dev's tip" warning
# placed ahead of this exemption would show here (/dg of a9adda9, V6).
git -C "$R" fetch -q origin && stamp "$R" origin/dev dev >/dev/null 2>&1 || die "could not stamp origin/dev"
OUT=$(cd "$R" && git pull --no-rebase --no-edit 2>&1); RC=$?
say "$RC" "0" "the printed route, git pull --no-rebase, lands"
say "$(git -C "$R" rev-parse -q --verify HEAD^2)" "$(git -C "$R" rev-parse origin/dev)" "…merging origin/dev's tip"
say "$(grep -c "own upstream, origin/dev" <<<"$OUT")" "1" "…named as dev's own upstream"
say "$(grep -c 'lacks' <<<"$OUT")" "0" "…and, its tip stamped and lacking dev's merge, not warned of as behind"
git -C "$U" checkout -q other && git -C "$U" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m "other two" || die "could not advance other"
git -C "$R" branch -q --set-upstream-to=origin/other dev 2>/dev/null || { git -C "$R" fetch -q origin && git -C "$R" branch -q --set-upstream-to=origin/other dev; } || die "could not track origin/other"
OUT=$(cd "$R" && git pull --no-rebase --no-edit 2>&1); RC=$?
say "$RC" "1" "dev set to track origin/other: pulling it is refused by the note gate"
say "$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "1" "…with its box"
git -C "$R" merge --abort 2>/dev/null
rm -rf "$PU"

echo "A merge whose subject names no branch is named by the branch at the merged commit (0.28.0 release review):"
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
git -C "$QQ" checkout -qb fix/x trunk && echo x > "$QQ/x" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "chore: x" \
  && git -C "$QQ" checkout -q trunk || die "could not build fix/x"
OUT=$(cd "$QQ" && git merge -m "feat: land x" fix/x 2>&1); RC=$?
say "$RC" "0" "git merge -m … fix/x lands"
say "$(grep -c 'Post-merge to trunk: fix/x' <<<"$OUT")" "1" "…and post-merge names fix/x"
say "$(grep -c -e 'unknown' -e 'Earlier merges left' <<<"$OUT")" "0" "…not unknown, nor its own branch among earlier merges'"
rm -rf "$PQ"

echo "A note file the project tracks: info/exclude is not written (0.28.0 release review):"
PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b trunk "$QQ" || die "git init failed in $QQ"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks" "$QQ/.claude"; printf 'PROTECTED_BRANCHES=^trunk$\nINTEGRATION_BRANCH=trunk\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo old > "$QQ/.claude/post-merge-note.md"; echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
for b in fix/a fix/b fix/c; do
  git -C "$QQ" checkout -qb "$b" trunk && echo "$b" > "$QQ/${b#fix/}" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "chore: $b" \
    && git -C "$QQ" checkout -q trunk && git -C "$QQ" merge -q --no-edit "$b" >/dev/null 2>&1 || die "could not merge $b"
done
say "$(cat "$QQ/.git/info/exclude" 2>/dev/null | grep -cxF '/.claude/post-merge-note.md')" "0" "three merges: no exclude line for a note the project tracks"
rm -rf "$PQ"

echo "Both exemptions hold only for git's clean merge (fix review of 0.28.0's release review):"
# own_up <conflict|clean|union>: a clone whose dev holds a stamped local merge that
# changed x, and origin/dev moved on — changing x too (conflict), or y (clean); union
# gives x a union merge driver, so the conflict merges cleanly. Sets PU and R.
own_up() {
  PU=$(tmpd); U="$PU/up"
  git init -q -b main "$U" || die "could not build the upstream"
  echo base > "$U/x"; [ "$1" = union ] && echo 'x merge=union' > "$U/.gitattributes"
  git -C "$U" add -A && git -C "$U" -c user.email=t@t.t -c user.name=t commit -qm one && git -C "$U" branch dev || die "could not commit the upstream"
  git clone -q "$U" "$PU/r" 2>/dev/null || die "could not clone"; R="$PU/r"
  git -C "$R" config user.email t@t.t; git -C "$R" config user.name t; git -C "$R" config merge.ff false
  mkdir -p "$R/.flight-rules/hooks"; cp "$H/pre-merge-commit" "$H/post-merge" "$H/commit-msg" "$H/pre-rebase" "$H/flight-rules-chain.sh" "$R/.flight-rules/hooks/" || die "could not copy the hooks"
  chmod +x "$R"/.flight-rules/hooks/*; git -C "$R" config core.hooksPath "$R/.flight-rules/hooks"
  git -C "$R" checkout -q -b dev origin/dev && git -C "$R" checkout -q -b fix/l dev || die "no dev in the clone"
  echo local >> "$R/x"; git -C "$R" add -A; git -C "$R" commit -qm "fix: l" >/dev/null || die "could not commit fix/l"
  stamp "$R" HEAD fix/l
  git -C "$R" checkout -q dev && (cd "$R" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --no-edit fix/l >/dev/null 2>&1) || die "could not merge fix/l"
  git -C "$U" checkout -q dev || die "no dev upstream"
  if [ "$1" = clean ]; then echo y > "$U/y"; else echo upstream >> "$U/x"; fi
  git -C "$U" add -A && git -C "$U" -c user.email=t@t.t -c user.name=t commit -qm "dev two" || die "could not advance dev"
}
own_up conflict
(cd "$R" && git pull -q --no-rebase --no-edit >/dev/null 2>&1)
say "$(git -C "$R" rev-parse -q --verify MERGE_HEAD >/dev/null && echo stopped)" "stopped" "a conflicted pull of dev's own upstream stops for the conflict"
echo resolved > "$R/x"; git -C "$R" add x
OUT=$(cd "$R" && git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "…and, resolved in place, its commit is refused"
say "$(grep -c "needs no note when it commits git's clean merge" <<<"$OUT")" "1" "…named as a merge that is not git's clean one"
say "$(grep -c 'merge the same commit into a branch' <<<"$OUT")" "1" "…with the route for a conflict"
say "$(grep -c 'Merge of dev' <<<"$OUT")" "0" "…not exempted"
git -C "$R" merge --abort 2>/dev/null; rm -rf "$PU"
own_up clean
git -C "$R" fetch -q origin || die "could not fetch"
(cd "$R" && git merge -q --no-commit origin/dev >/dev/null 2>&1)
echo extra > "$R/extra"; git -C "$R" add extra
OUT=$(cd "$R" && git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "a clean merge of dev's own upstream with something else staged: refused"
git -C "$R" merge --abort 2>/dev/null
OUT=$(cd "$R" && git pull --no-rebase --no-edit 2>&1); RC=$?
say "$RC" "0" "…while the clean pull lands"
rm -rf "$PU"
own_up union
OUT=$(cd "$R" && git pull --no-rebase --no-edit 2>&1); RC=$?
say "$RC" "0" "a merge driver git honours merges cleanly, and the pull lands"
say "$(grep -c 'Merge of dev' <<<"$OUT")" "1" "…as dev's own upstream"
rm -rf "$PU"
d=$(mkrepo)
git -C "$d" checkout -q main && echo m > "$d/f" && git -C "$d" commit -qam "fix: hotfix" --no-verify >/dev/null || die "could not move main"
git -C "$d" checkout -q dev && echo d > "$d/f" && git -C "$d" commit -qam "feat: d" --no-verify >/dev/null || die "could not move dev"
(cd "$d" && git merge -q --no-edit main >/dev/null 2>&1)
say "$(git -C "$d" rev-parse -q --verify MERGE_HEAD >/dev/null && echo stopped)" "stopped" "a back-merge of main that conflicts stops for the conflict"
echo resolved > "$d/f"; git -C "$d" add f
OUT=$(cd "$d" && git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "…and, resolved in place, its commit is refused"
say "$(grep -c 'A back-merge of main' <<<"$OUT")" "1" "…named as a back-merge that is not git's clean one"
say "$(grep -c 'already reviewed' <<<"$OUT")" "0" "…not passed as already reviewed"
git -C "$d" merge --abort 2>/dev/null; rm -rf "$d"

d=$(mkrepo)
git -C "$d" checkout -q main && echo h > "$d/h" && git -C "$d" add -A && git -C "$d" commit -qm "fix: hotfix" --no-verify >/dev/null || die "could not move main"
git -C "$d" checkout -q dev && echo d > "$d/f" && git -C "$d" commit -qam "feat: d" --no-verify >/dev/null || die "could not move dev"
OUT=$(cd "$d" && git merge -X ours --no-edit main 2>&1); RC=$?
say "$RC$(grep -c 'already reviewed' <<<"$OUT")" "01" "a back-merge with -X that resolved nothing is git's clean merge, and passes"
rm -rf "$d"

echo "A passing note holds only for git's clean merge too (0.28.0 fix review):"
# stamped_conflict: dev and a stamped fix/s both changed f since they split. Sets d.
stamped_conflict() {
  d=$(mkrepo)
  git -C "$d" checkout -q -b fix/s dev && echo s > "$d/f" && git -C "$d" commit -qam "fix: s" >/dev/null || die "could not commit fix/s"
  stamp "$d" HEAD fix/s
  git -C "$d" checkout -q dev && echo d > "$d/f" && git -C "$d" commit -qam "feat: d" --no-verify >/dev/null || die "could not move dev"
}
stamped_conflict
(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --no-edit fix/s >/dev/null 2>&1)
say "$(git -C "$d" rev-parse -q --verify MERGE_HEAD >/dev/null && echo stopped)" "stopped" "a stamped branch that conflicts with dev stops for the conflict"
echo resolved > "$d/f"; git -C "$d" add f
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "…and, resolved in the merge into dev, its commit is refused"
say "$(grep -c 'THE NOTE DID NOT CHECK THIS MERGE' <<<"$OUT")" "1" "…named as a merge the note did not check"
say "$(grep -c 'merge dev into the branch' <<<"$OUT")" "1" "…with the route: dev merged into the branch"
say "$(grep -c "hooks/README.md → commit-msg has the" <<<"$OUT")" "1" "…and the stamp a person working alone records"
say "$(grep -c 'Pre-merge check verified' <<<"$OUT")" "0" "…not passed as verified"
git -C "$d" merge --abort 2>/dev/null
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -X theirs --no-edit fix/s 2>&1); RC=$?
say "$RC$(grep -c 'THE NOTE DID NOT CHECK THIS MERGE' <<<"$OUT")" "11" "a conflict -X resolved in the merge into dev: refused"
git -C "$d" merge --abort 2>/dev/null
# The route the box prints, taken: dev merged into the branch, resolved and stamped there.
git -C "$d" checkout -q fix/s && (cd "$d" && git merge -q --no-edit dev >/dev/null 2>&1)
echo resolved > "$d/f"; git -C "$d" add f; git -C "$d" commit -q --no-edit >/dev/null 2>&1 || die "could not resolve on fix/s"
stamp "$d" HEAD fix/s
git -C "$d" checkout -q dev
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit fix/s 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "…resolved on the branch and stamped there, it lands"
say "$(grep -c 'merge-tree --write-tree failed' <<<"$OUT")" "0" "…with no warning"
feature "$d" fix/t dev; git -C "$d" checkout -q dev
(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --no-commit fix/t >/dev/null 2>&1)
echo extra > "$d/extra"; git -C "$d" add extra
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit 2>&1); RC=$?
say "$RC" "1" "a stamped clean merge with something else staged: refused"
git -C "$d" merge --abort 2>/dev/null; rm -rf "$d"

echo "A git that cannot work out the clean merge (older than 2.38, simulated):"
# standin <dir> <version|real>: a git whose merge-tree dies on --write-tree, as 2.37 and
# older do, reporting <version>, or its own with real (an error on a modern git). Git
# puts its exec path first on a hook's PATH, so the stand-in goes there, not on PATH.
REALGIT=$(command -v git)
standin() {
  for f in "$(git --exec-path)"/*; do ln -s "$f" "$1/" || die "could not link $f"; done
  rm -f "$1/git"
  { echo '#!/bin/sh'
    echo '[ "$1" = merge-tree ] && [ "$2" = --write-tree ] && { echo "fatal: unknown rev --write-tree" >&2; exit 128; }'
    [ "$2" = real ] || echo "[ \"\$1\" = version ] && { echo 'git version $2'; exit 0; }"
    echo "exec \"$REALGIT\" \"\$@\""; } > "$1/git"
  chmod +x "$1/git"
}
OLDGIT=$(tmpd); standin "$OLDGIT" 2.37.1
stamped_conflict
(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$OLDGIT" git merge -q --no-edit fix/s >/dev/null 2>&1)
echo resolved > "$d/f"; git -C "$d" add f
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$OLDGIT" git commit --no-edit 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "a stamped merge resolved in place lands, as before 0.28.0"
say "$(grep -c 'merge-tree --write-tree failed here (it needs git 2.38 or later)' <<<"$OUT")" "1" "…saying nothing checked it"
rm -rf "$d"
d=$(mkrepo)
git -C "$d" checkout -q main && echo h > "$d/h" && git -C "$d" add -A && git -C "$d" commit -qm "fix: hotfix" --no-verify >/dev/null || die "could not move main"
git -C "$d" checkout -q dev
OUT=$(cd "$d" && GIT_EXEC_PATH="$OLDGIT" git merge --no-edit main 2>&1); RC=$?
say "$RC" "1" "a clean back-merge of main is gated: git cannot tell it is clean"
say "$(grep -c 'git cannot tell: git merge-tree --write-tree failed here' <<<"$OUT")" "1" "…and the box says that, not that a conflict was resolved"
say "$(grep -c 'a conflict was resolved here' <<<"$OUT")" "0" "…blaming no one"
git -C "$d" merge --abort 2>/dev/null; rm -rf "$d" "$OLDGIT"

echo "The behind-dev warning where git cannot confirm, or cannot tell (/dg of a9adda9, V2, V4):"
# On a git too old to confirm the clean merge, equal trees are still warned of: a conflict
# resolved by taking the branch's side gives the tested tree while dropping dev's changes
# (owner, 2026-11-24). Shape: dev moved by a commit that changed no file.
OLDGIT=$(tmpd); standin "$OLDGIT" 2.37.1
D=$(mkauth)
git -C "$D" commit -q --allow-empty -m "chore: nothing changed" >/dev/null 2>&1 || die "could not add an empty commit in $D"
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$OLDGIT" git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "git 2.37, dev moved by a commit that changed no file: lands"
say "$(grep -c 'needs git 2.38' <<<"$OUT")$(lacks "$OUT" '1 commit')" "11" "…warned of as unchecked, and as behind: equal trees are not trusted there"
say "$(grep -c "note tested feature/x's tip, without it\.$" <<<"$OUT")$(makes "$OUT")" "10" "…saying what the note tested, not what this merge makes, which equal trees make false (X1)"
rm -rf "$D" "$OLDGIT"
# A git that cannot tell whether the branch holds dev's tip: said, with git's own line,
# and the merge lands. The stand-in fails only that question.
ABGIT=$(tmpd)
for f in "$(git --exec-path)"/*; do ln -s "$f" "$ABGIT/" || die "could not link $f"; done
rm -f "$ABGIT/git"
{ echo '#!/bin/sh'
  echo '[ "$1" = merge-base ] && [ "$2" = --is-ancestor ] && [ "$3" = HEAD ] && { echo "fatal: simulated object store error" >&2; exit 128; }'
  echo "exec \"$REALGIT\" \"\$@\""; } > "$ABGIT/git"
chmod +x "$ABGIT/git"
D=$(mkauth); dev_moves "$D" 1
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$ABGIT" git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "git cannot tell whether the branch holds dev's tip: the merge lands"
say "$(grep -c "git could not tell whether feature/x holds dev's latest commit" <<<"$OUT")$(grep -c 'fatal: simulated object store error' <<<"$OUT")$(grep -c 'lacks' <<<"$OUT")$(makes "$OUT")" "1100" "…saying so, with git's own line, and no \"lacks\" line it cannot back (fix review, W1)"
rm -rf "$D"
# The same, where the merge commits exactly the tested tree: still said, equal trees or
# not — a git that could not answer is the loud kind (fix review, W2; owner, 2026-11-24).
D=$(mkauth)
git -C "$D" commit -q --allow-empty -m "chore: nothing changed" >/dev/null 2>&1 || die "could not add an empty commit in $D"
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$ABGIT" git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "git cannot tell, and the merge commits the tested tree: it lands"
say "$(grep -c "git could not tell whether feature/x holds dev's latest commit" <<<"$OUT")$(grep -c "note tested feature/x's tip\.$" <<<"$OUT")$(grep -c 'lacks' <<<"$OUT")$(makes "$OUT")" "1100" "…still saying git could not tell, and what the note tested, nothing more (X1)"
rm -rf "$D" "$ABGIT"
# A git that answers "lacks it" but cannot count the commits: the number is dropped and
# git's own line said; the warning itself stands (agy pre-review, A1, A8).
CNTGIT=$(tmpd)
for f in "$(git --exec-path)"/*; do ln -s "$f" "$CNTGIT/" || die "could not link $f"; done
rm -f "$CNTGIT/git"
{ echo '#!/bin/sh'
  echo '[ "$1" = rev-list ] && [ "$2" = --count ] && case "$3" in *..HEAD) echo "fatal: simulated count error" >&2; exit 128 ;; esac'
  echo "exec \"$REALGIT\" \"\$@\""; } > "$CNTGIT/git"
chmod +x "$CNTGIT/git"
D=$(mkauth); dev_moves "$D" 1
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$CNTGIT" git merge --no-edit feature/x 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "git cannot count what the branch lacks: the merge lands"
say "$(lacks "$OUT" 'commits')$(grep -c "note tested feature/x's tip, without them\.$" <<<"$OUT")$(grep -c 'git could not count them (fatal: simulated count error)' <<<"$OUT")$(makes "$OUT")" "1110" "…warned of as behind, without a number, and saying why with git's own line"
rm -rf "$D" "$CNTGIT"

echo "A git 2.38 or later that fails to work it out: refused, with git's error (0.28.0 fix review):"
ERRGIT=$(tmpd); standin "$ERRGIT" real
d=$(mkrepo); feature "$d" fix/e dev; git -C "$d" checkout -q dev
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 GIT_EXEC_PATH="$ERRGIT" git merge --no-edit fix/e 2>&1); RC=$?
say "$RC$(grep -c 'THIS MERGE COULD NOT BE CHECKED' <<<"$OUT")" "11" "a stamped clean merge git failed to check: refused"
say "$(grep -c 'fatal: unknown rev --write-tree' <<<"$OUT")" "1" "…quoting git's own error"
say "$(grep -c 'needs git 2.38' <<<"$OUT")" "0" "…not blaming the git version"
say "$(grep -c 'finish the merge — the check runs again' <<<"$OUT")$(grep -c 'or undo it (below), merge dev into the branch in' <<<"$OUT")" "11" "…offering both ways on"
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "…and, the cause gone, finishing it runs the check again and lands"
rm -rf "$d"
d=$(mkrepo)
git -C "$d" checkout -q main && echo h > "$d/h" && git -C "$d" add -A && git -C "$d" commit -qm "fix: hotfix" --no-verify >/dev/null || die "could not move main"
git -C "$d" checkout -q dev
OUT=$(cd "$d" && GIT_EXEC_PATH="$ERRGIT" git merge --no-edit main 2>&1); RC=$?
say "$RC$(grep -c 'fatal: unknown rev --write-tree' <<<"$OUT")$(grep -c 'a conflict was resolved here' <<<"$OUT")" "110" "a clean back-merge git failed to check: gated, quoting git, blaming no one"
git -C "$d" merge --abort 2>/dev/null; rm -rf "$d" "$ERRGIT"

d=$(mkrepo); feature "$d" fix/tr dev; git -C "$d" checkout -q dev
OUT=$(cd "$d" && GIT_TRACE=1 FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit fix/tr 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")" "01" "a stamped clean merge under GIT_TRACE=1 lands: git's trace is not read as the tree"
rm -rf "$d"

echo "Unrelated histories are checked as git merge was told to merge them (0.28.0 fix review):"
# unrelated <same|other>: a stamped orphan branch adding f (add/add with dev) or g.
unrelated() {
  d=$(mkrepo)
  git -C "$d" checkout -q --orphan fix/o && git -C "$d" rm -rqf . >/dev/null || die "could not make fix/o"
  if [ "$1" = same ]; then echo o > "$d/f"; else echo o > "$d/g"; fi
  git -C "$d" add -A && git -C "$d" commit -qm "fix: o" >/dev/null || die "could not commit fix/o"
  stamp "$d" HEAD fix/o
  git -C "$d" checkout -q dev
}
unrelated other
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --allow-unrelated-histories --no-edit fix/o 2>&1); RC=$?
say "$RC$(grep -c 'Pre-merge check verified' <<<"$OUT")$(grep -c 'merge-tree' <<<"$OUT")" "010" "a stamped clean merge of an unrelated history lands, checked"
rm -rf "$d"
unrelated same
(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --allow-unrelated-histories --no-edit fix/o >/dev/null 2>&1)
echo resolved > "$d/f"; git -C "$d" add f
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit 2>&1); RC=$?
say "$RC$(grep -c 'THE NOTE DID NOT CHECK THIS MERGE' <<<"$OUT")" "11" "…its add/add conflict resolved in place: refused"
git -C "$d" merge --abort 2>/dev/null; rm -rf "$d"

echo "none is off for PR_ONLY_BRANCHES, NOTE_GATED_BRANCHES and PROTECTED_BRANCHES too (fix review of 0.28.0's release review):"
rb 'PR_ONLY_BRANCHES=none' fix/none-x; say "$RC" "0" "PR_ONLY_BRANCHES=none: fix/none-x rebases"
# none-x protected from the environment, except where PROTECTED_BRANCHES=none is the
# case: an empty FLIGHT_RULES_PROTECTED_BRANCHES leaves the conf's value in force.
for k in PR_ONLY_BRANCHES NOTE_GATED_BRANCHES PROTECTED_BRANCHES; do
  d=$(mkrepo); conf_on "$d" main "$k=none"
  git -C "$d" checkout -q -b none-x main && git -C "$d" checkout -q -b fix/q none-x && echo q > "$d/q" && git -C "$d" add -A \
    && git -C "$d" commit -qm "fix: q" >/dev/null && git -C "$d" checkout -q none-x || die "could not build none-x"
  P='^(main|none-x)$'; [ "$k" = PROTECTED_BRANCHES ] && P=''
  OUT=$(cd "$d" && FLIGHT_RULES_PROTECTED_BRANCHES="$P" git merge --no-edit fix/q 2>&1); RC=$?
  if [ "$k" = PR_ONLY_BRANCHES ]; then
    say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")$(grep -c 'PR-ONLY' <<<"$OUT")" "110" "$k=none, none-x protected: not PR-only, so the note gate refuses it, not the PR-only box"
  else
    say "$RC" "0" "$k=none: no note gate on none-x, the merge lands"
  fi
  rm -rf "$d"
done

echo "A fast-forward onto a merge made elsewhere is not a feature merge (#131):"
# A pull of a PR merged on the host fast-forwards onto that merge commit, so HEAD^2 is
# the PR's branch, and the hook read the pull as a feature merge: it rewrote the note and
# printed "Earlier merges left …" on every such pull while cleanup was pending (the test
# sweep, 2026-11-02, mutant M04). A pull prints nothing; the file has everything. The
# merge's first parent is the old tip, so ORIG_HEAD cannot tell; the reflog's
# "Fast-forward" can. fix/old, merged and not deleted, is the cleanup pending; host is
# the PR merged on the host.
for how in "merge --ff-only host" "pull --ff --no-rebase . host"; do
  d=$(mkrepo); git -C "$d" checkout -q dev
  printf 'PROTECTED_BRANCHES=^(main|dev)$\nINTEGRATION_BRANCH=dev\n' > "$d/.flight-rules/conf"
  git -C "$d" branch fix/old || die "could not make fix/old"
  git -C "$d" checkout -q -b fix/q && echo q > "$d/q" && git -C "$d" add -A && git -C "$d" commit -qm "fix: q" || die "could not commit on fix/q"
  git -C "$d" checkout -q dev
  M=$(git -C "$d" commit-tree -p dev -p fix/q -m "Merge pull request #1 from o/fix/q" 'fix/q^{tree}') || die "could not make the host's merge"
  git -C "$d" branch host "$M" || die "could not point host at it"
  OUT=$(cd "$d" && git $how 2>&1); RC=$?
  say "$RC" "0" "git $how onto a host's merge commit lands"
  say "$(git -C "$d" rev-parse dev)" "$M" "…as a fast-forward"
  say "$(grep -cE 'Post-merge to|Earlier merges left' <<<"$OUT")" "0" "…and post-merge prints nothing"
  say "$(grep -c 'git branch -d fix/old' "$d/.claude/post-merge-note.md" 2>/dev/null)" "1" "…while the note file still has everything (fix/old)"
  # Silence is also what a hook that died would give: a merge made here still speaks.
  git -C "$d" checkout -q -b fix/r && echo r > "$d/r" && git -C "$d" add -A && git -C "$d" commit -qm "fix: r" || die "could not commit on fix/r"
  git -C "$d" checkout -q dev
  OUT=$(cd "$d" && git merge --no-verify --no-edit fix/r 2>&1)
  say "$(grep -c '## Post-merge to dev: fix/r' <<<"$OUT")" "1" "…while a merge made here, next, is reported"
  rm -rf "$d"
done

# A squash makes no merge commit and is no fast-forward: post-merge runs, HEAD has no
# second parent, and the reflog does not say Fast-forward — it prints nothing, by the
# HEAD^2 test alone (M04, which the reflog test above stands in for on a fast-forward).
d=$(mkrepo); git -C "$d" checkout -q dev
printf 'PROTECTED_BRANCHES=^(main|dev)$\nINTEGRATION_BRANCH=dev\n' > "$d/.flight-rules/conf"
git -C "$d" branch fix/old || die "could not make fix/old"
git -C "$d" checkout -q -b fix/s && echo s > "$d/s" && git -C "$d" add -A && git -C "$d" commit -qm "fix: s" || die "could not commit on fix/s"
git -C "$d" checkout -q dev
OUT=$(cd "$d" && git merge --squash --ff fix/s 2>&1); RC=$?
say "$RC" "0" "git merge --squash --ff into dev stages the change"
say "$(grep -c 'git branch -d fix/old' "$d/.claude/post-merge-note.md" 2>/dev/null)" "1" "…post-merge ran: the note lists fix/old"
say "$(grep -cE 'Post-merge to|Earlier merges left' <<<"$OUT")" "0" "…and printed nothing"
rm -rf "$d"

echo "The post-merge note never offers to delete a protected branch (fix review of 0.28.0's release review):"
for how in "-m sync" "--no-edit"; do
  PQ=$(tmpd); QQ="$PQ/repo"
  git init -q -b main "$QQ" || die "git init failed"
  git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
  mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^(main|dev)$\nINTEGRATION_BRANCH=dev\n' > "$QQ/.flight-rules/conf"
  cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
  echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
  git -C "$QQ" branch dev && git -C "$QQ" branch old/x || die "could not branch"
  echo h > "$QQ/h"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "fix: hotfix" || die "could not move main"
  git -C "$QQ" checkout -q dev && (cd "$QQ" && git merge -q $how main >/dev/null 2>&1) || die "could not back-merge main"
  say "$(grep -c 'git branch -d old/x' "$QQ/.claude/post-merge-note.md" 2>/dev/null)" "1" "git merge $how main: the note is written, listing old/x"
  say "$(grep -c 'git branch -d main' "$QQ/.claude/post-merge-note.md" 2>/dev/null)" "0" "…and not main"
  rm -rf "$PQ"
done

echo "…nor a PR-only main that PROTECTED_BRANCHES leaves out (#128):"
# The ref gate keeps main PR-only by default; a project whose PROTECTED_BRANCHES names
# only dev had main listed, marked just merged, after merging main into dev.
# ^MAIN$, as every layer matches it, case-insensitively; one that does not compile fails
# closed, offering no branch (security review of #128).
for pro in "" "PR_ONLY_BRANCHES=^main\$" "PR_ONLY_BRANCHES=^MAIN\$" "PR_ONLY_BRANCHES=^(main"; do
  PQ=$(tmpd); QQ="$PQ/repo"
  git init -q -b main "$QQ" || die "git init failed"
  git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
  mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^dev$\nINTEGRATION_BRANCH=dev\n%s\n' "$pro" > "$QQ/.flight-rules/conf"
  cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
  echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
  git -C "$QQ" branch dev && git -C "$QQ" branch old/x || die "could not branch"
  echo h > "$QQ/h"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "fix: hotfix" || die "could not move main"
  git -C "$QQ" checkout -q dev && OUT=$(cd "$QQ" && git merge --no-edit main 2>&1) || die "could not back-merge main"
  _want=1; [ "$pro" = "PR_ONLY_BRANCHES=^(main" ] && _want=0
  say "$([ -f "$QQ/.claude/post-merge-note.md" ] && echo written)" "written" "${pro:-PR_ONLY_BRANCHES unset}: the note is written"
  say "$(grep -c 'git branch -d old/x' "$QQ/.claude/post-merge-note.md" 2>/dev/null)" "$_want" "…listing old/x$([ $_want = 0 ] && echo ' not: every branch is kept until the pattern is fixed')"
  say "$(grep -c 'git branch -d main' "$QQ/.claude/post-merge-note.md" 2>/dev/null)" "0" "…and not main"
  say "$(grep -c 'Post-merge to' <<<"$OUT")" "0" "…and the back-merge of main prints no cleanup"
  say "$(grep -c "PR_ONLY_BRANCHES .* is not a pattern that compiles" <<<"$OUT")" "$((1 - _want))" "…$([ $_want = 0 ] && echo 'and names the pattern, once' || echo 'and no pattern warning')"
  rm -rf "$PQ"
done

PQ=$(tmpd); QQ="$PQ/repo"
git init -q -b main "$QQ" || die "git init failed"
git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=^dev$\nPR_ONLY_BRANCHES=off\nINTEGRATION_BRANCH=dev\n' > "$QQ/.flight-rules/conf"
cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"; git -C "$QQ" branch dev || die "could not branch"
echo h > "$QQ/h"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "fix: hotfix" || die "could not move main"
git -C "$QQ" checkout -q dev && (cd "$QQ" && git merge -q --no-edit main >/dev/null 2>&1) || die "could not merge main"
say "$(grep -c 'git branch -d main' "$QQ/.claude/post-merge-note.md" 2>/dev/null)" "1" "PR_ONLY_BRANCHES=off: main, protected by nothing, is listed"
rm -rf "$PQ"

echo "A PROTECTED_BRANCHES that does not compile is named in the hook's own words, not grep's (#176):"
# Unprobed, the merged-branch list's grep printed its own error after every merge
# (GNU "Unmatched ( or \\(", BSD "parentheses not balanced") and the note said "none to
# delete ✓". It still fails closed: nothing is offered. The hook reads a pattern as
# commit-msg and the agent guard do, grep -E and bash's regcomp: GNU grep takes `*-prod`
# and `{1` literally, where regcomp refuses them; `(?:` both BSD and GNU grep accept, so
# it holds the regcomp half on macOS too. The last case is a healthy pattern under a grep
# that warns on every call, as an old GNU grep does with GREP_OPTIONS set: a warning that
# says nothing about the pattern must not mark it broken (#176 fix review, E1).
G=$(command -v grep)
for pat in '^(dev' '*-prod' '^release-{1' '^(?:main)$' 'noisy:^(main|dev)$'; do
  PQ=$(tmpd); QQ="$PQ/repo"; P=$PATH; bad=1
  case "$pat" in noisy:*)
    pat=${pat#noisy:}; bad=0; mkdir "$PQ/bin"
    printf '#!/bin/sh\n: > %s/ran\necho "grep: warning: GREP_OPTIONS is deprecated; please use an alias or script" >&2\nexec %s "$@"\n' "$PQ" "$G" > "$PQ/bin/grep"
    chmod +x "$PQ/bin/grep"; P="$PQ/bin:$PATH" ;;
  esac
  git init -q -b main "$QQ" || die "git init failed"
  git -C "$QQ" config user.email t@t.t; git -C "$QQ" config user.name t; git -C "$QQ" config merge.ff false
  mkdir -p "$QQ/.flight-rules/hooks"; printf 'PROTECTED_BRANCHES=%s\nINTEGRATION_BRANCH=dev\n' "$pat" > "$QQ/.flight-rules/conf"
  cp "$H/post-merge" "$H/flight-rules-chain.sh" "$QQ/.flight-rules/hooks/"; chmod +x "$QQ/.flight-rules/hooks/post-merge"; git -C "$QQ" config core.hooksPath "$QQ/.flight-rules/hooks"
  echo base > "$QQ/f"; git -C "$QQ" add -A; git -C "$QQ" commit -qm "chore: base"
  git -C "$QQ" branch dev && git -C "$QQ" branch old/x || die "could not branch"
  git -C "$QQ" checkout -q -b fix/q dev && echo q > "$QQ/q" && git -C "$QQ" add -A && git -C "$QQ" commit -qm "fix: q" || die "could not commit on fix/q"
  git -C "$QQ" checkout -q dev
  OUT=$(cd "$QQ" && PATH=$P git merge --no-edit fix/q 2>&1); RC=$?
  NOTE=$(cat "$QQ/.claude/post-merge-note.md" 2>/dev/null)
  if [ "$bad" = 1 ]; then
    say "$RC" "0" "PROTECTED_BRANCHES=$pat: a feature merge into dev lands"
    say "$(grep -ciE 'unmatched|parenthes|grep:' <<<"$OUT")" "0" "…with no error or warning of grep's own"
    say "$(grep -cF "PROTECTED_BRANCHES '$pat' is not a pattern that compiles" <<<"$OUT")" "1" "…the pattern named once on screen"
    say "$(grep -cF "PROTECTED_BRANCHES '$pat' is not a pattern that compiles" <<<"$NOTE")" "1" "…and once in the note"
    say "$(grep -cE 'git branch -d|none to delete|none stale' <<<"$NOTE")" "0" "…which offers nothing and claims nothing clean"
  else
    say "$RC" "0" "PROTECTED_BRANCHES=$pat under a grep that warns on every call: the merge lands"
    say "$([ -e "$PQ/ran" ] && echo yes || echo no)" "yes" "…and the hook ran that grep, not the system's"
    say "$(grep -c 'is not a pattern that compiles' <<<"$OUT$NOTE")" "0" "…the pattern is not named broken"
    say "$(grep -cF 'git branch -d old/x' <<<"$NOTE")" "1" "…and old/x is offered for deletion"
  fi
  rm -rf "$PQ"
done

echo "A note counts only with its evidence: the tree it checked, and what ran (#107):"
# An assistant wrote bare passed: notes by hand 12 times, mostly into merge commands
# handed over to paste. Each shape is merged, stamped and authorised, so the note is the
# only thing that differs. ev <note args…>: feature/e with that note; sets OUT and RC.
ev() {
  local d; d=$(mkrepo)
  git -C "$d" checkout -q -b feature/e dev
  echo e > "$d/e"; git -C "$d" add -A; git -C "$d" commit -qm "feature: e" || die "could not commit on feature/e"
  [ "$#" -gt 0 ] && { git -C "$d" notes --ref=pre-merge-check add -f "$@" feature/e || die "could not write the note"; }
  git -C "$d" checkout -q dev
  OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/e 2>&1); RC=$?
  rm -rf "$d"
}
ev -m "passed: 2026-10-31T00:00:00Z branch:feature/e"
say "$RC" "1" "a bare passed: note, as written before: refused"
say "$(grep -c 'THE NOTE DOES NOT SHOW THE CHECK' <<<"$OUT")" "1" "…saying the note does not show the check"
say "$(grep -c 'its passed: line has no tree:<hash>' <<<"$OUT")" "1" "…and what it lacks"
say "$(grep -c '/pre-merge-check again' <<<"$OUT")" "1" "…with the route"
say "$(grep -c 'Working without an assistant' <<<"$OUT")" "1" "…and the one for a person working alone"
# Typed by hand, a tree comes short, in capitals or after a space: refused, and named as
# a tree that is not a full hash — not as "no tree" (fix review, N-G1). A literal tree
# stands in: the cause is decided before the tree is compared.
for t in "tree:abc123def456" "tree:$(printf 'A%.0s' $(seq 40))" "tree: $(printf 'a%.0s' $(seq 40))"; do
  ev -m "passed: 2026-10-31T00:00:00Z branch:feature/e $t" -m "ran: ./test.sh → exit 0, 3 passed"
  say "$RC" "1" "passed: … $(printf '%.18s' "$t")…: refused"
  say "$(grep -c 'its tree: is not a full, lowercase tree hash' <<<"$OUT")" "1" "…named as not a full tree hash"
  say "$(grep -c "git rev-parse '<branch>^{tree}'" <<<"$OUT")" "1" "…and where the full one comes from"
done
# A full hash with no space before tree: is named as that, not as a short hash (#124,
# O-G1).
for p in "passed:tree:" "passed: 2026-10-31T00:00:00Z subtree:"; do
  ev -m "$p$(printf 'a%.0s' $(seq 40))" -m "ran: ./test.sh → exit 0, 3 passed"
  say "$RC" "1" "$p<full hash>: refused"
  say "$(grep -c 'its tree: has no space before it' <<<"$OUT")" "1" "…named as no space before tree:"
done
# A note with no line beginning passed: — indented, mistyped, or a failed: one — got the
# generic box, which never said a note was read, or what was wrong with it (#124, F1).
for p in "  passed: 2026-10-31T00:00:00Z" "pased: 2026-10-31T00:00:00Z" "failed: 2026-10-31T00:00:00Z"; do
  ev -m "$p branch:feature/e tree:$(printf 'a%.0s' $(seq 40))" -m "ran: ./test.sh → exit 1, 2 failed"
  say "$RC" "1" "a note '$(printf '%.9s' "$p")…': refused"
  say "$(grep -c 'THE NOTE DOES NOT SHOW THE CHECK' <<<"$OUT")" "1" "…saying the note does not show the check"
  say "$(grep -c 'it has no line beginning passed:' <<<"$OUT")" "1" "…and that it has no passed: line"
  say "$(grep -c 'note says passed' <<<"$OUT")" "0" "…not that it says passed"
  say "$(grep -c '/pre-merge-check again' <<<"$OUT")" "1" "…with the route"
done
ev -m "passed: 2026-10-31T00:00:00Z branch:feature/e tree:$(printf '%040d' 0)" -m "ran: ./test.sh → exit 0, 3 passed"
say "$RC" "1" "a note naming another tree: refused"
say "$(grep -c "its tree: is 000000000000, not this commit's" <<<"$OUT")" "1" "…saying whose tree it names"
# The tree is only known once the commit exists: written in a second pass.
d=$(mkrepo); git -C "$d" checkout -q -b feature/e dev
echo e > "$d/e"; git -C "$d" add -A; git -C "$d" commit -qm "feature: e" || die "could not commit on feature/e"
t=$(git -C "$d" rev-parse 'feature/e^{tree}'); git -C "$d" checkout -q dev
for ran in none "ran:" "ran:   "; do
  if [ "$ran" = none ]; then set --; else set -- -m "$ran"; fi
  git -C "$d" notes --ref=pre-merge-check add -f -m "passed: 2026-10-31T00:00:00Z branch:feature/e tree:$t" "$@" feature/e \
    || die "could not write the note"
  OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/e 2>&1); RC=$?
  git -C "$d" merge --abort 2>/dev/null
  say "$RC" "1" "the right tree, ran: line '$ran' saying nothing: refused"
  say "$(grep -c 'it has no ran: line saying what ran' <<<"$OUT")" "1" "…saying it has no ran: line"
done
git -C "$d" notes --ref=pre-merge-check add -f -m "passed: 2026-10-31T00:00:00Z branch:feature/e tree:$t" -m "ran: ./test.sh → exit 0, 3 passed" feature/e \
  || die "could not write the note"
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/e 2>&1); RC=$?
say "$RC" "0" "the right tree and a ran: line: the merge lands"
say "$(grep -c 'Pre-merge check verified' <<<"$OUT")" "1" "…verified"
# Carried onto a commit it never checked — git notes copy, or notes.rewriteRef on an amend.
echo more > "$d/more"; git -C "$d" checkout -q feature/e; git -C "$d" add -A
git -C "$d" commit -qm "feature: more" --no-verify >/dev/null || die "could not commit more"
git -C "$d" notes --ref=pre-merge-check copy -f feature/e~1 feature/e || die "could not copy the note"
git -C "$d" checkout -q dev
OUT=$(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge --no-edit feature/e 2>&1); RC=$?
git -C "$d" merge --abort 2>/dev/null
say "$RC" "1" "the note copied onto a later commit: refused"
say "$(grep -c "not this commit's" <<<"$OUT")" "1" "…its tree is the earlier commit's"
rm -rf "$d"


echo "Every stop prints its way through, and takes it (#151, #149):"
GA='going ahead past a stop, as FLIGHT_RULES_GO_AHEAD=1 says'
# The note gate: one command, where the person's route was a note written by hand.
D=$(mkrepo); git -C "$D" checkout -q -b feature/g dev; echo g > "$D/g"; git -C "$D" add -A
git -C "$D" commit -qm "feature: g" >/dev/null || die "could not commit on feature/g"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff feature/g -m "Merge feature/g" 2>&1); RC=$?
say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit  *║$' <<<"$OUT")" "111" "an unstamped merge into dev: refused, and the box prints the command that goes ahead"
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=0 git commit --no-edit 2>&1); RC=$?
say "$RC$(grep -c "$GA" <<<"$OUT")" "10" "…FLIGHT_RULES_GO_AHEAD=0 is not it: refused again"
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit 2>&1); RC=$?
say "$RC$(grep -c "$GA — the merge of feature/g into dev, with no pre-merge-check note the gate takes" <<<"$OUT")" "01" "…the command, as printed: the merge lands, and says what it went past"
say "$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)' dev | head -1)" "went ahead with no pre-merge-check note (FLIGHT_RULES_GO_AHEAD)" "…and the merge commit records it"
# Who asked: a stamped merge, nobody recorded as asking.
git -C "$D" checkout -q -b feature/h dev; echo h > "$D/h"; git -C "$D" add -A
git -C "$D" commit -qm "feature: h" >/dev/null || die "could not commit on feature/h"
stamp "$D" HEAD feature/h; git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff feature/h -m "Merge feature/h" 2>&1); RC=$?
say "$RC$(grep -c 'WHO ASKED FOR THIS MERGE' <<<"$OUT")" "11" "a stamped merge nobody asked for: refused"
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit 2>&1); RC=$?
say "$RC$(grep -c "$GA" <<<"$OUT")$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)' dev | head -1)" "01went ahead (FLIGHT_RULES_GO_AHEAD)" "…going ahead lands it, says so, and records it"
# A merge that needs no way through says nothing of one.
git -C "$D" checkout -q -b feature/i dev; echo i > "$D/i"; git -C "$D" add -A
git -C "$D" commit -qm "feature: i" >/dev/null || die "could not commit on feature/i"
stamp "$D" HEAD feature/i; git -C "$D" checkout -q dev
OUT=$(cd "$D" && FLIGHT_RULES_MERGE_AUTHORISED=1 FLIGHT_RULES_GO_AHEAD=1 git merge --no-ff feature/i -m "Merge feature/i" 2>&1); RC=$?
say "$RC$(grep -c "$GA" <<<"$OUT")$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)' dev | head -1)" "00explicit (FLIGHT_RULES_MERGE_AUTHORISED)" "a stamped, authorised merge with the variable set: nothing was passed, so nothing is said"
# A rebase of a protected branch.
OUT=$(cd "$D" && git rebase main 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && echo refused)$(grep -c 'dev IS PROTECTED — REBASE BLOCKED' <<<"$OUT")$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "refused11" "a rebase of dev: refused, and the box prints the command"
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git rebase main 2>&1); RC=$?
say "$RC$(grep -c "$GA — a rebase of dev, a protected branch" <<<"$OUT")" "01" "…which goes ahead, and says so"
# A local merge into a PR-only branch, and a squash committed on it.
git -C "$D" checkout -q main
git -C "$D" checkout -q -b feature/j main; echo j > "$D/j"; git -C "$D" add -A
git -C "$D" commit -qm "feature: j" >/dev/null || die "could not commit on feature/j"
git -C "$D" checkout -q main
OUT=$(cd "$D" && git merge --no-ff feature/j -m "Merge feature/j" 2>&1); RC=$?
say "$RC$(grep -c 'main IS PR-ONLY — LOCAL MERGE BLOCKED' <<<"$OUT")$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit  *║$' <<<"$OUT")" "111" "a local merge into main: refused, and the box prints the command"
# The merge again, not the commit that would finish it: pre-merge-commit runs on a merge,
# and with the ref gate installed, as install.sh installs it, that is what speaks at the commit.
(cd "$D" && git merge --abort) >/dev/null 2>&1
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git merge --no-ff feature/j -m "Merge feature/j" 2>&1); RC=$?
say "$RC$(grep -c "$GA — a local merge into main, a PR-only branch" <<<"$OUT")$(git -C "$D" rev-parse -q --verify main^2)" "01$(git -C "$D" rev-parse feature/j)" "…which lands it, and says so"
git -C "$D" checkout -q -b feature/k main; echo k > "$D/k"; git -C "$D" add -A
git -C "$D" commit -qm "feature: k" >/dev/null || die "could not commit on feature/k"
git -C "$D" checkout -q main; (cd "$D" && git merge --squash --ff feature/k) >/dev/null 2>&1 || die "could not squash feature/k"
BEFORE=$(git -C "$D" rev-parse main)
OUT=$(cd "$D" && git commit -m "feature: k, squashed" 2>&1); RC=$?
say "$RC$(grep -c 'main IS PR-ONLY — SQUASH MERGE BLOCKED' <<<"$OUT")$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 git commit <same arguments>  *║$' <<<"$OUT")" "111" "a squash committed on main: refused, and the box prints the command"
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git commit -m "feature: k, squashed" 2>&1); RC=$?
say "$RC$(grep -c "$GA — a squash merge committed on main, a PR-only branch" <<<"$OUT")$([ "$(git -C "$D" rev-parse main)" != "$BEFORE" ] && echo landed)" "01landed" "…which lands it, and says so"
rm -rf "$D"

echo "Going ahead past the note gate writes its own record over one already in the message:"
D=$(mkrepo); git -C "$D" checkout -q -b feature/t dev; echo t > "$D/t"; git -C "$D" add -A
git -C "$D" commit -qm "feature: t" >/dev/null || die "could not commit on feature/t"
git -C "$D" checkout -q dev
(cd "$D" && git merge --no-ff feature/t -m "Merge feature/t" -m "Merge-authorisation: explicit (FLIGHT_RULES_MERGE_AUTHORISED)") >/dev/null 2>&1
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit 2>&1); RC=$?
say "$RC|$(git -C "$D" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)' dev | sed '/^$/d')" "0|went ahead with no pre-merge-check note (FLIGHT_RULES_GO_AHEAD)" "a message that came with a Merge-authorisation line: the merge lands with the one line, saying it went ahead"
rm -rf "$D"
# The record names what was gone past: a stamped branch whose conflict was resolved in
# the merge has a note, and "no pre-merge-check note" said otherwise (V11).
stamped_conflict
(cd "$d" && FLIGHT_RULES_MERGE_AUTHORISED=1 git merge -q --no-edit fix/s >/dev/null 2>&1)
echo resolved > "$d/f"; git -C "$d" add f
OUT=$(cd "$d" && FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit 2>&1); RC=$?
say "$RC|$(git -C "$d" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)' dev | sed '/^$/d')" "0|went ahead past the note gate: not the clean merge its pre-merge-check note checked (FLIGHT_RULES_GO_AHEAD)" "a stamped branch, its conflict resolved in the merge: going ahead records that, not 'no note'"
say "$(grep -c "$GA — the merge of fix/s into dev, past the note gate: not the clean merge its pre-merge-check note checked" <<<"$OUT")" "1" "…and says so as it goes ahead"
rm -rf "$d"
# The record and the box's title name one cause: a refused note was recorded as "no
# note", and a merge git could not check as "not git's clean merge" (0.29.0 release
# review, third pass, W2).
trailer() { git -C "$1" log -1 --format='%(trailers:key=Merge-authorisation,valueonly)' dev | sed '/^$/d'; }
D=$(mkrepo); git -C "$D" checkout -q -b feature/n dev; echo n > "$D/n"; git -C "$D" add -A
git -C "$D" commit -qm "feature: n" >/dev/null || die "could not commit on feature/n"
git -C "$D" notes --ref=pre-merge-check add -f -m "passed: 2026-10-31T00:00:00Z branch:feature/n tree:$(git -C "$D" rev-parse 'HEAD^{tree}')" HEAD || die "could not note feature/n"
git -C "$D" checkout -q dev
OUT=$(cd "$D" && git merge --no-ff feature/n -m "Merge feature/n" 2>&1); RC=$?
say "$RC$(grep -c 'THE NOTE DOES NOT SHOW THE CHECK' <<<"$OUT")" "11" "a note with no ran: line: refused, the note named as not showing the check"
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit 2>&1); RC=$?
say "$RC|$(trailer "$D")" "0|went ahead past the note gate: a pre-merge-check note the gate does not take (FLIGHT_RULES_GO_AHEAD)" "…going ahead records a note the gate does not take, not 'no note'"
say "$(grep -c "$GA — the merge of feature/n into dev, past the note gate: a pre-merge-check note the gate does not take" <<<"$OUT")" "1" "…and says so as it goes ahead"
rm -rf "$D"
# backmerge <conflict|clean>: D, a repo where main moved on, dev checked out.
backmerge() {
  D=$(mkrepo)
  git -C "$D" checkout -q main && echo h > "$D/$([ "$1" = conflict ] && echo f || echo h)" && git -C "$D" add -A && git -C "$D" commit -qm "fix: hotfix" --no-verify >/dev/null || die "could not move main"
  git -C "$D" checkout -q dev
  if [ "$1" = conflict ]; then echo d > "$D/f" && git -C "$D" commit -qam "feat: d" --no-verify >/dev/null || die "could not move dev"; fi
}
backmerge conflict
(cd "$D" && git merge -q --no-edit main >/dev/null 2>&1)
echo resolved > "$D/f"; git -C "$D" add f
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit 2>&1); RC=$?
say "$RC|$(trailer "$D")" "0|went ahead past the note gate: a back-merge of main that is not git's clean merge (FLIGHT_RULES_GO_AHEAD)" "a back-merge resolved in the merge: going ahead records that it is not git's clean merge"
rm -rf "$D"
for g in 2.37.1 real; do
  G=$(tmpd); standin "$G" "$g"
  backmerge clean
  OUT=$(cd "$D" && GIT_EXEC_PATH="$G" git merge --no-edit main 2>&1); RC=$?
  say "$RC$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")" "11" "a clean back-merge git could not check ($g): refused"
  OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 GIT_EXEC_PATH="$G" git commit --no-edit 2>&1); RC=$?
  say "$RC|$(trailer "$D")" "0|went ahead past the note gate: a back-merge of main, which git could not check is its clean merge (FLIGHT_RULES_GO_AHEAD)" "…going ahead records that git could not check it, not that it is not git's clean merge"
  rm -rf "$D" "$G"
done

echo "commit-msg reminds of a subject whose first word is not on the list, and stops nothing (#235):"
say "$(sed -n '/^change_types() {/,/^}/p' "$H/commit-msg")" "$(sed -n '/^change_types() {/,/^}/p' "$H/../agent/pre-commit-check.sh")" "change_types is pre-commit-check.sh's, verbatim"
# Extracted text, not only equal text: both renamed or both gone compares "" with "" (J6).
say "$(sed -n '/^change_types() {/,/^}/p' "$H/commit-msg" | grep -c "local def='feature fix refactor test docs chore'")" "1" "…and what was compared is there: the function's def= line"
# cm <git commit args…>: a change committed in $D, hooks on. $RC, $ERR (its stderr) and
# $SUBJ (HEAD's subject after). Every case that says nothing is in a fixture where an
# earlier commit was reminded, so a hook that never ran cannot pass for a silent one.
cm() { echo "$RANDOM" >> "$D/f"; git -C "$D" add f; ERR=$(cd "$D" && git commit -q "$@" 2>&1 >/dev/null); RC=$?; SUBJ=$(git -C "$D" log -1 --format=%s); }
reminded() { grep -cxF "⚠️  flight-rules: this commit's subject starts \"$1\", and a subject here starts with one of:" <<<"$ERR"; }
nrem() { grep -c "flight-rules: this commit's subject starts" <<<"$ERR"; }
nbroken() { grep -cxF "⚠️  flight-rules: CHANGE_TYPES in .flight-rules/conf, as committed, holds what is not a change type: $1" <<<"$ERR"; }
WORDS='    feature:  fix:  refactor:  test:  docs:  chore:  ci:'
M=$(tmpd)
D=$(mkrepo 2>/dev/null); git -C "$D" checkout -q -b feature/s dev
cm -m "feat: x"
say "$RC|$SUBJ|$(reminded 'feat: x')|$(grep -cxF -- "$WORDS" <<<"$ERR")|$(grep -c 'git commit --amend -m "<type>: <what changed>"' <<<"$ERR")" "0|feat: x|1|1|1" \
  "an unlisted subject by -m: committed, and reminded with the subject, the words in force and the amend"
for s in "feature: x" "fix: x" "refactor: x" "test: x" "docs: x" "chore: x" "ci: x" "fix(hooks): x" "refactor!: x" "refactor(hooks)!: x" 'Revert "feat: x"' 'Reapply "feat: x"' \
         "Merge branch 'a' into dev" "Merge remote-tracking branch 'origin/x'" "Merge tag 'v1'" 'squash! feat: x' 'amend! feat: x' \
         'Merge ../o' 'Merge github.com:org/repo' 'Merge nest/o into dev' 'Merge /Users/me/My Projects/x into dev'; do
  cm -m "$s"; say "$RC|$SUBJ|$ERR" "0|$s|" "$s: committed, nothing said"
done
# A hand-typed Merge subject, with no merge in progress, is a word like any other (#235 run 1, Z2).
cm -m "Merge two parsers"
say "$RC|$SUBJ|$(reminded 'Merge two parsers')" "0|Merge two parsers|1" "Merge two parsers, no merge in progress: committed, and reminded"
cm -m "Merge fix:"
say "$RC|$SUBJ|$(reminded 'Merge fix:')" "0|Merge fix:|1" "Merge fix:, a word and a colon with nothing after it: reminded (#235's /dg, run 4: Q4)"
cm -m "Merge fix:typo in parser"
say "$RC|$SUBJ|$(reminded 'Merge fix:typo in parser')" "0|Merge fix:typo in parser|1" "Merge fix:typo in parser, a hand-typed colon: reminded (#235 run 3, AD5)"
printf 'feat: from a file\n\nbody\n' > "$M/msg"; cm -F "$M/msg"
say "$RC|$SUBJ|$(reminded 'feat: from a file')" "0|feat: from a file|1" "…by -F: reminded, as by -m"
cm --amend --no-edit
say "$RC|$SUBJ|$(reminded 'feat: from a file')" "0|feat: from a file|1" "…--amend --no-edit over it: reminded again, as it is still unlisted"
cm --fixup HEAD
say "$RC|$SUBJ|$ERR" "0|fixup! feat: from a file|" "--fixup: committed, nothing said"
# Run by hand, on the file git would hand it: the editor's comment lines and blank lines
# come before the subject, and git strips them after this hook has run.
CMH="$D/.flight-rules/hooks/commit-msg"
printf '\n# Please enter the commit message\n   \n#\nfeat: x\n' > "$M/m1"
OUT=$(cd "$D" && bash "$CMH" "$M/m1" 2>&1); RC=$?
say "$RC|$(grep -c 'subject starts "feat: x"' <<<"$OUT")" "0|1" "the hook, run on blank and # lines and then feat: x: reminded of feat: x"
printf '# only\n\n# comments\n' > "$M/m2"
OUT=$(cd "$D" && bash "$CMH" "$M/m2" 2>&1); RC=$?; say "$RC|$OUT" "0|" "…on comments only: silent, exit 0 (git aborts the empty commit itself)"
OUT=$(cd "$D" && bash "$CMH" "$M/missing" 2>&1); RC=$?; say "$RC|$OUT" "0|" "…on a file that is not there: silent, exit 0"
OUT=$(cd "$D" && bash "$CMH" 2>&1); RC=$?; say "$RC|$OUT" "0|" "…with no argument: silent, exit 0"
# The comment character is git's (#235 run 1, e): core.commentChar, and `#` with it unset.
printf '; a comment\n#feat: kept by this git\n' > "$M/m3"
git -C "$D" config core.commentChar ';' || die "could not set core.commentChar in $D"
OUT=$(cd "$D" && bash "$CMH" "$M/m3" 2>&1); RC=$?; git -C "$D" config --unset core.commentChar
say "$RC|$(grep -c 'subject starts "#feat: kept by this git"' <<<"$OUT")" "0|1" "core.commentChar=;: a ; line is skipped, and a # line is the subject"
# core.commentString, git 2.45's longer form, is read too; auto is read as # (run 2, R5e).
printf '// a comment\n# kept\n' > "$M/m5"
git -C "$D" config core.commentString '//' || die "could not set core.commentString in $D"
OUT=$(cd "$D" && bash "$CMH" "$M/m5" 2>&1); RC=$?; git -C "$D" config --unset core.commentString
say "$RC|$(grep -c 'subject starts "# kept"' <<<"$OUT")" "0|1" "core.commentString=//: a // line is skipped, and a # line is the subject"
printf '# a comment\nfeat: x\n' > "$M/m6"
git -C "$D" config core.commentChar auto || die "could not set core.commentChar in $D"
OUT=$(cd "$D" && bash "$CMH" "$M/m6" 2>&1); RC=$?; git -C "$D" config --unset core.commentChar
say "$RC|$(grep -c 'subject starts "feat: x"' <<<"$OUT")" "0|1" "core.commentChar=auto: read as #, the # line skipped and feat: x named"
# The limit, pinned as hooks/README.md states it: with -m or -F a real first line that
# starts with the comment character is kept by git, and this hook names a later line.
printf '#123 fix: x\n\nbody\n' > "$M/m4"
OUT=$(cd "$D" && bash "$CMH" "$M/m4" 2>&1); RC=$?
say "$RC|$(grep -c 'subject starts "body"' <<<"$OUT")" "0|1" "…a first line #123 fix: x is read as a comment, and body named: the documented limit"
# A merge is read like any commit (cuts review, V2): a message typed by hand is reminded,
# since item 8 refuses it later, when the remedy is rewriting a merge commit; the note
# gate still speaks for the merge itself. git's own merge subject says nothing.
git -C "$D" checkout -q dev
OUT=$(git -C "$D" merge --no-ff feature/s -m "merge feature/x" 2>&1); RC=$?
say "$RC|$(grep -c 'PRE-MERGE CHECK REQUIRED' <<<"$OUT")|$(grep -c 'subject starts "merge feature/x"' <<<"$OUT")" "1|1|1" "a merge whose message is typed by hand: refused by the note gate as before, and reminded"
git -C "$D" merge --abort 2>/dev/null
stamp "$D" feature/s feature/s >/dev/null
OUT=$(FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-ff feature/s -m "Merge work into feature/x" 2>&1); RC=$?
say "$RC|$(git -C "$D" log -1 --format=%s)|$(grep -c 'subject starts "Merge work into feature/x"' <<<"$OUT")" "0|Merge work into feature/x|1" "…stamped and authorised, a hand-typed Merge subject: lands, and reminded"
git -C "$D" -c core.hooksPath=/dev/null reset -q --hard HEAD^ || die "could not undo the merge in $D"
OUT=$(FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge --no-ff --no-edit feature/s 2>&1); RC=$?
say "$RC|$(git -C "$D" log -1 --format=%s)|$(grep -c 'subject starts' <<<"$OUT")" "0|Merge branch 'feature/s' into dev|0" "…git's own merge subject: lands, nothing said"
# After a conflict, git's message carries its comment lines; they are skipped, and git's
# subject says nothing.
git -C "$D" checkout -q -b feature/c1 dev && echo c1 > "$D/f" && git -C "$D" -c core.hooksPath=/dev/null commit -qam "fix: c1" \
  && git -C "$D" checkout -q -b feature/c2 dev && echo c2 > "$D/f" && git -C "$D" -c core.hooksPath=/dev/null commit -qam "fix: c2" \
  || die "could not make two conflicting branches in $D"
git -C "$D" merge --no-ff feature/c1 >/dev/null 2>&1; [ -f "$D/.git/MERGE_HEAD" ] || die "no conflicted merge in $D"
echo resolved > "$D/f"; git -C "$D" add f
ERR=$(cd "$D" && git commit -q --no-edit 2>&1 >/dev/null); RC=$?
say "$RC|$(git -C "$D" log -1 --format=%s)|$ERR" "0|Merge branch 'feature/c1' into feature/c2|" "…a conflict resolved and committed with git's message: nothing said"
rm -rf "$D"

echo "…against the list as committed at HEAD:"
# cconf <value>: the conf committed in $D, hooks off — the commit that sets the list is not
# the subject here.
cconf() { printf 'CHANGE_TYPES=%s\n' "$1" > "$D/.flight-rules/conf"; git -C "$D" add .flight-rules/conf
          git -C "$D" -c core.hooksPath=/dev/null commit -q -m "chore: conf" || die "could not commit the conf in $D"; }
D=$(mkrepo 2>/dev/null); git -C "$D" checkout -q -b feature/l dev
printf 'CHANGE_TYPES=feature fix refactor test docs chore feat\n' > "$D/.flight-rules/conf"
cm -m "feat: x"
say "$RC|$(reminded 'feat: x')" "0|1" "feat added in the working tree only: feat: x is still reminded (HEAD's conf is read)"
cconf "feature fix refactor test docs chore feat"
cm -m "feat: x"; say "$RC|$SUBJ|$ERR" "0|feat: x|" "…committed: feat: x says nothing"
cm -m "perf: x"
say "$RC|$(reminded 'perf: x')|$(grep -cxF '    feature:  fix:  refactor:  test:  docs:  chore:  feat:  ci:' <<<"$ERR")" "0|1|1" "…perf: x is reminded, feat: among the words in force"
cconf "feat"
cm -m "fix: x"
say "$RC|$(reminded 'fix: x')|$(grep -cxF '    feat:  ci:' <<<"$ERR")" "0|1|1" "CHANGE_TYPES=feat replaces the list: fix: x is reminded, the words feat: and ci:"
cconf "feature fix ci"
cm -m "wip"
say "$RC|$(grep -cxF '    feature:  fix:  ci:' <<<"$ERR")" "0|1" "ci named in the list as well: listed once in the words (cuts review, V3)"
cconf "off"; cm -m "feat: x"; say "$RC|$SUBJ|$ERR" "0|feat: x|" "off: feat: x says nothing"
# The conf read is HEAD's in the checkout git runs the hook in: a linked worktree on a
# branch whose conf says otherwise is judged by its own (#235's /dg, run 4: Q3).
git -C "$D" worktree add -q "$D/wt" -b feature/w dev >/dev/null 2>&1 || die "could not add a worktree in $D"
[ "$(git -C "$D/wt" rev-parse --show-toplevel)" = "$D/wt" ] || die "the worktree in $D is not its own checkout"
DM=$D; D="$D/wt"
cm -m "feat: x"
say "$RC|$(reminded 'feat: x')" "0|1" "…a worktree on a branch without the off: reminded, its own HEAD's conf read, not the main checkout's"
D=$DM; git -C "$D" worktree remove --force "$D/wt"
cconf "none"; cm -m "wip"; say "$RC|$SUBJ|$ERR" "0|wip|" "none, as off: wip says nothing"
for v in 'feat:|feat:' 'feature off|off' 'feature *|*'; do
  cconf "${v%|*}"
  cm -m "fix: allowed"
  say "$RC|$SUBJ|$(nbroken "${v#*|}")|$(nrem)" "0|fix: allowed|1|0" "CHANGE_TYPES=${v%|*} committed: an allowed subject commits, warned of the value, naming ${v#*|}"
  cm -m "wip"
  say "$RC|$SUBJ|$(nbroken "${v#*|}")|$(nrem)|$(grep -c 'no commit subject is checked' <<<"$ERR")" "0|wip|1|0|1" "…an unlisted one commits too, warned of the value and not of the subject"
done
git -C "$D" checkout -q dev && git -C "$D" -c core.hooksPath=/dev/null commit -q --allow-empty -m "chore: on dev" && git -C "$D" checkout -q feature/l \
  || die "could not move dev in $D"
OUT=$(git -C "$D" merge --no-ff dev -m "merge dev" 2>&1); RC=$?
say "$RC|$(grep -c 'flight-rules: CHANGE_TYPES' <<<"$OUT")|$(grep -c 'subject starts' <<<"$OUT")" "0|1|0" "…and a merge there is warned of the value, as every commit is, and not of its subject"
rm -rf "$D" "$M"

finish
