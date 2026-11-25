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

Step 2's pre-reviewers here, each started when reachable, in the same turn as the personas;
which run, and when Fable runs beside them, is `AGENTS.md` → *Which model does what*. A
quota or a failure in one is step 2's warning; the others still run. Give each the brief
and the subject as files, both checked to hold more than whitespace first: a missing
subject once let a reviewer answer "0 findings" about nothing and pass step 2's check
(/dg of 9ecbacd, K6).

- **Codex**: with `in=$(mktemp) out=$(mktemp) err=$(mktemp)` fresh each run, `grep -q
  '[^[:space:]]' < <brief> && grep -q '[^[:space:]]' < <subject> && { cat < <brief> &&
  cat < <subject>; } > "$in" && codex exec -s read-only -c model_reasoning_effort=high
  -o "$out" - < "$in" 2>"$err"`. The prompt is written whole before Codex starts: piped,
  a `cat` that failed on a folder or an unreadable file still let Codex review the brief
  alone (fix review of 80f0230, L10). Each file is read through `<`, so no name is taken
  for an option, or `-` for the caller's stdin (run 3, G1). The model that ran is the
  `model:` line in `$err`.
- **Antigravity**: `prereview/agy.sh <brief> <subject>`. It refuses a missing, empty or
  blank file, sends the prompt on stdin (a release-size diff overflows one argument)
  ending with a line that says to use no tools, runs from an empty folder it removes,
  reads the model from that run's own log, and fails the run when agy's permission mode
  is not `request-review` or the reviewer reached for a tool. Exit 0 means the run
  counts: the reply is on stdout, `model: <name>` on stderr. Which model agy runs is
  agy's own setting, the owner's choice; the header names the one that ran, as
  `pre-review-cli.md` marks it: `not cross-family` if it is a Claude model or
  `unreported`, and `below the top tier` if it is not `AGENTS.md`'s Google tier. The
  tier is printed as agy's model ID: Gemini 4 Hydrogen (High) as
  `gemini-4-hydrogen-high`.
- **Fable**, a subagent: where `AGENTS.md` says so — Codex not wired or failed, or Codex
  reporting a model below the top tier.

Why written here: on 2026-11-24 Codex was out of quota, and three `/dg` runs on a git
hook (#182) fell back to Fable alone without trying `agy`, which was installed; none had
a cross-family read until the owner asked.
