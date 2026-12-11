#!/usr/bin/env bash
# Wire the repo's committed git hooks into git — and, with --from, bring them up to
# date first. Run from anywhere inside the repo:
#   bash .flight-rules/hooks/install.sh                               # one-time setup
#   bash <flight-rules>/hooks/git/install.sh --from <flight-rules>/hooks/git
#                                                           # after a plugin update
#                                                           # (a worktree: --this-checkout)
#   … --from <dir> --stale-only                             # what HOOK_SYNC=auto runs
#   … --from <dir> --stale-only --check-only                # …on a protected branch
#   … --from <dir> --stale-only --this-checkout             # a worktree's own copy
#   … --from <dir> --this-checkout                          # …replacing what differs
#   bash <flight-rules>/hooks/git/install.sh --conf          # the conf, and nothing else
#
# A plugin update refreshes the agent hooks but cannot touch these: they are the
# project's own committed files (AppliHawk, 2026-10-12: four hooks stayed at 0.22.0
# after the update to 0.23.0, and the new pre-commit never arrived). --from copies the
# seven hooks, flight-rules-chain.sh, the eight pass-throughs, the range scan and this
# script in from the release named, then installs as usual. The
# result is a working-tree diff for the owner to review and commit.
#
# --stale-only overwrites a hook only when it is byte-identical to some release in the
# plugin cache — provably unmodified — not newer than the one named, and copies in one
# that is missing. A copy that matches no release may be the project's own adaptation,
# and a newer release's copy another session's, so each is left alone and named — from
# 0.27.0 on: an older release's installer has no such check, so a session still on
# 0.26.x and left open writes its copies over newer ones again on its first session
# start (startup, resume, clear or compact) each day it stays open, until it is closed.
# A current session's doctor names them behind, and its sync restores them, at its next
# daily check — the first session start of a later day, or after a version change; one
# that already ran today says nothing until then, so the two can trade copies daily.
# Without --stale-only every differing hook is replaced (a newer release's copy named
# as a downgrade), one that is not flight-rules' at all (a linter's pre-commit, the
# project's own commit-msg) included: it is moved aside to <hook>.orig and named, with
# how to run it from a folder of its own. A project's own install.sh is left alone. The sync writes
# nothing while flight-rules-chain.sh is unreadable; a full install replaces it. What is
# not a regular file (a directory, or a link to one, for one) at its path or any other
# file's is named, and nothing copied into it, for the person to remove; at one of the
# seven hooks, the run writes nothing. Where this run sets core.hooksPath, it records where git
# read hooks before (.git/hooks, a global or system core.hooksPath, or a local one naming a folder
# that is not flight-rules', which is left as it was) in flight-rules.projectHooks, and
# names the hooks there that keep running after flight-rules' own checks (#111).
# A first install, one (not --stale-only) that finds no pre-merge-commit in the folder it
# installs into (installing from nothing, for one), also writes the conf from the
# conf.example beside --from's directory when there is none and that template is there:
# a first install needs --from, as without it a folder with no pre-merge-commit stops at
# the missing-hook check below. A project without one (it installed before that, chose no conf then, or
# installed from a copy with no template) writes it with --conf, which does that and
# nothing else.

set -euo pipefail
# An exported CDPATH holding `.` makes cd print where it went, so a $(cd … && pwd -P)
# came back as two lines and named no directory: the guard's project comparison never
# matched and its branch policy was off (third fix review). Nothing here wants it.
unset CDPATH

# shq <s>: <s> quoted for a shell to paste, bare when it is plain, else in '…' with each
# ' written '\''. Not printf %q: macOS bash 3.2's splits a multibyte character and
# leaves a raw byte, so `fix/ü-ß` printed as invalid UTF-8 (fix review, 2026-10-24).
# Nor sed: BSD sed stops on bytes that are not UTF-8 and printed '' (fourth review).
# Leading = and ~ are quoted too: zsh expands both. The letters are spelled out: a
# range like A-Z follows the locale's collation. Kept verbatim in step across
# post-merge, install.sh, flight-rules-doctor.sh, session-start.sh, the agent guard
# and the ref gate (tested).
shq() {
  local q="'\\''"
  case "$1" in
    ''|=*|'~'*|*[!ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/@+,:-]*) printf "'%s'" "${1//\'/$q}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# Outside any repository there is nothing to install into, and nothing wrong: a hook
# manager's setup script runs this on every `npm ci`, a Docker build without .git or
# without git included, and failing there failed the build (#111 review, V6; fix review
# run 3, X2). husky does the same. The path is git's stdout alone: with stderr in it,
# any warning git prints on success (an old core.fsyncObjectFiles in ~/.gitconfig, an
# exported GIT_TRACE) became part of the path, and the hooks went into a junk folder,
# exit 0, no gate (fix review run 3, X1). Git's refusal is read only when it refuses,
# in the C locale so it reads as matched: a repository git refuses as of dubious
# ownership, a mounted one's usual state, is said in git's words with its
# safe.directory line, as a warning (owner, 2026-11-26, X3: install is no check, and
# doctor, run there, fails with "not inside a git repository", as git refuses it every
# command; session-start shows the person nothing there); a repository with no work
# tree (a bare one, or a folder inside .git: git says it "must be run in a work tree")
# fails, saying so, with git's message; anything else fails with git's message (fix
# review run 2, W1).
command -v git >/dev/null 2>&1 || { echo "flight-rules: git is not installed — nothing installed"; exit 0; }
REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || {
    _e=$(LC_ALL=C git rev-parse --show-toplevel 2>&1 >/dev/null) || true
    case "$_e" in
        *"not a git repository"*) echo "flight-rules: not inside a git repository — nothing installed"; exit 0 ;;
        *"dubious ownership"*)
            echo "⚠️ git refuses this repository, so no git hooks were installed — git says:"
            printf '%s\n' "$_e" | sed 's/^/   /'
            echo "   Run that, then this install again."
            exit 0 ;;
        *"must be run in a work tree"*)
            echo "❌ this repository has no work tree to install into (a bare repository, or a folder inside .git), so nothing was installed — git says:"
            printf '%s\n' "$_e" | sed 's/^/   /'
            echo "   Run it from a checkout of the repository."
            exit 1 ;;
    esac
    echo "❌ git could not read this repository, so nothing was installed:"
    printf '%s\n' "$_e" | sed 's/^/   /'
    exit 1
}
HOOKS='pre-merge-commit post-merge commit-msg pre-rebase reference-transaction pre-commit pre-push'
# Beside them (#111): the file six of them source after the shebang, which runs the
# project's own hook of the same name, and a pass-through for each name git runs that
# flight-rules has no check for, so the project's hook of that name still runs.
CHAIN=flight-rules-chain.sh
PASSTHRU='applypatch-msg pre-applypatch post-applypatch prepare-commit-msg post-commit post-checkout post-rewrite pre-auto-gc'
# The chain file first: copied after the hooks that source it, a failed copy left them
# in place without it (#111 review, V14).
# The secret scan over a range of commits (#114): not a hook, git never runs it, and no
# gate needs it, so an install without it still succeeds. It is copied so that
# /pre-merge-check item 6 and a project's own CI, which has no plugin, can run it.
RANGE_SCAN=secret-scan-range.sh
FILES="$CHAIN $HOOKS $PASSTHRU install.sh $RANGE_SCAN"

FROM=""; STALE_ONLY=0; CHECK_ONLY=0; THIS_CHECKOUT=0; CONF_ONLY=0
while [ $# -gt 0 ]; do
    case "$1" in
        --from) [ $# -ge 2 ] || { echo "❌ --from needs a directory"; exit 1; }; FROM="$2"; shift 2 ;;
        --stale-only) STALE_ONLY=1; shift ;;
        --check-only) CHECK_ONLY=1; shift ;;
        --this-checkout) THIS_CHECKOUT=1; shift ;;
        --conf) CONF_ONLY=1; shift ;;
        *) echo "❌ unknown argument: $1 (usage: install.sh [--from <dir> [--stale-only [--check-only]] [--this-checkout]], or install.sh [--from <dir>] --conf)"; exit 1 ;;
    esac
done
[ "$STALE_ONLY" -eq 1 ] && [ -z "$FROM" ] && { echo "❌ --stale-only needs --from <dir>"; exit 1; }
[ "$CHECK_ONLY" -eq 1 ] && [ "$STALE_ONLY" -eq 0 ] && { echo "❌ --check-only needs --stale-only"; exit 1; }
[ "$THIS_CHECKOUT" -eq 1 ] && [ -z "$FROM" ] && { echo "❌ --this-checkout needs --from <dir>"; exit 1; }
[ "$CONF_ONLY" -eq 1 ] && [ $((STALE_ONLY + THIS_CHECKOUT)) -gt 0 ] && { echo "❌ --conf writes the conf and nothing else: it takes only --from"; exit 1; }

# This script's own folder: the plugin's hooks/git, or a project's copy.
SELF_DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# The conf template beside this script's folder, <folder>/../conf.example. A copy whose
# folder has one there counts as flight-rules' own hooks/git (the plugin's, or a copy of
# flight-rules vendored in a project), not a project's: the one test of that, read by the
# restore message's plugin line and by the no-conf line (D2 of #224, Q3). Its cost: a
# project's copy counts as flight-rules' where that file is there too
# (.flight-rules/conf.example for the usual .flight-rules/hooks, tools/conf.example for a
# copy in tools/hooks). Then, where its folder holds the chain file, it is printed under
# "From the plugin" as the command to run, and where the hooks folder is in another
# checkout, that line is a full install from the copy into it: each flight-rules hook
# there that differs from the copy, a linked worktree's locally changed one for one, is
# replaced and reported only as synced; the no-conf line names its own --conf; and
# TPL below falls back to that file, so --conf without --from writes it as the conf, said
# in flight-rules' words about defaults (a first install needs --from, and reads its
# template).
SELF_TPL="$SELF_DIR/../conf.example"
# The conf template a first install and --conf write the conf from: the conf.example
# beside --from's directory (flight-rules' hooks/conf.example where --from names the
# plugin's hooks/git; a project's own file where it names a copy that has one), else
# SELF_TPL, the one beside this script's. A copy with none beside it has no template,
# and then no conf is written (--conf fails, saying so).
TPL="${FROM:+$FROM/../conf.example}"; [ -n "$TPL" ] || TPL=$SELF_TPL
# What a conf changes, said by both writers: the open-branch warning, which session-start
# gives only where there is a conf. Not doctor's ❌ lines: those show daily wherever the
# hooks are wired, conf or none, and both writers run there (review, 2026-11-18). No
# default is spelled here; the conf says it.
conf_effect() {
    echo "   A conf turns on the open-branch warning: the day's first session warns at"
    echo "   OPEN_BRANCH_LIMIT open branches (the conf says how many, and how to turn it off)."
}
# conf_there: an entry at .flight-rules/conf, a link included whose target is not there.
# `-e` follows the link, so a dangling one read as no conf, and the template was written
# through it, to the link's target, outside the repository perhaps (#225).
CONF_AT="$REPO_ROOT/.flight-rules/conf"
conf_there() { [ -e "$CONF_AT" ] || [ -L "$CONF_AT" ]; }
# dangling_conf <lead>: said where the conf is such a link, after <lead>; nothing else.
dangling_conf() {
    [ -L "$CONF_AT" ] && [ ! -e "$CONF_AT" ] || return 0
    echo "$1 .flight-rules/conf is a link to $(shq "$(readlink "$CONF_AT")"), which is not there: no conf written through it. Make the link's target, or remove the link and run this again."
}
# write_conf <lead>: the template as .flight-rules/conf, said after <lead> (✅, or the
# indent under the install's own ✅), with what a conf changes. A failed write stops the
# run. Both writers' one copy (0.30.0 code-design check, K6).
write_conf() {
    mkdir -p "$REPO_ROOT/.flight-rules" && cp "$TPL" "$REPO_ROOT/.flight-rules/conf" \
        || { echo "❌ could not write $REPO_ROOT/.flight-rules/conf from $TPL"; exit 1; }
    echo "$1 wrote .flight-rules/conf: every setting at its default, commented out, with what each"
    echo "   does and the opt-in rules you can name. Change what you want, then commit it."
    conf_effect
}

# run_conf_only: --conf, a job of its own, and the whole run: the template as the conf,
# for a project a first install did not give one (it installed before first installs
# wrote one, from a copy with no template, or deleted it). Only a first install writes one unasked, since a conf
# switches on the open-branch limit (below); here the person asked for it. Never over a
# conf: doctor's hand-run cp, which this replaces, overwrote one. Kept in this script
# behind this one function, not a script of its own: a new file would be one more for
# every project to sync and commit, and for doctor to list (owner's K9, 0.30.0).
run_conf_only() {
    if [ -L "$CONF_AT" ] && [ ! -e "$CONF_AT" ]; then dangling_conf "⚠️"; exit 0; fi
    if conf_there; then
        echo "✅ .flight-rules/conf is already there: nothing written."
        [ -f "$TPL" ] && echo "   Every key and opt-in rule, each at its default with what it does: $(shq "$TPL")"
        exit 0
    fi
    if [ ! -f "$TPL" ]; then
        if [ -n "$FROM" ]; then
            echo "❌ no conf template at $(shq "$TPL"): --from names the plugin's hooks/git, beside its hooks/conf.example"
        else
            echo "❌ no conf template at $(shq "$TPL"): run the plugin's install.sh --conf, not a project's copy"
        fi
        exit 1
    fi
    write_conf "✅"
    exit 0
}
[ "$CONF_ONLY" -eq 0 ] || run_conf_only

# The directory git runs hooks from. LOCAL config only: the global one can name a
# directory outside every repo (~/.githooks), and a sync that followed it wrote seven
# files there and pointed this repo at them (review, 2026-10-12). A relative value is
# resolved against this checkout — a worktree's own copy, as git resolves it. --path,
# because git expands a leading ~: read raw, ~/x was joined to the repo root and an
# install wrote the hooks into a literal "~" directory there.
HOOKS_PATH=$(git config --local --path core.hooksPath 2>/dev/null || true)
HOOKS_DIR="$REPO_ROOT/.flight-rules/hooks"; PATH_IS_SET=0
if [ -n "$HOOKS_PATH" ]; then
    PATH_IS_SET=1
    case "$HOOKS_PATH" in /*) HOOKS_DIR="$HOOKS_PATH" ;; *) HOOKS_DIR="$REPO_ROOT/$HOOKS_PATH" ;; esac
fi
# Read before anything is copied: is this run installing flight-rules' hooks from nothing?
# Its test is pre-merge-commit's absence, so a folder that lost that one file counts too.
# Only then does it write a conf (below). A clone wiring committed hooks, an update, or a
# re-run after the owner deleted the conf all find the hooks there (review, 2026-11-17).
# Read again wherever HOOKS_DIR changes (a displaced folder, --this-checkout): read from
# the main checkout's folder alone, --this-checkout from a linked worktree wrote a conf
# in the worktree over a complete copy, and none into a copy that had lost
# pre-merge-commit (docs review round 17, R1).
read_first_install() { FIRST_INSTALL=0; [ -e "$HOOKS_DIR/pre-merge-commit" ] || FIRST_INSTALL=1; }
read_first_install
# Every cd here that judges a path is `cd -P`: plain cd reads `lnk/..` by name, not
# through the link as the kernel does, so wt/lnk/../x passed for inside the worktree
# while the write went into the main checkout (second fix review).
# A path as phys (below) spells it, resolved through its nearest existing ancestor: a
# directory not made yet resolved to nothing, so the worktree refusal below missed a
# missing hooks directory in the main checkout and mkdir -p made it there (group A fix
# review round 3, 2026-10-22, V2). Past it, the rest is walked a component at a time:
# `.` and `..` by name, and wherever the walk is back in a directory that exists, that
# directory as phys spells it. Taken as written, wt/missing/../../../x passed for
# inside the worktree while it named a directory in the main checkout (0.27.0 release
# review), and resolved by name alone, wt/missing/../lnk/x did too, lnk a link into the
# main checkout (fix review). A dangling link fails mkdir -p loudly on BSD and GNU
# alike (round 3 review, W3/W4: no refusal added for it).
# Each existing directory as the file system spells it, by the external pwd: bash's own
# keeps the case typed, so on a case-insensitive volume (macOS) core.hooksPath spelled
# .Flight-Rules/hooks made pathspecs git matched to nothing — no restore line, the --conf
# line over committed hooks, a git add that staged nothing (#226, P6). The builtin where
# there is no external one. Every path this script compares with another is read
# through it, so both sides have one spelling: read by the builtin, a top spelled in
# another case (GIT_WORK_TREE, for one) set against a resolved path took this checkout
# for another, and the sync refused it as the main checkout (review of f2ed612, F1).
# An empty path fails here, not by cd alone: bash 3.2 and 5.3 refuse `cd -P ""`
# (probed), but a shell that takes it (BusyBox sh) stays where it is, and phys "" would
# name the working directory (review of 1a5cf53, Gemini F1). A leading - is a name, not
# an option.
phys() {
    [ -n "$1" ] || return 1
    case "$1" in -*) set -- "./$1" ;; esac
    cd -P "$1" && { env pwd -P 2>/dev/null || pwd -P; }
}
resolved() {
    [ -n "$1" ] || return 1
    local d="$1" t="" p c
    [ "$d" = / ] || d="${d%/}"
    # A leading - is a name to dirname too, as to phys (review of 92106c7, Gemini F2).
    case "$d" in -*) d="./$d" ;; esac
    while [ ! -d "$d" ]; do t="/${d##*/}$t"; d=$(dirname "$d"); done
    p=$(phys "$d")
    local IFS=/; set -f
    for c in $t; do
        case "$c" in ''|.) ;; ..) p=$(dirname "$p") ;; *) p="${p%/}/$c" ;; esac
        [ -d "$p" ] && p=$(phys "$p")
    done
    set +f
    printf '%s' "$p"
}
# inside <path> <dir>: <path> is <dir> or beneath it. The top itself counts: with
# core.hooksPath=., the sync and --this-checkout called the hooks "outside this
# repository", and the linked-worktree guard missed the main checkout's top (#226, P5).
inside() { local r; r=$(phys "$2"); case "$(resolved "$1")" in "$r"|"$r"/*) return 0 ;; esac; return 1; }
inside_repo() { inside "$1" "$REPO_ROOT"; }
# The main worktree's path, from a linked worktree; nothing in the main one itself, or
# when the main one is bare. It is the first entry `git worktree list` prints.
main_checkout() {
    local m; m=$(git worktree list --porcelain 2>/dev/null \
        | awk 'NR==1 && /^worktree /{w=substr($0,10)} /^$/{exit} $0=="bare"{b=1} END{if (w!="" && !b) print w}')
    [ -n "$m" ] && [ "$(phys "$m" 2>/dev/null)" != "$(phys "$REPO_ROOT")" ] && printf '%s' "$m"
}
# checkout_of <path>: the top of the checkout of this repository that holds <path>, or is
# <path>, as phys spells it, or nothing. The deepest one: a linked worktree may sit
# inside the main checkout (.flight-rules/worktrees/). This checkout is one whatever
# `git worktree list` says: in a submodule, or a repository made with
# --separate-git-dir, it lists the git directory as the main worktree, and a folder in
# this checkout was in none (review of 838b445, R1). Only this one: from a linked
# worktree of such a repository, the main checkout is not listed, and a folder in it is
# in no checkout (the restore line is not printed; #224 does not ask for it). A bare
# entry is no checkout. A failed cd skips its entry and must not end the run: in posix
# mode (`sh install.sh`, POSIXLY_CORRECT, inherit_errexit) a command substitution keeps
# set -e, and one listed worktree whose folder is gone made install exit 1, saying
# nothing (second review of fe2aa94, F1).
checkout_of() {
    local p w r best=""
    p=$(resolved "$1")
    while IFS= read -r w; do
        r=$(phys "$w" 2>/dev/null) || continue
        case "$p" in "$r"|"$r"/*) [ "${#r}" -le "${#best}" ] || best=$r ;; esac
    done <<EOF
$REPO_ROOT
$(git worktree list --porcelain 2>/dev/null \
    | awk '/^worktree /{w=substr($0,10)} $0=="bare"{w=""} /^$/{if (w!="") print w; w=""} END{if (w!="") print w}')
EOF
    printf '%s' "$best"
}
# plugin_line: the command that installs from flight-rules' hooks/git where this run
# knows it: --from, or this script's own folder when it is flight-rules' own (SELF_TPL,
# above); else a placeholder, left unquoted. The restore message's plugin line and the
# required-hook refusal print it.
plugin_line() {
    local src=""
    if [ -n "$FROM" ]; then src=$FROM
    elif [ -f "$SELF_DIR/$CHAIN" ] && [ -f "$SELF_TPL" ]; then src=$SELF_DIR; fi
    if [ -n "$src" ]; then printf 'bash %s --from %s' "$(shq "$src/install.sh")" "$(shq "$src")"
    else printf 'bash <flight-rules>/hooks/git/install.sh --from <flight-rules>/hooks/git'; fi
}
# kind_of <path>: what is at <path>, there and not a regular file, said plainly: a
# FIFO or a socket was called "a directory, or a link to one" (review of f2ed612, F7).
kind_of() {
    if [ -d "$1" ] && [ -L "$1" ]; then echo "a link to a directory, not a file"
    elif [ -d "$1" ]; then echo "a directory, not a file"
    else echo "not a regular file (a FIFO or a socket, for one)"; fi
}
# from_top <checkout> <path>: <path> from <checkout>'s top, both as phys spells them;
# nothing for the top itself, which `:(top)` names alone (`:(top).` matches nothing).
# Every pathspec built from it is `literal` too: a folder name holding *, ? or [ was read
# as a glob, and the restore lookup, the index check and the printed `git add` matched
# other files, or none (#226).
from_top() { local p; p=$(resolved "$2"); [ "$p" = "$1" ] || printf '%s' "${p#"$1"/}"; }
# restore_commit <path>: the commit to restore <path> from, in the history of HEAD of the
# repository git finds from here. The last commit `git log` shows for it (at a merge
# that kept one side's version, or its deletion, it follows that side alone, so a newer
# change on the other side is not named), if the file is there; else, a deletion, its
# first parent, which has it; nothing where it was never committed. Filtered to adds
# and modifications, an older commit was named where the last change was a merge's own
# (a log shows a merge no diff) or a file-to-symlink change (D2 of #224, Q4, V2). One
# function, so that another checkout's history is read the same way, in its own place.
restore_commit() {
    local c
    c=$(git log -1 --format=%H -- ":(top,literal)$1" 2>/dev/null) || c=""
    [ -z "$c" ] || git cat-file -e "$c:$1" 2>/dev/null || c=$(git rev-parse -q --verify "$c^1" 2>/dev/null) || c=""
    printf '%s' "$c"
}

# Which flight-rules release shipped this exact file? Searches the plugin cache and
# prints the newest release's version directory, or nothing. The same function sits in
# flight-rules-doctor.sh, which reports what this one repairs; keep them in step.
release_of() {
    local f="$1" c found=""
    for c in "${HOME:-}"/.claude/plugins/cache/*/flight-rules/*/hooks/git/"$(basename "$f")"; do
        [ -f "$c" ] || continue
        cmp -s "$f" "$c" && found="$found$(basename "$(cd "$(dirname "$c")/../.." && pwd)")
"
    done
    [ -n "$found" ] || return 1
    # A hook unchanged across releases matches several; the newest is the honest answer
    # (AppliHawk's pre-merge-commit was 0.20.1's, 0.21.1's and 0.22.0's at once). Only
    # dotted-numeric names are ordered — a sha or "latest" as a directory name is not a
    # number and must not sort as the largest one.
    local best; best=$(printf '%s' "$found" | grep -E '^[0-9]+(\.[0-9]+)+$' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1 || true)
    if [ -n "$best" ]; then printf '%s' "$best"; else printf '%s' "$found" | head -1; fi
}

# newer_than <a> <b>: a is a later release than b. Both dotted-numeric, or no answer
# (false): a sha or "latest" as a cache directory, or a source with no plugin.json,
# orders nothing, and the copy is synced as before.
newer_than() {
    printf '%s\n%s\n' "$1" "$2" | grep -cE '^[0-9]+(\.[0-9]+)+$' | grep -qx 2 || return 1
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$1" ]
}

# What makes a file flight-rules': a phrase every release of it carries. The same table
# is flight-rules-doctor.sh's hook_marker; keep them in step (install.test.sh compares
# them). A heuristic, not a signature. 0.1.0's pre-merge-commit predates its marker;
# release_of still knows it. reference-transaction is known by PR_ONLY, in all six
# committed revisions: `is-ancestor` is a common git idiom, and a project's own hook
# using it was taken for flight-rules' and replaced (#97 review, D12).
# An unknown name prints no marker and returns 1. The full install's caller turns that
# into an empty marker (its `|| _mk=""` also keeps set -e from ending the run there),
# and reads an empty one as not flight-rules'. Read as a
# pattern, an empty marker matched any file, so a project's hook in a slot added to
# HOOKS without a row here was replaced unnamed (#97 review, G8); install.test.sh's
# post-index-change case holds it. The caller then trusts only a release's exact copy. Doctor's
# table falls back to 'flight-rules' instead: it only reports. Since a full install
# replaces a file that is not flight-rules' (D4 of #111), the marker decides what the
# sync leaves alone and what a full install names as it replaces it.
hook_marker() {
    case "$1" in
        pre-merge-commit|pre-rebase) printf 'PR_ONLY' ;;
        commit-msg)                  printf 'pre-merge-check' ;;
        post-merge)                  printf 'post-merge-note' ;;
        reference-transaction)       printf 'PR_ONLY' ;;
        pre-commit)                  printf 'PRIVATE KEY' ;;
        pre-push)                    printf 'pre-push.local' ;;
        install.sh)                  printf 'committed git hooks into git' ;;
        flight-rules-chain.sh)       printf 'flight-rules.projectHooks' ;;
        secret-scan-range.sh)        printf 'the secret scan over a range of commits' ;;
        applypatch-msg|pre-applypatch|post-applypatch|prepare-commit-msg|post-commit|post-checkout|post-rewrite|pre-auto-gc)
                                     printf 'flight-rules pass-through' ;;
        *)                           return 1 ;;
    esac
}

# A local core.hooksPath that names a folder of the project's own hooks, or a hook
# manager's (.githooks, husky's .husky/_), is not where flight-rules' hooks go: installed
# into it they took the hooks' places, and 0.29.0 refused such a folder or, in the sync,
# wrote into .husky/_ (#111, probes 2026-11-25). A folder is flight-rules' when it is
# .flight-rules/hooks, holds one of flight-rules' hooks or its chain file
# (by its marker; not pre-commit, whose marker a project's own secret scan may carry), or
# holds nothing git would run (one not made yet included: it is made below, as before).
# One hook was not enough: a custom folder that had lost pre-merge-commit was taken for
# the project's, and the sync no longer put the merge gate back (#111 review, V7).
# Kept in step with doctor's and session-start.sh's test of the same.
ours_folder() {
    local d="$1" r f
    r=$(resolved "$d")
    if [ "$r" = "$(resolved "$REPO_ROOT/.flight-rules/hooks")" ]; then return 0; fi
    [ -d "$d" ] || return 0
    for f in pre-merge-commit pre-rebase reference-transaction post-merge commit-msg pre-push "$CHAIN"; do
        [ -f "$d/$f" ] && grep -qF -e "$(hook_marker "$f")" "$d/$f" 2>/dev/null && return 0
    done
    for f in "$d"/*; do
        [ -f "$f" ] && [ -x "$f" ] || continue
        case "${f##*/}" in *.sample) continue ;; esac
        return 1
    done
    return 0
}
# Such a folder is left as it is, and stays the project's: a full install puts flight-
# rules' hooks in .flight-rules/hooks, points core.hooksPath there, and records the old
# value as flight-rules.projectHooks, so the project's hooks run after flight-rules' own
# checks. The sync writes nothing and says nothing: it never sets core.hooksPath, and
# doctor's ❌ on the same run prints the command.
DISPLACED=""
if [ "$PATH_IS_SET" -eq 1 ] && [ "$CONF_ONLY" -eq 0 ] && ! ours_folder "$HOOKS_DIR"; then
    [ "$STALE_ONLY" -eq 0 ] || exit 0
    if [ "$THIS_CHECKOUT" -eq 1 ]; then
        echo "❌ core.hooksPath=$HOOKS_PATH is not flight-rules' folder — it holds other hooks and no flight-rules ones, so there is nothing here to update. To put flight-rules' hooks in front of it:"
        printf '   bash %s --from %s\n' "$(shq "$FROM/install.sh")" "$(shq "$FROM")"
        exit 1
    fi
    DISPLACED=$(git config --local core.hooksPath)
    HOOKS_DIR="$REPO_ROOT/.flight-rules/hooks"
    PATH_IS_SET=0
    read_first_install
fi

# MAIN here, not only on the --stale-only path: it is read on every path below, and one
# exported by the caller made a plain install a silent no-op (#93 batch review, B1).
SYNCED=0; LEFT=0; NEW=""; KEPT=""; MAIN=""; ACTIVE="Active hooks"
if [ -n "$FROM" ]; then
    [ -d "$FROM" ] || { echo "❌ --from $FROM is not a directory"; exit 1; }
    FROM=$(phys "$FROM")
    for h in $FILES; do
        [ -f "$FROM/$h" ] || { echo "❌ $FROM/$h is missing — not a complete flight-rules hooks/git/"; exit 1; }
    done
    # `|| true`: under set -e with pipefail, a source with no plugin.json beside it
    # (a checkout, not a plugin) must mean "no version", not an exit.
    FROM_VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
        "$FROM/../../.claude-plugin/plugin.json" 2>/dev/null | head -1 || true)
    # --this-checkout without --stale-only takes this path too: it is the full replace
    # doctor's hint points at for a hook left alone as differing. Without it, that
    # command run in a worktree wrote into the main checkout (group A fix review, F1).
    if [ "$STALE_ONLY" -eq 1 ] || [ "$THIS_CHECKOUT" -eq 1 ]; then
        # The sync and --this-checkout update only an install that exists, inside this
        # repo. Installing from nothing is the owner's step; a directory outside the
        # repo is not this repo's to write; a missing one is doctor's to report.
        [ "$PATH_IS_SET" -eq 1 ] || { echo "❌ no local core.hooksPath — nothing is installed here to update (run install.sh --from <dir>, with neither --stale-only nor --this-checkout, to install)"; exit 1; }
        [ -d "$HOOKS_DIR" ] || { echo "❌ core.hooksPath=$HOOKS_PATH does not exist — git runs no hooks; not touched"; exit 1; }
        # From a linked worktree, the usual install — an absolute path into the main
        # checkout, which every worktree shares — is in the repository but not in this
        # worktree. It is not synced from here: the write would land in another
        # checkout's working tree. Said as such, with the command to run there: "outside
        # this repository; sync it by hand" was wrong on both counts (#87, 2026-10-18).
        # Said only when something there is stale or missing, after the comparison
        # below: said every time, a worktree session warned daily over current hooks
        # (#93, 2026-10-21).
        if ! inside_repo "$HOOKS_DIR"; then
            MAIN=$(main_checkout || true)
            if [ -z "$MAIN" ] || ! inside "$HOOKS_DIR" "$MAIN"; then
                echo "❌ core.hooksPath=$HOOKS_PATH is outside this repository — not touched; sync it by hand"; exit 1
            fi
            # --this-checkout: the same files at the same path in THIS checkout — the
            # copy a branch commits, which a merge then brings to the main checkout. The
            # way to land an update when the main checkout is on a protected branch: told
            # to run there, a worktree session was sent back to the branch nothing can be
            # committed on (#99, 2026-10-21). Git runs the main checkout's copy meanwhile.
            if [ "$THIS_CHECKOUT" -eq 1 ]; then
                # Empty for the main checkout's top, which this checkout's top stands for.
                _rel=$(from_top "$(phys "$MAIN")" "$HOOKS_DIR")
                [ -d "$REPO_ROOT/$_rel" ] || { echo "❌ $_rel is not in this checkout — nothing here to update (is it committed in the main checkout?)"; exit 1; }
                # Resolved, not only present: a link there to the main checkout's copy
                # took the write back into it (group A fix review round 2, F0).
                # With the way on: a refusal that named only its cause left the next step
                # to guess (round 3, V5).
                # The command to paste on a line of its own, shq-quoted (round 4, W2), and
                # only when $_rel itself is the link: a linked parent is not its to remove.
                inside_repo "$REPO_ROOT/$_rel" || {
                    echo "❌ $_rel in this checkout leads to $(phys "$REPO_ROOT/$_rel"), outside it — not touched."
                    if [ -L "$REPO_ROOT/$_rel" ]; then
                        echo "   Replace the link with the committed directory, then re-run:"
                        printf '   rm %s && git checkout -- %s\n' "$(shq "$REPO_ROOT/$_rel")" "$(shq "$_rel")"
                    else
                        echo "   A directory above it is a link; replace that with the committed directory, then re-run."
                    fi
                    echo "   Or update the main checkout's copy there, on a branch the diff can be committed on, not a protected one."
                    exit 1
                }
                HOOKS_DIR="$REPO_ROOT${_rel:+/$_rel}"; MAIN=""; ACTIVE="This checkout's copy (git runs the main checkout's until it is merged there)"
                read_first_install
                echo "   updating this checkout's copy, ${_rel:-its top} — git runs the main checkout's until this is merged there"
            fi
        fi
    # The plain form, from a linked worktree whose hooks are in the main checkout, wrote
    # into that checkout's working tree — the docs said to run it (group A fix review
    # round 2, 2026-10-22, D1). Refused before anything is compared, with both ways on.
    elif [ "$PATH_IS_SET" -eq 1 ] && ! inside_repo "$HOOKS_DIR" && _main_wt=$(main_checkout) && inside "$HOOKS_DIR" "$_main_wt"; then
        # Missing there, --this-checkout stops at "does not exist" too, so it is not the
        # route printed — and git runs no hooks anywhere meanwhile (round 4, W1).
        if [ ! -d "$HOOKS_DIR" ]; then
            echo "❌ core.hooksPath=$HOOKS_PATH is in the main checkout, $_main_wt, and does not exist — git runs no hooks in any checkout until it does. Not made from this worktree; install it there, on a branch the diff can be committed on, not a protected one:"
            printf '   cd %s && bash %s --from %s\n' "$(shq "$_main_wt")" "$(shq "$FROM/install.sh")" "$(shq "$FROM")"
            exit 1
        fi
        echo "❌ core.hooksPath=$HOOKS_PATH is in the main checkout, $_main_wt — not written from this worktree. To update this worktree's copy, on its branch, then commit and merge it:"
        printf '   bash %s --from %s --this-checkout\n' "$(shq "$FROM/install.sh")" "$(shq "$FROM")"
        echo "   To update the main checkout's copy instead, run the command without --this-checkout there, on a branch the diff can be committed on, not a protected one."
        exit 1
    fi
    mkdir -p "$HOOKS_DIR"
    if [ "$FROM" = "$(phys "$HOOKS_DIR")" ]; then
        echo "✅ $HOOKS_DIR is the source itself — nothing to sync"
        exit 0
    fi
    # Decide everything before copying anything, so a refusal leaves the directory as
    # it was rather than half updated.
    # Nothing is written from a worktree into the main checkout (MAIN), nor with
    # --check-only, which session-start passes on a protected branch, where the diff
    # could not be committed (#99): the comparison runs, and what is behind is named.
    NOWRITE=0; { [ -n "${MAIN:-}" ] || [ "$CHECK_ONLY" -eq 1 ]; } && NOWRITE=1
    TO_COPY=""; DOWN=""; FOREIGN=""; REFUSED=0; ACT=updating; [ "$NOWRITE" -eq 1 ] && ACT=stale
    for h in $FILES; do
        src="$FROM/$h"; dst="$HOOKS_DIR/$h"
        # There, and not a file: a directory, or a link to one, for one. The copy below
        # moved the new file into it, said "synced" and exited 0, the hook still not there
        # (#226). Named, and nothing copied into it; a link to nothing is replaced like a
        # missing file, the link and not its target. One of the seven refuses the run, so
        # nothing is written: the install below stops on it anyway, and said both "remove
        # it" and "missing — copy it in", the other files already copied (review of
        # f2ed612, F7). A run that writes nothing (--check-only, or from a linked worktree
        # over the main checkout) only names it: run again, it changes nothing.
        if [ -e "$dst" ] && [ ! -f "$dst" ]; then
            if [ "$NOWRITE" -eq 1 ]; then
                echo "   $h: $(kind_of "$dst") — left alone; this run writes nothing, and no update can put the file there until it is removed"
                LEFT=$((LEFT+1))
            elif case " $HOOKS " in *" $h "*) true ;; *) false ;; esac; then
                echo "   $h: $(kind_of "$dst"), in $HOOKS_DIR, and git needs the file to run its check — remove it, then run this again"
                REFUSED=1
            # --stale-only puts no missing install.sh back (below), so run again it
            # would not restore it: the cp that does (review of 1a5cf53, Gemini F4).
            elif [ "$STALE_ONLY" -eq 1 ] && [ "$h" = install.sh ]; then
                echo "   $h: $(kind_of "$dst") — left alone, nothing copied into it; remove it, then copy it in (--stale-only puts no missing install.sh back): cp $(shq "$FROM/install.sh") $(shq "$HOOKS_DIR/")"
                LEFT=$((LEFT+1))
            else
                echo "   $h: $(kind_of "$dst") — left alone, nothing copied into it; remove it, then run this again"
                LEFT=$((LEFT+1))
            fi
        elif [ ! -f "$dst" ]; then
            # A missing install.sh is not put back unattended: nothing needs it to run
            # the hooks, a project may have removed it on purpose, and from a worktree it
            # sent everyone to the main checkout every day (second review, C1). Doctor
            # names it, with the cp that restores it (owner, 2026-10-21). A missing hook
            # is still copied in. The full install still restores it.
            [ "$STALE_ONLY" -eq 1 ] && [ "$h" = install.sh ] && continue
            [ "$NOWRITE" -eq 0 ] || echo "   $h: missing"
            TO_COPY="$TO_COPY $h"
        elif cmp -s "$src" "$dst"; then
            :
        # A file this script cannot read is one it could not check — not stale, not
        # differing, not the project's own (third review, E3: an unreadable install.sh
        # was told to mark itself adapted, while doctor called it unreadable).
        # The chain file is all or nothing (V2 of #111's plan): the hooks this run updates
        # source it, and left as it is, a file that is not flight-rules' would be what
        # every one of them runs. So nothing is written; doctor's check says the same.
        elif [ "$STALE_ONLY" -eq 1 ] && [ ! -r "$dst" ] && [ "$h" = "$CHAIN" ]; then
            echo "   $h: unreadable — could not check it, and every hook sources it"
            REFUSED=1
        elif [ "$STALE_ONLY" -eq 1 ] && [ ! -r "$dst" ]; then
            echo "   $h: unreadable — could not check it; left alone"
            LEFT=$((LEFT+1))
        elif [ "$STALE_ONLY" -eq 1 ]; then
            # A release's copy NEWER than the one installing is not stale: an older
            # session's sync replaced 0.28.0's hooks with its own 0.27.0 ones, because
            # being a release's copy was all this asked (#94 review, G1). Left alone and
            # named; the newer session that wrote it keeps it current.
            if ver=$(release_of "$dst") && newer_than "$ver" "${FROM_VERSION:-}"; then
                echo "   $h: the flight-rules $ver copy, newer than ${FROM_VERSION} — left alone"
                LEFT=$((LEFT+1))
            elif [ -n "${ver:-}" ]; then
                echo "   $h: the flight-rules $ver copy — $ACT"
                TO_COPY="$TO_COPY $h"
            # An install.sh without this header phrase is the project's own script, not
            # an edited copy of flight-rules': no stale copy, and not one to tell anyone
            # to mark `adapted` (second review, C4). Exit 1 only — no match — so a grep
            # that fails (an unreadable file) is not taken for "the project's own" and
            # skipped.
            elif [ "$h" = install.sh ] && { grep -qF -e "$(hook_marker install.sh)" "$dst"; [ $? -eq 1 ]; }; then
                :
            # A comment line of its own, `# flight-rules: adapted`: the phrase also sits in
            # this script's text, so an unanchored match took an edited install.sh as
            # marked by nobody (release review, 2026-10-12). Same pattern in doctor.
            # The status is kept: a grep that errors on a readable file (I/O, a race)
            # could not check it, and was reported as "differs" (fix review, F14).
            elif { grep -qE '^[[:space:]]*#[[:space:]]*flight-rules: adapted' "$dst"; _a=$?; [ "$_a" -eq 0 ]; }; then
                echo "   $h: adapted here (marked flight-rules: adapted) — left alone"
                LEFT=$((LEFT+1))
            elif [ "$_a" -ne 1 ]; then
                echo "   $h: could not be read (grep exited $_a) — could not check it; left alone"
                LEFT=$((LEFT+1))
            # A pre-commit or pre-push that is not flight-rules' at all (a linter's,
            # git-lfs's) is no adapted copy: marked so, it kept flight-rules' own out for
            # good. It goes to .local, as the full install says (#144 review, E-4).
            elif { [ "$h" = pre-commit ] || [ "$h" = pre-push ]; } \
                 && { grep -qF -e "$(hook_marker "$h")" "$dst"; [ "$?" -eq 1 ]; }; then
                echo "   $h: not flight-rules' $h — left alone. If it is your project's own, rename it $h.local (flight-rules' $h runs it after its own check) and run this again"
                LEFT=$((LEFT+1))
            elif [ "$h" = "$CHAIN" ] && { grep -qF -e "$(hook_marker "$h")" "$dst"; [ "$?" -eq 1 ]; }; then
                echo "   $h: not flight-rules' — every hook sources it, so it is not left in place under them. Set it aside, then run this again:"
                # The first free name, as the full install takes: a taken .orig made this
                # `mv -n` do nothing, and the rerun refused again (#97 review G7; #111 review, V10).
                _aside="$dst.orig"; _n=0
                while [ -e "$_aside" ] || [ -L "$_aside" ]; do _n=$((_n+1)); _aside="$dst.orig.$_n"; done
                printf '   mv -n %s %s\n' "$(shq "$dst")" "$(shq "$_aside")"
                REFUSED=1
            # A project's own hook under a pass-through's name, in flight-rules' folder:
            # git runs it from there already, so it needs no pass-through.
            elif case " $PASSTHRU " in *" $h "*) true ;; *) false ;; esac \
                 && { grep -qF -e "$(hook_marker "$h")" "$dst"; [ "$?" -eq 1 ]; }; then
                echo "   $h: not flight-rules' — your project's own, which git runs from here; left alone"
                LEFT=$((LEFT+1))
            else
                echo "   $h: differs from every flight-rules release in the plugin cache — left alone (adapted here? diff it against $src, and add a line '# flight-rules: adapted' if so)"
                LEFT=$((LEFT+1))
            fi
        # A full install replaces every file that differs, a project's own under one of
        # flight-rules' names included — moved aside to <hook>.orig — and says so
        # (owner, 2026-11-25, D4 of #111). It
        # refused one from #97 on, since replacing it dropped what it ran; with the
        # project's hooks run from a folder of their own (flight-rules.projectHooks),
        # flight-rules' folder holds none of them, and the refusal cost a blocked
        # install and a hand-merge (0.29.0 probes, S4 and S5). The project's own
        # install.sh is still left alone: nothing runs it. A file that is neither marked
        # nor a release's copy is named as it is replaced, with where it can run from.
        else
            _marker_rc=1; _mk=$(hook_marker "$h") || _mk=""
            [ -z "$_mk" ] || { _marker_rc=0; grep -qF -e "$_mk" "$dst" 2>/dev/null || _marker_rc=$?; }
            _v=$(release_of "$dst") || _v=""
            if [ "$h" = install.sh ] && [ "$_marker_rc" -ne 0 ] && [ -z "$_v" ]; then
                if [ "$_marker_rc" -eq 1 ]; then echo "   install.sh: the project's own, not flight-rules' — left alone"
                else echo "   install.sh: could not be read (grep exited $_marker_rc) — left alone"; fi
                LEFT=$((LEFT+1))
            # Under a pass-through's name, a project's own hook in flight-rules' folder is
            # one git runs from there already, as the sync says: 0.29.0 told adopters to
            # copy theirs in under its name, and moved aside it stopped running in every
            # clone whose key is unset (#111 review, V2).
            elif case " $PASSTHRU " in *" $h "*) true ;; *) false ;; esac && [ "$_marker_rc" -ne 0 ] && [ -z "$_v" ]; then
                if [ "$_marker_rc" -eq 1 ]; then echo "   $h: not flight-rules' — your project's own, which git runs from here; left alone"
                else echo "   $h: could not be read (grep exited $_marker_rc) — left alone"; fi
                LEFT=$((LEFT+1))
            else
                TO_COPY="$TO_COPY $h"
                # Asked for by name, a full install from an older release still replaces
                # a newer one's copy — but says it is a downgrade, not "synced" (fix
                # review, 2026-10-24: doctor's hint led here and it went by unremarked).
                if newer_than "$_v" "${FROM_VERSION:-}"; then DOWN="$DOWN $h=$_v"; fi
                if [ "$_marker_rc" -ne 0 ] && [ -z "$_v" ]; then
                    if [ "$_marker_rc" -ne 1 ]; then FOREIGN="$FOREIGN $h=could not be read, so whose it was is not known"
                    elif [ -n "$_mk" ]; then FOREIGN="$FOREIGN $h=it had no '$_mk' in it, so it was not flight-rules'"
                    else FOREIGN="$FOREIGN $h=no marker is known for it, so it was not taken for flight-rules'"; fi
                    FOREIGN="$FOREIGN
"
                fi
            fi
        fi
    done
    [ "$REFUSED" -eq 0 ] || { echo "   Nothing was written. Re-run once each is dealt with."; exit 1; }
    if [ "$CHECK_ONLY" -eq 1 ]; then
        [ -n "$TO_COPY" ] || exit 0
        exit 3   # behind or missing, nothing written: the caller says why
    fi
    if [ -n "${MAIN:-}" ]; then
        [ -n "$TO_COPY" ] || exit 0
        echo "❌ core.hooksPath=$HOOKS_PATH is in the main checkout, $MAIN, which this worktree shares — not touched from here, because the write would land in that checkout's working tree. To update this worktree's copy instead, on its branch, then commit and merge it:"
        # Quoted (shq), not "…": the line is pasted, and a path holding `$(…)` ran when it was
        # (0.26.0 release review). Not `cd <main> && …`: a main checkout on a protected
        # branch is where the diff could not be committed (#99).
        printf '   bash %s --from %s --stale-only --this-checkout\n' "$(shq "$FROM/install.sh")" "$(shq "$FROM")"
        exit 1
    fi
    # Via a temporary name: when this script is the project's copy, install.sh is
    # itself one of the files, and bash reads a running script incrementally. mv swaps
    # the inode; the running shell keeps the old one. A failed cp or mv is an exit, not
    # a "synced" line over a file that did not change (review, 2026-10-12) — `a && b`
    # is exempt from set -e — and the temp name is removed on any exit.
    trap 'rm -f "$HOOKS_DIR"/.*.sync.$$' EXIT
    for h in $TO_COPY; do
        [ -e "$HOOKS_DIR/$h" ] || NEW="$NEW $h"
        cp "$FROM/$h" "$HOOKS_DIR/.$h.sync.$$" || { echo "❌ could not write $h into $HOOKS_DIR"; exit 1; }
        _why=$(printf '%s' "$FOREIGN" | sed -n "s/^ *$h=//p")
        # A file that is not flight-rules' is moved aside, not overwritten: one never
        # committed had no other copy (owner, 2026-11-25, D4 of #111). The first free
        # name, so an earlier .orig is not overwritten either; git runs neither.
        _kept=""
        if [ -n "$_why" ]; then
            _kept="$h.orig"; _n=0
            while [ -e "$HOOKS_DIR/$_kept" ] || [ -L "$HOOKS_DIR/$_kept" ]; do _n=$((_n+1)); _kept="$h.orig.$_n"; done
            KEPT="$KEPT $_kept"
            mv "$HOOKS_DIR/$h" "$HOOKS_DIR/$_kept" || { echo "❌ could not move $h aside to $_kept in $HOOKS_DIR — it was not replaced"; exit 1; }
        fi
        mv -f "$HOOKS_DIR/.$h.sync.$$" "$HOOKS_DIR/$h" || { echo "❌ could not replace $h in $HOOKS_DIR${_kept:+ (the file that was there is $_kept)}"; exit 1; }
        case " $DOWN " in
            *" $h="*) _dv=${DOWN#* "$h"=}; _dv=${_dv%% *}
                      echo "   $h: replaced the flight-rules $_dv copy with older $FROM_VERSION — a downgrade, as asked" ;;
            # Said by kind, with a command to paste where there is one: the one wording
            # promised a chain for reference-transaction and the chain file, which run
            # none, and left out .local, the route every clone gets (#111 review, V12, V13).
            *)        if [ -n "$_why" ]; then
                          case "$h" in
                              # -n, and no command at all where a .local is there already:
                              # pasted, a bare mv overwrote the project's .local (fix
                              # review run 2, W6).
                              pre-commit|pre-push)
                                  if [ -e "$HOOKS_DIR/$h.local" ] || [ -L "$HOOKS_DIR/$h.local" ]; then
                                      echo "   $h: replaced — $_why. It is kept beside it as $_kept, which git does not run. $h.local is there already, and flight-rules' $h runs it after its own check: if $_kept was your project's own too, merge it into $h.local by hand."
                                  else
                                      echo "   $h: replaced — $_why. It is kept beside it as $_kept, which git does not run. If it was your project's own, this runs it after flight-rules' check, in every clone once committed:"
                                      printf '     mv -n %s %s\n' "$(shq "$HOOKS_DIR/$_kept")" "$(shq "$HOOKS_DIR/$h.local")"
                                  fi ;;
                              reference-transaction|"$CHAIN"|"$RANGE_SCAN")
                                  echo "   $h: replaced — $_why. It is kept beside it as $_kept, which nothing runs: flight-rules' $h runs no project hook." ;;
                              *)
                                  echo "   $h: replaced — $_why. It is kept beside it as $_kept, which git does not run. If it was your project's own, move it to a folder of its own as $h and name that folder in each clone (the setting is per clone, and names one folder), so flight-rules' $h runs it after its own check:"
                                  echo "     git config flight-rules.projectHooks <that folder>" ;;
                          esac
                      else
                          echo "   synced $h${FROM_VERSION:+ (flight-rules $FROM_VERSION)}"
                      fi ;;
        esac
        SYNCED=$((SYNCED+1))
    done
fi

# Where the hooks folder is: the checkout that holds it (HOOKS_HOME, nothing when none
# does), its path from that checkout's top (HOOKS_REL, nothing when it is the top), and
# that path as a pathspec's prefix (HOOKS_PFX). The restore line, the --conf line's test
# and the printed `git add` are built from these. Built from core.hooksPath's text, a
# folder spelled `.flight-rules/hooks/`, `./.flight-rules/hooks`,
# `sub/../.flight-rules/hooks`, or absolute through a link, made pathspecs that matched
# no committed file: the restore line went missing, the
# --conf line was printed over committed hooks, and the printed `git add` was spelled as
# core.hooksPath was, which staged nothing for `./…`, `sub/../…` or a link (AA1, V1 of
# #224). Where this run sets core.hooksPath (PATH_IS_SET=0), the folder is
# $REPO_ROOT/.flight-rules/hooks as this script spells it, so the two lines there that
# strip $REPO_ROOT/ from it are exact, and name it as core.hooksPath is written.
ROOT_P=$(phys "$REPO_ROOT")
HOOKS_HOME=$(checkout_of "$HOOKS_DIR"); HOOKS_REL=""
[ -z "$HOOKS_HOME" ] || HOOKS_REL=$(from_top "$HOOKS_HOME" "$HOOKS_DIR")
HOOKS_PFX=${HOOKS_REL:+$HOOKS_REL/}
# HOOKS_CD: `cd <that checkout> && ` where the folder is in another checkout of this
# repository, else nothing, and THERE_CAVEAT, said after a line that starts with it. A
# line that reads or writes the folder runs there: pasted here, from a linked worktree,
# the install refused to write into the main checkout (review of 45f69fa..4c6b627, V2),
# and the main checkout is often on a protected branch, where install's own refusal says
# to update it only on a branch the diff can be committed on (review of 769ae9a and
# 93ee1ca, V3). One prefix for the restore lines, the required-hook refusal and the
# git add, which each built their own (review of 92106c7, Gemini F1).
HOOKS_CD=""; [ -z "$HOOKS_HOME" ] || [ "$HOOKS_HOME" = "$ROOT_P" ] || HOOKS_CD="cd $(shq "$HOOKS_HOME") && "
THERE_CAVEAT="   Run there on a branch you can commit to, not a protected one."
# commit-msg carries the note gate. Without it, pre-merge-commit blocks PR-only
# branches but nothing enforces the pre-merge-check note — a half-built gate that
# still looks installed. Fail loudly rather than degrade silently.
for required in $HOOKS; do
    if [ ! -f "$HOOKS_DIR/$required" ]; then
        # Removed, it is missing, which a plain install does not copy in: the line that
        # does (review of 1a5cf53, Gemini F2), run where the folder is (HOOKS_CD).
        if [ -e "$HOOKS_DIR/$required" ]; then
            echo "❌ $HOOKS_DIR/$required is $(kind_of "$HOOKS_DIR/$required") — remove it, then put the file back, from git if it is committed there, or with flight-rules' install:"
            echo "   ${HOOKS_CD}$(plugin_line)"
            [ -z "$HOOKS_CD" ] || echo "$THERE_CAVEAT"
        else echo "❌ $HOOKS_DIR/$required is missing — copy it in before installing."; fi
        [ "$required" = "commit-msg" ] && echo "   Without it the note gate never runs and merges go unchecked."
        [ "$required" = "pre-rebase" ] && echo "   Without it a protected branch can be rewritten with a local rebase."
        [ "$required" = "pre-commit" ] && echo "   Without it nothing scans what \`git add f && git commit\` or \`commit -a\` stages for a key."
        [ "$required" = "pre-push" ] && echo "   Without it nothing says when a push puts commits no merge brought in on a protected branch."
        [ "$required" = "reference-transaction" ] && echo "   Without it cherry-pick, revert, branch -f, update-ref and a CONFLICTED merge all reach a PR-only branch unguarded."
        exit 1
    fi
    chmod +x "$HOOKS_DIR/$required"
done
# The chain file missing where a hook here sources it (a folder of hooks from before
# 0.30.0 runs without it): wired all the same, and said after, with the commands that
# restore it. The hooks go on without it, each saying so in one line, their own checks
# run; refused, the clone was left with no gate at all, and the message named no source
# (0.30.0 release review, A5).
CHAIN_GONE=""
if [ ! -f "$HOOKS_DIR/$CHAIN" ] && (cd "$HOOKS_DIR" && grep -qF "$CHAIN" $HOOKS); then
    # Something there that is not a file is removed first: left as it is, each way of
    # restoring the file leaves it in place again (review of f2ed612, A-F2).
    _gone=missing; _then="Restore it"
    if [ -e "$HOOKS_DIR/$CHAIN" ]; then _gone=$(kind_of "$HOOKS_DIR/$CHAIN"); _then="Remove it first, then restore the file"; fi
    CHAIN_GONE="⚠️  $HOOKS_DIR/$CHAIN is $_gone, and the hooks here source it as their first command: each says so and runs its own check, but no project hook runs after flight-rules' own. $_then, then commit it with the hooks."
    # From the history of HEAD in the checkout that holds the folder, run there: from a
    # linked worktree, a folder in the main checkout got no line at all (Z1 of #224).
    # Read there with GIT_DIR and GIT_WORK_TREE cleared: exported, as in a git hook or
    # alias, they outrank the cd, and the line named a commit from this checkout's history
    # (review of 838b445, R9). Not for this checkout, where they may be what finds the
    # repository.
    # `|| _cs=""`: a cd that fails there ends no run, set -e or not.
    if [ -n "$HOOKS_HOME" ]; then
        _cf="$HOOKS_PFX$CHAIN"
        if [ "$HOOKS_HOME" = "$ROOT_P" ]; then
            _cs=$(restore_commit "$_cf") || _cs=""
        else
            _cs=$(unset GIT_DIR GIT_WORK_TREE; cd "$HOOKS_HOME" && restore_commit "$_cf") || _cs=""
        fi
        [ -z "$_cs" ] || CHAIN_GONE="$CHAIN_GONE
   From the history of HEAD in the checkout that holds the hooks folder:
   ${HOOKS_CD}git checkout $_cs -- $(shq ":(top,literal)$_cf")"
    fi
    # The plugin's hooks/git where this run knows it: --from, or this script's own folder
    # when it is flight-rules' own (SELF_TPL, above); else a placeholder, left unquoted.
    # Told apart by where the copy sat, a linked worktree's own copy was named as the
    # plugin (Z1 of #224), a vendored copy of flight-rules was not (review of 838b445,
    # R7), and with the hooks folder in no checkout (a bare repository's, one outside
    # every checkout) the project's copy was named again (second review of fe2aa94, F5).
    # Run where the folder is, after the history line's cd (HOOKS_CD).
    CHAIN_GONE="$CHAIN_GONE
   From the plugin, with the hooks it ships:
   ${HOOKS_CD}$(plugin_line)"
    [ -z "$HOOKS_CD" ] || CHAIN_GONE="$CHAIN_GONE
$THERE_CAVEAT"
fi
# Only flight-rules' own: a project's hook under one of these names is left as it was,
# mode included — made executable, one turned off on purpose ran again (fix review
# run 2, W2).
for f in $PASSTHRU; do if [ -f "$HOOKS_DIR/$f" ] && grep -qF "$(hook_marker "$f")" "$HOOKS_DIR/$f" 2>/dev/null; then chmod +x "$HOOKS_DIR/$f"; fi; done
[ -f "$HOOKS_DIR/install.sh" ] && chmod +x "$HOOKS_DIR/install.sh"
if [ -f "$HOOKS_DIR/$RANGE_SCAN" ] && grep -qF "$(hook_marker "$RANGE_SCAN")" "$HOOKS_DIR/$RANGE_SCAN" 2>/dev/null; then chmod +x "$HOOKS_DIR/$RANGE_SCAN"; fi

# Point git at the hooks directory — once. A path already set is left exactly as it
# is: rewriting it absolute from a worktree put the worktree's path into the SHARED
# repo config, and when the worktree was removed git ran no hooks in any checkout
# (review, 2026-10-12). A fresh install writes a path relative to the repo root when
# the directory is inside it, so every worktree resolves its own copy. The one rewrite
# is a folder that is not flight-rules' (DISPLACED, above).
#
# Setting it moves git off wherever it read hooks before — a global or system
# core.hooksPath, else the repository's own hooks/ — and the project's hooks there
# stopped running, with nothing said: a commit-msg in .git/hooks ran before the install
# and not after (probe, 2026-10-24). So the same moment records where they are, in
# flight-rules.projectHooks, and flight-rules' hooks run them after their own checks
# (flight-rules-chain.sh, #111): `default` re-reads git's own place each time a hook
# runs. Only here, where this run sets core.hooksPath: a clone wired before 0.30.0 runs
# nothing new until a person sets the key (owner, 2026-11-25, D1); doctor names its hooks.
# A key a person set is kept, but for `default` over a displaced folder.
if [ "$PATH_IS_SET" -eq 0 ]; then
    _want=default; [ -z "$DISPLACED" ] || _want="$DISPLACED"
    _key=$(git config --local flight-rules.projectHooks 2>/dev/null || true); _was="$_key"
    if [ -z "$_key" ] || { [ "$_key" = default ] && [ "$_want" != default ]; }; then
        git config flight-rules.projectHooks "$_want"; _key="$_want"
    elif [ "$_key" != "$_want" ]; then
        echo "   flight-rules.projectHooks=$_key is kept, as it was set before this install; it would have been $_want. To change it:"
        printf '   git config flight-rules.projectHooks %s\n' "$(shq "$_want")"
    fi
    if inside_repo "$HOOKS_DIR"; then _rel="${HOOKS_DIR#"$REPO_ROOT"/}"; else _rel="$HOOKS_DIR"; fi
    # Again, after a hook manager took core.hooksPath back (husky does on every npm
    # install, and its setup script runs this after it): one line, not the whole block on
    # every install (#111 review, V6). It was said in full the first time.
    # Only after an install that already put flight-rules' hooks there: a key set by hand
    # before the first one took it for a repeat (fix review run 2, W11).
    _again=0; [ -z "$DISPLACED" ] || [ "$_was" != "$DISPLACED" ] || [ "$FIRST_INSTALL" -ne 0 ] || _again=1
    if [ "$_again" -eq 1 ]; then
        echo "   core.hooksPath was $DISPLACED again: flight-rules' hooks in $_rel are in front of it once more, and its hooks run after them."
    elif [ -n "$DISPLACED" ]; then
        echo "⚠️ core.hooksPath was $DISPLACED, which holds your project's own hooks (or a hook manager's): flight-rules' are not put there, and it is left as it was."
        if [ "$_key" = "$DISPLACED" ]; then
            echo "   flight-rules' hooks are in $_rel, core.hooksPath now names it, and flight-rules.projectHooks=$_key runs the hooks of that folder after flight-rules' own checks. To undo:"
        else
            # Kept at off or another folder, the displaced one runs nothing (#111 review, V11).
            echo "   flight-rules' hooks are in $_rel and core.hooksPath now names it; with flight-rules.projectHooks=$_key, the hooks of $DISPLACED do not run. To undo:"
        fi
        printf '   git config core.hooksPath %s\n' "$(shq "$DISPLACED")"
        echo "   A hook manager that sets core.hooksPath on each install (husky does) takes it back: run this install after the manager's, in the same setup script."
    fi
    # Where the key leads: `default` as the chain reads it — --show-scope is git 2.26+; an
    # older git refuses the option (129), and reading that as "no global value" named
    # .git/hooks, which git was not running (fix review, D7). There, the global value,
    # else the system one, as git itself prefers them; the system one not under
    # GIT_CONFIG_NOSYSTEM, which a scope asked by name does not heed; read by git, as a
    # boolean (0.30.0 release review, F6; Codex C2). `off` names what is not run.
    case "$_key" in
        default|off)
            _sc=0; _scope=$(git config --show-scope --path --get-all core.hooksPath 2>/dev/null) || _sc=$?
            if [ "$_sc" -le 1 ]; then
                _old=$(printf '%s\n' "$_scope" \
                    | awk -F'\t' '$1!="local" && $1!="worktree" && NF>1 {v=substr($0, length($1)+2)} END {print v}' || true)
            else
                _old=$(git config --global --path core.hooksPath 2>/dev/null || true)
                case "$(git -c flight-rules.nosystem="${GIT_CONFIG_NOSYSTEM:-}" config --bool flight-rules.nosystem 2>/dev/null)" in true) ;; *)
                    [ -n "$_old" ] || _old=$(git config --system --path core.hooksPath 2>/dev/null || true) ;; esac
            fi
            if [ -z "$_old" ]; then _old=$(phys "$(git rev-parse --git-common-dir)") && _old="$_old/hooks" || _old=""; fi ;;
        *)  _old=$(git config --local --path flight-rules.projectHooks 2>/dev/null || true) ;;
    esac
    case "$_old" in ''|/*) ;; *) _old="$REPO_ROOT/$_old" ;; esac
    _run=""; _none=""; _rt=""; _unw=""; _own=""
    if [ "$_again" -eq 0 ] && [ -n "$_old" ] && [ -d "$_old" ] && [ "$(phys "$_old")" != "$(resolved "$HOOKS_DIR")" ]; then
        for f in "$_old"/*; do
            [ -f "$f" ] && [ -x "$f" ] || continue
            case "${f##*/}" in *.sample) continue ;; reference-transaction) _rt=1; continue ;; esac
            # Kept running only where flight-rules' hook of that name sources the chain file:
            # a clone wired over hooks committed before 0.30.0 was told they kept running,
            # and they did not (#111 review, V9).
            case " $HOOKS $PASSTHRU " in
                # A project's own hook under a pass-through's name in flight-rules'
                # folder runs in place of the pass-through: not a copy from before
                # 0.30.0, and no update will chain it (fix review run 2, W5).
                *" ${f##*/} "*) if grep -qF "$CHAIN" "$HOOKS_DIR/${f##*/}" 2>/dev/null; then _run="$_run ${f##*/}"
                                elif case " $PASSTHRU " in *" ${f##*/} "*) true ;; *) false ;; esac && [ -f "$HOOKS_DIR/${f##*/}" ]; then _own="$_own ${f##*/}"
                                else _unw="$_unw ${f##*/}"; fi ;;
                *) _none="$_none ${f##*/}" ;;
            esac
        done
    fi
    if [ "$_key" = off ]; then
        # `default` offered only for what it would run, as doctor offers it (fix review
        # run 2, W10): for reference-transaction or a name with no file it runs nothing.
        _on=""
        if [ -n "$_run" ]; then _on=" To run$_run after flight-rules' own checks: git config flight-rules.projectHooks default"
        elif [ -n "$_unw" ]; then _on=" To run$_unw once the hooks here are this release's: git config flight-rules.projectHooks default"; fi
        [ -z "$_run$_unw$_own$_none$_rt" ] || echo "   flight-rules.projectHooks=off: git no longer runs these from $_old:$_run$_unw$_own$_none${_rt:+ reference-transaction}.$_on"
    else
        # Not while the chain file is missing: they do not run until it is back, and the
        # line said they did five lines above the warning that none runs (review of A5, F2).
        if [ -n "$_run" ] && [ -n "$CHAIN_GONE" ]; then
            echo "   Not run until $CHAIN is restored (below), from $_old:$_run — your project's own hooks."
        elif [ -n "$_run" ]; then
            echo "   These keep running, after flight-rules' own checks, from $_old:$_run"
        fi
        [ -z "$_own" ] || echo "   Not run:$_own in $_old — your project's own hooks of those names in $_rel run in their place. If both should run, merge the two into the one in $_rel."
        [ -z "$_unw" ] || echo "   Not run yet:$_unw in $_old — flight-rules' hooks of those names in $_rel are from before 0.30.0 and do not run a project's own. They do once those copies are updated to this release; flight-rules-doctor.sh prints the command."
        # A name with no file in flight-rules' folder is one git never runs. The pass-
        # throughs are one file, so a copy under the new name runs it.
        [ -z "$_none" ] || echo "   Not run:$_none — flight-rules has no hook of that name for git to run it from. To run one, copy a pass-through under its name, then commit it: cp $(shq "$_rel/post-commit") $(shq "$_rel")/<name>"
        # reference-transaction is not chained (owner, 2026-11-25, D2).
        [ -z "$_rt" ] || echo "   Not run: reference-transaction — flight-rules' own runs no other: it fires several times for every ref a command moves, and chaining it would slow every commit."
    fi
    if inside_repo "$HOOKS_DIR"; then
        git config core.hooksPath "${HOOKS_DIR#"$REPO_ROOT"/}"
    else
        git config core.hooksPath "$HOOKS_DIR"
    fi
fi

# Disable fast-forward merges so pre-merge-commit always fires on merge
git config merge.ff false

# A first install gets flight-rules' template, hooks/conf.example, as the conf where TPL
# finds one and there is no conf: every key is commented out at its default and
# described, and the opt-in rules are listed, so a person sees what can be set where it
# is set (owner, 2026-11-17). Commented out, a default keeps tracking flight-rules' when
# a release changes it. Only on a first install (FIRST_INSTALL, above: no
# pre-merge-commit in the folder it installs into): a conf switches on the open-branch
# limit, so writing one on a clone, an update or a re-run changed a project that had
# chosen none (review, 2026-11-17). Never from a --stale-only run (the daily sync's, or
# one by hand), which can copy in a missing hook; never over a conf.
CONF_TO_WRITE=0
if [ "$STALE_ONLY" -eq 0 ] && [ "$FIRST_INSTALL" -eq 1 ] && ! conf_there && [ -f "$TPL" ]; then
    CONF_TO_WRITE=1
fi

# A first install that stopped after copying the hooks, run again, finds them there and
# is no first install by the test above, so it wrote no conf (0.30.0 code-design check,
# K8). Where this run (not --stale-only) ends with no conf, and the hooks folder in this
# checkout, where the conf is written (not in another checkout of the repository), with
# its pre-merge-commit not yet in git's index (no clone's, and no install already
# committed), the line that writes one is printed; nothing is written
# unasked. Not where they are committed: a project that chose no conf would hear it on
# every install. And only on a run that copied files in (SYNCED: a hook, the chain file,
# install.sh, secret-scan-range.sh) or set core.hooksPath itself: a project that keeps its
# hooks uncommitted (a git-ignored .flight-rules) heard it on every run (review of K8, F5).
CONF_HINT=0
if [ "$STALE_ONLY" -eq 0 ] && [ "$CONF_TO_WRITE" -eq 0 ] \
    && { [ "$SYNCED" -gt 0 ] || [ "$PATH_IS_SET" -eq 0 ]; } \
    && ! conf_there && [ "$HOOKS_HOME" = "$ROOT_P" ] \
    && ! git ls-files --error-unmatch -- ":(top,literal)${HOOKS_PFX}pre-merge-commit" >/dev/null 2>&1; then
    CONF_HINT=1
fi

echo "✅ git hooks installed"
echo "   core.hooksPath = $(git config --local core.hooksPath)"
[ "$CONF_TO_WRITE" -eq 0 ] || write_conf "  "
[ "$STALE_ONLY" -eq 1 ] || [ "$FIRST_INSTALL" -eq 0 ] || dangling_conf "  "
[ -z "$CHAIN_GONE" ] || printf '%s\n' "$CHAIN_GONE"
if [ "$CONF_HINT" -eq 1 ] && [ -f "$TPL" ]; then
    echo "   No .flight-rules/conf, and none written: the hooks were here before this run (a first install that stopped part-way?). To write one, every setting at its default:"
    printf '   bash %s%s --conf\n' "$(shq "$SELF_DIR/install.sh")" "${FROM:+ --from $(shq "$FROM")}"
elif [ "$CONF_HINT" -eq 1 ]; then
    # Where the template was looked for, not "this install.sh": --from's folder is read
    # first, and with none there a plugin's own install.sh was said to have none (D2 of
    # #224, Q3). Where this script has one beside it, its own --conf, without --from,
    # writes it; the placeholder only where neither has one (review of D2, F7).
    echo "   No .flight-rules/conf, and none written: no conf template at $(shq "$TPL")."
    if [ -f "$SELF_TPL" ]; then
        echo "   This install.sh has one beside it. To write the conf from it, every setting at its default:"
        printf '   bash %s --conf\n' "$(shq "$SELF_DIR/install.sh")"
    else
        echo "   The plugin's install.sh writes one: bash <flight-rules>/hooks/git/install.sh --conf"
    fi
fi
echo ""
echo "   $ACTIVE:"
for f in "$HOOKS_DIR"/*; do
    [[ -d "$f" ]] && continue                    # a project's own agent/ scripts are not git hooks
    [[ "$(basename "$f")" == *.* ]] && continue  # skip .sh/.md — git only runs bare hook names
    echo "     $(basename "$f")"
done
if [ "$SYNCED" -gt 0 ]; then
    echo ""
    # New files are not in `git diff`: told to review it, a sync's chain file was left
    # out of a `commit -a`, and every other clone's hooks ran without it (#111 review, V1).
    # From the top whatever the working directory (:(top)), and without the .orig files
    # this run set aside, which nothing runs: the bare folder failed from a subfolder and
    # staged them (fix review run 2, W8). In another checkout of this repository (from the
    # main checkout, a folder in a linked worktree), the `git add` is run there, after a
    # cd: said to commit in "that folder's own repository", it named no checkout (review
    # of 838b445, R8). Outside every checkout there is no `git add`.
    if [ -n "$HOOKS_HOME" ]; then
        echo "   $SYNCED file(s) updated in $HOOKS_DIR${NEW:+, new:$NEW} — commit them all${HOOKS_CD:+ in the checkout that holds them, $HOOKS_HOME}, so every clone gets them (\`git status\` shows the new ones; \`git diff\` does not):"
        # The folder, but for a checkout's top, where `:(top)` staged the whole working
        # tree: there the files this run copied in, by name, which leaves out any .orig
        # (second review of fe2aa94, F2, F4). Each .orig there excluded by name, not by
        # a `*.orig*` beneath the folder's name, which `literal` cannot hold (#226).
        if [ -n "$HOOKS_REL" ]; then
            _spec=$(shq ":(top,literal)$HOOKS_REL")
            if [ -n "$KEPT" ]; then
                for k in "$HOOKS_DIR"/*.orig*; do
                    [ -e "$k" ] || [ -L "$k" ] || continue
                    _spec="$_spec $(shq ":(top,literal,exclude)$HOOKS_REL/${k##*/}")"
                done
            fi
        else
            _spec=""; for h in $TO_COPY; do _spec="$_spec${_spec:+ }$(shq ":(top,literal)$h")"; done
        fi
        printf '   %sgit add -- %s\n' "$HOOKS_CD" "$_spec"
    else
        echo "   $SYNCED file(s) updated in $HOOKS_DIR${NEW:+, new:$NEW} — commit them all in that folder's own repository, so every clone gets them."
    fi
fi
[ "$LEFT" -gt 0 ] && echo "   $LEFT hook(s) left as they were — see above."
exit 0
