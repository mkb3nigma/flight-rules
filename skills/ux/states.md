# States and feedback

An interface built for the happy path shows nothing useful the moment data is slow,
empty, partial or wrong. Every screen, list and action is designed in each state it can
be in, not only the one with data.

Response-time sources: Nielsen Norman Group, *Response Times: The 3 Important Limits*
(after Miller 1968 and Card et al. 1991),
https://www.nngroup.com/articles/response-times-3-important-limits/ ; for the web,
the Core Web Vitals responsiveness threshold,
https://web.dev/articles/defining-core-web-vitals-thresholds

## Every state, drawn

- **UX-S01** [rule of thumb] Each screen or component that shows data is designed in five
  states: empty, loading, partial (some data, or some failed), error, and success. A
  review lists any state that was not built. Each is also built and checked with
  worst-case content, entered where the real data enters (the fixture, the mock, the API
  stub), never typed into the page. Each value is plausible, never nonsense such as one
  letter repeated; a long one is at the real limit where one exists (the schema's, the
  column's, the API's), else long but believable. The longest and largest: a long name,
  an unbroken email or URL, many more rows than fit, translated text where the interface
  is translated. The shortest and oddest: a one-letter name, a count of exactly 1, a
  missing optional value. Text wraps, or truncates with the full value reachable; a short
  value keeps the layout; a long list pages, loads in parts or filters; a count reads
  right for its number ("1 member", not "1 members"); a missing value is left out or its
  space kept on purpose, with no placeholder dash or gap left by accident. Built only
  against short sample data, as an assistant's first version usually is, none of this
  shows.
- **UX-S02** [rule of thumb] An empty state says what will appear there and how to make the
  first one — a button to create it, or a line on how it fills — not a blank area or a
  bare "No data".
- **UX-S03** [rule of thumb] An empty result from a search or filter says so in words,
  shows what was searched for, and offers a way out: clear the filter, check the
  spelling, broaden the search.
- **UX-S04** [rule of thumb] An error state says what failed, in the person's terms, and
  what they can do: retry, go back, or contact someone. A stack trace, an error code
  alone, or "Something went wrong" alone is a finding.
- **UX-S05** [rule of thumb] A partial failure is shown as partial: the items that loaded
  are shown, and the ones that did not are marked, with a retry for those alone.
- **UX-S06** [rule of thumb] Loading keeps the layout's shape — a skeleton or a reserved
  area — so content does not jump when it arrives. Nothing is inserted above what the
  person is reading or about to press: a late banner, or an image, video or embed that
  does not declare its size — `width` and `height`, or `aspect-ratio` (web.dev,
  *Optimize Cumulative Layout Shift*).

## How fast, and what to show while waiting

- **UX-S08** [finding] A response within about 0.1 second feels instant and needs no
  feedback beyond the result. Up to about 1 second, the person's flow of thought
  holds; past 1 second, show that work is happening — a busy indicator on the control
  or the area.
- **UX-S09** [finding] Past about 10 seconds, attention is lost: show progress — a
  percent-done bar where the work can be measured, or what is being done now where it
  cannot — and a way to cancel.
- **UX-S10** [rule of thumb] On the web, Google's Core Web Vitals count an interaction's
  next paint within 200 ms as good responsiveness, and over 500 ms as poor (Interaction
  to Next Paint, at the 75th percentile of real visits). Google's threshold, not a
  standard: a page over it is slow, not non-conforming.
- **UX-S20** [rule of thumb] On the web, the main content appears quickly: Core Web
  Vitals count a Largest Contentful Paint — the largest image, text block or video in
  the viewport, drawn — within 2.5 s of the navigation as good, and over 4 s as poor, at
  the 75th percentile of real visits (web.dev, *Largest Contentful Paint* and *Defining
  the Core Web Vitals thresholds*). It has one outcome, from the first of these that
  applies. Auditing what is deployed, where real visits to the page can be read: their
  75th percentile decides it. Building, or with no real-visit figure to read: a lab run
  of the production build under a named throttled profile decides it, reported with the
  profile: Lighthouse's default mobile settings, or its desktop settings where the
  design record says the product is used only on desktop. Either way, within 2.5 s is no
  finding and over it a finding. A run under any other profile, without throttling or on
  a development server, or none, is **not checked**: real visits measure the code
  already deployed, never the change being built. A view change with no page load has no
  Largest Contentful Paint: UX-S08 and UX-S09 govern it. Google's threshold, not a
  standard.
- **UX-S11** [rule of thumb] Show a busy indicator only after a short delay (a few hundred
  milliseconds), so fast responses do not flicker.

## Never leave the person unsure

- **UX-S12** [rule of thumb] Every action is acknowledged where the person is looking: a
  pressed state on the button, then the result or a message beside it. A save that
  succeeds silently is a finding.
- **UX-S13** [rule of thumb] A button that starts work shows it is busy and ignores a
  second press until the work ends, so nothing is submitted twice. Either way does it:
  `aria-disabled="true"`, with the press ignored in code, keeps the button in the Tab
  order so the person can still find it; `disabled` blocks the press by itself but takes
  the button out of the Tab order (Authoring Practices, keyboard interface; MDN,
  `aria-disabled`).
- **UX-S14** [rule of thumb] Success says what happened in specific terms — "Invoice 104
  sent to ana@example.com" — and, where it matters, what happens next.
- **UX-S15** [rule of thumb] An optimistic update (showing the result before the server
  confirms) is used only where a failure can still be shown and the change undone; on
  failure the interface rolls back and says so.
- **UX-S16** [rule of thumb] A message that matters is not shown only in a toast that
  vanishes: an error stays until dismissed or fixed; a toast suits only a confirmation
  the person can also see elsewhere.
- **UX-S17** [rule of thumb] Work in progress survives a reload or a lost connection where
  the platform allows — a draft saved as it goes — and the interface says when it is
  offline.

## Ending well

- **UX-S18** [rule of thumb] A flow ends on a clear completion: what was done, and what
  happens next. People judge an experience largely by its most intense moment and its
  end (Kahneman's peak-end rule, measured on experiences of pain and discomfort; applied
  to interface flows by extrapolation); an end that is a blank page or an unexplained
  redirect costs more than its size suggests.
- **UX-S19** [finding] An interrupted task is shown so it can be resumed — "You have an
  unfinished order" — because people tend to return to interrupted work (the Ovsiankina
  effect). It is not used to nag: the claimed memory advantage for unfinished tasks
  (the Zeigarnik effect) did not hold up in a 2025 meta-analysis (Ghibellini and Meier,
  *Humanities and Social Sciences Communications* 12).
