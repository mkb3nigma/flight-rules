---
name: ux
description: Interface guidance for building, changing or auditing anything a person sees or operates — accessibility, states, forms, perception, cognition and visual craft, plus the project's own design record and theme. Loads only the topics the task needs.
argument-hint: "[what is being built, changed or audited]"
---

# /ux — Interface Guidance

## Project extensions

Read `.flight-rules/skills/ux/EXTENSIONS.md` first if the project has one: its design system, an
accessibility target stricter than the default, the components to reuse, and
`{PLACEHOLDER}` values. It overrides the defaults below.
- `{DESIGN_RECORD}` — `design-record.md` in the folder `DOCS_DIR` names (set in `.flight-rules/conf`; a path
  from the project's top; default `.flight-rules/docs`).

## What this is

The assistant designs and builds the interface; the person checks the result by eye.
This guide is the standard the work is held to, so that the design is sound and the
experience stays in good shape as the product grows. Visual taste — palette, typefaces,
how much decoration — is the project's: chosen once, kept in its design record
(`theme-setup.md` helps choose), above the floor this guide sets (UX-A08, UX-V07, UX-V08).

Nothing here is checked by a hook. Whether a screen has one clear purpose is a judgement;
this guide's review is where it is made, and the person's eye is where it is confirmed.

## The topics

Load the ones the task needs, and only those. Each rule has an ID (`UX-A01`: the guide,
the topic's letter, a number), a kind — `[standard]` (a published standard),
`[finding]` (measured research), `[rule of thumb]` (practice, not measurement) — and,
where it has one, its source. `sources.md` beside this file maps sources to rules and says
how a rule is added: it maintains the guide, and is never loaded for a task.

| Read | When the work |
|---|---|
| `accessibility.md` beside this file | puts anything on a screen. Always, for interface work. |
| `states.md` beside this file | loads, saves, submits or waits on anything; shows a list or data that can be empty. |
| `forms.md` beside this file | takes input: a form, a field, a search box, a settings page, a destructive action; puts a button anywhere, in a form or not. |
| `perception.md` beside this file | lays out a screen; places or sizes what a person reads, taps or clicks; puts running text, a column of numbers, a chart or small print on screen; sets text's size, line length, spacing, alignment, wrapping or case; words a label, button, heading or menu item; or animates anything. |
| `visual-craft.md` beside this file | builds or restyles a page or screen a person sees: a landing or marketing page; a headline, badge, eyebrow label or icon; a rounded box inside another; a grid of cards; a row that scrolls sideways; a product image; an effect or animation that decorates. |
| `cognition.md` beside this file | lays out a screen, a menu or a flow; moves between views; adds choices; decides what is primary; places a call to action. |

## Build mode

1. Read `{DESIGN_RECORD}`. If there is none, say so and offer to set one up, never
   require it: from what exists, where the project has an interface; its theme, by
   `theme-setup.md` beside this file. Do not invent one silently.
2. Read the topics the task needs, from the table above.
3. Reuse a component or pattern the record names before making a new one.
4. Build. Before a visual change goes to the person to approve, ask once if they would
   like to see a sample of before and after, as `before-after.md` beside this file says.
5. Review the result against the loaded topics and the record. A rule is checked only by
   evidence that can show it: a screenshot for layout; a measured ratio for contrast;
   operating the interface for keyboard, focus and states; the markup or the accessibility
   tree for names, roles and announcements. Where the project runs, make these passes, by
   hand or with browser automation, each reported done or **not checked**: Tab through the
   main task — what most people come to do — with the mouse untouched, focus visible
   throughout; Back and reload on the main task; no hover (touch emulation); 320 px wide
   (UX-V10 from the code: emulation has no toolbar); text zoomed to 200% by hand; the
   UX-S01 states that can be forced — no data, slow, failed, part-failed — and UX-S01's
   worst cases, each named; reduced motion on; computed durations and easing (UX-V11).
   Where only the code was read, list as **not checked** what it could not show: contrast,
   focus order, timing, layout. Never pass a rule silently.
6. Report (below).
7. If a token, component or pattern was added or changed, update the record in the same
   change — or start it, where this is the project's first interface — and say so.

To review an interface that already exists, follow `audit.md` beside this file: it walks
the interface, scores each area from the findings, and changes nothing unless asked.

## When rules pull against each other

Accessibility first. Then the person not losing work or making a mistake they cannot
undo. Then consistency with the design record. Then clarity over brevity. Name in the
report any rule knowingly traded for another, and why.

A design record that itself breaks a rule — a colour pair that fails contrast — is a
finding under the rule it breaks, naming the record; it is not something to copy.

## The design record

A Markdown file in the project, under four headings:

- **Tokens** — colours with their measured contrast pairs, type scale, spacing, radii,
  borders, shadows: names and values.
- **Components** — each one, and when it is used instead of another.
- **Patterns** — how an error is shown, a form laid out, a destructive action confirmed,
  an empty or loading state drawn; each signature moment, an effect and where it appears.
- **Decisions** — one dated line each, with the reason.

The consistency check reads it: a value not in **Tokens**, a second way of doing what
**Patterns** already does one way, a component rebuilt instead of reused — each is a
finding that names what should have been used.

## Report

As `engineering-principles.md` §7 asks. Findings in a register:

| ID | Where | Rule | Finding | Fix | Rating |
|---|---|---|---|---|---|

`Where` is a file and line, or a screen and element; `Rule` is the rule's ID, as
`UX-F01`, or "record" for a consistency finding. **Rating**, by effect: Major — it stops
a person, one using only a keyboard or a screen reader included, or loses their work or
money; Medium — it slows or misleads them; Minor — polish. A failure of a `[standard]`
rule's criterion is never rated below Medium, and its finding names it a conformance
failure, with each failed criterion's number; a failure of only the practice beyond
the criterion is rated by effect and names no criterion.

For each rule the eye cannot judge — contrast, accessible names, roles and states,
status announcements, a label or error tied to its field, `autocomplete`, the page's
language and title — the evidence: the markup line, the accessibility tree, a measured
contrast ratio, the Tab order as walked; or **not checked**.

Then: what was **not checked**, any rule traded for another, the record changes, and a
short script the person can follow by eye, with no design knowledge: Tab through from
the top and watch the focus ring; narrow the window to phone width; zoom to 200%; submit
the form empty; turn the network off and retry — the steps that apply.
