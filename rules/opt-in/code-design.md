# Code Design

Opt-in: this applies only where a project names it. Reading a whole rules directory,
flight-rules' or a project's copy of it, does not opt in. To opt in, name it in the
project's `.flight-rules/conf` (or `.ai/flight-rules.conf`, where the conf has not moved
yet), beside any rule already named there:

```ini
OPT_IN_RULES=code-design
```

A second rule goes on the same line: `OPT_IN_RULES=communication-style-sbar code-design`.

The session-start hook then adds this file, from *Code design* on, to every session,
from the installed plugin, so nothing is copied. For an assistant without the hook, or a
hook hand-wired in `.flight-rules/hooks/`, copy the file into the project, and without
the hook point the rules entry point (CLAUDE.md, AGENTS.md, …) at it as a rule to follow:

```bash
mkdir -p .ai/rules/opt-in && cp <flight-rules>/rules/opt-in/code-design.md .ai/rules/opt-in/
```

`/code-design-check` checks a change, or a codebase, against these rules, with what a
breach of each looks like and where to look. It works whether or not the project has
opted in.

These rules rest on the word of flight-rules' author (2026-11-28; CD14 on, 2026-11-29),
not on cited events: the failures they name were met in projects whose history is not
public. Each rule says what goes wrong without it. CD4's meaning of "idempotent" is RFC
9110 §9.2.2's; CD13's limit is adapted from `mattpocock/skills` (`ATTRIBUTIONS.md`). Line
length and file size are not here: a linter counts them, and the project sets its
limits there.

## Code design

For code you write or change. `engineering-principles.md` takes priority; say which rule
here gave way to it. So existing code that breaks a rule is reported, not rewritten (§3,
§5); where new code could keep a rule only by changing existing code, ask first; with
nobody to ask, write it the existing way and report the rule it breaks. Nothing here
asks for an interface, a class, a module or a layer with one user (§2), and a test is
not a user. A function that does one unit of work is not one of those, wherever a rule
here asks for it: it stays beside its caller until a second user needs it elsewhere. A
rule about a failure, a repeat or a cleared field applies only where that can happen,
and a rule from CD6 on only where breaking it costs something you can name: to the next
change, its reader or the person using it. Where two rules here pull against each other,
ask the person; with nobody to ask, pick one and say in the report which you followed,
which gave way, and why.

- **CD1 One definition per fact.** A record's fields, a rule (what counts as a
  duplicate), a meaning ("today"), a limit or a list of allowed values is defined once;
  other places import it, extend it or are generated from it. Search before writing a
  second. It is one fact if changing one copy makes the other wrong; code that only
  looks alike is not. A hand-copied subset of a record's fields that is saved back ends
  up missing one, and each save through it clears that field. A copy that cannot import
  is kept, with a test that fails when the two differ; a copy that must stay frozen (an
  applied migration) is left as written.
- **CD2 A failure stops or degrades, decided.** A missing or unreadable setting that
  guards a safety check, a cap or a permission stops the program at start-up; it never
  reads as "off". Outside input is checked where it enters. An optional step (an
  advisory lookup, a notification) cannot fail or roll back the action it serves: its
  error is caught there and logged. Unsure which a step is: ask; with nobody to ask,
  write it to stop, and say so in the report: a guard read as off costs more than a
  lookup that fails. Otherwise a missing value switches a cap off in silence, or a
  failed lookup undoes the save.
- **CD3 Absent is not null.** In an update to part of a record, a field not sent is left
  alone, null clears it, a value sets it. Build the update from the fields that changed,
  not from a copy loaded earlier; add and remove list items, never write back the list
  you read, unless the write is a full replace, documented as one and refused when the
  record has changed since it was read (a version). Otherwise an edit clears a field its
  form never loaded, or deletes what someone added since.
- **CD4 Safe to run twice.** An operation that can be retried, submitted or delivered
  twice, run by two workers or resumed partway leaves the result of one run
  (idempotent). Name what makes the second run harmless: a unique constraint, a claim
  taken before the work, a key the receiver remembers. Check and count a cap in one
  step. Otherwise a retry sends the email twice, and two runs together pass the cap.
- **CD5 Old code meets new data.** Where a new release starts while the old one runs, a
  change to stored data keeps the old release working: add now; remove or rename in a
  later release, once nothing running reads the old form. Otherwise the old release
  fails on the missing column for the length of the deploy, and so does a rollback.

- **CD6 One job.** A function, class or module does one job, named without "and". A
  function is split where one part changes for a reason the rest does not share, never
  on length alone. Where a change would give a class or module a second job, ask how to
  redesign it (move a job to where it belongs, split it, fold it into another); with
  nobody to ask, write it the existing way and report it. One that already does several
  is left alone, unless the person asks for existing code to be checked. Otherwise
  changing how a result is stored means re-testing how it is worked out.
- **CD7 Deciding apart from the outside.** A business rule or a calculation is a
  function of plain values, called by the code that handles the request, query or
  screen. Otherwise the job that needs the same rule cannot call it and writes it again
  (CD1), and the rule can be tested only through a request.
- **CD8 One place per decision.** When a second place makes the same decision per kind
  (`if type == …`, a `switch`), move what differs per kind into one table or one
  implementation each. Separate decisions on the same kind may stay apart. Otherwise a
  new kind misses a branch and falls through its default, no error.
- **CD9 A subtype keeps its type's promises.** It accepts what its type accepts, returns
  what it promises, and has no method that refuses, or does nothing where its type
  promises an effect; if it cannot, it is not that type. A subtype made to do nothing in
  its type's place (a null object such as a `NullMailer`, a test's stand-in) is not a
  breach, nor is a method left abstract for a subtype to fill. Otherwise code passes
  with one implementation and fails with another.
- **CD10 Hold, do not inherit, to reuse.** To reuse behaviour, hold the object that has
  it and call it; inherit only where CD9 holds, or where a framework requires it. A
  subclass made for reuse takes on every later change to its parent, the defaults that
  are wrong for it included.
- **CD11 Take what you use.** Pass a function the values or the one operation it needs,
  not a large object it reads two fields of. Otherwise unrelated changes to that object
  reach every caller, and a test builds all of it. Never by hand-copying fields (CD1).
- **CD12 Ask, do not reach through.** Where callers repeat a chain through the objects
  behind the one they hold (`order.customer.address.city`), ask the one they hold
  (`order.shipping_city()`); plain data is read directly. Otherwise every caller breaks
  when one link changes.
- **CD13 Pass in the outside.** Code that uses the clock, the network, a database, the
  file system or randomness to decide something takes it as an argument, so a test can
  pass a stand-in; code at the edge whose whole job is that call does not. Such code
  takes the one operation it uses (CD11), which a test can pass with no interface; add
  an interface only where two real implementations vary across it. Otherwise the logic
  is tested only against the real thing, or not at all.
- **CD14 State has one owner.** A value that changes lives in the call that uses it, in
  an object the call holds, or in a store made for sharing (a database, a keyed cache, a
  pool); not in a value every instance or request shares (a module-level variable, a
  static or class field, a default argument). A constant, or a table filled at start-up
  and only read after, is not a value that changes. A function alters a value its caller
  still holds only where that is its named job. Otherwise one request's data turns up in
  another's reply, and a test passes alone and fails in the suite.

- **CD15 One name per thing.** A name says all that the thing is or does: a `get_` that
  also creates is not a `get_`, and a `data` or a `tmp` that outlives a few lines says
  nothing. One concept keeps one word through the code, the stored data and the
  messages, not `client` here and `customer` there, and one word names one concept. A
  name an outside interface fixes is kept. Otherwise a caller trusts the name and gets
  the side effect, and a search for one word misses the places that use the other (CD1).
- **CD16 A comment says why.** Write what the code cannot say: the reason, the
  constraint, why the plain way was not taken, why this number; or name the issue or
  decision that holds the reason. Not what the next line does, nor what the change was
  (the commit message says that), nor old code left commented out. A doc comment states
  its contract to callers. Otherwise the comment is a second copy that goes stale (CD1),
  and the line that looks odd, with no reason beside it, is tidied away by the next
  change.
- **CD17 Use the way the codebase has.** Where the code already has a way to do a thing
  (its HTTP client, its error type, its date helper, its test set-up), use it. A better
  way is proposed (§5), not started beside the old one until the person agrees and the
  old one's removal is filed where the project tracks work. Otherwise there are two
  ways, and a fix to one (a timeout, a header) misses every call made the other way.
- **CD18 An error says what failed and what to do.** Its message names the operation,
  the thing it failed on (which file, field or id) and, where the reader can act, the
  next step. The log gets the cause; a person outside gets only what they may see.
  Otherwise "Invalid input" sends the person to support, and the log cannot say which of
  five places raised it.
- **CD19 The refused case returns first.** A case that ends the function (a missing
  input, a refused permission, nothing to do) is handled first and returns; the main
  path is not indented under its checks. Where both branches are real work, or a check
  holds a lock or a resource the main path uses, the nesting stays. Otherwise an `else`
  far below its `if` is read as another check's, and a fix goes into the wrong branch.

- **CD20 A test checks what the code does.** It calls the code as its users do and
  checks the result or the effect (the call a stand-in for the outside received, where
  that call is the effect), not which inner functions ran or in what order. Otherwise a
  refactor that changes no behaviour fails the tests, they are rewritten with it, and
  they no longer show that nothing changed.
- **CD21 A fixture is what the producer sends.** Test data that stands for another
  part's output (an API reply, a queue message, a stored row) is recorded from that
  part, built by its code or generated from its schema, never typed from the consumer's
  type; a rare reply (an error, a truncated one) is edited from a recorded one.
  Otherwise the test passes on a shape the producer does not send: a field it omits, or
  sends as null.
- **CD22 A test gives the same result every run.** It sets its clock and random seed
  (CD13), makes the data it needs, waits on an event and not a sleep, and uses no live
  network; a test that must call a live service is named as one and left out of the
  ordinary run. Otherwise it fails one run in twenty, is rerun until it passes, and so
  is the next real failure.
