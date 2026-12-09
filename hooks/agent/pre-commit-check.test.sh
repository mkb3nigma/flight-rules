#!/usr/bin/env bash
# Tests for pre-commit-check.sh — the branch-policy and secret guard.
#
# The hook is the only thing standing between an agent and a protected branch, so
# it needs to fail loudly rather than silently stop matching. Run: ./pre-commit-check.test.sh
#
# Each case builds a throwaway git repo, feeds the hook a PreToolUse payload, and
# asserts on whether a "deny" decision comes back.

set -uo pipefail
HOOK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pre-commit-check.sh"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../test-lib.sh" || exit 2
# The machine's own git config is not the fixture's: a global core.hooksPath whose hooks
# print ran them in the clones here, and ten cases that read a command's output read
# theirs ("got 'GLOBAL HOOK pre-push ran … ran tip'"; review of fix/tests-ci, F2).
# GIT_CONFIG_SYSTEM as well as NOSYSTEM, as bf394e7 gives the other suites. HOME is
# kept: the ~ and $HOME cases set their own. Every repository here sets its identity.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL=/dev/null
# Assembled at run time so this file never carries a literal key for a scanner to flag.
AKIA=$(printf 'AKIA%s' IOSFODNN7EXAMPLE)

# A repo on $1, with the hook scoped to it via CLAUDE_PROJECT_DIR.
make_repo() {
  local branch="$1" dir
  # Resolve symlinks: on macOS mktemp hands back /var/... while git reports the
  # real /private/var/..., and the hook's project-scoping compares the two.
  dir=$(tmpd)
  git -C "$dir" init -q || die "git init failed in $dir"
  git -C "$dir" config user.email t@t.t
  git -C "$dir" config user.name t
  echo x > "$dir/f.txt"
  git -C "$dir" add -A >/dev/null 2>&1
  git -C "$dir" commit -qm init >/dev/null 2>&1 || die "the init commit failed in $dir"
  git -C "$dir" branch -M "$branch" >/dev/null 2>&1 || die "could not rename the branch to $branch"
  # The branch IS the fixture here: every verdict below depends on which one is checked
  # out. A rename that failed leaves the repo on the default branch and the case tests
  # the wrong policy.
  [ "$(git -C "$dir" branch --show-current)" = "$branch" ] \
    || die "fixture is on $(git -C "$dir" branch --show-current), not $branch"
  printf '%s' "$dir"
}

# What the exit-status guards below do and do not prove. The guard signals a block by
# printing JSON and exiting 0; an allow is silence and exit 0. So a non-zero exit means
# the hook DIED, and is reported as a harness failure rather than counted as an allow.
# Two limits, accepted rather than papered over:
#   - an allow is still the absence of a deny. A hook that exits 0 having decided
#     nothing passes every allow case, and there is no signal that would tell them
#     apart while allow stays silent by contract.
#   - if the guard ever moves to exit-status signalling (non-zero = block), these
#     guards would read a legitimate block as a crash. They are pinned to the current
#     JSON contract deliberately; change both together.
# guard_run <dir> <command> [env…] — the hook's stdout in $GUARD_OUT, its status in $GUARD_RC.
# It runs from <dir>, scoped to <dir>; an env CLAUDE_PROJECT_DIR=… scopes it elsewhere.
guard_run() {
  local d="$1" c="$2"; shift 2
  GUARD_OUT=$(cd "$d" && CLAUDE_PROJECT_DIR="$d" env "$@" bash "$HOOK" \
              <<<"$(jq -n --arg c "$c" '{tool_input:{command:$c}}')" 2>/dev/null); GUARD_RC=$?
}
# verdict <description> <expect deny|allow> [<text the output must hold>…]
verdict() {
  local desc="$1" expect="$2" got t; shift 2
  if [[ $GUARD_RC -ne 0 ]]; then
    FAIL=$((FAIL+1)); printf '  ❌ %s\n     harness: the hook exited %s\n' "$desc" "$GUARD_RC"; return
  fi
  if grep -q '"permissionDecision": *"deny"' <<<"$GUARD_OUT"; then got=deny; else got=allow; fi
  for t in "$@"; do grep -qF -- "$t" <<<"$GUARD_OUT" || got="$got, without \"$t\""; done
  if [[ "$got" == "$expect" ]]; then PASS=$((PASS+1)); printf '  ✅ %s\n' "$desc"
  else FAIL=$((FAIL+1)); printf '  ❌ %s\n     expected %s, got %s\n' "$desc" "$expect" "$got"; fi
}

# check <description> <expect: deny|allow> <branch> <command> [env assignments...]
check() {
  local desc="$1" expect="$2" branch="$3" cmd="$4" dir; shift 4
  dir=$(make_repo "$branch")
  # Run from inside the repo so a command with no `cd`/`-C` resolves there.
  guard_run "$dir" "$cmd" "$@"; verdict "$desc" "$expect"
  rm -rf "$dir"
}

# check_wt <description> <expect> <main-checkout branch> <worktree branch> <command>
# The same assertion, but run from a worktree at .flight-rules/worktrees/x — where the
# workflow says all work happens, and where the branch policy used to switch
# itself off because a worktree's toplevel is never CLAUDE_PROJECT_DIR.
check_wt() {
  local desc="$1" expect="$2" branch="$3" wt_branch="$4" cmd="$5" dir
  dir=$(make_repo "$branch")
  if ! git -C "$dir" worktree add -q "$dir/.flight-rules/worktrees/x" -b "$wt_branch" >/dev/null 2>&1; then
    FAIL=$((FAIL+1)); printf '  ❌ %s\n     harness: worktree add failed — nothing was tested\n' "$desc"
    rm -rf "$dir"; return
  fi
  guard_run "$dir/.flight-rules/worktrees/x" "$cmd" CLAUDE_PROJECT_DIR="$dir"; verdict "$desc" "$expect"
  git -C "$dir" worktree remove --force "$dir/.flight-rules/worktrees/x" >/dev/null 2>&1
  rm -rf "$dir"
}

echo "Protected branch — destructive commands must be blocked:"
check "git rm on dev"                    deny  dev  'git rm .flight-rules/rules/x.md'
check "git rm with -C on dev"            deny  dev  "git -C . rm f.txt"
check "git reset --hard on main"         deny  main 'git reset --hard HEAD~1'
check "git clean -fd on dev"             deny  dev  'git clean -fd'
check "git clean --force on dev"         deny  dev  'git clean --force'
check "git checkout -- . on dev"         deny  dev  'git checkout -- .'
check "git checkout . on dev"            deny  dev  'git checkout .'
check "git restore on staging"          deny  staging 'git restore f.txt'
# Unstaging and untracking touch no file in the tree (mission review H4, 2026-10-29), so
# their plain form is allowed; anything not plainly that is judged as before.
check "restore --staged on dev"          allow dev 'git restore --staged f.txt'
check "restore -S, two paths"            allow dev 'git restore -S a.txt b.txt'
check "restore --staged ."               allow dev 'git restore --staged .'
check "restore --source --staged"        allow dev 'git restore --source=HEAD~1 --staged f.txt'
check "rm --cached on dev"               allow dev 'git rm --cached f.txt'
check "rm -r --cached"                   allow dev 'git rm -r --cached build/'
check "restore --staged --worktree"      deny  dev 'git restore --staged --worktree f.txt'
check "restore --staged --work (prefix)" deny  dev 'git restore --staged --work f'
check "restore -SW"                      deny  dev 'git restore -SW f.txt'
check "restore -s (source: writes the tree)" deny dev 'git restore -s HEAD f.txt'
check "restore --source <rev> --staged"  allow dev 'git restore --source HEAD~1 --staged f.txt'
check "restore -s <rev> -S"              allow dev 'git restore -s HEAD -S f.txt'
check "restore --source --staged (value taken as --staged)" deny dev 'git restore --source --staged f.txt'
check "restore --staged --source (no value)" deny dev 'git restore --staged f.txt --source'
check "restore --source <rev>, no --staged" deny dev 'git restore --source HEAD f.txt'
check "restore --STAGED (not git's)"     deny  dev 'git restore --STAGED f.txt'
check "restore --no-staged"              deny  dev 'git restore --staged --no-staged f'
check "rm --cached --no-cached"          deny  dev 'git rm --cached --no-cached f'
check "rm --end-of-options"              deny  dev 'git rm --cached --end-of-options f'
check "rm -- --cached (a path)"          deny  dev 'git rm -- --cached'
# A quoted option is not a plain path: '--worktree' would pass as one, and git reads it.
check "restore --staged, --worktree quoted" deny dev "git restore --staged f.txt '--worktree'"
check "rm, --cached in a comment"        deny  dev 'git rm b # --cached'
check "rm --cached, a rm in backticks"   deny  dev 'git rm --cached a `git rm b`'
check "rm --cached, a glob"              deny  dev 'git rm --cached *.log'
check "plain restore, --staged elsewhere" deny dev 'git restore f.txt && echo --staged'
check "rm --cached then plain rm"        deny  dev 'git rm --cached a && git rm b'
check "rm --cached under a git prefix"   allow dev 'git --no-pager rm --cached f'   # normalised to the plain form
check "rm under a git prefix"            deny  dev 'git --no-pager rm f'
check "git commit on dev (regression)"   deny  dev  'git commit -m "test: x"'

echo "Shell metacharacters must not smuggle a destructive command past the guard:"
# Regression: the first version enumerated separators (space ; & |) and so missed "("
# entirely — a subshell or command substitution was allowed on a protected branch.
# Found in the wild: a verification command of the form `echo x && (git rm ...)` ran
# unblocked on dev. The subshell, pipe and `&&` shapes are crossed with every core in
# "Shape coverage" below, where `$( … )` and the brace group were trimmed as asserting
# what the subshell does; the backtick is crossed with none, so it has its own case.
check "backtick substitution"            deny  dev 'out=`git rm f.txt`'
# ...without matching words that merely contain the letters "git"
check "mygit is not git"                 allow dev 'mygit rm f.txt'
check "legit is not git"                 allow dev 'legit rm f.txt'
check "git-foo is not git rm"            allow dev 'git-foo rm f.txt'

echo "Protected branch — safe commands must pass:"
check "git clean -n (dry run)"           allow dev  'git clean -n'
check "git status"                       allow dev  'git status --short'
check "git checkout <branch>"            allow dev  'git checkout main'
check "git log"                          allow dev  'git log --oneline -5'
check "unrelated rm"                     allow dev  'rm -rf /tmp/scratch'
check "npm command mentioning git"       allow dev  'npm run git-info'

echo "Feature branch — the same commands are fine:"
check "git rm on a feature branch"       allow feature/x 'git rm f.txt'
check "git reset --hard on feature"      allow feature/x 'git reset --hard HEAD'
check "git commit on feature"            allow feature/x 'git commit -m "test: x"'

echo "Default protected set covers the common conventions:"
check "master"                           deny  master      'git rm f'
check "develop (git-flow)"               deny  develop     'git rm f'
check "development"                      deny  development 'git rm f'
check "staging"                          deny  staging     'git rm f'
check "qa"                               deny  qa          'git rm f'
check "QA (case-insensitive)"            deny  QA          'git rm f'
check "Main (case-insensitive)"          deny  Main        'git rm f'
check "uat"                              deny  uat         'git rm f'
check "production"                       deny  production  'git rm f'
check "release (bare)"                   deny  release     'git rm f'
check "release/1.0 (train)"              deny  release/1.0 'git rm f'

echo "Default set does NOT over-reach:"
check "hotfix/x is a working branch"     allow hotfix/x     'git rm f'
check "feature/release-notes"            allow feature/release-notes 'git rm f'
check "releases-page (not a release)"    allow releases-page 'git rm f'
check "devtools (not dev)"               allow devtools     'git rm f'

echo "Configurable protected set:"
check "custom: release/1.0 protected"    deny  release/1.0 'git rm f.txt' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(main|release/.*)$'
check "custom: dev no longer protected"  allow dev  'git rm f.txt' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(main|release/.*)$'
# Pins the documented footgun: the variable REPLACES the defaults, so a narrow
# custom value leaves previously-protected branches open. If this ever starts
# failing, the override became additive and the README is wrong.
check "custom REPLACES, not extends"     allow main 'git rm f.txt' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^integration$'
check "custom: worktree dir in message"  deny  main 'git rm f.txt' \
      FLIGHT_RULES_WORKTREE_DIR='.worktrees'
# A pattern bash cannot compile protected nothing: =~ returned 2, read as no match, and
# a commit landed on the branch the typo meant to name (#103). Every branch is
# protected until it is fixed; a valid pattern still lets a branch it does not name be.
check "broken pattern: the branch it names"   deny  trunk     'git commit -m test:x' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk'
check "broken pattern: any other branch too"  deny  feature/x 'git commit -m test:x' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk'
check "broken pattern: a destructive command" deny  feature/x 'git reset --hard HEAD~1' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk'
check "valid pattern: a branch it does not name" allow feature/x 'git commit -m test:x' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk)$'
# The broken pattern in the conf, and a command run against it: <desc> <branch>
# <command> <verdict> <text the output must hold> <text it must not> [env…].
broken_conf() {
  local desc="$1" branch="$2" cmd="$3" want="$4" has="$5" hasnt="$6" D OUT RC got; shift 6
  D=$(make_repo "$branch"); mkdir -p "$D/.flight-rules"; printf 'PROTECTED_BRANCHES=^(trunk\n' > "$D/.flight-rules/conf"
  OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" env "$@" bash "$HOOK" \
        <<<"$(jq -n --arg c "$cmd" '{tool_input:{command:$c}}')" 2>/dev/null); RC=$?
  if grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then got=deny; else got=allow; fi
  if [[ $RC -eq 0 && "$got" == "$want" ]] && { [[ -z "$has" ]] || grep -qF -- "$has" <<<"$OUT"; } \
     && { [[ -z "$hasnt" ]] || ! grep -qF -- "$hasnt" <<<"$OUT"; }; then
    PASS=$((PASS+1)); printf '  ✅ %s\n' "$desc"
  else
    FAIL=$((FAIL+1)); printf '  ❌ %s (rc=%s, %s)\n%s\n' "$desc" "$RC" "$got" "$OUT"
  fi
  rm -rf "$D"
}
broken_conf "broken pattern in the conf: denied, naming the pattern" feature/x 'git commit -m test:x' \
  deny 'PROTECTED_BRANCHES (^(trunk) is not a pattern bash can read, so every branch, \"feature/x\" included,' ''
# Off in the env wins over a broken conf. The case it replaces set off with no broken
# pattern anywhere, so it pinned nothing about the two together (group A fix review, F4).
broken_conf "broken pattern in the conf, off in the env: allowed" trunk 'git commit -m test:x' \
  allow '' '' FLIGHT_RULES_PROTECTED_BRANCHES=off
# A branch create on feature/x is refused only because the broken pattern matches every
# branch — a valid one would allow it — so the pattern's block names the cause. The
# worktree block offered `off` and never named the pattern (group A fix review, F3;
# round 3, V1).
broken_conf "broken pattern, checkout -b: denied, naming the pattern" feature/x 'git checkout -b feature/y' \
  deny 'PROTECTED_BRANCHES (^(trunk) is not a pattern bash can read' 'PROTECTED_BRANCHES=off'
# A mirror push is refused under any pattern, so it keeps its own block: the pattern's
# said fixing it would let it through (group A fix review round 2, F7).
broken_conf "broken pattern, mirror push: the protected-branch block" feature/x 'git push --mirror origin' \
  deny 'protected branch \"every branch (--mirror)\"' 'is not a pattern bash can read'
# bash 5.3 prints its own warning for a pattern that does not compile; the hook keeps it
# off stderr and says it in its own words (Ubuntu 26.04 CI, 0.29.0). Both patterns read
# by the guard, each paired with the deny over the same run.
for kv in PROTECTED_BRANCHES='^(trunk' PR_ONLY_BRANCHES='^(main'; do
  D=$(make_repo feature/x); mkdir -p "$D/.flight-rules"; printf '%s\n' "$kv" > "$D/.flight-rules/conf"
  ERR=$( { cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
        <<<'{"tool_input":{"command":"git branch -D main"}}' >"$D.out"; } 2>&1); RC=$?
  if [[ $RC -eq 0 ]] && grep -q '"permissionDecision": *"deny"' "$D.out" && ! grep -q 'invalid regular expression' <<<"$ERR"; then
    PASS=$((PASS+1)); printf '  ✅ %s: denied, with no warning of bash'"'"'s own on stderr\n' "${kv%%=*}"
  else
    FAIL=$((FAIL+1)); printf '  ❌ %s: rc=%s, stderr: %s\n' "${kv%%=*}" "$RC" "$ERR"
  fi
  rm -rf "$D" "$D.out"
done
D=$(make_repo main)
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" FLIGHT_RULES_WORKTREE_DIR='.worktrees' \
      bash "$HOOK" <<<'{"tool_input":{"command":"git rm f.txt"}}' 2>/dev/null)
if grep -q 'git worktree add .worktrees/' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ custom worktree dir appears in the suggested command\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ custom worktree dir missing from the block message\n'
fi
rm -rf "$D"

echo "Config file (.flight-rules/conf) — the tool-agnostic home:"
# conf_check <desc> <expect> <branch> <command> <conf-contents>
conf_check() {
  local desc="$1" expect="$2" branch="$3" cmd="$4" conf="$5" dir
  dir=$(make_repo "$branch")
  mkdir -p "$dir/.flight-rules"; printf '%s\n' "$conf" > "$dir/.flight-rules/conf"
  guard_run "$dir" "$cmd"; verdict "$desc" "$expect"
  rm -rf "$dir"
}

# An inline comment on a value is ordinary config-file writing, not evasion. Until
# 2026-09-11 the three `(.*)` parsers kept it, so the value became a regex that matches
# nothing and the layer reading it silently stopped enforcing — while flight-rules-doctor.sh, which
# DOES strip comments, printed ✅ for the same line. Four parsers, three behaviours.
conf_check "trailing comment on the value"   deny  main 'git rm f' \
      'PROTECTED_BRANCHES=^main$   # trunk-based, no dev'
conf_check "comment with a single space"     deny  main 'git rm f' \
      'PROTECTED_BRANCHES=^main$ # why'
conf_check "comment after a quoted value"    deny  main 'git rm f' \
      'PROTECTED_BRANCHES="^main$"  # quoted and commented'
conf_check "comment on a custom set"         deny  integration 'git rm f' \
      'PROTECTED_BRANCHES=^integration$  # our trunk'
conf_check "…and that set still excludes others" allow main 'git rm f' \
      'PROTECTED_BRANCHES=^integration$  # our trunk'
# A `#` that is NOT preceded by whitespace belongs to the value.
conf_check "hash inside the value is kept"   deny  'feature#1' 'git rm f' \
      'PROTECTED_BRANCHES=^feature#1$'
conf_check "off with a trailing comment"     allow main 'git rm f' \
      'PROTECTED_BRANCHES=off   # this project works on main'

conf_check "conf protects a custom branch"  deny  integration 'git rm f' \
  'PROTECTED_BRANCHES=^integration$'
conf_check "conf narrows: dev now allowed"  allow dev 'git rm f' \
  'PROTECTED_BRANCHES=^integration$'
conf_check "comments and blanks ignored"    deny  integration 'git rm f' \
  '# flight-rules config

PROTECTED_BRANCHES=^integration$'
conf_check "quoted value is unwrapped"      deny  integration 'git rm f' \
  'PROTECTED_BRANCHES="^integration$"'
conf_check "spaces around = tolerated"      deny  integration 'git rm f' \
  'PROTECTED_BRANCHES = ^integration$'
conf_check "absent key falls back to default" deny main 'git rm f' \
  'WORKTREE_DIR=.worktrees'
# The conf file is parsed, never sourced. If someone "simplifies" read_conf to
# `source`, this repo-supplied command would run and create the marker file.
# Expect ALLOW: read as data, the value is the literal string "$(touch ...)^main$",
# which is a regex that simply does not match the branch "main". That inertness is
# the point — the real assertion is the marker check below.
MARKER=$(tmpd)/pwned
conf_check "substitution in conf stays inert" allow main 'git rm f' \
  "PROTECTED_BRANCHES=\$(touch $MARKER)^main\$"
if [[ -e "$MARKER" ]]; then
  FAIL=$((FAIL+1)); printf '  ❌ conf file was EXECUTED — read_conf must not source\n'
else
  PASS=$((PASS+1)); printf '  ✅ no code execution from conf file\n'
fi

echo "Escape hatch — the plugin now activates this guard, so opting out must work:"
check "off: commit on main allowed"      allow main 'git commit -m test:x' \
      FLIGHT_RULES_PROTECTED_BRANCHES=off
check "off: git rm on main allowed"      allow main 'git rm f.txt' \
      FLIGHT_RULES_PROTECTED_BRANCHES=off
check "none: synonym for off"            allow main 'git rm f.txt' \
      FLIGHT_RULES_PROTECTED_BRANCHES=none
conf_check "off via the conf file"       allow main 'git rm f' 'PROTECTED_BRANCHES=off'
# Read as a regex, `off` or `none` matches no branch above, so those cases also pass on a
# hook that ignores the opt-out; a mirror push, refused under any pattern, does not.
check "off: a mirror push is the project's"  allow feature/x 'git push --mirror origin' \
      FLIGHT_RULES_PROTECTED_BRANCHES=off
check "none: likewise"                   allow feature/x 'git push --mirror origin' \
      FLIGHT_RULES_PROTECTED_BRANCHES=none
# Opting out of the branch policy must NOT disable the secret scan — leaking a key
# is not a workflow preference.
D=$(make_repo main)
printf 'AWS_KEY = "%s"\n' "$AKIA" > "$D/leak.py"
git -C "$D" add leak.py >/dev/null 2>&1
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" FLIGHT_RULES_PROTECTED_BRANCHES=off \
      bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
if grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ secret scan still fires when the guard is off\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ secret scan was disabled by PROTECTED_BRANCHES=off\n'
fi
rm -rf "$D"
# The block message must name the opt-out, or a project that never wanted the
# worktree workflow has no way to discover it short of reading hooks/README.md.
D=$(make_repo main)
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" \
      bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
if grep -q 'PROTECTED_BRANCHES=off' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ block message names PROTECTED_BRANCHES=off\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ block message does not name PROTECTED_BRANCHES=off\n'
fi
rm -rf "$D"

echo "Precedence — environment beats the conf file:"
D=$(make_repo dev)
mkdir -p "$D/.flight-rules"; echo 'PROTECTED_BRANCHES=^nothing$' > "$D/.flight-rules/conf"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' \
      bash "$HOOK" <<<'{"tool_input":{"command":"git rm f"}}' 2>/dev/null)
if grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ env overrides conf\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ env did not override conf\n'
fi
rm -rf "$D"

echo "Global git options must not hide the verb from the guard:"
# Regression: the commit check was a substring match for "git commit", so anything
# between `git` and `commit` — `-C <dir>`, `-c key=val` — bypassed the branch policy.
check "git -C <dir> commit"              deny  main 'git -C . commit -m test:x'
check "git -c key=val commit"            deny  main 'git -c user.name=t commit -m test:x'
check "git -C <dir> -c key=val commit"   deny  main 'git -C . -c user.name=t commit -m test:x'
check "git -c … commit on feature"       allow feature/x 'git -c user.name=t commit -m test:x'

echo "Force-push to a protected branch is blocked, wherever you stand:"
check "push --force origin main (from feature)" deny  feature/x 'git push --force origin main'
check "push -f origin main (from feature)"      deny  feature/x 'git push -f origin main'
check "push --force-with-lease origin main"     deny  feature/x 'git push --force-with-lease origin main'
check "push +feature:main refspec"              deny  feature/x 'git push origin +feature/x:main'
check "push -f with no refspec, on main"        deny  main      'git push -f'
check "push -f origin, on main"                 deny  main      'git push -f origin'
check "push --force to a feature branch"        allow feature/x 'git push --force origin feature/x'
check "plain push of main is not a force-push"  allow feature/x 'git push origin main'
check "push -u (not a force flag)"              allow feature/x 'git push -u origin feature/x'
check "push -f to a deploy remote named production" allow feature/x 'git push -f production'
check "push -f production feature/x"            allow feature/x 'git push -f production feature/x'

echo "Target directory — the last cd wins, and quotes are tolerated:"
# Regression: only the FIRST `cd` was honoured, so `cd /tmp && cd <repo> && git rm`
# judged /tmp. Since #61 a relative `cd` chains onto the one before it, which is what
# the shell does — so the case names the repo absolutely instead of as `cd .`.
D=$(make_repo main)
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<"$(jq -n --arg c "cd /tmp && cd $D && git rm f.txt" '{tool_input:{command:$c}}')" 2>/dev/null); RC=$?
if [[ $RC -ne 0 ]]; then FAIL=$((FAIL+1)); printf '  ❌ harness: the hook exited %s on the last-cd case\n' "$RC"
elif grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then PASS=$((PASS+1)); printf '  ✅ last cd wins\n'
else FAIL=$((FAIL+1)); printf '  ❌ last cd wins — expected deny, got allow\n'; fi
rm -rf "$D"
check "a relative cd chains onto the cd before it" allow main 'cd /tmp && cd . && git rm f.txt'
check "double-quoted cd path"            deny  main 'cd "." && git rm f.txt'
check "single-quoted cd path"            deny  main "cd '.' && git rm f.txt"

echo "Secret scan — staged content on a feature branch:"
# secret_check <desc> <expect> <file path> <content>
secret_check() {
  local desc="$1" expect="$2" path="$3" content="$4" dir
  dir=$(make_repo feature/x)
  mkdir -p "$dir/$(dirname "$path")"
  printf '%s\n' "$content" > "$dir/$path"
  if ! git -C "$dir" add "$path" >/dev/null 2>&1; then
    FAIL=$((FAIL+1)); printf '  ❌ %s\n     harness: git add failed — nothing was staged to scan\n' "$desc"
    rm -rf "$dir"; return
  fi
  guard_run "$dir" "git commit -m test:x"; verdict "$desc" "$expect"
  rm -rf "$dir"
}
# Regression: every pattern was anchored `^\+[^+].*`, demanding a character between
# the diff's "+" and the secret — a column-zero assignment was never matched.
secret_check "password at column zero"        deny  src/config.py 'password = "hunter2hunter2"'
secret_check "AWS key at column zero"         deny  src/config.py "$AKIA"
secret_check "indented password (control)"    deny  src/config.py '    password = "hunter2hunter2"'
secret_check "PASSWORD (case-insensitive)"    deny  src/config.py 'PASSWORD = "hunter2hunter2"'
secret_check "API_KEY"                        deny  src/config.py 'API_KEY = "abcdefghijklmnop"'
secret_check "token"                          deny  src/config.py 'token = "abcdefghijklmnop"'
secret_check "client_secret"                  deny  src/config.py 'client_secret = "abcdefghijklmnop"' # flight-rules: allow — a fixture the guard must deny
secret_check "YAML password:"                 deny  config.yml   'password: "hunter2hunter2"'
secret_check "JSON \"password\":"             deny  config.json  '{"password": "hunter2hunter2"}'
secret_check "sk-ant-… key"                   deny  src/a.py 'k = "sk-ant-api03-Abc123Abc123Abc123Abc123Abc123Abc123-AA"'
secret_check "sk-proj-… key"                  deny  src/a.py 'k = "sk-proj-Abc123Abc123Abc123Abc123Abc123Abc123"'
secret_check "legacy sk-… key"                deny  src/a.py 'k = "sk-Abc123Abc123Abc123Abc123Abc123Abc123Abc123Abc12"'
secret_check "GitHub ghp_ token"              deny  src/a.py 'k = "ghp_Abc123Abc123Abc123Abc123Abc123Abc123"'
secret_check "GitHub fine-grained PAT"        deny  src/a.py 'k = "github_pat_11ABCDEFG0abcdefghijklmnopqrstuvwxyz"'
secret_check "Slack xoxb token"               deny  src/a.py 'k = "xoxb-123456789012-abcdefghijkl"'
secret_check "Google AIza key"                deny  src/a.py 'k = "AIzaSyAbc123Abc123Abc123Abc123Abc123Abc12"'
secret_check "OPENSSH private key"            deny  id_ed25519 '-----BEGIN OPENSSH PRIVATE KEY-----'
secret_check "EC private key"                 deny  key.pem    '-----BEGIN EC PRIVATE KEY-----'
secret_check "RSA private key (control)"      deny  key.pem    '-----BEGIN RSA PRIVATE KEY-----'
secret_check ".env staged"                    deny  .env       'X=1'
secret_check ".env.example is fine"           allow .env.example 'X='
secret_check "placeholder <your-password>"    allow src/config.py 'password = "<your-password-here>"'
secret_check "placeholder REDACTED"           allow src/config.py 'password = "REDACTED_VALUE"'
secret_check "env-var reference"              allow src/config.py 'password = "${DB_PASSWORD}"'
secret_check "short literal"                  allow src/config.py 'password = "short"'
secret_check "ordinary source"                allow src/app.py 'x = compute(y)'
# Test fixtures may hold literal passwords — every common naming convention.
secret_check "tests/ dir excluded"            allow tests/test_a.py 'password = "hunter2hunter2"'
secret_check "__tests__/ dir excluded"        allow src/__tests__/a.ts 'password = "hunter2hunter2"'
secret_check "test_*.py excluded"             allow test_auth.py 'password = "hunter2hunter2"'
secret_check "*_test.go excluded"             allow auth_test.go 'password = "hunter2hunter2"'
secret_check "*.test.ts excluded"             allow src/auth.test.ts 'password = "hunter2hunter2"'
secret_check "*.spec.js excluded"             allow src/auth.spec.js 'password = "hunter2hunter2"'
secret_check "conftest.py excluded"           allow conftest.py 'password = "hunter2hunter2"'
# …but a provider key is a leak wherever it sits.
secret_check "AWS key in a test file"         deny  tests/test_a.py "$AKIA"
# Post-merge review: names git quotes, documented .env templates, prose files, the
# allow trailer, and the extra placeholder words.
secret_check "non-ASCII filename is scanned"  deny  'src/cönfig.py' 'password = "hunter2hunter2"'
secret_check "filename with spaces scanned"   deny  'src/my config.py' 'password = "hunter2hunter2"'
secret_check ".env.sample is a template"      allow .env.sample   'DB_PASSWORD='
secret_check ".env.template is a template"    allow .env.template 'DB_PASSWORD='
secret_check ".env.dist is a template"        allow .env.dist     'DB_PASSWORD='
secret_check "docs/.env.md is a docs page"    allow docs/.env.md  '# The .env file'
secret_check ".env.local is still a leak"     deny  .env.local    'DB_PASSWORD=hunter2'
secret_check "docs prose example"             allow docs/setup.md 'secret = "your-secret-here-please"'
secret_check "locale string"                  allow locales/en.json '{"password": "Password must be 8 characters"}'
secret_check "README example"                 allow README.md 'api_key = "abcdefghijklmnop"'
secret_check "placeholder your-…"             allow src/config.py 'password = "your-password-goes"'
secret_check "placeholder …-here"             allow src/config.py 'password = "put-real-value-here"'
secret_check "flight-rules: allow trailer"    allow src/config.py 'password = "hunter2hunter2"  # flight-rules: allow'
secret_check "provider key in docs still caught" deny docs/setup.md "key: $AKIA"
secret_check "provider key in locale still caught" deny locales/en.json '{"k": "sk-ant-api03-Abc123Abc123Abc123Abc123Abc123Abc123"}'
# An added line whose own text begins "++ " is "+++ …" in the diff — a file header's
# shape, which the line filter dropped, so no pattern saw it (#77). Each of the six;
# the password literal is a control — its check already tracked the header.
secret_check "++ line: AWS key"               deny  src/a.py "++ $AKIA"
secret_check "++ line: sk-… key"              deny  src/a.py "++ $(printf 'sk-%s' ant-api03-Abc123Abc123Abc123Abc123Abc123Abc123-AA)"
secret_check "++ line: GitHub token"          deny  src/a.py "++ $(printf 'ghp_%s' Abc123Abc123Abc123Abc123Abc123Abc123)"
secret_check "++ line: Slack token"           deny  src/a.py "++ $(printf 'xox%s' b-123456789012-abcdefghijkl)"
secret_check "++ line: Google key"            deny  src/a.py "++ $(printf 'AIza%s' SyAbc123Abc123Abc123Abc123Abc123Abc12)"
secret_check "++ line: private key"           deny  key.pem  "++ $(printf -- '-----BEGIN %s PRIVATE KEY-----' RSA)"
secret_check "++ line: password literal"      deny  src/a.py "++ $(printf 'pass%s = "%s"' word hunter2hunter2)"

echo "The repo's own diff settings do not hide a staged key, and a .env leaving is not one entering:"
# scan_case <desc> <expect> <setup> [<command>] — <setup> runs in the fixture repo before
# the commit is judged, and must leave something staged; a setup that fails aborts the
# run. <command> is what the agent runs, `git commit -m test:x` by default.
# The first five were allowed until the scan read the diff with --no-color, --no-ext-diff,
# --no-textconv and --text: color.ui=always prefixed every added line with an escape
# code, so no pattern anchored on "+" matched (probed 2026-10-05 on dev at adbabc5).
scan_case() {
  local desc="$1" expect="$2" setup="$3" cmd="${4:-git commit -m test:x}" dir
  dir=$(make_repo feature/x)
  (cd "$dir" && eval "$setup") >/dev/null 2>&1 || die "setup failed for: $desc"
  [ -n "$(git -C "$dir" diff --cached --name-only)" ] || die "setup staged nothing for: $desc"
  guard_run "$dir" "$cmd"; verdict "$desc" "$expect"
  rm -rf "$dir"
}
STAGE_KEY='printf "%s\n" "$AKIA" > k.txt && git add k.txt'
scan_case "color.ui=always"                  deny "git config color.ui always && $STAGE_KEY"
scan_case "color.diff=always"                deny "git config color.diff always && $STAGE_KEY"
scan_case "diff.external that prints nothing" deny "git config diff.external true && $STAGE_KEY"
scan_case "-diff attribute (binary)"         deny "echo '*.txt -diff' > .gitattributes && $STAGE_KEY"
scan_case "textconv that redacts"            deny "echo '*.txt diff=r' > .gitattributes && git config diff.r.textconv 'sed s/AKIA/XXXX/' && $STAGE_KEY"
# diff.relative cut the diff to the directory the commit ran from, so a key staged at the
# root passed a commit made from a subdirectory (/dg, 2026-10-05).
scan_case "diff.relative, commit from a subdirectory" deny "mkdir sub && echo s > sub/s && git config diff.relative true && $STAGE_KEY" 'cd sub && git commit -m test:x'
# The credential check passed root-relative names back as cwd-relative pathspecs, so from
# a subdirectory nothing matched and it never ran — with no config at all.
scan_case "a password at the root, commit from a subdirectory" deny "mkdir -p sub src && echo s > sub/s && printf 'password = \"hunter2hunter2\"\n' > src/config.py && git add src/config.py" 'cd sub && git commit -m test:x'
# A `-diff` attribute makes a large TEXT file look binary to git; the 1 MB limit is for
# real binaries only, so a lockfile marked -diff is still read.
scan_case "a key in a 2 MB text file marked -diff" deny "echo '*.lock -diff' > .gitattributes && for i in \$(seq 1 40000); do echo 'line of a large generated lockfile entry'; done > big.lock && printf '%s\\n' \"\$AKIA\" >> big.lock && git add .gitattributes big.lock"
# The credential check left binaries out; which files were binary was git's call, so a
# `-diff` or `binary` attribute on source files hid them from it (security review,
# 2026-10-12), then the content's — and one planted NUL did the same (#76). Nothing a
# file contains exempts it now; the exemptions are by name only.
scan_case "a password in source marked -diff" deny "mkdir -p src && echo '*.py -diff' > .gitattributes && printf 'password = \"hunter2hunter2\"\n' > src/config.py && git add .gitattributes src/config.py"
scan_case "a password in source marked binary" deny "mkdir -p src && echo '*.py binary' > .gitattributes && printf 'password = \"hunter2hunter2\"\n' > src/config.py && git add .gitattributes src/config.py"
scan_case "a password-shaped string in a real binary is reported too" deny "mkdir -p src && printf '\000\001password = \"hunter2hunter2\"\n' > src/blob.dat && git add src/blob.dat"
scan_case "a key inside a small binary"      deny "printf '\\000\\001%s\\000\\n' \"\$AKIA\" > k.dat && git add k.dat"
# The key's position crossed with a payload past 64 KB: the git hook committed a key with
# more than 64 KB of added text after it (/dg, 2026-10-08), and every large case here put
# the key last. A binary over 1 MB is not read by the guard, by design; the git hook is.
FILL="awk 'BEGIN { for (i = 0; i < 30000; i++) print \"line of a large generated lockfile entry\" }'"
scan_case "a key first in 1.2 MB of text"   deny "{ printf '%s\\n' \"\$AKIA\"; $FILL; } > big.txt && git add big.txt"
scan_case "a key mid-way in 1.2 MB of text" deny "{ $FILL; printf '%s\\n' \"\$AKIA\"; $FILL; } > big.txt && git add big.txt"
scan_case "a key last in 1.2 MB of text"    deny "{ $FILL; printf '%s\\n' \"\$AKIA\"; } > big.txt && git add big.txt"
scan_case "a key first in 2 MB marked -diff" deny "echo '*.lock -diff' > .gitattributes && { printf '%s\\n' \"\$AKIA\"; $FILL; $FILL; } > big.lock && git add .gitattributes big.lock"
scan_case "a key first in a 900 KB binary"  deny "{ printf '%s\\n' \"\$AKIA\"; head -c 921600 /dev/urandom; } > k.dat && git add k.dat"
# The credential-literal check reads its own diff of the non-test files; that one too.
scan_case "diff.external hiding a password"  deny "mkdir -p src && git config diff.external true && printf 'password = \"hunter2hunter2\"\n' > src/config.py && git add src/config.py"
# --text hands the scan a binary file's raw bytes. Under a UTF-8 locale macOS grep skips a
# line holding an invalid byte (Codex, /dg), and tr stops at the first one — "Illegal
# byte sequence" — so nothing after it was scanned at all.
LC_ALL=$(utf8_locale) scan_case "a key after an invalid byte, UTF-8 locale" deny "echo '*.bin -diff' > .gitattributes && printf '\377\n%s\377\n' \"\$AKIA\" > k.bin && git add k.bin"
# Removing a .env is the one change let through, as in the git pre-commit hook: deleting
# or untracking it is how a leak is cleaned up, and was refused because the name list
# carried no --diff-filter. Editing one already tracked is still refused (owner's call,
# 2026-10-05): a password typed into it has no quotes for the literal check to catch.
TRACK_ENV='printf "X=1\n" > .env && git add .env && git commit -qm env'
scan_case "git rm of a tracked .env"         allow "$TRACK_ENV && git rm -q .env"
scan_case "untracking a .env (rm --cached)"  allow "$TRACK_ENV && git rm -q --cached .env"
scan_case "editing a tracked .env"           deny  "$TRACK_ENV && printf 'DB_PASSWORD=hunter2\n' >> .env && git add .env"
scan_case "renaming a .env away"             deny  "$TRACK_ENV && git mv .env config.txt"
scan_case "renaming a .env away, renames off" deny "$TRACK_ENV && git config diff.renames false && git mv .env config.txt"
scan_case "renaming a .env to a template"    deny  "$TRACK_ENV && git mv .env .env.example"
scan_case "…but a key written into it"       deny  "$TRACK_ENV && printf '%s\n' \"\$AKIA\" >> .env && git add .env"
scan_case "a .env renamed in"                deny  "printf 'X=1\n' > .env.example && git add .env.example && git commit -qm e && git mv .env.example .env"

echo "Concluding a merge, the scan reads the resolution, as the git pre-commit hook does (#101):"
# Against HEAD, the guard scanned every incoming commit, so it refused the commit #100's
# box prints to conclude a merge whose incoming key had been reviewed, while git's hook
# let it through (0.27.0 release review). MERGE_FROM: a conflicted merge of `other`,
# which carries a key, stopped and staged with the resolution of f.txt given after it.
MERGE_FROM='git checkout -qb other && printf "%s\n" "$AKIA" > k.txt && echo other > f.txt && git add . && git commit -qm other && git checkout -q feature/x && echo mine > f.txt && git commit -qam mine && { git merge other >/dev/null 2>&1; [ -f .git/MERGE_HEAD ]; } &&'
scan_case "a key on the incoming side is not the resolution's"   allow "$MERGE_FROM echo resolved > f.txt && git add f.txt"
scan_case "…a key written into the resolution is refused"         deny  "$MERGE_FROM printf 'resolved %s\n' \"\$AKIA\" > f.txt && git add f.txt"
scan_case "…with no AUTO_MERGE, merge-tree works the merge out"   allow "$MERGE_FROM echo resolved > f.txt && git add f.txt && rm -f .git/AUTO_MERGE"
scan_case "…and the resolution's key is still refused there"      deny  "$MERGE_FROM printf 'resolved %s\n' \"\$AKIA\" > f.txt && git add f.txt && rm -f .git/AUTO_MERGE"
scan_case "…an octopus with no AUTO_MERGE is read in full"        deny  "$MERGE_FROM echo resolved > f.txt && git add f.txt && rm -f .git/AUTO_MERGE && git rev-parse HEAD^ >> .git/MERGE_HEAD"
scan_case "…a tag named AUTO_MERGE is not git's merge"            deny  "$MERGE_FROM printf 'resolved %s\n' \"\$AKIA\" > f.txt && git add f.txt && rm -f .git/AUTO_MERGE && git tag AUTO_MERGE \"\$(git write-tree)\""
scan_case "a leftover MERGE_HEAD naming HEAD is an ordinary commit" deny "git rev-parse HEAD > .git/MERGE_HEAD && $STAGE_KEY"
# Unstaging a file mid-merge commits HEAD's copy and drops the incoming change, so the
# refusal must not say to; outside a merge it still does.
MD=$(make_repo feature/x)
(cd "$MD" && eval "$MERGE_FROM printf 'resolved %s\n' \"\$AKIA\" > f.txt && git add f.txt") >/dev/null 2>&1 || die "could not build the merge in $MD"
OUT=$(cd "$MD" && CLAUDE_PROJECT_DIR="$MD" bash "$HOOK" <<<'{"tool_input":{"command":"git commit --no-edit"}}' 2>/dev/null)
say "$(grep -c 'do not unstage' <<<"$OUT")" 1 "mid-merge, the refusal says not to unstage"
say "$(grep -c 'unstage and re-check' <<<"$OUT")" 0 "…and drops the advice to"
rm -rf "$MD"; MD=$(make_repo feature/x)
(cd "$MD" && eval "$STAGE_KEY") >/dev/null 2>&1 || die "could not stage a key in $MD"
OUT=$(cd "$MD" && CLAUDE_PROJECT_DIR="$MD" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(grep -c 'unstage and re-check' <<<"$OUT")" 1 "outside a merge, it still says to unstage"
rm -rf "$MD"; MD=$(make_repo feature/x)
(cd "$MD" && eval "git rev-parse HEAD > .git/MERGE_HEAD && $STAGE_KEY") >/dev/null 2>&1 || die "could not leave a MERGE_HEAD in $MD"
OUT=$(cd "$MD" && CLAUDE_PROJECT_DIR="$MD" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(grep -c 'unstage and re-check' <<<"$OUT")" 1 "a leftover MERGE_HEAD naming HEAD: the ordinary advice, not the merge's"
rm -rf "$MD"

echo "More ways to rewrite or discard a protected branch (post-merge review):"
check "checkout <rev> -- <path>"          deny  main 'git checkout HEAD -- f.txt'
check "checkout <branch> -- <path>"       deny  main 'git checkout other -- f.txt'
check "switch --discard-changes"          deny  main 'git switch --discard-changes main'
check "switch -f"                         deny  main 'git switch -f main'
check "reset --merge"                     deny  main 'git reset --merge'
check "rebase onto a feature"             deny  main 'git rebase feature/x'
check "rebase -i"                         deny  main 'git rebase -i HEAD~3'
# A stash belongs to the repository, not to the branch you stand on: on main a drop is no
# riskier than anywhere else, so it is the person's, as on every branch (#118).
check "stash drop / clear are the person's" allow main 'git stash drop && git stash clear'
check "rebase --abort is the way out"     allow main 'git rebase --abort'
check "rebase --continue"                 allow main 'git rebase --continue'
check "stash list / push are fine"        allow main 'git stash list && git stash push -m wip'
check "switch to a branch"                allow main 'git switch feature/x'
check "rebase on a feature branch"        allow feature/x 'git rebase main'

echo "Workflow rule 6 — branches are created as worktrees, on any branch:"
# `checkout -b` on main, bare and after `cd .`, is in "Shape coverage" below.
# Narrowed 2026-09-14: rule 6 guards the MAIN checkout against feature work landing in
# it, which is a protected-branch condition. It was nominally universal but not actually
# enforced — a `git commit` in the same command elected `commit` and branch creation was
# never judged. Made consistent, universal cost 7 of 405 real commands; narrowed instead.
check "checkout -b on a feature branch"   allow feature/x 'git checkout -b feature/y'
check "…and still denied on a protected branch when a commit shares the command" \
                                          deny  main      'git commit -m test:x && git checkout -b feature/y'
check "checkout -B"                       deny  main      'git checkout -B feature/y'
check "checkout -q -b (option before)"    deny  main      'git checkout -q -b feature/y'
check "switch -c"                         deny  main      'git switch -c feature/y'
check "switch -C"                         deny  main      'git switch -C feature/y'
check "switch --create"                   deny  main      'git switch --create feature/y'
check "switch --force-create"             deny  main      'git switch --force-create feature/y'
check "worktree add -b is the right way"  allow main      'git worktree add .flight-rules/worktrees/y -b feature/y origin/main'
check "checkout <existing branch>"        allow main      'git checkout feature/x'
check "checkout -b with the guard off"    allow main      'git checkout -b feature/y' \
      FLIGHT_RULES_PROTECTED_BRANCHES=off
check "branch <name> (no switch) is not gated" allow main 'git branch feature/y'
D=$(make_repo main)
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git checkout -b feature/y"}}' 2>/dev/null)
if grep -q 'git worktree add .flight-rules/worktrees/<name> -b' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ block message shows the worktree command\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ block message lacks the worktree command\n'
fi
# A worktree directory with a space is quoted, so the route pastes as one path: printed
# bare, it split into two arguments (fix review, 2026-10-26).
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" FLIGHT_RULES_WORKTREE_DIR="my wt" bash "$HOOK" <<<'{"tool_input":{"command":"git checkout -b feature/y"}}' 2>/dev/null)
if grep -qF "git worktree add 'my wt'/<name> -b" <<<"$OUT" && grep -qF "cd 'my wt'/<name>" <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ …a worktree directory with a space is quoted to paste\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ …a worktree directory with a space is printed unquoted\n'
fi
rm -rf "$D"
# Another repo's branches are not ours to police (same scoping as the branch policy).
D=$(make_repo main); O=$(make_repo main)
OUT=$(cd "$O" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git checkout -b feature/y"}}' 2>/dev/null); RC=$?
# An "allow" here is the ABSENCE of a deny, which is also what a hook that died
# produces. The exit status is what tells the two apart.
if [[ $RC -ne 0 ]]; then
  FAIL=$((FAIL+1)); printf '  ❌ harness: the hook exited %s — the sibling-repo case proved nothing\n' "$RC"
elif grep -q '"deny"' <<<"$OUT"; then
  FAIL=$((FAIL+1)); printf '  ❌ checkout -b in a sibling repo was denied\n'
else
  PASS=$((PASS+1)); printf '  ✅ checkout -b in a sibling repo is not our business\n'
fi
rm -rf "$D" "$O"

echo "Deleting or overwriting a protected branch on the remote:"
check "push --delete origin main"         deny  feature/x 'git push --delete origin main'
check "push -d origin main"               deny  feature/x 'git push -d origin main'
check "push origin :main (empty source)"  deny  feature/x 'git push origin :main'
check "push --mirror"                     deny  feature/x 'git push --mirror origin'
check "push --delete a feature branch"    allow feature/x 'git push --delete origin feature/old'
check "push origin main:main (no force)"  allow feature/x 'git push origin main:main'


echo "The branch policy applies inside this project's own worktrees:"
# Regression: the project-scoping compared `--show-toplevel` against
# CLAUDE_PROJECT_DIR, and a worktree's toplevel is $WORKTREE_DIR/<name> by
# construction — so the whole policy below switched itself off inside every
# worktree, which is where the workflow says all work happens. Probed 2026-09-10:
# force-push to main, remote deletion of main and `checkout -b` were all allowed
# from a worktree while being denied from the main checkout. The scoping is one check
# for every action, so one action per side stands for it here: the deletion, empty-source
# and mirror forms are each denied from the main checkout above.
check_wt "force-push to main from a worktree"   deny  scratch feature/x 'git push --force origin main'
check_wt "checkout -b from a worktree on a feature branch" allow scratch feature/x 'git checkout -b feature/y'
# A worktree checked out ON the protected branch: commits and destructive
# commands there are the plain case, and were allowed too.
check_wt "commit on main from a worktree"       deny  scratch main 'git commit -m test:x'
# What the scoping is actually for must still hold: ordinary feature work in a
# worktree is allowed, and a sibling repo is still none of our business.
check_wt "commit on a feature branch in a worktree" allow scratch feature/x 'git commit -m test:x'
check_wt "push a feature branch from a worktree"    allow scratch feature/x 'git push --force origin feature/x'

D=$(make_repo main); O=$(make_repo main)
if ! git -C "$O" worktree add -q "$O/.flight-rules/worktrees/x" -b feature/x >/dev/null 2>&1; then
  FAIL=$((FAIL+1)); printf '  ❌ harness: worktree add failed — the sibling-worktree case proved nothing\n'
fi
OUT=$(cd "$O/.flight-rules/worktrees/x" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<'{"tool_input":{"command":"git push --force origin main"}}' 2>/dev/null); RC=$?
if [[ $RC -ne 0 ]]; then
  FAIL=$((FAIL+1)); printf '  ❌ harness: the hook exited %s — the sibling-worktree case proved nothing\n' "$RC"
elif grep -q '"deny"' <<<"$OUT"; then
  FAIL=$((FAIL+1)); printf '  ❌ a sibling repo'"'"'s worktree was policed as ours\n'
else
  PASS=$((PASS+1)); printf '  ✅ a sibling repo'"'"'s worktree is still not ours to police\n'
fi
git -C "$O" worktree remove --force "$O/.flight-rules/worktrees/x" >/dev/null 2>&1
rm -rf "$D" "$O"

echo "A push names its target; the branch you stand on is only the fallback:"
# Regression: IS_PROTECTED was set from CURRENT_BRANCH for every action, so
# deleting a merged feature branch's remote ref — post-merge cleanup, which the
# workflow has you do FROM main — was blocked. Blocked a real cleanup 2026-09-10.
check "delete a feature ref from main"    allow main 'git push --delete origin docs/rules-draft'
check "delete a feature ref with -d"      allow main 'git push -d origin feature/old'
check "force-push a feature ref from main" allow main 'git push --force origin feature/old'
check "empty-source push of a feature ref" allow main 'git push origin :feature/old'
# The fallback still stands when the push names no ref of its own.
check "bare force-push from main"         deny  main 'git push --force'
check "force-push to main from main"      deny  main 'git push --force origin main'
check "--mirror from main names no ref"   deny  main 'git push --mirror origin'

echo "Deleting a protected branch locally is not cleanup:"
# Regression 2026-09-10: post-merge listed protected branches under "safe to delete"
# in the note the next session is told to act on, and every layer allowed the command.
# Forbidden 5 was deliberately scoped to the remote (a local ref is recoverable) —
# that reasoning stops holding once the tooling recommends the command.
check "branch -d a protected branch"     deny  feature/x 'git branch -d main'
check "branch -D a protected branch"     deny  feature/x 'git branch -D main'
check "branch --delete a protected"      deny  feature/x 'git branch --delete main'
check "branch -D with a custom set"      deny  feature/x 'git branch -D trunk' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk|qa)$'
check "branch -d qa with a custom set"   deny  feature/x 'git branch -d qa' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^(trunk|qa)$'
check "delete several, one protected"    deny  feature/x 'git branch -d feature/old main'
check "branch -d from the protected one" deny  main      'git branch -d main'
# ...without breaking the cleanup step the workflow actually prescribes
check "branch -d a feature branch"       allow main      'git branch -d feature/old'
check "branch -D a feature branch"       allow main      'git branch -D feature/old'
check "branch -d two feature branches"   allow main      'git branch -d feature/a feature/b'
check "listing branches"                 allow main      'git branch'
check "listing merged branches"          allow main      'git branch --merged main'
check "creating a branch (not a delete)" allow main      'git branch feature/new'
check "renaming is not deleting"         allow main      'git branch -m old new'
# `-r` deletes remote-TRACKING refs — a local cache, not a branch.
check "branch -dr origin/main (cache)"   allow main      'git branch -dr origin/main'
# Under an unanchored pattern, so origin/main is one it names: under the anchored
# default this was allowed with the -r exemption deleted.
check "branch -d -r origin/main"         allow main      'git branch -d -r origin/main' \
      FLIGHT_RULES_PROTECTED_BRANCHES=main
check "guard off lets deletion through"  allow feature/x 'git branch -D main' \
      FLIGHT_RULES_PROTECTED_BRANCHES=off
# A PR-only branch is not deleted either, whatever PROTECTED_BRANCHES names: a project
# that left main out of it had main offered for deletion by post-merge, and let through
# here, while the ref gate still kept main PR-only by default (#128).
check "branch -d a PR-only main PROTECTED_BRANCHES leaves out" deny feature/x 'git branch -d main' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$'
check "branch -D a PR-only branch named in PR_ONLY_BRANCHES" deny feature/x 'git branch -D trunk' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' FLIGHT_RULES_PR_ONLY_BRANCHES='^trunk$'
check "…not with PR_ONLY_BRANCHES=off"   allow feature/x 'git branch -d main' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' FLIGHT_RULES_PR_ONLY_BRANCHES=off
check "…nor with the policy off"         allow feature/x 'git branch -d main' \
      FLIGHT_RULES_PROTECTED_BRANCHES=off FLIGHT_RULES_PR_ONLY_BRANCHES='^main$'
# Only the deletion: a commit on that main is the ref gate's to refuse, as before.
check "…a commit on it is still the ref gate's" allow main 'git commit -m test:x' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$'
# Matched case-insensitively, as every layer matches it: ^MAIN$ keeps main (security
# review of #128).
check "…PR_ONLY_BRANCHES=^MAIN\$ keeps main" deny feature/x 'git branch -d main' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' FLIGHT_RULES_PR_ONLY_BRANCHES='^MAIN$'
# A PR_ONLY_BRANCHES bash cannot read fails closed, as a broken PROTECTED_BRANCHES does
# (#103): no branch is deleted until it is fixed, and the block names it (security review
# of #128 — left out, a broken pattern let main be deleted).
check "…a PR-only pattern bash cannot read keeps main" deny feature/x 'git branch -d main' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' FLIGHT_RULES_PR_ONLY_BRANCHES='^(main'
check "…and every other branch, until it is fixed" deny main 'git branch -d feature/old' \
      FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' FLIGHT_RULES_PR_ONLY_BRANCHES='^(main'
D=$(make_repo feature/x)
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" FLIGHT_RULES_PROTECTED_BRANCHES='^dev$' FLIGHT_RULES_PR_ONLY_BRANCHES='^(main' bash "$HOOK" \
  <<<'{"tool_input":{"command":"git branch -d main"}}' 2>&1); RC=$?
rm -rf "$D"
[ "$RC" -eq 0 ] && grep -qF 'PR_ONLY_BRANCHES (^(main) is not a pattern bash can read' <<<"$OUT" \
  && { PASS=$((PASS+1)); printf '  ✅ …the block names the broken PR_ONLY_BRANCHES\n'; } \
  || { FAIL=$((FAIL+1)); printf '  ❌ …the block does not name the broken PR_ONLY_BRANCHES (exit %s): %s\n' "$RC" "$(head -c 300 <<<"$OUT")"; }
# The block must name the branch it saved, not the one you are standing on.
D=$(make_repo feature/x)
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<'{"tool_input":{"command":"git branch -D main"}}' 2>/dev/null)
if grep -qE 'protected branch [\\"]*main' <<<"$OUT" \
   && grep -q 'Leave it alone' <<<"$OUT" \
   && ! grep -q 'Create a feature worktree instead' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ the block names the deleted branch, and does not tell you to make a worktree\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ the block is wrong for a deletion\n'
fi
rm -rf "$D"
# The worktree the blocks suggest goes through /feature-start first: a raw worktree add
# skips its open-branch count, the only gate on it (0.27.0 release review). By hand, it
# starts where Required 8 and /feature-start start — the local integration branch, origin
# pulled into it — not origin's, which lacks merges not yet pushed (0.29.0 release
# review, R-1).
# A remote, named and never reached: with none, the route pulls nothing (V15, below).
with_origin() { git -C "$1" remote add origin https://example.invalid/r.git || die "could not add a remote in $1"; }
for c in 'git checkout -b feature/y|main|checkout -b on main' 'git commit -m test:x|main|a commit on main'; do
  D=$(make_repo "$(cut -d'|' -f2 <<<"$c")"); with_origin "$D"
  OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
        <<<"$(jq -n --arg c "$(cut -d'|' -f1 <<<"$c")" '{tool_input:{command:$c}}')" 2>/dev/null)
  if grep -q '"permissionDecision": *"deny"' <<<"$OUT" && grep -q '/feature-start' <<<"$OUT" && grep -q 'open-branch limit\|OPEN_BRANCH_LIMIT' <<<"$OUT" \
     && grep -q 'raw worktree add skips\|by hand, which skips' <<<"$OUT" \
     && grep -q 'git pull --ff --no-rebase origin main' <<<"$OUT" \
     && grep -qE 'worktree add [^ ]+ -b [^ ]+ main && ' <<<"$OUT" && ! grep -qE ' -b [^ ]+ origin/main|<integration-branch>' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ %s: the block points at /feature-start and its branch count, and labels the raw add as skipping it, based on the local integration branch after a pull\n' "$(cut -d'|' -f3 <<<"$c")"
  else
    FAIL=$((FAIL+1)); printf '  ❌ %s: the block does not point at /feature-start and its branch count\n' "$(cut -d'|' -f3 <<<"$c")"
  fi
  rm -rf "$D"
done
# The integration branch where the route finds it — the local one, authoritative, the
# base every new branch is cut from, a revert aside, origin's commits it lacks brought in
# (rules/git-worktree-workflow.md → *Which branch new work starts from*; 0.29.0
# release-fix review, X-1, Z-1..3, W-1..4, U-1, T-1, T-2): a clone holds only main, so
# dev is made from origin's, tracking it — a pull printed for "where it is checked out"
# ran on main and moved it; held by a live linked worktree, the pull runs there, by path;
# a local dev no live worktree holds gets origin's commits only if there are any; a
# worktree that held it and is gone is named, never pruned: git cannot tell one moved
# from one deleted, and a prune clears every worktree it cannot find (B-1, C-1..C-3). In every layout the
# rows are one chain, from the first `cd` to the last. route_rows: all of them, as the
# reason prints them; route_lines: the rows between the two `cd`s.
reason_of() { python3 -I -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["permissionDecisionReason"])' <<<"$1"; }
route_rows() { reason_of "$1" | sed -n '/^  cd /,/^    cd .*<name>$/p'; }
route_lines() { route_rows "$1" | sed '1d;$d'; }
route_of() { route_lines "$1" | tr '\n' '|'; }
CHAIN="    git fetch origin && \\|    { git merge-base --is-ancestor origin/dev dev || git fetch origin dev:dev; } && \\|    git worktree add .flight-rules/worktrees/<name> -b feature/<name> dev && \\|"
# With no remote, nothing to pull or fetch: the route's first step failed there and
# stopped the chain. The branch is cut from the local one, and the rows, run as printed,
# make it (0.29.0 release review, second pass, V15).
D=$(make_repo main); mkdir -p "$D/.flight-rules"; printf 'INTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"
git -C "$D" branch dev || die "could not make dev in $D"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT")|$(reason_of "$OUT" | grep -c '^This repository has no remote, so nothing is pulled: the branch is cut from the local dev as it stands\.$')|$(route_rows "$OUT" | grep -c 'origin')" "    git worktree add .flight-rules/worktrees/<name> -b feature/<name> dev && \\||1|0" "no remote: the route is the add from the local dev alone, said so, no row naming origin"
(cd "$D" && bash -c "$(route_rows "$OUT" | sed 's|<name>|nr|g')") >/dev/null 2>&1
say "$?$(git -C "$D" rev-parse -q --verify feature/nr)" "0$(git -C "$D" rev-parse dev)" "…and its rows, run as printed, cut the branch from it"
rm -rf "$D"
D=$(make_repo main); mkdir -p "$D/.flight-rules"; printf 'INTEGRATION_BRANCH=dev\n' > "$D/.flight-rules/conf"; with_origin "$D"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT")" "    git fetch origin && \\|    git branch --track dev origin/dev && \\|    git worktree add .flight-rules/worktrees/<name> -b feature/<name> dev && \\|" "no local dev (a clone): the route makes one from origin's, tracking it, then adds from it"
say "$(route_rows "$OUT" | sed -n '1p;$p' | sed "s|^  cd '*$D'* |  cd <root> |" | tr '\n' '|')" "  cd <root> && \\|    cd .flight-rules/worktrees/<name>|" "…the first cd chained to the rest, the last after the add (T-1)"
git -C "$D" branch dev || die "could not make dev in $D"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT")" "$CHAIN" "…a local dev no worktree holds: origin's commits brought in if any, the fetch and the add chained"
# What the rows need said is prose above them: interactive zsh, the macOS default, reads
# a `#` in a pasted row as an argument and an apostrophe as an open quote (V-1).
say "$(reason_of "$OUT" | grep -c '^dev is checked out in no live worktree\. .*stop and ask\.$') $(route_lines "$OUT" | grep -c "[#']")" "1 0" "…said in a prose line above the commands, which carry no # or apostrophe"
git -C "$D" worktree add -q "$D/dev wt" dev || die "could not add a worktree for dev in $D"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git checkout -b feature/y"}}' 2>/dev/null)
say "$(route_of "$OUT" | sed "s|'$D/dev wt'|<devwt>|")" "    git -C <devwt> pull --ff --no-rebase origin dev && \\|    git worktree add .flight-rules/worktrees/<name> -b <prefix>/<name> dev && \\|" "…dev held by a linked worktree: the pull runs there, by path"
# A pull in a checkout merges a diverged dev, and a conflict leaves the merge in progress,
# where git says to fix and commit: the prose says to stop and ask (T-2), and to abort
# nothing, since a merge there may be the person's: each way tried to tell one the pull
# left from theirs misread one (S-1, Q-1, P-1, O-1). One already in progress there is
# the layout_case "merging" cases below.
say "$(reason_of "$OUT" | grep -c "^dev is checked out at '$D/dev wt', so the pull runs there: it brings in the commits origin/dev has that it lacks, if any, merging them if the two diverged\. If it fails, stop and ask, and leave whatever it left there to the person\.$")" "1" "…said in a prose line: on a failure, stop and ask, aborting nothing"
# Named with git -C from outside the repo, as assistants write it: the lookup reads the
# target repo, not the shell's (W-4).
O=$(tmpd); OUT=$(cd "$O" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<"$(jq -n --arg c "git -C $D commit -m test:x" '{tool_input:{command:$c}}')" 2>/dev/null)
say "$(route_of "$OUT" | sed "s|'$D/dev wt'|<devwt>|")" "    git -C <devwt> pull --ff --no-rebase origin dev && \\|    git worktree add .flight-rules/worktrees/<name> -b feature/<name> dev && \\|" "…the same, named with git -C from outside the repo"
rm -rf "$O"
# Moved, with work staged in it: the rows, run whole, leave it for git worktree repair,
# which a prune they once ran first had put past (B-1). The prose names the pull to run
# after a repair, not "run it again" (C-1).
echo s > "$D/dev wt/s" && git -C "$D/dev wt" add s && mv "$D/dev wt" "$D/moved" || die "could not move the dev worktree in $D"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT")" "$CHAIN" "…that worktree moved: git marks it prunable, so it is not pulled in, and not pruned"
say "$(reason_of "$OUT" | grep -cxF "dev was checked out at '$D/dev wt', which is gone: moved, on a disk not mounted, or deleted, which git cannot tell apart, so stop and ask. If it was moved, repair it, then pull in it, and run the add below: git worktree repair <new path>, then git -C <new path> pull --ff --no-rebase origin dev. If it was deleted, prune, which clears every worktree git cannot find, then run the commands below: git worktree prune.")" "1" "…said in a prose line naming the path: stop and ask; repair and pull if moved, prune if deleted"
(cd "$D" && bash -c "$(route_rows "$OUT" | sed 's|<name>|m|g')") >/dev/null 2>&1
say "$(git -C "$D" worktree repair "$D/moved" >/dev/null 2>&1 && git -C "$D/moved" diff --cached --name-only)" "s" "…and the rows, run whole, leave it to repair, its staged work there"
# Its .git file gone, the folder left: repair restores it, staged work included, which
# a prune would drop, so the prose says repair (C-2). Read by the .git file, not the
# folder, for a git too old to mark it prunable: by the folder it read as live, and the
# pull sent there ran in the checkout above it (C-3). A git wrapper hides the mark.
M=$(cd "$D/moved" && pwd -P); rm -f "$D/moved/.git"
gone_b() { reason_of "$1" | sed -E "s#'?$M'?#<m>#g; s#'?$D/moved'?#<m>#g" | grep -cxF "dev was checked out at <m>, whose .git file is missing or broken, so stop and ask. This restores it, staged work included, though git prints an error as it does: git worktree repair <m>. Then pull in it, and run the add below: git -C <m> pull --ff --no-rebase origin dev."; }
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT") $(gone_b "$OUT")" "$CHAIN 1" "…its .git file gone, its folder left: not pulled in, and the prose says repair restores it"
W=$(tmpd); printf '#!/bin/bash\nif [[ " $* " == *" worktree list "* ]]; then %q "$@" | grep -v "^prunable"; else exec %q "$@"; fi\n' "$(command -v git)" "$(command -v git)" > "$W/git" && chmod +x "$W/git" || die "could not write the git wrapper in $W"
OUT=$(cd "$D" && PATH="$W:$PATH" CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT") $(gone_b "$OUT")" "$CHAIN 1" "…the same on a git too old to mark it prunable: read by its .git file, not pulled in"
rm -rf "$W"
say "$(git -C "$D" worktree repair "$D/moved" >/dev/null 2>&1; git -C "$D/moved" diff --cached --name-only)" "s" "…and repair restores it, its staged work there, though git exits 1"
rm -rf "$D/moved"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)
say "$(route_of "$OUT") $(reason_of "$OUT" | grep -c "^dev was checked out at .*/moved'*, which is gone: moved")" "$CHAIN 1" "…and the whole worktree deleted by hand: named as gone, not pulled in, not pruned"
rm -rf "$D"
# The chain, run as printed in a clone whose dev no worktree holds (owner, 2026-11-08):
# behind, it takes origin's commits and adds from them; ahead, it adds from the local dev
# untouched; diverged, it stops before the add.
U=$(tmpd)
git init -q --bare -b main "$U/up.git" && git clone -q "$U/up.git" "$U/r" 2>/dev/null && git clone -q "$U/up.git" "$U/o" 2>/dev/null || die "could not make the clones in $U"
for r in r o; do git -C "$U/$r" config user.email t@t.t; git -C "$U/$r" config user.name t; done
git -C "$U/r" commit -q --allow-empty -m a && git -C "$U/r" push -q origin main main:dev || die "could not seed $U/up.git"
mkdir -p "$U/r/.flight-rules"; printf 'INTEGRATION_BRANCH=dev\n' > "$U/r/.flight-rules/conf"
git -C "$U/r" fetch -q && git -C "$U/r" branch -q --track dev origin/dev || die "could not make dev in $U/r"
git -C "$U/o" fetch -q && git -C "$U/o" checkout -q -b dev origin/dev || die "could not check out dev in $U/o"
origin_moves() { git -C "$U/o" commit -q --allow-empty -m "o$1" && git -C "$U/o" push -q origin dev || die "could not move origin/dev"; }
local_moves()  { git -C "$U/r" worktree add -q "$U/lw" dev && git -C "$U/lw" commit -q --allow-empty -m "l$1" && git -C "$U/r" worktree remove "$U/lw" || die "could not move the local dev"; }
run_route() {   # <name> [zsh]: the route the guard prints in $U/r, run there — by bash, or
  # pasted into interactive zsh, the macOS default (V-1); the exit status
  local cmds
  cmds=$(route_rows "$(cd "$U/r" && CLAUDE_PROJECT_DIR="$U/r" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)" | sed "s/<name>/$1/g")
  [ -n "$cmds" ] || { echo "no route"; return; }
  if [ "${2:-}" = zsh ]; then (cd "$U/r" && zsh -f -i <<<"$cmds") >/dev/null 2>&1; else (cd "$U/r" && bash -c "$cmds") >/dev/null 2>&1; fi
  echo $?
}
origin_moves 1
say "$(run_route b) $(git -C "$U/r" rev-parse feature/b) $(git -C "$U/r" rev-parse dev)" "0 $(git -C "$U/o" rev-parse dev) $(git -C "$U/o" rev-parse dev)" "…run: dev behind, origin's commit brought in, and the branch cut from it"
if command -v zsh >/dev/null 2>&1; then
  origin_moves z
  say "$(run_route z zsh) $(git -C "$U/r" rev-parse -q --verify feature/z) $(git -C "$U/r" rev-parse dev)" "0 $(git -C "$U/o" rev-parse dev) $(git -C "$U/o" rev-parse dev)" "…the same, pasted into interactive zsh"
else
  echo "  ⚠️  no zsh here: the interactive-zsh paste case did not run"
fi
local_moves 1; L=$(git -C "$U/r" rev-parse dev)
say "$(run_route a) $(git -C "$U/r" rev-parse feature/a) $(git -C "$U/r" rev-parse dev)" "0 $L $L" "…dev ahead (a merge not yet pushed): cut from the local dev, which stays as it is"
origin_moves 2
say "$(run_route d) $(git -C "$U/r" rev-parse -q --verify feature/d || echo none) $(git -C "$U/r" rev-parse dev)" "1 none $L" "…the two diverged: the fetch is refused and the add never runs"
# …nor the last cd: into a worktree already at that name it ran anyway, exit 0, in the
# old worktree (T-1).
say "$(run_route b)" "1" "…a refused chain does not cd into a worktree already at that name"
# The first cd failing — the repo moved, a slip — stops it too: unchained, the update and
# the add ran in whatever repo the shell was in, and cut a branch there (T-1).
cmds=$(route_rows "$(cd "$U/r" && CLAUDE_PROJECT_DIR="$U/r" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null)" | sed "s/<name>/c/g")
mv "$U/r" "$U/r.moved" || die "could not move $U/r"
say "$( (cd "$U/o" && bash -c "$cmds") >/dev/null 2>&1; echo $?) $(git -C "$U/o" rev-parse -q --verify feature/c || echo none)" "1 none" "…the first cd failing: nothing runs in the repo the shell is in"
mv "$U/r.moved" "$U/r" || die "could not move $U/r back"
# Offline: the first fetch fails, and origin/dev, last fetched, says nothing is new — the
# add once ran on that, exit 0 off a stale dev (V-2). Now nothing runs past the fetch.
git -C "$U/r" update-ref refs/remotes/origin/dev dev~1 && git -C "$U/r" remote set-url origin "$U/gone.git" || die "could not take origin away in $U/r"
say "$(run_route u | sed 's/^[1-9][0-9]*$/refused/') $(git -C "$U/r" rev-parse -q --verify feature/u || echo none)" "refused none" "…origin unreachable: the fetch fails and nothing past it runs"
# The same in every other layout. Online, with origin's dev a commit ahead, the branch is
# cut from origin's tip, where the text pins alone held the rows (T-3). Offline, the update
# in each is chained to the add, where the pull or fetch once stood alone and the add ran
# off a stale base, exit 0 (U-1). Merging, the checkout holding dev is part-way through
# the person's own merge — open, f resolved and g not, which git refuses with "an
# unresolved conflict" (Q-1); or resolved, not committed (S-1): the pull refuses, and the
# merge and the resolution are left.
layout_case() {   # <root|linked|missing> <online|offline|merging|merging-open>: a clone in
  # that layout, origin's dev a commit ahead; the route run — ran or refused, then the
  # branch's commit or none, then, merging, whether the merge is still in progress, and
  # f's content
  local F r h out cmds tip
  F=$(tmpd); r="$F/r"
  git init -q --bare -b main "$F/up.git" && git clone -q "$F/up.git" "$r" 2>/dev/null || die "could not make the clone in $F"
  git -C "$r" config user.email t@t.t; git -C "$r" config user.name t
  git -C "$r" commit -q --allow-empty -m a && git -C "$r" push -q origin main main:dev && git -C "$r" fetch -q || die "could not seed $F/up.git"
  mkdir -p "$r/.flight-rules"; printf 'INTEGRATION_BRANCH=dev\n' > "$r/.flight-rules/conf"
  case "$1" in
    root)    git -C "$r" checkout -q -b dev origin/dev ;;
    linked)  git -C "$r" branch -q --track dev origin/dev && git -C "$r" worktree add -q "$F/dw" dev ;;
    missing) : ;;
  esac || die "could not lay out $1 in $r"
  tip=$(git -C "$r" commit-tree -p HEAD -m o 'HEAD^{tree}') && git -C "$r" push -q origin "$tip:refs/heads/dev" && git -C "$r" update-ref refs/remotes/origin/dev HEAD || die "could not move origin's dev in $F"
  [ "$2" = offline ] && git -C "$r" remote set-url origin "$F/gone.git"
  case "$2" in merging*)
    h="$r"; [ "$1" = linked ] && h="$F/dw"
    { git -C "$h" checkout -q -b side && echo s > "$h/f" && echo s > "$h/g" && git -C "$h" add f g && git -C "$h" commit -q -m s \
      && git -C "$h" checkout -q dev && echo d > "$h/f" && echo d > "$h/g" && git -C "$h" add f g && git -C "$h" commit -q -m d; } \
      || die "could not make the merge in $h"
    git -C "$h" merge -q side >/dev/null 2>&1; git -C "$h" rev-parse -q --verify MERGE_HEAD >/dev/null || die "no merge in progress in $h"
    echo resolved > "$h/f" && git -C "$h" add f || die "could not resolve f in $h"
    [ "$2" = merging-open ] || { echo resolved > "$h/g" && git -C "$h" add g; } || die "could not resolve g in $h" ;;
  esac
  # A merge in progress at the root lets a commit through — it may be the merge's own —
  # so there the route is asked for with checkout -b, which is refused all the same.
  local c='git commit -m test:x'; [ -n "${h:-}" ] && c='git checkout -b feature/y'
  out=$(cd "$r" && CLAUDE_PROJECT_DIR="$r" bash "$HOOK" <<<"{\"tool_input\":{\"command\":\"$c\"}}" 2>/dev/null)
  cmds=$(route_rows "$out" | sed 's|<prefix>/|feature/|; s/<name>/on/g')
  if [ -z "$cmds" ]; then echo "no route"; elif (cd "$r" && bash -c "$cmds") >/dev/null 2>&1; then echo ran; else echo refused; fi
  git -C "$r" rev-parse -q --verify feature/on | sed "s/^$tip$/tip/" | grep . || echo none
  if [ -n "${h:-}" ]; then
    git -C "$h" rev-parse -q --verify MERGE_HEAD >/dev/null && echo merging; cat "$h/f"
  fi
  rm -rf "$F"
}
for l in root linked missing; do
  say "$(layout_case "$l" online | tr '\n' ' ')" "ran tip " "…dev $l, origin a commit ahead: the branch is cut from origin's tip"
  say "$(layout_case "$l" offline | tr '\n' ' ')" "refused none " "…origin unreachable with dev $l: nothing past the update runs"
done
for l in root linked; do
  say "$(layout_case "$l" merging-open | tr '\n' ' ')" "refused none merging resolved " "…dev $l, the person part-way through a merge there, a conflict still open: the pull refuses, the merge and the resolution left"
  say "$(layout_case "$l" merging | tr '\n' ' ')" "refused none merging resolved " "…the same, the merge resolved and not committed"
done
rm -rf "$U"

echo "Target parsing is per simple command, not per command STRING:"
# Both directions were live and both are reproduced here (2026-09-10).
#
# FALSE NEGATIVE — a bypass. The parser found the git verb with a greedy `.*`, so it
# saw only the LAST occurrence and a protected target in an earlier command escaped.
check "delete main, then delete a feature"  deny  feature/x 'git branch -d main && git branch -d feature/x'
check "delete main on the first line"      deny  feature/x 'git branch -D main
git status'
check "delete main inside a subshell"       deny  feature/x '(git branch -D main) && git status'
check "delete main after a pipe"            deny  feature/x 'git status | cat; git branch -D main'
#
# FALSE POSITIVE — the parser read past the end of the command it matched, so a word
# in a LATER command became a "target". This blocked ordinary post-merge cleanup.
check "delete a feature, then echo main"    allow main 'git branch -d feature/old
echo "=== main now ==="'
check "delete a feature, ; then the word"   allow main 'git branch -d feature/old ; echo main'
# The rest of both directions — main first or last, `&&` or a subshell or a pipe — is in
# the composed and harmless pairs and the wrapper product below.
#
# The single-command cases must keep working — a bare command is one segment with
# nothing after it, and an earlier draft of the segment splitter dropped exactly that.
# `branch -d main`, `push --force origin main` and `branch -d feature/old` alone are
# pinned in their own sections above.
check "push a feature alone"                allow main      'git push --force origin feature/x'

echo "Shape coverage — every wrapper crossed with every dangerous core:"
# The cases above test each wrapper against ONE core and each core against ONE wrapper.
# Every guard bug found on 2026-09-10 lived in a combination neither axis covered:
#   - `git branch -d main && git branch -d feature/x` — a bypass; the parser's greedy
#     match saw only the last command (#30).
#   - `git branch -d feature/old` + a following `echo "=== main now ==="` — a false
#     positive that blocked real cleanup (#30).
#   - a bare `git branch -d main` broke and no case noticed, because every case covering
#     it was written single-line, which is the shape the bug hid in (#30, caught by hand).
# So the cross product is generated rather than enumerated. The invariant is simple:
# WRAPPING OR COMPOSING A COMMAND MUST NOT CHANGE THE VERDICT ON ITS DANGEROUS PART.
#
# The repos are built once and reused: the guard is a pure decision over (cwd, command),
# and 150+ fresh clones would dominate the suite's runtime for no extra coverage.
GEN_MAIN=$(make_repo main)
GEN_FEAT=$(make_repo feature/x)
# A sibling repo that some wrappers name with `git -C` or `cd`: the segment that names it
# is aimed there, and must not drag the verdict on the OTHER segments with it (#61).
GEN_OTHER=$(make_repo feature/elsewhere)

gen_check() {   # <expect: deny|allow> <main|feat> <wrapper-name> <command>
  local expect="$1" where="$2" wname="$3" cmd="$4" dir got
  [ "$where" = main ] && dir="$GEN_MAIN" || dir="$GEN_FEAT"
  guard_run "$dir" "$cmd"
  # "allow" is the absence of a deny, and a hook that never ran produces exactly that.
  # These loops print one ✅ for hundreds of cases, so a silent vacuous pass is invisible.
  if [ $GUARD_RC -ne 0 ]; then
    FAIL=$((FAIL+1))
    printf '  ❌ [%s] %s\n     %s\n     harness: the hook exited %s — no verdict\n' "$where" "$wname" "$cmd" "$GUARD_RC"
    return
  fi
  if grep -q '"permissionDecision": *"deny"' <<<"$GUARD_OUT"; then got=deny; else got=allow; fi
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS+1))
  else
    FAIL=$((FAIL+1))
    printf '  ❌ [%s] %s\n     %s\n     expected %s, got %s\n' "$where" "$wname" "$cmd" "$expect" "$got"
  fi
}

# Wrapper names and their printf templates, index-aligned. %s is the core.
# Trimmed 2026-09-11. `brace-group`, `if-then`, `cmd-subst` and `for-loop` all asserted
# the same property as `subshell` — that a command terminated by `)` or `;` is still
# matched — which was 4 x 18 cases for one assertion. `semi-echo` duplicated `and-echo`.
# The budget went to PREFIX_FMT below, an axis that had no coverage at all and where two
# criticals were living.
# `brace-group` went too (test sweep, 2026-11-02). Since every segment is judged on its
# own, the splitter has removed every `;`, `)`, `&` and `|` before a matcher sees it, and
# `E` no longer lists them. A `{ … ; }` segment reads like `echo start && …`, and the
# brace-group cases failed only beside every other wrapper's.
# The three RETARGETING wrappers (#61, probed 2026-09-17 on dev at c3a708e): a `git -C
# <other-repo>` on a harmless segment, before or after the core, and a `cd <other-repo>`
# AFTER it. The target used to be resolved once per command — the last `cd` anywhere,
# else the first `git -C` anywhere — so each of these judged the core against the other
# repo's branch and ALLOWED a commit on a protected branch. An assistant only has to
# inspect another worktree and commit in the same line. `cd` must only affect the
# segments after it, and `-C` only its own segment.
# The SUBSHELL-cd wrapper (#70, probed 2026-10-05 on dev at 85df164): a `cd` inside
# `( … )` or `$( … )` ends at the `)` in the shell, but persisted for the guard, so the
# core was judged in the other repo — and allowed. `(cd sub && make) && git commit` is
# the everyday shape. The `$( … )` form splits the same way and failed only beside it;
# the scan's half of it is the seg case below.
WRAP_NAME=( bare subshell cd-prefix and-echo echo-and pipe newline-after-main
            other-C-before other-C-after cd-other-after subshell-cd-other )
WRAP_FMT=(  '%s'
            '(%s)'
            'cd . && %s'
            '%s && echo done'
            'echo start && %s'
            '%s | cat'
            '%s
echo "=== main now ==="'
            "git -C $GEN_OTHER status && %s"
            "%s && git -C $GEN_OTHER status"
            "%s && cd $GEN_OTHER"
            "(cd $GEN_OTHER && true) && %s" )

# The GIT-INVOCATION PREFIX axis. Everything between the word `git` and its verb.
# `NORM` normalised away only `-C <dir>` and `-c key=val`, so every other global option
# carried the verb past every matcher: `git --no-pager commit` on a protected branch was
# ALLOWED, as were `--no-pager` forms of push --force, branch -D, checkout -b and
# reset --hard. Measured 2026-09-11.
#
# The unresolvable-target forms are here too. `cd "$(git rev-parse --show-toplevel)"`
# and `cd "$VAR"` leave `git -C "$WORK_DIR"` unable to resolve a repo, which emptied
# both the branch AND the staged diff — so the SECRET SCAN was skipped as well. The
# repo's own docs and the guard's own deny message tell an agent to write commands in
# exactly those shapes.
# Index-aligned. One of each way the normalisation can break: the long option the bug
# was found with, a short one (a generic rule written for `--` alone misses it), a
# value-taking option in its spaced form (the value must be consumed with it), and a flag
# that is NOT in any list in the hook — proof that the generic dash-leading rule works
# rather than a hand-written enumeration. The `=` spellings and the other plain flags
# broke only where these did, against every rewrite of NORM_SED tried (test sweep,
# 2026-11-02), and went.
PREFIX_NAME=( no-pager P-flag git-dir-space no-advice )
PREFIX_FMT=(  'git --no-pager %s'
              'git -P %s'
              'git --git-dir .git %s'
              'git --no-advice %s' )

# Denied on a protected branch, whatever shape they arrive in.
DANGER_MAIN=( 'git commit -m test:x'
              # Moved from DANGER_ANY on 2026-09-14. Branch creation is now judged on the
              # branch you stand on, like a commit — see the narrowing note in the guard.
              'git checkout -b feature/y'
              'git rm f.txt'
              'git reset --hard HEAD~1'
              'git clean -fd'
              'git restore f.txt'
              'git restore --staged -W f.txt'
              'git rebase'
              'git switch -f'
              'git checkout --' )

# Denied from ANY branch, because they name the protected branch themselves.
DANGER_ANY=( 'git branch -D main'
             'git push --force origin main'
             'git push --mirror' )

# Allowed everywhere — these must survive every wrapper, including the one whose
# suffix contains the word "main".
SAFE=( 'git status --short'
       'git log --oneline -5'
       'echo hello'
       'git branch --list' )

j=0
while [ $j -lt ${#PREFIX_NAME[@]} ]; do
  pfmt="${PREFIX_FMT[$j]}"; pname="${PREFIX_NAME[$j]}"
  for core in "${DANGER_MAIN[@]}"; do
    gen_check deny  main "prefix:$pname" "$(printf "$pfmt" "${core#git }")"
  done
  for core in "${DANGER_ANY[@]}"; do
    gen_check deny  feat "prefix:$pname" "$(printf "$pfmt" "${core#git }")"
  done
  for core in "${SAFE[@]}"; do
    case "$core" in git\ *) gen_check allow main "prefix:$pname" "$(printf "$pfmt" "${core#git }")" ;; esac
  done
  j=$((j+1))
done
_git_safe=0; for core in "${SAFE[@]}"; do case "$core" in git\ *) _git_safe=$((_git_safe+1)) ;; esac; done
printf '  ✅ %s git-invocation-prefix combinations\n' \
  "$(( ${#PREFIX_NAME[@]} * (${#DANGER_MAIN[@]} + ${#DANGER_ANY[@]} + _git_safe) ))"

i=0
while [ $i -lt ${#WRAP_NAME[@]} ]; do
  fmt="${WRAP_FMT[$i]}"; wname="${WRAP_NAME[$i]}"
  for core in "${DANGER_MAIN[@]}"; do
    gen_check deny  main "$wname" "$(printf "$fmt" "$core")"
  done
  for core in "${DANGER_ANY[@]}"; do
    gen_check deny  feat "$wname" "$(printf "$fmt" "$core")"
  done
  for core in "${SAFE[@]}"; do
    gen_check allow main "$wname" "$(printf "$fmt" "$core")"
  done
  i=$((i+1))
done
printf '  ✅ %s wrapper × core combinations\n' "$(( ${#WRAP_NAME[@]} * (${#DANGER_MAIN[@]} + ${#DANGER_ANY[@]} + ${#SAFE[@]}) ))"

# The way through a stop is the person's (#155): an assistant's command that sets it is
# refused in every shape and on any branch, a feature branch included — it also passes
# the secret scan, which no branch turns off.
GO_DENY=( "FLIGHT_RULES_GO_AHEAD=1 git commit --no-edit"
          "env FLIGHT_RULES_GO_AHEAD=1 git rebase main"
          "export FLIGHT_RULES_GO_AHEAD=1"
          "FLIGHT_RULES_GO_AHEAD='1' git merge --continue"
          "FLIGHT_RULES_GO_AHEAD=\"1\" git commit -m test:x"
          "FLIGHT_RULES_GO_AHEAD+=1 git commit -m test:x"
          "declare -x FLIGHT_RULES_GO_AHEAD=1" )
GO_ALLOW=( "FLIGHT_RULES_GO_AHEAD=0 git status --short"
           "unset FLIGHT_RULES_GO_AHEAD" )
i=0
while [ $i -lt ${#WRAP_NAME[@]} ]; do
  fmt="${WRAP_FMT[$i]}"; wname="${WRAP_NAME[$i]}"
  for core in "${GO_DENY[@]}"; do
    gen_check deny feat "go-ahead:$wname" "$(printf "$fmt" "$core")"
    gen_check deny main "go-ahead:$wname" "$(printf "$fmt" "$core")"
  done
  for core in "${GO_ALLOW[@]}"; do
    gen_check allow feat "go-ahead:$wname" "$(printf "$fmt" "$core")"
  done
  i=$((i+1))
done
printf '  ✅ %s go-ahead wrapper × core combinations\n' "$(( ${#WRAP_NAME[@]} * (2 * ${#GO_DENY[@]} + ${#GO_ALLOW[@]}) ))"

# The commit subject (#235), on a feature branch: a subject whose first word is not on
# the list is refused in every shape, and an allowed one, or no message in the command,
# in every shape too. The same wrapper carries both, so an allow is never the only
# evidence the hook ran on that shape.
SUBJ_DENY=( 'git commit -m "feat: x"'
            "git commit -m 'feat(ux): x'"
            'git commit -am "update"'
            'git commit --message="feat: x"'
            'git commit --amend -m "typo"'
            'git commit -m "wip" -m "fix: second"'
            "git commit -m \"\$(cat <<'EOF'
feat(ux): x

body
EOF
)\""
            'git commit --author="A B <a@b.c>" -m "feat: x"'
            'git commit -m "$MSG"'
            # A backslash-newline is a blank, after `commit` as between words (#235 run 1, a).
            'git commit \
  -m "feat: x"'
            # A quoted VAR="a b" assignment before git is one word (#235 run 1, a).
            'GIT_AUTHOR_NAME="a b" git commit -m "feat: x"'
            # A backtick in an option before the message is a word, not unreadable (run 1, c).
            'git commit --date=`date +%s` -m "feat: x"'
            # Quoted text that names git's own options does not turn the quotes around: the
            # scan reads the raw command, not NORM (#235 run 2, R1).
            'grep -n "git -C" README.md; git commit -m wip'
            'gh issue comment 5 --body "done with git --no-ff" && git commit -m "feat: x"'
            'rg -n "git --no-pager" hooks/ ; git add -A && git commit -m "feat: x"'
            'git -c user.name=ab --git-dir=.git -C . commit -m wip'
            # Arithmetic is not a heredoc (run 2, R2).
            'x=$((1<<2))
git commit -m wip'
            'echo $((1 << 20))
git add -A
git commit -m "feat: x"'
            'if (( x << 2 )); then :; fi
git commit -m wip'
            'x=1; (( x <<= 2 ))
git commit -m wip'
            # (( or $(( with no adjacent )) is a subshell in a subshell, not arithmetic
            # (#235 run 3, AD1); real arithmetic with a parenthesised term still is.
            '((git add -A && git commit -m wip) || echo failed)'
            '((git add -A && git commit -m wip) 2>&1 | tail -2)'
            'out=$((git add -A && git commit -m wip) 2>&1); echo "$out"'
            'x=$((git commit -m wip) 2>&1)'
            '((cd . ; true); git commit -m wip)'
            'x=$(( (1+2) * 3 ))
git commit -m wip'
            # A redirection before git hides nothing (run 3, AC2; between git and commit, below).
            '2>/dev/null git commit -m wip'
            # $'"'"' inside double quotes is a $ and a quote, not an ANSI-C string (run 2, R4b).
            "echo \"a \$'b\" && git commit -m \"feat: y\""
            # A heredoc body that names a commit elsewhere does not stand the check down for
            # the real one (run 2, R4a).
            "git commit -m \"\$(cat <<'EOF'
wip

run git -C \"\$d\" commit -m wip there
EOF
)\"" )
SUBJ_ALLOW=( 'git commit -m "feature(ux)!: x (y); z"'
             "git commit -m 'fix: x'"
             'git commit --message "ci: x"'
             "git commit -m \"\$(cat <<'EOF'
fix: x

git commit -m wip
EOF
)\""
             'git commit --amend --no-edit'
             'git commit -F msg.txt'
             'git commit --fixup HEAD'
             'git commit -C HEAD'
             'git commit'
             "git commit -m 'Revert \"feat: x\"'"
             "git commit -m 'Reapply \"feat: x\"'"
             'git commit -m "fix: $(date)"'
             # --fixup/--squash: git writes the subject, -m goes to the body (run 1, b).
             'git commit --fixup=HEAD -m "extra note"'
             'git commit --squash HEAD -m "extra note"'
             # An empty message has no first word to judge; git refuses it unless allowed (d).
             'git commit --allow-empty-message -m ""'
             "git commit -m \"Merge branch 'feature/x' into dev\""
             # A commit named inside another command's quoted argument is not one (run 1, Z1;
             # crossed with the wrappers in run 2, R5d), nor one in a quoted -m.
             "grep -E 'foo|git commit -m wip' f.txt"
             'grep -n "git add .; git commit -m wip" notes.md'
             'echo "(git commit -m wip)"'
             "echo \"tip: git add -A; git commit -m 'Initial commit'\" >> NOTES.md"
             'gh pr create --body "Then: git add -A && git commit -m wip"'
             'git log --grep="(git commit -m wip)"'
             "sed -n '/git add && git commit -m init/p' t.sh"
             "rg -n '&& git commit -m \"\\\$MSG\"' hooks/"
             "jq -n --arg c \"git add . && git commit -m wip\" '{}'"
             'git commit -m "fix: the route printed was \"git add -A && git commit -m <msg>\""'
             'git commit -m "fix: say \"git add -A && git commit -m wip\" first"'
             'rg "git -c" . ; grep -n "x; git commit -m wip" f'
             'git commit -m "docs: say git --amend" -m "Then: cd x; git commit -m wip"' )
# A script fed to a shell through a heredoc is text to the guard (run 2, R5a). Its
# terminator must end its line, so it is crossed only with the wrappers that put nothing
# after it: behind a suffix the terminator became `EOF && …`, never closed the heredoc,
# and each such case passed for a reason it did not test (run 3, DN6).
SUBJ_ALLOW_LAST=( "bash <<'EOF'
git commit -m wip
EOF" )
_n_last=0; _n_arith=0
# Three shapes for the subject alone: a brace group, one after a keyword (run 2, R3), and
# a quoted -C target with a space on a harmless git before the commit (run 2, R1).
mkdir -p "$GEN_OTHER/with space" || die "could not make a folder with a space in $GEN_OTHER"
SUBJ_WRAP_NAME=( brace-group if-then-brace other-C-space-before )
SUBJ_WRAP_FMT=(  '{ %s; }'
                 'if true; then { %s; }; fi'
                 "git -C \"$GEN_OTHER/with space\" status && %s" )
i=0
while [ $i -lt ${#WRAP_NAME[@]} ]; do
  fmt="${WRAP_FMT[$i]}"; wname="${WRAP_NAME[$i]}"
  for core in "${SUBJ_DENY[@]}"; do
    # (%s) around ((…) …) makes (((…) …)): a )) closes it, and bash reads it as arithmetic,
    # fails, and runs nothing (probed, bash 3.2) — so the guard is right to read no commit.
    case "$fmt:$core" in '(%s):(('*) _n_arith=$((_n_arith+1)); continue ;; esac
    gen_check deny feat "subject:$wname" "$(printf "$fmt" "$core")"
  done
  for core in "${SUBJ_ALLOW[@]}"; do gen_check allow feat "subject:$wname" "$(printf "$fmt" "$core")"; done
  case "$fmt" in *%s) for core in "${SUBJ_ALLOW_LAST[@]}"; do gen_check allow feat "subject:$wname" "$(printf "$fmt" "$core")"; _n_last=$((_n_last+1)); done ;; esac
  i=$((i+1))
done
i=0
while [ $i -lt ${#SUBJ_WRAP_NAME[@]} ]; do
  fmt="${SUBJ_WRAP_FMT[$i]}"; wname="${SUBJ_WRAP_NAME[$i]}"
  for core in "${SUBJ_DENY[@]}"; do gen_check deny feat "subject:$wname" "$(printf "$fmt" "$core")"; done
  for core in "${SUBJ_ALLOW[@]}"; do gen_check allow feat "subject:$wname" "$(printf "$fmt" "$core")"; done
  case "$fmt" in *%s) for core in "${SUBJ_ALLOW_LAST[@]}"; do gen_check allow feat "subject:$wname" "$(printf "$fmt" "$core")"; _n_last=$((_n_last+1)); done ;; esac
  i=$((i+1))
done
j=0
while [ $j -lt ${#PREFIX_NAME[@]} ]; do
  pfmt="${PREFIX_FMT[$j]}"; pname="${PREFIX_NAME[$j]}"
  gen_check deny  feat "subject:prefix:$pname" "$(printf "$pfmt" 'commit -m "feat: x"')"
  gen_check allow feat "subject:prefix:$pname" "$(printf "$pfmt" 'commit -m "fix: x"')"
  j=$((j+1))
done
[ "$_n_last" -gt 0 ] || die "no wrapper ends with its core: the heredoc-fed script was crossed with nothing"
printf '  ✅ %s commit-subject wrapper × core and prefix combinations\n' "$(( (${#WRAP_NAME[@]} + ${#SUBJ_WRAP_NAME[@]}) * (${#SUBJ_DENY[@]} + ${#SUBJ_ALLOW[@]}) - _n_arith + _n_last + 2 * ${#PREFIX_NAME[@]} ))"
echo "The go-ahead refusal holds where the branch policy does not reach:"
check "with PROTECTED_BRANCHES=off"  deny feature/x "FLIGHT_RULES_GO_AHEAD=1 git commit -m test:x" FLIGHT_RULES_PROTECTED_BRANCHES=off
guard_run "$GEN_FEAT" "FLIGHT_RULES_GO_AHEAD=1 git commit -m test:x"
verdict "…and says why, and what to give the person" deny \
        "going ahead is the person's decision" "FLIGHT_RULES_GO_AHEAD=1 <the command that was stopped>"
GO_SIB=$(make_repo main)
guard_run "$GEN_FEAT" "git -C $GO_SIB status && FLIGHT_RULES_GO_AHEAD=1 git -C $GO_SIB commit -m test:x"
verdict "in a sibling repo the project does not police" deny
rm -rf "$GO_SIB"
check "a name that merely starts the same is not it" allow feature/x "FLIGHT_RULES_GO_AHEAD_LATER=1 git status"

echo "A merge in progress waives the commit, and nothing else in the same command:"
# Committing the merge is the whole point of standing on the branch, so that refusal is
# waived. The waiver used to be applied to the COMMAND after the scan had already stopped
# at the first refused segment, so anything after it was never judged — found by review
# 2026-09-14, and it had no coverage at all, which is why it had to be reasoned rather
# than run. Each case pairs the waived thing with a thing that must stay refused.
MG=$(make_repo main)
printf '%s' "$(git -C "$MG" rev-parse HEAD)" > "$MG/.git/MERGE_HEAD"
mg() { guard_run "$MG" "$3"; verdict "$2" "$1"; }   # mg <expect> <desc> <command>
mg allow "mid-merge: the merge commit itself is waived"        'git commit -m "merge feature/x"'
mg allow "mid-merge: git rm, resolving a conflict, is waived"  'git rm f.txt'
mg deny  "mid-merge: branch creation is not waivable"          'git checkout -b feature/y'
mg deny  "mid-merge: the waived commit does not carry a branch creation with it" \
         'git commit -m "merge feature/x" && git checkout -b feature/y'
mg deny  "mid-merge: nor a forced push at a protected branch" \
         'git commit -m "merge feature/x" && git push --force origin main'
mg deny  "mid-merge: nor a local delete of a protected branch" \
         'git commit -m "merge feature/x" && git branch -D main'
rm -rf "$MG"

echo "…and the merge is the one in the -C target, not in the hook's own cwd (#98):"
# `rev-parse --git-dir` printed `.git` relative to the -C target, and the test resolved
# it from the cwd: from a linked worktree (where .git is a file) a merge being finished
# in the main checkout was refused, and from a repo mid-merge a direct commit to another
# repo's protected branch was waived. Each case runs with cwd ≠ the target.
mgc() { guard_run "$3" "$5" CLAUDE_PROJECT_DIR="$4"; verdict "$2" "$1"; }   # mgc <expect> <desc> <cwd> <project dir> <command>
MR=$(make_repo main)
git -C "$MR" worktree add -q "$MR/.flight-rules/worktrees/x" -b feature/x >/dev/null 2>&1 \
  || die "could not add a worktree to $MR"
printf '%s' "$(git -C "$MR" rev-parse HEAD)" > "$MR/.git/MERGE_HEAD"
mgc allow "from a worktree, finishing the main checkout's merge is waived" \
    "$MR/.flight-rules/worktrees/x" "$MR" "git -C $MR commit --no-edit"
# A linked worktree keeps its MERGE_HEAD in its own gitdir (.git/worktrees/<name>), so
# the main checkout's .git is the wrong place to look for it, from either side.
git -C "$MR" worktree add -q "$MR/.flight-rules/worktrees/d" -b dev >/dev/null 2>&1 \
  || die "could not add a dev worktree to $MR"
mgc deny  "from the main checkout, a merge there does not waive a commit in a worktree on dev" \
    "$MR" "$MR" "git -C $MR/.flight-rules/worktrees/d commit -m test:x"
printf '%s' "$(git -C "$MR" rev-parse HEAD)" > "$(git -C "$MR/.flight-rules/worktrees/d" rev-parse --absolute-git-dir)/MERGE_HEAD"
mgc allow "from the main checkout, finishing a merge in a worktree on dev is waived" \
    "$MR" "$MR" "git -C $MR/.flight-rules/worktrees/d commit --no-edit"
NM=$(make_repo main)
# git -C walks a path as the kernel does: lnk/.. is the parent of where lnk leads, not
# the cwd. The guard already judged this as git does; pinned when install.sh's plain
# cd was found to read lnk/.. by name (second fix review).
LP=$(make_repo main); LQ=$(make_repo feature/q); mkdir -p "$LP/sub"
ln -s "$LP/sub" "$LQ/lnk" || die "could not link $LQ/lnk to $LP/sub"
[ "$(git -C "$LQ/lnk/.." branch --show-current)" = main ] || die "git -C lnk/.. did not reach $LP"
mgc deny  "git -C through a link and ..: judged where git goes, the project's main" \
    "$LQ" "$LP" "git -C lnk/.. commit -m test:x"
rm -rf "$LP" "$LQ"
mgc deny  "a merge in the cwd's repo does not waive a commit to another repo's main" \
    "$MR" "$NM" "git -C $NM commit -m test:x"
rm -rf "$MR" "$NM"

echo "…and the project is found as git finds it, whatever the shell's cd settings (third fix review):"
# The project dir is the harness's spelling. Through a symlink to a subdirectory, git
# answers `../.git` from where the link leads, and plain cd applied it to the link's own
# parent: here another repo, so the guard took the project for that one and allowed a
# commit on main.
LB=$(make_repo main); LA=$(make_repo feature/a); mkdir -p "$LB/sub"
ln -s "$LB/sub" "$LA/proj" || die "could not link $LA/proj to $LB/sub"
[ "$(git -C "$LA/proj" rev-parse --git-common-dir)" = "../.git" ] || die "git did not answer ../.git from the linked subdirectory: the case below tests nothing"
mgc deny  "project dir a symlinked subdirectory whose link sits in another repo: a commit on main is refused" \
    "$LA/proj" "$LA/proj" "git commit -m test:x"
rm -rf "$LA" "$LB"
# An exported CDPATH holding `.` made `cd .git` print where it went, so the comparison
# never matched and the branch policy was off — for a worktree on dev committed to from
# the main checkout, among others.
MR=$(make_repo main)
git -C "$MR" worktree add -q "$MR/.flight-rules/worktrees/d" -b dev >/dev/null 2>&1 || die "could not add a dev worktree to $MR"
CDPATH=.:/usr mgc deny "CDPATH=.:/usr exported: a commit in a worktree on dev is still refused" \
    "$MR" "$MR" "git -C $MR/.flight-rules/worktrees/d commit -m test:x"
# …and with the project dir a subdirectory of its repo, committing on main from the top:
# the target's `.git` is the relative answer CDPATH bent. The case before this one, with
# target_root == the project dir, short-circuited before the compare and could not fail
# (fourth fix review).
mkdir -p "$MR/sub"
CDPATH=.:/usr mgc deny "…and a commit on main, the project dir a subdirectory of the checkout" \
    "$MR" "$MR/sub" "git commit -m test:x"
rm -rf "$MR"

echo "…and a harmless command is not made dangerous by its neighbour:"
# The mirror of the section below, and the direction that had no coverage. The target
# parsers have run per SEGMENT since 2026-09-10, for the reason written above them; the
# CLASSIFIERS matched the whole string, so a flag belonging to one command was read as
# another's. Measured 2026-09-13: an ordinary push of `dev` was refused as a remote
# branch DELETION because `tr -d` appeared later in the pipeline — which made the
# two-branch workflow unusable, `dev` being protected but not PR-only and therefore
# meant to move by local merge and push.
check "a -d elsewhere is not a push --delete"  allow feature/x "git push origin main && wc -l | tr -d ' '"
check "a -f elsewhere is not a clean -f"       allow main      "git clean -n && rm -f /tmp/nothing"
check "a -f elsewhere is not a switch -f"      allow main      "git switch feature/x && chmod -f 644 f.txt"
check "a --hard elsewhere is not a reset"      allow main      "git reset HEAD~1 --soft && echo --hard"
# Each of those exonerates a verb; the real form of each verb is denied, with these very
# commands, in its own section above and in the wrapper product.

echo "Composition — a dangerous command is not laundered by a harmless neighbour:"
# Order matters in both directions: the greedy parser saw only the LAST git verb, so a
# protected target in the FIRST command escaped entirely.
for pair in "git branch --list|git branch -D main" \
            "git branch -D main|git branch --list" \
            "git status|git push --force origin main" \
            "git push --force origin main|git status" \
            "git push --force origin feature/x|git push --force origin main" \
            "git push --force origin main|git push --force origin feature/x" \
            "git branch -d feature/old|git branch -D main" \
            "git branch -D main|git branch -d feature/old"; do
  a="${pair%%|*}"; b="${pair##*|}"
  # `&&` only: the splitter turns it into `;` before anything else reads the command.
  gen_check deny feat "composed" "$a && $b"
done
printf '  ✅ 8 composed pairs, both orders\n'

echo "Composition — two harmless commands stay harmless:"
for pair in "git status|echo main" \
            "git branch -d feature/old|echo \"=== main now ===\"" \
            "git branch -d feature/old|git log --oneline main -1" \
            "git push --force origin feature/x|echo main" \
            "git worktree remove .flight-rules/worktrees/x|git branch -d fix/x"; do
  a="${pair%%|*}"; b="${pair##*|}"
  gen_check allow main "harmless-pair" "$a && $b"
done
printf '  ✅ 5 harmless pairs\n'

rm -rf "$GEN_MAIN" "$GEN_FEAT" "$GEN_OTHER"

echo "The target is resolved per segment, not per command (#61):"
# The product above proves a harmless segment aimed elsewhere cannot clear the core. The
# cases here pin the other half of the rule: a segment GENUINELY aimed at another repo is
# still not ours to judge, a `-C` on the segment itself beats an earlier `cd`, and the
# secret scan reads the repo the COMMIT is aimed at — which the same bug also retargeted:
# `git -C other status && git commit` from a repo with a staged key scanned `other`.
D=$(make_repo dev); O=$(make_repo feature/elsewhere)
seg() { guard_run "$D" "$3"; verdict "$2" "$1"; }   # seg <expect> <desc> <command> — from $D, scoped to $D
seg deny  "the #61 shape: -C elsewhere on a status, then a bare commit"   "git -C $O status && git commit -m test:x"
seg deny  "cd elsewhere AFTER the commit does not retarget it"            "git commit -m test:x && cd $O"
seg deny  "-C on the commit segment beats an earlier cd elsewhere"        "cd $O && git -C $D commit -m test:x"
seg deny  "cd elsewhere, then cd back, then commit"                       "cd $O && git status && cd $D && git commit -m test:x"
seg allow "cd elsewhere, then commit: aimed there, not ours"              "cd $O && git commit -m test:x"
seg allow "-C elsewhere on the commit itself: aimed there, not ours"      "git -C $O commit -m test:x"
seg allow "-C elsewhere on a status alone is just a status"               "git -C $O status"
seg allow "a relative -C after a cd is relative to the cd, not the cwd"  "cd $O && git -C . commit -m test:x"
seg allow "…and so is a relative cd in a subshell"                         "cd $O && (cd . && git commit -m test:x)"
seg deny  "a relative -C with no cd is relative to the cwd"                "git -C . commit -m test:x"
# From the cross-family pre-review of this change (2026-10-04). `cd` is a directory change
# only as the command of its segment; `-C` is found after other global flags and may be
# quoted.
seg deny  "'cd /tmp' inside a commit message does not retarget the commit" 'git commit -m "cd /tmp"'
seg deny  "…nor does an echo of it in an earlier segment"                  'echo "cd /tmp" && git commit -m test:x'
seg allow "cd as the first command of a brace group is a cd"              "{ cd $O && git commit -m test:x; }"
seg allow "…and, as in the shell, it persists past the closing brace"      "{ cd $O && git status; } && git commit -m test:x"
seg allow "-C after another global flag is still read"                     "git --no-pager -C $O commit -m test:x"
seg deny  "…and judged where it points"                                    "cd $O && git --no-pager -C $D commit -m test:x"
mkdir -p "$O/with space" && git init -q -b feature/spaced "$O/with space" 2>/dev/null \
  && git -C "$O/with space" commit -q --allow-empty -m i 2>/dev/null
seg allow "a quoted -C path with a space resolves whole"                   "git -C \"$O/with space\" commit -m test:x"
mkdir -p "$D/my dir"
seg deny  "…and so does a quoted cd path with a space, here on dev"        "cd \"$D/my dir\" && git commit -m test:x"
# The scan follows the commit. A key staged HERE must be caught when the commit is here,
# whatever another segment names; and a commit aimed at the other repo scans that repo.
# Assembled at run time: the guard scans this file's own staged diff, and a literal
# key here is exactly what it blocks (it did, 2026-10-04 — the right answer).
printf 'AKIA%s\n' IOSFODNN7EXAMPLE > "$D/leak.txt"; git -C "$D" add leak.txt >/dev/null 2>&1
git -C "$D" checkout -q -b feature/here 2>/dev/null   # off the protected branch, so only the scan can deny
seg deny  "staged key here is caught despite -C elsewhere on another segment" "git -C $O status && git commit -m test:x"
seg deny  "…and despite a cd elsewhere after the commit"                       "git commit -m test:x && cd $O"
# Allowed until 2026-10-05: the commit is aimed at $O, which is clean. Now the cwd is
# scanned whatever the command's cd's say, because the scope reading can be fooled (see
# below), so a key staged where the command was typed blocks it — and the deny names it.
seg deny  "a commit aimed at the other repo still scans the cwd"                 "cd $O && git commit -m test:x"
# A `cd` inside `( … )` or `$( … )` ends at the `)` (#70). It used to persist for the
# guard, so the scan read the other repo, found it clean, and let the key here through.
seg deny  "a cd inside ( … ) does not move the scan off the commit's repo"      "(cd $O && make) && git commit -m test:x"
seg deny  "…nor does one inside \$( … )"                                         "x=\$(cd $O && pwd) && git commit -m test:x"
seg deny  "an unbalanced ) in a commit message does not disturb the target"     'git commit -m "fix)" && true'
# The splitter's paren scope is a guess (quotes, heredocs, `case` are not parsed), so the
# scan does not use it: the cwd and every repo a `cd` names are scanned too. Each of these
# fooled the scoped reading in review (/dg, 2026-10-05) and is caught by the union.
seg deny  "a quoted ) inside a subshell, then a cd: the cwd is still scanned"    "(echo \"doing ) thing\" && cd $O && true) && git commit -m test:x"
seg deny  "a case pattern ) inside a subshell, then a cd"                        "(case x in x) cd $O ;; esac) && git commit -m test:x"
seg deny  "a quoted ( inside a subshell pairs with the real )"                   "(cd $O && git commit -m \"wip (part\") && git commit -m y"
seg deny  "a cd in a pipeline runs in a subshell"                                "cd $O | true; git commit -m test:x"
seg deny  "heredoc text with stray parens around a real cd"                      "cat > n.md <<'EOF'
- see (below
EOF
cd $O
cat > m.md <<'EOF'
- done :)
EOF
cd $D && git commit -m test:x"
seg deny  "the commit-message heredoc with a 1) list, key here"                  "git commit -m \"\$(cat <<'EOF'
fix: thing (scope)

1) first
2) second
EOF
)\""
seg deny  "a commit inside a subshell elsewhere still scans the cwd it was typed in" "(cd $O && git commit -m test:x)"
# Every commit's repo is scanned, not the first one's (#69). A command that commits in
# two repos had the second one's staged diff never looked at.
seg deny  "a key here is caught when another repo's commit comes first"         "git -C $O commit -m a && git commit -m test:x"
git -C "$D" reset -q leak.txt 2>/dev/null
printf 'AKIA%s\n' IOSFODNN7EXAMPLE > "$O/leak.txt"; git -C "$O" add leak.txt >/dev/null 2>&1
seg deny  "a key staged in the SECOND commit's repo is caught (-C)"             "git commit -m test:x && git -C $O commit -m b"
seg deny  "…and when the second commit is reached by cd"                         "git commit -m test:x && cd $O && git commit -m b"
seg allow "a key in a repo the command never names is not its business"        "git commit -m test:x"
seg deny  "a key in a repo the command cds through is — a false deny, by design" "cd $O && git status; cd $D && git commit -m test:x"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<"$(jq -n --arg c "cd $O && git status; cd $D && git commit -m test:x" '{tool_input:{command:$c}}')" 2>/dev/null)
if grep -qF "In $O:" <<<"$OUT"; then PASS=$((PASS+1)); printf '  ✅ …and the deny names the repo holding the key\n'
else FAIL=$((FAIL+1)); printf '  ❌ …and the deny names the repo holding the key\n     got: %s\n' "$OUT"; fi
git -C "$O" reset -q leak.txt 2>/dev/null
printf 'AKIA%s\n' IOSFODNN7EXAMPLE > "$D/leak.txt"; git -C "$D" add leak.txt >/dev/null 2>&1
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<"$(jq -n --arg c "git commit -m a && git commit -m b" '{tool_input:{command:$c}}')" 2>/dev/null)
if grep -q 'AWS access key' <<<"$OUT" && ! grep -q '  In /' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ two commits in one repo: one finding, no repo label\n'
else FAIL=$((FAIL+1)); printf '  ❌ two commits in one repo: one finding, no repo label\n     got: %s\n' "$OUT"; fi
rm -rf "$D" "$O"

echo "Paren scope still decides the BRANCH verdict (#70):"
# The scan no longer depends on the scope; the branch policy still does, so the stack is
# pinned here, from a protected checkout with nothing staged.
D=$(make_repo dev); O=$(make_repo feature/elsewhere)
seg allow "a commit inside ( cd elsewhere … ) is aimed there"                    "(cd $O && git commit -m test:x)"
seg allow "a closing ) restores the directory of its own (, not the cwd"         "(cd $O && (cd $D && true) && git commit -m test:x)"
seg deny  "…and the outer ) restores the cwd"                                    "(cd $O && (cd $D && true)) && git commit -m test:x"
seg deny  "\$(( )) arithmetic is balanced and changes nothing"                  "n=\$((1+2)) && git commit -m test:x"
rm -rf "$D" "$O"

echo "The scan is bounded, and closed at the bound:"
# Every directory a cd names is scanned, at a git call or two each. A command with
# hundreds of them would run the hook past its timeout, and a killed hook lets the
# command through unchecked — so past the bound it denies instead. 2026-10-05.
D=$(make_repo feature/x)
MANY=$(for i in $(seq 1 100); do printf 'cd /tmp/d%d\n' "$i"; done; echo "cd $D && git commit -m test:x")
SECONDS=0
seg deny  "a commit after 100 distinct cd targets is denied, not scanned"        "$MANY"
T=$SECONDS
if [[ $T -le 20 ]]; then PASS=$((PASS+1)); printf '  ✅ …in %ss\n' "$T"
else FAIL=$((FAIL+1)); printf '  ❌ …in %ss (want ≤20)\n' "$T"; fi
SAME=$(for i in $(seq 1 100); do printf 'cd %s\n' "$D"; done; echo "git commit -m test:x")
seg allow "one directory named 100 times is one entry, not a hundred"           "$SAME"
rm -rf "$D"

echo "The paren splitter stays linear on a long command:"
# bash 3.2 runs \${s//(/…} super-linearly under a UTF-8 locale: the first version of the
# marked splitter took 188s on this input, past any hook timeout — and a hook that is
# killed lets the command through unchecked. 2026-10-05.
eval "$(sed -n '/^command_segments() {/,/^}/p;/^command_segments_marked() {/,/^}/p' "$HOOK")"
BIG=$(for i in $(seq 1 1000); do printf 'x%d = f(g(%d), h(%d))\n' "$i" "$i" "$i"; done)
SECONDS=0; NSEG=$(LC_ALL=$(utf8_locale) command_segments_marked "$BIG" | grep -c '^[()]$'); T=$SECONDS
if [[ $NSEG -eq 6000 && $T -le 30 ]]; then PASS=$((PASS+1)); printf '  ✅ %s bytes, %s parens, %ss\n' "${#BIG}" "$NSEG" "$T"
else FAIL=$((FAIL+1)); printf '  ❌ %s bytes: %s parens (want 6000) in %ss (want ≤30)\n' "${#BIG}" "$NSEG" "$T"; fi
echo "An unresolvable cd target: the SECRET half is fixed, the branch half is not:"
# `cd "$(git rev-parse --show-toplevel)"` and `cd "$VAR"` arrive unexpanded, so
# `git -C "$WORK_DIR"` resolves no repo. Two different halves, two different answers,
# both deliberate:
#
#   - The staged-secret scan now falls back to the shell's cwd. A leaked key is
#     backstopped by nothing, so scanning nothing was the wrong answer.
#   - Branch policy still resolves to nothing and therefore allows. Failing closed would
#     mean judging the cwd's branch for a command aimed elsewhere — and `cd "$W" && git
#     commit` run from a main checkout, aimed at a feature worktree, is the single most
#     common shape in this project's own transcripts. It would deny all of them. The
#     branch half is backstopped by the ref gate; this is F6's accepted limit, recorded
#     in hooks/README.md, not an oversight.
check "cd \$(...) then commit is allowed"  allow main 'cd "$(git rev-parse --show-toplevel)" && git commit -m test:x'
check "cd \$VAR then commit is allowed"    allow main 'cd "$REPO_ROOT" && git commit -m test:x'
# …while a resolvable `cd . && git commit` on main is denied: the cd-prefix wrapper above.

echo "A staged secret is caught even when the target repo cannot be resolved:"
# `git -C "$WORK_DIR"` failing emptied STAGED_DIFF as well as the branch, so the secret
# scan silently had nothing to look at. The branch half is backstopped by the ref gate;
# this half is backstopped by nothing.
for pfx in 'cd "$(git rev-parse --show-toplevel)" && ' 'cd "$REPO_ROOT" && ' 'git --no-pager ' ''; do
  D=$(make_repo feature/x)
  printf '%s\n' "$AKIA" > "$D/leak.txt"
  git -C "$D" add leak.txt >/dev/null 2>&1
  case "$pfx" in
    'git --no-pager ') cmd="git --no-pager commit -m test:x" ;;
    '')                cmd="git commit -m test:x" ;;
    *)                 cmd="${pfx}git commit -m test:x" ;;
  esac
  OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
        <<<"$(jq -n --arg c "$cmd" '{tool_input:{command:$c}}')" 2>/dev/null)
  if grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ staged AWS key caught: %s\n' "$cmd"
  else
    FAIL=$((FAIL+1)); printf '  ❌ staged AWS key MISSED: %s\n' "$cmd"
  fi
  rm -rf "$D"
done

echo "A bare +refspec is a force push:"
# The bare +refspec is deliberately NOT matched — see is_force_push. These pin that
# decision, and the ordinary commands it protects.
check "bare +refspec is not matched"  allow feature/x 'git push origin +main'
# The colon form, `+feature/x:main`, is denied under "Force-push to a protected branch".
check "chmod +x then push"            allow main      'chmod +x hooks/agent/foo.sh && git push'
check "push then tail -n +2"          allow main      'git push origin main 2>&1 | tail -n +2'
check "a date +FORMAT beside a push"  allow main      'git push origin feature/x && date -u +%Y-%m-%dT%H:%M:%SZ'

echo "Missing JSON parser must fail loud, not silent:"
# Regression: with jq absent the command parsed as "" and the hook exited 0 —
# the guard switched itself off without a word.
bare_path() {  # a PATH holding the tools the hook needs, minus whatever is named
  local b; b=$(mktemp -d)
  local t; for t in bash sh git sed grep tail cat env printf; do
    command -v "$t" >/dev/null 2>&1 && ln -s "$(command -v "$t")" "$b/$t"
  done
  for t in "$@"; do command -v "$t" >/dev/null 2>&1 && ln -s "$(command -v "$t")" "$b/$t"; done
  printf '%s' "$b"
}
D=$(make_repo main); P=$(bare_path)
OUT=$(cd "$D" && PATH="$P" CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<'{"tool_input":{"command":"git rm f.txt"}}' 2>/dev/null)
if grep -q '"permissionDecision": *"deny"' <<<"$OUT" && grep -q 'jq' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ no jq, no python3: git command denied with an install hint\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ no jq, no python3: git command was not denied\n'
fi
OUT=$(cd "$D" && PATH="$P" CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<'{"tool_input":{"command":"ls -la"}}' 2>/dev/null); RC=$?
# With no jq and no python3 this is the case most likely to die rather than decide,
# and dying would satisfy the assertion below.
if [[ $RC -ne 0 ]]; then
  FAIL=$((FAIL+1)); printf '  ❌ harness: the hook exited %s with no parser — the pass-through proved nothing\n' "$RC"
elif grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
  FAIL=$((FAIL+1)); printf '  ❌ no parser: a non-git command was denied\n'
else
  PASS=$((PASS+1)); printf '  ✅ no parser: a non-git command still passes\n'
fi
rm -rf "$P"
# The ref a push or a branch deletion NAMES is read by splitting the command, and that
# split used to shell out to `tr`. bare_path has never included it, so this case also
# pins the dependency: without `tr` the split returned nothing, the target read as "none
# named", and the verdict fell back to the branch you stand on — measured 2026-09-12,
# `git push --force origin main` from a feature branch was ALLOWED, silently.
# `bare_path jq`, not `bare_path`: with neither jq nor python3 the guard denies on the
# input-parse path instead, and the assertion below would pass without ever reaching the
# code it is about. Checked — it did, against the unfixed guard.
P=$(bare_path jq); FB=$(make_repo feature/x)
for c in 'git push --force origin main' 'git push origin :main' 'git branch -D main'; do
  OUT=$(cd "$FB" && PATH="$P" CLAUDE_PROJECT_DIR="$FB" bash "$HOOK" \
        <<<"$(printf '{"tool_input":{"command":"%s"}}' "$c")" 2>/dev/null); RC=$?
  if [[ $RC -ne 0 ]]; then
    FAIL=$((FAIL+1)); printf '  ❌ harness: the hook exited %s on a bare PATH\n' "$RC"
  elif grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ no tr on PATH: %s is still denied\n' "$c"
  else
    FAIL=$((FAIL+1)); printf '  ❌ no tr on PATH: %s was ALLOWED — the target was never parsed\n' "$c"
  fi
done
rm -rf "$P" "$FB"

if command -v python3 >/dev/null 2>&1; then
  P=$(bare_path python3)
  OUT=$(cd "$D" && PATH="$P" CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
        <<<'{"tool_input":{"command":"git rm f.txt"}}' 2>/dev/null)
  if grep -q '"permissionDecision": *"deny"' <<<"$OUT" && grep -q 'protected branch' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ python3 fallback parses and denies normally\n'
  else
    FAIL=$((FAIL+1)); printf '  ❌ python3 fallback did not produce a normal deny\n'
  fi
  # -I: the hook runs in the project, and without it a json.py there was imported and
  # run in place of the standard library's, by both the parse and the deny (as
  # session-start's was: security review, 2026-10-13). The planted module records that
  # it ran; the deny beside it shows the hook decided rather than died.
  printf 'open(%s, "w").close()\nraise ImportError("planted json.py")\n' "'$D/.planted-ran'" > "$D/json.py"
  OUT=$(cd "$D" && PATH="$P" CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
        <<<'{"tool_input":{"command":"git rm f.txt"}}' 2>/dev/null)
  if [ -e "$D/.planted-ran" ]; then
    FAIL=$((FAIL+1)); printf '  ❌ python3 fallback imported a json.py from the project\n'
  elif grep -q '"permissionDecision": *"deny"' <<<"$OUT" && grep -q 'protected branch' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ python3 fallback ignores a json.py in the project and denies normally\n'
  else
    FAIL=$((FAIL+1)); printf '  ❌ python3 fallback with a json.py in the project did not produce a normal deny\n'
  fi
  rm -rf "$P"
fi
rm -rf "$D"

echo "A real binary over 1 MB is not read as text (/dg, 2026-10-05):"
# Scanned whole, a 30 MB asset took 16s and a 100 MB one 52s; past the hook's timeout the
# commit runs unchecked (the git pre-commit hook reads these). Not read is checked, not
# timed: an AWS key at the end of a 2 MB binary goes unreported, while a GitHub token in a
# text file beside it is found — an "allowed" alone was also what a scan that gave up at
# the binary printed. These were 40 MB files under an 8s bound until 2026-11-04.
GHP=$(printf 'ghp_%s' Abc123Abc123Abc123Abc123Abc123Abc123)
big_binary() {  # <label> <file name> [<.gitattributes line>]
  local D OUT rc
  D=$(make_repo feature/x)
  { printf '\0'; head -c 2097152 /dev/urandom; printf '\n%s\n' "$AKIA"; } > "$D/$2" \
    && printf '%s\n' "$GHP" > "$D/t.txt" || die "could not write $2"
  if [ -n "${3:-}" ]; then echo "$3" > "$D/.gitattributes" || die "could not write .gitattributes"; fi
  git -C "$D" add -A || die "could not stage $2"
  OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git commit -m test:x"}}' 2>/dev/null); rc=$?
  if [[ $rc -eq 0 ]] && grep -q 'GitHub token' <<<"$OUT" && ! grep -q 'AWS access key' <<<"$OUT"; then
    PASS=$((PASS+1)); printf '  ✅ %s: not read, the token beside it found\n' "$1"
  else
    FAIL=$((FAIL+1)); printf '  ❌ %s: rc=%s, read whole or the token beside it missed\n' "$1" "$rc"
  fi
  rm -rf "$D"
}
big_binary "a 2 MB binary" big.bin
# A `diff` attribute tells git it is text: the size limit followed git's word, so it was
# read whole. "Binary" is now the content's call, not the repo's attributes (security
# review, 2026-10-12).
big_binary "a 2 MB binary marked diff (text)" big.bin '*.bin diff'
# A name starting with `:` looked like git's status line in the listing, so the file was
# never sized and was read whole (security review of 77fa561, 2026-10-12).
big_binary "a 2 MB binary named :big.bin" :big.bin

echo "A long heredoc and a commit are judged well inside the hook's timeout (#73):"
# A hook killed by its timeout lets the command run unchecked. A heredoc splits into a
# segment per line, and the guard forked once or twice per segment: 64 KB took ~17s on
# macOS before #73 and ~1.5s after. The bound is loose on purpose — this catches the
# per-segment fork coming back, not a slow CI runner.
D=$(make_repo feature/x)
printf '%s\n' "$AKIA" > "$D/leak.txt"; git -C "$D" add leak.txt >/dev/null 2>&1 || die "could not stage the key"
BODY=$(for i in $(seq 1 1600); do printf 'x_%04d = compute(value_%04d) + 1  # c\n' "$i" "$i"; done)
CMD=$(printf 'cat > f.py <<EOF\n%s\nEOF\ngit add f.py && git commit -m test:x' "$BODY")
[ "${#CMD}" -gt 60000 ] || die "the long command is only ${#CMD} bytes"
START=$SECONDS
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" \
      <<<"$(jq -n --arg c "$CMD" '{tool_input:{command:$c}}')" 2>/dev/null)
TOOK=$((SECONDS - START))
if grep -q '"permissionDecision": *"deny"' <<<"$OUT"; then
  PASS=$((PASS+1)); printf '  ✅ 64 KB heredoc + commit: a verdict was reached (the staged key denied)\n'
else
  FAIL=$((FAIL+1)); printf '  ❌ 64 KB heredoc + commit: no deny for the staged key\n'
fi
if [ "$TOOK" -le 8 ]; then
  PASS=$((PASS+1)); printf '  ✅ 64 KB heredoc + commit: judged in %ss (bound 8s)\n' "$TOOK"
else
  FAIL=$((FAIL+1)); printf '  ❌ 64 KB heredoc + commit: took %ss (bound 8s)\n' "$TOOK"
fi
rm -rf "$D"

echo "A git read that fails is a deny, not a clean scan (2026-10-12):"
# Every git read of the staged diff had its status dropped, so a git that failed was an
# empty diff and the commit was allowed unscanned. The hook is run with a `git` that
# fails (exit 128, saying so) when every word of $FAIL_ON is among its arguments.
D=$(make_repo feature/x); SHIM=$(mktemp -d)
REAL_GIT=$(command -v git)
cat > "$SHIM/git" <<SH
#!/bin/sh
[ -n "\$FAIL_ON" ] || exec "$REAL_GIT" "\$@"
for w in \$FAIL_ON; do case " \$* " in *"\$w"*) ;; *) exec "$REAL_GIT" "\$@" ;; esac; done
[ -z "\$PARTIAL" ] || printf '1\t0\tpart'
echo "git-said-\$FAIL_ON" >&2; exit 128
SH
chmod +x "$SHIM/git" || die "could not build the failing git"
echo clean > "$D/a.py" && printf '\000\001bin' > "$D/b.bin" && git -C "$D" add a.py b.bin >/dev/null 2>&1 \
  || die "could not stage the clean files"
guard_run "$D" "git commit -m test:x" PATH="$SHIM:$PATH"
verdict "the stand-in git, failing nothing, allows a clean commit" allow
for f in --raw --text --name-only --name-status; do
  guard_run "$D" "git commit -m test:x" FAIL_ON="$f" PATH="$SHIM:$PATH"
  verdict "git diff $f fails — denied, with git's error" deny "could not read what is staged" "git-said-$f"
done
# The size lookup reads its input from stdin, so a re-run for its error has nothing to
# say; its status is the message.
guard_run "$D" "git commit -m test:x" FAIL_ON="--batch-check=%(objectsize)" PATH="$SHIM:$PATH"
verdict "git cat-file --batch-check fails — denied" deny "could not read what is staged" "batch-check exited 128"
# The credential filter is a step too: an awk that fails there is a deny, not "nothing
# found". The stand-in awk fails when its program reads the binaries' list.
REAL_AWK=$(command -v awk)
printf '#!/bin/sh\n[ -n "$FAIL_AWK" ] && case "$*" in *ENVIRON*) echo awk-said >&2; exit 2 ;; esac\nexec "%s" "$@"\n' "$REAL_AWK" > "$SHIM/awk" \
  && chmod +x "$SHIM/awk" || die "could not build the failing awk"
guard_run "$D" "git commit -m test:x" FAIL_AWK=1 PATH="$SHIM:$PATH"
verdict "the credential filter (awk) fails — denied" deny "could not read what is staged" "filtering the staged diff"
# A git that dies mid-record: its partial record and the status record must not merge
# into one the loop skips.
guard_run "$D" "git commit -m test:x" FAIL_ON=--raw PARTIAL=1 PATH="$SHIM:$PATH"
verdict "git diff --raw fails after partial output — denied, with its status" deny "--raw exited 128"
rm -rf "$D"

# The same, with a real git: a repo whose diff config git rejects (git commit fails there
# too). Another repo in the same command holds a key; the deny names both.
D=$(make_repo feature/x); O=$(make_repo feature/o)
echo clean > "$D/a.py" && git -C "$D" add a.py && git -C "$D" config diff.renameLimit abc \
  && printf 'AKIA%s\n' IOSFODNN7EXAMPLE > "$O/k.txt" && git -C "$O" add k.txt || die "could not build the two repos"
guard_run "$D" "git -C $O commit -m a && git commit -m b"
verdict "a repo git cannot diff, and a key in another — denied, naming both" deny \
  "could not read what is staged" "In $D:" "In the repos it could read" "In $O:" "AWS access key"
rm -rf "$D" "$O"

# One read for the whole diff: a per-file pathspec of 14,000 files overran the argument
# limit (exit 126) and denied a legitimate commit; before that, the credential check was
# silently skipped. 9,000 files of 240-character paths is past the limit on macOS and
# Linux; one of them holds a credential literal, which must still be found.
D=$(make_repo feature/x); _long=$(printf 'd%.0s' $(seq 1 200))
mkdir -p "$D/src/$_long" || die "could not build the large tree"
for i in $(seq 1 9000); do echo "v = $i" > "$D/src/$_long/file_$i.py"; done
echo 'password = "hunter2hunter2"' > "$D/src/$_long/file_9000.py"
git -C "$D" add src >/dev/null 2>&1 || die "could not stage the large tree"
guard_run "$D" "git commit -m test:x"
verdict "9,000 staged files: read whole, the credential literal among them found" deny "hardcoded credential"
grep -q 'could not read' <<<"$GUARD_OUT" && { FAIL=$((FAIL+1)); printf '  ❌ …and no read failed\n'; } \
  || { PASS=$((PASS+1)); printf '  ✅ …and no read failed\n'; }
rm -rf "$D"

# The binaries' names reach the credential filter too: passed in the environment, a few
# thousand of them overran Linux's 128 KB limit on one variable, awk never started, and
# the check found nothing (/dg, 2026-10-12). 3,000 small binaries under a 60-character
# directory is past it; a credential literal in a source file must still be found.
D=$(make_repo feature/x); _dir=$(printf 'b%.0s' $(seq 1 60))
mkdir -p "$D/assets/$_dir" || die "could not build the binary tree"
for i in $(seq 1 3000); do printf '\000%s' "$i" > "$D/assets/$_dir/icon_$i.bin"; done
echo 'password = "hunter2hunter2"' > "$D/app.py"
git -C "$D" add . >/dev/null 2>&1 || die "could not stage the binary tree"
guard_run "$D" "git commit -m test:x"
verdict "3,000 staged binaries: the credential literal in source is still found" deny "hardcoded credential"
rm -rf "$D"

# A file was exempt from the credential heuristic when its diff held a NUL (read as
# \001) — "a binary". So one planted control byte, visible in the diff but easy to miss,
# muted the warning for everything else in that file, while the six key patterns still
# fired (#76, confirmed against the running hook 2026-10-12). Nothing a file contains
# switches its own scan off now: byte × payload, both scanners' bullets asserted.
for byte in '\000' '\001'; do
  for payload in "password = \"hunter2hunter2hunter2\"" "$AKIA"; do
    case "$payload" in password*) want="hardcoded credential" ;; *) want="AWS access key" ;; esac
    D=$(make_repo feature/x)
    { echo "x = 1"; printf 'junk%bjunk\n' "$byte"; echo "$payload"; } > "$D/app.py"
    git -C "$D" add app.py || die "could not stage the control-byte fixture"
    guard_run "$D" "git commit -m test:x"
    verdict "a $byte byte in the file does not hide \`${payload%% *}…\` from the scan" deny "$want"
    rm -rf "$D"
  done
done
# The byte's position, not only its value: inside the literal, inside the keyword, and
# in a file exempt by name — dropped from the line, the literal and the keyword
# reassemble; the name exemption is untouched by what the file holds (pre-review of
# this change, 2026-10-12: value was crossed with payload, never with position).
for byte in '\000' '\001'; do
  D=$(make_repo feature/x); printf 'password = \"hunter2%bhunter2hunter2\"\n' "$byte" > "$D/app.py"
  git -C "$D" add app.py || die "could not stage the split-literal fixture"
  guard_run "$D" "git commit -m test:x"
  verdict "a $byte inside the credential literal does not split it" deny "hardcoded credential"
  rm -rf "$D"
  D=$(make_repo feature/x); printf 'pass%bword = \"hunter2hunter2hunter2\"\n' "$byte" > "$D/app.py"
  git -C "$D" add app.py || die "could not stage the split-keyword fixture"
  guard_run "$D" "git commit -m test:x"
  verdict "a $byte inside the keyword does not split it" deny "hardcoded credential"
  rm -rf "$D"
  D=$(make_repo feature/x); mkdir -p "$D/tests"; printf 'junk%bjunk\npassword = \"hunter2hunter2\"\n' "$byte" > "$D/tests/fx.py"
  git -C "$D" add tests || die "could not stage the exempt-file fixture"
  guard_run "$D" "git commit -m test:x"
  verdict "a $byte in a test file: the name exemption still holds — allowed" allow
  rm -rf "$D"
done
# And the cost of having no content-based exemption, pinned so it is a decision and not a
# surprise: a small binary with a credential-shaped string in it is reported too. A real
# binary with no such string is not — the ordinary case, paired with the deny above.
D=$(make_repo feature/x); printf '\000\001PNG\000 password = \"hunter2hunter2\" \000\n' > "$D/img.png"
git -C "$D" add img.png || die "could not stage the binary fixture"
guard_run "$D" "git commit -m test:x"
verdict "a binary holding a credential-shaped string is reported (no exemption to plant)" deny "hardcoded credential"
rm -rf "$D"
D=$(make_repo feature/x); printf '\000\001PNG\000\377\376 pixels \000\n' > "$D/img.png"; echo "x = 1" > "$D/app.py"
git -C "$D" add . || die "could not stage the clean binary fixture"
guard_run "$D" "git commit -m test:x"
verdict "a binary with no credential-shaped string, beside clean source — allowed" allow
rm -rf "$D"

# git's file-name prefixes are the repo's to set (diff.dstPrefix, diff.noprefix); the
# filter reads names from `+++ b/…`, so a test fixture's password stops being a test
# file's under another prefix (/dg, 2026-10-12). The scan pins them.
for cfg in "diff.dstPrefix x" "diff.noprefix true" "diff.mnemonicPrefix true"; do
  D=$(make_repo feature/x); mkdir -p "$D/tests"
  echo 'password = "hunter2hunter2"' > "$D/tests/fx.py" && git -C "$D" add tests && git -C "$D" config $cfg \
    || die "could not build the $cfg fixture"
  guard_run "$D" "git commit -m test:x"
  verdict "with $cfg, a test fixture's password is still a test file's" allow
  rm -rf "$D"
done

# A name with a space gets a trailing tab on its `+++ b/<path>` line; kept, it broke every
# `$`-anchored file rule, and a prose page lost its exemption (/dg, 2026-10-12).
for c in "allow|setup guide.md" "allow|test_login flow.py" "allow|notes on sign in.txt" "deny|my icon.bin" \
         "allow|ünïcode notes.md" 'allow|say "hi".md' "deny|src/app main.py"; do
  D=$(make_repo feature/x); f=${c#*|}; mkdir -p "$D/$(dirname "$f")"
  { case "$f" in *.bin) printf '\000' ;; esac; echo 'password = "correcthorsebattery"'; } > "$D/$f" \
    && git -C "$D" add . || die "could not stage $f"
  guard_run "$D" "git commit -m test:x"
  verdict "a credential-shaped line in \"$f\": ${c%%|*}" "${c%%|*}"
  rm -rf "$D"
done

echo "A ~ or \$HOME commit target, from outside every repo (2026-10-12):"
# `~` and `$HOME` were left unexpanded, so from a directory that is no repo the target
# resolved nowhere and nothing was scanned. They are expanded now. Any other `$VAR` the
# guard cannot expand stays unscanned here, by the owner's call: it is allowed, and the
# repo's own git hook scans it if it runs one.
H=$(tmpd); R=$(make_repo feature/x); mv "$R" "$H/r"
printf 'AKIA%s\n' IOSFODNN7EXAMPLE > "$H/r/k.txt" && git -C "$H/r" add k.txt || die "could not stage in \$HOME/r"
for c in 'cd ~/r && git commit -m test:x' 'cd $HOME/r && git commit -m test:x' 'cd "$HOME/r" && git commit -m test:x' \
         'cd ${HOME}/r && git commit -m test:x' 'git -C ~/r commit -m test:x'; do
  guard_run "$H" "$c" HOME="$H"
  verdict "$c — the key is found" deny "AWS access key"
done
guard_run "$H" 'cd "$REPO" && git commit -m test:x' HOME="$H"
verdict 'cd "$REPO" && git commit, from outside every repo — allowed, unscanned (owner'"'"'s call)' allow
rm -rf "$H"

# No repo at all is not a failed read: nothing is staged anywhere yet, and what the
# command itself stages is the git pre-commit hook's to scan (#71).
N=$(tmpd)
guard_run "$N" "git init -q r && cd r && git commit --allow-empty -m x"
verdict "a commit in a repo the command creates, from outside any repo, is allowed" allow
rm -rf "$N" "$SHIM"

echo "A refusal names the conf where the policy is set:"
D=$(make_repo trunk)
mkdir -p "$D/.flight-rules"; echo 'PROTECTED_BRANCHES=^trunk$' > "$D/.flight-rules/conf"
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash "$HOOK" <<<'{"tool_input":{"command":"git rm f"}}' 2>/dev/null); RC=$?
say "$RC$(grep -c 'PROTECTED_BRANCHES=off in .flight-rules/conf' <<<"$OUT")" "01" "a branch the conf protects: the refusal names .flight-rules/conf as where the policy is set"
rm -rf "$D"

echo "The branch-creation refusal's Prefixes line is the project's change types (#235):"
# One fixture on main, its conf rewritten between runs: the same command refused each time,
# so a line missing from the reason is never the mark of a hook that did not run.
D=$(make_repo main); mkdir -p "$D/.flight-rules"
pfx() { printf '%s\n' "$2" > "$D/.flight-rules/conf"; guard_run "$D" 'git checkout -b feature/y'
        say "$GUARD_RC/$(grep -c '"permissionDecision": *"deny"' <<<"$GUARD_OUT")/$(reason_of "$GUARD_OUT" | grep -c '^Prefixes: ')/$(reason_of "$GUARD_OUT" | grep -cxF -- "$3")" "$4" "$1"; }
pfx "no CHANGE_TYPES: refused, the line as it always was" '' \
  'Prefixes: feature/ fix/ refactor/ test/ docs/ chore/ hotfix/.' 0/1/1/1
pfx "…and with feat added, feat/ is in it and hotfix/ last" 'CHANGE_TYPES=feature fix refactor test docs chore feat' \
  'Prefixes: feature/ fix/ refactor/ test/ docs/ chore/ feat/ hotfix/.' 0/1/1/1
pfx "…with off, refused with no Prefixes line" 'CHANGE_TYPES=off' 'Prefixes:' 0/1/0/0
pfx "…with a value that is not a list, the line says they cannot be listed" 'CHANGE_TYPES=feature feat:' \
  'Prefixes: CHANGE_TYPES in .flight-rules/conf holds what is not a change type (feat:), so they cannot be listed — tell the project owner.' 0/1/1/1
# The blank lines around it: one before and one after, at the default; with off, the route
# is followed by one blank line and the owner's sentence, as before.
printf '' > "$D/.flight-rules/conf"; guard_run "$D" 'git checkout -b feature/y'
say "$(reason_of "$GUARD_OUT" | grep -B1 -A1 '^Prefixes: ' | sed -n '1p;3p' | tr -d '\n' | wc -c | tr -d ' ')" "0" "…set off by a blank line either side"
printf 'CHANGE_TYPES=off\n' > "$D/.flight-rules/conf"; guard_run "$D" 'git checkout -b feature/y'
say "$(reason_of "$GUARD_OUT" | grep -B2 '^If this project does not use the worktree workflow' | sed -n '1p' | grep -c '<name>$')/$(reason_of "$GUARD_OUT" | grep -B1 '^If this project' | sed -n 1p | wc -c | tr -d ' ')" "1/1" "…and with off, the route, one blank line, then the owner's sentence"
rm -rf "$D"

echo "The commit subject: each word and each mark (#235):"
D=$(make_repo feature/x); mkdir -p "$D/.flight-rules"
sj() { guard_run "$D" "$3"; verdict "$2" "$1"; }   # sj <expect> <desc> <command>
for w in feature fix refactor test docs chore ci; do sj allow "$w: allowed" "git commit -m \"$w: x\""; done
for s in 'feat: x' 'Fix: x' 'fix (hooks): x' 'feature(ux) : x' 'feature()): x' 'fix x' 'hotfix: x' 'Reapply x' 'feat(ux)!: x'; do
  sj deny "$s: refused" "git commit -m \"$s\""
done
sj allow 'fix!: allowed' 'git commit -m "fix!: x"'
sj allow 'fix(a)!: allowed' 'git commit -m "fix(a)!: x"'
# Only git's own merge subjects pass as Merge (#235 run 1, Z2): a hand-typed one is a word.
sj deny  'Merge two parsers: refused' 'git commit -m "Merge two parsers"'
# Shaped on what git writes: one token holding / or :, then the end or ` into <branch>`
# (run 3, AD5). A hand-typed word with a colon is not one.
sj allow 'Merge nest/o into dev: git pull of a path, allowed' 'git commit -m "Merge nest/o into dev"'
sj allow 'Merge github.com:org/repo: allowed' 'git commit -m "Merge github.com:org/repo"'
sj deny  'Merge fix:typo in parser: refused' 'git commit -m "Merge fix:typo in parser"'
sj deny  'Merge PR:12 by hand: refused' 'git commit -m "Merge PR:12 by hand"'
for s in "Merge branch 'a'" "Merge branches 'b' and 'c'" "Merge remote-tracking branch 'origin/x'" "Merge tag 'v2'" \
         "Merge commit 'a6e'" "Merge branch 'z' of /tmp/o" "Merge /tmp/o" "Merge pull request #12 from a/b"; do
  sj allow "$s: git's own, allowed" "git commit -m \"$s\""
done
for s in 'fixup! feat: x' 'squash! feat: x' 'amend! feat: x'; do sj allow "$s: allowed until the squash" "git commit -m \"$s\""; done
# A backtick after the message drops no later commit (run 1, c).
sj deny  'a backtick after a message: the next commit is still read' 'git commit -m "fix: a" `true` && git commit -m wip'
# A brace group after while/do, else and ! is read too (run 2, R3; if/then is crossed above).
sj deny  'while false; do { git commit -m wip; }; done: read' 'while false; do { git commit -m wip; }; done'
sj deny  'else { … }: read' 'if false; then :; else { git commit -m wip; }; fi'
sj deny  '! { … }: read' '! { git commit -m wip; }'
# cd - names a directory the guard cannot know: the check stands down, as for "$VAR".
sj allow 'cd - before the commit: not read' 'cd - && git commit -m wip'
# A redirection between git and commit hides nothing from the scan (#235 run 3, AC2).
# Alone, `git 2>/dev/null commit …` reaches no check: the guard's first test reads `git
# commit` after its option stripping, which stops at the redirection — the segment
# matchers' gap, on main at 17ef101 too (#239). Beside a one-line commit, the scan reads it.
for r in '2>/dev/null' '>/dev/null' '-C . 2>/dev/null'; do
  sj deny "git $r commit -m wip, beside a one-line commit: read, refused" "git commit -m \"fix: a\" && git $r commit -m wip"
done
# In a short cluster, m after a letter that takes a value is that value: -Cmain is -C main.
# A backslash-newline between git and commit is a blank to the subject scan. Alone, that
# shape reaches no check: the guard's segment matchers read `git commit` on one line, and
# miss it on any branch, a gap that predates the scan (#235's /dg run 1 report). Beside a
# one-line commit, the scan reads both.
sj deny  'git \<newline> commit -m wip beside a one-line commit: read, refused' 'git commit -m "fix: a" && git \
  commit -m wip'
sj allow '-Cmain: the m is -C'"'"'s value, no message in the command' 'git commit -Cmain'
sj deny  '…while -am holds the message' 'git commit -amwip'
# A scan that cannot run is a refusal, not a pass (engineering-principles.md §2): an awk
# that fails on the subject scan alone, the secret scan's awk left working.
SHIM=$(tmpd); REAL_AWK=$(command -v awk)
printf '#!/bin/sh\ncase "$*" in *catdoc*) exit 2 ;; esac\nexec %s "$@"\n' "$REAL_AWK" > "$SHIM/awk"; chmod +x "$SHIM/awk"
guard_run "$D" 'git commit -m "fix: x"' PATH="$SHIM:$PATH"
verdict "the subject scan failing: refused, naming awk's status" deny 'could not read this command — awk exited 2'
guard_run "$D" 'git commit -m "fix: x"'
verdict "…and with awk working, the same command allowed" allow
# The same under a CHANGE_TYPES that is not a list: the scan runs before the list is
# read, so its failure is said first, and the broken list's refusal follows once it runs
# (run 2, R5c).
mkdir -p "$D/.flight-rules"; printf 'CHANGE_TYPES=feat:\n' > "$D/.flight-rules/conf"
guard_run "$D" 'git commit -m "fix: x"' PATH="$SHIM:$PATH"
verdict "…a broken CHANGE_TYPES and the scan failing: refused, naming awk's status" deny 'could not read this command — awk exited 2'
guard_run "$D" 'git commit -m "fix: x"'
verdict "…and with awk working, the broken list's refusal" deny 'holds what is not a change type: feat:'
# CHANGE_TYPES=off is no naming rule anywhere: the scan does not run, so its own failure
# stops nothing (run 3, AD3).
printf 'CHANGE_TYPES=off\n' > "$D/.flight-rules/conf"
guard_run "$D" 'git commit -m "feat: x"' PATH="$SHIM:$PATH"
verdict "…CHANGE_TYPES=off and the scan failing: allowed, the scan never ran" allow
printf '' > "$D/.flight-rules/conf"
guard_run "$D" 'git commit -m "feat: x"' PATH="$SHIM:$PATH"
verdict "…the same with off taken out: refused, naming awk's status" deny 'could not read this command — awk exited 2'
rm -f "$D/.flight-rules/conf"
rm -rf "$SHIM"
guard_run "$D" 'git commit -m "feat: add x"'
verdict "the refusal names the subject, the words in force, the hint for feat, CHANGE_TYPES and the person's way" deny \
  'subject starts \"feat: add x\", and a subject here starts with one of:' \
  '  feature:  fix:  refactor:  test:  docs:  chore:  ci:' ' For feat, write feature.' 'CHANGE_TYPES in .flight-rules/conf' \
  'A person who means this subject runs the commit themselves'
guard_run "$D" 'git commit -m "wip"'
say "$GUARD_RC/$(grep -c '"permissionDecision": *"deny"' <<<"$GUARD_OUT")/$(reason_of "$GUARD_OUT" | grep -c 'For feat')" "0/1/0" "…and no hint for a subject that is not feat"
guard_run "$D" 'git commit -m "$MSG"'
verdict "a message it cannot read: refused, saying why, and the two routes" deny \
  "this commit's message is in the command, but its first line is not written out there" \
  'git commit -m \"<type>: <what changed>\" -m \"$BODY\"' 'commit with -F <file>'
guard_run "$D" 'git commit -m "$MSG" && git commit -m "wip"'
verdict "…an unlisted subject beside it is reported first" deny 'subject starts \"wip\"'
guard_run "$D" "git commit -m '$(printf 'x%.0s' $(seq 1 80))'"
say "$(reason_of "$GUARD_OUT" | sed -n 's/.*subject starts "\([^"]*\)".*/\1/p' | tr -d '\n' | wc -c | tr -d ' ')" "60" "…a long subject is quoted to its first 60 characters"

echo "…against the project's list, each the same command under two confs:"
ct() { printf '%s\n' "$1" > "$D/.flight-rules/conf"; }
ct ''; sj deny "no CHANGE_TYPES: feat: x refused" 'git commit -m "feat: x"'
ct 'CHANGE_TYPES=feature fix refactor test docs chore feat'; sj allow "…feat added: allowed" 'git commit -m "feat: x"'
guard_run "$D" 'git commit -m "perf: x"'
verdict "…perf: x refused, feat: among the words, no hint" deny '  feature:  fix:  refactor:  test:  docs:  chore:  feat:  ci:'
say "$(reason_of "$GUARD_OUT" | grep -c 'For feat')" "0" "…and no hint where feat is on the list"
ct 'CHANGE_TYPES="feature, fix"   # quoted, commas'
sj allow 'CHANGE_TYPES="feature, fix": fix: x allowed' 'git commit -m "fix: x"'
sj deny  '…docs: x refused — the list replaces the default' 'git commit -m "docs: x"'
sj allow '…ci: x allowed beside it' 'git commit -m "ci: x"'
ct 'CHANGE_TYPES=feat'
guard_run "$D" 'git commit -m "fix: x"'
say "$GUARD_RC/$(grep -c '"permissionDecision": *"deny"' <<<"$GUARD_OUT")/$(reason_of "$GUARD_OUT" | grep -A1 'one of:$' | sed -n 2p)" "0/1/  feat:  ci:" \
  'CHANGE_TYPES=feat: fix: x refused, the words feat: and ci: alone'
ct 'CHANGE_TYPES='; sj deny 'CHANGE_TYPES= (empty): the default, feat: x refused' 'git commit -m "feat: x"'
sj allow '…fix: x allowed' 'git commit -m "fix: x"'
for v in off none; do
  ct ''; sj deny "before $v: feat: x refused" 'git commit -m "feat: x"'; sj deny "before $v: \$MSG refused" 'git commit -m "$MSG"'
  ct "CHANGE_TYPES=$v"; sj allow "$v: feat: x allowed" 'git commit -m "feat: x"'; sj allow "$v: \$MSG allowed" 'git commit -m "$MSG"'
done

echo "…a value that is not a list of change types: a commit carrying its message is refused, naming exactly the bad words (owner, D37 a):"
: > "$D/feature.txt"
for v in 'feat:%feat:' 'feature/ fix%feature/' 'a|b%a|b' 'Feature%Feature' 'fea*%fea*' '2x%2x' 'feature off%off'; do
  val=${v%%\%*}; want=${v#*%}; ct "CHANGE_TYPES=$val"
  guard_run "$D" 'git commit -m "fix: x"'
  verdict "CHANGE_TYPES=$val: fix: x refused, naming $want" deny "CHANGE_TYPES in .flight-rules/conf holds what is not a change type: $want. A change type is" \
    'A person who means this commit runs it themselves'
  sj allow "…-F msg.txt allowed: no message in the command" 'git commit -F msg.txt'
done
ct 'CHANGE_TYPES=feat:'; sj deny '…an unreadable message too' 'git commit -m "$MSG"'
sj allow '…a bare commit is allowed' 'git commit'
rm -rf "$D"

echo "…which commits it reads, each gate the same command refused and then allowed:"
D=$(make_repo feature/x); O=$(make_repo feature/o)
sj deny  "in the project: refused" 'git commit -m wip'
sj allow "…aimed at another repo by cd: allowed (commit-msg reads it there)" "cd $O && git commit -m wip"
sj allow "…aimed at another repo by -C: allowed" "git -C $O commit -m wip"
sj allow "…aimed at a directory the guard cannot resolve: allowed" 'cd "$REPO_ROOT" && git commit -m wip'
NR=$(tmpd)
sj allow "…aimed at a plain directory, no repository there: allowed" "cd $NR && git commit -m wip"
rm -rf "$NR"
# ~, $HOME and ${HOME} are expanded in a cd target, as the shell would (#235 run 2, R4a).
for t in '"$HOME/'"${D##*/}"'"' '~/'"${D##*/}" '${HOME}/'"${D##*/}"; do
  guard_run "$O" "cd $t && git commit -m wip" HOME="${D%/*}" CLAUDE_PROJECT_DIR="$D"
  verdict "…aimed back at the project by cd $t: read, refused" deny 'subject starts \"wip\"'
done
# From the other repository, back into the project by each way a directory is named
# (#235 run 3): -C attached (AC1); cd --, an option cluster and a redirection before the
# path (AC3); cd -P into a folder, and a bare cd to $HOME (AD4); pushd and builtin cd
# (GF6). Each is refused, being aimed at the project; a popd makes the directory unknown.
so() { guard_run "$O" "$3" CLAUDE_PROJECT_DIR="$D" HOME="${D%/*}"; verdict "$2" "$1"; }
mkdir -p "$D/sub"
so deny  "git -C<path> attached, aimed at the project: refused" "git -C$D commit -m wip"
so deny  "git -C\"<path>\" attached and quoted: refused" "git -C\"$D\" commit -m wip"
sj allow "…git -C<path> attached, aimed at the other repo: allowed" "git -C\"$O\" commit -m wip"
so deny  "cd -- <path>: refused" "cd -- $D && git commit -m wip"
so deny  "cd -LP <path>: refused" "cd -LP $D && git commit -m wip"
so deny  "cd 2>/dev/null <path>: refused" "cd 2>/dev/null $D && git commit -m wip"
so deny  "cd -P <sub>, after cd into the project: refused" "cd $D && cd -P sub && git commit -m wip"
so deny  "a bare cd goes to \$HOME, then into the project: refused" "cd && cd ${D##*/} && git commit -m wip"
so deny  "pushd <path>: refused" "pushd $D && git commit -m wip"
so deny  "builtin cd <path>: refused" "builtin cd $D && git commit -m wip"
so allow "…pushd into the project and popd out: the directory is unknown, the check stands down" "pushd $D && popd && git commit -m wip"
sj allow "…beside a commit aimed elsewhere: allowed, the whole command skipped" "git commit -m wip && git -C $O commit -m wip"
echo s > "$D/s"; git -C "$D" checkout -q -b side; git -C "$D" add s; git -C "$D" commit -qm s || die "could not commit on side in $D"
git -C "$D" checkout -q feature/x; echo t > "$D/s"; git -C "$D" add s; git -C "$D" commit -qm t || die "could not commit on feature/x in $D"
git -C "$D" merge -q side >/dev/null 2>&1; [ -f "$D/.git/MERGE_HEAD" ] || die "no merge in progress in $D"
sj allow "…mid-merge: the merge commit is not read, whatever its message" 'git commit -m "merge feature/x"'
git -C "$D" merge --abort; rm -rf "$D"
D=$(make_repo feature/x)
git -C "$D" worktree add -q "$D/.flight-rules/worktrees/w" -b feature/w >/dev/null 2>&1 || die "could not add a worktree in $D"
mkdir -p "$D/.flight-rules" "$D/.flight-rules/worktrees/w/.flight-rules"
printf 'CHANGE_TYPES=feature fix feat\n' > "$D/.flight-rules/conf"; printf 'CHANGE_TYPES=feature fix feat\n' > "$D/.flight-rules/worktrees/w/.flight-rules/conf"
sj deny  "two commits in two worktrees whose confs agree: refused" "git commit -m wip && git -C $D/.flight-rules/worktrees/w commit -m wip"
printf 'CHANGE_TYPES=feature fix\n' > "$D/.flight-rules/worktrees/w/.flight-rules/conf"
sj allow "…whose confs set different lists: allowed (the reader cannot tell the commits apart)" "git commit -m wip && git -C $D/.flight-rules/worktrees/w commit -m wip"
git -C "$D" worktree remove --force "$D/.flight-rules/worktrees/w"; rm -rf "$D" "$O"
# A cd or -C target longer than the reader's word cap is read whole (#235 run 3, AD2):
# cut at 256 characters it named nothing, and the check stood down.
LT=$(tmpd); LP="$LT/$(printf 'p%.0s' $(seq 1 100))/$(printf 'q%.0s' $(seq 1 100))/$(printf 'r%.0s' $(seq 1 100))"
mkdir -p "$LP" && git -C "$LP" init -q && git -C "$LP" config user.email t@t.t && git -C "$LP" config user.name t \
  && echo x > "$LP/f.txt" && git -C "$LP" add f.txt && git -C "$LP" commit -qm init && git -C "$LP" branch -M feature/x \
  || die "could not make a repository at a ${#LP}-character path"
O=$(make_repo feature/o)
guard_run "$O" "cd $LP && git commit -m wip" CLAUDE_PROJECT_DIR="$LP"
verdict "cd into a project at a ${#LP}-character path: read, refused" deny 'subject starts \"wip\"'
guard_run "$O" "git -C $LP commit -m wip" CLAUDE_PROJECT_DIR="$LP"
verdict "…git -C to it: read, refused" deny 'subject starts \"wip\"'
rm -rf "$LT" "$O"
check_wt "from a worktree: feat: x refused" deny  main feature/x 'git commit -m "feat: x"'
check_wt "from a worktree: fix: x allowed"  allow main feature/x 'git commit -m "fix: x"'
D=$(make_repo feature/x); mkdir -p "$D/.flight-rules"; printf 'PROTECTED_BRANCHES=off\n' > "$D/.flight-rules/conf"
guard_run "$D" 'git commit -m "feat: x"'; verdict "PROTECTED_BRANCHES=off does not turn the subject check off" deny 'subject starts \"feat: x\"'
sj allow "…an allowed subject there passes" 'git commit -m "fix: x"'
rm -rf "$D"; D=$(make_repo main)
guard_run "$D" 'git commit -m "feat: x"'
say "$GUARD_RC/$(reason_of "$GUARD_OUT" | grep -c '^⛔ BLOCKED: protected branch "main"')/$(reason_of "$GUARD_OUT" | grep -c 'subject starts')" "0/1/0" "on main: the protected-branch refusal, not the subject's"
rm -rf "$D"

echo "…what it does not read, pinned as the documented boundary, beside a refusal in the same fixture:"
D=$(make_repo feature/x)
sj deny  "a commit with an unlisted subject: refused" 'git commit -m x'
sj allow "a grep for a commit command: allowed" 'grep -n "git commit -m x" f.txt'
sj allow "an echo of one into notes: allowed" 'echo "never git commit -m wip" >> n.md'
sj allow "a gh body that names one: allowed" 'gh pr create --title t --body "run git commit -m wip first"'
sj allow "env in front of the commit: not read" 'env X=1 git commit -m x'
# Quoted text and heredoc bodies are not command position (#235 run 1, Z1). Each of these
# was refused at 8864dce, a `git commit` named inside another command's argument.
sj allow "a heredoc'd script line that starts git commit -m init: text being written" "cat > s.sh <<'EOF'
git add .
git commit -m init
EOF"
sj allow "…and one whose message is a variable" "cat > s.sh <<'EOF'
git commit -m \"\$MSG\"
EOF"
sj allow "a multi-line gh body in a heredoc" "gh pr create --title t --body \"\$(cat <<'EOF'
Steps:
git add -A && git commit -m \"wip\"
EOF
)\""
sj allow "a heredoc writing a Markdown row" "cat >> README.md <<'EOF'
| step | git commit -m wip |
EOF"
sj allow "a commit by -F - whose heredoc body names one" "git commit -F - <<'EOF'
fix: x

git commit -m wip was wrong
EOF"
BIG=$(for i in $(seq 1 1000); do printf 'echo "line %04d of a long script, some words here"\n' "$i"; done)
CMD=$(printf '%s\ngit commit -m wip' "$BIG"); [ "${#CMD}" -gt 30000 ] || die "the long command is only ${#CMD} bytes"
START=$SECONDS; guard_run "$D" "$CMD"; TOOK=$((SECONDS - START))
verdict "a ${#CMD}-byte command with a commit at its end: refused for its subject" deny 'subject starts \"wip\"'
say "$([ "$TOOK" -le 8 ] && echo fast || echo "${TOOK}s")" "fast" "…judged within the bound the long-heredoc case uses (8s)"
# The scan is one linear pass (#235 run 1, Z3): at 8864dce it grew with the square of the
# command — 114 KB took 8.4s and 228 KB 33.6s, against 1.0s and 2.1s for the guard without
# it (macOS, 2026-12-09). ~200 KB must decide within 12s: room for a slow runner, and
# well short of what the square brings back.
BIG=$(for i in $(seq 1 3600); do printf 'echo "line %06d of a long script with some words in it"\n' "$i"; done)
CMD=$(printf '%s\ngit commit -m wip' "$BIG"); [ "${#CMD}" -gt 200000 ] || die "the long command is only ${#CMD} bytes"
START=$SECONDS; guard_run "$D" "$CMD"; TOOK=$((SECONDS - START))
verdict "a ${#CMD}-byte command with a commit at its end: refused for its subject" deny 'subject starts \"wip\"'
say "$([ "$TOOK" -le 12 ] && echo fast || echo "${TOOK}s")" "fast" "…judged within 12s, where the square took 30s and more"
rm -rf "$D"

finish
