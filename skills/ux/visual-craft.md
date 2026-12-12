# Visual craft

How a finished screen is put together: what it shows, what leads, and the small details
that make it look made on purpose. None of these decides whether an interface works, and
none outranks a rule in another topic. Each was judged from a before-and-after demo, the
same screen with and without it, before it went in (`sources.md` beside this file). What
differs from one product to the next — palette, typefaces, radii, shadows, how much
decoration — is not here: it is the project's, in its design record.

An effect is decoration: it never carries content on its own (UX-A17, UX-A10), works
without a pointer (UX-A01), can be paused where it starts by itself and runs past five
seconds (UX-A29), and stops under reduced motion (UX-V11, UX-A32); while it runs, text
stays readable (UX-A08, UX-V07, UX-V08) and nothing flashes (UX-A30). This is not a rule
of its own: a failure is filed under the rule it breaks. Which effects a product uses,
and where, its design record says (`theme-setup.md` beside this file, UX-T11).

## What the screen shows

- **UX-K01** [rule of thumb] A page that presents a product shows the product: a real
  screen, real output, real numbers. No chart, dashboard or figure drawn from made-up or
  missing data as decoration: people look at pictures that carry content and pass over
  decorative ones (Nielsen, *Photos as Web Content*, 2010, from eye tracking, on
  photographs; applying it to a made-up chart is this guide's reading). Where nothing
  real exists yet, an illustration that is plainly one. Checked by eye, and in the code,
  the data behind each chart or figure shown.
- **UX-K02** [rule of thumb] A badge, pill or tag tells the person something they can use
  — a status, a count, a plan, a date — and is true: no "New", "AI-powered" or sparkle on
  what is neither. Every extra item competes with the ones that matter (UX-C02, from
  Nielsen's heuristic 8; its use for badges is this guide's own practice, from a demo,
  2026-12-09). Checked by eye: for each badge, what a person loses with it gone.
  "Nothing" is a finding.
- **UX-K03** [rule of thumb] No label repeats what sits beside it: an eyebrow "Features"
  over the heading "Features", a caption restating its chart's title, a card's title
  repeated inside the card. Anthropic's *frontend-design* skill lists unneeded labels
  above content among a generated page's commonest tells. A field's label is UX-F01's and
  stays; a name only a screen reader needs is hidden from view, not removed (UX-A18).
  Checked by eye, then in the accessibility tree, that nothing lost its name.
- **UX-K04** [rule of thumb] Italic and bold are tools for emphasis, each used as little
  as possible and never both at once (Butterick, *Practical Typography*); by this guide's
  own practice they also mark a title or a term. One word of a headline set in italic,
  bold or another colour for looks alone is a finding: *frontend-design* names it a tell
  of a generated page. Checked by eye, and on the computed `font-style` and `font-weight`
  inside headings.
- **UX-K05** [rule of thumb] The headline of a page that introduces something says what
  it is or does, in plain words a person could repeat — "Send invoices and get paid on
  time", not "Supercharge your workflow": specific, not broad or generic, no puns (NN/g,
  Loranger and Nielsen, *Microcontent*, 2017). That a heading describes its section is
  UX-A22's; this is the practice beyond it. Checked by eye: cover the rest of the page
  and ask what the product is.

## What leads

- **UX-K06** [rule of thumb] A page that introduces a product, a section or a task opens
  with one heading, plainly the largest text on it, and a line saying what it is for
  (NN/g, Nielsen, *113 Design Guidelines for Homepage Usability*, 2001: a tag line that
  says what the site does, and a clear starting point). The size is this guide's own
  practice, from a demo (2026-12-09). Inside an app, a screen's title takes its size from
  the record's type scale: no hero on a settings page. Checked on the computed
  `font-size`, and by eye.
- **UX-K07** [rule of thumb] Icons share one size, level of detail, stroke weight and
  perspective, their weight matching the text beside them (Apple HIG, *Icons* and *SF
  Symbols*); a fill variant marks a selection (*SF Symbols*) and is a state, not a second
  style. One set, all outline or all filled, is this guide's own practice. Checked by eye
  for style, and on the computed `stroke-width` times the scale each icon is drawn at.

## Details

- **UX-K08** [rule of thumb] A rounded box set close inside another keeps the corners
  concentric: inner radius = outer radius − the gap between them (padding, and border),
  zero where that is negative, never more than the outer; then the nearest step of the
  record's radius scale. Where the gap is so large the two curves are never seen
  together, it does not apply. It is the rule CSS applies to a border's own inner edge
  (CSS Backgrounds 3, §4.2), taken by analogy; Vercel's *Web Interface Guidelines* ask
  for concentric nested radii without the formula. Checked on the computed
  `border-radius`, `padding` and `border-width` of both boxes.
- **UX-K09** [rule of thumb] A heading set large takes a tighter line height than body
  text: about 1.0 to 1.25 at display sizes, looser as the size falls, as in GOV.UK's type
  scale (80 px on 80, 48 on 50, 24 on 30). Headings and other short display text only:
  running text keeps UX-V07's 1.5. The value is unitless and the box has no fixed height,
  so a wrapped heading survives a person's own spacing (UX-A13) and 200% zoom (UX-A11).
  Letter spacing follows the same logic: text set in capitals takes 0.05em to 0.12em
  extra, more at small sizes; a large lowercase heading takes a little less; running
  text in lowercase takes none (Butterick, *Letterspacing*). About 0.1em and −0.025em
  are this guide's, from a demo (2026-12-10). In `em`, so it scales with the text.
  Checked on the computed `line-height` over `font-size` and the computed
  `letter-spacing`, and on a heading forced to three lines, with accents and descenders,
  for collisions.
- **UX-K10** [rule of thumb] A heading or other short block — a caption, a quotation —
  takes `text-wrap: balance`, so its last line does not hold one word. Browsers balance
  only a few lines (six in Chromium, ten in Firefox: MDN, `text-wrap`); a longer block
  wraps as before (this guide's reading), so nothing may depend on it. Not for running
  text. Checked on the computed `text-wrap`, and by narrowing the window and watching the
  heading's last line.
- **UX-K11** [rule of thumb] Where the measured centre looks wrong, centre by eye: a play
  triangle in a circle, an asymmetric icon, text beside an icon. Move it a pixel or two,
  or pad the asset, until it looks centred (Apple HIG, *Icons*; Vercel). The offset is a
  named value or carries a comment saying why, so the next change does not "correct" it;
  more than a few pixels is a layout problem, not an optical one. Checked by eye, on a
  screenshot at 100% and enlarged, not by measured position, which is what misleads.
- **UX-K12** [rule of thumb] A row that scrolls sideways shows that it does: the last
  visible item is cut off at the edge, at full contrast, and a button scrolls it for a
  person who does not swipe (NN/g, Flaherty, *The Illusion of Completeness*, 2016). No
  fade or mask over the edge, which lowers the contrast of the text under it (UX-A08;
  declined after a demo, 2026-12-09). Items snap into place, with `proximity`, or
  `mandatory` only where no item is wider than the row, which would put part of it out of
  reach (MDN, scroll snap). The button has a name (UX-A18) and a 24 px target (UX-A26)
  and at the end is marked `aria-disabled`, not `disabled`, which would drop it from the
  Tab order (UX-S13); the row is reachable and scrolls from the keyboard (UX-A01).
  Nothing a person must see sits only in the part scrolled off. At 320 px such a row
  scrolls sideways, which UX-A12 allows here: each item fits the width, nothing essential
  is off-screen, and the button scrolls it (owner, 2026-12-09; Understanding 1.4.10, on
  carousels, and technique G225: each panel fits 320 px). Checked wherever it scrolls, at
  320 px and wide: an item cut at the edge; no `mask` or gradient over the row; Tab
  reaches the row and its buttons.
- **UX-K13** [rule of thumb] A product photograph on a white ground, placed on a light
  tinted surface, takes `mix-blend-mode: multiply`, so its white takes the surface's
  colour (MDN, `<blend-mode>`). Light surfaces only: on a dark one it darkens the whole
  image, so in a dark theme turn it off and give the image a light plate, or use a
  cut-out. It also tints the product wherever the surface is not near white: where the
  product's colour matters (clothing, paint), use a cut-out. Checked by eye in each
  theme, and on the computed `mix-blend-mode` under the dark one.
- **UX-K14** [rule of thumb] A small, fixed set of like items in a grid — features,
  plans, summary figures — leaves no lopsided last row: the last row's items fill the
  width, the count per row is chosen so the rows come out even, or the items stack one
  per row. A list whose length changes, such as products or search results, is outside
  it: its cells stay equal and its last row may be short. This is this guide's own
  practice, from a demo (2026-12-09). For the technique: flex items that may grow fill
  the last row; grid items do not (MDN, flex wrapping). Checked by eye at each
  breakpoint, and on the widths of the last row's items.
