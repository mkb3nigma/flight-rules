#!/usr/bin/env bash
# The skills catalogue must agree with itself: every skill directory has a
# SKILL.md whose frontmatter name matches, every .claude/skills pointer names a
# real skill and nothing is unregistered, and README's table lists exactly the
# shipped set. This is the docs-currency rule for the one place drift is
# mechanical. Run: ./catalogue.test.sh (from anywhere; no args).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../hooks/test-lib.sh" || exit 2

SKILLS=$(find skills -mindepth 1 -maxdepth 1 -type d | sed 's|skills/||' | sort)

echo "Each skill: frontmatter name matches its directory, description present:"
for s in $SKILLS; do
  f="skills/$s/SKILL.md"
  [ -f "$f" ] || { bad "$s has no SKILL.md"; continue; }
  name=$(sed -n '2,6p' "$f" | sed -n -E 's/^name: (.*)$/\1/p' | head -1)
  desc=$(sed -n '2,8p' "$f" | sed -n -E 's/^description: (.*)$/\1/p' | head -1)
  [ "$name" = "$s" ] || { bad "$f: name '$name' ≠ directory '$s'"; continue; }
  [ -n "$desc" ]    || { bad "$f: no description"; continue; }
  [ ${#desc} -le 250 ] || { bad "$f: description is ${#desc} chars — pickers truncate"; continue; }
  ok "$s"
done

echo "Pointer files in .claude/skills/ match the shipped set one-to-one:"
POINTERS=$(find .claude/skills -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sed 's|.claude/skills/||' | sort)
# A skill that maintains this repo only lives whole in .claude/skills/ and does not ship;
# it is named here, so a stray or misnamed directory fails rather than passing as one
# (0.28.0 release review). Anything else there is a pointer at a shipped skill.
REPO_ONLY_SKILLS="upstream-check"
# unshipped_verdict <dir> <name>: what is wrong with <dir>/<name>, a directory that is not
# a shipped skill — nothing for a repo-only skill named above.
unshipped_verdict() {
  if grep -q "skills/$2/SKILL.md" "$1/$2/SKILL.md" 2>/dev/null; then
    echo "$1/$2 points at a skill that does not exist"
  else
    case " $REPO_ONLY_SKILLS " in
      *" $2 "*) ;;
      *) echo "$1/$2 is neither a pointer at a shipped skill nor a repo-only skill this test names" ;;
    esac
  fi
}
for p in $POINTERS; do
  if ! grep -q "^$p\$" <<<"$SKILLS"; then
    v=$(unshipped_verdict .claude/skills "$p"); [ -z "$v" ] || bad "$v"
    REPO_ONLY="${REPO_ONLY-}$p "
  else
    grep -q "skills/$p/SKILL.md" ".claude/skills/$p/SKILL.md" 2>/dev/null || bad ".claude/skills/$p/SKILL.md does not reference skills/$p/SKILL.md"
  fi
  pn=$(sed -n -E 's/^name: (.*)$/\1/p' ".claude/skills/$p/SKILL.md" | head -1)
  [ "$pn" = "$p" ] || bad ".claude/skills/$p: frontmatter name '$pn' ≠ '$p'"
done
for s in $SKILLS; do
  grep -q "^$s\$" <<<"$POINTERS" || bad "skills/$s has no pointer in .claude/skills/ — not runnable in this repo"
done
ok "$(wc -w <<<"$SKILLS" | tr -d ' ') shipped skills, each with a pointer; this repo's own: ${REPO_ONLY:-none}"
# The real tree has no stray directory, so the verdict is also run on one that does: a
# check no input reaches is no check (fix review of 0.28.0's release review).
T=$(mktemp -d) || { bad "could not make a temp dir for the repo-only fixture"; T=""; }
if [ -n "$T" ]; then
  for d in stray upstream upstream-check ghost; do mkdir -p "$T/$d"; printf -- '---\nname: %s\n---\n' "$d" > "$T/$d/SKILL.md"; done
  echo 'Read and follow `skills/ghost/SKILL.md`.' >> "$T/ghost/SKILL.md"
  for d in stray upstream; do
    [ -n "$(unshipped_verdict "$T" "$d")" ] && ok "a stray $d/ is refused" || bad "a stray $d/ passed as repo-only"
  done
  [ -z "$(unshipped_verdict "$T" upstream-check)" ] && ok "…the named repo-only skill is not" || bad "the named repo-only skill was refused"
  case "$(unshipped_verdict "$T" ghost)" in *"points at a skill that does not exist") ok "…and a pointer at a missing skill is named as one" ;; *) bad "a pointer at a missing skill was not named" ;; esac
  rm -rf "$T"
fi

echo "README catalogue lists exactly the shipped skills:"
LISTED=$(sed -n -E 's/^\| \[`\/([a-z-]+)`\]\(skills\/[a-z-]+\/SKILL\.md\).*/\1/p' README.md | sort)
for s in $SKILLS; do grep -q "^$s\$" <<<"$LISTED" || bad "README table is missing /$s"; done
for l in $LISTED; do grep -q "^$l\$" <<<"$SKILLS" || bad "README table lists /$l, which does not ship"; done
[ "$SKILLS" = "$LISTED" ] && ok "README table matches"

# The range scan carries a third copy of the six (#114), for the commits no commit-time
# hook read: a merge's incoming history, a --no-verify commit. A copy that drifts would
# pass a branch whose key the guard knows. /pre-merge-check item 6 runs it and keeps no
# list of its own: a re-added Markdown copy is a fourth that nothing runs.
GUARD=hooks/agent/pre-commit-check.sh
GUARD_PATS=$(sed -n -E "s/^[[:space:]]*if hit '(.*)'; then\$/\1/p" "$GUARD")
[ -n "$GUARD_PATS" ] || bad "$GUARD: no \`hit '…'\` patterns found — this test is reading the wrong thing"
# range_pats <file>: its `pat '…' '…'` lines' patterns, one per line.
range_pats() { sed -n -E "s/^pat '([^']*)' '.*'\$/\1/p" "$1"; }
# same_six <label> <file>: its patterns, as a set, are the guard's.
same_six() {
  local p; p=$(range_pats "$2")
  [ -n "$p" ] || { bad "$2: no \`pat '…'\` lines found — this test is reading the wrong thing"; return; }
  if [ "$(sort <<<"$GUARD_PATS")" = "$(sort <<<"$p")" ]; then
    ok "$1: $(wc -l <<<"$p" | tr -d ' ') patterns, the guard's set"
  else
    bad "$1 and $GUARD disagree on the secret patterns: $(diff <(sort <<<"$GUARD_PATS") <(sort <<<"$p") | grep '^[<>]' | tr '\n' ' ')"
  fi
}
echo "The range scan's patterns match the guard's (#114):"
RANGE=hooks/git/secret-scan-range.sh
same_six "$RANGE" "$RANGE"
# Shown to fail: a copy with one pattern changed must not pass.
T=$(mktemp -d) || exit 2
sed 's/^pat .AKIA\[A-Z0-9\]{16}./pat '"'"'AKIA[A-Z0-9]{17}'"'"'/' "$RANGE" > "$T/r.sh"
if [ "$(range_pats "$T/r.sh" | grep -c 'AKIA\[A-Z0-9\]{17}')" = 1 ] \
   && [ "$(sort <<<"$GUARD_PATS")" != "$(range_pats "$T/r.sh" | sort)" ]; then
  ok "…a copy with one pattern changed is told apart"
else
  bad "…a copy with one pattern changed is not told apart: the check above proves nothing"
fi
rm -rf "$T"
# …and the .env rule: which path counts, and the templates let through. Three copies,
# none can import another's (CD1; /dg of 8c93eb4, V11). Each file's is read out of it,
# `\/` (awk) read as `/` (grep), and the guard's is the one the others must equal.
echo "The .env rule is the same in the guard, pre-commit and the range scan:"
# env_rule <file>: its .env path pattern, then its template list, on one line.
env_rule() {
  local m x
  m=$(grep -oE '\(\^\|\\?/\)\\\.env\(\\\.\|\$\)' "$1" | head -1 | sed 's|\\/|/|')
  x=$(sed -n -E 's/.*\\\.env\\\.\(([a-z|]+)\)\$.*/\1/p' "$1" | head -1)
  printf '%s %s' "$m" "$x"
}
G_ENV=$(env_rule "$GUARD")
case $G_ENV in "(^|/)\.env(\.|$) "?*) ;; *) bad "$GUARD: no .env rule found (got '$G_ENV') — this test is reading the wrong thing" ;; esac
for f in hooks/git/pre-commit "$RANGE"; do
  say "$(env_rule "$f")" "$G_ENV" "$f: the guard's .env rule"
done
T=$(mktemp -d) || exit 2
sed 's/example|sample|template|dist|md/example|sample|template|md/' "$RANGE" > "$T/r.sh"
[ "$(env_rule "$T/r.sh")" != "$G_ENV" ] && ok "…a copy with one template dropped is told apart" \
  || bad "…a copy with one template dropped is not told apart: the check above proves nothing"
rm -rf "$T"
SKILL=skills/pre-merge-check/SKILL.md
echo "/pre-merge-check item 6 runs the range scan and keeps no pattern list:"
item6=$(awk '/^6\. \*\*Secrets scan\*\*/{f=1} /^7\. /{f=0} f' "$SKILL")
[ -n "$item6" ] || bad "$SKILL: no item 6 found — this test is reading the wrong thing"
case $item6 in *"secret-scan-range.sh <dest>..HEAD"*) ok "item 6 names secret-scan-range.sh <dest>..HEAD" ;;
               *) bad "item 6 does not name secret-scan-range.sh <dest>..HEAD" ;; esac
n=0; while IFS= read -r pat; do [ -n "$pat" ] && grep -qF -- "$pat" "$SKILL" && n=$((n+1)); done <<<"$GUARD_PATS"
say "$n" 0 "…and carries none of the six patterns (a copy there is one nothing runs)"

# The git pre-commit hook runs the same six on what the commit records (#71). A key the
# agent guard knows and the git hook does not is a key that leaks through `git add && commit`.
echo "The git pre-commit hook's patterns match the guard's:"
GITHOOK=hooks/git/pre-commit
HOOK_PATS=$(sed -n -E "s/^[[:space:]]*if hit '(.*)'; then\$/\1/p" "$GITHOOK")
[ -n "$HOOK_PATS" ] || bad "$GITHOOK: no \`hit '…'\` patterns found — this test is reading the wrong thing"
if [ "$(sort <<<"$GUARD_PATS")" = "$(sort <<<"$HOOK_PATS")" ]; then
  ok "$(wc -l <<<"$HOOK_PATS" | tr -d ' ') patterns, same set in both"
else
  bad "$GITHOOK and $GUARD disagree on the secret patterns: $(diff <(sort <<<"$GUARD_PATS") <(sort <<<"$HOOK_PATS") | grep '^[<>]' | tr '\n' ' ')"
fi

echo "Every file a skill names beside itself is there, and every file there is named:"
# Steps that only some runs need keep their rule and point at a file beside SKILL.md
# (#119). A missing file leaves the step pointing at nothing; a file no step names is
# a contract nothing reads. The convention is the phrase "`<file>` beside this file",
# in SKILL.md or in a file it names.
MISS=0; NREF=0
for s in $SKILLS; do
  d="skills/$s"
  # Lines joined first: prose wraps the phrase anywhere.
  refs=$(cat "$d"/*.md | tr '\n' ' ' | grep -oE '`[A-Za-z0-9._-]+`[[:space:]]+beside[[:space:]]+this[[:space:]]+file' \
    | sed -E 's/^`([^`]*)`.*/\1/' | sort -u)
  for r in $refs; do
    NREF=$((NREF+1))
    [ -f "$d/$r" ] || { MISS=$((MISS+1)); bad "$d names \`$r\` beside it; there is no $d/$r"; }
  done
  for f in $(find "$d" -mindepth 1 -maxdepth 1 -type f ! -name SKILL.md -exec basename {} \; | sort); do
    grep -qxF -- "$f" <<<"$refs" || { MISS=$((MISS+1)); bad "$d/$f is named nowhere in $d as \`$f\` beside this file"; }
  done
done
[ "$MISS" -eq 0 ] && ok "$NREF named, all present; no file unnamed"

echo "A guide's topic files: rule shape, unique IDs, size, and the source map:"
# A guide is a skill with topic files beside SKILL.md (skills/ux/, #159). Every rule line
# is `- **<ID>** [<kind>] …`, so a reader knows how far to trust it; IDs are unique so a
# finding can cite one; files stay small enough to load for a small task; and
# sources.md names the rules each source carries, so an update to a source says which
# rules to re-read (/upstream-check). An ID is a capital and a number (A1), or that
# behind a guide's prefix of two to four capitals and a hyphen (UX-A01): §7 of the
# principles labels a reply's actions A1… and decisions D1…, so /ux's own A1 read two
# ways (owner, 2026-11-12). guide_verdict <dir>: one line per problem. Lines are counted
# by awk, not wc -l, which skips a last line with no newline after it: perception.md
# passed the limit at 151 lines that way (Gemini's review of feature/ux-rules, 2026-12-09).
# The limits are the owner's: 120 and 150 until the owner raised them (2026-12-09), when a
# review fix to a rule in a full file could not fit without cutting other rules' clauses.
# Each is written here once; the fixture's expected messages below pin the values.
GUIDE_SKILL_MAX=150 GUIDE_TOPIC_MAX=200
GID='([A-Z]{2,4}-)?[A-Z][0-9]+'
nlines() { awk 'END{print NR}' "$1"; }
guide_verdict() {
  local d="$1" f n ids dup mapped
  [ -f "$d/SKILL.md" ] && [ "$(nlines "$d/SKILL.md")" -gt "$GUIDE_SKILL_MAX" ] && echo "$d/SKILL.md is over $GUIDE_SKILL_MAX lines"
  for f in "$d"/*.md; do
    case "$(basename "$f")" in SKILL.md|sources.md) continue ;; esac
    n=$(nlines "$f"); [ "$n" -gt "$GUIDE_TOPIC_MAX" ] && echo "$f is $n lines, over $GUIDE_TOPIC_MAX"
    grep -n '^- \*\*' "$f" | grep -vE '^[0-9]+:- \*\*'"$GID"'\*\* \[(standard|finding|rule of thumb)\] [^ ]' \
      | sed "s|^|$f:|; s|$| — not a rule line: - **<ID>** [standard\|finding\|rule of thumb] <rule>|"
  done
  ids=$(cat "$d"/*.md | sed -n -E 's/^- \*\*('"$GID"')\*\* .*/\1/p')
  dup=$(sort <<<"$ids" | uniq -d | tr '\n' ' '); [ -n "$dup" ] && echo "$d: rule IDs used twice: $dup"
  [ -f "$d/sources.md" ] || return 0
  mapped=$(sed -n -E 's/^\|.*\| (living|fixed) \| (.*) \|$/\2/p' "$d/sources.md" | tr ' ' '\n' | sed '/^$/d' | sort -u)
  for n in $mapped; do grep -qx "$n" <<<"$ids" || echo "$d/sources.md names $n, which no topic file has"; done
  for n in $(cat "$d"/*.md | sed -n -E 's/^- \*\*('"$GID"')\*\* \[(standard|finding)\].*/\1/p'); do
    grep -qx "$n" <<<"$mapped" || echo "$d: $n is a [standard] or [finding] rule no source in sources.md carries"
  done
}
G=0
for d in skills/*/; do
  d=${d%/}; [ "$(find "$d" -maxdepth 1 -name '*.md' ! -name SKILL.md | xargs grep -lE '^- \*\*'"$GID"'\*\* \[' 2>/dev/null)" ] || continue
  G=$((G+1)); v=$(guide_verdict "$d")
  if [ -z "$v" ]; then ok "$d: every rule well formed, IDs unique, within size, every standard and finding sourced"
  else while IFS= read -r l; do bad "$l"; done <<<"$v"; fi
done
[ "$G" -gt 0 ] || bad "no guide found — this test is reading the wrong thing"
# Each check, shown to fail on a fixture that breaks it: a check no input reaches is none.
T=$(mktemp -d) || { bad "could not make a temp dir for the guide fixture"; T=""; }
if [ -n "$T" ]; then
  { printf -- '---\nname: g\n---\n'; for i in $(seq "$GUIDE_SKILL_MAX"); do echo filler; done; } > "$T/SKILL.md"
  { printf -- '- **A1** [standard] Fine.\n- **A2** [opinion] Not a kind.\n- **A1** [finding] Twice.\n- **B9** [finding] Unsourced.\n'
    # The prefixed form: well formed, and caught twice and unsourced; a prefix in lower
    # case, or a prefix with no letter and number after it, is no ID.
    printf -- '- **UX-A01** [standard] Fine.\n- **UX-A01** [finding] Twice.\n- **UX-B09** [finding] Unsourced.\n'
    printf -- '- **ux-A03** [standard] Lower-case prefix.\n- **UX-** [standard] Bare prefix.\n- **UXABC-A04** [standard] Long prefix.\n'
    for i in $(seq "$GUIDE_TOPIC_MAX"); do echo filler; done; } > "$T/topic.md"
  # One line over, the last with no newline after it: wc -l counts the limit itself.
  { for i in $(seq "$GUIDE_TOPIC_MAX"); do echo filler; done; printf 'last'; } > "$T/unended.md"
  printf '| Src | Kind | Rules |\n|---|---|---|\n| X | fixed | A1 Z7 UX-A01 UX-Z07 |\n' > "$T/sources.md"
  v=$(guide_verdict "$T")
  for want in "SKILL.md is over 150" "topic.md is 210 lines, over 200" "unended.md is 201 lines, over 200" "A2" "used twice: A1 UX-A01" "names Z7" "B9 is a" \
      "names UX-Z07" "UX-B09 is a" "Lower-case prefix" "Bare prefix" "Long prefix"; do
    grep -q -- "$want" <<<"$v" && ok "the fixture's \"$want\" is caught" || bad "the fixture's \"$want\" was not caught: $v"
  done
  # At the limits exactly, nothing is said of size: a SKILL.md of $GUIDE_SKILL_MAX lines,
  # front matter counted, and a topic file of $GUIDE_TOPIC_MAX. A file with a malformed
  # rule line sits beside them, read after topic.md (zz.md sorts last), so the same run
  # must say something past topic.md's size check: a check that died or returned before
  # deciding says nothing, and would pass the silence alone.
  mkdir -p "$T/at"
  { printf -- '---\nname: g\n---\n'; for i in $(seq $((GUIDE_SKILL_MAX - 3))); do echo filler; done; } > "$T/at/SKILL.md"
  for i in $(seq "$GUIDE_TOPIC_MAX"); do echo filler; done > "$T/at/topic.md"
  printf -- '- **A1** [opinion] Not a kind.\n' > "$T/at/zz.md"
  v=$(guide_verdict "$T/at")
  say "$(nlines "$T/at/SKILL.md") $(nlines "$T/at/topic.md")" "$GUIDE_SKILL_MAX $GUIDE_TOPIC_MAX" "…the at-limit fixture is built at the limits"
  grep -q "zz.md" <<<"$v" && ok "…the at-limit run says something (its malformed line)" || bad "the at-limit run said nothing: the check may have died: $v"
  grep -qE "SKILL.md is over|topic.md is [0-9]+ lines" <<<"$v" && bad "a file at the limit was reported over it: $v" || ok "…and a SKILL.md and a topic file at the limits are not reported"
  rm -rf "$T"
fi

echo "A guide's audit scores every topic file in its table:"
# audit.md scores each area from the rules whose ID letter it names (`UX-A` …). A topic
# file added to SKILL.md's table and missing from that list is walked, its findings
# filed, and its area never scored, with nothing to say so: visual-craft.md (UX-K) was
# the first letter added after the list was written (owner, 2026-12-09). Only the score
# section counts, so a letter named elsewhere in audit.md does not pass.
# audit_verdict <dir>: one line per problem; a guide with no audit.md has none.
audit_verdict() {
  local d="$1" topics scored f p l
  [ -f "$d/audit.md" ] || return 0
  topics=$(sed -n -E 's/^\| `([A-Za-z0-9._-]+\.md)` beside this file \|.*/\1/p' "$d/SKILL.md")
  [ -n "$topics" ] || { echo "$d/SKILL.md: no topic table row read — this test is reading the wrong thing"; return 0; }
  scored=$(awk '/^## The score/{f=1; next} /^## /{f=0} f' "$d/audit.md")
  [ -n "$scored" ] || { echo "$d/audit.md: no '## The score' section read — this test is reading the wrong thing"; return 0; }
  for f in $topics; do
    [ -f "$d/$f" ] || continue   # a missing file is the check above's to name
    p=$(sed -n -E 's/^- \*\*(([A-Z]{2,4}-)?[A-Z])[0-9]+\*\* .*/\1/p' "$d/$f" | sort -u)
    [ -n "$p" ] || { echo "$d/$f is in the topic table, but no rule ID was read from it"; continue; }
    for l in $p; do grep -qF "\`$l\`" <<<"$scored" || echo "$d/audit.md scores no area for $l, the rules of $f"; done
  done
}
A=0
for d in skills/*/; do
  d=${d%/}; [ -f "$d/audit.md" ] || continue
  A=$((A+1)); v=$(audit_verdict "$d")
  if [ -z "$v" ]; then ok "$d: every topic file's letter has an area in audit.md's score"
  else while IFS= read -r l; do bad "$l"; done <<<"$v"; fi
done
[ "$A" -gt 0 ] || bad "no guide with an audit.md found — this test is reading the wrong thing"
# Shown to fail on a fixture that breaks it: a check no input reaches is none.
T=$(mktemp -d) || { bad "could not make a temp dir for the audit fixture"; T=""; }
if [ -n "$T" ]; then
  mkdir -p "$T/g" "$T/n"
  printf '| Read | When |\n|---|---|\n| `a.md` beside this file | x |\n| `z.md` beside this file | x |\n| `none.md` beside this file | x |\n' > "$T/g/SKILL.md"
  printf -- '- **UX-A01** [standard] x\n' > "$T/g/a.md"
  printf -- '- **UX-Z01** [standard] x\n- **UX-Z02** [finding] x\n' > "$T/g/z.md"
  printf 'no rules here\n' > "$T/g/none.md"
  printf '## The score\n\n**a** (`UX-A`)\n\n## Later\n\n`UX-Z` named outside the score\n' > "$T/g/audit.md"
  v=$(audit_verdict "$T/g")
  for want in "scores no area for UX-Z, the rules of z.md" "none.md is in the topic table, but no rule ID"; do
    grep -qF -- "$want" <<<"$v" && ok "the fixture's \"$want\" is caught" || bad "the fixture's \"$want\" was not caught: $v"
  done
  grep -qF 'UX-A,' <<<"$v" && bad "a letter the score names was reported: $v" || ok "…and a letter the score names is not reported"
  printf 'no table\n' > "$T/n/SKILL.md"; printf '## The score\n' > "$T/n/audit.md"
  grep -qF 'reading the wrong thing' <<<"$(audit_verdict "$T/n")" && ok "…and a SKILL.md with no table is named as read wrong" || bad "a SKILL.md with no table passed"
  # A table, and an audit.md with no score section: the guard after the table's is reached.
  mkdir -p "$T/s"; cp "$T/g/SKILL.md" "$T/g/a.md" "$T/g/z.md" "$T/g/none.md" "$T/s/"
  printf '## Findings\n\n`UX-A` `UX-Z`\n' > "$T/s/audit.md"
  grep -qF "no '## The score' section read" <<<"$(audit_verdict "$T/s")" && ok "…and an audit.md with no score section is named as read wrong" || bad "an audit.md with no score section passed"
  rm -rf "$T"
fi

echo "mission-ready: every item rests on a pinned source, and every item a pin names exists:"
# The skill's items rest on published sources pinned in UPSTREAMS.md, whose Feeds cell
# names the items each source carries; the skill has no sources.md. An item with no row
# has no warrant on record, and a row naming an item since renumbered sends
# /upstream-check to an item that is not there. MR_NO_PIN: the role line, which rests on
# this repo's own rules/engineering-principles.md §4. Only a row's Feeds cell (its second
# column) counts, and an item ID in bold the item pattern does not read (indented, or
# `**MR-C02**:`), or an item that starts with its ID unbolded (`- MR-C08 …`), fails
# rather than going unsourced (V9 of the /dg of bf8746f: an ID named only in a pin cell
# passed; W17 of the /dg of 7a326de: an unbolded item was skipped). mr_verdict <skill dir> <upstreams file>: one line per problem.
MR_NO_PIN="MR-C07"
mr_verdict() {
  local d="$1" u="$2" items bold plain fed dup i
  items=$(cat "$d"/*.md | sed -n -E 's/^- \*\*(MR-[A-Z][0-9]+)\*\* .*/\1/p')
  [ -n "$items" ] || { echo "$d: no MR- item found — this test is reading the wrong thing"; return 0; }
  bold=$(cat "$d"/*.md | grep -oE '\*\*MR-[A-Z][0-9]+\*\*' | tr -d '*' | sort -u)
  plain=$(cat "$d"/*.md | sed -n -E 's/^[[:space:]]*[-*][[:space:]]+(MR-[A-Z][0-9]+).*/\1/p' | sort -u)
  for i in $bold $plain; do grep -qx "$i" <<<"$items" || echo "$d: $i is written in a shape this test does not read as an item"; done
  dup=$(sort <<<"$items" | uniq -d | tr '\n' ' '); [ -n "$dup" ] && echo "$d: item IDs used twice: $dup"
  fed=$(awk -F'|' '/^\|/ && $3 ~ /skills\/mission-ready\// {print $3}' "$u" | grep -oE 'MR-[A-Z][0-9]+' | sort -u)
  for i in $fed; do grep -qx "$i" <<<"$items" || echo "$u names $i, which $d does not have"; done
  for i in $(sort -u <<<"$items"); do
    case " $MR_NO_PIN " in *" $i "*) continue ;; esac
    grep -qx "$i" <<<"$fed" || echo "$d: $i rests on no source pinned in $u"
  done
}
v=$(mr_verdict skills/mission-ready UPSTREAMS.md)
if [ -z "$v" ]; then ok "every item is pinned or is the role line; no pin names a missing item"
else while IFS= read -r l; do bad "$l"; done <<<"$v"; fi
# Each check, shown to fail on a fixture that breaks it: a check no input reaches is none.
T=$(mktemp -d) || { bad "could not make a temp dir for the mission-ready fixture"; T=""; }
if [ -n "$T" ]; then
  mkdir -p "$T/s" "$T/e"
  printf -- '- **MR-C01** Pinned.\n- **MR-C02** Unpinned.\n- **MR-C07** The role.\n- **MR-C01** Twice.\n  - **MR-C03** Indented.\n- **MR-C04**: Colon.\n- MR-C05 Plain.\n' > "$T/s/SKILL.md"
  # Y names MR-C02 for another skill; Z names it only in its pin cell: neither pins it.
  printf '| X | `skills/mission-ready/SKILL.md` (MR-C01, MR-C03, MR-C04, MR-C09) | web page | p | d |\n| Y | `skills/ux/x.md` (MR-C02) | web page | p | d |\n| Z | `skills/mission-ready/SKILL.md` () | web page | unlike MR-C02 | d |\n' > "$T/u.md"
  printf 'no items here\n' > "$T/e/SKILL.md"
  v=$(mr_verdict "$T/s" "$T/u.md")
  for want in "names MR-C09" "MR-C02 rests on no source" "used twice: MR-C01" \
      "MR-C03 is written in a shape" "MR-C04 is written in a shape" "MR-C05 is written in a shape"; do
    grep -q -- "$want" <<<"$v" && ok "the fixture's \"$want\" is caught" || bad "the fixture's \"$want\" was not caught: $v"
  done
  grep -q 'MR-C07' <<<"$v" && bad "the role line was asked for a pin: $v" || ok "…and the role line is not asked for one"
  grep -q 'no MR- item found' <<<"$(mr_verdict "$T/e" "$T/u.md")" && ok "…and a skill with no item is named as read wrong" || bad "a skill with no item passed"
  rm -rf "$T"
fi

echo "The code-design rules and the skill that checks them carry the same rule IDs:"
# rules/opt-in/code-design.md is the one place the rules are written (owner, 2026-11-28:
# a rule restated elsewhere is changed in one place and not the other). The checking
# skill's breaches.md is keyed by rule ID, the skill and the rules name rules by ID, and
# /dg sends the rules by naming the skill's section that finds the file. So: the two ID
# lists are the same, every ID named exists, and that section exists. This compares IDs;
# it cannot see a rule restated in other words, which /dg is asked to look for.
# A rule line is "- **CDn Title.** …" and a breaches.md section "### CDn": written once
# here, and read by both checks below. A line that looks like one and is not in its
# shape is reported, not skipped (MISSION.md: a construct seen but not read is stopped).
RULE_ID_SED='s/^- \*\*(CD[0-9]+) .*/\1/p'; SECTION_ID_SED='s/^### (CD[0-9]+)$/\1/p'
rule_ids() { sed -n -E "$RULE_ID_SED" "$1"; }
# id_drift <rules file> <breaches file>: one line per problem.
id_drift() {
  local r b f
  for f in "$1" "$2"; do [ -r "$f" ] || { echo "could not read $f"; return; }; done
  r=$(rule_ids "$1" | sort); b=$(sed -n -E "$SECTION_ID_SED" "$2" | sort)
  [ -n "$r" ] || { echo "no rule IDs read from $1"; return; }
  [ -n "$b" ] || { echo "no rule IDs read from $2"; return; }
  grep -nE '^[[:space:]]*([-*][[:space:]]*(\*\*)?|\*\*)CD[0-9]+' "$1" | while IFS=: read -r n l; do
    [ -n "$(sed -n -E "$RULE_ID_SED" <<<"$l")" ] || echo "a rule line not in the shape \"- **CDn Title.**\", so not read: line $n of the rules file"
  done
  grep -nE '^#+[[:space:]]*(\*\*)?CD[0-9]+' "$2" | while IFS=: read -r n l; do
    [ -n "$(sed -n -E "$SECTION_ID_SED" <<<"$l")" ] || echo "a section heading not in the shape \"### CDn\", so not read: line $n of breaches.md"
  done
  [ -z "$(uniq -d <<<"$r")" ] || echo "a rule ID is used twice in the rules file: $(uniq -d <<<"$r" | tr '\n' ' ')"
  [ -z "$(uniq -d <<<"$b")" ] || echo "a rule ID is used twice in breaches.md: $(uniq -d <<<"$b" | tr '\n' ' ')"
  comm -3 <(uniq <<<"$r") <(uniq <<<"$b") | tr -d '\t' | sed '/^$/d; s|^|in only one of the rules file and breaches.md: |'
}
# id_unknown <rules file> <file>…: each rule ID a file names that the rules file lacks,
# with the file that names it.
id_unknown() {
  local r f
  for f in "$@"; do [ -r "$f" ] || { echo "could not read $f"; return; }; done
  r=$(rule_ids "$1")
  [ -n "$r" ] || { echo "no rule IDs read from $1"; return; }
  shift
  grep -oHE '\bCD[0-9]+\b' "$@" | sort -u | while IFS=: read -r f i; do
    grep -qx "$i" <<<"$r" || echo "$f names $i, which the rules file does not have"
  done
}
CDR=rules/opt-in/code-design.md; CDS=skills/code-design-check
v=$(id_drift "$CDR" "$CDS/breaches.md")
[ -z "$v" ] && ok "$(sed -n -E "$SECTION_ID_SED" "$CDS/breaches.md" | grep -c .) rules, the same IDs in both" || while IFS= read -r l; do bad "$l"; done <<<"$v"
v=$(id_unknown "$CDR" "$CDR" "$CDS/SKILL.md" "$CDS/breaches.md")
[ -z "$v" ] && ok "…and every rule ID the rules and the skill name exists" || while IFS= read -r l; do bad "$l"; done <<<"$v"
SEC='The rules are one file'
grep -qx "## $SEC" "$CDS/SKILL.md" && ok "$CDS/SKILL.md has the section /dg relies on, *$SEC*" || bad "$CDS/SKILL.md has no '## $SEC' heading, which skills/dg/SKILL.md step 2 points at"
grep -qF "*$SEC*" skills/dg/SKILL.md && ok "…and /dg points at it by that name" || bad "skills/dg/SKILL.md step 2 no longer names *$SEC*, so /dg's way to the rules file is gone"
T=$(mktemp -d "${TMPDIR:-/tmp}/cd-ids.XXXXXX") || { bad "could not make a temp dir for the rule-ID fixture"; T=""; }
if [ -n "$T" ]; then
  printf -- '- **CD1 One.** x\n- **CD2 Two.** x\n- **CD2 Again.** x\n- **CD3 Three.** x\n- **CD5: Bad shape.** x\n**CD7 No bullet.** x\n-**CD8 No space.** x\nCD13 at the start of a wrapped line\n' > "$T/rules.md"
  printf '### CD1\n### CD3\n### CD3\n### CD4\n## CD6 extra\n### **CD1**\n' > "$T/breaches.md"; : > "$T/empty.md"
  v=$(id_drift "$T/rules.md" "$T/breaches.md")
  for want in "only one of the rules file and breaches.md: CD2" "only one of the rules file and breaches.md: CD4" \
      "used twice in the rules file: CD2" "used twice in breaches.md: CD3" "not read: line 5 of the rules file" \
      "not read: line 6 of the rules file" "not read: line 7 of the rules file" "not read: line 5 of breaches.md" "not read: line 6 of breaches.md"; do
    grep -qF -- "$want" <<<"$v" && ok "the fixture's \"$want\" is caught" || bad "the fixture's \"$want\" was not caught: $v"
  done
  grep -qw 'CD1' <<<"$v" && bad "an ID both files have was reported: $v" || ok "…and an ID both have is not reported"
  grep -qF 'line 8 of the rules file' <<<"$v" && bad "a prose line that starts with a rule ID was read as a rule line: $v" || ok "…nor a prose line that only starts with a rule ID"
  say "$(id_drift "$T/empty.md" "$T/breaches.md")" "no rule IDs read from $T/empty.md" "…a rules file with no IDs is named, and nothing else said"
  say "$(id_drift "$T/rules.md" "$T/none.md")" "could not read $T/none.md" "…a file that is not there is named as such"
  printf 'See CD3 and CD9.\n' > "$T/skill.md"
  say "$(id_unknown "$T/rules.md" "$T/skill.md")" "$T/skill.md names CD9, which the rules file does not have" "…and an ID a skill names that no rule has is caught, with the file that names it"
  say "$(id_unknown "$T/rules.md" "$T/skill.md" "$T/none.md")" "could not read $T/none.md" "…and a file it cannot read is named, not passed"
  say "$(id_unknown "$T/empty.md" "$T/skill.md")" "no rule IDs read from $T/empty.md" "…and a rules file with no IDs is named, not every ID called unknown"
  rm -rf "$T"
fi

# A command a skill or rule gives the assistant must be one the agent guard lets it run.
# The guard refuses a command that continues a line with `\` and names git (#239), and
# the skills' own stamp, feature-start's three steps and pr-create's body did, as
# written (0.30.0 release review, P3-1). Each fenced block with a line ending in `\` is
# fed to the guard itself, on a feature branch, so this test holds no copy of the rule
# (fix review, C1): a block counts when the guard refuses it for the continuation.
# continued_git <file>…: "<file>:<line of the fence>" for each such block; a line
# starting "could not" when the guard could not be run.
continued_git() {
  local w r f out rc
  w=$(mktemp -d) && r=$(mktemp -d) || { echo "could not make a temp dir"; return; }
  if ! (cd "$r" && git init -q -b main . && git config core.hooksPath /dev/null &&
        git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init &&
        git checkout -q -b feature/x) >/dev/null 2>&1; then
    echo "could not make the guard's fixture repo"; rm -rf "$w" "$r"; return
  fi
  # A fence closes only on a run of backticks at least as long as the one that opened it,
  # as CommonMark has it, so a ```bash block quoted inside a ````markdown one is that
  # block's text; and only a shell block, or one with no language, is a command (fix
  # review, XG1).
  awk -v W="$w" '
    FNR == 1 { inb = 0 }
    /^[[:space:]]*```/ {
      line = $0; sub(/^[[:space:]]*/, "", line); match(line, /^`+/); fl = RLENGTH
      rest = substr(line, fl + 1)
      if (!inb) {
        inb = 1; open = fl; cont = 0; body = ""; start = FNR
        info = tolower(rest); sub(/^[[:space:]]+/, "", info); sub(/[[:space:]].*$/, "", info)
        shell = (info == "" || info ~ /^(bash|sh|zsh|shell|console)$/)
        next
      }
      if (fl >= open && rest ~ /^[[:space:]]*$/) {
        if (shell && cont) {
          n++; print FILENAME ":" start > (W "/" n ".where"); printf "%s", body > (W "/" n ".cmd")
          close(W "/" n ".where"); close(W "/" n ".cmd")
        }
        inb = 0; next
      }
    }
    inb { body = body $0 "\n"; if ($0 ~ /\\$/) cont = 1 }' "$@"
  for f in "$w"/*.cmd; do
    [ -e "$f" ] || continue
    out=$(jq -n --rawfile c "$f" '{tool_input:{command:$c}}' | (cd "$r" && CLAUDE_PROJECT_DIR="$r" bash "$ROOT/$GUARD") 2>/dev/null); rc=$?
    if [ "$rc" -ne 0 ]; then echo "could not run the guard on $(cat "${f%.cmd}.where"): exit $rc"
    elif grep -q 'continues a line with a backslash' <<<"$out"; then cat "${f%.cmd}.where"; fi
  done
  rm -rf "$w" "$r"
}
echo "No command in a skill or rule continues a line with \\ and names git (#239):"
CG_FILES=$( (find skills rules .flight-rules/skills .claude/skills -name '*.md' 2>/dev/null; echo AGENTS.md) | sort)
[ -n "$CG_FILES" ] || bad "no skill or rule files found — this test is reading the wrong thing"
# shellcheck disable=SC2086
cg=$(continued_git $CG_FILES)
[ -z "$cg" ] && ok "$(wc -l <<<"$CG_FILES" | tr -d ' ') files, none" || bad "the guard refuses these blocks as written: $(tr '\n' ' ' <<<"$cg")"
T=$(mktemp -d) || { bad "could not make a temp dir for the continuation fixture"; T=""; }
if [ -n "$T" ]; then
  printf '%s\n' 'Run:' '  ```bash' '  git notes add -f \' '    HEAD' '  ```' > "$T/wrapped.md"
  printf '%s\n' '```bash' 'git notes add -f -m x HEAD &&' '  ls \\' '```' '```sh' 'ls \' '  -la' '```' > "$T/fine.md"
  say "$(continued_git "$T/wrapped.md")" "$T/wrapped.md:2" "…a wrapped git command in an indented fence is caught, by the guard"
  say "$(continued_git "$T/fine.md")" "" "…and a line ending in &&, an even run of \\, or a wrapped command naming no git is not"
  printf '%s\n' '````markdown' '```bash' 'git log \' '  -1' '```' '````' '```' 'git status \' '  -s' '```' '```text' 'git diff \' '```' > "$T/nested.md"
  say "$(continued_git "$T/nested.md")" "$T/nested.md:7" "…a block quoted inside a longer fence, or in a text one, is not a command; the plain block after it is read"
  rm -rf "$T"
fi

echo "Plugin description names every skill that has a slash command in it:"
for s in $(grep -oE '/[a-z-]+' .claude-plugin/plugin.json | tr -d / | sort -u); do
  grep -q "^$s\$" <<<"$SKILLS" || bad "plugin.json mentions /$s, which does not ship"
done
ok "plugin.json mentions only shipped skills"

finish
