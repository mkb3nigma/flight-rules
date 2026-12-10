---
name: pre-merge-check
description: Run the automated pre-merge checklist for the current feature branch. No AI review — safe to run repeatedly. Stamps a git note the merge-guard hook can verify.
---

# /pre-merge-check — Automated Pre-Merge Checklist

## Project extensions

Read `.flight-rules/skills/pre-merge-check/EXTENSIONS.md` first if the project has one: extra or
replacement steps, project rules, and `{PLACEHOLDER}` values. It overrides the
defaults below. Branch and path parameters (`{PROTECTED_BRANCHES}`,
`{PR_ONLY_BRANCHES}`, `{NOTE_GATED_BRANCHES}`, `{INTEGRATION_BRANCH}`, `{WORKTREE_DIR}`,
`{CHANGE_TYPES}`) come **only** from the conf the hooks read, `.flight-rules/conf`: an
extension restating one is invisible to enforcement, so the conf wins.

Run every automated check before merging a feature branch into its destination
(default: `{INTEGRATION_BRANCH}`). Prints a pass/fail report and stamps a git note when
clean so the `commit-msg` hook can allow the merge. Does NOT merge, push, or run AI
review (use `/dg` for that).

Destination: a `{CHANGE_TYPES}` prefix (default `feature/* fix/* refactor/* test/* docs/*
chore/*`) → `{INTEGRATION_BRANCH}`; `hotfix/*` → `main`; anything else → ask (with
`CHANGE_TYPES=off` or `none`, every branch but `hotfix/*` → `{INTEGRATION_BRANCH}`). Compare with `git diff <dest>...HEAD`.
Where an item asks what "the PR" shows, it means the PR body — or, for a branch merged
locally with no PR, its commit messages.

## Checks (adapt the stack-specific ones to the project's `{TEST_COMMANDS}`)

0. **Destination merged in** — `git merge-base --is-ancestor <dest> HEAD` must exit 0;
   on 1 (`git log --oneline HEAD..<dest>` lists what is missing), STOP (results on a
   stale branch are unreliable) and tell the user to merge first; on any other status,
   STOP and report git's error.
   Judge by the exit status, never by counting output: `… | wc -l` exits 0 whatever it
   counts, and a branch six commits behind was stamped that way (2026-11-17).
1. **Backend/primary test suite** — run it; show the summary line.
2. **Frontend/secondary test suite** — if the project has one.
3. **E2E suite** — if the project has one and the branch touches runtime behavior.
   Two worktree traps: the servers under test must serve the **branch's** code
   (long-running dev servers usually serve the main checkout, not the worktree), and
   non-idempotent seeded fixtures must be reseeded first. Skipping is allowed for a
   docs-only branch or known-baseline failures, but must be reported as
   `WAIVED: <reason>` — never silent.
4. **Type check** — e.g. `tsc --noEmit`, `mypy`; show errors in full. ❌ on an error
   this branch adds: run the checker on HEAD and on `<dest>` — a detached worktree of it
   (`git worktree add --detach <tmp> <dest>`, removed after), not a checkout here — and
   fail on any error not
   in `<dest>`'s set, matched by file, code and message — not by line, nor by count,
   which passes a branch that fixes one error and adds another. A project adopting a
   checker on existing code gates on that baseline and pays the rest down. Item 5
   reports lint debt instead; the type baseline is gated because an event is behind it
   (AppliHawk carried 248 mypy errors with nothing to stop the count rising).
5. **Lint check (error level)** — e.g. `eslint`, `ruff check`. Type checkers do not
    catch lint findings, so an ungated linter's error debt silently creeps back
    between cleanups. Gate only suites the project keeps at zero errors; report
    known-debt suites explicitly instead of failing on them.
6. **Secrets scan** — run flight-rules' range scan over the branch's commits,
   `secret-scan-range.sh <dest>..HEAD`: two dots, as three would read the destination's
   own history too. It reads each commit, so a key added and removed again on the branch
   is found: the merge brings that history in. Run the first of these that exists, and
   state it, `scanner: <path>`: the copy in the folder git runs this project's hooks
   from (`git config core.hooksPath`; `hooks/git/` in flight-rules itself), then
   `.flight-rules/hooks/secret-scan-range.sh`, then the plugin's,
   `${CLAUDE_PLUGIN_ROOT}/hooks/git/secret-scan-range.sh` or
   `~/.claude/plugins/cache/*/flight-rules/*/hooks/git/secret-scan-range.sh` (highest
   version). The project's copy first: it is the one the project's CI runs, an adapted
   one included, and the one a branch that changes it changes. The cost: a project copy
   behind the plugin's runs with its older behaviour, which the doctor names with a ❌
   and the line that updates it. Exit 0 → ✅ with the command, its status and its summary
   line. Exit 1 → ❌ with its report, which names commit, file and pattern and never the
   value, and the way through it prints. A hit the person calls harmless (a key-shaped
   example a branch added and removed) stays ❌: going ahead, at the scan or the note
   gate, is the person's decision and command, never the assistant's. Exit 2 → ❌
   *could not scan*, with what it printed. None of the four exists → ❌ *not run*: never
   report a scan not run, and never run the patterns by hand in its place.
   flight-rules' doctor, `hooks/flight-rules-doctor.sh` in the plugin or a
   flight-rules checkout, says what is missing and prints the command that puts it in.

   Then a credential literal, by hand, over the added lines of `git diff
   <dest>...HEAD` (the `+` lines inside hunks, as the guard's `ADDED` awk selects them:
   a `grep -v '^+++'` header filter also drops an added line that begins `++ `):
   `(password|passwd|secret|token|api_?key)["']?[[:space:]]*[=:][[:space:]]*["'][^"'$\{]{8,}`
   — let through `<angle-bracket>`, `REDACTED`, `CHANGEME`, `EXAMPLE`, `placeholder`,
   `your-…`, `…-here`, `xxxxxxxx`. The scan above leaves it out, as `pre-commit` does:
   it is wrong too often to fail a CI job on. Apply **no exemptions** here: the guard
   skips prose files and honours `flight-rules: allow` at commit time; this is the
   second look, so it reports those too, as ⚠️. ❌ on any other hit (redact values).
7. **Debug-logging check** — new `console.log` / stray print/debug lines: ⚠️ warn.
8. **Conventional commits** — every commit on the branch starts with an allowed prefix
   (`feature:` `fix:` `refactor:` `test:` `docs:` `chore:` `ci:`; `hotfix/` branches use
   the fix word, `fix:` at the default; `ci:`, a change to the CI, has no branch prefix
   of its own). The six before `ci:` are `{CHANGE_TYPES}` at its default: the conf's
   `CHANGE_TYPES` words replace them; a value that is not a list of words is ❌, naming
   it (the doctor says what is wrong with it); with `off` (or `none`), alone, no first
   word is checked and the item says so, but a `fixup!`, `squash!` or `amend!` commit
   is still ❌ (below). A prefix may carry a scope, `<type>(<scope>):`
   (`fix(hooks):`), and a `!` before the colon (`refactor(hooks)!:`, a change its users
   must act on). git's own subjects pass as they are: `Revert "<subject>"`, which
   `git revert` writes and the rule's revert route makes, `Reapply "<subject>"`, which
   reverting a revert writes, and a merge's — `Merge branch '<name>'`, `Merge
   remote-tracking branch '…'`, `Merge tag '…'`, `Merge commit '…'`, `Merge pull request
   #…` or `Merge <url or path>` with nothing after it but `into <branch>`, item 0's merge of the destination among them (a hand-typed
   `Merge …` is not one): any of these refused, the remedy at merge time is a history
   rewrite. A `fixup!`, `squash!` or `amend!` commit, which `commit-msg` lets through, is ❌
   until it is squashed into the commit it names.
9. **Single-purpose scope** — commits describe one coherent concern; ⚠️ if clearly not.
10. **Merge-conflict markers** — none added in the diff.
11. **Dependency audits** — `npm audit --audit-level=high` / `pip-audit` (or the
    ecosystem's equivalent). ❌ on new high/critical introduced by this branch;
    ⚠️ + explicit note for pre-existing findings on the destination.
12. **No untracked env/secret files** staged or appearing.
13. **Tests accompany source changes** — source files changed without a test change:
    ⚠️ list them. For a fix, ⚠️ unless the PR shows the new test run against the
    UNFIXED code and failing — a test written after the fix, or against a helper the
    fix introduced, cannot fail on the old code and so evidences nothing.
    A new assertion that is **not** red against the unfixed code — a characterisation
    test, or a new suite for code that already worked — is not thereby excused: ⚠️
    unless the PR shows it failing against a deliberate break of the thing it claims to
    check. Half of this repo's own new assertions have been vacuous on first writing
    (wrong match direction, an anchor that could never match, a fixture whose setup
    failed under `2>&1`), and each passed against the code it was supposed to test.
14. **Migrations present if models/schema changed** — ⚠️ if not.
15. **New TODO/FIXME/HACK** — ❌ unless the line cites the open issue that tracks it, in
    whatever form the project's tracker resolves (`#123`, a key, a URL): unfinished work
    is an issue, not a comment. ⚠️ for provisional phrasing on an added comment or prose
    line — "for now", "temporary", "remove after", "until we" — with no issue and no
    condition. Judge comments and prose, not identifiers or string literals: a token
    grep over the diff flags enum members such as `ActionStatus.TODO`.
16. *Retired; numbered so later items keep theirs.*
17. **Docs match the change** — ask **"what claims does this diff make false?"**, then
    go find them. Not a grep for renamed symbols: a change that renames nothing and only
    makes a sentence untrue leaves every grep empty. Run narrowly it has missed four
    times in this repo, the last on 2026-09-14 — a rule's **Required** entry was updated
    and its **Forbidden** entry, three lines away, still described the old behaviour.
    Search `README*`, `docs/`, `rules/`, `skills/`, `CLAUDE.md`, `AGENTS.md` and code comments —
    header and inline — for the BEHAVIOUR, including the places that state it as a rule
    rather than naming the code. ❌ if a doc still describes the old behaviour; ⚠️ if a
    behaviour change touched no doc and the PR does not say why. A deleted comment line
    that carries an anchor (issue, PR, sha, date) is ⚠️ unless the PR names the reason
    that went — age is not a reason.
18. **Rules earn their place** — for every item the diff adds to or widens in a rules
    file (`rules/`, `.flight-rules/rules/`, `master-rules.md`, `CLAUDE.md`, `AGENTS.md`): the PR names the
    warrant, what goes wrong without it, and how it is enforced. The warrant is an
    event (commit/PR/sha/date/probe — a private-repo sha and date counts; a probe for a
    refusal or a check, one a slip could also reach), an
    `UPSTREAMS.md`-pinned source the item was adapted from, or the failure description
    itself declared as testimony. Enforcement is a hook, a CI check, or a skill with check number;
    "advisory" only with the reason it cannot be checked.
    ❌ if any of the three is missing; ⚠️ if the diff was not put through adversarial
    review (`/dg`) with the verdict and each finding's disposition in the PR body. A
    deletion or tightening skips those but must say what it drops and where that is now
    covered. **Folds from an upstream are additions**: a paragraph adopted by hand from a
    source the project adapts, into `rules/` or `skills/`, costs a reader exactly what an
    authored one does. Its warrant is the pin.
19. **Datetimes stored without a zone** — grep the diff's added lines. ❌ on a
    timestamp or datetime column declared without a timezone, or on `datetime.now()`
    with no tz argument, or `date.today()` (the machine's local date — take
    `datetime.now(<tz>).date()`), or the stack's equivalent. ⚠️ on
    `new Date(…)`, `time.time()` or a locale date parse — right for a reader, wrong for
    storage, so say which this one is. Converting a stored UTC instant for a reader is
    never a hit, whoever the reader is: a screen, an email, a report, a scheduled job.
20. **Swallowed errors** — grep the diff's added code lines (not comments, prose or
    examples) for a catch-all handler whose body only passes, returns or is empty
    (`except:` / `except Exception:` then `pass` or `return`; `catch (e) {}`; the
    stack's equivalent), and for a body line added under an existing catch-all (read
    the hunk's context): `raise` turned into `return` adds no `except` line. ⚠️ on each
    hit: it turns a failure into "nothing happened". A project linter rule that flags
    each of those shapes satisfies it — check that it does: ESLint `no-empty` misses a
    catch that only returns.
21. **What the checks started is stopped** — a server, database, container, watcher or
    background job started for items 1–3, or by this session on this branch, is stopped
    before the stamp; `ps` and the stack's own tools (`docker ps`, …) show what still
    runs from this worktree. One neither the checks nor this session started — the
    developer's own server, an editor — is named, not stopped: ask before stopping anything you did not start. A container the checks created is removed, not only
    stopped (`docker compose down`, `docker rm`): a stopped one still takes disk space.
    One left on purpose is reported as `LEFT RUNNING: <what> — <why>; stop with
    <command>`. ⚠️ on one with no reason: it outlives the branch, and once the worktree
    is removed it runs from nowhere (AppliHawk, 2026-10-24). `post-merge` prints
    what is still running from the worktree, and its Compose containers, when it lists
    it for removal; a container with no Compose label is tied to no directory, and only
    this item finds it.

## Report

Numbered ✅/⚠️/❌ summary table — every ✅ that ran something names the command, its exit
status and its last line of output, so "passed" is evidence, not a claim. The two can
disagree: a runner printing "402 passed" above a summary line while exiting 1 reads
green to a human and red to CI — then:
- Any ❌ → `Result: NOT READY` — do NOT stamp.
- `git status --porcelain` prints anything → a ⚠️ row naming the files: *uncommitted, not
  reviewed*. The checks read `git diff <dest>...HEAD` and the stamp vouches for the
  commit alone, but the tests ran with these edits on disk — say so; commit them and run
  again if they belong to the branch. Advisory: no hook sees what was on disk when the
  tests ran.
- Clean → `Result: ✅ READY TO MERGE` and stamp — the tree it checked, and one `ran:` per
  command run, with its exit status and last line of output, as the table has them. The
  merge gate refuses a note without both. Each `ran:` goes in single quotes, so a
  `"`, `$` or backtick in a command or its output is written as it is (a `'` in it is
  written `'\''`):
  ```bash
  git notes --ref=pre-merge-check add -f -m "passed: $(date -u +%Y-%m-%dT%H:%M:%SZ) branch:$(git branch --show-current) tree:$(git rev-parse 'HEAD^{tree}')" -m 'ran: <command> → exit 0, <last line>' HEAD
  ```

Always end with: this command does not merge or push; warnings are non-blocking but
must be acknowledged; run `/dg` for adversarial review of code changes; merging needs
explicit user confirmation — and on a protected branch that is now enforced rather than
asked for, so a merge the user did not request is refused (`commit-msg`; the stamp this
skill writes proves a check ran, not that anyone wanted the merge).
