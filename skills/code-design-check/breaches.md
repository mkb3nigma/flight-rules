# What a breach looks like

For each rule in `code-design.md`: what a breach looks like, where to look in a
codebase, and what is not a breach. The rules are in that file and nowhere else: when a
rule applies, and the exceptions it states itself, are read there and not repeated
here, so a section with no **Not a breach** line has none beyond the rule's own. The
searches list candidates to read; they prove nothing.

## Data and failures

### CD1

- **A breach**: a second type, schema or struct that repeats another's fields by hand; a
  literal (a limit, a status name) typed in two files; a status compared as a retyped
  string where an enum or constant names it; the same condition written in two
  functions under different names; a kept copy with no test that compares it.
- **Look**: types whose field names mostly overlap; a constant's value searched as a
  literal; each status or kind name searched across the codebase; files named `*_copy`,
  `legacy`, `v2`; a client's types against the server's.

### CD2

- **A breach**: a setting read with a default that turns a guard off (`get("LIMIT", 0)`,
  `or None`, an empty allow-list meaning "all"); validation done after the work has
  started; an optional call inside the main transaction, or with no catch of its own; a
  catch that hides a failure of the action itself.
- **Look**: every read of the environment or configuration, and its default; `try` and
  `catch` blocks, and what each does; calls to mail, metrics, lookups and webhooks
  inside a transaction or before a save.
- **Not a breach**: a default for a tuning value that guards nothing.

### CD3

- **A breach**: an update that sets every field it knows from the request, absent ones
  as null; a client that sends back a whole object it loaded, or `field || null`; an
  optional field with no way to clear it; a list saved by delete-all-then-insert.
- **Look**: update and patch handlers; the client's save and submit code; where a
  request body becomes a database write.
- **Not a breach**: a full replace that is documented as one and guarded by a version.

### CD4

- **A breach**: a send, a charge or an insert with nothing that recognises the second
  run; a check and a later write as two steps (read the count, then add); a job that
  restarts from the top after stopping partway.
- **Look**: job, queue, cron and webhook handlers; retry wrappers; sends of email and
  notices; counters, quotas and caps; POST handlers with no unique constraint behind
  them.
- **Not a breach**: a read.

### CD5

- **A breach**: a migration that drops or renames a column, table, key or message field
  in the release that stops using it; a new required field the old release does not
  write.
- **Look**: the migrations in the change, or the latest ones; changes to queue message
  and cache formats.

## Structure

### CD6

- **A breach**: a function that fetches, decides and stores; a module changed in most
  commits for unrelated reasons.
- **Look**: the largest files and functions; the files most often changed.

### CD7

- **A breach**: a rule or calculation written inline in a request handler, a query or a
  view, above all one that a job or a second handler repeats.
- **Look**: handlers, controllers, views and commands with branching on business values.
- **Not a breach**: a handler that only parses, calls and replies.

### CD8

- **A breach**: the same set of kinds branched on in two or more places.
- **Look**: each enum or kind name searched for in `if`, `switch` and `match`.

### CD9

- **A breach**: an override that raises "not supported", returns nothing, or narrows what
  it accepts; callers that test the concrete type before calling.
- **Look**: `NotImplemented`, `unsupported`, empty overrides; `isinstance`, `instanceof`
  and type switches near calls.
- **Not a breach**: an abstract method the type declares abstract.

### CD10

- **A breach**: a subclass that uses a few of its parent's methods and is never used
  where the parent is expected.
- **Look**: each `extends` or base class, and whether the subtype is passed as the parent.
- **Not a breach**: inheritance a framework requires.

### CD11

- **A breach**: a parameter that is a request, a context or a whole record, of which the
  function reads one or two fields; tests that build a large object for one field.
- **Look**: functions taking `request`, `ctx`, `config`, `user`; long test set-ups.
- **Not a breach**: a function that really uses most of the object.

### CD12

- **A breach**: chains through three or more objects with behaviour, repeated across
  callers.
- **Look**: `a.b.c.d` and `a.b().c()` chains.
- **Not a breach**: a builder that returns itself.

### CD13

- **A breach**: logic that calls the outside directly and is tested only by patching, or
  not at all; an interface with one implementation and no test stand-in.
- **Look**: `now()`, `random`, client constructors and `open(` inside functions that
  also decide something; the mocks and patches in tests.
- **Not a breach**: code at the edge whose whole job is that call.

### CD14

- **A breach**: a module-level list, dict or object that a request, a job or a test
  writes to; a cache with no key for whose data it holds; a mutable default argument
  (`def f(items=[])`); a function that sorts, clears or appends to its argument as a
  side effect of answering.
- **Look**: assignments at module or class level to `[]`, `{}`, `new Map`, `let`;
  `global` and `static`; singletons; tests that pass alone and fail together, and
  set-up that resets a module.
- **Not a breach**: a constant, or a table filled once at start-up and only read after;
  a connection pool or client that is made to be shared.

## Reading

### CD15

- **A breach**: a name that hides part of the job (`get_`, `is_`, `check_` on code that
  writes, sends or creates); a name that says nothing (`data`, `tmp`, `handle`,
  `process`, `utils`) on a thing that outlives a few lines; a boolean whose true is the
  opposite of its name; two words for one concept, or one word for two.
- **Look**: `get`, `is`, `has` and `check` functions containing a write, a send or an
  insert; the nouns of the domain listed from the stored data, then each searched with
  its near-synonyms; a field renamed between the database, the API and the screen.
- **Not a breach**: a loop index or a short-lived local; a name fixed by an outside
  interface or a framework; two words where the things do differ.

### CD16

- **A breach**: a comment that repeats the line under it; one that tells the change's
  story ("now uses the new client", "fixed the bug where…"); a workaround, a bare
  number, an order that matters or a deliberately skipped case with no reason beside
  it; code left commented out.
- **Look**: comments in the changed lines; literals other than 0 and 1 in conditions,
  sleeps and limits; `sleep`, retries and special cases by id or name; "now", "new",
  "old", "previously", "changed" inside comments.
- **Not a breach**: a doc comment that states an interface's contract to its callers;
  a comment that only names an anchor (an issue, a decision) which holds the reason;
  no comment where the code needs none.

### CD17

- **A breach**: a second library or helper for a job the codebase already does one way
  (HTTP, dates, validation, logging, configuration); an error raised or returned in a
  shape the neighbouring code does not use; a test with its own set-up beside a shared
  one; an existing way that breaks another rule here, used and not reported.
- **Look**: new entries in the dependency file, and what already covers their job; the
  imports of the changed files against those of their neighbours; how the same folder
  already does the thing the change does.
- **Not a breach**: a new way the person agreed to, with the old one's removal filed
  where the project tracks work; a thing the codebase has no way to do yet.

### CD18

- **A breach**: a message with no subject ("Invalid input", "Something went wrong",
  "Error", "failed"); the same text raised from several places; a caught error raised
  again without its cause; a stack trace, a query or another person's data shown to a
  person outside.
- **Look**: every `raise`, `throw`, error return and logged error in the change; each
  message's text searched for a second use; what the API's error replies and the
  screen's error states really show.
- **Not a breach**: a reply kept vague on purpose so as not to reveal whether a record
  exists, where the log still holds the detail.
### CD19

- **A breach**: the main path nested two or more levels under checks whose other branch
  only returns, raises or logs; an `else` that holds the error case many lines below
  its `if`.
- **Look**: `else` blocks that only return or raise; functions whose body sits wholly
  inside one `if`.
- **Not a breach**: branches that are both real work; a check that must hold a lock or
  open a resource for the code under it.


## Tests

### CD20

- **A breach**: an assertion that an inner function was called, or called in an order,
  where a result could be checked; a test that reaches a private member; a test that
  patches a function of the module under test; a test that fails on a rename inside
  the code.
- **Look**: `assert_called`, `toHaveBeenCalled`, `verify(` and spies; patches whose
  target is in the module under test; tests changed in a commit that calls itself a
  refactor.
- **Not a breach**: checking the call made to a stand-in for the outside (CD13), where
  that call is the effect: the email sent, the row written.

### CD21

- **A breach**: a hand-typed object standing for an API reply, a message or a row, above
  all one cast to the consumer's type, or built by a factory that fills in the
  consumer's type; a fixture with every optional field present and none null; a mock
  server whose replies nobody compared with the real one.
- **Look**: fixture and mock folders, and where each file came from; object literals in
  client tests; `as SomeType` and factories in tests; a fixture's fields against the
  producer's schema or a recorded reply.
- **Not a breach**: a fixture generated from the producer's schema, recorded from it,
  or built by calling its serialiser; input the test itself invents for code that has
  no producer (a pure function's arguments).

### CD22

- **A breach**: a test that reads the real clock, date or time zone, or an unseeded
  random value; `sleep` used to wait for work; a test that needs another to have run
  first, or rows it did not make; a call to a live service.
- **Look**: `sleep`, `now()`, `today`, `random` and real host names in tests; tests
  marked flaky, retried or skipped; the suite run in another order, where it can be.
- **Not a breach**: a test named and kept apart as one that calls a live service, which
  the ordinary run leaves out.
