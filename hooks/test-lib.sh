# The harness every suite shares: sourced, never run, and never copied into a project
# (install.sh copies the hooks by name). Not named *.test.sh, so docs-consistency.test.sh
# does not take it for a suite.
PASS=0; FAIL=0

# say <got> <want> <description>
say() { if [ "$1" = "$2" ]; then PASS=$((PASS+1)); echo "  ✅ $3"; else FAIL=$((FAIL+1)); echo "  ❌ $3 (got '$1', want '$2')"; fi; }
# For checks that are not a got/want pair.
ok()  { PASS=$((PASS+1)); echo "  ✅ $1"; }
bad() { FAIL=$((FAIL+1)); echo "  ❌ $1"; }

# A fixture that cannot be built is not a test failure, it is an aborted run — so it
# stops the suite rather than being counted. The builders run inside command
# substitutions, where a FAIL increment would be discarded with the subshell; `$$` is
# the parent's pid even there, so the signal reaches the trap. Measured 2026-09-12: with
# the fixtures broken, pre-commit-check still scored 267 of 574, merge-gate 18 of 44,
# doctor 11 of 36, wiring 15 of 24 and session-start 6 of 16, and seven ref-gate
# assertions passed against a repo that was never built.
MAINPID=$$
trap 'printf "\n%s\n" "ABORTED: a fixture could not be built — no result above is meaningful" >&2; exit 2' TERM
die() { printf '  ❌ harness: %s\n' "$1" >&2; kill -s TERM "$MAINPID"; exit 2; }

# A new temporary directory, symlinks resolved: on macOS mktemp hands back /var/…, which
# git reports as /private/var/….
tmpd() { local d; d=$(mktemp -d) && (cd "$d" && pwd -P); }

# opt_in_names <rules/opt-in dir>: its rules by name, space-separated and sorted, as the
# session-start hook and doctor print them after "Available:". Read here, so a new opt-in
# rule does not mean editing a test. A folder that yields no communication-style-sbar has
# been misread, and stops the suite.
opt_in_names() {
  local f n
  n=$(for f in "$1"/*.md; do [ -f "$f" ] && basename "$f" .md; done | tr '\n' ' ' | sed 's/ $//')
  case " $n " in *" communication-style-sbar "*) ;; *) die "could not read the opt-in rules from $1 (got '$n')" ;; esac
  printf '%s' "$n"
}

# utf8_locale: a UTF-8 locale this machine has, for a case that means something only under
# one — en_US first, then C.UTF-8, then any. Named without checking, a missing one ran the
# case under C, where it passed against the bug it tests; looking for two names only, the
# suite stopped on a machine with another (#175). None at all stops the suite, saying why.
utf8_locale() {
  local all re l
  all=$(locale -a 2>/dev/null) || all=""
  for re in 'en_US\.utf-?8' 'C\.utf-?8' '.*\.utf-?8'; do
    l=$(printf '%s\n' "$all" | grep -ixE "$re" | head -1 || true)
    [ -n "$l" ] && { printf '%s' "$l"; return 0; }
  done
  die "no UTF-8 locale installed (locale -a lists none): the UTF-8 cases cannot run"
}

# The last line of every suite: the count, and its exit status.
finish() { echo; echo "$PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]; }
