# Perception

How a person takes in a screen before they think about it: which things the eye sees as
belonging together, how hard a button or link is to hit, whether text can be read at
all, and whether motion helps them follow a change. Get these wrong and a screen looks
cluttered, a target is missed, or text is skimmed or squinted at, however good the rest
of the design. The rules come from research on how people see and point, and from
published guidance on text, layout and motion. Several are popularly called "laws"
(Fitts's law); they are measured tendencies, each with its limit, not laws.

## Grouping and layout

From Gestalt psychology (Wertheimer 1923, and later work):

- **UX-V01** [finding] Things close together are seen as related (proximity): space
  between groups larger than space within them. Spacing is the cheapest grouping there
  is. A heading sits closer to what it introduces than to what came before it.
- **UX-V02** [finding] Things that look alike are taken to work alike (similarity): give
  things that behave the same the same look, and things that behave differently a
  different one. A link styled like a heading is a finding.
- **UX-V03** [finding] A shared background or border binds what is inside it into a group
  (common region, Palmer 1992).
- **UX-V04** [finding] Things joined by a line or connector are seen as one group, often
  overriding closeness or likeness (uniform connectedness, Palmer and Rock 1994):
  steps in a progress bar, a label linked to its value.
- **UX-V05** [finding] People read a layout in the simplest shape it can have
  (Prägnanz): aligned edges, a few consistent sizes and a clear grid read as order;
  near-misses — 13 px here, 15 px there — read as mistakes.

## Fitting a phone's screen

- **UX-V10** [rule of thumb] On a phone, nothing essential sits under the browser's
  toolbar or the on-screen keyboard. `vh` is the toolbar-hidden height, so a `100vh`
  layout's bottom is hidden while the toolbar shows (MDN, `<length>`; web.dev, *The
  large, small, and dynamic viewports*). Where something essential sits there: a page
  that scrolls takes `min-height: 100svh`, the height with the toolbar shown; a shell
  fixed to the screen, scrolling inside, `height: 100dvh`, which resizes content as the
  toolbar moves, so never on a page that scrolls (MDN). No fixed height on a page: zoomed
  text spills over what follows, or `overflow: hidden` cuts it off (UX-A11, UX-A12). A
  control pinned to the bottom pads by `env(safe-area-inset-bottom)` (MDN, `env()`). The
  keyboard by default resizes only the visual viewport, and can cover that control;
  `interactive-widget=resizes-content` in the viewport `<meta>` adapts the layout (MDN),
  in Chrome for Android 108+, Firefox for Android 133+ and Safari 27.3+, a beta on
  2026-12-09: released Safari ignores it (MDN's compat data). A finding in the code: a
  full-height `vh` block with something essential at its bottom; a pinned control with no
  safe-area padding, or one that must stay above the keyboard with nothing to keep it
  there. Checked too on a phone or simulator of each engine the product supports, toolbar
  shown and keyboard open, never on the tag alone: emulation draws no toolbar.

## Pointing

- **UX-V06** [finding] The time to hit a target grows with its distance and shrinks with
  its size (Fitts 1954): make frequent and primary targets
  large, and put them near where the pointer or thumb already is. The edges and corners
  of a screen are easy targets for a mouse, hard ones for a thumb.

## Reading text

- **UX-V07** [rule of thumb] On the web, running text — more than one sentence, read line
  after line, in a table cell too — keeps lines to about 80 characters (40 in CJK) at the
  widest layout and line spacing to at least 1.5, and is not justified where its script
  spaces its words: long or tight lines lose the reader's place; justified text opens
  uneven gaps. The values are WCAG 1.4.8's (level AAA; technique C21), which asks only
  that a person can get them: missing one is no conformance failure. Checked on the
  rendered text, never from a width or by eye off a screenshot: the characters on the
  longest line at 3840 px wide, unwrapped where a line there holds more than at 3600 px;
  the line pitch, two lines' tops apart (a one-line block narrowed until it wraps), over
  the computed `font-size`; the computed `text-align` (`justify` a finding; a script that
  does not space its words has none to check). In a `<foreignObject>`, or under a CSS
  `zoom`, `scale`, `rotate`, `perspective`, `offset-path`, or a `transform` not a pure
  translation, on the block or above it: line spacing **not checked**, nor line length
  unless each is a `zoom`, or a `scale` or `transform` that scales evenly and at most
  moves. In a vertical `writing-mode`, whose lines are columns, both **not checked**.
  Either way the block is named, and `text-align` still checked. A `max-width` in `ch`
  holds the length; it is no evidence. A finding in any of the three decides the outcome;
  failing that, what was checked, naming what was not; none checked, **not checked**.
  Native screens are outside it: an audit of them only, or no running text on walked web
  screens, **does not apply**. A person's own spacing is UX-A13.
- **UX-V08** [rule of thumb] Text a person is meant to read — a chart's labels, a
  caption, a legal line included — is no smaller than the platform's published minimum:
  Apple's 11 pt on iOS and iPadOS, 10 pt on macOS, 12 pt on visionOS and watchOS, 23 pt
  on tvOS (Apple HIG, *Typography*); Microsoft's 12 effective pixels on Windows, 14 for
  semibold (*Typography in Windows*). The web has none (WCAG asks only that text resizes:
  UX-A11); this guide's floor there is 12 px, under which Chrome's Lighthouse called text
  "often difficult to read on mobile devices" (stricter than its 60%-of-text test);
  Chrome withdrew the audit, costly to run and no search signal, still calling small
  fonts "a legibility issue". Checked on the size as drawn, never passed on a size in
  code or CSS alone; one there below the floor is a finding where nothing in the code
  scales it up, else **not checked**. On the web, at 100% zoom and the default text size:
  the computed `font-size` times the scale it is drawn at, so a turned label keeps its
  size. SVG text: √(c² + d²) of its `getScreenCTM()`, which holds every transform on and
  above it, and a CSS `zoom` in Chromium and WebKit; in Firefox, times its
  `currentCSSZoom` (probed in Chromium 159, WebKit 27.2, Firefox 159). Other text: the
  scales on it and each element above it multiplied — a `scale` value's magnitude, √(c² +
  d²) of a `transform` — times its `currentCSSZoom`, skipping an inline box's, which are
  not drawn. A scale uneven across its axes or a skew, a 3D transform, a `rotate` off the
  z axis or `perspective` on that path, text in a `<foreignObject>` or a top-layer
  element (a modal dialog, an open popover) under a scaled ancestor, or a scale that
  cannot be read: **not checked**. A viewport `<meta>` setting neither
  `width=device-width` nor `initial-scale=1`, which a phone draws shrunk, is a finding
  for the whole page unless the design record says the product is desktop-only. Natively:
  the size in the platform's unit at the default text size. Text that cannot be read as
  drawn, as on a `<canvas>`, is judged from its code as above. A finding anywhere decides
  the outcome; failing that, the text checked, naming any not checked with its screen;
  none checked, **not checked**. Any other platform with no published minimum: **does not
  apply**, naming it. Above the floor, sizes and type are the project's.
- **UX-V09** [rule of thumb] Quantities compared down a table's column — amounts, counts,
  durations — are right-aligned with their header, in tabular figures
  (`font-variant-numeric: tabular-nums`) and one unit and number of decimals, so place
  values line up (GOV.UK Design System, *Table*, and its stylesheet; MDN). Digits that
  name rather than count — an ID, a phone number, a postcode, a year — align as text.
  Checked on the rendered column: a font with no tabular figures ignores the property.
  Only the look changes: a screen reader reads them as before; headers stay UX-A21's.
- **UX-V12** [rule of thumb] Interface text — a label, a button, a heading, a menu item —
  is in sentence case: capitals only for the first word, proper names and abbreviations
  (ID, CSV, API, OK); no Title Case; no ALL CAPS, hard to read at length (GOV.UK style
  guide, *Capitalisation*; Microsoft Writing Style Guide, *Capitalization*). A word or
  two in capitals as a design element — an overline, a tag — is fine: this guide's
  reading of Microsoft, which bars uppercase in text, noting that use, and of GOV.UK,
  which warns of block capitals in bulk. Checked as drawn, `text-transform` included.
- **UX-V14** [rule of thumb] A word narrower than the page's text width at that size —
  its content width at 320 px or at 200% — is never split between two letters, however
  narrow its own box: a break after a hyphen, a soft hyphen, `/` or `?` already in the
  text is not a split, and the hyphen `hyphens: auto` inserts is allowed only on the
  element holding long words that cannot fit, with `lang` set (MDN). A string too long
  for any line — a URL, an email address, an identifier — breaks inside its box, and
  nothing scrolls the page sideways at 320 px or at 200% (UX-A11, UX-A12). Checked in the
  browser at 320 px and 200%, in each engine the product supports, with a URL and with a
  long string that has no break point at all (letters, digits and `_` only, as a hash or
  a `snake_case_identifier`; a UUID or a hyphenated slug wraps at its hyphens and hides
  the failure): no page-level sideways scroll; no word narrower than the page's text
  width split between two letters; every word fully visible — not past the viewport's
  edge, not clipped by an ancestor's `overflow: hidden` or `clip`, not drawn beyond the
  block that holds it (its cell, card or paragraph), a value truncated with the full
  value reachable (UX-S01), and a table, code block or row that UX-A12 or UX-K12 lets
  scroll in its own box, excepted. A hint, a starting point the check confirms:
  `overflow-wrap: anywhere` as a class on the element that holds only the long string;
  never on every link or on a box of ordinary text, where it splits a short URL or a word
  that would fit when the box is crowded (measured 2026-12-09 in Chromium, Firefox and
  WebKit). Where the class does not help, look for a box that sizes to its content: a
  flex or grid item's automatic minimum at any level, a shrink-to-fit box, an auto-layout
  table. Never `word-break: break-all`, nor the deprecated `word-break: break-word` (MDN:
  the same effect as `overflow-wrap: anywhere`). A crowded row wraps or stacks rather
  than being squeezed.

## Motion

- **UX-V11** [rule of thumb] A transition — entering, leaving, moving, changing state —
  is as short as it can be without jarring, longer only for a larger move: a small one (a
  toggle, a menu, a tooltip) about 100–250 ms, simple feedback such as a toggle's about
  100 ms; a large one (a drawer, a panel, a sheet) up to about 350 ms; 400 ms only across
  a large screen. The ranges are this guide's, from a before-and-after demo (2026-12-08),
  within NN/g's 100–500 ms (*Executing UX Animations*: guidance, not a study; too long is
  far commoner than too short). None runs at a constant speed, which looks unnatural
  (NN/g): what enters eases out; what stays on screen throughout — moving, or changing in
  place as a switch does — eases in and out (IBM Carbon's standard easing); what leaves
  may ease in (NN/g). The more often used, the shorter and subtler (NN/g; Carbon);
  feedback stays, decoration goes first. One started again before it ends — a menu
  opened and closed quickly — turns back from where it is: a CSS transition does, a
  keyframe animation restarts from zero (Vercel, *Interruptible*; Kowalski). A popover
  or menu grows from the control that opened it, its `transform-origin` toward that
  control; a modal, tied to none, from the centre (Vercel, *Correct transform origin*;
  Kowalski). Loops — a spinner, an indeterminate progress bar, a skeleton's shimmer —
  are outside it. Checked on the computed duration, easing and `transform-origin` of
  `transition-*` and `animation-*`, keyframes included, or in the browser's animation
  tools, never by eye; and by triggering each twice in quick succession. Under reduced
  motion, UX-A32 decides, whatever the duration.
- **UX-V13** [rule of thumb] Where one icon replaces another in place — copy to a tick,
  play to pause — the old one fades out with a slight blur, about 2 px, as the new one
  fades in, so the eye reads one change, not two shapes (Emil Kowalski,
  *emil-design-eng*). It takes UX-V11's time for a small move; under reduced motion, a
  plain swap, as WCAG 2.2's 2025 errata no longer exclude blur from motion animation
  (UX-A32). The name or state changes with the icon (UX-A18, UX-A20). Checked on the
  computed `filter`, `opacity` and duration, reduced motion on, and in the accessibility
  tree.
