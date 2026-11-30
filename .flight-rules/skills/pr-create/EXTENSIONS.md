# /pr-create — flight-rules' own extensions

A release PR here (`dev` → `main`) follows `AGENTS.md` → *Releasing*: `/upstream-check`
before step 2a, the line count by class in 2b's section, the mutation run last
(`mutation/README.md`). What that paragraph leaves to this file:

- **The `## Upstream check` section** holds `/upstream-check`'s report: each
  `UPSTREAMS.md` source up to date, or what changed and whether this release takes it
  (folded in on a branch merged to `dev` first) or leaves it (an issue). The `release
  review` check fails a PR into `main` without that section filled. Owner's
  instruction, 2026-11-01: the release is the moment a change upstream can still reach
  the batch.
- **The line count** is read from `git diff --numstat origin/main...<sha>`. 0.27.0
  added 4,554 lines, 4,071 of them hook and test code, and no gate recorded the number.
