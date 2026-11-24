#!/usr/bin/env bash
# Tests for prereview/agy.sh, against a stub agy on PATH (no network, no real agy).
# Run: bash prereview/agy.test.sh
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
SCRIPT="$HERE/agy.sh"
PASS=0; FAIL=0
say() { if [ "$1" = "$2" ]; then PASS=$((PASS+1)); echo "  ✅ $3"; else FAIL=$((FAIL+1)); echo "  ❌ $3 (got '$1', want '$2')"; fi; }

T=$(mktemp -d) && T=$(cd "$T" && pwd -P) || { echo "mktemp failed"; exit 2; }
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/files" "$T/elsewhere"

# The stub: STUB picks the run's shape; it saves its stdin and cwd, and writes the model
# line into the --log-file it is given, as agy 1.5.16 does.
cat > "$T/bin/agy" <<'STUB'
#!/usr/bin/env bash
log=""; prev=""
for a in "$@"; do [ "$prev" = --log-file ] && log=$a; prev=$a; done
cat > "$STUB_DIR/stdin"; pwd -P > "$STUB_DIR/cwd"; printf '%s\n' "$@" > "$STUB_DIR/args"
[ -n "$log" ] && echo "I1124 model_resolver.go:107] Resolving model gemini-stub-high" > "$log"
perm=request-review; [ "${STUB:-ok}" = perm ] && perm=always-allow
reply='| ID | Finding |\n| A1 | something |\n\nPRE-REVIEW COMPLETE: 1 findings'
[ "${STUB:-ok}" = nomarker ] && reply='| A1 | something |'
status=SUCCESS; [ "${STUB:-ok}" = error ] && status=ERROR
[ "${STUB:-ok}" = exit ] && { echo "fatal: stub refused" >&2; exit 3; }
echo '{"event":"init","init":{"cwd":"x","tools":["view_file"],"permission_mode":"'"$perm"'"}}'
[ "${STUB:-ok}" = tool ] && echo '{"event":"step_update","step_update":{"step_type":"tool","state":"ERROR"}}'
[ "${STUB:-ok}" = noresult ] && exit 0
printf '{"event":"result","result":{"status":"%s","response":"%s","error":%s}}\n' "$status" "$reply" "$([ "$status" = ERROR ] && echo '"stub error"' || echo null)"
STUB
chmod +x "$T/bin/agy"
export STUB_DIR="$T"
printf 'BRIEF-MARKER brief text\n' > "$T/files/brief.md"
printf 'SUBJECT-MARKER diff text\n' > "$T/files/subject.diff"
run() { (cd "$T/elsewhere" && PATH="$T/bin:$PATH" bash "$SCRIPT" "$@" > "$T/out" 2> "$T/err"); echo $?; }

echo "A run that counts:"
rm -f "$T/stdin"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/subject.diff")
say "$RC" "0" "the stub's clean run counts: exit 0"
say "$(tail -1 "$T/out")" "PRE-REVIEW COMPLETE: 1 findings" "…the reply on stdout, ending with the completion line"
say "$(grep -c '^model: gemini-stub-high$' "$T/err")" "1" "…the model read from this run's --log-file"
say "$(grep -c BRIEF-MARKER "$T/stdin")$(grep -c SUBJECT-MARKER "$T/stdin")" "11" "…brief and subject both reached agy, on stdin"
say "$(grep -c -e BRIEF-MARKER -e SUBJECT-MARKER "$T/args")" "0" "…and neither as an argument"
# bash 3.2 cannot parse a case inside $( ), so this is a function.
where_agy_ran() { local c; c=$(cat "$T/cwd"); if [ "$(basename "$c")" = cwd ] && [ "$c" != "$T/elsewhere" ]; then echo apart; else echo "inside: $c"; fi; }
say "$(where_agy_ran)" "apart" "…agy ran in an empty folder of its own, not the caller's"

echo "A subject too big for one argument still goes through (K5):"
head -c 2000000 /dev/zero | tr '\0' 'x' > "$T/files/big.diff"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/big.diff")
say "$RC$( [ "$(wc -c < "$T/stdin")" -gt 2000000 ] && echo big)" "0big" "a 2 MB subject: exit 0, all of it on stdin"

echo "Relative paths, resolved before agy runs elsewhere (K6):"
RC=$( (cd "$T/files" && PATH="$T/bin:$PATH" bash "$SCRIPT" brief.md subject.diff > "$T/out" 2> "$T/err"); echo $?)
say "$RC$(grep -c SUBJECT-MARKER "$T/stdin")" "01" "brief.md and subject.diff given relative to the caller: read, and sent"

echo "Nothing to review is refused, never sent (K6):"
rm -f "$T/stdin"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/no-such.diff")
say "$RC$(grep -c 'missing, unreadable or empty' "$T/err")$([ -e "$T/stdin" ] && echo sent || echo unsent)" "21unsent" "a missing subject: exit 2, said, agy never called"
: > "$T/files/empty.diff"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/empty.diff")
say "$RC$(grep -c 'missing, unreadable or empty' "$T/err")" "21" "an empty subject: exit 2, said"
RC=$(STUB=ok run "$T/files/no-brief.md" "$T/files/subject.diff")
say "$RC$(grep -c 'missing, unreadable or empty' "$T/err")" "21" "a missing brief: exit 2, said"
RC=$(STUB=ok run "$T/files/brief.md")
say "$RC$(grep -c '^usage:' "$T/err")" "21" "one argument: exit 2, usage"

echo "Runs that do not count (step 2's check):"
for c in "nomarker:does not end with the completion line" "tool:reached for a tool" "perm:not request-review" "error:status is 'ERROR'" "noresult:printed no result" "exit:agy exited 3: fatal: stub refused"; do
  s=${c%%:*}; why=${c#*:}
  RC=$(STUB=$s run "$T/files/brief.md" "$T/files/subject.diff")
  say "$RC$(grep -cF -- "$why" "$T/err")$(grep -c 'PRE-REVIEW COMPLETE' "$T/out")" "110" "$s: exit 1, \"$why\", no reply passed on"
done

echo "No agy on PATH:"
RC=$( (cd "$T/elsewhere" && PATH="/usr/bin:/bin" bash "$SCRIPT" "$T/files/brief.md" "$T/files/subject.diff" > "$T/out" 2> "$T/err"); echo $?)
say "$RC$(grep -c 'agy is not installed' "$T/err")" "11" "exit 1, said"

echo "Leaves nothing behind:"
mkdir "$T/tmp"
RC=$(TMPDIR="$T/tmp" STUB=ok run "$T/files/brief.md" "$T/files/subject.diff")
say "$RC$(ls -A "$T/tmp" | wc -l | tr -d ' ')" "00" "a run that counts: exit 0, its temporary folder removed"
RC=$(TMPDIR="$T/tmp" STUB=nomarker run "$T/files/brief.md" "$T/files/subject.diff")
say "$RC$(ls -A "$T/tmp" | wc -l | tr -d ' ')" "10" "a run that does not: exit 1, removed too"

echo ""
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
