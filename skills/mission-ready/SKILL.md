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
extra or replacement items, and `{PLACEHOLDER}` values. It overrides the items below.

- `{RELEASE_CHECKS}` — what must have passed on the commit, and where that is read.
- `{BUILD_OUTPUT}` — what ships (a bundle, an image, a package, a binary), where the
  pipeline keeps the one it built, and the command that lists its files.
- `{FIXTURE_PATHS}` — paths that hold fake keys on purpose (test fixtures).
- `{REQUIRED_CONFIG}` — where the code lists the config names it needs (an example env
  file, a schema); `{TARGET_CONFIG_NAMES}` — a command that prints the names set in the
  target, and no values.
- `{DEPLOY_COMMAND}`, `{ROLLBACK_COMMAND}`, and `{HEALTH_CHECK}` — a read-only command
  showing that the deployed thing answers, and which commit or version it runs.

Find a missing value in the project's own docs and pipeline config first, and say where
it was read; ask for what is not written down; never guess. An item whose value nobody
can give is **not checked**, and says which value.

## Who runs it

- **MR-C07** This skill checks whether a release is ready and runs no deploy; who does
  is the project's choice. The assistant runs the checks and prints the deploy command —
  where a merge or a push deploys, that one — with what it publishes and whether that
  can be undone (Stops: a push "publishes, and undoing it here does not unpublish it").
  What it reads from production — the target's config names, and once the person says
  the deploy is out, `{HEALTH_CHECK}` and the instances' versions — it names at the
  start and asks one yes for (`engineering-principles.md` §4: "production only with a
  yes"). It runs nothing that writes — a migration, a rollback, a restore, staging
  included — unless the person's yes names it and its target (Stops). Advisory: nothing
  sees who ran a deploy.

## The checks

Name the target first: what it is (a service, a site, a package, an app, a CLI), where
it goes, who uses it. An item that cannot apply to it is *not applicable*, with why.

- **MR-C01** **The commit.** What deploys is what `{RELEASE_CHECKS}` passed on: the same
  sha; where a merge or squash makes the deployed commit, the same tree (`git rev-parse
  <sha>^{tree}`), or the deploying pipeline runs `{RELEASE_CHECKS}` on the merged result
  first, shown in its config. Where the build is made from a local checkout, `git status
  --porcelain` prints nothing. ❌ if they differ: a tree nothing tested goes out — a
  later merge, an uncommitted edit, a stale build. (SRE book, *Release Engineering*;
  Twelve-Factor V.)
- **MR-C02** **The artefact.** Scan what ships — the artefact the pipeline built, or the
  image pulled by digest, not a local rebuild, which lacks what the pipeline injects;
  say which — unpacked first (an archive's files; an image's layers, its config's `Env`
  and `docker history --no-trunc`). Run the secret patterns `pre-merge-check` 6 names,
  from the source it names, listing matches by file and pattern only (`grep -l`, `-c`),
  never the matched text: a hit here may be a live key. Then read the file list: no
  `.env`, no `.git` or other source-control metadata, nothing meant to stay private.
  Judge each hit by its path, its pattern and the person's word: ❌ for first-party
  content not shown to be fake, or a value the person says is live; ⚠️, naming the file
  and why, for a path in `{FIXTURE_PATHS}`, third-party or vendored content, or a key
  public by design. Where the source tree is what ships, the artefact is that tree as
  the target receives it. A build can put in what no diff showed — a bundler inlines the
  variables it is told to expose, an image keeps its build arguments — and undoing the
  deploy does not unpublish a key. (OWASP ASVS 5.0 13.3.1, level 2, and 13.4.1, level 1;
  Docker's and Vite's docs.)
- **MR-C03** **The target's config.** Every name in `{REQUIRED_CONFIG}` is among
  `{TARGET_CONFIG_NAMES}`. Compare names; never print or read a value: if the only
  command there is prints values, the person runs it and gives the names. Whether debug
  settings are off in the target is the person's to state, or `{HEALTH_CHECK}`'s output
  where it reports the mode; otherwise that half is **not checked**. ❌ on a missing
  name, ⚠️ on a debug setting left on: the build dies in the target on a missing
  variable, or runs with a development value. *Not applicable* where the target has no
  runtime config (a library). (Twelve-Factor III; ASVS 5.0 13.4.2, level 2.)
- **MR-C04** **The data.** If the release changes stored data — a migration, a schema or
  format change, a backfill: the change has a way back that was run (the down migration,
  on a copy or in staging), or the previous code is shown to run on the new schema; a
  backup has been restored, with the date of the last restore that worked; and a change
  that blocks writes while it runs (an index build on a large table) is named, with how
  long. Each is read from the record — a pipeline's log, a restore log, the person's
  word — and never produced here (MR-C07). ⚠️ on each one missing: a rollback lands old
  code on a schema it cannot read, or the backup is found empty on the day it is needed.
  *Not applicable* where the release changes none, shown by the diff since the version
  now deployed (a release tag, the deploy tool's history, `{HEALTH_CHECK}`'s output);
  with none of those, **not checked**. (SRE book, *Data Integrity*; GitLab's 2017
  postmortem; Sato, *ParallelChange*; PostgreSQL, `CREATE INDEX`.)
- **MR-C05** **The way back.** Written before the deploy: `{ROLLBACK_COMMAND}` or the
  steps that undo it, the condition that triggers them, and who decides. Say when it was
  last run; ⚠️ if never. Where the target has no undo — a package registry, an app
  store — say so before the deploy and name what replaces it: a deprecation or yank, a
  fixed new version, a paused rollout. ❌ if nothing is written: the way back is then
  improvised while the failure grows — the SEC found that Knight Capital's uninstall
  under pressure "worsened the problem", with no guidance on when to stop.
  (Twelve-Factor V; SRE Workbook, *Canarying Releases*; SEC Release No. 34-70694, ¶27
  and ¶42; npm's unpublish policy.)
- **MR-C06** **Afterwards.** Before the deploy, state the check and the watch. Once the
  person says it is out and the rollout reports complete, read which version each
  instance runs from the orchestrator or the deploy record (images by digest, the
  instance list, the release history) — a health endpoint behind a load balancer
  answers from one instance at a time — and run `{HEALTH_CHECK}`: it answers, and
  reports MR-C01's sha or version. With no per-instance record, "every instance" is
  **not checked**. For a package: install it from the registry into a clean environment
  and import or run it. A named person watches a named signal for a stated time; ⚠️ if
  none is named. ❌ if any instance reports another version; **not checked** until the
  deploy is out. Otherwise "deployed" is reported while the thing is down or the old
  version still serves: the SEC found new code on seven of Knight's eight servers, and
  97 warning e-mails nobody read. (SRE Workbook, *Canarying Releases*; SRE book,
  *Monitoring Distributed Systems*; SEC Release No. 34-70694, ¶15, ¶19 and ¶41, as this
  skill reads them.)

## Not here

Checked at merge, not again here: secrets in the diff (`pre-merge-check` 6), dependency
audits (`pre-merge-check` 11), a migration present for a schema change
(`pre-merge-check` 14), datetimes stored without a zone (`pre-merge-check` 19). The
interface is `/ux`'s; `/dg` reviews a deploy's order against a schema change, and MR-C04
asks for the evidence that it ran. A privacy notice, terms and analytics are the
project's: the skill neither checks nor writes them.

## Report

Twice: before the deploy, and after it for MR-C06. One row per item:

| ID | Item | Result | Evidence |
|---|---|---|---|

**Result** is ✅, ⚠️, ❌, *not applicable* or **not checked**. Every ✅ that ran something
names the command, its exit status and its last line of output; *not applicable* gives
the reason and what showed it; **not checked** says what was missing. Never pass an item
silently, and never report "safe": the report says what was checked. Before the deploy:

- Any ❌ → `Result: NOT READY`, naming the items. Otherwise, any item but MR-C06
  **not checked** → `Result: NOT SHOWN READY`, naming each and what it lacked.
  Otherwise `Result: READY`, with the count of ⚠️ beside it.
- The target, the sha, what the deploy publishes and to whom, and whether it can be
  undone (MR-C05).
- `{DEPLOY_COMMAND}`, as a person would type it — whatever the result: the decision to
  deploy is the person's, and this skill stops nothing.

After it: MR-C06 ✅ → `Result: OUT AS RELEASED`; ❌ → `Result: NOT AS RELEASED`, with
`{ROLLBACK_COMMAND}` and MR-C05's trigger printed for the person to decide on.

End with: this skill deployed nothing and recorded nothing; nothing enforces it.
