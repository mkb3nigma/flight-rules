# Mission

> What flight-rules is for, so that a change is judged against it and not only for
> being correct. This file is for the people and assistants who change flight-rules;
> `hooks/README.md` → *What these hooks are — and are not* is the adopter-facing
> statement of the guard half.

## What it is

flight-rules helps a competent developer — working alone or with AI assistants, which it
holds to the same standard — keep good code hygiene: the small things that are easy to
overlook — a check not run, a doc left describing the old behaviour, a claim of "done"
with nothing behind it, a worktree left behind — and four catastrophes: a leaked key, a
commit on a protected branch (anyone's on one that moves only by a reviewed PR, an
assistant's on any), a protected branch moved without review, work destroyed or history
rewritten, either on a protected branch. It is one source of truth, consumed by many
projects and any assistant that reads Markdown. That is the core of the job.
Beside it sit guides, loaded only when the work calls for one, which cost a project
that never calls them one skill description; and opt-in rules (`rules/opt-in/`), a way
of working some projects want and others do not, which apply only where a project
names one, in its conf or its rules, and nowhere else.

The standard is one; the restraint is not. flight-rules reminds the developer and
restrains the assistant. A hygiene slip is reminded of, never stopped. A catastrophe is
stopped once, and the stop prints the one command that goes ahead anyway: a stop with
its way through printed is not a block, and flight-rules never blocks the developer.
The person takes the way through when they mean it, and runs it themselves; an
assistant leaves it to them.

It is not a security boundary (principle 1), and not a project's CI or its own checks:
those live in that project — its pipeline, its extension files. What it finds
left behind that it did not make — a container testing started — it names, and does not
stop.

## What it holds to

1. **Hygiene, not a security wall.** Anyone who means to get past it can, and it does
   not try to stop them. It assumes a developer who can take responsibility and never
   blocks them — where it stops, the way through is printed (principle 5) — and adds no
   stop for a mistake a competent developer would not make.

2. **Evidence over assertion.** A claim is checked, not trusted — by a hook where one
   can, by the command, its exit status and its output where one cannot. A rule is here
   because a named failure, a pinned upstream or declared testimony says so, never
   because it is best practice; a pre-existing item with no warrant is given one, or
   declined by the owner at the release review (`AGENTS.md` → *How a rule gets in*),
   and the decision recorded. What the hooks do *not* catch is measured and written down
   (`hooks/README.md`'s tables), not implied away. Adapted work is credited and pinned
   to the ref reviewed.

3. **Generic, and tool-agnostic.** Everything that ships would belong in any project
   that adopts it, with any assistant, a thin adapter for one tool included; an opt-in
   rule meets question 2's own test for one. A project's own flavour lives in that
   project's extension files and own rules (README → Layout); this repo's own `AGENTS.md`, `CLAUDE.md` and conf
   are its extension. Logic in a shipped script that a tool's
   config merely wires is the playbook's; a capability that exists for one tool only is
   one-tool, and question 2 weighs it.

4. **Lightweight.** `engineering-principles.md` is injected into every session of every
   adopting project; the rest of `rules/` is read on the pointer, and `rules/opt-in/`
   only where a project names the file, injected or by pointer; a skill loads its
   description always and its body when invoked; hooks cost context only when they
   speak, and maintenance always. A `rules/` line goes when its warrant is gone or
   another line covers it (`AGENTS.md` → *How a rule gets in*, point 3); a refusal goes
   when what it costs outweighs what it catches (question 1).

5. **Stop and say.** Where it cannot go on, it stops, names what it saw and why that is
   refused, and prints the legitimate route where one exists and, always, the one command
   that goes ahead anyway — both ones a person can take without an assistant, since the
   developer working alone is served as much as the one working with one. Where nothing needs doing, its hooks
   and checks say nothing: a notice that repeats on every healthy run is noise, and
   noise hides the warning that matters. flight-rules' own automation — the sync, the
   doctor — makes no branch, worktree or file write for the developer to get round a
   stop. The assistant takes the legitimate route and leaves the way through to the
   person — going ahead is the person's decision, and they run it themselves — and
   pushes nothing unasked.

## The five questions

Every change answers question 3, with its lines added by class. Beyond that, a change
answers the questions that apply to it, and says in a phrase which do not and why:

- All five apply to a change that adds or widens a rule, a refusal, a check (a CI gate
  included) or its wiring, a skill step, or a line that reaches a session. Making a
  check stricter widens it.
- A change that weakens or removes one of those — or a test of one, a documented
  boundary, a claim an upstream pin supports — answers question 1 with what it cost or
  why its warrant no longer holds, and question 2 with what an adopter loses with it. It
  names what it drops, and where that is covered or why it need not be.
- Anything else — a test or doc that weakens nothing, a fix or refactor that changes
  none of the above, an attribution, a CHANGELOG entry, a version bump, this repo's own
  conf — names what it is.

The answers go where the change is reviewed: the PR body, or, for a branch merged
locally, the commit message of the change itself.

1. **What went wrong without it — and was that reached by accident?** A slip — the wrong
   terminal tab, a `cd` that failed, a habit — an assistant acting without the
   developer's decision, or a shape an assistant emits routinely (a subshell, a chain,
   `git -C`) is what this repo guards against. A failure reached only on purpose by the
   developer — a crafted command, a forged byte — is recorded as an issue with its
   disposition and no fix scheduled, and is **not a warrant** for a refusal or a check;
   a probe counts when the path it shows is one a slip could also take. For a `rules/`
   or `MISSION.md` line, or a skill step, the warrant `AGENTS.md` → *How a rule gets in*
   names is the answer; the accident test is asked of a refusal or a check. A removal
   answers with what the refusal cost — false positives, turns, the route-around it
   taught — or why its warrant no longer holds.
2. **Would every adopting project want it, with any assistant?** Asked of what ships:
   this repo's own `AGENTS.md`, `CLAUDE.md`, `MISSION.md`, conf and CI do not, and answer it so. If
   the honest answer names one project, it belongs in that project's extension; one
   tool, it ships only as the thin adapter principle 3 allows. For an opt-in rule the
   question is narrower: would more than one project want it as written — no project's
   names or values in it — and does a project that does not name it lose nothing? A
   change that ships also
   says, under its CHANGELOG entry's *Upgrading*, what an adopter already on the
   previous release must do, or that nothing is needed; and an update never silently
   undoes what an adopter set — a hook copy newer than its own, a conf value they chose:
   a change that must replace one says so there.
3. **What does it cost — every reader, and whoever maintains it?** Lines added and net,
   by class (the *Releasing* paragraph of `AGENTS.md` names the classes), stated with
   the change — advisory, no check reads it — and summed at the release, where
   `pr-create` 2b reports them with the CHANGELOG entry beside the number. This makes
   the cost visible; nothing in flight-rules refuses a release for its size — the
   owner's decision, with the number in view, is the gate. Size is not the failure;
   what hides in it is: a large diff is read for these questions subsystem by
   subsystem, as `/dg` reads it for defects. `AGENTS.md`'s test mandate decides how a
   gap is closed, not whether; the tests a closed gap needs are part of its cost.
4. **Does it stop and say, or act for the developer?** When it stops: does it name its
   cause, print the legitimate route where one exists, and print the one command that
   goes ahead anyway — each one a person can take without an assistant? What does the
   stop cost the person working alone, each time they meet it? An assistant's shortcut
   warrants restraining the assistant, not a cost the person pays on every run.
   When nothing needs doing, do its hooks and checks stay quiet, run after healthy run?
   A new or stricter stop on a plausible everyday command is the owner's call — name the
   commands it would stop, then ask.
5. **Is it enforced — or honest that it is not?** A hook, a CI check, or a skill with
   the check number — for a ref movement, a git hook (*What follows*); "advisory" only
   with the reason it cannot be checked. A dormant rule with a real warrant stays:
   nothing is cut for being advisory or for not having fired lately.

## What follows

- Prefer checks whose misfire is a false positive, not a silent pass. Question 1 decides
  whether a check exists; once it does, a construct it sees but cannot read is stopped,
  not waved through (`hooks/README.md` → *every uncertainty resolves toward deny*),
  its way through printed like any other stop's; what it stops wrongly is part of its
  cost under question 1. A check's own crash, timeout or missing tool fails loud,
  unconditionally (`engineering-principles.md` §2); where the fix adds a refusal on
  legitimate work, question 4 applies.
- A ref movement is the git hooks' to stop — for a person and an assistant alike, since
  a git hook cannot tell them apart, which is why its stop prints the way through. On a
  protected branch that is not PR-only, a person's commit is warned of, not stopped
  (owner, 2026-11-09). The agent guard reads the assistant alone, and is an early,
  specific message, not the enforcement (`hooks/README.md` → the layering lesson).
- Where the questions are asked: `pre-merge-check` item 18 asks a rules-file diff for
  its warrant and its enforcement; `/dg` asks every change in this repo the questions
  that apply to it (`.flight-rules/skills/dg/EXTENSIONS.md`), and the whole release diff at
  `pr-create` 2b, subsystem by subsystem. No hook checks any of them, and questions 2, 3
  and 4 only `/dg` asks — advisory, and said so.

## How this file changes

By the owner's decision. No hook reads this file: `pre-merge-check` item 18 asks its
three asks — warrant, failure, enforcement — of what a diff adds to or widens in it, and
a cut names what it drops and where it is now covered; `/dg` reviews the diff with each
finding's disposition recorded where the change is reviewed; the owner merges. An
assistant does not edit the mission to admit a change: if a change cannot answer the
five questions, the change gives way — or the assistant reports the question it cannot
answer as a finding for the owner, who may change this file.
