# /pr-create — flight-rules' own extensions

Step 2b, in this repo: the release PR body also states what the release adds, by class,
from `git diff --numstat origin/main...<sha>` — added and net lines by the classes
`AGENTS.md` → *Releasing* names, the five summing to the total (`MISSION.md` question
3). The count is evidence, not a gate: whether it is proportionate to what the release
closes is the owner's call, made with the CHANGELOG entry beside the number. 0.27.0
added 4,554 lines, 4,071 of them hook and test code, and no gate recorded the number.
The shipped step leaves it out: its classes are this repo's, and an app has no hook and
guard code to count.

Before step 2a, in this repo: run `/upstream-check` and put its report in the release PR
body under `## Upstream check` — each `UPSTREAMS.md` source up to date, or what changed
and whether this release takes it (folded in on a branch merged to `dev` first) or
leaves it (an issue). The `release review` check fails a PR into `main` without that
section filled. Owner's instruction, 2026-11-01: the release is the moment a change
upstream can still reach the batch.

After step 2a and before 2b, in this repo: run `/code-design-check origin/main...<sha>`
on the sha 2a tested, and put its report in the release PR body under `## Code-design
check`. 2b takes it in as a pre-review (`.ai/skills/dg/EXTENSIONS.md`). When 2b's fixes
move the tip, run it again on the fixes' combined diff, beside 2a and `/dg`, and add
that report under the first. This repo opts in to the rules, and the owner asked for
the release review to carry them (2026-11-28). `/dg`'s reviewers are sent the rules
alone; the skill goes rule by rule with its searches. Advisory: no check reads the
section, since whether code keeps a rule is a judgement. A run over the whole codebase
is the owner's call: ask before starting one, whatever its size, since the skill itself
asks only for a large one.

Last, in this repo — after step 2b and every finding it applied, on the final head:
run `mutation/run.sh -j 4` from a worktree of that commit (`mutation/README.md` gives the
commands). Run earlier, each applied finding would move the head and cost another run of
hours (owner, 2026-11-07). A clean run stamps the
commit with a git note and prints the push it needs; the owner pushes it,
`git push origin refs/notes/mutation`, with `dev`. The `release review` check fails a PR
into `main` unless its head commit carries a stamp that holds against the kit, and its
refusal prints the commands — so a commit pushed after the run means running it again.
Owner's instruction, 2026-11-04 and -05: the suites are checked against a broken hook
before every release, better safe than sorry, and the push is shown, never remembered.
