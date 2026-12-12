#!/usr/bin/env bash
# Tests for install.sh — the one-time wiring, and `--from`, the sync a plugin update
# cannot do for itself. Every case is a project state from 2026-10-12: four hooks at
# 0.22.0 under a 0.23.0 plugin, a pre-commit that never arrived, a linter's pre-commit
# that a blind copy would have destroyed.
# Run: ./install.test.sh [<hooks/git dir under test>]   (no args, no network; throwaway repos)
set -uo pipefail
H="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../test-lib.sh" || exit 2

HOOKS='pre-merge-commit post-merge commit-msg pre-rebase reference-transaction pre-commit pre-push'
# What else install.sh puts beside them (#111): the chain file six of them source, and
# the pass-throughs for names flight-rules has no check for.
CHAIN=flight-rules-chain.sh
PASSTHRU='applypatch-msg pre-applypatch post-applypatch prepare-commit-msg post-commit post-checkout post-rewrite pre-auto-gc'
# And the secret scan over a range of commits (#114): no hook, no gate needs it.
RANGE_SCAN=secret-scan-range.sh
FILES="$HOOKS $CHAIN $PASSTHRU install.sh $RANGE_SCAN"

# A "plugin" directory laid out as the cache has it: <root>/hooks/git/* and
# <root>/.claude-plugin/plugin.json, so install.sh can name the version it syncs from.
mkplugin() {
  local t; t=$(tmpd)
  mkdir -p "$t/hooks/git" "$t/.claude-plugin"
  for h in $FILES; do cp "$H/$h" "$t/hooks/git/$h" || die "could not copy $h into the fake plugin"; done
  printf '{ "name": "flight-rules", "version": "9.9.9" }\n' > "$t/.claude-plugin/plugin.json"
  printf '%s' "$t"
}
# A project with the hooks installed, and a HOME whose plugin cache holds one older
# release, 0.0.1, so a copy can be provably stale. The older release is the current
# file plus a trailing comment: differs from current, identical to nothing else.
mkrepo() {
  local d; d=$(tmpd)
  git -C "$d" init -q -b main || die "git init failed in $d"
  git -C "$d" config user.email t@t.t; git -C "$d" config user.name t
  mkdir -p "$d/.flight-rules/hooks" "$d/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git"
  for h in $FILES; do
    cp "$H/$h" "$d/.flight-rules/hooks/$h" || die "could not copy $h into the fixture"
    { cat "$H/$h"; echo "# flight-rules 0.0.1"; } > "$d/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/$h"
  done
  chmod +x "$d"/.flight-rules/hooks/*
  git -C "$d" config core.hooksPath .flight-rules/hooks
  git -C "$d" config merge.ff false
  for h in $HOOKS $PASSTHRU; do [ -x "$d/.flight-rules/hooks/$h" ] || die "$h missing or not executable in the fixture"; done
  printf '%s' "$d"
}
# make_stale <repo> <hook>: the project's copy becomes the cached 0.0.1 one.
make_stale() { cp "$1/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/$2" "$1/.flight-rules/hooks/$2"; }
# make_adapted <repo> <hook>: the project's copy differs from every release.
make_adapted() { echo "# this project's own change" >> "$1/.flight-rules/hooks/$2"; }
# run <repo> <args…> → "<exit>\n<output>", with HOME at the fixture's fake home.
run() { local d="$1"; shift; local out rc; out=$(cd "$d" && HOME="$d/fakehome" bash "$@" 2>&1); rc=$?; printf '%s\n%s' "$rc" "$out"; }
rc()  { run "$@" | head -1; }
has() { local want="$1"; shift; run "$@" | tail -n +2 | grep -qF -- "$want"; echo $?; }
same() { cmp -s "$1" "$2" && echo same || echo differs; }
# sums <dir>: every file's checksum, dotfiles included — `cksum *` skipped them, and a
# leftover .h.sync.$$ temp file is one (#93 batch review, B6).
sums() { (cd "$1" && find . -type f -exec cksum {} + | sort); }

echo "Plain install still wires the hooks:"
D=$(mkrepo); git -C "$D" config --unset core.hooksPath; git -C "$D" config --unset merge.ff
say "$(rc "$D" .flight-rules/hooks/install.sh)" "0" "install.sh exits 0"
say "$(git -C "$D" config core.hooksPath)" ".flight-rules/hooks" "…sets core.hooksPath to .flight-rules/hooks, relative, when nothing is set"
say "$(git -C "$D" config merge.ff)" "false" "…and merge.ff=false"
rm -rf "$D"
# A hook committed without its executable bit is skipped by git without a word; the
# install sets the bit.
D=$(mkrepo); git -C "$D" config --unset core.hooksPath; chmod -x "$D/.flight-rules/hooks/pre-rebase"
say "$(rc "$D" .flight-rules/hooks/install.sh)" "0" "a hook without +x: install exits 0"
say "$([ -x "$D/.flight-rules/hooks/pre-rebase" ] && echo exec)" "exec" "…and makes it executable"
rm -rf "$D"

# Re-running install.sh on a project that keeps its hooks elsewhere re-pointed
# core.hooksPath at .flight-rules/hooks, where there was nothing, so git ran no hooks.
D=$(mkrepo); mv "$D/.flight-rules/hooks" "$D/.githooks"; git -C "$D" config core.hooksPath .githooks
say "$(rc "$D" .githooks/install.sh)" "0" "install.sh runs where core.hooksPath already points"
say "$(git -C "$D" config core.hooksPath)" ".githooks" "…and keeps that directory, as set"
say "$([ -d "$D/.flight-rules/hooks" ] && echo created || echo absent)" "absent" "…without creating .flight-rules/hooks"
rm -rf "$D"

echo "--from: a missing hook is copied in, executable:"
D=$(mkrepo); P=$(mkplugin); rm "$D/.flight-rules/hooks/pre-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'synced pre-commit (flight-rules 9.9.9)' <<<"$OUT")" "1" "says it synced pre-commit, naming the release"
say "$([ -x "$D/.flight-rules/hooks/pre-commit" ] && echo yes)" "yes" "pre-commit is there and executable"
say "$(same "$D/.flight-rules/hooks/pre-commit" "$P/hooks/git/pre-commit")" "same" "…and is the source's copy"
say "$(grep -c 'updated in .*commit them' <<<"$OUT")" "1" "…and the owner is told to commit the result"
rm -rf "$D" "$P"

echo "The range scan travels with the hooks, and nothing needs it (#114):"
m=$(eval "$(sed -n '/^hook_marker() {/,/^}/p' "$H/install.sh")"; hook_marker "$RANGE_SCAN") || m=""
say "$([ -n "$m" ] && grep -qF -- "$m" "$H/$RANGE_SCAN" && echo marked)" "marked" "$RANGE_SCAN: install.sh has a marker for it, and the shipped file carries it"
D=$(mkrepo); P=$(mkplugin); rm "$D/.flight-rules/hooks/$RANGE_SCAN"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")/$(grep -c "^   $RANGE_SCAN: missing$" <<<"$OUT")/$(ls "$D/.flight-rules/hooks" | grep -c "$RANGE_SCAN")" "3/1/0" "--check-only: behind (exit 3), named missing, nothing written"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(same "$D/.flight-rules/hooks/$RANGE_SCAN" "$P/hooks/git/$RANGE_SCAN")/$([ -x "$D/.flight-rules/hooks/$RANGE_SCAN" ] && echo x)" "0/same/x" "--stale-only: copied in when missing, executable"
make_stale "$D" "$RANGE_SCAN"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(same "$D/.flight-rules/hooks/$RANGE_SCAN" "$P/hooks/git/$RANGE_SCAN")" "0/same" "--stale-only: an older release's copy is updated"
make_adapted "$D" "$RANGE_SCAN"; echo '# flight-rules: adapted' >> "$D/.flight-rules/hooks/$RANGE_SCAN"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(grep -c "^   $RANGE_SCAN: adapted here" <<<"$OUT")/$(same "$D/.flight-rules/hooks/$RANGE_SCAN" "$P/hooks/git/$RANGE_SCAN")" "0/1/differs" "--stale-only: an adapted copy is left alone"
rm "$D/.flight-rules/hooks/$RANGE_SCAN"
say "$(rc "$D" .flight-rules/hooks/install.sh)" "0" "a plain install without it succeeds"
rm -rf "$D" "$P"

echo "The chain file and the pass-throughs travel with the hooks (#111):"
# Each has a marker row, so a project's file under its name can be told from flight-rules'.
for h in $CHAIN $PASSTHRU; do
  m=$(eval "$(sed -n '/^hook_marker() {/,/^}/p' "$H/install.sh")"; hook_marker "$h") || m=""
  say "$([ -n "$m" ] && grep -qF -- "$m" "$H/$h" && echo marked)" "marked" "$h: install.sh has a marker for it, and the shipped file carries it"
done
# A folder as 0.29.0 left it has none of the nine: the sync copies each in.
D=$(mkrepo); P=$(mkplugin); for h in $CHAIN $PASSTHRU; do rm "$D/.flight-rules/hooks/$h"; done
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")/$(grep -c ': missing$' <<<"$OUT")/$(ls "$D/.flight-rules/hooks" | grep -c "$CHAIN")" "3/9/0" "--check-only: behind (exit 3), the nine named missing, nothing written"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "--stale-only: exit 0"
n=0; for h in $CHAIN $PASSTHRU; do [ "$(same "$D/.flight-rules/hooks/$h" "$P/hooks/git/$h")" = same ] && n=$((n+1)); done
say "$n/$(grep -c '^   synced ' <<<"$OUT")" "9/9" "…the nine copied in, each said"
say "$(for h in $PASSTHRU; do [ -x "$D/.flight-rules/hooks/$h" ] || echo "$h"; done)" "" "…the pass-throughs executable"
# New files are not in `git diff`: the closing line names them and gives `git add`, so a
# `commit -a` does not leave the chain file out of every other clone (#111 review, V1).
say "$(grep -c "^   9 file(s) updated in .*, new: $CHAIN $PASSTHRU — commit them all" <<<"$OUT")/$(grep -cxF "   git add -- ':(top,literal).flight-rules/hooks'" <<<"$OUT")" "1/1" "…the closing line names the nine new files, and the git add that commits them"
# Pasted from a subfolder, as printed, it stages the nine: the bare folder name failed
# there (fix review run 2, W8).
mkdir -p "$D/sub"; ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')
(cd "$D/sub" && eval "$ADD") >/dev/null 2>&1; RC=$?
say "$RC/$(git -C "$D" diff --cached --name-only | grep -c "$CHAIN\|post-checkout")" "0/2" "…and, pasted from a subfolder, stages them"
rm -rf "$D" "$P"
# The full install, the upgrade the README gives, leaves a project's own hook under a
# pass-through's name alone, as the sync does: 0.29.0 told adopters to put it there, and
# moved aside to .orig it stopped running where the key is unset (#111 review, V2).
D=$(mkrepo); P=$(mkplugin); printf '#!/bin/sh\necho ours\n' > "$D/.flight-rules/hooks/post-checkout"; OWN=$(cksum < "$D/.flight-rules/hooks/post-checkout")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(cksum < "$D/.flight-rules/hooks/post-checkout")/$(ls "$D/.flight-rules/hooks" | grep -c 'post-checkout.orig')" "0/$OWN/0" "full install, the project's own post-checkout in flight-rules' folder: exit 0, left as it was, nothing moved aside"
say "$(grep -cxF "   post-checkout: not flight-rules' — your project's own, which git runs from here; left alone" <<<"$OUT")" "1" "…and said so, as the sync says it"
rm -rf "$D" "$P"
# Left as it was, its mode too: one turned off on purpose was made executable, and ran
# again (fix review run 2, W2).
D=$(mkrepo); P=$(mkplugin); printf '#!/bin/sh\necho ours\n' > "$D/.flight-rules/hooks/post-commit"; chmod 644 "$D/.flight-rules/hooks/post-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$([ -x "$D/.flight-rules/hooks/post-commit" ] && echo executable || echo off)/$([ -x "$D/.flight-rules/hooks/post-checkout" ] && echo x)" "0/off/x" "full install, the project's own post-commit turned off (not executable): left off; flight-rules' pass-throughs executable"
rm -rf "$D" "$P"
# Outside a work tree there is nothing to install into: a hook manager's setup script
# runs this in a Docker build without .git, and exit 128 failed the build (#111 review, V6).
X=$(tmpd); OUT=$(cd "$X" && GIT_CEILING_DIRECTORIES="$X" bash "$H/install.sh" 2>&1); RC=$?
say "$RC/$OUT" "0/flight-rules: not inside a git repository — nothing installed" "outside a git repository: exit 0, one line"
OUT=$(cd "$X" && GIT_CEILING_DIRECTORIES="$X" bash "$H/install.sh" --conf 2>&1); RC=$?
say "$RC/$OUT" "0/flight-rules: not inside a git repository — nothing installed" "…--conf the same, not a message about hooks"
rm -rf "$X"
# A repository with no work tree is not "outside a repository", and git reads it: the
# message said "git could not read this repository" (0.30.0 pre-review). Exit 1, saying
# there is no work tree, with git's words.
X=$(tmpd); git init -q --bare "$X/b.git" && git init -q "$X/w" || die "could not build the bare and .git fixtures"
for at in b.git w/.git; do
  OUT=$(cd "$X/$at" && bash "$H/install.sh" 2>&1); RC=$?
  say "$RC/$(head -1 <<<"$OUT")/$(grep -c '^   fatal: this operation must be run in a work tree$' <<<"$OUT")/$(tail -1 <<<"$OUT")" \
    "1/❌ this repository has no work tree to install into (a bare repository, or a folder inside .git), so nothing was installed — git says:/1/   Run it from a checkout of the repository." \
    "run in $at: exit 1, saying there is no work tree, with git's message and where to run it"
done
rm -rf "$X"
# A repository git refuses as of dubious ownership (a mounted one's usual state): git's
# own words and its safe.directory line, as a warning, exit 0 — install is no check, and
# doctor, run there, fails with a ❌ (owner, 2026-11-26, X3). Read as "no repository" it said so
# falsely (fix review run 2, W1). No system or global config either: GitHub's Ubuntu
# runner trusts every folder in its system one (safe.directory=*), its macOS runner in
# its global one, and git refused nothing (CI, 2026-12-06).
D=$(mkrepo); git -C "$D" config --unset core.hooksPath
OUT=$(cd "$D" && HOME="$D/fakehome" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TEST_ASSUME_DIFFERENT_OWNER=1 bash .flight-rules/hooks/install.sh 2>&1); RC=$?
say "$RC/$(grep -c "^⚠️ git refuses this repository, so no git hooks were installed" <<<"$OUT")/$(grep -c 'dubious ownership' <<<"$OUT")/$(grep -c 'safe.directory' <<<"$OUT")" "0/1/1/1" "a repository git refuses as dubious: exit 0, a ⚠️ with git's own message and its safe.directory line"
say "$(git -C "$D" config --local core.hooksPath)" "" "…and nothing installed"
rm -rf "$D"
# Without git there is nothing to install for, as in a Docker image with none: one line,
# exit 0, as run 1 made it (fix review run 3, X2).
X=$(tmpd); mkdir -p "$X/bin"
OUT=$(cd "$X" && PATH="$X/bin" "$BASH" "$H/install.sh" 2>&1); RC=$?
say "$RC/$OUT" "0/flight-rules: git is not installed — nothing installed" "git not installed: exit 0, one line"
rm -rf "$X"
# The path is git's stdout alone: a warning git prints on success (an old config key, an
# exported GIT_TRACE) went into it, and the hooks into a junk folder, exit 0, no gate
# (fix review run 3, X1).
for how in fsync trace; do
  D=$(mkrepo); P=$(mkplugin); rm -rf "$D/.flight-rules/hooks"; git -C "$D" config --unset core.hooksPath
  case $how in
    fsync) printf '[core]\n\tfsyncObjectFiles = true\n' >> "$D/fakehome/.gitconfig"; OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$? ;;
    trace) OUT=$(cd "$D" && HOME="$D/fakehome" GIT_TRACE=1 bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$? ;;
  esac
  say "$RC/$(same "$D/.flight-rules/hooks/pre-commit" "$P/hooks/git/pre-commit")/$(git -C "$D" config core.hooksPath)/$(ls -A "$D" | grep -c 'warning\|trace\|git\.c')" "0/same/.flight-rules/hooks/0" "git warning on stderr ($how): exit 0, the hooks in .flight-rules/hooks, core.hooksPath on it, no folder named after git's warning"
  rm -rf "$D" "$P"
done
# A custom folder that lost pre-merge-commit is still flight-rules' by its other hooks:
# the sync puts the merge gate back, as 0.29.0's did (#111 review, V7).
D=$(mkrepo); P=$(mkplugin); mv "$D/.flight-rules/hooks" "$D/tools-hk"; git -C "$D" config core.hooksPath tools-hk; rm "$D/tools-hk/pre-merge-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(same "$D/tools-hk/pre-merge-commit" "$P/hooks/git/pre-merge-commit")/$([ -d "$D/.flight-rules/hooks" ] && echo second-set)" "0/same/" "a custom folder missing pre-merge-commit: the sync copies it back in, and builds no second set"
rm -rf "$D" "$P"
# A hook with the prologue fails without the chain file, so a run that cannot put it in
# place writes nothing (V2): neither a file of that name that is not flight-rules', nor
# one it cannot read. The stale commit-msg beside it is not updated either.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg
printf '#!/bin/sh\n# our own script\n' > "$D/.flight-rules/hooks/$CHAIN"; BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "--stale-only, a $CHAIN that is not flight-rules': exit 1"
say "$(grep -c "$CHAIN: not flight-rules'" <<<"$OUT")/$(grep -c 'Nothing was written' <<<"$OUT")" "1/1" "…named, and said to have written nothing"
say "$(grep -cE "^   mv -n .*/$CHAIN .*/$CHAIN\.orig$" <<<"$OUT")" "1" "…with the line that sets it aside"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and nothing written, the stale commit-msg included"
rm -rf "$D" "$P"
# With a .orig there already, the line names the next free one: `mv -n` onto a taken
# name did nothing, and the rerun refused again (#97 review G7; #111 review, V10).
D=$(mkrepo); P=$(mkplugin); printf '#!/bin/sh\n# our own script\n' > "$D/.flight-rules/hooks/$CHAIN"; echo old > "$D/.flight-rules/hooks/$CHAIN.orig"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
CMD=$(grep -E '^   mv -n ' <<<"$OUT" | sed 's/^   //')
say "$(grep -cE "/$CHAIN\.orig\.1$" <<<"$CMD")" "1" "a $CHAIN.orig already there: the line names $CHAIN.orig.1"
(cd "$D" && eval "$CMD"); OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(same "$D/.flight-rules/hooks/$CHAIN" "$P/hooks/git/$CHAIN")/$(cat "$D/.flight-rules/hooks/$CHAIN.orig")" "0/same/old" "…run as printed, the rerun puts flight-rules' in place, the earlier .orig untouched"
rm -rf "$D" "$P"
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg; BEFORE=$(sums "$D/.flight-rules/hooks"); chmod 000 "$D/.flight-rules/hooks/$CHAIN"
if [ -r "$D/.flight-rules/hooks/$CHAIN" ]; then
    echo "  ⏭️  an unreadable $CHAIN: skipped — running as root, a mode-000 file is readable"
else
    OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only); chmod 644 "$D/.flight-rules/hooks/$CHAIN"
    say "$(head -1 <<<"$OUT")/$(grep -c "$CHAIN: unreadable" <<<"$OUT")/$(grep -c 'Nothing was written' <<<"$OUT")" "1/1/1" "--stale-only, an unreadable $CHAIN: exit 1, named, nothing written"
    say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and nothing written"
fi
chmod 644 "$D/.flight-rules/hooks/$CHAIN"; rm -rf "$D" "$P"
# A project's own post-checkout where a pass-through goes: git runs it from here already.
D=$(mkrepo); P=$(mkplugin); printf '#!/bin/sh\necho ours\n' > "$D/.flight-rules/hooks/post-checkout"; OWN=$(cksum < "$D/.flight-rules/hooks/post-checkout")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(cksum < "$D/.flight-rules/hooks/post-checkout")" "0/$OWN" "--stale-only, the project's own post-checkout in flight-rules' folder: exit 0, left as it was"
say "$(grep -cxF "   post-checkout: not flight-rules' — your project's own, which git runs from here; left alone" <<<"$OUT")" "1" "…and said so"
rm -rf "$D" "$P"

echo "--from --stale-only: provably stale replaced, adapted left alone, current untouched:"
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg; make_adapted "$D" post-merge
ADAPTED=$(cat "$D/.flight-rules/hooks/post-merge")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'commit-msg: the flight-rules 0.0.1 copy' <<<"$OUT")" "1" "names the release the stale copy came from"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "the stale commit-msg is now the source's"
say "$([ "$(cat "$D/.flight-rules/hooks/post-merge")" = "$ADAPTED" ] && echo kept)" "kept" "the adapted post-merge is untouched"
say "$(grep -c 'post-merge: differs from every flight-rules release' <<<"$OUT")" "1" "…and named as left alone"
say "$(grep -c 'synced pre-rebase' <<<"$OUT")" "0" "a current hook is not reported synced"
say "$(grep -c 'synced commit-msg' <<<"$OUT")" "1" "(the stale one is, on the same run)"
say "$(grep -c '1 hook(s) left as they were' <<<"$OUT")" "1" "the summary counts what was left"
rm -rf "$D" "$P"

echo "A hook unchanged across releases is reported as the newest one it matches:"
# Compared numerically, so 0.0.10 beats 0.0.9 — a lexical sort would say 0.0.9.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg
for v in 0.0.9 0.0.10; do mkdir -p "$D/fakehome/.claude/plugins/cache/mp/flight-rules/$v/hooks/git"
  cp "$D/.flight-rules/hooks/commit-msg" "$D/fakehome/.claude/plugins/cache/mp/flight-rules/$v/hooks/git/"; done
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'commit-msg: the flight-rules 0.0.10 copy' <<<"$OUT")" "1" "names 0.0.10, the newest of 0.0.1, 0.0.9 and 0.0.10"
rm -rf "$D" "$P"

echo "--from without --stale-only: an adapted hook is replaced too:"
D=$(mkrepo); P=$(mkplugin); make_adapted "$D" post-merge
say "$(rc "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")" "0" "exit 0"
say "$(same "$D/.flight-rules/hooks/post-merge" "$P/hooks/git/post-merge")" "same" "post-merge is the source's copy"
rm -rf "$D" "$P"

echo "A project's own pre-commit: the sync leaves it alone, a full install replaces it and says so (owner, 2026-11-25, D4 of #111):"
# AppliHawk's shape with a linter. From #97 on a full install refused it; with the
# project's hooks run from a folder of their own, it is replaced, named, with that route.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg
printf '#!/bin/sh\nnpx lint-staged\n' > "$D/.flight-rules/hooks/pre-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "--stale-only exits 0"
say "$(grep -c 'lint-staged' "$D/.flight-rules/hooks/pre-commit")" "1" "…the project's pre-commit is still there"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…and the stale commit-msg IS updated"
make_stale "$D" commit-msg
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a full install exits 0"
say "$(grep -c "^   pre-commit: replaced — it had no 'PRIVATE KEY' in it, so it was not flight-rules'. It is kept beside it as pre-commit.orig, which git does not run. If it was your project's own, this runs it after flight-rules' check, in every clone once committed:" <<<"$OUT")" "1" "…names the pre-commit it replaced, and why"
# The .local route every clone gets, as a command to paste, not a placeholder (#111 review, V13).
MVL=$(grep -A1 "^   pre-commit: replaced" <<<"$OUT" | sed -n 2p | sed 's/^     //')
say "$MVL" "mv -n $D/.flight-rules/hooks/pre-commit.orig $D/.flight-rules/hooks/pre-commit.local" "…with the mv to pre-commit.local, -n"
say "$(same "$D/.flight-rules/hooks/pre-commit" "$P/hooks/git/pre-commit")$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "samesame" "…both pre-commit and the stale commit-msg are the source's"
say "$(grep -c 'synced pre-commit' <<<"$OUT")" "0" "…the replaced one not called synced"
# Moved aside, not overwritten: never committed, it had no other copy (D4 of #111).
say "$(grep -c 'lint-staged' "$D/.flight-rules/hooks/pre-commit.orig" 2>/dev/null)$(grep -c 'It is kept beside it as pre-commit.orig, which git does not run' <<<"$OUT")" "11" "…and keeps the project's file as pre-commit.orig, saying so"
say "$(sed -n '/:$/,$p' <<<"$OUT" | grep -c '^     pre-commit\.orig$')" "0" "…which is not listed as a hook git runs"
ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //'); (cd "$D" && eval "$ADD") >/dev/null 2>&1
say "$(git -C "$D" diff --cached --name-only | grep -c 'pre-commit.orig')/$(git -C "$D" diff --cached --name-only | grep -c 'hooks/pre-commit$')" "0/1" "…and the printed git add stages the replaced pre-commit, not the .orig set aside (fix review run 2, W8)"
git -C "$D" reset -q
# A pre-push.local there already: no mv that would overwrite it, a merge by hand (fix
# review run 2, W6).
D3=$(mkrepo); printf '#!/bin/sh\nexit 0\n' > "$D3/.flight-rules/hooks/pre-push"; printf '#!/bin/sh\necho mine\n' > "$D3/.flight-rules/hooks/pre-push.local"; L=$(cksum < "$D3/.flight-rules/hooks/pre-push.local")
OUT3=$(run "$D3" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(grep -c "pre-push.local is there already, .* merge it into pre-push.local by hand" <<<"$OUT3")/$(grep -cE '^ +mv ' <<<"$OUT3")/$(cksum < "$D3/.flight-rules/hooks/pre-push.local")" "1/0/$L" "…a pre-push.local there already: a merge by hand, no mv, the .local untouched"
rm -rf "$D3"
# Said by kind (#111 review, V12): a chained hook gets the folder route; one that chains
# nothing is not promised a chain.
D2=$(mkrepo); printf '#!/bin/sh\nexit 0\n' > "$D2/.flight-rules/hooks/commit-msg"; printf '#!/bin/sh\nexit 0\n' > "$D2/.flight-rules/hooks/reference-transaction"
OUT2=$(run "$D2" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(grep -c "^   commit-msg: replaced — .* move it to a folder of its own as commit-msg and name that folder in each clone" <<<"$OUT2")$(grep -cxF '     git config flight-rules.projectHooks <that folder>' <<<"$OUT2")" "11" "…a project's own commit-msg: replaced, with the setting that runs it from a folder of its own, per clone"
say "$(grep -c "^   reference-transaction: replaced — .* which nothing runs: flight-rules' reference-transaction runs no project hook\.$" <<<"$OUT2")" "1" "…a project's own reference-transaction: replaced, and not promised a chain"
rm -rf "$D2"
# Again, over a second file of its own: the first .orig stays, the second takes the next name.
make_stale "$D" commit-msg; printf '#!/bin/sh\nnpx eslint .\n' > "$D/.flight-rules/hooks/pre-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")$(grep -c 'lint-staged' "$D/.flight-rules/hooks/pre-commit.orig")$(grep -c 'eslint' "$D/.flight-rules/hooks/pre-commit.orig.1" 2>/dev/null)" "011" "a second full install over another file of its own: the first .orig kept, the new one pre-commit.orig.1"
say "$(grep -c 'It is kept beside it as pre-commit.orig.1,' <<<"$OUT")$(same "$D/.flight-rules/hooks/pre-commit" "$P/hooks/git/pre-commit")" "1same" "…named, and pre-commit is the source's"
rm -rf "$D" "$P"

# A printed mv is pasted, so its paths are quoted for the shell. In '…' a path holding a
# quote and `$(…)` ran that command when pasted (0.26.0 fix review, W1). Since #97's
# refusal went, the sync's line for a chain file that is not flight-rules' is the one.
# Each hostile name sits in a directory of its own: under the shared temp directory, two
# runs at once moved one fixture inside the other and failed for no fault (test sweep).
D0=$(mkrepo); P=$(mkplugin); D="$(tmpd)/p '\$(touch pwned)' q"; mv "$D0" "$D" || die "could not rename the fixture"
printf '#!/bin/sh\n# ours\n' > "$D/.flight-rules/hooks/flight-rules-chain.sh"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
CMD=$(grep -E '^[[:space:]]+mv -n ' <<<"$OUT" | sed 's/^[[:space:]]*//')
say "$(printf '%s\n' "$CMD" | grep -c .)" "1" "a chain file not flight-rules', in a path holding a quote and \$(…): the mv is a line of its own"
S=$(tmpd)
(cd "$S" && bash -c "$CMD") >/dev/null 2>&1; PRC=$?
say "$PRC" "0" "…which, pasted, exits 0"
say "$(grep -c '# ours' "$D/.flight-rules/hooks/flight-rules-chain.sh.orig" 2>/dev/null)" "1" "…moves it to flight-rules-chain.sh.orig"
say "$(ls "$S" | wc -l | tr -d ' ')" "0" "…and runs nothing the path spells out"
rm -rf "$(dirname "$D")" "$P" "$S"
# …and a path with a non-ASCII letter and a quote, under a UTF-8 locale. printf %q in
# macOS bash 3.2 split the ß and left a raw byte: the line on screen was not UTF-8 and
# named another path (fix review, 2026-10-24). shq keeps the bytes, in '…'.
U8=$(utf8_locale)
D0=$(mkrepo); P=$(mkplugin); D="$(tmpd)/Straße it's"; mv "$D0" "$D" || die "could not rename the fixture"
printf '#!/bin/sh\n# ours\n' > "$D/.flight-rules/hooks/flight-rules-chain.sh"
OUT=$(LC_ALL=$U8 run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
CMD=$(grep -E '^[[:space:]]+mv -n ' <<<"$OUT" | sed 's/^[[:space:]]*//')
say "$(printf '%s\n' "$CMD" | grep -c .)" "1" "a path with ß and a quote: the mv is a line of its own"
say "$(printf '%s' "$CMD" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1 && echo utf8)" "utf8" "…in valid UTF-8"
S=$(tmpd)
(cd "$S" && LC_ALL=$U8 bash -c "$CMD") >/dev/null 2>&1; PRC=$?
say "$PRC" "0" "…which, pasted, exits 0"
say "$(grep -c '# ours' "$D/.flight-rules/hooks/flight-rules-chain.sh.orig" 2>/dev/null)" "1" "…and moves the file at that exact path"
rm -rf "$(dirname "$D")" "$P" "$S"

echo "Any hook that is not flight-rules' is named as a full install replaces it (#97, then D4 of #111):"
# Only pre-commit was checked, and a project's own commit-msg or post-merge was replaced
# without a word (#97). It is still replaced, and now always named.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" reference-transaction
printf '#!/bin/sh\nnpx commitlint --edit "$1"\n' > "$D/.flight-rules/hooks/commit-msg"
printf '#!/bin/sh\nnpm install\n' > "$D/.flight-rules/hooks/post-merge"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a project's own commit-msg and post-merge: exit 0"
say "$(grep -c "^   commit-msg: replaced — it had no 'pre-merge-check' in it" <<<"$OUT")" "1" "…commit-msg named, with the marker it lacked"
say "$(grep -c "^   post-merge: replaced — it had no 'post-merge-note' in it" <<<"$OUT")" "1" "…post-merge named too"
say "$(grep -c 'synced reference-transaction' <<<"$OUT")" "1" "…the stale reference-transaction synced on the same run"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")$(same "$D/.flight-rules/hooks/post-merge" "$P/hooks/git/post-merge")$(same "$D/.flight-rules/hooks/reference-transaction" "$P/hooks/git/reference-transaction")" "samesamesame" "…every one then the source's"
say "$(grep -c commitlint "$D/.flight-rules/hooks/commit-msg.orig" 2>/dev/null)$(grep -c 'npm install' "$D/.flight-rules/hooks/post-merge.orig" 2>/dev/null)$(ls "$D/.flight-rules/hooks" | grep -c '^reference-transaction\.orig')" "110" "…the two not flight-rules' kept as .orig, the stale release copy not"
rm -rf "$D" "$P"
# The project's own install.sh is left alone and said so, as --stale-only leaves it:
# nothing runs it, so it is not worth refusing every full install over.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg
printf '#!/bin/sh\n# our setup script\ngit config merge.ff false\n' > "$D/.flight-rules/hooks/install.sh"; OWN=$(cksum < "$D/.flight-rules/hooks/install.sh")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a project's own install.sh, full install: exit 0"
say "$(grep -c "install.sh: the project's own, not flight-rules' — left alone" <<<"$OUT")" "1" "…said to be left alone"
say "$(cksum < "$D/.flight-rules/hooks/install.sh")" "$OWN" "…and left as it was"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…while the stale hook is synced"
rm -rf "$D" "$P"
# A release older than its hook's marker is still flight-rules': 0.1.0's pre-merge-commit
# has no PR_ONLY. A copy identical to a cached release is replaced.
D=$(mkrepo); P=$(mkplugin)
OLD="$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/pre-merge-commit"
printf '#!/usr/bin/env bash\n# pre-merge-commit hook — the merge gate.\nexit 0\n' > "$OLD"; cp "$OLD" "$D/.flight-rules/hooks/pre-merge-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a cached release's copy with no marker: exit 0"
say "$(same "$D/.flight-rules/hooks/pre-merge-commit" "$P/hooks/git/pre-merge-commit")" "same" "…replaced by the source's"
rm -rf "$D" "$P"
# Unreadable, a hook could not be checked: replaced, and said so, not called the project's.
D=$(mkrepo); P=$(mkplugin); make_adapted "$D" post-merge; chmod 000 "$D/.flight-rules/hooks/post-merge"
if [ -r "$D/.flight-rules/hooks/post-merge" ]; then
    echo "  ⏭️  an unreadable hook on the full install: skipped — running as root, a mode-000 file is readable"
else
    OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
    say "$(head -1 <<<"$OUT")" "0" "an unreadable hook, full install: exit 0"
    say "$(grep -c '^   post-merge: replaced — could not be read, so whose it was is not known' <<<"$OUT")" "1" "…said to be unreadable as it is replaced"
    say "$(same "$D/.flight-rules/hooks/post-merge" "$P/hooks/git/post-merge")" "same" "…and now the source's"
fi
chmod 644 "$D/.flight-rules/hooks/post-merge"; rm -rf "$D" "$P"

echo "install.sh updates itself when it is the file running:"
# The project's copy is what the CHANGELOG told people to run. bash reads a running
# script incrementally, so overwriting it in place is a hazard; the copy goes via mv.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" install.sh; make_stale "$D" commit-msg
OUT=$(run "$D" .flight-rules/hooks/install.sh --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(same "$D/.flight-rules/hooks/install.sh" "$P/hooks/git/install.sh")" "same" "install.sh is now the source's copy"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…and so is commit-msg, from the same run"
say "$([ -x "$D/.flight-rules/hooks/install.sh" ] && echo yes)" "yes" "…executable"
say "$(ls "$D/.flight-rules/hooks" | grep -c '\.sync\.')" "0" "no temporary file left behind"
rm -rf "$D" "$P"

echo "A sync never rewrites core.hooksPath, and a fresh install writes it relative:"
# From a worktree, install.sh resolved a relative core.hooksPath against the worktree
# and wrote it back absolute into the SHARED repo config; `git worktree remove` then
# left every checkout running no hooks (review, 2026-10-12). This repo's own workflow
# is a worktree per change, so the shape is the default one, not a corner.
D=$(mkrepo); P=$(mkplugin); git -C "$D" config core.hooksPath .flight-rules/hooks
echo base > "$D/f"; git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: base" --no-verify || die "could not commit the worktree fixture"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt || die "could not add the worktree"
make_stale "$D/.flight-rules/worktrees/wt" commit-msg 2>/dev/null || cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "sync from a worktree exits 0"
say "$(git -C "$D" config --local core.hooksPath)" ".flight-rules/hooks" "…and core.hooksPath is still the relative value"
say "$(same "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…the worktree's copy was updated"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$H/commit-msg")" "same" "…the main checkout's copy was not touched"
git -C "$D" worktree remove --force "$D/.flight-rules/worktrees/wt"
say "$(cd "$D" && git config --local core.hooksPath)" ".flight-rules/hooks" "…and after the worktree is removed the path still resolves here"
rm -rf "$D" "$P"

echo "Only a LOCAL core.hooksPath inside the repo is synced:"
# A global core.hooksPath (~/.githooks) satisfied `git config core.hooksPath`, so an
# unattended sync wrote seven files into a directory outside every repo and pointed
# this one at it (review, 2026-10-12).
D=$(mkrepo); P=$(mkplugin); git -C "$D" config --unset core.hooksPath
mkdir -p "$D/fakehome/githooks"; printf '[core]\n\thooksPath = %s\n' "$D/fakehome/githooks" > "$D/fakehome/.gitconfig"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "global hooksPath only: --stale-only refuses"
say "$(grep -c 'no local core.hooksPath' <<<"$OUT")" "1" "…saying nothing is installed here"
say "$(ls "$D/fakehome/githooks" | wc -l | tr -d ' ')" "0" "…and writes nothing into the global directory"
say "$(git -C "$D" config --local core.hooksPath 2>/dev/null)" "" "…nor a local core.hooksPath"
rm -rf "$D" "$P"
D=$(mkrepo); P=$(mkplugin); OUT_DIR=$(tmpd); cp "$D"/.flight-rules/hooks/* "$OUT_DIR/"; git -C "$D" config core.hooksPath "$OUT_DIR"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "a local hooksPath outside the repo: --stale-only refuses"
say "$(grep -c 'outside this repository' <<<"$OUT")" "1" "…and says so"
rm -rf "$D" "$P" "$OUT_DIR"
# A local core.hooksPath of ~/… is a path git expands. Read raw, it was joined to the
# repo root: --stale-only said the directory did not exist, and an install created a
# literal "~" directory in the repo and wrote the hooks there. (The fixture's HOME is
# inside the repo, so ~/hk counts as inside it here.)
# commit-msg is removed first, so only an install into the expanded directory puts it back.
D=$(mkrepo); P=$(mkplugin); mkdir -p "$D/fakehome/hk"; cp "$D"/.flight-rules/hooks/* "$D/fakehome/hk/"; git -C "$D" config core.hooksPath '~/hk'
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "a local hooksPath of ~/hk: --stale-only syncs"
say "$(grep -c 'does not exist' <<<"$OUT")" "0" "…without calling the directory missing"
rm "$D/fakehome/hk/commit-msg"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "…an install exits 0"
say "$([ -e "$D/~" ] && echo made || echo none)" "none" "…and makes no literal ~ directory in the repo"
say "$(same "$D/fakehome/hk/commit-msg" "$P/hooks/git/commit-msg")" "same" "…it installs into the expanded directory"
rm -rf "$D" "$P"
# `/` is outside every repository. Stripped of its slash it resolved to the current
# directory, inside the repo, and the sync went ahead (round 4, W6). --check-only, so a
# break here compares rather than writes into /.
D=$(mkrepo); P=$(mkplugin); git -C "$D" config core.hooksPath /
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")" "1" "a local hooksPath of /: --stale-only refuses"
say "$(grep -c 'outside this repository' <<<"$OUT")" "1" "…as outside the repository"
rm -rf "$D" "$P"
# From a linked worktree, an absolute core.hooksPath into the MAIN checkout — the usual
# install, shared by every worktree — is inside the repository, just not this worktree.
# It is still not synced from here (the write would land in another checkout's working
# tree), but "outside this repository; sync it by hand" was wrong on both counts: a
# downstream project's worktree sessions never synced and were told so (#87, 2026-10-18).
D=$(mkrepo); P=$(mkplugin)
echo base > "$D/f"; git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: base" --no-verify || die "could not commit the worktree fixture"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"; make_stale "$D" commit-msg
BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "a worktree whose hooksPath is in the main checkout: --stale-only still refuses"
say "$(grep -c 'outside this repository' <<<"$OUT")" "0" "…without calling it outside the repository"
say "$(grep -cF "is in the main checkout, $D," <<<"$OUT")" "1" "…naming the main checkout"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and writes nothing there"
# The command is for THIS worktree's copy, committed on its branch and merged: `cd <main>
# && …` sent a worktree back to a main checkout on a protected branch, where the diff
# could not be committed (#99 review, 2026-10-21).
CMD=$(grep -E '^[[:space:]]+bash ' <<<"$OUT" | sed 's/^[[:space:]]*//')
say "$CMD" "$(printf 'bash %q --from %q --stale-only --this-checkout' "$P/hooks/git/install.sh" "$P/hooks/git")" "…printing the command for this worktree's copy, its paths shell-quoted"
say "$(grep -c 'cd ' <<<"$OUT")" "0" "…not one that sends it to the main checkout"
cp "$D/.flight-rules/hooks/commit-msg" "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg"
git -C "$D/.flight-rules/worktrees/wt" commit -qam "chore: the stale copy, committed" --no-verify || die "could not commit the worktree's stale copy"
PASTED=$(cd "$D/.flight-rules/worktrees/wt" && HOME="$D/fakehome" bash -c "$CMD" 2>&1); PRC=$?
say "$PRC" "0" "…which, pasted in the worktree, exits 0"
say "$(same "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…and syncs the worktree's stale copy"
say "$(grep -c '^   synced commit-msg' <<<"$PASTED")" "1" "…saying so"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…leaving the main checkout's copy as it was"
say "$(git -C "$D/.flight-rules/worktrees/wt" status --porcelain -- .flight-rules/hooks)" " M .flight-rules/hooks/commit-msg" "…a diff the worktree's branch can commit"
git -C "$D/.flight-rules/worktrees/wt" checkout -q -- .flight-rules/hooks
# --this-checkout without --stale-only replaces what differs too — doctor's "re-run
# without --stale-only to replace it". Run with no flag, that command wrote into the main
# checkout, on whatever branch it was (group A fix review, F1).
echo "# this project's own change" >> "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/post-merge"
git -C "$D/.flight-rules/worktrees/wt" commit -qam "chore: an adapted copy" --no-verify || die "could not commit the worktree's adapted copy"
MAINST=$(git -C "$D" status --porcelain -- .flight-rules/hooks 2>&1)
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --this-checkout)
say "$(head -1 <<<"$OUT")" "0" "--this-checkout without --stale-only, from the worktree: exits 0"
# The list names whose copy it is: under the core.hooksPath line naming the main
# checkout's, "Active hooks" read as that one (group A fix review round 2, F3; round 3, V4).
say "$(grep -c "This checkout's copy (git runs the main checkout's" <<<"$OUT")" "1" "…listing the hooks as this checkout's copy"
say "$(same "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/post-merge" "$P/hooks/git/post-merge")" "same" "…replaces the worktree's differing copy"
say "$(same "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…and its stale one"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…leaving the main checkout's copy as it was"
say "$(git -C "$D" status --porcelain -- .flight-rules/hooks 2>&1)" "$MAINST" "…and the main checkout's git status there unchanged"
say "$(git -C "$D" config --local core.hooksPath)" "$D/.flight-rules/hooks" "…and core.hooksPath unchanged"
git -C "$D/.flight-rules/worktrees/wt" reset -q --hard HEAD~1
say "$(rc "$D" "$P/hooks/git/install.sh" --this-checkout)" "1" "--this-checkout without --from is refused"
# The plain form, from that worktree, wrote into the main checkout — and README, the
# installer's header and /rules-sync all gave it (group A fix review round 2, D1).
WTBEFORE=$(sums "$D/.flight-rules/worktrees/wt/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "1" "plain --from, from a worktree whose hooks are in the main checkout: refused"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…writing nothing into the main checkout"
say "$(sums "$D/.flight-rules/worktrees/wt/.flight-rules/hooks")" "$WTBEFORE" "…nor into the worktree"
say "$(grep -E '^[[:space:]]+bash ' <<<"$OUT" | sed 's/^[[:space:]]*//')" \
    "$(printf 'bash %q --from %q --this-checkout' "$P/hooks/git/install.sh" "$P/hooks/git")" "…printing the --this-checkout form"
say "$(grep -c "main checkout's copy instead" <<<"$OUT")" "1" "…and the way to update the main checkout's copy"
# …and when that directory does not exist yet: it resolved to nothing, the refusal was
# skipped, and mkdir -p made it in the main checkout with the hooks in it (round 3, V2).
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks-new"
MAINST=$(git -C "$D" status --porcelain 2>&1)
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "1" "plain --from, from the worktree, the main checkout's hooks directory missing: refused"
say "$([ -e "$D/.flight-rules/hooks-new" ] && echo made || echo absent)" "absent" "…not making it there"
say "$(git -C "$D" status --porcelain 2>&1)" "$MAINST" "…and the main checkout's git status unchanged"
# Said as missing, by this refusal and no other exit 1, with the one route that works:
# --this-checkout stopped at "does not exist" too (round 4, W1, W7).
say "$(grep -c "is in the main checkout, .*, and does not exist — git runs no hooks" <<<"$OUT")" "1" "…saying it is missing there and git runs no hooks"
say "$(grep -E '^[[:space:]]+cd ' <<<"$OUT" | sed 's/^[[:space:]]*//')" \
    "$(printf 'cd %q && bash %q --from %q' "$D" "$P/hooks/git/install.sh" "$P/hooks/git")" "…printing the install to run in the main checkout"
say "$(grep -c -- '--this-checkout' <<<"$OUT")" "0" "…and not --this-checkout, which would stop at the same missing directory"
# …and when the path reaches it through a directory that does not exist: the part past
# the deepest existing directory was taken as written, so wt/missing/../../../hooks-dd
# passed for inside the worktree while it named the main checkout's .flight-rules (0.27.0 release
# review). The missing directory sits below wt/.flight-rules: below wt itself, the deepest existing
# directory is the worktree root, which is never "inside" it, and the case passed with
# the walk past it deleted (test sweep). So below a directory the worktree has: the
# move to .flight-rules/ left this path on a folder the worktree no longer has,
# and the case passed with the walk deleted again (0.29.0 mutation run, I08).
[ -d "$D/.flight-rules/worktrees/wt/.flight-rules" ] || die "the worktree has no .flight-rules: the case below tests nothing"
git -C "$D" config core.hooksPath "$D/.flight-rules/worktrees/wt/.flight-rules/missing/../../../../hooks-dd"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "1" "plain --from, a path into the main checkout through a missing directory's ..: refused"
say "$(grep -c 'is in the main checkout' <<<"$OUT")" "1" "…by the main-checkout refusal, not another exit 1"
say "$([ -e "$D/.flight-rules/hooks-dd" ] && echo made || echo absent)" "absent" "…not making it there"
say "$([ -e "$D/.flight-rules/worktrees/wt/.flight-rules/missing" ] && echo made || echo absent)" "absent" "…nor the missing directory in the worktree"
# …nor when the .. climbs back into a directory that exists and is a link into the
# main checkout: resolved by name alone, wt/missing/../lnk/x passed for inside the
# worktree, and the install wrote seven hooks into the main checkout (fix review).
ln -s "$D/.flight-rules" "$D/.flight-rules/worktrees/wt/lnk" || die "could not link the worktree to the main checkout's .flight-rules"
git -C "$D" config core.hooksPath "$D/.flight-rules/worktrees/wt/missing/../lnk/hooks-ln"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "1" "plain --from, a path through a missing directory's .. and a link into the main checkout: refused"
say "$(grep -c 'is in the main checkout' <<<"$OUT")" "1" "…by the main-checkout refusal, not another exit 1"
say "$([ -e "$D/.flight-rules/hooks-ln" ] && echo made || echo absent)" "absent" "…not making it there"
rm "$D/.flight-rules/worktrees/wt/lnk"
# …nor through a link and a .. in the part that exists: plain cd read lnk/.. by name,
# so wt/lnk/../hooks-x, lnk a link to the main checkout's worktrees directory, passed
# for inside the worktree, and the install wrote into the main checkout's .flight-rules (second
# fix review). Every cd that judges a path is cd -P now, as the kernel walks it.
ln -s "$D/.flight-rules/worktrees" "$D/.flight-rules/worktrees/wt/lnk" || die "could not link the worktree to the main checkout's worktrees"
git -C "$D" config core.hooksPath "$D/.flight-rules/worktrees/wt/lnk/../hooks-x"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "1" "plain --from, a link and a .. in the existing part of the path: refused"
say "$(grep -c 'is in the main checkout' <<<"$OUT")" "1" "…by the main-checkout refusal"
say "$([ -e "$D/.flight-rules/hooks-x" ] && echo made || echo absent)" "absent" "…not making it there"
rm "$D/.flight-rules/worktrees/wt/lnk"
# …and the sync HOOK_SYNC=auto runs: wt/lnk/../.flight-rules/hooks, lnk a link to the main
# checkout's .flight-rules, named this worktree's own hooks by name and the main checkout's to the
# kernel, and --stale-only overwrote the main checkout's live commit-msg.
ln -s "$D/.flight-rules" "$D/.flight-rules/worktrees/wt/lnk" || die "could not link the worktree to the main checkout's .flight-rules"
[ -d "$D/.flight-rules/worktrees/wt/.flight-rules/hooks" ] || die "the worktree has no .flight-rules/hooks of its own: the case below tests nothing"
git -C "$D" config core.hooksPath "$D/.flight-rules/worktrees/wt/lnk/../.flight-rules/hooks"
make_stale "$D" commit-msg 2>/dev/null; MAINB=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "--stale-only, the same through the existing part: refused"
say "$(grep -cF "is in the main checkout, $D," <<<"$OUT")" "1" "…by the main-checkout refusal"
say "$(sums "$D/.flight-rules/hooks")" "$MAINB" "…leaving the main checkout's hooks as they were"
rm "$D/.flight-rules/worktrees/wt/lnk"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
# A link in the worktree to the main checkout's copy passed the redirect's -d, and the
# write went through it into the main checkout (group A fix review round 2, F0).
mv "$D/.flight-rules/worktrees/wt/.flight-rules/hooks" "$D/.flight-rules/worktrees/wt/.flight-rules/hooks.real"
ln -s "$D/.flight-rules/hooks" "$D/.flight-rules/worktrees/wt/.flight-rules/hooks"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --this-checkout)
say "$(head -1 <<<"$OUT")" "1" "--this-checkout, the worktree's hooks a link into the main checkout: refused"
say "$(grep -c 'outside it — not touched' <<<"$OUT")" "1" "…saying where it leads"
say "$(grep -c 'Replace the link with the committed directory' <<<"$OUT")" "1" "…and the way on (round 3, V5)"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and writing nothing through it"
# The way on is a line to paste, %q-quoted, and run as printed it works (round 4, W2).
CMD=$(grep -E '^[[:space:]]+rm ' <<<"$OUT" | sed 's/^[[:space:]]*//')
say "$CMD" "$(printf 'rm %q && git checkout -- %q' "$(cd "$D/.flight-rules/worktrees/wt" && pwd -P)/.flight-rules/hooks" ".flight-rules/hooks")" "…printed as a command of its own, its paths shell-quoted"
(cd "$D/.flight-rules/worktrees/wt" && eval "$CMD") >/dev/null 2>&1; RC=$?
say "$RC" "0" "…which, run as printed, exits 0"
say "$([ -d "$D/.flight-rules/worktrees/wt/.flight-rules/hooks" ] && [ ! -L "$D/.flight-rules/worktrees/wt/.flight-rules/hooks" ] && echo dir)" "dir" "…leaving the committed directory in place of the link"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and the main checkout's copy as it was"
# A path truly outside the repository, from the same worktree, keeps the old refusal.
O=$(tmpd); cp "$D"/.flight-rules/hooks/* "$O/"; git -C "$D" config core.hooksPath "$O"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "from a worktree, a hooksPath outside the repository: refused"
say "$(grep -c 'outside this repository' <<<"$OUT")" "1" "…as outside the repository"
say "$(grep -c 'main checkout' <<<"$OUT")" "0" "…not as the main checkout"
rm -rf "$D" "$P" "$O"
# --this-checkout where this worktree has no copy of the hooks directory (untracked in the
# main checkout): refused, not made here — without the refusal it wrote seven hooks there.
D=$(mkrepo); P=$(mkplugin); echo base > "$D/f"; git -C "$D" add f; git -C "$D" commit -qm "chore: base" --no-verify || die "could not commit the fixture"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --this-checkout)
say "$(head -1 <<<"$OUT")" "1" "--this-checkout, the hooks directory not in this worktree: refused"
say "$(grep -c '.flight-rules/hooks is not in this checkout — nothing here to update' <<<"$OUT")" "1" "…saying so"
say "$([ -e "$D/.flight-rules/worktrees/wt/.flight-rules/hooks" ] && echo made || echo absent)" "absent" "…and making nothing there"
rm -rf "$D" "$P"
# Compared first: when every copy in the main checkout is already current there is
# nothing to send anyone there for, and a worktree session said "could not update the
# git hooks" every day regardless (#93, 2026-10-21). Silent, exit 0; one stale or
# missing copy still gets the main-checkout command.
D=$(mkrepo); P=$(mkplugin)
echo base > "$D/f"; git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: base" --no-verify || die "could not commit the worktree fixture"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "a worktree whose hooksPath is in the main checkout, every copy current: exit 0"
say "$(tail -n +2 <<<"$OUT" | grep -c .)" "0" "…saying nothing"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and writing nothing there"
make_adapted "$D" post-merge; BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "…an adapted copy there is not stale: exit 0"
say "$(grep -c 'main checkout' <<<"$OUT")" "0" "…with no main-checkout command"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and nothing written"
make_stale "$D" install.sh; BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "…one stale copy there: exit 1"
say "$(grep -cF "is in the main checkout, $D," <<<"$OUT")" "1" "…with the main-checkout message"
say "$(grep -c 'install.sh: the flight-rules 0.0.1 copy — stale' <<<"$OUT")" "1" "…naming the stale copy, not as being updated"
say "$(grep -c 'updating' <<<"$OUT")" "0" "…and claiming no update"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and writing nothing there"
cp "$P/hooks/git/install.sh" "$D/.flight-rules/hooks/install.sh"; rm "$D/.flight-rules/hooks/pre-rebase"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "…one missing copy there: exit 1"
say "$(grep -cF "is in the main checkout, $D," <<<"$OUT")" "1" "…with the main-checkout message"
say "$(grep -c '^   pre-rebase: missing$' <<<"$OUT")" "1" "…naming the missing copy"
say "$([ -f "$D/.flight-rules/hooks/pre-rebase" ] && echo written || echo absent)" "absent" "…and nothing written"
# No install.sh there at all: nothing needs it (doctor does not name it), so it is no
# reason to send anyone to the main checkout — it was, every day (second review, C1).
cp "$P/hooks/git/pre-rebase" "$P/hooks/git/post-merge" "$D/.flight-rules/hooks/"; rm "$D/.flight-rules/hooks/install.sh"; BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "…no install.sh there, every hook current: exit 0"
say "$(tail -n +2 <<<"$OUT" | grep -c .)" "0" "…saying nothing"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and writing nothing there"
make_stale "$D" commit-msg
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "…no install.sh and a stale hook: exit 1, the hook still counts"
say "$(grep -c 'install.sh: missing' <<<"$OUT")" "0" "…without naming install.sh as missing"
rm -rf "$D" "$P"
# A project's own install.sh in the hooks directory — one that is not flight-rules' at
# all — is no stale copy: --stale-only said "differs from every release… add
# '# flight-rules: adapted'" about it whenever another hook synced, while doctor names
# no such file (second review, C4). Skipped without a word; flight-rules' own copy,
# edited, is still named ("The marker is a comment line of its own", below).
D=$(mkrepo); P=$(mkplugin)
printf '#!/bin/sh\n# our setup script\ngit config merge.ff false\n' > "$D/.flight-rules/hooks/install.sh"; make_stale "$D" commit-msg
OWN=$(cksum < "$D/.flight-rules/hooks/install.sh")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "a project's own install.sh beside a stale hook: exit 0"
say "$(grep -c '^   synced commit-msg' <<<"$OUT")" "1" "…the stale hook is synced"
say "$(grep -c 'install.sh' <<<"$OUT")" "0" "…and nothing is said about install.sh"
say "$(cksum < "$D/.flight-rules/hooks/install.sh")" "$OWN" "…which is left as it was"
cp "$P/hooks/git/install.sh" "$D/.flight-rules/hooks/install.sh"; make_adapted "$D" install.sh
# Unreadable: a check that could not run, said as such — not "differs… mark it adapted"
# (third review, E3), not the project's own. Root reads a mode-000 file, so the case
# would pass through the marker path without testing this (E7): skipped there.
chmod 000 "$D/.flight-rules/hooks/install.sh"
if [ -r "$D/.flight-rules/hooks/install.sh" ]; then
    chmod 644 "$D/.flight-rules/hooks/install.sh"
    echo "  ⏭️  an unreadable install.sh: skipped — running as root, a mode-000 file is readable"
else
    OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
    chmod 644 "$D/.flight-rules/hooks/install.sh"
    say "$(grep -c 'install.sh: unreadable — could not check it' <<<"$OUT")" "1" "an unreadable install.sh is said to be unreadable"
    say "$(grep -c 'install.sh: differs' <<<"$OUT")" "0" "…not named as differing"
fi
rm -rf "$D" "$P"
# A marker grep that errors on a readable file could not check it: said so, not
# "differs… mark it adapted" (fix review, F14). Reachable only by a race or an I/O
# error, so a grep on PATH fails it here.
D=$(mkrepo); P=$(mkplugin); make_adapted "$D" post-merge
SHIM=$(tmpd); REAL_GREP=$(command -v grep)
printf '#!/bin/sh\ncase "$*" in *"flight-rules: adapted"*) exit 2 ;; esac\nexec %s "$@"\n' "$REAL_GREP" > "$SHIM/grep"
chmod +x "$SHIM/grep"
OUT=$(PATH="$SHIM:$PATH" run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "a marker grep that errors: exit 0"
say "$(grep -c 'post-merge: could not be read (grep exited 2) — could not check it; left alone' <<<"$OUT")" "1" "…said as could not check"
say "$(grep -c 'post-merge: differs' <<<"$OUT")" "0" "…not as differing"
rm -rf "$D" "$P" "$SHIM"
# A missing install.sh in the checkout the sync writes to is not put back unattended,
# here any more than from a worktree (third review, E4; owner, 2026-10-21): doctor names
# it with the command. The full install still copies it.
D=$(mkrepo); P=$(mkplugin); rm -f "$D/.flight-rules/hooks/install.sh"; make_stale "$D" commit-msg
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "--stale-only, no install.sh, a stale hook: exit 0"
say "$(grep -c '^   synced commit-msg' <<<"$OUT")" "1" "…the stale hook is synced"
say "$([ -f "$D/.flight-rules/hooks/install.sh" ] && echo there || echo absent)" "absent" "…install.sh is not put back"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$([ -f "$D/.flight-rules/hooks/install.sh" ] && echo there || echo absent)" "there" "…while the full install restores it"
rm -rf "$D" "$P"
# --check-only (session-start on a protected branch, #99): the comparison, named, and
# nothing written — exit 3 when something is behind, 0 when current.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg; BEFORE=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")" "3" "--check-only, a stale hook: exit 3"
say "$(grep -c 'commit-msg: the flight-rules 0.0.1 copy — stale' <<<"$OUT")" "1" "…naming it"
say "$(sums "$D/.flight-rules/hooks")" "$BEFORE" "…and writing nothing"
rm -f "$D/.flight-rules/hooks/post-merge"
say "$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only | grep -c 'post-merge: missing')" "1" "…a missing hook is named too"
cp "$P/hooks/git/commit-msg" "$P/hooks/git/post-merge" "$D/.flight-rules/hooks/"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")" "0" "…every hook current: exit 0"
say "$(tail -n +2 <<<"$OUT" | grep -c .)" "0" "…saying nothing"
say "$(rc "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --check-only)" "1" "--check-only without --stale-only is refused"
rm -rf "$D" "$P"
# An exported MAIN in the caller's environment is not this script's. Read before it was
# set, it made a plain --from install a silent no-op and an update a false main-checkout
# refusal (#93 batch review, B1, 2026-10-21).
D=$(mkrepo); P=$(mkplugin); git -C "$D" config --unset core.hooksPath; git -C "$D" config --unset merge.ff
OUT=$(export MAIN=/x; run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "MAIN exported: a plain --from install exits 0"
say "$(git -C "$D" config core.hooksPath)" ".flight-rules/hooks" "…and sets core.hooksPath"
say "$(git -C "$D" config merge.ff)" "false" "…and merge.ff=false"
rm -rf "$D"
D=$(mkrepo); make_stale "$D" commit-msg
OUT=$(export MAIN=/x; run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "MAIN exported: --from over a stale copy exits 0"
say "$(grep -c '^   synced commit-msg' <<<"$OUT")" "1" "…and syncs it"
say "$(grep -c 'main checkout' <<<"$OUT")" "0" "…with no main-checkout refusal"
rm -rf "$D" "$P"
# The printed command is pasted, so a path is quoted for the shell. Wrapped in "…", a
# main checkout named with `$(…)` ran that command when pasted, and one with a `"`
# broke it (0.26.0 release review, P2). The command now names only the plugin's paths
# (#99 review), so the hostile name is the plugin directory's.
D=$(mkrepo); P0=$(mkplugin); P="$(tmpd)/p \$(touch pwned) q"; mv "$P0" "$P" || die "could not rename the plugin fixture"
echo base > "$D/f"; git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: base" --no-verify || die "could not commit the hostile-path fixture"
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"; make_stale "$D" commit-msg
cp "$D/.flight-rules/hooks/commit-msg" "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg"
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
CMD=$(grep -E '^[[:space:]]+bash ' <<<"$OUT" | sed 's/^[[:space:]]*//')
PASTED=$(cd "$D/.flight-rules/worktrees/wt" && HOME="$D/fakehome" bash -c "$CMD" 2>&1); PRC=$?
say "$PRC" "0" "a plugin whose path holds \$(…) and spaces: the pasted command exits 0"
say "$(same "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…syncs the stale copy"
say "$([ -e "$D/.flight-rules/worktrees/wt/pwned" ] && echo ran || echo not)" "not" "…and runs nothing the path spells out"
rm -rf "$D" "$(dirname "$P")"
D=$(mkrepo); P=$(mkplugin); git -C "$D" config core.hooksPath gone-hooks
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "1" "a hooksPath that does not exist: --stale-only refuses rather than re-pointing"
say "$(git -C "$D" config --local core.hooksPath)" "gone-hooks" "…and leaves the path alone"
rm -rf "$D" "$P"

echo "A copy that fails is an exit, not a 'synced' line:"
# `cp … && mv …` is exempt from set -e: a read-only hooks directory printed "Permission
# denied" and then "synced commit-msg", exit 0, with the file unchanged (review,
# 2026-10-12). session-start would have told the assistant the hooks were updated.
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg; chmod 555 "$D/.flight-rules/hooks"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only); chmod 755 "$D/.flight-rules/hooks"
say "$(head -1 <<<"$OUT")" "1" "exit 1 when the directory cannot be written"
say "$(grep -c 'could not write commit-msg' <<<"$OUT")" "1" "…naming the hook"
say "$(grep -c 'synced' <<<"$OUT")" "0" "…and claiming no sync"
say "$(ls -a "$D/.flight-rules/hooks" | grep -c '\.sync\.')" "0" "…with no temporary file left behind"
rm -rf "$D" "$P"

echo "A non-numeric cache directory is never named the newest release:"
D=$(mkrepo); P=$(mkplugin); make_stale "$D" commit-msg
mkdir -p "$D/fakehome/.claude/plugins/cache/mp/flight-rules/7406167/hooks/git"
cp "$D/.flight-rules/hooks/commit-msg" "$D/fakehome/.claude/plugins/cache/mp/flight-rules/7406167/hooks/git/"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(grep -c 'commit-msg: the flight-rules 0.0.1 copy' <<<"$OUT")" "1" "0.0.1 is named, not the sha-named directory"
rm -rf "$D" "$P"

echo "A hook marked adapted is left alone and said so:"
D=$(mkrepo); P=$(mkplugin); echo "# flight-rules: adapted — this project's own change" >> "$D/.flight-rules/hooks/post-merge"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'post-merge: adapted here (marked' <<<"$OUT")" "1" "names it as adapted, not as unknown"
say "$(grep -c 'flight-rules: adapted' "$D/.flight-rules/hooks/post-merge")" "1" "…and it is untouched"
rm -rf "$D" "$P"

echo "The marker is a comment line of its own, not the phrase anywhere:"
# install.sh carries the phrase in its own text, so an edited copy was taken as
# "marked by" nobody and never updated (release review, 2026-10-12).
D=$(mkrepo); P=$(mkplugin); echo "# local tweak" >> "$D/.flight-rules/hooks/install.sh"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'install.sh: adapted here' <<<"$OUT")" "0" "an edited install.sh is not taken as marked adapted"
say "$(grep -c 'install.sh: differs from every' <<<"$OUT")" "1" "…it is named as matching no release"
rm -rf "$D" "$P"

echo "A project's own pre-push (git-lfs installs one): the sync names pre-push.local, a full install replaces it (#144, D4 of #111):"
# The daily sync: marking it adapted would keep flight-rules' pre-push out for good, and
# a linter's pre-commit the same.
D=$(mkrepo); P=$(mkplugin)
printf '#!/bin/sh
git lfs pre-push "$@"
' > "$D/.flight-rules/hooks/pre-push"
printf '#!/bin/sh\nnpx lint-staged\n' > "$D/.flight-rules/hooks/pre-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")$(grep -c 'lfs' "$D/.flight-rules/hooks/pre-push")" "01" "--stale-only: exit 0, and it is not replaced"
say "$(grep -cxF "   pre-push: not flight-rules' pre-push — left alone. If it is your project's own, rename it pre-push.local (flight-rules' pre-push runs it after its own check) and run this again" <<<"$OUT")$(grep -c 'flight-rules: adapted' <<<"$OUT")" "10" "…naming the rename to pre-push.local, not the adapted mark"
say "$(grep -cxF "   pre-commit: not flight-rules' pre-commit — left alone. If it is your project's own, rename it pre-commit.local (flight-rules' pre-commit runs it after its own check) and run this again" <<<"$OUT")$(grep -c 'lint-staged' "$D/.flight-rules/hooks/pre-commit")" "11" "…and a linter's pre-commit: the rename to pre-commit.local, and it is not replaced"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")$(grep -c 'git lfs pre-push' "$D/.flight-rules/hooks/pre-push")" "00" "a full install: exit 0, and it is replaced"
say "$(grep -c "^   pre-push: replaced — it had no 'pre-push.local' in it" <<<"$OUT")" "1" "…naming it"
say "$(grep -c 'git lfs pre-push' "$D/.flight-rules/hooks/pre-push.orig" 2>/dev/null)" "1" "…and keeping it as pre-push.orig"
rm -rf "$D" "$P"

echo "The marker table is one table, and a slot with no row is never replaced unnamed (#97 review, G8, D12):"
DOC="$H/../flight-rules-doctor.sh"; [ -f "$DOC" ] || die "no flight-rules-doctor.sh beside $H"
for h in $FILES; do
  a=$(eval "$(sed -n '/^hook_marker() {/,/^}/p' "$H/install.sh")"; hook_marker "$h")
  b=$(eval "$(sed -n '/^hook_marker() {/,/^}/p' "$DOC")"; hook_marker "$h")
  say "$a" "$b" "$h: install.sh's marker ('$a') is doctor's"
done
# A slot added to HOOKS with no row: the empty pattern matched any file, and a project's
# own hook there was replaced without a word. Here a copy of install.sh that also syncs
# post-index-change: since D4 of #111 it is replaced, and named. The project's hook names
# flight-rules, so a marker given to an unknown name would take it for flight-rules' and
# call it synced (0.30.0 mutation run, I18).
D=$(mkrepo); P=$(mkplugin)
sed 's/^HOOKS=.pre-merge-commit /HOOKS='"'"'post-index-change pre-merge-commit /' "$H/install.sh" > "$P/hooks/git/install.sh"
grep -q "^HOOKS='post-index-change " "$P/hooks/git/install.sh" || die "could not add post-index-change to HOOKS in the copy"
printf '#!/bin/sh\n# flight-rules post-index-change\n' > "$P/hooks/git/post-index-change"
printf '#!/bin/sh\n# kept beside flight-rules\ngit lfs post-index-change "$@"\n' > "$D/.flight-rules/hooks/post-index-change"; chmod +x "$D/.flight-rules/hooks/post-index-change"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a project's hook in a slot with no marker row: exit 0"
say "$(grep -c "^   post-index-change: replaced — no marker is known for it" <<<"$OUT")$(grep -c 'synced post-index-change' <<<"$OUT")" "10" "…named as replaced, with no marker known, not called synced"
rm -rf "$D" "$P"
# A project's own reference-transaction using `merge-base --is-ancestor`: the old marker
# took it for flight-rules' and replaced it without a word.
D=$(mkrepo); P=$(mkplugin)
printf '#!/bin/sh\n# ours: block rewinding release tags\ngit merge-base --is-ancestor "$1" "$2" || exit 1\n' > "$D/.flight-rules/hooks/reference-transaction"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a project's reference-transaction using is-ancestor: exit 0"
say "$(grep -c "^   reference-transaction: replaced — it had no 'PR_ONLY' in it, so it was not flight-rules'" <<<"$OUT")" "1" "…named as not flight-rules' as it is replaced"
rm -rf "$D" "$P"

echo "--stale-only never replaces a newer release's copy with an older one (#94 review, G1):"
# An older session's sync took 0.28.0's hooks for stale and wrote its own 0.27.0 ones:
# being some release's copy was all it asked. Here the source is 0.0.5, the project
# holds 0.0.9's commit-msg and install.sh, and 0.0.1's pre-rebase.
D=$(mkrepo); P=$(mkplugin); printf '{ "name": "flight-rules", "version": "0.0.5" }\n' > "$P/.claude-plugin/plugin.json"
N="$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.9/hooks/git"; mkdir -p "$N"
for h in commit-msg install.sh; do { cat "$H/$h"; echo "# flight-rules 0.0.9"; } > "$N/$h"; cp "$N/$h" "$D/.flight-rules/hooks/$h"; done
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")" "0" "--check-only, only newer copies: not behind (exit 0, not 3)"
say "$(grep -c 'newer than 0.0.5 — left alone' <<<"$OUT")" "2" "…both named as left alone"
make_stale "$D" pre-rebase
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'commit-msg: the flight-rules 0.0.9 copy, newer than 0.0.5 — left alone' <<<"$OUT")" "1" "the newer commit-msg is named as left alone"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$N/commit-msg")" "same" "…and is still 0.0.9's"
say "$(grep -c 'install.sh: the flight-rules 0.0.9 copy, newer than 0.0.5 — left alone' <<<"$OUT")" "1" "so is install.sh"
say "$(same "$D/.flight-rules/hooks/install.sh" "$N/install.sh")" "same" "…still 0.0.9's"
say "$(same "$D/.flight-rules/hooks/pre-rebase" "$P/hooks/git/pre-rebase")" "same" "the older pre-rebase IS updated on the same run"
# Without --stale-only the install was asked for by name, and still replaces the newer
# copy — saying it is a downgrade, where it said "synced" (fix review, 2026-10-24).
make_stale "$D" post-merge
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "0" "a full install from 0.0.5 over 0.0.9's copies: exit 0"
say "$(grep -c 'commit-msg: replaced the flight-rules 0.0.9 copy with older 0.0.5 — a downgrade, as asked' <<<"$OUT")" "1" "…names the commit-msg it downgraded"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…which is now 0.0.5's"
say "$(grep -c 'synced commit-msg' <<<"$OUT")" "0" "…not called synced"
say "$(grep -c 'synced post-merge (flight-rules 0.0.5)' <<<"$OUT")" "1" "…while the older post-merge is plainly synced"
rm -rf "$D" "$P"

echo "T20, T28 — a fresh install records where git read hooks before, and names what keeps running (#111):"
# Setting core.hooksPath moved git off .git/hooks or a global or system hooks folder; a
# project's commit-msg there ran before the install and not after, with nothing said (probe,
# 2026-10-24). Now the install sets flight-rules.projectHooks=default and flight-rules'
# hooks run those after their own checks. Config isolated: no system file, a fixture
# global one.
grun() { local d="$1"; shift; local out rc; out=$(cd "$d" && HOME="$d/fakehome" GIT_CONFIG_GLOBAL="$d/gcfg" GIT_CONFIG_NOSYSTEM=1 bash "$@" 2>&1); rc=$?; printf '%s\n%s' "$rc" "$out"; }
fresh() { local d; d=$(mkrepo); git -C "$d" config --unset core.hooksPath; printf '[user]\n\tname = t\n\temail = t@t.t\n' > "$d/gcfg"; rm -f "$d"/.git/hooks/*; printf '%s' "$d"; }
own() { printf '#!/bin/sh\necho "own %s" >> "%s"\n' "${1##*/}" "$(dirname "$1")/ran" > "$1"; chmod +x "$1"; }
# gcommit <repo>: a commit on a feature branch with the installed hooks, as a person makes one.
gcommit() { (cd "$1" && export HOME="$1/fakehome" GIT_CONFIG_GLOBAL="$1/gcfg" GIT_CONFIG_NOSYSTEM=1 \
  && git -c core.hooksPath=/dev/null checkout -qB feat/t && echo "c$RANDOM" >> f && git add f && git commit -qm "feat: t") >/dev/null 2>&1; }
D=$(fresh); own "$D/.git/hooks/commit-msg"; own "$D/.git/hooks/pre-push"; own "$D/.git/hooks/pre-commit"; own "$D/.git/hooks/post-checkout"; own "$D/.git/hooks/pre-rebase.sample"
own "$D/.git/hooks/post-merge"; chmod -x "$D/.git/hooks/post-merge"   # git skips it: not executable
own "$D/.git/hooks/post-index-change"; own "$D/.git/hooks/reference-transaction"
BEFORE=$(sums "$D/.git/hooks")
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
K=$(grep '^   These keep running' <<<"$OUT")
say "$(head -1 <<<"$OUT")" "0" ".git/hooks with a commit-msg, pre-push, pre-commit and post-checkout: exit 0"
say "$(git -C "$D" config --local flight-rules.projectHooks)" "default" "…sets flight-rules.projectHooks=default"
say "$(grep -c "from $(cd "$D/.git/hooks" && pwd -P):" <<<"$K")" "1" "…says which hooks keep running, from .git/hooks"
say "$(grep -c ' pre-commit' <<<"$K")$(grep -c ' commit-msg' <<<"$K")$(grep -c ' pre-push' <<<"$K")$(grep -c ' post-checkout' <<<"$K")" "1111" "…naming each of the four"
say "$(grep -c 'sample' <<<"$K")$(grep -c 'post-merge' <<<"$K")" "00" "…not the .sample, nor a post-merge git would not run (not executable)"
say "$(grep -c '^   Not run: post-index-change — flight-rules has no hook of that name' <<<"$OUT")$(grep -c "cp .*post-commit.* .flight-rules/hooks/<name>" <<<"$OUT")" "11" "T28: a name with no pass-through is named as not run, with the cp that adds one"
say "$(grep -c "^   Not run: reference-transaction — flight-rules' own runs no other" <<<"$OUT")$(grep -c 'reference-transaction' <<<"$K")" "10" "T28: the project's reference-transaction is named as not run (D2)"
say "$(git -C "$D" config core.hooksPath)" ".flight-rules/hooks" "…and installs"
say "$(sums "$D/.git/hooks")" "$BEFORE" "…leaving .git/hooks as it was"
gcommit "$D"
say "$(sort "$D/.git/hooks/ran" 2>/dev/null | tr '\n' '|')" "own commit-msg|own pre-commit|" "…and a commit then runs the project's pre-commit and commit-msg, and not post-index-change, which has no pass-through"
rm -rf "$D"
# An exported CDPATH holding `.` made `cd .git` print where it went: the old hooks
# directory read as two lines, matched nothing, and the line was lost (third fix review).
D=$(fresh); own "$D/.git/hooks/commit-msg"
OUT=$(CDPATH=.:/usr grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "0" "CDPATH=.:/usr exported, a commit-msg in .git/hooks: exit 0"
say "$(grep -c '^   These keep running.* commit-msg' <<<"$OUT")" "1" "…still named"
rm -rf "$D"
D=$(fresh); own "$D/.git/hooks/pre-commit.sample"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "0" "only *.sample in .git/hooks: exit 0"
say "$(grep -c 'git hooks installed' <<<"$OUT")" "1" "…installed"
say "$(grep -c 'keep running\|Not run' <<<"$OUT")" "0" "…and nothing named: a healthy install says nothing of it"
say "$(git -C "$D" config --local flight-rules.projectHooks)" "default" "…the key set all the same, for a hook added later"
rm -rf "$D"
D=$(fresh); G=$(tmpd); own "$G/commit-msg"; printf '[core]\n\thooksPath = %s\n' "$G" >> "$D/gcfg"; own "$D/.git/hooks/pre-push"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
K=$(grep '^   These keep running' <<<"$OUT")
say "$(head -1 <<<"$OUT")" "0" "a global core.hooksPath with a commit-msg: exit 0"
say "$(grep -c "from $G:" <<<"$K")" "1" "…names the global folder"
say "$(grep -c ' commit-msg' <<<"$K")$(grep -c 'pre-push' <<<"$K")" "10" "…its commit-msg, not .git/hooks' pre-push, which git was not reading"
gcommit "$D"
say "$(cat "$G/ran" 2>/dev/null)" "own commit-msg" "…and a commit then runs the global commit-msg"
# A git older than 2.26 refuses --show-scope (129); read as "no global value", the
# line named .git/hooks (fix review, D7). A git that refuses the option, else real.
GS=$(tmpd); REALGIT=$(command -v git)
printf '#!/bin/sh
for a in "$@"; do [ "$a" = --show-scope ] && { echo "error: unknown option show-scope" >&2; exit 129; }; done
exec "%s" "$@"
' "$REALGIT" > "$GS/git"; chmod +x "$GS/git"
OUT=$(cd "$D" && git config --unset core.hooksPath; HOME="$D/fakehome" GIT_CONFIG_GLOBAL="$D/gcfg" GIT_CONFIG_NOSYSTEM=1 PATH="$GS:$PATH" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
K=$(grep '^   These keep running' <<<"$OUT")
say "$RC" "0" "a git without --show-scope, a global core.hooksPath: exit 0"
say "$(grep -c "from $G:" <<<"$K")" "1" "…still names the global folder"
say "$(grep -c ' commit-msg' <<<"$K")$(grep -c 'pre-push' <<<"$K")" "10" "…its commit-msg, not .git/hooks' pre-push"
# Under GIT_CONFIG_NOSYSTEM git reads no system core.hooksPath, but `git config --system`
# asked by name reads it all the same, and the line named it (0.30.0 release review, F6).
S=$(tmpd); own "$S/commit-msg"; printf '[core]\n\thooksPath = %s\n' "$S" > "$S.cfg"
D2=$(fresh); own "$D2/.git/hooks/commit-msg"
OUT=$(cd "$D2" && HOME="$D2/fakehome" GIT_CONFIG_GLOBAL="$D2/gcfg" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM="$S.cfg" PATH="$GS:$PATH" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
K=$(grep '^   These keep running' <<<"$OUT")
say "$RC/$(grep -c "from $S:" <<<"$K")/$(grep -c "from $(cd "$D2/.git/hooks" && pwd -P):" <<<"$K")" "0/0/1" "a git without --show-scope, GIT_CONFIG_NOSYSTEM=1 and a system core.hooksPath: exit 0, .git/hooks named, not the system folder"
# …and under GIT_CONFIG_NOSYSTEM=0x0, which git reads as false, it is named (Codex C2).
git -C "$D2" config --unset core.hooksPath
OUT=$(cd "$D2" && HOME="$D2/fakehome" GIT_CONFIG_GLOBAL="$D2/gcfg" GIT_CONFIG_NOSYSTEM=0x0 GIT_CONFIG_SYSTEM="$S.cfg" PATH="$GS:$PATH" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
say "$RC/$(grep -c "^   These keep running.* from $S:" <<<"$OUT")" "0/1" "…and with GIT_CONFIG_NOSYSTEM=0x0, false to git, the system folder named"
rm -rf "$D" "$G" "$GS" "$D2" "$S" "$S.cfg"
# A global core.hooksPath that leads, through a link, to flight-rules' own folder: those
# are flight-rules' hooks, not the project's to run after them (the chain skips them too).
D=$(fresh); G=$(tmpd); ln -s "$D/.flight-rules/hooks" "$G/hk" || die "could not link"; printf '[core]\n\thooksPath = %s\n' "$G/hk" >> "$D/gcfg"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")/$(grep -c 'keep running\|Not run' <<<"$OUT")" "0/0" "a global core.hooksPath linked to flight-rules' own folder: exit 0, nothing named"
rm -rf "$D" "$G"
D=$(fresh); own "$D/.git/hooks/commit-msg"; git -C "$D" config flight-rules.projectHooks off
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")/$(git -C "$D" config --local flight-rules.projectHooks)" "0/off" "T23: the key already off: exit 0, kept"
say "$(grep -c "flight-rules.projectHooks=off is kept" <<<"$OUT")$(grep -cxF '   git config flight-rules.projectHooks default' <<<"$OUT")" "11" "…said, with the line that changes it"
say "$(grep -c "^   flight-rules.projectHooks=off: git no longer runs these from .*: commit-msg" <<<"$OUT")$(grep -c 'These keep running' <<<"$OUT")" "10" "…and what is not run, not that it keeps running"
rm -rf "$D"
D=$(fresh); git -C "$D" config core.hooksPath .flight-rules/hooks; own "$D/.git/hooks/commit-msg"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "0" "T22: a local core.hooksPath already on flight-rules' folder: exit 0"
say "$(grep -c 'git hooks installed' <<<"$OUT")" "1" "…installed"
say "$(grep -c 'keep running\|Not run' <<<"$OUT")$(git -C "$D" config --local flight-rules.projectHooks)" "0" "…nothing named, and the key not set: this clone turns the chain on itself (D1)"
rm -rf "$D"
D=$(fresh); echo base > "$D/f"; git -C "$D" add -A >/dev/null; git -C "$D" commit -qm "chore: base" --no-verify || die "could not commit the worktree fixture"
git -C "$D" worktree add -q -b w "$D/wt" >/dev/null 2>&1 || die "could not add the worktree fixture"; own "$D/.git/hooks/commit-msg"
OUT=$(grun "$D/wt" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "0" "from a linked worktree: exit 0"
say "$(grep -c "^   These keep running, after flight-rules' own checks, from $(cd "$D/.git/hooks" && pwd -P): commit-msg" <<<"$OUT")" "1" "…naming the shared .git/hooks, not the worktree's .git file"
rm -rf "$D"

echo "T21, T23 — a local core.hooksPath on the project's own folder is left as it is, and run after flight-rules' (#111):"
# 0.29.0 refused .githooks with a commit-msg of its own, and wrote flight-rules' hooks
# into a folder holding only other names; husky's .husky/_ the same.
for shape in githooks-other githooks-same husky; do
  D=$(fresh); rm -rf "$D/.flight-rules/hooks"; P=$(mkplugin)
  case $shape in
    githooks-other) F=.githooks; mkdir -p "$D/$F"; own "$D/$F/post-checkout" ;;
    githooks-same)  F=.githooks; mkdir -p "$D/$F"; own "$D/$F/commit-msg"; own "$D/$F/pre-commit" ;;
    husky) F=.husky/_; mkdir -p "$D/$F"; for h in pre-commit commit-msg post-checkout; do printf '#!/usr/bin/env sh\n. "$(dirname "$0")/h"\n' > "$D/$F/$h"; chmod +x "$D/$F/$h"; done
           printf '#!/usr/bin/env sh\ns=$(dirname "$(dirname "$0")")/$(basename "$0"); [ -f "$s" ] || exit 0; sh -e "$s" "$@"\n' > "$D/$F/h"
           printf 'echo "own commit-msg" >> "%s"\n' "$D/$F/ran" > "$D/.husky/commit-msg" ;;
  esac
  git -C "$D" config core.hooksPath "$F"; BEFORE=$(sums "$D/$F")
  OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
  say "$(head -1 <<<"$OUT")" "0" "$shape: a full install exits 0"
  say "$(sums "$D/$F")" "$BEFORE" "$shape: …writes nothing into $F"
  say "$(git -C "$D" config core.hooksPath)/$(git -C "$D" config flight-rules.projectHooks)" ".flight-rules/hooks/$F" "$shape: …core.hooksPath on .flight-rules/hooks, the key holding $F"
  say "$(same "$D/.flight-rules/hooks/pre-commit" "$P/hooks/git/pre-commit")" "same" "$shape: …flight-rules' hooks in .flight-rules/hooks"
  say "$(grep -c "^⚠️ core.hooksPath was $F" <<<"$OUT")$(grep -cxF "   git config core.hooksPath $F" <<<"$OUT")" "11" "$shape: …said, with the line that undoes it"
  case $shape in githooks-same|husky)
    gcommit "$D"; say "$(grep -c 'own commit-msg' "$D/$F/ran" 2>/dev/null)" "1" "$shape: …and a commit runs the project's commit-msg after flight-rules'" ;;
  esac
  rm -rf "$D" "$P"
done
# Taken back by a hook manager and installed again, as a setup script runs it on every
# install: one line, not the whole block again (#111 review, V6).
D=$(fresh); P=$(mkplugin); rm -rf "$D/.flight-rules/hooks"; mkdir -p "$D/.githooks"; own "$D/.githooks/commit-msg"
git -C "$D" config core.hooksPath .githooks
OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git"); git -C "$D" config core.hooksPath .githooks
OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(git -C "$D" config core.hooksPath)/$(git -C "$D" config flight-rules.projectHooks)" "0/.flight-rules/hooks/.githooks" "taken back and installed again: exit 0, flight-rules in front once more"
say "$(grep -cxF "   core.hooksPath was .githooks again: flight-rules' hooks in .flight-rules/hooks are in front of it once more, and its hooks run after them." <<<"$OUT")/$(grep -c '⚠️\|To undo\|keep running' <<<"$OUT")" "1/0" "…in one line, not the block"
rm -rf "$D" "$P"
# With the key off, `default` is offered only for what it would run: not for a
# reference-transaction, which it never runs (fix review run 2, W10).
D=$(fresh); own "$D/.git/hooks/reference-transaction"; git -C "$D" config flight-rules.projectHooks off
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(grep -c "^   flight-rules.projectHooks=off: git no longer runs these from .*: reference-transaction\.$" <<<"$OUT")/$(grep -c '=off: git no longer runs these.*projectHooks default' <<<"$OUT")" "1/0" "the key off, only a reference-transaction: named, with no default line that would not run it"
rm -rf "$D"
# A project's own post-checkout in flight-rules' folder, and one in .git/hooks: named as
# running in place, not as a copy from before 0.30.0 (fix review run 2, W5).
D=$(fresh); own "$D/.git/hooks/post-checkout"; printf '#!/bin/sh\necho ours\n' > "$D/.flight-rules/hooks/post-checkout"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(grep -c "^   Not run: post-checkout in .* — your project's own hooks of those names in .flight-rules/hooks run in their place" <<<"$OUT")/$(grep -c 'from before 0.30.0' <<<"$OUT")" "1/0" "a project's own post-checkout in flight-rules' folder: said to run in place, not called a copy from before 0.30.0"
rm -rf "$D"
# A key set by hand to that folder before the first install is no repeat: the whole
# block, with its undo line (fix review run 2, W11).
D=$(fresh); P=$(mkplugin); rm -rf "$D/.flight-rules/hooks"; mkdir -p "$D/.githooks"; own "$D/.githooks/commit-msg"
git -C "$D" config core.hooksPath .githooks; git -C "$D" config flight-rules.projectHooks .githooks
OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(grep -c '^⚠️ core.hooksPath was .githooks' <<<"$OUT")/$(grep -c ' again: ' <<<"$OUT")" "0/1/0" "the key set by hand to the folder before a first install: the whole block, not the repeat line"
rm -rf "$D" "$P"
# A clone wired over hooks committed before 0.30.0, which do not source the chain file:
# its .git/hooks commit-msg does not keep running, and is not said to (#111 review, V9).
D=$(fresh); own "$D/.git/hooks/commit-msg"; sed -i.bak 2d "$D/.flight-rules/hooks/commit-msg"; rm "$D/.flight-rules/hooks/commit-msg.bak"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")/$(grep -c 'These keep running' <<<"$OUT")/$(grep -c '^   Not run yet: commit-msg in .* are from before 0.30.0' <<<"$OUT")" "0/0/1" "hooks from before 0.30.0: the project's commit-msg is said not run yet, not kept running"
gcommit "$D"; say "$(cat "$D/.git/hooks/ran" 2>/dev/null)" "" "…and it is not run"
rm -rf "$D"
D=$(fresh); P=$(mkplugin); rm -rf "$D/.flight-rules/hooks"; mkdir -p "$D/.githooks"; own "$D/.githooks/commit-msg"
git -C "$D" config core.hooksPath .githooks; git -C "$D" config flight-rules.projectHooks default
OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(git -C "$D" config flight-rules.projectHooks)" "0/.githooks" "T23: the key at default, a displaced folder: replaced by the folder"
rm -rf "$D" "$P"
D=$(fresh); P=$(mkplugin); rm -rf "$D/.flight-rules/hooks"; mkdir -p "$D/.githooks" "$D/mine"; own "$D/.githooks/commit-msg"
git -C "$D" config core.hooksPath .githooks; git -C "$D" config flight-rules.projectHooks mine
OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(git -C "$D" config flight-rules.projectHooks)" "0/mine" "T23: the key naming another folder: kept"
say "$(grep -c "flight-rules.projectHooks=mine is kept" <<<"$OUT")$(grep -cxF '   git config flight-rules.projectHooks .githooks' <<<"$OUT")" "11" "…said, with the line that would record .githooks"
say "$(grep -c "with flight-rules.projectHooks=mine, the hooks of .githooks do not run" <<<"$OUT")$(grep -c 'runs the hooks of that folder' <<<"$OUT")" "10" "…and that .githooks does not run, not that it does (#111 review, V11)"
rm -rf "$D" "$P"

echo "T22 — flight-rules' own folder, wherever it is, keeps its path and the key is not touched:"
for F in .flight-rules/hooks .githooks; do
  D=$(fresh); P=$(mkplugin)
  [ "$F" = .flight-rules/hooks ] || { mkdir -p "$D/$(dirname "$F")"; mv "$D/.flight-rules/hooks" "$D/$F"; }
  git -C "$D" config core.hooksPath "$F"; own "$D/.git/hooks/commit-msg"
  OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
  say "$(head -1 <<<"$OUT")/$(git -C "$D" config --local core.hooksPath)/$(git -C "$D" config --local flight-rules.projectHooks)" "0/$F/" "$F holding flight-rules' hooks: exit 0, core.hooksPath kept, the key unset"
  rm -rf "$D" "$P"
done

echo "T24 — the sync never writes into a folder that is not flight-rules', and says nothing:"
for co in "" --check-only; do
  D=$(fresh); P=$(mkplugin); mkdir -p "$D/.githooks"; own "$D/.githooks/commit-msg"; git -C "$D" config core.hooksPath .githooks
  B1=$(sums "$D/.githooks"); B2=$(sums "$D/.flight-rules/hooks")
  OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only $co)
  say "$(head -1 <<<"$OUT")/$(tail -n +2 <<<"$OUT" | grep -c .)" "0/0" "--stale-only $co over .githooks: exit 0, nothing said"
  say "$(sums "$D/.githooks")|$(sums "$D/.flight-rules/hooks")|$(git -C "$D" config --local core.hooksPath)|$(git -C "$D" config --local flight-rules.projectHooks)" "$B1|$B2|.githooks|" "…nothing written anywhere, no setting changed"
  rm -rf "$D" "$P"
done
D=$(fresh); P=$(mkplugin); mkdir -p "$D/.githooks"; own "$D/.githooks/commit-msg"; git -C "$D" config core.hooksPath .githooks
OUT=$(grun "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --this-checkout)
say "$(head -1 <<<"$OUT")/$(grep -c "is not flight-rules' folder" <<<"$OUT")/$(git -C "$D" config core.hooksPath)" "1/1/.githooks" "--this-checkout over .githooks: refused, said, nothing changed"
rm -rf "$D" "$P"

echo "install.sh lists hooks, not directories or dotted files:"
# A consuming project may keep its own agent/ scripts under .flight-rules/hooks/; git only runs
# bare file names at the top level, so a directory is not an active hook and must not
# be listed as one. The positive assertion on the same run keeps the negatives honest.
# Without pre-commit nothing scans `git add f && git commit` for a key (#71), so a
# copy that left it out must be refused, not installed half built.
D=$(mkrepo); git -C "$D" config --unset core.hooksPath; rm "$D/.flight-rules/hooks/pre-commit"
OUT=$(run "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "1" "install.sh refuses when pre-commit is missing"
say "$(grep -c 'pre-commit is missing' <<<"$OUT")" "1" "…and names it"
cp "$H/pre-commit" "$D/.flight-rules/hooks/" || die "could not copy pre-commit"
rm "$D/.flight-rules/hooks/pre-push"
OUT=$(run "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")$(grep -c 'pre-push is missing' <<<"$OUT")$(grep -c 'Without it nothing says when a push puts commits no merge brought in on a protected branch.' <<<"$OUT")" "111" "install.sh refuses when pre-push is missing, and says what it loses"
cp "$H/pre-push" "$D/.flight-rules/hooks/" || die "could not copy pre-push"
# The chain file missing: the hooks run without it (one line each, their own check
# run), so the clone is wired all the same, and told how to restore it. Refused, it was
# left with no gate at all, and the message named no source (0.30.0 release review, A5).
rm "$D/.flight-rules/hooks/flight-rules-chain.sh"; own "$D/.git/hooks/commit-msg"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")/$(git -C "$D" config --local core.hooksPath)/$(grep -c '^⚠️  .*flight-rules-chain.sh is missing, and the hooks here source it' <<<"$OUT")" "0/.flight-rules/hooks/1" "the chain file missing: exit 0, wired all the same, and said"
# …and the project's own hooks are not said to keep running: they do not, until it is
# back (review of A5, F2).
say "$(grep -c 'These keep running' <<<"$OUT")/$(grep -c '^   Not run until flight-rules-chain.sh is restored (below), from .*: commit-msg' <<<"$OUT")" "0/1" "…and the project's commit-msg is said not to run until it is restored, not to keep running"
rm -f "$D/.git/hooks/commit-msg"
say "$(grep -cxF '   bash <flight-rules>/hooks/git/install.sh --from <flight-rules>/hooks/git' <<<"$OUT")/$(grep -c 'git checkout' <<<"$OUT")" "1/0" "…with the plugin's command, and no history line where it was never committed"
P=$(mkplugin); cp "$H/../conf.example" "$P/hooks/" || die "could not copy the template"; git -C "$D" config --unset core.hooksPath
OUT=$(run "$D" "$P/hooks/git/install.sh")
say "$(grep -cxF "   bash $P/hooks/git/install.sh --from $P/hooks/git" <<<"$OUT")/$(grep -c '^   Run there on a branch' <<<"$OUT")" "1/0" "…run as the plugin's own install.sh, its template beside it, the command names its folder, with no cd and no branch caveat"
CMD=$(grep -A1 'From the plugin' <<<"$OUT" | tail -1)
(cd "$D" && HOME="$D/fakehome" eval "$CMD") >/dev/null 2>&1
say "$(same "$D/.flight-rules/hooks/flight-rules-chain.sh" "$H/flight-rules-chain.sh")" "same" "…and that command puts it back"
git -C "$D" add .flight-rules/hooks && git -C "$D" -c core.hooksPath=/dev/null commit -qm "chore: hooks" || die "could not commit the hooks in $D"
rm "$D/.flight-rules/hooks/flight-rules-chain.sh"; mkdir -p "$D/sub"
OUT=$(cd "$D/sub" && HOME="$D/fakehome" bash ../.flight-rules/hooks/install.sh 2>&1)
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1)
say "$(grep -c '^   git checkout [0-9a-f]* -- ' <<<"$CMD")" "1" "…committed once: the line that restores it from the history"
(cd "$D/sub" && eval "$CMD") >/dev/null 2>&1
say "$(same "$D/.flight-rules/hooks/flight-rules-chain.sh" "$H/flight-rules-chain.sh")" "same" "…which, run from a subfolder, puts it back"
rm -rf "$P"
# The history line names the last commit `git log` shows for the file, as it was there
# (its first parent where that commit deleted it). Filtered to
# adds and modifications, it named an older commit where the last change was a merge's
# own, or a file-to-symlink change (D2 of #224, Q4, V2). restored <repo> <file to compare>:
# the chain file removed, the printed line run, and whether it put back what is wanted.
# With no line, the file is put back as it was before returning: left deleted, the next
# fixture's mv died and the suite aborted (review of 45f69fa..4c6b627, V5).
restored() {
  local out cmd f="$1/.flight-rules/hooks/flight-rules-chain.sh" keep="$1.chain-before"
  rm -f "$keep"; if [ -e "$f" ] || [ -L "$f" ]; then cp -P "$f" "$keep" || die "could not keep the chain file of $1"; fi
  rm -f "$f"
  out=$(run "$1" .flight-rules/hooks/install.sh); cmd=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$out" | tail -1)
  case "$cmd" in
    "   git checkout "*) rm -f "$keep"; (cd "$1" && eval "$cmd") >/dev/null 2>&1 ;;
    *) if [ -e "$keep" ] || [ -L "$keep" ]; then mv "$keep" "$f"; fi; echo "no line"; return ;;
  esac
  if [ -L "$2" ]; then [ -L "$1/.flight-rules/hooks/flight-rules-chain.sh" ] && [ "$(readlink "$1/.flight-rules/hooks/flight-rules-chain.sh")" = "$(readlink "$2")" ] && echo same || echo differs
  else [ -L "$1/.flight-rules/hooks/flight-rules-chain.sh" ] && echo differs || same "$1/.flight-rules/hooks/flight-rules-chain.sh" "$2"; fi
}
R=$(mkrepo); G="git -C $R -c core.hooksPath=/dev/null"
$G add -A && $G commit -qm base && $G checkout -qb side || die "could not build the merge fixture in $R"
echo "# side" >> "$R/.flight-rules/hooks/flight-rules-chain.sh"; $G commit -qam side || die "could not commit side in $R"
$G checkout -q main && echo "# main" >> "$R/.flight-rules/hooks/flight-rules-chain.sh" && $G commit -qam main || die "could not commit main in $R"
$G merge -q side >/dev/null 2>&1; { cat "$H/flight-rules-chain.sh"; echo "# resolved"; } > "$R/.flight-rules/hooks/flight-rules-chain.sh"
$G add -A && $G commit -qm "merge side" || die "could not commit the merge in $R"
cp "$R/.flight-rules/hooks/flight-rules-chain.sh" "$R/want"
say "$(restored "$R" "$R/want")" "same" "…the last change made in a merge, differing from both parents: the merge's file put back"
mkdir -p "$R/vendor" && mv "$R/.flight-rules/hooks/flight-rules-chain.sh" "$R/vendor/" && ln -s ../../vendor/flight-rules-chain.sh "$R/.flight-rules/hooks/flight-rules-chain.sh" \
  && $G add -A && $G commit -qm symlink && cp -P "$R/.flight-rules/hooks/flight-rules-chain.sh" "$R/want-link" || die "could not commit the symlink in $R"
say "$(restored "$R" "$R/want-link")" "same" "…the last change a file-to-symlink one: the link put back"
rm "$R/.flight-rules/hooks/flight-rules-chain.sh" "$R/vendor/flight-rules-chain.sh"; cp "$R/want" "$R/.flight-rules/hooks/flight-rules-chain.sh"; echo "# last" >> "$R/.flight-rules/hooks/flight-rules-chain.sh"
cp "$R/.flight-rules/hooks/flight-rules-chain.sh" "$R/want-last"; $G add -A && $G commit -qm "back to a file" && $G rm -q .flight-rules/hooks/flight-rules-chain.sh && $G commit -qm deleted || die "could not commit the deletion in $R"
say "$(restored "$R" "$R/want-last")" "same" "…committed, then the deletion committed: the file as it was last committed put back"
rm -rf "$R"
mkdir -p "$D/.flight-rules/hooks/agent"; touch "$D/.flight-rules/hooks/README.md"
OUT=$(run "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "0" "install.sh exits 0 with an agent/ subdirectory and a README beside the hooks"
say "$(grep -cE '^ +pre-merge-commit$' <<<"$OUT")" "1" "install.sh lists pre-merge-commit as an active hook"
say "$(grep -cE '^ +agent$' <<<"$OUT")" "0" "install.sh does not list the agent/ directory as an active hook"
say "$(grep -c 'README' <<<"$OUT")" "0" "install.sh still skips dotted files"
rm -rf "$D"

echo "Bad arguments fail loudly:"
D=$(mkrepo); P=$(mkplugin)
say "$(rc "$D" .flight-rules/hooks/install.sh --from "$D/nowhere")" "1" "--from a missing directory"
say "$(rc "$D" .flight-rules/hooks/install.sh --from)" "1" "--from with no directory"
say "$(rc "$D" .flight-rules/hooks/install.sh --stale-only)" "1" "--stale-only without --from"
say "$(rc "$D" .flight-rules/hooks/install.sh --frobnicate)" "1" "an unknown flag"
rm "$P/hooks/git/reference-transaction"
OUT=$(run "$D" .flight-rules/hooks/install.sh --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")" "1" "--from a directory missing a hook"
say "$(grep -c 'reference-transaction is missing' <<<"$OUT")" "1" "…names it"
rm -rf "$D" "$P"

echo "The source itself is not synced onto itself:"
# This repo runs its hooks from hooks/git with HOOK_SYNC unset; if it were set, the
# sync must not rewrite core.hooksPath or copy a file over itself.
D=$(mkrepo); git -C "$D" config core.hooksPath .flight-rules/hooks
OUT=$(run "$D" .flight-rules/hooks/install.sh --from "$D/.flight-rules/hooks" --stale-only)
say "$(head -1 <<<"$OUT")" "0" "exit 0"
say "$(grep -c 'nothing to sync' <<<"$OUT")" "1" "says there is nothing to sync"
say "$(git -C "$D" config core.hooksPath)" ".flight-rules/hooks" "core.hooksPath is left exactly as it was"
rm -rf "$D"

# shq is doctor's too, and the four scripts that print a command to paste must quote it
# alike: compared verbatim, as newer_than and read_conf are.
say "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh")" "$(sed -n '/^shq() {/,/^}/p' "$H/../flight-rules-doctor.sh")" "shq is doctor's, verbatim"
# …and post-merge's and session-start's: four copies, each saying "(tested)" — until
# the four branches met, only these two were compared (fifth review, G3).
say "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh")" "$(sed -n '/^shq() {/,/^}/p' "$H/post-merge")" "…and post-merge's, verbatim"
say "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh")" "$(sed -n '/^shq() {/,/^}/p' "$H/../agent/session-start.sh")" "…and session-start's, verbatim"
say "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh")" "$(sed -n '/^shq() {/,/^}/p' "$H/../agent/pre-commit-check.sh")" "…and the agent guard's, verbatim (fix review, 2026-10-26)"
say "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh")" "$(sed -n '/^shq() {/,/^}/p' "$H/reference-transaction")" "…and the ref gate's, verbatim"
say "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh" | grep -c .)" "7" "…and is there to compare (7 lines)"
# Three more functions each hook carries a copy of, as it cannot import one, compared
# the same way (0.30.0 code-design check, K1): match_rc, the rule for a pattern that does
# not compile, in pre-push, the ref gate and post-merge (whose own wording of it was a
# third); local_hp in doctor and session-start; go_ahead, the way through, in the five
# gates, pre-push and the range scan, and pre-push's box_row and go_ahead_rows, the
# ref gate's (#234). Indentation aside: a hook indents by two or by four.
# fn_text <name> <file>: the function's text, from its first line to its closing brace
# (that same line for a one-line function), each line's indentation dropped.
fn_text() { awk -v f="$1() {" 'index($0, f) && $0 ~ "^[[:space:]]*" { s = $0; sub(/^[[:space:]]+/, "", s); if (index(s, f) == 1) on = 1 }
  on { sub(/^[[:space:]]+/, ""); print; n++; if (/^}/ || (n == 1 && /}$/)) exit }' "$2"; }
for f in reference-transaction post-merge; do
  say "$(fn_text match_rc "$H/pre-push")" "$(fn_text match_rc "$H/$f")" "match_rc is pre-push's in $f, verbatim"
done
say "$(fn_text match_rc "$H/pre-push" | grep -c .)" "7" "…and is there to compare (7 lines)"
say "$(fn_text is_null_oid "$H/pre-push")" "$(fn_text is_null_oid "$H/reference-transaction")" "is_null_oid is pre-push's in reference-transaction, verbatim"
say "$(fn_text is_null_oid "$H/pre-push" | grep -c "case \"\$1\" in ''|\*\[!0\]\*) return 1")" "1" "…and is there to compare"
say "$(fn_text local_hp "$H/../flight-rules-doctor.sh")" "$(fn_text local_hp "$H/../agent/session-start.sh")" "local_hp is doctor's in session-start, verbatim"
say "$(fn_text local_hp "$H/../flight-rules-doctor.sh" | grep -c 'git config --worktree --get core.hooksPath')" "1" "…and is there to compare"
for f in pre-rebase pre-merge-commit commit-msg reference-transaction pre-push secret-scan-range.sh; do
  say "$(fn_text go_ahead "$H/pre-commit")" "$(fn_text go_ahead "$H/$f")" "go_ahead is pre-commit's in $f, verbatim"
done
say "$(fn_text go_ahead "$H/pre-commit" | grep -c .)" "4" "…and is there to compare (4 lines)"
say "$(fn_text box_row "$H/pre-push")" "$(fn_text box_row "$H/reference-transaction")" "box_row is the ref gate's in pre-push, verbatim"
say "$(fn_text box_row "$H/reference-transaction" | grep -c 'if \[ "\$pad" -lt 0 \]; then')" "1" "…and is there to compare"
say "$(fn_text go_ahead_rows "$H/pre-push")" "$(fn_text go_ahead_rows "$H/reference-transaction")" "go_ahead_rows is the ref gate's in pre-push, verbatim"
say "$(fn_text go_ahead_rows "$H/reference-transaction" | grep -c 'for c in "\$@"; do box_row')" "1" "…and is there to compare"
# ours_folder, install's answer to "is this folder flight-rules' own", over the table of
# fixture folders test-lib.sh keeps for all three that answer it (K2): doctor's and
# session-start's suites hold theirs to the same rows.
OF=$(tmpd); git -C "$OF" init -q || die "git init failed in $OF"
_bad=""; FNS=""
for f in phys resolved hook_marker ours_folder; do FNS="$FNS$(sed -n "/^$f() {/,/^}/p" "$H/install.sh")
"; done
while read -r want path what; do
  got=$(REPO_ROOT="$OF" CHAIN=flight-rules-chain.sh bash -c "$FNS"'
    if ours_folder "$1"; then echo ours; else echo theirs; fi' _ "$path" 2>&1)
  [ "$got" = "$want" ] || _bad="$_bad [$what: $got, want $want]"
done <<<"$(ours_folder_cases "$OF" "$H")"
say "${_bad:-none}/$(ours_folder_cases "$OF/again" "$H" | grep -c .)" "none/10" "install's ours_folder answers every row of the shared table (10 folders)"
rm -rf "$OF"
# shq itself, sourced from install.sh: bytes that are not UTF-8 made BSD sed stop and
# shq print '' (fourth review, D1) — a branch reftable or packed-refs can hold.
eval "$(sed -n '/^shq() {/,/^}/p' "$H/install.sh")"
_bad=0
for s in "$(printf 'fix/caf\351')" "it's" "x';touch\${IFS}PWNED;'" 'fix/ü-ß' '=ls' 'plain/x' "$(printf 'a\nb')"; do
  q=$(LC_ALL=$U8 shq "$s"); back=$(eval "printf '%s' $q")
  [ "$back" = "$s" ] && [ "$q" != "''" ] || _bad=$((_bad+1))
done
say "$_bad" "0" "shq round-trips non-UTF-8 bytes, quotes, ß, = and a newline, never as ''"

echo "Every cd that judges a path walks it as the kernel does: lnk/.. through the link (second fix review):"
# One case per site. Each reads a path with lnk/.. in it, where plain cd lands somewhere
# else — somewhere that exists, since bash's cd falls back to the kernel's walk when the
# logical one names nothing; reverting that one line to plain cd fails its case.
# --from: plain cd took T/lnk/.. for T, found no T/git, and refused a complete source.
D=$(mkrepo); P=$(mkplugin); T=$(tmpd); mkdir -p "$P/hooks/sub"
ln -s "$P/hooks/sub" "$T/lnk" || die "could not link $T/lnk"; mkdir "$T/git"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$T/lnk/../git")
say "$(head -1 <<<"$OUT")" "0" "--from through a link and ..: the source is found where the kernel finds it"
say "$(same "$D/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…and installed from"
rm -rf "$D" "$P" "$T"
# --this-checkout: the path relative to the main checkout was taken from the logical
# spelling, named a directory this worktree does not have, and refused the update.
D=$(mkrepo); P=$(mkplugin); git -C "$D" add -A >/dev/null; git -C "$D" commit -qm base --no-verify >/dev/null 2>&1
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/wt" -b feature/wt || die "could not add the worktree"
ln -s "$D/.flight-rules" "$D/.flight-rules/worktrees/wt/lnk" || die "could not link the worktree to the main checkout's .flight-rules"
make_stale "$D/.flight-rules/worktrees/wt" commit-msg 2>/dev/null || cp "$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git/commit-msg" "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg"
git -C "$D" config core.hooksPath "$D/.flight-rules/worktrees/wt/lnk/../.flight-rules/hooks"; MAINB=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D/.flight-rules/worktrees/wt" "$P/hooks/git/install.sh" --from "$P/hooks/git" --this-checkout)
say "$(head -1 <<<"$OUT")" "0" "--this-checkout, hooks path through a link and .. into the main checkout: exit 0"
say "$(same "$D/.flight-rules/worktrees/wt/.flight-rules/hooks/commit-msg" "$P/hooks/git/commit-msg")" "same" "…updating this checkout's copy"
say "$(sums "$D/.flight-rules/hooks")" "$MAINB" "…and not the main checkout's"
rm "$D/.flight-rules/worktrees/wt/lnk"; rm -rf "$D" "$P"
# The source itself: a hooks path that is the --from directory only through the link
# was not recognised, and the install copied each file onto itself.
D=$(mkrepo); mkdir -p "$D/.flight-rules/sub" "$D/hooks"; ln -s "$D/.flight-rules/sub" "$D/lnk" || die "could not link $D/lnk"
git -C "$D" config core.hooksPath "$D/lnk/../hooks"
OUT=$(run "$D" .flight-rules/hooks/install.sh --from "$D/.flight-rules/hooks")
say "$(head -1 <<<"$OUT")" "0" "a hooks path that is the source only through a link: exit 0"
say "$(grep -c 'is the source itself — nothing to sync' <<<"$OUT")" "1" "…recognised as the source itself"
rm -rf "$D"
# The #111 notice: a global hooks path that is, through the link, the directory being
# installed was taken for another one, and its own hooks were named as about to stop.
D=$(fresh); mkdir -p "$D/.flight-rules/sub" "$D/hooks"; ln -s "$D/.flight-rules/sub" "$D/lnk" || die "could not link $D/lnk"
printf '[core]\n\thooksPath = %s\n' "$D/lnk/../hooks" >> "$D/gcfg"
OUT=$(grun "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")" "0" "a global hooks path that is .flight-rules/hooks through a link: exit 0"
say "$(grep -c '^⚠️ git runs these hooks from' <<<"$OUT")" "0" "…and no warning that those hooks stop running"
rm -rf "$D"

echo "A first install writes the template as the conf, every key commented out (owner, 2026-11-17):"
TPL="$H/../conf.example"
[ -f "$TPL" ] || die "no conf.example beside hooks/git/ — the template this section installs"
# withtpl: a plugin that ships the template where a release has it, hooks/conf.example.
withtpl() { local p; p=$(mkplugin); cp "$TPL" "$p/hooks/conf.example" || die "could not copy the template"; printf '%s' "$p"; }
# mkempty: a project with no flight-rules in it yet — the one a first install is for.
mkempty() { local d; d=$(tmpd); git -C "$d" init -q -b main || die "git init failed in $d"; mkdir -p "$d/fakehome"; printf '%s' "$d"; }
has_conf() { [ -e "$1/.flight-rules/conf" ] && echo written || echo none; }
E=$(mkempty); P=$(withtpl)
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT"):$(grep -c 'wrote .flight-rules/conf' <<<"$OUT"):$(grep -c 'A conf turns on the open-branch warning' <<<"$OUT")" "0:1:1" "a first install: exit 0, says it wrote the conf, and what a conf changes"
say "$(same "$E/.flight-rules/conf" "$TPL")" same "…the template as it is"
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT"):$(grep -c 'wrote .flight-rules/conf' <<<"$OUT")" "0:0" "…and a re-run, the hooks now there, exits 0 and writes nothing more"
rm "$E/.flight-rules/conf"
say "$(rc "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git"):$(has_conf "$E")" "0:none" "a re-run after the owner deleted the conf: exit 0, and it stays deleted"
rm "$E/.flight-rules/hooks/pre-merge-commit"
say "$(rc "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only):$(has_conf "$E")" "0:none" "--stale-only, copying a missing hook in, no conf: exit 0, and no conf — it writes hooks only"
rm "$E/.flight-rules/hooks/pre-merge-commit"
say "$(rc "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git"):$(has_conf "$E")" "0:written" "a full update into a folder that lost pre-merge-commit, no conf: a first install by its test, so it writes the conf"
D=$(mkrepo); P=$(withtpl)
say "$(rc "$D" "$P/hooks/git/install.sh"):$(has_conf "$D")" "0:none" "a clone wiring committed hooks, no conf: exit 0, and no conf — that one clone would differ"
say "$(rc "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git"):$(has_conf "$D")" "0:none" "an update over installed hooks, no conf: exit 0, and no conf — it would switch on the open-branch limit"
E=$(mkempty); P=$(withtpl); mkdir -p "$E/.flight-rules"; printf 'INTEGRATION_BRANCH=dev\n' > "$E/.flight-rules/conf"; OWN=$(cksum < "$E/.flight-rules/conf")
say "$(rc "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")" 0 "a first install where the project already wrote a conf: exit 0"
say "$(cksum < "$E/.flight-rules/conf")" "$OWN" "…and the conf is left exactly as it was"
E=$(mkempty); P=$(mkplugin); OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT"):$(has_conf "$E")" "0:none" "a first install from a source with no template beside it: exit 0, and no conf"
say "$(grep -cxF "   No .flight-rules/conf, and none written: no conf template at $P/hooks/git/../conf.example." <<<"$OUT"):$(grep -cxF "   The plugin's install.sh writes one: bash <flight-rules>/hooks/git/install.sh --conf" <<<"$OUT")" "1:1" "…and it names where it looked, and prints how to write one, with the plugin's command"
# A first install that stopped after copying the hooks, run again, finds them there and
# wrote no conf, with nothing said (0.30.0 code-design check, K8): it now prints the line
# that writes one, and writes nothing unasked.
E=$(mkempty); P=$(withtpl); mkdir -p "$E/.flight-rules/hooks"; cp "$P"/hooks/git/* "$E/.flight-rules/hooks/" || die "could not copy the hooks into $E"
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
CMD=$(grep -A1 '^   No .flight-rules/conf, and none written: the hooks were here before this run' <<<"$OUT" | tail -1)
say "$(head -1 <<<"$OUT"):$(has_conf "$E"):$(grep -c -- ' --conf$' <<<"$CMD")" "0:none:1" "a first install that stopped after copying, run again: exit 0, no conf written, and the --conf line printed"
(cd "$E" && HOME="$E/fakehome" eval "$CMD") >/dev/null 2>&1
say "$(same "$E/.flight-rules/conf" "$TPL")" "same" "…which writes the template"
rm "$E/.flight-rules/conf"
# The same run with --from a folder that has no template, by an install.sh that has one:
# it was said to be "this install.sh" that had none (D2 of #224, Q3).
# The running script's own template then writes the conf, by its real command, not a
# placeholder (review of D2, F7). Paths with a space, so the quoting is tested.
E2=$(mkempty); Q=$(mkplugin); mkdir -p "$E2/.flight-rules/hooks"; cp "$Q"/hooks/git/* "$E2/.flight-rules/hooks/" || die "could not copy the hooks into $E2"
PS="$(tmpd)/fr plugin"; mkdir -p "$PS" && cp -R "$P"/. "$PS"/ || die "could not copy the plugin to $PS"
QS="$(tmpd)/fr bare"; mkdir -p "$QS" && cp -R "$Q"/. "$QS"/ || die "could not copy the plugin to $QS"
OUT=$(run "$E2" "$PS/hooks/git/install.sh" --from "$QS/hooks/git")
CMD=$(grep -A1 '^   This install.sh has one beside it' <<<"$OUT" | tail -1)
say "$(head -1 <<<"$OUT"):$(has_conf "$E2"):$(grep -c "this install.sh has no template" <<<"$OUT"):$(grep -cxF "   No .flight-rules/conf, and none written: no conf template at '$QS/hooks/git/../conf.example'." <<<"$OUT"):$(grep -c '<flight-rules>' <<<"$OUT")" "0:none:0:1:0" "…and with --from a folder with no template: exit 0, no conf, the path under --from named, and no placeholder"
say "$CMD" "   bash '$PS/hooks/git/install.sh' --conf" "…but this install.sh's own --conf, quoted"
(cd "$E2" && HOME="$E2/fakehome" eval "$CMD") >/dev/null 2>&1
say "$(same "$E2/.flight-rules/conf" "$TPL")" "same" "…which writes the template"
# Neither the running script nor --from has one: the placeholder.
E3=$(mkempty); mkdir -p "$E3/.flight-rules/hooks"; cp "$Q"/hooks/git/* "$E3/.flight-rules/hooks/" || die "could not copy the hooks into $E3"
OUT=$(run "$E3" "$QS/hooks/git/install.sh" --from "$QS/hooks/git")
say "$(head -1 <<<"$OUT"):$(has_conf "$E3"):$(grep -cxF "   No .flight-rules/conf, and none written: no conf template at '$QS/hooks/git/../conf.example'." <<<"$OUT"):$(grep -cxF "   The plugin's install.sh writes one: bash <flight-rules>/hooks/git/install.sh --conf" <<<"$OUT"):$(grep -c 'This install.sh has one' <<<"$OUT")" "0:none:1:1:0" "…and where neither has a template: exit 0, no conf, the path named, and the placeholder"
rm -rf "$E2" "$E3" "$Q" "${PS%/*}" "${QS%/*}"
# A project that keeps its hooks uncommitted and chose no conf: a run that finds them in
# place, wired, copies nothing and says nothing of it (review of K8, F5).
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT"):$(has_conf "$E"):$(grep -c 'No .flight-rules/conf' <<<"$OUT")" "0:none:0" "…and a run that finds the uncommitted hooks in place and wired: no conf, nothing said"
git -C "$E" add .flight-rules/hooks && git -C "$E" -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t.t commit -qm "chore: hooks" || die "could not commit the hooks in $E"
rm "$E/.flight-rules/hooks/post-commit"   # so the update copies one in
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT"):$(has_conf "$E"):$(grep -c 'No .flight-rules/conf' <<<"$OUT"):$(grep -c 'new: post-commit' <<<"$OUT")" "0:none:0:1" "…and once the hooks are committed, a project with no conf hears nothing of it, on an update that copies a hook in too"

echo "A conf that is a link to nothing is a conf: nothing is written through it (#225):"
# `-e` follows the link, so a dangling one read as no conf, and a first install, or
# --conf, wrote the template at the link's target, outside the repository here.
for how in first conf; do
  E=$(mkempty); P=$(withtpl); X=$(tmpd); mkdir -p "$E/.flight-rules" && ln -s "$X/conf" "$E/.flight-rules/conf" || die "could not make the dangling conf link"
  if [ "$how" = first ]; then OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
  else OUT=$(run "$E" "$P/hooks/git/install.sh" --conf); fi
  say "$(head -1 <<<"$OUT"):$([ -e "$X/conf" ] && echo written || echo none):$([ -L "$E/.flight-rules/conf" ] && echo link):$(grep -c 'wrote .flight-rules/conf\|already there' <<<"$OUT"):$(grep -cF ".flight-rules/conf is a link to $X/conf, which is not there: no conf written through it" <<<"$OUT")" "0:none:link:0:1" "$how: a dangling .flight-rules/conf: exit 0, nothing written at its target, the link kept, saying so"
  rm -rf "$E" "$P" "$X"
done

echo "--conf writes the template as the conf where there is none, and nothing else (owner, 2026-11-18):"
D=$(mkrepo); P=$(withtpl); git -C "$D" config --unset core.hooksPath; HS=$(sums "$D/.flight-rules/hooks")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --conf)
say "$(head -1 <<<"$OUT"):$(grep -c 'wrote .flight-rules/conf' <<<"$OUT")" "0:1" "an installed project with no conf: exit 0, and says it wrote the conf"
say "$(same "$D/.flight-rules/conf" "$TPL")" same "…the template as it is"
say "$(grep -c 'A conf turns on the open-branch warning' <<<"$OUT"):$(grep -c 'OPEN_BRANCH_LIMIT' <<<"$OUT")" "1:1" "…and says what a conf changes"
say "$(git -C "$D" config --local core.hooksPath || echo unset):$([ "$(sums "$D/.flight-rules/hooks")" = "$HS" ] && echo kept || echo changed)" "unset:kept" "…and nothing else: no hook wired or copied"
printf 'INTEGRATION_BRANCH=dev\n' >> "$D/.flight-rules/conf"; OWN=$(cksum < "$D/.flight-rules/conf")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --conf)
say "$(head -1 <<<"$OUT"):$(grep -c 'already there' <<<"$OUT"):$(grep -cF "$P/hooks/git/../conf.example" <<<"$OUT")" "0:1:1" "run again on the owner's conf: exit 0, says it is there, and names the template"
say "$(cksum < "$D/.flight-rules/conf")" "$OWN" "…and the conf is left exactly as it was"
E=$(mkempty); P=$(withtpl)
say "$(rc "$E" "$P/hooks/git/install.sh" --conf):$(has_conf "$E")" "0:written" "no --from: the template beside the script, written: exit 0"
say "$(same "$E/.flight-rules/conf" "$TPL"):$([ -e "$E/.flight-rules/hooks" ] && echo hooks || echo none):$(git -C "$E" config --local core.hooksPath || echo unset)" "same:none:unset" "…the template as it is, and on a project with no hooks yet, none installed"
D=$(mkrepo)
OUT=$(run "$D" .flight-rules/hooks/install.sh --conf)
say "$(head -1 <<<"$OUT"):$(has_conf "$D"):$(grep -c "the plugin's install.sh --conf" <<<"$OUT")" "1:none:1" "a project's own copy, with no template beside it: exit 1, no conf, and says which install.sh to run"
D=$(mkrepo); P=$(withtpl)
say "$(rc "$D" .flight-rules/hooks/install.sh --from "$P/hooks/git" --conf):$(same "$D/.flight-rules/conf" "$P/hooks/conf.example")" "0:same" "a project's own copy with --from: exit 0, and --from's template, not one beside the script"
E=$(mkempty); P=$(mkplugin)
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git" --conf)
say "$(head -1 <<<"$OUT"):$(has_conf "$E"):$(grep -c -- "--from names the plugin's hooks/git" <<<"$OUT"):$(grep -c "a project's copy" <<<"$OUT")" "1:none:1:0" "a --from with no template: exit 1, no conf, and the --from named as the cause"
E=$(mkempty); P=$(withtpl)
say "$(rc "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --conf):$(has_conf "$E")" "1:none" "--conf with --stale-only: exit 1, and nothing written"
say "$(rc "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git" --this-checkout --conf):$(has_conf "$E")" "1:none" "--conf with --this-checkout: exit 1, and nothing written"

echo "The hooks folder is named from its checkout's top, spelled with a trailing slash, ./, sub/.., absolute, or through a link (AA1, V1 of #224):"
# Git runs hooks from each of these spellings of .flight-rules/hooks. Pathspecs built
# from the text matched nothing: no restore line, the --conf line over committed hooks,
# and a printed git add that staged nothing.
commit_hooks() { git -C "$1" add .flight-rules/hooks && git -C "$1" -c core.hooksPath=/dev/null commit -qm "chore: hooks" || die "could not commit the hooks in $1"; }
for sp in .flight-rules/hooks/ ./.flight-rules/hooks sub/../.flight-rules/hooks absolute/ link; do
  D=$(mkrepo); mkdir -p "$D/sub"; P=$(withtpl); L=""; commit_hooks "$D"
  case "$sp" in
    absolute/) v="$D/.flight-rules/hooks/" ;;
    link) L=$(tmpd); ln -s "$D" "$L/lnk" || die "could not link to $D"; v="$L/lnk/.flight-rules/hooks" ;;
    *) v=$sp ;;
  esac
  git -C "$D" config core.hooksPath "$v"; rm "$D/.flight-rules/hooks/$CHAIN"
  OUT=$(cd "$D/sub" && HOME="$D/fakehome" bash ../.flight-rules/hooks/install.sh 2>&1); RC=$?
  CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
  say "$RC/$(grep -c '^git checkout [0-9a-f]* -- ' <<<"$CMD")" "0/1" "$sp: the chain file missing, exit 0, and the line that restores it from the history"
  (cd "$D/sub" && eval "$CMD") >/dev/null 2>&1
  say "$(same "$D/.flight-rules/hooks/$CHAIN" "$H/$CHAIN")" "same" "…which, run from a subfolder, puts it back"
  echo "# a newer release's line" >> "$P/hooks/git/post-commit"
  OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
  ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')
  say "$(head -1 <<<"$OUT")/$(grep -c 'No .flight-rules/conf' <<<"$OUT")/$ADD" "0/0/git add -- ':(top,literal).flight-rules/hooks'" "…an update over the committed hooks, no conf: exit 0, no --conf line, and the git add names the folder from the top"
  (cd "$D/sub" && eval "$ADD") >/dev/null 2>&1
  say "$(git -C "$D" diff --cached --name-only)" ".flight-rules/hooks/post-commit" "…which, pasted from a subfolder, stages the updated hook"
  rm -rf "$D" "$P" ${L:+"$L"}
done

# A folder that is not git's spelling of it at all (a case-different name on a
# case-insensitive file system, for one) is not covered: `pwd -P` keeps the case it is
# given.

# shqx <s>: <s> as install.sh's shq quotes a path holding a space or a quote: in '…',
# each ' written '\''.
shqx() { local x="'\\''"; printf "'%s'" "${1//\'/$x}"; }

echo "From a linked worktree, the folder in the main checkout, run with the project's own install.sh (Z1 of #224):"
# The main checkout's path holds a space and a quote, so the cd is shq-quoted, and its
# branch has a later commit to the chain file than the worktree's: the line names the
# commit from the history of the checkout that holds the folder (review of 838b445, R5,
# R6).
D0=$(mkrepo); D="$D0 a b'c"; mv "$D0" "$D" || die "could not rename $D0"; commit_hooks "$D"; W="$D/.flight-rules/worktrees/wt"
git -C "$D" worktree add -q "$W" -b feature/wt || die "could not add the worktree"
echo "# a later change, on the main checkout's branch" >> "$D/.flight-rules/hooks/$CHAIN"
git -C "$D" -c core.hooksPath=/dev/null commit -qam "chore: chain" || die "could not commit the chain file in $D"
MAIN_SHA=$(git -C "$D" rev-parse HEAD); git -C "$D" show "HEAD:.flight-rules/hooks/$CHAIN" > "$D/fakehome/chain.main"
say "$([ "$MAIN_SHA" != "$(git -C "$W" rev-parse HEAD)" ] && echo apart)" "apart" "(fixture: the main checkout's HEAD is not the worktree's)"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"; rm "$D/.flight-rules/hooks/$CHAIN"
WANT="cd $(shqx "$D") && git checkout $MAIN_SHA -- ':(top,literal).flight-rules/hooks/$CHAIN'"
OUT=$(cd "$W" && HOME="$D/fakehome" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/$WANT" "the chain file missing there: exit 0, and the history line names the main checkout's last commit to it, after a quoted cd there"
# Sent to another checkout, often the main one on a protected branch: said to run there
# on a branch that can be committed to, as install's own refusal says (review of 769ae9a
# and 93ee1ca, V3).
say "$(grep -cxF '   Run there on a branch you can commit to, not a protected one.' <<<"$OUT")" "1" "…and the line that says to run them there on a branch you can commit to"
(cd "$W" && eval "$CMD") >/dev/null 2>&1
say "$(same "$D/.flight-rules/hooks/$CHAIN" "$D/fakehome/chain.main")" "same" "…which, pasted in the worktree, puts the main checkout's committed copy back there"
say "$(grep -A1 'From the plugin' <<<"$OUT" | tail -1)" "   cd $(shqx "$D") && bash <flight-rules>/hooks/git/install.sh --from <flight-rules>/hooks/git" "…and the plugin's line is the placeholder, after the same cd, not the worktree's copy named as the plugin"
# Run as the plugin's install.sh: its line, pasted in the worktree, runs in the main
# checkout, which holds the folder. Without the cd, the worktree's install refused to
# write there (review of 45f69fa..4c6b627, V2).
P=$(withtpl); rm "$D/.flight-rules/hooks/$CHAIN"
OUT=$(cd "$W" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" 2>&1); RC=$?
CMD=$(grep -A1 'From the plugin' <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/cd $(shqx "$D") && bash $P/hooks/git/install.sh --from $P/hooks/git" "…run as the plugin's install.sh: exit 0, and its line, after a cd to the main checkout"
(cd "$W" && HOME="$D/fakehome" eval "$CMD") >/dev/null 2>&1
say "$(same "$D/.flight-rules/hooks/$CHAIN" "$P/hooks/git/$CHAIN")" "same" "…which, pasted in the worktree, puts the chain file back in the main checkout"
rm -rf "$P"
# Run with GIT_DIR and GIT_WORK_TREE exported, as from a git hook or alias: the history
# is still the main checkout's (review of 838b445, R9).
rm "$D/.flight-rules/hooks/$CHAIN"
OUT=$(cd "$W" && HOME="$D/fakehome" GIT_DIR="$(git -C "$W" rev-parse --absolute-git-dir)" GIT_WORK_TREE="$W" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/$WANT" "…with GIT_DIR and GIT_WORK_TREE exported: exit 0, and the same line"
git -C "$D" checkout -q -- .flight-rules/hooks
# By a relative core.hooksPath, the worktree's own copy: inside the main checkout too, it
# is named from the worktree's top, the checkout that holds it.
git -C "$D" config core.hooksPath .flight-rules/hooks; rm "$W/.flight-rules/hooks/$CHAIN"
OUT=$(cd "$W" && HOME="$D/fakehome" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/git checkout $(git -C "$W" rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "a worktree's own copy, by a relative core.hooksPath: exit 0, and the history line from the worktree's top, with no cd"
P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"
OUT=$(cd "$W" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
say "$RC/$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')" "0/git add -- ':(top,literal).flight-rules/hooks'" "…and an update there: exit 0, and the git add from the worktree's top"
git -C "$W" checkout -q -- .flight-rules/hooks
# From the main checkout, core.hooksPath in the linked worktree inside it: the update is
# committed in that checkout, and the git add is run there (review of 838b445, R8).
git -C "$D" config core.hooksPath "$W/.flight-rules/hooks"
OUT=$(cd "$D" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
ADD=$(grep -E '^   (cd .* && )?git add -- ' <<<"$OUT" | sed 's/^   //')
say "$RC/$(grep -cF "commit them all in the checkout that holds them, $W, so" <<<"$OUT")/$(grep -c "own repository" <<<"$OUT")/$ADD" "0/1/0/cd $(shqx "$W") && git add -- ':(top,literal).flight-rules/hooks'" "from the main checkout, the folder in a linked worktree: exit 0, commit in that checkout, and the git add run there"
(cd "$D" && eval "$ADD") >/dev/null 2>&1
say "$(git -C "$W" diff --cached --name-only)|$(git -C "$D" diff --cached --name-only)" ".flight-rules/hooks/post-commit|" "…which, pasted in the main checkout, stages the hook in the worktree, and nothing in the main checkout"
rm -rf "$D" "$P"

echo "A flight-rules copy elsewhere in the checkout is the plugin, not the project's copy (review of 838b445, R7):"
# flight-rules' own hooks/git is told by the conf template beside it, ../conf.example,
# as the plugin has it; a project's copy has none, wherever the hooks folder is.
D=$(mkrepo); mkdir -p "$D/vendor/fr/hooks/git"; for h in $FILES; do cp "$H/$h" "$D/vendor/fr/hooks/git/" || die "could not copy $h"; done
cp "$H/../conf.example" "$D/vendor/fr/hooks/" || die "could not copy the template"
rm "$D/.flight-rules/hooks/$CHAIN"
OUT=$(run "$D" vendor/fr/hooks/git/install.sh)
say "$(head -1 <<<"$OUT")/$(grep -A1 'From the plugin' <<<"$OUT" | tail -1)" "0/   bash $D/vendor/fr/hooks/git/install.sh --from $D/vendor/fr/hooks/git" "a vendored copy of flight-rules, run with the hooks folder missing its chain file: exit 0, and its own command"
rm -rf "$D"
echo "…and a project's copy is not the plugin where the hooks folder is in no checkout (second review of fe2aa94, F5):"
PH="   bash <flight-rules>/hooks/git/install.sh --from <flight-rules>/hooks/git"
# A bare repository's folder, the copy run its linked worktree's committed one.
X=$(tmpd); mkdir -p "$X/fakehome"; S0=$(mkrepo); commit_hooks "$S0"
git clone -q --bare "$S0" "$X/b.git" && git -C "$X/b.git" -c core.hooksPath=/dev/null worktree add -q "$X/wt" -b w >/dev/null 2>&1 || die "could not build the bare repository in $X"
mkdir -p "$X/b.git/fr-hooks"; for h in $FILES; do cp "$H/$h" "$X/b.git/fr-hooks/" || die "could not copy $h"; done; chmod +x "$X"/b.git/fr-hooks/*
rm "$X/b.git/fr-hooks/$CHAIN"; git -C "$X/b.git" config core.hooksPath "$X/b.git/fr-hooks"
OUT=$(cd "$X/wt" && HOME="$X/fakehome" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
say "$RC/$(grep -A1 'From the plugin' <<<"$OUT" | tail -1)" "0/$PH" "a bare repository's folder, the worktree's own copy run: exit 0, and the placeholder"
rm -rf "$X" "$S0"
# A folder outside every checkout, the copy run this checkout's.
D=$(mkrepo); O=$(tmpd); for h in $FILES; do cp "$H/$h" "$O/" || die "could not copy $h"; done; chmod +x "$O"/*; rm "$O/$CHAIN"
git -C "$D" config core.hooksPath "$O"
OUT=$(run "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")/$(grep -A1 'From the plugin' <<<"$OUT" | tail -1)" "0/$PH" "a folder outside every checkout, this checkout's copy run: exit 0, and the placeholder"
rm -rf "$D" "$O"

echo "In a submodule, or a repository made with --separate-git-dir, this checkout counts (review of 838b445, R1):"
# There `git worktree list` names the git directory as the main worktree, and a folder
# in this checkout was in none: no restore line, no git add, no --conf line.
for layout in separate-git-dir submodule; do
  X=$(tmpd); mkdir -p "$X/fakehome"
  case "$layout" in
    separate-git-dir) git init -q --separate-git-dir "$X/gd" "$X/r" || die "git init failed in $X"; D="$X/r" ;;
    submodule) git init -q "$X/src" && git -C "$X/src" -c user.name=t -c user.email=t@t.t commit -q --allow-empty -m one \
                 && git init -q "$X/super" && git -C "$X/super" -c protocol.file.allow=always submodule add -q "$X/src" sm >/dev/null 2>&1 \
                 || die "could not build the submodule in $X"; D="$X/super/sm" ;;
  esac
  git -C "$D" config user.email t@t.t; git -C "$D" config user.name t
  mkdir -p "$D/.flight-rules/hooks" "$D/sub"; for h in $FILES; do cp "$H/$h" "$D/.flight-rules/hooks/" || die "could not copy $h"; done
  chmod +x "$D"/.flight-rules/hooks/*; commit_hooks "$D"; git -C "$D" config core.hooksPath .flight-rules/hooks
  rm "$D/.flight-rules/hooks/$CHAIN"
  OUT=$(cd "$D/sub" && HOME="$X/fakehome" bash ../.flight-rules/hooks/install.sh 2>&1); RC=$?
  CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
  say "$RC/$CMD" "0/git checkout $(git -C "$D" rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "$layout: the chain file missing, exit 0, and the line that restores it"
  P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"
  OUT=$(cd "$D" && HOME="$X/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
  ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')
  say "$RC/$ADD" "0/git add -- ':(top,literal).flight-rules/hooks'" "…an update: exit 0, and the git add"
  (cd "$D/sub" && eval "$ADD") >/dev/null 2>&1
  say "$(git -C "$D" diff --cached --name-only | grep -c "$CHAIN\|post-commit")" "2" "…which, pasted from a subfolder, stages the chain file and the updated hook"
  git -C "$D" rm -rq --cached .flight-rules/hooks || die "could not unstage the hooks in $D"
  echo "# a second newer line" >> "$P/hooks/git/post-commit"
  OUT=$(cd "$D" && HOME="$X/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
  say "$RC/$(grep -c '^   No .flight-rules/conf, and none written' <<<"$OUT")" "0/1" "…and, the hooks not in git's index and no conf, the --conf line"
  rm -rf "$X" "$P"
done

echo "The hooks folder at a checkout's top (review of 838b445, Codex R1):"
# core.hooksPath=. names the top itself: `:(top)` alone, since `:(top).` matches nothing.
# The git add names the files the update copied in: `:(top)` staged the whole working
# tree, a .orig set aside and an unrelated change included (second review of fe2aa94,
# F2, F4).
D=$(mkempty); for h in $FILES; do cp "$H/$h" "$D/" || die "could not copy $h"; done; chmod +x "$D"/*; echo one > "$D/notes"
git -C "$D" config user.email t@t.t; git -C "$D" config user.name t
git -C "$D" add -A && git -C "$D" -c core.hooksPath=/dev/null commit -qm "chore: hooks" || die "could not commit the hooks in $D"
git -C "$D" config core.hooksPath .; mkdir -p "$D/sub"; rm "$D/$CHAIN"
OUT=$(cd "$D/sub" && HOME="$D/fakehome" bash ../install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/git checkout $(git -C "$D" rev-parse HEAD) -- ':(top,literal)$CHAIN'" "core.hooksPath=., the chain file missing: exit 0, and the line that restores it"
(cd "$D/sub" && eval "$CMD") >/dev/null 2>&1
say "$(same "$D/$CHAIN" "$H/$CHAIN")" "same" "…which, run from a subfolder, puts it back"
P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"; echo "# a newer release's line" >> "$P/hooks/git/pre-commit"
echo two >> "$D/notes"; own "$D/pre-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')
say "$(head -1 <<<"$OUT")/$ADD/$([ -f "$D/pre-commit.orig" ] && echo kept)" "0/git add -- ':(top,literal)pre-commit' ':(top,literal)post-commit'/kept" "…an update, a project's pre-commit set aside: exit 0, the git add names the two files copied in, and pre-commit.orig is kept"
(cd "$D/sub" && eval "$ADD") >/dev/null 2>&1
say "$(git -C "$D" diff --cached --name-only | tr '\n' ' ')" "post-commit pre-commit " "…which, pasted from a subfolder, stages those two: not pre-commit.orig, not the change to notes"
# The --conf check reads pre-merge-commit at the top: committed, no line.
say "$(head -1 <<<"$OUT")/$(grep -c 'No .flight-rules/conf' <<<"$OUT")" "0/0" "…and, the hooks committed and no conf, no --conf line"
git -C "$D" -c core.hooksPath=/dev/null commit -qam "chore: update" || die "could not commit the update in $D"
# A linked worktree's top, inside the main checkout, named from the main checkout.
git -C "$D" -c core.hooksPath=/dev/null worktree add -q "$D/wt" -b w || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D/wt"; echo "# a second newer line" >> "$P/hooks/git/post-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
ADD=$(grep -E '^   (cd .* && )?git add -- ' <<<"$OUT" | sed 's/^   //')
say "$(head -1 <<<"$OUT")/$ADD" "0/cd $D/wt && git add -- ':(top,literal)post-commit'" "core.hooksPath a linked worktree's top: exit 0, and the git add run there, naming the file copied in"
(cd "$D" && eval "$ADD") >/dev/null 2>&1
say "$(git -C "$D/wt" diff --cached --name-only)" "post-commit" "…which, pasted in the main checkout, stages the updated hook in the worktree"
rm -rf "$D" "$P"

echo "Entries of git worktree list that are no checkout (review of 838b445, R6):"
# A bare repository's own entry: a folder inside it is in no checkout, so the update
# says to commit it in that folder's own repository, with no git add.
X=$(tmpd); mkdir -p "$X/fakehome"; git init -q "$X/src" && git -C "$X/src" -c user.name=t -c user.email=t@t.t commit -q --allow-empty -m one \
  && git clone -q --bare "$X/src" "$X/b.git" && git -C "$X/b.git" worktree add -q "$X/wt" -b w >/dev/null 2>&1 || die "could not build the bare repository in $X"
mkdir -p "$X/b.git/fr-hooks"; for h in $FILES; do cp "$H/$h" "$X/b.git/fr-hooks/" || die "could not copy $h"; done; chmod +x "$X"/b.git/fr-hooks/*
git -C "$X/b.git" config core.hooksPath "$X/b.git/fr-hooks"
P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"
OUT=$(cd "$X/wt" && HOME="$X/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
say "$RC/$(grep -c "commit them all in that folder's own repository" <<<"$OUT")/$(grep -cE 'checkout that holds them|git add' <<<"$OUT")" "0/1/0" "a folder in a bare repository, from its linked worktree: exit 0, commit it in that folder's own repository, no git add"
rm -rf "$X" "$P"
# A worktree whose folder is gone, still listed: the folder in this checkout is named as
# before.
D=$(mkrepo); commit_hooks "$D"; mkdir -p "$D/sub"; G=$(tmpd)
git -C "$D" worktree add -q "$G/gone" -b gone || die "could not add the worktree"; rm -rf "$G"
say "$(git -C "$D" worktree list --porcelain | grep -c '^prunable')" "1" "(fixture: the worktree whose folder is gone is still listed)"
rm "$D/.flight-rules/hooks/$CHAIN"
# In posix mode a command substitution keeps set -e: a failed cd there ended the run,
# exit 1 and nothing said (second review of fe2aa94, F1).
for pc in "" POSIXLY_CORRECT=1; do
  OUT=$(cd "$D/sub" && env HOME="$D/fakehome" $pc bash ../.flight-rules/hooks/install.sh 2>&1); RC=$?
  CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
  say "$RC/$CMD" "0/git checkout $(git -C "$D" rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "a worktree whose folder is gone, listed${pc:+, under $pc}: exit 0, and the restore line from this checkout's top"
done
rm -rf "$D"

echo "Another checkout's history is read with GIT_DIR cleared, this checkout's is not (second review of fe2aa94, F7):"
# A repository found only through GIT_DIR and GIT_WORK_TREE, with no .git in its tree:
# cleared, nothing finds it, and the restore line is lost.
R=$(tmpd); mkdir -p "$R/wt" "$R/fakehome"; git init -q --bare "$R/repo.git" || die "git init failed in $R"
gx() { (cd "$R/wt" && GIT_DIR="$R/repo.git" GIT_WORK_TREE="$R/wt" git -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t.t "$@"); }
gx config core.bare false; mkdir -p "$R/wt/.flight-rules/hooks"; for h in $FILES; do cp "$H/$h" "$R/wt/.flight-rules/hooks/" || die "could not copy $h"; done
gx add .flight-rules/hooks && gx commit -qm "chore: hooks" || die "could not commit the hooks in $R"
gx config core.hooksPath .flight-rules/hooks; rm "$R/wt/.flight-rules/hooks/$CHAIN"
OUT=$(cd "$R/wt" && HOME="$R/fakehome" GIT_DIR="$R/repo.git" GIT_WORK_TREE="$R/wt" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/git checkout $(gx rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "a repository found through GIT_DIR alone: exit 0, and the restore line"
rm -rf "$R"

echo "The --conf line is for this checkout's hooks only (second review of fe2aa94, F7):"
# From the main checkout, core.hooksPath a folder in a linked worktree, not in git's index
# there or here, and no conf: the conf would be this checkout's, and its hooks are not
# what was updated.
D=$(mkempty); git -C "$D" -c user.name=t -c user.email=t@t.t commit -q --allow-empty -m one || die "could not commit in $D"
git -C "$D" -c core.hooksPath=/dev/null worktree add -q "$D/wt" -b w || die "could not add the worktree"
mkdir -p "$D/wt/custom"; for h in $FILES; do cp "$H/$h" "$D/wt/custom/" || die "could not copy $h"; done; chmod +x "$D"/wt/custom/*
git -C "$D" config core.hooksPath "$D/wt/custom"; P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(grep -c "commit them all in the checkout that holds them, $D/wt, so" <<<"$OUT")/$(grep -c 'No .flight-rules/conf' <<<"$OUT")" "0/1/0" "the folder in a linked worktree, uncommitted, no conf: exit 0, commit in that checkout, and no --conf line"
rm -rf "$D" "$P"

echo "--this-checkout from a linked worktree reads a first install from the copy it writes to (docs review round 17, R1):"
# core.hooksPath an absolute path into the main checkout; the run updates the worktree's
# own copy. Read from the main checkout's folder alone, a complete worktree copy got a
# conf, and one that had lost pre-merge-commit none.
for c in worktree main; do
  D=$(mkrepo); commit_hooks "$D"; W="$D/.flight-rules/worktrees/wt"
  git -C "$D" -c core.hooksPath=/dev/null worktree add -q "$W" -b feature/wt || die "could not add the worktree"
  git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"; P=$(withtpl)
  case "$c" in
    worktree) rm "$W/.flight-rules/hooks/pre-merge-commit"; want=written; what="the worktree's copy without pre-merge-commit, the main checkout's complete: exit 0, pre-merge-commit copied in, and the conf written, a first install there" ;;
    main) rm "$D/.flight-rules/hooks/pre-merge-commit"; want=none; what="the main checkout's copy without pre-merge-commit, the worktree's complete: exit 0, pre-merge-commit there, and no conf written" ;;
  esac
  OUT=$(cd "$W" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" --this-checkout 2>&1); RC=$?
  say "$RC/$([ -e "$W/.flight-rules/hooks/pre-merge-commit" ] && echo there)/$(has_conf "$W")" "0/there/$want" "$what"
  rm -rf "$D" "$P"
done

echo "From a linked worktree, the main checkout's history chosen as Q4 chooses it (Z1 of #224 crossed with D2's Q4, V2):"
# The folder in the main checkout, whose history has a change made in a merge (differing
# from both parents), then a deletion; the worktree's HEAD is older than both. The line
# names the main checkout's commit, read there, and pasted in the worktree puts back the
# file as that history has it.
D=$(mkrepo); commit_hooks "$D"; W="$D/.flight-rules/worktrees/wt"; G="git -C $D -c core.hooksPath=/dev/null"
$G worktree add -q "$W" -b feature/wt || die "could not add the worktree"
$G checkout -qb side && echo "# side" >> "$D/.flight-rules/hooks/$CHAIN" && $G commit -qam side || die "could not commit side in $D"
$G checkout -q main && echo "# main" >> "$D/.flight-rules/hooks/$CHAIN" && $G commit -qam main || die "could not commit main in $D"
$G merge -q side >/dev/null 2>&1; { cat "$H/$CHAIN"; echo "# resolved"; } > "$D/.flight-rules/hooks/$CHAIN"
$G add ".flight-rules/hooks/$CHAIN" && $G commit -qm "merge side" || die "could not commit the merge in $D"
cp "$D/.flight-rules/hooks/$CHAIN" "$D/fakehome/want-merge"
git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"; rm "$D/.flight-rules/hooks/$CHAIN"
OUT=$(cd "$W" && HOME="$D/fakehome" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/cd $D && git checkout $(git -C "$D" rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "the last change made in a merge in the main checkout: exit 0, and the line names the merge, after a cd there"
(cd "$W" && eval "$CMD") >/dev/null 2>&1
say "$(same "$D/.flight-rules/hooks/$CHAIN" "$D/fakehome/want-merge")" "same" "…which, pasted in the worktree, puts the merge's file back in the main checkout"
echo "# last" >> "$D/.flight-rules/hooks/$CHAIN"; cp "$D/.flight-rules/hooks/$CHAIN" "$D/fakehome/want-last"
$G commit -qam last && LAST=$($G rev-parse HEAD) && $G rm -q ".flight-rules/hooks/$CHAIN" && $G commit -qm deleted || die "could not commit the deletion in $D"
OUT=$(cd "$W" && HOME="$D/fakehome" bash .flight-rules/hooks/install.sh 2>&1); RC=$?
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD" "0/cd $D && git checkout $LAST -- ':(top,literal).flight-rules/hooks/$CHAIN'" "…then committed and deleted there: exit 0, and the line names the deletion's first parent"
(cd "$W" && eval "$CMD") >/dev/null 2>&1
say "$(same "$D/.flight-rules/hooks/$CHAIN" "$D/fakehome/want-last")" "same" "…which, pasted in the worktree, puts the file as last committed back in the main checkout"
rm -rf "$D"


echo "core.hooksPath=. is in the repository, for the sync, --this-checkout and the worktree guard too (#226, P5):"
# `inside` wanted a path beneath the top: the sync and --this-checkout stopped with
# "outside this repository", exit 1, and from a linked worktree the plain form, its
# guard blind to the main checkout's top, wrote into the main checkout.
D=$(mkempty); git -C "$D" config user.email t@t.t; git -C "$D" config user.name t
C="$D/fakehome/.claude/plugins/cache/mp/flight-rules/0.0.1/hooks/git"; mkdir -p "$C"
for h in $FILES; do cp "$H/$h" "$D/" || die "could not copy $h"; done
{ cat "$H/pre-rebase"; echo "# flight-rules 0.0.1"; } > "$C/pre-rebase" && cp "$C/pre-rebase" "$D/pre-rebase" && chmod +x "$D"/* || die "could not make pre-rebase stale in $D"
git -C "$D" add -A && git -C "$D" -c core.hooksPath=/dev/null commit -qm "chore: hooks" || die "could not commit the hooks in $D"
git -C "$D" config core.hooksPath .; P=$(withtpl)
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(grep -c 'outside this repository' <<<"$OUT")/$(same "$D/pre-rebase" "$H/pre-rebase")/$(grep -cxF "   git add -- ':(top,literal)pre-rebase'" <<<"$OUT")" "0/0/same/1" "core.hooksPath=., --stale-only: exit 0, not called outside, the stale hook synced, with its git add"
cp "$C/pre-rebase" "$D/pre-rebase"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --this-checkout)
say "$(head -1 <<<"$OUT")/$(grep -c 'outside this repository' <<<"$OUT")/$(same "$D/pre-rebase" "$H/pre-rebase")" "0/0/same" "…and with --this-checkout: exit 0, not called outside, synced"
# The main checkout's top, absolute, from a linked worktree: the guard refuses the plain
# form, and --this-checkout updates the worktree's own copy, at its top.
cp "$C/pre-rebase" "$D/pre-rebase"; G=$(tmpd)
git -C "$D" -c core.hooksPath=/dev/null worktree add -q "$G/wt" -b w || die "could not add the worktree"
git -C "$D" config core.hooksPath "$D"; MAINSUM=$(cksum < "$D/pre-rebase")
OUT=$(cd "$G/wt" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
say "$RC/$(grep -c "is in the main checkout, $D — not written from this worktree" <<<"$OUT")/$(cksum < "$D/pre-rebase")" "1/1/$MAINSUM" "core.hooksPath the main checkout's top, the plain form from a linked worktree: refused, the main checkout's copy untouched"
OUT=$(cd "$G/wt" && HOME="$D/fakehome" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --this-checkout 2>&1); RC=$?
say "$RC/$(grep -c "updating this checkout's copy, its top" <<<"$OUT")/$(same "$G/wt/pre-rebase" "$H/pre-rebase")/$(cksum < "$D/pre-rebase")" "0/1/same/$MAINSUM" "…and --stale-only --this-checkout there: exit 0, the worktree's own copy synced, the main checkout's untouched"
rm -rf "$D" "$G" "$P"

echo "A case-different spelling of the hooks folder, on a case-insensitive volume (#226, P6):"
# bash's pwd -P keeps the case typed: core.hooksPath=.Flight-Rules/hooks made pathspecs
# that git matched to nothing — no restore line, the --conf line over committed hooks,
# a git add that staged nothing.
D=$(mkrepo); commit_hooks "$D"
if [ ! -d "$D/.FLIGHT-RULES/hooks" ]; then
  echo "  ⏭️  skipped — this volume is case-sensitive, so no other spelling names the folder"
else
  git -C "$D" config core.hooksPath .Flight-Rules/hooks; rm "$D/.flight-rules/hooks/$CHAIN"
  OUT=$(run "$D" .flight-rules/hooks/install.sh)
  CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
  say "$(head -1 <<<"$OUT")/$CMD" "0/git checkout $(git -C "$D" rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "core.hooksPath=.Flight-Rules/hooks, the chain file missing: exit 0, and the restore line in the folder's own spelling"
  (cd "$D" && eval "$CMD") >/dev/null 2>&1
  say "$(same "$D/.flight-rules/hooks/$CHAIN" "$H/$CHAIN")" "same" "…which puts it back"
  P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"
  OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
  ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')
  say "$(head -1 <<<"$OUT")/$(grep -c 'No .flight-rules/conf' <<<"$OUT")/$ADD" "0/0/git add -- ':(top,literal).flight-rules/hooks'" "…an update: exit 0, no --conf line over the committed hooks, and the git add in the folder's own spelling"
  (cd "$D" && eval "$ADD") >/dev/null 2>&1
  say "$(git -C "$D" diff --cached --name-only)" ".flight-rules/hooks/post-commit" "…which stages the updated hook"
  rm -rf "$P"
fi
rm -rf "$D"

echo "The checkout's top spelled in another case, on a case-insensitive volume (review of f2ed612, F1):"
# Each compared path is read one way (phys). Read by bash's builtin, a top spelled in
# another case (here through GIT_WORK_TREE) against a resolved path: a first install wrote
# core.hooksPath as an absolute path in that spelling into the shared config, the restore
# line took this checkout for another and led with a cd, and the sync refused the hooks
# as the main checkout's.
X=$(tmpd); mkdir -p "$X/Work Tree" "$X/fakehome"
if [ ! -d "$X/WORK TREE" ]; then
  echo "  ⏭️  skipped — this volume is case-sensitive, so no other spelling names the top"
else
  W="$X/Work Tree"; git -C "$W" init -q -b main || die "git init failed in $W"
  git -C "$W" config user.email t@t.t; git -C "$W" config user.name t
  cased() { (cd "$X" && HOME="$X/fakehome" GIT_DIR="$W/.git" GIT_WORK_TREE="$X/WORK TREE" bash "$@" 2>&1); }
  P=$(mkplugin)
  OUT=$(cased "$P/hooks/git/install.sh" --from "$P/hooks/git"); RC=$?
  say "$RC/$(git -C "$W" config core.hooksPath)" "0/.flight-rules/hooks" "a first install: exit 0, and core.hooksPath stored relative, not as an absolute path in the typed spelling"
  git -C "$W" add -A && git -C "$W" -c core.hooksPath=/dev/null commit -qm "chore: hooks" || die "could not commit the hooks in $W"
  rm "$W/.flight-rules/hooks/$CHAIN"
  OUT=$(cased "$W/.flight-rules/hooks/install.sh"); RC=$?
  CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
  say "$RC/$CMD" "0/git checkout $(git -C "$W" rev-parse HEAD) -- ':(top,literal).flight-rules/hooks/$CHAIN'" "…the chain file missing: exit 0, and the restore line for this checkout, no cd"
  git -C "$W" checkout -q -- .flight-rules/hooks || die "could not restore the hooks in $W"
  rm "$W/.flight-rules/hooks/pre-rebase"
  OUT=$(cased "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only); RC=$?
  say "$RC/$(grep -c 'is in the main checkout' <<<"$OUT")/$(grep -c '^   synced pre-rebase' <<<"$OUT")/$(grep -cxF "   git add -- ':(top,literal).flight-rules/hooks'" <<<"$OUT")" "0/0/1/1" "…--stale-only: exit 0, not taken for the main checkout, the missing hook synced, with its git add"
  # A linked worktree whose GIT_DIR is spelled in another case lists the main checkout in
  # that spelling: the guard compared it with the hooks path in the folder's own and saw
  # two places, and the plain form wrote into the main checkout. In 0.29.0 too (review
  # of 1a5cf53, Fable G1/G2; closed by phys, review of f2ed612, F1).
  git -C "$W" -c core.hooksPath=/dev/null worktree add -q "$X/lw" -b lw || die "could not add the worktree"
  git -C "$W" config core.hooksPath "$W/.flight-rules/hooks"; echo "# stale" >> "$W/.flight-rules/hooks/pre-rebase"; MAINSUM=$(cksum < "$W/.flight-rules/hooks/pre-rebase")
  OUT=$(cd "$X/lw" && HOME="$X/fakehome" GIT_DIR="$X/WORK TREE/.git/worktrees/lw" GIT_WORK_TREE="$X/lw" bash "$P/hooks/git/install.sh" --from "$P/hooks/git" 2>&1); RC=$?
  say "$RC/$(grep -c 'is in the main checkout' <<<"$OUT")/$(cksum < "$W/.flight-rules/hooks/pre-rebase")" "1/1/$MAINSUM" "a linked worktree whose GIT_DIR is spelled in another case, the plain form: refused, the main checkout's hook unchanged"
  rm -rf "$P"
fi
rm -rf "$X"

echo "A hooks folder whose name holds glob characters is named literally (#226):"
# Without `literal`, a file's pathspec under hk[1]/ matched the same file under hk1/ as a
# glob: the index check found hk1/pre-merge-commit and left out the --conf line for hooks
# not yet in git's index. Each printed pathspec is literal too.
D=$(mkempty); git -C "$D" config user.email t@t.t; git -C "$D" config user.name t; mkdir -p "$D/hk[1]"
for h in $FILES; do cp "$H/$h" "$D/hk[1]/" || die "could not copy $h"; done; chmod +x "$D"/hk\[1\]/*
git -C "$D" add -A && git -C "$D" -c core.hooksPath=/dev/null commit -qm "chore: hooks" || die "could not commit the hooks in $D"
git -C "$D" config core.hooksPath 'hk[1]'; rm "$D/hk[1]/$CHAIN"
OUT=$(run "$D" "hk[1]/install.sh")
CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$(head -1 <<<"$OUT")/$CMD" "0/git checkout $(git -C "$D" rev-parse HEAD) -- ':(top,literal)hk[1]/$CHAIN'" "core.hooksPath=hk[1], the chain file missing: exit 0, and the restore line, literal"
(cd "$D" && eval "$CMD") >/dev/null 2>&1
say "$(same "$D/hk[1]/$CHAIN" "$H/$CHAIN")" "same" "…which puts it back"
P=$(withtpl); echo "# a newer release's line" >> "$P/hooks/git/post-commit"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
ADD=$(grep -E '^   git add -- ' <<<"$OUT" | sed 's/^   //')
say "$(head -1 <<<"$OUT")/$ADD" "0/git add -- ':(top,literal)hk[1]'" "…an update: exit 0, and the git add, literal"
(cd "$D" && eval "$ADD") >/dev/null 2>&1
say "$(git -C "$D" diff --cached --name-only)" "hk[1]/post-commit" "…which stages the updated hook"
rm -rf "$D"
E=$(mkempty); git -C "$E" config user.email t@t.t; git -C "$E" config user.name t; mkdir -p "$E/hk[1]" "$E/hk1"
for h in $FILES; do cp "$H/$h" "$E/hk[1]/" || die "could not copy $h"; done; chmod +x "$E"/hk\[1\]/*; cp "$H/pre-merge-commit" "$E/hk1/"
git -C "$E" add hk1 && git -C "$E" -c core.hooksPath=/dev/null commit -qm "chore: hk1" || die "could not commit hk1 in $E"
git -C "$E" config core.hooksPath 'hk[1]'
OUT=$(run "$E" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(grep -c '^   No .flight-rules/conf, and none written' <<<"$OUT")" "0/1" "hk[1]'s hooks not in git's index, hk1/pre-merge-commit committed, no conf: exit 0, and the --conf line"
rm -rf "$E" "$P"

echo "A relative GIT_DIR and GIT_WORK_TREE exported from a subfolder (#226):"
# The --conf line's index check ran with -C to the top, where ../.git named nothing: it
# failed, and the line was printed over committed hooks.
D=$(mkrepo); commit_hooks "$D"; mkdir -p "$D/sub"; git -C "$D" config --unset core.hooksPath
OUT=$(cd "$D/sub" && HOME="$D/fakehome" GIT_DIR=../.git GIT_WORK_TREE=.. bash ../.flight-rules/hooks/install.sh 2>&1); RC=$?
say "$RC/$(grep -c 'No .flight-rules/conf' <<<"$OUT")/$(git -C "$D" config core.hooksPath)" "0/0/.flight-rules/hooks" "the hooks committed, no conf: exit 0, wired, and no --conf line"
rm -rf "$D"

echo "Something at a file's path that is not a file is named, and nothing copied into it (#226; review of f2ed612, F7, A-F2):"
# The sync moved the new file into a directory, or a link to one, said "synced" and
# exited 0, the file still not there. Each is named for what it is; the restore message
# says to remove it first, as each way of restoring leaves it in place.
P=$(mkplugin)
for kind in directory link; do
  D=$(mkrepo); commit_hooks "$D"; mkdir -p "$D/sub"; X=$(tmpd); rm "$D/.flight-rules/hooks/$CHAIN"
  if [ "$kind" = directory ]; then mkdir "$D/.flight-rules/hooks/$CHAIN"; X="$D/.flight-rules/hooks/$CHAIN"; want="a directory, not a file"
  else ln -s "$X" "$D/.flight-rules/hooks/$CHAIN"; want="a link to a directory, not a file"; fi
  make_stale "$D" pre-rebase
  OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
  say "$(head -1 <<<"$OUT")/$(grep -cxF "   $CHAIN: $want — left alone, nothing copied into it; remove it, then run this again" <<<"$OUT")/$(grep -c "synced $CHAIN" <<<"$OUT")/$(ls -A "$X" | wc -l | tr -d ' ')/$(same "$D/.flight-rules/hooks/pre-rebase" "$H/pre-rebase")" "0/1/0/0/same" "a $kind at the chain file's path, --stale-only: exit 0, named as $want and left alone, nothing copied into it, the stale hook synced"
  say "$(head -1 <<<"$OUT")/$(grep -c "^⚠️  .*/$CHAIN is $want, and the hooks here source it .* Remove it first, then restore the file, then commit it with the hooks\.$" <<<"$OUT")" "0/1" "…and the restore message names it and says to remove it first"
  CMD=$(grep -A1 "From the history of HEAD in the checkout that holds the hooks folder" <<<"$OUT" | tail -1 | sed 's/^   //')
  rm -rf "$D/.flight-rules/hooks/$CHAIN"; (cd "$D/sub" && eval "$CMD") >/dev/null 2>&1; RC=$?
  say "$RC/$(same "$D/.flight-rules/hooks/$CHAIN" "$H/$CHAIN")" "0/same" "…and, once it is removed, the restore line run as printed from a subfolder puts the file back"
  rm -rf "$D"; [ "$kind" = directory ] || rm -rf "$X"
done
# A FIFO is not called a directory.
D=$(mkrepo); rm "$D/.flight-rules/hooks/post-commit"; mkfifo "$D/.flight-rules/hooks/post-commit" || die "could not make a FIFO in $D"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
say "$(head -1 <<<"$OUT")/$(grep -cxF "   post-commit: not a regular file (a FIFO or a socket, for one) — left alone, nothing copied into it; remove it, then run this again" <<<"$OUT")/$(grep -c 'directory' <<<"$OUT")" "0/1/0" "a FIFO at a pass-through's path, --stale-only: exit 0, named as not a regular file, not as a directory"
rm -rf "$D"
# A run that writes nothing does not send the person to run it again.
D=$(mkrepo); rm "$D/.flight-rules/hooks/$CHAIN"; mkdir "$D/.flight-rules/hooks/$CHAIN"; make_stale "$D" pre-rebase
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only --check-only)
say "$(head -1 <<<"$OUT")/$(grep -cxF "   $CHAIN: a directory, not a file — left alone; this run writes nothing, and no update can put the file there until it is removed" <<<"$OUT")/$(grep -c 'run this again' <<<"$OUT")" "3/1/0" "--check-only, a directory at the chain file's path: exit 3 (pre-rebase behind), named, and not told to run this again"
rm -rf "$D"
# One of the seven: one message, the run refused before anything is written. It said
# "remove it" and "is missing — copy it in", the other files already copied.
D=$(mkrepo); rm "$D/.flight-rules/hooks/pre-rebase"; mkdir "$D/.flight-rules/hooks/pre-rebase"; make_stale "$D" post-commit; PC=$(cksum < "$D/.flight-rules/hooks/post-commit")
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git")
say "$(head -1 <<<"$OUT")/$(grep -cxF "   pre-rebase: a directory, not a file, in $D/.flight-rules/hooks, and git needs the file to run its check — remove it, then run this again" <<<"$OUT")/$(grep -c 'Nothing was written' <<<"$OUT")/$(grep -c 'is missing' <<<"$OUT")/$(cksum < "$D/.flight-rules/hooks/post-commit")" "1/1/1/0/$PC" "a directory at pre-rebase, a full install: refused, one message, nothing written (the stale post-commit kept)"
# The plain install: removed, the file is missing, which a plain install does not copy
# in, so "run this again" failed with "missing" (review of 1a5cf53, Gemini F2). The way
# to put it back, run as printed from a subfolder once the directory is gone.
OUT=$(run "$D" .flight-rules/hooks/install.sh)
say "$(head -1 <<<"$OUT")/$(grep -cxF "❌ $D/.flight-rules/hooks/pre-rebase is a directory, not a file — remove it, then put the file back, from git if it is committed there, or with flight-rules' install:" <<<"$OUT")/$(grep -cxF "   bash <flight-rules>/hooks/git/install.sh --from <flight-rules>/hooks/git" <<<"$OUT")/$(grep -c 'is missing' <<<"$OUT")" "1/1/1/0" "…and the plain install there, from a copy with no template beside it: exit 1, named as a directory, the placeholder install line"
Q=$(withtpl); OUT=$(run "$D" "$Q/hooks/git/install.sh")
CMD=$(grep -A1 "remove it, then put the file back" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$(head -1 <<<"$OUT")/$CMD" "1/bash $Q/hooks/git/install.sh --from $Q/hooks/git" "…from the plugin's install.sh, no --from: exit 1, its own install line"
rm -rf "$D/.flight-rules/hooks/pre-rebase"; mkdir -p "$D/sub"; (cd "$D/sub" && HOME="$D/fakehome" eval "$CMD") >/dev/null 2>&1; RC=$?
say "$RC/$(same "$D/.flight-rules/hooks/pre-rebase" "$H/pre-rebase")" "0/same" "…which, the directory removed, puts pre-rebase back, run as printed from a subfolder"
rm -rf "$D" "$Q"
# From a linked worktree, the hooks folder in the main checkout: the line, printed bare,
# hit the refusal to write into the main checkout from a worktree (review of 92106c7,
# Gemini F1). It runs there, after a cd, with the branch caveat, as the restore lines do.
D=$(mkrepo); commit_hooks "$D"; G=$(tmpd); Q=$(withtpl)
git -C "$D" -c core.hooksPath=/dev/null worktree add -q "$G/wt" -b w || die "could not add the worktree"
mkdir -p "$G/wt/sub"; git -C "$D" config core.hooksPath "$D/.flight-rules/hooks"
rm "$D/.flight-rules/hooks/pre-rebase"; mkdir "$D/.flight-rules/hooks/pre-rebase"
OUT=$(cd "$G/wt/sub" && HOME="$D/fakehome" bash "$Q/hooks/git/install.sh" 2>&1); RC=$?
CMD=$(grep -A1 "remove it, then put the file back" <<<"$OUT" | tail -1 | sed 's/^   //')
say "$RC/$CMD/$(grep -cxF "   Run there on a branch you can commit to, not a protected one." <<<"$OUT")" "1/cd $D && bash $Q/hooks/git/install.sh --from $Q/hooks/git/1" "…from a linked worktree, the folder in the main checkout: exit 1, the line after a cd there, and the branch caveat"
rm -rf "$D/.flight-rules/hooks/pre-rebase"; (cd "$G/wt/sub" && HOME="$D/fakehome" eval "$CMD") >/dev/null 2>&1; RC=$?
say "$RC/$(same "$D/.flight-rules/hooks/pre-rebase" "$H/pre-rebase")" "0/same" "…which, the directory removed, puts pre-rebase back in the main checkout, run as printed from the worktree's subfolder"
rm -rf "$D" "$G" "$Q"
# --stale-only puts no missing install.sh back, so "run this again" over a directory
# there restored nothing (review of 1a5cf53, Gemini F4): the cp that does.
D=$(mkrepo); rm "$D/.flight-rules/hooks/install.sh"; mkdir "$D/.flight-rules/hooks/install.sh" "$D/sub"
OUT=$(run "$D" "$P/hooks/git/install.sh" --from "$P/hooks/git" --stale-only)
CP=$(sed -n 's/^   install.sh: a directory, not a file — left alone, nothing copied into it; remove it, then copy it in (--stale-only puts no missing install.sh back): \(cp .*\)$/\1/p' <<<"$OUT")
say "$(head -1 <<<"$OUT")/$CP" "0/cp $P/hooks/git/install.sh $D/.flight-rules/hooks/" "a directory at install.sh, --stale-only: exit 0, and the cp that puts it back"
rmdir "$D/.flight-rules/hooks/install.sh"; (cd "$D/sub" && eval "$CP") >/dev/null 2>&1; RC=$?
say "$RC/$(same "$D/.flight-rules/hooks/install.sh" "$H/install.sh")" "0/same" "…which, the directory removed, puts it back, run as printed from a subfolder"
rm -rf "$D" "$P"

finish
