# Hooks

Enforcement for the worktree workflow — the rules stop being advisory when these are
installed. Two kinds, deliberately separated:

| Directory | Kind | Runs on | Tool-specific? |
|---|---|---|---|
| `git/` | git hooks | git itself (`core.hooksPath`) | No — pure git |
| `agent/` | assistant-event hook scripts | the AI assistant's hook events | Logic is generic; the I/O protocol is per-tool (currently Claude Code) |

**`agent/pre-commit-check.sh` is plugin-activated.** Installing or updating the
flight-rules plugin registers it as a `PreToolUse` hook — no copying, no wiring.

⚠️ That means **installing the plugin starts blocking commits on `main`**. If a project
does not want that, opt out rather than uninstalling:

```ini
# .flight-rules/conf
PROTECTED_BRANCHES=off
```

`off` turns off more than the guard — with `NOTE_GATED_BRANCHES` unset, the note gate
too — and never the secret scan: the *Protected branches* row of the
[Configuration table](#configuration) lists exactly what it stands down.

The **git hooks in `git/`** are still **files to copy**: git finds them through
`core.hooksPath`, which no plugin can set for you. Copy them to `.flight-rules/hooks/` and run
`install.sh`. No editing — they read their branches from `.flight-rules/conf`, the
one channel git hooks, agent hooks and skills all share.

> **What these are for.** They catch the workflow slip — a fix committed straight to a
> protected branch, a merge of work whose checks never ran, a `git rm` with a relative
> path after a `cd` that silently failed. They are guardrails, not a security boundary:
> anyone who means to get past them can, and an assistant given full control of a machine
> is beyond anything a repository of rules can reach. The goal is to make the accidental
> path harder than the correct one. The full statement, with what is deliberately left
> uncovered, is in [What these hooks are — and are not](#what-these-hooks-are--and-are-not).

## Contents

- [Configuration](#configuration)
  - [Where to set it](#where-to-set-it)
- [Wiring (Claude Code)](#wiring-claude-code)
- [Git hooks (`git/`)](#git-hooks-git)
  - [Your project's own hooks](#your-projects-own-hooks)
- [Agent hook scripts (`agent/`)](#agent-hook-scripts-agent)
- [What these hooks are — and are not](#what-these-hooks-are--and-are-not)
  - [With the plugin alone, a protected branch is only half guarded](#with-the-plugin-alone-a-protected-branch-is-only-half-guarded)
  - [The agent guard over-blocks prose. That is the accepted trade.](#the-agent-guard-over-blocks-prose-that-is-the-accepted-trade)

Installing is above. The first three sections configure and wire the hooks; the next
two are the reference, one entry per hook. **What these hooks are — and are not** is
what they do **not** catch — measured rather than asserted — and is worth reading
before you rely on them.

## Configuration

Every hook is configured per project **without forking it**, from
`.flight-rules/conf` — beside the rules, not inside any one tool's settings, so
every layer reads one list:

```ini
# .flight-rules/conf
PROTECTED_BRANCHES=^(main|release/.*)$
WORKTREE_DIR=.worktrees
```

A first `install.sh` (not `--stale-only`; one that finds no `pre-merge-commit` in the
folder it installs into) writes it from `hooks/conf.example` when the project has none
and that template is there: every key commented out at its default, with what it does
and the opt-in rules there are, so the settings are in view where they are set.
Uncomment a key to change it. A key left commented keeps tracking flight-rules' default.
A project installed before that, or with no conf, writes it with `bash
<plugin>/hooks/git/install.sh --conf`, which does nothing else. A `--stale-only` run,
the daily sync's or one by hand, never writes it, and nothing overwrites a conf;
`docs-consistency.test.sh` keeps the template listing every key doctor knows and every
opt-in rule.

The file is parsed as **data** (matched with `sed`, never `source`d), so a cloned
repository cannot execute code through it. `#` comments, blank lines, spaces around
`=`, and quoted values are all fine — including a comment **after** a value
(`PROTECTED_BRANCHES=^main$   # trunk-based`). An inline comment must be preceded by
whitespace, so a `#` inside a value (`^feature#1$`) is kept.

| Setting | conf key | Environment variable | Read by | Controls |
|---|---|---|---|---|
| Protected branches | `PROTECTED_BRANCHES` | `FLIGHT_RULES_PROTECTED_BRANCHES` | agent guard, `session-start.sh`, git hooks, doctor | Branches the guard defends. POSIX ERE, matched case-insensitively, as `PR_ONLY_BRANCHES` and `NOTE_GATED_BRANCHES` are, by every hook — anchor it. A Perl-style escape (`\d`, `\w`, `\s`, `\b`) is not POSIX: bash and grep can read it two ways, so the doctor warns (⚠️), naming the POSIX form (`[0-9]`, `[[:alnum:]_]`, `[[:space:]]`; a word boundary has none). To the agent guard and the `HOOK_SYNC=auto` sync, a pattern that does not compile protects every branch until it is fixed, and the guard's block names it — except on a mirror push, which any pattern refuses (#103: it used to protect none). The git hooks do the same: to `commit-msg`, every branch but a PR-only one is note-gated while it is broken (with `NOTE_GATED_BRANCHES` unset), and the refusal names it and prints the way past it; `pre-push` stops every push that deletes a branch on the remote, and its box names it. `post-merge` keeps every branch and names the pattern on every merge into the integration branch. Every hook that decides whether a branch is protected or PR-only reads a pattern as bash's `[[ =~ ]]` does as well as grep, so one GNU grep takes literally (a glob-shaped `*-prod`, an unclosed `{1`) does not compile, on Linux as on macOS (#176). `off` (or `none`) disables seven things at once: the guard's branch policy, the `checkout -b` rule, the ref gate, the warnings of a direct change (the ref gate's and `pre-push`'s), `pre-push`'s stop of a remote delete, `pre-rebase`'s refusal of a branch that is not PR-only, and — if `NOTE_GATED_BRANCHES` is unset — the note gate, whose default set is derived from this key. The secret scan stays on. |
| PR-only branches | `PR_ONLY_BRANCHES` | `FLIGHT_RULES_PR_ONLY_BRANCHES` | git hooks, agent guard | No local merge or rebase; moves only through a PR. Default `^main$`. Protected for deletion too: the guard refuses `git branch -d` of one and `post-merge` never offers one, whatever `PROTECTED_BRANCHES` names (#128), and `pre-push` stops a push that deletes one on the remote (#234) — short of `off`, which stands the guard's branch policy down, this refusal with it. `off` is honoured by every hook that reads it — the ref gate, the local merge gate, the rebase gate and `commit-msg`'s squash guard stand down, and no merge counts as a back-merge — while `PROTECTED_BRANCHES` still applies, so a direct change to a branch it protects is warned of, not refused. A pattern that does not compile makes every branch PR-only until it is fixed (#103: it used to make none): no local merge commit or rebase, no pushed branch moves off its upstream, and no push deletes a branch on the remote unless `PROTECTED_BRANCHES` is `off`. The refusal names the pattern and prints the way past it, for a branch the pattern does not mean: the command that finishes or repeats what it refused, with the pattern meant in `FLIGHT_RULES_PR_ONLY_BRANCHES`; and, for one it does, that command with `FLIGHT_RULES_GO_AHEAD=1`, as every stop prints. Where a match grants an exemption — a back-merge needs no note, a PR-only branch is outside the derived note-gated set — it takes the pattern's exact case, so `^MAIN$` gates `main` without exempting it. Where a match only quiets a warning — commits already on `origin/main` are not a direct change to `dev` — it is case-insensitive, as the gating is. |
| Note-gated branches | `NOTE_GATED_BRANCHES` | `FLIGHT_RULES_NOTE_GATED_BRANCHES` | `commit-msg` | Merging in needs a passing `pre-merge-check` note. **No default names**: unset, the gated set is *protected but not PR-only*, so a project gets the gate on whatever it calls its branches. Set it to override, or to `off`. A pattern that does not compile gates every branch until it is fixed, and the refusal names it and prints the way past it (#103). Because the default is derived, `PROTECTED_BRANCHES=off` empties it — name this key if the note gate should survive that. |
| Merge needs instruction | `MERGE_NEEDS_INSTRUCTION` | `FLIGHT_RULES_MERGE_AUTHORISED` (per-merge) | `commit-msg` | A merge into a protected branch is refused unless `FLIGHT_RULES_MERGE_AUTHORISED=1` is set on that merge. Default on. Set to `off` to drop the check. Either way the merge commit gets a `Merge-authorisation:` trailer. |
| Go ahead | — | `FLIGHT_RULES_GO_AHEAD` (per-command) | every git hook that stops | The way through every stop: `FLIGHT_RULES_GO_AHEAD=1` in front of the stopped command passes that stop, and the hook says, on the screen, what was passed. A merge taken past the note gate or the instruction check records it in its `Merge-authorisation:` trailer. Only the value `1` counts. It is the person's decision, and they type it: the agent guard refuses an assistant's command that sets it. Left set in the environment it passes every stop, which the doctor reports as a ❌. |
| Integration branch | `INTEGRATION_BRANCH` | — | `post-merge`, `session-start.sh`, skills; the routes the guard prints (the working-tree conf), and `pre-merge-commit` and the ref gate (the conf at `HEAD`) | Where features merge. Default `main` everywhere. |
| Worktree path | `WORKTREE_DIR` | `FLIGHT_RULES_WORKTREE_DIR` | agent guard, `session-start.sh`, ref gate's message, skills (the conf only) | Where worktrees live; suggested in the block message. Default `.flight-rules/worktrees`. |
| Change types | `CHANGE_TYPES` | — | agent guard, `commit-msg`, doctor, `feature-start`, `commit`, `pre-merge-check`, `pr-create` | The project's change types: the words a branch name (`<type>/<slug>`) and a commit subject (`<type>:`) start with. Default `feature fix refactor test docs chore`; `hotfix/` branches and `ci:` subjects are always allowed beside them. Words of lowercase letters, digits and hyphens, separated by spaces or commas; setting it replaces the list, so a project that writes `feat` as well sets all seven words. `off` (or `none`), alone: no branch name or commit subject is checked for its first word — `/feature-start` takes any name, `/pre-merge-check` item 8 passes saying the check is off, and every branch but `hotfix/*` is routed to `INTEGRATION_BRANCH`. A value that is not a list of change types is never guessed at, nor its good words used alone: the doctor reports it ❌, `/feature-start` and item 8 stop naming it, `commit-msg` warns of it on every commit, the agent guard refuses an assistant's commit that carries its message, and the guard's branch-creation refusal says the prefixes cannot be listed. The agent guard reads the working tree's conf and `commit-msg` the conf at `HEAD`, so the commit that adds a word is itself reminded once if it uses that word; no environment variable: the skills read the conf alone. The agent guard refuses an assistant's commit whose subject, written in the command, starts with a word not on the list; `commit-msg` reminds anyone, and stops nothing. `PROTECTED_BRANCHES=off` does not turn either off. The daily hook sync's printed route names a `chore/` branch and a `chore:` subject whatever the list holds (`session-start.sh`), so a project that drops `chore` renames them by hand. |
| Git-hook sync | `HOOK_SYNC` | — | `session-start.sh` | `auto`: the first session each day, and the first after a plugin update, runs `install.sh --from <plugin>/hooks/git --stale-only`, replacing hooks that are byte-identical to an older cached release and copying in missing ones (not a missing `install.sh`: nothing needs it to run the hooks, so doctor names it with the `cp` that restores it), then names the new files and prints the `git add` that stages them all, for you to commit. **So in the worktree workflow the main checkout, where sessions usually open, is never synced:** it rests on a protected branch (below), where `auto` only reports, and the copies change when a person runs the route it prints (#179; AppliHawk's stayed three releases behind under `auto`, 2026-11). Only a **local** `core.hooksPath` inside the checkout the session runs in is touched (inside its folder: a linked worktree nested in it, as under `.flight-rules/worktrees/`, is written into; a sibling one is not) — from a linked worktree, hooks in the main checkout are not synced (the write would land in that checkout's working tree); when one there is stale or missing the session says so and prints the command that updates this worktree's own copy instead (`--this-checkout`), to commit on its branch and merge, and when all are current it says nothing — never during a merge, rebase, `git am`, cherry-pick, revert or bisect — that skip is said, with the command to run once it is finished; on a protected branch it first compares (writing nothing), says nothing when every copy is current (one it could not read is said), and otherwise prints the route below; mid-bisect, whose working tree is an old commit, it keeps the one command — nor on a protected branch, where the diff could not be committed — protected as the agent guard decides it, `FLIGHT_RULES_PROTECTED_BRANCHES` first and case-insensitively, and a `PROTECTED_BRANCHES` pattern that does not compile counts as protected, said as such: there it only compares, names what is behind or missing, lists apart what the command leaves alone, and prints the whole route a person runs, as one `&&` chain that stops at the first command that fails — from the project's top, a worktree on a new branch cut from this one, the update there, the commit of the hooks folder — then the project's own merge, saying its paths are this plugin version's, as doctor's hint does; once this version's branch exists and is not merged, it says only that the branch waits to merge, the pull to paste if it was merged upstream (`git pull --ff-only`, as the gates print), and the commands that delete it, its worktree first, if it is abandoned; an older version's unmerged branch is named beside the route, which replaces it (silent when all are current); with `--this-checkout` it updates that worktree's copy even when git runs the hooks from the main checkout (without `--stale-only`, replacing what differs there too), and the merge brings it there — and the config is never rewritten. A headless session (`CLAUDE_CODE_SESSION_ATTENDED=0`) syncs until an attended session has run that day, spending no flag, and its notice reaches no screen — so an attended session says on screen when the hook directory has uncommitted changes, whoever made them, and when git cannot fully tell (it shows what git said). A hook you adapted on purpose carries a line `# flight-rules: adapted` and is left alone and accepted; one the sync cannot read is said to be unreadable and left alone, on screen even when nothing else was synced. Default `report`: `flight-rules-doctor.sh` names each stale or missing hook and prints the sync command, and nothing is written. |
| Open-branch limit | `OPEN_BRANCH_LIMIT` | `FLIGHT_RULES_OPEN_BRANCH_LIMIT` | `session-start.sh`, `feature-start` | When this many branches are open at once — checked out in a worktree, with commits not yet in `INTEGRATION_BRANCH`, a protected one aside — the session's first run each day warns, on screen and to the assistant, naming which have passed `pre-merge-check` and wait to merge and which have not, and where the limit is set; when it cannot count (no integration branch, local or `origin/`; a git failure) it tells the assistant so. `session-start` only warns and never blocks; `/feature-start` asks before opening another (step 5) and opens it only once you say it is okay — with no one to ask, it reports the count and creates nothing. Merged means in the local `INTEGRATION_BRANCH` or in `origin/`'s as last fetched — so a branch merged by PR stops counting once fetched, while a squash-merged one counts until its worktree goes. Default `5`; `off` stands it down; any other value is taken as 5 (doctor says so). Only in a project with a conf (`.flight-rules/conf`). |
| `/dg` comic | `DG_COMIC` | — | `/dg` (an instruction, not a hook) | `always` (default): every verdict carries an ASCII comic of the best banter, with the banter score, right after its header — the decisions close the reply. `never`: no comic and no score. |
| `/dg` comic in PRs | `DG_COMIC_PR` | — | `/dg`, `pr-create` (instructions, not hooks) | Whether a review that is for a PR puts the comic, banter score included, in it. Strictly opt-in: `never` (default) keeps it out without asking, `ask` asks at the end of the verdict, `always` adds it. Ignored with `DG_COMIC=never`. |
| `/dg` round-2 wait | `DG_WAIT_MINUTES` | — | `/dg` (an instruction, not a hook) | Round 2 of the debate waits for the pre-review and the dependency scan; a run with no result after this many minutes counts as failed. A positive whole number; default `15`. |
| Records folder | `DOCS_DIR` | — | `/ux` (an instruction, not a hook) | The folder, from the project's top, where the skills keep the records they write for the project: today the design record, `design-record.md`. One copy of each, never a second; set it to the project's own docs folder to keep them there. Changing it moves no file: move the record too (`git mv`), or `/ux` finds none and offers to start a new one. Default `.flight-rules/docs`. |
| Opt-in rules | `OPT_IN_RULES` | — | `session-start-rules.sh`, doctor | Rules from `rules/opt-in/` that apply in this project, by file name without `.md`, separated by spaces or commas. Only the rule's body is injected, from its first `## `, after the principles and from the copy beside them: the plugin's, so nothing is copied into the project. A hook hand-wired in `.flight-rules/hooks/` reads the project's `.flight-rules/rules/opt-in/` instead, and says so when a named rule is not there. A name that is not a plain file name, or that names no rule, is skipped and said to the assistant, and doctor warns with the names that exist. Default: none. Where the hook does not run (Antigravity, Codex without its `SessionStart` entry), the rule's own file says how to name it by pointer instead. |

Resolution order is **environment → `.flight-rules/conf` → built-in default**, and the
conf file is read from the repo the command targets, so a session spanning several
repos gets each project's own policy.

> ⚠️ **The gate hooks read the conf from a state an incoming branch cannot edit — `reference-transaction` from the upstream, `pre-merge-commit`/`commit-msg`/`pre-rebase` from `HEAD`, not the working tree.** During a
> merge git updates the working tree *before* the hooks run, so a working-tree read
> would let the incoming branch configure the gate that judges it — a branch shipping
> `NOTE_GATED_BRANCHES=^nothing$` would wave itself through. They read
> `HEAD:.flight-rules/conf` (the merge target's committed policy) and fall back to
> the built-in default, never to the working tree. Practical consequence: **a conf
> change only takes effect on the merge gate once it is committed on the target
> branch.** `pre-commit-check.sh` still reads the working tree on purpose — it guards
> an interactive session, where an uncommitted edit should apply immediately.

The environment variables carry a `FLIGHT_RULES_` prefix because the environment is a
shared namespace; the file keys do not, because the filename already scopes them.

**Default protected set** — `main`, `master`, `dev`, `develop`, `development`,
`staging`, `stage`, `qa`, `uat`, `prod`, `production`, and `release` (bare or as a
`release/1.0` train). Case-insensitive, so `QA` and `qa` are the same branch here.

The default is broad on purpose: being stopped on a branch you did not mean to protect
costs one message, while *not* being stopped on one you did costs work. It covers the
common conventions (git-flow's `develop`, release trains, QA/UAT gates) so most projects
need no configuration at all. `hotfix/*` is deliberately excluded — you commit to a
hotfix branch, so it is a working branch, not one to defend.

> ⚠️ **The variable replaces the default list — it does not extend it.** Setting
> `FLIGHT_RULES_PROTECTED_BRANCHES` to `^integration$` protects that branch and
> *nothing else*: `main` and `dev` become unguarded. To keep the defaults **and** add
> your own, copy the whole pattern and extend the first group.

Worked examples:

| Goal | Value |
|---|---|
| Only `main` | `^main$` |
| `main` plus release trains | `^(main\|release/.*)$` |
| Trunk-based, one branch | `^trunk$` |
| Defaults **plus** `integration` | `^(main\|master\|dev\|develop\|development\|staging\|stage\|qa\|uat\|prod\|production\|integration)$\|^release(/\|$)` |

### Where to set it

- **`.flight-rules/conf`** (recommended) — tool-agnostic and committed with the
  project, so every assistant and every contributor gets the same policy. This is the
  one to use. A project that kept it in the folder flight-rules used before 0.30.0 moves it, with the rest of
  that folder: the CHANGELOG, section 0.30.0, under Upgrading.
- **`.claude/settings.json` `"env"`** — a Claude-Code-only override, for when a policy
  should apply to Claude sessions but not to the git hooks.
- **The shell environment** — `export FLIGHT_RULES_PROTECTED_BRANCHES='^main$'`. Useful
  for a one-off; not durable.

The hook does **not** read a `.env` file. If your project keeps settings there, put the
branch policy in `.flight-rules/conf` instead — `.env` is for secrets and
per-machine values, and this policy is neither.

## Wiring (Claude Code)

`hooks/wiring.test.sh` checks both paths by RUNNING every registered hook in each
environment — with `CLAUDE_PLUGIN_ROOT` set and with it unset — rather than by matching
filenames.

**With the plugin, nothing to wire** — `hooks/hooks.json` registers all three agent
hooks; pointing `settings.json` at a copy too runs the guard twice. **Without it**, keep
the scripts in `.flight-rules/hooks/` and point `.claude/settings.json` at them:

Register all **three**: without `session-start-rules.sh` **no rules are injected at
all**, and without `session-start.sh` there is no install health check. Wired so,
`session-start-rules.sh` reads `rules/engineering-principles.md` beside its own folder —
for a copy in `.flight-rules/hooks/`, the project's
`.flight-rules/rules/engineering-principles.md`; with none, it injects nothing, and the
doctor warns.

```json
{
  "hooks": {
    "SessionStart": [{ "hooks": [
      { "type": "command",
        "command": "bash -c 'exec \"$(git rev-parse --show-toplevel)/.flight-rules/hooks/session-start-rules.sh\"'" },
      { "type": "command",
        "command": "bash -c 'exec \"$(git rev-parse --show-toplevel)/.flight-rules/hooks/agent/session-start.sh\"'" }] }],
    "PreToolUse": [{ "matcher": "Bash", "hooks": [{ "type": "command",
      "command": "bash -c 'exec \"$(git rev-parse --show-toplevel)/.flight-rules/hooks/agent/pre-commit-check.sh\"'" }] }]
  }
}
```

(Equivalently, `.claude/hooks/*.sh` can be two-line shims that `exec` the `.flight-rules/hooks`
scripts — useful when migrating an existing setup without touching settings.json.)

The scripts read Claude Code's hook protocol — tool input as JSON on stdin, a
structured `permissionDecision` on stdout. To use them with another assistant, wrap
the same checks in that tool's hook protocol; the point of keeping them in
`.flight-rules/hooks/` is that the logic has exactly one home.

## Git hooks (`git/`)

- **`pre-merge-commit`** — mechanism 1 of the merge gate: **PR-only branches**
  (`PR_ONLY_BRANCHES`, default `main`) are blocked from any local merge; they move
  only through a reviewed pull request. The hook fires only when git creates a merge
  commit (a `--ff-only` pull does not), so its firing on a PR-only branch *is* the
  violation, and it needs no `MERGE_HEAD`. It only sees merges git completes in one
  step: a **conflicted** merge stops before the merge commit and never reaches this
  hook, which is why `reference-transaction` below is the actual guarantee and this
  is the early, specific message. Sync with `git pull --ff-only origin main`. A plain
  `git pull` that only catches up with the branch's own upstream is a merge commit
  under `merge.ff false`, so it lands here, and in `commit-msg` on a note-gated branch;
  both refusals name it and print `git pull --ff-only`. `pull.ff` is deliberately left
  alone: set to `true` or `only`, it lets `git pull origin <any branch>` fast-forward a
  protected branch past every gate (probed 2026-10-29).
- **`commit-msg`** — mechanism 2: **note-gated branches** (`NOTE_GATED_BRANCHES`; unset,
  the set is *protected but not PR-only*) require a passing `pre-merge-check` note on the
  incoming commit. A note passes only with its evidence (#107): a `passed:` line naming
  `tree:<hash>`, the tree the check ran on, which must be the incoming commit's, and a
  `ran:` line saying what ran. A bare `passed:`, as notes were written before, is refused,
  and the box says what it lacks — as it does for a note with no line beginning
  `passed:` (indented, mistyped, or `failed:`). The refusal prints `/pre-merge-check`, and
  describes a route for a developer working without an assistant: run the project's
  checks — its tests at the least — then record what ran on the branch's tip and finish
  the merge the refusal left in progress:
  `git notes --ref=pre-merge-check add -f -m "passed: <date> tree:$(git rev-parse '<branch>^{tree}')" -m 'ran: <what you ran>' <branch>`
  then `FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit` (`-f` replaces a note already
  there, as on a branch stamped before notes carried their evidence). Or, with nothing
  recorded, the way through the box prints: `FLIGHT_RULES_GO_AHEAD=1 git commit
  --no-edit`, which lands the merge and writes `Merge-authorisation: went ahead with no
  pre-merge-check note` into it (#149) — or, where the box named another cause (a note
  that did not check this merge, a note the gate does not take, a catch-up, a merge git
  could not check), `went ahead past the note gate:` and that cause. The box describes it rather than
  printing it ready to paste: an assistant reads the box too, and only running the
  check may write its note (`engineering-principles.md`, Stops). This check used to live in
  `pre-merge-commit` and was a **silent no-op**:
  modern git (verified on 2.55) writes `MERGE_HEAD` *after* that hook runs, so the
  lookup never found the incoming commit and nothing was ever enforced. `commit-msg`
  runs with `MERGE_HEAD` present. A non-merge commit is never stopped here — this gates
  merges; the ref gate warns of one on a protected branch — and is only reminded of its
  subject (below). A **back-merge** — the incoming commit is the tip of
  a PR-only branch — passes without a note: it already went through a reviewed PR, and
  reconciling `main` into the integration branch is what `feature-start` step 4 asks
  for. Only local branches and `origin/*` count, the name must match `PR_ONLY_BRANCHES` in
  its exact case, and the commit must be on `origin/<x>` when origin has it — a forced
  local `main`, a `MAIN` or `origin/Main` under `^main$`, or a stale `upstream/main`
  exempts nothing.
  Only `origin/<x>` spelled as the branch is compared: a ref a case apart (`origin/Main`
  beside `origin/main`) is neither required nor read.
  A **merge of the branch's own upstream** on a branch that has diverged from it — `git
  pull --no-rebase` on a `dev` holding local merges not yet pushed, after a pull request
  merged on the host — passes without a note too: a branch only behind reaches the same
  content by a fast-forward pull, with no gate at all. Only the exact tip of
  `origin/<this branch>`, set as its upstream, counts; `git pull . <branch>`, `git pull
  origin <other>` or an older commit of it is gated as usual, and a branch that is only
  behind is the catch-up above. Both exemptions, and a passing note, hold only for
  **git's clean merge**: the hook compares what the merge commits with `git merge-tree
  --write-tree` of the two sides, so a conflict resolved in the merge, or anything else
  staged with it, is refused — the note vouches for the branch's tip, which never held
  that resolution. The conflict is resolved on a branch instead — the feature branch,
  with `dev` merged into it, or for an exemption a branch cut from `dev` — tested and
  stamped there, and merged back; the refusal says so. A merge driver merge-tree honours
  passes, and so does `-X` where it resolved nothing; a conflict `-X` resolved, or a
  replayed rerere resolution, is refused. Histories with no common commit are compared
  as `git merge --allow-unrelated-histories` merged them. On git older than 2.38, which
  has no `--write-tree`, the hook cannot tell: the two exemptions are gated, saying
  why, and a stamped merge goes on as before, with a warning that nothing checked it. On
  a newer git, a `merge-tree` that fails — an error git reports while merging the same
  two commits again, a corrupt or missing object — refuses the merge, quoting git's
  error and printing both ways on: fix the cause and finish the merge, which checks
  again, or take the merge to a branch. It quotes git's first line, which under a
  `GIT_TRACE*` variable can be a trace line; the merge is refused either way.
  A passing note on a branch that **lacks the destination's tip** — stamped while
  behind, or before the destination moved on — is warned of, not stopped (#182): the
  note tested the branch's tip without those commits, so the warning names how many it
  lacks (or, where git cannot count them, says so with git's own line) and the route.
  It says only what git answered and what the note tested, never
  what the merge makes. Above the "who asked" refusal the route is still open
  (`git merge --abort`, merge the destination into the branch, test and stamp it there,
  merge back); once the merge lands, it says to run the tests on the destination —
  advice, since no hook can run a project's tests. Silent when the branch holds the tip,
  and when git confirmed the merge is its clean merge and it commits exactly the tree the
  note tested (the same branch merged again, a destination commit that changed no file).
  On git older than 2.38, which cannot confirm the clean merge, equal trees are still
  warned: a conflict resolved by taking the branch's side gives the same tree while
  dropping the destination's changes. Where git cannot answer whether the branch holds
  the tip, that is always said, with git's own line, equal trees or not. The exemptions
  above reach it only with a passing note put by hand on the incoming tip, which no
  printed route does. `pre-merge-check` item 0 asks the same at stamping time; only this
  sees a destination that moved after the stamp.
  Two things get through by design, each reached only on purpose: a commit written by
  hand into `refs/remotes/origin/<x>` — a forged ref (#122); and, under a `PR_ONLY_BRANCHES`
  typed in another case (`^MAIN$`), a branch made in that case (`MAIN`) passes as a
  back-merge when origin has no ref so spelled, or has one holding the commit — origin's
  `main` is not consulted (hook sweep, 2026-11-01).
  The same hook refuses the commit that would complete a **squash merge** into a
  PR-only branch, which creates no merge commit and so never fires `pre-merge-commit`.
  **A passing note is not consent.** The agent writes that note itself, so a stamped
  merge nobody asked for used to land with a green `✅ Pre-merge check verified` —
  measured 2026-09-10, no warning of any kind. The merge is now refused unless it says
  who wanted it: `FLIGHT_RULES_MERGE_AUTHORISED=1 git merge …`. A refused merge is left
  in progress, so the box gives `FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit`
  to finish it — a second `git merge` fails there. An agent *can* set that
  variable itself — nothing inside its own tool calls distinguishes "the user asked"
  from "the agent decided" — so this does not claim proof. It makes the unbidden merge
  a deliberate, named act rather than a silent one, and writes the outcome into the
  merge commit as a `Merge-authorisation:` trailer, which survives and is greppable.
  `MERGE_NEEDS_INSTRUCTION=off` drops the check; that is recorded in the trailer too,
  so history still distinguishes the two.
  **The commit subject's first word** (#235): a commit that is not a merge in progress
  is reminded, on stderr, when its subject — the message's first line that is not blank
  and not a comment (git's `core.commentChar` or `core.commentString`, `#` when unset or
  `auto`) — does not start with a word of `CHANGE_TYPES` or `ci:` (a scope and a `!`
  before the colon allowed), and is not one of git's own: a merge's (`Merge branch '…'`,
  `Merge branches`, `Merge remote-tracking branch`, `Merge tag`, `Merge commit`, `Merge
  pull request #`, and `Merge <url or path>` — one word holding a `/` or a `:`, then nothing but `into <branch>`: `https://…`, `/…`, `../…`, `host:repo`, `nest/o into dev` — a hand-typed `Merge two parsers` or `Merge fix:typo in parser` is reminded),
  `Revert "…"`, `Reapply "…"`, or the `fixup! `, `squash! ` and `amend! ` that
  `--fixup` and `--squash` write, which are mid-work and gone at the autosquash
  (`/pre-merge-check` item 8 refuses one left on the branch). The reminder names the subject, the
  words in force and the `git commit --amend` that renames it, and says `/pre-merge-check`
  item 8 refuses the branch while it carries it. It never stops the commit, and an allowed
  subject prints nothing. It fires for `git commit` in every form — `-m`, `-F`, the
  editor, `--amend` (`--amend --no-edit` on an old unlisted subject is reminded again) —
  and the commit that concludes a squash merge; git runs no `commit-msg` for a
  cherry-pick, a revert or a rebase's picks, so item 8 is the first to see a subject they
  carry. The list is read from the conf at `HEAD`, as the gates read theirs, so the
  commit that adds a word is itself reminded once if it uses that word. With `off`
  nothing is read. A value that is not a list of change types is warned of on every
  commit, naming the bad words, and no subject is checked until it is fixed.
  Tests: `merge-gate.test.sh` (no arguments, no network).
- **`pre-rebase`** — refuses to rebase a protected branch: `git rebase feature` on
  `main` rewrites it with no merge commit, so nothing else fires. A PR-only branch is
  told to rebase the feature branch instead; any other protected branch to merge
  (`git pull --no-rebase`), which `commit-msg` passes as a merge of the branch's own
  upstream. A `git pull --rebase` reaches it only when the branch has commits of its
  own — one that is only behind fast-forwards and runs no hook.
- **`reference-transaction`** — the backstop for everything that moves a REF, and the
  only hook that sees every one of those. One rule: **a PR-only branch may only move to
  a commit already on `origin/<branch>`.**
  Read the scope precisely: it fires when a ref moves. `git rm`, `git clean -fd`,
  `git restore`, `git checkout -- .` and `git stash drop` destroy work and move no ref,
  so **this hook never sees them** — the agent guard is the only thing between an agent
  and that class, and it leaves `git stash drop` to the person (#118). Verified
  2026-09-11 on a repo with the full gate installed: a commit on `main` was blocked and the ref held, while `git rm`, `git clean -fd` and
  `git stash drop` all succeeded and destroyed their target. It asks where the ref landed, not which command moved it, so
  the enumeration cannot fall behind. It exists because the command-shaped guards kept
  losing (all verified on git 2.55, 2026-09-10):
  `git cherry-pick` and `git revert` run **neither** `pre-commit` nor `commit-msg` —
  they are sequencer operations and fire only `prepare-commit-msg`; `git branch -f`
  and `git update-ref` create no commit, so no commit hook fires at all; and a
  **conflicted** `git merge` never reaches `pre-merge-commit`, because git stops at the
  conflict and the finishing `git commit` is an ordinary commit. Every one of those
  reached `main` unguarded before this hook. Refused, such an operation is left
  half-done, so the way through the refusal prints is the command that finishes it,
  read from what the operation left: `git cherry-pick --continue`, `git am --continue`,
  `git rebase --continue`, `git revert --continue` — for a revert of several commits,
  `git commit --no-edit` first, since git keeps no `REVERT_HEAD` then — and
  `git commit --no-edit` for a merge or a revert of one; anything else, the same
  command again.
  `git pull --ff-only`, all feature work, `fetch`, and branch creation are unaffected.
  Unlike the agent guard it reads its config from the **upstream's** committed state,
  so editing the working-tree conf — the bypass the agent guard's own block message
  advertises — does not lift it. A branch with no `refs/remotes/origin/<branch>` is not
  gated: there is no reviewed state to compare against, and a fresh `git init` must stay
  usable. That includes a repo whose remote is not called `origin` — the gate reads that
  name only.
  **A protected branch that is not PR-only** (`dev`) is **warned of, never refused**,
  when it moves to a commit that is not on its upstream, not a merge made on it (one
  whose first parent is where the branch was), not a value it has held by its own
  reflog (an undo or a redo of a local merge), and not on a PR-only branch's upstream
  (`origin/main`, reviewed there; the conf is trusted to name only reviewed branches,
  so anchor it): a commit made on it, an amend (of a merge too), a cherry-pick, a
  revert, a squash, a fast-forward or `branch -f` onto it (#115). A plain commit on `dev` passed every git hook: a probe script that lost its
  `cd` committed on local `dev`, inside a script the agent guard never read (2026-10-25).
  Anyone who means to change `dev` directly can, so the move goes ahead, and the warning
  names the commit. A merge, a pull of `dev` or of `main`, `git fetch origin dev:dev`
  and a move back onto `origin/dev` say nothing, nor does a branch with no upstream, as above. With
  `PR_ONLY_BRANCHES=off`, `main` is such a branch too.
  Tests: `ref-gate.test.sh` (no arguments, no network).
- **`pre-commit`** — the secret scan, on what the commit will actually record: a
  provider key (AWS, `sk-…`, GitHub, Slack, Google), a PEM private-key header, or a
  `.env` added, edited or renamed away (templates exempt; removing one is the only `.env`
  change let through). Every binary is read whole. Git runs it after building the commit's index, so
  `git add f && git commit`, `commit -a`, `commit <path>` and a `GIT_INDEX_FILE=`
  prefix are all covered — the agent guard scans before the command runs and saw none
  of them (#71, #72) — and a human's commit is scanned too. It is narrower than the
  agent guard on purpose: the guard's `password = "…"` heuristic warns an agent but
  would block too many ordinary commits here. A merge being concluded has its
  conflict resolution scanned, not the commits coming in: the staged diff against
  git's `AUTO_MERGE` (git ≥ 2.42; the file, or in a reftable repository the pseudo-ref —
  never a branch or tag of that name) is what was typed while resolving. Without
  `AUTO_MERGE`, `git merge-tree --write-tree` (git ≥ 2.38) works the same merge out;
  failing both, or for an octopus merge, everything staged is scanned, incoming commits
  included (#101: skipping the whole commit let a key typed into a resolution through).
  The agent guard scans a concluding commit the same way — scanning everything, it
  refused the commit that finishes a refused merge, which git's hook let through
  (0.27.0 release review) — and both refusals say not to unstage a file mid-merge:
  the merge would keep `HEAD`'s copy and drop the incoming change, with nothing said. The accepted cost: an
  incoming commit is scanned only if this hook ran when it was made, so one from before
  it, or made with `--no-verify`, lands with the merge; `secret-scan-range.sh`, below,
  is what reads those. "Being concluded" means git's
  `MERGE_HEAD` file exists and names a commit `HEAD` does not already contain (a branch
  or tag named `MERGE_HEAD` does not count, nor a leftover file naming `HEAD` or an
  ancestor, from which git makes an ordinary commit), and the
  hook says on every such commit what it scanned, naming the commit coming in, so a
  `MERGE_HEAD` left behind shows instead of narrowing the scan unseen; a `merge --squash` is an
  ordinary commit and is scanned. A clean `cherry-pick`/`revert` does not run
  `pre-commit`; one that stopped on a conflict and is finished with `--continue` does.
  For a checked false positive the refusal prints its way through,
  `FLIGHT_RULES_GO_AHEAD=1 <the same command>` — the person's to run, never an
  assistant's: it goes past the scan, says so, and still runs `pre-commit.local`.
  `--no-verify` skips the scan too, with every other hook: concluding a merge, it skips
  `commit-msg` as well, so the merge lands with no note check and no
  `Merge-authorisation` trailer. **Already have a `pre-commit`** (a linter,
  lint-staged)? Leave it where it is: flight-rules runs it after a clean scan, and its
  exit status decides the commit (*Your project's own hooks*, below). Or rename it
  `pre-commit.local` beside this one, which runs the same way — one or the other, or it
  runs twice. Tests: `secret-scan.test.sh`, `chain.test.sh`.
  **Install all of `hooks/git/`**, or the gate is half built; `install.sh` refuses
  unless all seven hooks are present, and `flight-rules-chain.sh` once they source it
  (without it no project hook runs after them).
- **`secret-scan-range.sh`** — not a hook: git never runs it. The same six patterns and
  `.env` rule as `pre-commit`, over every commit in a range, one by one, for what no
  commit-time hook read: a commit from before the hooks were installed, from a clone
  that never ran `install.sh`, made with `--no-verify`, or by a clean
  `cherry-pick`/`revert`/`rebase`/`git am` (#114). `<A>..<B>` reads what a merge of `B`
  into `A`, or a push of `B` over `A`, brings in; `<rev>` everything reachable from it;
  `--all` every ref's history but a stash's. Two dots: three (`A...B`) would read `A`'s
  own history too, and are refused. It reads each commit's added lines and the files it
  adds or changes, not its message. A merge is read for what it holds beyond git's own
  merge of its parents, the conflict resolution, as `pre-commit` reads one
  (`--remerge-diff`, git ≥ 2.36). A merge of three or more parents, which that does not
  read, is read against each parent, on any git, and said; so is every merge on older
  git. Read so, what came in through a merge is reported again, and one that merged the
  destination in shows the destination's keys as the branch's own (#210). A NUL byte is
  read both ways, dropped and as a space, so a key in a binary and one in a UTF-16 file
  are both found. A key added and removed again inside the range is reported: the commit
  that held it is in the history. Exit 0 prints one line, the commits read; 1 is a
  finding, named by pattern, commit, file and line, never by the value (a CI log is
  public); 2 is a range it could not read (a shallow clone, a revision not fetched, a
  git that failed part-way or left commits out, as it does with an object store it
  cannot write), with the cause and the fix, and nothing reported clean. A reviewed
  false positive: `FLIGHT_RULES_GO_AHEAD=1 <the same command>`, the person's to run. It
  leaves nothing behind (git's own temporary objects for a merge are removed).
  `/pre-merge-check` item 6 runs it over a branch, and `install.sh` copies it into
  `.flight-rules/hooks/` with the hooks, so a project's own CI, which has no plugin, can
  run it there. **To run it in your CI:** check out the whole history (`fetch-depth: 0`
  in GitHub Actions; a shallow clone exits 2), then `bash
  .flight-rules/hooks/secret-scan-range.sh <range>`: for a PR, `origin/<base>..<head
  sha>`; for a push, `<before>..<after>`. On a branch other than the default, where
  `<before>` is all zeros (a new branch) or not in the clone (a force push, whose old
  tip is gone), `origin/<default branch>..<after>`: `<after>` alone would read the whole
  history, and an old fixture in it would turn every new branch red. Not on the default
  branch itself, whose `origin/` copy is the pushed tip by then, so that range is empty
  and reads clean: there a first push reads `<after>`, the whole history, and a force
  push stays `<before>..<after>`, which stops with exit 2. flight-rules' own CI runs it
  so, advisory: not a required check, and `docs-consistency.test.sh` runs its range
  choice for each case. Tests: `secret-scan-range.test.sh`.
- **`pre-push`** — two checks. **It stops a push that deletes a protected branch on the
  remote** (#234): any branch `PROTECTED_BRANCHES` or `PR_ONLY_BRANCHES` names, whatever
  asked for the delete — `--delete`, `-d`, an empty source (`origin :dev`,
  `:refs/heads/dev`), or `--prune` once the local branch is gone. git hands the hook the
  deletion itself, so the shape of the push does not matter, and a command inside a
  script is seen as one typed is: on 2026-12-09 a script that lost its `cd` sent
  `git push origin --delete main` from the real checkout, and only the host's own
  protection refused it. The box names the branches, the repository the push came from
  (and its git directory, where `GIT_DIR` put that elsewhere) and the address it went
  to, with a URL's user and password part and its query string left out, here and in
  the warning below. It prints the way through, `FLIGHT_RULES_GO_AHEAD=1 <the same
  command>`, which is the route for deleting one finished branch: no pattern can leave
  out one `release/1.0` of the `release/*` it names. To retire a name altogether, it
  comes out of the pattern where that is set, as the box says: the conf at HEAD,
  through review, which counts from a checkout whose HEAD has the change, or the
  environment; where the built-in list is in force, the owner sets the key in the
  conf. A name with a byte that is not UTF-8 is matched only where the pattern need
  not match that byte, nor, on macOS, the character before it: `^release(/|$)` stops
  `release/caf\351`, `^release/.+$` does not, as in every other hook. git
  stops the whole push, so a ref named beside the delete is not pushed either, and a
  `--dry-run` is stopped as the push would be. A tag is never stopped; nor, while both
  patterns compile, is a branch neither key names. `PROTECTED_BRANCHES=off` stands it
  down. Not seen: a `--mirror` push, and a delete through the host's API (below).
  **And it warns, never refuses**, when a push puts commits on a protected
  branch that no merge brought in: those on its first-parent line that the remote lacks
  and that are not merges, up to five named and the rest counted (#144). The push is
  where such a commit does harm; the ref gate's warning came when it landed. A normal
  push of `dev` after local merges says nothing: a merged branch's commits come in as a
  merge's second parent. A feature branch pushed straight to `<remote> HEAD:dev` is
  warned of. Commits already on the remote's PR-only branch (`origin/main`) are not
  counted: they came through its review, and `/feature-start`'s
  `git push origin origin/main:refs/heads/dev` would otherwise name every squash-merged
  PR on `main`. Every protected branch is checked, PR-only ones too. A branch's first
  push is not, since it carries the history it was cut from; nor is an amended merge,
  still a merge whose first parent the remote has, which only the ref gate sees.
  **Already have a `pre-push`** (git-lfs installs one)? Leave it where it is, or rename it
  `pre-push.local` beside this one — not both: either runs after, with the same
  arguments and input, and its exit status decides the push. Tests:
  `ref-gate.test.sh`, `chain.test.sh`.
- **`post-merge`** — after a merge into the integration branch, writes a cleanup note
  (stale worktrees, deletable branches) to `.claude/post-merge-note.md` — excluded in the
  clone's `.git/info/exclude` unless the project already ignores it, so it never shows as
  untracked. After a feature merge it prints what *that* merge left — its worktree, what
  runs from it, its branch — and one line counting what earlier merges left; a pull, a
  fast-forward or a back-merge of a protected branch prints nothing — except, while
  `PROTECTED_BRANCHES` or `PR_ONLY_BRANCHES` does not compile, one line naming it, on
  every merge, and the note then lists nothing for cleanup (#176) (at most 40 lines; no flight-rules hook
  reads the file, #110; re-listing everything on every merge and pull was noise). Each command is on a line of its own, quoted to be pasted, with
  what to know about it — just merged, or refused until a push — on the line below. Under each stale worktree it names what still runs from it — processes
  working there or with its path in their command line, and Docker Compose containers
  from it, stopped ones included — so what a check started is stopped or removed before
  the worktree goes. A process is named by its ID, running time and program: on Linux
  the task name, which a process can set itself. Its arguments and argv[0] are never
  printed, as they can hold a secret. It lists them and stops nothing; a `ps`, `lsof` or `docker` that
  fails is said so, not read as nothing running (#109).
- **`install.sh`** — one-time per clone: `chmod` the hooks, set
  `core.hooksPath`, and set `merge.ff false` so the merge gate always fires
  (a fast-forward merge would silently skip `pre-merge-commit`). It installs into
  the directory the **local** `core.hooksPath` names when that is flight-rules' folder,
  else `.flight-rules/hooks/`, and writes the path once, relative to the repo root, so
  every worktree resolves its own copy; a path already set is never rewritten (an
  absolute one written from a worktree outlived the worktree and left every checkout
  running no hooks) — except one naming a folder that is not flight-rules' (below).
  Setting it moves git off wherever it read hooks before — a global or system
  `core.hooksPath`, else `.git/hooks/` — so the same run records that place as
  `flight-rules.projectHooks=default` (a value set by hand is kept, and said), and names
  the hooks there that keep running after flight-rules' own checks, any it cannot run,
  and how to run those: nothing there is moved or changed (*Your project's own hooks*,
  below). A hook there whose flight-rules hook is a copy from before 0.30.0, which does
  not run a project's own, is named as not run yet, until the copies are updated. A local `core.hooksPath` that names **a folder of the project's own hooks or a
  hook manager's** — one holding hooks git runs and none of flight-rules' (its hooks or
  chain file, by their markers; `pre-commit` aside), and not `.flight-rules/hooks/`
  (`.githooks/`, husky's `.husky/_`) — is left as it is: a full install
  puts flight-rules' hooks in `.flight-rules/hooks/`, points `core.hooksPath` there,
  records the old value in `flight-rules.projectHooks`, and prints the line that undoes
  it; run again after a hook manager took the setting back, it says so in one line.
  0.29.0 refused such a folder, or wrote into it. Outside any git repository, or with
  no git installed — a Docker build where a setup script runs it — it installs nothing
  and exits 0; a repository git refuses as of dubious ownership (a mounted repo's usual
  state) gets git's own words and its `safe.directory` line as a ⚠️, installs nothing
  and exits 0 too; doctor, run there, says "not inside a git repository" as its ❌, since
  git refuses it every command.
  A first install — one, not `--stale-only`, that finds no `pre-merge-commit` in the
  folder it installs into, as installing from nothing does — in a project with no conf
  also gets `.flight-rules/conf`, written from the `conf.example` beside `--from`'s
  directory where there is one (a `.flight-rules/conf` that is a link to nothing is a
  conf: nothing is written through it, and the install says so) (a first install copies from `--from`; without it, a
  folder with no `pre-merge-commit` stops at the missing-hook ❌). Nothing else writes one
  unasked: a conf is what tells `session-start.sh` a project uses flight-rules, and
  switches on the open-branch limit, so a clone, an update or a re-run that wrote one
  changed a project that had chosen none. Any run but `--stale-only` that writes none but copies files in or sets
  `core.hooksPath`, and finds no conf, the hooks folder in the checkout it runs in (not
  in another checkout of the repository), and their `pre-merge-commit` not yet added to
  git prints a `--conf` line instead (a first
  install that stopped part-way, run again, for one). `--conf` writes it
  and does nothing else: never over a conf (a link to nothing included, said as one), where it names the template, where there is one, and
  from the template beside `--from`'s directory or its own, failing when there is none
  there (a project's own copy, as a rule). A project's copy with its own `conf.example`
  beside its folder (`<folder>/../conf.example`) is taken for flight-rules': run without
  `--from`, `--conf` names and writes that file instead of flight-rules' template, the
  no-conf line names that copy's own `--conf`, and where its folder holds the chain file,
  the restore message prints it under "From the plugin"; where the hooks folder is in
  another checkout, that line is a full install from the copy into it, which replaces
  each flight-rules hook there that differs from the copy (a linked worktree's locally
  changed one, for one) and reports it only as synced.
  **After a plugin update**, `bash <plugin>/hooks/git/install.sh --from <plugin>/hooks/git`
  copies the seven hooks, `flight-rules-chain.sh`, the eight pass-throughs,
  `secret-scan-range.sh` and itself into the project first, then installs as usual —
  the update refreshes the agent hooks but cannot touch these, which are the
  project's committed files (AppliHawk ran four 0.22.0 hooks under a 0.23.0 plugin,
  2026-10-12). From a linked worktree whose hooks are in the main checkout, that form
  is refused — it would write into the main checkout's working tree — and prints the
  one to use there, `--this-checkout`, which updates the worktree's own copy for its
  branch to commit and merge. If that directory does not exist, git runs no hooks in
  any checkout; the refusal says so and prints the install to run in the main checkout. `--stale-only` replaces only a copy byte-identical to some release in
  the plugin cache no newer than the one installing — a newer release's copy, which a
  session on a later version wrote, is left alone and named, so an older session's sync
  does not downgrade it (a session on 0.26.x or earlier lacks that check: `CHANGELOG.md`
  0.27.0 → *Upgrading*); doctor itself names a newer release's copy as a ⚠️, not as behind — and a project's own adaptation is left alone and named — mark it
  with a line `# flight-rules: adapted` and doctor accepts it too. A project's own hook
  under a pass-through's name in flight-rules' folder is left alone too, by the full
  install as well: git runs it from there (0.29.0 told adopters to put it there). The hooks source `flight-rules-chain.sh`, so a run that cannot put it in
  place — a file of that name that is not flight-rules', or one it cannot read — writes
  nothing and prints the `mv` that sets it aside. In a folder that is not flight-rules'
  (above) the sync writes nothing and says nothing; doctor's ❌ carries the command —
  the full install with `--from`, where flight-rules' hooks are not committed yet.
  Two exceptions are
  left alone without a word: an `install.sh` that is the project's own script, not
  flight-rules' (it lacks the installer's header phrase), and a missing `install.sh`,
  which doctor names instead; without the flag
  every differing hook is replaced — a newer release's copy too, named as a downgrade —
  and one that is not flight-rules' at all (no marker, and no release's copy: a linter's
  `pre-commit`, the project's own `commit-msg`; not one under a pass-through's name) is
  replaced too, kept beside it as
  `<hook>.orig` (git does not run it), and named as it is, with the setting that runs it
  from a folder of its own (owner, 2026-11-25; #97 had it refused, which blocked the
  install over `.githooks/` and husky's folder). An earlier `.orig` is not overwritten:
  the next is `<hook>.orig.1`. The project's own
  `install.sh` is left alone. A copy that fails
  is an exit, never a "synced" line. `flight-rules-doctor.sh` prints the command
  whenever a hook is missing or behind, or the project's `install.sh` is behind,
  differs while still carrying flight-rules' marker, or cannot be read (a warning,
  not on screen: it guards nothing; one without the marker is the project's own and
  is not named; a missing one is noted with the `cp` that restores it — this
  checkout's copy, from a worktree too), and
  `HOOK_SYNC=auto` in the conf has
  `session-start.sh` run the `--stale-only` form itself. Either way the result is a
  diff to commit, new files included: `git diff` does not show them, so the last line
  names them and prints the `git add` that stages them — from anywhere in the checkout,
  and without any `.orig` it set aside: the folder, or, where the folder is a checkout's
  top, the files this run copied in. For a folder in another checkout, one that `git
  worktree list` names, it starts with a `cd` there; for one in neither this checkout
  nor those, there is none, only the line to commit them in that folder's own
  repository. A replaced `pre-commit` or `pre-push` gets the
  `mv -n` that makes it the `.local`, or, where a `.local` is there already, a line to
  merge the two by hand. Tests: `install.test.sh`.

### Your project's own hooks

git reads hooks from one folder, `core.hooksPath`, and installing flight-rules points it
at flight-rules' folder. Before 0.30.0 that meant a project's own hooks — in
`.git/hooks/`, in a global or system `core.hooksPath`, or in a local one such as `.githooks/` —
stopped running, with nothing said (probed 2026-10-24 and 2026-11-25). Now
flight-rules **adds, never displaces**: each hook, after its own check passes, runs the
hook git would have run had flight-rules not been installed — same name, same
arguments, same input, same working directory, the environment git gave — and its exit
status is the command's (`git/flight-rules-chain.sh`, which six hooks source on their
second line, after the shebang). A refusal by flight-rules' check comes first, and the project's hook does
not run; after `post-merge`, whose status git ignores, both run.

Where that hook is comes from one per-clone setting, read each time a hook runs:

| `git config flight-rules.projectHooks` | Runs after flight-rules' own checks |
|---|---|
| unset | nothing — every clone installed before 0.30.0, until a person sets it |
| `default` | the hooks where git would look with no local `core.hooksPath`: a global or system one as it is set now, else `.git/hooks/` |
| a folder | the hooks there — absolute, `~`, or relative to the checkout's top |
| `off` | nothing, by choice; doctor stops naming them |

`install.sh` sets it only where it sets `core.hooksPath` (`install.sh`, above): to
`default` on a fresh install or a new clone, to the old folder when it takes the place
of a project's own. **A clone installed before 0.30.0 runs nothing new** (owner,
2026-11-25): hooks dead since the install, a long-gone linter among them, could start
failing commits. Doctor names the hooks there and prints the line that turns them on,
`git config flight-rules.projectHooks default`, and the one that says no, `… off`.
A hook you already copied in as `pre-commit.local` or `pre-push.local` would then run
twice; doctor says so. A hook of flight-rules' you adapted before 0.30.0 has no chain
line, so it runs no project hook of its name until it gets line 2 of this release's
copy; doctor names it. A project's own hook under a pass-through's name, kept in
flight-rules' folder as 0.29.0 advised, runs in the pass-through's place, so one of that
name among the project's own hooks (in the folder `flight-rules.projectHooks` names, or
for `default` a global or system `core.hooksPath`, else `.git/hooks/`) does not (merge
the two if both should run). Doctor says so unless the setting is `off`; install, on a
run that sets `core.hooksPath` (not one that takes it back from a hook manager again).

- **Names flight-rules has no check for** run through eight identical pass-through
  files installed beside the hooks: `applypatch-msg`, `pre-applypatch`,
  `post-applypatch`, `prepare-commit-msg`, `post-commit`, `post-checkout`,
  `post-rewrite`, `pre-auto-gc` (husky's list, less the six flight-rules checks). For
  another name, copy one under it and commit it. Doctor prints the `cp` while the setting
  is `default` or a folder; install, on such a run, unless it is `off`.
- **`reference-transaction` runs no project hook** (owner, 2026-11-25): it fires
  several times for every ref a command moves, and chained it took a 30-commit rebase
  from 3.4 s to 10.5 s. Doctor names a project's own as not run unless the setting
  is `off`; install, on such a run.
- **The chain file missing** (the hooks committed without it): each hook says so in
  one line and goes on with its own check; the project's hook is not run. It once failed
  instead, which stopped every commit in every other clone with no way through printed,
  and `prepare-commit-msg` has no `--no-verify`. Doctor names it, with the `cp`. Install
  wires the hooks all the same, and prints the commands that restore it: from the
  plugin, and, where this checkout, or another that `git worktree list` names, holds the
  hooks folder and the history of its HEAD holds the file, from the last commit `git log`
  shows for it there, or that commit's first parent where it deleted the file. When
  the hooks folder is in another checkout that `git worktree list` names (from a linked
  worktree, the main checkout, for one), each command starts with a `cd` there, the
  plugin's whether or not a history line is printed, and a line says to run them on a
  branch that can be committed to. At a merge that kept one side's
  version, or its deletion, `git log` follows that side alone, so a newer change on the
  other side is not the one named.
- **Moved or gone**: a folder or hook that is not there, or not executable, runs
  nothing and says nothing, as git does with a `core.hooksPath` that names nothing;
  doctor names a recorded folder that is gone (not from a linked worktree whose main
  checkout has it, as husky's `.husky/_` is only where `node_modules` is).
- **No loops**: nothing runs when the folder is flight-rules' own, or the hook is a link
  to flight-rules', or flight-rules' hook was called by another tool's rather than by
  git. A project hook that calls flight-rules' back is stopped within five rounds: the
  first time, with one line naming the loop, where the process check finds it; else at
  five hops deep, where any chain is stopped, with a line naming the depth (no loop was
  seen, and there may be none). A nested git command still chains, within those five
  hops. The two variables flight-rules adds to a project hook's environment are
  `FLIGHT_RULES_CHAIN_DEPTH` and `FLIGHT_RULES_CHAIN_SEEN`. The stops rely on them
  reaching the call back, the first on `…_SEEN`, the depth on `…_DEPTH`: a project hook
  that clears both before it calls flight-rules' hook is not stopped. The first walks up
  from the hook with `ps` to the process that called it. Where `ps` gives no parent (no
  `ps`, or one that refuses `-o ppid=,ucomm= -p`, as BusyBox's does, or cannot run), only
  the hook's own process is checked: a pass-through's project hook, exec'd, that execs
  flight-rules' back keeps that process and is still caught the first time; any other
  call back (behind the six hooks with a check of their own, the project's hook runs as
  a child) runs until the depth stops it, at five.
- **Hook managers** that set `core.hooksPath` themselves (husky, on every
  `npm install`): flight-rules stays in front and runs the manager's folder by path.
  When the manager takes the setting back, flight-rules' hooks stop running until its
  install runs again; doctor says so in one ❌, with the command, which copies nothing, and says
  the setup line below needs this release's `install.sh` in the folder. The lasting fix is
  the project's: run flight-rules' install after the manager's, in the same script —
  `"prepare": "husky && bash .flight-rules/hooks/install.sh"`; run so, it says one line
  when the setting was taken back, and exits 0 outside any git repository; in a repository
  with no work tree (a bare one, or a folder inside `.git`) it says so and exits 1. Managers that write
  into `.git/hooks/` (lefthook, the `pre-commit` framework, `git lfs install`) are found
  by `default` where no global or system `core.hooksPath` is set; none of them was tested with flight-rules here. If one refuses to
  install, or installs into flight-rules' folder, while `core.hooksPath` is set: run
  `git config --unset core.hooksPath`, its install, then flight-rules' install again.
  A manager whose own hooks call flight-rules' (the manager in front) is not a
  supported layout.
- **Cost**: with nothing to chain, one `git config` call per hook git fires, and a bash
  start for each pass-through — about 35 ms a commit, measured on macOS arm64 (two
  pass-throughs fire per commit). With hooks to chain, each chained one adds a bash start
  for flight-rules' own check, and `default` a `git rev-parse`: two trivial project hooks
  added about 30 ms a commit (measured, #111 review). Tests: `chain.test.sh`, which
  fires the fifteen names flight-rules ships a file for in each place a project's hook
  can be but a system `core.hooksPath` (checked with `commit-msg` alone), and, where the
  chain runs the project's hook, compares what it got with flight-rules not installed.

## Agent hook scripts (`agent/`)

Guards that fire on the assistant's own events, before git ever runs:

- **`pre-commit-check.sh`** — PreToolUse guard on the Bash tool. On a protected branch
  it denies `git commit` and everything that rewrites or discards the tree without one:
  `rm` and `restore` (not a plain `rm --cached` or `restore --staged` — only safe options
  and paths, nothing wrapped around it — which untracks or unstages and touches no file),
  `reset --hard|--merge`, `clean -f`,
  `checkout -- .` and
  `checkout <rev> -- <path>`, `switch --discard-changes`, `rebase` (not its
  `--abort`/`--continue`) — not `stash drop|clear`: a stash belongs to the repository,
  not the branch (#118). From any branch it denies a push that
  force-updates, deletes or mirrors over a protected branch (`-f`, `--force*`,
  `+refspec`, `--delete`, `origin :main`, `--mirror`); a push that names some other
  ref is judged on that ref, not on the branch you happen to stand on, so post-merge
  cleanup from the protected branch is not blocked. It also denies `git branch -d`/`-D`
  of a protected branch — local deletion, which `post-merge` was found recommending —
  and of a PR-only one, whatever `PROTECTED_BRANCHES` names (#128).
  The push check reads `PROTECTED_BRANCHES` alone: where a PR-only branch is left out
  of it, the guard refuses its local delete and lets `git push origin --delete` of it
  through, and it lets a `--prune` push through whatever it would delete (measured
  2026-12-09). `pre-push` stops both (#234); a gap in the guard is closed by the git
  hooks, not by another matcher (the layering lesson, below).
  A command string is split at `;`, `&`, `|`, `(`, `)` and newlines before any matcher
  reads it, so a subshell, brace group or loop body hides nothing. A redirect is not a
  split point: glued to a word the guard reads — the git verb, a flag or the target
  (`git commit>/dev/null`, `… main>/dev/null`) — it hides that word, and the command gets
  through; `git commit -m x>/dev/null` is still refused. An open gap (#138).
  **Targets are read per simple command**, not per command string. On a **protected** branch of the project
  it denies `git checkout -b`/`-B` and `git switch -c`/`--create` — branches are
  created as worktrees (workflow rule 6), and the block shows the command. That applies
  while you stand on a **protected** branch, which is when a branch made in place puts
  feature work in the main checkout. "The
  project" is its main checkout *and every worktree of it* — they share one
  `--git-common-dir`, which is how a worktree is told from an unrelated repo whose
  branches are none of this project's business.
  The target repo is resolved **per segment**: a `cd` sets it for the segments after
  it, a `git -C <dir>` sets it for its own segment only, and `-c`/other global options
  are normalised away so every matcher sees `git <verb>`. A `cd` inside `( … )` or `$( … )` ends at the `)`, as in
  the shell (#70) — for branch policy, a best guess: a paren inside quotes, a heredoc
  or a `case` pattern is not told from a real one, so the scope can be wrong either
  way, and the ref gate is the backstop. The secret scan does not depend on it: it
  reads the repo of **every** commit (#69), the cwd, and every repo any `cd` in the
  command names, so a key staged in a repo the command visits blocks the commit and
  the deny names the repo. A merge in progress is exempt so conflicts can be
  resolved.
  On any branch of the project, an assistant's `git commit` whose message is written in
  the command is refused when the subject does not start with a word of `CHANGE_TYPES`
  or `ci:` (a scope and a `!` before the colon allowed; git's own merge subjects, as
  `commit-msg` reads them, `Revert "…"`, `Reapply "…"`, `fixup! `, `squash! `, `amend! `
  pass) — `-m`, `-am`, `--message`, the first of several `-m`, a `$(cat <<'EOF' …)`
  heredoc, `--amend -m` — or when the message is there and its first line cannot be read
  (`-m "$MSG"`, a command substitution): the refusal says to write the first line out
  or commit with `-F <file>`. A commit with no message in the command (`-F`, the editor,
  `--amend --no-edit`, `-C`), or with `--fixup` or `--squash` (git writes the subject),
  or an empty one (`--allow-empty-message -m ""`), passes, for `commit-msg` to read. The
  command is read in one linear pass, quote- and heredoc-aware, by `awk`; a scan that
  cannot run is a refusal, not a pass. Under a `CHANGE_TYPES` that is not a list of change types, a
  commit carrying its message is refused, naming the bad words, until the owner fixes
  it. It is checked last, after the branch policy and the secret scan, and
  `PROTECTED_BRANCHES=off` does not turn it off; `CHANGE_TYPES=off` does. What it does
  not read is under *What these hooks are — and are not*. A person's commit is never
  stopped: the guard reads only an assistant's commands. The branch-creation refusal's
  `Prefixes:` line is built from the same list, `hotfix/` last, and left out with `off`.
  Regardless of branch, a commit is denied with a `.env` added, edited or renamed away (templates
  `.env.example|sample|template|dist` and `.env.md` exempt; removing one is let
  through), a provider key (AWS,
  `sk-…`, GitHub, Slack, Google), any PEM private-key header, or a credential literal
  outside test and prose files (`docs/`, `locales/`, `i18n/`, `translations/`,
  `*.md|rst|txt` — keys are still caught
  there). A line marked `flight-rules: allow` is a reviewed exception. It reads the
  index as it stands before the command runs, so anything the same command stages is
  not in it; the git `pre-commit` hook is the scan that sees those. The repo's own diff
  settings — colour, an external diff, a textconv, a `-diff` attribute, `diff.relative`
  — do not change what it reads, and short of the size limit below nothing a file
  contains exempts it: a NUL or `\001` used to mark a file "binary" and skip the
  credential-literal check for it, so one planted byte muted the warning (#76). The
  cost is that a small binary holding a quoted credential-shaped string is reported
  too; `flight-rules: allow` has no line to sit on in a PNG, so a checked false
  positive there is committed by the owner, whose own commands this guard does not
  gate, or lives under a fixtures/ path. A real binary (a NUL in its first 8000 bytes) over
  1 MB is not read, because reading a large asset whole can outlast the hook's timeout
  and let the commit through unscanned; the git `pre-commit` hook reads those.
  Needs `jq` or `python3`; with neither it denies git commands with an install hint
  rather than silently switching off. It also uses `sed`, which is in every base system
  the hooks target. The compound-command SPLIT is pure bash, though: when that shelled
  out to `tr`, a PATH without `tr` made a forced push and a branch deletion naming a
  protected branch ALLOWED from a feature branch, silently — the ref they name is read
  by splitting the command, and nothing announced the dependency.
  Tests: `pre-commit-check.test.sh` (no arguments, no network).
- **`flight-rules-doctor.sh`** — is the enforcement actually installed, and current? Checks `core.hooksPath`,
  every hook's executable bit *and* that each one still contains the string that makes
  it that hook (a present, executable stub enforces nothing; one it cannot read is said
  to be unreadable, ❌, since git cannot run it either), that each one is this
  release's copy — byte-identical to an older cached release is ❌, differing from every
  release is ⚠️ since it may be the project's own adaptation, and either prints the
  `install.sh --from` command — the chain file and the pass-throughs, a `core.hooksPath`
  that names a folder not flight-rules' (one ❌, with the install that puts flight-rules
  in front), the project's own hooks and which of them run (*Your project's own hooks*),
  `merge.ff`, the guard's parser, the conf's keys and
  regexes, that every script `.claude/settings.json` wires exists, and that the guard
  is wired once and actually enabled, and — with the plugin on — that no command or
  skill of the user's or project's own, named like a plugin skill, runs in its place
  (⚠️; a file with a line starting ``Read and follow `…skills/<name>/SKILL.md` `` or
  ``Use the `flight-rules:<name>` skill`` is a pointer, not a shadow) — every one a state that has
  failed silently before. It also checks a worktree
  folder `.gitignore` does not cover, a
  hand-wired `session-start-rules.sh` with no rules to inject, and
  `FLIGHT_RULES_GO_AHEAD` left set in the environment (❌: it passes every stop). `session-start.sh` runs it daily and prints only problems.
  Tests: `flight-rules-doctor.test.sh`.
- **`session-start.sh`** — SessionStart banner: once a day per project (a headless session spends no
  flag, so it runs until an attended one has that day), and again after a plugin update, runs `flight-rules-doctor.sh` and lists worktrees whose branches are already merged
  so they get cleaned up. The plugin wires it to UserPromptSubmit too, as `--prompt
  --plugin`: no event fires on `/reload-plugins`, so the first prompt after a reload that
  changed this session's plugin version says so, and that a new session loads the rules
  and runs these checks (#94). It compares the version recorded for the session id at
  session start, and runs nothing else; a headless session skips it. Hand-wired there is
  no plugin to reload, so the snippet above does not wire it, and without `--plugin` a
  copy records nothing. Doctor's ❌ problems, the command that fixes them, and a hook sync
  are printed as `systemMessage`, so they appear on the user's screen — in a project
  that uses flight-rules (a conf at the root, `.flight-rules/conf`, flight-rules' hooks
  installed, or its gate committed in `.flight-rules/hooks/` where this clone runs no
  hooks — `core.hooksPath` unset at every scope, or a local one naming a folder that is
  gone). A repo with no `core.hooksPath` is shown the install hint
  once; one running another tool's hooks (husky), or a directory outside a repo, nothing.
  ⚠️ warnings never go on screen, since some are true by choice and would repeat daily.
  Everything goes to the assistant as `additionalContext` (with neither `jq` nor `python3`, plain stdout, which only the
  assistant sees). Reads
  `INTEGRATION_BRANCH` and `WORKTREE_DIR` from the conf when present, and lists merged
  worktrees.
  A branch is matched by its whole name: `grep -w` counted `-` as a word boundary and
  reported a worktree on `fix/auth` as merged because `fix/auth-tokens` was.
  Tests: `session-start.test.sh`.
- **`session-start-rules.sh`** — injects `rules/engineering-principles.md` into the
  session, and after it each `rules/opt-in/` rule the conf names in `OPT_IN_RULES`. A plugin surfaces skills, commands and hooks as live primitives, but its
  `rules/*.md` are just files: installing the plugin does not put them in the model's
  context, and this is what does.

  **The injection happens once, at session start, and updating the plugin does not redo
  it.** `/reload-plugins` refreshes skills and hooks on disk while the running session
  keeps the text it was given — reported 2026-09-15 by a session that had just read the
  new version's SKILL.md from disk and was still following the previous version's
  principles. Nothing in this repo can re-inject into a live session; **a new session is
  what picks up a rules change.** The header names the plugin version, which turns
  invisible staleness into something a reader can check against the plugin directory.
  Tests: `wiring.test.sh` — the rules arriving is asserted before the version in every
  install shape, because reading the version must never cost the rules.

## What these hooks are — and are not

**They are guardrails against mistakes, not security controls.** Every one is trivially
bypassable by someone who means to: `git commit --no-verify`, `git merge --no-verify`,
editing the hook script, or repointing `core.hooksPath`. That is unavoidable — the
hooks live in a repository their user controls, and any design that "fixed" it would
break the requirement that they work for anyone who clones without the plugin.

This is deliberate, because the failures worth preventing are the accidental ones:

- committing to `dev` out of habit, in the wrong terminal tab
- merging a branch whose checks were never run
- a `git rm` issued with a relative path after a `cd` silently failed
- an assistant taking a shortcut past a block it does not understand

Known blind spots, by the same logic: a git alias (`git ci`) and `$(which git) rm`.
Neither happens by accident.

A third, confirmed by test: **`git merge --squash` lands on a note-gated branch without
a `pre-merge-check` note.** The note gate reads `MERGE_HEAD`, and a squash writes
`SQUASH_MSG` instead, so the commit-msg hook sees an ordinary commit and lets it
through; the ref gate warns of it as a direct commit, where the branch has an upstream.
`--squash` is a deliberate choice of merge strategy, typed by someone who knows
what it does — it is not the habit-and-wrong-tab failure this layer exists to catch, and
gating it would mean treating every commit on the branch as a possible merge. On a
PR-only branch this does not arise: `reference-transaction` refuses the ref move whatever
produced it.

**A direct change to `dev` is warned of, not stopped** (#115, #144) — at the move and at
the push. A warning is only as good as the screen it reaches: a script that sends its
output to `/dev/null` shows neither, and `git push --no-verify` skips `pre-push`. A
`dev` with no `origin/dev`, and a branch's first push, are not checked at all. The ref gate
reads `origin` only, as the PR-only rule does: a fast-forward pull into `dev` from
another remote (a fork's `upstream`) that brings plain commits is warned of; a pull that
makes a merge on `dev` is not.

**A scan of what is pushed comes after the push** (#114). `secret-scan-range.sh` in CI
reads a commit once it is on the remote: a real key there is leaked already, and the
scan tells you to revoke it; it does not prevent the leak. Only a scan before the push
prevents it, and nothing in flight-rules runs one at `git push` (a `pre-push` scan is
a follow-up, to be weighed on the false positives this one meets). It reads each
commit, so a key a branch added and removed is reported even though the tip no longer
holds it; and it has no list of reviewed findings, so a whole-history scan repeats an
old fixture every run.

**A project's own hook runs after flight-rules' checks, and outside them** (#111).
Its `pre-commit` runs after the secret scan, so what it stages — a formatter's
rewrite — goes into the commit unscanned, as with `pre-commit.local`. Its
`reference-transaction` never runs. A hook manager that sets `core.hooksPath` back
turns flight-rules off until flight-rules' install runs again; until then only
doctor says so.

**A commit subject is read where the commit can be seen, and nowhere else** (#235).
The agent guard reads the command as typed, as a shell would, in one pass: single-quoted,
double-quoted (with `\"`), `$'…'` and backtick words are stepped over whole, a `$( … )`
is read as commands of its own, a `$(( … ))` or `(( … ))` closed by `))` as arithmetic
(one that is not, `((git commit …) || …)`, as a subshell in a subshell), and a heredoc's
body (`<<EOF`, `<<'EOF'`, `<<-EOF`) is skipped to its terminator. It reads a `git commit`
only where that is the command of its simple command — at the start, after `;` `&` `|`
`(` `)` or a newline, a `{` or `}` word, inside `$( … )` or backticks, behind `if`,
`then`, `else`, `elif`, `do`, `while`, `until`, `!`, `{` and `VAR=value` words (a quoted
value too), with git's own options before `commit` stepped over (`-C <dir>`, `-c
<key=value>`, `--git-dir` and the others that take a value) and a backslash-newline
counting as a blank. So a commit named inside quoted text — a `grep` or `rg` pattern, an
`echo` into notes, a `gh` body, a `sed` address, a `jq` argument, a message quoting a
route — or inside a heredoc being written to a file is not read, and a script line `git
commit -m init` written through a heredoc is text, not a commit. Each commit it reads is
judged where it is aimed, as the scan follows the command: each `cd`, `pushd` or
`builtin cd` (ending at the `)` of a subshell; its options, `--` and redirections before
the path stepped over) and the commit's own `-C`, attached or apart, with `~` and `$HOME`
expanded. Only the commits it reads decide whether the check runs: one aimed at another
repository, at a directory it cannot know (another variable, `cd -`, after a `popd`), at
a directory that does not exist or holds no repository, at a repository concluding a
merge, or two aimed at worktrees whose confs set different lists, and the check stands
down for the whole command. So `cd nope; git commit -m wip` — the `cd` fails, and the
commit runs in the shell's own directory — is not checked: commit-msg reminds of it.
With `CHANGE_TYPES=off` the scan does not run at all. Otherwise a scan that cannot run
(awk failing) refuses the commit, one aimed at another repository included, since until
the command is read the guard cannot tell where a commit is aimed. Not read either: a commit run through another command (`env X=1 git
commit …`, `time`, `command`, `sudo`, `nohup`, `bash -c '…'`, `eval`, or a script fed
to a shell through a heredoc, `bash <<EOF`, `sh -s <<EOF`, `ssh host <<EOF`); a commit
inside a `function f { …; }` body (an `f() { …; }` body is read where it is defined,
called or not), or behind a `case` pattern written with its opening paren (`case $x in
(a) git commit …;; esac`); anything after a quote that does not close. A commit with no message in the command (`-F`, the
editor, `--amend`, `--no-edit`, `-C`), with `--fixup` or `--squash`, or with an empty
one, is left to `commit-msg`. Two shapes reach no check at all, as before this check
existed: the guard's first test for a commit reads `git commit` on one line, after its
own option stripping, so `git \<newline> commit …`, `git -c key="a b" commit …`,
`git -C "dir with space" commit …` and `git 2>/dev/null commit …` are not seen as
commits by the branch policy or the secret scan either — the segment matchers' gap, handled apart from this check (#239). Command position was
tried and rejected for the matchers that guard against destroyed work (*The agent guard
over-blocks prose*, below), where a miss costs a file; here a miss costs a reminder and
an amend, and the reader here knows quotes, which those matchers do not. `commit-msg`
reads every commit, a person's too, but git runs it for no cherry-pick, revert or rebase
pick, so a subject those carry is first seen by `/pre-merge-check` item 8; and it skips a
line that starts with the comment character, so with `-m` or `-F`, where git keeps such
a line, a real first line starting with it (`#123 fix: …`) is skipped and a later line
named. With the plugin alone and no git hooks installed there is no reminder at all. No
hook reads a branch's name: only `/feature-start` step 3 checks its prefix, and a `git
worktree add -b` typed by hand skips it.

**The design rule follows: close the paths reachable by accident; do not contort the
design to stop someone acting deliberately.** A guard that catches the careless case
and is honest about the willful one is more useful than one that poses as a security
boundary and isn't.

**It assumes a competent developer.** flight-rules exists so the small, easily
overlooked thing is not missed — not to babysit. Where it cannot proceed safely it
stops, says why, and prints the command where there is one. Its own automation (the
sync, doctor) does not act on the developer's behalf to get round the stop — it makes
no branch or worktree for them (#99) — and it adds no block for a mistake a competent
developer would not make (owner, 2026-10-21).

**A stop is not a block: every one prints its way through** (owner, 2026-11-11, #151).
The secret scan, the PR-only gates, the rebase gate, the note gate and `pre-push`'s
remote-delete stop each print
`FLIGHT_RULES_GO_AHEAD=1 <the command>`, and with it in front the command goes ahead —
said on the screen every time, and written into the merge commit's
`Merge-authorisation` trailer where the note gate or the instruction check was the stop
(a merge past a PR-only gate gets no trailer). The instruction check prints
`FLIGHT_RULES_MERGE_AUTHORISED=1 git commit --no-edit`, for a merge the person asked
for; it takes `FLIGHT_RULES_GO_AHEAD=1` as well. A git hook cannot tell a person from an assistant, so the stop is
the same for both and the way through is the person's: the developer takes it when
they mean it. The agent guard refuses an assistant's command that sets the variable,
even when the person told it to go ahead (#155): the assistant prints the command and
the person runs it (`engineering-principles.md`, Stops). Where the guard is not wired
the rule alone holds the assistant back, and the use is still said and recorded. What the refusal offers besides — a PR, a
worktree, `/pre-merge-check` — is still the route that leaves the work checked.

**Known gap, recorded and not fixed: a PR-only branch with no `origin` copy.** The ref
gate judges a PR-only branch against `refs/remotes/origin/<branch>`. Where there is none
— a repo with no remote, a branch never pushed — a local merge into it that
`pre-merge-commit` refused can be finished with a plain `git commit --no-edit`: no
stop and no `Merge-authorisation` trailer — only the secret scan's line naming the merge
it concludes. Measured on 2026-11-11 in a repo with no remote (0.29.0 release review, D6). The gap is
older than the way through; the box that prints `git commit --no-edit` is newer. A
PR-only branch with no remote has no PR to go through, so the owner's call
(2026-11-11) is to record it rather than add a stop.

**Known gap, measured: a mirror push that deletes a protected branch** (#234).
`git push --mirror`, or a plain push to a remote with `remote.<name>.mirror` set,
deletes every branch the remote has and the clone does not. git gives `pre-push` no line
for those deletions (probed 2026-12-09, git 2.56: the hook saw only the refs the push
created, and on a second mirror push no line at all), so the stop above cannot see
them. The agent guard refuses an assistant's `git push --mirror`, reading the text
`--mirror`; an assistant's plain `git push origin` to a remote with
`remote.origin.mirror` set gets past it (reproduced in review, 2026-12-09), as does one inside a
script or typed by a person, and nothing here stops them. The host's own branch
protection is the stop for it. `ref-gate.test.sh` pins the measurement, so a git that
starts to give the hook the line is noticed. Nor is a delete through the host's API a
push — `gh pr merge --delete-branch` on a pull request whose head is a protected
branch, `gh api -X DELETE …/git/refs/heads/<branch>`: no git hook sees it, and it is
the host's to stop (#237).

### With the plugin alone, a protected branch is only half guarded

`core.hooksPath` cannot be set by a plugin — git offers no mechanism — so the **git**
hooks need one `install.sh` run per clone. Until that happens a project has the agent
guard and nothing else, and the agent guard does not match every way a ref moves.
Measured 2026-09-11 on a plugin-installed project that had not run `install.sh`, on a
protected PR-only `main`:

| Command | Verdict |
|---|---|
| `git commit`, `git rm` | blocked (agent guard) |
| `git merge`, `git cherry-pick`, `git revert` | **allowed** |
| `git branch -f main …`, `git update-ref refs/heads/main …` | **allowed** |

`git merge feature/x` was confirmed moving `main` with no layer objecting. `flight-rules-doctor.sh`
reports this at session start — naming `core.hooksPath` and `merge.ff` with the commands
to fix both — so the state is loud, not silent. **Run `install.sh`.** With the git hooks
present, `reference-transaction` refuses every one of those.

**Teaching the agent guard to cover them was tried and abandoned**, and the attempt is
recorded so it is not tried a fourth time. Adding matchers for those five commands
produced, in one afternoon: a no-op `git rebase --abort` prefix that disarmed the whole
new matcher (`main` moved, merge landed); `git branch -M <name>` renaming the protected
branch out of existence; `git update-ref --stdin`, whose refs are not in the command
string at all; quoted target names; and `git merge X && git branch -f main Y` escaping
because the dispatch is a first-match chain, so targets are read only from the first
matcher that fires. The suite reported 553 passed, 0 failed throughout.

The lesson is a layering one, and it is the same error twice in opposite directions. The
guard was once *relaxed* on the belief that the ref gate backstopped it — it does not
cover the destructive class, which moves no ref. It was then *tightened* on the belief
that it could do the ref gate's job — it cannot, because matching command strings is
open-ended and each new matcher brings its own bypass. **The agent guard is an early,
specific message. The git hooks are the enforcement.** A gap in the guard is closed by
installing the git hooks, not by adding a matcher.

There is also a cost to trying: a guard that blocks legitimate work teaches the next
agent to route around blocks, and the block message names the opt-out. A ruleset
restrictive enough to be safe against every shape is one nobody follows.

### The agent guard over-blocks prose. That is the accepted trade.

It matches a git verb anywhere in a command SEGMENT, so writing *about* a git command
can read as running one — `echo "never git rm on main" >> notes.md` is refused. In a
repo whose product is documentation about git, that is not rare.

Measured 2026-09-11 against 405 commands taken from real sessions:

| Standing on | Denied | False positives |
|---|---|---|
| a feature branch | 6 / 405 | **0** — all six correct (`checkout -b`, force-push to `main`) |
| a protected branch | 25 / 405 (6.2%) | 15, all prose; none contained a destructive git command |

The exposure is confined to a protected branch, which the worktree workflow keeps you off
except for sync, cleanup and docs.

**Fixing it was attempted and rejected.** Matching only in "command position" requires
knowing what is inside quotes, which a regex cannot tell: the attempt allowed
`git commit -am "feat: add -h shorthand"` — an unwrapped commit on `main` — because a
quoted `-h` disarmed every matcher, and three more bypasses besides. Each failed *open*.
A pure-bash shell lexer would fix those particular cases and leave the shape: a hand-made
approximation of shell parsing whose gaps resolve to "allow".

So the guard stays strict. A false positive costs a turn. A false negative costs a file
with nothing behind it — per the scope note above, the ref gate does not catch that class.
Anyone revisiting this needs a rule the attempt lacked: **every uncertainty resolves
toward deny** — an unrecognised construct keeps the strict behaviour rather than skipping
the check.

That rule settles real trade-offs. When the merge gate turned out to read its config
from the working tree — letting an incoming branch relax the rule judging it — the
config route was closed, because changing one line of config is something that happens
by accident, or that an agent does to get unblocked. The *other* route to the same
outcome, rewriting the hook script itself, was left open: it is conspicuous, it would
stand out in review, and closing it would mean moving the hooks out of the repo. Same
outcome, very different odds of being reached by accident, and only one of them worth
engineering against.
