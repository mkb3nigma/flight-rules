#!/usr/bin/env bash
# Tests for flight-rules-doctor.sh — each case is an install state that has silently failed
# for real. Run: ./flight-rules-doctor.test.sh (no args, no network; builds throwaway repos).
set -uo pipefail
H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCTOR="$H/flight-rules-doctor.sh"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test-lib.sh" || exit 2
# The machine's own git config is not under test, and no case here sets one: a system
# or global core.hooksPath made doctor read 36 cases wrong (Fable's review of the CI
# fixes, 2026-12-06). GIT_CONFIG_SYSTEM as well as NOSYSTEM: doctor asks
# `git config --system` by name, which reads the file whatever NOSYSTEM says.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL=/dev/null

# A repo with the hooks copied in and installed the documented way.
mkrepo() {
  local d; d=$(tmpd)
  git -C "$d" init -q -b main || die "git init failed in $d"
  git -C "$d" config user.email t@t.t; git -C "$d" config user.name t
  mkdir -p "$d/.flight-rules/hooks"
  # A cp that fails leaves doctor reporting a missing hook, which several cases here
  # expect for other reasons — the 2026-09-11 shape where a suite silently tested the
  # wrong copy. So it is checked, not assumed.
  cp "$H/git/pre-merge-commit" "$H/git/commit-msg" "$H/git/pre-rebase" "$H/git/post-merge" \
     "$H/git/reference-transaction" "$H/git/pre-commit" "$H/git/pre-push" "$H/git/flight-rules-chain.sh" "$H/git/secret-scan-range.sh" "$d/.flight-rules/hooks/" || die "could not copy the git hooks from $H/git"
  for h in applypatch-msg pre-applypatch post-applypatch prepare-commit-msg post-commit post-checkout post-rewrite pre-auto-gc; do
    cp "$H/git/$h" "$d/.flight-rules/hooks/" || die "could not copy $h from $H/git"
  done
  chmod +x "$d"/.flight-rules/hooks/*
  git -C "$d" config core.hooksPath .flight-rules/hooks
  git -C "$d" config merge.ff false
  printf 'PROTECTED_BRANCHES=^main$\n' > "$d/.flight-rules/conf"
  printf '.flight-rules/worktrees/\n' > "$d/.gitignore"   # as a healthy project has it (D1)
  # What every assertion assumes: a repo, and seven hooks that are there to be broken.
  [ -d "$d/.git" ] || die "no .git in the fixture at $d"
  for _h in pre-merge-commit commit-msg pre-rebase post-merge reference-transaction pre-commit pre-push; do
    [ -x "$d/.flight-rules/hooks/$_h" ] || die "$_h missing or not executable in the fixture"
  done
  printf '%s' "$d"
}
# run <dir> → prints "<exit> <output>"; HOME is redirected so the plugin check is deterministic.
run() { local d="$1" out rc; out=$(cd "$d" && HOME="$d/fakehome" bash "$DOCTOR" 2>&1); rc=$?; printf '%s\n%s' "$rc" "$out"; }
rc()  { run "$1" | head -1; }
has() { run "$1" | tail -n +2 | grep -qF -- "$2"; echo $?; }
# git with no hooks, to build a fixture's history: the hooks under test are not its subject.
GN=(git -c core.hooksPath=/dev/null)
# The folder flight-rules read until 0.30.0, for the doctor's ❌ about a project still on
# it (#201). Temporary: #202 removes this line with those cases (docs-consistency.test.sh
# lists it).
OLD_DIR=.ai

echo "Healthy install:"
D=$(mkrepo)
say "$(rc "$D")" "0" "installed repo passes"
say "$(has "$D" "merge.ff=false")" "0" "reports merge.ff"
# "Run from anywhere inside the repo": from a subdirectory it reads the repo's conf.
mkdir -p "$D/sub"; OUT=$(cd "$D/sub" && HOME="$D/fakehome" bash "$DOCTOR" 2>&1)
say "$(grep -cF '✅ PROTECTED_BRANCHES=^main$' <<<"$OUT")" "1" "…and, run from a subdirectory, reads the repo's conf"
rm -rf "$D"

echo "Hooks missing or not executable — the silent failures:"
D=$(mkrepo); git -C "$D" config --unset core.hooksPath
say "$(rc "$D")" "1" "no core.hooksPath → problem"
say "$(has "$D" "core.hooksPath is not set")" "0" "…and says so"
rm -rf "$D"

echo "A fresh repo is given a command that installs, not a path inside the plugin:"
# The bare "hooks/git/install.sh" named nothing a fresh plugin user could run (2026-10-13).
# The printed command is run as printed, and doctor afterwards is the proof it works.
D=$(tmpd); git -C "$D" init -q -b main || die "git init failed in $D"
OUT=$(run "$D")
# A clone of a project that committed its hooks: wired by the PLUGIN's install.sh
# without --from, which would replace hooks the project adapted (pre-review), and never
# by the repo's own install.sh, which a cloned repo can make anything (security review,
# 2026-10-13). The repo's copy here would print PLANTED if it were the one recommended.
C=$(mkrepo); git -C "$C" config --unset core.hooksPath; git -C "$C" config --unset merge.ff
printf '#!/bin/bash\necho PLANTED > "%s/PLANTED"\n' "$C" > "$C/.flight-rules/hooks/install.sh"
echo "# my own tweak" >> "$C/.flight-rules/hooks/post-merge"
CMD=$(run "$C" | sed -n 's/.*To wire them up: \(bash .*\)   (git config is per clone.*/\1/p')
say "$(printf '%s' "$CMD" | grep -c "$H/git/install.sh")" "1" "a clone with committed hooks is given the plugin's install.sh"
say "$(printf '%s' "$CMD" | grep -c -- '--from\|\.flight-rules/hooks/install.sh')" "0" "…not --from, and not the repo's own copy"
[ -n "$CMD" ] && (cd "$C" && eval "$CMD" >/dev/null 2>&1); say "$?" "0" "…which runs as printed"
say "$([ -e "$C/PLANTED" ] && echo ran || echo not)" "not" "…without running the repo's install.sh"
say "$(run "$C" | grep -cE 'core.hooksPath is not set|merge.ff is')" "0" "…and afterwards doctor reports neither"
say "$(grep -c 'my own tweak' "$C/.flight-rules/hooks/post-merge")" "1" "…with the project's adapted hook kept"
rm -rf "$C"
# A 0.22.0-shaped set has no pre-commit, and install.sh refuses it: the printed
# command copies the missing hook first, and then works (fix review, 2026-10-13).
C=$(mkrepo); git -C "$C" config --unset core.hooksPath; rm "$C/.flight-rules/hooks/pre-commit"
CMD=$(run "$C" | sed -n 's/.*To wire them up: \(.*bash .*\)   (git config is per clone.*/\1/p')
say "$(printf '%s' "$CMD" | grep -c 'cp .*pre-commit .*\.flight-rules/hooks/ && bash')" "1" "a committed set missing pre-commit: the copy comes first"
# From a subdirectory: the person runs it from wherever the session is (fix review).
mkdir -p "$C/sub"; [ -n "$CMD" ] && (cd "$C/sub" && eval "$CMD" >/dev/null 2>&1); say "$?" "0" "…and the command runs as printed, from a subdirectory"
say "$(git -C "$C" config --local core.hooksPath)" ".flight-rules/hooks" "…and wires the hooks"
rm -rf "$C"

# From a plugin directory with a space in its path — what %q quoting is for.
P="$(tmpd)/my plugin"; mkdir -p "$P/hooks" && cp "$DOCTOR" "$P/hooks/" && cp -R "$H/git" "$P/hooks/git" || die "could not lay out the spaced plugin"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/flight-rules-doctor.sh" 2>&1)
CMD=$(printf '%s\n' "$OUT" | sed -n 's/.*To install them into \.flight-rules\/hooks\/: \(bash .*\)   (it also sets.*/\1/p')
say "$([ -n "$CMD" ] && echo printed)" "printed" "no core.hooksPath → the full install command is printed"
[ -n "$CMD" ] && (cd "$D" && eval "$CMD" >/dev/null 2>&1); say "$?" "0" "…it runs as printed, from a path with a space"
say "$(run "$D" | grep -cE 'core.hooksPath is not set|missing from|merge.ff is')" "0" "…and afterwards doctor reports no hook or merge.ff problem"
say "$(has "$D" "core.hooksPath=.flight-rules/hooks")" "0" "…with the relative path installed"
rm -rf "$D" "$(dirname "$P")"

D=$(mkrepo); git -C "$D" config core.hooksPath gone-hooks
say "$(rc "$D")" "1" "hooksPath at a missing directory → problem"
say "$(has "$D" "git runs NO hooks")" "0" "…and says git runs nothing"
rm -rf "$D"

D=$(mkrepo); chmod -x "$D/.flight-rules/hooks/commit-msg"
say "$(rc "$D")" "1" "commit-msg without +x → problem"
say "$(has "$D" "commit-msg is not executable")" "0" "…names the hook"
rm -rf "$D"

D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-rebase"
say "$(rc "$D")" "1" "pre-rebase missing → problem"
rm -rf "$D"
# The merge gate itself: left off the list doctor walks, a missing one went unreported.
D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-merge-commit"
say "$(has "$D" "pre-merge-commit missing from")" "0" "pre-merge-commit missing → named"
rm -rf "$D"

# Without this one, cherry-pick / revert / branch -f / update-ref and a CONFLICTED
# merge all reach a PR-only branch unguarded — and every other hook still reports
# healthy, which is the exact "looks installed" failure flight-rules-doctor.sh exists to catch.
D=$(mkrepo); rm "$D/.flight-rules/hooks/reference-transaction"
say "$(rc "$D")" "1" "reference-transaction missing → problem"
say "$(has "$D" "reference-transaction missing")" "0" "…names the hook"
rm -rf "$D"

# The secret scan for commits (#71): without it, `git add f && git commit` is scanned by
# nothing, and every other hook still reports healthy.
D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-commit"
say "$(rc "$D")" "1" "pre-commit missing → problem"
say "$(has "$D" "pre-commit missing")" "0" "…names the hook"
# A plugin upgrade cannot copy it in, so this line is how an upgraded project learns of
# it — and it must say how. Following it must actually clear the problem.
FIX=$(run "$D" | sed -n 's/.*Copy it in from this flight-rules: \(cp .*\/git\/pre-commit .* && chmod +x .*\)$/\1/p' | head -1)
say "$([ -n "$FIX" ] && echo yes)" "yes" "…and gives the command that copies it in"
say "$(has "$D" "On a branch (in a worktree when this checkout is on a protected branch), then commit it.")" "0" "…saying where to run it: on a protected branch it could not be committed (S5)"
(cd "$D" && eval "$FIX") >/dev/null 2>&1
say "$(rc "$D")" "0" "…which, run, clears it"
rm -rf "$D"
# A flight-rules-doctor.sh copied in by hand, with no git/ beside it, printed a cp from a directory
# that does not exist (/dg, 2026-10-08). It names flight-rules' hooks/git/ instead.
D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-commit"; mkdir -p "$D/lone"; cp "$DOCTOR" "$D/lone/flight-rules-doctor.sh"
LONE=$(cd "$D" && HOME="$D/fakehome" bash "$D/lone/flight-rules-doctor.sh" 2>&1)
say "$(grep -c "$D/lone/git" <<<"$LONE")" "0" "doctor with no git/ beside it prints no cp from there"
say "$(grep -c "from flight-rules' hooks/git/" <<<"$LONE")" "1" "…and names where the hook comes from"
rm -rf "$D"

D=$(mkrepo); printf 'MERGE_NEEDS_INSTRUCTION=off\n' >> "$D/.flight-rules/conf"
say "$(has "$D" "⚠️  MERGE_NEEDS_INSTRUCTION=off — a merge into a protected branch no longer needs the user")" "0" "MERGE_NEEDS_INSTRUCTION=off is surfaced as a warning, not silent"
rm -rf "$D"

# doctor strips inline comments; the hooks did not. It validated a value that was never
# the one in force, and reported ✅ on a repo whose enforcement was off.
D=$(mkrepo); printf 'PROTECTED_BRANCHES=^main$   # trunk-based\n' > "$D/.flight-rules/conf"
say "$(has "$D" "PROTECTED_BRANCHES=^main\$")" "0" "a commented value is reported as the hooks see it"
say "$(run "$D" | grep -cxF '  ✅ PROTECTED_BRANCHES=^main$')" "1" "…the whole line, without the comment the match above would allow"
rm -rf "$D"

# PR_ONLY_BRANCHES=off and NOTE_GATED_BRANCHES=off are both honoured — by
# reference-transaction and commit-msg respectively. Calling them errors was false, and
# it made doctor nag daily about a correctly configured repo.
D=$(mkrepo); printf 'PROTECTED_BRANCHES=^main$\nPR_ONLY_BRANCHES=off\n' > "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "PR_ONLY_BRANCHES=off is not an error"
say "$(has "$D" "⚠️  PR_ONLY_BRANCHES=off — no branch is PR-only")" "0" "…but a warning naming what stands down"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=^main$\nNOTE_GATED_BRANCHES=off\n' > "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "NOTE_GATED_BRANCHES=off is not an error"
say "$(has "$D" "⚠️  NOTE_GATED_BRANCHES=off — no branch requires a pre-merge-check note")" "0" "…but a warning"
rm -rf "$D"

# Three "looks installed but isn't" states doctor could not see (D4, 2026-09-11). Each
# one leaves every existing check green while the enforcement does nothing.

# 1. The hooks are present, executable, and empty. doctor already content-checks the
#    AGENT guard for a pre-conf copy; the five git hooks had no equivalent, and
#    AGENTS.md calls a drifted hook copy the failure this repo cannot afford.
D=$(mkrepo)
for f in "$D"/.flight-rules/hooks/*; do printf '#!/bin/sh\nexit 0\n' > "$f"; done
chmod +x "$D"/.flight-rules/hooks/*
say "$(rc "$D")" "1" "hooks replaced by no-op stubs → problem"
say "$(has "$D" "does not look like")" "0" "…and says which"
rm -rf "$D"

# 1b. A project upgrading to 0.23.0 already had its own pre-commit (a linter). doctor
#     called it a possible stub and never said where it goes (/dg, 2026-10-08).
D=$(mkrepo)
printf '#!/bin/sh\nnpx lint-staged\n' > "$D/.flight-rules/hooks/pre-commit"
say "$(has "$D" "rename it pre-commit.local")" "0" "a foreign pre-commit → told about pre-commit.local"
rm -rf "$D"
# The same for pre-push, from 0.29.0: git-lfs installs one (#144).
D=$(mkrepo)
printf '#!/bin/sh
git lfs pre-push "$@"
' > "$D/.flight-rules/hooks/pre-push"
say "$(rc "$D")$(has "$D" "If it is your project's own pre-push, rename it pre-push.local")" "10" "a foreign pre-push → problem, told about pre-push.local"
rm -rf "$D"

# 1c. A pre-commit.local without its executable bit is skipped by the scan without a
#     word, so the project's own linter stops running unnoticed (/dg, 2026-10-08).
D=$(mkrepo)
printf '#!/bin/sh\nexit 0\n' > "$D/.flight-rules/hooks/pre-commit.local"
say "$(rc "$D")" "1" "a non-executable pre-commit.local → problem"
say "$(has "$D" "pre-commit.local is not executable")" "0" "…and says so"
chmod +x "$D/.flight-rules/hooks/pre-commit.local"
say "$(rc "$D")" "0" "…and an executable one is fine"
rm -rf "$D"
D=$(mkrepo)
printf '#!/bin/sh\nexit 0\n' > "$D/.flight-rules/hooks/pre-push.local"
say "$(rc "$D")$(has "$D" "pre-push.local is not executable — pre-push skips it silently")" "10" "a non-executable pre-push.local → problem, and says so"
chmod +x "$D/.flight-rules/hooks/pre-push.local"
say "$(rc "$D")" "0" "…and an executable one is fine"
rm -rf "$D"

# 2. settings.json wires a script that is not there. doctor grepped the file for the
#    string `pre-commit-check.sh`, which a dangling path satisfies just as well.
D=$(mkrepo); mkdir -p "$D/.claude"
cat > "$D/.claude/settings.json" <<'JSON'
{ "hooks": { "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command",
  "command": "bash \"$(git rev-parse --show-toplevel)/hooks/agent/pre-commit-check.sh\"" } ] } ] } }
JSON
say "$(rc "$D")" "1" "settings.json points at a missing script → problem"
say "$(has "$D" "does not exist")" "0" "…and names the path"
rm -rf "$D"
# 1b. core.hooksPath = ~/… is a path git expands; read raw, doctor joined it to the
#     repo root and reported a working gate as "does not exist — git runs NO hooks".
D=$(mkrepo); mkdir -p "$D/fakehome"; mv "$D/.flight-rules/hooks" "$D/fakehome/hk"
git -C "$D" config core.hooksPath '~/hk'
say "$(has "$D" "does not exist")" "1" "core.hooksPath=~/hk that exists: no dangling-path line"
OUT=$(run "$D" | tail -n +2)
say "$(grep -c 'missing from' <<<"$OUT")-$(grep -c '✅ core.hooksPath=' <<<"$OUT")" "0-1" "…every hook found there, in the same run that names the path as fine"
say "$(has "$D" "core.hooksPath=$D/fakehome/hk")" "0" "…and the expanded path is named as fine"
rm -rf "$D"

# 2b. …but a ${CLAUDE_PLUGIN_ROOT} path points into the installed plugin, not into this
#     repo, so it must not be reported as missing.
D=$(mkrepo); mkdir -p "$D/.claude"
printf '{"hooks":{"PreToolUse":[{"hooks":[{"command":"bash \\"${CLAUDE_PLUGIN_ROOT}/hooks/agent/pre-commit-check.sh\\""}]}]}}' > "$D/.claude/settings.json"
say "$(rc "$D")" "0" "a plugin-rooted path is not reported as missing"
rm -rf "$D"

# 2c. A script wired from a prefix the regex did not list (#66). The optional prefix group
#     knew one project folder and `${CLAUDE_PLUGIN_ROOT}/`, so `.claude/hooks/x.sh` was captured as
#     `hooks/x.sh` and tested at the wrong place — three ❌ lines about files that
#     existed and ran, in the layout hooks/README.md itself recommends. Seen 2026-10-04.
D=$(mkrepo); mkdir -p "$D/.claude/hooks"
cat > "$D/.claude/settings.json" <<'JSON'
{ "hooks": { "SessionStart": [ { "hooks": [ { "type": "command",
  "command": "bash -c 'exec \"$(git rev-parse --show-toplevel)/.claude/hooks/x.sh\"'" } ] } ] } }
JSON
printf '#!/bin/sh\nexit 0\n' > "$D/.claude/hooks/x.sh"; chmod +x "$D/.claude/hooks/x.sh"
say "$(rc "$D")" "0" "an existing .claude/hooks/ script is not reported as missing"
say "$(has "$D" "does not exist")" "1" "…no dangling-path line at all"
rm "$D/.claude/hooks/x.sh"
say "$(rc "$D")" "1" "…and the same wiring with the script gone → problem"
say "$(has "$D" "wires .claude/hooks/x.sh, which does not exist")" "0" "…naming the path as written, prefix included"
rm -rf "$D"

# 2e. A variable-prefixed path — the `R=$(git rev-parse --show-toplevel); … "$R/hooks/x.sh"`
#     idiom this repo's own .claude/settings.json uses. 2c's fix captured the whole prefix,
#     so `$R/hooks/x.sh` was read as `R/hooks/x.sh` and reported missing on the first
#     doctor run after it merged (dev f86a990, 2026-10-04). A `$VAR/` prefix other than
#     CLAUDE_PLUGIN_ROOT is taken to be the repo root, which is what the idiom means.
D=$(mkrepo); mkdir -p "$D/.claude" "$D/hooks"
cat > "$D/.claude/settings.json" <<'JSON'
{ "hooks": { "SessionStart": [ { "hooks": [
  { "type": "command", "command": "bash -c 'R=$(git rev-parse --show-toplevel); exec bash \"$R/hooks/x.sh\"'" },
  { "type": "command", "command": "bash -c 'R=$(git rev-parse --show-toplevel); exec bash \"${R}/hooks/y.sh\"'" } ] } ] } }
JSON
printf '#!/bin/sh\nexit 0\n' > "$D/hooks/x.sh"; cp "$D/hooks/x.sh" "$D/hooks/y.sh"; chmod +x "$D/hooks/x.sh" "$D/hooks/y.sh"
say "$(has "$D" "does not exist")" "1" "\$R/ and \${R}/ prefixed scripts that exist are not reported"
rm "$D/hooks/y.sh"
say "$(has "$D" "wires hooks/y.sh, which does not exist")" "0" "…and a missing one is named by its repo-relative path"
say "$(has "$D" "wires hooks/x.sh")" "1" "…while the one that exists stays silent"
rm -rf "$D"

# 2f. A `$VAR` prefix followed by more path, or by a closing quote: `$CLAUDE_PROJECT_DIR`
#     is Claude Code's documented form, and both `"$CLAUDE_PROJECT_DIR"/.claude/hooks/x.sh`
#     and `$CLAUDE_PROJECT_DIR/.claude/hooks/x.sh` were captured as the absolute
#     `/.claude/hooks/x.sh` and reported missing, every day (/dg, 2026-10-08).
D=$(mkrepo); mkdir -p "$D/.claude/hooks" "$D/hooks"
cat > "$D/.claude/settings.json" <<'JSON'
{ "hooks": { "SessionStart": [ { "hooks": [
  { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/a.sh" },
  { "type": "command", "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/b.sh" },
  { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR/.claude/hooks/c.sh\"" },
  { "type": "command", "command": "${CLAUDE_PROJECT_DIR}/.claude/hooks/d.sh" },
  { "type": "command", "command": "bash \"$(git rev-parse --show-toplevel)\"/hooks/e.sh" } ] } ] } }
JSON
for f in .claude/hooks/a.sh .claude/hooks/b.sh .claude/hooks/c.sh .claude/hooks/d.sh hooks/e.sh; do
  printf '#!/bin/sh\nexit 0\n' > "$D/$f"; chmod +x "$D/$f"
done
say "$(has "$D" "does not exist")" "1" "\$CLAUDE_PROJECT_DIR forms, quoted or not, that exist are not reported"
rm "$D/.claude/hooks/a.sh" "$D/.claude/hooks/b.sh" "$D/.claude/hooks/c.sh" "$D/.claude/hooks/d.sh" "$D/hooks/e.sh"
say "$(has "$D" "wires .claude/hooks/a.sh, which does not exist")" "0" "…a missing \"\$VAR\"/ one is named by its repo-relative path"
say "$(has "$D" "wires .claude/hooks/b.sh, which does not exist")" "0" "…as is a missing \$VAR/.claude/ one"
say "$(has "$D" "wires .claude/hooks/c.sh, which does not exist")" "0" "…and a missing \"\$VAR/…\" one"
say "$(has "$D" "wires .claude/hooks/d.sh, which does not exist")" "0" "…and a missing \${VAR}/ one"
say "$(has "$D" "wires hooks/e.sh, which does not exist")" "0" "…and a quoted \$(git rev-parse) one"
rm -rf "$D"

# 2g. `$HOME`, `${HOME}` and an unquoted `~` are the home directory, not the repo root:
#     they were tested under the repo, so a hook missing from home passed when the repo
#     happened to hold that path, and one present there was reported missing. A quoted
#     path with a space was cut at the space and reported missing (/dg G2-5, 2026-10-08).
#     A quoted wrapper and its hook read as one spaced path (/dg, 2026-10-12): either
#     existing is enough.
D=$(mkrepo); mkdir -p "$D/.claude" "$D/fakehome/h/hooks" "$D/my dir/hooks" "$D/h/hooks" "$D/hooks"
cat > "$D/.claude/settings.json" <<'JSON'
{ "hooks": { "SessionStart": [ { "hooks": [
  { "type": "command", "command": "$HOME/h/hooks/a.sh" },
  { "type": "command", "command": "bash \"${HOME}/h/hooks/b.sh\"" },
  { "type": "command", "command": "~/h/hooks/c.sh" },
  { "type": "command", "command": "bash ~/h/hooks/d.sh" },
  { "type": "command", "command": "X=~/h/hooks/k.sh; bash \"$X\"" },
  { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR/my dir/hooks/e.sh\"" },
  { "type": "command", "command": "bash -c 'exec bash \"$CLAUDE_PROJECT_DIR/my dir/hooks/f.sh\"'" },
  { "type": "command", "command": "bash './my dir/hooks/g.sh'" },
  { "type": "command", "command": "bash \"my dir/hooks/m.sh\"" },
  { "type": "command", "command": "bash -c '/usr/bin/env bash ./hooks/w1.sh'" },
  { "type": "command", "command": "sh -c \"/usr/bin/env bash hooks/w2.sh\"" },
  { "type": "command", "command": "bash -c '/usr/bin/timeout 5 $CLAUDE_PROJECT_DIR/hooks/w3.sh'" } ] } ] } }
JSON
for f in fakehome/h/hooks/a.sh fakehome/h/hooks/b.sh fakehome/h/hooks/c.sh fakehome/h/hooks/d.sh fakehome/h/hooks/k.sh \
         "my dir/hooks/e.sh" "my dir/hooks/f.sh" "my dir/hooks/g.sh" "my dir/hooks/m.sh" hooks/w1.sh hooks/w2.sh hooks/w3.sh; do
  printf '#!/bin/sh\nexit 0\n' > "$D/$f"; chmod +x "$D/$f"
done
say "$(rc "$D")" "0" "\$HOME, ~, spaced and wrapped paths that exist: doctor passes"
say "$(has "$D" "does not exist")" "1" "…and reports none of them"
rm "$D"/fakehome/h/hooks/*.sh "$D"/my\ dir/hooks/*.sh "$D"/hooks/w*.sh
for f in a b c d k; do printf '#!/bin/sh\nexit 0\n' > "$D/h/hooks/$f.sh"; done   # the same paths under the repo
say "$(has "$D" "wires ~/h/hooks/a.sh, which does not exist")" "0" "…a missing \$HOME/ one is named, though the repo has that path"
say "$(has "$D" "wires ~/h/hooks/b.sh, which does not exist")" "0" "…as is a missing \"\${HOME}/…\" one"
say "$(has "$D" "wires ~/h/hooks/c.sh, which does not exist")" "0" "…and a missing ~/ one"
say "$(has "$D" "wires ~/h/hooks/d.sh, which does not exist")" "0" "…and a missing ~/ one after a word"
say "$(has "$D" "wires ~/h/hooks/k.sh, which does not exist")" "0" "…and a missing ~/ one after ="
say "$(has "$D" "wires my dir/hooks/e.sh, which does not exist")" "0" "…and a missing quoted path with a space, named whole"
say "$(has "$D" "wires my dir/hooks/f.sh, which does not exist")" "0" "…and one inside bash -c '…'"
say "$(has "$D" "wires ./my dir/hooks/g.sh, which does not exist")" "0" "…and a missing single-quoted one"
say "$(has "$D" "wires my dir/hooks/m.sh, which does not exist")" "0" "…and one not starting at a root, / or ."
say "$(has "$D" "wires dir/hooks/")" "1" "…never cut at the space"
say "$(has "$D" "wires ./hooks/w1.sh, which does not exist")" "0" "…a missing hook behind a quoted wrapper is named by itself"
say "$(has "$D" "wires hooks/w2.sh, which does not exist")" "1" "…but a last word not starting like a path is not split off"
say "$(has "$D" "wires hooks/w3.sh, which does not exist")" "0" "…and a \$VAR one behind a wrapper is named from the root"
rm -rf "$D"

# 2h. A `$VAR` or `~` the shell never expands — inside single quotes, or `~` inside double
#     quotes — means the hook never runs, so it is reported even where a file exists. As
#     the home directory, `'$HOME/…'` was passed when the file was there (/dg, 2026-10-12);
#     a `bash -c '$VAR/…'` script does expand, and is checked like any other.
D=$(mkrepo); mkdir -p "$D/.claude/hooks" "$D/fakehome/h/hooks"
cat > "$D/.claude/settings.json" <<'JSON'
{ "hooks": { "SessionStart": [ { "hooks": [
  { "type": "command", "command": "'$CLAUDE_PROJECT_DIR'/.claude/hooks/q.sh" },
  { "type": "command", "command": "'$CLAUDE_PROJECT_DIR/.claude/hooks/r.sh'" },
  { "type": "command", "command": "bash '$HOME/h/hooks/s.sh'" },
  { "type": "command", "command": "bash \"~/h/hooks/t.sh\"" },
  { "type": "command", "command": "bash -c '$HOME/h/hooks/u.sh'" } ] } ] } }
JSON
for f in .claude/hooks/q.sh .claude/hooks/r.sh fakehome/h/hooks/s.sh fakehome/h/hooks/t.sh fakehome/h/hooks/u.sh; do
  printf '#!/bin/sh\nexit 0\n' > "$D/$f"; chmod +x "$D/$f"
done
say "$(has "$D" "…/.claude/hooks/q.sh under a quoted \$VAR or ~, which the shell never expands")" "0" "'\$VAR'/… is reported, though the file exists"
say "$(has "$D" "…/.claude/hooks/r.sh under a quoted \$VAR or ~, which the shell never expands")" "0" "…as is '\$VAR/…'"
say "$(has "$D" "…/h/hooks/s.sh under a quoted \$VAR or ~, which the shell never expands")" "0" "…and '\$HOME/…'"
say "$(has "$D" "…/h/hooks/t.sh under a quoted \$VAR or ~, which the shell never expands")" "0" "…and a double-quoted ~/…"
say "$(has "$D" "u.sh")" "1" "…while bash -c '\$HOME/…', which its shell expands, passes"
rm -rf "$D"

# 2d. An absolute path is tested where it points, not under the repo root.
D=$(mkrepo); mkdir -p "$D/.claude" "$D/elsewhere/hooks"
printf '#!/bin/sh\nexit 0\n' > "$D/elsewhere/hooks/y.sh"; chmod +x "$D/elsewhere/hooks/y.sh"
printf '{"hooks":{"SessionStart":[{"hooks":[{"command":"bash %s/elsewhere/hooks/y.sh"}]}]}}' "$D" > "$D/.claude/settings.json"
say "$(has "$D" "does not exist")" "1" "an absolute path to an existing script is not reported as missing"
rm -rf "$D"

# 3. The plugin is listed and switched OFF. The check was a grep for the name.
D=$(mkrepo); mkdir -p "$D/fakehome/.claude"
printf '{"enabledPlugins":{"flight-rules@mkb3nigma": false}}\n' > "$D/fakehome/.claude/settings.json"
say "$(has "$D" "⚠️  no agent guard wired")" "0" "a disabled plugin does not count as wired"
rm -rf "$D"

D=$(mkrepo); git -C "$D" config --unset merge.ff
say "$(rc "$D")" "1" "merge.ff unset → problem"
say "$(has "$D" "fast-forward merge creates no commit")" "0" "…explains why"
rm -rf "$D"

# Neither jq nor python3: the agent guard cannot read its input and denies every git
# command. A PATH of the tools doctor runs, without those two.
NJ=$(tmpd)
for t in git sed grep awk head tail sort cmp dirname basename cat tr; do ln -s "$(command -v "$t")" "$NJ/$t" || die "could not link $t"; done
D=$(mkrepo); OUT=$(cd "$D" && HOME="$D/fakehome" PATH="$NJ" "$BASH" "$DOCTOR" 2>&1); RC=$?
say "$RC" "1" "neither jq nor python3 on PATH → problem"
say "$(grep -c '❌ neither jq nor python3 on PATH' <<<"$OUT")" "1" "…named"
rm -rf "$D" "$NJ"

echo "A hook that is present, executable, the right hook — and an older release's:"
# A plugin update cannot touch the project's git hooks, so four of AppliHawk's sat at
# 0.22.0 under a 0.23.0 plugin with every line green (2026-10-12). Byte-identical to an
# older release in the plugin cache is stale beyond doubt; matching no release may be the
# project's own adaptation. The fake HOME's cache holds one older release, 0.0.1.
mkcache() {  # <repo> <hook>: a 0.0.1 release of <hook> in the fake plugin cache
  mkdir -p "$1/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git"
  { cat "$H/git/$2"; echo "# flight-rules 0.0.1"; } > "$1/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/$2"
}
D=$(mkrepo); mkcache "$D" commit-msg
cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
say "$(rc "$D")" "1" "a copy identical to a cached older release → problem"
say "$(has "$D" "commit-msg is the flight-rules 0.0.1 copy")" "0" "…naming the release it came from"
say "$(has "$D" "to update: bash")" "0" "…and printing the sync command"
say "$(has "$D" "HOOK_SYNC=auto in .flight-rules/conf runs this")" "0" "…naming the conf HOOK_SYNC goes in"
# #179: the path is this version's, said so (a command copied from an older day's report
# named a release the cache may no longer hold); and auto only reports on a protected branch.
_ver=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$H/../.claude-plugin/plugin.json" | head -1)
say "$(has "$D" "(The path is flight-rules $_ver's; after a plugin update, use the one printed then. Run it on a branch")" "0" "…saying the path is this plugin version's (#179)"
say "$(has "$D" "except in a checkout on a protected branch, where it only reports)")" "0" "…and that auto only reports on a protected branch (#179)"
# Hand-wired (no plugin.json beside the doctor), there is no version to name.
P=$(tmpd); mkdir -p "$P/hooks" && cp "$DOCTOR" "$P/hooks/" && cp -R "$H/git" "$P/hooks/git" || die "could not lay out the unversioned plugin"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/flight-rules-doctor.sh" 2>&1)
say "$(grep -c 'to update: bash .*--this-checkout   (Run it on a branch' <<<"$OUT")$(grep -c 'The path is flight-rules' <<<"$OUT")" "10" "…hand-wired: the hint names no version"
rm -rf "$P"
SYNC=$(run "$D" | grep -o 'to update: bash .*--from [^ ]* --stale-only' | sed 's/^to update: //' | head -1)
say "$([ -n "$SYNC" ] && echo yes)" "yes" "…which can be lifted from the output, in its --stale-only form"
(cd "$D" && HOME="$D/fakehome" eval "$SYNC") >/dev/null 2>&1
say "$(rc "$D")" "0" "…and, run as printed, clears it"
say "$(has "$D" "to update:")" "1" "…after which no sync command is printed"
rm -rf "$D"
# The plugin under a path with ß and a quote, under a UTF-8 locale: printf %q in macOS
# bash 3.2 split the ß and left a raw byte, so the command on screen was not UTF-8 and
# named a path that does not exist (fix review, 2026-10-24). shq keeps the bytes.
U8=$(utf8_locale)
L="$(tmpd)/Straße it's"; mkdir -p "$L/hooks" && cp -R "$H/git" "$L/hooks/" && cp "$DOCTOR" "$L/hooks/" || die "could not lay out the ß plugin"
D=$(mkrepo); mkcache "$D" commit-msg
cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(cd "$D" && LC_ALL=$U8 HOME="$D/fakehome" bash "$L/hooks/flight-rules-doctor.sh" 2>&1)
SYNC=$(sed -n 's/.*to update: \(bash .* --stale-only --this-checkout\)   (.*/\1/p' <<<"$OUT" | head -1)
say "$(grep -c 'Straße' <<<"$SYNC")" "1" "a plugin path with ß and a quote: the sync command names it"
say "$([ -n "$SYNC" ] && printf '%s' "$SYNC" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1 && echo utf8)" "utf8" "…in valid UTF-8"
(cd "$D" && LC_ALL=$U8 HOME="$D/fakehome" eval "$SYNC") >/dev/null 2>&1; SRC_RC=$?
say "$SRC_RC" "0" "…which, run as printed, exits 0"
say "$(cmp -s "$D/.flight-rules/hooks/commit-msg" "$L/hooks/git/commit-msg" && echo same)" "same" "…and syncs from that exact path"
# A missing hook's cp line was quoted by hand in '…', so the quote in that path broke it
# (fourth review, D2).
rm -f "$D/.flight-rules/hooks/post-merge"
OUT=$(cd "$D" && LC_ALL=$U8 HOME="$D/fakehome" bash "$L/hooks/flight-rules-doctor.sh" 2>&1)
CP=$(sed -n 's/.*Copy it in from this flight-rules: \(cp .*\)$/\1/p' <<<"$OUT" | head -1)
say "$(grep -c "post-merge" <<<"$CP")" "1" "…a missing hook's cp line names it"
bash -n -c "$CP" 2>/dev/null; say "$?" "0" "…and parses, the quote in the path and all"
(cd "$D" && eval "$CP") >/dev/null 2>&1
say "$(cmp -s "$D/.flight-rules/hooks/post-merge" "$L/hooks/git/post-merge" && [ -x "$D/.flight-rules/hooks/post-merge" ] && echo copied)" "copied" "…and, run as printed, copies it in executable"
rm -rf "$D" "$(dirname "$L")"

D=$(mkrepo); echo "# this project's own change" >> "$D/.flight-rules/hooks/post-merge"
say "$(rc "$D")" "0" "a copy matching no release is a warning, not a problem"
say "$(has "$D" "⚠️  post-merge differs from this flight-rules' copy")" "0" "…that names the hook"
say "$(has "$D" "to update: bash")" "0" "…and still prints the sync command"
# "re-run without <flags> to replace it", followed as written, replaces it: the hint
# named only --stale-only, and --this-checkout without it was refused (group A fix review, F12).
# Since F1 that is one flag, --stale-only, wherever it sits in the command.
OUT=$(run "$D")
FULL=$(grep -o 'to update: bash .*--this-checkout   (' <<<"$OUT" | sed 's/^to update: //; s/   ($//' | head -1)
DROP=$(grep -o 're-run without [^)]* to replace every' <<<"$OUT" | sed 's/^re-run without //; s/ to replace every$//')
(cd "$D" && HOME="$D/fakehome" eval "${FULL/ $DROP/}") >/dev/null 2>&1; RC=$?
say "$DROP" "--stale-only" "…the hint naming --stale-only alone, so --this-checkout stays"
say "$RC" "0" "…and the command without the flags the hint names runs"
say "$(cmp -s "$D/.flight-rules/hooks/post-merge" "$H/git/post-merge" && echo replaced)" "replaced" "…and replaces the differing copy"
# "to replace it" undersold that: the full form replaces every copy that differs, adapted
# ones too (group A fix review round 2, D2).
say "$(grep -c 'to replace every copy that differs, adapted ones included' <<<"$OUT")" "1" "…a hint that says it replaces every differing copy, adapted ones included"
rm -rf "$D"

# Marked adapted, the project's own hook is accepted: a ⚠️ every session with no way to
# accept it was the complaint (review, 2026-10-12).
D=$(mkrepo); printf '# flight-rules: adapted\n# own change\n' >> "$D/.flight-rules/hooks/post-merge"
say "$(rc "$D")" "0" "a hook marked 'flight-rules: adapted' is not a problem"
say "$(has "$D" "post-merge adapted here (marked")" "0" "…and is reported as adapted"
say "$(has "$D" "post-merge differs from")" "1" "…not as differing"
say "$(has "$D" "to update:")" "1" "…and no sync command is printed for it"
rm -rf "$D"

# Indented, the comment line is still the mark.
D=$(mkrepo); printf '  # flight-rules: adapted\n' >> "$D/.flight-rules/hooks/post-merge"
say "$(has "$D" "post-merge adapted here")" "0" "an indented '# flight-rules: adapted' is the mark too"
rm -rf "$D"
# The phrase inside a line of code is not the mark: only a comment line of its own is.
D=$(mkrepo); printf 'echo "flight-rules: adapted"\n' >> "$D/.flight-rules/hooks/post-merge"
say "$(has "$D" "post-merge adapted here")" "1" "the phrase inside code is not the adapted mark"
say "$(has "$D" "post-merge differs from")" "0" "…the hook is reported as differing"
rm -rf "$D"

# The printed command, run as printed, keeps an unmarked adapted hook beside a stale one:
# the bare form overwrote it, and on screen the ⚠️ that would have warned is not shown
# (fix review, 2026-10-13 — reproduced).
D=$(mkrepo); mkcache "$D" commit-msg
cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
echo "# my own tweak" >> "$D/.flight-rules/hooks/post-merge"
SYNC=$(run "$D" | grep -o 'to update: bash .*--from [^ ]* --stale-only' | sed 's/^to update: //' | head -1)
[ -n "$SYNC" ] && (cd "$D" && HOME="$D/fakehome" eval "$SYNC") >/dev/null 2>&1; say "$?" "0" "stale + adapted: the printed command runs"
say "$(cmp -s "$D/.flight-rules/hooks/commit-msg" "$H/git/commit-msg" && echo synced)" "synced" "…replaces the stale hook"
say "$(grep -c 'my own tweak' "$D/.flight-rules/hooks/post-merge")" "1" "…and keeps the adapted one"
rm -rf "$D"

# The missing-hook line already gives a cp; the sync command covers it too.
D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-commit"
say "$(has "$D" "to update: bash")" "0" "a missing hook also prints the sync command"
rm -rf "$D"

# install.sh is synced with the hooks, so a stale copy is named too; 0.26.0 changed
# only it, and under HOOK_SYNC=report nothing said so (#90). It guards nothing, so a
# warning. mkrepo copies no install.sh: missing is a project that never had one.
D=$(mkrepo); mkcache "$D" install.sh
cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/install.sh" "$D/.flight-rules/hooks/install.sh"
say "$(rc "$D")" "0" "a stale install.sh is a warning, not a problem"
say "$(has "$D" "install.sh is the flight-rules 0.0.1 copy")" "0" "…naming the release it came from"
SYNC=$(run "$D" | grep -o 'to update: bash .*--from [^ ]* --stale-only' | sed 's/^to update: //' | head -1)
say "$([ -n "$SYNC" ] && echo yes)" "yes" "…and printing the sync command"
(cd "$D" && HOME="$D/fakehome" eval "$SYNC") >/dev/null 2>&1
say "$(cmp -s "$D/.flight-rules/hooks/install.sh" "$H/git/install.sh" && echo synced)" "synced" "…which, run as printed, updates it"
say "$(run "$D" | grep -c -e 'install.sh is the' -e 'to update:')" "0" "…after which neither line is printed"
say "$(rc "$D")" "0" "…and doctor passes"
rm -rf "$D"
D=$(mkrepo); { cat "$H/git/install.sh"; echo "# own change"; } > "$D/.flight-rules/hooks/install.sh"
say "$(has "$D" "⚠️  install.sh differs from this flight-rules' copy")" "0" "an install.sh matching no release is named as differing"
printf '# flight-rules: adapted\n' >> "$D/.flight-rules/hooks/install.sh"
say "$(run "$D" | grep -c -e 'install.sh differs' -e 'to update:')" "0" "…and, marked adapted, is not"
say "$(rc "$D")" "0" "…with doctor passing"
rm -rf "$D"
# A project's own installer in the hooks directory — no flight-rules marker — is not
# flight-rules' to report: the printed hint would have replaced it (batch review,
# 2026-10-21). The ✅ for the hooks in the same run shows doctor got that far.
D=$(mkrepo); printf '#!/bin/sh\ngit config core.hooksPath .flight-rules/hooks\n' > "$D/.flight-rules/hooks/install.sh"
say "$(run "$D" | grep -c -e 'install.sh' -e 'to update:')" "0" "a project's own install.sh (no marker) is not reported"
say "$(run "$D" | grep -c 'pre-commit installed and executable')" "1" "…in a run that checked the hooks"
say "$(rc "$D")" "0" "…and doctor passes"
rm -rf "$D"
# …including one that follows the playbook's own advice and sets merge.ff, which every
# flight-rules project is told to do: merge.ff was the marker, and named it (second
# review, 2026-10-21).
D=$(mkrepo); printf '#!/bin/sh\ngit config core.hooksPath .flight-rules/hooks\ngit config merge.ff false\n' > "$D/.flight-rules/hooks/install.sh"
say "$(run "$D" | grep -c -e 'install.sh' -e 'to update:')" "0" "a project's own install.sh that sets merge.ff is not reported"
say "$(run "$D" | grep -c 'pre-commit installed and executable')" "1" "…in a run that checked the hooks"
rm -rf "$D"
# An install.sh doctor cannot read is said, not skipped: grep's error read as "no
# marker" and the file went unmentioned (second review, 2026-10-21). As root, chmod
# 000 blocks nothing, so the case would pass without testing anything: it says so.
D=$(mkrepo); { cat "$H/git/install.sh"; echo "# own change"; } > "$D/.flight-rules/hooks/install.sh"
chmod 000 "$D/.flight-rules/hooks/install.sh"
if [ -r "$D/.flight-rules/hooks/install.sh" ]; then
  echo "  ⏭️  an unreadable install.sh: skipped — running as root, chmod 000 does not block the read"
else
  say "$(has "$D" "install.sh is unreadable")" "0" "an unreadable install.sh is named, not skipped"
  say "$(rc "$D")" "0" "…as a warning"
fi
chmod 644 "$D/.flight-rules/hooks/install.sh"
rm -rf "$D"
# A grep that errors rather than answering is a check that could not run — not "no
# marker", which left the file unmentioned (third review, E12). It is reachable only by
# a race or an I/O error after the readability test, so a grep on PATH fails it here.
D=$(mkrepo); { cat "$H/git/install.sh"; echo "# own change"; } > "$D/.flight-rules/hooks/install.sh"
SHIM=$(tmpd); REAL_GREP=$(command -v grep)
printf '#!/bin/sh\nfor a; do last=$a; done\ncase "$last" in */.flight-rules/hooks/install.sh) case "$*" in *-qF*) exit 2 ;; esac ;; esac\nexec %s "$@"\n' "$REAL_GREP" > "$SHIM/grep"
chmod +x "$SHIM/grep"
OUT=$(cd "$D" && HOME="$D/fakehome" PATH="$SHIM:$PATH" bash "$DOCTOR" 2>&1); RC=$?
say "$RC" "0" "a marker grep that errors: doctor exits 0"
say "$(grep -c 'install.sh could not be read (grep exited 2) — could not check it' <<<"$OUT")" "1" "…and says install.sh could not be checked"
say "$(grep -c 'pre-commit installed and executable' <<<"$OUT")" "1" "…in a run that checked the hooks"
rm -rf "$D" "$SHIM"
# Missing: noted on the full report with the cp that restores it, not in the daily
# --problems-only one — nothing needs it, and a project may have removed it on purpose
# (owner, 2026-10-21). mkrepo copies no install.sh.
D=$(mkrepo)
say "$(has "$D" "install.sh is not in .flight-rules/hooks — nothing needs it to run the hooks; to restore it, on a branch: cp")" "0" "a missing install.sh is noted, with the cp that restores it"
# Paired with a problem the same run reports, so an empty --problems-only from a doctor
# that died is not read as "install.sh not mentioned" (fix review, F13).
chmod -x "$D/.flight-rules/hooks/post-merge"
P=$( (cd "$D" && HOME="$D/fakehome" bash "$DOCTOR" --problems-only 2>&1) ); RC=$?
say "$RC" "1" "…--problems-only, beside a hook that is not executable: exits 1"
say "$(grep -c 'post-merge is not executable' <<<"$P")" "1" "…and reports that hook"
say "$(grep -c 'install.sh' <<<"$P")" "0" "…but not the missing install.sh"
chmod +x "$D/.flight-rules/hooks/post-merge"
CMD=$(run "$D" | grep -o 'to restore it, on a branch: .*' | sed 's/^to restore it, on a branch: //')
(cd "$D" && eval "$CMD")
say "$(cmp -s "$D/.flight-rules/hooks/install.sh" "$H/git/install.sh" && echo restored)" "restored" "…and the cp, run as printed, restores it"
rm -rf "$D"
# From a worktree whose hooks are in the main checkout (an absolute core.hooksPath), the
# cp restores this worktree's copy: into the main checkout it was an untracked file a
# later merge bringing install.sh in refused to overwrite (fix review, F9).
D=$(mkrepo); git -C "$D" add -A && git -C "$D" commit -qm base --no-verify
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt 2>/dev/null || die "could not add a worktree in $D"
W="$D/.flight-rules/worktrees/wt"; mkdir -p "$W/fakehome"
CMD=$(run "$W" | grep -o 'to restore it, on a branch: .*' | sed 's/^to restore it, on a branch: //')
say "$([ -n "$CMD" ] && echo printed)" "printed" "from a worktree, hooks in the main checkout: the cp is printed"
(cd "$W" && eval "$CMD")
say "$(cmp -s "$W/.flight-rules/hooks/install.sh" "$H/git/install.sh" && echo restored)" "restored" "…and, run as printed, restores this worktree's copy"
say "$([ -e "$D/.flight-rules/hooks/install.sh" ] && echo written || echo untouched)" "untouched" "…not the main checkout's"
rm -rf "$D"
# …but when the hooks directory is untracked in the main checkout, this worktree has none,
# and the cp keeps the main checkout's path: redirected, it failed (group A fix review, F9).
D=$(mkrepo); echo base > "$D/f"; git -C "$D" add f && git -C "$D" commit -qm base --no-verify
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt 2>/dev/null || die "could not add a worktree in $D"
W="$D/.flight-rules/worktrees/wt"; mkdir -p "$W/fakehome"
CMD=$(run "$W" | grep -o 'to restore it, on a branch: .*' | sed 's/^to restore it, on a branch: //')
say "$([ -n "$CMD" ] && echo printed)" "printed" "from a worktree, hooks untracked in the main checkout: the cp is printed"
(cd "$W" && eval "$CMD") 2>/dev/null; RC=$?
say "$RC" "0" "…and, run as printed, succeeds"
say "$(cmp -s "$D/.flight-rules/hooks/install.sh" "$H/git/install.sh" && echo restored)" "restored" "…restoring the main checkout's copy, the only one there is"
rm -rf "$D"
# …nor when the worktree's hooks directory is a link to the main checkout's: redirected,
# the cp printed this worktree's path and wrote through the link into the main checkout
# (group A fix review round 2, F0). It names the main checkout's path instead.
D=$(mkrepo); git -C "$D" add -A && git -C "$D" commit -qm base --no-verify
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt 2>/dev/null || die "could not add a worktree in $D"
W="$D/.flight-rules/worktrees/wt"; mkdir -p "$W/fakehome"
mv "$W/.flight-rules/hooks" "$W/.flight-rules/hooks.real"; ln -s "$D/.flight-rules/hooks" "$W/.flight-rules/hooks"
CMD=$(run "$W" | grep -o 'to restore it, on a branch: .*' | sed 's/^to restore it, on a branch: //')
say "$([ -n "$CMD" ] && echo printed)" "printed" "from a worktree whose hooks directory links to the main checkout's: the cp is printed"
say "${CMD##* }" "$(printf '%q' "$(cd "$D" && pwd -P)/.flight-rules/hooks/install.sh")" "…naming the main checkout's path, where it writes"
rm "$W/.flight-rules/hooks"; rm -rf "$D"
# …nor through a link and a .. in core.hooksPath: plain cd read wt/lnk/.. by name, as the
# worktree, so the printed cp kept the link path, which the kernel walks into the main
# checkout (second fix review: every cd that judges a path is cd -P).
D=$(mkrepo); git -C "$D" add -A && git -C "$D" commit -qm base --no-verify
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt 2>/dev/null || die "could not add a worktree in $D"
W="$D/.flight-rules/worktrees/wt"; mkdir -p "$W/fakehome"; ln -s "$D/.flight-rules" "$W/lnk" || die "could not link $W/lnk"
[ -d "$W/.flight-rules/hooks" ] || die "the worktree has no .flight-rules/hooks: the case below tests nothing"
git -C "$D" config core.hooksPath "$W/lnk/../.flight-rules/hooks"
CMD=$(run "$W" | grep -o 'to restore it, on a branch: .*' | sed 's/^to restore it, on a branch: //')
say "$([ -n "$CMD" ] && echo printed)" "printed" "core.hooksPath through a link and ..: the cp is printed"
say "${CMD##* }" "$(printf '%q' "$(cd "$W" && pwd -P)/.flight-rules/hooks/install.sh")" "…naming this worktree's copy, not the link path into the main checkout"
rm "$W/lnk"; rm -rf "$D"
# From the main checkout whose hooks path is a worktree's, git answers --git-common-dir
# relative (.git), and an exported CDPATH holding `.` made `cd .git` print where it
# went: the repos never compared equal, and the cp named the worktree's copy, an
# untracked file written into another checkout (#90's F9, by another road; third fix
# review — the first try at this test ran from a worktree, where git answers an
# absolute path, and could not fail).
D=$(mkrepo); git -C "$D" add -A && git -C "$D" commit -qm base --no-verify
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt 2>/dev/null || die "could not add a worktree in $D"
git -C "$D" config core.hooksPath "$D/.flight-rules/worktrees/wt/.flight-rules/hooks"; mkdir -p "$D/fakehome"
[ -e "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/install.sh" ] && die "the worktree has an install.sh: the case below tests nothing"
CMD=$(CDPATH=.:/usr run "$D" | grep -o 'to restore it, on a branch: .*' | sed 's/^to restore it, on a branch: //')
say "${CMD##* }" "$(printf '%q' "$(cd "$D" && pwd -P)/.flight-rules/hooks/install.sh")" "CDPATH=.:/usr, the main checkout's hooks path in a worktree: the cp names this checkout's copy"
rm -rf "$D"
# An unreadable hook could not be checked: said so, not "may be a stub", and grep's
# error is not on screen (fix review, F15). Git cannot run it, so it is a problem.
D=$(mkrepo); chmod 111 "$D/.flight-rules/hooks/post-merge"
if [ -r "$D/.flight-rules/hooks/post-merge" ]; then
  echo "  ⏭️  an unreadable hook: skipped — running as root, chmod 111 does not block the read"
else
  OUT=$(run "$D")
  say "$(head -1 <<<"$OUT")" "1" "an unreadable hook: a problem"
  say "$(grep -c 'post-merge is unreadable — git cannot run it' <<<"$OUT")" "1" "…said to be unreadable"
  say "$(grep -c 'so what it checks does not happen and a command it gates fails' <<<"$OUT")" "1" "…in words true of post-merge too, whose status git ignores"
  say "$(grep -c 'post-merge does not look like' <<<"$OUT")" "0" "…not called a stub"
  say "$(grep -ci 'permission denied' <<<"$OUT")" "0" "…with no grep error on screen"
fi
chmod 755 "$D/.flight-rules/hooks/post-merge"; rm -rf "$D"
# A marker grep that errors on a readable hook: could not check it, not a stub.
D=$(mkrepo)
SHIM=$(tmpd); REAL_GREP=$(command -v grep)
printf '#!/bin/sh\nfor a; do last=$a; done\ncase "$last" in */.flight-rules/hooks/post-merge) case "$1" in -q) exit 2 ;; esac ;; esac\nexec %s "$@"\n' "$REAL_GREP" > "$SHIM/grep"
chmod +x "$SHIM/grep"
OUT=$(cd "$D" && HOME="$D/fakehome" PATH="$SHIM:$PATH" bash "$DOCTOR" 2>&1); RC=$?
say "$RC" "0" "a hook marker grep that errors: a warning, doctor exits 0"
say "$(grep -c 'post-merge could not be read (grep exited 2) — could not check it' <<<"$OUT")" "1" "…said as could not check"
say "$(grep -c 'post-merge does not look like' <<<"$OUT")" "0" "…not called a stub"
say "$(grep -c 'pre-commit installed and executable' <<<"$OUT")" "1" "…in a run that checked the other hooks"
rm -rf "$D" "$SHIM"
# The adapted-mark grep that errors: could not check it either, not "not adapted" with
# grep's error on screen (group A fix review, F13).
D=$(mkrepo)
SHIM=$(tmpd); REAL_GREP=$(command -v grep)
printf '#!/bin/sh\nfor a; do last=$a; done\ncase "$last" in */.flight-rules/hooks/post-merge) case "$1" in -qE) echo "grep: shim I/O error" >&2; exit 2 ;; esac ;; esac\nexec %s "$@"\n' "$REAL_GREP" > "$SHIM/grep"
chmod +x "$SHIM/grep"
OUT=$(cd "$D" && HOME="$D/fakehome" PATH="$SHIM:$PATH" bash "$DOCTOR" 2>&1); RC=$?
say "$RC" "0" "an adapted-mark grep that errors: a warning, doctor exits 0"
say "$(grep -c 'post-merge could not be read (grep exited 2) — could not check it' <<<"$OUT")" "1" "…said as could not check"
say "$(grep -c 'shim I/O error' <<<"$OUT")" "0" "…with grep's error not on screen"
say "$(grep -c 'pre-commit installed and executable' <<<"$OUT")" "1" "…in a run that checked the other hooks"
rm -rf "$D" "$SHIM"
# The same for install.sh's adapted-mark grep, which F13 missed (group A fix review
# round 2, F1): an error read as "not marked", with grep's error on screen.
D=$(mkrepo); { cat "$H/git/install.sh"; echo "# own change"; } > "$D/.flight-rules/hooks/install.sh"
SHIM=$(tmpd); REAL_GREP=$(command -v grep)
printf '#!/bin/sh\nfor a; do last=$a; done\ncase "$last" in */.flight-rules/hooks/install.sh) case "$1" in -qE) echo "grep: shim I/O error" >&2; exit 2 ;; esac ;; esac\nexec %s "$@"\n' "$REAL_GREP" > "$SHIM/grep"
chmod +x "$SHIM/grep"
OUT=$(cd "$D" && HOME="$D/fakehome" PATH="$SHIM:$PATH" bash "$DOCTOR" 2>&1); RC=$?
say "$RC" "0" "install.sh's adapted-mark grep that errors: doctor exits 0"
say "$(grep -c 'install.sh could not be read (grep exited 2) — could not check it' <<<"$OUT")" "1" "…said as could not check"
say "$(grep -c 'shim I/O error' <<<"$OUT")" "0" "…with grep's error not on screen"
say "$(grep -c 'pre-commit installed and executable' <<<"$OUT")" "1" "…in a run that checked the hooks"
rm -rf "$D" "$SHIM"
# A copy identical to this version's own release, while this checkout's differs: the
# development case, worded as such rather than as an old release.
D=$(mkrepo); _sv=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$H/../.claude-plugin/plugin.json" | head -1)
mkdir -p "$D/fakehome/.claude/plugins/cache/mp/flight-rules/$_sv/hooks/git"
{ cat "$H/git/install.sh"; echo "# released $_sv"; } > "$D/fakehome/.claude/plugins/cache/mp/flight-rules/$_sv/hooks/git/install.sh"
cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/$_sv/hooks/git/install.sh" "$D/.flight-rules/hooks/install.sh"
say "$(has "$D" "install.sh is the released $_sv copy, and this flight-rules checkout carries unreleased changes")" "0" "an install.sh of this version's release, under a changed checkout, is named as such"
say "$(has "$D" "to update: bash")" "0" "…with the sync command"
say "$(rc "$D")" "0" "…as a warning"
rm -rf "$D"
D=$(mkrepo)
cp "$H/git/install.sh" "$D/.flight-rules/hooks/"
say "$(run "$D" | grep -c -e 'install.sh' -e 'to update:')" "0" "a current install.sh is not reported"
say "$(rc "$D")" "0" "…and doctor passes"
rm -rf "$D"

echo "A later release's copy is not behind (fix review, 2026-10-24):"
# Run from an older plugin, doctor called a newer release's commit-msg "behind" with a
# ❌, and its sync hint led to a full install that downgraded it. Here the doctor is
# 0.0.5's, the project holds 0.0.9's commit-msg and install.sh.
say "$(sed -n '/^newer_than() {/,/^}/p' "$DOCTOR")" "$(sed -n '/^newer_than() {/,/^}/p' "$H/git/install.sh")" "newer_than is install.sh's, verbatim"
P=$(tmpd); mkdir -p "$P/.claude-plugin" "$P/hooks"; cp -R "$H/git" "$P/hooks/git"; cp "$DOCTOR" "$P/hooks/"
printf '{ "name": "flight-rules", "version": "0.0.5" }\n' > "$P/.claude-plugin/plugin.json"
D=$(mkrepo); N="$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.9/hooks/git"; mkdir -p "$N"
for h in commit-msg install.sh; do { cat "$H/git/$h"; echo "# flight-rules 0.0.9"; } > "$N/$h"; cp "$N/$h" "$D/.flight-rules/hooks/$h"; done
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/flight-rules-doctor.sh" 2>&1); RC=$?
say "$RC" "0" "newer copies only: doctor exits 0"
say "$(grep -c '⚠️  commit-msg is the flight-rules 0.0.9 copy, newer than this flight-rules (0.0.5) — a session on 0.0.9 wrote it; start a new session' <<<"$OUT")" "1" "…names the newer commit-msg as a warning"
say "$(grep -c '⚠️  install.sh is the flight-rules 0.0.9 copy, newer than this flight-rules (0.0.5)' <<<"$OUT")" "1" "…and the newer install.sh"
say "$(grep -c -e '❌' -e 'behind' -e 'to update:' -e 're-run without' <<<"$OUT")" "0" "…with no ❌, no 'behind', and no sync hint"
say "$(grep -c 'pre-commit installed and executable' <<<"$OUT")" "1" "…in a run that checked the hooks"
# An older copy beside them is still behind, with the hint: the newer case silences only itself.
mkcache "$D" pre-rebase; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/pre-rebase" "$D/.flight-rules/hooks/pre-rebase"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/flight-rules-doctor.sh" 2>&1); RC=$?
say "$RC" "1" "an older pre-rebase beside them: a problem"
say "$(grep -c '❌ pre-rebase is the flight-rules 0.0.1 copy' <<<"$OUT")$(grep -c 'to update:' <<<"$OUT")" "11" "…named behind, with the sync hint"
say "$(grep -c '❌ commit-msg' <<<"$OUT")" "0" "…while the newer commit-msg stays a warning"
rm -rf "$D" "$P"

echo "The conf — typos and bad values must not pass silently:"
D=$(mkrepo); printf 'HOOK_SYNC=auto\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "HOOK_SYNC=auto is a known key"
say "$(has "$D" "HOOK_SYNC=auto")" "0" "…and is reported"
say "$(has "$D" "unknown key")" "1" "…not as unknown"
printf 'HOOK_SYNC=yes\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "HOOK_SYNC=yes is a warning, not a failure"
say "$(has "$D" "⚠️  HOOK_SYNC='yes' is neither auto nor report")" "0" "…saying what the values are"
rm -rf "$D"

# /dg's comic settings (owner, 2026-10-17): read by a skill, so a typo would only show as
# a comic that appears, or lands in a PR, against the project's wish.
D=$(mkrepo); printf 'DG_COMIC=never\nDG_COMIC_PR=always\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "DG_COMIC and DG_COMIC_PR are known keys"
say "$(has "$D" "unknown key")" "1" "…not reported as unknown"
say "$(has "$D" "DG_COMIC=never")" "0" "…and each is reported"
say "$(has "$D" "DG_COMIC_PR=always")" "0" "…both of them"
printf 'DG_COMIC=sometimes\nDG_COMIC_PR=yes\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "a bad comic value is a warning, not a failure"
say "$(has "$D" "⚠️  DG_COMIC='sometimes' is neither always nor never")" "0" "…naming DG_COMIC's values"
say "$(has "$D" "⚠️  DG_COMIC_PR='yes' is not never, ask or always")" "0" "…and DG_COMIC_PR's"
say "$(has "$D" "treats it as never and keeps the comic out of PRs")" "0" "…falling back to never, the opt-in default"
rm -rf "$D"

# /dg's round-2 wait (owner, 2026-10-18): a value the skill cannot read as minutes would
# silently become the default, so doctor names it.
D=$(mkrepo); printf 'OPEN_BRANCH_LIMIT=3\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "OPEN_BRANCH_LIMIT is a known key"
say "$(has "$D" "OPEN_BRANCH_LIMIT=3")" "0" "…and is reported"
printf 'OPEN_BRANCH_LIMIT=lots\n' > "$D/.flight-rules/conf"
say "$(has "$D" "⚠️  OPEN_BRANCH_LIMIT='lots' is neither a positive whole number nor off")" "0" "…a value that is not a number is warned about"
printf 'OPEN_BRANCH_LIMIT=off\n' > "$D/.flight-rules/conf"
say "$(has "$D" "OPEN_BRANCH_LIMIT=off")" "0" "…off is accepted"
rm -rf "$D"
D=$(mkrepo); printf 'DOCS_DIR=docs\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "DOCS_DIR is a known key"
say "$(has "$D" "unknown key")" "1" "…not reported as unknown"
say "$(has "$D" "DOCS_DIR=docs")" "0" "…and is reported"
rm -rf "$D"
D=$(mkrepo); printf 'DG_WAIT_MINUTES=30\n' >> "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "DG_WAIT_MINUTES is a known key"
say "$(has "$D" "unknown key")" "1" "…not reported as unknown"
say "$(has "$D" "DG_WAIT_MINUTES=30")" "0" "…and is reported"
printf 'DG_WAIT_MINUTES=08\n' > "$D/.flight-rules/conf"
say "$(has "$D" "DG_WAIT_MINUTES=08")" "0" "…a leading zero is still minutes"
for v in 15m 0 -5 ''; do
  printf 'DG_WAIT_MINUTES=%s\n' "$v" > "$D/.flight-rules/conf"
  say "$(rc "$D")" "0" "DG_WAIT_MINUTES='$v' is a warning, not a failure"
  say "$(has "$D" "⚠️  DG_WAIT_MINUTES='$v' is not a positive whole number of minutes")" "0" "…naming the value '$v'"
  say "$(has "$D" "treats it as 15")" "0" "…and the default it falls back to"
done
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCH=^main$\n' > "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "unknown key is a warning, not a failure"
say "$(has "$D" "⚠️  .flight-rules/conf: unknown key 'PROTECTED_BRANCH'")" "0" "…and is named"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=^(main$\n' > "$D/.flight-rules/conf"
say "$(rc "$D")" "1" "invalid regex → problem"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=main\n' > "$D/.flight-rules/conf"
say "$(has "$D" "⚠️  PROTECTED_BRANCHES='main' is unanchored")" "0" "unanchored pattern → warning"
rm -rf "$D"

# A Perl-style escape compiles, but bash and grep read it two ways (on macOS bash takes
# \d for the letter d, grep for a digit), and on Linux a gate it sets can match none of
# the branches it was written for (0.30.0 release review, A2). A ⚠️ naming the escape and
# its POSIX form, never a ❌; an escaped dot or backslash is POSIX, and not named.
D=$(mkrepo); printf 'PROTECTED_BRANCHES=^(main|release/\\d+)$\nPR_ONLY_BRANCHES=^\\bmain\\b$\nNOTE_GATED_BRANCHES=^dev\\.\\w+$\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c '❌' <<<"$OUT")" "00" "Perl-style escapes in the branch patterns: exit 0, no ❌"
say "$(grep -cF "⚠️  PROTECTED_BRANCHES='^(main|release/\d+)\$' has a Perl-style escape, which POSIX regular expressions do not define: \d (POSIX: [0-9]). bash and grep read it two ways" <<<"$OUT")" "1" "…a ⚠️ for \\d, with [0-9]"
say "$(grep -cF "⚠️  PR_ONLY_BRANCHES='^\bmain\b\$' has a Perl-style escape, which POSIX regular expressions do not define: \b (a word boundary: POSIX has no form for it" <<<"$OUT")" "1" "…for \\b, saying POSIX has none"
say "$(grep -cF "⚠️  NOTE_GATED_BRANCHES='^dev\.\w+\$' has a Perl-style escape, which POSIX regular expressions do not define: \w (POSIX: [[:alnum:]_])." <<<"$OUT")" "1" "…for \\w, past an escaped dot it does not name"
printf 'PROTECTED_BRANCHES=^(main|rel\\.x|a\\\\d)$\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'Perl-style' <<<"$OUT")$(grep -cF "✅ PROTECTED_BRANCHES=^(main|rel\.x|a\\\\d)\$" <<<"$OUT")" "001" "an escaped dot and an escaped backslash before d: no ⚠️, the ✅"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=off\n' > "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "PROTECTED_BRANCHES=off is allowed"
say "$(has "$D" "⚠️  PROTECTED_BRANCHES=off — no protected branches in the agent guard")" "0" "…with a warning naming the layers it stands down"
# It used to say "the branch policy is off", which is not what happens: pre-merge-commit,
# pre-rebase and the squash guard read PR_ONLY_BRANCHES directly and keep refusing local
# merges and rebases into a PR-only branch. A reader turning `off` on to work locally
# would have been told more was disabled than is.
say "$(has "$D" "PR_ONLY_BRANCHES still refuses")" "0" "…and says what it does NOT disable"
rm -rf "$D"

D=$(mkrepo); rm "$D/.flight-rules/conf"
say "$(rc "$D")" "0" "no conf at all is a warning only"
say "$(has "$D" "⚠️  .flight-rules/conf absent")" "0" "…named as one"
say "$(has "$D" "bash $H/git/install.sh --conf")" "0" "…with the command that writes the template in"
rm -rf "$D"
# …and that command runs, as printed, where it is printed: a project with no .flight-rules/
# yet. A cp alone failed there; the fixture's folder hid it (review, 2026-11-17). It
# writes the conf and nothing else: no hooks wired (owner, 2026-11-18).
D=$(mkrepo); rm -rf "$D/.flight-rules"; git -C "$D" config --unset core.hooksPath
CMD=$(run "$D" | sed -n 's/.*to write it now, and nothing else: //p')
[ -n "$CMD" ] || die "doctor printed no copy command for an absent conf"
(cd "$D" && eval "$CMD") >/dev/null 2>&1; say "$?:$(cmp -s "$D/.flight-rules/conf" "$H/conf.example" && echo same || echo differs):$(git -C "$D" config --local core.hooksPath || echo unset)" "0:same:unset" "…and it runs as printed with no .flight-rules/ yet, wiring no hooks"
rm -rf "$D"

echo "The template, and OPT_IN_RULES (owner, 2026-11-17):"
D=$(mkrepo); cp "$H/conf.example" "$D/.flight-rules/conf" || die "could not copy the template into $D"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT"):$(grep -c 'unknown key' <<<"$OUT"):$(grep -c '\.flight-rules/conf present' <<<"$OUT")" "0:0:1" "the template as the conf: exit 0, present, and no unknown key — every line is commented out"
printf 'OPT_IN_RULES=communication-style-sbar\n' > "$D/.flight-rules/conf"
say "$(has "$D" "✅ OPT_IN_RULES=communication-style-sbar")" "0" "OPT_IN_RULES naming a rule in rules/opt-in/: ✅"
printf 'OPT_IN_RULES=communication-style-sbar, nope ../engineering-principles Communication-Style-SBAR\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")" "0" "…naming ones it does not have: exit 0, a warning only"
grep -qF "⚠️  OPT_IN_RULES names opt-in rules this flight-rules does not have: nope ../engineering-principles Communication-Style-SBAR" <<<"$OUT"; say "$?" 0 "…naming each — a path not taken for a name, nor capitals, in any locale"
AV=$(opt_in_names "$H/../rules/opt-in")
grep -qF "Available: $AV" <<<"$OUT"; say "$?" 0 "…and what is available, as rules/opt-in/ holds it"
# Read as the session-start hook reads it (read_conf): a # with no space before it is part
# of the value, and the last line wins. name#x passed here while the hook missed it.
printf 'OPT_IN_RULES=communication-style-sbar#x\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT"):$(grep -c '✅ OPT_IN_RULES' <<<"$OUT"):$(grep -c 'does not have: communication-style-sbar#x' <<<"$OUT")" "0:0:1" "OPT_IN_RULES=name#x: exit 0, a warning, as the hook reads it"
printf 'OPT_IN_RULES=nope\nOPT_IN_RULES=communication-style-sbar\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT"):$(grep -c 'OPT_IN_RULES' <<<"$OUT"):$(grep -c '✅ OPT_IN_RULES=communication-style-sbar' <<<"$OUT")" "0:1:1" "…named on two lines: one line about it, the last, as the hook acts on"
# Hand-wired in .flight-rules/hooks/, the hook reads .flight-rules/rules/opt-in/: a ✅
# here beside its "not held" was the two disagreeing (review, 2026-11-17).
mkdir -p "$D/.flight-rules/hooks"; : > "$D/.flight-rules/hooks/session-start-rules.sh"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT"):$(grep -c '✅ OPT_IN_RULES' <<<"$OUT")" "0:0" "hand-wired, the copy not made: exit 0, and no ✅"
grep -qF "names opt-in rules that .flight-rules/rules/opt-in/ does not hold: communication-style-sbar" <<<"$OUT"; say "$?" 0 "…a warning naming the folder the hook reads, with the cp"
mkdir -p "$D/.flight-rules/rules/opt-in" && cp "$H/../rules/opt-in/communication-style-sbar.md" "$D/.flight-rules/rules/opt-in/" || die "could not copy the rule into $D"
say "$(has "$D" "✅ OPT_IN_RULES=communication-style-sbar")" "0" "…and with the copy made: ✅"
# With no copy of the principles beside it, the hand-wired hook injects nothing and exits
# 0 (0.29.0 release review, second pass, V2); #201 moved the copies' folder.
OUT=$(run "$D")
say "$(head -1 <<<"$OUT"):$(grep -c 'session-start-rules.sh has no rules to inject: where .claude/settings.json wires it, it reads .flight-rules/rules/engineering-principles.md, which is not there' <<<"$OUT")" "0:1" "hand-wired, no copy of the principles: exit 0, and a warning"
CMD=$(printf '%s\n' "$OUT" | sed -n 's/.*Copy the rules in: \(mkdir -p .flight-rules\/rules && cp .*\)$/\1/p')
[ -n "$CMD" ] && (cd "$D" && eval "$CMD" >/dev/null 2>&1); say "$?$([ -f "$D/.flight-rules/rules/engineering-principles.md" ] && echo copied)" "0copied" "…whose cp, run as printed, copies them in"
OUT=$(run "$D")
say "$(grep -c 'has no rules to inject' <<<"$OUT"):$(grep -c '✅ OPT_IN_RULES' <<<"$OUT")" "0:1" "…after which no warning, from a run that printed its ✅"
rm -rf "$D"
# The project's copies still in the old rules/: pointed to their new home, not replaced
# by a fresh cp, which drops what the project adapted (run one, G-5; run two, D-8).
D=$(mkrepo); mkdir -p "$D/.flight-rules/hooks" "$D/$OLD_DIR/rules"; : > "$D/.flight-rules/hooks/session-start-rules.sh"
printf '# Engineering Principles, adapted\n' > "$D/$OLD_DIR/rules/engineering-principles.md"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -cF "has no rules to inject: where .claude/settings.json wires it, it reads .flight-rules/rules/engineering-principles.md, which is not there, and a session starts without the principles. The project's copies may be in $OLD_DIR/rules/, which flight-rules no longer reads: if these are flight-rules' copies, they go to .flight-rules/rules/ (the steps are in flight-rules' CHANGELOG.md, section 0.30.0, under Upgrading)" <<<"$OUT")$(grep -c 'cp .*\.flight-rules/rules/' <<<"$OUT")" "110" "hand-wired, the copies in the old rules/: their new home, and no cp over them"
rm -rf "$D"
# The cp's source is worked out before the doctor's cd to the top: after it, a doctor run
# by a relative path from a subfolder printed a cp that failed (run one, H3/F4/D-5).
D=$(mkrepo); mkdir -p "$D/.flight-rules/hooks" "$D/sub/plug/hooks" "$D/sub/plug/rules"; : > "$D/.flight-rules/hooks/session-start-rules.sh"
cp "$DOCTOR" "$D/sub/plug/hooks/" && cp "$H"/../rules/*.md "$D/sub/plug/rules/" || die "could not lay out the plugin copy in $D"
OUT=$(cd "$D/sub" && HOME="$D/fakehome" bash plug/hooks/flight-rules-doctor.sh 2>&1)
CMD=$(printf '%s\n' "$OUT" | sed -n 's/.*Copy the rules in: \(mkdir -p .flight-rules\/rules && cp .*\)$/\1/p')
say "$([ -n "$CMD" ] && echo printed)" "printed" "a doctor run by a relative path from a subfolder: the cp is printed"
[ -n "$CMD" ] && (cd "$D" && eval "$CMD" >/dev/null 2>&1); say "$?$([ -f "$D/.flight-rules/rules/engineering-principles.md" ] && echo copied)" "0copied" "…and works from the project's top"
rm -rf "$D"
P=$(tmpd); mkdir -p "$P/hooks"; cp "$DOCTOR" "$P/hooks/" || die "could not copy the doctor alone"
D=$(mkrepo); mkdir -p "$D/.flight-rules/hooks"; : > "$D/.flight-rules/hooks/session-start-rules.sh"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/flight-rules-doctor.sh" 2>&1)
say "$(grep -cF "has no rules to inject: where .claude/settings.json wires it, it reads .flight-rules/rules/engineering-principles.md, which is not there, and a session starts without the principles. Copy them in from flight-rules' rules/, into .flight-rules/rules/" <<<"$OUT")$(grep -c ' cp ' <<<"$OUT")" "10" "a doctor copied in alone, no rules beside it: named, and no cp that would fail"
rm -rf "$D" "$P"

echo "NOTE_GATED_BRANCHES= uncommented from the template, empty, is unset — as commit-msg reads it:"
D=$(mkrepo); printf 'PROTECTED_BRANCHES=^(main|dev)$\nNOTE_GATED_BRANCHES=\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT"):$(grep -c 'not a valid regex' <<<"$OUT"):$(grep -c '✅ NOTE_GATED_BRANCHES is empty — read as unset' <<<"$OUT")" "0:0:1" "exit 0, no ❌, and said to be read as unset"
grep -qF "NOTE_GATED_BRANCHES unset — derived" <<<"$OUT"; say "$?" 0 "…with the derived set it comes to"
rm -rf "$D"

echo "PROTECTED_BRANCHES=off empties the note gate, and doctor says so:"
# The note gate's default set is DERIVED from PROTECTED_BRANCHES — "protected but not
# PR-only" — so turning protection off empties it. Measured 2026-09-13: a merge landed
# on an integration branch with no pre-merge-check note and no layer said a word. Only
# worth saying when the project integrates somewhere other than main; a trunk-only
# project has no note-gated branch either way.
D=$(mkrepo); printf 'PROTECTED_BRANCHES=off\nINTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
say "$(has "$D" "⚠️  …and with NOTE_GATED_BRANCHES unset, that empties the note gate")" "0" "off + a dev integration branch → warned"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=off\nINTEGRATION_BRANCH=main\n' > "$D/.flight-rules/conf"
say "$(has "$D" "empties the note gate")" "1" "off on a trunk-only project → not warned"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=off\nNOTE_GATED_BRANCHES=^dev$\nINTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
say "$(has "$D" "empties the note gate")" "1" "NOTE_GATED_BRANCHES named → not warned"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=^(main|dev)$\nINTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
say "$(has "$D" "empties the note gate")" "1" "policy on → not warned"
rm -rf "$D"

D=$(mkrepo); printf 'PROTECTED_BRANCHES=off\nPR_ONLY_BRANCHES=^(main|dev)$\nINTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
say "$(has "$D" "empties the note gate")" "1" "integration branch is PR-only → not warned, there is no gate to lose"
rm -rf "$D"
# Case-insensitively, as the hooks decide PR-only (#103 review).
D=$(mkrepo); printf 'PROTECTED_BRANCHES=off\nPR_ONLY_BRANCHES=^(MAIN|DEV)$\nINTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
say "$(has "$D" "empties the note gate")" "1" "…matched case-insensitively, as the hooks match it"
rm -rf "$D"

echo "Guard wiring — once, not twice, not a stale copy:"
D=$(mkrepo); mkdir -p "$D/.claude" "$D/fakehome/.claude"
printf '{"enabledPlugins":{"flight-rules@flight-rules":true}}' > "$D/fakehome/.claude/settings.json"
printf '{"hooks":{"PreToolUse":[{"hooks":[{"command":"bash x/pre-commit-check.sh"}]}]}}' > "$D/.claude/settings.json"
say "$(has "$D" "⚠️  the flight-rules plugin is enabled AND")" "0" "plugin + local wiring → double-fire warning"
rm -rf "$D"

# The plugin can be enabled at PROJECT scope (#67): Claude Code then writes the
# enabledPlugins key to <repo>/.claude/settings.local.json and nothing to ~/.claude.
# doctor read only the user-level file and declared the guard absent in a repo where it
# demonstrably ran — the one thing it must never say wrongly, because the "fix" a reader
# reaches for is hand-wiring pre-commit-check.sh, which is the double-fire. Seen 2026-10-04.
D=$(mkrepo); mkdir -p "$D/.claude" "$D/fakehome/.claude"
printf '{}' > "$D/fakehome/.claude/settings.json"
printf '{"enabledPlugins":{"flight-rules@flight-rules":true}}' > "$D/.claude/settings.local.json"
say "$(has "$D" "agent guard via the plugin")" "0" "plugin enabled only in .claude/settings.local.json → wired"
say "$(has "$D" "no agent guard wired")" "1" "…and not declared absent"
rm -rf "$D"

D=$(mkrepo); mkdir -p "$D/.claude"
printf '{"enabledPlugins":{"flight-rules@flight-rules":true},"hooks":{"PreToolUse":[{"hooks":[{"command":"bash x/pre-commit-check.sh"}]}]}}' > "$D/.claude/settings.json"
say "$(has "$D" "⚠️  the flight-rules plugin is enabled AND")" "0" "plugin enabled in .claude/settings.json + local wiring in the same file → double-fire warning"
rm -rf "$D"

# settings.local.json is git-ignored, so it exists only in the checkout that wrote it,
# and Claude Code applies the MAIN worktree's to a session in any linked one (probe,
# 2026-10-19). doctor read only the worktree's own and warned "no agent guard" in every
# worktree of a project that enables the plugin there (#88).
D=$(mkrepo); mkdir -p "$D/.claude" "$D/fakehome/.claude"
printf '{}' > "$D/fakehome/.claude/settings.json"
printf '{"enabledPlugins":{"flight-rules@flight-rules":true}}' > "$D/.claude/settings.local.json"
git -C "$D" commit -q --allow-empty -m init
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/w" -b w || die "worktree add failed in $D"
mkdir -p "$D/.flight-rules/worktrees/w/fakehome/.claude"; printf '{}' > "$D/.flight-rules/worktrees/w/fakehome/.claude/settings.json"
[ -e "$D/.flight-rules/worktrees/w/.claude/settings.local.json" ] && die "the fixture's worktree has its own settings.local.json"
say "$(has "$D/.flight-rules/worktrees/w" "agent guard via the plugin")" "0" "a linked worktree: plugin enabled in the main checkout's settings.local.json → wired"
say "$(has "$D/.flight-rules/worktrees/w" "no agent guard wired")" "1" "…and not declared absent"
rm -rf "$D"

D=$(mkrepo); mkdir -p "$D/.claude/" "$D/.flight-rules/hooks/agent"
printf '{"hooks":{"PreToolUse":[{"hooks":[{"command":"bash .flight-rules/hooks/agent/pre-commit-check.sh"}]}]}}' > "$D/.claude/settings.json"
printf '#!/bin/bash\n[[ "$COMMAND" == *"git commit"* ]]\n' > "$D/.flight-rules/hooks/agent/pre-commit-check.sh"
say "$(rc "$D")" "1" "pre-conf copy of the guard → problem"
say "$(has "$D" "pre-conf copy")" "0" "…identified as such"
rm -rf "$D"

echo "--problems-only is silent on a healthy repo:"
D=$(mkrepo); rm "$D/.flight-rules/conf"; printf 'PROTECTED_BRANCHES=^main$\n' > "$D/.flight-rules/conf"
mkdir -p "$D/.claude" "$D/hooks/agent"; printf '{"hooks":{"PreToolUse":[{"hooks":[{"command":"bash hooks/agent/pre-commit-check.sh"}]}]}}' > "$D/.claude/settings.json"
# The wired script has to be THERE: a healthy repo is one where the path resolves.
cp "$H/agent/pre-commit-check.sh" "$D/hooks/agent/pre-commit-check.sh"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$DOCTOR" --problems-only 2>&1); RC=$?
say "$(printf '%s' "$OUT" | grep -c .)" "0" "no output when nothing is wrong"
say "$RC" "0" "…and exits 0, so the silence is not a doctor that died"
rm -rf "$D"

echo "A command or skill of the user's or project's own that shadows a plugin skill is named:"
# AppliHawk's ~/.claude/commands/dg.md, a copy from 2026-06-11, ran for /dg in place of
# the plugin's skill through every release after it, and nothing said so (2026-10-13).
D=$(mkrepo); mkdir -p "$D/fakehome/.claude/commands" "$D/fakehome/.claude/skills/diagnose" "$D/.claude/skills/dg"
printf '{"enabledPlugins":{"flight-rules@flight-rules":true}}' > "$D/fakehome/.claude/settings.json"
printf -- '---\nname: dg\n---\n# an old full copy\n' > "$D/fakehome/.claude/commands/dg.md"
printf -- '---\nname: diagnose\n---\n# a copy\n' > "$D/fakehome/.claude/skills/diagnose/SKILL.md"
printf '# mine\n' > "$D/fakehome/.claude/commands/standup.md"
# A pointer at the project's copy-in is the documented pattern, not a shadow.
printf -- '---\nname: dg\n---\nRead and follow `.flight-rules/skills/dg/SKILL.md`.\n' > "$D/.claude/skills/dg/SKILL.md"
# A command that hands over to the plugin's skill by name is a wrapper, not a shadow:
# AppliHawk's .claude/commands/*.md each say "Use the `flight-rules:<name>` skill" and
# were all flagged on the first real run (2026-10-17).
mkdir -p "$D/.claude/commands"
printf -- '---\ndescription: x\n---\nUse the `flight-rules:commit` skill.\n' > "$D/.claude/commands/commit.md"
say "$(rc "$D")" "0" "plugin on, shadowing commands: doctor exits 0 (a warning, not a failure)"
say "$(has "$D" "commit.md shadows")" "1" "…a command that delegates to flight-rules:<name> is not a shadow"
say "$(has "$D" "⚠️  ~/.claude/commands/dg.md shadows flight-rules' /dg")" "0" "…a user command named like a plugin skill is named"
say "$(has "$D" "⚠️  ~/.claude/skills/diagnose/SKILL.md shadows flight-rules' /diagnose")" "0" "…so is a user skill"
say "$(has "$D" "standup")" "1" "…a command with its own name is not"
say "$(has "$D" ".claude/skills/dg/SKILL.md shadows")" "1" "…nor a pointer at the project's copy-in"
# The exemption is the pointer or handover LINE, not the string anywhere (#82): a full
# copy that mentions either in passing runs its own steps in place of the plugin's.
printf -- '---\nname: pre-merge-check\n---\nUnlike flight-rules:pre-merge-check, this one skips the docs step.\n1. Run the tests.\n' > "$D/.claude/commands/pre-merge-check.md"
printf -- '---\nname: docs-lint\n---\nAdapted from skills/docs-lint/SKILL.md in the playbook.\n1. Read every doc.\n' > "$D/.claude/commands/docs-lint.md"
# The real pointer shapes stay exempt: this repo's own, and AppliHawk's wrapper as it
# reads (frontmatter, a comment, the handover line, an arguments line; 2026-10-19).
mkdir -p "$D/.claude/skills/rules-sync"
printf -- '---\nname: rules-sync\n---\n\nRead and follow `skills/rules-sync/SKILL.md` (path relative to the repository root; this repository\nis the playbook, so the file is the skill itself, not a copy). Arguments: $ARGUMENTS\n' > "$D/.claude/skills/rules-sync/SKILL.md"
printf -- '---\ndescription: x\nmodel: opus\n---\n<!-- description: states the invariant. -->\n\nUse the `flight-rules:feature-start` skill. It reads `.flight-rules/skills/feature-start/EXTENSIONS.md` for the branch parameters.\n\nArguments: $ARGUMENTS\n' > "$D/.claude/commands/feature-start.md"
say "$(has "$D" "⚠️  .claude/commands/pre-merge-check.md shadows flight-rules' /pre-merge-check")" "0" "…a copy that names flight-rules:<name> in prose still shadows"
say "$(has "$D" "⚠️  .claude/commands/docs-lint.md shadows flight-rules' /docs-lint")" "0" "…so does one that names skills/<name>/SKILL.md in prose"
say "$(has "$D" "rules-sync/SKILL.md shadows")" "1" "…this repo's own pointer shape is not a shadow"
say "$(has "$D" "feature-start.md shadows")" "1" "…nor a downstream project's real wrapper"
say "$(rc "$D")" "0" "…and doctor still exits 0 with all of them present"
# Run by a relative path from a subdirectory: doctor cds to the repo root, and a plugin
# path resolved after that came back empty, so the check was skipped unsaid (release /dg,
# 2026-10-17).
mkdir -p "$D/plug" "$D/a/b"; cp -R "$H" "$D/plug/hooks"; cp -R "$H/../skills" "$D/plug/skills"
OUT=$(cd "$D/a/b" && HOME="$D/fakehome" bash ../../plug/hooks/flight-rules-doctor.sh 2>&1)
say "$(grep -c "commands/dg.md shadows" <<<"$OUT")" "1" "…also when doctor is run by a relative path from a subdirectory"
rm -rf "$D/plug" "$D/a"
# Plugin off: its skills are not in use here, so nothing is shadowed. Paired with a line
# doctor always prints, so a doctor that died also fails.
printf '{"enabledPlugins":{"flight-rules@flight-rules":false}}' > "$D/fakehome/.claude/settings.json"
OUT=$(run "$D")
say "$(grep -c 'shadows flight-rules' <<<"$OUT")" "0" "plugin off: nothing reported as shadowed"
say "$(grep -c 'warning(s)' <<<"$OUT")" "1" "…and doctor ran to its summary"
rm -rf "$D"

echo "A project still on the folder flight-rules left in 0.30.0 is told (#201):"
# Temporary, as the doctor's check is: #202 removes both. OLD_DIR is set at the top. Each
# case reads the ❌'s mapping and its pointer at the CHANGELOG's steps, with the exit.
OLD_HEAD="flight-rules no longer reads $OLD_DIR/, and this project still has what it read there — each goes to its new home: "
STEPS="The steps are in flight-rules' CHANGELOG.md, section 0.30.0, under Upgrading"
ALONE_WHY="flight-rules' agent guard and skills (and any hook copy from 0.30.0) read only .flight-rules/conf, so until it exists they are on the built-in defaults. In steps: first add .flight-rules/conf, keep the old one, and land that; then update the hook copies; remove the old conf only once no hook copy reads it and every clone's plugin is on 0.29.0 or later."
UPD_RE="On a branch, once \.flight-rules/conf has landed: bash .* --from .* --stale-only --this-checkout; a copy it leaves alone \(adapted, or matching no release in the plugin cache\) is changed by hand\."
# old_says <output> <mapping>: exit 1, the mapping in the ❌, and its pointer at the steps.
old_says() { echo "$(head -1 <<<"$1")$(grep -F "$OLD_HEAD" <<<"$1" | grep -F -- "$2" | grep -cF "$STEPS")"; }
# reader <file>: what the ❌ says of a hook copy that reads only the old conf.
reader() { printf '%s reads only %s/flight-rules.conf (a copy from before 0.29.0)' "$1" "$OLD_DIR"; }
# old_copy <src> <dst>: a hook copy as 0.22.0–0.28.0 shipped it, CONF_PATH at column 0
# naming the old conf (built with sed: a CI checkout may hold no tags).
old_copy() { sed "s|^CONF_PATH='.flight-rules/conf'|CONF_PATH='$OLD_DIR/flight-rules.conf'|" "$1" > "$2" && grep -q "^CONF_PATH='$OLD_DIR/flight-rules.conf'" "$2" || die "could not write an old copy at $2"; }
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf to the old folder in $D"
OUT=$(run "$D")
say "$(old_says "$OUT" "$OLD_DIR/flight-rules.conf → copy it to .flight-rules/conf and keep it; remove it only once no hook copy reads it and every clone's plugin is on 0.29.0 or later.")$(grep -cF "$ALONE_WHY" <<<"$OUT")" "111" "the old conf alone: a problem, its new home, why it matters and the steps"
say "$(grep -c 'git mv\|git rm\|install.sh.* --conf\|present\|On a branch, once\|reads only' <<<"$OUT")" "0" "…and no command that moves a file, no template conf, no reader and no update line: the copies read the new conf"
mv "$D/$OLD_DIR/flight-rules.conf" "$D/.flight-rules/conf" || die "could not move the conf in $D"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -c 'conf present' <<<"$OUT")" "001" "…once moved, the doctor passes, with no word of the old folder"
rm -rf "$D"
# Beside a conf that exists, the old one is carried over, and its defaults sentence would
# be false: the new conf is read (run 4, H1/F2/D-2/G-2). Named whether or not a new conf
# exists: a template written beside it would otherwise silence it (0.29.0 release review, D4).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; printf 'PROTECTED_BRANCHES=^trunk$\n' > "$D/$OLD_DIR/flight-rules.conf"
OUT=$(run "$D")
say "$(old_says "$OUT" "$OLD_DIR/flight-rules.conf → carry its values into .flight-rules/conf; remove it only once no hook copy reads it and every clone's plugin is on 0.29.0 or later.")$(grep -c 'built-in defaults' <<<"$OUT")" "110" "both confs: the old one's values carried over, removed only once no copy reads it and every plugin is 0.29.0 or later, and no word of defaults"
rm -rf "$D"
# What the scan reads: the hooks git runs, a CONF_PATH at column 0 (run 4, G-1).
D=$(mkrepo); old_copy "$H/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -F "flight-rules no longer reads $OLD_DIR/. $(reader .flight-rules/hooks/commit-msg) — with that file gone, those hooks run on the built-in defaults, so a branch only .flight-rules/conf protects is open to them." <<<"$OUT" | grep -E "$UPD_RE" | grep -cF "$STEPS")" "11" "half-moved — the conf moved, a copy that reads only the old one: named, on the defaults, with the update line on a branch once the conf has landed: a branch that moved it has not landed it (run 8, F1)"
rm -rf "$D"
D=$(mkrepo); old_copy "$H/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"; printf '# flight-rules: adapted\n' >> "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -cF "$(reader .flight-rules/hooks/commit-msg)" <<<"$OUT")" "11" "fully moved but for an adapted copy that reads only the old conf: a ❌, not a ✅"
rm -rf "$D"
# A 0.29.0 copy names the old conf only in an indented fallback: not a reader (run three, H1).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
{ cat "$H/git/commit-msg"; printf "if [ -n \"\${OLD:-}\" ]; then\n  CONF_PATH='%s/flight-rules.conf'\nfi\n" "$OLD_DIR"; } > "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -c 'reads only' <<<"$OUT")" "110" "a 0.29.0-shaped copy, the old conf only in an indented fallback: no reader named"
rm -rf "$D"
# The update line only where the hooks git runs are flight-rules' (run 4, F1/D-3).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
old_copy "$H/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"; git -C "$D" config --unset core.hooksPath
OUT=$(run "$D")
say "$(old_says "$OUT" "copy it to .flight-rules/conf")$(grep -c 'On a branch, once' <<<"$OUT")" "110" "the old conf alone, no core.hooksPath: no update line"
rm -rf "$D"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR" "$D/.husky"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
old_copy "$H/git/commit-msg" "$D/.husky/commit-msg"; chmod +x "$D/.husky/commit-msg"; git -C "$D" config core.hooksPath .husky
OUT=$(run "$D")
say "$(old_says "$OUT" "copy it to .flight-rules/conf")$(grep -cF "$(reader .husky/commit-msg)" <<<"$OUT")$(grep -c 'On a branch, once' <<<"$OUT")" "1110" "the old conf alone, hooks that are not flight-rules': the reader named, no update line"
rm -rf "$D"
# While the old conf is there, the stale-copy update line waits for .flight-rules/conf to
# land beside it (run 4, D-1) — keyed on the old conf, not on a new one in the working
# tree, which is there before it has landed (run 5, F2).
UPD_WAIT="to update: Once .flight-rules/conf has landed beside $OLD_DIR/flight-rules.conf (the ❌ below): bash "
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
mkcache "$D" commit-msg; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -cF "$UPD_WAIT" <<<"$OUT")" "11" "the old conf alone and a stale copy: the update line waits for the new conf to land"
cp "$D/$OLD_DIR/flight-rules.conf" "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -cF "$UPD_WAIT" <<<"$OUT")" "11" "…and with the new conf made beside it, not yet landed, still"
# …and does not say auto will run it: session-start holds auto back meanwhile (run 6, F2).
say "$(grep -F "$UPD_WAIT" <<<"$OUT" | grep -c 'HOOK_SYNC=auto does not run this while the old conf is still there)$')$(grep -c 'runs this in the first session' <<<"$OUT")" "10" "…saying auto does not run it meanwhile, not that it does"
rm -rf "$D"
# A branch that moved the old conf with git mv: no old conf in the checkout, and the
# integration branch's only conf still the old one. Keyed on the checkout alone, the line
# no longer waited, and said auto ran it while session start held auto back there
# (0.30.0 release review, 2b: G1). INTEGRATION_BRANCH from the conf: trunk.
UPD_TRUNK="to update: Once .flight-rules/conf has landed on trunk, where $OLD_DIR/flight-rules.conf is still the only conf: bash "
D=$(mkrepo); git -C "$D" symbolic-ref HEAD refs/heads/trunk; printf 'INTEGRATION_BRANCH=trunk\n' >> "$D/.flight-rules/conf"
mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $D"
"${GN[@]}" -C "$D" add -A && "${GN[@]}" -C "$D" commit -qm "chore: the old layout's conf" || die "could not commit trunk in $D"
"${GN[@]}" -C "$D" checkout -qb chore/move-conf && "${GN[@]}" -C "$D" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GN[@]}" -C "$D" commit -qm "chore: move the conf" || die "could not move the conf on a branch in $D"
mkcache "$D" commit-msg; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -F "$UPD_TRUNK" <<<"$OUT" | grep -c 'HOOK_SYNC=auto does not run this while the old conf is still there)$')$(grep -c 'runs this in the first session' <<<"$OUT")" "110" "a branch that moved the old conf with git mv, trunk's only conf still the old one: the update line waits for trunk, and says auto does not run it"
"${GN[@]}" -C "$D" checkout -q trunk && cp "$D/$OLD_DIR/flight-rules.conf" "$D/.flight-rules/conf" && "${GN[@]}" -C "$D" add -A && "${GN[@]}" -C "$D" commit -qm "chore: add the new conf" && "${GN[@]}" -C "$D" checkout -q chore/move-conf || die "could not land the new conf on trunk in $D"
mkcache "$D" commit-msg; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(grep -c 'to update: Once' <<<"$OUT")$(grep 'to update: bash ' <<<"$OUT" | grep -c 'runs this in the first session')" "01" "…and once trunk has the new conf beside it, the line no longer waits"
rm -rf "$D"
# A fresh clone often has origin's integration branch and no local one: the wait read only
# refs/heads/ and lifted there (0.30.0 release review, U4). origin's, where there is no
# local one, named as such.
A=$(mkrepo); git -C "$A" symbolic-ref HEAD refs/heads/trunk; printf 'INTEGRATION_BRANCH=trunk\n' >> "$A/.flight-rules/conf"
mkdir -p "$A/$OLD_DIR"; mv "$A/.flight-rules/conf" "$A/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $A"
"${GN[@]}" -C "$A" add -A && "${GN[@]}" -C "$A" commit -qm "chore: the old layout's conf" || die "could not commit trunk in $A"
D=$(tmpd)/clone; "${GN[@]}" clone -q "$A" "$D" || die "could not clone $A"
git -C "$D" config user.email t@t.t; git -C "$D" config user.name t; git -C "$D" config core.hooksPath .flight-rules/hooks; git -C "$D" config merge.ff false
"${GN[@]}" -C "$D" checkout -qb chore/move-conf && "${GN[@]}" -C "$D" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GN[@]}" -C "$D" commit -qm "chore: move the conf" && "${GN[@]}" -C "$D" branch -qD trunk || die "could not move the conf on a branch in $D"
git -C "$D" rev-parse -q --verify refs/remotes/origin/trunk >/dev/null || die "no origin/trunk in $D"
mkcache "$D" commit-msg; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -cF "to update: Once .flight-rules/conf has landed on origin/trunk, where $OLD_DIR/flight-rules.conf is still the only conf (your local trunk may be behind or diverged from its remote: fetch and pull it): bash " <<<"$OUT")$(grep -c 'runs this in the first session' <<<"$OUT")" "110" "a clone with origin/trunk and no local trunk, the old conf moved with git mv: the update line waits for origin/trunk"
rm -rf "$A" "$(dirname "$D")"
# A fully moved project whose local integration branch is behind, still at an old-layout
# commit, was told to wait for nothing (Fable's review of fix/release-2b, F3): not where
# the upstream it is behind has the new conf; where that cannot be read, the wait, saying
# the branch may be behind.
A=$(mkrepo); git -C "$A" symbolic-ref HEAD refs/heads/trunk; printf 'INTEGRATION_BRANCH=trunk\n' >> "$A/.flight-rules/conf"
mkdir -p "$A/$OLD_DIR"; mv "$A/.flight-rules/conf" "$A/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $A"
"${GN[@]}" -C "$A" add -A && "${GN[@]}" -C "$A" commit -qm "chore: the old layout's conf" || die "could not commit trunk in $A"
D=$(tmpd)/clone; "${GN[@]}" clone -q "$A" "$D" || die "could not clone $A"
"${GN[@]}" -C "$A" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GN[@]}" -C "$A" commit -qm "chore: moved" || die "could not move the conf in $A"
git -C "$D" config user.email t@t.t; git -C "$D" config user.name t; git -C "$D" config core.hooksPath .flight-rules/hooks; git -C "$D" config merge.ff false
"${GN[@]}" -C "$D" fetch -q origin && "${GN[@]}" -C "$D" checkout -qb feature/x origin/trunk || die "could not branch from origin/trunk in $D"
mkcache "$D" commit-msg; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'to update: Once' <<<"$OUT")$(grep 'to update: bash ' <<<"$OUT" | grep -c 'runs this in the first session')" "101" "moved, the local trunk behind an origin/trunk that has the new conf: the update line does not wait"
git -C "$D" update-ref -d refs/remotes/origin/trunk || die "could not drop origin/trunk in $D"
OUT=$(run "$D")
say "$(grep -cF "to update: Once .flight-rules/conf has landed on trunk, where $OLD_DIR/flight-rules.conf is still the only conf (your local trunk may be behind or diverged from its remote: fetch and pull it): bash " <<<"$OUT")" "1" "…its upstream unreadable: the line waits, saying trunk may be behind and to pull it"
rm -rf "$A" "$(dirname "$D")"
# What lifts the wait is narrow, and each condition is held here (Fable's review of
# fix/doctor-session, F1–F4): the local integration branch behind, not diverged from, an
# upstream that has the new conf, and that upstream the same branch on the branch's own
# remote. Where it may be behind or diverged, the line says to fetch and pull it; a
# never-pushed branch is not told to.
# wait_clone [git clone options]: an origin whose trunk has only the old conf, and a clone
# of it on feature/x, the conf moved there with git mv, a hook copy behind.
wait_clone() {
  local a d; a=$(mkrepo); git -C "$a" symbolic-ref HEAD refs/heads/trunk; printf 'INTEGRATION_BRANCH=trunk\n' >> "$a/.flight-rules/conf"
  mkdir -p "$a/$OLD_DIR"; mv "$a/.flight-rules/conf" "$a/$OLD_DIR/flight-rules.conf" || die "could not move the conf in $a"
  "${GN[@]}" -C "$a" add -A && "${GN[@]}" -C "$a" commit -qm "chore: the old layout's conf" || die "could not commit trunk in $a"
  d=$(tmpd)/clone; "${GN[@]}" clone -q "$@" "$a" "$d" || die "could not clone $a"
  git -C "$d" config user.email t@t.t; git -C "$d" config user.name t; git -C "$d" config core.hooksPath .flight-rules/hooks; git -C "$d" config merge.ff false
  "${GN[@]}" -C "$d" checkout -qb feature/x && "${GN[@]}" -C "$d" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GN[@]}" -C "$d" commit -qm "chore: moved here" || die "could not move the conf in $d"
  mkcache "$d" commit-msg; cp "$d/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$d/.flight-rules/hooks/commit-msg"
  printf '%s\n%s' "$a" "$d"
}
# waits <clone>: "<exit><waits><note>".
waits() {
  local o; o=$(run "$1")
  printf '%s%s%s' "$(head -1 <<<"$o")" "$(grep -c 'to update: Once .flight-rules/conf has landed on' <<<"$o")" "$(grep -c 'may be behind or diverged from its remote: fetch and pull it' <<<"$o")"
}
P=$(wait_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
"${GN[@]}" -C "$A" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GN[@]}" -C "$A" commit -qm "chore: moved" || die "could not move the conf in $A"
"${GN[@]}" -C "$D" fetch -q origin && git -C "$D" update-ref refs/heads/trunk "$(git -C "$D" commit-tree -p trunk -m "chore: local" "trunk^{tree}")" || die "could not diverge trunk in $D"
say "$(waits "$D")" "111" "the local trunk diverged from an origin/trunk that has the new conf: the line waits, saying to fetch and pull it"
rm -rf "$A" "$(dirname "$D")"
P=$(wait_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
"${GN[@]}" -C "$A" commit -q --allow-empty -m "chore: more" && "${GN[@]}" -C "$D" fetch -q origin || die "could not move origin's trunk on in $D"
say "$(waits "$D")" "110" "…behind an origin/trunk that has not got the new conf: the line waits, no word of pulling"
rm -rf "$A" "$(dirname "$D")"
P=$(wait_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
"${GN[@]}" -C "$A" mv "$OLD_DIR/flight-rules.conf" .flight-rules/conf && "${GN[@]}" -C "$A" commit -qm "chore: moved" && "${GN[@]}" -C "$A" branch main || die "could not move the conf, and branch main, in $A"
"${GN[@]}" -C "$D" fetch -q origin && git -C "$D" branch -q -u origin/main trunk || die "could not point trunk at origin/main in $D"
say "$(waits "$D")" "110" "…the local trunk tracking origin/main, though origin/trunk and origin/main both have the new conf: the line waits"
rm -rf "$A" "$(dirname "$D")"
P=$(wait_clone -o upstream); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$D" branch -qD trunk || die "could not drop trunk in $D"
OUT=$(run "$D")
say "$(grep -cF "to update: Once .flight-rules/conf has landed on upstream/trunk, where $OLD_DIR/flight-rules.conf is still the only conf (your local trunk may be behind or diverged from its remote: fetch and pull it): bash " <<<"$OUT")" "1" "…the one remote named upstream and no local trunk: the line waits for upstream/trunk"
rm -rf "$A" "$(dirname "$D")"
P=$(wait_clone); A=${P%%$'\n'*}; D=${P#*$'\n'}
git -C "$D" branch -q --unset-upstream trunk && git -C "$D" update-ref -d refs/remotes/origin/trunk || die "could not unpush trunk in $D"
say "$(waits "$D")" "110" "…a never-pushed trunk: the line waits, no word of pulling"
rm -rf "$A" "$(dirname "$D")"
# Moved, a stale copy: the update line says auto runs it, as before.
D=$(mkrepo); mkcache "$D" commit-msg; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep 'to update: bash ' <<<"$OUT" | grep -c 'HOOK_SYNC=auto in .flight-rules/conf runs this in the first session each day')$(grep -c 'does not run this while' <<<"$OUT")" "110" "moved, a stale copy: the update line says auto runs it"
rm -rf "$D"
# Only the hooks git runs are read, by name: a backup beside them (commit-msg.orig, which
# git mergetool keeps) named a reader in a moved project, a false daily ❌ (run 5, G-1/D-1).
D=$(mkrepo); old_copy "$H/git/commit-msg" "$D/.flight-rules/hooks/commit-msg.orig"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -c '✅' <<<"$OUT" | sed 's/^[1-9][0-9]*$/ran/')" "00ran" "fully moved, a 0.28.0-shaped commit-msg.orig beside the hooks: exit 0, no ❌, from a doctor that ran"
rm -rf "$D"
# core.hooksPath spelled with a trailing slash: the copy named once, without a doubled
# slash (run 5, Antigravity).
D=$(mkrepo); old_copy "$H/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"; git -C "$D" config core.hooksPath .flight-rules/hooks/
OUT=$(run "$D")
say "$(grep -cF "$(reader .flight-rules/hooks/commit-msg)" <<<"$OUT")$(grep 'no longer reads' <<<"$OUT" | grep -c 'hooks//')" "10" "core.hooksPath with a trailing slash: the reader named, no doubled slash"
rm -rf "$D"
# A post-merge from before 0.29.0 read the old conf by its path, with no CONF_PATH line: it
# is named too, as a hook that stops nothing (run 5, Fable). Built by appending 0.28.0's
# line: a CI checkout may hold no tags.
D=$(mkrepo); printf '_conf() { read_conf "$1" "$(git rev-parse --show-toplevel)/%s/flight-rules.conf"; }\n' "$OLD_DIR" >> "$D/.flight-rules/hooks/post-merge"
OUT=$(run "$D")
say "$(grep -cF ".flight-rules/hooks/post-merge reads its branch names only from $OLD_DIR/flight-rules.conf (a copy from before 0.29.0: it stops nothing, but with that file gone it can list a branch the project protects as safe to delete)." <<<"$OUT")$(grep -c 'run on the built-in defaults\|Update the copies in' <<<"$OUT")" "10" "fully moved, a pre-0.29.0 post-merge: named as reading its branch names there, not as a gate on defaults"
rm -rf "$D"
# The layout 0.28.0 left: the copies in the old hooks folder, core.hooksPath there, one
# that reads only the old conf, adapted (run two, G-4). The folder is copied and landed
# before core.hooksPath points at it (run three), and removed only after: a merge that
# removes the folder core.hooksPath names runs no merge gate (after run 7). The update
# line leaves the adapted copy alone.
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" && mv "$D/.flight-rules/hooks" "$D/$OLD_DIR/hooks" || die "could not lay out the old folder in $D"
old_copy "$H/git/commit-msg" "$D/$OLD_DIR/hooks/commit-msg"; printf '# a local tweak\n' >> "$D/$OLD_DIR/hooks/commit-msg"
git -C "$D" config core.hooksPath "$OLD_DIR/hooks"; cp "$D/$OLD_DIR/hooks/commit-msg" "$D/commit-msg.before"
OUT=$(run "$D")
say "$(old_says "$OUT" "$OLD_DIR/flight-rules.conf → copy it to .flight-rules/conf and keep it; remove it only once no hook copy reads it and every clone's plugin is on 0.29.0 or later; $OLD_DIR/hooks/ → copy it to .flight-rules/hooks/ and land that, keeping $OLD_DIR/hooks/, then core.hooksPath=$OLD_DIR/hooks → .flight-rules/hooks in every clone, then remove $OLD_DIR/hooks/ (a merge that removes the folder git runs the hooks from runs no merge gate).")$(grep -F "$(reader "$OLD_DIR/hooks/commit-msg")." <<<"$OUT" | grep -cE "$UPD_RE")" "111" "the 0.28.0 layout: the conf and the hooks folder each with its new home, the reader named, and the update line"
say "$(grep -F "$(reader "$OLD_DIR/hooks/commit-msg")." <<<"$OUT" | grep -cF "is changed by hand. Update the copies in $OLD_DIR/hooks/ first, then copy the folder.")$(grep -c 'git mv\|move the folder' <<<"$OUT")" "10" "…saying the copies are updated where they are before the folder is copied, and never to move it (run 5; after run 7)"
CMD=$(printf '%s\n' "$OUT" | sed -n 's/.*On a branch, once \.flight-rules\/conf has landed: \(bash .* --stale-only --this-checkout\); a copy it leaves alone.*/\1/p')
[ -n "$CMD" ] && (cd "$D" && HOME="$D/fakehome" eval "$CMD" >/dev/null 2>&1); RC=$?
say "$([ -n "$CMD" ] && echo printed):$RC:$(cmp -s "$D/$OLD_DIR/hooks/commit-msg" "$D/commit-msg.before" && echo kept)" "printed:0:kept" "…whose update line, run as printed, exits 0 and leaves the adapted copy as it was"
rm -rf "$D"
# With no installer beside the doctor, flight-rules' hooks/git folder named, --from with
# it, and no command that would exit 1 (run 4, C1/D-4/G-4/F5).
P=$(tmpd); mkdir -p "$P/hooks"; cp "$DOCTOR" "$P/hooks/" || die "could not copy the doctor alone"
D=$(mkrepo); old_copy "$H/git/commit-msg" "$D/.flight-rules/hooks/commit-msg"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/flight-rules-doctor.sh" 2>&1); RC=$?
say "$RC$(grep -cF "$(reader .flight-rules/hooks/commit-msg) — with that file gone, those hooks run on the built-in defaults, so a branch only .flight-rules/conf protects is open to them. On a branch, once .flight-rules/conf has landed, run install.sh from flight-rules' hooks/git folder with --from <that folder> --stale-only --this-checkout; a copy it leaves alone" <<<"$OUT")" "11" "no installer beside the doctor: the folder named, with --from, and no command"
rm -rf "$D" "$P"
# What the old readers read, and nothing else: an extension, not the project's own skill
# (run one); its new home, not a git mv onto an existing folder (run one, C1). No old conf,
# so no word of one (run three, H1).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/skills/x" "$D/$OLD_DIR/skills/z" "$D/.flight-rules/skills/y"
printf 'An extra check.\n' > "$D/$OLD_DIR/skills/x/EXTENSIONS.md"; printf 'Its own skill.\n' > "$D/$OLD_DIR/skills/z/SKILL.md"; printf 'y\n' > "$D/.flight-rules/skills/y/EXTENSIONS.md"
OUT=$(run "$D")
say "$(old_says "$OUT" "$OLD_DIR/skills/x/EXTENSIONS.md → copy it to .flight-rules/skills/x/ and keep it until every clone's plugin is on 0.30.0.")$(grep -c 'skills/z\|skills/y\|flight-rules\.conf\|built-in defaults' <<<"$OUT")" "110" "an extension in the old folder: a problem, with its new home, and no word of the project's own skill, a conf or its defaults"
# Copied, the same, and kept for clones still on 0.29.0, as the CHANGELOG's step 1 says:
# not the ❌ that moves it, which was on screen daily through that window (0.30.0
# release review, N1). A ✅, saying when the old one goes; --problems-only says nothing.
mkdir -p "$D/.flight-rules/skills/x"; cp "$D/$OLD_DIR/skills/x/EXTENSIONS.md" "$D/.flight-rules/skills/x/EXTENSIONS.md" || die "could not copy the extension in $D"
KEPT="✅ $OLD_DIR/skills/x/EXTENSIONS.md: copied to .flight-rules/skills/, the same, and kept for clones whose plugin is still 0.29.0, which reads only the old copy."
# The removal of the whole old skills folder only once all of it is copied and the same:
# beside the project's own skill not yet copied, git rm -r would delete it (Fable's
# review of fix/doctor-session, F5). What is left is named.
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -cF "$KEPT Not yet copied to .flight-rules/skills/, or not the same there: $OLD_DIR/skills/z/SKILL.md — $OLD_DIR/skills/ goes only once all of it is" <<<"$OUT")$(grep -c 'git rm' <<<"$OUT")" "0010" "…copied, the same, beside the project's own skill not copied: exit 0, no ❌, a ✅ naming what is left, and no git rm"
# …and beside a second extension not copied: its ❌ says to copy it, and the ✅ names it
# and prints no git rm that would delete it uncopied.
mkdir -p "$D/$OLD_DIR/skills/w"; printf 'Another check.\n' > "$D/$OLD_DIR/skills/w/EXTENSIONS.md"
OUT=$(run "$D")
say "$(old_says "$OUT" "$OLD_DIR/skills/w/EXTENSIONS.md → copy it to .flight-rules/skills/w/")$(grep -cF "$KEPT Not yet copied to .flight-rules/skills/, or not the same there: $OLD_DIR/skills/w/EXTENSIONS.md, $OLD_DIR/skills/z/SKILL.md —" <<<"$OUT")$(grep -c 'git rm' <<<"$OUT")" "1110" "…and beside an extension not copied: its ❌, the ✅ naming it, and no git rm"
mkdir -p "$D/.flight-rules/skills/w" "$D/.flight-rules/skills/z"; cp "$D/$OLD_DIR/skills/w/EXTENSIONS.md" "$D/.flight-rules/skills/w/" && cp "$D/$OLD_DIR/skills/z/SKILL.md" "$D/.flight-rules/skills/z/" || die "could not copy the rest in $D"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -cF "✅ $OLD_DIR/skills/w/EXTENSIONS.md, $OLD_DIR/skills/x/EXTENSIONS.md: copied to .flight-rules/skills/, the same, and kept for clones whose plugin is still 0.29.0, which reads only the old copy. Once every clone's plugin is on 0.30.0, remove it, on a branch: git rm -r $OLD_DIR/skills" <<<"$OUT")" "001" "…all of it copied, the same: exit 0, no ❌, a ✅ that it is kept and when it goes"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$DOCTOR" --problems-only 2>&1); RC=$?
say "$RC$(grep -c 'skills/x' <<<"$OUT")$(grep -c '^enforcement installed' <<<"$OUT")" "001" "…and --problems-only, having run, says nothing of it"
rm -r "$D/$OLD_DIR/skills/w" "$D/.flight-rules/skills/w" "$D/.flight-rules/skills/z"
printf 'A second check.\n' >> "$D/.flight-rules/skills/x/EXTENSIONS.md"
say "$(old_says "$(run "$D")" "$OLD_DIR/skills/x/EXTENSIONS.md → .flight-rules/skills/x/EXTENSIONS.md is there and differs from it: carry over by hand what each adds, so the two are the same until every clone's plugin is on 0.30.0, then remove the old one (step 3).")" "11" "…a copy that differs: the ❌, saying the two differ, and that the old one goes once every clone is on 0.30.0 (F6)"
rm -r "$D/$OLD_DIR/skills/x" "$D/.flight-rules/skills/x"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")" "00" "…the project's own skill alone draws no ❌"
rm -rf "$D"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/skills"; : > "$D/$OLD_DIR/skills/.DS_Store"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -c '✅' <<<"$OUT" | sed 's/^[1-9][0-9]*$/ran/')" "00ran" "the old skills folder kept alive by a .DS_Store: no ❌, from a doctor that ran"
rm -rf "$D"
# The project's rules and the design record, if they are flight-rules' (run one: D-4,
# G-2; run two, D-8: another tool may own them). Each clears once moved (run three).
# Rules by the names flight-rules shipped only: any *.md drew the ❌, on screen daily in
# a project keeping another tool's files in the old folder (0.30.0 release review, B3/G4).
for f in git-worktree-workflow.md opt-in/code-design.md; do
  D=$(mkrepo); mkdir -p "$D/$OLD_DIR/rules/opt-in"; printf 'x\n' > "$D/$OLD_DIR/rules/$f"
  say "$(old_says "$(run "$D")" "$OLD_DIR/rules/ → .flight-rules/rules/ (if these are flight-rules' copies).")" "11" "rules/$f in the old folder: a problem, with their new home, if they are flight-rules'"
  mkdir -p "$D/.flight-rules/rules/opt-in"; mv "$D/$OLD_DIR/rules/$f" "$D/.flight-rules/rules/$f" || die "could not move rules/$f in $D"
  OUT=$(run "$D")
  say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")" "00" "…and once moved, the doctor passes"
  rm -rf "$D"
done
for f in mine.md opt-in/x.md; do
  D=$(mkrepo); mkdir -p "$D/$OLD_DIR/rules/opt-in"; printf 'x\n' > "$D/$OLD_DIR/rules/$f"
  OUT=$(run "$D")
  say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads\|rules/ →' <<<"$OUT")$(grep -c '✅' <<<"$OUT" | sed 's/^[1-9][0-9]*$/ran/')" "00ran" "rules/$f in the old folder, a name flight-rules never shipped: exit 0, no ❌, from a doctor that ran"
  rm -rf "$D"
done
# The design record by its name alone may be another tool's: a ⚠️, off the screen, with its
# new home; beside another of flight-rules' files there, in the ❌.
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; printf 'the record\n' > "$D/$OLD_DIR/design.md"; printf 'DOCS_DIR=docs/\n' >> "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -cF "⚠️  $OLD_DIR/design.md is where /ux kept its design record before 0.30.0; /ux now looks in the folder DOCS_DIR names: if it is that record, it goes to docs/design-record.md" <<<"$OUT")" "001" "the design record alone in the old folder: exit 0, no ❌, a ⚠️ with its new home in DOCS_DIR"
mkdir -p "$D/$OLD_DIR/rules"; printf 'x\n' > "$D/$OLD_DIR/rules/multi-ai-setup.md"
say "$(old_says "$(run "$D")" "$OLD_DIR/design.md → docs/design-record.md (if these are flight-rules' copies).")" "11" "…beside one of flight-rules' rule files: a problem, with its new home in DOCS_DIR"
rm -r "$D/$OLD_DIR/rules"; mkdir -p "$D/docs"; mv "$D/$OLD_DIR/design.md" "$D/docs/design-record.md" || die "could not move the record in $D"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")" "00" "…and once moved, the doctor passes"
rm -rf "$D"
# core.hooksPath left on the old hooks folder beside the moved set (#162; run one, G-6).
D=$(mkrepo); mkdir -p "$D/$OLD_DIR/hooks"; cp -p "$D"/.flight-rules/hooks/* "$D/$OLD_DIR/hooks/" || die "could not copy the hooks in $D"
git -C "$D" config core.hooksPath "$OLD_DIR/hooks"
OUT=$(run "$D")
say "$(old_says "$OUT" "core.hooksPath=$OLD_DIR/hooks → .flight-rules/hooks in every clone, once .flight-rules/hooks/ has landed, then remove $OLD_DIR/hooks/ (a merge that removes the folder git runs the hooks from runs no merge gate).")$(grep -c 'built-in defaults' <<<"$OUT")" "110" "core.hooksPath on the old hooks beside the copied set: a problem, with the rest of the order, and no word of defaults (run 8, F2)"
git -C "$D" config core.hooksPath .flight-rules/hooks
say "$(head -1 <<<"$(run "$D")")" "0" "…after which the doctor passes"
rm -rf "$D"
D=$(mkrepo)
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'no longer reads' <<<"$OUT")$(grep -c '✅' <<<"$OUT" | sed 's/^[1-9][0-9]*$/ran/')" "00ran" "neither: exit 0, and no word of the old folder from a doctor that ran"
rm -rf "$D"
# A fresh clone of a project whose hooks are committed in the old folder: core.hooksPath
# unset. The from-scratch install printed here wrote a second set and a template conf
# that, committed, hid the old conf from the project's 0.29.0 copies, so its branch rules
# went to the defaults (0.30.0 release review, 2b: A1, B1, E1). 0.29.0's route instead.
OLD_WIRE="git config core.hooksPath $OLD_DIR/hooks && git config merge.ff false"
D=$(mkrepo); mkdir -p "$D/$OLD_DIR"; mv "$D/.flight-rules/hooks" "$D/$OLD_DIR/hooks" && mv "$D/.flight-rules/conf" "$D/$OLD_DIR/flight-rules.conf" || die "could not lay out the old folder in $D"
git -C "$D" config --unset core.hooksPath; git -C "$D" config --unset merge.ff
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep '❌ core.hooksPath is not set' <<<"$OUT" | grep -F "$OLD_WIRE" | grep -cF "$STEPS")$(grep -c 'To install them into\|install.sh --from\|install.sh --conf' <<<"$OUT")" "110" "a fresh clone, the hooks and the conf in the old folder: 0.29.0's git config route and the steps, no install"
(cd "$D" && eval "$OLD_WIRE") || die "the printed route failed in $D"
OUT=$(run "$D")
say "$(grep -c 'core.hooksPath is not set' <<<"$OUT")$(grep -c 'merge.ff=false' <<<"$OUT")$(grep -cF "core.hooksPath=$OLD_DIR/hooks → " <<<"$OUT")" "011" "…run as printed, the clone runs them, and the move from there is named"
rm -rf "$D"
# Not where the old folder's pre-merge-commit is not flight-rules', nor where the copy is
# already in .flight-rules/hooks/: those keep the lines they had.
D=$(mkrepo); git -C "$D" config --unset core.hooksPath; mkdir -p "$D/$OLD_DIR/hooks"; printf '#!/bin/sh\nexit 0\n' > "$D/$OLD_DIR/hooks/pre-merge-commit"
OUT=$(run "$D")
say "$(grep -cF "$OLD_WIRE" <<<"$OUT")$(grep -c 'not running the hooks committed in .flight-rules/hooks/' <<<"$OUT")" "01" "the old folder's gate not flight-rules', the copy in .flight-rules/hooks/: wired from there, as before"
rm -rf "$D/.flight-rules/hooks"
OUT=$(run "$D")
say "$(grep -cF "$OLD_WIRE" <<<"$OUT")$(grep -c 'To install them into .flight-rules/hooks/' <<<"$OUT")" "01" "…and with no copy there, the install, as before"
rm -rf "$D"
D=$(mkrepo); git -C "$D" config --unset core.hooksPath; mkdir -p "$D/$OLD_DIR"; cp -R "$D/.flight-rules/hooks" "$D/$OLD_DIR/hooks" || die "could not copy the hooks in $D"
OUT=$(run "$D")
say "$(grep -cF "$OLD_WIRE" <<<"$OUT")$(grep -c 'not running the hooks committed in .flight-rules/hooks/' <<<"$OUT")" "01" "flight-rules' hooks in both folders: wired from .flight-rules/hooks/, as before"
rm -rf "$D"

echo "The default worktree folder, when .gitignore does not cover it:"
D=$(mkrepo)
# The default folder has no fallback (owner, 2026-11-11): said whenever .gitignore
# does not cover it.
NOT_IGNORED='WORKTREE_DIR is not set, so new worktrees go to .flight-rules/worktrees/, which .gitignore does not cover. On a branch, add the line .flight-rules/worktrees/ to .gitignore'
rm "$D/.gitignore"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c "$NOT_IGNORED" <<<"$OUT")" "01" "the worktree folder not ignored: said, with the line to add"
printf '.flight-rules/\n' > "$D/.gitignore"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'WORKTREE_DIR is not set' <<<"$OUT")" "00" "…and nothing once .gitignore covers it, here through its parent"
rm "$D/.gitignore"; printf 'WORKTREE_DIR=elsewhere\n' >> "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'WORKTREE_DIR is not set' <<<"$OUT")" "00" "…nor once WORKTREE_DIR is set"
# Set empty, it is not set: the hooks read the default (V17), where the line's mere
# presence silenced this.
printf 'PROTECTED_BRANCHES=^main$\nWORKTREE_DIR=\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(grep -c "$NOT_IGNORED" <<<"$OUT")" "1" "…but WORKTREE_DIR= set empty: said, as for unset"
rm -rf "$D"
# A repository that never adopted flight-rules — no conf, no flight-rules hook where
# core.hooksPath points — is not told where its worktrees go: the plugin met it in every
# session and said so every day (V17).
D=$(tmpd); git -C "$D" init -q -b main || die "git init failed in $D"
OUT=$(run "$D")
say "$(grep -c 'WORKTREE_DIR is not set' <<<"$OUT")$(grep -c 'problem(s),' <<<"$OUT")" "01" "a repository that never adopted flight-rules: no word of the worktree folder"
mkdir -p "$D/.flight-rules"; printf 'PROTECTED_BRANCHES=^main$\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(grep -c "$NOT_IGNORED" <<<"$OUT")" "1" "…one with a conf is told"
rm "$D/.flight-rules/conf"; cp -R "$H/git" "$D/hk" && git -C "$D" config core.hooksPath hk || die "could not wire hooks in $D"
OUT=$(run "$D")
say "$(grep -c "$NOT_IGNORED" <<<"$OUT")" "1" "…and so is one with no conf whose core.hooksPath runs flight-rules' hooks"
rm -rf "$D"

echo "The doctor reads the conf as the hooks do (#127):"
say "$(sed -n '/^read_conf() {/,/^}/p' "$DOCTOR")" "$(sed -n '/^read_conf() {/,/^}/p' "$H/agent/pre-commit-check.sh")" "read_conf is pre-commit-check.sh's, verbatim"
while IFS='%' read -r desc line; do
  D=$(mkrepo); printf '%s\nINTEGRATION_BRANCH=dev\n' "$line" > "$D/.flight-rules/conf"
  OUT=$(run "$D")
  say "$(grep -c 'PROTECTED_BRANCHES=.* — no protected branches in the agent guard' <<<"$OUT")" "1" "$desc: said to be off"
  say "$(grep -c 'NOTE_GATED_BRANCHES unset — nothing is note-gated (no protected set)' <<<"$OUT")$(grep -c 'derived: protected' <<<"$OUT")" "10" "…with no derived note gate beside it"
  rm -rf "$D"
done <<'CASES'
off with a comment after it%PROTECTED_BRANCHES=off  # trunk only
off in single quotes%PROTECTED_BRANCHES='off'
none%PROTECTED_BRANCHES=none
CASES
# A quoted protected set equal to the PR-only one, quoted otherwise, is the same set.
D=$(mkrepo); printf 'PROTECTED_BRANCHES="^main$"\nPR_ONLY_BRANCHES='"'"'^main$'"'"'  # one branch\n' > "$D/.flight-rules/conf"
OUT=$(run "$D")
say "$(grep -c 'nothing is note-gated (every protected branch is PR-only)' <<<"$OUT")" "1" "the same pattern quoted two ways: every protected branch is PR-only"
rm -rf "$D"

echo "The way through, left set (#151):"
D=$(mkrepo)
OUT=$(cd "$D" && FLIGHT_RULES_GO_AHEAD=1 HOME="$D/fakehome" bash "$DOCTOR" 2>&1; echo "rc=$?")
say "$(grep -c '❌ FLIGHT_RULES_GO_AHEAD=1 is set in this environment — every stop of every git hook is passed' <<<"$OUT")" "1" "FLIGHT_RULES_GO_AHEAD=1 in the environment: a ❌"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")$(grep -c 'FLIGHT_RULES_GO_AHEAD' <<<"$OUT")" "00" "…and unset: exit 0, and no word of it"
rm -rf "$D"


echo "The project's own hooks, run after flight-rules' (#111):"
# runp <dir> → "<exit>\n<output>" of --problems-only, the form session-start uses.
runp() { local d="$1" out rc; out=$(cd "$d" && HOME="$d/fakehome" bash "$DOCTOR" --problems-only 2>&1); rc=$?; printf '%s\n%s' "$rc" "$out"; }
own() { printf '#!/bin/sh\nexit 0\n' > "$1"; chmod +x "$1"; }
D=$(mkrepo)
OUT=$(runp "$D")
say "$(head -1 <<<"$OUT")/$(grep -c "project hooks\|no longer runs\|not run\|projectHooks" <<<"$OUT")/$(grep -c '^enforcement installed' <<<"$OUT")" "0/0/1" "healthy, the key unset, nothing in .git/hooks: --problems-only exits 0, having run, and says nothing of project hooks"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c "project hooks\|no longer runs\|not run" <<<"$OUT")/$(grep -c 'merge.ff=false' <<<"$OUT")" "0/0/1" "…and the full report names none of it (it did run: merge.ff is reported)"
own "$D/.git/hooks/commit-msg"; git -C "$D" config flight-rules.projectHooks default
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c "✅ project hooks: $(cd -P "$D/.git" && pwd -P)/hooks — run after flight-rules' own checks: commit-msg" <<<"$OUT")" "0/1" "key default, a commit-msg in .git/hooks: exit 0, a ✅ naming it"
OUT=$(runp "$D")
say "$(head -1 <<<"$OUT")/$(grep -c "project hooks\|no longer runs\|not run\|projectHooks" <<<"$OUT")/$(grep -c '^enforcement installed' <<<"$OUT")" "0/0/1" "…and --problems-only, having run, says nothing of it"
git -C "$D" config --unset flight-rules.projectHooks; own "$D/.git/hooks/pre-commit"; own "$D/.flight-rules/hooks/pre-commit.local"
for mode in run runp; do
  OUT=$($mode "$D"); W=$(grep 'git no longer runs these since flight-rules was installed' <<<"$OUT")
  say "$(head -1 <<<"$OUT")/$(grep -c '⚠️' <<<"$W")" "0/1" "$mode: the key unset, hooks in .git/hooks: exit 0, a ⚠️ (owner, 2026-11-25, D1)"
  say "$(grep -c ' commit-msg' <<<"$W")$(grep -c ' pre-commit' <<<"$W")" "11" "$mode: …naming each"
  say "$(grep -c 'git config flight-rules.projectHooks default' <<<"$W")$(grep -c 'git config flight-rules.projectHooks off' <<<"$W")" "11" "$mode: …with the line that runs them and the line that says no"
  say "$(grep -c "Already copied in as .local beside flight-rules': pre-commit" <<<"$W")" "1" "$mode: …and that pre-commit, copied in as pre-commit.local too, would run twice"
done
git -C "$D" config flight-rules.projectHooks off
OUT=$(runp "$D")
say "$(head -1 <<<"$OUT")/$(grep -c "project hooks\|no longer runs\|not run\|projectHooks" <<<"$OUT")/$(grep -c '^enforcement installed' <<<"$OUT")" "0/0/1" "the key off: --problems-only exits 0, having run, and says nothing of them"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c "project hooks\|no longer runs\|not run" <<<"$OUT")" "0/0" "…the full report nothing of them either"
git -C "$D" config flight-rules.projectHooks default
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(grep -c '⚠️  pre-commit runs twice: from .*, and as pre-commit.local' <<<"$OUT")" "1" "$mode: the key on, a hook also in .local: a ⚠️ that it runs twice"
done
rm -f "$D/.flight-rules/hooks/pre-commit.local"
own "$D/.git/hooks/post-index-change"; own "$D/.git/hooks/reference-transaction"; printf '#!/bin/sh\n' > "$D/.git/hooks/post-checkout"
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")" "0" "$mode: a name with no pass-through, a reference-transaction, a hook not executable: exit 0"
  say "$(grep -c "⚠️  post-index-change in .* is not run: flight-rules' folder has no post-index-change" <<<"$OUT")$(grep -c "cp .flight-rules/hooks/post-commit .flight-rules/hooks/post-index-change" <<<"$OUT")" "11" "$mode: …the name with no pass-through, with the cp that adds one"
  say "$(grep -c "⚠️  reference-transaction in .* is not run: flight-rules' own runs no other" <<<"$OUT")" "1" "$mode: …reference-transaction named as not run (D2)"
  say "$(grep -c "⚠️  post-checkout in .* is not executable" <<<"$OUT")" "1" "$mode: …and the one that is not executable"
done
rm -rf "$D"
# A recorded folder that is gone. From a linked worktree whose main checkout has it — husky's
# .husky/_ is only where node_modules is — it is not named.
D=$(mkrepo); git -C "$D" add -A && "${GN[@]}" -C "$D" commit -qm "chore: hooks" || die "could not commit the hooks in $D"
git -C "$D" config flight-rules.projectHooks .hk
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c '⚠️  flight-rules.projectHooks=.hk names a folder that is not there' <<<"$OUT")$(grep -c 'if it is gone for good: git config flight-rules.projectHooks off' <<<"$OUT")" "0/11" "$mode: the key names a folder that is gone: exit 0, a ⚠️ with the line that turns it off (not --unset, which is the state before 0.30.0: #111 review, V18)"
done
mkdir -p "$D/.hk"; "${GN[@]}" -C "$D" worktree add -q "$D/wt" -b wtb >/dev/null 2>&1 || die "could not add a worktree to $D"
OUT=$(cd "$D/wt" && HOME="$D/fakehome" bash "$DOCTOR" --problems-only 2>&1); RC=$?
say "$RC/$(grep -c 'names a folder that is not there' <<<"$OUT")" "0/0" "…from a linked worktree, the main checkout having it: not named"
rmdir "$D/.hk"
OUT=$(cd "$D/wt" && HOME="$D/fakehome" bash "$DOCTOR" --problems-only 2>&1)
say "$(grep -c 'names a folder that is not there' <<<"$OUT")" "1" "…and named there once the main checkout has it no more"
rm -rf "$D"

echo "The chain file and the pass-throughs (#111):"
D=$(mkrepo); rm "$D/.flight-rules/hooks/flight-rules-chain.sh"
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c "❌ flight-rules-chain.sh missing from .flight-rules/hooks — the hooks there source it" <<<"$OUT")$(grep -c "cp .*/git/flight-rules-chain.sh .flight-rules/hooks/" <<<"$OUT")" "1/11" "$mode: the chain file missing: exit 1, a ❌ with the cp"
done
rm -rf "$D"
D=$(mkrepo); chmod 000 "$D/.flight-rules/hooks/flight-rules-chain.sh"
if [ -r "$D/.flight-rules/hooks/flight-rules-chain.sh" ]; then
  echo "  ⏭️  an unreadable chain file: skipped — running as root, a mode-000 file is readable"
else
  OUT=$(run "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c '❌ flight-rules-chain.sh is unreadable' <<<"$OUT")" "1/1" "the chain file unreadable: exit 1, a ❌"
fi
chmod 644 "$D/.flight-rules/hooks/flight-rules-chain.sh"; rm -rf "$D"
D=$(mkrepo); rm "$D/.flight-rules/hooks/post-checkout" "$D/.flight-rules/hooks/pre-auto-gc"
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c '⚠️  not in .flight-rules/hooks: post-checkout pre-auto-gc — git runs' <<<"$OUT")$(grep -c 'to update: bash' <<<"$OUT")" "0/11" "$mode: two pass-throughs missing: exit 0, one ⚠️ naming both, and the update line"
done
rm -rf "$D"
# The range scan (#114): missing is a ⚠️ with the update line; behind a release, a ❌.
D=$(mkrepo); rm "$D/.flight-rules/hooks/secret-scan-range.sh"
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c '⚠️  secret-scan-range.sh is not in .flight-rules/hooks — /pre-merge-check item 6' <<<"$OUT")$(grep -c 'to update: bash' <<<"$OUT")" "0/11" "$mode: the range scan missing: exit 0, a ⚠️, and the update line"
done
rm -rf "$D"
D=$(mkrepo); mkcache "$D" secret-scan-range.sh; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/secret-scan-range.sh" "$D/.flight-rules/hooks/secret-scan-range.sh"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '❌ secret-scan-range.sh is the flight-rules 0.0.1 copy' <<<"$OUT")$(grep -c 'to update: bash' <<<"$OUT")" "1/11" "the range scan an older release's copy: a ❌, behind, and the update line"
rm -rf "$D"
D=$(mkrepo); chmod -x "$D/.flight-rules/hooks/secret-scan-range.sh"; OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '⚠️  secret-scan-range.sh is not executable' <<<"$OUT")" "0/1" "the range scan not executable: exit 0, a ⚠️"
rm -rf "$D"
D=$(mkrepo); mkcache "$D" secret-scan-range.sh; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/secret-scan-range.sh" "$D/.flight-rules/hooks/secret-scan-range.sh"
chmod -x "$D/.flight-rules/hooks/secret-scan-range.sh"; OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '⚠️  secret-scan-range.sh is not executable' <<<"$OUT")$(grep -c '❌ secret-scan-range.sh is the flight-rules 0.0.1 copy' <<<"$OUT")" "1/11" "the range scan stale and not executable: both said on one run"
rm -rf "$D"
D=$(mkrepo); mkcache "$D" post-commit; cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/post-commit" "$D/.flight-rules/hooks/post-commit"
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '❌ post-commit is the flight-rules 0.0.1 copy' <<<"$OUT")$(grep -c 'to update: bash' <<<"$OUT")" "1/11" "a pass-through an older release's copy: a ❌, behind, and the update line"
rm -rf "$D"
D=$(mkrepo); sed '2d' "$H/git/commit-msg" > "$D/.flight-rules/hooks/commit-msg"; echo '# flight-rules: adapted' >> "$D/.flight-rules/hooks/commit-msg"
OUT=$(run "$D")
say "$(grep -c "✅ commit-msg adapted here .*; it has no flight-rules-chain.sh line, so it does not run the project's own commit-msg" <<<"$OUT")" "1" "an adapted commit-msg from before 0.30.0: its ✅ says it runs no project hook"
echo '# flight-rules: adapted' >> "$D/.flight-rules/hooks/pre-push"
OUT=$(run "$D")
say "$(grep -c "✅ pre-push adapted here" <<<"$OUT")/$(grep "✅ pre-push adapted here" <<<"$OUT" | grep -c 'does not run')" "1/0" "…one with the line does not"
rm -rf "$D"

echo "core.hooksPath taken back by a hook manager: one ❌, with the command (#111):"
# husky 9 sets core.hooksPath=.husky/_ on every npm install (probed, 2026-11-25), and
# doctor called its fourteen stubs seven stale flight-rules hooks, with a cp into .husky/_.
D=$(mkrepo); mkdir -p "$D/.husky/_"; printf '#!/usr/bin/env sh\n' > "$D/.husky/_/h"
for h in pre-commit commit-msg pre-merge-commit post-merge pre-rebase pre-push post-checkout; do printf '#!/usr/bin/env sh\n. "$(dirname "$0")/h"\n' > "$D/.husky/_/$h"; chmod +x "$D/.husky/_/$h"; done
git -C "$D" config core.hooksPath .husky/_; BEFORE=$( (cd "$D/.husky/_" && cksum *) )
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c '❌' <<<"$OUT")" "1/1" "$mode: exit 1, and one ❌"
  say "$(grep -c "❌ core.hooksPath=.husky/_ is not flight-rules' folder, so none of flight-rules' hooks run here" <<<"$OUT")$(grep -c "bash .flight-rules/hooks/install.sh after the manager's step" <<<"$OUT")" "11" "$mode: …saying so, and what goes in the project's setup script"
  say "$(grep -c "missing from\|does not look like\|stale copy\|cp [^ ]* [^ ]*\.husky" <<<"$OUT")" "0" "$mode: …and no line per hook, and no cp into .husky/_"
  say "$(grep -c 'Something set it after the install' <<<"$OUT")" "0" "$mode: …not saying it was set after an install, which a fresh clone never had (#111 review, V19)"
done
CMD=$(run "$D" | sed -n "s/.*To run both, flight-rules' hooks first and that folder's after them: \(.*\)   — then add.*/\1/p")
say "$(printf '%s' "$CMD" | grep -c "$H/git/install.sh")" "1" "…the command is the plugin's install.sh"
[ -n "$CMD" ] && (cd "$D" && HOME="$D/fakehome" eval "$CMD" >/dev/null 2>&1); say "$?" "0" "…which runs as printed"
say "$(git -C "$D" config core.hooksPath)/$(git -C "$D" config flight-rules.projectHooks)" ".flight-rules/hooks/.husky/_" "…and puts flight-rules in front, recording .husky/_"
say "$( (cd "$D/.husky/_" && cksum *) )" "$BEFORE" "…writing nothing into .husky/_"
OUT=$(runp "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '❌' <<<"$OUT")" "0/0" "…and doctor then has no ❌"
rm -rf "$D"
# The command is the plugin's install.sh and copies nothing: copying in what the folder
# lacked broke a different state in each of #111's fix review runs 3–5 (an adapted or
# newer install.sh overwritten). The ❌ says, in one fixed line, that the setup line
# needs this release's install.sh, with the cp (owner, 2026-11-27).
F=.flight-rules/hooks
D=$(mkrepo); cp "$H/git/install.sh" "$D/$F/install.sh"; echo '# flight-rules: adapted' >> "$D/$F/install.sh"; echo '# flight-rules: adapted' >> "$D/$F/commit-msg"
A=$( (cd "$D/$F" && cksum install.sh commit-msg) )
mkdir -p "$D/.husky/_"; printf '#!/usr/bin/env sh\n' > "$D/.husky/_/pre-commit"; chmod +x "$D/.husky/_/pre-commit"; git -C "$D" config core.hooksPath .husky/_
OUT=$(run "$D")
CMD=$(sed -n "s/.*To run both, flight-rules' hooks first and that folder's after them: \(.*\)   — then add.*/\1/p" <<<"$OUT")
say "$CMD" "bash $H/git/install.sh" "an adapted install.sh and commit-msg: the command is the plugin's install.sh alone, no cp, no --from"
say "$(grep -c "That line needs this release's install.sh in $F: an older one fails after the manager's step (cp $H/git/install.sh $F/, then commit it)" <<<"$OUT")" "1" "…and the ❌ says the setup line needs this release's install.sh, with the cp"
(cd "$D" && HOME="$D/fakehome" eval "$CMD" >/dev/null 2>&1); RC=$?
say "$RC/$( (cd "$D/$F" && cksum install.sh commit-msg) )/$(git -C "$D" config core.hooksPath)" "0/$A/$F" "…which runs as printed, touching neither, flight-rules in front"
rm -rf "$D"
# A project's own .githooks with no flight-rules folder yet (#97's case): one ❌ with the
# full install, not a cp per hook into .githooks and an update line that wrote nothing
# (#111 review, V4).
D=$(mkrepo); rm -rf "$D/.flight-rules/hooks"; mkdir -p "$D/.githooks"; own "$D/.githooks/pre-commit"; own "$D/.githooks/commit-msg"
git -C "$D" config core.hooksPath .githooks; BEFORE=$( (cd "$D/.githooks" && cksum *) )
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(head -1 <<<"$OUT")/$(grep -c '❌' <<<"$OUT")/$(grep -c "❌ core.hooksPath=.githooks holds hooks that are not flight-rules'" <<<"$OUT")" "1/1/1" "$mode: the project's own .githooks, no flight-rules folder: exit 1, one ❌ saying so"
  say "$(grep -c "cp \|pre-commit.local\|stale copy\|missing from" <<<"$OUT")" "0" "$mode: …and no cp into .githooks, no .local advice"
done
CMD=$(run "$D" | sed -n "s/.*run those after its own checks: \(bash .* --from [^ ]*\)   (then commit.*/\1/p")
[ -n "$CMD" ] && (cd "$D" && HOME="$D/fakehome" eval "$CMD" >/dev/null 2>&1); say "$?" "0" "…its command runs as printed"
say "$(git -C "$D" config core.hooksPath)/$(git -C "$D" config flight-rules.projectHooks)/$( (cd "$D/.githooks" && cksum *) | cmp -s - <(printf '%s\n' "$BEFORE") && echo untouched)" ".flight-rules/hooks/.githooks/untouched" "…puts flight-rules in front, recording .githooks, which it leaves as it was"
OUT=$(runp "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '❌' <<<"$OUT")" "0/0" "…and doctor then has no ❌"
rm -rf "$D"
# …and the same with core.hooksPath set in this worktree's own config
# (extensions.worktreeConfig), which --local does not read (run 5, Antigravity).
D=$(mkrepo); rm -rf "$D/.flight-rules/hooks"; mkdir -p "$D/.githooks"; own "$D/.githooks/pre-commit"; own "$D/.githooks/commit-msg"
git -C "$D" config --unset core.hooksPath; git -C "$D" config extensions.worktreeConfig true; git -C "$D" config --worktree core.hooksPath .githooks
OUT=$(run "$D")
say "$(head -1 <<<"$OUT")/$(grep -c '❌' <<<"$OUT")/$(grep -c "❌ core.hooksPath=.githooks holds hooks that are not flight-rules'" <<<"$OUT")/$(grep -c 'cp ' <<<"$OUT")" "1/1/1/0" "the project's own .githooks set in the worktree's config: one ❌ saying so, no cp into it"
rm -rf "$D"
# A 0.29.0 clone: the key unset and its copies without the chain line. The line that
# turns the chain on is still given — it was dropped, leaving only how to say no (fix
# review run 2, W3).
D=$(mkrepo); own "$D/.git/hooks/commit-msg"; sed -i.bak 2d "$D/.flight-rules/hooks/commit-msg"; rm "$D/.flight-rules/hooks/commit-msg.bak"
for mode in run runp; do
  OUT=$($mode "$D"); W=$(grep 'git no longer runs these since flight-rules was installed' <<<"$OUT")
  say "$(grep -c 'once the hooks here are this release.s: git config flight-rules.projectHooks default' <<<"$W")$(grep -c 'git config flight-rules.projectHooks off' <<<"$W")" "11" "$mode: the key unset, copies from before 0.30.0: the line that turns the chain on, and the one that says no"
done
rm -rf "$D"
# Nothing `default` would run (a reference-transaction alone): no line offering it, which
# took itself back in the same breath (fix review run 3, X5).
D=$(mkrepo); own "$D/.git/hooks/reference-transaction"
for mode in run runp; do
  OUT=$($mode "$D"); W=$(grep 'git no longer runs these since flight-rules was installed' <<<"$OUT")
  say "$(grep -c ': reference-transaction' <<<"$W")/$(grep -c 'projectHooks default' <<<"$W")" "1/0" "$mode: the key unset, only a reference-transaction: named, with no default line"
done
rm -rf "$D"
# A project's own hook under a pass-through's name in flight-rules' folder, and one in
# .git/hooks: the folder's runs in place of the pass-through. Not "line 2" advice, which
# put the marker in and had the next full install overwrite it (fix review run 2, W5).
D=$(mkrepo); own "$D/.git/hooks/post-checkout"; printf '#!/bin/sh\necho ours\n' > "$D/.flight-rules/hooks/post-checkout"; git -C "$D" config flight-rules.projectHooks default
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(grep -c "post-checkout in .* is not run: .flight-rules/hooks/post-checkout is your project's own post-checkout, which git runs in place of flight-rules' pass-through" <<<"$OUT")/$(grep -c 'line 2' <<<"$OUT")" "1/0" "$mode: a project's own post-checkout in flight-rules' folder: named as running in place of the pass-through, no line 2 advice"
done
rm -rf "$D"
# A custom flight-rules folder that lost pre-merge-commit is still flight-rules', by its
# other hooks: named missing, not taken for the project's own (#111 review, V7).
D=$(mkrepo); mv "$D/.flight-rules/hooks" "$D/tools-hk"; git -C "$D" config core.hooksPath tools-hk; rm "$D/tools-hk/pre-merge-commit"
OUT=$(run "$D")
say "$(grep -c "pre-merge-commit missing" <<<"$OUT")/$(grep -c "holds hooks that are not flight-rules'\|is not flight-rules' folder" <<<"$OUT")" "1/0" "a custom folder missing pre-merge-commit: named missing, not taken for the project's"
rm -rf "$D"
# An adapted hook from before 0.30.0, with no chain line, does not run the project's
# hook of its name: a ⚠️, and no ✅ saying it runs (#111 review, V5).
D=$(mkrepo); own "$D/.git/hooks/commit-msg"; git -C "$D" config flight-rules.projectHooks default
sed -i.bak 2d "$D/.flight-rules/hooks/commit-msg"; rm "$D/.flight-rules/hooks/commit-msg.bak"; echo '# flight-rules: adapted' >> "$D/.flight-rules/hooks/commit-msg"
for mode in run runp; do
  OUT=$($mode "$D")
  say "$(grep -c "⚠️  commit-msg in .* is not run: flight-rules' commit-msg in .flight-rules/hooks has no flight-rules-chain.sh line" <<<"$OUT")/$(grep -c '✅ project hooks:.* commit-msg' <<<"$OUT")" "1/0" "$mode: an adapted commit-msg without the chain line, the key on: a ⚠️ that the project's is not run, no ✅"
done
rm -rf "$D"

finish
