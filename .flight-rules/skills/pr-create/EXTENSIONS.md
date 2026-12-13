# /pr-create — flight-rules' own extensions

A release PR here (`dev` → `main`) follows `AGENTS.md` → *Releasing*: `/upstream-check`
before step 2a, `/code-design-check` after it, the line count by class in 2b's section,
the mutation run last (`mutation/README.md`). What that paragraph leaves to this file:

- **The `## Upstream check` section** holds `/upstream-check`'s report: each
  `UPSTREAMS.md` source up to date, or what changed and whether this release takes it
  (folded in on a branch merged to `dev` first) or leaves it (an issue). The `release
  review` check fails a PR into `main` without that section filled. Owner's
  instruction, 2026-11-01: the release is the moment a change upstream can still reach
  the batch.
- **The line count** is read from `git diff --numstat origin/main...<sha>`. 0.27.0
  added 4,554 lines, 4,071 of them hook and test code, and no gate recorded the number.
- **The `## Code-design check` section** holds `/code-design-check
  origin/main...<sha>`'s report, on the sha 2a tested; 2b takes it in as a pre-review
  (`.flight-rules/skills/dg/EXTENSIONS.md`). When 2b's fixes move the tip, it runs
  again on the fixes' combined diff, beside 2a and `/dg`, and that report goes under the
  first. This repo opts in to the rules, and the owner asked for the release review to
  carry them (2026-11-28). `/dg`'s reviewers are sent the rules alone; the skill goes
  rule by rule with its searches. Advisory: no check reads the section, since whether
  code keeps a rule is a judgement. A run over the whole codebase is the owner's call:
  ask before starting one, whatever its size, since the skill itself asks only for a
  large one.
