#!/usr/bin/env bash
# Tests for the reference-transaction hook — the ref gate.
#
# Every violation case runs TWICE: once with the hook installed and once without.
# It must be blocked with the hook and SUCCEED without it. A case that fails both
# ways proves nothing — git refuses `branch -f` on a checked-out branch all by
# itself, and an earlier draft of this suite "passed" on exactly that. The findings
# this hook closes were all invisible to string-level reasoning, so the assertions
# are on where the ref actually landed. Run: ./ref-gate.test.sh

set -uo pipefail
HOOK_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/reference-transaction"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../test-lib.sh" || exit 2
# The machine's own git config is not the fixture's: a global core.hooksPath that holds
# hooks ran them in every repository here, the "bare" ones meant to run none, and their
# output went into the path make_repo prints, aborting the suite (0.30.0 release review,
# T5). GIT_CONFIG_SYSTEM as well as NOSYSTEM, as in merge-gate.test.sh. Every repository
# here sets its own identity.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL=/dev/null
TMPROOT=$(tmpd)
trap 'rm -rf "$TMPROOT"' EXIT


# A clone of a bare upstream: two commits on main, plus feature/x off-upstream.
# $1: conf body, "default", or "none". $2: "armed" (default) or "bare" (no hook).
# OBJ_FMT=sha256 in its environment: a SHA-256 repository and clone (#232); unset, git's
# default.
make_repo() {
    local conf="${1:-default}" armed="${2:-armed}" base up d
    base=$(mktemp -d "$TMPROOT/r.XXXXXX"); up="$base/up.git"; d="$base/repo"
    git init -q --bare ${OBJ_FMT:+--object-format="$OBJ_FMT"} -b main "$up" || die "git init --bare failed in $up"
    # 2>/dev/null was hiding git's "you appear to have cloned an empty repository"
    # note — and, with it, an actual clone failure. Silence the note, keep the status.
    git clone -q "$up" "$d" 2>/dev/null || die "git clone of $up failed"
    [ -d "$d/.git" ] || die "clone reported success but $d/.git is not there"
    [ -z "${OBJ_FMT:-}" ] || [ "$(git -C "$d" rev-parse --show-object-format 2>/dev/null)" = "$OBJ_FMT" ] \
        || die "the clone in $d is not $OBJ_FMT"
    git -C "$d" config user.email t@t.t
    git -C "$d" config user.name t
    git -C "$d" config merge.ff false
    if [ "$conf" != "none" ]; then
        mkdir -p "$d/.flight-rules"
        if [ "$conf" = "default" ]; then
            printf 'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=^main$\n' > "$d/.flight-rules/conf"
        else
            printf '%s\n' "$conf" > "$d/.flight-rules/conf"
        fi
    fi
    echo base > "$d/f.txt"; git -C "$d" add -A; git -C "$d" commit -qm "chore: base"
    git -C "$d" push -q origin main
    echo second > "$d/s.txt"; git -C "$d" add -A; git -C "$d" commit -qm "chore: second"
    git -C "$d" push -q origin main
    git -C "$d" checkout -qb feature/x
    echo feat > "$d/g.txt"; git -C "$d" add -A; git -C "$d" commit -qm "feature: x"
    git -C "$d" checkout -q main
    if [ "$armed" = "armed" ]; then
        mkdir -p "$base/hooks"
        cp "$HOOK_SRC" "$base/hooks/reference-transaction"
        chmod +x "$base/hooks/reference-transaction"
        git -C "$d" config core.hooksPath "$base/hooks"
    fi
    git -C "$d" fetch -q origin
    # What every assertion below assumes exists. Checked once here rather than
    # rediscovered as eight confusing failures.
    git -C "$d" rev-parse --verify -q main >/dev/null        || die "no main in the fixture"
    git -C "$d" rev-parse --verify -q origin/main >/dev/null || die "no origin/main in the fixture"
    git -C "$d" rev-parse --verify -q feature/x >/dev/null   || die "no feature/x in the fixture"
    printf '%s' "$d"
}

# Did main end up somewhere that is NOT on origin/main?
escaped() {
    local d="$1" head up
    head=$(git -C "$d" rev-parse main 2>/dev/null) || return 1
    up=$(git -C "$d" rev-parse origin/main 2>/dev/null) || return 1
    git -C "$d" merge-base --is-ancestor "$head" "$up" 2>/dev/null && return 1
    return 0
}

# violation <desc> <setup-fn> <action-fn>
# setup/action take the repo dir. Asserts: escapes WITHOUT the hook, does not WITH it.
violation() {
    local desc="$1" setup="$2" action="$3" d_bare d_armed bare_escaped armed_escaped
    d_bare=$(make_repo default bare);  "$setup" "$d_bare";  "$action" "$d_bare"  >/dev/null 2>&1
    escaped "$d_bare"  && bare_escaped=yes  || bare_escaped=no
    d_armed=$(make_repo default armed); "$setup" "$d_armed"; "$action" "$d_armed" >/dev/null 2>&1
    escaped "$d_armed" && armed_escaped=yes || armed_escaped=no

    if [ "$bare_escaped" = "no" ]; then
        FAIL=$((FAIL+1))
        printf '  ❌ %s\n     INVALID TEST: does not move the ref even without the hook\n' "$desc"
    elif [ "$armed_escaped" = "yes" ]; then
        FAIL=$((FAIL+1))
        printf '  ❌ %s\n     the hook did not stop it\n' "$desc"
    else
        PASS=$((PASS+1)); printf '  ✅ %s\n' "$desc"
    fi
}

# allowed <desc> <action-fn> — must exit 0 and must not strand main off-upstream.
allowed() {
    local desc="$1" action="$2" d rc
    d=$(make_repo default armed)
    "$action" "$d" >/dev/null 2>&1; rc=$?
    if [ $rc -ne 0 ]; then
        FAIL=$((FAIL+1)); printf '  ❌ %s\n     command failed (exit %s) with the hook installed\n' "$desc" "$rc"
    elif escaped "$d"; then
        FAIL=$((FAIL+1)); printf '  ❌ %s\n     left main off-upstream\n' "$desc"
    else
        PASS=$((PASS+1)); printf '  ✅ %s\n' "$desc"
    fi
}

nosetup() { :; }
# `branch -f` and `update-ref` need main NOT to be the checked-out branch, or git
# refuses on its own and the case would pass without proving anything.
off_main() { git -C "$1" checkout -q feature/x; }

a_commit()      { cd "$1" && echo a >> f.txt && git add f.txt && git commit -m "chore: direct"; }
a_cherrypick()  { git -C "$1" cherry-pick "$(git -C "$1" rev-parse feature/x)"; }
a_revert()      { git -C "$1" revert --no-edit HEAD; }
a_branchf()     { git -C "$1" branch -f main "$(git -C "$1" rev-parse feature/x)"; }
a_updateref()   { git -C "$1" update-ref refs/heads/main "$(git -C "$1" rev-parse feature/x)"; }
a_merge()       { git -C "$1" merge feature/x; }
a_resethard()   { git -C "$1" reset --hard "$(git -C "$1" rev-parse feature/x)"; }
a_rebase()      { git -C "$1" rebase feature/x; }

echo "Every write path onto a PR-only branch (blocked with the hook, works without):"
violation "F3: plain commit on main"        nosetup  a_commit
violation "F2: cherry-pick onto main"       nosetup  a_cherrypick
violation "F2: revert on main"              nosetup  a_revert
violation "F4: branch -f main"              off_main a_branchf
violation "F4: update-ref main"             off_main a_updateref
violation "F1: clean local merge into main" nosetup  a_merge
violation "reset --hard onto a feature sha" nosetup  a_resethard
violation "rebase main onto a feature"      nosetup  a_rebase

echo "F1 again — the path that skips every commit-time merge hook:"
# A CONFLICTED merge: git stops before creating the merge commit, so pre-merge-commit
# never fires and the finishing commit is an ordinary one. Open in every layer until now.
s_conflict() {
    local d="$1"
    git -C "$d" checkout -qb feature/conf
    echo theirs > "$d/f.txt"; git -C "$d" add -A; git -C "$d" commit -qm "feature: conflicting"
    git -C "$d" checkout -q main
    echo ours > "$d/f.txt"; git -C "$d" add -A; git -C "$d" commit -qm "chore: ours" >/dev/null 2>&1
    git -C "$d" merge feature/conf >/dev/null 2>&1
    echo resolved > "$d/f.txt"; git -C "$d" add f.txt
}
a_finish() { git -C "$1" commit -m "Merge branch 'feature/conf'"; }
violation "conflicted merge, finishing commit" s_conflict a_finish

echo "The sanctioned operations must still work:"
x_pull()      { git -C "$1" reset -q --hard HEAD~1 && git -C "$1" pull --ff-only origin main; }
x_fetch()     { git -C "$1" fetch origin; }
x_featwork()  { cd "$1" && git checkout -q feature/x && echo q > q.txt && git add q.txt && git commit -m "feature: q"; }
x_worktree()  { git -C "$1" worktree add "$1/../wt" -b feature/wt; }
x_branchnew() { git -C "$1" branch feature/new; }
# Deleting the PR-only branch itself: a branch that is not PR-only never reaches the
# deletion exemption, so deleting one tested nothing it does not test above.
x_branchdel() { git -C "$1" checkout -q feature/x && git -C "$1" branch -D main; }
x_checkout()  { git -C "$1" checkout main; }
allowed "pull --ff-only onto the reviewed head" x_pull
allowed "fetch"                                 x_fetch
allowed "commit on a feature branch"            x_featwork
allowed "worktree add -b"                       x_worktree
allowed "create a branch"                       x_branchnew
allowed "delete the PR-only branch locally"     x_branchdel
allowed "checkout main"                         x_checkout

echo "Scope — only PR-only branches are gated:"
D=$(make_repo "PR_ONLY_BRANCHES=^main\$" armed)
git -C "$D" checkout -qb dev 2>/dev/null
git -C "$D" push -q origin dev 2>/dev/null; git -C "$D" fetch -q origin
BEFORE=$(git -C "$D" rev-parse dev)
git -C "$D" merge feature/x >/dev/null 2>&1
if [ "$(git -C "$D" rev-parse dev)" != "$BEFORE" ]; then
    PASS=$((PASS+1)); printf '  ✅ a non-PR-only branch still takes a local merge\n'
else
    FAIL=$((FAIL+1)); printf '  ❌ a non-PR-only branch was gated\n'
fi

echo "Configuration:"
conf_case() { # <desc> <conf|env:VAL> <expect: blocked|allowed>
    local desc="$1" conf="$2" expect="$3" d got
    if [ "${conf#env:}" != "$conf" ]; then
        d=$(make_repo default armed); off_main "$d"
        env FLIGHT_RULES_PR_ONLY_BRANCHES="${conf#env:}" \
            git -C "$d" branch -f main "$(git -C "$d" rev-parse feature/x)" >/dev/null 2>&1
    else
        d=$(make_repo "$conf" armed); off_main "$d"
        git -C "$d" branch -f main "$(git -C "$d" rev-parse feature/x)" >/dev/null 2>&1
    fi
    escaped "$d" && got=allowed || got=blocked
    if [ "$got" = "$expect" ]; then
        PASS=$((PASS+1)); printf '  ✅ %s\n' "$desc"
    else
        FAIL=$((FAIL+1)); printf '  ❌ %s\n     expected %s, got %s\n' "$desc" "$expect" "$got"
    fi
}
# Same defect, other layer: a commented value stopped gating.
conf_case "trailing comment still gates"  "PR_ONLY_BRANCHES=^main\$   # via PR only"  blocked
# PROTECTED_BRANCHES=off is the opt-out the docs and the guard's own block message name.
# It disabled only the agent guard, so a project that took the documented opt-out still
# had git refusing every move — citing a key the owner never set.
conf_case "PROTECTED_BRANCHES=off opts out here too" "PROTECTED_BRANCHES=off"  allowed
# `none` is `off` to the guard, session-start, post-merge and the doctor; here too (0.28.0
# release review).
conf_case "PROTECTED_BRANCHES=none is off here too"  "PROTECTED_BRANCHES=none" allowed
# …and from the environment, which comes first for every key.
d=$(make_repo default armed); off_main "$d"
FLIGHT_RULES_PROTECTED_BRANCHES=off git -C "$d" branch -f main feature/x >/dev/null 2>&1
say "$(escaped "$d" && echo moved)" "moved" "FLIGHT_RULES_PROTECTED_BRANCHES=off in the environment opts out too"

# …and PR_ONLY_BRANCHES=none is off, not a pattern: read as one it matches none-x
# (0.28.0 fix review).
d=$(make_repo "$(printf 'PR_ONLY_BRANCHES=none\nPROTECTED_BRANCHES=^(main|none-x)$')" armed)
git -C "$d" branch none-x main && git -C "$d" push -q origin none-x 2>/dev/null || die "could not push none-x"
git -C "$d" branch -f none-x feature/x >/dev/null 2>&1
say "$(git -C "$d" rev-parse none-x)" "$(git -C "$d" rev-parse feature/x)" "PR_ONLY_BRANCHES=none: none-x moves off its upstream"

conf_case "PR_ONLY_BRANCHES=off disables the gate" "PR_ONLY_BRANCHES=off"      allowed
# …and is no pattern: read as one it matched every branch with "off" in its name, which
# main is not, so this case pushes one and commits on it.
d=$(make_repo "PR_ONLY_BRANCHES=off" armed); git -C "$d" checkout -q -b feature/offline
git -C "$d" push -q origin feature/offline 2>/dev/null && git -C "$d" fetch -q origin || die "could not push feature/offline"
git -C "$d" commit -q --allow-empty -m "feature: more" >/dev/null 2>&1; RC=$?
say "$RC$([ "$(git -C "$d" rev-parse feature/offline)" != "$(git -C "$d" rev-parse origin/feature/offline)" ] && echo moved)" "0moved" "…a pushed feature/offline takes a commit"
conf_case "a conf naming another branch"           "PR_ONLY_BRANCHES=^nope\$"  allowed
conf_case "env override wins"                      "env:^nothing\$"            allowed
# A pattern that does not compile matches every branch, not none: grep exits 2 for it,
# which read as "no match" and let main move off its upstream (#103).
conf_case "a PR_ONLY_BRANCHES that does not compile gates main" "PR_ONLY_BRANCHES=^(main" blocked
conf_case "…from the environment too"                "env:^(main"                blocked
# Case-insensitively, as the agent guard matches (#103 review).
conf_case "PR_ONLY_BRANCHES=^MAIN\$ gates main"        "PR_ONLY_BRANCHES=^MAIN\$"  blocked
# grep read a pattern starting with `-` as an option, exited 2, and gated every branch.
conf_case "a pattern starting with - is a pattern"   "PR_ONLY_BRANCHES=-x|^nope\$" allowed
D=$(make_repo "PR_ONLY_BRANCHES=^(main" armed); off_main "$D"
OUT=$(git -C "$D" branch -f main "$(git -C "$D" rev-parse feature/x)" 2>&1); RC=$?
if [ "$RC" -ne 0 ] && grep -qF 'PR_ONLY_BRANCHES DOES NOT COMPILE' <<<"$OUT" && grep -qF '^(main' <<<"$OUT" \
   && grep -qF "FLIGHT_RULES_PR_ONLY_BRANCHES='<pattern>' <the same command>" <<<"$OUT" \
   && grep -qF 'if main is not a branch it means' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ …refused naming the pattern, with the command that lands its fix\n'
else
    FAIL=$((FAIL+1)); printf '  ❌ …refused naming the pattern (rc=%s)\n%s\n' "$RC" "$OUT"
fi
# On main, a branch the pattern means, the pattern meant is refused as well: the go-ahead
# row is the way through, and it was not printed (#176 fix review, W4).
say "$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "1" "…and the box prints the command that goes ahead"
# A branch -f leaves nothing in progress, so the line saying so stays out; printed
# always, it would send a person after an operation that is not there (#176 fix
# review, Y2). The refusal above is over this same run.
say "$(grep -c 'still in progress' <<<"$OUT")" "0" "…and does not say anything is still in progress"
OUT=$(FLIGHT_RULES_GO_AHEAD=1 git -C "$D" branch -f main "$(git -C "$D" rev-parse feature/x)" 2>&1); RC=$?
say "$RC$(git -C "$D" rev-parse main)" "0$(git -C "$D" rev-parse feature/x)" "…which moves main"
git -C "$D" branch -f main origin/main || die "could not put main back"
# A pattern bash's regcomp refuses does not compile here either, as commit-msg and the
# agent guard read it: GNU grep took `*-prod` and `{1` literally and matched no branch,
# so on Linux main moved; `(?:` BSD grep matches, so on macOS the refusal did not name
# the pattern (#176).
for pat in '*-prod' '^main-{1' '^(?:main)$'; do
    D2=$(make_repo "PR_ONLY_BRANCHES=$pat" armed); off_main "$D2"
    OUT=$(git -C "$D2" branch -f main "$(git -C "$D2" rev-parse feature/x)" 2>&1); RC=$?
    say "$([ "$RC" -ne 0 ] && echo refused)$(escaped "$D2" && echo moved)$(grep -c 'PR_ONLY_BRANCHES DOES NOT COMPILE' <<<"$OUT")" "refused1" "PR_ONLY_BRANCHES $pat: main is refused, naming the pattern"
done
# Every branch with an upstream, not only the one the pattern meant: feature/x, pushed.
git -C "$D" checkout -q feature/x; git -C "$D" push -q origin feature/x 2>/dev/null || die "could not push feature/x"
git -C "$D" fetch -q origin
echo more >> "$D/g.txt"; git -C "$D" add -A
git -C "$D" commit -qm "feature: more" >/dev/null 2>&1; RC=$?
if [ "$RC" -ne 0 ] && [ "$(git -C "$D" rev-parse feature/x)" = "$(git -C "$D" rev-parse origin/feature/x)" ]; then
    PASS=$((PASS+1)); printf '  ✅ …and a pushed feature branch is gated as well\n'
else
    FAIL=$((FAIL+1)); printf '  ❌ …a pushed feature branch moved off its upstream (rc=%s)\n' "$RC"
fi
# The way out the refusal prints: the pattern meant, in the environment, for that one
# command. It lifts the gate where that pattern does not reach — here feature/x.
FLIGHT_RULES_PR_ONLY_BRANCHES='^main$' git -C "$D" commit -qm "feature: more" >/dev/null 2>&1; RC=$?
if [ "$RC" -eq 0 ] && [ "$(git -C "$D" rev-parse feature/x)" != "$(git -C "$D" rev-parse origin/feature/x)" ]; then
    PASS=$((PASS+1)); printf '  ✅ …and the pattern meant, in the environment, lifts it for that command\n'
else
    FAIL=$((FAIL+1)); printf '  ❌ …the pattern meant, in the environment, did not lift it (rc=%s)\n' "$RC"
fi
# An update that moves nothing is no move. With feature/x now ahead of its upstream,
# `reset --hard HEAD` and `merge --abort` write it to the value it has, and were refused
# as moves off origin/feature/x, leaving no undo (#103 review).
AHEAD=$(git -C "$D" rev-parse feature/x)
git -C "$D" branch side origin/feature/x
git -C "$D" checkout -q side; echo theirs > "$D/g.txt"; git -C "$D" commit -qam "feature: side" >/dev/null 2>&1 \
  || die "could not commit on side"
git -C "$D" checkout -q feature/x
git -C "$D" merge side >/dev/null 2>&1 && die "the merge of side was meant to conflict"
git -C "$D" merge --abort >/dev/null 2>&1
say "$?" "0" "…but git merge --abort on it, ahead of its upstream, is not refused"
say "$(git -C "$D" rev-parse feature/x)" "$AHEAD" "…and feature/x stays where it was"
echo again >> "$D/g.txt"; git -C "$D" add -A
git -C "$D" commit -qm "feature: again" >/dev/null 2>&1; RC=$?
say "$([ "$RC" -ne 0 ] && git -C "$D" rev-parse feature/x)" "$AHEAD" "…while a commit that does move it is still refused"
# A refused cherry-pick stays in progress, so "the same command" again fails there; the
# refusal names --continue, and that, with the pattern meant, lands it (#103 review).
git -C "$D" reset -q --hard HEAD >/dev/null 2>&1 || die "could not clear feature/x"
git -C "$D" checkout -q -b pick feature/x; echo p > "$D/p.txt"; git -C "$D" add -A
git -C "$D" commit -qm "feature: p" >/dev/null 2>&1 || die "could not commit on pick"
git -C "$D" checkout -q feature/x
OUT=$(git -C "$D" cherry-pick pick 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && git -C "$D" rev-parse feature/x)" "$AHEAD" "…a cherry-pick onto it is refused"
say "$(grep -cF "FLIGHT_RULES_PR_ONLY_BRANCHES='<pattern>' git cherry-pick --continue" <<<"$OUT")" "1" "…naming its --continue, with the pattern meant"
FLIGHT_RULES_PR_ONLY_BRANCHES='^main$' GIT_EDITOR=true git -C "$D" cherry-pick --continue >/dev/null 2>&1
say "$?" "0" "…which, with the pattern meant, lands it"
say "$(git -C "$D" rev-parse feature/x^)" "$AHEAD" "…on feature/x"
# A refused merge stays in progress too, and "the same command" again fails with "You
# have not concluded your merge"; git commit --no-edit concludes it (0.27.0 release review).
AHEAD=$(git -C "$D" rev-parse feature/x)
git -C "$D" checkout -q -b mrg feature/x; echo m > "$D/m.txt"; git -C "$D" add -A
git -C "$D" commit -qm "feature: m" >/dev/null 2>&1 || die "could not commit on mrg"
git -C "$D" checkout -q feature/x
OUT=$(git -C "$D" merge --no-ff mrg -m "merge mrg" 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && git -C "$D" rev-parse feature/x)" "$AHEAD" "…a merge into it is refused"
[ -f "$(git -C "$D" rev-parse --absolute-git-dir)/MERGE_HEAD" ] || die "the refused merge left no MERGE_HEAD: the case below tests nothing"
say "$(grep -cF "FLIGHT_RULES_PR_ONLY_BRANCHES='<pattern>' git commit --no-edit" <<<"$OUT")$(grep -c 'What it refused is still in progress' <<<"$OUT")" "11" "…naming the commit that concludes it, and saying it is in progress"
FLIGHT_RULES_PR_ONLY_BRANCHES='^main$' git -C "$D" merge --no-ff mrg -m "merge mrg" >/dev/null 2>&1
say "$?" "128" "…as the same command again fails"
FLIGHT_RULES_PR_ONLY_BRANCHES='^main$' git -C "$D" commit --no-edit >/dev/null 2>&1
say "$?" "0" "…while git commit --no-edit, with the pattern meant, lands it"
say "$(git -C "$D" rev-parse feature/x^1)" "$AHEAD" "…as a merge on feature/x"
conf_case "no conf at all falls back to ^main\$"   "none"                      blocked

# The working-tree conf must NOT lift the gate: editing it is the bypass the agent
# guard's own block message advertises, and this hook is the backstop for that.
D=$(make_repo default armed); off_main "$D"
printf 'PR_ONLY_BRANCHES=^nothing$\n' > "$D/.flight-rules/conf"
git -C "$D" branch -f main "$(git -C "$D" rev-parse feature/x)" >/dev/null 2>&1
if escaped "$D"; then
    FAIL=$((FAIL+1)); printf '  ❌ a working-tree conf edit lifted the gate\n'
else
    PASS=$((PASS+1)); printf '  ✅ a working-tree conf edit does NOT lift the gate\n'
fi

echo "Degrade safely where there is nothing to enforce:"
BASE=$(mktemp -d "$TMPROOT/n.XXXXXX"); D="$BASE/repo"; mkdir -p "$D" "$BASE/hooks"
git init -q -b main "$D" || die "git init failed in $D"
git -C "$D" config user.email t@t.t; git -C "$D" config user.name t
echo x > "$D/f.txt"; git -C "$D" add -A; git -C "$D" commit -qm "chore: base"
cp "$HOOK_SRC" "$BASE/hooks/reference-transaction"; chmod +x "$BASE/hooks/reference-transaction"
git -C "$D" config core.hooksPath "$BASE/hooks"
BEFORE=$(git -C "$D" rev-parse main)
echo y >> "$D/f.txt"; git -C "$D" add -A; git -C "$D" commit -qm "chore: second" >/dev/null 2>&1
if [ "$(git -C "$D" rev-parse main)" != "$BEFORE" ]; then
    PASS=$((PASS+1)); printf '  ✅ a repo with no upstream is not bricked\n'
else
    FAIL=$((FAIL+1)); printf '  ❌ a repo with no upstream was blocked from committing\n'
fi

echo "Only the refusable phase acts:"
for phase in committed aborted; do
    RC=$(printf 'aaa bbb refs/heads/main\n' | bash "$HOOK_SRC" "$phase" >/dev/null 2>&1; echo $?)
    if [ "$RC" = "0" ]; then
        PASS=$((PASS+1)); printf '  ✅ state=%s is a no-op\n' "$phase"
    else
        FAIL=$((FAIL+1)); printf '  ❌ state=%s returned %s\n' "$phase" "$RC"
    fi
done

# route <output>: the route's rows, between "Do this instead" and "# commit there", frames
# and the `cd` row taken off, joined. cd_row <output>: the `cd` row, frame taken off.
route() { sed -n '/Do this instead/,/# commit there/p' <<<"$1" | sed -e '1d' -e '$d' -e 's/^║ *//' -e 's/ *║$//' -e '/^cd /d' | tr '\n' ' ' | sed 's/ *$//'; }
# offline <dir> <output>: the route's rows, its `cd` included, run in <dir> with origin
# unreachable — "ran" or "refused", and whether a branch was cut. In every layout the rows
# are one chain from the `cd` to the add; where the pull or fetch stood alone, the add ran
# off a stale base, exit 0 (U-1), and where the `cd` did, in another repo (T-1).
offline() {
    local d="$1" url rows rc wt
    url=$(git -C "$d" remote get-url origin)
    rows=$(sed -n '/Do this instead/,/# commit there/p' <<<"$2" | sed -e '1d' -e '$d' -e 's/^║ //' -e 's/ *║$//' -e 's|<prefix>/<name>|feature/off|; s|<name>|off|')
    git -C "$d" remote set-url origin "$d/gone.git"
    if (cd "$d" && bash -c "$rows") >/dev/null 2>&1; then rc=ran; else rc=refused; fi
    git -C "$d" remote set-url origin "$url"
    if git -C "$d" rev-parse -q --verify feature/off >/dev/null; then
        echo "$rc branch"   # cut anyway: removed, so the next case starts clean
        wt=$(git -C "$d" worktree list --porcelain | awk '/^worktree /{w=substr($0,10)} $0=="branch refs/heads/feature/off"{print w}')
        { [ -z "$wt" ] || git -C "$d" worktree remove --force "$wt"; } && git -C "$d" branch -q -D feature/off || die "could not remove feature/off in $d"
    else
        echo "$rc none"
    fi
}
cd_row() { grep -A1 'Do this instead' <<<"$1" | sed -n '2s/^║ *//p' | sed 's/ *║$//'; }
echo "The refusal's route starts where the guard and /feature-start start (full release review, S3; 0.29.0 R-1):"
# With no start point the suggested worktree branch was cut from HEAD, the PR-only
# branch itself, into a fixed .flight-rules/worktrees whatever WORKTREE_DIR said.
d=$(make_repo "$(printf 'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=^(main|dev)$\nINTEGRATION_BRANCH=dev\nWORKTREE_DIR=wt')" armed)
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && ! escaped "$d" && echo refused)" "refused" "a commit on main is refused, and main stays on origin/main"
# A clone has only main locally, so dev is made from origin's, tracking it, as
# /feature-start 4 does — a pull printed for "where dev is checked out" had nowhere to
# run, and run on main it moved main (0.29.0 release-fix review, X-1, Z-1).
say "$(route "$OUT")" "git fetch origin && git branch --track dev origin/dev && git worktree add wt/<name> -b <prefix>/<name> dev" "…routing to a branch off a local dev, made from origin's where there is none, in WORKTREE_DIR"
say "$(offline "$d" "$OUT")" "refused none" "…offline, nothing past the fetch runs"
say "$(cd_row "$OUT" | sed "s|'$(cd "$d" && pwd -P)'|<root>|; s|$(cd "$d" && pwd -P)|<root>|")" "cd <root> &&" "…from the repo root, which it names, chained to the rest (Z-4, T-1)"
OUT=$(cd "$d" && FLIGHT_RULES_WORKTREE_DIR=elsewhere/ git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT")" "git fetch origin && git branch --track dev origin/dev && git worktree add elsewhere/<name> -b <prefix>/<name> dev" "…and FLIGHT_RULES_WORKTREE_DIR first, as the guard reads it"
OUT=$(cd "$d" && FLIGHT_RULES_WORKTREE_DIR="my wt" git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT")" "git fetch origin && git branch --track dev origin/dev && git worktree add 'my wt'/<name> -b <prefix>/<name> dev" "…a directory with a space, quoted to paste (fix review, 2026-10-26)"
# A local dev no live worktree holds gets origin's commits only if there are any, chained
# so a refusal (the two diverged) stops the add (W-1; owner, 2026-11-08); a worktree that
# held it and is gone is named, never pruned: git cannot tell one moved from one
# deleted, and a prune clears every worktree it cannot find (W-2, W-3, B-1, C-1..C-4).
CHAIN="git fetch origin && { git merge-base --is-ancestor origin/dev dev || git fetch origin dev:dev; } && git worktree add wt/<name> -b <prefix>/<name> dev"
git -C "$d" branch dev 2>/dev/null
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT")" "$CHAIN" "…a local dev no worktree holds: origin's commits brought in if any, the fetch and the add chained"
say "$(offline "$d" "$OUT")" "refused none" "…offline, nothing past the fetch runs"
say "$(grep -c 'dev is checked out in no live worktree\.' <<<"$OUT") $(grep -c 'stop and ask\.' <<<"$OUT")" "1 1" "…said in prose above the commands, which carry no # or apostrophe (V-1)"
# The route is what an assistant stopped here is told to run, so the agent guard must let
# it through: each row ending in `\`, the continuation rule (#239) refused it (0.30.0
# fix review, Z1). Its rows, the cd included and a name filled in, fed to the guard.
RROWS=$(sed -n '/Do this instead/,/# commit there/p' <<<"$OUT" | sed -e '1d' -e '$d' -e 's/^║ *//' -e 's/ *║$//' -e 's/<name>/fb/g; s/<prefix>/feature/g')
GOUT=$(jq -n --arg c "$RROWS" '{tool_input:{command:$c}}' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$(dirname "$HOOK_SRC")/../agent/pre-commit-check.sh") 2>/dev/null); GRC=$?
say "$GRC$(grep -c '"permissionDecision": *"deny"' <<<"$GOUT")$(grep -c 'git worktree add' <<<"$RROWS")" "001" "…and the route, fed to the agent guard as printed, is allowed"
# The rows pasted into interactive zsh, the macOS default, where a `#` is an argument and
# an apostrophe opens a quote (V-1): with origin's dev a commit ahead, it is brought in
# and the branch cut from it. No hooks in this paste: the gate's own run is above.
if command -v zsh >/dev/null 2>&1; then
    git -C "$d" -c core.hooksPath=/dev/null push -q origin dev || die "could not push dev from $d"
    o=$(dirname "$d")/o; git clone -q "$(dirname "$d")/up.git" "$o" 2>/dev/null || die "could not clone into $o"
    git -C "$o" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m "chore: o" && git -C "$o" push -q origin HEAD:dev || die "could not move origin's dev"
    rows=$(sed -n '/Do this instead/,/# commit there/p' <<<"$OUT" | sed -e '1d' -e '$d' -e 's/^║ //' -e 's/ *║$//' -e 's|<prefix>/<name>|feature/z|; s|<name>|z|')
    (cd "$d" && zsh -f -i <<<"$rows") >/dev/null 2>&1
    say "$(git -C "$d" rev-parse -q --verify feature/z) $(git -C "$d" rev-parse dev)" "$(git -C "$o" rev-parse HEAD) $(git -C "$o" rev-parse HEAD)" "…pasted into interactive zsh: origin's commit brought in, the branch cut from it"
    if git -C "$d" rev-parse -q --verify feature/z >/dev/null; then
        git -C "$d" worktree remove "$d/wt/z" && git -C "$d" branch -q -D feature/z || die "could not remove the zsh case's worktree"
    fi
else
    echo "  ⚠️  no zsh here: the interactive-zsh paste case did not run"
fi
# dev held by a linked worktree: the pull runs there, by path, quoted to paste.
git -C "$d" worktree add -q "$d/../dev wt" dev || die "could not add a worktree for dev in $d"
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT" | sed "s|'$(cd "$d/.." && pwd -P)/dev wt'|<devwt>|; s|'$(cd "$d/.." && pwd)/dev wt'|<devwt>|")" "git -C <devwt> pull --ff --no-rebase origin dev && git worktree add wt/<name> -b <prefix>/<name> dev" "…dev held by a linked worktree: the pull runs there"
say "$(offline "$d" "$OUT")" "refused none" "…offline, nothing past the pull runs"
# A pull in a checkout merges a diverged dev, and a conflict leaves the merge in progress,
# where git says to fix and commit: the prose says to stop and ask (T-2), and to abort
# nothing, since a merge there may be the person's (S-1, Q-1, P-1, O-1). Pinned whole:
# pinned in fragments, a rewording to "abort on any failure" passed (Q-3).
prose() { sed -n "/$1/,/^║ *║\$/p" <<<"$2" | sed -e 's/^║ *//' -e 's/ *║$//' | tr '\n' ' ' | sed 's/ *$//'; }
say "$(prose 'is checked out, so the pull' "$OUT")" "dev is checked out, so the pull runs in that checkout. It brings in the commits origin/dev has that it lacks, if any, merging them if the two diverged. If it fails, stop and ask, and leave whatever it left there to the person." "…said in prose above the commands: on a failure, stop and ask, aborting nothing"
# The person part-way through a merge in the dev worktree, f resolved and g not, which
# git refuses with "an unresolved conflict": the rows, run whole, refuse at the pull, and
# the merge and the resolution are left (Q-1).
w="$d/../dev wt"; nh=(-c core.hooksPath=/dev/null)
{ git -C "$w" "${nh[@]}" checkout -q -b side && echo s > "$w/f" && echo s > "$w/g" && git -C "$w" add f g && git -C "$w" "${nh[@]}" commit -q -m s \
  && git -C "$w" checkout -q dev && echo d > "$w/f" && echo d > "$w/g" && git -C "$w" add f g && git -C "$w" "${nh[@]}" commit -q -m d; } || die "could not make the merge in $w"
git -C "$w" "${nh[@]}" merge -q side >/dev/null 2>&1; git -C "$w" rev-parse -q --verify MERGE_HEAD >/dev/null || die "no merge in progress in $w"
echo resolved > "$w/f" && git -C "$w" add f || die "could not resolve f in $w"
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
rows=$(sed -n '/Do this instead/,/# commit there/p' <<<"$OUT" | sed -e '1d' -e '$d' -e 's/^║ //' -e 's/ *║$//' -e 's|<prefix>/<name>|feature/m|; s|<name>|m|')
say "$( (cd "$d" && bash -c "$rows") >/dev/null 2>&1 && echo ran || echo refused) $(git -C "$d" rev-parse -q --verify feature/m || echo none) $(git -C "$w" rev-parse -q --verify MERGE_HEAD >/dev/null && echo merging) $(cat "$w/f")" "refused none merging resolved" "…and the rows, run anyway, refuse at the pull, the merge and the resolution left"
git -C "$w" merge --abort || die "could not end the merge in $w"
# Moved, with work staged in it, and origin's dev strictly ahead: the rows, run whole,
# stop at git's refusal to fetch into a branch it still counts as checked out, and leave
# the worktree for git worktree repair, which a prune they once ran first had put past
# (B-1, C-4). After the repair, the pull the prose names brings origin's commit in:
# "run it again" was a dead end after a refused merge (C-1).
nh=(-c core.hooksPath=/dev/null)
git -C "$d" "${nh[@]}" push -q -f origin dev || die "could not push dev from $d"
c=$(dirname "$d")/c; git clone -q -b dev "$(dirname "$d")/up.git" "$c" 2>/dev/null \
  && git -C "$c" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m "chore: c" && git -C "$c" "${nh[@]}" push -q origin dev || die "could not move origin's dev ahead"
m="$d/../moved"; echo s > "$w/s" && git -C "$w" add s && mv "$w" "$m" || die "could not move the dev worktree from $w"
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT")" "$CHAIN" "…that worktree moved: git marks it prunable, so it is not pulled in, and not pruned"
gone() { prose 'was checked out at' "$1" | sed "s|'$(cd "$d/.." && pwd -P)/dev wt'|<devwt>|; s|'$(cd "$d/.." && pwd)/dev wt'|<devwt>|"; }
say "$(gone "$OUT")" "dev was checked out at <devwt>, which is gone: moved, on a disk not mounted, or deleted, which git cannot tell apart, so stop and ask. If it was moved, repair it, then pull in it, and run the add below: git worktree repair <new path> git -C <new path> pull --ff --no-rebase origin dev If it was deleted, prune, which clears every worktree git cannot find, then run the commands below: git worktree prune" "…said in prose naming the path: stop and ask; repair and pull if moved, prune if deleted"
rows=$(sed -n '/Do this instead/,/# commit there/p' <<<"$OUT" | sed -e '1d' -e '$d' -e 's/^║ //' -e 's/ *║$//' -e 's|<prefix>/<name>|feature/m|; s|<name>|m|')
dv=$(git -C "$d" rev-parse dev)
err=$( (cd "$d" && bash -c "$rows") 2>&1 >/dev/null) && rc=ran || rc=refused
say "$rc $(grep -c "refusing to fetch into branch 'refs/heads/dev' checked out at" <<<"$err") $(git -C "$d" rev-parse -q --verify feature/m || echo none) $([ "$(git -C "$d" rev-parse dev)" = "$dv" ] && echo kept)" "refused 1 none kept" "…origin's dev ahead: the rows, run whole, refuse at the fetch, as git refuses a branch it counts as checked out, dev and the branch untouched"
say "$(git -C "$d" worktree repair "$m" >/dev/null 2>&1 && git -C "$m" diff --cached --name-only)" "s" "…and leave it to repair, its staged work there"
say "$(git -C "$m" pull -q --ff --no-rebase origin dev >/dev/null 2>&1; git -C "$d" rev-parse dev)" "$(git -C "$c" rev-parse HEAD)" "…then the pull the prose names brings origin's commit in"
# Its .git file gone, the folder left: repair restores it, staged work included, which a
# prune would drop, so the prose says repair (C-2).
M=$(cd "$m" && pwd -P); rm -f "$m/.git"
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT") $(prose 'was checked out at' "$OUT" | sed -E "s#'?$M'?#<m>#g")" "$CHAIN dev was checked out at <m>, whose .git file is missing or broken, so stop and ask. This restores it, staged work included, though git prints an error as it does: git worktree repair <m> Then pull in it, and run the add below: git -C <m> pull --ff --no-rebase origin dev" "…its .git file gone, its folder left: not pulled in, and the prose says repair restores it"
say "$(git -C "$d" worktree repair "$m" >/dev/null 2>&1; git -C "$m" diff --cached --name-only)" "s" "…and repair restores it, its staged work there, though git exits 1"
rm -rf "$m" "$c"
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT") $(grep -c 'which is gone: moved' <<<"$OUT")" "$CHAIN 1" "…and the whole worktree deleted by hand: named as gone, not pulled in, not pruned"
say "$(offline "$d" "$OUT")" "refused none" "…offline, nothing past the fetch runs"
d=$(make_repo default armed)
OUT=$(cd "$d" && git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(route "$OUT")" "git pull --ff --no-rebase origin main && git worktree add .flight-rules/worktrees/<name> -b <prefix>/<name> main" "…with neither set: .flight-rules/worktrees, off the local main, pulled where the root holds it"
say "$(offline "$d" "$OUT")" "refused none" "…offline, nothing past the pull runs"
# The `cd` failing — the repo moved, a slip — stops the rows too: unchained, the pull and
# the add ran in whatever repo the shell was in, and cut a branch there (T-1).
c=$(dirname "$d")/c; git clone -q "$(dirname "$d")/up.git" "$c" 2>/dev/null || die "could not clone into $c"
rows=$(sed -n '/Do this instead/,/# commit there/p' <<<"$OUT" | sed -e '1d' -e '$d' -e 's/^║ //' -e 's/ *║$//' -e 's|<prefix>/<name>|feature/c|; s|<name>|c|')
mv "$d" "$d.moved" || die "could not move $d"
say "$( (cd "$c" && bash -c "$rows") >/dev/null 2>&1; echo $?) $(git -C "$c" rev-parse -q --verify feature/c || echo none)" "1 none" "…the cd failing: nothing runs in the repo the shell is in"
mv "$d.moved" "$d" || die "could not move $d back"
# The prose rows above the route, the longest the box holds, stay inside it.
say "$(sed -n '/is checked out, so the pull/,/Do this instead/p' <<<"$OUT" | awk '{ print length($0) }' | sort -u | wc -l | tr -d ' ')" "1" "…and its prose rows stay inside the box"
# Width in bytes, of the framed rows between the frames: the route rows against the row
# above them. The `cd` row names a temporary path, so it is left out here and has the
# case below. The add is one row, past the frame at the default: split with a
# `\`, the agent guard refused the route as printed (#239; 0.30.0 fix review, Z1), and a
# row too long for the box runs past it (the case below).
say "$(grep -A4 'Do this instead' <<<"$OUT" | grep -v -e '^║   cd ' -e 'worktree add ' | awk '{ print length($0) }' | sort -u | wc -l | tr -d ' ')" "1" "…and its rows but the add stay inside the box"
# A row longer than the box runs on past it unframed; the frame stays where it is (Z-4:
# a long linked-worktree path ran to 161 columns, pushing that row's edge out).
LONG=$(printf 'w%.0s' $(seq 1 80))
OUT=$(cd "$d" && FLIGHT_RULES_WORKTREE_DIR="$LONG" git commit -q --allow-empty -m "chore: direct" 2>&1)
say "$(grep -c "worktree add $LONG" <<<"$OUT") $(grep "worktree add $LONG" <<<"$OUT" | grep -c '║$')" "1 0" "…a row too long for the box is printed, and carries no right edge"
say "$(grep -A4 'Do this instead' <<<"$OUT" | grep -v "^║   cd \|$LONG" | awk '{ print length($0) }' | sort -u | wc -l | tr -d ' ')" "1" "…and the rows around it keep the frame"

echo "A direct move of a protected branch that is not PR-only is warned of, never refused (#115):"
DVCONF=$'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=^(main|dev)$'
# dvrepo [unpushed]: make_repo's, with dev protected and on origin (or not, given
# "unpushed"), checked out; DV_CONF in place of DVCONF, "none" for no conf. The pre-push hook is wired beside the ref gate.
dvrepo() {
    local d; d=$(make_repo "${DV_CONF:-$DVCONF}")
    cp "$(dirname "$HOOK_SRC")/pre-push" "$(dirname "$HOOK_SRC")/flight-rules-chain.sh" "$d/../hooks/" && chmod +x "$d/../hooks/pre-push" \
        || die "could not wire pre-push in $d"
    git -C "$d" branch -q dev main || die "no dev in $d"
    if [ "${1:-}" != unpushed ]; then
        git -C "$d" push -q origin dev 2>/dev/null && git -C "$d" branch -q -u origin/dev dev \
            || die "could not push dev from $d"
    fi
    git -C "$d" checkout -q dev || die "could not check out dev in $d"
    printf '%s' "$d"
}
moved() { grep -c "flight-rules: $2 moves to" <<<"$1"; }
# ahead_on <repo> <branch> [merge]: origin's <branch> ahead by a squash-merged PR (a plain
# commit), or with "merge" by a merged one, pushed from a clone with no hooks; fetched.
ahead_on() {
    local c; c=$(mktemp -d "$TMPROOT/c.XXXXXX")
    git clone -q -b "$2" "$1/../up.git" "$c/c" 2>/dev/null || die "could not clone $2 for $1"
    git -C "$c/c" config user.email t@t.t; git -C "$c/c" config user.name t
    if [ "${3:-}" = merge ]; then
        git -C "$c/c" checkout -q -b pr && git -C "$c/c" commit -q --allow-empty -m "feature: pr" \
            && git -C "$c/c" checkout -q "$2" && git -C "$c/c" merge -q --no-ff -m "Merge pull request #2" pr
    else
        git -C "$c/c" commit -q --allow-empty -m "fix: squash-merged hotfix (#1)"
    fi || die "could not put $2 ahead for $1"
    git -C "$c/c" push -q origin "$2" 2>/dev/null || die "could not push $2 for $1"
    git -C "$1" fetch -q origin || die "could not fetch in $1"
}
# upstream_ahead <repo>: origin's dev one commit ahead, pushed from a second clone.
upstream_ahead() {
    local c; c=$(mktemp -d "$TMPROOT/c.XXXXXX")
    git clone -q -b dev "$1/../up.git" "$c/c" 2>/dev/null || die "could not clone for $1"
    git -C "$c/c" -c user.email=t@t.t -c user.name=t commit -q --allow-empty -m "chore: upstream" \
        && git -C "$c/c" push -q origin dev 2>/dev/null || die "could not push ahead for $1"
}

D=$(dvrepo)
echo a > "$D/a"; git -C "$D" add a
OUT=$(git -C "$D" commit -qm "chore: on dev itself" 2>&1); RC=$?
say "$RC$(git -C "$D" log -1 --format=%s dev)" "0chore: on dev itself" "a commit on dev goes ahead"
say "$(moved "$OUT" dev)" "1" "…warned of"
say "$(grep -cF "dev moves to $(git -C "$D" rev-parse --short dev) (chore: on dev itself), which no merge brought in and origin/dev does not have." <<<"$OUT")" "1" "…naming the commit"
say "$(grep -c 'The move goes ahead; nothing leaves this clone until dev is pushed.' <<<"$OUT")" "1" "…and that it goes ahead"
git -C "$D" reset -q --hard origin/dev
OUT=$(git -C "$D" merge -q --no-ff -m "Merge feature/x" feature/x 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-list --count --merges -1 dev)" "001" "a merge into dev: silent, and made"
git -C "$D" checkout -q main
OUT=$(git -C "$D" branch -f dev feature/x 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "01" "branch -f dev onto a feature branch: warned"
OUT=$(git -C "$D" branch -f dev origin/dev 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse dev)" "00$(git -C "$D" rev-parse origin/dev)" "…and back onto origin/dev: silent"
upstream_ahead "$D"
# The route's own command: origin/dev moves in the same transaction as dev, so read
# before it lands it lacked what the fetch brought.
OUT=$(git -C "$D" fetch origin dev:dev 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" log -1 --format=%s dev)" "00chore: upstream" "fetch origin dev:dev, origin ahead: silent, and dev brought up"
git -C "$D" checkout -q dev; git -C "$D" reset -q --hard HEAD~1
OUT=$(git -C "$D" pull -q --ff --no-rebase origin dev 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" log -1 --format=%s dev)" "00chore: upstream" "a fast-forward pull: silent"
# …and one onto a commit dev has never held, so its reflog does not cover it.
D2=$(dvrepo); upstream_ahead "$D2"
OUT=$(git -C "$D2" pull -q --ff --no-rebase origin dev 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D2" log -1 --format=%s dev)" "00chore: upstream" "a fast-forward pull onto a commit dev has never held: silent"
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES=off git -C "$D" commit -q --allow-empty -m "chore: off" 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "00" "PROTECTED_BRANCHES=off: silent"
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES='^(main|dev' git -C "$D" commit -q --allow-empty -m "chore: broken" 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(grep -c 'is not a pattern that compiles, so every branch is taken as protected' <<<"$OUT")" "011" "a protected pattern that does not compile: warned, and says so"
# …and one only bash's regcomp refuses: GNU grep matched no branch, so on Linux this was
# silent; BSD grep matches `(?:dev)`, so on macOS it did not say why (#176).
for pat in '*-prod' '^(?:dev)$'; do
    OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES=$pat git -C "$D" commit -q --allow-empty -m "chore: broken" 2>&1); RC=$?
    say "$RC$(moved "$OUT" dev)$(grep -c 'is not a pattern that compiles, so every branch is taken as protected' <<<"$OUT")" "011" "…$pat too"
done
git -C "$D" checkout -q feature/x; git -C "$D" push -q origin feature/x 2>/dev/null
OUT=$(git -C "$D" commit -q --allow-empty -m "feature: more" 2>&1); RC=$?
say "$RC$(moved "$OUT" feature/x)" "00" "a commit on a branch that is not protected: silent"
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" checkout -q main 2>&1 && FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" commit -q --allow-empty -m "chore: main" 2>&1); RC=$?
say "$RC$(moved "$OUT" main)" "01" "PR_ONLY_BRANCHES=off: main is only protected, so a commit there is warned of, not refused"
git -C "$D" checkout -q -b kickoff; git -C "$D" push -q origin kickoff 2>/dev/null
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" commit -q --allow-empty -m "chore: kickoff" 2>&1); RC=$?
say "$RC" "0" "…and off is not a pattern: a branch named kickoff is not taken as PR-only"
# Each shape of a direct move, on a fresh dev (AGENTS.md: cross the shapes, do not sample
# them). merge-amend and ff-merge-tip land on a merge that was not made on dev: any merge
# was waved through, and both were silent (#144 review, E-1).
for shape in amend merge-amend cherry-pick revert squash reset update-ref ff-merge ff-merge-tip; do
    D=$(dvrepo)
    case "$shape" in
        merge-amend)
            git -C "$D" merge -q --no-ff -m "Merge feature/x" feature/x 2>/dev/null || die "merge failed in $D" ;;
        revert)
            echo r > "$D/r"; git -C "$D" add r; git -C "$D" commit -qm "chore: to revert" 2>/dev/null
            git -C "$D" push -q origin dev 2>/dev/null || die "push failed in $D" ;;
        ff-merge-tip)
            upstream_ahead "$D"; git -C "$D" pull -q --ff --no-rebase origin dev 2>/dev/null || die "pull failed in $D"
            git -C "$D" checkout -q -b feature/w feature/x
            git -C "$D" merge -q --no-ff -m "Merge dev into feature/w" dev 2>/dev/null || die "back-merge failed in $D"
            git -C "$D" checkout -q dev ;;
    esac
    case "$shape" in
        amend|merge-amend) OUT=$(git -C "$D" commit -q --amend --allow-empty -m "chore: amended" 2>&1); RC=$? ;;
        # -x: a pick onto feature/x's own parent in the same second is feature/x itself.
        cherry-pick)  OUT=$(git -C "$D" cherry-pick -x feature/x 2>&1); RC=$? ;;
        revert)       OUT=$(git -C "$D" revert --no-edit HEAD 2>&1); RC=$? ;;
        squash)       OUT=$({ git -C "$D" merge -q --squash --ff feature/x && git -C "$D" commit -qm "chore: squashed"; } 2>&1); RC=$? ;;
        reset)        OUT=$(git -C "$D" reset -q --hard feature/x 2>&1); RC=$? ;;
        update-ref)   OUT=$(git -C "$D" update-ref refs/heads/dev feature/x 2>&1); RC=$? ;;
        ff-merge)     OUT=$(git -C "$D" merge -q --ff-only feature/x 2>&1); RC=$? ;;
        ff-merge-tip) OUT=$(git -C "$D" merge -q --ff-only feature/w 2>&1); RC=$? ;;
    esac
    say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-list --count origin/dev..dev | grep -c '^[1-9]')" "011" "$shape onto dev: warned, and it moved"
done
D=$(dvrepo)
git -C "$D" merge -q --no-ff -m "Merge feature/x" feature/x 2>/dev/null || die "merge failed in $D"
upstream_ahead "$D"; PRE=$(git -C "$D" rev-parse dev)
OUT=$(git -C "$D" pull -q --no-rebase origin dev 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-list --count --merges -1 dev)$(git -C "$D" rev-parse 'dev^1')" "001$PRE" "a diverged pull, a merge made on dev: silent, and made"
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES='^DEV$' git -C "$D" commit -q --allow-empty -m "chore: case" 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "01" "a protected pattern in another case: matched, and warned"
# A value dev has held, by its own reflog, is not a direct move: undoing the later of two
# local merges lands on a merge whose first parent is not where dev is, and so does
# redoing it (#144 fix reviews, F-1, H-1).
D=$(dvrepo); git -C "$D" checkout -q -b feature/a main; git -C "$D" commit -q --allow-empty -m "feature: a"
git -C "$D" checkout -q dev
git -C "$D" merge -q --no-ff -m "Merge feature/x" feature/x && M1=$(git -C "$D" rev-parse dev) \
    && git -C "$D" merge -q --no-ff -m "Merge feature/a" feature/a && M2=$(git -C "$D" rev-parse dev) \
    || die "merges failed in $D"
OUT=$(git -C "$D" reset -q --hard HEAD^ 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse dev)" "00$M1" "undoing the later of two local merges: silent, and undone"
OUT=$(git -C "$D" reset -q --hard ORIG_HEAD 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse dev)" "00$M2" "…redoing it with ORIG_HEAD: silent, and redone"
git -C "$D" reset -q --hard origin/dev
OUT=$(git -C "$D" reset -q --hard 'HEAD@{1}' 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse dev)" "00$M2" "…restoring both after a reset to origin/dev, with @{1}: silent, and restored"
git -C "$D" checkout -q main
OUT=$(git -C "$D" branch -f dev "$M1" 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse dev)" "00$M1" "…branch -f dev back to the first merge, from main: silent"
git -C "$D" checkout -q dev
OUT=$(git -C "$D" reset -q --hard HEAD^2 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "01" "…but dev onto the tip of the branch it merged, which HEAD has held and dev has not: warned"
# Brought up to a release merge on main, reviewed there (#144 fix review, F-2). A hotfix
# first, so the merge's first parent is not where dev is.
D=$(dvrepo); ahead_on "$D" main; ahead_on "$D" main merge
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" merge -q --ff-only origin/main 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "01" "dev fast-forwarded to a merge on main, with PR_ONLY_BRANCHES=off: warned"
git -C "$D" reset -q --hard origin/dev
OUT=$(git -C "$D" merge -q --ff-only origin/main 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse dev)" "00$(git -C "$D" rev-parse origin/main)" "…and with main PR-only, reviewed there: silent, and moved"
D=$(dvrepo)
git -C "$D" commit -q --allow-empty -m "chore: direct" 2>/dev/null
OUT=$(git -C "$D" reset -q --hard HEAD 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "00" "an update to the value dev already has: silent"
git -C "$D" checkout -q main
OUT=$(git -C "$D" branch -q -D dev 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)$(git -C "$D" rev-parse -q --verify dev | wc -l | tr -d ' ')" "000" "deleting the local dev: silent, and deleted"
D=$(dvrepo unpushed)
OUT=$(git -C "$D" commit -q --allow-empty -m "chore: no upstream" 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "00" "dev with no upstream: silent, as the rule leaves it"
# The conf is read, and with no PROTECTED_BRANCHES in it the default protects dev.
for c in default 'PR_ONLY_BRANCHES=^main$'; do
    D=$(make_repo "$c"); git -C "$D" branch -q dev main
    git -C "$D" push -q origin dev 2>/dev/null; git -C "$D" checkout -q dev
    OUT=$(git -C "$D" commit -q --allow-empty -m "chore: conf" 2>&1); RC=$?
    if [ "$c" = default ]; then
        say "$RC$(moved "$OUT" dev)" "00" "a commit on dev, where the conf protects only main: silent"
    else
        say "$RC$(moved "$OUT" dev)" "01" "a commit on dev, with no PROTECTED_BRANCHES in the conf: protected by default, warned"
    fi
done

echo "A push that puts commits no merge brought in on a protected branch is warned of (#144):"
pushed() { grep -c "flight-rules: this push puts $2 commit(s) on $3 at origin that no merge brought in:" <<<"$1"; }
D=$(dvrepo)
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge -q --no-ff -m "Merge feature/x" feature/x || die "merge failed in $D"
OUT=$(git -C "$D" push origin dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules: this push' <<<"$OUT")$(git -C "$D" rev-parse origin/dev)" "00$(git -C "$D" rev-parse dev)" "a push of dev carrying only a merge: silent, and pushed"
git -C "$D" commit -q --allow-empty -m "chore: direct" 2>/dev/null
OUT=$(git -C "$D" push origin dev 2>&1); RC=$?
say "$RC$(pushed "$OUT" 1 dev)$(git -C "$D" rev-parse origin/dev)" "01$(git -C "$D" rev-parse dev)" "a push of dev carrying a direct commit: warned, and pushed"
say "$(grep -c "^     $(git -C "$D" rev-parse --short dev) chore: direct$" <<<"$OUT")$(grep -c 'dev is a protected branch: work reaches it by merging its own branch. The push goes ahead.' <<<"$OUT")" "11" "…naming it, and saying it goes ahead"
git -C "$D" checkout -q feature/x; git -C "$D" commit -q --allow-empty -m "feature: x2"; git -C "$D" checkout -q dev
FLIGHT_RULES_MERGE_AUTHORISED=1 git -C "$D" merge -q --no-ff -m "Merge feature/x again" feature/x || die "merge failed in $D"
git -C "$D" commit -q --allow-empty -m "chore: after a merge" 2>/dev/null
OUT=$(git -C "$D" push origin dev 2>&1)
say "$(pushed "$OUT" 1 dev)$(grep -c '^     [0-9a-f]* Merge' <<<"$OUT")$(grep -c '^     [0-9a-f]* feature: x2$' <<<"$OUT")" "100" "a merge and a direct commit: one counted, and neither the merge nor what it brought listed"
for i in 1 2 3 4 5 6 7; do git -C "$D" commit -q --allow-empty -m "chore: direct $i" 2>/dev/null; done
OUT=$(git -C "$D" push origin dev 2>&1)
say "$(pushed "$OUT" 7 dev)$(grep -c '^     [0-9a-f]* chore: direct [0-9]$' <<<"$OUT")$(grep -c '^     … and 2 more$' <<<"$OUT")" "151" "seven: five named, and the rest counted"
git -C "$D" checkout -q -b feature/y; git -C "$D" commit -q --allow-empty -m "feature: y"
OUT=$(git -C "$D" push origin feature/y 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules: this push' <<<"$OUT")$(git -C "$D" ls-remote origin feature/y | wc -l | tr -d ' ')" "001" "a feature branch's own push: silent, and pushed"
git -C "$D" commit -q --allow-empty -m "feature: y1"
OUT=$(git -C "$D" push origin feature/y 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")" "00" "…and its next push: silent"
git -C "$D" commit -q --allow-empty -m "feature: y2"
OUT=$(git -C "$D" push origin HEAD:dev 2>&1); RC=$?
say "$RC$(pushed "$OUT" 3 dev)" "01" "a feature branch pushed straight to dev: warned, its three commits counted"
git -C "$D" commit -q --allow-empty -m "feature: y2a"
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES='^DEV$' git -C "$D" push origin HEAD:dev 2>&1); RC=$?
say "$RC$(pushed "$OUT" 1 dev)" "01" "a protected pattern in another case: matched, and warned"
git -C "$D" commit -q --allow-empty -m "feature: y3"
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES=off git -C "$D" push origin HEAD:dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules: this push' <<<"$OUT")$(git -C "$D" rev-parse origin/dev)" "00$(git -C "$D" rev-parse HEAD)" "PROTECTED_BRANCHES=off: silent, and pushed"
git -C "$D" commit -q --allow-empty -m "feature: y4"
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES='^(main|dev' git -C "$D" push origin HEAD:dev 2>&1); RC=$?
say "$RC$(pushed "$OUT" 1 dev)$(grep -c 'is not a pattern that compiles, so every branch is taken as protected' <<<"$OUT")" "011" "a protected pattern that does not compile: warned, and says so"
# …and one only bash's regcomp refuses, as the ref gate reads it (#176).
for pat in '*-prod' '^(?:dev)$'; do
    git -C "$D" commit -q --allow-empty -m "feature: y5"
    OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES=$pat git -C "$D" push origin HEAD:dev 2>&1); RC=$?
    say "$RC$(pushed "$OUT" 1 dev)$(grep -c 'is not a pattern that compiles, so every branch is taken as protected' <<<"$OUT")" "011" "…$pat too"
done
D=$(make_repo default); cp "$(dirname "$HOOK_SRC")/pre-push" "$(dirname "$HOOK_SRC")/flight-rules-chain.sh" "$D/../hooks/"
git -C "$D" branch -q dev main; git -C "$D" push -q origin dev 2>/dev/null; git -C "$D" checkout -q dev
git -C "$D" commit -q --allow-empty -m "chore: conf" 2>/dev/null
OUT=$(git -C "$D" push origin dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")" "00" "dev not protected by the conf: silent"
# /feature-start's route brings dev up to main by a push. A squash-merged PR is a plain
# commit on main, already reviewed: not counted (#144 review, E-2).
D=$(dvrepo); ahead_on "$D" main
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" push --dry-run origin origin/main:refs/heads/dev 2>&1)
say "$(pushed "$OUT" 1 dev)" "1" "the main-to-dev route, with PR_ONLY_BRANCHES=off: a hotfix on main is counted"
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES='(' git -C "$D" push --dry-run origin origin/main:refs/heads/dev 2>&1)
say "$(pushed "$OUT" 1 dev)" "1" "…with a PR-only pattern that does not compile: counted, not left out"
OUT=$(git -C "$D" push origin origin/main:refs/heads/dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")$(git -C "$D" ls-remote origin dev | cut -f1)" "00$(git -C "$D" rev-parse origin/main)" "…and with main PR-only, it is main's: silent, and pushed"
# PR_ONLY_BRANCHES=off leaves out nothing, though "off" as a pattern would match a
# branch named feature/offline; and the PR-only match ignores case, as the gating does
# (#144 fix review, H-3).
D=$(dvrepo); git -C "$D" push -q origin main:refs/heads/feature/offline 2>/dev/null || die "could not push feature/offline from $D"
ahead_on "$D" feature/offline; ahead_on "$D" main; ahead_on "$D" main merge
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" push --dry-run origin origin/feature/offline:refs/heads/dev 2>&1)
say "$(pushed "$OUT" 1 dev)" "1" "PR_ONLY_BRANCHES=off, a push of feature/offline's commit to dev: counted"
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES='^MAIN$' git -C "$D" push --dry-run origin origin/main:refs/heads/dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")" "00" "PR_ONLY_BRANCHES=^MAIN\$, the main-to-dev route: main's commits left out"
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES=off git -C "$D" merge -q --ff-only origin/feature/offline 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "01" "PR_ONLY_BRANCHES=off, dev fast-forwarded to feature/offline: warned"
git -C "$D" reset -q --hard origin/dev
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES='^MAIN$' git -C "$D" merge -q --ff-only origin/main 2>&1); RC=$?
say "$RC$(moved "$OUT" dev)" "00" "PR_ONLY_BRANCHES=^MAIN\$, dev fast-forwarded to a merge on main: silent"
# The PR-only branches come from the conf at HEAD, and with no conf, the default ^main$.
D=$(DV_CONF=$'PR_ONLY_BRANCHES=^trunk$\nPROTECTED_BRANCHES=^(main|trunk|dev)$' dvrepo)
git -C "$D" push -q origin main:refs/heads/trunk 2>/dev/null || die "could not push trunk from $D"
ahead_on "$D" trunk
OUT=$(git -C "$D" push --dry-run origin origin/trunk:refs/heads/dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")" "00" "a conf naming trunk PR-only: trunk's commits are left out"
D=$(DV_CONF=none dvrepo); ahead_on "$D" main
OUT=$(git -C "$D" push --dry-run origin origin/main:refs/heads/dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")" "00" "no conf: main is PR-only by default, and its commits are left out"
OUT=$(printf 'refs/heads/dev %s refs/heads/dev %s\n' "$(printf 'f%.0s' $(seq 40))" "$(git -C "$D" rev-parse origin/dev)" \
    | (cd "$D" || exit 9; bash ../hooks/pre-push origin "$D/../up.git" 2>&1)); RC=$?
say "$RC$(grep -c 'flight-rules: could not check this push to dev at origin: git rev-list failed.' <<<"$OUT")" "01" "a git rev-list that fails: says it could not check"
D=$(dvrepo unpushed); git -C "$D" commit -q --allow-empty -m "chore: before the first push" 2>/dev/null
OUT=$(git -C "$D" push origin dev 2>&1); RC=$?
say "$RC$(grep -c 'flight-rules:' <<<"$OUT")" "00" "dev's first push: not checked"
upstream_ahead "$D"; git -C "$D" commit -q --allow-empty -m "chore: behind" 2>/dev/null
OUT=$(git -C "$D" push origin dev 2>&1)
say "$(grep -c "flight-rules: could not check this push to dev at origin: origin has dev at [0-9a-f]*, which is not in this clone" <<<"$OUT")" "1" "origin has dev at a commit not here: says it could not check"
printf '#!/bin/sh\necho "local: $*" >&2; cat >&2; exit 7\n' > "$D/../hooks/pre-push.local"; chmod +x "$D/../hooks/pre-push.local"
git -C "$D" fetch -q origin; git -C "$D" checkout -q -b feature/z
OUT=$(git -C "$D" push origin feature/z feature/z:refs/heads/z2 feature/z:refs/heads/z3 2>&1); RC=$?
say "$RC$(grep -c '^local: origin ' <<<"$OUT")$(grep -c "^refs/heads/feature/z $(git -C "$D" rev-parse HEAD) refs/heads/\(feature/z\|z2\|z3\) 0\{40\}$" <<<"$OUT")" "113" "pre-push.local runs with the same arguments and lines, all three, and its status is the push's"
printf '#!/bin/sh\necho "local read $(wc -c | tr -d " ") bytes" >&2\n' > "$D/../hooks/pre-push.local"
OUT=$(cd "$D" || exit 9; bash ../hooks/pre-push origin "$D/../up.git" </dev/null 2>&1); RC=$?
say "$RC$(grep -c '^local read 0 bytes$' <<<"$OUT")" "01" "…and with no lines, it reads none"
chmod -x "$D/../hooks/pre-push.local"
OUT=$(git -C "$D" push origin feature/z 2>&1); RC=$?
say "$RC$(grep -c '^local:' <<<"$OUT")" "00" "…and is skipped when not executable"

echo "A push that deletes a protected branch on the remote is stopped, with its way through (#234):"
# rdrepo: dvrepo's, with feature/a and feature/b on origin too, standing on feature/x.
# Origin's HEAD names main, and a bare repository refuses by itself to delete that branch
# (receive.denyDeleteCurrent): left on, a case on main would pass without the hook.
rdrepo() {
    local d; d=$(dvrepo)
    git -C "$d" push -q origin main:refs/heads/feature/a main:refs/heads/feature/b 2>/dev/null \
        || die "could not push feature/a and feature/b from $d"
    git -C "$d/../up.git" config receive.denyDeleteCurrent ignore || die "could not configure $d/../up.git"
    git -C "$d" checkout -q feature/x || die "could not check out feature/x in $d"
    printf '%s' "$d"
}
has_remote() { git -C "$1" ls-remote origin "refs/heads/$2" | wc -l | tr -d ' '; }
blocked() { grep -c 'PROTECTED BRANCH — REMOTE DELETE BLOCKED' <<<"$1"; }
# rd_push <repo> <shape> <branch> [push option…]: a push that deletes <branch> on origin,
# into OUT and RC, each shape a way git hands the hook the same deletion. Shapes 7 and 8
# prune, so the local branch is deleted first.
rd_push() {
    local d="$1" n="$2" b="$3"; shift 3
    case "$n" in 7|8) git -C "$d" rev-parse -q --verify "refs/heads/$b" >/dev/null \
        && { git -C "$d" branch -q -D "$b" || die "could not delete $b in $d"; } ;; esac
    case "$n" in
        1) OUT=$(git -C "$d" push "$@" origin --delete "$b" 2>&1) ;;
        2) OUT=$(git -C "$d" push "$@" origin -d "$b" 2>&1) ;;
        3) OUT=$(git -C "$d" push "$@" --delete origin "$b" 2>&1) ;;
        4) OUT=$(git -C "$d" push "$@" origin ":$b" 2>&1) ;;
        5) OUT=$(git -C "$d" push "$@" origin ":refs/heads/$b" 2>&1) ;;
        6) OUT=$(git -C "$d" push "$@" origin --delete "refs/heads/$b" 2>&1) ;;
        7) OUT=$(git -C "$d" push "$@" --prune origin 'refs/heads/*:refs/heads/*' 2>&1) ;;
        8) OUT=$(git -C "$d" push "$@" --prune --all origin 2>&1) ;;
    esac; RC=$?
}
SHAPES=("--delete" "-d" "--delete before the remote" ":<branch>" ":refs/heads/<branch>" "--delete refs/heads/<branch>" "--prune with a refspec" "--prune --all")
# Every shape × a protected, a PR-only and an unprotected branch; each stop paired with
# the same push under --no-verify, which deletes: the hook is what kept it.
for n in 1 2 3 4 5 6 7 8; do
    for b in dev main feature/a; do
        D=$(rdrepo); rd_push "$D" "$n" "$b"
        if [ "$b" = feature/a ]; then
            say "$RC$(blocked "$OUT")$(grep -c 'flight-rules:' <<<"$OUT")$(has_remote "$D" "$b")" "0000" "${SHAPES[$((n-1))]}, $b: silent, and deleted"
        else
            say "$RC$(blocked "$OUT")$(grep -c "^║   $b  *║$" <<<"$OUT")$(has_remote "$D" "$b")" "1111" "${SHAPES[$((n-1))]}, $b: stopped, named, and kept"
            D=$(rdrepo); rd_push "$D" "$n" "$b" --no-verify
            say "$RC$(has_remote "$D" "$b")" "00" "…and with --no-verify, the fixture deletes it"
        fi
    done
done
D=$(rdrepo)
OUT=$(git -C "$D" push origin --delete feature/a dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c '^║   dev  *║$' <<<"$OUT")$(grep -c '^║   feature/a ' <<<"$OUT")$(has_remote "$D" dev)$(has_remote "$D" feature/a)" "111011" "feature/a and dev in one push: stopped, dev named and not feature/a, and both kept"
D=$(rdrepo)
OUT=$(git -C "$D" push origin --delete main dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c '^║   main  *║$' <<<"$OUT")$(grep -c '^║   dev  *║$' <<<"$OUT")$(has_remote "$D" main)$(has_remote "$D" dev)" "111111" "main and dev in one push: both named, both kept"
D=$(rdrepo)
OUT=$(git -C "$D" push origin feature/x :dev 2>&1); RC=$?
say "$RC$(has_remote "$D" dev)$(has_remote "$D" feature/x)" "110" "a new branch beside the delete: the whole push stopped, the new branch not pushed"
D=$(rdrepo); git -C "$D" checkout -q dev; git -C "$D" commit -q --allow-empty -m "chore: direct" 2>/dev/null
OUT=$(git -C "$D" push origin dev :main 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c 'this push puts' <<<"$OUT")$(git -C "$D" ls-remote origin refs/heads/dev | cut -f1)" "110$(git -C "$D" rev-parse origin/dev)" "a direct commit on dev beside a delete of main: stopped, and no push warning, as nothing was pushed"
D=$(rdrepo)
OUT=$(git -C "$D" push origin --delete feature/a feature/b 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c 'flight-rules:' <<<"$OUT")$(has_remote "$D" feature/a)$(has_remote "$D" feature/b)" "00000" "two unprotected branches: silent, and both deleted"
D=$(rdrepo); git -C "$D" tag dev main && git -C "$D" push -q origin refs/tags/dev:refs/tags/dev 2>/dev/null || die "could not push a tag named dev from $D"
OUT=$(git -C "$D" push origin :refs/tags/dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c 'flight-rules:' <<<"$OUT")$(git -C "$D" ls-remote origin refs/tags/dev | wc -l | tr -d ' ')$(has_remote "$D" dev)" "00001" "a tag named dev: silent, the tag deleted, the branch kept"
D=$(rdrepo)
OUT=$(git -C "$D" push origin --delete dev 2>&1); RC=$?
TOP=$(git -C "$D" rev-parse --show-toplevel); URL=$(git -C "$D" remote get-url origin)
say "$RC$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "11" "the stop prints its way through"
say "$(grep -cF "║   $TOP" <<<"$OUT")$(grep -cF "║   $URL" <<<"$OUT")" "11" "…and names the repository the push came from and the address it went to"
say "$(grep '^║ ' <<<"$OUT" | grep -v '⛔' | grep -vF -e "$TOP" -e "$URL" | awk '{ print length($0) }' | sort -u | wc -l | tr -d ' ')" "1" "…and the rows around them keep the frame"
say "$(grep -c 'is not a pattern that compiles' <<<"$OUT")$(blocked "$OUT")" "01" "…and, its patterns compiling, blames neither"
say "$(grep -c 'its git directory' <<<"$OUT")$(grep -c '^║ To delete one finished branch, the person runs the command  *║$' <<<"$OUT")" "01" "…names no git directory of its own, and gives the go-ahead as the route for one finished branch"
OUT=$(FLIGHT_RULES_GO_AHEAD=0 git -C "$D" push origin --delete dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(has_remote "$D" dev)" "111" "FLIGHT_RULES_GO_AHEAD=0: stopped"
OUT=$(git -C "$D" push --dry-run origin --delete dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(has_remote "$D" dev)" "111" "a --dry-run: stopped, as the push would be"
printf '#!/bin/sh\necho "local ran" >&2\n' > "$D/../hooks/pre-push.local"; chmod +x "$D/../hooks/pre-push.local"
OUT=$(git -C "$D" push origin --delete dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c '^local ran$' <<<"$OUT")" "110" "pre-push.local does not run after the stop"
OUT=$(FLIGHT_RULES_GO_AHEAD=1 git -C "$D" push origin --delete dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c '^local ran$' <<<"$OUT")$(has_remote "$D" dev)" "0010" "FLIGHT_RULES_GO_AHEAD=1: deleted, and pre-push.local runs"
say "$(grep -c "going ahead past a stop, as FLIGHT_RULES_GO_AHEAD=1 says — a push that deletes dev at origin, protected in this project" <<<"$OUT")" "1" "…and it is said"
# A deletion is not a push of commits: past the stop, it is not counted or checked as one
# (0.30.0 mutation run, U02 — read as one, git rev-list failed on the null object ID).
say "$(grep -c 'could not check this push' <<<"$OUT")$(grep -c 'this push puts' <<<"$OUT")" "00" "…and the deletion is not checked as a push of commits"
OUT=$(FLIGHT_RULES_GO_AHEAD=1 git -C "$D" push origin --delete feature/a 2>&1); RC=$?
say "$RC$(grep -c 'going ahead' <<<"$OUT")$(has_remote "$D" feature/a)" "000" "FLIGHT_RULES_GO_AHEAD=1 on a push it would not stop: nothing said, and deleted"
# Which branches: one say per conf × branch, on the status, the box, and whether origin
# still has the branch. rd_case <want> <what> <branch> [<setup> run on the repo].
rd_case() {
    local want="$1" what="$2" b="$3" D OUT RC; shift 3
    D=$(rdrepo); [ $# -eq 0 ] || "$@" "$D"
    OUT=$(git -C "$D" push origin --delete "$b" 2>&1); RC=$?
    say "$RC$(blocked "$OUT")$(has_remote "$D" "$b")" "$want" "$what"
}
offline() { git -C "$1" push -q origin main:refs/heads/feature/offline 2>/dev/null || die "could not push feature/offline from $1"; }
others() { git -C "$1" push -q origin main:refs/heads/staging main:refs/heads/release/2 2>/dev/null || die "could not push staging and release/2 from $1"; }
OFFC=$'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=off'
DEVC=$'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=^dev$'
DV_CONF=$OFFC rd_case 000 "PROTECTED_BRANCHES=off: dev deleted" dev
DV_CONF=$OFFC rd_case 000 "…and main, PR-only: off stands the whole stop down" main
DV_CONF=$OFFC rd_case 000 "…and feature/offline: off is no pattern" feature/offline offline
FLIGHT_RULES_PROTECTED_BRANCHES=off rd_case 000 "FLIGHT_RULES_PROTECTED_BRANCHES=off: dev deleted" dev
DV_CONF=$'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=none' rd_case 000 "PROTECTED_BRANCHES=none: dev deleted" dev
DV_CONF=$DEVC rd_case 111 "PROTECTED_BRANCHES=^dev\$, main PR-only: main stopped all the same" main
DV_CONF=$'PR_ONLY_BRANCHES=off\nPROTECTED_BRANCHES=^dev$' rd_case 000 "…and with PR_ONLY_BRANCHES=off: main deleted" main
DV_CONF=$'PR_ONLY_BRANCHES=none\nPROTECTED_BRANCHES=^dev$' rd_case 000 "…and with PR_ONLY_BRANCHES=none: main deleted" main
DV_CONF=$'PR_ONLY_BRANCHES=off\nPROTECTED_BRANCHES=^dev$' rd_case 000 "…and feature/offline: off is no PR-only pattern either" feature/offline offline
for b in dev main staging release/2 feature/a; do
    case "$b" in feature/a) w=000 ;; *) w=111 ;; esac
    DV_CONF=none rd_case "$w" "no conf, the defaults: $b" "$b" others
done
DV_CONF=$'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=^(MAIN|DEV)$' rd_case 111 "PROTECTED_BRANCHES=^(MAIN|DEV)\$: dev stopped, the case ignored" dev
FLIGHT_RULES_PROTECTED_BRANCHES='^nothing$' rd_case 000 "FLIGHT_RULES_PROTECTED_BRANCHES over the conf: dev deleted" dev
DV_CONF=$DEVC FLIGHT_RULES_PR_ONLY_BRANCHES='^nothing$' rd_case 000 "FLIGHT_RULES_PR_ONLY_BRANCHES over the conf: main deleted" main
DV_CONF=$OFFC FLIGHT_RULES_PR_ONLY_BRANCHES='(' rd_case 000 "PROTECTED_BRANCHES=off with a PR_ONLY_BRANCHES that does not compile: main deleted, off stands it all down" main
# The route rows say where each pattern in force came from: the environment, the conf at
# HEAD, or the built-in list, which a conf with the key commented out leaves on (#234
# review, K2). route <out>: the box, then PROTECTED_BRANCHES' row from the environment,
# the conf, the built-in list, then PR_ONLY_BRANCHES' three.
route() {
    local k s out=""
    out="$(blocked "$1")"
    for k in PROTECTED_BRANCHES PR_ONLY_BRANCHES; do
        for s in "FLIGHT_RULES_$k in the" "set in .flight-rules/conf at HEAD; the" "the built-in list (hooks/README.md,"; do
            out="$out$(grep -c "^║   $k: $s  *║$" <<<"$1")"
        done
    done
    printf '%s' "$out"
}
rcase() {   # rcase <want> <what> [env assignment…]: delete dev in $D
    local want="$1" what="$2"; shift 2
    OUT=$(env "$@" git -C "$D" push origin --delete dev 2>&1); RC=$?
    say "$RC$(route "$OUT")" "1$want" "$what"
}
D=$(rdrepo)
rcase 1010010 "the route rows: both keys set in the conf at HEAD"
rcase 1100010 "…PROTECTED_BRANCHES in the environment: that row says so" FLIGHT_RULES_PROTECTED_BRANCHES='^(main|dev)$'
rcase 1010100 "…PR_ONLY_BRANCHES in the environment: that row says so" FLIGHT_RULES_PR_ONLY_BRANCHES='^main$'
rcase 1010000 "…FLIGHT_RULES_PR_ONLY_BRANCHES=off: no PR_ONLY_BRANCHES row" FLIGHT_RULES_PR_ONLY_BRANCHES=off
D=$(DV_CONF=$'PR_ONLY_BRANCHES=off\nPROTECTED_BRANCHES=^(main|dev)$' rdrepo)
rcase 1010000 "PR_ONLY_BRANCHES=off in the conf: no PR_ONLY_BRANCHES row"
D=$(DV_CONF=none rdrepo)
rcase 1001001 "no conf at HEAD: both from the built-in list"
rcase 1100001 "…PROTECTED_BRANCHES in the environment, no conf: that row from the environment" FLIGHT_RULES_PROTECTED_BRANCHES='^(main|dev)$'
D=$(DV_CONF="$(cat "$(dirname "$HOOK_SRC")/../conf.example")" rdrepo)
rcase 1001001 "conf.example's text committed, its keys commented out: both from the built-in list"
D=$(DV_CONF='INTEGRATION_BRANCH=dev' rdrepo)
rcase 1001001 "a conf that sets only another key: both from the built-in list"
# Where the push came from: with GIT_DIR set and the shell elsewhere the top is the
# shell's directory, so the box names the git directory too; from a linked worktree,
# whose own git directory it is, it does not.
D=$(rdrepo); mkdir -p "$D/../elsewhere" || die "could not make $D/../elsewhere"
OUT=$(cd "$D/../elsewhere" && GIT_DIR="$D/.git" git push origin --delete dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -cF "║   (its git directory: $D/.git)" <<<"$OUT")$(has_remote "$D" dev)" "1111" "GIT_DIR set, the shell elsewhere: stopped, and the git directory named"
git -C "$D" worktree add -q "$D/../wt" -b feature/w 2>/dev/null || die "could not add a worktree to $D"
OUT=$(git -C "$D/../wt" push origin --delete dev 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(grep -c 'its git directory' <<<"$OUT")$(grep -cF "║   $(git -C "$D/../wt" rev-parse --show-toplevel)" <<<"$OUT")" "1101" "…from a linked worktree: the worktree named, and no git directory"
# Many deletions at once: one grep a pattern over the list, not two calls a name, which
# took 16s for 2,000 (#234 review, M3). The bound is loose: it catches a per-name cost
# again, not a slow runner.
D=$(dvrepo); Z40=$(printf '0%.0s' $(seq 40)); ODEV=$(git -C "$D" rev-parse origin/dev)
LINES=$(i=0; while [ $i -lt 2000 ]; do echo "(delete) $Z40 refs/heads/feature/n$i $ODEV"; i=$((i+1)); done)
START=$SECONDS
OUT=$(printf '%s\n' "$LINES" | (cd "$D" || exit 9; bash ../hooks/pre-push origin "$D/../up.git" 2>&1)); RC=$?
TOOK=$((SECONDS - START))
say "$RC$(printf '%s' "$OUT" | wc -c | tr -d ' ')" "00" "2,000 deletions of unprotected branches: silent"
[ "$TOOK" -le 8 ] && say yes yes "…in ${TOOK}s (bound 8s)" || say no yes "…took ${TOOK}s (bound 8s)"
OUT=$(printf '%s\n%s\n' "$LINES" "(delete) $Z40 refs/heads/dev $ODEV" | (cd "$D" || exit 9; bash ../hooks/pre-push origin "$D/../up.git" 2>&1)); RC=$?
say "$RC$(blocked "$OUT")$(grep -c '^║   dev  *║$' <<<"$OUT")$(grep -c '^║   feature/n' <<<"$OUT")" "1110" "…and with dev among them: stopped, dev named, none of the 2,000"
# A pattern that does not compile takes every branch as protected, and the box says which.
D=$(rdrepo)
for pat in '^(dev' '*-prod' '^(?:dev)$'; do
    OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES=$pat git -C "$D" push origin --delete feature/a 2>&1); RC=$?
    say "$RC$(blocked "$OUT")$(grep -c '^║ PROTECTED_BRANCHES is not a pattern that compiles:' <<<"$OUT")$(grep -cF "║   FLIGHT_RULES_PROTECTED_BRANCHES='<pattern>' " <<<"$OUT")$(grep -ci 'regular expression\|unmatched\|parenthes' <<<"$OUT")$(has_remote "$D" feature/a)" "111101" "PROTECTED_BRANCHES=$pat: feature/a stopped, the pattern named with its way past"
done
OUT=$(FLIGHT_RULES_PR_ONLY_BRANCHES='(' git -C "$D" push origin --delete feature/a 2>&1); RC=$?
say "$RC$(grep -c '^║ PR_ONLY_BRANCHES is not a pattern that compiles:' <<<"$OUT")$(grep -c 'PROTECTED_BRANCHES is not' <<<"$OUT")$(has_remote "$D" feature/a)" "1101" "PR_ONLY_BRANCHES=(: feature/a stopped, that pattern named and not the other"
D=$(DV_CONF=$'PR_ONLY_BRANCHES=^main$\nPROTECTED_BRANCHES=^(dev' rdrepo)
OUT=$(FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' git -C "$D" push origin --delete feature/a 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(has_remote "$D" feature/a)" "000" "a conf that does not compile, the pattern meant given as the box says: deleted"
# The hook fed by hand: every line is read, a deletion is the null ID at any length, and
# only refs/heads/ is a branch.
D=$(dvrepo)
feed() { printf '%s' "$1" | (cd "$D" || exit 9; bash ../hooks/pre-push origin "$D/../up.git" 2>&1); }
Z40=$(printf '0%.0s' $(seq 40)); Z64=$(printf '0%.0s' $(seq 64)); ODEV=$(git -C "$D" rev-parse origin/dev)
OUT=$(feed "(delete) $Z40 refs/heads/dev $ODEV"$'\n'); RC=$?
say "$RC$(blocked "$OUT")" "11" "by hand: a deletion of dev"
OUT=$(feed "(delete) $Z64 refs/heads/dev $ODEV"$'\n'); RC=$?
say "$RC$(blocked "$OUT")" "11" "…with 64 zeros: the null ID at any length"
OUT=$(feed "(delete) $Z40 refs/tags/dev $ODEV"$'\n'); RC=$?
say "$RC$(printf '%s' "$OUT" | wc -c | tr -d ' ')" "00" "…of the tag dev: silent"
OUT=$(feed "(delete) $Z40 refs/remotes/origin/dev $ODEV"$'\n'); RC=$?
say "$RC$(printf '%s' "$OUT" | wc -c | tr -d ' ')" "00" "…of refs/remotes/origin/dev: silent, not a branch"
OUT=$(cd "$D" || exit 9; bash ../hooks/pre-push origin "$D/../up.git" </dev/null 2>&1); RC=$?
say "$RC$(printf '%s' "$OUT" | wc -c | tr -d ' ')" "00" "…no lines at all: silent"
OUT=$(feed "refs/heads/feature/x $(git -C "$D" rev-parse feature/x) refs/heads/feature/x $Z40"$'\n'"(delete) $Z40 refs/heads/dev $ODEV"$'\n'); RC=$?
say "$RC$(blocked "$OUT")" "11" "…a new branch, then the deletion: every line read"
# A deleted name with a byte that is not UTF-8: GNU grep in a UTF-8 locale takes it for
# binary and printed no match, so the delete went through (#234 review, K1). It bites
# where grep is GNU (the Linux CI leg); macOS grep prints the line either way.
U8=$(utf8_locale); CAFE=$(printf 'release/caf\351')
cafe() { printf '%s' "$1" | (cd "$D" || exit 9; LC_ALL=$U8 FLIGHT_RULES_PROTECTED_BRANCHES='^(main|dev)$|^release(/|$)' bash ../hooks/pre-push origin "$D/../up.git" 2>&1); }
OUT=$(cafe "(delete) $Z40 refs/heads/$CAFE $ODEV"$'\n'); RC=$?
say "$RC$(grep -ac 'REMOTE DELETE BLOCKED' <<<"$OUT")$(LC_ALL=C grep -ac "^║   release/caf" <<<"$OUT")" "111" "…release/caf\\351, a name that is not UTF-8, in a UTF-8 locale: stopped and named"
OUT=$(cafe "(delete) $Z40 refs/heads/main $ODEV"$'\n'"(delete) $Z40 refs/heads/$CAFE $ODEV"$'\n'); RC=$?
say "$RC$(grep -ac '^║   main  *║$' <<<"$OUT")$(LC_ALL=C grep -ac "^║   release/caf" <<<"$OUT")" "111" "…and beside main: both named"
# The PR-only branches' list is read with -a too: a remote PR-only branch whose name is
# not UTF-8 is left out of the count, not dropped (GNU grep 3.5 on) or replaced by a
# "Binary file matches" line (3.4) (#234 review, T3). Its commit, pushed to dev, says nothing.
# Written into packed-refs: APFS refuses a loose ref file whose name is not UTF-8. The
# fixture has no annotated tag, so packed-refs holds no peeled line to keep in order.
X=$(git -C "$D" commit-tree -p "$ODEV" -m "fix: reviewed on release/caf" "$ODEV^{tree}") || die "could not make a commit in $D"
PR="$D/.git/packed-refs"
{ echo '# pack-refs with: peeled fully-peeled sorted'
  { [ ! -f "$PR" ] || grep -av '^#' "$PR"; printf '%s refs/remotes/origin/%s\n' "$X" "$CAFE"; } | LC_ALL=C sort -k2; } > "$PR.new" \
    && mv "$PR.new" "$PR" || die "could not write $PR"
[ "$(git -C "$D" rev-parse -q --verify "refs/remotes/origin/$CAFE")" = "$X" ] || die "origin/release/caf\\351 is not in $D"
OUT=$(printf '%s' "refs/heads/dev $X refs/heads/dev $ODEV"$'\n' | (cd "$D" || exit 9; LC_ALL=$U8 FLIGHT_RULES_PR_ONLY_BRANCHES='^(main|release(/|$))' bash ../hooks/pre-push origin "$D/../up.git" 2>&1)); RC=$?
say "$RC$(grep -ac 'flight-rules:' <<<"$OUT")" "00" "…a PR-only origin/release/caf\\351: its commit pushed to dev is left out, silent"
# The remote as the stop prints it carries no credential (#234 review): a URL's part from
# the scheme to the last @ before the host's / is dropped; scp-style is printed as it is.
creds() { printf '%s' "(delete) $Z40 refs/heads/dev $ODEV"$'\n' | (cd "$D" || exit 9; bash ../hooks/pre-push "$1" "$2" 2>&1); }
TOK=ghp_ZZtokenZZ0123456789
OUT=$(creds origin "https://user:$TOK@example.invalid/o/r.git"); RC=$?
say "$RC$(blocked "$OUT")$(grep -c "$TOK" <<<"$OUT")$(grep -cF '║   https://example.invalid/o/r.git' <<<"$OUT")" "1101" "an address with user:token@: the box printed, the address without the token"
OUT=$(creds origin "https://$TOK@example.invalid/o/r.git"); RC=$?
say "$RC$(blocked "$OUT")$(grep -c "$TOK" <<<"$OUT")$(grep -cF '║   https://example.invalid/o/r.git' <<<"$OUT")" "1101" "…a token alone before the @: dropped too"
OUT=$(creds origin "https://u:p@$TOK@example.invalid/o/r.git"); RC=$?
say "$RC$(blocked "$OUT")$(grep -c "$TOK" <<<"$OUT")$(grep -cF '║   https://example.invalid/o/r.git' <<<"$OUT")" "1101" "…a password holding an @: all of it dropped"
OUT=$(creds origin "git@example.invalid:o/r.git"); RC=$?
say "$RC$(blocked "$OUT")$(grep -cF '║   git@example.invalid:o/r.git' <<<"$OUT")" "111" "…an scp-style address: printed as it is"
U="https://x-access-token:$TOK@example.invalid/o/r.git"
OUT=$(creds "$U" "$U"); RC=$?
say "$RC$(blocked "$OUT")$(grep -c "$TOK" <<<"$OUT")$(grep -c '^║ This push deletes, at https://example.invalid/o/r.git:' <<<"$OUT")" "1101" "…a push to the URL itself: the remote named without the token as well"
OUT=$(printf '%s' "(delete) $Z40 refs/heads/dev $ODEV"$'\n' | (cd "$D" || exit 9; FLIGHT_RULES_GO_AHEAD=1 bash ../hooks/pre-push "$U" "$U" 2>&1)); RC=$?
say "$RC$(grep -c "$TOK" <<<"$OUT")$(grep -c 'going ahead past a stop, as FLIGHT_RULES_GO_AHEAD=1 says — a push that deletes dev at https://example.invalid/o/r.git, protected in this project' <<<"$OUT")" "001" "…and the line that says it went ahead carries no token either"
OUT=$(creds origin "fake::https://user:$TOK@example.invalid/o/r.git"); RC=$?
say "$RC$(blocked "$OUT")$(grep -c "$TOK" <<<"$OUT")$(grep -cF '║   fake::https://example.invalid/o/r.git' <<<"$OUT")" "1101" "…a remote helper's helper::https:// address: dropped too"
OUT=$(creds origin "https://example.invalid/o/r.git?access_token=$TOK"); RC=$?
say "$RC$(blocked "$OUT")$(grep -c "$TOK" <<<"$OUT")$(grep -cF '║   https://example.invalid/o/r.git' <<<"$OUT")" "1101" "…a token in the query string: the query dropped"
# The #144 warning prints the remote the same way: a direct commit on dev pushed to an
# address that carries a token (#234 review, L1).
git -C "$D" checkout -q dev && git -C "$D" commit -q --allow-empty -m "chore: direct" 2>/dev/null || die "could not commit on dev in $D"
upd() { printf '%s' "refs/heads/dev $1 refs/heads/dev $2"$'\n' | (cd "$D" || exit 9; bash ../hooks/pre-push "$3" "$3" 2>&1); }
for U in "https://x-access-token:$TOK@example.invalid/o/r.git" "https://$TOK@example.invalid/o/r.git"; do
    OUT=$(upd "$(git -C "$D" rev-parse dev)" "$ODEV" "$U"); RC=$?
    say "$RC$(grep -c "$TOK" <<<"$OUT")$(grep -c 'flight-rules: this push puts 1 commit(s) on dev at https://example.invalid/o/r.git that no merge brought in:' <<<"$OUT")" "001" "a direct commit pushed to ${U%%$TOK*}…: warned, and no part of the token"
done
OUT=$(upd "$(git -C "$D" rev-parse dev)" "$(printf 'e%.0s' $(seq 40))" "$U"); RC=$?
say "$RC$(grep -c "$TOK" <<<"$OUT")$(grep -c 'flight-rules: could not check this push to dev at https://example.invalid/o/r.git: https://example.invalid/o/r.git has dev at eeeeeee, which is not in this clone' <<<"$OUT")" "001" "…the remote's commit not in this clone: said, and no part of the token"
OUT=$(upd "$(printf 'f%.0s' $(seq 40))" "$ODEV" "$U"); RC=$?
say "$RC$(grep -c "$TOK" <<<"$OUT")$(grep -c 'flight-rules: could not check this push to dev at https://example.invalid/o/r.git: git rev-list failed.' <<<"$OUT")" "001" "…a git rev-list that fails: said, and no part of the token"
# Measured, not fixed: for a --mirror push's deletions git gives the hook no line
# (hooks/README.md). Pinned, so a git that starts to give one is noticed.
D=$(rdrepo); git -C "$D" branch -q -D dev || die "could not delete dev in $D"
OUT=$(git -C "$D" push --mirror origin 2>&1); RC=$?
say "$RC$(blocked "$OUT")$(has_remote "$D" dev)" "000" "a --mirror push that deletes dev: git gives the hook no line for it — not stopped (hooks/README.md's known gap)"

echo "A refusal names the conf that sets the policy:"
D=$(make_repo none bare); mkdir -p "$D/.flight-rules"; printf 'PR_ONLY_BRANCHES=^main$\n' > "$D/.flight-rules/conf"
git -C "$D" add -A; git -C "$D" commit -qm "chore: conf" >/dev/null || die "could not commit the conf"
git -C "$D" push -q origin main 2>/dev/null || die "could not push the conf"
mkdir -p "$D/../hooks"; cp "$HOOK_SRC" "$D/../hooks/" && chmod +x "$D"/../hooks/* || die "could not wire the hook in $D"
git -C "$D" config core.hooksPath "$D/../hooks"
echo x > "$D/x"; git -C "$D" add -A
OUT=$(git -C "$D" commit -m "chore: direct" 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && echo refused)$(grep -c 'PR_ONLY_BRANCHES in .flight-rules/conf and pushes' <<<"$OUT")" "refused1" "a refusal names the conf as the file that sets the policy"
rm -rf "$(dirname "$D")"

echo "A fetch that brings a PR-only branch to origin's new commit, in one transaction (#145):"
D=$(make_repo default); git -C "$D" checkout -q feature/x
o=$(dirname "$D")/o; git clone -q "$(dirname "$D")/up.git" "$o" 2>/dev/null || die "could not clone into $o"
git -C "$o" config user.email t@t.t; git -C "$o" config user.name t
echo up > "$o/up.txt"; git -C "$o" add -A; git -C "$o" commit -qm "chore: reviewed upstream" || die "could not commit in $o"
git -C "$o" push -q origin main 2>/dev/null || die "could not push from $o"
OUT=$(git -C "$D" fetch origin main:main 2>&1); RC=$?
say "$RC$(grep -c 'PROTECTED BRANCH\|reference-transaction' <<<"$OUT")$(git -C "$D" log -1 --format=%s main)" "00chore: reviewed upstream" "fetch origin main:main, origin ahead and not yet fetched: not refused, and main brought up"
say "$(git -C "$D" rev-parse main)" "$(git -C "$D" rev-parse origin/main)" "…to origin's commit exactly"
# The upstream moving in the same transaction excuses only a commit on its new value.
BEFORE=$(git -C "$D" rev-parse main); OFF=$(git -C "$D" rev-parse feature/x); UP=$(git -C "$D" rev-parse origin/main~1)
OUT=$(printf 'update refs/remotes/origin/main %s\nupdate refs/heads/main %s\n' "$UP" "$OFF" | git -C "$D" update-ref --stdin 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && echo refused)$(git -C "$D" rev-parse main)" "refused$BEFORE" "…and one transaction moving both, main onto a commit origin's new value lacks: refused"
rm -rf "$(dirname "$D")"

echo "The PR-only stop prints its way through, and takes it (#151):"
D=$(make_repo default); BEFORE=$(git -C "$D" rev-parse main)
echo w > "$D/w.txt"; git -C "$D" add -A
OUT=$(git -C "$D" commit -m "chore: direct" 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && echo refused)$(git -C "$D" rev-parse main)$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "refused${BEFORE}1" "a commit on PR-only main: refused, and the box prints the command that goes ahead"
OUT=$(FLIGHT_RULES_GO_AHEAD=1 git -C "$D" commit -m "chore: direct" 2>&1); RC=$?
say "$RC$(grep -c 'going ahead past a stop, as FLIGHT_RULES_GO_AHEAD=1 says — main moves to a commit that is not on origin/main, though it is PR-only' <<<"$OUT")$(grep -c 'PROTECTED BRANCH' <<<"$OUT")" "010" "…which lands it, and says what it went past"
say "$(git -C "$D" log -1 --format=%s main)" "chore: direct" "…main holds the commit"
OUT=$(FLIGHT_RULES_GO_AHEAD=1 git -C "$D" fetch origin 2>&1); RC=$?
say "$RC$(grep -c 'going ahead' <<<"$OUT")" "00" "with the variable set and nothing to pass, nothing is said"
rm -rf "$(dirname "$D")"

# A refused cherry-pick, revert or `git am` is left half-done, and the same command
# again fails on it; the box prints the one that finishes it (0.29.0 release review, M2).
# finishes <desc> <expected first printed command> <expected subject on main> <command…>
# FINISH_SETUP, if set, runs in the repo first; main may move there, before the refusal.
# FINISH_CONF, if set, is the conf in place of the default.
finishes() {
    local desc="$1" want="$2" subj="$3" D BEFORE OUT RC printed; shift 3
    D=$(make_repo "${FINISH_CONF:-default}")
    (cd "$D" && ${FINISH_SETUP:-true}) >/dev/null 2>&1 || die "setup for '$desc' failed"
    BEFORE=$(git -C "$D" rev-parse main)
    OUT=$(cd "$D" && "$@" 2>&1); RC=$?
    say "$([ "$RC" -ne 0 ] && echo refused)$(git -C "$D" rev-parse main)$(grep -c "^║   FLIGHT_RULES_GO_AHEAD=1 $want  *║$" <<<"$OUT")" "refused${BEFORE}1" "$desc: refused, and the box prints $want"
    printed=$(sed -n 's/^║   FLIGHT_RULES_GO_AHEAD=1 \(.*[^ ]\)  *║$/\1/p' <<<"$OUT")
    # The broken-pattern box prints the pattern meant before each command, in turn, as
    # the go-ahead rows do: every one of them, not the first alone (#176 fix review, Y1).
    if [ -n "${FINISH_CONF:-}" ]; then
        say "$(sed -n -e 's/ *║$//' -e "s/^║   FLIGHT_RULES_PR_ONLY_BRANCHES='<pattern>' \(.*\)\$/\1/p" <<<"$OUT")" "$printed" "…and the pattern row comes before each of them"
    fi
    RC=0
    while IFS= read -r c; do
        # shellcheck disable=SC2086 # the printed command, word-split as a person types it
        (cd "$D" && GIT_EDITOR=true FLIGHT_RULES_GO_AHEAD=1 $c) >/dev/null 2>&1 || RC=$?
    done <<<"$printed"
    say "$RC|$(git -C "$D" log -1 --format=%s main)|$(git -C "$D" status --porcelain=v1 --untracked-files=no | wc -l | tr -d ' ')|$(git -C "$D" status 2>&1 | grep -c 'in progress\|You are in the middle')" "0|$subj|0|0" "…which, run as printed, lands it on main and leaves nothing in progress"
    rm -rf "$(dirname "$D")"
}
patch_dir=$(mktemp -d "$TMPROOT/p.XXXXXX")
am_patch() { git format-patch -q -1 feature/x -o "$patch_dir" && git am "$patch_dir"/*.patch; }
# Two commits, so git keeps a sequencer: feature/x gains a second one first.
range_pick() {
    git checkout -q feature/x && echo y > y.txt && git add -A && git commit -qm "feature: y" \
        && git checkout -q main && git cherry-pick main..feature/x
}
echo "A refused operation left half-done: the printed way through finishes it (M2):"
finishes "a cherry-pick of one commit" "git cherry-pick --continue" "feature: x" git cherry-pick feature/x
finishes "a cherry-pick of two" "git cherry-pick --continue" "feature: y" range_pick
finishes "a revert of one commit" "git commit --no-edit" 'Revert "chore: second"' git revert --no-edit HEAD
finishes "a revert of two" "git commit --no-edit" 'Revert "chore: base"' git revert --no-edit HEAD HEAD~1
finishes "a git am" "git am --continue" "feature: x" am_patch
# A merge too, and on the full set install.sh installs, where pre-merge-commit refuses
# it first and its box prints the finishing command: never run as printed before
# (0.29.0 release review, second pass, V12).
finishes "a merge" "git commit --no-edit" "Merge branch 'feature/x'" git merge --no-edit feature/x
full_set() {
    local h
    for h in pre-merge-commit commit-msg pre-rebase post-merge pre-commit pre-push; do
        cp "$(dirname "$HOOK_SRC")/$h" "$(git config core.hooksPath)/" || return 1
    done
    cp "$(dirname "$HOOK_SRC")/flight-rules-chain.sh" "$(git config core.hooksPath)/" || return 1
    chmod +x "$(git config core.hooksPath)"/*
}
FINISH_SETUP=full_set finishes "a merge, with every hook installed" "git commit --no-edit" "Merge branch 'feature/x'" git merge --no-edit feature/x
# The same from the box for a PR_ONLY_BRANCHES that does not compile, on main, a branch
# it means: that box printed `<the same command>`, which git refuses with the operation
# still in progress (#176 fix review, X1).
echo "…and from the box for a PR_ONLY_BRANCHES that does not compile (#176):"
FINISH_CONF='PR_ONLY_BRANCHES=^(main' finishes "broken pattern, a cherry-pick of one commit" "git cherry-pick --continue" "feature: x" git cherry-pick feature/x
FINISH_CONF='PR_ONLY_BRANCHES=^(main' finishes "broken pattern, a cherry-pick of two" "git cherry-pick --continue" "feature: y" range_pick
FINISH_CONF='PR_ONLY_BRANCHES=^(main' finishes "broken pattern, a revert of one commit" "git commit --no-edit" 'Revert "chore: second"' git revert --no-edit HEAD
FINISH_CONF='PR_ONLY_BRANCHES=^(main' finishes "broken pattern, a revert of two" "git commit --no-edit" 'Revert "chore: base"' git revert --no-edit HEAD HEAD~1
FINISH_CONF='PR_ONLY_BRANCHES=^(main' finishes "broken pattern, a git am" "git am --continue" "feature: x" am_patch
FINISH_CONF='PR_ONLY_BRANCHES=^(main' finishes "broken pattern, a merge" "git commit --no-edit" "Merge branch 'feature/x'" git merge --no-edit feature/x
# Stopped on a conflict first, resolved, and refused at `--continue` (#161, R4). A side
# branch off main~1 adds s.txt, which main holds with other content: picking it is an
# add/add conflict and reverting it a modify/delete one, main and origin unmoved. A box
# for the pick itself prints the same command, so the conflict is checked, not assumed.
side_s() { git checkout -q -b side main~1 && echo side > s.txt && git add -A && git commit -qm "side: s" && git checkout -q main; }
resolve_continue() {
    git ls-files -u | grep -q . || die "the $1 did not stop on a conflict"
    echo resolved > s.txt && git add s.txt && GIT_EDITOR=true git "$1" --continue
}
pick_conflict() { git cherry-pick side; resolve_continue cherry-pick; }
revert_conflict() { git revert --no-edit side; resolve_continue revert; }
FINISH_SETUP=side_s finishes "a cherry-pick resolved after a conflict" "git cherry-pick --continue" "side: s" pick_conflict
FINISH_SETUP=side_s finishes "a revert resolved after a conflict" "git revert --continue" 'Revert "side: s"' revert_conflict
# main with a commit of its own (made past the hook), and origin/main moved on by
# another clone: the rebase replays it, and moving main at its end is refused.
local_and_upstream() {
    local o; o=$(mktemp -d "$TMPROOT/o.XXXXXX")
    git clone -q "$(git config remote.origin.url)" "$o/c" 2>/dev/null && (cd "$o/c" \
        && git config user.email t@t.t && git config user.name t && echo u > u.txt \
        && git add -A && git commit -qm "chore: upstream" && git push -q origin main) \
        && git fetch -q origin && echo m > m.txt && git add -A \
        && git -c core.hooksPath=/dev/null commit -qm "chore: local"
}
# `pre-rebase` refuses this first in a full install. `--apply` is not run: refused here,
# it leaves rebase-apply without its head-name, and git can neither continue nor abort.
FINISH_SETUP=local_and_upstream finishes "a rebase of main" "git rebase --continue" "chore: local" git rebase origin/main
D=$(make_repo default); git -C "$D" checkout -q feature/x; BEFORE=$(git -C "$D" rev-parse main)
mkdir -p "$D/$(git -C "$D" rev-parse --git-path sequencer)" || die "no sequencer in $D"   # an operation in progress on feature/x
[ -d "$D/.git/sequencer" ] || die "the sequencer is not where git looks for it"
OUT=$(git -C "$D" branch -f main feature/x 2>&1); RC=$?
say "$([ "$RC" -ne 0 ] && echo refused)$(git -C "$D" rev-parse main)$(grep -c '^║   FLIGHT_RULES_GO_AHEAD=1 <the same command>  *║$' <<<"$OUT")" "refused${BEFORE}1" "main moved from another branch, an operation in progress there: the same command, not that operation's"
rm -rf "$(dirname "$D")"

echo "In a SHA-256 repository, whose null ID is 64 zeros, not 40 (#232):"
# Both hooks compared IDs with SHA-1's 40 zeros, so there a deletion or a new branch read
# as a move to a commit. Each hook's cases here: a new branch, a deletion, an update.
# Where this git cannot make and clone a SHA-256 repository (git < 2.29 has no
# --object-format), each is said as skipped, and counted as neither passed nor failed.
S256=$(t=$(mktemp -d "$TMPROOT/s.XXXXXX") \
    && { git init -q --bare --object-format=sha256 "$t/up.git" >/dev/null 2>&1 || { echo "git init --object-format=sha256 failed"; exit; }; } \
    && { git clone -q "$t/up.git" "$t/c" >/dev/null 2>&1 || { echo "a clone of an empty SHA-256 repository failed"; exit; }; } \
    && { [ "$(git -C "$t/c" rev-parse --show-object-format 2>/dev/null)" = sha256 ] || echo "a clone of an empty SHA-256 repository is not SHA-256"; })
# on256 <what> <case>: the case, or a line saying it was skipped and why.
on256() { if [ -n "$S256" ]; then echo "  ⏭️  $1: skipped: git without sha256 ($S256)"; else "$2"; fi; }
s256_gate() {
    local D OUT RC up
    D=$(OBJ_FMT=sha256 make_repo default); up=$(git -C "$D" rev-parse origin/main)
    git -C "$D" checkout -q feature/x
    OUT=$(git -C "$D" branch -D main 2>&1); RC=$?
    say "$RC$(grep -c 'PROTECTED BRANCH' <<<"$OUT")$(git -C "$D" rev-parse -q --verify main | wc -l | tr -d ' ')" "000" "the ref gate: deleting the PR-only main: allowed, and deleted"
    OUT=$(git -C "$D" branch main origin/main 2>&1); RC=$?
    say "$RC$(git -C "$D" rev-parse main)" "0$up" "…creating it again at origin/main: allowed"
    OUT=$(git -C "$D" branch -f main feature/x 2>&1); RC=$?
    say "$([ "$RC" -ne 0 ] && echo refused)$(grep -c 'PROTECTED BRANCH — main' <<<"$OUT")$(git -C "$D" rev-parse main)" "refused1$up" "…moving it to a commit not on origin/main: refused, and not moved"
    OUT=$(git -C "$D" branch -f main origin/main~1 2>&1); RC=$?
    say "$RC$(git -C "$D" rev-parse main)" "0$(git -C "$D" rev-parse origin/main~1)" "…moving it back along origin/main: allowed"
}
s256_direct() {
    local D OUT RC
    D=$(OBJ_FMT=sha256 dvrepo); git -C "$D" checkout -q main
    OUT=$(git -C "$D" branch -D dev 2>&1); RC=$?
    say "$RC$(grep -c 'flight-rules:' <<<"$OUT")$(git -C "$D" rev-parse -q --verify dev | wc -l | tr -d ' ')" "000" "the ref gate: deleting a protected dev: silent, and deleted"
    OUT=$(git -C "$D" branch dev origin/dev 2>&1); RC=$?
    say "$RC$(grep -c 'flight-rules:' <<<"$OUT")$(git -C "$D" rev-parse dev)" "00$(git -C "$D" rev-parse origin/dev)" "…creating it again at origin/dev: silent"
    git -C "$D" checkout -q dev
    OUT=$(git -C "$D" commit -q --allow-empty -m "chore: on dev itself" 2>&1); RC=$?
    say "$RC$(moved "$OUT" dev)" "01" "…a commit made on it: warned"
}
s256_push() {
    local D OUT RC
    D=$(OBJ_FMT=sha256 dvrepo unpushed)
    OUT=$(git -C "$D" push origin dev 2>&1); RC=$?
    say "$RC$(grep -c 'flight-rules:' <<<"$OUT")$(git -C "$D" ls-remote origin dev | cut -f1)" "00$(git -C "$D" rev-parse dev)" "pre-push: dev's first push: not checked, and pushed"
    git -C "$D" commit -q --allow-empty -m "chore: direct" 2>/dev/null
    OUT=$(git -C "$D" push origin dev 2>&1); RC=$?
    say "$RC$(pushed "$OUT" 1 dev)$(git -C "$D" ls-remote origin dev | cut -f1)" "01$(git -C "$D" rev-parse dev)" "…a push of dev carrying a direct commit: warned, and pushed"
    OUT=$(git -C "$D" push origin --delete dev 2>&1); RC=$?
    say "$RC$(blocked "$OUT")$(has_remote "$D" dev)" "111" "…deleting dev on the remote: stopped, and kept"
    OUT=$(FLIGHT_RULES_GO_AHEAD=1 git -C "$D" push origin --delete dev 2>&1); RC=$?
    say "$RC$(blocked "$OUT")$(has_remote "$D" dev)" "000" "…and with FLIGHT_RULES_GO_AHEAD=1: deleted"
}
on256 "the ref gate on a PR-only branch: deleted, created, moved" s256_gate
on256 "the ref gate on a protected dev: deleted, created, moved" s256_direct
on256 "pre-push: a new branch, an update, a deletion" s256_push

finish
