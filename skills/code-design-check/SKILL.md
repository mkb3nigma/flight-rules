---
name: code-design-check
description: Check a change, or an existing codebase, against the code-design rules (rules/opt-in/code-design.md) — one definition per fact, failures, partial updates, repeats, deploys, structure, names and comments, tests. Reports findings; changes nothing.
argument-hint: "[a PR number, a git range, or a path; nothing = this branch's change]"
---

# /code-design-check — Code Against the Code-Design Rules

## Project extensions

Read `.flight-rules/skills/code-design-check/EXTENSIONS.md` first if the project has
one: folders to leave out of a codebase check. It overrides the defaults below. It turns
no rule off: the session, this check and `/dg` read one rules file, and opting in is to
all of it (owner, 2026-11-29).

## The rules are one file

This skill holds no rule. Read the file the session's assistant is given, so that the
session, this check and `/dg` hold one text. The first of these that holds:

- `OPT_IN_RULES` in `.flight-rules/conf` names `code-design`, and the assistant's hook
  settings (`.claude/settings.json`, or another tool's) run
  `.flight-rules/hooks/session-start-rules.sh`, directly or through a shim that execs
  it: the hook is hand-wired, and it injects
  `.flight-rules/rules/opt-in/code-design.md` (not opted in, it injects none, and the
  next of these holds);
- the rules entry point (CLAUDE.md, AGENTS.md, …) points the assistant at a copy: with
  no hook, that is the one the session reads;
- `rules/opt-in/code-design.md`, two folders up from this file, is there: the plugin's,
  which its hook injects;
- otherwise `.flight-rules/rules/opt-in/code-design.md`.

Read it even where the session was given the rule at its start: an update since then is
in the file, not in the session. If it is not there, stop and say so; do not check from
memory. Where another of these paths also holds a copy and it differs from the one read,
the report says so (*Report*): an assistant reading that copy works to other rules. A
finding cites a rule by its ID and quotes nothing the file does not say.

The project has opted in where `OPT_IN_RULES` in `.flight-rules/conf` names
`code-design`, or where its rules entry point points the assistant at the file as a rule
to follow; a list of rules available is not that. The check works either way. Where it
has not, the findings say what the rules would ask; nothing obliges the project.

Then read `breaches.md` beside this file: for each rule, the shapes a breach often takes
and where to look for them.

## Two modes

**A change**: the argument is a PR number, a git range, or nothing: this branch against
the destination `/pre-merge-check` names for it, as `git diff <dest>...HEAD`, plus what
`/dg` step 1 reads for an empty argument, where there is any. Where that destination is
one to ask about, ask, listing each candidate as the range it would check (the conf's
`INTEGRATION_BRANCH` as `<it>...HEAD`, and `main...HEAD`); with nobody to ask, stop and
print that list, so the next run can name one.

1. Read the diff, and enough of each changed file to follow it.
2. For each rule, decide from the rule whether its case arises in the changed lines. A
   rule whose case does not arise is not reported.
3. For CD1, CD8, CD12, CD15 and CD17, search the whole codebase, not the diff: for each
   record shape, rule, constant, list of values, decision per kind, chain, name or
   mechanism the change adds, look for one already there.
4. A breach in lines the change did not write is marked **already there** and kept out
   of the count against the change.

**A codebase**: the argument is a path, or the words "the codebase".

1. Map it: the languages, the source folders, the file count and line count. Leave out
   vendored and generated code, and the folders the extensions name, and say what was
   left out.
2. Decide from each rule whether its case can arise in this codebase at all. Mark a rule
   whose case cannot **does not apply**, with the reason.
3. Choose what will be read. Up to about 200 source files, all of them. Past that, run
   the searches in `breaches.md` for each rule that applies, listing file names only,
   and read those, plus the ten largest files and the ten most often changed of those
   still there (`git log --format= --name-only -- <path> | sort | uniq -c | sort -rn`,
   each name checked to exist).
4. Where that is past about 50 files, say what it costs, and wait before reading
   further: *"This audit reads <n> of <total> source files (<lines> lines). It takes a
   long time and a lot of AI tokens; how many cannot be estimated honestly. Go ahead?"*
   Go on only on a yes. With nobody to ask, do not go on: report the map, the choice and
   the question.
5. For each rule that applies, run its searches in `breaches.md` (past about 200 files,
   step 3 has run them), and read each candidate before calling it a breach. A search
   hit is not a finding. Report at most five findings a rule in full; one shape that
   recurs is one finding that names its places and its count.
6. Say what was read and what was not. Never report that a codebase follows a rule:
   report "none found in what was read", and what that was.

Either way, change nothing. Fixing is a separate task, asked for by name, one finding or
one rule at a time (`engineering-principles.md` §3).

## Report

As `engineering-principles.md` §7 asks. The first lines: the mode; what was checked
(for a change, the range and its tip, and whether committed work, changes not yet
committed, or both were there; for a codebase, the path and the commit); whether the
project has opted in; which rules file was read, and any copy that differs from it
(*The rules are one file*); for a change, the number of findings against it, with those
already there counted apart. Then the findings:

| ID | Where | Rule | Finding | Fix | Already there? | Rating |
|---|---|---|---|---|---|---|

`Where` is a file and line. `Fix` is the smallest change that would satisfy the rule;
where the rule leaves the fix to the person, the options it names. **Rating**, by
effect: Major — data lost or wrong, money spent, a duplicate sent to a person, or a
safety check switched off; Medium — the next change to this code is slower or riskier
than it need be, and the finding says how; Minor — the rest. A finding that goes on to a
`/dg` review is graded there, by its rules.

For a codebase, then one row for each rule:

| Rule | Result | What was searched and read |
|---|---|---|

`Result` is one of: findings (their IDs), none found in what was read, does not apply,
not checked.

Then: where two rules pulled against each other, and which reading the finding took.

## What this is not

It is not `/dg`. `/dg` argues over whether a change is right and ready, with a defender,
an attacker and a verdict, and covers security, performance and tests. Where the project
has opted in, its reviewers are sent the rules file, found as above, but not
`breaches.md`: this skill goes rule by rule with those searches, once, and gives no
verdict on merging. Run it when the question is these rules alone, before a review whose
pre-review it feeds, or on a codebase with no change to review.

Nothing here is checked by a hook: whether two pieces of code state one fact, or a step
is optional, is a judgement. It is not the project's linter, and not a security review.
