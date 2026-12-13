#!/usr/bin/env bash
# prereview/agy.sh <brief> <subject> — /dg step 2's Antigravity (agy) pre-review, for this
# repo only (.flight-rules/skills/dg/EXTENSIONS.md). Not shipped: no adopter runs it.
#
# Prints the reviewer's final message on stdout, and "model: <name>" on stderr. Exits 0
# only when the run counts by step 2's check; 1, with the reason on stderr, when it does
# not; 2 on a usage error. Each guard is a way a run once counted while reviewing nothing
# or the wrong thing (the /dg of 9ecbacd, 2026-11-24):
# - a missing, empty or blank brief or subject is refused: `$(cat …)` once handed agy the
#   brief alone, which could answer "0 findings" and pass (K6);
# - the prompt goes on stdin as one stream-json message, never as an argument, which a
#   release-size diff overflows (1.24 MB against macOS's 1 MB; Linux caps one argument
#   at 128 KiB) (K5);
# - a prompt over AGY_MAX_PROMPT_BYTES (its default below) is refused before it is
#   sent, and a reply quoting agy's "<truncated N bytes>" fails: agy kept part of a
#   release-size prompt and the run still counted (0.30.0 release review, P2-4);
# - the model comes from this run's own --log-file, not a glob over every agy log (K7);
# - agy's permission mode must be request-review, under which a headless tool call
#   errors and writes nothing, and any tool step fails the run: --sandbox restricts the
#   terminal only, and --mode plan registers the same tools (probed 2026-11-24) (K8). So
#   the prompt itself ends by saying to use none: a reviewer not told would lose the run
#   (fix review of 80f0230, L1).
# Which model runs is agy's own setting, the owner's choice; this script names none.
set -euo pipefail

die()  { echo "agy-prereview: $*" >&2; exit 1; }
[ $# -eq 2 ] || { echo "usage: prereview/agy.sh <brief> <subject>" >&2; exit 2; }
# Blank counts as empty: an empty diff written with echo is one newline (L6). grep reads
# the file on stdin, so a name starting with "-", or "-" itself, is never an option or
# the caller's stdin (fix review run 3, G1).
for f in "$1" "$2"; do
  [ -f "$f" ] && [ -r "$f" ] && LC_ALL=C grep -q '[^[:space:]]' < "$f" \
    || { echo "agy-prereview: $f is missing, unreadable, empty or blank — nothing to review" >&2; exit 2; }
done
brief=$1; subject=$2   # read below before agy runs anywhere else, so relative paths hold
command -v agy >/dev/null 2>&1 || die "agy is not installed"
command -v python3 >/dev/null 2>&1 || die "python3 is needed to write and read agy's stream-json"

# An explicit template: macOS mktemp -d does not always honour TMPDIR.
work=$(mktemp -d "${TMPDIR:-/tmp}/agy-prereview.XXXXXX") || die "mktemp failed"
trap 'rm -rf "$work"' EXIT
mkdir "$work/cwd"   # agy's workspace: empty, nothing of ours in it

# agy keeps about 190 KB of a prompt and drops the rest with a "<truncated N bytes>"
# marker, and the run still ended in the completion line: all four pre-reviews of the
# 0.30.0 release counted while each saw part of its subject (release review, P2-4). A
# prompt over AGY_MAX_PROMPT_BYTES is refused before it is sent, and a reply that
# quotes the marker does not count (below).
max=${AGY_MAX_PROMPT_BYTES:-180000}
case $max in ''|*[!0-9]*) echo "agy-prereview: AGY_MAX_PROMPT_BYTES='$max' is not a whole number" >&2; exit 2 ;; esac
python3 -I - "$brief" "$subject" "$max" > "$work/in.jsonl" <<'PY' || { [ $? -eq 3 ] && exit 1; die "could not build the prompt"; }
import json, sys
NO_TOOLS = ("Review from the text above alone. Use no tools: no file reads, no terminal, "
            "no search. A tool call makes this run not count.")
text = (open(sys.argv[1], encoding="utf-8").read() + "\n\n"
        + open(sys.argv[2], encoding="utf-8").read() + "\n\n" + NO_TOOLS + "\n")
size, cap = len(text.encode("utf-8")), int(sys.argv[3])
if size > cap:
    print("agy-prereview: the brief and subject come to %d bytes, over the %d agy reads "
          "whole (AGY_MAX_PROMPT_BYTES): split the subject by subsystem or file and run "
          "each part" % (size, cap), file=sys.stderr)
    sys.exit(3)   # 3, not 1: the shell line above reads 3 as said already, and any other
                  # failure, a Python crash included, still reaches its die
print(json.dumps({"event": "user", "message": {"content": text}}))
PY

# An inner limit under /dg's DG_WAIT_MINUTES (default 15), as step 4 asks.
rc=0
(cd "$work/cwd" && agy --input-format stream-json --output-format stream-json \
    --effort high --sandbox --print-timeout "${AGY_PRINT_TIMEOUT:-840s}" \
    --log-file "$work/agy.log" --print= \
    < "$work/in.jsonl" > "$work/out.jsonl" 2> "$work/err.txt") || rc=$?

model=$(grep -o 'Resolving model [^ ]*' "$work/agy.log" 2>/dev/null | head -1 | cut -d' ' -f3) || true
echo "model: ${model:-unreported}" >&2
[ "$rc" -eq 0 ] || die "agy exited $rc: $(head -1 "$work/err.txt" 2>/dev/null || true)"

# The verdict on the run: exit 0 counts. Its message on stderr, the reply on stdout.
python3 -I - "$work/out.jsonl" <<'PY' || exit 1
import json, re, sys
def fail(why):
    print("agy-prereview: " + why, file=sys.stderr)
    sys.exit(1)
# A line that is JSON but not of the shape read here ends the run with what it was:
# read blind, a list or an init with no "init" ended in a Python traceback (0.30.0
# release review, K13).
def shape(n, line, why):
    fail("line %d of agy's stream-json %s, so the run cannot be read: %s"
         % (n, why, line.strip()[:200]))
perm, tools, result = None, 0, None
for n, line in enumerate(open(sys.argv[1], encoding="utf-8"), 1):
    try:
        e = json.loads(line)
    except ValueError:
        continue
    if not isinstance(e, dict):
        shape(n, line, "is not an object")
    ev = e.get("event")
    if ev in ("init", "step_update", "result") and not isinstance(e.get(ev), dict):
        shape(n, line, "has event %s but no %s object" % (ev, ev))
    if ev == "init":
        perm = e["init"].get("permission_mode")
    elif ev == "step_update" and e["step_update"].get("step_type") == "tool":
        tools += 1
    elif ev == "result":
        result = e["result"]
        # null is read as no reply, below; any other non-text reply cannot be read.
        if result.get("response") is not None and not isinstance(result["response"], str):
            shape(n, line, "has a result whose response is not text")
if result is None:
    fail("agy printed no result")
if perm != "request-review":
    fail("agy's permission mode is %r, not request-review: a tool call could have run" % perm)
if tools:
    fail("the reviewer reached for a tool (%d tool step(s)); the prompt says to use none" % tools)
if result.get("status") != "SUCCESS":
    fail("agy's status is %r: %s" % (result.get("status"), result.get("error") or "no error given"))
reply = result.get("response") or ""
if re.search(r"<truncated [0-9]+ bytes>", reply):
    fail("the reply quotes agy's <truncated N bytes> marker: the reviewer saw part of the subject, so the run does not count (or the subject itself holds the marker, quoted back: split it, or reword that line)")
lines = [l for l in reply.splitlines() if l.strip()]
if not lines or not re.fullmatch(r"PRE-REVIEW COMPLETE: [0-9]+ findings", lines[-1].strip()):
    fail("the reply does not end with the completion line: the run does not count")
sys.stdout.write(reply)
PY
