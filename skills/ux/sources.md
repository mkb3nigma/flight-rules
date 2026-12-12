# Sources

Every source the topic files rest on, and the rules that depend on each. This file is
for maintaining the guide, not for building with it: when a source changes, its row says
which rules to re-read.

**Living** sources can change under the same URL, and are pinned in `UPSTREAMS.md`, so
`/upstream-check` notices when they move. **Fixed** sources are published papers, or a
law's enacted text: they do not change, but newer work can supersede them, which no step checks: whoever changes
a rule resting on one asks it (advisory).

`skills/catalogue.test.sh` checks this file: every rule ID named here exists, and every
`[standard]` and `[finding]` rule is named in at least one row.

A rule ID's letter names its file. An ID is never reused: UX-S07 and every UX-P ID
(`principles.md` until 0.29.0) are retired. A rule that moves to another file takes
that file's letter and a new number, and the CHANGELOG's *Upgrading* maps old to new.

A rule goes in the file its subject belongs to. `SKILL.md` holds at most 150 lines and a
topic file 200: a topic file loads whole, so its length is what every task that needs it
pays (owner, 2026-12-09, raised from 120 and 150 the same day). When the file a rule
belongs in is full, tighten it or split it by topic; a rule is never put in another file
to fit. UX-V11, motion timing, went into `perception.md` on 2026-12-08 only because
`accessibility.md` was full. It stays there, as the owner chose on 2026-12-09, for the
reason put to them: how long a change takes to watch is perception, which that file's row
routes ("or animates anything"), and beside UX-A32 it would load on every task. Advisory:
the catalogue test checks the sizes; no check knows a rule's subject.

A rule that rests on taste — how a screen looks, how it moves — is judged from a
before-and-after demo, the same screen with and without it, before it goes in; argued
only on paper, it is not decided (owner, 2026-12-08). Its row names the published source;
the demo decides whether, and at what values, the guide takes it, and the issue that
proposed the rule records the outcome. Advisory: no check can tell whether a demo was
held, or what it showed. On 2026-12-08 and 09 three rules argued on paper were decided
otherwise once seen — the edge fade, the muted colours, the lead feature — which is why
Build mode offers a sample (`before-after.md`).

| Source | Kind | Rules |
|---|---|---|
| WCAG 2.2, W3C Recommendation, 12 December 2024 — https://www.w3.org/TR/WCAG22/ | living | UX-A01 UX-A02 UX-A03 UX-A04 UX-A05 UX-A06 UX-A07 UX-A08 UX-A09 UX-A10 UX-A11 UX-A12 UX-A13 UX-A14 UX-A15 UX-A16 UX-A17 UX-A18 UX-A19 UX-A20 UX-A21 UX-A22 UX-A23 UX-A24 UX-A25 UX-A26 UX-A27 UX-A28 UX-A29 UX-A30 UX-A31 UX-A33 UX-A34 UX-A35 UX-A37 UX-A38 UX-F01 UX-F02 UX-F04 UX-F09 UX-F13 UX-F14 UX-F15 UX-F20 UX-F28 UX-V07 UX-V08 |
| WAI-ARIA Authoring Practices, Dialog (Modal) pattern — https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/ | living | UX-A02 UX-A06 |
| WAI-ARIA Authoring Practices, Developing a Keyboard Interface (persistence of focus; focusability of disabled controls) — https://www.w3.org/WAI/ARIA/apg/practices/keyboard-interface/ | living | UX-A06 UX-S13 |
| MDN, `<dialog>`: the Dialog element (`showModal()`) — https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/dialog | living | UX-A06 |
| WAI-ARIA Authoring Practices, Read Me First (a role is a promise) — https://www.w3.org/WAI/ARIA/apg/practices/read-me-first/ | living | UX-A36 |
| WAI-ARIA Authoring Practices, Sortable Table example (`aria-sort`) — https://www.w3.org/WAI/ARIA/apg/patterns/table/examples/sortable-table/ | living | UX-A21 |
| W3C WAI Tables Tutorial — https://www.w3.org/WAI/tutorials/tables/ | living | UX-A21 |
| Understanding WCAG 2.2, 1.3.2 Meaningful Sequence (technique C27, failure F1) — https://www.w3.org/WAI/WCAG22/Understanding/meaningful-sequence.html | living | UX-A03 |
| Understanding WCAG 2.2, 2.1.4 Character Key Shortcuts — https://www.w3.org/WAI/WCAG22/Understanding/character-key-shortcuts.html | living | UX-A38 |
| Understanding WCAG 2.2, 2.4.2 Page Titled (single-page applications) — https://www.w3.org/WAI/WCAG22/Understanding/page-titled.html | living | UX-A23 |
| Understanding WCAG 2.2, 2.5.2 Pointer Cancellation (drag and drop) — https://www.w3.org/WAI/WCAG22/Understanding/pointer-cancellation.html | living | UX-A37 |
| WCAG 2.2 failure F101, activating a control on the down-event — https://www.w3.org/WAI/WCAG22/Techniques/failures/F101 | living | UX-A37 |
| WCAG 2.2 technique G212, native controls trigger on the up-event — https://www.w3.org/WAI/WCAG22/Techniques/general/G212 | living | UX-A37 |
| WCAG 2.2 failure F54, pointing-device-specific event handlers only — https://www.w3.org/WAI/WCAG22/Techniques/failures/F54 | living | UX-A01 |
| Understanding WCAG 2.2, 1.4.8 Visual Presentation (level AAA; a mechanism, not a required setting) — https://www.w3.org/WAI/WCAG22/Understanding/visual-presentation.html | living | UX-V07 |
| WCAG 2.2 technique C21, Specifying line spacing in CSS — https://www.w3.org/WAI/WCAG22/Techniques/css/C21 | living | UX-V07 |
| Apple, Human Interface Guidelines, *Typography* (default and minimum text sizes) — https://developer.apple.com/design/human-interface-guidelines/typography | living | UX-V08 |
| Chrome for Developers, Lighthouse, *Document doesn't use legible font sizes* (audit removed in Lighthouse 13) — https://developer.chrome.com/docs/lighthouse/seo/font-size | living | UX-V08 |
| Chrome for Developers, *What's new in Lighthouse 13* (the removed audits, and why) — https://developer.chrome.com/blog/lighthouse-13-0 | living | UX-V08 |
| Microsoft, *Typography in Windows* (minimum values, in effective pixels) — https://learn.microsoft.com/en-us/windows/apps/design/signature-experiences/typography | living | UX-V08 |
| Understanding WCAG 2.2, 1.4.13 Content on Hover or Focus (hover content also on focus) — https://www.w3.org/WAI/WCAG22/Understanding/content-on-hover-or-focus.html | living | UX-A01 |
| MDN, the `hover` media feature (a primary input that cannot hover) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/At-rules/@media/hover | living | UX-A01 |
| Understanding WCAG 2.2, 1.3.3 Sensory Characteristics — https://www.w3.org/WAI/WCAG22/Understanding/sensory-characteristics.html | living | UX-A10 |
| MDN, `aria-disabled` — https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Attributes/aria-disabled | living | UX-S13 |
| Understanding WCAG 2.2, 1.4.10 Reflow (a table in its own scrollable container; a carousel whose panels each fit 320 px) — https://www.w3.org/WAI/WCAG22/Understanding/reflow.html | living | UX-A12 UX-K12 |
| WCAG 2.2 technique G225, section panels that scroll horizontally, each fitting 320 CSS pixels — https://www.w3.org/WAI/WCAG22/Techniques/general/G225 | living | UX-K12 |
| W3C ACT rule b4f0c3, Meta viewport allows for zoom — https://www.w3.org/WAI/standards-guidelines/act/rules/b4f0c3/ | living | UX-A11 |
| WCAG 2.2 technique ARIA21, Using `aria-invalid` to indicate an error field — https://www.w3.org/WAI/WCAG22/Techniques/aria/ARIA21 | living | UX-F16 |
| GOV.UK Design System, Error summary — https://design-system.service.gov.uk/components/error-summary/ | living | UX-F16 |
| GOV.UK Design System, Validation pattern (disputes UX-F18's validating on leaving a field; `novalidate`) — https://design-system.service.gov.uk/patterns/validation/ | living | UX-F16 UX-F18 |
| GOV.UK Design System, Button (text "describing the action it performs", in sentence case) — https://design-system.service.gov.uk/components/button/ | living | UX-F28 UX-V12 UX-C02 |
| Understanding WCAG 2.2, 2.4.6 Headings and Labels (labels describe purpose; none required) — https://www.w3.org/WAI/WCAG22/Understanding/headings-and-labels.html | living | UX-F28 |
| Understanding WCAG 2.2, 2.5.3 Label in Name (buttons; the name contains the visible text) — https://www.w3.org/WAI/WCAG22/Understanding/label-in-name.html | living | UX-F28 |
| Understanding WCAG 2.2, 2.4.4 Link Purpose (In Context) (links only) — https://www.w3.org/WAI/WCAG22/Understanding/link-purpose-in-context.html | living | UX-F28 |
| NVDA User Guide, the elements list (links, headings, form fields, buttons, landmarks) — https://download.nvaccess.org/documentation/userGuide.html | living | UX-F28 |
| MDN, `Window.alert()` and `Window.confirm()` (a message is the only parameter) — https://developer.mozilla.org/en-US/docs/Web/API/Window/alert, https://developer.mozilla.org/en-US/docs/Web/API/Window/confirm | living | UX-F28 |
| HTML Living Standard, form submission and interactive constraint validation — https://html.spec.whatwg.org/multipage/form-control-infrastructure.html | living | UX-F16 |
| GOV.UK Design System, Table (right-align numbers compared down a column) — https://design-system.service.gov.uk/components/table/ | living | UX-V09 |
| GOV.UK Frontend, the table's stylesheet (`alphagov/govuk-frontend`, `packages/govuk-frontend/src/govuk/components/table/_mixin.scss`: a numeric header and cell right-aligned, the cell in tabular numbers) — https://github.com/alphagov/govuk-frontend | living | UX-V09 |
| MDN, `font-variant-numeric` (`tabular-nums`) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/font-variant-numeric | living | UX-V09 |
| MDN, `<length>`, viewport-percentage lengths (`vh` is `lvh`; small, large and dynamic viewports) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Values/length | living | UX-V10 |
| web.dev, *The large, small, and dynamic viewports* — https://web.dev/blog/viewport-units | living | UX-V10 |
| MDN, `env()` (`safe-area-inset-bottom`) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Values/env | living | UX-V10 |
| MDN, the viewport `<meta>` (`interactive-widget`: by default the on-screen keyboard resizes only the visual viewport; `resizes-content` makes the layout adapt) — https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/meta/name/viewport | living | UX-V10 |
| GOV.UK style guide, *A to Z style guide*, Capitalisation and abbreviations — https://guidance.publishing.service.gov.uk/writing-to-gov-uk-standards/style-guides/a-to-z-style-guide/ | living | UX-V12 |
| Microsoft Writing Style Guide, *Capitalization* — https://learn.microsoft.com/en-us/style-guide/capitalization | living | UX-V12 |
| MDN browser compatibility data, `interactive-widget` (`mdn/browser-compat-data`, `html/elements/meta/name/viewport/interactive-widget.json`) — https://github.com/mdn/browser-compat-data | living | UX-V10 |
| Nielsen Norman Group, Laubheimer, *Executing UX Animations: Duration and Motion Characteristics* (2020) — https://www.nngroup.com/articles/animation-duration/ | living | UX-V11 |
| IBM Carbon Design System, *Motion* (productive and expressive motion; duration by distance and size; standard easing for what stays on screen) — https://carbondesignsystem.com/elements/motion/overview/ | living | UX-V11 |
| WCAG 2.2 Errata (2025-06-27: the definition of motion animation no longer excludes blurring) — https://www.w3.org/WAI/WCAG22/errata/ | living | UX-V13 |
| Nielsen Norman Group, Nielsen, *Photos as Web Content* (2010; decorative images ignored, product photos looked at) — https://www.nngroup.com/articles/photos-as-web-content/ | living | UX-K01 |
| Nielsen Norman Group, Loranger and Nielsen, *Microcontent* (2017; specific headings, no puns) — https://www.nngroup.com/articles/microcontent-how-to-write-headlines-page-titles-and-subject-lines/ | living | UX-K05 |
| Nielsen Norman Group, Nielsen, *113 Design Guidelines for Homepage Usability* (2001; a tag line saying what the site does) — https://www.nngroup.com/articles/113-design-guidelines-homepage-usability/ | living | UX-K06 |
| Nielsen Norman Group, Flaherty, *The Illusion of Completeness* (2016; content bleeding off screen, arrow controls) — https://www.nngroup.com/articles/illusion-of-completeness/ | living | UX-K12 |
| Apple, Human Interface Guidelines, *Icons* (consistent stroke weight, matched to adjacent text; optical alignment) — https://developer.apple.com/design/human-interface-guidelines/icons | living | UX-K07 UX-K11 |
| Apple, Human Interface Guidelines, *SF Symbols* (weight matched to adjacent text) — https://developer.apple.com/design/human-interface-guidelines/sf-symbols | living | UX-K07 |
| Butterick, *Practical Typography*, *Bold or italic* — https://practicaltypography.com/bold-or-italic.html | living | UX-K04 |
| Butterick, *Practical Typography*, *Letterspacing* (capitals 5–12%; none for lowercase body text; less for large headlines) — https://practicaltypography.com/letterspacing.html | living | UX-K09 |
| Anthropic, `frontend-design` (`anthropics/skills`, `skills/frontend-design/SKILL.md`), the tells of a generated page, concept only — https://github.com/anthropics/skills | living | UX-K03 UX-K04 UX-T01 UX-T05 UX-T06 |
| CSS Backgrounds and Borders Module Level 3, §4.2 Corner Shaping (the inner radius; taken by analogy) — https://www.w3.org/TR/css-backgrounds-3/ | living | UX-K08 |
| Vercel, *Web Interface Guidelines* (`vercel-labs/web-interface-guidelines`), concept only — https://github.com/vercel-labs/web-interface-guidelines | living | UX-K08 UX-K11 UX-T04 UX-T08 UX-T09 UX-V11 |
| GOV.UK Design System, *Type scale* (line heights by size) — https://design-system.service.gov.uk/styles/type-scale/ | living | UX-K09 |
| MDN, `text-wrap` (`balance`; the lines browsers balance) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/text-wrap | living | UX-K10 |
| MDN, *Basic concepts of scroll snap* (`mandatory` and an item that overflows) — https://developer.mozilla.org/en-US/docs/Web/CSS/Guides/Scroll_snap/Basic_concepts | living | UX-K12 |
| MDN, `<blend-mode>` and `mix-blend-mode` (`multiply`) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Values/blend-mode, https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/mix-blend-mode | living | UX-K13 |
| MDN, `oklch()` (its L is perceived lightness, unlike `hsl()`'s) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Values/color_value/oklch | living | UX-T02 |
| Ottosson, *A perceptual color space for image processing* (Oklab, 2020) — https://bottosson.github.io/posts/oklab/ | living | UX-T02 |
| Butterick, *Practical Typography*, *Monospaced fonts* — https://practicaltypography.com/monospaced-fonts.html | living | UX-T06 |
| Understanding WCAG 2.2, 1.4.11 Non-text Contrast (a text input's border, 3:1) — https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html | living | UX-T08 |
| Apple, Human Interface Guidelines, *Dark Mode* (base and elevated background colours) — https://developer.apple.com/design/human-interface-guidelines/dark-mode | living | UX-T10 |
| MDN, *Mastering wrapping of flex items* (items that grow fill the last row) — https://developer.mozilla.org/en-US/docs/Web/CSS/Guides/Flexible_box_layout/Wrapping_items | living | UX-T12 UX-K14 |
| MDN, `overflow-wrap`, `word-break`, `hyphens` and `min-width` (`anywhere`'s breaks count toward min-content; `break-all`; the deprecated `word-break: break-word`, the same effect as `anywhere`; `lang`; a flex or grid item's automatic minimum) — https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/overflow-wrap, https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/word-break, https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/hyphens, https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Properties/min-width | living | UX-V14 |
| GDPR (Regulation (EU) 2016/679), recital 32 — https://gdpr-info.eu/recitals/no-32/ | fixed | UX-F07 |
| web.dev, *Optimize Cumulative Layout Shift* — https://web.dev/articles/optimize-cls | living | UX-S06 |
| Nielsen Norman Group, *10 Usability Heuristics for User Interface Design*, heuristics 2, 6 and 8 — https://www.nngroup.com/articles/ten-usability-heuristics/ | living | UX-C02 UX-C10 UX-C13 UX-K02 |
| Nielsen Norman Group, Nielsen, *Progressive Disclosure* (2006) — https://www.nngroup.com/articles/progressive-disclosure/ | living | UX-C06 |
| Nielsen Norman Group, Nielsen, *Paradox of the Active User* (1998; reports Carroll and Rosson 1987, not read here) — https://www.nngroup.com/articles/paradox-of-the-active-user/ | living | UX-C11 |
| Nielsen Norman Group, Laubheimer, *Onboarding Tutorials vs. Contextual Help* (2023) — https://www.nngroup.com/articles/onboarding-tutorials/ | living | UX-C11 |
| Nielsen Norman Group, Budiu, *Memory Recognition and Recall in User Interfaces* (2024) — https://www.nngroup.com/articles/recognition-and-recall/ | living | UX-C06 UX-C13 |
| Nielsen Norman Group, *User Control and Freedom (Usability Heuristic #3)* — https://www.nngroup.com/articles/user-control-and-freedom/ | living | UX-C08 |
| Baymard Institute, *4 Design Patterns That Violate "Back" Button UX Expectations* (2020) — https://baymard.com/research-articles/back-button-expectations | living | UX-C08 |
| Core Web Vitals thresholds (Interaction to Next Paint; Largest Contentful Paint) — https://web.dev/articles/defining-core-web-vitals-thresholds | living | UX-S10 UX-S20 |
| web.dev, *Largest Contentful Paint (LCP)* — https://web.dev/articles/lcp | living | UX-S20 |
| Nielsen Norman Group, *Response Times: The 3 Important Limits* — https://www.nngroup.com/articles/response-times-3-important-limits/ | living | UX-S08 UX-S09 |
| Ghibellini and Meier (2025), Zeigarnik and Ovsiankina meta-analysis, *Humanities and Social Sciences Communications* 12 — https://ideas.repec.org/a/pal/palcom/v12y2025i1d10.1057_s41599-025-05000-w.html | fixed | UX-S19 |
| Kahneman et al., the peak-end rule (1993) | fixed | UX-S18 |
| Kivetz, Urminsky and Zheng (2006), the goal-gradient effect | fixed | UX-F27 |
| Hick (1952); Hyman (1953) | fixed | UX-C01 |
| von Restorff (1933), the isolation effect | fixed | UX-C03 |
| Wertheimer (1923), Gestalt principles | fixed | UX-V01 UX-V02 UX-V05 |
| Palmer (1992), common region | fixed | UX-V03 |
| Palmer and Rock (1994), uniform connectedness | fixed | UX-V04 |
| Fitts (1954) | fixed | UX-V06 |
| Cowan (2001), working-memory capacity — https://www.cambridge.org/core/journals/behavioral-and-brain-sciences/article/magical-number-4-in-shortterm-memory-a-reconsideration-of-mental-storage-capacity/44023F1147D4A1D44BDC0AD226838496 | fixed | UX-C12 |
| Murdock (1962) and earlier list-recall work, the serial position effect | fixed | UX-C14 |
| Kurosu and Kashimura (1995), the aesthetic-usability effect | fixed | UX-C15 |
| Nielsen (2000), Jakob's law | fixed | UX-C07 |
| RFC 761 (1980), Postel's robustness principle | fixed | UX-F11 |
| The UX laws in my CLAUDE.md, Adam Hayes, 2026-09-01 — the starting list, concept only | living | UX-C01 UX-C03 UX-C07 UX-C12 UX-C14 UX-V01 UX-V02 UX-V04 UX-V05 UX-V06 UX-S18 UX-S19 UX-F11 UX-F27 |
| Emil Kowalski, `break-ui` (`emilkowalski/skills`, `skills/break-ui/SKILL.md`), worst-case data, concept only — https://github.com/emilkowalski/skills | living | UX-S01 |
| Emil Kowalski, `emil-design-eng` (`emilkowalski/skills`, `skills/emil-design-eng/SKILL.md`), blur in a crossfade; transitions over keyframes for interruptible UI; origin-aware popovers, concept only — https://github.com/emilkowalski/skills | living | UX-V11 UX-V13 |
