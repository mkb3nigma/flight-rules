---
name: commit
description: Create a git commit with conventional-format validation and a test-coverage warning. Branch protection and secrets scanning are enforced by the hook layer.
argument-hint: "[commit message]"
---

# /commit — Create a Guarded Git Commit

## Project extensions

Read `.flight-rules/skills/commit/EXTENSIONS.md` first if the project has one: extra or
replacement steps, project rules, and `{PLACEHOLDER}` values. It overrides the
defaults below. Branch and path parameters (`{PROTECTED_BRANCHES}`,
`{PR_ONLY_BRANCHES}`, `{NOTE_GATED_BRANCHES}`, `{INTEGRATION_BRANCH}`, `{WORKTREE_DIR}`,
`{CHANGE_TYPES}`) come **only** from the conf the hooks read, `.flight-rules/conf`: an
extension restating one is invisible to enforcement, so the conf wins.

## Division of labour

The hooks enforce the hard gates; this skill covers what a hook cannot judge.

- **Hook-enforced** (`hooks/README.md`): nothing that commits to, rewrites, discards
  from or force-pushes a protected branch; no staged secrets; no local, squash or
  unstamped merge into a gated branch.
- **Skill-covered**: commit-message format — git's `commit-msg` hook warns of a subject
  whose first word is not on the list and stops nothing (step 5) — test-coverage
  warning, stray-debug-logging warning.

## Rules
- Message starts with `feature:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`, or
  `ci:` (a `hotfix/` branch commits with the fix word, `fix:` at the default — there is
  no `hotfix:` prefix; `ci:` is a change to the project's CI, on whichever branch carries
  it — there is no `ci/`). The six before `ci:` are `{CHANGE_TYPES}` at its default:
  where `.flight-rules/conf` sets `CHANGE_TYPES`, its words are the list, `ci:` always
  beside them, and `off` (or `none`), alone, means no first word is checked.
  A prefix may carry a scope, `<type>(<scope>):` (`fix(hooks):`), and a `!` just before
  the colon (`refactor!:`, `refactor(hooks)!:`): it marks a change that those who use
  the project must act on when they take it, and never stands in for the project's own
  upgrade note. git's own subjects pass as they are: `Revert "<subject>"`, which
  `git revert` writes, `Reapply "<subject>"`, which reverting a revert writes, and a
  merge's — `Merge branch '<name>'` and the others `git merge` and `git pull` write
  (`Merge remote-tracking branch '…'`, `Merge tag '…'`, `Merge commit '…'`,
  `Merge pull request #…`, and `Merge <url or path>` with nothing after it but `into
  <branch>`); a hand-typed `Merge …` is not one. A
  `fixup!`, `squash!` or `amend!` commit passes `commit-msg` and is squashed before the
  merge: `pre-merge-check` 8 refuses it
- Commits happen on feature worktrees, not `{PROTECTED_BRANCHES}` (hook-enforced)
- Env files and secrets are never committed (hook-enforced)

## Steps

1. **Show staged changes** — `git diff --cached --stat`.
2. **Test-coverage warning** — if non-test source files are staged with no test file,
   warn plainly that the change ships without a test update, and say so in the commit
   summary to the user. (Files with no test surface — static markup, config — note the
   reason instead.)
3. **Debug-logging warning** — if staged sources contain stray `console.log` / debug
   prints, warn (non-blocking).
4. **Validate the message** — ask if missing; verify the conventional prefix.
5. **Commit** — `git commit -m "<message>"`, appending the assistant's co-author
   trailer if the environment specifies one. If `commit-msg` warns that the subject's
   first word is not on the list, the commit is made: rename it now, before it is pushed
   or merged — `git commit --amend -m "<type>: <what changed>"` — since
   `pre-merge-check` 8 refuses the branch while it carries it.
6. **If the guard denies — stop.** Relay the block message verbatim; it names the
   cause and the fix. Never retry with `--no-verify`, `-C`, another `cd`, a subshell,
   an alias or a conf edit: a variant that gets past the guard is a bug report. If the
   block looks wrong, say so and wait — the owner decides, not the blocked agent. A
   route the block prints for the person to run is put to them as a decision, with why
   it was refused and what waits on it (`engineering-principles.md` §7).
