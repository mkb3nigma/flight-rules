#!/usr/bin/env bash
# Tests for prereview/agy.sh, against a stub agy on PATH (no network, no real agy).
# Run: bash prereview/agy.test.sh
set -uo pipefail
# The script reads these; a value exported in the caller's shell would change the runs.
unset AGY_PRINT_TIMEOUT AGY_MAX_PROMPT_BYTES STUB
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
SCRIPT="$HERE/agy.sh"
. "$HERE/../hooks/test-lib.sh" || exit 2

T=$(tmpd) || { echo "mktemp failed"; exit 2; }
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/files" "$T/elsewhere"

# What agy prints is a fixture beside this file, one run that counts, and each case is
# that run edited (CD21), not shapes typed from what agy.sh reads (0.30.0 release review,
# K15). Its name says what it is: no recorded run was at hand, and a real agy run calls
# the model over the network, so it was RECONSTRUCTED from the lines this test typed
# before, which were written against agy 1.5.16. Swap in a recorded run when one is made.
FIXTURE="$HERE/agy-1.5.16-reconstructed.jsonl"
[ -s "$FIXTURE" ] || die "the stream-json fixture $FIXTURE is missing"
export FIXTURE

# The stub: STUB picks the edit; it saves its stdin and cwd, and writes the model line
# into the --log-file it is given, as agy 1.5.16 does.
cat > "$T/bin/agy" <<'STUB'
#!/usr/bin/env bash
log=""; prev=""
for a in "$@"; do [ "$prev" = --log-file ] && log=$a; prev=$a; done
cat > "$STUB_DIR/stdin"; pwd -P > "$STUB_DIR/cwd"; printf '%s\n' "$@" > "$STUB_DIR/args"
[ -n "$log" ] && echo "I1124 model_resolver.go:107] Resolving model gemini-stub-high" > "$log"
mode=${STUB:-ok}
[ "$mode" = exit ] && { echo "fatal: stub refused" >&2; exit 3; }
python3 -I - "$FIXTURE" "$mode" <<'PY'
import json, sys
mode = sys.argv[2]
run = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
init = next(e for e in run if e["event"] == "init")
res = next(e for e in run if e["event"] == "result")["result"]
if mode == "perm": init["init"]["permission_mode"] = "always-allow"
if mode == "nomarker": res["response"] = "| G1 | something |"
if mode == "markermid": res["response"] = "PRE-REVIEW COMPLETE: 1 findings\n| G1 | said after it |"
if mode == "nullresp": res["response"] = None
if mode == "respint": res["response"] = 5
if mode == "resplist": res["response"] = ["PRE-REVIEW COMPLETE: 1 findings"]
if mode == "error": res["status"], res["error"] = "ERROR", "stub error"
if mode == "nostatus": del res["status"], res["error"]
# The marker built at run time: written out, it sat in this file, and a review of a diff
# holding the file would quote it and fail (0.30.0 fix review, XF2).
if mode == "truncated": res["response"] = "The subject was cut: <%s %d bytes>.\nPRE-REVIEW COMPLETE: 0 findings" % ("truncated", 41033)
out = [json.dumps(e) for e in run]
if mode == "noinit": out.pop(0)
if mode == "noresult": out.pop()
# Lines no run that counts holds, typed: a tool step, and two that are JSON but not of
# the shape agy.sh reads (K13).
if mode == "tool": out.insert(1, json.dumps({"event": "step_update", "step_update": {"step_type": "tool", "state": "ERROR"}}))
if mode == "notobject": out.insert(1, json.dumps(["not", "an", "object"]))
if mode == "initnokey": out[0] = json.dumps({"event": "init"})
print("\n".join(out))
PY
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
# What agy was sent, read back: one stream-json user message, brief then subject, ending
# with the line that says to use no tools (L1, L2).
sent() { python3 -I - "$T/stdin" <<'CHECK'
import json, sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
try:
    e = json.loads(lines[0]) if len(lines) == 1 else None
    c = e["message"]["content"] if e and e.get("event") == "user" else None
except (ValueError, TypeError, KeyError):
    c = None
if c is None:
    print("not one stream-json user message")
elif not (c.startswith("BRIEF-MARKER") and 0 < c.find("SUBJECT-MARKER")):
    print("brief and subject not in order")
elif not c.rstrip().endswith("Review from the text above alone. Use no tools: no file reads, no terminal, "
                             "no search. A tool call makes this run not count."):
    print("no closing no-tools line")
else:
    print("ok")
CHECK
}
say "$(sent)" "ok" "…as one stream-json message: brief, subject, then the line saying to use no tools"
# The flags agy was given, one per line in $T/args: a pair is a flag and its value.
pair() { awk -v a="$1" -v b="$2" 'p == a && $0 == b { f = 1 } { p = $0 } END { exit !f }' "$T/args" && echo "$1 $2"; }
say "$(pair --input-format stream-json)" "--input-format stream-json" "…told agy its stdin is stream-json"
say "$(pair --output-format stream-json)" "--output-format stream-json" "…asked for stream-json back"
say "$(pair --effort high)" "--effort high" "…at high effort"
say "$(pair --print-timeout 840s)" "--print-timeout 840s" "…with the inner time limit"
say "$(grep -cx -- --sandbox "$T/args")$(tail -1 "$T/args")" "1--print=" "…sandboxed, and headless (--print= last)"
# bash 3.2 cannot parse a case inside $( ), so this is a function.
where_agy_ran() { local c; c=$(cat "$T/cwd"); if [ "$(basename "$c")" = cwd ] && [ "$c" != "$T/elsewhere" ]; then echo apart; else echo "inside: $c"; fi; }
say "$(where_agy_ran)" "apart" "…agy ran in an empty folder of its own, not the caller's"

echo "A subject too big for one argument still goes through (K5):"
head -c 2000000 /dev/zero | tr '\0' 'x' > "$T/files/big.diff"
RC=$(AGY_MAX_PROMPT_BYTES=3000000 STUB=ok run "$T/files/brief.md" "$T/files/big.diff")
say "$RC$( [ "$(wc -c < "$T/stdin")" -gt 2000000 ] && echo big)" "0big" "a 2 MB subject, the cap raised past it: exit 0, all of it on stdin"

# agy keeps about 190 KB of a prompt and the run still counted (0.30.0 release review, P2-4).
echo "A prompt over what agy reads whole is refused, never sent:"
head -c 200000 /dev/zero | tr '\0' 'x' > "$T/files/over.diff"; rm -f "$T/stdin"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/over.diff")
say "$RC$(grep -c 'over the 180000 agy reads whole (AGY_MAX_PROMPT_BYTES): split the subject' "$T/err")$(grep -c 'could not build' "$T/err")$([ -e "$T/stdin" ] && echo sent || echo unsent)" "110unsent" "a 200 KB subject at the default cap: exit 1, said, with how to split, agy never called"
head -c 170000 /dev/zero | tr '\0' 'x' > "$T/files/under.diff"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/under.diff")
say "$RC" "0" "…a 170 KB one, under it, goes"
RC=$(AGY_MAX_PROMPT_BYTES=lots STUB=ok run "$T/files/brief.md" "$T/files/subject.diff")
say "$RC$(grep -c "AGY_MAX_PROMPT_BYTES='lots' is not a whole number" "$T/err")" "21" "…a cap that is not a number: exit 2, said"

echo "Relative paths, resolved before agy runs elsewhere (K6):"
RC=$( (cd "$T/files" && PATH="$T/bin:$PATH" bash "$SCRIPT" brief.md subject.diff > "$T/out" 2> "$T/err"); echo $?)
say "$RC$(grep -c SUBJECT-MARKER "$T/stdin")" "01" "brief.md and subject.diff given relative to the caller: read, and sent"
cp "$T/files/brief.md" "$T/files/-brief.md"; cp "$T/files/subject.diff" "$T/files/-"; rm -f "$T/stdin"
RC=$( (cd "$T/files" && printf ' \n' | PATH="$T/bin:$PATH" bash "$SCRIPT" -brief.md - > "$T/out" 2> "$T/err"); echo $?)
say "$RC$(grep -c SUBJECT-MARKER "$T/stdin")" "01" "files named -brief.md and - (a blank stdin beside them): read as files, and sent (G1)"

echo "Nothing to review is refused, never sent (K6):"
rm -f "$T/stdin"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/no-such.diff")
say "$RC$(grep -c 'missing, unreadable, empty or blank' "$T/err")$([ -e "$T/stdin" ] && echo sent || echo unsent)" "21unsent" "a missing subject: exit 2, said, agy never called"
: > "$T/files/empty.diff"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/empty.diff")
say "$RC$(grep -c 'missing, unreadable, empty or blank' "$T/err")" "21" "an empty subject: exit 2, said"
printf '\n \t\n' > "$T/files/blank.diff"; rm -f "$T/stdin"
RC=$(STUB=ok run "$T/files/brief.md" "$T/files/blank.diff")
say "$RC$(grep -c 'missing, unreadable, empty or blank' "$T/err")$([ -e "$T/stdin" ] && echo sent || echo unsent)" "21unsent" "a blank subject (an empty diff written with echo): exit 2, said, agy never called (L6)"
RC=$(STUB=ok run "$T/files/no-brief.md" "$T/files/subject.diff")
say "$RC$(grep -c 'missing, unreadable, empty or blank' "$T/err")" "21" "a missing brief: exit 2, said"
RC=$(STUB=ok run "$T/files/brief.md")
say "$RC$(grep -c '^usage:' "$T/err")" "21" "one argument: exit 2, usage"

echo "Runs that do not count (step 2's check):"
for c in "nomarker:does not end with the completion line" "tool:reached for a tool" "perm:not request-review" "error:status is 'ERROR'" "noresult:printed no result" "exit:agy exited 3: fatal: stub refused" \
         "markermid:does not end with the completion line" "nullresp:does not end with the completion line" \
         "noinit:permission mode is None" "nostatus:status is None" \
         "truncated:quotes agy's <truncated N bytes> marker" \
         "notobject:line 2 of agy's stream-json is not an object, so the run cannot be read: [\"not\", \"an\", \"object\"]" \
         "initnokey:line 1 of agy's stream-json has event init but no init object, so the run cannot be read: {\"event\": \"init\"}" \
         "respint:line 2 of agy's stream-json has a result whose response is not text, so the run cannot be read: {\"event\": \"result\"" \
         "resplist:line 2 of agy's stream-json has a result whose response is not text, so the run cannot be read: {\"event\": \"result\""; do
  s=${c%%:*}; why=${c#*:}
  RC=$(STUB=$s run "$T/files/brief.md" "$T/files/subject.diff")
  # A Python traceback is no reason: the script's own message, and nothing else (K13).
  say "$RC$(grep -cF -- "$why" "$T/err")$(grep -c 'PRE-REVIEW COMPLETE' "$T/out")$(grep -c Traceback "$T/err")" "1100" "$s: exit 1, \"$why\", no reply passed on"
done

echo "No agy on PATH:"
RC=$( (cd "$T/elsewhere" && PATH="/usr/bin:/bin" bash "$SCRIPT" "$T/files/brief.md" "$T/files/subject.diff" > "$T/out" 2> "$T/err"); echo $?)
say "$RC$(grep -c 'agy is not installed' "$T/err")" "11" "exit 1, said"

echo "Leaves nothing behind:"
mkdir "$T/tmp"; rm -f "$T/cwd"
RC=$(TMPDIR="$T/tmp" STUB=ok run "$T/files/brief.md" "$T/files/subject.diff")
# First that the folder was made where it is looked for, or its absence proves nothing (L4).
made_under_tmp() { local d; d=$(dirname "$(cat "$T/cwd" 2>/dev/null)"); if [ "$(dirname "$d")" = "$T/tmp" ] && [ "${d##*/agy-prereview.}" != "$d" ]; then echo yes; else echo "no: $d"; fi; }
say "$(made_under_tmp)" "yes" "a run that counts: agy ran in a folder made under TMPDIR"
say "$RC$(ls -A "$T/tmp" | wc -l | tr -d ' ')" "00" "…exit 0, and that folder removed"
RC=$(TMPDIR="$T/tmp" STUB=nomarker run "$T/files/brief.md" "$T/files/subject.diff")
say "$RC$(ls -A "$T/tmp" | wc -l | tr -d ' ')" "10" "a run that does not: exit 1, removed too"

finish
