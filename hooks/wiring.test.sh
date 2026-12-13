#!/usr/bin/env bash
# Tests for the WIRING — does each install path actually register every agent hook?
#
# This exists because the two paths shipped different subsets for the life of the
# plugin and nothing noticed (found 2026-09-10): hooks.json registered the principles
# injector and the guard but not session-start.sh, so plugin users got no install
# health check; hooks/README.md's snippet registered session-start.sh and the guard
# but not the injector, so hand-wired users got no rules injected — half of what this
# playbook does. The catalogue test keeps README/plugin.json/skills in agreement;
# nothing kept the wiring in agreement with the scripts that exist.
#
# Run: ./wiring.test.sh   (no args, no network)

set -uo pipefail
H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$H/.." && pwd)"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test-lib.sh" || exit 2
# inject() below decodes the hook's JSON with python3; without it every injection case
# failed as "nothing injected", which names the wrong cause.
command -v python3 >/dev/null 2>&1 || { echo "  ❌ harness: python3 is required — this suite decodes the hooks' JSON with it" >&2; exit 2; }

# The agent-facing hooks this repo ships. Git hooks live in hooks/git/ and are wired by
# core.hooksPath (install.sh), not by either of these files, so they are not listed.
AGENT_HOOKS="session-start-rules.sh agent/session-start.sh agent/pre-commit-check.sh"

echo "Every agent hook that exists is registered by the plugin:"
for h in $AGENT_HOOKS; do
  [ -f "$ROOT/hooks/$h" ] || { FAIL=$((FAIL+1)); echo "  ❌ hooks/$h does not exist"; continue; }
  grep -qF "$h" "$H/hooks.json"; say "$?" 0 "hooks.json registers $h"
done

echo "…and by the without-plugin snippet in the README:"
SNIPPET=$(sed -n '/^## Wiring (Claude Code)$/,/^## /p' "$H/README.md")
for h in $AGENT_HOOKS; do
  grep -qF "$h" <<<"$SNIPPET"; say "$?" 0 "README snippet registers $h"
done

echo "The registered paths point at files that exist:"
# ${CLAUDE_PLUGIN_ROOT}/hooks/x → hooks/x relative to the repo root.
while IFS= read -r p; do
  [ -z "$p" ] && continue
  [ -f "$ROOT/$p" ]; say "$?" 0 "hooks.json path exists: $p"
done < <(grep -o '${CLAUDE_PLUGIN_ROOT}/[^"\\]*' "$H/hooks.json" | sed 's|${CLAUDE_PLUGIN_ROOT}/||')

echo "hooks.json is valid JSON and wires the guard exactly once:"
if command -v jq >/dev/null 2>&1; then
  jq -e . "$H/hooks.json" >/dev/null 2>&1; say "$?" 0 "hooks.json parses"
  N=$(jq '[.hooks.PreToolUse[]?.hooks[]? | select(.command | test("pre-commit-check"))] | length' "$H/hooks.json")
  [ "$N" = "1" ]; say "$?" 0 "the guard is registered once (got $N)"
  M=$(jq '[.hooks.SessionStart[]?.hooks[]?] | length' "$H/hooks.json")
  [ "$M" = "2" ]; say "$?" 0 "both SessionStart hooks are registered (got $M)"
  # No event fires on /reload-plugins, so the next prompt says when it changed the
  # session's version (#94) — the plugin's copy only, which says so with --plugin: a
  # hand-wired copy beside it recorded its own version and flipped the notice (fix
  # review, 2026-10-24). The flag, not CLAUDE_PLUGIN_ROOT in the hook's environment,
  # which no test here can show the loader exports.
  P='[.hooks.UserPromptSubmit[]?.hooks[]? | select(.command | test("agent/session-start\\.sh\" --prompt --plugin$"))] | length'
  [ "$(jq "$P" "$H/hooks.json")" = 1 ]; say "$?" 0 "hooks.json wires session-start.sh --prompt --plugin to UserPromptSubmit once"
  S='[.hooks.SessionStart[]?.hooks[]? | select(.command | test("agent/session-start\\.sh\" --plugin$"))] | length'
  [ "$(jq "$S" "$H/hooks.json")" = 1 ]; say "$?" 0 "…and session-start.sh --plugin to SessionStart"
  W='[.. | objects | select(has("command")) | .command | select(test("agent/session-start\\.sh") and (test("--plugin") or test("--prompt")))] | length'
  [ "$(jq "$W" "$ROOT/.claude/settings.json")" = 0 ]; say "$?" 0 ".claude/settings.json, hand-wired, wires neither --plugin nor --prompt"
  [ "$(sed -n '/^```json$/,/^```$/p' <<<"$SNIPPET" | sed '1d;$d' | jq "$W" 2>/dev/null)" = 0 ]; say "$?" 0 "…nor does the README snippet"
  # Under any matcher but Bash the guard never sees a git command, and was counted wired.
  G='[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select(.command | test("pre-commit-check"))] | length'
  [ "$(jq "$G" "$H/hooks.json")" = 1 ]; say "$?" 0 "hooks.json wires the guard under the Bash matcher"
  [ "$(jq "$G" "$ROOT/.claude/settings.json")" = 1 ]; say "$?" 0 "…and so does .claude/settings.json"
else
  echo "  ⚠️  jq absent — skipping the JSON assertions"
fi

echo "Every registered hook actually RUNS, in the environment each path provides:"
# This suite used to assert registration by grepping hooks.json and the README snippet
# for a filename. It passed 15/15 while the README's without-plugin snippet injected NO
# RULES AT ALL — session-start-rules.sh read ${CLAUDE_PLUGIN_ROOT} under `set -u`, and
# only the plugin sets that. A filename was present in both files; one of them did not
# work. Found 2026-09-11, in the suite written to stop exactly that divergence.
#
# So each path is now EXERCISED, not matched. The distinction matters because the two
# paths differ in more than their text: the plugin sets CLAUDE_PLUGIN_ROOT, and the
# hand-wired snippet does not.

LAB=$(tmpd)
trap 'rm -rf "$LAB"' EXIT
git init -q "$LAB/proj" || die "git init failed in $LAB/proj"
( cd "$LAB/proj" && git config user.email t@t.t && git config user.name t \
  && echo x > f.txt && git add -A && git commit -qm base ) >/dev/null 2>&1 \
  || die "could not build the project fixture in $LAB/proj"
git -C "$LAB/proj" rev-parse --verify -q HEAD >/dev/null || die "no commit in the fixture"

# Output goes to a FILE, not to stdout. An earlier draft returned it via `$(run_hook …)`,
# which runs the function in a subshell — so its FAIL increment was discarded and its ❌
# line was captured as data instead of printed. The suite then reported 23 passed, 0
# failed against a hook that aborts on an unbound variable. A test harness that loses
# failures is the thing this file exists to prevent.
HOOK_OUT="$LAB/hook.out"
run_hook() {   # <label> <env-shape: plugin|handwired> <script>  -> 0 ok, 1 failed
  local label="$1" shape="$2" script="$3" rc
  if [ "$shape" = plugin ]; then
    ( cd "$LAB/proj" && CLAUDE_PLUGIN_ROOT="$ROOT" CLAUDE_PROJECT_DIR="$LAB/proj" \
      bash "$script" </dev/null ) > "$HOOK_OUT" 2>&1; rc=$?
  else
    ( cd "$LAB/proj" && env -u CLAUDE_PLUGIN_ROOT CLAUDE_PROJECT_DIR="$LAB/proj" \
      bash "$script" </dev/null ) > "$HOOK_OUT" 2>&1; rc=$?
  fi
  if [ $rc -ne 0 ] || grep -qi 'unbound variable\|command not found\|No such file' "$HOOK_OUT"; then
    FAIL=$((FAIL+1)); printf '  ❌ %s exits %s: %s\n' "$label" "$rc" "$(head -1 "$HOOK_OUT")"
    return 1
  fi
  return 0
}

for shape in plugin handwired; do
  run_hook "session-start-rules.sh ($shape)" "$shape" "$ROOT/hooks/session-start-rules.sh" && {
    if grep -q 'Engineering Principles' "$HOOK_OUT"; then
      PASS=$((PASS+1)); printf '  ✅ session-start-rules.sh injects the principles (%s)\n' "$shape"
    else
      FAIL=$((FAIL+1)); printf '  ❌ session-start-rules.sh ran but injected nothing (%s)\n' "$shape"
    fi
  }
  run_hook "agent/session-start.sh ($shape)" "$shape" "$ROOT/hooks/agent/session-start.sh" && {
    PASS=$((PASS+1)); printf '  ✅ agent/session-start.sh runs clean (%s)\n' "$shape"
  }
done

# The injected header names the plugin version, because the rules are injected ONCE at
# session start and updating the plugin does not re-inject them — `/reload-plugins`
# refreshes skills and hooks on disk while the session keeps the text it was given
# (reported 2026-09-15 by a peer session reading 0.22.0 from disk while holding 0.21.5's
# principles). Nothing can re-inject into a running session; naming the version is what
# makes the staleness visible instead of invisible.
#
# The version is a NICE-TO-HAVE and the rules are not: reading it must never cost them.
# This script runs under `set -euo pipefail`, so the first version of that sed aborted
# the hook outright wherever .claude-plugin/plugin.json is absent — injecting nothing,
# which is the exact failure the RULES_ROOT fallback exists to prevent. Each shape below
# asserts the RULES arrived first, and the version second.
inject() {   # inject <root> -> the additionalContext, or empty
  ( cd "$LAB/proj" && CLAUDE_PLUGIN_ROOT="$1" bash "$1/hooks/session-start-rules.sh" </dev/null ) 2>/dev/null \
    | python3 -c 'import json,sys
try: print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])
except Exception: pass' 2>/dev/null
}
VER=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/.claude-plugin/plugin.json" | head -1)
OUT=$(inject "$ROOT")
if grep -q 'Engineering Principles' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ rules injected with a plugin.json present\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ nothing injected with a plugin.json present\n'
fi
if grep -qF "plugin $VER is active" <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ the header names the version (%s)\n' "$VER"
else
  FAIL=$((FAIL+1)); printf '  ❌ the header does not name the version — staleness stays invisible\n'
fi

# The principles file opens with `trigger: always_on`: Antigravity loads a plugin rule into
# every session only with that header (its validator: "no valid trigger in the
# frontmatter, so the rule never applies"; shown in a live session, 2026-11-01). Claude
# Code and Codex get the file through this hook instead, which strips the header.
say "$([ "$(head -3 "$ROOT/rules/engineering-principles.md" | tr '\n' '|')" = '---|trigger: always_on|---|' ]; echo $?)" 0 "rules/engineering-principles.md opens with Antigravity's always_on header"
! grep -q 'trigger: always_on' <<<"$OUT"; say "$?" 0 "…and the hook does not inject that header"
# Only that file carries a trigger at all: on any other, Antigravity would load the rule into
# every session (always_on) or at its own discretion (model_decision), and one in
# rules/opt-in/ would stop being opt-in. Any spelling counts — quoted, spaced, CRLF — so a
# misfire is a false positive. The principles file's own match proves grep read.
AO=$(grep -rlE --include='*.md' '^[[:space:]]*trigger[[:space:]]*:' "$ROOT/rules"); RC=$?
AO=$(grep -vxF "$ROOT/rules/engineering-principles.md" <<<"$AO")
say "$RC:${AO:-none}" "0:none" "…and no other rules file has a trigger, so rules/opt-in/ stays opt-in"
sed -n '3p' <<<"$OUT" | grep -q '^# Engineering Principles'; say "$?" 0 "…the injected text starts at the title"

# Opt-in rules the project's conf names in OPT_IN_RULES follow the principles, read from
# rules/opt-in/ beside them (owner, 2026-11-17). Every case also checks the principles
# arrived: an assertion that an opt-in rule is absent passes on a hook that died too.
echo "Opt-in rules named in the conf are injected after the principles:"
say "$(sed -n '/^read_conf() {/,/^}/p' "$ROOT/hooks/session-start-rules.sh")" \
    "$(sed -n '/^read_conf() {/,/^}/p' "$ROOT/hooks/agent/pre-commit-check.sh")" "read_conf is pre-commit-check.sh's, verbatim"
say "$(grep -c 'Engineering Principles' <<<"$OUT"):$(grep -c 'opt-in rule' <<<"$OUT")" "1:0" "no conf: the principles, and no opt-in rule"
mkdir -p "$LAB/proj/.flight-rules" || die "could not make the fixture's .flight-rules/"
printf 'OPT_IN_RULES="communication-style-sbar"   # replies\n' > "$LAB/proj/.flight-rules/conf"
OOUT=$(inject "$ROOT")
say "$(grep -c '^# Engineering Principles' <<<"$OOUT"):$(grep -c '^## The shape' <<<"$OOUT")" "1:1" "named (quoted, a comment after it): the principles, and the rule"
say "$(grep -n -e '^# Engineering Principles' -e '^## The shape' <<<"$OOUT" | cut -d: -f2- | head -1)" "# Engineering Principles for AI Assistants" "…the principles first"
say "$(grep -c 'mkdir -p .flight-rules/rules/opt-in' <<<"$OOUT"):$(grep -c '§7 says what a reply must hold' <<<"$OOUT")" "0:1" "…the rule's body only, from its first ## — not how to opt in (review, 2026-11-17)"
grep -qF 'The opt-in rule `communication-style-sbar` applies in this project: .flight-rules/conf names it' <<<"$OOUT"; say "$?" 0 "…introduced by where it is named"
printf 'OPT_IN_RULES=communication-style-sbar code-design\n' > "$LAB/proj/.flight-rules/conf"
OOUT=$(inject "$ROOT")
CDH=$(grep -m1 '^## ' "$ROOT/rules/opt-in/code-design.md"); CDL=$(tail -n 1 "$ROOT/rules/opt-in/code-design.md")
[ -n "$CDH" ] && [ -n "$CDL" ] || die "could not read the heading and last line of rules/opt-in/code-design.md"
say "$(grep -c '^# Engineering Principles' <<<"$OOUT"):$(grep -c '^## The shape' <<<"$OOUT"):$(grep -cxF "$CDH" <<<"$OOUT")" "1:1:1" "two rules on one line: the principles, and each rule once"
say "$(grep -c '^OPT_IN_RULES=' <<<"$OOUT"):$(grep -cxF -- "$CDL" <<<"$OOUT")" "0:1" "…code-design from its first ## to its last line, how to opt in left out"
# What a valid opt-in rule name is, and how those available are listed, are written in
# the hook and again in the doctor, which says ✅ for a name the hook would skip if the
# two drifted (code-design review, K5). Compared as written: the case pattern, and the
# listing after the folder's name.
optin_case() { grep -E "^[[:space:]]*case \"\\\$[A-Za-z_]+\" in ''\|-\*\|" "$1" | sed -E 's/^[[:space:]]*case "\$[A-Za-z_]+" in ([^)]*)\).*/\1/'; }
optin_list() { grep -E '\(ls "\$[A-Za-z_]+" 2>/dev/null' "$1" | sed -E 's/.*\(ls "\$[A-Za-z_]+" //'; }
say "$(optin_case "$ROOT/hooks/session-start-rules.sh")" "$(optin_case "$ROOT/hooks/flight-rules-doctor.sh")" "the opt-in name check is the doctor's, as written"
say "$(optin_list "$ROOT/hooks/session-start-rules.sh")" "$(optin_list "$ROOT/hooks/flight-rules-doctor.sh")" "…and so is the listing of those available"
say "$(optin_case "$ROOT/hooks/session-start-rules.sh" | grep -c .):$(optin_list "$ROOT/hooks/session-start-rules.sh" | grep -c .)" "1:1" "…each there to compare, once"
AV=$(opt_in_names "$ROOT/rules/opt-in")
: > "$LAB/proj/x.md"   # a file a glob would match, had a name been expanded as one
printf 'OPT_IN_RULES=communication-style-sbar,nope ../engineering-principles * -rf Communication-Style-SBAR\n' > "$LAB/proj/.flight-rules/conf"
OOUT=$(inject "$ROOT")
say "$(grep -c '^# Engineering Principles' <<<"$OOUT"):$(grep -c '^## The shape' <<<"$OOUT")" "1:1" "a list with names it does not have: the principles, and the one that exists"
grep -qF "does not have: nope ../engineering-principles * -rf Communication-Style-SBAR. Available: $AV." <<<"$OOUT"; say "$?" 0 "…and the rest named to the assistant, as written, with what is available — capitals too, in any locale"
rm -f "$LAB/proj/x.md"
printf 'OPT_IN_RULES=\n' > "$LAB/proj/.flight-rules/conf"
OOUT=$(inject "$ROOT")
say "$(grep -c 'Engineering Principles' <<<"$OOUT"):$(grep -c 'opt-in rule' <<<"$OOUT")" "1:0" "OPT_IN_RULES empty: the principles, and nothing else said"
# No plugin variable, run from hooks/ beside rules/ (this repo's own layout): not taken
# for a copy hand-wired in .flight-rules/hooks/, so a missing rule is one this
# flight-rules does not have.
printf 'OPT_IN_RULES=nope\n' > "$LAB/proj/.flight-rules/conf"
NOUT=$( ( cd "$LAB/proj" && env -u CLAUDE_PLUGIN_ROOT bash "$ROOT/hooks/session-start-rules.sh" </dev/null ) 2>/dev/null \
  | python3 -c 'import json,sys
try: print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])
except Exception: pass' 2>/dev/null)
say "$(grep -c '^# Engineering Principles' <<<"$NOUT"):$(grep -c 'this flight-rules does not have: nope' <<<"$NOUT"):$(grep -c 'This hook is hand-wired' <<<"$NOUT")" "1:1:0" "no plugin variable, run from hooks/ beside rules/: not taken for hand-wired"
rm -rf "$LAB/proj/.flight-rules"
# Hand-wired, the hook reads the project's copies of the rules, .flight-rules/rules/ — so
# .flight-rules/rules/opt-in/ — and it said a rule that exists was one "this flight-rules
# does not have", sending the person to a conf that was right (review, 2026-11-17).
HO="$LAB/handopt"; git init -q "$HO" || die "git init failed in $HO"
mkdir -p "$HO/.flight-rules/hooks" "$HO/.flight-rules/rules" || die "could not build $HO"
cp "$ROOT/hooks/session-start-rules.sh" "$HO/.flight-rules/hooks/" && cp "$ROOT/rules/engineering-principles.md" "$HO/.flight-rules/rules/" || die "could not copy into $HO"
printf 'OPT_IN_RULES=communication-style-sbar\n' > "$HO/.flight-rules/conf"
ho() { ( cd "$HO" && env -u CLAUDE_PLUGIN_ROOT bash "$HO/.flight-rules/hooks/session-start-rules.sh" </dev/null ) 2>/dev/null \
  | python3 -c 'import json,sys
try: print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])
except Exception: pass' 2>/dev/null; }
HOUT=$(ho)
say "$(grep -c '^# Engineering Principles' <<<"$HOUT"):$(grep -c 'does not have' <<<"$HOUT")" "1:0" "hand-wired, the copy not made: the principles, and no \"does not have\""
grep -qF "names opt-in rules in OPT_IN_RULES that .flight-rules/rules/opt-in/ does not hold: communication-style-sbar. This hook is hand-wired" <<<"$HOUT"; say "$?" 0 "…it names the folder it read, and that the copy goes there"
mkdir -p "$HO/.flight-rules/rules/opt-in" && cp "$ROOT/rules/opt-in/communication-style-sbar.md" "$HO/.flight-rules/rules/opt-in/" || die "could not copy the opt-in rule into $HO"
HOUT=$(ho)
say "$(grep -c '^# Engineering Principles' <<<"$HOUT"):$(grep -c '^## The shape' <<<"$HOUT")" "1:1" "…and with the copy made: the principles, and the rule"

# A header saved with CRLF is still stripped; one that never closes would strip the whole
# file, so the rules go in whole instead (fix review, 2026-11-01).
HV="$LAB/hdr"; mkdir -p "$HV/hooks" "$HV/rules"; cp "$ROOT/hooks/session-start-rules.sh" "$HV/hooks/"
{ printf -- '---\r\ntrigger: always_on\r\n---\r\n'; sed '1,3d' "$ROOT/rules/engineering-principles.md"; } > "$HV/rules/engineering-principles.md"
HOUT=$(inject "$HV"); ! grep -q 'trigger: always_on' <<<"$HOUT" && grep -q 'Engineering Principles' <<<"$HOUT"; say "$?" 0 "a CRLF header is stripped, the rules kept"
{ printf -- '---\ntrigger: always_on\n'; sed '1,3d' "$ROOT/rules/engineering-principles.md"; } > "$HV/rules/engineering-principles.md"
grep -q 'Engineering Principles' <<<"$(inject "$HV")"; say "$?" 0 "a header that never closes: the rules still go in"

# No plugin.json at all: the hand-wired shape, and where the regression lived.
NP="$LAB/noplugin"; mkdir -p "$NP/hooks" "$NP/rules"
cp "$ROOT/hooks/session-start-rules.sh" "$NP/hooks/"
cp "$ROOT/rules/engineering-principles.md" "$NP/rules/"
if grep -q 'Engineering Principles' <<<"$(inject "$NP")"; then
  PASS=$((PASS+1)); printf '  ✅ rules still injected with NO plugin.json\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ no plugin.json → nothing injected; reading the version cost the rules\n'
fi
# Hand-wired from .flight-rules/hooks/, the sibling rules/ is .flight-rules/rules/, where
# the project's copies are (0.29.0 release review, second pass, V2: read elsewhere, the
# hook exited 0 having injected nothing).
HW="$LAB/handwired"; git init -q "$HW" || die "git init failed in $HW"
mkdir -p "$HW/.flight-rules/hooks" "$HW/.flight-rules/rules" || die "could not build $HW"
cp "$ROOT/hooks/session-start-rules.sh" "$HW/.flight-rules/hooks/" && cp "$ROOT/rules/engineering-principles.md" "$HW/.flight-rules/rules/" || die "could not copy into $HW"
hw() { ( cd "$HW" && env -u CLAUDE_PLUGIN_ROOT bash "$HW/.flight-rules/hooks/session-start-rules.sh" </dev/null ) 2>&1; }
OUT=$(hw); RC=$?
say "$RC$(grep -c 'Engineering Principles' <<<"$OUT")" "01" "hand-wired from .flight-rules/hooks/, the rules in .flight-rules/rules/: injected"
rm "$HW/.flight-rules/rules/engineering-principles.md"
OUT=$(hw); RC=$?
say "$RC:$OUT" "0:" "…and with no rules file anywhere: exit 0, nothing injected"
# And a plugin.json that is not JSON at all.
mkdir -p "$NP/.claude-plugin"; printf 'not json\n' > "$NP/.claude-plugin/plugin.json"
if grep -q 'Engineering Principles' <<<"$(inject "$NP")"; then
  PASS=$((PASS+1)); printf '  ✅ rules still injected with a malformed plugin.json\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ malformed plugin.json → nothing injected\n'
fi
# Without jq the hook builds its JSON with python3, which adopters without jq rely on, and
# runs it with -I, so a json.py in the project is not imported in place of the standard
# library's (security review, 2026-10-13). A PATH without jq, and a planted json.py.
NJ="$LAB/nojq"; mkdir -p "$NJ"
for t in awk sed head cat dirname; do ln -s "$(command -v "$t")" "$NJ/$t" || die "could not link $t"; done
ln -s "$(python3 -I -c 'import sys; print(sys.executable)')" "$NJ/python3" || die "could not link python3"
printf 'raise SystemExit("planted json.py ran")\n' > "$LAB/proj/json.py"
POUT=$( (cd "$LAB/proj" && PATH="$NJ" CLAUDE_PLUGIN_ROOT="$ROOT" "$BASH" "$ROOT/hooks/session-start-rules.sh" </dev/null) 2>/dev/null \
  | python3 -I -c 'import json,sys
try: print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])
except Exception: pass')
rm -f "$LAB/proj/json.py"
grep -q 'Engineering Principles' <<<"$POUT"; say "$?" 0 "without jq, the python3 fallback injects the rules, past a planted json.py"
# Nothing non-ASCII reaches python3 as an argument: under a non-UTF-8 Linux locale
# (latin-1, which Python does not coerce as it does C) an argument is decoded by the
# locale, and the header's em dash arrived garbled (#140, AH-3). macOS decodes arguments
# as UTF-8 whatever the locale, so the test cannot set one; it holds the invariant
# instead — a python3 that refuses a non-ASCII argument, as that locale would misread it.
NA="$LAB/noascii"; mkdir -p "$NA"
for t in awk sed head cat dirname; do ln -s "$(command -v "$t")" "$NA/$t" || die "could not link $t"; done
cat > "$NA/python3" <<SHIM || die "could not write the python3 shim"
#!$BASH
for a in "\$@"; do
  [ -z "\$(printf '%s' "\$a" | LC_ALL=C $(command -v tr) -d '\\000-\\177')" ] || { echo "non-ASCII argument" >&2; exit 3; }
done
exec "$(python3 -I -c 'import sys; print(sys.executable)')" "\$@"
SHIM
chmod +x "$NA/python3"
AOUT=$( (cd "$LAB/proj" && PATH="$NA" CLAUDE_PLUGIN_ROOT="$ROOT" "$BASH" "$ROOT/hooks/session-start-rules.sh" </dev/null) 2>/dev/null \
  | python3 -I -c 'import json,sys
try: print(json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"])
except Exception: pass')
grep -q 'session — follow them' <<<"$AOUT" && grep -q 'Engineering Principles' <<<"$AOUT"
say "$?" 0 "the python3 fallback passes no text as an argument: the header's em dash and the rules arrive whole"

# The guard is a decision function; exercise it rather than checking it exists.
for shape in plugin handwired; do
  if [ "$shape" = plugin ]; then
    OUT=$(cd "$LAB/proj" && CLAUDE_PLUGIN_ROOT="$ROOT" CLAUDE_PROJECT_DIR="$LAB/proj" \
          bash "$ROOT/hooks/agent/pre-commit-check.sh" \
          <<<'{"tool_input":{"command":"git commit -m x"}}' 2>&1)
  else
    OUT=$(cd "$LAB/proj" && env -u CLAUDE_PLUGIN_ROOT CLAUDE_PROJECT_DIR="$LAB/proj" \
          bash "$ROOT/hooks/agent/pre-commit-check.sh" \
          <<<'{"tool_input":{"command":"git commit -m x"}}' 2>&1)
  fi
  if grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ pre-commit-check.sh denies a commit on master (%s)\n' "$shape"
  else
    FAIL=$((FAIL+1)); printf '  ❌ pre-commit-check.sh did not fire (%s): %s\n' "$shape" "$(head -1 <<<"$OUT")"
  fi
done

echo "The path this repo itself runs is wired too:"
# hooks.json and the README snippet were both checked; .claude/settings.json — the file
# this repo actually runs on — was not, and is where a drop would hurt most here.
for h in $AGENT_HOOKS; do
  grep -qF "$h" "$ROOT/.claude/settings.json"; say "$?" 0 ".claude/settings.json wires $h"
done

echo "Every agent hook is executable (git records the mode; a non-exec hook is silent):"
for h in $AGENT_HOOKS; do
  [ -x "$ROOT/hooks/$h" ]; say "$?" 0 "hooks/$h is executable"
done

finish
