# Theme setup

How a project chooses its theme once and writes it into its design record. flight-rules
has no theme of its own. Build mode step 1 offers it where there is no record, and the
person may ask for it to set or change the theme; it is never required. It is not a
topic: an audit does not read it, and a record that chose otherwise is right. What binds
afterwards is the record, through the consistency check. Each item limits its choice by
the rules it cites, under which a failure is filed; its ID lets a Decisions line cite
what was chosen ("UX-T08: solid field borders").

## How to run it

- Read what exists first: a brand, a stylesheet, a component library. What the project
  already has is the starting point, not this file's.
- Go through the choices in five groups, one question each: colour (UX-T01 to UX-T04),
  type (UX-T05, UX-T06), shape and depth (UX-T07 to UX-T09), dark mode (UX-T10),
  decoration and layout (UX-T11, UX-T12). For each, show the starting point and ask the
  person to keep it or change it; they may take every starting point in one answer. With
  no answer, write nothing and invent no record.
- Before anything is written, measure every colour pair the choices produce — text
  against UX-A08, a control's edge or a meaningful graphic against UX-A09 — and offer no
  pair that fails; a value the person changes is measured again. Then offer a
  before-and-after of the whole theme (below), and write the record.

## What is written

- Under **Tokens**, each colour by name, its `oklch()` value, and each pair it is in with
  the measured ratio; type families, scale, weights, line heights; radii; borders;
  shadows; the dark theme's values, if any.
- Under **Patterns**, the feature layout (UX-T12) and when it is used; where monospace is
  used (UX-T06); the level and places of decoration (UX-T11).
- Under **Decisions**, one dated line per group, with the IDs chosen and the reason.
  **Components** is left to Build mode step 7, which fills it as components are built.

## A before-and-after sample

Read from Build mode step 4, for any visual change put to the person to approve, a theme
included. Ask once per proposed change, not per element, whether they would like to see a
sample of before and after; not where the change only applies what the design record
already decided, or changes nothing a person sees. If yes: the same screen with the
project's real content, without the change and with it, nothing else differing, and a
line each on what to look at. Where the project runs, two screenshots of the real screen;
where it does not, one throwaway page outside the project's source, deleted afterwards
and never committed. A "with" that fails a rule, contrast first, is not shown. If no, go
on. The owner asked for it (2026-12-09), after the edge fade, the muted colours and the
lead feature, argued on paper, were decided otherwise once seen. Advisory: nothing can
check it was asked.

## Colour

- **UX-T01** [rule of thumb] The record names the palette: ground, surface, text, muted
  text, field border, divider, one accent, and each status's fill and text. It is chosen
  for the product — its subject, its brand where it has one — not left at what an
  assistant reaches for. A cream ground with a serif display and an orange or terracotta
  accent is the commonest such default (Anthropic's *frontend-design*): fine when chosen,
  never by default. Starting point: the light column below.
- **UX-T02** [rule of thumb] Colours are written in `oklch()`, whose lightness is the one
  the eye sees (MDN; Ottosson, *Oklab*), each colour's lightness chosen for its hue and
  its job: a yellow fill is light or it is not yellow, and its text is dark. Never one
  lightness for every hue. Equal OKLCH lightness is not equal contrast: every pair is
  still measured (UX-A08). Choosing lightness per hue is this guide's own practice, from
  a demo (2026-12-09).
- **UX-T03** [rule of thumb] One accent, kept for the primary action and the current
  selection; one hue per status — danger, warning, success, information — and no hue
  doing two jobs (UX-C03, UX-V02). Colour is never the only signal (UX-A10): a status
  fill carries text or an icon, as most fills below fall under 3:1 against the surface.
- **UX-T04** [rule of thumb] Greys lean slightly toward one hue rather than sitting at
  pure neutral; cool, a little blue, is the starting point. Text, borders and shadows on
  a coloured surface lean toward that surface's hue (Vercel, *Web Interface Guidelines*).
  Each is measured like any pair. The cool lean is this guide's own practice, from a demo
  (2026-12-09).

## Type

- **UX-T05** [rule of thumb] The record names the typefaces and the job of each — one
  family, or two clearly distinct (*frontend-design*) — with the scale, weights and line
  heights; chosen, not the pairing an assistant reaches for. Starting point: the
  platform's `system-ui`; 12, 14, 16, 20, 24, 32 and 40 px; weights 400 and 600; body 16
  px on 1.5, headings 1.25 at 20 to 24 px and 1.1 above. Floors: UX-V07, UX-V08;
  headings, UX-K09.
- **UX-T06** [rule of thumb] The record says where monospace is used: code, and what a
  person types or copies exactly — a key, a command, an ID. Not for labels or as
  decoration: in running text it is harder to read (Butterick, *Monospaced fonts*), and
  as small data labels it is template chrome (*frontend-design*). Numbers in a column
  take tabular figures (UX-V09), not a monospace face. Starting point: `ui-monospace` for
  code only.

## Shape and depth

- **UX-T07** [rule of thumb] The record names a short radius scale, three or four steps
  and a pill; UX-K08 picks from it for nested boxes. Starting point: 4, 8 and 12 px, and
  999 px for a pill.
- **UX-T08** [rule of thumb] Dividers and decorative borders are translucent — black on a
  light surface, white on a dark one — so one value sits on any surface (Vercel). A
  border a person needs to see a control, a field's edge, is not decorative: it meets 3:1
  against what is next to it (UX-A09; Understanding 1.4.11), which a faint translucent
  line does not (black at 12% on white is 1.32:1; 3:1 needs about 42%). Starting point:
  dividers at 12%; field borders solid, the field border below.
- **UX-T09** [rule of thumb] The record names two or three levels of elevation. Each
  shadow has two layers, a tight one and a soft one (Vercel), and all fall the same way,
  as from one light above (this guide's own practice, from a demo). A shadow is never a
  control's only edge (UX-A09). Starting point, in `rgb(16 24 40)`: a card, `0 1px 2px`
  and `0 2px 6px` at 6%; a menu or dialog, `0 2px 4px` at 6% and `0 12px 28px` at 14%.

## Dark mode

- **UX-T10** [rule of thumb] The record says whether there is a dark theme. If so,
  surfaces get lighter as they rise, since shadows barely show on dark (Apple HIG, *Dark
  Mode*: base colours dimmer, elevated ones brighter); colours are softened a little, not
  washed out (this guide's own practice, from a demo); and every pair is measured again,
  as the dark theme has its own contrast. Starting point: the dark column below.

## Decoration and layout

- **UX-T11** [rule of thumb] The record says how much decoration the product carries —
  plain, some or rich — of what kinds (illustration, gradient, texture, motion) and
  where. Decoration is not banned: a product may want to catch the eye (this guide's own
  practice, from a demo). An effect is decoration: it never carries content on its own
  (UX-A01, UX-A17), works without a pointer (UX-A01, UX-A27), can be paused (UX-A29), and
  stops under reduced motion (UX-V11, UX-A32); while it runs, text stays readable
  (UX-V07, UX-V08) and nothing flashes (UX-A30). Starting point: some — an image or
  illustration where a page introduces the product, and motion only as feedback.
- **UX-T12** [rule of thumb] Where a page shows a set of features, one leads and the
  others are smaller but still readable (UX-V08, UX-A08). The record's Patterns names
  which layout the others take, and when: rows, one bordered box per row; or a filled
  grid, whose last row's items stretch to fill the width, three then two (MDN, flex
  wrapping). Both are this guide's own practice, from a demo (2026-12-09). Starting
  point: none; the person picks.

## Starting values

Measured on 2026-12-09 (WCAG 2 contrast, as an sRGB screen shows the colours): text and
the accent against 4.5:1, a field border 3:1; light on the surface, then the ground; dark
on the ground, surface, raised surface. "On it": text on a fill (dark: the ground colour);
"alone": a fill against the surface, never the only signal (UX-T03).

| Token | Light: value; measured | Dark: value; measured |
|---|---|---|
| ground | `oklch(0.985 0.003 250)` | `oklch(0.17 0.01 255)` |
| surface | `oklch(1 0 0)` | `oklch(0.21 0.012 255)` |
| raised surface | the surface, with a shadow | `oklch(0.25 0.014 255)` |
| text | `oklch(0.21 0.015 255)`; 17.67, 16.92 | `oklch(0.95 0.005 255)`; 16.52, 15.29, 13.87 |
| muted text | `oklch(0.5 0.02 255)`; 5.99, 5.73 | `oklch(0.72 0.015 255)`; 7.67, 7.10, 6.44 |
| accent, and focus ring | `oklch(0.56 0.21 265)`; 4.86, 4.65; white text on it 4.86 | `oklch(0.72 0.14 265)`; 7.55, 6.99, 6.34; on it 7.55 |
| field border | `oklch(0.58 0.02 255)`; 4.28, 4.10 | `oklch(0.56 0.02 255)`; 4.09, 3.79, 3.44 |
| divider, never a field's edge | black at 12%; 1.32, 1.31 | white at 12%; 1.36, 1.41, 1.46 |
| danger | fill `oklch(0.66 0.19 27)`, on it 5.20, alone 3.40; text `oklch(0.52 0.19 27)`; 6.08, 5.82 | fill and text `oklch(0.72 0.16 27)`; 7.20, 6.67, 6.05; on it 7.20 |
| warning | fill `oklch(0.88 0.17 95)`, on it 12.34, alone 1.43; text `oklch(0.52 0.11 70)`; 5.62, 5.38 | fill and text `oklch(0.86 0.14 95)`; 12.53, 11.60, 10.52; on it 12.53 |
| success | fill `oklch(0.66 0.17 150)`, on it 6.11, alone 2.89; text `oklch(0.5 0.13 150)`; 5.64, 5.40 | fill and text `oklch(0.74 0.15 150)`; 8.79, 8.14, 7.38; on it 8.79 |
| information | fill `oklch(0.78 0.13 215)`, on it 9.21, alone 1.92; text `oklch(0.52 0.11 235)`; 5.37, 5.14 | fill and text `oklch(0.8 0.11 215)`; 10.59, 9.81, 8.89; on it 10.59 |
