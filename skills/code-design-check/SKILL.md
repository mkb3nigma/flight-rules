---
name: code-design-check
description: Check a change, or an existing codebase, against the code-design rules (rules/opt-in/code-design.md) — one definition per fact, failures, partial updates, repeats, deploys, structure, names and comments, tests. Reports findings; changes nothing.
argument-hint: "[a PR number, a git range, or a path; nothing = this branch's change]"
---

# /code-design-check — Code Against the Code-Design Rules

## Project extensions

Read `.ai/skills/code-design-check/EXTENSIONS.md` first if the project has one: folders
to leave out, its layers, rules it has turned off, and `{PLACEHOLDER}` values. It
overrides the defaults below.

## The rules are one file

This skill holds no rule. Read the rules now, from the first of these that exists:

1. `.ai/rules/opt-in/code-design.md` in the project: its own copy, which it may have
   adapted.
2. `rules/opt-in/code-design.md`, two folders up from this file: flight-rules' own.

Read the file even where the session was given the rule at its start: an update since
then is in the file, not in the session. If neither file is there, stop and say so; do
not check from memory. A finding cites a rule by its ID and quotes nothing the file does
not say.

Then read `breaches.md` beside this file: for each rule, what a breach looks like, where
to look, and what is not a breach. When a rule applies is in the rule.

The check works whether or not the project has opted in. Say which in the report's first
line: `OPT_IN_RULES` in `.flight-rules/conf` (or `.ai/flight-rules.conf`, where that is
absent) names `code-design`, or the rules entry point names the file, or neither. Where
neither, the findings say what the rules would ask; nothing obliges the project.

## Two modes

**A change**: the argument is a PR number, a git range, or nothing (this branch against
the branch it will merge into).

1. Read the diff, and enough of each changed file to follow it.
2. For each rule, decide from the rule whether its case arises in the changed lines. A
   rule whose case does not arise is not reported.
3. For CD1, CD15 and CD17, search the whole codebase, not the diff: for each record
   shape, rule, constant, list of values, name or mechanism the change adds, look for
   one already there.
4. A breach in lines the change did not write is marked **already there** and kept out
   of the count against the change.

**A codebase**: the argument is a path, or the words "the codebase".

1. Map it: the languages, the source folders, the file count and line count. Leave out
   vendored and generated code, and say what was left out.
2. Before reading further, say what the audit costs, and wait: *"A full audit reads up
   to <n> source files (<lines> lines). It takes a long time and a lot of AI tokens;
   how many cannot be estimated honestly. Go ahead?"* Go on only on a yes. With nobody
   to ask, do not start: report the map and the question.
3. Decide which rules can apply at all: no stored data, no CD3 or CD5; nothing retried
   or scheduled, no CD4; no tests, no CD20 to CD22, and say there are none. Mark the
   rest **does not apply**, with the reason.
4. For each remaining rule, run the searches in `breaches.md` to list candidates, then
   read each candidate before calling it a breach. A search hit is not a finding.
5. Keep it bounded. Past about 200 source files with no path named, do not read them
   all: the searches choose what is read, plus the ten largest files and the ten most
   often changed (`git log --format= --name-only | sort | uniq -c | sort -rn`). Report at
   most five findings a rule in full; one shape that recurs is one finding that names
   its places and its count.
6. Say what was read and what was not. Never report that a codebase follows a rule:
   report "none found in what was read", and what that was.

Either way, change nothing. Fixing is a separate task, asked for by name, one finding or
one rule at a time (`engineering-principles.md` §3).

## Report

As `engineering-principles.md` §7 asks. First line: the mode, what was checked (the
range and its tip, or the path and the commit), and whether the project has opted in.
Then the findings:

| ID | Where | Rule | Finding | Fix | Already there? | Rating |
|---|---|---|---|---|---|---|

`Where` is a file and line. `Fix` is the smallest change that would satisfy the rule.
**Rating**, by effect: Major — data lost or wrong, money spent, a duplicate sent to a
person, or a safety check switched off; Medium — the next change to this code is slower
or riskier than it need be, and the finding says how; Minor — the rest. A finding under
CD6 or any later rule that cannot say what the next change, or its reader, would lose is
not a finding: these rules are not a reason to reshape working code.

For a codebase, then one row for each rule:

| Rule | Result | What was searched and read |
|---|---|---|

`Result` is one of: findings (their IDs), none found in what was read, does not apply,
not checked.

Then: where two rules pulled against each other, and which reading the finding took.

## What this is not

It is not `/dg`. `/dg` argues over whether a change is right and ready, with a defender,
an attacker and a verdict, and covers security, performance and tests. This skill reads
code against one file of rules, once, and gives no verdict on merging. Where the project
has opted in, `/dg` hands its reviewers the same file, found as above; run this when the
question is these rules alone, or a codebase with no change to review.

Nothing here is checked by a hook: whether two pieces of code state one fact, or a step
is optional, is a judgement. It is not the project's linter, and not a security review.
