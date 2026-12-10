#!/usr/bin/env bash
# Tests for flight-rules-chain.sh — install adds, never displaces (#111). After its own
# check passes, a flight-rules hook runs the project's hook of the same name from where
# git would have read it: .git/hooks, a global or system core.hooksPath, or the local one install
# took over. In T1/T3, T8 and the L × H matrix, where the chain runs the project's hook,
# a real git command runs a hook that logs what it was given, and the log is compared
# with what the same hook got with flight-rules not installed; no other case makes that
# comparison. A system core.hooksPath is checked with commit-msg alone (T16, K3).
# An assertion that the project's hook did NOT run is paired, on the same run, with the
# command's exit status and the flight-rules hook's own log line: a hook that died before
# deciding also runs nothing.
# Run: ./chain.test.sh [<hooks/git dir under test>]   (no args, no network; throwaway repos)
set -uo pipefail
H="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../test-lib.sh" || exit 2
T=$(tmpd) || exit 2
trap 'rm -rf "$T"' EXIT
# The machine's own git config would decide where a project's hooks are: a global
# core.hooksPath is one of the places under test. GIT_CONFIG_SYSTEM=/dev/null as well as
# NOSYSTEM (Fable's review of the CI fixes, 2026-12-06): each `git config --system` the
# hooks and doctor ask by name sits behind a check of NOSYSTEM, and git asked by name
# reads the file whatever NOSYSTEM says, so /dev/null keeps the machine's file out should
# a read ever lose that check (git 2.32 and later, as for
# GIT_CONFIG_GLOBAL: an older git ignores both). A case that clears NOSYSTEM names a
# system file of its own.
export HOME="$T/home" GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null
unset FLIGHT_RULES_CHAIN_DEPTH FLIGHT_RULES_CHAIN_SEEN FLIGHT_RULES_OWN_CHECK FLIGHT_RULES_GO_AHEAD LC_ALL
mkdir -p "$HOME"; : > "$GIT_CONFIG_GLOBAL"
git config --global user.email t@t.t; git config --global user.name t; git config --global init.defaultBranch main
# No automatic maintenance: each commit here starts `git maintenance run --auto --detach`,
# which repacks in the background. Under load it ran after drive's two repacks, folded
# them into one pack, and the `gc --auto` that follows found nothing to do and ran no
# pre-auto-gc ("L2 pre-auto-gc … got '0/fired/differs: '", 3 cases in 1 of 20 runs
# with six suites at once). The cases' own `gc --auto` is explicit and still runs.
git config --global maintenance.auto false
LOG="$T/log"; export LOG

# The prologue, as each of flight-rules' six chained hooks carries it on line 2: read
# from commit-msg, so a change to it is the one tested.
prologue() { sed -n 2p "$H/commit-msg" | sed "s/= commit-msg ]/= $1 ]/"; }

# proj_hook <path> <tag> [<exit status>]: a project's own hook that logs its name, its
# arguments, a checksum of its input, the environment flight-rules might leak, and where
# it ran.
proj_hook() {
  mkdir -p "$(dirname "$1")" || die "could not make $(dirname "$1")"
  cat > "$1" <<EOS || die "could not write $1"
#!/bin/sh
in=\$(cat | cksum | tr ' \t' '::')
echo "RAN $2 \${0##*/} args=[\$*] stdin=\$in LC_ALL=\${LC_ALL-unset} OWN=\${FLIGHT_RULES_OWN_CHECK-unset} cwd=\$(pwd -P)" >> "\$LOG"
exit ${3:-0}
EOS
  chmod +x "$1"
}
# fake_own <dir> <name>: a flight-rules hook by hand — the prologue, then an own check
# that logs and exits FAKE_OWN_RC. It sets what pre-commit and others set (LC_ALL=C,
# set -e) so a leak into the project's hook shows.
fake_own() {
  { echo '#!/usr/bin/env bash'; prologue "$2"
    echo 'set -e; export LC_ALL=C'
    echo 'echo "OWN ${0##*/} args=[$*] depth=${FLIGHT_RULES_CHAIN_DEPTH-unset}" >> "$LOG"'
    echo 'exit "${FAKE_OWN_RC:-0}"'
  } > "$1/$2" && chmod +x "$1/$2" || die "could not write $1/$2"
}
# mk <name>: a repo at $T/<name> with one commit, its own .git checked.
mk() {
  local d="$T/$1"
  mkdir -p "$d" && git -C "$d" init -q || die "git init failed in $d"
  [ "$(git -C "$d" rev-parse --absolute-git-dir)" = "$d/.git" ] || die "$d is not a repository of its own"
  echo a > "$d/a"; git -C "$d" add a; git -C "$d" -c core.hooksPath=/dev/null commit -qm init || die "the first commit failed in $d"
  printf '%s' "$d"
}
# arm <repo> <hook>…: flight-rules' folder, .flight-rules/hooks, with the chain file and
# a hand-made hook for each name, wired as install.sh wires it.
arm() {
  local d="$1" h; shift
  mkdir -p "$d/.flight-rules/hooks" && cp "$H/flight-rules-chain.sh" "$d/.flight-rules/hooks/" || die "could not arm $d"
  for h in "$@"; do fake_own "$d/.flight-rules/hooks" "$h"; done
  git -C "$d" config core.hooksPath .flight-rules/hooks
}
# commit_in <dir> → $RC, $ERR (stderr), the log cleared first.
commit_in() { : > "$LOG"; echo "x$RANDOM" >> "$1/a"; ERR=$(cd "$1" && git commit -qam "feat: c" 2>&1 >/dev/null); RC=$?; }
nran() { grep -c "^RAN $1 $2 " "$LOG"; }
nown() { grep -c "^OWN $1 " "$LOG"; }
line() { grep "^RAN $1 $2 " "$LOG"; }

echo "T1/T3 — commit-msg, wired by hand: the project's hook runs once, given what it was given before:"
# The baseline is the same hook run by git with flight-rules not installed.
for L in L1 L2 L3 L4; do
  D=$(mk "t1$L")
  case $L in
    L1) proj_hook "$D/.git/hooks/commit-msg" p; key=default ;;
    L2) proj_hook "$T/g$L/commit-msg" p; git config --global core.hooksPath "$T/g$L"; key=default ;;
    L3) proj_hook "$D/.githooks/commit-msg" p; git -C "$D" config core.hooksPath .githooks; key=.githooks ;;
    L4) proj_hook "$T/abs$L/commit-msg" p; git -C "$D" config core.hooksPath "$T/abs$L"; key="$T/abs$L" ;;
  esac
  commit_in "$D"; before=$(line p commit-msg); bn=$(nran p commit-msg)
  arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks "$key"
  commit_in "$D"
  say "$RC/$(nown commit-msg)/$(nran p commit-msg)" "0/1/1" "$L: commit exits 0, flight-rules' commit-msg ran once, the project's once"
  say "$bn" "1" "$L: …and it ran once with flight-rules not installed too"
  say "$(line p commit-msg)" "$before" "$L: …with the arguments, environment and directory it had before"
  say "$(grep -c 'OWN=unset' "$LOG")/$(grep -c 'LC_ALL=unset' "$LOG")" "1/1" "$L: …no FLIGHT_RULES_OWN_CHECK and no LC_ALL=C from flight-rules' check"
  say "$(grep '^OWN' "$LOG" | sed 's/.*depth=//')" "unset" "$L: …and the own check ran before the depth was set"
  [ "$(sed -n 1p "$LOG" | cut -d' ' -f1)" = OWN ] && ok "$L: flight-rules' check ran first" || bad "$L: flight-rules' check ran first (log: $(tr '\n' '|' < "$LOG"))"
  git config --global --unset core.hooksPath 2>/dev/null
done

echo "L5 — a recorded folder, relative, from a linked worktree:"
D=$(mk t1L5); proj_hook "$D/.githooks/commit-msg" p; arm "$D" commit-msg
git -C "$D" add .githooks .flight-rules && git -C "$D" -c core.hooksPath=/dev/null commit -qm hooks || die "could not commit the hooks in $D"
git -C "$D" config flight-rules.projectHooks .githooks
git -C "$D" worktree add -q "$T/t1L5wt" -b wt 2>/dev/null || die "could not add the worktree"
proj_hook "$T/t1L5wt/.githooks/commit-msg" w   # the worktree's own copy, as git would resolve .githooks there
commit_in "$T/t1L5wt"
say "$RC/$(nown commit-msg)/$(nran w commit-msg)/$(nran p commit-msg)" "0/1/1/0" "commit exits 0, flight-rules' ran, the worktree's .githooks/commit-msg ran, not the main checkout's"
say "$(grep "^RAN w" "$LOG" | sed 's/.*cwd=//')" "$T/t1L5wt" "…from the worktree's top"

echo "L6, L7 — key unset, or off: nothing chained, the commit goes ahead:"
for key in unset off; do
  # A folder named off too: off is a word, not a folder that happens to be missing.
  D=$(mk "t1$key"); proj_hook "$D/.git/hooks/commit-msg" p; proj_hook "$D/off/commit-msg" p; arm "$D" commit-msg
  [ "$key" = unset ] || git -C "$D" config flight-rules.projectHooks "$key"
  commit_in "$D"
  say "$RC/$(nown commit-msg)/$(nran p commit-msg)" "0/1/0" "key $key: commit exits 0, flight-rules' ran, the project's did not"
  say "$(grep '^OWN' "$LOG" | sed 's/.*depth=//')" "unset" "key $key: …and no depth was set"
done

echo "T10 — a global folder is followed as it changes; one that names nothing chains nothing:"
D=$(mk t10); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default
proj_hook "$T/g1/commit-msg" g1; proj_hook "$T/g2/commit-msg" g2
git config --global core.hooksPath "$T/g1"; commit_in "$D"
say "$RC/$(nown commit-msg)/$(nran g1 commit-msg)/$(nran g2 commit-msg)" "0/1/1/0" "global g1: g1's ran"
git config --global core.hooksPath "$T/g2"; commit_in "$D"
say "$RC/$(nown commit-msg)/$(nran g1 commit-msg)/$(nran g2 commit-msg)" "0/1/0/1" "changed to g2 after install: g2's ran, g1's did not"
git config --global core.hooksPath "$T/gone"; commit_in "$D"
say "$RC/$(nown commit-msg)/$(grep -c '^RAN' "$LOG")/${ERR:-quiet}" "0/1/0/quiet" "changed to a folder that is not there: exit 0, flight-rules' ran, nothing else, nothing said"
git config --global --unset core.hooksPath
D=$(mk t10b); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks "$T/nowhere"; commit_in "$D"
say "$RC/$(nown commit-msg)/$(grep -c '^RAN' "$LOG")/${ERR:-quiet}" "0/1/0/quiet" "a recorded folder that is gone: exit 0, flight-rules' ran, nothing said"

echo "T11 — no loops:"
# Two cases below are caught the first time only where ps gives a process's parent. A ps
# that refuses `-o ppid=,ucomm= -p` (BusyBox's, on Alpine) gives none, and the depth stops
# them at five hops, as hooks/README.md says; each case expects what this machine's ps
# can do (0.30.0 pre-review: 228/2 on Alpine).
read -r _pp _ <<<"$(ps -o ppid=,ucomm= -p $$ 2>/dev/null)"
case "$_pp" in ''|*[!0-9]*) PS_WALKS=0; echo "  ℹ️  this ps gives no parent: the two call-back cases expect the stop at five hops" ;; *) PS_WALKS=1 ;; esac
D=$(mk t11a); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks .flight-rules/hooks; commit_in "$D"
say "$RC/$(nown commit-msg)/${ERR:-quiet}" "0/1/quiet" "key names flight-rules' own folder: its hook ran once, nothing said"
D=$(mk t11b); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default
ln -s ../../.flight-rules/hooks/commit-msg "$D/.git/hooks/commit-msg" || die "could not link"
commit_in "$D"
say "$RC/$(nown commit-msg)/${ERR:-quiet}" "0/1/quiet" ".git/hooks/commit-msg is a link to flight-rules': it ran once, nothing said"
D=$(mk t11c); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default
printf '#!/bin/sh\necho "WRAP $FLIGHT_RULES_CHAIN_DEPTH" >> "$LOG"\nexec .flight-rules/hooks/commit-msg "$@"\n' > "$D/.git/hooks/commit-msg"; chmod +x "$D/.git/hooks/commit-msg"
commit_in "$D"
if [ "$PS_WALKS" = 1 ]; then
  say "$RC/$(grep -c '^WRAP' "$LOG")/$(nown commit-msg)/$(grep -c 'leads back to flight-rules' <<<"$ERR")" "0/1/2/1" "a project hook that calls flight-rules' back: stopped the first time where ps reads the processes, one line on stderr, exit 0 (0.30.0 release review, A3)"
else
  say "$RC/$(grep -c '^WRAP' "$LOG")/$(nown commit-msg)/$(grep -c 'already 5 hops deep' <<<"$ERR")" "0/5/6/1" "a project hook that calls flight-rules' back, no parent from ps: stopped at five hops, one line on stderr, exit 0"
fi
say "$(grep -c "git config flight-rules.projectHooks off" <<<"$ERR")" "1" "…and the line says how to stop it"
# A global hook that runs the repository's own by `git rev-parse --git-path hooks`, which
# names core.hooksPath: it ran 5 times a commit, and flight-rules' check 6 (A3).
D=$(mk t11d); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default
mkdir -p "$T/g11d" && cat > "$T/g11d/commit-msg" <<'EOS' || die "could not write the global dispatcher"
#!/bin/sh
echo "GLOBAL" >> "$LOG"
h="$(git rev-parse --git-path hooks)/commit-msg"
if [ -x "$h" ] && ! [ "$h" -ef "$0" ]; then exec "$h" "$@"; fi
EOS
chmod +x "$T/g11d/commit-msg"; git config --global core.hooksPath "$T/g11d"; commit_in "$D"
if [ "$PS_WALKS" = 1 ]; then
  say "$RC/$(grep -c '^GLOBAL' "$LOG")/$(nown commit-msg)/$(grep -c 'leads back to flight-rules' <<<"$ERR")" "0/1/2/1" "a global dispatcher by --git-path hooks: where ps reads the processes it ran once, flight-rules' check twice, one line, exit 0"
else
  say "$RC/$(grep -c '^GLOBAL' "$LOG")/$(nown commit-msg)/$(grep -c 'already 5 hops deep' <<<"$ERR")" "0/5/6/1" "a global dispatcher by --git-path hooks, no parent from ps: stopped at five hops, one line, exit 0"
fi
git config --global --unset core.hooksPath
# A nested git command in another clone with flight-rules still chains there: what is
# stopped is this hook coming back to itself, not every hook of its name.
D=$(mk t11e); D2=$(mk t11f); arm "$D" commit-msg; arm "$D2" commit-msg
git -C "$D" config flight-rules.projectHooks default; git -C "$D2" config flight-rules.projectHooks default
proj_hook "$D2/.git/hooks/commit-msg" inner
printf '#!/bin/sh\necho "RAN outer commit-msg" >> "$LOG"\nunset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_PREFIX\necho n >> %s/a && git -C %s commit -qam "feat: nested" >/dev/null\n' "$D2" "$D2" > "$D/.git/hooks/commit-msg"
chmod +x "$D/.git/hooks/commit-msg"; commit_in "$D"
say "$RC/$(grep -c '^RAN outer' "$LOG")/$(nran inner commit-msg)/$(nown commit-msg)/${ERR:-quiet}" "0/1/1/2/quiet" "a project hook committing in another clone: both clones' checks and project hooks ran once, nothing said"
# The depth stops a chain all the same, at five hops, with a line of its own: no loop
# was seen, and it was called one (D2 of #224, S3).
# A depth too long for bash to compare is stopped too, without bash's error. Asked "5 or
# more?" (958b82f, until F4), the failed test read as "not 5 or more", and it ran the
# project's hook and passed on a wrapped depth (review of D2, F4).
D=$(mk t11g); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default; proj_hook "$D/.git/hooks/commit-msg" p
for dp in 5 99999999999999999999; do
  : > "$LOG"; echo "x$RANDOM" >> "$D/a"; ERR=$(cd "$D" && FLIGHT_RULES_CHAIN_DEPTH=$dp git commit -qam "feat: c" 2>&1 >/dev/null); RC=$?
  say "$RC/$(nown commit-msg)/$(nran p commit-msg)/$(grep -c "not run — the chain is already $dp hops deep, where flight-rules stops it" <<<"$ERR")/$(grep -c 'a loop' <<<"$ERR")/$(grep -c . <<<"$ERR")" "0/1/0/1/0/1" "a chain already $dp hops deep: flight-rules' check ran, the project's did not, one line naming the depth, not a loop, and nothing else"
done

echo "T12 — run by a manager in front (its hook calls flight-rules' by path): own check only, no chain back:"
D=$(mk t12); arm "$D" commit-msg; mkdir -p "$D/mgr"
printf '#!/bin/sh\necho "MGR" >> "$LOG"\n.flight-rules/hooks/commit-msg "$@"\n' > "$D/mgr/commit-msg"; chmod +x "$D/mgr/commit-msg"
git -C "$D" config core.hooksPath mgr; git -C "$D" config flight-rules.projectHooks mgr; commit_in "$D"
say "$RC/$(grep -c '^MGR' "$LOG")/$(nown commit-msg)/${ERR:-quiet}" "0/1/1/quiet" "the manager's hook ran once, flight-rules' once, nothing said"
# The manager's folder named `hooks`, the end of .flight-rules/hooks, the key default and
# a hook in .git/hooks: not git's run, so .git/hooks/commit-msg, which git was not running,
# is not run either (fix review run 2, W4).
D=$(mk t12h); arm "$D" commit-msg; mkdir -p "$D/hooks"; proj_hook "$D/.git/hooks/commit-msg" p
printf '#!/bin/sh\necho "MGR" >> "$LOG"\n.flight-rules/hooks/commit-msg "$@"\n' > "$D/hooks/commit-msg"; chmod +x "$D/hooks/commit-msg"
git -C "$D" config core.hooksPath hooks; git -C "$D" config flight-rules.projectHooks default; commit_in "$D"
say "$RC/$(grep -c '^MGR' "$LOG")/$(nown commit-msg)/$(nran p commit-msg)" "0/1/1/0" "a manager's folder named hooks in front: flight-rules' ran, .git/hooks' did not"

echo "T13 — the project's hook is there but not executable: not run, as git would not run it:"
D=$(mk t13); proj_hook "$D/.git/hooks/commit-msg" p; chmod -x "$D/.git/hooks/commit-msg"
arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default; commit_in "$D"
say "$RC/$(nown commit-msg)/$(nran p commit-msg)" "0/1/0" "exit 0, flight-rules' ran, the project's did not"

echo "T14 — the chain file missing: flight-rules' check still runs, and the project's hook is said not to:"
# It once refused (|| exit 1): with the file left uncommitted, every other clone's
# commits, checkouts and pull-merges failed on a raw bash error with no way through
# printed, and prepare-commit-msg has no --no-verify (#111 review, V1).
D=$(mk t14); arm "$D" commit-msg; rm "$D/.flight-rules/hooks/flight-rules-chain.sh"; commit_in "$D"
say "$RC/$(nown commit-msg)/$(nran p commit-msg)" "0/1/0" "the commit goes ahead, flight-rules' commit-msg runs, the project's does not"
say "$(grep -c '^flight-rules: .flight-rules/hooks/flight-rules-chain.sh is missing or unreadable, so no project hook named commit-msg runs after this one — restore it' <<<"$ERR")/$(grep -c . <<<"$ERR")" "1/1" "…and one line says so, naming the file: flight-rules', not bash's raw error beside it (fix review run 2, W9)"
# bash in POSIX mode exits on `.` of a missing file: the commit failed there still
# (fix review run 2, W9). The file is read only once it is there.
commit_in_posix() { : > "$LOG"; echo "x$RANDOM" >> "$1/a"; ERR=$(cd "$1" && POSIXLY_CORRECT=1 git commit -qam "feat: c" 2>&1 >/dev/null); RC=$?; }
commit_in_posix "$D"
say "$RC/$(nown commit-msg)" "0/1" "…in bash's POSIX mode too: the commit goes ahead, flight-rules' commit-msg runs"
# A pass-through with the file missing: it has nothing else to run, so it exits 0.
D=$(mk t14p); arm "$D" post-checkout; rm "$D/.flight-rules/hooks/flight-rules-chain.sh"
J=$(cd "$D" && git checkout -q -b t14p 2>&1); RC=$?
say "$RC/$(nran p post-checkout)/$(grep -c 'no project hook named post-checkout runs' <<<"$J")" "0/0/1" "a pass-through with the file missing: exit 0, nothing run, and it says so"

echo "T16 — git without --show-scope (before 2.26): the same answers by asking each scope:"
# Run by path: git puts its own exec-path first on a hook's PATH, past a stub.
mkdir -p "$T/stub"; REALGIT=$(command -v git)
printf '#!/bin/sh\nfor a; do [ "$a" = --show-scope ] && { echo "error: unknown option" >&2; exit 129; }; done\nexec %s "$@"\n' "$REALGIT" > "$T/stub/git"; chmod +x "$T/stub/git"
# A system core.hooksPath is followed, but not under GIT_CONFIG_NOSYSTEM, which git heeds
# and `git config --system` asked by name does not (0.30.0 release review, F6).
printf '[core]\n\thooksPath = %s\n' "$T/s16" > "$T/sys16.cfg"
for L in L1 L2 off sys nosys sys00; do
  D=$(mk "t16$L"); arm "$D" commit-msg; nosys=1
  case $L in
    L1) proj_hook "$D/.git/hooks/commit-msg" p; git -C "$D" config flight-rules.projectHooks default; want=1 ;;
    L2) proj_hook "$T/g16/commit-msg" p; proj_hook "$D/.git/hooks/commit-msg" wrong; git config --global core.hooksPath "$T/g16"; git -C "$D" config flight-rules.projectHooks default; want=1 ;;
    off) proj_hook "$D/.git/hooks/commit-msg" p; proj_hook "$D/off/commit-msg" p; git -C "$D" config flight-rules.projectHooks off; want=0 ;;
    sys) proj_hook "$T/s16/commit-msg" p; proj_hook "$D/.git/hooks/commit-msg" wrong; git -C "$D" config flight-rules.projectHooks default; nosys=0; want=1 ;;
    nosys) proj_hook "$T/s16/commit-msg" wrong; proj_hook "$D/.git/hooks/commit-msg" p; git -C "$D" config flight-rules.projectHooks default; want=1 ;;
    # git reads 00 as false, as it reads 0 (Codex C2).
    sys00) proj_hook "$T/s16/commit-msg" p; proj_hook "$D/.git/hooks/commit-msg" wrong; git -C "$D" config flight-rules.projectHooks default; nosys=00; want=1 ;;
  esac
  : > "$LOG"; (cd "$D" && case $nosys in 1) ;; 0) unset GIT_CONFIG_NOSYSTEM ;; *) export GIT_CONFIG_NOSYSTEM=$nosys ;; esac
    GIT_CONFIG_SYSTEM="$T/sys16.cfg" PATH="$T/stub:$PATH" .flight-rules/hooks/commit-msg .git/COMMIT_EDITMSG </dev/null); RC=$?
  say "$RC/$(nown commit-msg)/$(nran p commit-msg)/$(grep -c '^RAN wrong' "$LOG")" "0/1/$want/0" "$L: exit 0, flight-rules' ran, the project's ran $want time(s), from the right place"
  git config --global --unset core.hooksPath 2>/dev/null
done
say "$(PATH="$T/stub:$PATH" git config --show-scope --get-regexp x >/dev/null 2>&1; echo $?)" "129" "…the stub does refuse --show-scope"
nosys_line() { grep -F 'flight-rules.nosystem="${GIT_CONFIG_NOSYSTEM:-}"' "$1" | sed 's/^[[:space:]]*//'; }
say "$(nosys_line "$H/flight-rules-chain.sh")" "$(nosys_line "$H/install.sh")" "…and GIT_CONFIG_NOSYSTEM is read as install.sh reads it, verbatim"
say "$(nosys_line "$H/flight-rules-chain.sh" | grep -c .)" "1" "…and is there to compare"

# ── flight-rules' own hooks, as shipped ──────────────────────────────────────────────
SIX='pre-merge-commit post-merge commit-msg pre-rebase pre-commit pre-push'
NOHOOKS=(-c core.hooksPath=/dev/null)
# mkreal <name>: a repo on feat/x with a bare origin holding main, flight-rules' six
# chained hooks and the chain file in .flight-rules/hooks, and the chain on (default).
mkreal() {
  local d h; d=$(mk "$1")
  git init -q --bare "$T/$1.git" || die "git init --bare failed in $T/$1.git"
  [ "$(git -C "$T/$1.git" rev-parse --absolute-git-dir)" = "$T/$1.git" ] || die "$T/$1.git is not a repository of its own"
  # The remote runs no hooks: a global core.hooksPath (L2) would otherwise fire there on a push.
  git -C "$T/$1.git" config core.hooksPath /dev/null
  git -C "$d" remote add origin "$T/$1.git" && git -C "$d" "${NOHOOKS[@]}" push -q origin main || die "could not push main from $d"
  git -C "$d" checkout -qb feat/x || die "no feat/x in $d"
  mkdir -p "$d/.flight-rules/hooks" || die "could not make $d/.flight-rules/hooks"
  for h in $SIX flight-rules-chain.sh; do cp "$H/$h" "$d/.flight-rules/hooks/" || die "could not copy $h into $d"; done
  chmod +x "$d"/.flight-rules/hooks/*
  git -C "$d" config core.hooksPath .flight-rules/hooks; git -C "$d" config merge.ff false
  git -C "$d" config flight-rules.projectHooks default
  printf '%s' "$d"
}
# run_in <dir> <command…> → $RC, $ERR (stderr), the log cleared first.
run_in() { local d="$1"; shift; : > "$LOG"; ERR=$(cd "$d" && "$@" 2>&1 >/dev/null); RC=$?; }
# quiet_commit <dir> <file>: a commit made with no hook running, to set a case up.
quiet_commit() { echo "q$RANDOM" >> "$1/$2" && git -C "$1" add "$2" && git -C "$1" "${NOHOOKS[@]}" commit -qm "feat: $2" || die "could not commit $2 in $1"; }
# fire <dir> <hook>: the git command that makes git run <hook>, set up quietly first.
fire() {
  local d="$1" b="side$RANDOM"
  case "$2" in
    pre-commit|commit-msg) echo "x$RANDOM" >> "$d/a"; run_in "$d" git commit -qam "feat: c" ;;
    pre-merge-commit|post-merge)
      git -C "$d" "${NOHOOKS[@]}" checkout -qb "$b" && quiet_commit "$d" "$b" && git -C "$d" "${NOHOOKS[@]}" checkout -q feat/x \
        || die "could not set up a merge in $d"
      run_in "$d" git merge -q --no-edit "$b" ;;
    pre-rebase)
      git -C "$d" "${NOHOOKS[@]}" checkout -q main && quiet_commit "$d" m && git -C "$d" "${NOHOOKS[@]}" checkout -q feat/x \
        && quiet_commit "$d" f || die "could not set up a rebase in $d"
      run_in "$d" git rebase -q main ;;
    pre-push) quiet_commit "$d" p; run_in "$d" git push -q origin feat/x ;;
    *) die "no command fires $2" ;;
  esac
}

echo "T4 — the project's hook refuses: the command is refused; after post-merge, whose status git ignores, it is not:"
for h in $SIX; do
  D=$(mkreal "t4$h"); proj_hook "$D/.git/hooks/$h" p 3; fire "$D" "$h"
  if [ "$h" = post-merge ]; then
    say "$RC/$(nran p "$h")" "0/1" "$h: the project's ran and exited 3, the merge stands (exit 0)"
  else
    say "$([ "$RC" -ne 0 ] && echo refused || echo "exit $RC")/$(nran p "$h")" "refused/1" "$h: the project's ran and exited 3, the command is refused"
  fi
done

echo "T5 — flight-rules' own check refuses: the project's hook does not run, and the refusal is the command's:"
D=$(mkreal t5pc); proj_hook "$D/.git/hooks/pre-commit" p
printf -- '-----BEGIN RSA %s KEY-----\nabc\n' PRIVATE > "$D/k.pem"; git -C "$D" add k.pem
run_in "$D" git commit -qm "feat: k"
say "$([ "$RC" -ne 0 ] && echo refused)/$(nran p pre-commit)/$(grep -c 'commit refused' <<<"$ERR")" "refused/0/1" "pre-commit, a staged private key: refused by the scan, the project's pre-commit ran 0 times"
D=$(mkreal t5pm); proj_hook "$D/.git/hooks/pre-merge-commit" p; quiet_commit "$D" f
git -C "$D" "${NOHOOKS[@]}" checkout -q main || die "no main in $D"
run_in "$D" git merge --no-edit feat/x
say "$([ "$RC" -ne 0 ] && echo refused)/$(nran p pre-merge-commit)/$(grep -c 'LOCAL MERGE BLOCKED' <<<"$ERR")" "refused/0/1" "pre-merge-commit, a merge into PR-only main: refused, the project's ran 0 times"
D=$(mkreal t5pr); proj_hook "$D/.git/hooks/pre-rebase" p; quiet_commit "$D" f
git -C "$D" "${NOHOOKS[@]}" checkout -q main && quiet_commit "$D" m || die "could not set up main in $D"
run_in "$D" git rebase -q feat/x
say "$([ "$RC" -ne 0 ] && echo refused)/$(nran p pre-rebase)/$(grep -c 'REBASE BLOCKED' <<<"$ERR")" "refused/0/1" "pre-rebase, a rebase of main: refused, the project's ran 0 times"
D=$(mkreal t5cm); proj_hook "$D/.git/hooks/commit-msg" p; quiet_commit "$D" f
git -C "$D" "${NOHOOKS[@]}" checkout -qb dev main || die "no dev in $D"
run_in "$D" git merge --no-edit feat/x
say "$([ "$RC" -ne 0 ] && echo refused)/$(nran p commit-msg)/$(grep -c 'pre-merge-check' <<<"$ERR" | sed 's/^[1-9][0-9]*$/named/')" "refused/0/named" "commit-msg, a merge into note-gated dev with no note: refused, the project's ran 0 times"
D=$(mkreal t5pp); proj_hook "$D/.git/hooks/pre-push" p
git -C "$D" "${NOHOOKS[@]}" push -q origin main:refs/heads/dev || die "could not push dev from $D"
ondev() { git -C "$D" ls-remote origin refs/heads/dev | wc -l | tr -d ' '; }
run_in "$D" git push -q origin --delete dev
say "$([ "$RC" -ne 0 ] && echo refused)/$(nran p pre-push)/$(grep -c 'REMOTE DELETE BLOCKED' <<<"$ERR")/$(ondev)" "refused/0/1/1" "pre-push, a remote delete of dev: refused, the project's ran 0 times, dev kept"
want=$(printf '(delete) %s refs/heads/dev %s\n' "$(printf '0%.0s' $(seq 40))" "$(git -C "$D" rev-parse main)" | cksum | tr ' \t' '::')
run_in "$D" env FLIGHT_RULES_GO_AHEAD=1 git push -q origin --delete dev
say "$RC/$(nran p pre-push)/$(grep -cF "stdin=$want " "$LOG")/$(ondev)" "0/1/1/0" "…with FLIGHT_RULES_GO_AHEAD=1: the project's ran, given the (delete) line, and dev deleted"

echo "T6 — FLIGHT_RULES_GO_AHEAD=1 goes past the scan only: the project's pre-commit still runs:"
D=$(mkreal t6); proj_hook "$D/.git/hooks/pre-commit" p
printf -- '-----BEGIN RSA %s KEY-----\nabc\n' PRIVATE > "$D/k.pem"; git -C "$D" add k.pem
run_in "$D" env FLIGHT_RULES_GO_AHEAD=1 git commit -qm "feat: k"
say "$RC/$(nran p pre-commit)/$(grep -c 'going ahead past a stop' <<<"$ERR")" "0/1/1" "the commit goes ahead, said so, and the project's pre-commit ran"
D=$(mkreal t6b); proj_hook "$D/.git/hooks/pre-commit" p 3
printf -- '-----BEGIN RSA %s KEY-----\nabc\n' PRIVATE > "$D/k.pem"; git -C "$D" add k.pem
run_in "$D" env FLIGHT_RULES_GO_AHEAD=1 git commit -qm "feat: k"
say "$([ "$RC" -ne 0 ] && echo refused)/$(nran p pre-commit)" "refused/1" "…and its refusal still refuses the commit"

echo "T7 — post-merge: the project's runs whatever flight-rules' did, and the first failure is the status:"
D=$(mk t7); arm "$D" post-merge; proj_hook "$D/.git/hooks/post-merge" p 5; git -C "$D" config flight-rules.projectHooks default
git -C "$D" "${NOHOOKS[@]}" checkout -qb s && quiet_commit "$D" s && git -C "$D" "${NOHOOKS[@]}" checkout -q main || die "could not set up t7"
git -C "$D" config merge.ff false
: > "$LOG"; (cd "$D" && FAKE_OWN_RC=4 .flight-rules/hooks/post-merge 0 </dev/null); RC=$?
say "$RC/$(nown post-merge)/$(nran p post-merge)" "4/1/1" "flight-rules' exits 4: the project's still runs; the status is flight-rules' 4"
: > "$LOG"; (cd "$D" && .flight-rules/hooks/post-merge 0 </dev/null); RC=$?
say "$RC/$(nown post-merge)/$(nran p post-merge)" "5/1/1" "flight-rules' passes, the project's exits 5: the status is 5"
run_in "$D" git merge -q --no-edit s
say "$RC/$(nown post-merge)/$(nran p post-merge)" "0/1/1" "…and through a real merge, git ignores it: exit 0, both ran"

echo "T8 — pre-push: the project's hook gets the same lines git gave, two refs and none:"
D=$(mkreal t8); proj_hook "$D/.git/hooks/pre-push" p
git -C "$D" config --unset core.hooksPath   # the baseline: flight-rules not installed
quiet_commit "$D" p1; git -C "$D" "${NOHOOKS[@]}" branch -q feat/y || die "no feat/y"
run_in "$D" git push -q origin feat/x feat/y; b2=$(line p pre-push)
run_in "$D" git push -q origin --delete feat/y; b0=$(line p pre-push)
git -C "$D" config core.hooksPath .flight-rules/hooks
git -C "$D" "${NOHOOKS[@]}" push -q origin --delete feat/x || die "could not reset origin in $D"
run_in "$D" git push -q origin feat/x feat/y; a2=$(line p pre-push)
say "$RC/$(nran p pre-push)" "0/1" "two refs: the push goes ahead and the project's pre-push ran once"
say "$a2" "$b2" "…given the same arguments and the same two lines (checksum) as without flight-rules"
say "$(sed 's/.*stdin=//; s/ .*//' <<<"$a2" | cut -d: -f2 | sed 's/^[1-9][0-9]*$/some/')" "some" "…which were not empty"
run_in "$D" git push -q origin --delete feat/y; a0=$(line p pre-push)
say "$RC/$(nran p pre-push)" "0/1" "a delete: the push goes ahead and the project's pre-push ran once"
say "$a0" "$b0" "…given what it was given without flight-rules"

echo "T9 — order: flight-rules' scan, then pre-commit.local, then the project's pre-commit:"
D=$(mkreal t9); proj_hook "$D/.git/hooks/pre-commit" p; proj_hook "$D/.flight-rules/hooks/pre-commit.local" local
fire "$D" pre-commit
say "$RC/$(grep '^RAN' "$LOG" | cut -d' ' -f2 | tr '\n' ' ')" "0/local p " "exit 0; pre-commit.local ran, then the project's"
say "$(grep '^RAN p ' "$LOG" | grep -c 'LC_ALL=unset')" "1" "…and the project's did not see the scan's LC_ALL=C (pre-commit.local runs inside the scan, as before)"

# ── the fifteen names flight-rules ships a file for, in each place but a system one ──
PASSTHRU='applypatch-msg pre-applypatch post-applypatch prepare-commit-msg post-commit post-checkout post-rewrite pre-auto-gc'
ALLH="$SIX reference-transaction $PASSTHRU"
# arm_full <repo>: every file install.sh puts in flight-rules' folder that git runs, as shipped.
arm_full() {
  local d="$1" h
  mkdir -p "$d/.flight-rules/hooks" || die "could not make $d/.flight-rules/hooks"
  for h in $ALLH flight-rules-chain.sh; do cp "$H/$h" "$d/.flight-rules/hooks/" || die "could not copy $h into $d"; done
  chmod +x "$d"/.flight-rules/hooks/*
}
# drive <dir> <tag>: nine git commands that fire all fifteen names, each set up quietly
# first and left as it found things, so a second run gives the hooks the same shapes.
# Each command's status goes into $T/rc.<tag>; the log is kept whole.
drive() {
  local d="$1" tag="$2" q=(git -C "$1" "${NOHOOKS[@]}") c
  : > "$T/rc.$tag"
  step() { local name="$1"; shift; (cd "$d" && "$@") >/dev/null 2>"$T/err.$tag.$name"; echo "$name $?" >> "$T/rc.$tag"; }
  echo "c$RANDOM" >> "$d/a"; step commit git commit -qam "feat: c"
  step amend git commit -q --amend -m "feat: amended"
  "${q[@]}" checkout -qb s && quiet_commit "$d" s && "${q[@]}" checkout -q feat/x || die "could not set up a merge in $d"
  step merge git merge -q --no-edit s
  "${q[@]}" branch -q -D s || die "could not drop s in $d"
  "${q[@]}" branch -q rbase && "${q[@]}" checkout -qb rb && quiet_commit "$d" rb && "${q[@]}" checkout -q rbase \
    && quiet_commit "$d" rbase && "${q[@]}" checkout -q rb || die "could not set up a rebase in $d"
  step rebase git rebase -q rbase
  "${q[@]}" checkout -q feat/x && "${q[@]}" branch -q -D rb rbase || die "could not drop rb in $d"
  step checkout git checkout -q -b co
  "${q[@]}" checkout -q feat/x && "${q[@]}" branch -q -D co || die "could not drop co in $d"
  # git worktree add runs post-checkout by the main checkout's full path, from the new
  # worktree: a relative core.hooksPath resolved there named another folder, and the
  # project's post-checkout never ran (#111 review, V3). One path for both runs, so the
  # hook's cwd compares.
  step worktree git worktree add -q -b wtb "$T/${d##*/}-wt"
  "${q[@]}" worktree remove --force "$T/${d##*/}-wt" && "${q[@]}" branch -q -D wtb || die "could not drop the worktree in $d"
  "${q[@]}" checkout -qb amsrc && echo p > "$d/pf" && git -C "$d" add pf && "${q[@]}" commit -qm "feat: pf" \
    && "${q[@]}" format-patch -q -1 --stdout > "$T/p.patch" && "${q[@]}" checkout -q feat/x && "${q[@]}" branch -q -D amsrc \
    || die "could not set up git am in $d"
  step am git am -q "$T/p.patch"
  "${q[@]}" reset -q --hard HEAD~1 || die "could not undo git am in $d"
  "${q[@]}" push -q origin --delete feat/x >/dev/null 2>&1
  step push git push -q origin feat/x
  for c in 1 2; do quiet_commit "$d" "gc$c" && "${q[@]}" repack -q || die "could not make a pack in $d"; done
  step autogc git -c gc.autoPackLimit=1 -c gc.autoDetach=false gc --auto -q
}
# what <log> <hook>: the project hook's runs in <log>, shas and the input's checksum
# reduced to their shape (two runs make different commits), sorted.
what() { grep "^RAN p $2 " "$1" | sed -E 's/[0-9a-f]{40}/SHA/g; s/stdin=[0-9]+:/stdin=/' | sort; }

echo "F1 — a nested git command in the same checkout still runs the project's hook (review of A3):"
# Keyed on the hook's path alone, the loop guard took each of these for a loop and
# skipped the project's hook for the nested command, with a false "loop" line. Each
# project hook guards itself with a variable of its own, as a real one must.
D=$(mkreal f1a); cp "$H/post-checkout" "$D/.flight-rules/hooks/" || die "no post-checkout in $D"
git init -q --bare "$T/f1a-mirror.git" && git -C "$T/f1a-mirror.git" config core.hooksPath /dev/null && git -C "$D" remote add mirror "$T/f1a-mirror.git" || die "no mirror for $D"
printf '#!/bin/sh\necho "RAN p pre-push remote=$1" >> "$LOG"\n[ -n "$F1_IN" ] && exit 0\nF1_IN=1 git push -q mirror feat/x\n' > "$D/.git/hooks/pre-push"; chmod +x "$D/.git/hooks/pre-push"
quiet_commit "$D" f1; run_in "$D" git push -q origin feat/x
say "$RC/$(nran p pre-push)/$(grep -c 'leads back' <<<"$ERR")/$(git -C "$T/f1a-mirror.git" rev-parse -q --verify feat/x >/dev/null && echo mirrored)" "0/2/0/mirrored" "a pre-push that pushes to a second remote: the project's pre-push ran for both pushes, no loop line"
D=$(mkreal f1b); cp "$H/post-checkout" "$D/.flight-rules/hooks/" || die "no post-checkout in $D"
printf '#!/bin/sh\necho "RAN p post-checkout flag=$3" >> "$LOG"\n[ -n "$F1_IN" ] && exit 0\nF1_IN=1 git checkout -q -- a\n' > "$D/.git/hooks/post-checkout"; chmod +x "$D/.git/hooks/post-checkout"
run_in "$D" git checkout -q -b f1b
say "$RC/$(nran p post-checkout)/$(grep -c 'leads back' <<<"$ERR")" "0/2/0" "a post-checkout that runs git checkout -- a: the project's post-checkout ran for both, no loop line"
D=$(mkreal f1c); cp "$H/post-checkout" "$D/.flight-rules/hooks/" || die "no post-checkout in $D"
printf '#!/bin/sh\necho "RAN p post-checkout flag=$3" >> "$LOG"\n[ -n "$F1_IN" ] && exit 0\nunset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX\nF1_IN=1 git worktree add -q "%s" -b f1w\n' "$T/f1c-wt" > "$D/.git/hooks/post-checkout"; chmod +x "$D/.git/hooks/post-checkout"
run_in "$D" git checkout -q -b f1c
say "$RC/$(nran p post-checkout)/$(grep -c 'leads back' <<<"$ERR")/$([ -d "$T/f1c-wt" ] && echo added)" "0/2/0/added" "a post-checkout that runs git worktree add: the project's post-checkout ran for both, no loop line"

echo "T1-T3 — the fifteen names flight-rules ships a file for, in each place a project's hook lives but a system core.hooksPath (L × H):"
# L1 .git/hooks; L2 a global core.hooksPath; L3 a recorded folder, relative; L4 the same,
# absolute; L5 L3 from a linked worktree; L6 key unset; L7 key off.
for L in L1 L2 L3 L4 L5 L6 L7; do
  D=$(mkreal "p$L"); W="$D"
  git -C "$D" config --unset core.hooksPath; git -C "$D" config --unset flight-rules.projectHooks; rm -rf "$D/.flight-rules"
  case $L in
    L1) P="$D/.git/hooks"; key=default ;;
    L2) P="$T/g$L"; git config --global core.hooksPath "$P"; key=default ;;
    L3) P="$D/.githooks"; git -C "$D" config core.hooksPath .githooks; key=.githooks ;;
    L4) P="$T/abs$L"; git -C "$D" config core.hooksPath "$P"; key="$P" ;;
    L5) arm_full "$D"; git -C "$D" add .flight-rules && git -C "$D" "${NOHOOKS[@]}" commit -qm "chore: hooks" \
          && git -C "$D" "${NOHOOKS[@]}" checkout -q main && git -C "$D" "${NOHOOKS[@]}" worktree add -q "$T/p${L}wt" feat/x \
          || die "no worktree on feat/x for $L"
        W="$T/p${L}wt"; P="$W/.githooks"; git -C "$D" config core.hooksPath .githooks; key=.githooks ;;
    L6) P="$D/.git/hooks"; key="" ;;
    L7) P="$D/.git/hooks"; key=off ;;
  esac
  for h in $ALLH; do proj_hook "$P/$h" p; done
  # Before: flight-rules not installed. L6 and L7 expect no runs, so need none.
  : > "$LOG"; case $L in L6|L7) ;; *) drive "$W" before ;; esac; cp "$LOG" "$T/log.before"
  [ $L = L5 ] || arm_full "$D"
  git -C "$D" config core.hooksPath .flight-rules/hooks; [ -z "$key" ] || git -C "$D" config flight-rules.projectHooks "$key"
  : > "$LOG"; : > "$T/trace.$L"; GIT_TRACE="$T/trace.$L" drive "$W" after; cp "$LOG" "$T/log.after"
  say "$(grep -cv ' 0$' "$T/rc.after")" "0" "$L: all nine commands exit 0$(grep -v ' 0$' "$T/rc.after" | tr '\n' ' ' | sed 's/^./ — failed: &/')"
  for h in $ALLH; do
    # flight-rules' own hook ran: git's trace names it, a pass-through's too, which says nothing.
    fr=$(grep -c "run_command: .*\.flight-rules/hooks/$h\( \|$\)" "$T/trace.$L" | sed 's/^[1-9][0-9]*$/ran/')
    if [ $L = L6 ] || [ $L = L7 ] || [ $h = reference-transaction ]; then
      say "$fr/$(grep -c "^RAN p $h " "$T/log.after")" "ran/0" "$L $h: flight-rules' ran, the project's did not"
    else
      before=$(what "$T/log.before" "$h"); after=$(what "$T/log.after" "$h")
      say "$fr/$([ -n "$before" ] && echo fired)/$([ "$after" = "$before" ] && echo same || printf 'differs: %s' "$after")" "ran/fired/same" \
          "$L $h: flight-rules' ran, then the project's, as often and with what it had before"
    fi
  done
  git config --global --unset core.hooksPath 2>/dev/null
done

echo "T15 — husky's shape (stubs in .husky/_ that run .husky/<name>), installed before flight-rules:"
D=$(mkreal t15); git -C "$D" config --unset core.hooksPath; rm -rf "$D/.flight-rules"
mkdir -p "$D/.husky/_"
printf '%s\n' '#!/usr/bin/env sh' 'n=$(basename "$0"); s=$(dirname "$(dirname "$0")")/$n' '[ -f "$s" ] || exit 0' 'sh -e "$s" "$@"' > "$D/.husky/_/h"
for h in $SIX $PASSTHRU; do printf '%s\n' '#!/usr/bin/env sh' '. "$(dirname "$0")/h"' > "$D/.husky/_/$h"; chmod +x "$D/.husky/_/$h"; done
printf '%s\n' 'echo "RAN p husky-pre-commit" >> "$LOG"' > "$D/.husky/pre-commit"
printf '%s\n' 'echo "RAN p husky-commit-msg" >> "$LOG"' 'exit "${HUSKY_CM_RC:-0}"' > "$D/.husky/commit-msg"
arm_full "$D"; git -C "$D" config core.hooksPath .flight-rules/hooks; git -C "$D" config flight-rules.projectHooks .husky/_
fire "$D" pre-commit
say "$RC/$(grep -c '^RAN p husky-' "$LOG")" "0/2" "a commit runs husky's pre-commit and commit-msg scripts after flight-rules' checks"
echo "x$RANDOM" >> "$D/a"; run_in "$D" env HUSKY_CM_RC=1 git commit -qam "feat: c"
say "$([ "$RC" -ne 0 ] && echo refused)/$(grep -c '^RAN p husky-commit-msg' "$LOG")" "refused/1" "husky's commit-msg failing refuses the commit"
git -C "$D" reset -q --hard
printf -- '-----BEGIN RSA %s KEY-----\nabc\n' PRIVATE > "$D/k.pem"; git -C "$D" add k.pem; run_in "$D" git commit -qm "feat: k"
say "$([ "$RC" -ne 0 ] && echo refused)/$(grep -c '^RAN p husky-' "$LOG")/$(grep -c 'commit refused' <<<"$ERR")" "refused/0/1" "a staged key is refused by flight-rules before any husky script runs"

echo "K3 — where flight-rules.projectHooks=default leads: install names, doctor names, and the chain runs, one folder:"
# Worked out three times by two methods (the chain, install, doctor); nothing held them
# to one answer (0.30.0 code-design check, K3). A global, a system, and no outer
# core.hooksPath: install's "keep running" line, doctor's "project hooks:" line and the
# folder of the hook a commit ran must name the same place.
for where in global system none; do
  D=$(mk "k3$where"); P="$T/k3$where.hooks"; sys=/dev/null
  case $where in
    global) git config --global core.hooksPath "$P" ;;
    system) printf '[core]\n\thooksPath = %s\n' "$P" > "$T/k3.sys"; sys="$T/k3.sys" ;;
    none) P="$D/.git/hooks" ;;
  esac
  mkdir -p "$P" && printf '#!/bin/sh\necho "FROM $(cd -P "$(dirname "$0")" && pwd -P)" >> "$LOG"\n' > "$P/commit-msg" && chmod +x "$P/commit-msg" \
    || die "could not write $P/commit-msg"
  git -C "$D" -c core.hooksPath=/dev/null checkout -qb feat/k3 || die "no feat/k3 in $D"
  k3env() { (cd "$D" && if [ "$sys" != /dev/null ]; then unset GIT_CONFIG_NOSYSTEM; fi; GIT_CONFIG_SYSTEM="$sys" "$@"); }
  OUT=$(k3env bash "$H/install.sh" --from "$H" 2>&1) || die "install failed in $D: $OUT"
  inst=$(sed -n 's/^   These keep running, after flight-rules. own checks, from \(.*\): commit-msg$/\1/p' <<<"$OUT")
  doc=$(k3env bash "$H/../flight-rules-doctor.sh" 2>&1 | sed -n 's/^  ✅ project hooks: \(.*\) — run after flight-rules. own checks: commit-msg$/\1/p')
  : > "$LOG"; echo "x$RANDOM" >> "$D/a"; k3env git commit -qam "feat: k3" >/dev/null 2>&1
  ran=$(sed -n 's/^FROM //p' "$LOG")
  want=$(cd -P "$P" && pwd -P)
  say "$(cd -P "$inst" 2>/dev/null && pwd -P)|$(cd -P "$doc" 2>/dev/null && pwd -P)|$ran" "$want|$want|$want" "$where: install names, doctor names and the chain runs the same folder"
  git config --global --unset core.hooksPath 2>/dev/null
done

echo "K4 — the eight pass-throughs and the six hooks that chain: each file's list is the shipped one:"
# Typed in eight places (install.sh, the chain, doctor), with no test comparing them
# (0.30.0 code-design check, K4). The truth is the shipped files: the pass-throughs are
# the files that say so, the six are the hooks whose line 2 sources the chain. Every
# line of a script that lists either set is read and held to it; a line that lists only
# some of them (the folder test's own short list) is no copy of either.
names_of() { tr " |)(\"'=" '\n\n\n\n\n\n\n' <<<"$1" | grep -E '^[a-z]+(-[a-z]+)+$' | sort -u | tr '\n' ' '; }
SHIP_PT=$(cd "$H" && grep -l 'flight-rules pass-through' * | grep -v '\.' | sort | tr '\n' ' ')
chained() {
  local h
  for h in "$H"/*; do
    case ${h##*/} in *.*) continue ;; esac
    sed -n 2p "$h" | grep -q 'flight-rules-chain.sh' && echo "${h##*/}"
  done
}
SHIP_SIX=$(chained | sort | tr '\n' ' ')
say "$(wc -w <<<"$SHIP_PT" | tr -d ' ')/$(wc -w <<<"$SHIP_SIX" | tr -d ' ')" "8/6" "the shipped files: eight pass-throughs, six chained hooks"
for f in "$H/install.sh" "$H/flight-rules-chain.sh" "$H/../flight-rules-doctor.sh"; do
  npt=0; nsix=0
  while IFS= read -r l; do
    case ${l#"${l%%[![:space:]]*}"} in '#'*) continue ;; esac
    got=$(names_of "$l")
    case " $got " in *" applypatch-msg "*) npt=$((npt+1)); say "$got" "$SHIP_PT" "${f##*/}: the pass-throughs in: $(sed 's/^ *//' <<<"$l" | cut -c1-60)…" ;; esac
    case " $got " in *" reference-transaction "*|*" applypatch-msg "*) continue ;; esac
    case " $got " in *" pre-merge-commit "*) case " $got " in *" pre-push "*)
      nsix=$((nsix+1)); say "$got" "$SHIP_SIX" "${f##*/}: the six in: $(sed 's/^ *//' <<<"$l" | cut -c1-60)…" ;; esac ;; esac
  done < "$f"
  case ${f##*/} in
    install.sh) say "$npt/$nsix" "2/0" "install.sh: both pass-through lists read, and no six" ;;
    flight-rules-chain.sh) say "$npt/$nsix" "0/1" "the chain: its list of the six read" ;;
    *) [ "$npt" -ge 1 ] && [ "$nsix" -ge 1 ] && ok "doctor: $npt pass-through list(s) and $nsix of the six read" || bad "doctor: no list read ($npt/$nsix)" ;;
  esac
done

echo "T17 — the prologue is the same line in each chained hook; the pass-throughs are one file; reference-transaction chains nothing:"
for h in $SIX; do say "$(sed -n 2p "$H/$h")" "$(prologue "$h")" "$h: line 2 is the prologue, naming $h"; done
for h in $PASSTHRU; do say "$(cmp -s "$H/$h" "$H/post-checkout" && [ -x "$H/$h" ] && echo same)" "same" "$h: the pass-through, executable"; done
say "$(tail -1 "$H/post-checkout")" "$(sed -n 2p "$H/commit-msg" | sed 's/^\[ "\${FLIGHT_RULES_OWN_CHECK:-}" = commit-msg \] || //; s/; unset FLIGHT_RULES_OWN_CHECK$//')" "…which sources the chain file as the six do, saying so without it"
say "$(grep -c 'flight-rules-chain.sh' "$H/reference-transaction")" "0" "reference-transaction does not chain (owner, 2026-11-25, D2)"
say "$(cd "$H" && ls | grep -v '\.' | sort | tr '\n' ' ')" \
    "$(printf '%s\n' $ALLH | sort | tr '\n' ' ')" "the git hooks shipped are these fifteen: a new one is added to a list here"

echo "The real commit-msg, a project's chained after it: the subject reminder is said once (#235):"
D=$(mk tsubj); mkdir -p "$D/.flight-rules/hooks" && cp "$H/commit-msg" "$H/flight-rules-chain.sh" "$D/.flight-rules/hooks/" || die "could not copy the hooks into $D"
git -C "$D" config core.hooksPath .flight-rules/hooks; proj_hook "$D/.githooks/commit-msg" p; git -C "$D" config flight-rules.projectHooks .githooks
: > "$LOG"; echo y >> "$D/a"; ERR=$(cd "$D" && git commit -qam "wip" 2>&1 >/dev/null); RC=$?
say "$RC/$(grep -c "flight-rules: this commit's subject starts \"wip\"" <<<"$ERR")/$(nran p commit-msg)/$(git -C "$D" log -1 --format=%s)" "0/1/1/wip" \
  "an unlisted subject: committed, reminded once, and the project's commit-msg ran once"

finish
