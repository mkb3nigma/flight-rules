#!/usr/bin/env bash
# secret-scan-range.sh — the secret scan over a range of commits (#114).
#
# The agent guard and git's pre-commit hook judge one commit as it is made. Neither
# reads what a merge brings in, or a commit made where they did not run: before the
# hooks were installed, in a clone that never ran install.sh, with --no-verify, by a
# contributor, or by a clean cherry-pick, revert, rebase or `git am`, which git runs no
# pre-commit for. This reads every commit in a range, one by one, and reports any added
# line matching the six key patterns, and any .env added, edited or renamed away. One by
# one, not the net diff: a key added and removed again inside the range is in the
# history that gets pushed, so it is reported.
#
# Not a git hook: git never runs it. /pre-merge-check item 6 runs it over a branch,
# flight-rules' own CI over each push and PR, and a person over whatever they ask.
#
#   secret-scan-range.sh <A>..<B>   the commits in B not in A: what a merge of B into A,
#                                   or a push of B over A, brings in
#   secret-scan-range.sh <rev>      every commit reachable from <rev>, the root included
#   secret-scan-range.sh --all      every commit reachable from any ref but a stash
#
# Exit 0: nothing found, said in one line with the count of commits read (an empty or
# reversed range shows as its count). Exit 1: a finding, reported by commit, file and
# line, never with the matching text: CI logs are public. Exit 2: it could not scan,
# with the cause and the fix; nothing is reported as clean. The way through, the
# person's call for a reviewed finding: FLIGHT_RULES_GO_AHEAD=1 <the same command>
# exits 0 and says so. A usage error stays 2. It leaves nothing behind: --remerge-diff
# makes a temporary object directory under .git/objects and removes it, and the file
# that holds its pipe stages' errors is removed as soon as it is open.
#
# The six patterns are also in hooks/agent/pre-commit-check.sh and hooks/git/pre-commit;
# skills/catalogue.test.sh fails until all three match.

set -uo pipefail
# Bytes, not characters: under UTF-8, macOS tr stops at an invalid byte and grep skips
# the line that holds it, key and all.
export LC_ALL=C
unset CDPATH

SELF=${0##*/}

# go_ahead <what is passed>: as pre-commit's (MISSION.md, principle 5).
go_ahead() {
  [ "${FLIGHT_RULES_GO_AHEAD:-}" = 1 ] || return 1
  echo "⚠️  flight-rules: going ahead past a stop, as FLIGHT_RULES_GO_AHEAD=1 says — $1. That is the person's decision, never an assistant's own." >&2
}
# usage <what>: exit 2, with no way through: there is nothing to go ahead with.
usage() {
  cat >&2 <<EOF
🔐 flight-rules secret scan: $1
Usage: $SELF <A>..<B> | <rev> | --all   (two dots; three would scan both sides)
Nothing was scanned.
EOF
  exit 2
}
# cannot <cause> <fix> [<detail>]: the range could not be read. Never a clean result.
cannot() {
  go_ahead "a range the secret scan could not read ($1), so it goes unscanned" && exit 0
  cat >&2 <<EOF
🔐 flight-rules secret scan: could not scan — $1.${3:+
$3}
$2
Nothing was scanned. Going ahead unscanned is the person's decision, never an
assistant's own, and it is said when it is used:
  FLIGHT_RULES_GO_AHEAD=1 <the same command>
EOF
  exit 2
}
# last3 <command…>: the command run again, its stderr's last three lines, as
# pre-commit's unread shows git's own error.
last3() { "$@" 2>&1 >/dev/null | tail -n 3; }

# ── The patterns: one `pat` line each, as catalogue.test.sh extracts them ───────────
PATS=(); LABELS=()
pat() { PATS+=("$1"); LABELS+=("$2"); }
pat 'AKIA[A-Z0-9]{16}' 'AWS access key (AKIA...)'
pat '(^|[^A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}' 'API key (sk-... — OpenAI/Anthropic style)'
pat 'gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,}' 'GitHub token (ghp_/gho_/github_pat_...)'
pat 'xox[baprs]-[A-Za-z0-9-]{10,}' 'Slack token (xox...)'
pat 'AIza[0-9A-Za-z_-]{35}' 'Google API key (AIza...)'
pat 'BEGIN [A-Z ]*PRIVATE KEY' 'Private key header (BEGIN ... PRIVATE KEY)'

# ── What to read ─────────────────────────────────────────────────────────────────────
[ $# -eq 1 ] || usage "it takes one argument, $# given"
ARG=$1
case $ARG in
  *...*) usage "\`$ARG\` has three dots, which to git means the commits on either side: it would scan the destination's own history too. Use two: <A>..<B>" ;;
  --all) ;;
  -*) usage "unknown option \`$ARG\`" ;;
  '') usage "the argument is empty" ;;
esac
command -v git >/dev/null 2>&1 || cannot "git is not installed" "Install git, then run it again."
git rev-parse --git-dir >/dev/null 2>&1 || cannot "not inside a git repository" "Run it from inside the repository." "$(last3 git rev-parse --git-dir)"
# A shallow clone reads its grafted commit as adding every file, and a range whose base
# it lacks fails: it never reads a range correctly (#114, M2).
SHALLOW=$(git rev-parse --is-shallow-repository 2>/dev/null)
case $SHALLOW in
  false) ;;
  true) cannot "this is a shallow clone, which lacks the history the range needs" "Run git fetch --unshallow; in GitHub Actions, give actions/checkout fetch-depth: 0." ;;
  *) cannot "git rev-parse --is-shallow-repository printed '${SHALLOW}'" "Check the repository with git status." "$(last3 git rev-parse --is-shallow-repository)" ;;
esac
# verify <rev>: it names a commit here, or the scan stops. A forced push's old tip, or a
# base never fetched, is the usual cause.
verify() {
  git rev-parse --verify -q "$1^{commit}" >/dev/null 2>&1 \
    || cannot "\`$1\` does not name a commit in this clone" "Fetch it (git fetch, or git fetch origin $1), or name a revision that is here."
}
case $ARG in
  # A stash is no commit anyone pushed: --all leaves refs/stash out (/dg of 8c93eb4, V12).
  --all) RANGE=(--exclude=refs/stash --all); SHOWN="all refs" ;;
  *..*) A=${ARG%%..*}; B=${ARG#*..}; verify "${A:-HEAD}"; verify "${B:-HEAD}"
        RANGE=("${A:-HEAD}..${B:-HEAD}"); SHOWN=$ARG ;;
  *) verify "$ARG"; RANGE=("$ARG"); SHOWN=$ARG ;;
esac
N=$(git rev-list --count "${RANGE[@]}" -- 2>/dev/null) || cannot "git rev-list could not count the commits in $SHOWN" "Fix the cause git names, then run it again." "$(last3 git rev-list --count "${RANGE[@]}" --)"

# ── How a merge is read ──────────────────────────────────────────────────────────────
# --remerge-diff (git 2.36+) shows what a merge commit holds beyond git's own merge of
# its parents: the conflict resolution, as pre-commit scans it. A combined diff
# (-c/--cc) ignores --text and prints "Binary files differ" (#114, M1). Older git reads
# each parent's diff instead: more is scanned, never less, and it is said. A merge of
# three or more parents gets no remerge-diff at all, only a warning on stderr and exit 0
# (/dg of 8c93eb4, V3), so it is read in a pass of its own, against each parent: what
# came in through it is reported again, and an octopus that merges the destination in
# reports the destination's keys as the branch's (#210), on any git; said when it runs.
MERGES=(--remerge-diff); CFG=()
if ! git log --remerge-diff --max-count=0 "${RANGE[@]}" -- >/dev/null 2>&1; then
  MERGES=(-m); CFG=(-c log.diffMerges=separate)
  echo "flight-rules secret scan: this git has no --remerge-diff (2.36+), so each merge is read against each parent: what came in through it is reported again, and a merge of the destination into a branch reports the destination's own keys (#210)." >&2
fi
N3=$(git rev-list --count --min-parents=3 "${RANGE[@]}" -- 2>/dev/null) || cannot "git rev-list could not count the merges of three or more parents in $SHOWN" "Fix the cause git names, then run it again." "$(last3 git rev-list --count --min-parents=3 "${RANGE[@]}" --)"

# Every flag stops config or the environment from changing what git prints, which would
# leave the reader below nothing to see: --no-color (color.ui), --no-ext-diff
# (diff.external, GIT_EXTERNAL_DIFF), --no-textconv (a driver that redacts), --text (a
# -diff attribute), the prefixes (diff.noprefix, diff.mnemonicPrefix), diff.relative (a
# run from a subfolder would read only it), core.quotePath (a non-ASCII path), and
# log.showSignature (gpg lines among the diff's). Context lines are counted below, so
# a line number stays true where diff.interHunkContext or GIT_DIFF_OPTS=-u3 puts them
# in; diff.suppressBlankEmpty would print a blank one as an empty line, uncounted (/dg
# of 6871cb2, W4). -M: a moved file's lines are not added.
# --root: a first commit is read. %x01 marks each commit: no diff line starts with that
# byte.
GIT=(git -c core.quotePath=false -c diff.relative=false -c log.showSignature=false
     -c diff.suppressBlankEmpty=false
     ${CFG[@]+"${CFG[@]}"})
LOGF=(log --format=%x01%H -p -U0 --root -M --text --no-color --no-ext-diff
      --no-textconv --src-prefix=a/ --dst-prefix=b/ --submodule=short)
NAMEF=(log --format=%x01%H --name-status -M --root --no-color)
OCTO=(-c log.diffMerges=separate log -m --min-parents=3)

# failed_stage <last> <status…>: which stage of a pipeline failed, 1 for the first, 0 for
# none. Every status is read: grep's 1, no match, is the one clean result besides 0, and
# only where grep is last. A stage whose reader died fails too: killed by SIGPIPE (141),
# or, where SIGPIPE is ignored as a CI runner can leave it, exiting 1 or 2 on its failed
# write (GitHub's macOS runner, 2026-12-06: tr "Broken pipe", awk "i/o error"). A reader
# never fails because its writer did (it reads an end, not an error), so the cause is
# the last stage that failed otherwise; with only 141s, the first of them. Two stages
# that fail on their own are named by the later one; the status list in the message
# shows both.
failed_stage() {
  local last=$1 i=0 n st pipe=0 hit=0; shift; n=$#
  for st in "$@"; do
    i=$((i+1))
    [ "$st" = 0 ] && continue
    [ $i -eq $n ] && [ "$last" = grep ] && [ "$st" = 1 ] && continue
    [ "$st" = 141 ] && { [ $pipe -eq 0 ] && pipe=$i; continue; }
    hit=$i
  done
  [ $n -gt 0 ] || { echo 1; return; }
  [ $hit -gt 0 ] && { echo $hit; return; }
  echo $pipe
}
# The stages after git write their stderr to fd 3, not the screen: where SIGPIPE is
# ignored, a stage writing to one that died prints its own write error ahead of the
# cause (Fable's review of the CI fixes, 2026-12-06). stage_err prints the rest, for
# the cause line to carry: a stage's own reason, a grep out of memory, an awk that
# cannot read its program (review 1, F2). It leaves out each write error and the
# indented lines after one (macOS awk's record and line numbers), and puts a note in
# place of any line that quotes what the stage was reading, as macOS awk's "input
# record `...' too long" quotes its first 30 bytes, and of any line a key pattern
# matches: the scan prints no value (review 2, H1). A quote is left out whole, as one
# that cuts a key short matches no pattern (review 3): any line that names a record or
# says "too long" and holds a quote mark, in any awk's wording. Such a line may quote
# nothing scanned (`awk: record separator is "x"`), so the note says "may" (0.30.0
# release review). It prints the first 17 lines and the last 3, with the count of those
# between: a stage that failed after writing 200,000 lines put them all on screen (the
# same review), and a tool's fatal line is usually its last, which the first 20 alone
# lost (review of that fix, F4). Every line printed passes through shown_line. It reads
# in bash alone: the stage that failed may be grep or awk itself.
# fd 3 appends to a temporary file and fd 4 reads it; the file is removed once both are
# open, so nothing is left behind however the scan ends. Not an EXIT trap: with one,
# bash held a TERM or HUP sent to the scan alone until the running pass ended (review
# 2, H2). stage_clear reads fd 4 to its end, so a pass reads only its own stages' lines.
ERRF=$(mktemp "${TMPDIR:-/tmp}/flight-rules-scan.XXXXXX") \
  || cannot "mktemp could not make a temporary file" "Check that ${TMPDIR:-/tmp} is writable, or set TMPDIR to a folder that is."
exec 3>>"$ERRF" 4<"$ERRF" || { rm -f "$ERRF"; cannot "could not open $ERRF" "Check that ${TMPDIR:-/tmp} is writable, or set TMPDIR to a folder that is."; }
rm -f "$ERRF"
stage_clear() { local l; while IFS= read -r -u 4 l; do :; done; }
stage_err() (
  shopt -s nocasematch; skip=0; q='[`'"'"'"]'; shown=0; late=0; t1=""; t2=""; t3=""
  left="(a line of its message that may quote what was scanned is left out)"
  # shown_line <line>: the line, or the note in its place.
  shown_line() {
    local l=$1 p
    case $l in *record*$q*|*'too long'*$q*|*$q*'too long'*) l=$left ;; esac
    for p in "${PATS[@]}"; do
      [[ $l =~ $p ]] && { l=$left; break; }
    done
    printf '%s\n' "$l"
  }
  while IFS= read -r -u 4 l || [ -n "$l" ]; do
    case $l in
      *'broken pipe'*|*'i/o error'*|*'write error'*|*'write failure'*) skip=1; continue ;;
      [[:space:]]*) [ $skip -eq 1 ] && continue ;;
    esac
    skip=0
    if [ $shown -lt 17 ]; then shown_line "$l"; shown=$((shown+1)); continue; fi
    t1=$t2; t2=$t3; t3=$l; late=$((late+1))
  done
  [ $late -le 3 ] || echo "($((late - 3)) more line(s) of its message, left out)"
  [ $late -lt 3 ] || shown_line "$t1"
  [ $late -lt 2 ] || shown_line "$t2"
  [ $late -lt 1 ] || shown_line "$t3"
)
# shortfall <what> <read> <want> <command…>: git can exit 0 having left commits out (a
# --remerge-diff with no writable object store drops every merge, /dg of 8c93eb4, V1),
# so each pass counts the commits it read, and a shortfall is a range it could not read.
# git's stderr is kept out of a run that succeeds: past diff.renameLimit it warns on a
# healthy range and says to retry (/dg of 6871cb2, W3). Where a pass stops, the command
# is run again for git's own last lines, as pre-commit's unread does.
shortfall() {
  local what=$1 got=$2 want=$3; shift 3
  [ "$got" = "$want" ] || cannot "$what read $got of the $want commit(s) it was given in $SHOWN" "Fix the cause git names, then run it again. Where it cannot create its temporary object directory, the user running the scan cannot write .git/objects (a CI job run as another user than the checkout's owner): run it as that owner, or make .git/objects writable for it." "$(last3 "$@")"
}

# Each added line, as <commit> TAB <path> TAB <line> TAB <text>: everything from
# `diff --git` to the first @@ is header, so an added line whose own text begins `++ `
# is read (#77). The patterns run on the whole record; the tab before the text stands
# where the start of the line stood, so the sk- pattern's anchor reads it the same. A
# record that matches only in its commit, path or number is dropped below, where each
# hit is judged on its text alone. A NUL (made \002 by tr) is read both ways, as nothing
# and as a space: dropped, the byte before a key in a binary joins it and the sk-
# anchor misses; made a space, UTF-16's NUL after every character splits a key apart
# (/dg of 8c93eb4, V2). The last record, `#read <n>`, is the count of commits read, which
# grep keeps: every other record starts with a commit's hash. Not a \001 marker: bash 3.2
# mangles that byte in an array, its own quoting mark, and grep lost the record.
ADDED_AWK='
/^\001/ { c = substr($0, 2); h = 1; if (!(c in seen)) { seen[c] = 1; k++ }; next }
/^diff --git / { h = 1; p = ""; next }
h && /^\+\+\+ / { p = substr($0, 5); sub(/\t$/, "", p)
                  if (p ~ /^".*"$/) p = substr(p, 2, length(p) - 2)
                  sub(/^b\//, "", p); next }
/^@@/ { h = 0; s = $0; sub(/^@@+ [^+]*\+/, "", s); sub(/[^0-9].*$/, "", s); n = s + 0; next }
!h && /^\+/ { t = substr($0, 2)
              if (index(t, "\002")) { a = t; gsub(/\002/, "", a); print c "\t" p "\t" n "\t" a
                                      gsub(/\002/, " ", t) }
              print c "\t" p "\t" n "\t" t; n++; next }
!h && /^ / { n++ }
END { printf "#read %d\n", k }
'
GREP=(grep -aE -e '^#read '); for p in "${PATS[@]}"; do GREP+=(-e "$p"); done
# scan_added_lines <what> <want> <command…>: one pass of the added lines; appends its hits to HITS,
# and stops unless it read <want> commits. The stages' stderr goes to fd 3, and their
# statuses in PIPESTATUS are what failed_stage() reads to name the cause.
HITS=""
scan_added_lines() {
  local what=$1 want=$2 out st; shift 2
  stage_clear
  out=$("$@" 2>/dev/null | tr '\000' '\002' 2>&3 | awk "$ADDED_AWK" 2>&3 | "${GREP[@]}" 2>&3
        printf '\n\003%s' "${PIPESTATUS[*]}")
  st=${out##*$'\003'}; out=${out%$'\n\003'*}
  case $(failed_stage grep $st) in
    0) ;;
    1) cannot "git log stopped part-way through $SHOWN" "Fix the cause git names (a missing object; a partial clone offline), then run it again." "$(last3 "$@")" ;;
    2) cannot "tr failed reading the commits ($st)" "Check that tr works here." "$(stage_err)" ;;
    3) cannot "awk failed reading the added lines ($st)" "Check that awk works here." "$(stage_err)" ;;
    *) cannot "grep failed reading the added lines ($st)" "Check that grep works here." "$(stage_err)" ;;
  esac
  local n=${out##*#read }; HITS="$HITS
${out%#read *}"; shortfall "$what" "${n%%[!0-9]*}" "$want" "$@"
}
scan_added_lines "git log" $((N - N3)) "${GIT[@]}" "${LOGF[@]}" --max-parents=2 "${MERGES[@]}" "${RANGE[@]}" --
if [ "$N3" -gt 0 ]; then
  echo "flight-rules secret scan: $N3 merge(s) of three or more parents in $SHOWN, read against each parent: what came in through one is reported again, and one that merges the destination in reports the destination's own keys (#210)." >&2
  scan_added_lines "git log -m, over merges of three or more parents," "$N3" "${GIT[@]}" "${OCTO[@]}" "${LOGF[@]:1}" "${RANGE[@]}" --
fi

# The .env rule, as pre-commit's: any change but its removal; a rename or copy counts
# its source too, so `git mv .env config.txt` is read. awk, not grep: a grep that
# failed could not be told from none found. Its last line, `#read <n>`, is the commits it
# read.
ENV_AWK='
/^\001/ { c = substr($0, 2); if (!(c in seen)) { seen[c] = 1; k++ }; next }
function env(f) { if (f ~ /^".*"$/) f = substr(f, 2, length(f) - 2)
                  if (f ~ /(^|\/)\.env(\.|$)/ && f !~ /\.env\.(example|sample|template|dist|md)$/) print c "\t" f }
NF >= 2 && $1 !~ /^D/ { env($2); if ($1 ~ /^[RC]/ && NF >= 3) env($3) }
END { printf "#read %d\n", k }
'
ENVS=""
# scan_env_files <what> <want> <command…>: as scan_added_lines, for the .env pass.
scan_env_files() {
  local what=$1 want=$2 out st; shift 2
  stage_clear
  out=$("$@" 2>/dev/null | awk -F '\t' "$ENV_AWK" 2>&3
        printf '\n\003%s' "${PIPESTATUS[*]}")
  st=${out##*$'\003'}; out=${out%$'\n\003'*}
  case $(failed_stage awk $st) in
    0) ;;
    1) cannot "git log --name-status stopped part-way through $SHOWN" "Fix the cause git names, then run it again." "$(last3 "$@")" ;;
    *) cannot "awk failed listing .env files ($st)" "Check that awk works here." "$(stage_err)" ;;
  esac
  local n=${out##*#read }; ENVS="$ENVS
${out%#read *}"; shortfall "$what" "${n%%[!0-9]*}" "$want" "$@"
}
scan_env_files "git log --name-status" $((N - N3)) "${GIT[@]}" "${NAMEF[@]}" --max-parents=2 "${MERGES[@]}" "${RANGE[@]}" --
if [ "$N3" -gt 0 ]; then
  scan_env_files "git log -m --name-status, over merges of three or more parents," "$N3" "${GIT[@]}" "${OCTO[@]}" "${NAMEF[@]:1}" "${RANGE[@]}" --
fi

# ── The report: one line per pattern, commit and file ────────────────────────────────
FOUND=""; SEEN=""
add() { case $SEEN in *$'\002'"$1"$'\002'*) return 1 ;; esac
        SEEN="$SEEN"$'\002'"$1"$'\002'; FOUND="$FOUND
  • $1"; }
while IFS=$'\t' read -r c f n text; do
  [ -n "$c" ] || continue
  i=0
  while [ $i -lt ${#PATS[@]} ]; do
    printf '%s\n' "$text" | grep -acE -e "${PATS[$i]}" >/dev/null; r=$?
    [ $r -le 1 ] || cannot "grep exited $r judging a hit" "Check that grep works here."
    # The first line in that commit and file is named; the rest add nothing to act on.
    [ $r -eq 0 ] && add "${LABELS[$i]} — ${c:0:12} $f" && FOUND="$FOUND:$n"
    i=$((i+1))
  done
done <<EOF
$HITS
EOF
while IFS=$'\t' read -r c f; do
  [ -n "$c" ] && add ".env file added or changed — ${c:0:12} $f"
done <<EOF
$ENVS
EOF

if [ -z "$FOUND" ]; then
  echo "flight-rules secret scan: $N commit(s) in $SHOWN, nothing found"
  exit 0
fi
cat <<EOF
🔐 flight-rules: the secret scan found what looks like a secret in $SHOWN ($N commits read):$FOUND

A key in a commit is leaked wherever that commit has gone. If one of these is real,
revoke it first: removing the line later does not take it out of the history.
Not pushed yet, on a branch of your own: take it out of those commits before pushing.
A false positive (a test fixture, an example): build the value at run time instead of
writing it literally. Going ahead as it is is the person's decision, never an
assistant's own, and it is said when it is used:
  FLIGHT_RULES_GO_AHEAD=1 <the same command>
EOF
go_ahead "a range whose commits look like they hold a secret" && exit 0
exit 1
