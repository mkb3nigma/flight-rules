#!/usr/bin/env bash
# Tests for secret-scan-range.sh — the secret scan over a range of commits (#114).
#
# Every finding case runs twice: with the secret, it must exit 1 and name the pattern,
# the commit and the file, without printing the secret; with an ordinary line in its
# place, it must exit 0 and print the summary with the right commit count. A case that
# passes both ways proves nothing, and a script that died cannot print the count.
# The positions and the patterns are crossed, not sampled (AGENTS.md → When editing a
# hook): add to the lists, not one-off cases.
#
# The secrets are assembled at run time, so this file never carries one. The fixture
# repos run no hooks. Run: ./secret-scan-range.test.sh

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/secret-scan-range.sh"
. "$HERE/../test-lib.sh" || exit 2
TMPROOT=$(tmpd)
trap 'rm -rf "$TMPROOT"' EXIT
REALGIT=$(command -v git) || die "no git"
NOHOOKS="$TMPROOT/nohooks"; mkdir -p "$NOHOOKS"

AWS=$(printf 'AKIA%s' IOSFODNN7EXAMPLE)
SK=$(printf 'sk-%s' ant-api03-abcdefghijklmnopqrstuvwx)
GHP=$(printf 'ghp_%s' abcdefghijklmnopqrstuvwxyz0123456789)
SLACK=$(printf 'xox%s' b-1234567890-abcdefghij)
GOOG=$(printf 'AIza%s' SyA-abcdefghijklmnopqrstuvwxyz01234)
PEM=$(printf -- '-----BEGIN %s PRIVATE KEY-----' RSA)
GOAHEAD="FLIGHT_RULES_GO_AHEAD=1"
FT="$TMPROOT/fill.txt"
awk 'BEGIN { for (i = 0; i < 30000; i++) print "line of a large generated lockfile entry" }' > "$FT" \
  || die "could not build the large fixture"

# label <what>: the words the report uses for it.
label() {
  case $1 in
    AWS) echo "AWS access key" ;; SK) echo "API key (sk-" ;; GHP) echo "GitHub token" ;;
    SLACK) echo "Slack token" ;; GOOG) echo "Google API key" ;;
    PEM) echo "Private key header" ;; ENV) echo ".env file added or changed" ;;
  esac
}

# own <dir>: a repo that leans on nothing in the machine's global git config: its own
# identity (CI has none: a commit without one aborted the suite there, /dg of 6871cb2,
# W1), no hooks, no signing.
own() {
  git -C "$1" config user.email t@t.t && git -C "$1" config user.name t \
    && git -C "$1" config core.hooksPath "$NOHOOKS" && git -C "$1" config commit.gpgsign false \
    || die "could not configure $1"
}
# A fresh repo, its first commit `base` (file t) unless $1 is "empty"; cd'd into.
fresh() {
  R=$(mktemp -d "$TMPROOT/r.XXXXXX") || die "mktemp"
  cd "$R" || die "cd $R"
  git init -q -b main || die "git init"; own .
  [ "${1:-}" = empty ] && return 0
  echo base > t; git add t; git commit -qm base || die "base commit"
  git tag base
}
c() { git commit -qm "$1" || die "commit: $1"; }
filler() { echo "$1" >> "filler-$1"; git add "filler-$1"; c "filler $1"; }

# put <what> <mode>: stage the thing. Dirty, the secret, shaped by $SHAPE; clean, an
# ordinary line or file in its place. Sets PUTPATH to the path the report names.
put() {
  if [ "$1" = ENV ]; then
    if [ "$2" = dirty ]; then PUTPATH="${ENVPATH:-.env}"; else PUTPATH="settings.txt"; fi
    mkdir -p "$(dirname "$PUTPATH")"; echo 'TOKEN=1' > "$PUTPATH"; git add -- "$PUTPATH"; return
  fi
  local v="an ordinary line"; [ "$2" = dirty ] && eval "v=\$$1"
  PUTPATH="${KEYPATH:-src/k.txt}"; mkdir -p "$(dirname "$PUTPATH")"
  # LINE: the line the report must name. Every shape adds the key's line last, but first.
  local pre=0; [ -f "$PUTPATH" ] && pre=$(wc -l < "$PUTPATH" | tr -d ' ')
  case ${SHAPE:-mid} in
    mid)    printf 'value = "%s";\n' "$v" >> "$PUTPATH" ;;
    col0)   printf '%s\n' "$v" >> "$PUTPATH" ;;
    plus)   printf '++ %s\n' "$v" >> "$PUTPATH" ;;
    binary) printf 'x\000\000%s\000y\n' "$v" >> "$PUTPATH" ;;
    first)  { printf '%s\n' "$v"; cat "$FT"; } >> "$PUTPATH" ;;
    last)   { cat "$FT"; printf '%s\n' "$v"; } >> "$PUTPATH" ;;
    latin)  printf 'caf\351 = "%s"\n' "$v" >> "$PUTPATH" ;;
    utf16)  printf 'value = "%s"\n' "$v" | iconv -f UTF-8 -t UTF-16LE >> "$PUTPATH" || die "iconv" ;;
  esac
  LINE=$(wc -l < "$PUTPATH" | tr -d ' '); [ "${SHAPE:-mid}" = first ] && LINE=$((pre + 1))
  git add -- "$PUTPATH"
}

# Each position builds a repo with the thing in it, and sets ARG (the range), WANT (the
# commits it holds) and AT (the commit the report must name).
where_plain() { fresh; filler a; put "$1" "$2"; c put; AT=$(git rev-parse HEAD); filler b
                ARG=base..HEAD; WANT=3; }
where_root_rev() { fresh empty; put "$1" "$2"; c put; AT=$(git rev-parse HEAD); filler a
                   ARG=HEAD; WANT=2; }
where_root_all() { where_root_rev "$@"; git branch other; ARG=--all; WANT=2; }
where_second_parent() { fresh; git checkout -qb side; put "$1" "$2"; c put; AT=$(git rev-parse HEAD)
                        git checkout -q main; filler a; git merge -q --no-ff -m merge side || die merge
                        ARG=base..main; WANT=3; }
where_resolution() {
  fresh; echo one > m; git add m; c m
  git checkout -qb side; echo side > m; git commit -qam side
  git checkout -q main; echo main > m; git commit -qam main
  git merge -q side >/dev/null 2>&1; echo resolved > m; git add m; put "$1" "$2"
  git commit -qm resolved --no-edit || die "resolution commit"
  AT=$(git rev-parse HEAD); ARG=side..main; WANT=2
}
where_removed() { fresh; put "$1" "$2"; c put; AT=$(git rev-parse HEAD)
                  git rm -q -- "$PUTPATH"; c removed; ARG=base..HEAD; WANT=2; }
where_cherry_pick() { fresh; git checkout -qb side; put "$1" "$2"; c put; git checkout -q main
                      filler a; git cherry-pick side >/dev/null 2>&1 || die cherry-pick
                      AT=$(git rev-parse HEAD); ARG=base..main; WANT=2; }
where_octopus() { fresh; for b in o1 o2; do git checkout -qb $b main; filler $b; done
                  git checkout -q main; filler a; git merge -q --no-commit o1 o2 >/dev/null 2>&1 || die octopus
                  put "$1" "$2"; c octopus; AT=$(git rev-parse HEAD); ARG=base..main; WANT=4; }
where_tip() { fresh; filler a; put "$1" "$2"; c put; AT=$(git rev-parse HEAD); ARG=HEAD~1..HEAD; WANT=1; }

# scan [<arg>]: run the script from $RUN_FROM (default: the repo), with $SCAN_ENV.
scan() {
  OUT=$(cd "${RUN_FROM:-$R}" && env ${SCAN_ENV:-} bash "$S" "$@" 2>&1); RC=$?
}
# finds <name> <what> <where>: both runs, and their assertions.
finds() {
  local name=$1 what=$2 where=$3 v sha
  "where_$where" "$what" dirty; scan "$ARG"; sha=$(printf '%.12s' "$AT")
  if [ "$what" = ENV ]; then v="TOKEN=1"; else eval "v=\$$what"; fi
  say "$RC" 1 "$name — exit 1"
  local at="$PUTPATH:$LINE"; [ "$what" = ENV ] && at=$PUTPATH
  case $OUT in *"$(label "$what")"*" — $sha $at"*) ok "$name — names the pattern, $sha and $at" ;;
               *) bad "$name — names the pattern, $sha and $at (got: $(printf '%s' "$OUT" | head -3 | tr '\n' ' '))" ;; esac
  case $OUT in *"$v"*) bad "$name — printed the secret" ;; *) ok "$name — the secret is not printed" ;; esac
  case $OUT in *"$GOAHEAD <the same command>"*) ok "$name — prints the way through" ;; *) bad "$name — prints the way through" ;; esac
  "where_$where" "$what" clean; scan "$ARG"
  say "$RC" 0 "$name, clean twin — exit 0"
  case $OUT in *"$WANT commit(s) in ${ARG/#--all/all refs}, nothing found"*) ok "$name, clean twin — $WANT commit(s) read" ;;
               *) bad "$name, clean twin — $WANT commit(s) read (got: $(printf '%s' "$OUT" | tail -1))" ;; esac
}
# clean <name>: the repo as built is scanned with $ARG; exit 0, $WANT commits.
clean() {
  scan "$ARG"; say "$RC" 0 "$1 — exit 0"
  case $OUT in *"$WANT commit(s) in $ARG, nothing found"*) ok "$1 — $WANT commit(s) read" ;;
               *) bad "$1 — $WANT commit(s) read (got: $(printf '%s' "$OUT" | tr '\n' ' '))" ;; esac
}
# unread <name> <cause>: exit 2, the cause named, nothing reported clean.
unread() {
  say "$RC" 2 "$1 — exit 2"
  case $OUT in *"$2"*) ok "$1 — names the cause" ;; *) bad "$1 — names the cause '$2' (got: $(printf '%s' "$OUT" | head -2 | tr '\n' ' '))" ;; esac
  case $OUT in *"nothing found"*) bad "$1 — reported clean" ;; *) ok "$1 — not reported clean" ;; esac
}

WHATS="AWS SK GHP SLACK GOOG PEM ENV"
WHERES="plain root_rev root_all second_parent resolution octopus removed cherry_pick tip"

echo "What × where: each pattern and the .env rule, in each position a commit can take:"
for w in $WHERES; do for x in $WHATS; do finds "$x in $w" "$x" "$w"; done; done

echo "A root commit with log.showRoot=false:"
where_root_noshow() { where_root_rev "$@"; git config log.showRoot false; }
for x in $WHATS; do finds "$x at the root, log.showRoot=false" "$x" root_noshow; done

echo "Line shape × what, on a plain commit:"
for SHAPE in col0 plus binary utf16 first last; do
  for x in AWS SK GHP SLACK GOOG PEM; do finds "$x, $SHAPE" "$x" plain; done
done
SHAPE=mid

echo "What it leaves alone:"
fresh; put AWS dirty; c key; git tag base2; filler a; ARG=base2..HEAD; WANT=1; clean "T1, a key before the range's base"
fresh; git checkout -qb feature; filler a; git checkout -q main; put AWS dirty; c key
git checkout -q feature; git merge -q --no-ff -m back main || die back-merge
ARG=main..feature; WANT=2; clean "T2, a key on the destination, merged into the branch"
fresh; put AWS dirty; c key; git tag base2; git rm -q src/k.txt; c rm; ARG=base2..HEAD; WANT=1
clean "T3, a commit that only removes a key"
fresh; put AWS dirty; c key; git tag base2; git mv src/k.txt src/moved.txt; c mv; ARG=base2..HEAD; WANT=1
clean "T4, a file holding an old key, renamed"
fresh; git config diff.renames false; put AWS dirty; c key; git tag base2; git mv src/k.txt src/moved.txt; c mv
ARG=base2..HEAD; WANT=1; clean "T4, the same with diff.renames=false"
fresh; for e in example sample template dist md; do echo 'X=1' > ".env.$e"; done; git add .; c templates
ARG=base..HEAD; WANT=1; clean "T5, .env.example, .sample, .template, .dist, .md"
fresh; echo 'X=1' > .env; git add .env; c env; git tag base2; git rm -q .env; c rm; ARG=base2..HEAD; WANT=1
clean "T5, a .env deleted"
fresh; ARG=HEAD..HEAD; WANT=0; clean "T6, an empty range"

echo "A .env renamed is read by its old name:"
for to in config.txt .env.example; do
  fresh; echo 'X=1' > .env; git add .env; c env; git tag base2; git mv .env "$to"; c mv; ARG=base2..HEAD; scan "$ARG"
  say "$RC" 1 "git mv .env $to — exit 1"
  case $OUT in *".env file added or changed — "*" .env"*) ok "git mv .env $to — names .env" ;; *) bad "git mv .env $to — names .env" ;; esac
done

fresh; echo 'X=1' > settings.txt; git add settings.txt; c settings; git tag base2; git mv settings.txt .env; c mv
ARG=base2..HEAD; scan "$ARG"; say "$RC" 1 "git mv settings.txt .env — exit 1"
case $OUT in *".env file added or changed — "*" .env"*) ok "git mv settings.txt .env — names .env" ;; *) bad "git mv settings.txt .env — names .env" ;; esac

echo "Config and environment that change what git prints:"
# cfg_<name>: run after `base`, before the thing is put. KEYPATH, ENVPATH, RUN_FROM,
# SCAN_ENV and TIP set here apply to that case only.
cfg_color()      { git config color.ui always; }
cfg_external()   { printf '#!/bin/sh\nexit 0\n' > "$TMPROOT/ext"; chmod +x "$TMPROOT/ext"; git config diff.external "$TMPROOT/ext"; }
cfg_envext()     { printf '#!/bin/sh\nexit 0\n' > "$TMPROOT/ext"; chmod +x "$TMPROOT/ext"; SCAN_ENV="GIT_EXTERNAL_DIFF=$TMPROOT/ext"; }
cfg_nodiff()     { echo '* -diff' > .gitattributes; git add .gitattributes; c attrs; }
cfg_textconv()   { echo '* diff=red' > .gitattributes; git add .gitattributes; c attrs; git config diff.red.textconv 'sed s/./X/g'; }
cfg_noprefix()   { git config diff.noprefix true; }
cfg_mnemonic()   { git config diff.mnemonicPrefix true; }
cfg_relative()   { git config diff.relative true; mkdir -p other; echo o > other/o; git add other; c other; RUN_FROM="$R/other"; }
cfg_norenames()  { git config diff.renames false; }
# A change two lines above the key: hunks with context between them (interHunkContext,
# GIT_DIFF_OPTS) must still name the key's own line.
cfg_hunks()      { KEYPATH=src/k.txt; mkdir -p src; printf 'l%s\n' 1 2 3 4 5 6 7 > src/k.txt; git add src; c lines
                   PRE_EDIT=1; }
cfg_interhunk()  { cfg_hunks; git config diff.interHunkContext 5; }
# Blank lines in the context, printed empty under diff.suppressBlankEmpty (/dg of 6871cb2, W4).
cfg_blank()      { KEYPATH=src/k.txt; mkdir -p src; printf 'l1\nl2\n\nl4\n\nl6\n\n' > src/k.txt; git add src; c lines
                   PRE_EDIT=1; git config diff.suppressBlankEmpty true; SCAN_ENV="GIT_DIFF_OPTS=-u3"; }
cfg_diffopts()   { cfg_hunks; SCAN_ENV="GIT_DIFF_OPTS=-u3"; }
cfg_bprefix()    { git config diff.noprefix true; KEYPATH="b/k.txt"; ENVPATH="b/.env"; }
cfg_signature()  { git config log.showSignature true; }
cfg_nonascii()   { KEYPATH="dir-ü/k.txt"; ENVPATH="dir-ü/.env"; }
cfg_space()      { KEYPATH="a dir/k.txt"; ENVPATH="a dir/.env"; }
cfg_worktree()   { git worktree add -q "$TMPROOT/wt.$$.$RANDOM" -b wt >/dev/null 2>&1 || die "worktree"; RUN_FROM=$(git worktree list --porcelain | sed -n 's/^worktree //p' | tail -1); TIP=main; }
cfg_latin1()     { SCAN_ENV="LC_ALL=$(utf8_locale)"; printf 'caf\351\n' > latin; git add latin; c latin; }
for cfg in color external envext nodiff textconv noprefix bprefix mnemonic relative norenames signature nonascii space worktree latin1 interhunk diffopts blank; do
  for x in AWS ENV; do
    where_cfg() { fresh; "cfg_$cfg"; [ "$cfg" = latin1 ] && [ "$1" != ENV ] && SHAPE=latin
                  [ -n "${PRE_EDIT:-}" ] && { awk 'NR == 2 { print "changed"; next } 1' src/k.txt > k.tmp && mv k.tmp src/k.txt && git add src/k.txt; }
                  put "$1" "$2"
                  c put; AT=$(git rev-parse HEAD); ARG="base..${TIP:-HEAD}"; WANT=$(git rev-list --count base..HEAD); }
    finds "$x with $cfg" "$x" cfg
    unset KEYPATH ENVPATH RUN_FROM SCAN_ENV TIP PRE_EDIT; SHAPE=mid
  done
done

echo "Could not scan:"
fresh; filler a
scan; unread "no argument" "one argument"
scan --bogus; unread "an unknown option" "unknown option"
scan base...HEAD; unread "A...B" "three dots"
scan nope..HEAD; unread "an unknown revision" "does not name a commit"
scan "$(printf '%040d' 7)..HEAD"; unread "a base not in this clone" "does not name a commit"
mkdir -p "$TMPROOT/notrepo"; OUT=$(cd "$TMPROOT/notrepo" && GIT_CEILING_DIRECTORIES="$TMPROOT" bash "$S" HEAD 2>&1); RC=$?
unread "outside a repository" "not inside a git repository"
SRC=$R; filler b; filler c
git clone -q --depth 1 "file://$SRC" "$TMPROOT/shallow.$$" 2>/dev/null || die "shallow clone"
OUT=$(cd "$TMPROOT/shallow.$$" && bash "$S" HEAD 2>&1); RC=$?; unread "a shallow clone" "shallow clone"
fresh; put AWS clean; c put; obj=$(git rev-parse HEAD:src/k.txt); rm -f ".git/objects/${obj:0:2}/${obj:2}"
ARG=base..HEAD; scan "$ARG"; unread "a missing object, git log fails part-way" "git log stopped part-way"
STUB="$TMPROOT/stub"; mkdir -p "$STUB"
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$STUB/$1"; chmod +x "$STUB/$1"; }
# nth <tool> <n> <script>: a stand-in that runs <script> on the <n>th call of <tool> in a
# scan and is the real <tool> on every other. A case picks its call by its place in the
# run, not by the flags the scan passes (CD20; 0.30.0 code-design check, K14): a flag
# changed or moved fails no case. The count starts again each time a stand-in is
# written. A range A..B, with no merge of three or more parents, runs git as: 1 the
# repository check, 2 the shallow check, 3 and 4 the two ends, 5 the commit count, 6 the
# --remerge-diff probe, 7 the count of octopus merges, 8 the added-lines pass, 9 the
# .env pass; awk 1 in the added-lines pass, 2 in the .env pass; grep 1 in the
# added-lines pass, 2 on judging the first hit. A miscounted call fails its case: each
# names the cause it expects. When the scan gains or loses a call of a tool, recount:
# put a stand-in for that tool that logs `$*` to a file and execs the real one (as the
# rest do), run the scan once over base..HEAD of a repository with two commits, number
# the logged lines, update the order above, and shift every `nth <tool> <n>` after the
# change by the same amount (Codex C5).
nth() {
  local real; real=$(command -v "$1") || die "no $1"
  printf '#!/bin/sh\nc=$(( $(cat %s 2>/dev/null || echo 0) + 1 )); echo "$c" > %s\nif [ "$c" -eq %s ]; then\n%s\nfi\nexec %s "$@"\n' \
    "'$STUB/.$1.n'" "'$STUB/.$1.n'" "$2" "$3" "'$real'" > "$STUB/$1" && chmod +x "$STUB/$1" && rm -f "$STUB/.$1.n" || die "could not write the $1 stand-in"
}
fresh; filler a; ARG=base..HEAD
nth git 8 "echo 'fatal: stub log' >&2; exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "a git that fails on log" "git log stopped part-way"
rm -f "$STUB/git"; stub awk 'exit 1'
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "an awk that exits 1" "awk failed reading the added lines"
rm -f "$STUB/awk"; stub grep 'exit 2'
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "a grep that exits 2 (not read as no match)" "grep failed reading the added lines"
rm -f "$STUB/grep"
# Each pass and count on its own: a stub that fails only the step named.
nth git 9 "echo 'fatal: stub' >&2; exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the .env pass's git log fails" "git log --name-status stopped part-way"
nth git 5 "echo 'fatal: stub' >&2; exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the commit count fails" "could not count the commits"
nth git 2 "echo maybe; exit 0"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "a shallow check that answers neither" "printed 'maybe'"
rm -f "$STUB/git"
nth awk 2 "exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the .env pass's awk exits 1" "awk failed listing .env files"
rm -f "$STUB/awk"; stub tr 'exit 1'
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "a tr that exits 1" "tr failed reading the commits"
rm -f "$STUB/tr"
# Where SIGPIPE is ignored, as a CI runner can leave it (GitHub's macOS runner, 2026-12-06,
# run 47614292011), a stage whose reader died does not die of SIGPIPE (141): its write
# fails and it exits 1 or 2 itself (tr 1, awk 2; git still dies of SIGPIPE). These
# stubs stand in for that: the stage before the one named exits non-zero too, so the
# cause is the last stage that failed, not the first. The .env case has git fail
# alongside awk: it tests the rule, not something a runner does.
stub tr 'exit 1'; stub awk 'exit 1'
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "an awk that exits 1, with tr exiting 1 too" "awk failed reading the added lines"
rm -f "$STUB/tr"; stub awk 'exit 2'; stub grep 'exit 2'
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "a grep that exits 2, with awk exiting 2 too" "grep failed reading the added lines"
rm -f "$STUB/awk" "$STUB/grep"
nth git 9 "exit 1"; nth awk 2 "exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the .env pass's awk exits 1, with git failing too" "awk failed listing .env files"
rm -f "$STUB/git" "$STUB/awk"
# The same, for real: SIGPIPE ignored and a grep that dies unread, behind more than a
# pipe's worth of added lines. awk and tr then print their own write errors (macOS awk
# adds indented lines naming the record), which say nothing the cause line does not
# (Fable's review of the CI fixes, 2026-12-06): none is printed. Not asked to come first:
# git before 2.36 prints its own notice ahead of it (review 1, F4).
fresh; SHAPE=last; put AWS clean; c put; SHAPE=mid; ARG=base..HEAD; stub grep 'exit 2'
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash -c "trap '' PIPE; exec bash \"\$0\" \"\$1\"" "$S" "$ARG" 2>&1); RC=$?
unread "SIGPIPE ignored, a grep that exits 2 unread" "grep failed reading the added lines"
say "$(printf '%s\n' "$OUT" | grep -c '^🔐 flight-rules secret scan: could not scan')" 1 "…and the scan's own message is there"
say "$(printf '%s\n' "$OUT" | grep -ciE 'broken pipe|i/o error|write error|write failure|input record number')" 0 "…with no stage's broken-pipe complaint"
# A stage's own error is the reason, and is printed after the cause line (review 1, F2):
# a grep out of memory, an awk that cannot read its program.
stub grep "echo 'grep: stub memory exhausted' >&2; exit 2"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "a grep that says why it failed" "grep failed reading the added lines"
say "$(printf '%s\n' "$OUT" | sed -n '/could not scan — grep failed reading the added lines/{n;p;}')" "grep: stub memory exhausted" "…and its own message follows the cause line"
rm -f "$STUB/grep"
nth awk 2 "echo 'awk: stub syntax error at source line 2' >&2; exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "the .env pass's awk says why it failed" "awk failed listing .env files"
say "$(printf '%s\n' "$OUT" | sed -n '/could not scan — awk failed listing .env files/{n;p;}')" "awk: stub syntax error at source line 2" "…and its own message follows the cause line"
rm -f "$STUB/awk"
# A stage's message can quote what it was reading: macOS awk's "input record `…' too
# long" holds the record's first 30 bytes, and a key at column 0 fits (review 2, H1).
# The line is left out, never printed: the scan prints no value.
nth awk 1 "$(cat <<'EOS'
k=$(printf 'AKIA%s' IOSFODNN7EXAMPLE)
echo "awk: input record \`$k = 1...' too long" >&2
exit 2
EOS
)"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "an awk whose message quotes a key" "awk failed reading the added lines"
case $OUT in *"$AWS"*) bad "…and the key it quoted is printed" ;; *) ok "…and the key it quoted is not printed" ;; esac
say "$(printf '%s\n' "$OUT" | grep -c 'left out')" 1 "…and the line that held it is said to be left out"
rm -f "$STUB/awk"
# Cut short, a key matches no pattern: 30 bytes of a 40-character ghp_ token. A line
# that quotes what the tool was reading is left out whole (review 3, of 5798a4a).
nth awk 1 "$(cat <<'EOS'
k=$(printf 'ghp_%s' abcdefghijklmnopqrstuvwxyz0123456789 | cut -c1-30)
echo "awk: input record \`$k...' too long" >&2
exit 2
EOS
)"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "an awk whose message quotes a key cut short" "awk failed reading the added lines"
case $OUT in *ghp_*|*"${GHP:4:8}"*|*"${GHP:22:8}"*) bad "…and part of the key is printed" ;; *) ok "…and no part of the key is printed" ;; esac
say "$(printf '%s\n' "$OUT" | grep -c 'left out')" 1 "…and the line that held it is said to be left out"
rm -f "$STUB/awk"
# The same with the key partway into the record, so the 30 bytes hold only its start
# (security review of 5798a4a).
nth awk 1 "$(cat <<'EOS'
k=$(printf 'aws_access_key_id = AKIA%s' IOSFODNN7EXAMPLE | cut -c1-30)
echo "awk: input record \`$k...' too long" >&2
exit 2
EOS
)"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "an awk whose message quotes the start of a key partway in" "awk failed reading the added lines"
case $OUT in *AKIA*|*"${AWS:4:6}"*) bad "…and part of the key is printed" ;; *) ok "…and no part of the key is printed" ;; esac
say "$(printf '%s\n' "$OUT" | grep -c 'left out')" 1 "…and the line that held it is said to be left out"
rm -f "$STUB/awk"
# A line that names a record and holds a quote may quote nothing scanned: the note
# says "may", so it claims no quote it cannot know of (0.30.0 release review).
nth awk 1 "echo 'awk: record separator is \"x\"' >&2; exit 2"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "an awk whose message names a record and holds a quote" "awk failed reading the added lines"
say "$(printf '%s\n' "$OUT" | grep -c '^(a line of its message that may quote what was scanned is left out)$')" 1 "…and the note in its place says it may quote what was scanned"
rm -f "$STUB/awk"
# A stage that fails after writing 200,000 lines: the first 20 are shown, and the rest
# counted, not put on screen (the same review).
nth awk 1 "i=0; while [ \$i -lt 200000 ]; do echo \"awk: stub line \$i\"; i=\$((i+1)); done >&2; exit 2"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "an awk that writes 200,000 lines and fails" "awk failed reading the added lines"
say "$(printf '%s\n' "$OUT" | grep -c '^awk: stub line ')/$(printf '%s\n' "$OUT" | grep -c '^(199980 more line(s) of its message, left out)$')" "20/1" "…and 20 of them are shown, with the count of the rest"
rm -f "$STUB/awk"
# A tool's fatal line is usually its last: 25 warnings, then the reason, which the first
# 20 alone lost (review of that fix, F4). The first 17 and the last 3 are shown; a key in
# one of the last is left out as anywhere else.
nth awk 1 "i=0; while [ \$i -lt 25 ]; do echo \"awk: warning \$i\"; i=\$((i+1)); done >&2; echo \"awk: \$(printf 'AKIA%s' IOSFODNN7EXAMPLE) in record\" >&2; echo 'awk: fatal: out of memory' >&2; exit 2"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "an awk that writes 25 warnings, then its fatal line" "awk failed reading the added lines"
say "$(printf '%s\n' "$OUT" | grep -A1 '^awk: fatal: out of memory$' | tr '\n' '|')/$(printf '%s\n' "$OUT" | grep -c '^awk: warning ')/$(printf '%s\n' "$OUT" | grep -c '^(7 more line(s) of its message, left out)$')" "awk: fatal: out of memory|Check that awk works here.|/18/1" "…and its fatal line is shown, last, after 17 warnings, the count of 7 left out, and the last warning"
case $OUT in *"$AWS"*) bad "…and the key in a last line is printed" ;; *) ok "…and the key in a last line is not printed" ;; esac
rm -f "$STUB/awk"
# A message that holds a key in no quoted form is left out too, by the patterns.
stub grep "printf 'grep: %s: stub error\\n' \"\$(printf 'AKIA%s' IOSFODNN7EXAMPLE)\" >&2; exit 2"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
unread "a grep whose message holds a key" "grep failed reading the added lines"
case $OUT in *"$AWS"*) bad "…and the key is printed" ;; *) ok "…and the key is not printed" ;; esac
say "$(printf '%s\n' "$OUT" | grep -c 'left out')" 1 "…and the line that held it is said to be left out"
rm -f "$STUB/grep"
where_plain AWS dirty
nth grep 2 "exit 2"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the grep judging a hit exits 2" "grep exited 2 judging a hit"
rm -f "$STUB/grep"
scan ""; unread "an empty argument" "the argument is empty"
mkdir -p "$TMPROOT/nogit"; ln -sf "$(command -v cat)" "$TMPROOT/nogit/cat"; OUT=$(cd "$R" && env PATH="$TMPROOT/nogit" /bin/bash "$S" HEAD 2>&1); RC=$?
unread "no git on PATH" "git is not installed"
# git exits 0 having left the merges out when it cannot write its temporary objects
# (/dg of 8c93eb4, V1). Not as root, which writes anyway: the case is skipped, and said.
where_resolution AWS dirty; chmod -R a-w .git/objects
if touch .git/objects/probe 2>/dev/null; then rm -f .git/objects/probe; ok "a read-only object store — skipped: this user writes to it anyway (root)"
else scan "$ARG"; unread "a read-only object store (git drops the merges, exit 0)" "read 1 of the 2 commit(s)"
     case $OUT in *"run it as that owner, or make .git/objects writable"*) ok "…and names the fix" ;; *) bad "…and names the fix" ;; esac; fi
chmod -R u+w .git/objects

# Each pass's count on its own: a stub that drops the commit markers from the .env pass's
# output, and one that fails only the count of octopus merges.
fresh; filler a; ARG=base..HEAD
nth git 9 "'$REALGIT' \"\$@\" | grep -v \"\$(printf '^\\001')\"; exit 0"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the .env pass reads fewer commits than it was given" "git log --name-status read 0 of the 1 commit(s)"
nth git 7 "echo 'fatal: stub' >&2; exit 1"
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?; unread "the count of octopus merges fails" "could not count the merges of three or more parents"
rm -f "$STUB/git"

echo "A clean run says one line, past diff.renameLimit too (/dg of 6871cb2, W3):"
fresh; for i in 1 2 3 4 5 6; do echo "old $i content" > "o$i"; done; git add .; c olds; git tag base2
git rm -q o1 o2 o3 o4 o5 o6; for i in 1 2 3 4 5 6; do echo "new $i other" > "n$i"; done; git add .; c swap
git config diff.renameLimit 2; ARG=base2..HEAD
ERR=$(cd "$R" && bash "$S" "$ARG" 2>&1 >/dev/null); RC=$?
say "$RC" 0 "a commit past the rename limit — exit 0"
say "$ERR" "" "…and nothing on stderr"

echo "Reported once per pattern, commit and file, at its first line:"
fresh; mkdir -p src; printf 'one = "%s"\nok\ntwo = "%s"\n' "$AWS" "$AWS" > src/k.txt; git add src; c two
ARG=base..HEAD; scan "$ARG"; say "$RC" 1 "two keys in one file — exit 1"
say "$(grep -c 'AWS access key' <<<"$OUT")/$(grep -c "src/k.txt:1\$" <<<"$OUT")" "1/1" "…one line for them, at line 1"

echo "What a match must be in to count:"
fresh; KEYPATH="keys/$AWS.txt"; put AWS clean; c put; unset KEYPATH; ARG=base..HEAD; WANT=1
clean "a key-shaped file name, ordinary text"
fresh; echo 'X=1' > .env; git add .env; git stash -q || die stash; ARG=--all; WANT=1
scan "$ARG"; say "$RC" 0 "a stashed .env under --all — exit 0"
case $OUT in *"1 commit(s) in all refs, nothing found"*) ok "…the stash is not read" ;; *) bad "…the stash is not read (got: $OUT)" ;; esac

echo "A submodule's own history is not this repository's:"
fresh; SUB=$(mktemp -d "$TMPROOT/sub.XXXXXX"); git -C "$SUB" init -q -b main || die "sub init"; own "$SUB"
echo s > "$SUB/s"; git -C "$SUB" add s; git -C "$SUB" commit -qm s || die "sub"
git -c protocol.file.allow=always submodule add -q "$SUB" sm >/dev/null 2>&1 || die "submodule add"; own sm; c sm; git tag base2
printf 'value = "%s"\n' "$AWS" > sm/k.txt; git -C sm add k.txt; git -C sm commit -qm key || die "sub commit"
git add sm; c bump; git config diff.submodule diff; ARG=base2..HEAD; WANT=1
clean "a submodule bumped to a commit holding a key, diff.submodule=diff"

echo "A git with no --remerge-diff reads each parent, says so, and still finds a resolution:"
where_resolution AWS dirty
# The one stand-in keyed on a flag, as its point is the flag: an old git refuses
# --remerge-diff on every call that carries it, not only on the probe. Refusing the probe
# alone, a scan that dropped the fallback and passed --remerge-diff on anyway passed this
# case (review of K14, F3).
stub git "case \" \$* \" in *' --remerge-diff '*) echo 'fatal: unrecognized argument: --remerge-diff' >&2; exit 128 ;; esac; exec '$REALGIT' \"\$@\""
OUT=$(cd "$R" && PATH="$STUB:$PATH" bash "$S" "$ARG" 2>&1); RC=$?
say "$RC" 1 "no --remerge-diff — exit 1"
case $OUT in *"no --remerge-diff"*) ok "no --remerge-diff — said" ;; *) bad "no --remerge-diff — said" ;; esac
case $OUT in *"AWS access key"*" — $(printf '%.12s' "$AT")"*) ok "no --remerge-diff — the resolution's key found" ;; *) bad "no --remerge-diff — the resolution's key found" ;; esac
rm -f "$STUB/git"

echo "The way through, FLIGHT_RULES_GO_AHEAD=1:"
where_plain AWS dirty
SCAN_ENV=FLIGHT_RULES_GO_AHEAD=1; scan "$ARG"
say "$RC" 0 "a finding — exit 0"
case $OUT in *"AWS access key"*"going ahead past a stop"*) ok "a finding — the report and the going-ahead line" ;; *) bad "a finding — the report and the going-ahead line" ;; esac
scan nope..HEAD; say "$RC" 0 "an unreadable range — exit 0"
case $OUT in *"going ahead past a stop"*) ok "an unreadable range — says it goes ahead" ;; *) bad "an unreadable range — says it goes ahead" ;; esac
ARG=HEAD..HEAD; scan "$ARG"; say "$RC" 0 "a clean range — exit 0"
case $OUT in *"going ahead"*) bad "a clean range — no going-ahead line" ;; *) ok "a clean range — no going-ahead line" ;; esac
scan base...HEAD; say "$RC" 2 "a usage error — still exit 2"
unset SCAN_ENV

cd "$TMPROOT" || true
finish
