# Cognition

What a screen asks a person to think through: how many choices they face, what they
already expect from the other products they use, and what they must hold in memory to
finish a task — and why a design that looks good can hide these problems when you test
it. Get these wrong and people hesitate, pick the wrong thing, or give up, even on a
screen that is laid out well. The `[finding]` rules come from research on how people
decide, remember and pay attention; the `[rule of thumb]` ones are practice. Several are
popularly called "laws" (Hick's law, Jakob's law); none is a law, and each has its
limit. For what to build first: a few features usually carry most of the use (the Pareto
principle, a rough regularity), so make those fast and obvious before polishing the rest
— a note on priorities, not a rule a finding cites.

## Choice

- **UX-C01** [finding] The time to choose grows with the number of options (Hick 1952,
  Hyman 1953): show fewer at once (UX-C06 says how to hold the rest back), and break a
  hard decision into steps. The limit: it holds for picking among similar, unfamiliar
  options, not for scanning a familiar or ordered list — a long alphabetical list of
  countries is fine.
- **UX-C02** [rule of thumb] Each screen has one purpose and one primary action, made
  visibly the most prominent; secondary actions look secondary. With two that look
  primary, the person has to stop and work out which one moves them on. On a page that
  sells or signs up, that is one call to action (GOV.UK Design System, *Button*), which
  may repeat down a long page (this guide's own practice). What the task does not need is
  left off the screen, or held back as UX-C06 says: every extra item competes with the
  ones that matter (Nielsen's heuristic 8). It is about content, not a sparse or flat
  look (the heuristic's own caveat): what the task needs stays.
- **UX-C03** [finding] The item that differs is the one noticed (the isolation, or Von
  Restorff, effect, 1933): use emphasis for the one thing that matters on a screen.
  Emphasise everything and nothing stands out.
- **UX-C04** [rule of thumb] Where the person may not know which option to pick, recommend
  one and say why.
- **UX-C05** [rule of thumb] Complexity that cannot be removed is carried by the system,
  not handed to the person — compute it, default it, infer it (Tesler's law of
  conservation of complexity).
- **UX-C06** [rule of thumb] Show first the few options most people need, and the rest on
  request (progressive disclosure, Nielsen 2006). The way to the rest is a labelled
  button or link in plain view, not a gesture, which has to be recalled (Budiu 2024).
  Keep to the first screen and one level behind it; past that, usability typically drops,
  and the design needs simplifying. What comes first is decided from use or from the
  task. The steps of a form or wizard (UX-F24) are stages, not levels. This guide's own
  practice: a required field may wait for its step, never behind a "more options"
  control.

## Familiarity

- **UX-C07** [rule of thumb] People spend most of their time on other products, and expect
  yours to work the same way (Jakob's law, Nielsen 2000): a logo that links home, a
  search box with a magnifying glass, a cart top right, standard form controls. Depart
  from a convention only for a reason worth the relearning.
- **UX-C08** [rule of thumb] The browser's Back returns to the view the person took to be
  the previous one: it closes an overlay that looked like a page, undoes a filter or
  sort, goes back one step; expanding truncated text is not a new view (Nielsen Norman
  Group, *User Control and Freedom*; Baymard, where 59% of e-commerce sites benchmarked
  got at least one such expectation wrong, measured on shops). This guide's own
  practice: a view worth returning to or sending to someone — a record, a tab, a
  filtered or sorted list, a page of results — has its own URL, and a reload or a pasted
  link restores it. State held only in memory is where this breaks.
- **UX-C09** [rule of thumb] Within the product, the same thing looks and behaves the same
  everywhere: the project's design record decides how. Where it differs, a person
  carries what they learned on one screen to another and is wrong.
- **UX-C10** [rule of thumb] What a person reads is in their terms, not the system's: a
  label, not an enum or column name (`PENDING_REVIEW`); a name, not an ID; dates, times
  and numbers in the person's format, not ISO strings or raw `true` and `false`
  (Nielsen's heuristic 2, *match between the system and the real world*).
- **UX-C11** [rule of thumb] The main task works without a tour, tutorial or manual.
  People start using an interface at once and skip the instructions (the paradox of the
  active user: Carroll and Rosson 1987, via Nielsen 1998, the chapter not read), and a
  tutorial interrupts them and is soon forgotten. Help sits where it is needed, in
  context, easy to dismiss and to call back (Laubheimer 2023), so a tour is never the
  only way to learn a step: a step that only the tour explains is a finding.

## Memory and attention

- **UX-C12** [finding] Working memory holds a few chunks at once — about three to five
  for young adults (Cowan 2001), revising the "seven, plus or minus two" often quoted
  from Miller 1956. Group long numbers and lists into chunks. Never use this number to
  size a menu.
- **UX-C13** [rule of thumb] Show, rather than make people remember (recognition over
  recall, Nielsen's heuristic 6): what the person chose or saw on one screen is shown
  when they need it on the next (in a form, UX-F09), and recent items, recent searches
  and suggestions are offered where they would otherwise recall and retype. Recognising
  is easier than recalling because the screen supplies the cues (Budiu 2024). Not for a
  secret: signing in is UX-F13's.
- **UX-C14** [rule of thumb] People remember the first and last items of a sequence best
  (the serial position effect): put the most important navigation items first and
  last. Applying it to menus is an extrapolation from list recall; treat it as a
  tiebreaker.

## Judging your own work

- **UX-C15** [finding] An attractive interface is judged easier to use than it is (the
  aesthetic-usability effect, Kurosu and Kashimura 1995): when a design looks good, check
  it against these rules anyway — looking good is when problems are missed.
