---
name: code-design-check
description: Check a change, or an existing codebase, against the code-design rules (rules/opt-in/code-design.md) — one definition per fact, failures, partial updates, repeats, deploys, structure, names and comments, tests. Reports findings; changes nothing.
argument-hint: "[a PR number, a git range, or a path; nothing = this branch's change]"
---

# /code-design-check — Code Against the Code-Design Rules

## Project extensions

Read `.ai/skills/code-design-check/EXTENSIONS.md` first if the project has one: folders
to leave out of a codebase check. It overrides the defaults below. A rule is changed
for one project in that project's own rules, not here: the session is given the rules
file, and a change made only here would check against rules the session never saw.

## The rules are one file

This skill holds no rule. Read the file the session-start hook injects from, so that the
session, this check and `/dg` hold one text:

- where the project runs that hook from its own `.flight-rules/hooks/` (a hand-wired
  copy), `.ai/rules/opt-in/code-design.md`;
- otherwise `rules/opt-in/code-design.md`, two folders up from this file: the one the
  plugin's hook injects.

Read it even where the session was given the rule at its start: an update since then is
in the file, not in the session. If it is not there, stop and say so; do not check from
memory. Where the project also holds a copy at the other path and it differs from the
one read, say so in the report's first lines: an assistant reading that copy by pointer
works to other rules. A finding cites a rule by its ID and quotes nothing the file does
not say.

The project has opted in where `OPT_IN_RULES` in `.flight-rules/conf` (or
`.ai/flight-rules.conf`, where that is absent) names `code-design`, or where its rules
entry point points the assistant at the file as a rule to follow; a list of rules
available is not that. The check works either way. Where it has not, the findings say
what the rules would ask; nothing obliges the project.

Then read `breaches.md` beside this file: for each rule, the shapes a breach often takes
and where to look for them.

## Two modes

**A change**: the argument is a PR number, a git range, or nothing: this branch against
`{INTEGRATION_BRANCH}` (from the conf; else the repository's default branch), committed
work and uncommitted changes both, the report's first line saying which were there.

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
2. Decide what will be read (step 4). Past about 50 source files, say what that costs,
   and wait: *"This audit reads <n> of <total> source files (<lines> lines). It takes a
   long time and a lot of AI tokens; how many cannot be estimated honestly. Go ahead?"*
   Go on only on a yes. With nobody to ask, do not start: report the map and the
   question.
3. Decide from each rule whether its case can arise in this codebase at all. Mark a rule
   whose case cannot **does not apply**, with the reason.
4. Keep it bounded. Past about 200 source files, do not read them all: the searches in
   `breaches.md` choose what is read, plus the ten largest files and the ten most often
   changed of those still there (`git log --format= --name-only -- <path> | sort | uniq
   -c | sort -rn`, each name checked to exist). Report at most five findings a rule in
   full; one shape that recurs is one finding that names its places and its count.
5. For each rule that applies, run its searches to list candidates, then read each
   candidate before calling it a breach. A search hit is not a finding.
6. Say what was read and what was not. Never report that a codebase follows a rule:
   report "none found in what was read", and what that was.

Either way, change nothing. Fixing is a separate task, asked for by name, one finding or
one rule at a time (`engineering-principles.md` §3).

## Report

As `engineering-principles.md` §7 asks. First line: the mode, what was checked (the
range and its tip, or the path and the commit), and whether the project has opted in.
Then the findings:

| ID | Where | Rule | Finding | Fix | Already there? | Severity | Rating |
|---|---|---|---|---|---|---|---|

`Where` is a file and line. `Fix` is the smallest change that would satisfy the rule.
**Rating**, by effect: Major — data lost or wrong, money spent, a duplicate sent to a
person, or a safety check switched off; Medium — the next change to this code is slower
or riskier than it need be, and the finding says how; Minor — the rest. **Severity**
is `/dg`'s grade, for a finding that goes on to a review: critical where a Major one
reaches production as the change stands, important for any other Major and for Medium,
minor for Minor.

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
