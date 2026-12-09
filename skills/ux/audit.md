# Auditing an existing interface

Read this file when the task is to review an interface that already exists, not to build
one. It is not a topic: it holds no rules of its own, and says how to hold an interface
to the topics' rules and score the result.

## What an audit is

An audit records findings and scores. It changes nothing unless the person asks, and it
does not redesign: a finding names the rule, where it fails and the fix, and the fixing
is a separate task.

## The walk

1. Read `{DESIGN_RECORD}`, and every topic file in `SKILL.md`'s table.
2. Name the main task: what most people come to the interface to do.
3. Walk every screen and step of the main task first, then one other screen or flow at
   a time. For each, use Build mode step 5's evidence and passes.
4. Name every screen and flow walked, marking those that belong to the main task. Any
   other is **not checked**.

**No design record yet.** Draft one in the report from what is there — the tokens,
components and patterns seen — and list where the interface disagrees with itself (two
button styles for one job, three greys for one kind of text) as open decisions for the
person to settle. Offer to save the draft as `{DESIGN_RECORD}`; write no file unless
asked, as Build mode step 1 does.

## Findings and outcomes

A finding is **on the main task** if it occurs on any screen or step of the main-task
walk, page-wide ones included (the header, the skip link, the page language); a pattern
is, if any of its instances is. `Where` says so: "main task: checkout / card form".

An inconsistency is filed against an existing record as "record". Where there was no
record before the audit, it is filed under UX-C09 instead, and the design record area is
**not scored**: there was nothing yet to compare against.

One defect is filed once, under the most specific rule that covers it — for a field or
a form, the `forms.md` rule: a field's missing label is UX-F01, not also UX-A18; a
colour-only error is UX-F14, not also UX-A10. It counts once, under that rule; the
other rule's outcome is **filed under** that rule (below), unless it has a finding of
its own from another defect. Where a rule the defect also
breaks is `[standard]` and its criterion fails, the finding keeps that criterion
whichever rule it is filed under: it is rated at least Medium, named a conformance
failure with each failed criterion's number, a kept one with the rule that carries it
("conformance failure, 3.3.2 and 1.3.1; 4.1.2 (UX-A18)"), and moves the score of the
area it is filed under. Where the design record itself breaks a rule — a colour pair in
it fails contrast — the finding goes under that rule and its area (UX-A08), not under
"record", and its `Where` names the record and each walked screen that uses the broken
value. It is on the main task if any of those screens is; if no walked screen uses the
value, it is not.

Each rule of every topic has one outcome over the walked screens:

| Outcome | When |
|---|---|
| finding | it fails somewhere walked in its own right: a row in the register |
| no finding | the evidence showed it, and it holds |
| filed under UX-… | it fails only as part of a defect filed under the named rule or rules |
| does not apply | nothing it governs is present: no drag, no time limit, nothing flashes |
| not checked | no walked screen gave evidence for it |

A rule **filed under** another adds nothing to its own area's score, by design: the
defect is counted once, in the area it is filed under, even when both rules are in one
area. The report lists it, so a reader sees that UX-A18 fails inside a forms finding
even where accessibility scores 5.

## The score — worked out, never judged

One score per area, from that area's findings in the register: **accessibility** (the
`UX-A` rules), **states** (`UX-S`), **forms** (`UX-F`; a criterion its findings carry or
keep counts here), **perception** (`UX-V`), **visual craft** (`UX-K`), **cognition**
(`UX-C`) and the **design record** (the "record" findings).
Take the worst Rating among the area's findings, and whether a finding at that Rating
is on the main task:

| Score | The area's findings |
|---|---|
| 5 | none |
| 4 | Minor only |
| 3 | the worst is Medium, and no Medium finding is on the main task |
| 2 | the worst is Medium, and a Medium finding is on the main task |
| 1 | the worst is Major, and no Major finding is on the main task |
| 0 | a Major finding is on the main task |

Beside each score, its counts: Major, Medium, Minor, and the area's rules **not
checked** (for the design record, which has no rules, "—"). A rule that does not apply
leaves the count. An area whose rules all do not apply — forms, with no input and no
destructive action on any walked screen — is **n/a**. An area with more than half of
its remaining rules **not checked** is **not scored**: it gets no number it was not
checked for.

With `SKILL.md`'s floor, a failed criterion on the main task holds the area its finding
is filed under at 2 or below, however small the fix; the counts beside the score carry
the detail.

A score is never adjusted by feel. Anyone holding the register, the named main task with
its screens, and the lists of rules not checked and not applying can recompute every
score, and the report says so.

There is **no total** across areas. The areas are not interchangeable: accessibility
comes first (`SKILL.md`, *When rules pull against each other*), and a sum would let a
good score in one area hide a failure in another. For the same reason the report lists
each rule filed under another, so a good score in its own area does not hide a failure
counted elsewhere.

## The report

It opens with the version of its rules: `version` from `.claude-plugin/plugin.json` two
folders above this file, or "version unknown". Where that folder is a checkout's top
(`git rev-parse --show-prefix` there exits 0, printing an empty line), its commit too
(`git describe --always --dirty` there), as the number changes only at a release. An ID
means its text at that version. Then `SKILL.md`'s Report, in this order:

1. **The walk** — the main task, and every screen and flow walked, the main task's
   marked.
2. **The score table** — area, score, Major / Medium / Minor, not checked, and the ID of
   the key finding, the one that set the score: on a tie, the first in register order
   among the worst-rated, those on the main task first.
3. **The findings register**, worst first, in `SKILL.md`'s columns unchanged. One problem
   recurring in many places is one finding, with its count and two or three examples,
   not one finding per place: a missing focus ring on every button is one fix, and
   counting it forty times would bury the rest. Two different problems under one rule
   are two findings.
4. **Filed under another rule** — each rule that fails only inside another rule's
   finding, with the ID of each rule it is filed under, by area. These were checked;
   they count where the defect is filed.
5. **Not checked**, and why — the rules not checked and the rules that do not apply, by
   area; each rule evidenced on only some of the walked screens where it applied, with
   the screens missed; each rule checked only in part, with the part not checked (both
   count as checked; the scores do not change); the passes that could not run — and, for
   each rule the eye cannot judge, the evidence, as `SKILL.md`'s Report asks.
6. **Any rule traded** for another, and why.
7. **The fixes, in order**: Major first; within each Rating, the smallest fix first.
8. **The design record**: the draft, or the changes the existing one needs.
9. **The by-eye script** from `SKILL.md`'s Report, the steps that apply.

## Auditing again

A later audit compares its scores with an earlier one only over the same screens and
flows, walked the same way. A different walk is a new baseline, not a comparison: say
which screens changed between the two. Two audits on different flight-rules versions
compare only with the `/ux` rules changed between them named, from the entries in
between in flight-rules' `CHANGELOG.md`, beside `.claude-plugin/` (its *Upgrading* maps
a renamed ID), and a score that moved with a changed rule says so. On one version but
different clean commits: the rules changed between them, from `git diff <a> <b> --
skills/ux/` where the checkout holds both. An area split or merged between the versions
is recomputed from the earlier register under the new areas, or not compared. Either
audit's version unknown or `-dirty` (its edits are in no commit), or what names the
changes missing: the rules may differ, and the comparison says that.
