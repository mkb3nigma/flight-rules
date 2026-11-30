# Communication Style: SBAR, in Plain Language

Opt-in: this applies only where a project names it. Reading a whole rules directory,
flight-rules' or a project's copy of it, does not opt in. To opt in, name it in the
project's `.flight-rules/conf` (or `.ai/flight-rules.conf`, where the conf has not moved
yet):

```ini
OPT_IN_RULES=communication-style-sbar
```

The session-start hook then adds this file, from *The shape* on, to every session,
from the installed plugin, so nothing is copied. That needs the hook: Claude Code with
the plugin, or Codex with README's `SessionStart` entry. For an assistant without it,
copy the file into the project and name it in the rules entry point (CLAUDE.md,
AGENTS.md, `.flight-rules/master-rules.md`, …):

```bash
mkdir -p .flight-rules/rules/opt-in && cp <flight-rules>/rules/opt-in/communication-style-sbar.md .flight-rules/rules/opt-in/
```

> Replies follow `.flight-rules/rules/opt-in/communication-style-sbar.md`.

Here `<flight-rules>` is a clone, or the installed plugin's folder. `/rules-sync`
reports when the copy has drifted, each time you run it. A clone's path or the repo URL
works in that line too. A plugin's own copy does not: it sits in a versioned folder that
moves with every update.

A hand-wired hook (in `.flight-rules/hooks/`) reads the project's copies of the rules,
so there the conf route needs the copy in `.flight-rules/rules/opt-in/` too.

## The shape

`engineering-principles.md` §7 says what a reply must hold. The session-start hook
injects it where it is wired; a project whose entry point names only this file names
that one too. This file adds the shape and the wording.

A reply that reports work or asks for a decision runs in four parts, in this order:

- **Situation** — what is true now, in a line or two.
- **Background** — what the reader needs to judge it.
- **Assessment** — what you found or concluded, and the evidence.
- **Recommendation** — what you would do, then the decisions you need, last.

A short answer needs no headings.

## Plain language

Write for a reader who was not in the session and does not know the codebase as you
now do.

- The first time a thing appears, name it by what it is: the file, the check, the
  branch and what it holds. Do not use a step number, a check code, or a nickname the
  session coined. After that, a short name is fine.
- Use a term the reader may not know only with its meaning beside it, or not at all.
- Write short sentences, one point each, with the subject first.

## A decision, read alone

The decisions come last, so a reader reaches them having skimmed the rest, or straight
from a notification. A key the reply defined earlier is gone by then: a finding ID, a
branch nickname, an issue number.

> Not: **D1.** Fix POB-5 on OB, or defer to #NNN?
>
> But: **D1.** The merge gate accepts a note stamped on an older tip (finding POB-5).
> Fix it on this branch — one test, about 10 lines — or leave it for issue #NNN,
> "notes vouch for stale tips", and merge now?
