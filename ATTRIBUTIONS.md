# Attributions

This playbook stands on other people's work. Original content here is MIT-licensed
(see LICENSE); the portions below are adaptations of third-party works and remain
subject to their upstream licenses.

The **sync state** for these sources — which upstream ref each adaptation was last
reviewed against — is tracked in [UPSTREAMS.md](UPSTREAMS.md); run `/upstream-check`
to see what has moved since.

## skills/dg/ — adversarial review

Derived from **[dinesh-gilfoyle](https://github.com/v1r3n/dinesh-gilfoyle)** by
**[@v1r3n](https://github.com/v1r3n)**, licensed under
**[Apache License 2.0](https://github.com/v1r3n/dinesh-gilfoyle/blob/main/LICENSE)**.

Modifications in this repo: condensed the persona definitions; generalized the review
domains beyond code (architecture, product/business, decisions); added the optional
independent pre-review stage, convergence handling, and the merged-verdict output
format; parameterized project-specific behavior into local-extension sections; the
dependency scan runs only tools already installed; the comic is drawn as text after the
header of every verdict rather than offered, governed per project by `DG_COMIC` and
`DG_COMIC_PR`, and the HTML page is made only on request.
`skills/dg/comic-template.html` is upstream's `dg/comic-template.html` at `48d2f642`,
with a Content-Security-Policy meta tag added (no script, form or
`<base>` in a page filled from the subject under review; a meta refresh still
navigates, so escaping stays the control), the FIXED tag renamed AGREED, and "Final
Score" renamed "Banter Score".

## rules/engineering-principles.md — principles 1–4

Adapted from **[andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills)**
by **multica-ai**, licensed under
**[MIT](https://github.com/multica-ai/andrej-karpathy-skills/blob/main/LICENSE)** —
itself derived from **Andrej Karpathy's** public observations on LLM coding pitfalls.

Modifications in this repo: restructured into the current seven-principle format,
reworded bullets, and merged or dropped the ones that restructuring made redundant.
Principle 5 does not come from this source — see below. Principles 6 and 7 are original
to this repo and need no credit.

## rules/engineering-principles.md — principle 5 — concept credit

Principle 5 ("Suggest Better Ways") is owed to **an unnamed Reddit post** — unnamed
because neither the author nor the link was recorded at the time, not because the
author posted anonymously. The observation was that an assistant staying quiet about a
better approach is itself a failure mode. The wording here is original; the insight is
theirs. If the post resurfaces, credit the author and add the permalink here. There is
nothing to track for updates, so this source has no [UPSTREAMS.md](UPSTREAMS.md) row.

## skills/diagnose/ — concept credit

The diagnosis loop — reproduce → minimize → hypothesize → instrument → fix → verify →
clean up, with tagged instrumentation so cleanup is greppable and a mandatory regression
test — is adapted from the `diagnose` skill (now `diagnosing-bugs`) in
**[mattpocock/skills](https://github.com/mattpocock/skills)** by
**[@mattpocock](https://github.com/mattpocock)**, licensed under
**[MIT](https://github.com/mattpocock/skills/blob/main/LICENSE)**.

The skill text here is original and considerably condensed; the loop's structure and
several of its specific disciplines are his.

A second review the same day folded in more of the upstream's thinking, 323 commits on
from the original borrow: the feedback loop as the *deliverable* of step 1 (with its
tighten-it pass and completion criteria), raising the *reproduction rate* rather than
chasing a clean repro on non-deterministic bugs, generating 3–5 ranked hypotheses instead
of one, one-variable-at-a-time probing, the measure-first branch for performance work,
secret redaction before showing output, the "correct seam" rule for regression tests —
including *"if no correct seam exists, that itself is the finding"* — and the post-mortem
step. Wording remains original throughout.

Not adopted, deliberately: the enumerated ten-way catalogue of loop constructions and the
human-in-the-loop script asset (too long and too tool-coupled for this playbook's
register), and the handoff to an architecture skill this playbook does not have.

A third review (2026-11-12, `8b78b531` to `4ae2317d`, 128 commits) folded in one check,
from upstream commit `f3fc5632` (#1209, 2026-10-07): the regression test is watched
failing before the fix, and a red forced by breaking code or a fixture is trusted only
once a diff against a clean copy shows the break landed (step 6). Wording original.
Not adopted, deliberately: upstream dropped the post-mortem question ("what would have
prevented this bug?") into a separate `retro` skill; this playbook has none, so step 8
keeps it.

A fourth check (2026-12-06, `4ae2317d` to `f72828b1`, 39 commits) found no commit
touching `skills/engineering/diagnosing-bugs/` or `skills/engineering/codebase-design/`:
nothing to fold. A fifth (2026-12-10, to `1fffdf0c`, 7 commits) found the same.

**This credit was missing until 2026-08-15.** It was recorded correctly in the source
project when the skill was first written (AppliHawk commit `c307e69c`, 2026-06-11 —
*"Borrowed from mattpocock/skills 'diagnose' concept"*) and was lost when the skill was
distilled into this playbook. Noting it here rather than quietly backfilling: a playbook
that sells provenance as a system should show what its own system missed. See the
completeness sweep added to `/upstream-check` for the mechanism that would have caught it.

## rules/opt-in/code-design.md — CD13 — concept credit

CD13 (*Pass in the outside*) takes two ideas from the `codebase-design` skill in
**[mattpocock/skills](https://github.com/mattpocock/skills)** by
**[@mattpocock](https://github.com/mattpocock)**, licensed under
**[MIT](https://github.com/mattpocock/skills/blob/main/LICENSE)**, read at `4ae2317d`
(unchanged at `f72828b1`, 2026-12-06, and at `1fffdf0c`, the ref `UPSTREAMS.md` now
pins, 2026-12-10): *"Accept
dependencies, don't create them"*, and the limit on it, *"One adapter means a
hypothetical seam. Two adapters means a real one."* Wording original. Upstream counts an
in-memory fake as an adapter; CD13 does not, since a test is not a user (owner,
2026-11-30). Not adopted: the skill's vocabulary (deep modules, seams, adapters) and its
refactoring process, which are a design method, not a rule.

## skills/diagnose/ — step 4a — concept credit

The reorientation tripwire (step 4a, and the matching bullet in principle 4) takes the
*Orient* stage of the **OODA loop** — **John Boyd**'s decision cycle, developed in USAF
briefings and the 1976 essay *Destruction and Creation*. Boyd's diagram makes Orientation
the dominant node, feeding every other stage: your model filters what you are able to
observe, so repeated failure inside a loop indicts the model rather than the effort. The
step text is original; that insight is his.

Deliberately partial. The famous half of OODA — **tempo**, "getting inside the opponent's
decision loop" — assumes an adversary who is also orienting, and a bug is not reacting to
you. Boyd's **implicit guidance** fast path (Orient wiring straight to Act, skipping
Decide, when the situation is familiar) is the exact behaviour this skill exists to
suppress: an assistant's dominant failure mode is acting quickly on a stale model. Only
the Orient stage is imported.

Boyd died in 1997 and the source is a fixed text, so there is nothing to track for
updates and this source has no [UPSTREAMS.md](UPSTREAMS.md) row.

## skills/docs-lint/ — concept credit

The lint operation is inspired by the *lint* step of **Andrej Karpathy's**
[LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern.
The skill text is original; the idea that knowledge bases need periodic
contradiction/staleness checks by the LLM that maintains them is his.

## skills/ format

The skill-file conventions echo Anthropic's Claude Code skill/plugin format so the
files double as plugin skills; the workflows themselves are original or attributed
above.

## rules/opt-in/communication-style-sbar.md — concept credit

The reply shape takes its name and its four headings, in order, from **SBAR**
(Situation, Background, Assessment, Recommendation). Michael Leonard, Doug Bonacum and
Suzanne Graham developed the technique at Kaiser Permanente of Colorado, as the
**[Institute for Healthcare Improvement's SBAR
tool](https://www.ihi.org/resources/tools/sbar-tool-situation-background-assessment-recommendation)**
states. The three also wrote Leonard, Graham and Bonacum, *The human factor: the
critical importance of effective teamwork and communication in providing safe care*,
Quality and Safety in Health Care 13 (Suppl 1), 2004, i85–i90
(doi:10.1136/qshc.2004.010033), whose abstract calls for standardised communication
tools and describes a patient-safety implementation at Kaiser Permanente; the abstract
does not name SBAR, and the full text was not read. An earlier origin in US Navy
submarine practice is often reported; it was not confirmed from a primary source
(2026-12-06), so it is not claimed here. The rule's wording is original: what each
heading holds, plain language, decisions last.

SBAR is a fixed technique, so there is nothing to track for updates and it has no
[UPSTREAMS.md](UPSTREAMS.md) row.

## skills/ux/ — interface guidance

`accessibility.md` and part of `forms.md` follow the **[Web Content Accessibility
Guidelines (WCAG) 2.2](https://www.w3.org/TR/WCAG22/)** (W3C Recommendation, 12 December
2024), level AA, citing each success criterion by number; the wording is this skill's
own summary, not the specification's text, and the thresholds were read from it. The
practice they add beyond a criterion, and the markup they ask for, rest on W3C's
supporting documents: the **[WAI-ARIA Authoring Practices](https://www.w3.org/WAI/ARIA/apg/)**
(the modal dialog pattern, the keyboard interface, *Read Me First*, the sortable table),
the **[WAI Tables Tutorial](https://www.w3.org/WAI/tutorials/tables/)**, *Understanding
WCAG 2.2* for 1.3.2, 1.3.3, 1.4.10, 1.4.13, 2.1.4, 2.4.2 and 2.5.2, techniques ARIA21, G212 and G225,
failures F54 and F101, and ACT rule b4f0c3; and on MDN's pages on the `dialog` element,
the `hover` media feature and `aria-disabled`. `forms.md` also follows the **[GOV.UK
Design System](https://design-system.service.gov.uk/)** (the error summary and the
validation pattern, recording where it disputes a rule), the **[HTML
Standard](https://html.spec.whatwg.org/)**'s form submission algorithm, and GDPR
recital 32 on consent. Each is summarised in this skill's own words and named beside
its rule.

`perception.md`'s rules on running text and the smallest text rest, for line length
and spacing, on WCAG 2.2's 1.4.8 *Visual Presentation* (level AAA), its *Understanding*
page and technique C21; and, for the smallest text, on Apple's **[Human Interface
Guidelines](https://developer.apple.com/design/human-interface-guidelines/typography)**
(*Typography*), Microsoft's **[Typography in
Windows](https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/typography)**,
and Lighthouse's legible-font-sizes audit, with *What's new in Lighthouse 13* on its
removal. Each is summarised in this skill's own words; `sources.md` names each beside
the rule it backs.

`perception.md`'s numbers in a column rest on the **[GOV.UK Design
System](https://design-system.service.gov.uk/)**'s *Table* and its stylesheet in
`alphagov/govuk-frontend` (read at `619e1675`), and MDN's `font-variant-numeric`; its
full-height layout on MDN's viewport-percentage lengths, `env()`, viewport `<meta>`
and its compatibility data (`mdn/browser-compat-data`, read at `0d5c37f2`),
and web.dev's *The large, small, and dynamic viewports*; its motion on Nielsen Norman
Group's *Executing UX Animations* (Laubheimer, 2020) and IBM's **[Carbon Design
System](https://carbondesignsystem.com/elements/motion/overview/)**, *Motion*, with two
clauses of UX-V11, ideas only, no text: a transition started again turns back from
where it is, and a popover grows from the control that opened it, from Emil Kowalski's
`skills/emil-design-eng/SKILL.md` (`emilkowalski/skills`, MIT, read at `5feb4747`) and
Vercel's *Web Interface Guidelines* (`vercel-labs/web-interface-guidelines`, MIT, read at
`434b7f91`; *Interruptible*, *Correct transform origin*); its
sentence case on the **[GOV.UK style
guide](https://guidance.publishing.service.gov.uk/writing-to-gov-uk-standards/style-guides/a-to-z-style-guide/)**
(*Capitalisation*), the GOV.UK Design System's *Button* and the **[Microsoft Writing
Style Guide](https://learn.microsoft.com/en-us/style-guide/capitalization)**
(*Capitalization*). `forms.md`'s button text rests on the GOV.UK Design System's
*Button*, *Understanding WCAG 2.2* for 2.4.4, 2.4.6 and 2.5.3, the NVDA User Guide's
elements list, and MDN's `Window.alert()` and `Window.confirm()`. No text is taken
beyond the short quotations `UPSTREAMS.md` records; each is summarised in this skill's
own words and named beside its rule.

`visual-craft.md`, how a finished screen is put together, rests on Nielsen Norman Group's
*Photos as Web Content* (Nielsen, 2010), *Microcontent* (Loranger and Nielsen, 2017),
*113 Design Guidelines for Homepage Usability* (Nielsen, 2001) and *The Illusion of
Completeness* (Flaherty, 2016); Apple's **[Human Interface
Guidelines](https://developer.apple.com/design/human-interface-guidelines/icons)**
(*Icons*, *SF Symbols*); Butterick's **[Practical
Typography](https://practicaltypography.com/bold-or-italic.html)** (*Bold or italic*;
*Letterspacing*, for UX-K09's spacing of capitals);
the GOV.UK Design System's *Type scale*; *Understanding WCAG 2.2* for 1.4.10, on
carousels, with technique G225 (UX-K12); CSS Backgrounds and Borders Level 3 (§4.2, by
analogy); and MDN's `text-wrap`, scroll snap, `<blend-mode>` and `mix-blend-mode`. Two
rule lists give ideas only, no text: Anthropic's
**[`frontend-design`](https://github.com/anthropics/skills)** skill (`anthropics/skills`,
Apache 2.0, `skills/frontend-design/SKILL.md` read at `c82f95bc`), for the tells of a
generated page (UX-K03, UX-K04); and Vercel's **[Web Interface
Guidelines](https://github.com/vercel-labs/web-interface-guidelines)**
(`vercel-labs/web-interface-guidelines`, MIT, read at `434b7f91`), for concentric nested
radii and optical alignment (UX-K08, UX-K11). Not taken from them: the rest of
`frontend-design`'s process and traits; Vercel's Title Case for headings and buttons,
against UX-V12, and its preference for APCA over WCAG 2 contrast, against UX-A08;
GOV.UK's "Do not use italics" (its style guide), stricter than UX-K04. `perception.md`'s
icon swap (UX-V13) adapts `emilkowalski/skills`, `skills/emil-design-eng/SKILL.md` (MIT,
read at `f2a50de0`, unchanged there at `5feb4747`), on blur in a crossfade, concept only; its reduced-motion clause
rests on WCAG 2.2's errata of 2025-06-27. `cognition.md`'s one call to action (UX-C02)
cites the GOV.UK Design System's *Button*. `perception.md`'s unsplit words (UX-V14) rest
on MDN's `overflow-wrap`, `word-break`, `hyphens` and `min-width`; `visual-craft.md`'s
even last row (UX-K14) takes only its technique from MDN's *Mastering wrapping of flex
items*. Where a part of a rule rests on the owner's verdict from a demo and no source
(UX-K02, UX-K06, UX-K12, UX-K14), the rule says so. No text is taken beyond the short
quotations `UPSTREAMS.md` records.

`theme-setup.md`, how a project chooses its theme into its design record, ships no theme:
its starting values are this guide's, each colour pair measured for contrast. Its choices
rest on MDN's `oklch()` and Björn Ottosson's *[A perceptual color space for image
processing](https://bottosson.github.io/posts/oklab/)* (Oklab, 2020) for perceived
lightness; Butterick's *Monospaced fonts*; *Understanding WCAG 2.2* for 1.4.11, on a
field's border; Apple's *Dark Mode* guidelines, on elevated surfaces; MDN's *Mastering
wrapping of flex items*, for the filled grid's technique; and, for ideas only, the same
two rule lists as `visual-craft.md`: `frontend-design`, for the default palette and type
an assistant reaches for and the monospace label as template chrome (UX-T01, UX-T05,
UX-T06), and Vercel's guidelines, for tinted greys, translucent borders and layered
shadows (UX-T04, UX-T08, UX-T09). Changed in the taking: Vercel's translucent borders are
kept for dividers only, as a field's edge must meet 3:1 (UX-A09). Choosing lightness per
hue, cool-tinted greys, one light source, softened dark colours, the level of decoration
and the two feature layouts rest on the owner's verdicts from demos, and each item says
so. No text is taken beyond the short quotations `UPSTREAMS.md` records.

`perception.md`, `cognition.md`, `states.md` and `forms.md` restate published findings in their own
words, each named with its source: Hick (1952) and Hyman (1953); Fitts (1954); the
isolation effect (von Restorff 1933); the Gestalt principles, with common region (Palmer 1992) and
uniform connectedness (Palmer and Rock 1994); working-memory capacity (Cowan 2001,
revising Miller 1956); the serial position effect; the aesthetic-usability effect
(Kurosu and Kashimura 1995); the peak-end rule (Kahneman); the goal-gradient effect
(Kivetz, Urminsky and Zheng 2006); the Zeigarnik and Ovsiankina effects as weighed by
Ghibellini and Meier (2025); response-time limits as given by Nielsen Norman Group;
the Core Web Vitals responsiveness and loading thresholds, *Largest Contentful Paint*
and the layout-shift guidance (web.dev);
Jakob's law, the second, sixth and eighth of the ten usability heuristics, *User Control
and Freedom*, *Progressive Disclosure* and the paradox of the active user (Nielsen and
Nielsen Norman Group), with Laubheimer on onboarding tutorials and Budiu on recognition
and recall; Baymard Institute's benchmark of Back button
expectations; Tesler's law; Postel's robustness principle (RFC 761).

The starting list was **[The UX laws in my CLAUDE.md](https://adamhayes.xyz/blog/the-ux-laws-in-my-claude-md)**
by Adam Hayes (2026-09-01), which states no licence; no text is taken from it. What
changed in the taking: accessibility, states and forms added; each rule labelled as a
standard, a finding or a rule of thumb, with its limit; Miller's seven replaced by
Cowan's three to five; the 0.4 s response figure replaced by the 0.1 / 1 / 10 s limits
and the web's 200 ms threshold; the Zeigarnik effect kept only as resumption;
Parkinson's law left out as not an interface finding. This credit also named Occam's
razor as left out; the page as read on 2026-12-06 lists 20 rules, none of them Occam's
razor.

The structure of `audit.md`, the scored audit of an existing interface, is adapted from
**[Impeccable](https://github.com/pbakaus/impeccable)** (`pbakaus/impeccable`, Apache 2.0),
`skill/reference/audit.md` and `skill/reference/critique.md` read at `b4bff162` (the
ideas taken unchanged at `4cab92d9`, 2026-12-10); the
idea only, no text taken. Taken: an audit documents and does not fix; one score per
area beside the findings, with the key finding's ID; patterns, one problem recurring
across the interface (a section, "Patterns & Systemic Issues", there; a rule under the
findings register here); n/a for an area that does not apply (as `critique.md` scores a
heuristic that cannot apply); and an area that could not be judged is not scored rather
than passed. Not taken: its judged score levels (here a score is worked out from the
findings register and can be recomputed), its totals and rating bands, its P0–P3
severities (this guide rates Major, Medium and Minor by effect), the open-critique
parts (gut reaction, personas, questions to consider, praise), its performance, theming
and integrity areas, which have no rules here yet, and its saved-report scripts.

UX-S01's worst-case content is adapted from
**[`break-ui`](https://github.com/emilkowalski/skills)** by Emil Kowalski
(`emilkowalski/skills`, MIT), `skills/break-ui/SKILL.md` read at `64eb3deb` (unchanged
at `f2a50de0`, 2026-12-06, and at `5feb4747`, 2026-12-10); the idea and a few short phrases ("1 members", "a count of
exactly 1"). Taken: worst-case values enter where the real data does (the fixture, the
mock, the API stub), never edited into the page; each is plausible or at the real limit
from the schema, column or API, never nonsense; the short and odd cases beside the long
ones (a one-letter name, a count of exactly 1, a missing optional value that leaves a
stray dash, translated text), and that a missing value's space may be kept on purpose.
Not taken: everything else, among it its "no limit found" finding, its demo-data toggle,
its catalog, its failure-signature table, its truncation guide and its report format.
Its warrant is the author's practice, so the rule stays a rule of thumb.

## skills/mission-ready/ — the pre-deployment check

The items are this skill's own wording; no text is taken from a source beyond the short
quotations marked as such, and each source is pinned in [UPSTREAMS.md](UPSTREAMS.md)
with the items that rest on it.

`MR-C02` and `MR-C03` cite requirements 13.3.1, 13.4.1 and 13.4.2 of the **[OWASP
Application Security Verification Standard](https://github.com/OWASP/ASVS) 5.0.0**
(CC BY-SA 4.0) by number and level; the numbers are 5.0's, and mean other chapters in
4.x. `MR-C01`, `MR-C03` and `MR-C05` follow factors III and V of **[The Twelve-Factor
App](https://12factor.net/)** (`heroku/12factor`, MIT). `MR-C01`, `MR-C04`, `MR-C05` and
`MR-C06` follow Google's ***Site Reliability Engineering*** (2017; the chapters *Release
Engineering*, *Data Integrity*, *Monitoring Distributed Systems*) and ***The Site
Reliability Workbook*** (2018; *Canarying Releases*). `MR-C04` also rests on GitLab's
postmortem of its database outage (10 February 2017), Danilo Sato's *ParallelChange*
(martinfowler.com, 2014) and PostgreSQL's documentation of `CREATE INDEX`; `MR-C02` on
Docker's and Vite's documentation of what a build keeps; `MR-C05` on npm's unpublish
policy.

`MR-C05` and `MR-C06` cite the U.S. Securities and Exchange Commission's order *In the
Matter of Knight Capital Americas LLC* (Release No. 34-70694, 16 October 2013). It is a
settled order, so its facts are the Commission's findings. The order supports writing the
way back and its trigger before the deploy (`MR-C05`). Applying its "simple double-check
of the deployment" to a check on the deployed thing afterwards (`MR-C06`) is this
skill's reading, not the order's words.

What is not from a source: that the skill checks and runs no deploy, and that anything
else against production needs a yes (`MR-C07`), is this repo's own rule
(`rules/engineering-principles.md` §4), and several of these failures are also the
owner's testimony, from work that cannot be cited.
