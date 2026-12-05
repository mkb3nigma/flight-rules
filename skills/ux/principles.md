# Basic principles

The long-established findings behind most interface advice, each with its limit. Several
are popularly called "laws"; few are laws. The kind tells you how far to trust one: a
`[finding]` was measured, a `[rule of thumb]` is practice. For what to build first: a
few features usually carry most of the use (the Pareto principle, a rough regularity),
so make those fast and obvious before polishing the rest — a note on priorities, not a
rule a finding cites.

## Choice

- **UX-P01** [finding] The time to choose grows with the number of options (Hick 1952,
  Hyman 1953): show fewer at once (UX-P22 says how to hold the rest back), and break a
  hard decision into steps. The limit: it holds for picking among similar, unfamiliar
  options, not for scanning a familiar or ordered list — a long alphabetical list of
  countries is fine.
- **UX-P02** [rule of thumb] Each screen has one purpose and one primary action, made
  visibly the most prominent; secondary actions look secondary. With two that look
  primary, the person has to stop and work out which one moves them on. What the task
  does not need is left off the screen, or held back as UX-P22 says: every extra item
  competes with the ones that matter (Nielsen's heuristic 8). It is about content, not a
  sparse or flat look (the heuristic's own caveat): what the task needs stays.
- **UX-P03** [finding] The item that differs is the one noticed (the isolation, or Von
  Restorff, effect, 1933): use emphasis for the one thing that matters on a screen.
  Emphasise everything and nothing stands out.
- **UX-P04** [rule of thumb] Where the person may not know which option to pick, recommend
  one and say why.
- **UX-P05** [rule of thumb] Complexity that cannot be removed is carried by the system,
  not handed to the person — compute it, default it, infer it (Tesler's law of
  conservation of complexity).
- **UX-P22** [rule of thumb] Show first the few options most people need, and the rest on
  request (progressive disclosure, Nielsen 2006). The way to the rest is a labelled
  button or link in plain view, not a gesture, which has to be recalled (Budiu 2024).
  Keep to the first screen and one level behind it; past that, usability typically drops,
  and the design needs simplifying. What comes first is decided from use or from the
  task. The steps of a form or wizard (UX-F24) are stages, not levels. This guide's own
  practice: a required field may wait for its step, never behind a "more options"
  control.

## Familiarity

- **UX-P06** [rule of thumb] People spend most of their time on other products, and expect
  yours to work the same way (Jakob's law, Nielsen 2000): a logo that links home, a
  search box with a magnifying glass, a cart top right, standard form controls. Depart
  from a convention only for a reason worth the relearning.
- **UX-P21** [rule of thumb] The browser's Back returns to the view the person took to be
  the previous one: it closes an overlay that looked like a page, undoes a filter or
  sort, goes back one step; expanding truncated text is not a new view (Nielsen Norman
  Group, *User Control and Freedom*; Baymard, where 59% of e-commerce sites benchmarked
  got at least one such expectation wrong, measured on shops). This guide's own
  practice: a view worth returning to or sending to someone — a record, a tab, a
  filtered or sorted list, a page of results — has its own URL, and a reload or a pasted
  link restores it. State held only in memory is where this breaks.
- **UX-P07** [rule of thumb] Within the product, the same thing looks and behaves the same
  everywhere: the project's design record decides how. Where it differs, a person
  carries what they learned on one screen to another and is wrong.
- **UX-P20** [rule of thumb] What a person reads is in their terms, not the system's: a
  label, not an enum or column name (`PENDING_REVIEW`); a name, not an ID; dates, times
  and numbers in the person's format, not ISO strings or raw `true` and `false`
  (Nielsen's heuristic 2, *match between the system and the real world*).
- **UX-P23** [rule of thumb] The main task works without a tour, tutorial or manual.
  People start using an interface at once and skip the instructions (the paradox of the
  active user: Carroll and Rosson 1987, via Nielsen 1998, the chapter not read), and a
  tutorial interrupts them and is soon forgotten. Help sits where it is needed, in
  context, easy to dismiss and to call back (Laubheimer 2023), so a tour is never the
  only way to learn a step: a step that only the tour explains is a finding.

## Grouping and layout

From Gestalt psychology (Wertheimer 1923, and later work):

- **UX-P08** [finding] Things close together are seen as related (proximity): space
  between groups larger than space within them. Spacing is the cheapest grouping there
  is.
- **UX-P09** [finding] Things that look alike are taken to work alike (similarity): give
  things that behave the same the same look, and things that behave differently a
  different one. A link styled like a heading is a finding.
- **UX-P10** [finding] A shared background or border binds what is inside it into a group
  (common region, Palmer 1992).
- **UX-P11** [finding] Things joined by a line or connector are seen as one group, often
  overriding closeness or likeness (uniform connectedness, Palmer and Rock 1994):
  steps in a progress bar, a label linked to its value.
- **UX-P12** [finding] People read a layout in the simplest shape it can have
  (Prägnanz): aligned edges, a few consistent sizes and a clear grid read as order;
  near-misses — 13 px here, 15 px there — read as mistakes.

## Pointing

- **UX-P13** [finding] The time to hit a target grows with its distance and shrinks with
  its size (Fitts 1954): make frequent and primary targets
  large, and put them near where the pointer or thumb already is. The edges and corners
  of a screen are easy targets for a mouse, hard ones for a thumb.

## Memory and attention

- **UX-P15** [finding] Working memory holds a few chunks at once — about three to five
  for young adults (Cowan 2001), revising the "seven, plus or minus two" often quoted
  from Miller 1956. Group long numbers and lists into chunks. Never use this number to
  size a menu.
- **UX-P24** [rule of thumb] Show, rather than make people remember (recognition over
  recall, Nielsen's heuristic 6): what the person chose or saw on one screen is shown
  when they need it on the next (in a form, UX-F09), and recent items, recent searches
  and suggestions are offered where they would otherwise recall and retype. Recognising
  is easier than recalling because the screen supplies the cues (Budiu 2024). Not for a
  secret: signing in is UX-F13's.
- **UX-P16** [rule of thumb] People remember the first and last items of a sequence best
  (the serial position effect): put the most important navigation items first and
  last. Applying it to menus is an extrapolation from list recall; treat it as a
  tiebreaker.

## Reading text

- **UX-P25** [rule of thumb] On the web, a block of running text — what holds more than
  one sentence, read line after line, in a table cell too — keeps its lines to about 80
  characters (40 in CJK) at the widest layout; its line spacing to at least 1.5; and is
  not justified where its script puts spaces between words: long or tight lines lose the
  reader's place, and justified text opens uneven gaps. The values are WCAG 1.4.8's
  (level AAA; technique C21), which asks only that a person can get them: missing one is
  no conformance failure. Checked on the rendered text, never estimated from a width or
  by eye off a screenshot: the characters on its longest line, counted at the widest
  layout, a block whose width grows with the window (a percentage or a grid fraction
  too) counted unwrapped; the line pitch, two lines' tops apart, over the computed
  `font-size`; the computed `text-align` (`justify` a finding where the script spaces
  its words). A `max-width` in `ch` holds it; it is not evidence. Else **not checked**.
  A native screen: **does not apply**. A person's own spacing is UX-A13.
- **UX-P26** [rule of thumb] Text a person is meant to read — a chart's labels, a
  caption and a legal line included — is set no smaller than the platform's published
  minimum. Apple's: 11 pt on iOS and iPadOS, 10 pt on macOS, 12 pt on visionOS and
  watchOS, 23 pt on tvOS (Apple HIG, *Typography*). The web has no published minimum:
  WCAG sets none, only that text resizes (UX-A11). This guide's own floor there is 12
  px, under which Chrome's Lighthouse called text "often difficult to read on mobile
  devices" (stricter than its 60%-of-text test). Chrome withdrew the audit, no longer a
  search signal and costly to run, still calling small fonts "a legibility issue".
  Checked on the size as drawn, and never passed on a size read from code or CSS alone;
  a size below the floor there is a finding, as only a scale up could save it. On the
  web, at 100% zoom and the default text size: the computed `font-size` times the scale
  it is drawn at, for SVG text the vertical factor of its `getScreenCTM()`, which holds
  every transform above it, for other text its transforms. A page whose viewport
  `<meta>` sets neither `width=device-width` nor `initial-scale=1`, which a phone draws
  shrunk, is a finding for the whole page unless the design record says the product is
  used only on desktop. Natively: the point size at the default text size. What cannot
  be read as drawn, such as text on a `<canvas>`, is **not checked**, listed so where
  the rest passes. Any other platform that publishes no minimum: **does not apply**,
  naming it. Above the floor, sizes and type are the project's.

## Judging your own work

- **UX-P18** [finding] An attractive interface is judged easier to use than it is (the
  aesthetic-usability effect, Kurosu and Kashimura 1995): when a design looks good, check
  it against these rules anyway — looking good is when problems are missed.
