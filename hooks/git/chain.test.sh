#!/usr/bin/env bash
# Tests for flight-rules-chain.sh — install adds, never displaces (#111). After its own
# check passes, a flight-rules hook runs the project's hook of the same name from where
# git would have read it: .git/hooks, a global core.hooksPath, or the local one install
# took over. Each case runs a real git command against a hook that logs what it was given,
# and compares it with what the same hook got with flight-rules not installed.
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
# core.hooksPath is one of the places under test.
export HOME="$T/home" GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset FLIGHT_RULES_CHAIN_DEPTH FLIGHT_RULES_OWN_CHECK FLIGHT_RULES_GO_AHEAD LC_ALL
mkdir -p "$HOME"; : > "$GIT_CONFIG_GLOBAL"
git config --global user.email t@t.t; git config --global user.name t; git config --global init.defaultBranch main
LOG="$T/log"; export LOG

# The prologue, as each of flight-rules' six chained hooks carries it on line 2.
prologue() { printf '[ "${FLIGHT_RULES_OWN_CHECK:-}" = %s ] || . "${0%%"${0##*/}"}./flight-rules-chain.sh" || exit 1; unset FLIGHT_RULES_OWN_CHECK\n' "$1"; }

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
D=$(mk t11a); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks .flight-rules/hooks; commit_in "$D"
say "$RC/$(nown commit-msg)/${ERR:-quiet}" "0/1/quiet" "key names flight-rules' own folder: its hook ran once, nothing said"
D=$(mk t11b); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default
ln -s ../../.flight-rules/hooks/commit-msg "$D/.git/hooks/commit-msg" || die "could not link"
commit_in "$D"
say "$RC/$(nown commit-msg)/${ERR:-quiet}" "0/1/quiet" ".git/hooks/commit-msg is a link to flight-rules': it ran once, nothing said"
D=$(mk t11c); arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default
printf '#!/bin/sh\necho "WRAP $FLIGHT_RULES_CHAIN_DEPTH" >> "$LOG"\nexec .flight-rules/hooks/commit-msg "$@"\n' > "$D/.git/hooks/commit-msg"; chmod +x "$D/.git/hooks/commit-msg"
commit_in "$D"
say "$RC/$(grep -c '^WRAP' "$LOG")/$(grep -c 'leads back to flight-rules' <<<"$ERR")" "0/5/1" "a project hook that calls flight-rules' back: five rounds, one line on stderr, exit 0"
say "$(grep -c "git config flight-rules.projectHooks off" <<<"$ERR")" "1" "…and the line says how to stop it"

echo "T12 — run by a manager in front (its hook calls flight-rules' by path): own check only, no chain back:"
D=$(mk t12); arm "$D" commit-msg; mkdir -p "$D/mgr"
printf '#!/bin/sh\necho "MGR" >> "$LOG"\n.flight-rules/hooks/commit-msg "$@"\n' > "$D/mgr/commit-msg"; chmod +x "$D/mgr/commit-msg"
git -C "$D" config core.hooksPath mgr; git -C "$D" config flight-rules.projectHooks mgr; commit_in "$D"
say "$RC/$(grep -c '^MGR' "$LOG")/$(nown commit-msg)/${ERR:-quiet}" "0/1/1/quiet" "the manager's hook ran once, flight-rules' once, nothing said"

echo "T13 — the project's hook is there but not executable: not run, as git would not run it:"
D=$(mk t13); proj_hook "$D/.git/hooks/commit-msg" p; chmod -x "$D/.git/hooks/commit-msg"
arm "$D" commit-msg; git -C "$D" config flight-rules.projectHooks default; commit_in "$D"
say "$RC/$(nown commit-msg)/$(nran p commit-msg)" "0/1/0" "exit 0, flight-rules' ran, the project's did not"

echo "T14 — the chain file missing: the hook fails, naming it:"
D=$(mk t14); arm "$D" commit-msg; rm "$D/.flight-rules/hooks/flight-rules-chain.sh"; commit_in "$D"
say "$([ "$RC" -ne 0 ] && echo refused)/$(nown commit-msg)" "refused/0" "the commit is refused and the check does not run as though nothing were chained"
say "$(grep -c 'flight-rules-chain.sh' <<<"$ERR")" "1" "…and git's output names flight-rules-chain.sh"

echo "T16 — git without --show-scope (before 2.26): the same answers by asking each scope:"
# Run by path: git puts its own exec-path first on a hook's PATH, past a stub.
mkdir -p "$T/stub"; REALGIT=$(command -v git)
printf '#!/bin/sh\nfor a; do [ "$a" = --show-scope ] && { echo "error: unknown option" >&2; exit 129; }; done\nexec %s "$@"\n' "$REALGIT" > "$T/stub/git"; chmod +x "$T/stub/git"
for L in L1 L2 off; do
  D=$(mk "t16$L"); arm "$D" commit-msg
  case $L in
    L1) proj_hook "$D/.git/hooks/commit-msg" p; git -C "$D" config flight-rules.projectHooks default; want=1 ;;
    L2) proj_hook "$T/g16/commit-msg" p; proj_hook "$D/.git/hooks/commit-msg" wrong; git config --global core.hooksPath "$T/g16"; git -C "$D" config flight-rules.projectHooks default; want=1 ;;
    off) proj_hook "$D/.git/hooks/commit-msg" p; proj_hook "$D/off/commit-msg" p; git -C "$D" config flight-rules.projectHooks off; want=0 ;;
  esac
  : > "$LOG"; (cd "$D" && PATH="$T/stub:$PATH" .flight-rules/hooks/commit-msg .git/COMMIT_EDITMSG </dev/null); RC=$?
  say "$RC/$(nown commit-msg)/$(nran p commit-msg)/$(grep -c '^RAN wrong' "$LOG")" "0/1/$want/0" "$L: exit 0, flight-rules' ran, the project's ran $want time(s), from the right place"
  git config --global --unset core.hooksPath 2>/dev/null
done
say "$(PATH="$T/stub:$PATH" git config --show-scope --get-regexp x >/dev/null 2>&1; echo $?)" "129" "…the stub does refuse --show-scope"

finish
