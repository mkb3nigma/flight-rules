---
name: feature-start
description: Create a new feature branch as a git worktree following the playbook's strict branching rules.
argument-hint: "<prefix/branch-name>"
---

# /feature-start — Create a Feature Branch Worktree

## Project extensions

Read `.flight-rules/skills/feature-start/EXTENSIONS.md` first if the project has one: extra or
replacement steps, project rules, and `{PLACEHOLDER}` values. It overrides the
defaults below. Branch and path parameters (`{PROTECTED_BRANCHES}`,
`{PR_ONLY_BRANCHES}`, `{NOTE_GATED_BRANCHES}`, `{INTEGRATION_BRANCH}`, `{WORKTREE_DIR}`,
`{CHANGE_TYPES}`) come **only** from the conf the hooks read, `.flight-rules/conf`: an
extension restating one is invisible to enforcement, so the conf wins.

Create a new branch as a git worktree per `rules/git-worktree-workflow.md`.
Project parameters: `{PROTECTED_BRANCHES}`, `{INTEGRATION_BRANCH}`, `{WORKTREE_DIR}`
(defaults: the hooks' anchored list, `^(main|master|dev|develop|development|staging|stage|qa|uat|prod|production)$|^release(/|$)` / `main` / `.flight-rules/worktrees/`).

## Rules (non-negotiable)
- NEVER `git checkout -b` / `git switch -c` — always `git worktree add`
- All branches live under `{WORKTREE_DIR}`
- Branch name must start with an allowed prefix: `feature/`, `fix/`, `refactor/`, `test/`, `docs/`, `chore/`, `hotfix/` — the six before `hotfix/` are `{CHANGE_TYPES}` at its default

## Steps

1. **Check current branch** — the main checkout normally rests on `{INTEGRATION_BRANCH}`;
   that's fine (worktree creation never commits to it). If it has uncommitted edits,
   say in one line that they stay there and do not come into the new worktree, and go
   on: edits there are usually work begun on the wrong branch.
2. *Retired; numbered so later steps keep theirs.*
3. **Validate the branch name** — ask if not provided; verify the prefix: a word of
   `CHANGE_TYPES` in `.flight-rules/conf` where it is set, else one of the six above, or
   `hotfix/`. With `off` or `none`, alone, any name passes: neither is a change type, so
   no `none/` branch is asked for. A value that is not a list of words (lowercase
   letters, digits, hyphens): stop and tell the person, naming it. A `hotfix/`
   name goes straight to `main`, skipping `{INTEGRATION_BRANCH}` and its review
   (`git-worktree-workflow.md` → *Merge flow*), so ask the person to approve it as
   urgent. Without that approval — or with no one to ask — STOP: create nothing, and say
   the fix can start again as an ordinary `fix/` branch. With it: in step 4, `git fetch
   origin` only, and skip to step 5; step 6 cuts it from `origin/main`; then file an
   issue in the project's tracker (`gh issue create` on GitHub), which their approval
   covers, saying plainly that this hotfix bypassed `{INTEGRATION_BRANCH}`, was cut from
   `origin/main`, and is merged straight into `main` — its PR links it (`pr-create`).
4. **Sync the base from origin — non-negotiable.**
   - `git fetch origin` first, **always**, then pull origin into the local
     `{INTEGRATION_BRANCH}`, in the checkout that has it. The base is the local one,
     authoritative for every new branch, a revert aside (`git-worktree-workflow.md` →
     *Which branch new work starts from*): it holds origin's work and any merges not yet
     pushed, which a branch from origin's would miss; a local copy left behind is the
     exact way work gets built on the wrong foundation.
     ```bash
     git pull --ff --no-rebase origin {INTEGRATION_BRANCH}
     ```
     Before it: a merge already in progress there, STOP and say so — it is the
     person's to finish or abort, then run this again. Tracking nothing: `git branch -u origin/{INTEGRATION_BRANCH}
     {INTEGRATION_BRANCH}`. Behind, the pull fast-forwards; ahead, nothing moves;
     diverged, it merges its own upstream, which `commit-msg` lets through when clean.
     It fails: STOP and show git's output, and leave whatever it left to the person —
     abort nothing, never stash or touch their edits. No checkout has it: missing, `git
     branch --track {INTEGRATION_BRANCH} origin/{INTEGRATION_BRANCH}`. The worktree that
     held it gone (`git worktree list` marks it `prunable`): STOP and ask — git cannot
     tell one moved, `git worktree repair <new path>`, from one deleted, `git worktree
     prune`, which clears every worktree it cannot find; its folder still there and only
     its `.git` file gone or broken, `git worktree repair <path>` restores it, staged
     work included, though git prints an error as it does — then run this step again.
     Otherwise origin's commits it lacks come in by fast-forward, if there are any:
     ```bash
     git merge-base --is-ancestor origin/{INTEGRATION_BRANCH} {INTEGRATION_BRANCH} \
       || git fetch origin {INTEGRATION_BRANCH}:{INTEGRATION_BRANCH}
     ```
     Equal or ahead, nothing moves; behind, it fast-forwards. Refused — diverged
     (merging them needs a checkout of it), never pushed, or unreachable; git's message
     says which — STOP and ask.
   - **Reconcile `main` into the integration branch** — only when
     `{INTEGRATION_BRANCH}` differs from `main`. A hotfix or change applied straight
     to `main` is not on the integration branch, so a branch built off it silently
     misses it. Check:
     ```bash
     git log --oneline {INTEGRATION_BRANCH}..origin/main
     ```
     If non-empty, first check whether `main` brings anything the integration branch
     lacks. A PR merged into `main` leaves a merge commit there and nowhere else, so in
     a project that promotes by PR this range is never empty, and the reverse range
     below read every such repo as diverged (0.27.0 release review):
     ```bash
     t=$(git merge-tree --write-tree {INTEGRATION_BRANCH} origin/main) \
       && [ "$t" = "$(git rev-parse '{INTEGRATION_BRANCH}^{tree}')" ] \
       && echo "NOTHING TO RECONCILE"
     ```
     `NOTHING TO RECONCILE` → merging `main` in would change no file: say so in one
     line and go on to step 5. Anything else — a conflict, or git older than 2.38, which
     has no `--write-tree` — check the reverse range too:
     ```bash
     git log --oneline origin/main..{INTEGRATION_BRANCH}
     ```
     - Reverse range **empty** → the integration branch is strictly behind, and a
       fast-forward brings it up. That moves a protected branch on the remote, so it
       is the person's to run, not this skill's: print the commits that would move and
       the command, and stop — a branch cut now would miss them. An assistant runs it
       only when the person says so.
       ```bash
       git push origin origin/main:refs/heads/{INTEGRATION_BRANCH} && git fetch origin
       ```
       It is a plain push of already-reviewed commits, never forced. If it is
       rejected, the likely causes are a stale `origin/*` (fetch and re-check), host
       branch protection, or missing permission — not "diverged". Once it has landed,
       start again at step 4.
     - Reverse range **non-empty** → the branches have diverged and reconciling them
       is a real merge into a protected branch, which is the user's call. STOP, show
       both ranges, ask. Never `git merge` here yourself.
   - **No remote** (`git remote` is empty): branch from the local
     `{INTEGRATION_BRANCH}`, skip fetch and reconcile, say so.
5. **Count the open branches — past the limit, ask.** The limit is
   `FLIGHT_RULES_OPEN_BRANCH_LIMIT` if set, else `OPEN_BRANCH_LIMIT` in
   the conf (unset or not a positive whole number: 5; `off`: skip this
   step) — as `session-start` reads it. Open means a branch checked out in a worktree
   with commits in neither the local `{INTEGRATION_BRANCH}` nor
   `origin/{INTEGRATION_BRANCH}` — against the local one alone, every branch merged by PR
   stayed open until it was pulled (0.27.0 release review) —
   leaving out `{INTEGRATION_BRANCH}` itself and any
   branch the protected pattern matches: `FLIGHT_RULES_PROTECTED_BRANCHES` if set, else
   `{PROTECTED_BRANCHES}`, case-insensitive, as `session-start` reads it — unset, the
   hooks' anchored default, never a bare `main`, which matched `fix/domain-model` and
   left `staging` counted (0.27.0 release review). It runs in whichever shell the
   assistant has — zsh on macOS — so nothing in it relies on word splitting: a ref list
   in one variable reached git as one argument there, and every branch read as
   `COULD NOT COUNT` (fix review, 2026-10-26):
   ```bash
   p=${FLIGHT_RULES_PROTECTED_BRANCHES-}; [ -n "$p" ] || p='{PROTECTED_BRANCHES}'
   [ -n "$p" ] || p='^(main|master|dev|develop|development|staging|stage|qa|uat|prod|production)$|^release(/|$)'
   case $p in off|none) p='^$' ;; esac   # protects nothing: only the integration branch is left out
   git rev-parse -q --verify refs/heads/{INTEGRATION_BRANCH} >/dev/null \
     || git rev-parse -q --verify refs/remotes/origin/{INTEGRATION_BRANCH} >/dev/null \
     || echo "COULD NOT COUNT: no {INTEGRATION_BRANCH}, local or origin/"
   printf '' | grep -E -e "$p" >/dev/null 2>&1 || [ $? -eq 1 ] || echo "COULD NOT COUNT: the protected pattern does not compile"
   l=$(git worktree list --porcelain) || echo "COULD NOT COUNT: git worktree list failed"
   printf '%s\n' "$l" | sed -n 's|^branch refs/heads/||p' \
     | grep -vixF '{INTEGRATION_BRANCH}' | grep -viE -e "$p" \
     | while IFS= read -r b; do
         n=$(git rev-list --count "refs/heads/$b" --ignore-missing \
               --not refs/heads/{INTEGRATION_BRANCH} refs/remotes/origin/{INTEGRATION_BRANCH}) \
           || { echo "COULD NOT COUNT: $b"; continue; }
         [ "$n" -gt 0 ] && echo "$b"
       done
   ```
   A `COULD NOT COUNT` line is never "under the limit": say what could not be counted
   and ask, as at the limit (an error sent to `/dev/null` once read as zero open — fix
   review, 2026-10-24). At or over the limit, show the person how many are open and
   which, which of them have a passing note (`git notes --ref=pre-merge-check show
   <branch>`: `passed:` with the tip's `tree:`, and a `ran:` line) and only wait to merge, and say where the limit is set:
   *"OPEN_BRANCH_LIMIT is <n> in <the conf> — raise it, or set it to off,
   there"* (or that `FLIGHT_RULES_OPEN_BRANCH_LIMIT` set it). Create the branch only once
   they say it is okay. Under the limit, say nothing. With no one to ask, create
   nothing and report the count as the blocker — a question that cannot be put is not
   a yes. A pile of open branches is
   how this repo's own work came to depend on itself: more than ten sat unmerged
   (2026-10-20 to 10-23), and the owner saw it only once they did.
6. **Create the worktree** from the local `{INTEGRATION_BRANCH}` (step 4; repo root, absolute paths):
   ```bash
   git worktree add {WORKTREE_DIR}/<slug> -b <full-branch-name> {INTEGRATION_BRANCH}
   ```
   If `git check-ignore -q {WORKTREE_DIR}/<slug>` exits 1, say that `git status` will
   show it, and name the line to add to `.gitignore` on a branch: `{WORKTREE_DIR}/`.
   An approved hotfix (step 3) is cut from `origin/main` instead, tracking nothing, so
   that a bare `git push` or `git pull` in it never aims at `main` itself:
   ```bash
   git worktree add {WORKTREE_DIR}/<slug> -b hotfix/<slug> --no-track origin/main
   ```
7. **Symlink untracked env files** from the main checkout (symlinks, not copies —
   copies go stale):
   ```bash
   ln -s "$PWD/<path>/.env" {WORKTREE_DIR}/<slug>/<path>/.env
   ```
   Skip with a warning if the source file is missing. This step is required even when
   a worktree was created with a raw `git worktree add` instead of this skill — a
   worktree running without its env files fails in confusing ways (missing keys,
   stale service URLs).

   Heavyweight untracked dirs are NOT all symlink-safe: interpreter venvs generally
   tolerate a symlink, but **do not symlink `node_modules`** — dev tools that resolve
   real paths (e.g. the Vite dev server) break through the link. Run a fresh
   `npm ci` in the worktree instead.
8. **Confirm** — print the worktree path, the `cd` command, and the reminder:
   "Work only in this directory. ONE purpose per branch." If the repo ships git hooks
   and `core.hooksPath` isn't set, print the one-time install command.
9. **List worktrees** — `git worktree list`.

## Cleanup (after merge — required, never leave stale worktrees)

```bash
git worktree remove {WORKTREE_DIR}/<slug>
git branch -d <branch>
```

Merged by PR, the local `{INTEGRATION_BRANCH}` lacks the merge until it is pulled, so pull it
first. To find others already merged, **list them and delete by name** — one command per
branch, never piped into `xargs`:

```bash
git for-each-ref --format='%(refname:lstrip=2)' --merged refs/heads/{INTEGRATION_BRANCH} refs/heads/
# then, for each one you actually want gone:
git branch -d <branch>
```

The previous version of this was a single pipeline —
`git branch --merged | grep -vE '^\*|{PROTECTED_BRANCHES}' | xargs -r git branch -d` —
and it **deleted protected branches**. Three reasons at once, and each is worth knowing
because they recur: `{PROTECTED_BRANCHES}` is an anchored regex (`^main$`) while
`git branch --merged` indents every name by two spaces, so the filter matched nothing;
a branch checked out in another worktree is marked `+`, not `*`, so it passed the first
filter too; and in a project that never substituted the placeholder the pattern is the
literal `{PROTECTED_BRANCHES}`, which matches nothing at all. Reproduced 2026-09-11:
`Deleted branch dev`, `Deleted branch release/1.0`.

`xargs` is the part that made it unrecoverable. The branch names never appear in the
command string, so the agent guard — which denies `git branch -d main` — had nothing to
read and allowed the pipeline. Naming each branch is not a style preference: it is what
lets the guard adjudicate.
