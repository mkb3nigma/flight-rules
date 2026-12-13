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

# ours_folder_cases <dir> <hooks/git dir>: one table of fixture folders for "is this
# folder flight-rules' own", which install.sh, doctor and session-start each answer
# (0.30.0 code-design check, K2: written three ways, nothing held them together). Builds
# each folder under <dir>, a repository's top, and prints one row per folder:
# <ours|theirs> <path> <what it is>. A suite runs its side's test over every row, so
# the three agree by being held to one table.
ours_folder_cases() {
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
