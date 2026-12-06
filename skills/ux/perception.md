# Perception

How a person takes in a screen before they think about it: which things the eye sees as
belonging together, how hard a button or link is to hit, and whether text can be read
at all. Get these wrong and a screen looks cluttered, a target is missed, or text is
skimmed or squinted at, however good the rest of the design. The rules come from
research on how people see and point, and from published guidance on text size and
spacing. Several are popularly called "laws" (Fitts's law); they are measured
tendencies, each with its limit, not laws.

## Grouping and layout

From Gestalt psychology (Wertheimer 1923, and later work):

- **UX-V01** [finding] Things close together are seen as related (proximity): space
  between groups larger than space within them. Spacing is the cheapest grouping there
  is.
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

## Pointing

- **UX-V06** [finding] The time to hit a target grows with its distance and shrinks with
  its size (Fitts 1954): make frequent and primary targets
  large, and put them near where the pointer or thumb already is. The edges and corners
  of a screen are easy targets for a mouse, hard ones for a thumb.

## Reading text

- **UX-V07** [rule of thumb] On the web, a block of running text — what holds more than
  one sentence, read line after line, in a table cell too — keeps its lines to about 80
  characters (40 in CJK) at the widest layout; its line spacing to at least 1.5; and is
  not justified where its script puts spaces between words: long or tight lines lose the
  reader's place, and justified text opens uneven gaps. The values are WCAG 1.4.8's
  (level AAA; technique C21), which asks only that a person can get them: missing one is
  no conformance failure. Checked on the rendered text, never estimated from a width or
  by eye off a screenshot: the characters on its longest line, counted at 3840 px wide,
  and unwrapped where a line there holds more characters than at 3600 px; the line
  pitch, two lines' tops apart (a one-line block narrowed until it wraps), over the
  computed `font-size`; the computed `text-align`, where the script spaces its words
  (`justify` a finding; other scripts have none to check). A block inside a
  `<foreignObject>`, or under a CSS `zoom`, `scale`, `rotate`, `perspective`,
  `offset-path`, or a `transform` whose matrix is not a pure translation, on it or on an
  element above it: its line spacing is **not checked**; its line length is **not
  checked** either, unless each of these is a `zoom`, or a `scale` or `transform` that
  scales evenly and at most moves. In a vertical `writing-mode`, whose lines are
  columns, both are **not checked**. Either way the block is named, and its `text-align`
  is still checked as above. A `max-width` in `ch` is a way to hold the length, not
  evidence of it. A finding in any of the three decides the outcome; failing that, what
  was checked decides it, naming what was not; with none checked, **not checked**.
  Native screens are outside it: an audit of them only, or no running text on the walked
  web screens, **does not apply**. A person's own spacing is UX-A13.
- **UX-V08** [rule of thumb] Text a person is meant to read — a chart's labels, a
  caption and a legal line included — is set no smaller than the platform's published
  minimum. Apple's: 11 pt on iOS and iPadOS, 10 pt on macOS, 12 pt on visionOS and
  watchOS, 23 pt on tvOS (Apple HIG, *Typography*). Microsoft's, for Windows: 12
  effective pixels, 14 for semibold text (*Typography in Windows*). The web has no
  published minimum: WCAG sets none, only that text resizes (UX-A11). This guide's own
  floor there is 12 px, under which Chrome's Lighthouse called text "often difficult to
  read on mobile devices" (stricter than its 60%-of-text test). Chrome withdrew the
  audit, no longer a search signal and costly to run, still calling small fonts "a
  legibility issue". Checked on the size as drawn, never passed on a size read from code
  or CSS alone; one there below the floor is a finding where nothing in the code scales
  it up, else **not checked**. On the web, at 100% zoom and the default text size: the
  computed `font-size` times the scale it is drawn at, so a turned label keeps its size.
  For SVG text, √(c² + d²) of its `getScreenCTM()`, which holds every transform on and
  above it, and a CSS `zoom` too in Chromium and WebKit; in Firefox, times its
  `currentCSSZoom` (as probed in Chromium 159, WebKit 27.2 and Firefox 159). For other
  text, the scales on it and on each element above it multiplied, a `scale` value's
  magnitude and √(c² + d²) of a `transform`, times its `currentCSSZoom`; an inline box's
  are not drawn, and skipped. A scale uneven across its axes or a skew, a 3D transform,
  a `rotate` off the z axis or `perspective` on that path, text inside a
  `<foreignObject>` or in a top-layer element (a modal dialog, an open popover) under a
  scaled ancestor, or a scale that cannot be read: **not checked**. A page whose
  viewport `<meta>` sets neither `width=device-width` nor `initial-scale=1`, which a
  phone draws shrunk, is a finding for the whole page unless the design record says the
  product is used only on desktop. Natively: the size, in the platform's unit, at the
  default text size. Text that cannot be read as drawn, such as on a `<canvas>`, is
  judged from its code as above. A finding anywhere decides the outcome. Failing that,
  the text checked decides it, and any text not checked is named, with its screen; with
  no text checked, **not checked**. Any other platform that publishes no minimum: **does
  not apply**, naming it. Above the floor, sizes and type are the project's.
