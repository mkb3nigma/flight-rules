#!/usr/bin/env bash
# flight-rules SessionStart hook.
#
# Plugins surface skills/commands/hooks as active primitives, but a plugin's
# rules/*.md are just files — installing the plugin does NOT put them in the
# model's context. This hook fixes that for the behavioural rules: it injects
# engineering-principles.md into every session (startup, resume, clear, compact)
# so the principles are actually followed wherever the plugin is enabled, not
# merely shipped as documentation — and after them, each opt-in rule the project's
# conf names in OPT_IN_RULES.
#
# SessionStart context injection requires JSON on stdout of the shape:
#   {"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"..."}}
# Raw stdout is not the documented contract, so we build that JSON with jq
# (preferred) or python3, and no-op cleanly if neither is available.
set -euo pipefail

# CLAUDE_PLUGIN_ROOT is set by the plugin loader and by nothing else. Under `set -u`
# this line used to abort the hook with "unbound variable" on every hand-wired install
# — so the path documented in hooks/README.md injected NO rules at all, which is the
# exact failure that README section exists to warn about. Fall back to the script's own
# location: rules/ beside its folder, which is right for the plugin directory and for
# hooks/ in the playbook repo itself.
RULES_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
RULES="$RULES_ROOT/rules/engineering-principles.md"
# Not for a copy hand-wired from .flight-rules/hooks/: beside it is .flight-rules/rules/,
# which nothing creates, since a project's copied rules stay in .ai/rules/ — and the
# hook exited 0 having injected nothing (0.29.0 release review, second pass, V2).
if [ -z "${CLAUDE_PLUGIN_ROOT:-}" ] && [ ! -r "$RULES" ]; then
  _top=$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel 2>/dev/null) || _top=""
  [ -z "$_top" ] || { RULES="$_top/.ai/rules/engineering-principles.md"; HAND_WIRED=1; }
fi
[ -r "$RULES" ] || exit 0

# Name the version in the header. The rules are injected ONCE, at session start, and
# updating the plugin does not re-inject them: `/reload-plugins` refreshes skills and
# hooks on disk while the session keeps the text it was given. Reported 2026-09-15 by a
# peer session that had just read 0.22.0's SKILL.md from disk and was still holding
# 0.21.5's principles, confirmed by a phrase that 0.22.0 had deleted.
#
# Nothing here can re-inject into a running session — only a new one can. What this can
# do is make the staleness VISIBLE: with the version in the header, an assistant that
# reads the plugin directory can see the two disagree. Without it, the injected block
# looks current forever.
# `|| true`, and it is not decoration: this script runs under `set -euo pipefail`, so a
# sed that cannot open the file fails the pipeline, fails the assignment, and aborts the
# hook — injecting NOTHING. Which is precisely the failure the RULES_ROOT comment above
# describes, recreated while adding a cosmetic header. Caught by running the hand-wired
# shape before committing; a version is worth nothing if reading it costs the rules.
VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
  "$RULES_ROOT/.claude-plugin/plugin.json" 2>/dev/null | head -1 || true)
# The file opens with a front-matter header (`trigger: always_on`) that Antigravity reads to
# load it into every session (2026-11-01). It means nothing to the model, so it is not
# injected here. Only a block that opens on line 1 is stripped, CRLF or not; one that never
# closes would strip everything, so then the file goes in whole (fix review, 2026-11-01).
BODY=$(awk '{ l = $0; sub(/\r$/, "", l) } NR==1 && l=="---" {fm=1; next} fm && l=="---" {fm=0; next} !fm' "$RULES")
[ -n "$BODY" ] || BODY=$(cat "$RULES")

# Opt-in rules (rules/opt-in/, beside the principles) that the project names in its conf:
# OPT_IN_RULES=<name> …, separated by spaces or commas. Injected from the copy beside the
# principles, so a plugin user copies nothing that could fall out of date (owner,
# 2026-11-17: a pointer alone was easy to miss). read_conf is pre-commit-check.sh's,
# verbatim (wiring.test.sh compares). Nothing here may cost the principles, so every
# step falls through on failure (`|| true`, set -e), and a name that is not a plain
# file name, or that names no rule, is said to the assistant, not acted on.
read_conf() {
  local key="$1" file="$2"
  [ -r "$file" ] || return 1
  sed -n -E "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*(.*)$/\1/p" "$file" \
    | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/' \
    | tail -1
}
PROJECT_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || PROJECT_ROOT=$(pwd)
CONF_REL=.flight-rules/conf
if [ ! -f "$PROJECT_ROOT/$CONF_REL" ] && [ -f "$PROJECT_ROOT/.ai/flight-rules.conf" ]; then CONF_REL=.ai/flight-rules.conf; fi
OPT_DIR="$(dirname "$RULES")/opt-in"
# The letters are spelled out: a range like a-z follows the locale, and under bash 3.2 in
# a UTF-8 one it let capitals through, which inject on a Mac and not on Linux (review,
# 2026-11-17). Only the rule's body goes in, from its first `## `: what comes before it
# says how to opt in, which a project that has is told above it (review, 2026-11-17).
OPT_IN=$(read_conf OPT_IN_RULES "$PROJECT_ROOT/$CONF_REL" || :)
MISSING=""
set -f   # a name is a word, never a glob
for n in $(printf '%s' "$OPT_IN" | tr ',' ' '); do
  case "$n" in ''|-*|*[!abcdefghijklmnopqrstuvwxyz0123456789-]*) MISSING="$MISSING $n"; continue ;; esac
  if [ -f "$OPT_DIR/$n.md" ] && OPT_BODY=$(sed -n '/^## /,$p' "$OPT_DIR/$n.md" 2>/dev/null); then
    [ -n "$OPT_BODY" ] || OPT_BODY=$(cat "$OPT_DIR/$n.md")
    BODY="$BODY

---

The opt-in rule \`$n\` applies in this project: $CONF_REL names it in OPT_IN_RULES. Follow it.

$OPT_BODY"
  else
    MISSING="$MISSING $n"
  fi
done
set +f
if [ -n "$MISSING" ]; then
  AVAIL=$( (ls "$OPT_DIR" 2>/dev/null || :) | sed -n 's/\.md$//p' | tr '\n' ' ' | sed 's/ $//')
  if [ -n "${HAND_WIRED:-}" ]; then
    # A copy hand-wired in .flight-rules/hooks/ reads the project's copies of the rules,
    # and nothing makes .ai/rules/opt-in/: "this flight-rules does not have" a rule that
    # exists sent the person to fix a conf that was right (review, 2026-11-17).
    WHERE="${OPT_DIR#"$_top"/}"
    BODY="$BODY

---

$CONF_REL names opt-in rules in OPT_IN_RULES that $WHERE/ does not hold:$MISSING. This hook is hand-wired, so it reads the project's copies of the rules: copy each into $WHERE/ from flight-rules' rules/opt-in/ (held here: ${AVAIL:-none}). Tell the person."
  else
    BODY="$BODY

---

$CONF_REL names opt-in rules in OPT_IN_RULES that this flight-rules does not have:$MISSING. Available: ${AVAIL:-none}. Tell the person, so they can correct it there."
  fi
fi

HEADER="The flight-rules plugin${VERSION:+ $VERSION} is active. These engineering principles govern how you work in this session — follow them. They were injected when this session started: if the plugin has been updated since, a new session is what picks the change up."

if command -v jq >/dev/null 2>&1; then
  printf '%s\n' "$BODY" | jq -Rs --arg h "$HEADER" \
    '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:($h + "\n\n" + .)}}'
elif command -v python3 >/dev/null 2>&1; then
  # -I: the hook runs in the project, and a json.py there was imported and run in
  # place of the standard library's (security review, 2026-10-13 — reproduced).
  # The text — the header too, whose em dash is not ASCII — arrives on stdin as UTF-8
  # bytes, not as an argument a non-UTF-8 locale could mis-decode (fix review,
  # 2026-11-01, for the rules; #140 for the header).
  printf '%s\n\n%s\n' "$HEADER" "$BODY" | python3 -I -c '
import json, sys
print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "SessionStart",
        "additionalContext": sys.stdin.buffer.read().decode("utf-8"),
    }
}))'
else
  # No JSON tool available — skip injection rather than emit malformed output.
  exit 0
fi
