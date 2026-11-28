---
name: mission-ready
description: Pre-deployment check — the commit, the artefact, the target's config, the data, the way back, the check afterwards. Advisory — it stamps nothing and nothing enforces it, as no hook sees a deploy. It checks a release; it does not deploy one.
argument-hint: "[the target: what is deployed, where, and from which commit]"
---

# /mission-ready — Pre-Deployment Check

The pre-deployment check: run it when a build is about to go where people use it — a
server, a package registry, an app store. It deploys nothing and writes no note; no hook
reads its result, since a deploy is not a git ref movement and no two deploy alike.

## Project extensions

Read `.ai/skills/mission-ready/EXTENSIONS.md` first if the project has one: its targets,
extra or replacement items, and `{PLACEHOLDER}` values. It overrides the defaults below.

- `{RELEASE_CHECKS}` — what must have passed on the commit, and where that is read.
- `{BUILD_OUTPUT}` — what ships (a bundle, an image, a package, a binary) and the
  command that lists its files.
- `{REQUIRED_CONFIG}` — where the code lists the config names it needs (an example env
  file, a schema); `{TARGET_CONFIG_NAMES}` — a command that prints the names set in the
  target, and no values.
- `{DEPLOY_COMMAND}`, `{ROLLBACK_COMMAND}`, and `{HEALTH_CHECK}` — a read-only command
  showing that the deployed thing answers, and which commit or version it runs.

Ask for a missing value; do not guess one. An item whose value nobody can give is
**not checked**, and says which value.

## Who runs it

- **MR-C07** This skill checks whether a release is ready and runs no deploy; who does
  is the project's choice. The assistant runs the checks, reads the target's config by
  name only, and prints the deploy command — where a merge or a push deploys, that one —
  with what it publishes and whether that can be undone. Once it is out, the assistant
  may run `{HEALTH_CHECK}`; anything else against production needs a yes that names it
  (`engineering-principles.md` §4: "production only with a yes").

## The checks

Name the target first: what it is (a service, a site, a package, an app, a CLI), where
it goes, who uses it. An item that cannot apply to it is *not applicable*, with why.

- **MR-C01** **The commit.** The sha to be deployed is the sha `{RELEASE_CHECKS}` passed
  on; `git status --porcelain` prints nothing; the build is made from that sha. ❌ if
  they differ or the tree is dirty: a tree nothing tested goes out — a later merge, an
  uncommitted edit, a stale build. (SRE book, *Release Engineering*; Twelve-Factor V.)
- **MR-C02** **The artefact.** Over `{BUILD_OUTPUT}` — the built thing, not the diff —
  run the secret patterns `pre-merge-check` 6 names, from the source it names, and read
  the file list: no secret, no `.env`, no `.git` or other source-control metadata,
  nothing meant to stay private. Where the source tree is what ships, the artefact is
  that tree as the target receives it. ❌ on a hit (redact the value). A build can put in
  what no diff showed — a bundler inlines the variables it is told to expose, an image
  keeps its build arguments — and undoing the deploy does not unpublish a key. (OWASP
  ASVS 5.0 13.3.1, level 2, and 13.4.1, level 1; Docker's and Vite's docs.)
- **MR-C03** **The target's config.** Every name in `{REQUIRED_CONFIG}` is among
  `{TARGET_CONFIG_NAMES}`, and debug settings are off in the target. Compare names;
  never print or read a value: if the only command there is prints values, the person
  runs it and gives the names. ❌ on a missing name, ⚠️ on a debug setting left on: the
  build starts in the target and dies on a missing variable, or runs with a development
  value. *Not applicable* where the target has no runtime config (a library).
  (Twelve-Factor III; ASVS 5.0 13.4.2, level 2.)
- **MR-C04** **The data.** If the release changes stored data — a migration, a schema or
  format change, a backfill: the change has a way back that was run (the down migration,
  on a copy or in staging), or the previous code is shown to run on the new schema; a
  backup has been restored, with the date of the last restore that worked; and a change
  that blocks writes while it runs (an index build on a large table) is named, with how
  long. ⚠️ on each one missing: a rollback lands old code on a schema it cannot read, or
  the backup is found empty on the day it is needed. *Not applicable* where the release
  changes none, shown by the diff since the last deploy. (SRE book, *Data Integrity*;
  GitLab's 2017 postmortem; Sato, *ParallelChange*; PostgreSQL, `CREATE INDEX`.)
- **MR-C05** **The way back.** Written before the deploy: `{ROLLBACK_COMMAND}` or the
  steps that undo it, the condition that triggers them, and who decides. Say when it was
  last run; ⚠️ if never. Where the target has no undo — a package registry, an app
  store — say so before the deploy and name what replaces it: a deprecation or yank, a
  fixed new version, a paused rollout. ❌ if nothing is written: the way back is then
  improvised while the failure grows — the SEC found that Knight Capital's uninstall
  under pressure "worsened the problem", with no guidance on when to stop.
  (Twelve-Factor V; SRE Workbook, *Canarying Releases*; SEC Release No. 34-70694, ¶27
  and ¶42; npm's unpublish policy.)
- **MR-C06** **Afterwards.** Before the deploy, state the check and the watch. After it,
  run `{HEALTH_CHECK}` on the deployed thing itself: it answers, and reports MR-C01's
  sha or version — on every instance, where there is more than one. For a package:
  install it from the registry into a clean environment and import or run it. And a
  named person watches a named signal for a stated time. ❌ if any instance reports
  another version; **not checked** until the deploy has happened. Otherwise "deployed"
  is reported while the thing is down or the old version still serves: the SEC found new
  code on seven of Knight's eight servers, and 97 warning e-mails nobody read. (SRE
  Workbook, *Canarying Releases*; SRE book, *Monitoring Distributed Systems*; SEC
  Release No. 34-70694, ¶15, ¶19 and ¶41, as this skill reads them.)

## Not here

Checked at merge, not again here: secrets in the diff (`pre-merge-check` 6), dependency
audits (`pre-merge-check` 11), a migration present for a schema change
(`pre-merge-check` 14), datetimes stored without a zone (`pre-merge-check` 19). The
interface is `/ux`'s; a deploy's order against a schema change, `/dg`'s. A privacy
notice, terms and analytics are the project's: the skill neither checks nor writes them.

## Report

Twice: before the deploy, and after it for MR-C06. One row per item:

| ID | Item | Result | Evidence |
|---|---|---|---|

**Result** is ✅, ⚠️, ❌, *not applicable* or **not checked**. Every ✅ that ran something
names the command, its exit status and its last line of output; *not applicable* gives
the reason and what showed it; **not checked** says what was missing. Never pass an item
silently, and never report "safe": the report says what was checked. Before the deploy,
then:

- Any ❌ → `Result: NOT READY`, naming the items; none → `Result: READY`, with the count
  of ⚠️ and **not checked** beside it.
- The target, the sha, what the deploy publishes and to whom, and whether it can be
  undone (MR-C05).
- `{DEPLOY_COMMAND}`, as a person would type it — after `NOT READY` too: the decision to
  deploy is the person's, and this skill stops nothing.

End with: this skill deployed nothing and recorded nothing; nothing enforces it.
