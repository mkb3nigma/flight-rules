# /dg — flight-rules' own extensions

This repo is the playbook, so a review here asks what no adopting project needs asked:
whether the change belongs. `MISSION.md` holds the five questions; this file puts them
in every reviewer's brief.

## Review Domains, this repo

In addition to the skill's domains, every brief — the pre-reviewer's and each
persona's — carries `MISSION.md` → *The five questions* verbatim, and:

- **For the change as a whole**: its answer to each question that applies, and which do
  not and why (`MISSION.md` → *The five questions* says which apply). A change that
  leaves a question that applies to it unanswered is a finding, whatever else is right
  about it. An assistant may apply a `Mission` finding that `/dg` step 5 has it fix,
  but not decline one: a change that cannot answer goes to the owner (`MISSION.md` →
  *How this file changes*).
- **For each finding that proposes a refusal or a check**: the failure tagged
  *accident* or *deliberate* (question 1); the legitimate everyday shape the proposal
  would newly refuse, or "none" (question 4). A deliberate-only failure is recorded, not
  fixed.
- **For a release** (`pr-create` 2b), **or a review of the codebase**: the questions are
  asked of each subsystem, not once of the sum — a change against the mission hides in a
  large diff the way a defect does. The subsystems: git hooks (`hooks/git/`); agent
  hooks and doctor (`hooks/agent/`, `hooks/*.sh`); skills (`skills/`); rules and this
  repo's instructions (`rules/`, `MISSION.md`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`); configuration and wiring
  (`.ai/`, `.claude/`, `.claude-plugin/`, `hooks/hooks.json`); CI (`.github/`); other
  docs (READMEs, CHANGELOG, attributions). A test is reviewed with the subsystem it
  tests; a file that fits none goes to the nearest, and is named. A review of the
  codebase has no diff: there, question 3 is answered with what the subsystem holds —
  its lines by class, and what it costs to read and to keep.

The verdict's register carries a `Mission` column for the change and for each such
finding: the question it fails, or `—`.

## Pre-reviewers, this repo

Step 2's pre-reviewers here, each started when reachable, in the same turn as the personas
(`AGENTS.md` → *Which model does what*). A quota or a failure in one is step 2's warning;
the others still run. `skills/dg/pre-review-cli.md` says what each command must do.

- **Codex**: `cat <brief> <subject> | codex exec -s read-only -c
  model_reasoning_effort=high -o "$out" - 2>"$err"`. The model that ran is the `model:`
  line in `$err`.
- **Antigravity (Gemini)**: the prompt goes in as an argument, not on stdin. From an empty
  `mktemp -d` folder, `agy -p "$(cat <brief> <subject>)" --effort high --sandbox
  --output-format json --print-timeout 900s > "$out" 2>"$err"`, the brief telling it to
  use no tools. `.response` is the final message the completion check reads. The JSON
  names no model: the run's log does, `~/.gemini/antigravity-cli/log/cli-*.log`
  ("Resolving model …").
- **Fable**, a subagent, where Codex is not reachable or fails (`AGENTS.md`).

Why written here: on 2026-11-24 Codex was out of quota, and three `/dg` runs on a git
hook (#182) fell back to Fable alone without trying `agy`, which was installed; none had
a cross-family read until the owner asked.
