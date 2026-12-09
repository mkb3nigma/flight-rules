# Git Worktree Workflow

Branch discipline for AI-assisted development. Parameterized: a project defines
`{PROTECTED_BRANCHES}` (e.g. `main`, `staging`, `dev`), `{PR_ONLY_BRANCHES}` (moves only
through a reviewed PR), `{NOTE_GATED_BRANCHES}` (a local merge needs a passing
`pre-merge-check` note — unset, this is *protected but not PR-only*),
`{INTEGRATION_BRANCH}` (where feature work merges), and `{WORKTREE_DIR}`
(e.g. `.flight-rules/worktrees/`). All five live in `.flight-rules/conf`.

## Why worktrees

AI assistants drift: a shell `cd` here, an edit there, and suddenly a feature change
lands on a protected branch. Worktrees make the working directory itself encode the
branch — feature work physically cannot dirty the main checkout.

## Rules

Each item says how it is enforced — **hook**, **skill**, **advisory**, or **reminded**
(no gate, but `post-merge` shows it at the merge and `session-start.sh` at the next session).

### 🚫 Forbidden
1. Direct commits to any of `{PROTECTED_BRANCHES}` — hook (the agent guard refuses one an
   assistant types; the ref gate refuses one on a PR-only branch and warns of one on the
   others, as `pre-push` does when it is pushed)
2. Multiple features in one branch — one purpose per branch: two changes in one branch
   are reviewed, reverted and released as one, so a defect in either holds back or takes
   out both — skill (`pre-merge-check` 9, ⚠️)
3. Letting open branches pile up — piled up, they come to depend on each other's
   unmerged work, and what is open stops being visible: at `OPEN_BRANCH_LIMIT` (default
   5, set in the conf) branches open and not yet merged into `{INTEGRATION_BRANCH}`,
   start another only once the person says it is okay — told how many are open, which
   wait to merge, and where the limit is set; with no one to ask, the branch is not
   opened. Nothing else waits on it — skill (`feature-start` 5 asks); reminded
   (`session-start` warns at the limit)
4. Merging without tests passing — skill (`pre-merge-check` 1–3 runs them; on note-gated
   branches `commit-msg` requires its stamp, which proves the skill ran, not that it
   passed honestly); on PR-only branches the host's CI and review are the gate
5. Force-pushing or rebasing a protected branch, or deleting it — locally or on the
   remote — hook (agent guard; the `pre-rebase` git hook refuses the rebase, and
   `pre-push` stops the remote delete)
6. Creating branches with `git checkout -b` / `git switch -c` while on a protected
   branch — always `git worktree add` — hook (the guard enforces it there, which is where
   a branch made in place strands feature work in the checkout you meant to keep clean;
   on a feature branch it is convention, not enforcement)
7. Moving a **PR-only branch (default `main`) onto anything not already on its remote**
   — merging locally, committing directly, cherry-picking, reverting, `branch -f`,
   `update-ref`, `reset --hard`. It moves only through a reviewed pull request. Sync
   with `git pull --ff-only` from `origin/<that branch>` — hook (`reference-transaction`, which judges
   where the ref landed rather than which command moved it)
8. Merging into any other protected branch **without the user's instruction** — the
   `pre-merge-check` stamp is the agent's own, so it shows a check ran, not that anyone
   wanted the merge. Refused unless the merge says so:
   `FLIGHT_RULES_MERGE_AUTHORISED=1 git merge …`, which is recorded in the merge commit
   as a `Merge-authorisation:` trailer. Setting that variable when the user did not ask
   is the thing this forbids — the hook cannot tell, the trailer makes it auditable.
   Two clean merges need no instruction and carry no trailer: a back-merge of a PR-only
   branch's tip, all of it already reviewed, and the merge of its upstream,
   `origin/<the branch>`, into it when the two have diverged — what a fast-forward would
   bring; `feature-start` 4's pull makes it.
   A project that does not want the check sets `MERGE_NEEDS_INSTRUCTION=off`; that is
   recorded in the trailer too — hook (`commit-msg`)

### ✅ Required
1. All branches created as worktrees under `{WORKTREE_DIR}` — hook for "as worktrees"
   (Forbidden 6); the location is advisory
2. Branch names prefixed: `feature/`, `fix/`, `refactor/`, `test/`, `docs/`, `chore/`,
   `hotfix/` — the prefix is what a pull request is routed by (`hotfix/` to `main`, the
   rest to `{INTEGRATION_BRANCH}`; a `hotfix/` branch only with the person's approval,
   cut from `origin/main` — *Merge flow*); a branch without one is routed only by asking, every
   time. The six before `hotfix/` are the project's change types, `{CHANGE_TYPES}`, shown at
   their default: a project sets `CHANGE_TYPES` in `.flight-rules/conf` to its own words
   (`feature fix feat`), or to `off` (or `none`), alone, for no naming convention: no
   branch name or commit word is checked, and every branch but `hotfix/` is routed to
   `{INTEGRATION_BRANCH}` without asking; `hotfix/` is always a prefix — skill
   (`feature-start` 3; `pr-create` routes on it)
3. Conventional commit messages using the same prefixes, plus `ci:` for a change to the
   CI (`hotfix/` branches commit with the fix word, `fix:` at the default — there is no
   `hotfix:` message prefix, and no `ci/` branch; a prefix may carry a scope,
   `<type>(<scope>):`, and a `!` just before the colon, `<type>(<scope>)!:`, which marks
   a change that those who use the project must act on when they take it; git's own
   subjects pass as they are: `Revert "<subject>"`, which the revert route under *Merge
   flow* makes, `Reapply "<subject>"`, which reverting a revert makes, and a merge's,
   `Merge branch '<name>'` and the others `git merge` and `git pull` write, not a
   hand-typed `Merge …`; a `fixup!`, `squash!` or `amend!` commit passes the hooks and
   is squashed before the merge: `pre-merge-check` 8 refuses it until then) — the prefix says
   what kind of change
   each commit is, which a reviewer and whoever writes the release notes read off the
   log; without it, each commit has to be opened to tell — hook (the agent guard, for
   an assistant's commit that carries its message in the command; `commit-msg` warns
   anyone) and skill (`commit` 4, `pre-merge-check` 8)
4. Review the full diff after every commit (`git diff HEAD~1`) — a file staged by
   accident, a debug line or an unrelated edit otherwise goes unseen until the review at
   the merge — advisory: whether a diff was read cannot be checked
5. Commit after every logical unit of work — small commits, easy rollback — advisory:
   what a logical unit is, is a judgement
6. Symlink untracked env files from the main checkout into new worktrees
   (copies go stale; symlinks propagate edits): `ln -s "$PWD/.env" {WORKTREE_DIR}/<name>/.env`.
   Not `node_modules` — tools that resolve real paths break through the link — skill (`feature-start` 7)
7. Clean up after merging: stop what a check started from the worktree (a server, a
   database, a watcher, a container), then `git worktree remove …` + `git branch -d …` —
   skill (`pre-merge-check` 21, for what the checks started), reminded (`post-merge`
   prints what still runs from the worktree, containers included, at the merge;
   `session-start`)
8. New branches derive from the local **`{INTEGRATION_BRANCH}`** once origin's commits it lacks are brought in — never a stale one (*Which branch new work starts from*, below). When `{INTEGRATION_BRANCH}` differs from `main` and `main` holds content it lacks, that content reaches it first — a fast-forward the person pushes (`feature-start` 4 prints it) — and if the two have diverged, **stop and ask** — skill (`feature-start` 4)

## Which branch new work starts from

The local `{INTEGRATION_BRANCH}` is authoritative: it is the base every new branch is
cut from — a revert of a merge already pushed to a protected branch, and a hotfix the
person approved, aside (*Merge flow*, below), which start from that branch, and from `main`, on origin
(owner, 2026-11-08). It holds origin's work once that
is brought in, and the merges made here and not yet pushed, which origin's lacks: a
branch cut from origin's missed the very merge it was meant to fix (2026-11-01).
So before a branch is cut, `git fetch origin`, then origin's commits it lacks come in:

- checked out in a live worktree: `git pull --ff --no-rebase origin
  {INTEGRATION_BRANCH}` there;
- missing: `git branch --track {INTEGRATION_BRANCH} origin/{INTEGRATION_BRANCH}`;
- checked out nowhere: a fast-forward, only if origin's has anything new — `git
  merge-base --is-ancestor origin/{INTEGRATION_BRANCH} {INTEGRATION_BRANCH} || git
  fetch origin {INTEGRATION_BRANCH}:{INTEGRATION_BRANCH}`. Refused — diverged, never
  pushed or unreachable; git's message says which — **stop and ask**: merging diverged
  branches needs a checkout. If the worktree that held it is gone (`git worktree list`
  marks it `prunable`), **stop and ask** before any of it: git cannot tell one moved
  (`git worktree repair <new path>`) from one deleted (`git worktree prune`, which
  clears every worktree it cannot find); one whose folder is there and only its `.git`
  file gone or broken, `git worktree repair <path>` restores, staged work included.

`feature-start` 4 does this; the guard's and the ref gate's refusals print it — skill.
A `git worktree add` by hand is advisory: no hook checks a start point, because
legitimate branches start elsewhere (a revert, from that branch on origin; a hotfix,
from `origin/main`) and a check
would refuse them. A project that branches from origin's instead
(one that merges only by PR has nothing local to keep) says so in its own rules, which
override these; the hooks' printed routes name the local branch all the
same.

## The cwd-drift trap (learned the hard way)

AI shell sessions reset or drift their working directory between commands. Three rules:

- Always `cd <absolute-path>` **in the same shell command** as any git operation.
- Never run the merge **into** the integration branch from inside a feature worktree —
  there, `git merge` merges into the feature branch. Merge into it from the main
  checkout, verified with `git branch --show-current` in the same command. Merging the
  integration branch into a feature branch, to catch up or to resolve a conflict, is the
  one merge that belongs in the worktree.
- Run the worktree commit and the integration-branch merge as **separate commands** —
  a compound command that commits in one directory and merges in another is exactly
  how the wrong branch gets merged.

## The merge-collision trap

`git merge` refuses to proceed when a file tracked on the incoming branch also exists
in the main checkout as an untracked or locally-modified copy (common when a parallel
tool or a manual edit produced the same file in both places). Never blind-delete the
local copy: first `diff` it against the branch's version. Byte-identical → remove the
local copy (`rm` untracked / `git checkout -- <file>` modified) and merge. Different →
stop and reconcile; one of the two versions holds work that would be lost.

## Merge flow

```
trunk-based ({INTEGRATION_BRANCH} = main):  feature/* ──PR──▶ main
git-flow:  feature/* ──▶ {INTEGRATION_BRANCH} ──▶ (staging) ──PR──▶ main
```

- Before requesting a merge: run the project's pre-merge checklist (see the
  `pre-merge-check` skill) and an adversarial review (see `dg`) for code changes.
- Bad merge on a protected branch: revert it, don't rewrite history. A revert is a
  commit, so it is made on a branch cut from that protected branch's remote, never in
  place (Forbidden 1; on a PR-only branch `reference-transaction` refuses it too —
  Forbidden 7): `git worktree add {WORKTREE_DIR}/revert-x -b fix/revert-x origin/<that branch>`
  (`hotfix/revert-x` for a PR-only branch, so its PR is routed there), then
  `git revert -m 1 <merge-sha>` there. It goes back the way the branch allows — a PR to a
  PR-only branch, the usual merge into any other. A branch cut from
  `{INTEGRATION_BRANCH}` to revert `main` would carry its unreleased work into `main`.
  A merge made here and not yet pushed is not on origin, so a branch cut from there
  lacks it and the revert fails: cut that one from the local branch, which holds it
  (owner, 2026-11-10).
- A hotfix — a fix that goes straight to `main`, skipping `{INTEGRATION_BRANCH}` and the
  review there — is for an urgent fix, and only the person decides one is urgent: a
  `hotfix/` branch is made only with their approval, and without it the fix is an
  ordinary `fix/` branch off the local `{INTEGRATION_BRANCH}`. Approved, it is cut from
  `origin/main` (one cut from `{INTEGRATION_BRANCH}` would carry its unreleased work
  into `main`) and merges into `main` through the PR `main` requires; an issue is
  filed for it, saying it bypassed `{INTEGRATION_BRANCH}`, was cut from `origin/main`
  and was merged straight into `main`, and its PR links that issue. `feature-start` 4's
  reconcile brings it back into `{INTEGRATION_BRANCH}` — skill (`feature-start` 3 and 6,
  `pr-create`)

## Enforcement (optional but recommended)

Ready-made templates for all of the below live in this repo's `hooks/` directory.
Commit the hooks into the project (e.g. `.flight-rules/hooks/`) and point git at them once per clone:

- The git hooks in `hooks/git/` — install all of them: `install.sh` refuses an incomplete
  set, then sets `core.hooksPath` and `merge.ff false` (a fast-forward creates no merge
  commit, so without it no gate hook fires). They read `.flight-rules/conf` from a
  state the incoming branch cannot edit, so a branch cannot relax the rule judging it.
  One entry per hook: `hooks/README.md` → *Git hooks*.
- `hooks/agent/pre-commit-check.sh`, the assistant-side guard — commits, tree
  destroyers, rebases and force-pushes on a protected branch; staged secrets anywhere.
  Ships with the Claude Code plugin. Details: `hooks/README.md`.
