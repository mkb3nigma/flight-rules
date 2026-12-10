# flight-rules

[![Claude Code plugin](https://img.shields.io/badge/Claude_Code-plugin-8A63D4)](.claude-plugin/plugin.json)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Status: beta](https://img.shields.io/badge/status-beta-orange)](#flight-rules)

Generic, project-agnostic engineering rules and AI workflows, distilled from real
projects (first: [AppliHawk](https://applihawk.com)). One source of truth — projects
consume this repo instead of maintaining drifting copies.

The name is borrowed from NASA's *flight rules* — the accumulated, written-down
procedures for every situation a mission has already encountered, so nobody improvises
a known problem twice.

Everything here is **plain Markdown and tool-agnostic**: the same files work with
Claude Code, Codex, Copilot, Antigravity, or any assistant that reads Markdown
context. A thin Claude Code plugin wrapper is included so Claude installs the skills
natively.

> **Beta.** flight-rules is pre-1.0: its rules, skills and rule IDs can change in any
> release. Each [CHANGELOG.md](CHANGELOG.md) entry says what changed and, from 0.23.0 on,
> under *Upgrading*, what an adopter must do.

> **What the hooks are for.** They catch the slip, not someone who means to get past
> them: [What these hooks are — and are not](hooks/README.md#what-these-hooks-are--and-are-not).
> What flight-rules is for, and what it holds to, is [MISSION.md](MISSION.md).

## How it flows

One hub, two directions. Improvements from the sources this playbook adapts flow **in**
(reviewed via `/upstream-check`); the playbook flows **out** to every project (pulled and
reconciled via `/rules-sync`) — so nobody maintains a drifting copy.

```mermaid
flowchart TB
    subgraph sources["Upstream sources"]
        direction LR
        S1["dinesh-gilfoyle"] ~~~ S2["karpathy-skills"] ~~~ S4["mattpocock-skills"] ~~~ S5["karpathy-llm-wiki"]
    end
    sources -- "/upstream-check" --> FR["flight-rules<br/>(single source of truth)"]
    FR -- "/rules-sync" --> P1["AppliHawk"]
    FR -- "/rules-sync" --> P2["other projects"]
```

## Layout

```
MISSION.md What flight-rules is for — the questions every change to it answers
rules/     Principles a project's CLAUDE.md / AGENTS.md should point at; rules/opt-in/ only where the project names one, in its conf or there
skills/    Invocable workflows — see the catalog below
hooks/     Enforcement templates — git merge-gate hooks + agent commit/secret guards
.claude-plugin/   Claude Code marketplace + plugin manifests
UPSTREAMS.md      Sources this playbook adapts from + last-synced refs (see /upstream-check)
```

The skills say what the workflow is; the hooks make it non-optional: `hooks/git/`
gates merges into protected branches and refuses a commit that stages a key, and its
`secret-scan-range.sh` reads a branch's or a push's commits for one (`/pre-merge-check`
runs it, and your CI can), `hooks/agent/` stops the assistant committing,
destroying or force-pushing a protected branch, or committing secrets. The agent guard
ships with the plugin; the git hooks are copied in once per clone. Both read
`.flight-rules/conf` — see `hooks/README.md`. This repo runs those hooks on itself,
straight from `hooks/` with no copy in between, so the rules repo obeys its own rules
and cannot drift from them (CI runs the hook suites on macOS and Linux).

**In a project that adopts it**, flight-rules keeps everything in one folder,
`.flight-rules/`: `conf`, the branch policy every hook and skill reads; `hooks/`, the
git hooks, committed, which `core.hooksPath` points at; `worktrees/`, the feature
worktrees, git-ignored (`WORKTREE_DIR` moves it); and `docs/`, the records the skills
write for the project, committed — the design record `/ux` keeps (`DOCS_DIR` moves it).
The project's own rules and its
deltas to a skill live there too — `master-rules.md`, `rules/`,
`skills/<name>/EXTENSIONS.md` — as [`multi-ai-setup`](rules/multi-ai-setup.md) lays out.

## Rules

Always-on principles a project's rules entry point points at. A rule in `rules/opt-in/`
applies only where a project names it: in `.flight-rules/conf`, `OPT_IN_RULES=<name>`,
which the session-start hook injects; or, for an assistant without the hook, in the
entry point. The conf a first install writes lists the ones there are.

| Rule | Governs |
|---|---|
| [`engineering-principles`](rules/engineering-principles.md) | How to approach a change — scope discipline, verify before claiming done, suggest better ways, judge ideas on merit not authorship |
| [`git-worktree-workflow`](rules/git-worktree-workflow.md) | One change per branch via worktrees; never commit to a protected branch |
| [`multi-ai-setup`](rules/multi-ai-setup.md) | Conventions for running more than one AI assistant in a repo |
| [`opt-in/code-design`](rules/opt-in/code-design.md) | *Opt-in.* The code an assistant writes: one definition per fact, failures decided, partial updates, repeats, deploys, structure, names, comments and tests — each rule with what goes wrong without it |
| [`opt-in/communication-style-sbar`](rules/opt-in/communication-style-sbar.md) | *Opt-in.* A reply that reports work or asks for a decision runs Situation, Background, Assessment, Recommendation, decisions last, in plain language |

## Skills

Invocable workflows. In Claude Code they're slash commands; in any other tool they read as plain Markdown procedures.
A **guide** is a skill with topic files beside it, read on demand: `/ux` loads only the topics a task needs.

| Skill | Does | Reach for it when |
|---|---|---|
| [`/dg`](skills/dg/SKILL.md) | Adversarial review — one persona defends, one tears it apart | Pressure-testing code, a design, or a decision |
| [`/diagnose`](skills/diagnose/SKILL.md) | Structured debugging — reproduce, minimise, fix, verify | A bug you can't one-shot |
| [`/feature-start`](skills/feature-start/SKILL.md) | Open a new branch as an isolated git worktree | Starting any unit of work |
| [`/pre-merge-check`](skills/pre-merge-check/SKILL.md) | Automated pre-merge checklist — tests, secrets, docs-match-the-change, and more; stamps a git note the merge-gate verifies | Before merging a branch |
| [`/code-design-check`](skills/code-design-check/SKILL.md) | Check a change, or a whole codebase, against the `code-design` rules; reports findings and changes nothing. A large codebase asks first, since it costs a lot of time and AI tokens | Before review, or to see how an existing codebase stands against the rules |
| [`/ux`](skills/ux/SKILL.md) | Interface guidance — accessibility, states, forms, perception, cognition and visual craft, plus the project's design record and theme; loads only the topics a task needs | Building, changing or auditing anything a person sees or operates |
| [`/pr-create`](skills/pr-create/SKILL.md) | Push the branch and open a GitHub PR with the checklist in the body | Ready to raise a PR |
| [`/mission-ready`](skills/mission-ready/SKILL.md) | **Pre-deployment check.** The commit, the artefact, the target's config, the data, the way back and the check afterwards, each reported with its evidence; advisory — it stamps nothing and nothing enforces it; it checks a release and runs no deploy, printing the deploy command | A build is about to go where people use it — a server, a package registry, an app store |
| [`/commit`](skills/commit/SKILL.md) | Guarded commit — protected-branch, secret-scan, and test-coverage checks | Every commit |
| [`/docs-lint`](skills/docs-lint/SKILL.md) | Health-check living docs for drift, contradictions, and stale claims | Docs start to rot |
| [`/rules-sync`](skills/rules-sync/SKILL.md) | Pull the latest playbook and reconcile a project's local copies | After the playbook updates |

Maintaining flight-rules itself, `/upstream-check` checks the sources in `UPSTREAMS.md` for
changes to fold in. It lives in this repo's `.claude/skills/` and does not ship.

## Consuming from a project

**Claude Code (skills, native):**
```
/plugin marketplace add mkb3nigma/flight-rules     # or the local clone path
/plugin install flight-rules@flight-rules
```

Then start a new session in the project. The first one shows a `flight-rules doctor`
message with the command that installs the git hooks (the merge gate and the secret
scan) into `.flight-rules/hooks/`, and, on a first install in a project with no conf
(`hooks/README.md` → *Git hooks* says when), writes `.flight-rules/conf` with every
setting commented out at its default; run it and commit
both. A plugin cannot do this step
itself: the hooks are the project's own committed files, and Claude Code has no install
event for a plugin to act on. Every other clone needs them wired once, because git config is
per clone: its first session's doctor message prints the command (the plugin's
`install.sh`, which wires the committed hooks without replacing them). (The message needs `jq` or
`python3`; without either, doctor's findings reach only the assistant.) **Your
project's own git hooks keep running**, after flight-rules' checks: the install records
where git read them — `.git/hooks/`, a global or system `core.hooksPath`, or a folder of your own
such as `.githooks/` or husky's `.husky/_`, which it leaves as it is — in
`git config flight-rules.projectHooks`, and names the ones that keep running — and the
few that do not: `reference-transaction`, and a name flight-rules has no file for. A clone
installed before 0.30.0 runs nothing new until you run
`git config flight-rules.projectHooks default` in it; doctor names the hooks it would run
first (`hooks/README.md` → *Your project's own hooks*). A hook manager that sets
`core.hooksPath` on each install, as husky does: run flight-rules' install after it, in
the same script.

**Updating:** `/plugin` → update, then start a new session — the session-start checks run
only when one starts. After `/reload-plugins` instead, your next prompt says the session
is on the new version and that a new session is what loads its rules and runs the checks. If a git hook is behind the new release, that session's doctor
message prints the sync command with `--stale-only`: it replaces only copies identical
to an older release, and leaves a hook you changed alone and names it. To have the sync run on its own,
set `HOOK_SYNC=auto` in `.flight-rules/conf` (see [Parameters](#parameters)) — except
in a checkout on a protected branch, the main checkout in the worktree workflow, where
it only reports and prints the commands a person runs on a branch. A
project with no conf writes the commented default with
`bash <plugin>/hooks/git/install.sh --conf`. A conf turns on the open-branch warning:
the day's first session warns at the limit. Each release's
[CHANGELOG](CHANGELOG.md) entry starts with anything the update needs from you.

**Codex and Antigravity (skills and principles, by plugin):** both install this plugin as
it is, from a clone: `codex plugin marketplace add <clone>` then `codex plugin add
flight-rules@flight-rules`, or `agy plugin install <clone>`. Both get the skills.
Antigravity also loads `engineering-principles.md` into every session. Codex runs no
plugin hooks; for the same session-start injection Claude Code gets, add this
`SessionStart` entry to `~/.codex/hooks.json` (inside its `hooks` object, if the file
exists) and trust it when Codex asks, or in `/hooks`. It needs `jq` or `python3`:

```json
{ "hooks": { "SessionStart": [ { "hooks": [ { "type": "command",
  "command": "bash -c 'd=$(ls -d ~/.codex/plugins/cache/flight-rules/flight-rules/[0-9]*/ 2>/dev/null | sort -V | tail -1); f=\"${d}hooks/session-start-rules.sh\"; [ -n \"$d\" ] && [ -f \"$f\" ] && exec bash \"$f\"; exit 0'"
} ] } ] } }
```

It runs the newest installed version, so an update needs no edit, and does nothing
without the plugin. Codex re-asks for trust when the command changes; `codex exec`
skips an untrusted hook without a word. Or add the
rules pointer below to the project's `AGENTS.md`. Neither tool runs
flight-rules' agent hooks, so no doctor reminds you to wire the git hooks — the merge
gate and the secret scan. Do it yourself: the first time in a project,
`bash <plugin>/hooks/git/install.sh --from <plugin>/hooks/git` and commit `.flight-rules/hooks/`;
in every other clone, `bash .flight-rules/hooks/install.sh`; after a plugin update, the first command again
(not `--stale-only`, which knows only Claude Code's plugin cache), then review the diff before
committing: this form also replaces a hook you marked `# flight-rules: adapted`. `<plugin>` is
`~/.codex/plugins/cache/flight-rules/flight-rules/<version>` or
`~/.gemini/config/plugins/flight-rules`.

**Any AI tool (rules, by pointer):** add one line to the project's rules entry point
(CLAUDE.md, AGENTS.md, `.flight-rules/master-rules.md`, …):

> Generic engineering rules: read `~/Projects/flight-rules/rules/` (or the repo URL).
> Project rules extend and override them.

That line does not opt in to anything in `rules/opt-in/`: each rule there applies only
where the project names it (Rules, above).

**Or just point your assistant at it.** No clone, plugin, or marketplace required — give
your assistant the repo link and ask it to incorporate the rules, or point your project's
rules file at the URL. The Claude Code plugin is a convenience wrapper, not a dependency;
a native plugin for other assistants (Copilot, …) can follow if there's demand.
However you adopt it, keep the attribution — the MIT licence simply asks that the
copyright and licence notice travel with the content ([LICENSE](LICENSE),
[ATTRIBUTIONS.md](ATTRIBUTIONS.md)).

## Project-specific extensions

Never edit these files with project details. **Generic changes flow here; project
flavor stays in the project** — a skill's deltas in `.flight-rules/skills/<name>/EXTENSIONS.md`,
the pattern [`multi-ai-setup`](rules/multi-ai-setup.md) principle 4 describes.

## Parameters

Skills refer to placeholders rather than hardcoding a project's setup. The branch
policy has **one home, `.flight-rules/conf`**, the file the hooks read —
`PROTECTED_BRANCHES`, `PR_ONLY_BRANCHES`, `NOTE_GATED_BRANCHES`, `INTEGRATION_BRANCH`,
`WORKTREE_DIR`, `MERGE_NEEDS_INSTRUCTION`, and the change types, `CHANGE_TYPES` — so the skills and the enforcement never disagree about which
branches are protected. The rest lives in the skill's `EXTENSIONS.md`. The conf's other
settings — the hook sync, the open-branch limit, `/dg`'s — are in the
[Configuration table](hooks/README.md#configuration).

| Placeholder | Meaning | Example | Home |
|---|---|---|---|
| `{PROTECTED_BRANCHES}` | branches that never take direct commits (regex) | `^(main\|staging\|dev)$` | conf |
| `{PR_ONLY_BRANCHES}` | branches that move only through a reviewed PR — no local merges | `^main$` | conf |
| `{NOTE_GATED_BRANCHES}` | branches a merge into which needs a passing pre-merge-check note | `^(dev\|staging)$` | conf |
| `{INTEGRATION_BRANCH}` | where feature branches merge | `dev` | conf |
| `{WORKTREE_DIR}` | where feature worktrees live | `.flight-rules/worktrees` | conf |
| `{CHANGE_TYPES}` | the words a branch prefix and a commit subject start with | `feature fix refactor test docs chore` | conf |
| `{TEST_COMMANDS}` | the project's suites | `pytest` / `npm run test:run` | `EXTENSIONS.md` |
| `{PLAYBOOK_PATH}`, `{LOCAL_RULES_DIRS}` | where `/rules-sync` finds the playbook and the project's local copies | `~/Projects/flight-rules`, `.flight-rules/rules/` | `EXTENSIONS.md` |

## Credits & license

MIT for original content (see `LICENSE`). Several pieces adapt other people's work and
carry their upstream licenses — notably the `dg` skill (from
[v1r3n/dinesh-gilfoyle](https://github.com/v1r3n/dinesh-gilfoyle), Apache-2.0) and the
engineering principles (from
[multica-ai/andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills),
MIT, after Andrej Karpathy's observations).

Provenance is tracked as a system, not a footnote: every adaptation is credited with its
modifications in [ATTRIBUTIONS.md](ATTRIBUTIONS.md), and each source's last-reviewed ref
is pinned in [UPSTREAMS.md](UPSTREAMS.md) so `/upstream-check` can tell when an upstream
has moved and something is worth folding back in.
