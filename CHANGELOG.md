# Changelog

What changes for someone who installs a new version — behaviour first, because that is
what arrives without being asked for. Each entry says what the old version did and what
this one does; every verdict below was run against both, not reasoned about.

## 0.30.0 — 2026-12-10

**Breaking change:** flight-rules' folder in a project is now `.flight-rules/`, and
`.ai/` is no longer read: a project that used flight-rules before re-installs it, as
*Upgrading* says. A project's own git hooks — in `.git/hooks`, a global or system
folder, or a hook manager's such as husky's — run again after flight-rules' checks, once a clone
turns that on; 0.29.0's install named them once, and then they stopped running with
nothing said again. A new script reads
every commit in a range for keys, so `/pre-merge-check` now finds a key a branch added
and removed again, and a project's CI can run the same scan. Opt-in rules arrive: a
project names one in its conf and the session-start hook adds it to every session. Two
ship, the Situation, Background, Assessment, Recommendation reply shape and a set of
code-design rules, the second with a skill that checks code against them,
`/code-design-check`. A second new skill, `/mission-ready`, checks a release before it
is deployed. A merge of a stamped branch that lacks the destination's newest commits is
now warned of. A push that deletes a protected branch on the remote is now stopped, with
its way through printed. `/dg` says what holds up a merge, and when a run of fix reviews ends.
A commit whose subject starts with a word not on one list of change types, which a
project can change, is warned of when it is made.
`/ux` splits its principles into perception and cognition, renames those rule IDs, and
gains rules for readable text, load time, numbers in a column, a phone's full-height
layout, motion, button text and sentence case; a topic on how a finished screen is put
together; a way to set up a project's theme; and a before-and-after sample offered
before a visual change is approved. flight-rules is now marked beta: its rules, skills
and rule IDs can change in any release.

### Upgrading

**Breaking change: `.ai/` is now `.flight-rules/`** (#201). Everything flight-rules
reads in a project is in a folder of its own, named for it. Nothing reads `.ai/` any
more, and nothing warns about it: until a project has moved, its conf, skill extensions
and rules are not read, and the agent guard and skills run on the built-in defaults. A
project that used flight-rules before re-installs it, once, in this order:

1. **Merge or close open branches first.** Each still carries the old paths. Then,
   with the 0.29.0 plugin still installed, run its `flight-rules-doctor.sh` and fix any
   `PROTECTED_BRANCHES` or `PR_ONLY_BRANCHES` it marks ❌ (why: *A branch pattern that
   does not compile*, below). The 0.30.0 doctor cannot do this: it does not read a conf
   still at `.ai/flight-rules.conf`.
2. **Update the plugin** in every assistant that uses it, and go straight on to step 3.
   Until it is done, do not act on what the doctor or session start suggests — the
   update line, `--conf`, `WORKTREE_DIR`: it assumes the new folder, and the update
   line would put hooks that ignore your old conf into `.ai/hooks`.
3. **In one clone, point git at the new folder, then move everything on a branch**, in
   a worktree. Run the lines for what your project has: a project that adopted at
   0.29.0 may have `.flight-rules/conf` already, and then carries any value set only in
   the old conf over by hand and removes it with `git rm`. Where `.flight-rules/hooks`
   already holds the hooks, carry across from `.ai/hooks` any hook of your own and any
   copy you adapted, then `git rm -r .ai/hooks` in place of its `git mv`; the install
   brings the rest up to date. Where `.flight-rules/rules` or `skills` already exists,
   `git mv` would put the old folder inside it: move each file or skill folder across
   by name instead, and where a name is in both, compare them and keep or merge what
   you need.

   ```bash
   git config core.hooksPath .flight-rules/hooks     # a branch the move has not reached runs no hooks now (below)
   # then, from the top of the branch's worktree:
   mkdir -p .flight-rules
   git mv .ai/flight-rules.conf .flight-rules/conf
   git mv .ai/skills .flight-rules/skills
   git mv .ai/rules .flight-rules/rules
   git mv .ai/master-rules.md .flight-rules/master-rules.md
   mkdir -p .flight-rules/docs && git mv .ai/design.md .flight-rules/docs/design-record.md   # /ux's record; to DOCS_DIR's folder if the conf sets one
   git mv .ai/hooks .flight-rules/hooks
   bash <plugin>/hooks/git/install.sh --from <plugin>/hooks/git --this-checkout
   git grep -n '\.ai/'                                # what still points at the old folder
   ```

   Edit what `git grep` finds: the pointer files (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`,
   `.github/copilot-instructions.md`), any `.claude/skills/*/SKILL.md` or
   `.claude/commands/*.md` that says `.ai/skills/…`, `.gitignore`, and paths inside your
   own rules. Add `.flight-rules/worktrees/` to `.gitignore`.

   From the `git config` line on, git runs no hooks in a checkout of a branch the move
   has not reached: the main checkout until step 4's merge, and a release branch such
   as `main` until the move is promoted to it. Commit nothing there until then, and
   promote the move next. There, the doctor and session start show a ❌ for the missing
   `.flight-rules/hooks`, with a line to install the hooks: leave it until step 4's
   merge lands the folder. Run there, it writes `.flight-rules/` untracked into that
   checkout, and the merge then aborts over the untracked files. A conf that sets
   `WORKTREE_DIR=.ai/worktrees` keeps that folder; drop the line to use the new one.
4. **Review the diff, commit it all, run `/pre-merge-check` and merge the branch** the
   usual way. The install replaces every hook copy that differs from this release's,
   and moves a hook that is not flight-rules' aside to `<hook>.orig`, with how to run it
   from a folder of its own; carry over by hand what you had adapted. The merge gate
   arrives with the merge and checks it on the built-in defaults, since the target
   has no `.flight-rules/conf` until this merge lands one. Where your conf gates that
   branch more tightly than the defaults (`PR_ONLY_BRANCHES` naming it, a note gate on
   a branch the defaults do not protect), merge it as your conf asks, not as the
   defaults allow. Where it gates it more loosely (`PR_ONLY_BRANCHES=off`, or a PR-only
   pattern that leaves that branch out), the merge is stopped as PR-only on the
   defaults: for this one merge, give your conf's values in front of it,
   `FLIGHT_RULES_PR_ONLY_BRANCHES=<yours> FLIGHT_RULES_NOTE_GATED_BRANCHES=<yours> git
   merge …`, or open the PR the stop names.
5. **In every other clone**, after pulling: `git config core.hooksPath
   .flight-rules/hooks && git config merge.ff false` (the second is set already in a
   clone that had flight-rules; a fresh clone needs it, or a fast-forward merge runs
   no merge gate). The doctor, at the day's first session, names what is left to
   fix, such as a conf key this release does not know.

`--stale-only` replaces only copies identical to a release in the plugin cache. A copy
it leaves alone, either adapted or matching no cached release (an old project whose
release the cache no longer holds), is updated by hand: compare it with flight-rules'
`hooks/git/` copy, then carry your changes over. Until it is updated, the doctor names
it. Codex and Antigravity installs have no plugin cache for `--stale-only` to compare
with: run the full `install.sh --from <plugin>/hooks/git`, as README → *Consuming*
says, and review the diff before you commit what its last lines name: this form also
replaces a copy marked `# flight-rules: adapted`, and moves a hook that is not
flight-rules' aside to `<hook>.orig`.

**Git hooks changed** — `commit-msg`, `pre-commit`, `pre-merge-commit`, `pre-push`,
`pre-rebase`, `post-merge`, `reference-transaction` and `install.sh` — **and ten new
files arrive beside them:** `flight-rules-chain.sh`, which six of the hooks now load
on line 2, after the `#!`; eight pass-through hooks, `applypatch-msg`, `pre-applypatch`,
`post-applypatch`, `prepare-commit-msg`, `post-commit`, `post-checkout`, `post-rewrite`
and `pre-auto-gc`; and `secret-scan-range.sh`, which git never runs. Sync them as for
0.29.0 (`HOOK_SYNC=auto`, or `install.sh --stale-only`; a project re-installed by the
steps above has done it), and **commit every file the
update adds**: new files do not show in `git diff`, so the install's last lines, and
`HOOK_SYNC=auto`'s notice, name them and print the `git add` that takes them all (after a
`cd` where the hooks folder is in another checkout that `git worktree list` names; none
where it is in neither this checkout nor those). Without the chain file
the hooks that load it say so in one line, flight-rules' own checks still run, and the
project hooks `flight-rules.projectHooks` points it at do not;
`install.sh` still wires the hooks, and prints how to restore the file: from the plugin,
and, where this checkout, or another that `git worktree list` names, holds the hooks folder
and the history of its HEAD holds the file, from the last commit `git log` shows for it
there (at a merge that kept one side's version, or its deletion, it follows that side
alone), or that commit's first parent where it deleted the file. When the hooks folder
is in another checkout that `git worktree list` names (from a linked worktree, the main
checkout, for one), each command starts with a `cd` there, the plugin's whether or not a
history line is printed, and a line says to run them on a branch that can be committed
to. These lines, and the `git add`, name the folder as the file system spells it (a
`core.hooksPath` typed in another case on a case-insensitive volume finds it), in
`literal` pathspecs (a folder name holding `*`, `?` or `[` is not read as a glob), and
`HOOK_SYNC=auto`'s notice keeps them for a path that is not UTF-8.
The agent guard, the session-start hooks and the doctor arrive with the plugin; a hand-wired copy of
`session-start-rules.sh` in `.flight-rules/hooks/` takes this release's too.

**Your project's own hooks** (#111), for the chain that runs them after flight-rules'
checks:
- **Existing clones run nothing new** until a person runs `git config
  flight-rules.projectHooks default` in each one; the doctor names the hooks it would
  run. A new install, and a new clone's install, turn it on.
- **A project's own hook under one of flight-rules' hook names**, in flight-rules'
  folder, is moved aside to `<hook>.orig` by a full install, and the install says so.
  For `pre-commit` and `pre-push` it prints the `mv` to `<hook>.local`, which runs it
  after flight-rules' check in every clone once committed. One under a pass-through's
  name (`post-checkout`, …), where 0.29.0 told adopters to place it, is left alone.
- **Hook managers** (husky): add `bash .flight-rules/hooks/install.sh` after the
  manager in the same setup script, for example `"prepare": "husky && bash
  .flight-rules/hooks/install.sh"`. It exits 0 outside any git repository, and with one
  line where git is not installed; in a repository with no work tree (a bare one, or a
  folder inside `.git`) it says so and exits 1.
- In a repository git refuses as of **dubious ownership** (a repo mounted into a
  container or a CI job), `install.sh` now prints git's own message and its
  `safe.directory` line as a ⚠️, installs nothing and exits 0; 0.29.0 exited 128. So a
  CI job running `npm ci` with the setup line above keeps passing. On a developer's
  mounted repo, session start shows nothing on screen there, and the doctor, run there,
  says "not inside a git repository", until `safe.directory` is set and the install is
  run again.
- A hook copy adapted before 0.30.0 (`# flight-rules: adapted`) has no chain line and
  runs no project hook until it gets line 2 of this release's copy; the doctor names
  it.
- An existing `pre-commit.local` or `pre-push.local` that is also among the project hooks
  the chain runs (in the folder `flight-rules.projectHooks` names, or for `default` a
  global or system `core.hooksPath`, else `.git/hooks`) would run twice once the chain
  is on; the doctor says so.

**`secret-scan-range.sh`** (#114) is copied into `.flight-rules/hooks/` with the rest
by the sync above; commit it. Nothing runs it by itself. `/pre-merge-check` item 6 now
runs it over the branch's commits, and it reads each commit, so a branch that added a
key and removed it again is now ❌ where it passed before. A hit the person has reviewed
as harmless stays ❌ and unstamped: going ahead, with the way through the scan or the
note gate prints, is the person's command, never the assistant's. A key-pattern match in a
prose file, or on a line marked `flight-rules: allow`, which item 6 reported as ⚠️, is
now ❌ too: the scan has no exemptions. Where neither the plugin nor a copy of the
script is there, item 6 reports ❌ *not run*, where the assistant once ran the patterns
by hand. To scan a whole history: `bash .flight-rules/hooks/secret-scan-range.sh
--all`. To run it in your CI, see `hooks/README.md`. A project that copied item 6's
pattern list into its own extension can drop the copy. Nothing an adopter set is
replaced. On git older than 2.36 (Ubuntu 22.04 ships 2.34) each merge is read against
each parent, so a branch that merged the destination in reports the destination's own
keys as well; the scan says so when it reads that way.

**A branch pattern that does not compile is now read alike by every git hook** (#176).
`post-merge`, `pre-push` and `reference-transaction` changed how they read a pattern;
`commit-msg`, `pre-merge-commit`, `pre-rebase` and `reference-transaction` changed what
their refusal of one prints. All are in the sync above.
- **Fix any `PROTECTED_BRANCHES` or `PR_ONLY_BRANCHES` the doctor marks ❌ before
  upgrading**, as step 1 above says. `commit-msg`, `pre-merge-commit`, the agent guard
  and the doctor already called those patterns broken; the hooks above now do too. With
  `HOOK_SYNC=auto` there is no "before": the first session after the plugin update
  writes the new copies into a checkout on a work branch, and git runs them there at
  once (on a protected branch it only reports). Fix the pattern in the conf on the
  branch that lands the sync, committed with the hooks; or set `HOOK_SYNC=report` before
  updating the plugin, and `auto` again once the pattern is fixed.
- What such a pattern now does. In `PR_ONLY_BRANCHES`: the ref gate takes every branch
  as PR-only and refuses moving any pushed branch to a commit not on its upstream (a
  commit, amend, cherry-pick, merge, or reset to a local commit), naming the pattern
  and printing the command that goes ahead anyway. In `PROTECTED_BRANCHES`: the ref
  gate and `pre-push` warn of a direct change on every pushed branch, and `post-merge`
  keeps every branch (none listed for cleanup) and names the pattern on each merge into
  the integration branch. In either: `pre-push` stops every push that deletes a branch
  on the remote, with the go-ahead printed (#234, below); the rest are warnings.
- Which patterns: on Linux, a glob typed for a regex (`*-prod`) or an unclosed `{`
  (`^release-{1`), which GNU grep read literally, so they protected nothing; on Linux
  and macOS, Perl-style `(?i)` and `(?:`; on macOS, lazy `+?`, `*?`, `??` and `{1,2}?`.
  The defaults are unaffected.
- The refusal for a pattern that does not compile now prints the go-ahead command as
  well, so a branch the pattern was meant to cover shows a way through; before, it
  printed only the pattern override, which is refused there too.

**Opt-in rules and `OPT_IN_RULES`.** Nothing is needed. To use a rule from
`rules/opt-in/`, name it in `OPT_IN_RULES` in `.flight-rules/conf`; the session-start
hook adds it to every session from the plugin (Claude Code with the plugin, and Codex
with the `SessionStart` entry in README → Consuming). A project that copied a rule in
and added a pointer line to it can drop both once the conf names it there. An assistant
the hook does not reach keeps the pointer route the rule's file gives.

**A first install writes `.flight-rules/conf`**, commented, setting nothing, where there
is none (a link to a missing file counts as one: nothing is written through it) and the
template is there: a first install is one, not `--stale-only`, that
finds no `pre-merge-commit` in the folder it installs into. An existing project gets one
unasked only that way; a run that finds none and writes none, but
copies files in or sets `core.hooksPath`, with the hooks folder in the checkout it runs in
and their `pre-merge-commit` not yet added to git (asked of the index git finds from
where it runs, so a relative `GIT_DIR` exported from a subfolder does not hide them),
prints how to write one (a first install that
stopped part-way, run again, for one); `--stale-only` never does.
**`install.sh --conf`** writes that commented
default conf into a project already installed, never over an existing one (a link to
a missing file included, which it names), and does
nothing else. A conf turns on the open-branch warning in the day's first
session.

**`/ux` rule IDs renamed.** `principles.md` is split into `perception.md` (UX-V) and
`cognition.md` (UX-C), and every UX-P ID is retired. A report or design record that
cites a UX-P ID finds its rule through this map:

| Old | New | Old | New | Old | New |
|---|---|---|---|---|---|
| UX-P01 | UX-C01 | UX-P20 | UX-C10 | UX-P08 | UX-V01 |
| UX-P02 | UX-C02 | UX-P23 | UX-C11 | UX-P09 | UX-V02 |
| UX-P03 | UX-C03 | UX-P15 | UX-C12 | UX-P10 | UX-V03 |
| UX-P04 | UX-C04 | UX-P24 | UX-C13 | UX-P11 | UX-V04 |
| UX-P05 | UX-C05 | UX-P16 | UX-C14 | UX-P12 | UX-V05 |
| UX-P22 | UX-C06 | UX-P18 | UX-C15 | UX-P13 | UX-V06 |
| UX-P06 | UX-C07 | | | UX-P25 | UX-V07 |
| UX-P21 | UX-C08 | | | UX-P26 | UX-V08 |
| UX-P07 | UX-C09 | | | | |

UX-P22 to UX-P26 were never released: they are new in this release. A `/ux` audit now
scores perception and cognition as two areas, where 0.29.0 had one, "principles"; an
audit compared with a 0.29.0 one recomputes that area from the earlier findings under
the new two, or does not compare it. It also scores a new area, visual craft (`UX-K`),
which no earlier audit has a score for: the first audit after the upgrade is its
baseline. A project with a design record need do nothing: theme setup is offered only
where there is none, and a record with no signature moments listed is not wrong. No
other rule ID changed. The design record is now `design-record.md` in
the folder a new conf setting, `DOCS_DIR`, names (default `.flight-rules/docs`); the
move from `.ai/design.md` is in the re-install steps above.

**`/dg`'s stopping rule**, step 5, *What holds up a merge*: nothing needed; the next
`/dg` reads it. A critical or important finding, and a regression a fix brings in, is
fixed before the merge unless the person rules otherwise; every other minor is put to
the person — fix it now, file it, or decline it with the reason — and one left
unanswered holds the assistant's merge. One verdict's fixes get one `/dg` run on their
combined diff. A fix commit names, for each finding it fixes, its part and which run
in a row found it, and from the third run on, one more run or cutting the part into an
issue of its own is asked, not fixed. `/pr-create` step 2b follows it: the assistant no
longer declines a minor or important finding unasked.

**`/dg`: a wired pre-review writes its prompt whole from checked files.** A project
whose extension copied the old `cat <brief> <subject> | <cli> …` example from
`skills/dg/pre-review-cli.md` should take the new form. A brief or subject that arrives
as a stream (a pipe from `git diff`, `/dev/stdin`) is written to a file first: the new
form reads each input twice, and a stream read twice arrives cut short. Nothing breaks
if a project does not update, but a failed `cat` can still pass as a clean review.

**`HOOK_SYNC=auto` on a protected branch** says it cannot act there, and prints the
whole route a person runs: nothing to do. A project whose own docs say `auto` keeps the
hooks current in the worktree layout should correct that sentence, as one adopter's
did.

**`commit-msg` warns on a stamped branch that lacks the destination's newest commits**
(#182): a new warning, no new stop; nothing needed. **`/pre-merge-check` item 0** judges
"behind the destination" by `git merge-base --is-ancestor` (#181); nothing needed.

**`pre-push` now stops a push that deletes a protected branch on the remote** (#234).
0.29.0 let it through and said nothing. Nothing is needed once the hooks are synced
(*Git hooks changed*, above). To delete one such branch on purpose — a
`release/1.0` train that is finished, say — a person runs the command the box prints,
`FLIGHT_RULES_GO_AHEAD=1 <the same command>`: no pattern can leave out one branch of
the `release/*` it names. Taking a name out of each pattern that names it
(`PROTECTED_BRANCHES`, and `PR_ONLY_BRANCHES` where it names it too) retires it
altogether, and counts from a checkout whose HEAD has the change. A script or CI job
that deletes one (a release job that removes its `release/x` branch) now fails at that
push until it does one or the other: the default list protects `release/*`, `staging`,
`qa` and the rest (`hooks/README.md` → Configuration). While `PROTECTED_BRANCHES` or
`PR_ONLY_BRANCHES` does not compile, no push deletes any branch on the remote unless
`PROTECTED_BRANCHES` is `off`, and the box names the pattern. No conf value is changed
or read differently.

**A token 0.29.0's `pre-push` may have printed** (*Fixed*, below): where a push under
0.29.0 named a URL that carries a token (`git push https://x-access-token:…@host/…`,
as CI jobs do) and pushed to a protected branch, and `pre-push` printed a warning of
a direct commit or "could not check this push" (a remote tip not in the clone, as in
a shallow CI clone, or a `git rev-list` that failed), the terminal or CI job's log of
that push may hold the token. Rotate it.

**Rules changed**: `rules/engineering-principles.md`, injected into every session, gains
one bullet in §4 (below); `rules/multi-ai-setup.md` and `rules/git-worktree-workflow.md`
name `.flight-rules/` for what `.ai/` held, and the second's Forbidden 5 names `pre-push`
as what stops a remote delete, and its items 2 and 3 read the change types from
`CHANGE_TYPES`: the `!` marker, git's `Reapply` and merge subjects, `fixup!` commits
squashed before the merge, and item 3 enforced by `commit-msg`'s warning as well as the
skills; and two opt-in rules are new,
`rules/opt-in/communication-style-sbar.md` and `rules/opt-in/code-design.md`. A project
that copied the rules runs `/rules-sync` to fold the changes in; one that reads the
plugin's copy needs nothing.

**Skills changed**: every skill reads its extension from
`.flight-rules/skills/<name>/EXTENSIONS.md`; `/commit`, `/dg`, `/feature-start`,
`/pr-create`, `/pre-merge-check`, `/rules-sync` and `/ux` change beyond that (below;
`/commit` and `/feature-start` read `CHANGE_TYPES`), and two are new,
`/code-design-check` and `/mission-ready`. Plugin users need do nothing; a project that
copied one runs `/rules-sync`.

**The agent guard refuses an assistant's command that continues a line and names git**
(#239). Such an assistant writes the command with no `\` at a line's end, and the
shipped skills, the guard's printed route and the git hooks' (the ref gate's route, a
broken pattern's override, which now prints on one row) end such lines on `&&`, `||` or
`|` instead, or do not split them. A project that copied `/feature-start`, `/pre-merge-check` or `/pr-create`
runs `/rules-sync` to take the rewritten commands: the old ones are refused as written.
A project's own skill, extension or rule that gives the assistant a git command
continued with `\` is refused the same way; rewrite it so.

**Beta** (#213): nothing to do. The README carries a "status: beta" badge and a note
that rules, skills and rule IDs can change in any release, each entry's *Upgrading*
saying what an adopter must do; `plugin.json` and `marketplace.json` descriptions start
"Beta."; and v0.30.0 is published as a GitHub pre-release.

**Commit subjects are warned of at commit time, against `CHANGE_TYPES`** (#235). A
project that sets nothing gets the default list, `feature fix refactor test docs
chore` — the same words the skills named in 0.29, so a project already on them does
nothing. A project whose commits start with another word (`feat:`, `perf:`, any word of
its own) gets, from 0.30.0 on and once its git hooks are synced, a warning on every
such commit, a person's or an assistant's — the commit goes ahead — and
`/pre-merge-check` item 8 flags the branch, as it did before. To keep its word, the
project adds it, with the whole list, to `.flight-rules/conf`:
`CHANGE_TYPES=feature fix refactor test docs chore feat` — the owner's decision, not the
assistant's. That also makes `feat/` a branch prefix for `/feature-start` and the PR
routing. Setting the key replaces the list; it does not add to it. A project with no
naming convention sets `CHANGE_TYPES=off`: no warning, and item 8 checks no first word,
saying so, though it still refuses a `fixup!` commit left unsquashed. `commit-msg` reads the line once it is committed. `PROTECTED_BRANCHES=off`
does not turn the warning off. A project that lists its own commit words in
`.flight-rules/skills/pre-merge-check/EXTENSIONS.md` moves them to `CHANGE_TYPES`, or
the hook and that extension disagree.

### Fixed

- **`post-merge` printed the full command line of each process still running from a
  worktree it offered to remove**, arguments included, on screen and into
  `.claude/post-merge-note.md`, a file left in the checkout. A secret passed as an
  argument was printed with it: on 2026-12-06, part of an access token in a status-line
  script's `curl` header. It now prints the process ID, running time and program name
  only. It still reads the arguments to tell whether a process belongs to the worktree,
  and never prints them.
- **On Linux, `post-merge` left out a process whose name held a byte that is not
  UTF-8** (since 0.27.0), where glibc's `iconv -c` drops the byte but exits 1: on some
  builds, such as Ubuntu 26.04's and Fedora 40's, not on others, such as Ubuntu
  24.04's. `post-merge` read the 1 as iconv failing; GNU grep then dropped the raw line
  as binary. Exit status 1 now counts as done, and the blank-line filter reads
  every line as text (`grep -a`), so without iconv the line is kept, as the hook's
  comment said. Reached where `ps` cannot list program names and `/proc` is read
  instead; Linux's own `ps` prints such a byte as `?`.
- **A branch pattern that does not compile protected nothing on Linux, and named nothing
  in `post-merge`** (#176). GNU grep read a glob typed for a regex (`*-prod`) or an
  unclosed `{` literally, so the ref gate let a reset, cherry-pick or fetch move a
  branch it was meant to keep PR-only, and its warnings and `pre-push`'s said nothing.
  `post-merge` printed grep's own error after every merge, then "Branches: none to
  delete ✓", with nothing saying the pattern was the cause. Every hook that decides
  whether a branch is protected or PR-only now reads the pattern with bash's regex
  compiler, and with grep too where it uses grep, and a pattern either refuses is
  broken: what each hook then does is under *Upgrading*. `post-merge` names the key and
  the pattern on screen and at the top of its note, which then claims nothing clean.
- **The refusal for a pattern that does not compile printed no way through** (#176). It
  printed only the pattern override, which is refused too on a branch the pattern
  means. It now prints `FLIGHT_RULES_GO_AHEAD=1` in front of the command that finishes
  what was stopped — `git cherry-pick --continue`, `git am --continue`, `git commit
  --no-edit` (then `git revert --continue` for a revert of several) — as every other
  stop does.
- **`/pre-merge-check` item 0 could stamp a branch that was behind** (#181). It said
  `git log HEAD..<dest>` must be empty and gave no command whose exit status said so;
  an adopting project's assistant counted it with `| wc -l`, which exits 0, and stamped
  a branch six commits behind. It now runs `git merge-base --is-ancestor <dest> HEAD`
  and judges by the status: 1 stops and lists what is missing, any other non-zero
  status stops and reports git's error.
- **`HOOK_SYNC=auto`'s notice said "review the diff and commit it"**, and passed on only
  the synced lines. A file the sync adds never shows in `git diff`, so an adopter who
  committed what it showed left the new files out; without `flight-rules-chain.sh`,
  a new clone runs none of the project hooks the chain runs. The notice now says "commit them all", names
  the new files and prints the `git add`, and the doctor's line for `auto` says the
  same.
- **`HOOK_SYNC=auto` left hook copies releases behind in the worktree layout** (#179).
  The main checkout rests on the protected integration branch, where `auto` has written
  nothing since 0.27.0, and its notice gave one install line. The notice now says
  `auto` cannot update the copies there, and prints the whole route as one chain that
  stops at the first command that fails, every path quoted: a worktree on a new branch,
  the update there, the commit, then "merge it the way this project merges into it". It
  prints and never runs. Pasted again while that branch waits, it is not printed;
  instead the notice says to merge it, gives the pull if it was merged upstream and the
  delete if it was abandoned, or the commit if the update is still uncommitted in its
  worktree. It and the doctor's hint say the printed plugin paths are this version's.
  Mid-operation on a protected branch (a merge, rebase, `git am`, cherry-pick or revert)
  it compares first and prints the route only when a copy is behind; mid-bisect, whose working tree is an old commit, it prints
  the one update line uncompared. `hooks/README.md`'s `HOOK_SYNC` row, `conf.example`,
  the README and `/rules-sync` say the same.
- **`/dg`: a wired pre-review could pass on the brief alone.** Both examples in
  `skills/dg/pre-review-cli.md` piped `cat <brief> <subject> | <cli>`; when `cat` failed
  on a missing file or a folder, the CLI got the brief alone and could answer "0
  findings", which passed step 2's completion check. A wired pre-review now writes its
  prompt to a file before the CLI starts, from a brief and a subject that are each a
  file checked to hold more than whitespace, each read through `<`, and says why in
  `$err` when that check stops the run. Both examples do so, and step 2's summary lists
  the duty.
- **`install.sh` failed a hook manager's setup script where there is no repository**,
  such as a Docker build: it exited non-zero outside any git repository. It now says so
  in one line and exits 0, and the same where git is not installed. A repository git
  refuses as of dubious ownership is under *Upgrading*.
- **A `core.hooksPath` set in a worktree's own config** (`extensions.worktreeConfig`),
  which is what git uses there, was not read by the doctor or session start, which read
  the clone's. The doctor reads it first now, as git ranks it, and so does session start
  when it decides whether a project uses flight-rules; its `HOOK_SYNC=auto` and
  uncommitted-changes checks, and `install.sh`, still read the clone's (#207).
- **`install.sh`: a hooks folder at the checkout's top, and a directory at a file's
  path** (#226). With
  `core.hooksPath` naming the top, `--stale-only` (the daily sync) and `--this-checkout`
  called it "outside this repository" and stopped. Name the top by its absolute path:
  set relative, as `.`, git runs no hook at all (git 2.56 fails the commit with "cannot
  run pre-commit"). And a directory, or a link to one, at the path of a file the sync
  copies took the new file inside it, reported as synced, the file still not there. It
  is named now and nothing is copied into it; at one of the seven hooks, the run writes
  nothing until it is removed.
- **A linked worktree whose `GIT_DIR` is spelled in another case**, on a
  case-insensitive volume (macOS): git lists the main checkout in that spelling.
  `install.sh`'s refusal to write into the main checkout from a linked worktree compared
  it with the hooks path in the folder's own spelling, saw two places, and the plain
  form wrote into the main checkout; 0.29.0 did the same. Every path `install.sh`
  compares is now read in the spelling the file system gives it.
- **In a SHA-256 repository, `pre-push` and the ref gate took git's null object ID for
  a commit** (#232). They compared IDs with SHA-1's 40 zeros; SHA-256's null ID is 64.
  On a protected branch, its first push and a push that deletes it on the remote each
  printed "could not check this push". `git branch -D` of a PR-only branch whose
  `origin/` copy was fetched was refused as a move off it, and deleting a protected
  branch that is not PR-only, its `origin/` copy fetched, printed "<branch> moves to ,
  which no merge brought in". Both hooks now take an ID of all zeros, at any length, as the
  null one. In a SHA-1 repository nothing changes.
- **The agent guard did not see a commit continued across lines between `git` and
  `commit`** (#239). Read line by line, `git \⏎ commit -m x` was `git`, then `commit -m
  x`, so neither the branch policy nor the secret scan ran on it, and an assistant's
  wrapped commit landed on a protected branch that is not PR-only (such as `dev` in this
  repo), where the git hook only warns. An assistant's command that continues a line
  with `\` and names git is now refused, on any branch; the refusal says to write the
  command with no `\` at a line's end, put a long commit message or PR body in a file
  (`-F <file>`, `--body-file <file>`), and write text that only mentions git to a file
  with another tool. Where bash joins a
  line depends on comments, quotes and heredocs, and the guard no longer tries to work
  it out (owner, 2026-12-09). A person is never refused by the guard, which reads only
  an assistant's commands.
- **`pre-push` printed a token in a remote URL whole** (#234 review). 0.29.0's warning
  of a direct commit on a protected branch, "this push puts N commit(s) on <branch> at
  <remote>", and its two "could not check this push" lines printed the remote as git
  gave it; for a push that named a URL carrying a token
  (`https://x-access-token:TOKEN@host/…`, a CI job's shape) that put the token in the
  terminal or the CI log (probed against 0.29.0's hook). 0.30.0 prints the remote
  without a URL's user and password part or its query string, in those lines and in
  the new stop; a named remote (`origin`) prints as before.

### Added

- **Your project's own git hooks keep running** (#111). Installing flight-rules points
  `core.hooksPath` at its own folder, and a project's hooks in `.git/hooks`, a global or
  system folder, or a folder a hook manager set stopped running: 0.29.0's install named them
  once, with a way to keep each, and nothing said so after. Six of flight-rules' hooks
  now load `flight-rules-chain.sh` on line 2: once a clone sets
  `flight-rules.projectHooks`, each runs flight-rules' check, then the project's hook of
  the same name with the same arguments and input, and the project's refusal stops the
  command where git lets a hook stop it (not `post-merge`); a refusal of flight-rules'
  own runs no project hook. `reference-transaction` runs none: git fires it several
  times a commit. Eight pass-through hooks give git a file to run for the other names a
  hook manager uses; each runs the project's hook, or does nothing. An install records
  where git read hooks before (`default`: a global or system `core.hooksPath`, else
  `.git/hooks`);
  where a local `core.hooksPath` named another folder (`.githooks`, husky's `.husky/_`),
  a full install writes nothing there, points `core.hooksPath` at `.flight-rules/hooks`,
  records the old folder and prints the line that undoes it. 0.29.0 refused such a
  folder, or wrote into it. The doctor names the project hooks that run, those that
  would once the key is set, a hook that would run twice, and a missing chain file or
  pass-through; where a hook manager took `core.hooksPath` back (husky does on every
  `npm install`), it gives one ❌ with the plugin's `install.sh` to run and the line for
  the project's setup script. Measured on macOS: about 35–40 ms more per commit with
  nothing to chain, the key on or off; each project hook chained adds its own start
  (`hooks/README.md` measures it). Where a project hook calls flight-rules' hook back
  (a global dispatcher running the repository's hooks), the chain stops within five
  rounds, with one line naming the loop, or, stopped at five with no loop seen, the
  depth; a git command a hook runs still chains, within the same five. lefthook, the
  pre-commit framework and git-lfs were not tried with it, nor Windows;
  `hooks/README.md` → *Your project's own hooks* has the rest.
- **`secret-scan-range.sh`, the secret scan over a range of commits** (#114). The
  agent guard and `pre-commit` judge one commit as it is made; neither reads a commit
  made before the hooks were installed, in a clone that never ran `install.sh`, with
  `--no-verify`, or by a clean cherry-pick, revert, rebase or `git am`. This script
  reads every commit in `<A>..<B>`, everything reachable from `<rev>`, or `--all`, one
  by one, for the six key patterns and any `.env` added, edited or renamed away, and
  reports pattern, commit, file and line, never the value. A merge is read for its
  conflict resolution, and a merge of three or more parents against each parent; a key
  in a binary or a UTF-16 file is found. Exit 0 prints one line with the commits read; 1
  is a finding; 2 is a range it could not read (a shallow clone, a revision not
  fetched, a git that left commits out), never reported clean. `FLIGHT_RULES_GO_AHEAD=1`
  in front of the same command is the person's way through for a reviewed false
  positive. `/pre-merge-check` item 6 runs it in place of its hand-copied pattern list,
  which is gone; the credential-literal check stays in item 6.
  `skills/catalogue.test.sh` holds the three copies of the patterns equal.
  `hooks/README.md` says how a project runs it in its own CI, and that such a scan
  comes after the push.
- **Opt-in rules** (`rules/opt-in/`): a way of working some projects want and others
  do not, applied only where a project names one. `OPT_IN_RULES` in the conf names
  them, and the session-start hook adds each one's body to every session from the
  plugin, after the principles; a name it does not have is said to the assistant, and
  the doctor warns of it. `hooks/conf.example` is the template a first install and
  `install.sh --conf` write (`--conf` without `--from`, run from a project's copy with its
  own `conf.example` beside its folder, writes that file instead; such a copy is taken
  for flight-rules' in the no-conf line and the restore message too; with the hooks
  folder in another checkout, the restore line is then a full install from the copy,
  and each flight-rules hook there that differs from it is replaced, reported only as
  synced): every key the doctor knows, commented out at its default,
  with what it does and the opt-in rules there are. Two ship:
  - **`communication-style-sbar`**: replies in four parts, Situation, Background,
    Assessment, Recommendation, decisions last, each decidable from its item alone, in
    plain language, with a worked example. It builds on `engineering-principles.md` §7.
  - **`code-design`** (#200): 22 rules, CD1–CD22, for the code an assistant writes —
    one definition per fact, failures, partial updates, repeats, deploys, structure,
    names and comments, tests — each saying what goes wrong without it.
- **`/code-design-check`** (#200): checks a change, or a whole codebase, against the
  `code-design` rules, and reports findings by rule ID with a rating (Major, Medium,
  Minor); it changes nothing. It reads the one rules file the session is given, so the
  session, the check and `/dg` hold one text, and says where another copy differs. The
  codebase mode asks first past about 50 files, naming the cost in time and tokens, and
  with nobody to ask does not start. Where a project opts in, `/dg` step 2 sends its
  reviewers the same file.
- **`/mission-ready`, the pre-deployment check** (#177): six checks before a build goes
  where people use it — the commit deployed is the one that passed, the built artefact
  holds no secret, the target has every config name the code needs, a data change has a
  way back and a restored backup, the way back is written before the deploy, and one
  check on the deployed thing afterwards — each reported ✅, ⚠️, ❌, not applicable or
  not checked, with its evidence, before the deploy and after it. It checks and runs no
  deploy; advisory, since no hook sees a deploy. A project's extension gives it its
  targets and commands.
- **A warning when a stamped branch lacks the destination's newest commits** (#182).
  A `pre-merge-check` note vouches for the branch's tip; merged while behind, or after
  the destination moved on, the merge makes a tree nothing tested, and the note gate let
  it through without a word. `commit-msg` now warns, on a merge into a note-gated branch
  whose note passed, how many commits the branch lacks, and the route: merge the
  destination into the branch, test and stamp it there, merge back. The merge goes on.
  It is silent when the branch holds the destination's tip, or, on git 2.38 or later,
  when the merge commits exactly the tree the note tested; where git cannot tell, it
  says so with git's own line.
- **`engineering-principles.md` §4: find out why a thing failed before going round
  it.** When something fails, the assistant looks for the cause, or says what it tried;
  it goes round it only once the cause, or what is still unknown of it, is filed as an
  issue (or put in its report where it cannot file one), or is found outside the
  project and named, and it says what the workaround gives up. Weakening a test or
  check is the person's choice. Warrant: an assistant went round a failing probe on a
  guessed cause, with a restore that would have discarded its own uncommitted work
  (2026-11-27).
- **`/ux` gains eleven rules** (with the sixteen below, the guide goes from 101 rules to
  128): show the common
  options first and the rest by a visible route, at most one level behind the first
  screen (UX-C06); the main task works without a tour (UX-C11); show rather than make
  people remember (UX-C13); on the web, running text keeps lines to about 80 characters,
  line spacing of at least 1.5, and is not justified (UX-V07, WCAG 1.4.8's values, never
  a conformance failure); text meant to be read is not set below the platform's
  published minimum, 12 px on the web by this guide's own floor (UX-V08); on the web the
  main content appears within 2.5 s (UX-S20, Largest Contentful Paint); quantities
  compared down a column are right-aligned and in tabular figures (UX-V09); on a phone,
  nothing essential sits under the browser's toolbar: a scrolling page in `svh`, a shell
  fixed to the screen in `dvh`, not `vh` (UX-V10); a transition lasts as long as its
  move needs, about 100–250 ms for a small one and up to about 350 ms for a large one,
  400 ms only across a large screen, is never at a constant speed, and under reduced
  motion is a fade or nothing, and one started again before it ends turns back from
  where it is, a transition and not a keyframe animation, and a popover grows from the
  control that opened it (UX-V11: the ranges are this guide's, from a demo, within
  Nielsen Norman Group's 100–500 ms); a button's visible
  text says what it does (UX-F28); and interface text is in sentence case, abbreviations
  keeping their capitals, not Title Case or ALL CAPS, a word or two in capitals as a
  design element aside (UX-V12). Each is a rule of thumb. The last five were judged
  from a before-and-after demo, as `sources.md` now asks of a rule that rests on taste.
- **`/ux` gains a visual-craft topic**, `visual-craft.md` (UX-K), fourteen rules of
  thumb on how a finished screen is put together, each judged from a before-and-after
  demo: show the real product, not a chart drawn from no data (UX-K01); a badge says
  something true (UX-K02); no label repeats what sits beside it (UX-K03); italic and
  bold used sparingly, never both, and no one word of a headline accented for looks
  (UX-K04); a headline says what the product is or does (UX-K05); a page that introduces
  something opens with one heading, plainly the largest text (UX-K06); one icon set, its
  weight matched to the text beside it (UX-K07); a rounded box inside another keeps its
  corners concentric (UX-K08); a large heading takes a tighter line height, running text
  keeping 1.5, and capitals a little extra letter spacing (UX-K09); a heading's last
  line does not hold one word (UX-K10); centred by eye where measuring misleads
  (UX-K11); a row that scrolls sideways shows that it
  does, with no fade over its text (UX-K12); a product photo on white blends into a
  light surface, never a dark one (UX-K13); and a small, fixed set in a grid leaves no
  lopsided last row, lists that grow excepted (UX-K14). `perception.md` gains two more:
  an icon that replaces another fades out with a slight blur, a plain swap under reduced
  motion (UX-V13); and a word narrower than the page's text width is never split between
  two letters, however narrow its box, while a string too long for any line, such as a
  URL, still breaks (UX-V14). The topic also says once what any decorative effect must
  still do: carry no content on its own, work without a pointer, pause where it runs by
  itself past five seconds, stop under reduced motion, and leave text readable and
  nothing flashing, each citing the rule that asks it. The guide names no particular
  effect. An audit scores visual craft as an area of its own.
- **`/ux` helps a project set up its theme.** `theme-setup.md`, offered by Build mode
  step 1 where a project has no design record and never required, walks twelve choices,
  UX-T01 to UX-T12, counted apart from the rules as they are choices, not tests: the
  palette; colours in `oklch()`, each one's lightness chosen for its hue and job; one
  accent and one hue per status; greys tinted toward a hue; typefaces, a taller x-height
  for small interface text; where monospace is used; a radius scale; translucent
  dividers but solid field borders that meet 3:1;
  two-layer shadows from one light; a dark theme; how much decoration (none, one or two
  signature moments, or lively); and how a set of features is laid out. Its starting
  values, light and dark, are each measured for contrast, and a pair that fails is never
  offered. What is chosen goes into the design record, which then binds through the
  consistency check. It is not a topic: an audit does not read it.
- **Build mode offers a before-and-after sample** before a visual change goes to the
  person to approve: once per change, not when the change only applies what the design
  record already decided, as `before-after.md` says. A throwaway sample page is deleted
  afterwards and never committed.
- **A `/ux` audit report names the flight-rules version its rules came from**, and, from
  a checkout, its commit. Two audits on different versions compare only with the `/ux`
  rules changed between them named, from this file's entries; a score that moved with a
  changed rule says so.
- **The doctor warns of a Perl-style escape in a branch pattern** (`\d`, `\w`, `\s`,
  `\b`). It compiles, but bash and grep can read it two ways (on macOS bash takes `\d`
  for the letter d, grep for a digit), so the agent guard and the git hooks can disagree
  on the branches it names. The ⚠️ names each escape, with its POSIX form where there is one (`[0-9]`, …).
- **The doctor warns where a hand-wired `session-start-rules.sh` has no
  `.flight-rules/rules/engineering-principles.md`** to inject, and prints the copy.
- **A commit subject is warned of when the commit is made** (#235). Until now only
  `/pre-merge-check` item 8 read it, when the remedy is rewriting the branch: 15 `feat`
  subjects reached `dev`. git's `commit-msg` hook now reads the message git is about to
  record and warns, on stderr, when its first word is not on the list — a person and an
  assistant alike, which sees the warning in its output and amends. It stops nothing.
  What it does not see is in `hooks/README.md`.
- **`CHANGE_TYPES`: one list for branch names and commit subjects** (#235). The words a
  branch name and a commit subject start with were written out in four skills and a
  rule, with no setting. They are now one conf key, default `feature fix refactor test
  docs chore`, read by `commit-msg`, the agent guard (the branch prefixes its
  branch-creation refusal lists), the doctor, `/feature-start`, `/commit`,
  `/pre-merge-check` and `/pr-create`. `hotfix/` branches and `ci:` subjects are always
  allowed beside it. `off` turns the naming checks off. A value that is not a list of
  words is reported by every reader and never guessed at.
- **`pre-push` stops a push that deletes a protected branch on the remote** (#234). On
  2026-12-09 a reviewer's script lost its `cd` and sent `git push origin --delete main`
  from the real checkout; only the host's branch protection refused it, and a host
  without it would have lost the branch. The agent guard refuses that command typed,
  and does not read a script. `pre-push` now stops it whatever asked — `--delete`,
  `-d`, `origin :main`, `:refs/heads/main`, `--prune` — for every protected branch and
  every PR-only one, names the repository it came from, and prints
  `FLIGHT_RULES_GO_AHEAD=1 <the same command>`. Deleting any other branch says nothing.
  The remote is printed without a URL's user and password part or query string.
  Not seen, and said in `hooks/README.md`: a `--mirror` push, for whose deletions git
  gives the hook no line, and a delete through the host's API.

### Changed

- **What a project keeps for flight-rules lives in `.flight-rules/` only** (#201): its
  rules, skill extensions and `master-rules.md` join the conf, the hook copies and the
  worktrees there, and nothing reads `.ai/`: a project that used flight-rules before
  re-installs it (*Upgrading*).
- **`/dg`**: step 5 says what holds up a merge, as under *Upgrading*; step 2 sends the
  `code-design` rules to each reviewer where the project opts in; a wired pre-review
  writes its prompt from checked files (*Fixed*). `/pr-create`'s release step 2b defers
  to step 5, keeping a critical finding the owner's, and step 2a no longer waits on a
  workflow the project marks advisory: a red one is reported in the PR body.
- **`/pre-merge-check`**: item 6 runs `secret-scan-range.sh` and states which copy ran,
  the project's own first; item 0 judges by exit status (*Fixed*); item 18 names
  `.flight-rules/rules/`.
- **`/ux`**: `principles.md` is split into `perception.md` (grouping and layout, a
  phone's screen, pointing, reading text, motion) and `cognition.md` (choice,
  familiarity, memory and attention, judging your own work), each loaded on its own
  triggers, and an ID's letter now names its file: a rule that moves takes a new ID,
  mapped in *Upgrading*, and an ID is never reused. The design record defaults to
  `.flight-rules/docs/design-record.md`, in its own folder so it never lands on a
  project's `docs/design.md`; `DOCS_DIR` moves the folder. UX-S01's worst-case content
  now includes the short and odd — a one-letter name, a count of exactly 1, a missing
  optional value, translated text — entered where the real data enters, never typed into
  the page. Build mode's passes may use browser automation; the 320 px pass reads UX-V10
  from the code, which emulation cannot show, and the passes check motion's computed
  durations and easing (UX-V11). A task that puts a button anywhere loads `forms.md`,
  for UX-F28, and one that words a label, button, heading or menu item loads
  `perception.md`, for UX-V12. UX-V01, proximity, adds that a heading sits closer to
  what it introduces than to what came before it. Visual taste is the project's, chosen
  once into its design record, above the floor UX-A08, UX-V07 and UX-V08 set; the guide
  no longer leaves it to a design skill. The record's Tokens hold each colour's measured
  contrast pairs, its borders and shadows; its Patterns, each signature moment and where
  it appears. A page that sells or signs up has one call to action (UX-C02).
  `sources.md` says a rule goes in the file its subject belongs to, within the 150- and
  200-line limits, never placed elsewhere to fit.
- **A full install replaces a file that is not flight-rules' under one of its hook
  names, and keeps it** as `<hook>.orig`, the first free name, saying so; 0.29.0
  refused the install. The sync (`--stale-only`) still leaves such a file alone and
  names it, and refuses to write when the chain file in place is not flight-rules' or
  cannot be read, printing the `mv` that clears it.
- **`/rules-sync`** maps `rules/opt-in/`, lists a rule the conf names as adopted with
  nothing to sync, and for one the session-start hook cannot reach prints its copy and
  says a copy alone does not opt in.
- **`rules/multi-ai-setup.md`**: the layout puts a project's rules, skills and
  `docs/` in `.flight-rules/`, beside what flight-rules keeps there.
- **The plugin's description** names all eleven skills, and starts "Beta.".
- **A subject may carry `!` before its colon** (`refactor(hooks)!:`), for a change
  those who use the project must act on; optional, never in place of the *Upgrading*
  note. **git's `Reapply "…"` subject passes**, as `Revert "…"` does: item 8 refused it
  (#235). **So do git's own merge subjects** (`Merge branch '…'`, `Merge remote-tracking
  branch '…'`, `Merge tag '…'`, `Merge commit '…'`, `Merge pull request #…`, `Merge
  <url or path>`): item 8 refused the merge of the destination its own item 0 asks for.
  A hand-typed `Merge …` is not one, and a `fixup!`, `squash!` or `amend!` commit, which
  `commit-msg` lets through, is refused by item 8 until it is squashed.

### Changed — this repo

- The Situation, Background, Assessment, Recommendation headings ship as the opt-in
  rule `communication-style-sbar`; `AGENTS.md` points at it, and this repo's conf sets
  `OPT_IN_RULES=communication-style-sbar code-design`.
- `MISSION.md` names opt-in rules beside the guides, gives question 2 a narrower test
  for them, and says a project's flavour lives in its extension files and its own
  rules.
- `AGENTS.md`: *How a rule gets in* 1(c) covers an event in a history its owner does not
  publish; a release runs `/code-design-check` on its diff; a release review asks the
  owner each minor finding; the Google top tier is Gemini 4 Hydrogen. This repo's own
  skill extensions moved to `.flight-rules/skills/`, and `/dg` here runs an Antigravity
  pre-review through a checked script, `prereview/agy.sh`, with its own suite.
- CI runs the new suites (`chain`, `secret-scan-range`, `agy`), and a secret scan over
  each push to `main` or `dev` and each PR, in a workflow of its own, advisory, never a required check, so a
  reviewed false positive leaves `hook tests` green. CI's syntax check reads
  `prereview/` and the root's scripts too. `pre-commit-check`'s, `ref-gate`'s,
  `merge-gate`'s and the doctor's suites no longer read the machine's git config, so its global hooks
  no longer run in them, and a whole-kit mutation
  run's baseline, Linux leg and control run every suite. `docs-consistency.test.sh`
  fails when a tracked file other than this one names the old folder again, checks conf keys against the code that reads them, in files git
  tracks only, and runs the CI scan's choice of range; `catalogue.test.sh` checks the
  `code-design` IDs, the `/mission-ready` items' sources and the three copies of the key
  patterns, that a guide's audit scores every topic file's letter, and counts a guide
  file's last line when no newline ends it. Its guide size limits rise from 0.29.0's
  120 lines for `SKILL.md` and 150 for a topic file to 150 and 200 (owner, 2026-12-09),
  when a review fix could not fit without cutting other rules' words. The suites
  share one UTF-8 locale picker.
- `UPSTREAMS.md` and `ATTRIBUTIONS.md` pin and credit the sources of `/mission-ready`,
  the new `/ux` rules, `code-design`'s CD13 and UX-S01's worst-case content, and record
  a warrant for `/pre-merge-check` items 7, 11 and 14 (#150). `/upstream-check` judges a
  change in a `/mission-ready` source item by item. `ATTRIBUTIONS.md` credits SBAR,
  which `communication-style-sbar` is named for, and the release's upstream check
  re-pinned `mattpocock/skills` and `emilkowalski/skills` (the files read unchanged)
  and updated three links that had moved.
- Corrections to the record: 0.29.0's entry called the four reply headings "this
  repo's own convention, not the shipped rule"; since 0.30.0 they ship, as the opt-in
  rule `communication-style-sbar`. Commit 6e69499 called its edit of `/pr-create` step
  2b a weakening; it restrains the assistant more, so it widened the rule.

## 0.29.0 — 2026-11-16

Every stop now prints the one command that goes ahead anyway —
`FLIGHT_RULES_GO_AHEAD=1` in front of the command that finishes what was stopped — so
flight-rules never blocks the developer; it is the person's to run, and the agent guard
refuses an assistant's command that sets it. New branches start from the local
integration branch, with origin's work pulled into it first, so a merge made here and
not yet pushed is in them; the routes the hooks print when they refuse now say the
same, and work in every layout they were tried in. A `pre-merge-check` note now has to
show the check ran. A direct change to a protected branch that is not PR-only is warned
of, never refused, at the move and at the push. What flight-rules keeps in a project
moves from `.ai/` to `.flight-rules/`. A first guide ships: `/ux`, read only when an
interface is built, changed or audited.

### Upgrading

**Git hooks changed** — `commit-msg`, `pre-commit`, `pre-merge-commit`, `pre-rebase`,
`post-merge`, `reference-transaction` and `install.sh` — **and there is a seventh,
`pre-push`**. Sync them, as for 0.28.0:
`HOOK_SYNC=auto`, or `install.sh --stale-only`, copies `pre-push` in beside the others,
and `install.sh` now refuses a set without it. The agent guard and the session-start
hooks and the doctor arrive with the plugin.

**What flight-rules keeps in a project moved from `.ai/` to `.flight-rules/`** (#153):
the conf is `.flight-rules/conf`, the committed hook copies are `.flight-rules/hooks/`,
and the default worktree folder is `.flight-rules/worktrees/`. `.ai/skills/`,
`.ai/rules/` and `.ai/master-rules.md` stay where they are. The conf and the hooks
keep working before a project moves: every hook and skill reads `.ai/flight-rules.conf`
where the new conf is absent, `core.hooksPath` goes on naming `.ai/hooks` and the sync
updates the copies there until the moved set exists beside them, and a fresh clone's `install.sh` wires them there. The
worktree folder does not fall back: a project on the default puts its next worktree in
`.flight-rules/worktrees/` (below). To move:

- **The conf**, in two steps, like the hooks: a 0.28.0 hook or plugin reads only
  `.ai/flight-rules.conf`, and finding none falls back to its built-in defaults without
  a word — a custom branch pattern, the note gate, `PROTECTED_BRANCHES=off` undone. On a
  branch, `mkdir -p .flight-rules && cp .ai/flight-rules.conf .flight-rules/conf`, and
  commit both; 0.29.0 reads the new file, 0.28.0 the old. Later, once the committed
  hook copies are 0.29.0's and every clone's plugin is on 0.29.0, on a branch: `git rm
  .ai/flight-rules.conf`. Until then a change to the policy goes in both; the doctor
  says which file it read, and when the two differ.
- **The hooks**, in three steps, so that every checkout runs hooks throughout — the old
  folder's until the setting changes, the moved ones after. `core.hooksPath` is one
  setting for a clone and all its worktrees, and resolves in each. On a branch, `mkdir
  -p .flight-rules && cp -R .ai/hooks .flight-rules/hooks`, commit and merge it; the old
  folder gates that merge. Then, once every checkout and the local integration branch
  have the copy — each by its branch's usual route: a pull, the integration branch
  merged into a work branch, the PR of a branch that moves only by PR; the doctor names
  any checkout without it, and the local integration branch, and prints the command only
  then — in every clone, `git config core.hooksPath .flight-rules/hooks`. A checkout
  without the copy then runs no hooks: the doctor, there or in any checkout that has the
  copy, names it and how the move reaches it, with the setting that runs the old folder's
  hooks meanwhile. Then, on a later branch,
  `git rm -r .ai/hooks`. A clone left naming the old folder — gone, or still there with
  something left in it — is told by the doctor, with the command. A
  `.claude/settings.json` that `exec`s `.ai/hooks/agent/…` is changed with the copy.
- **The worktrees**: a project that sets `WORKTREE_DIR` changes nothing. One on the
  default either sets `WORKTREE_DIR=.ai/worktrees` to stay, or adds
  `.flight-rules/worktrees/` to `.gitignore`; worktrees already made stay where they
  are, and the session-start reminder still lists the merged ones there. The doctor
  says so until `.gitignore` covers the new folder or `WORKTREE_DIR` is set — a ⚠️, so
  to the assistant at session start and on the full report, not on the screen; and
  `/feature-start` names the line when it makes a worktree in a folder not ignored.

**A project with its own `pre-push`** (git-lfs installs one) renames it
`pre-push.local` first. flight-rules' `pre-push` runs it after its own check, with the
same arguments and input, and its exit status decides the push — as `pre-commit` runs
`pre-commit.local`. Until it is renamed, `install.sh` refuses and prints the `mv`, the
sync leaves it alone and names the rename, and the doctor says it does not look like
flight-rules' hook. A first install that finds one in `.git/hooks` names it, with the
way to keep it. The doctor also names a missing `pre-push`, and a `pre-push.local` that
is not executable, which `pre-push` skips without a word.

**Every `pre-merge-check` note made before this release is refused once** (#107). The
note gate now takes a note only when its `passed:` line names the tree of the commit
being merged and it has a `ran:` line. Run `/pre-merge-check` again on any branch
stamped before the upgrade. A developer working alone writes both by hand, with `-f`
over the old note (`hooks/README.md` → `commit-msg` has the command), or goes ahead with
the command the refusal prints, which the merge's trailer records.

**New branches are cut from the local integration branch** (#125), once origin's
commits it lacks are pulled in; before, from `origin/<integration branch>`. A project
that merges only by PR loses nothing: its local branch fast-forwards to origin's. One
that wants branches cut from origin's says so in its own rules, which override; the
hooks' printed routes still name the local branch until a switch exists (#141).

**Rules changed**: `rules/git-worktree-workflow.md`, `rules/multi-ai-setup.md`, and
`rules/engineering-principles.md` — injected into every session — which now opens with
a `trigger: always_on` header for Antigravity (the session-start hook strips it before
injecting), and changes three things an assistant does: it never takes the way through
a stop prints, even when told to go ahead; it does not push to a protected branch
unless the person asks in that session or the project's own written rules do; and a reply that reports work or asks for a
decision assumes the reader remembers none of the earlier context and ends with the
decisions it needs, each decidable alone, last (§7), with no two of its lists sharing a
numbering — the Situation, Background, Assessment, Recommendation headings are this
repo's own convention, not the shipped rule. A project that copied them runs `/rules-sync` to fold the changes in; one
that reads the plugin's copy needs nothing.

**Skills changed**: `/commit`, `/dg`, `/feature-start`, `/pr-create`,
`/pre-merge-check` and `/rules-sync`, and a new one, `/ux`. Plugin users need do
nothing; a project that copied one into `.ai/skills/` runs `/rules-sync`.

**Antigravity users reinstall the plugin** to have the principles loaded into every
session. **Codex users** may add the `SessionStart` entry in README → Consuming. In
neither tool does the doctor run, so the git hooks are wired by hand there; the README
says how.

**What an adopter set that behaves differently:**
- `PR_ONLY_BRANCHES`: a branch it names is no longer deleted by the agent guard, nor
  offered for deletion by `post-merge`, when `PROTECTED_BRANCHES` leaves it out (#128).
  A project that deletes a local PR-only branch on purpose runs the delete itself, or
  sets `PR_ONLY_BRANCHES` so it no longer names it.
- `PROTECTED_BRANCHES=off` (or `none`) also turns off the new warnings. With
  `PR_ONLY_BRANCHES=off`, `main` is warned of as `dev` is, where before nothing was said.
  It does not turn off the agent guard's refusal of a command that sets
  `FLIGHT_RULES_GO_AHEAD`, which holds in any repo, on any branch.
- `FLIGHT_RULES_GO_AHEAD` exported in a shell passes every stop there; the doctor
  reports it as a ❌. Only the value `1` counts.
- `.cursorrules` and `.windsurfrules` are gone from `multi-ai-setup.md`'s layout; a
  project that has them keeps them working. `AGENTS.md` is the one to add, and
  `GEMINI.md` for Gemini CLI.

### Fixed

- **A hand-written note passed the note gate** (#107). It took any note beginning
  `passed:` as proof that `/pre-merge-check` ran, and an assistant wrote that note by
  hand 12 times. `commit-msg` now needs the merged commit's tree on the `passed:` line
  and a non-empty `ran:` line. Otherwise it refuses under "THE NOTE DOES NOT SHOW THE
  CHECK", naming what the note lacks — no tree, a tree that is not a full, lowercase
  hash, no space before `tree:`, or no `passed:` line at all, which before fell through
  to the generic box (#124) — and prints the `/pre-merge-check` route and the one for a
  person working alone. It still cannot tell a hand-written note from a real run: it
  stops the bare shortcut, and a note carried onto a commit it never checked.
  `session-start` and `/feature-start` count a branch as waiting to merge only when the
  gate would take its note.
- **A new branch missed merges not yet pushed** (#125). `/feature-start` cut it from
  `origin/<integration branch>`, so a developer who keeps merges local until a release
  could not branch a fix to one of them. Step 4 now runs `git pull --ff --no-rebase
  origin <integration branch>` in the checkout that has it and cuts from the local
  branch: behind, it fast-forwards; ahead, nothing moves; diverged, it merges its own
  upstream, which `commit-msg` lets through when clean. A merge already in progress
  there stops the step before the pull, as the person's. A pull that fails stops and
  shows git's output; the skill aborts nothing and never stashes or touches the
  person's edits. A branch tracking nothing gets its upstream set first.
- **The route the agent guard and the ref gate print built on a stale base.** The
  guard's refusal of a commit on a protected branch or a branch made in place, and the
  ref gate's refusal on a PR-only branch, printed `git fetch origin` and `git worktree
  add … origin/<integration-branch>`. They now print the base `/feature-start` 4 uses,
  for where the branch is: checked out at the repo root, the pull there; in a linked
  worktree, `git -C <that path> pull …`; missing, `git branch --track` from origin's;
  checked out nowhere, a fast-forward only if origin's has anything new, which git
  refuses when the two have diverged, the branch was never pushed or origin is
  unreachable. The guard reads `INTEGRATION_BRANCH` from the conf, in place of a
  placeholder, and the ref gate now prints the `cd` to the repo root.
- **The printed route is one chain, from its first `cd` to its last**, so a `cd` that
  fails, a fetch with the network down, or any refusal stops it before a branch is cut
  off a stale base or in another repo. It pastes into interactive zsh, the macOS
  default, as into bash: no command row carries a `#` or an apostrophe. It cleans up
  nothing for the person: a failed pull is left to them, and it never says to abort a
  merge. A worktree that held the branch and is gone from its path is named, with
  `git worktree repair` if it was moved and `git worktree prune` if it was deleted, for
  the person to choose — a prune clears every worktree git cannot find, so one that was
  moved lost its staged work. One whose `.git` file alone is missing gets the repair,
  which keeps its staged work. `/feature-start` 4 and the rules say the same.
- **The guard's `python3` fallback ran a project's `json.py`.** With no `jq`, the guard
  parsed its input with `python3 -c`, which imports from the working directory first, so
  a `json.py` in the project ran in place of the standard library's, and every git
  command was then denied as unreadable. It runs `python3 -I` now.
- **The session-start header could arrive garbled** without `jq`, under a non-UTF-8
  Linux locale: `python3` was given it as an argument. It goes on stdin with the rules
  now (#140).
- **`post-merge` printed the feature-merge block on a fast-forward pull of a merged
  PR** (#131), and "Earlier merges left …" on every such pull while cleanup was pending,
  so a project that promotes by PR saw it on every pull. It now reads the reflog: a
  fast-forward prints nothing. The note file is still written.
- **A PR-only branch was offered for deletion, and the guard let the delete through**
  (#128), in a project whose `PROTECTED_BRANCHES` left out `main`, which is PR-only by
  default. `post-merge` now reads `PR_ONLY_BRANCHES` too, so merging `main` in is the
  back-merge it is and prints nothing, and the guard refuses `git branch -d` or `-D` of
  a PR-only branch. Both stand down with `PR_ONLY_BRANCHES=off` or `none`, or
  `PROTECTED_BRANCHES=off`. A `PR_ONLY_BRANCHES` that does not compile keeps every
  branch from deletion until it is fixed, and the guard's block names it. A `main` that neither names is a branch like any other:
  merging it into the integration branch prints its cleanup lines, where before it
  printed nothing.
- **The hook sync told an adopter to mark its own hook adapted.** On a `pre-commit` or
  `pre-push` with no flight-rules marker — a linter's, git-lfs's — `install.sh
  --stale-only` said to add `# flight-rules: adapted`, which would have kept
  flight-rules' hook out for good. It now names the rename to `.local`.
- **`git fetch origin main:main` was refused** (#145) when it brought `main` to exactly
  origin's new commit: the ref gate compared `main`'s new value with `origin/main` as it
  was before the same fetch moved it. It now accepts a value on the upstream's new value
  in that transaction.
- **The doctor read `PROTECTED_BRANCHES=off  # trunk only` and `'off'` as patterns**
  (#127), and beside its ⚠️ that protection was off printed a ✅ about a derived note
  gate; `none` was not handled there. It now reads the conf with the hooks' own reader.
- **Under bash 5.3, a branch pattern that does not compile brought a warning of bash's
  own** (`invalid regular expression`) ahead of what the hooks say of it, on the
  terminal and on the session-start hook's stderr. The git hooks, the agent guard and
  `session-start` now keep it off stderr, as the ref gate's greps already did; what they
  decide is unchanged. Found when CI's Ubuntu runner moved to 26.04.

### Added

- **Every stop prints its way through** (#151, #152). The secret scan (a secret found,
  or a scan that could not read), the PR-only gates, the rebase gate and the note gate
  each print `FLIGHT_RULES_GO_AHEAD=1` in front of the command that goes ahead; before,
  the secret scan and the PR-only gates had none, and the note gate's route for a person
  working alone was a note written by hand. Where a refusal leaves an operation
  half-done, the command printed is the one that finishes it: `git commit --no-edit` for
  a merge, `git cherry-pick --continue`, `git am --continue`, `git rebase --continue`,
  `git revert --continue` (a revert of several commits: `git commit --no-edit` first).
  Going ahead is said on the screen every time, with what was passed, and a merge taken
  past the note gate or the instruction check records it in its `Merge-authorisation`
  trailer: past the instruction check, `went ahead (FLIGHT_RULES_GO_AHEAD)`; past the
  note gate, `went ahead with no pre-merge-check note (FLIGHT_RULES_GO_AHEAD)`, or `went
  ahead past the note gate:` and the cause its box named (a note that did not check
  this merge, a note the gate does not take, a catch-up, a merge git could not check). `pre-commit.local` still runs. The
  instruction check's own route, `FLIGHT_RULES_MERGE_AUTHORISED=1`, is unchanged.
- **The agent guard refuses an assistant's command that sets `FLIGHT_RULES_GO_AHEAD`**
  (#155) — in front of a command, after `env` or `export`, quoted or not — on any branch,
  in any repo, with the branch policy off. The refusal gives the person the command to
  run themselves. Text that names the variable with a value is refused too: the guard's
  accepted trade on prose.
- **`/ux`, a first guide** (#154, #159, #167): interface guidance, read only when an
  interface is built, changed or audited; a project that never calls it pays only its
  description. 101 rules in four topic files — accessibility (WCAG 2.2 A and AA, with the
  criteria it does not cover listed), states, forms and basic UX principles — each
  labelled a standard, a finding or a rule of thumb, what a standard rule asks beyond
  its criterion marked as practice, and `sources.md` mapping every source to its rules.
  It loads only the topics a task needs, and keeps the project's design record
  (`.ai/design.md` by default), starting it with the project's first interface. A build
  is reviewed against evidence that can show each rule, with set passes — Tab through
  the main task, Back and reload, no hover, 320 px, 200% zoom, each state forced, the
  longest content, reduced motion — each reported done or not checked; the report gives
  the evidence for what the eye cannot judge and a short script for checking by eye.
  A finding is rated by its effect: Major if it stops a person, keyboard and
  screen-reader users included, or loses their work or money; a failed criterion is
  never below Medium. `audit.md` audits an existing interface and changes nothing unless
  asked: the main task walked first and every screen named, one 0–5 score per area
  worked out from the findings register and shown with its counts, an area mostly
  unchecked left unscored, and no total across areas. Rule IDs carry the guide's
  prefix — `UX-A01`, `UX-F01` — so they never read as a reply's actions (A1…) or
  decisions (D1…); the IDs UX-P14, UX-P17, UX-P19 and UX-S07 are unused and are never
  reused.
- **`rules/multi-ai-setup.md` principle 6** (#156): where a project names which models
  plan and review and which implement, the planning model stops at the plan, hands the
  work over through an issue carrying it, and reviews what comes back. In a review, the
  top tier's part is the cold, independent read; the debate runs on the tier below by
  default.

- **A warning of a direct change to a protected branch that is not PR-only** (#115,
  #144). A plain commit on `dev` passed every git hook: a probe script that lost its
  `cd` committed on local `dev`, inside a script the agent guard never read. The ref
  gate now warns when such a branch moves to a commit that is not on its upstream, not
  a merge made on it, not a value its own reflog has held, and not on `origin/<a PR-only
  branch>`: a commit, an amend (of a merge too), a cherry-pick, a revert, a squash, a
  fast-forward or `branch -f` onto it. The new `pre-push` warns when a push puts commits
  on a protected branch that no merge brought in, naming up to five and counting the
  rest. Both name the commit and say the move or push goes ahead. A merge, a pull, an
  undo or redo of a local merge, `git fetch origin dev:dev`, a normal push of `dev`
  after local merges, and `/feature-start`'s push of `main` into `dev` say nothing.
  What they do not see — output sent to `/dev/null`, `git push --no-verify`, a branch
  with no upstream, a branch's first push, an amended merge at the push, a remote not
  called `origin` — is in `hooks/README.md`.
- **Codex and Antigravity installs**, in README → Consuming: how to install the plugin
  from a clone, what each gets, and how to wire the git hooks by hand. Antigravity
  converts the plugin and now loads `engineering-principles.md` into every session;
  before, it got the skills and nothing else. Codex runs no plugin hooks; the README
  gives a `SessionStart` entry for `~/.codex/hooks.json` that injects the principles
  from the newest installed version and does nothing without the plugin.

### Changed

- **Where flight-rules keeps its own files in a project**: `.flight-rules/`, not `.ai/`
  (#153) — the conf, the hook copies, the worktrees. `.ai/` is a name another tool, or
  the developer, may already use; what is left in it is the project's own rules and
  skill extensions. The hooks, the skills and the docs name the new places; a refusal
  that says where the policy is set names the conf it read. *Upgrading* has the moves.
  The doctor checks them: a conf or hooks left in the old place, `core.hooksPath` left
  naming `.ai/hooks` however spelled, a pre-conf guard copy in either folder, and a
  worktree folder `.gitignore` does not cover; its update hint names the conf the
  project has. The session-start reminder lists merged worktrees in `.ai/worktrees/` as
  well as the configured folder.
- **`/feature-start`**: step 4 pulls into the local integration branch, as above, and
  step 6 cuts from it. A `hotfix/` branch now needs the person's approval as urgent
  (#143): without it the skill creates nothing and names `fix/` as the route; with it,
  the branch is cut from `origin/main` with `--no-track`, and an issue is filed saying
  it bypassed the integration branch, which its PR links (`/pr-create`).
- **Commit prefixes**: `ci:` is allowed, for a change to the CI; a prefix may carry a
  scope, `fix(hooks):` (#139); and git's own `Revert "<subject>"` passes as it is
  (#136), since the rule's route for a bad merge is a revert. In `/commit`,
  `/pre-merge-check` item 8 and Required 3.
- **`/pre-merge-check`** stamps the tree it checked and one `ran:` line per command,
  with its exit status and last line, single-quoted. Uncommitted changes get a ⚠️ row:
  the stamp vouches for the commit, but the tests ran with those edits on disk. Items 17
  and 18 read `AGENTS.md` beside `CLAUDE.md`.
- **`/diagnose`** step 6: the regression test is seen to fail without the fix, and a red
  got by breaking code or a fixture on purpose is trusted only once `git diff` shows the
  break landed (from `mattpocock/skills`, re-pinned).
- **`/dg`** steps 2 and 3: a reviewer's probe runs in a scratch directory it made, in
  the same script as its git commands, never in the repository under review, and stops
  after `git init` unless git's repository is the one it made there. The header names
  every pre-reviewer that counts, joined by ` · `, and, where tiers are named, marks
  one below the top tier `(<model>, below the top tier)`; every pre-review's IDs carry
  a prefix naming its reviewer. Where a project names its tiers, step 3 also says
  which runs which part: by default the pre-review on the top tier, the personas on
  the tier below, their model named in the header (`> Personas:`). With no tiers
  named, the split does not apply: each part runs as before.
- **`rules/git-worktree-workflow.md`**: a new section, *Which branch new work starts
  from*, which Required 8 points to; a revert of a merge not yet pushed is cut from the
  local branch, since origin's lacks it (#143); a hotfix only with the person's
  approval, from `origin/main` (#143); Forbidden 1 says how each layer enforces it,
  warnings included; Forbidden 8 says the two clean merges `commit-msg` has always let
  through — a back-merge of a PR-only branch's tip, and the merge of a branch's own
  upstream when the two have diverged — need no instruction and carry no trailer; the
  Enforcement section points at `hooks/README.md` → *Git hooks* in place of a summary
  that still said five hooks.
- **`rules/multi-ai-setup.md`**: the layout's pointer files are `CLAUDE.md`,
  `AGENTS.md`, `GEMINI.md` and Copilot's; `.cursorrules`, which Cursor's docs call
  legacy, and `.windsurfrules` are gone. Gemini CLI reads `GEMINI.md`, not `AGENTS.md`,
  by default.
- **`commit-msg`'s back-merge exemption** no longer looks up `origin` ignoring case.
  A hand-typed `^MAIN$` with a hand-made `MAIN` now lands as a back-merge when origin
  has no `MAIN` or has one holding the commit, and a stale `origin/Main` beside
  `origin/main` no longer blocks a real back-merge of `main`; every state that code
  handled was made on purpose. Under a `GIT_TRACE*` variable, the could-not-check box may
  quote a trace line as git's error.
- **`hooks/README.md`** says the guard's open gap: a redirect written against a git
  word, `git commit>/dev/null`, hides that word from it (#138). 0.28.0 had the same gap.
  The README and `hooks/README.md` lose stale counts and histories the CHANGELOG and
  tests already carry.

### Changed — this repo

- `AGENTS.md` holds how work is done here; `CLAUDE.md` and `GEMINI.md` import it and
  `MISSION.md`. It names this repo's planning and implementing models, and which runs
  each part of `/dg`, and holds the Situation, Background, Assessment, Recommendation
  reply headings §7 no longer ships.
- `MISSION.md`: a stop that prints its way through is not a block, and flight-rules
  never blocks the developer; the person runs the way through, an assistant leaves it to
  them; guides sit beside the core, costing a project that never calls one its skill
  description. The catastrophe of a commit on a protected branch is narrowed to what the
  hooks do: anyone's on a PR-only branch, an assistant's on any; a person's commit on
  another protected branch is warned of, not stopped. It carries no issue numbers.
- `UPSTREAMS.md` pins the sources `/ux` adapts and `ATTRIBUTIONS.md` credits them;
  `/upstream-check` checks a W3C spec or a web page, which has no ref, by its date, and
  judges a change to a `/ux` source rule by rule through `skills/ux/sources.md`.
- A release PR into `main` must carry an `## Upstream check` section and a clean
  mutation stamp of its head commit, written by the new `mutation/` kit and checked by
  CI; the test suites share one harness and had duplicates cut, and each gap the mutants
  found was closed or recorded as a known survivor (`survives: not held` in
  `mutation/mutants.py`).
- A whole-kit mutation run first runs the suites once on Linux, in Docker's ubuntu
  image, and stops before any mutant unless they pass: CI sees `dev` only once it is
  pushed, and 0.29.0's Ubuntu 26.04 failures surfaced on the release PR after a
  stamped run. With no Docker it stops and prints `MUTATION_LINUX=skip` to go on.
- `mutation/run.sh --status` reports how far a run has got: phase, progress, results
  and unexpected survivors so far, rate and time left, the machine, and a breakdown by
  file and suite. A run prints a one-line form of it every ten minutes.
- A whole-kit mutation run is made on the release commit: the tip of local `dev`,
  with nothing changed and origin's `dev` in it. Otherwise it stops before its baseline
  and prints `MUTATION_ANY_COMMIT=1` to run anyway.

## 0.28.0 — 2026-10-30

Each refusal, step and rule was re-checked against what flight-rules is for. What had no failure behind it is gone,
what was refused for no reason is allowed, and what a slip could still get through is
closed.

### Upgrading

**Git hooks changed** — `commit-msg`, `pre-merge-commit`, `pre-rebase`, `post-merge`,
`reference-transaction` and `install.sh` — so sync them, as for 0.27.0. The agent guard arrives with the plugin.

**`pre-rebase` now refuses a rebase of every protected branch**, not only a PR-only one
(#118). A project that rebases a protected branch on purpose — its `dev`, say — takes it
out of `PROTECTED_BRANCHES`, and that drops more than the rebase refusal there: the
agent guard's refusal of commits and destructive commands, the `checkout -b` rule, and —
unless `NOTE_GATED_BRANCHES` is set — the `pre-merge-check` note gate, whose default set
is derived from `PROTECTED_BRANCHES`. To keep the note gate, set `NOTE_GATED_BRANCHES`
(`^dev$`, say). A PR-only branch's rebase was refused before and still is. A `git pull`
with `pull.rebase=true` on a branch that is only behind still fast-forwards, and runs
no hook; on one that has diverged from its upstream, the merge the refusal prints, `git
pull --no-rebase`, needs no note when it merges cleanly.

**A merge into `dev` whose conflict was resolved in place is refused now, stamped or
not.** A stamped branch passed as "verified", and a `git merge main` as "already
reviewed", though nothing tested the resolution. A clean merge passes as before. A
conflicted one is resolved on a branch — `dev` merged into the feature branch, or `main`
into a branch cut from `dev` — tested and stamped there, and merged back; the box says
so. The check needs **git 2.38 or later** (`git merge-tree --write-tree`): on an older
git, a back-merge of `main` needs a note, and a stamped merge lands with a warning that
nothing checked it. On a newer git, a merge the check fails on is refused with git's
error and both ways on.

**Rules changed**: `rules/git-worktree-workflow.md`. A project that copied it runs
`/rules-sync` to fold the changes in; one that reads the plugin's copy needs nothing.

**Removed:**
- `rules/dependency-lockfile.md`. A project that copied it keeps its copy; `/rules-sync`
  lists it as local-only.
- `/upstream-check` from the plugin. It checks the sources flight-rules adapts from, so it
  maintains this repo only, and lives here.
- `CLEAR_AI_CONTEXT`. Set, it is ignored: `post-merge` deletes no conversations.

**A project that copied `/dg` or `/pr-create` into `.ai/skills/`** copies the files now
beside them: `dg/pre-review-cli.md`, `dg/comic-page.md`, `pr-create/stacked-prs.md` and
`pr-create/release-pr.md`. `/rules-sync` names each one, with its `cp` command. Plugin
users need do nothing.

**Retired numbers**: `/feature-start` step 2 and `/pre-merge-check` item 16 are retired
and keep their numbers, so the steps after them do too. A project extension that cites
either now points at a retired slot.

### Fixed

- **A rebase of `dev` by hand was refused by nothing** (#118). The agent guard refused
  it, but `pre-rebase` covered PR-only branches only. It now refuses any protected
  branch, read as `commit-msg` reads the pattern, and names the branch even when given
  as `refs/heads/dev` or `heads/dev`. The route it prints is a merge (`git pull
  --no-rebase`), or a rebase of the feature branch. The note gate passes that merge
  without a note when it is git's clean merge of exactly the tip of `origin/<the
  branch>`, its upstream: a branch only behind reaches the same content by a
  fast-forward, with no gate. Before, on a `dev` with local merges not yet pushed, the
  printed route met a second refusal whose route did not fit.
- **A conflict resolved in the merge into `dev` landed untested.** A passing note and
  the back-merge exemption vouched for the incoming commit, not for what the merge
  committed. They, and the new own-upstream exemption, now hold only for git's clean
  merge (`git merge-tree`); the refusal prints the route for a conflict.
- **A plain `git pull` that only caught up was refused as a merge.** `merge.ff false`
  turns it into a merge commit, and the gates refused it with a route for a feature
  merge, under the title "pre-merge check required". They now name it as a catch-up and print `git merge --abort` and `git pull
  --ff-only`. `pull.ff` is not the fix: with it set, `git pull . <branch>` fast-forwards
  the integration branch past the note gate.
- **The note gate's route needed an assistant.** It named only `/pre-merge-check`; it
  now also says what a developer working alone does: run the checks, then record the
  note (flight-rules' `hooks/README.md` has the command; a copy-in project has the hooks,
  not the README).
- **`post-merge` repeated everything on every merge and pull.** After a feature merge
  it prints what that merge left — its worktree, what runs from it, its branch — and one
  line counting what earlier merges left. A pull, a fast-forward or a back-merge prints
  nothing. A back-merge of a released branch not called `main` is recognised too, and
  a merge whose message names no branch (`git merge -m …`) is named by the branch at the
  merged commit. Its note file goes in the clone's `info/exclude` once, so it never shows
  as untracked — unless the project tracks it, when it is left alone.
- **`none` was a pattern to the git hooks.** The agent guard, `session-start`,
  `post-merge` and the doctor read `PROTECTED_BRANCHES=none` as `off` (the doctor
  `PR_ONLY_BRANCHES` and `NOTE_GATED_BRANCHES` too); the git hooks read it as a branch
  name. They now read it as `off` for all three keys.
- **The post-merge note offered `git branch -d main`** as just merged after a back-merge
  of `main`. A protected branch is never listed now.
- **Unstaging and untracking were refused on a protected branch.** The guard now allows
  `git restore --staged` and `git rm --cached` there, in their plain form only (a short
  list of options that touch no file, plain paths, nothing wrapped around them).
- **Dropping a stash was refused on a protected branch, and nowhere else** (#118). A
  stash belongs to the repository, not the branch. The guard no longer refuses it;
  discarding work an assistant did not make still needs a person's yes
  (`engineering-principles.md` → Stops).
- **`/feature-start` pushed to a protected branch.** When `main` held commits the
  integration branch lacked, it ran the fast-forward push itself. It now prints it for
  the person.
- **`commit-msg`'s "who asked" box** has a line for a person merging their own branch.

### Changed

- **Skills stop less.** `/feature-start` notes uncommitted edits in the main checkout in
  one line and goes on, instead of stopping; it no longer stops on a stash. `/pre-merge-check`
  no longer warns above ~20 commits. None had a failure behind it (#119).
- **Skills load less.** What only some runs read now sits in a file beside the skill:
  `/dg`'s contract for a wired pre-review CLI and its comic page, and `/pr-create`'s
  stacked PRs and release steps. A feature PR's `/pr-create` loads 961 words, down from
  1,890; `/dg` loads 3,521, down from 4,168, plus 513 when a wired CLI runs.
- **`/pre-merge-check`**: item 4 type-checks the destination in a detached worktree;
  item 21 stops what the checks or this session started, and names — does not stop —
  anything else.
- **`rules/git-worktree-workflow.md`**: a revert is made on a branch cut from the
  branch being reverted, not in place; a merge into the integration branch is never
  made from a worktree, while merging it into a feature branch belongs there; Required
  8 matches `/feature-start` step 4; its preamble no longer states how the playbook
  re-examines its own advisory items, which is the playbook's policy, not the project's;
  five items — one purpose per branch, the open-branch limit, branch and commit
  prefixes, and reading each commit's diff — now say what goes wrong without them.

### Changed — this repo

- **`MISSION.md`** says what flight-rules is for, and five questions every change to it
  answers. `CLAUDE.md` imports it, and `AGENTS.md` and `GEMINI.md` point other
  assistants at it. It loads only for changes to flight-rules, never in an adopting
  project. `/dg` asks its questions of every change here.
- `CLAUDE.md` records the owner's standing OK for the assistant to merge a stamped
  branch into `dev`; `main` still moves only through the release PR.
- CI's syntax check fails on any broken file, not only on the last one it checked.

## 0.27.0 — 2026-10-24

### Upgrading

**Git hooks changed** — `commit-msg`, `pre-commit`, `pre-merge-commit`, `pre-rebase`,
`reference-transaction`, `post-merge` and `install.sh` — so sync them. With
`HOOK_SYNC=auto` a session's first run does it and leaves the diff to commit — except on
a protected branch, or from a worktree whose hooks are the main checkout's, where it
prints the command to run instead (#99); with the default `report`, doctor names each
stale copy and prints the command. From this release
on, the automatic sync never replaces a copy that is a newer release's than the one
syncing. A session still on 0.26.x has an installer without that check: left open, it
can write its older copies back over newer ones on its first session start each day,
until it is closed, and the next current session's daily check restores them. Close
sessions on older versions after updating.

**After `/plugin update` and `/reload-plugins`**, the next prompt now says the session is
on the new version and that a new session loads its rules and runs the checks (#94). It
comes from the plugin's own wiring (`hooks.json` passes `--plugin`); hand-wired setups
get no such notice and need no change. A session already open when 0.27.0 arrives is not
told: the version it started on was never recorded.

**A full install no longer overwrites a project's own hooks** (#97). Before, only
`pre-commit` was protected. It tells them apart by a phrase each flight-rules hook
carries — a heuristic: a project's own `pre-commit` that mentions `PRIVATE KEY` is still
taken for flight-rules' and replaced (#113). And when the install points git at flight-rules' hooks
folder, it names any hooks git will stop running from `.git/hooks/` or a global hooks
folder; running them alongside flight-rules' is #111.

**The post-merge cleanup list looks different** (#109): it is printed at the merge, not
only written to `.claude/post-merge-note.md`; names that need quoting are in `'…'` (plain
ones are bare); and an annotation such as `↑ just merged` sits on its own line.

One new key in `.ai/flight-rules.conf`, `OPEN_BRANCH_LIMIT`, **on by default at 5**: with
five branches open, `/feature-start` asks before opening a sixth, and run with no one to
ask, it opens none. `off` turns it off. Below.

### Added

- **Open-branch limit** (#108). At `OPEN_BRANCH_LIMIT` branches open and not yet merged
  into the integration branch, local or `origin/`, session start warns — on screen and to the assistant,
  naming which have passed `pre-merge-check` and wait to merge — and never blocks.
  `/feature-start` counts before opening another and, at the limit, opens it only once
  you say it is okay, naming where the limit is set; the guard's suggested commands and
  this repo's CLAUDE.md point at it, since a raw `git worktree add` skips the count. `off` stands both down. A count
  that cannot be made (no integration branch, a git failure, a protected pattern that
  does not compile) is said to the assistant, never read as "under the limit".
- **What testing started is stopped** (#109). The post-merge list names processes still
  running from each merged worktree — by working directory or a path in the command
  line — and Docker Compose containers started from it (`docker ps -a`, bounded to 3 s;
  silent without docker, said when docker fails). It stops nothing. `pre-merge-check`
  item 21 asks that what a branch's checks started is stopped before the stamp.
- **`/dg` Review Domains** (#96): the classes a reviewer is asked to look for —
  authorisation, untrusted input, fail-open defaults, races, magic values, swallowed
  errors, time, unbounded work, compatibility, tests — reach every reviewer's brief on
  code.
- **`pre-merge-check`**: item 4 gates new type errors against the destination's set;
  item 20 flags swallowed errors.

### Fixed

- **Hook downgrade**: the automatic sync took any release's exact copy as replaceable,
  so a session on an older version replaced newer hooks with its own (batch review).
  Doctor also called a newer copy "behind" and pointed at a command that downgraded it;
  it is now a ⚠️ that says a newer session wrote it.
- **Pasting the cleanup list could run code** (#109 reviews): git allows `'`, `;`, `$`
  and backticks in a branch name, and the list printed names raw — in its commands and
  on every other line. Every value from outside the hook is now quoted, with one shared
  quoting function (`shq`, kept identical in the four scripts that print commands to
  paste, and tested), which also fixes `printf %q` on macOS bash 3.2 splitting
  non-ASCII names. A process row forged by a newline in a command line is dropped.
- **A protected-branch pattern that does not compile protected nothing** (#103): the
  guard and the gating git hooks now treat it as protecting every branch, say so, and
  print a way out that works from where the refusal leaves you (`post-merge`'s cleanup
  list offers nothing for deletion and does not say why, #113). A pattern that gates matches
  case-insensitively, as the guard's does; one that exempts — a back-merge of a PR-only
  branch — takes the pattern's exact case, and every case variant of the branch on
  origin must hold the commit; a refusal lists those that do not, judging none of them.
- **The secret scan skipped a merge's concluding commit** (#101), the hand-written
  conflict resolution included; it now scans what the resolution adds — the agent guard
  as git's hook does, where it had scanned every incoming commit and refused the commit
  that finishes a refused merge — worked out with `git merge-tree` where git wrote no
  `AUTO_MERGE`; with git older than 2.38, or for an octopus merge, everything staged is
  still scanned. Mid-merge, neither refusal says to unstage a file: the merge would keep
  `HEAD`'s copy and drop the incoming change.
- **The merge-authorisation box printed a `git merge` that always failed** (#100) while
  the refused merge was still in progress; it prints the command that concludes it. The
  note gate's, PR-only merge and rebase refusals print no bypass any more: theirs failed
  mid-merge, or met the ref gate wherever origin has the branch, and one that worked
  would hand an assistant the skip the gate exists to stop.
- **`HOOK_SYNC=auto` wrote into a checkout on a protected branch** (#99), leaving a diff
  nobody could commit; there it now only compares and prints the command for a branch —
  mid-merge, -rebase or -bisect too, when the command is for afterwards.
- **The guard's branch policy could switch off** when the project directory was a symlink
  to a subdirectory of its repository with the link itself inside another repository,
  or when the shell exported a `CDPATH` that `cd .git` could resolve through (one
  holding `.`, or naming a directory with its own `.git`, such as a dotfiles home): it
  took the project for a different repository and allowed a commit on a protected
  branch. It now finds the project as git does.
- **`install.sh` read `--from` and the hooks path by name**, so a `..` after a link named
  a different directory from the one git uses, and an exported `CDPATH` could misread
  them too; it now walks them as the kernel does.
- **The guard looked for `MERGE_HEAD` in its own working directory**, not the `-C`
  target (#98): a false block from a worktree, and a waiver that leaked across repos.
- **`HOOK_SYNC=auto` warned daily in every worktree whose hooks live in the main
  checkout** (#93), even with nothing stale; it compares first and is silent when current.
- **Doctor did not report a stale `.ai/hooks/install.sh`** (#90).
- **Session start and `post-merge` read a quoted conf value with its quotes** —
  `INTEGRATION_BRANCH='dev'`, `WORKTREE_DIR`, `HOOK_SYNC='auto'` — while doctor showed ✅;
  a quoted `PROTECTED_BRANCHES` had `post-merge` offer `git branch -d main` as safe to
  delete. Both read them as the guard does, `post-merge` with
  `FLIGHT_RULES_PROTECTED_BRANCHES` first. Doctor's own branch helpers still keep a
  single-quoted value's quotes (#113).
- **Session start in a subdirectory found no conf**, so `HOOK_SYNC`, the open-branch
  count and the branch parameters went to their defaults unsaid; it reads the
  checkout's top, and `FLIGHT_RULES_WORKTREE_DIR` first, as the guard does.
- **`/feature-start` stopped every branch as "diverged"** in a project that promotes by
  PR: `main`'s merge commits are not a divergence when merging `main` in changes no file.
- **The ref gate's way out branched off the PR-only branch**, into `.ai/worktrees`
  whatever `WORKTREE_DIR` said; it now starts from `origin/<integration branch>`, in
  `WORKTREE_DIR`, quoted to paste, as the guard's does. `pre-merge-commit`'s PR route
  names the integration branch for a feature.

### Changed

- **`/dg` output order**: header, comic, rounds, verdict, then the decisions waiting — a
  numbered list, not a table — so they are where a terminal leaves the reader. The skill
  names it as its one departure from the principles' "lead with what needs deciding".
- **`/dg`**: an extension's own pre-reviewer timeout is an inner limit under
  `DG_WAIT_MINUTES` (#95). The release-review check's three known Markdown limits are
  accepted rather than parsed further (#91).
- **Principles**: a refused command may go to the person, told it was refused, by what
  and why — an ask that carries its reasons, and never a hand-written `pre-merge-check`
  note; a command you need the person to run is a decision you ask for, with what waits
  on it and how many such asks are open; the UTC line moved to the checklists.
- **READMEs**: flight-rules assumes a competent developer and does not babysit.

## 0.26.0 — 2026-10-20

### Upgrading

No git hook changed, but `install.sh` did (#87), and the hook sync carries it. With
`HOOK_SYNC=auto`, a session replaces an unmodified `.ai/hooks/install.sh` and leaves the
diff for you to commit. Where that happens depends on `core.hooksPath`, which
`git config --local core.hooksPath` shows:
- A relative path, which every install since 0.24.0 writes: each checkout's session
  syncs its own copy, worktrees included.
- An absolute path into the main checkout, which 0.23.0 and earlier wrote: only a
  session there syncs. A session in a worktree prints the command to run there, every
  day, even when nothing is stale (#93).
- An absolute path outside the repository: never synced; the session says so.

No sync runs while a merge, rebase or similar operation is in progress, and the session
says so. A copy you changed is left alone. The session names it only when another hook
is synced in the same run, which happens for a project older than 0.25.0, whose
`pre-commit` changed then. It also lists it among uncommitted changes while it is
uncommitted. With the default `report` nothing is said at all, because doctor checks
only the hooks themselves (#90). An old or changed copy still works. To see where yours
stands, or to update an unmodified one, run this from the checkout `core.hooksPath`
points into, where `<plugin>` is
`~/.claude/plugins/cache/<marketplace>/flight-rules/0.26.0`:

```bash
bash <plugin>/hooks/git/install.sh --from <plugin>/hooks/git --stale-only
```

One new optional `.ai/flight-rules.conf` key, `DG_WAIT_MINUTES`, is described below.

### Fixed

- **`/dg` lost the pre-review when the debate finished first.** Round 1 started only
  after the pre-reviewers had been launched, and nothing made a later round wait for
  them. A pre-review left running in the background finished after the verdict, and
  its findings reached no round (2026-10-18). Now round 1 starts in the same turn as
  the pre-review and the dependency scan, and stays blind to both. Round 2 waits for
  every pre-reviewer and the scan to finish or fail, then answers each of their
  findings. The debate can no longer converge before round 2. Each run gets
  `DG_WAIT_MINUTES`, new in this release (default 15), from its own start. A run with
  no result by then counts as failed. A cross-family run that times out starts the
  same-family fallback, which gets its own `DG_WAIT_MINUTES`, so round 2 can wait about
  twice the setting. If that run also fails, the result is reported
  `⚠️ unavailable — no result in <n>m`.
  `flight-rules-doctor.sh` warns on a value that is not a positive whole number.
  Untested beyond reading: a `claude plugin eval` case did not reproduce the race
  headlessly (#89).
- **Doctor warned "no agent guard wired" in every worktree of a project that enables
  the plugin in `.claude/settings.local.json`** (#88). That file is git-ignored, so
  only the main checkout has it. A probe on 2026-10-19 showed Claude Code applies the
  main checkout's copy to sessions in linked worktrees, so the warning was false.
  Doctor now reads the main checkout's file too.
- **A full copy of a skill escaped doctor's shadow warning by mentioning the plugin
  in passing** (#82). A same-named command or skill was exempt if it contained
  `skills/<name>/SKILL.md` or `flight-rules:<name>` anywhere. It is now exempt only
  if a line starts with one of the two real pointer shapes:
  - ``Read and follow `…skills/<name>/SKILL.md` ``
  - ``Use the `flight-rules:<name>` skill``

  A wrapper worded any other way now gets the warning. Read it before changing
  anything. A command nested in `commands/<dir>/` is still not checked, because it
  registers as `/<dir>:<name>` and leaves `/<name>` to the plugin (probe, 2026-10-19,
  #85).
- **From a linked worktree, `install.sh --stale-only` said the hooks were "outside
  this repository; sync it by hand"** (#87). This happened when `core.hooksPath` was
  the usual absolute path into the main checkout, and it is what `HOOK_SYNC=auto`
  printed in every worktree session. The hooks are still not synced from a worktree,
  because the write would land in another checkout's working tree. The message now
  names the main checkout and prints a `cd <main> && … --stale-only` command that
  works when pasted. Its paths are quoted for the shell, so a path containing `$(…)`
  does not run that command when pasted. The same goes for the command
  `HOOK_SYNC=auto` prints after skipping a sync while a merge, rebase or other
  operation is in progress; since 0.25.0 that command wrapped its paths in `"…"`. It
  also goes for the `mv -n` rename `install.sh` prints when your own pre-commit is in
  the way; that one wrapped its paths in `'…'` and is now on a line of its own.

### Changed — this repo's release PRs

- The `release review` check now also requires a `### Verdict` heading in the
  **Adversarial review** section (#83), with text under it that is not a heading.
  The `> Pre-review:` line alone used to pass. A line like `#83 applied` counts as
  text, not as a heading. A heading indented by up to three spaces counts as a
  heading, apart from the `## Adversarial review` line itself, which must start the
  line. An H1, and a `##` followed by a tab or by nothing, end the section. Inside a
  code fence, a `### Verdict` is not the verdict, and a `## ` line does not end the
  section. The check also fails when it cannot count the section, instead of passing.
  Its known limits are listed in the workflow's comment (#91).
- Only the `pr-create` template's own placeholder lines (`<the …>`, `<ONLY if …>`)
  count as empty. A review written as one-line HTML used to count as empty (#84).
- `docs-consistency.test.sh` now also checks three things:
  - every Markdown code fence is closed (#86);
  - every conf key doctor knows has a row in the Configuration table;
  - `DG_WAIT_MINUTES` has a single default across the skill, doctor and the docs.

## 0.25.0 — 2026-10-17

### Upgrading — sync the git hooks; this one is a security fix

`hooks/git/pre-commit` changed, and a plugin update cannot touch your project's git
hooks. With `HOOK_SYNC=auto` the first session after the update syncs them (unless a
merge, rebase, `git am`, cherry-pick, revert or bisect is in progress, which it now says). With
the default `report`, doctor names the stale hook and prints the command:

```bash
bash <plugin>/hooks/git/install.sh --from <plugin>/hooks/git --stale-only
```

Then commit the diff. Doctor may also warn, new in this release, that a command or skill
of yours shadows a flight-rules skill — read the warning before deleting anything.

### Fixed

- **A ref named `MERGE_HEAD` switched the secret scan off.** `pre-commit` skips its scan
  while a merge is being concluded, and decided that with `git rev-parse --verify
  MERGE_HEAD` — which also resolves a branch or tag of that name. With one, every commit
  went unscanned and nothing was said; a staged AWS key committed (AppliHawk's security
  review, 2026-10-17, reproduced). 0.25.0 tests git's `MERGE_HEAD` file, skips only
  when it names a commit `HEAD` lacks — a leftover naming `HEAD` or an ancestor makes
  an ordinary commit, and is scanned — and prints "secret scan skipped" every time it
  skips, so a leftover file is seen too. The message names the commit being merged in, says
  the commit records it as a parent, and says to check `git log -1` and `git status`; it
  prescribes no command, since it cannot tell a leftover from a real merge and each one
  offered during the release review was wrong in one of them. The merge gate's refusal
  box still offers `git merge --abort` for a refused merge, and now says it also drops
  what you staged and that a merge you never started is a leftover.
  `session-start.sh` had the same lookup for `MERGE_HEAD`, `CHERRY_PICK_HEAD` and
  `REVERT_HEAD`: a ref so named skipped `HOOK_SYNC`; it tests the files now.
- **A leftover `REBASE_HEAD` blocked `HOOK_SYNC=auto` for good, silently.** git leaves
  that file after some rebases; AppliHawk's dated from March 2026, so under 0.24.1 its
  hooks never synced and nothing was printed while doctor called them stale. A rebase in
  progress is the `rebase-merge` or `rebase-apply` directory, which was already checked.
  The sync now also waits out a stopped `git am` (named as such, not "a rebase") and a
  half-done multi-commit cherry-pick or revert (`sequencer/todo`) and a `git bisect`,
  and every skip says why, with the command to run once it is finished.
- **A headless session spent the day's on-screen message.** The first session each day
  set the flag even when it was `claude -p` — a scripted `/dg` pre-review, CI — so that
  day's doctor ❌ reached no screen and the attended sessions after it stayed quiet.
  With `CLAUDE_CODE_SESSION_ATTENDED=0` (set by `claude -p`; observed on Claude Code
  2.1.301, undocumented) doctor still runs but the flag is left, so headless sessions
  run it until an attended session has that day. Unset keeps 0.24.1's behaviour. A headless session still syncs the
  hooks under `HOOK_SYNC=auto`, so the clone is protected at once; its "commit the
  diff" reached no screen, so an attended session now says on screen when the hook
  directory has uncommitted changes (yours count too).

### Added

- **Doctor names a command or skill that shadows a plugin skill.** A
  `~/.claude/commands/dg.md` (or a project `.claude/` one, or a skill of the same name)
  is what `/dg` runs; AppliHawk's, a copy from 2026-06-11, ran in place of every later
  `/dg` with nothing said. A pointer at `skills/<name>/SKILL.md` or a wrapper that hands
  over to `flight-rules:<name>` is not a shadow.
- **`/dg` dependency CVE scan**, from upstream dinesh-gilfoyle: the ecosystem's own audit
  where installed, else OSV.dev, at the reviewed head. It reaches the network, says so,
  and can be declined; it never installs a tool, and a scan that did not run is reported
  "not run", never clean.
- **`/dg` banter score and comic strip**, from upstream. Every verdict now reaches you
  and ends with the comic drawn as text, and `/dg` stops there: nothing is applied, even
  inside `pr-create` 2b, until you reply. Upstream offers the comic instead, and this
  release's own review skipped that offer. The comic is ASCII art and holds the banter
  score. Two settings in `.ai/flight-rules.conf` control it per project: `DG_COMIC`
  (`always`, the default, or `never`) and `DG_COMIC_PR` (`never`, the default, `ask` or
  `always`) for whether a PR gets the comic and its score — strictly opt-in; this repo
  sets `always`. `flight-rules-doctor.sh` checks both values. A PR body never carries
  the round tables' banter, except as the opt-in comic's quotes.
  An HTML page or PNG of the comic is made only on request and stays local; every value
  in the page is escaped and the template carries a Content-Security-Policy. `/rules-sync` now
  reports a copied skill's missing companion files with the `cp` that adds them, so a
  project that copied `/dg` in learns it lacks the template.

### Changed — `/dg`

- Round 1 is blind: the pre-review reaches the personas from round 2.
- Personas are told research only, do not edit; Gilfoyle no longer must find a
  critical or important issue.
- Finding tables carry Location, and persona tables Verified? and Fix.
- An empty `/dg` also reviews untracked files.

## 0.24.1 — 2026-10-16

### Upgrading

Nothing to run: the change is in `skills/dg/SKILL.md`, which the plugin update brings.
If your project wires a cross-family pre-reviewer in `.ai/skills/dg/EXTENSIONS.md`,
check that command against the six points below — the extension replaces the step, so
the skill's text never reaches it. AppliHawk's did not pass on first check: it pinned
`--model gemini-3.8-flash-high`, and its `agy` runs came back exit 0 and empty.

### `/dg`: a contract for any reviewer CLI, not a Codex recipe

0.24.0 named no vendor for the independent pre-review, but its completion check was
written in Codex terms and its only worked example was a Codex command (beside a bare
`claude -p "…"`), so wiring another CLI meant guessing. 0.24.1
states what any wired command must do:

- **name no model** — the choice stays in the CLI's own config, or its default. A pinned
  `gpt-5.5` failed Codex pre-reviews with "does not exist" and "not supported"
  (2026-09-09, 2026-10-16);
- **set effort to `high`** where the CLI has the setting, else say so in the header;
- **run read-only, or with no tools** where the CLI has no read-only mode — and no tools
  means none from MCP servers or plugins either: `claude -p --tools ""` still
  loaded every connected MCP server's tools until `--strict-mcp-config`;
- **feed the input the way the CLI reads it** — `agy -p` 1.4.0 ignores piped stdin;
- **keep the final message apart from stderr**, and count a run only on the marker line
  and exit 0 together — never on exit 0 or a status field alone: `agy` returned `"status":"SUCCESS"`, exit 0 and an
  empty reply on a denied tool call;
- **report the model that ran.** A same-family or unreported model counts, under a new
  header form, `✅ <reviewer> (<model>, not cross-family)` — `agy` also serves Claude
  models, so a CLI is not a family.

Both examples now meet it, and each was run as written: Codex with
`-c model_reasoning_effort=high`, and `claude -p --effort high --tools ""
--strict-mcp-config --output-format json`, which replaces the bare `claude -p "…"`.

## 0.24.0 — 2026-10-12

### Upgrading — once more by hand, then never again

**Sync the git hooks after this update.** A plugin update refreshes the agent hooks
but cannot touch your project's git hooks, which are committed files, and Claude Code
has no install or update event a plugin could act on. AppliHawk updated to 0.23.0 and
kept running four 0.22.0 hooks with nothing to say so. From this release the sync is
one command, and doctor prints it with the real paths whenever a hook is missing or
behind:

```bash
bash <plugin>/hooks/git/install.sh --from <plugin>/hooks/git --stale-only
```

Run the **plugin's** `install.sh`, as above, not the copy in your `.ai/hooks/`: the
0.23.0 copy there ignores `--from`, prints "✅ git hooks installed" and rewrites
`core.hooksPath` absolute, which is the bug below. After this sync your copy is the
0.24.0 one. `--stale-only` replaces only a hook byte-identical to an older release in the
plugin cache, and copies in a missing one. A hook you adapted is left alone and named. Review
the diff it leaves and commit it.

**To make it automatic, opt in:** add `HOOK_SYNC=auto` to `.ai/flight-rules.conf`. The
first session each day, and the first after an update, then runs that command itself
and tells you what to commit. It touches only a local `core.hooksPath` inside the repo,
never mid-merge or mid-rebase, and never rewrites the path. The default is `report`,
which writes nothing.

**Start a new session after updating.** `/reload-plugins` swaps the agent guard, but
the session-start hooks — the principles, doctor, the sync — run only when a session
starts.

**`hooks/doctor.sh` is now `hooks/flight-rules-doctor.sh`**, so it is not confused with
Claude Code's own `/doctor`. Anything that calls it by path needs the new name.

### Behaviour changes

**What needs you is shown to you.** The session-start check printed its findings as
plain text, which Claude Code gives to the assistant and never puts on the screen; a
fresh install or an update with a stale hook said nothing to the person who had to act.
Doctor's ❌ problems, with the command that fixes them, and a hook sync now arrive as a
message you see when the session starts, in a project that uses flight-rules
(`.ai/flight-rules.conf` at the root, or flight-rules' hooks installed). A
repo with no git hooks set up is shown the install hint once; one running another
tool's hooks (husky), or a directory outside a repo, is shown nothing. ⚠️ warnings stay with the assistant only — some are true
by choice, and on screen they would repeat every day. The assistant still gets
everything. The sync command doctor prints is the `--stale-only` form, so running it as
printed never replaces a hook you changed, and a clone of a project that committed its
hooks is given the plugin's `install.sh` to wire them, never the repo's own copy. In a repo with no git hooks installed:

| | 0.23.0 | 0.24.0 |
|---|---|---|
| on your screen at session start | nothing | **the doctor message** |
| doctor's `core.hooksPath` line | `(hooks/git/install.sh, …)` — a path inside the plugin | **the full command**, with the plugin's real path, that installs into `.ai/hooks/` |

**A project's own `json.py` no longer runs at session start.** On a machine without
`jq`, the session-start hooks build their JSON with `python3`, which imported modules
from the project directory first, so a `json.py` in a cloned repo ran as code when a
session opened. They now run Python isolated (`-I`). Reproduced on 0.23.0's
`session-start-rules.sh` and fixed in both hooks.

**Doctor reports a git hook that is behind, not only one that is missing.** Standing in
a project whose `commit-msg` is the 0.22.0 copy, every other hook current:

| | 0.23.0 | 0.24.0 |
|---|---|---|
| doctor's `commit-msg` line | ✅ installed and executable | **❌** is the flight-rules 0.22.0 copy |
| `install.sh --from <plugin>/hooks/git --stale-only` | ignored, nothing synced | **commit-msg replaced**, diff left to commit |
| `HOOK_SYNC=auto` in the conf | ⚠️ unknown key | accepted |

A hook that matches no release is ⚠️, since it may be your own adaptation. Add a
comment line `# flight-rules: adapted` to it and doctor accepts it, and the sync leaves
it alone; `/rules-sync` still shows its diff against each new release.

**`install.sh` no longer rewrites `core.hooksPath`.** Re-run from a worktree, it wrote the
worktree's absolute path into the shared repo config, so removing the worktree left
every checkout running no hooks. A path already set is kept; a fresh install writes it
relative to the repo root.

| Re-run `install.sh` in a worktree, `core.hooksPath=.ai/hooks` | 0.23.0 | 0.24.0 |
|---|---|---|
| `core.hooksPath` afterwards | `<worktree>/.ai/hooks`, absolute | `.ai/hooks`, unchanged |

**`core.hooksPath = ~/…` is expanded.** Doctor, session-start and `install.sh` read the
setting raw and joined `~/x` to the repo root, where git does not look: doctor called a
working gate "does not exist — git runs NO hooks", session-start did not recognise the
project as using flight-rules, and `install.sh` made a literal `~` directory in the
repo and wrote the hooks there. They now read it as git does. A `~` path outside the
repo is still not synced: `--stale-only`, and so `HOOK_SYNC=auto`, refuses it as
outside this repository, as it does any absolute one.

**A control byte no longer exempts a file from the credential check (#76).** The agent
guard skipped its `password = "…"` heuristic for any file whose diff held a NUL, so one
planted byte muted the warning for everything else in that file. The six key patterns
were never affected. Staging, on a feature branch:

| Staged file | 0.23.0 | 0.24.0 |
|---|---|---|
| `app.py`: a NUL on one line, `password = "…"` on another | allowed | **denied** |
| the same with a `\001` byte | allowed | **denied** |
| a small binary holding `password = "…"` | allowed | **denied** |

The last row is the cost: a small binary with a quoted credential-shaped string is now
reported. `flight-rules: allow` has no line to sit on in a binary, so a checked false
positive there is committed by you, or kept under a `fixtures/` path. A binary over
1 MB is still not read by the agent guard; the git hook reads it for keys.

**An added line starting `++ ` is scanned for keys (#77).** In the diff it reads
`+++ …`, the shape of a file header, and the agent guard dropped it before the six key
patterns ran: `++ AKIA…` was committed with the agent guard's leave. The git
`pre-commit` hook already read it, and still refuses it.

**A release PR needs `/dg` on its whole diff.** `pr-create` step 2b: `/dg
origin/main...<sha>` on the commit step 2a tested, with each finding's disposition in
the PR body; a critical finding is yours to decide. The `release review` check fails a
PR into `main` whose **Adversarial review** section is missing or empty, and re-checks
when the body is edited. `/dg` takes a `<base>...<head>` range for it.
Warrant: a data-loss bug in AppliHawk 0.16.0 that every per-branch gate had passed,
found by `/dg` on the release diff (aa4ca42e, 2026-10-12).

**`/dg` no longer counts a dead pre-review as a clean one.** The pre-reviewer is asked
to end with `PRE-REVIEW COMPLETE: <n> findings`; a run whose final message does not
end with that line, or a CLI run that exits non-zero, is reported as
`⚠️ unavailable — <why>` once a same-family reviewer has failed the same check too.
A failed Codex turn in this release's own review printed text that read as a clean
verdict. Codex or any second model being unavailable is a warning in the header, never
a reason to stop the review.

## 0.23.0 — 2026-10-12

### Upgrading — one step a plugin update cannot do

**Copy in the new git hook and re-run `install.sh`.** 0.23.0 adds `hooks/git/pre-commit`,
the secret scan that sees what a commit really records. A plugin update refreshes the
agent hooks but cannot copy git hooks into your project, so until you do this it is not
running:

**Already have a `pre-commit`** (a linter, lint-staged)? Rename it first, or the `cp`
below replaces it: `mv .ai/hooks/pre-commit .ai/hooks/pre-commit.local`. It then runs
after a clean scan, and its exit status decides the commit.

```bash
cp -n <plugin>/hooks/git/pre-commit .ai/hooks/ && chmod +x .ai/hooks/pre-commit
.ai/hooks/install.sh
```

`cp -n` copies nothing, silently, if a `pre-commit` is still there — skip the rename
and you keep only your own hook, which `doctor` then reports.
`doctor` (run at session start) reports the hook missing and prints the `cp` line with
the real path, and says where a project's own `pre-commit` goes. `install.sh` now refuses
to finish without it.

### Behaviour changes

**A key staged by the same command is caught.** The agent guard scans the index *before*
a command runs, so anything the command itself stages was never seen. The new git
`pre-commit` hook scans the index git actually commits — and a human's commit too.
Standing on a feature branch, an AWS key involved:

| Command | 0.22.0 | 0.23.0 |
|---|---|---|
| `git add leak.txt && git commit -m x` | committed | **refused** (git hook) |
| `git commit -am x`, key in a tracked file | committed | **refused** (git hook) |

The same holds for `commit <path>`, `--include` and a `GIT_INDEX_FILE=` prefix (#71,
#72). It is narrower than the agent guard on purpose: provider keys, PEM private keys and
`.env` files only, not the `password = "…"` heuristic, which would block too many
ordinary human commits. A merge being concluded is not re-scanned; a clean `cherry-pick`
or `revert` does not run `pre-commit` (one finished with `--continue` after a conflict
does). If git cannot read what is staged, the commit is refused with git's reason, not
passed unscanned — including, by design, a blobless partial clone that cannot reach its
remote to fetch a file's old contents.
`--no-verify` is the owner's override; the refusal does not print it, because an
agent reads the refusal too.

**The agent guard's secret scan reads the repo each commit actually goes to.** A key staged
in the repo being committed to; `O` a clean sibling repo:

| Command | 0.22.0 | 0.23.0 |
|---|---|---|
| `git -C O commit -m a && git commit -m x` | allowed | **denied** (#69) |
| `(cd O && make) && git commit -m x` | allowed | **denied** (#70) |
| with `color.ui=always` set, `git commit -m x` | allowed | **denied** |
| with a `-diff` attribute on the file, `git commit -m x` | allowed | **denied** |

The repo's own diff settings — colour, an external diff tool, a textconv, a `-diff`
attribute, `diff.relative` — no longer change what is scanned. Every staged file is read
as text, except a real binary over 1 MB, which the agent guard skips because reading it
whole can outlast the hook's timeout (a killed hook lets the command through). Which
files are binary is decided by their content, not `.gitattributes`: an attribute no
longer hides source files from the credential check or has a large binary read whole.
The git
hook reads those whole, wherever the key sits in them. If git cannot read what is
staged, the command is denied with git's reason, not allowed unscanned. A `cd` or `-C`
target written with `~` or `$HOME` is followed. One written with any other `$VAR`, typed
from outside every repo, is still not scanned by the guard; the repo's own git hook scans
it. The
credential check reads the diff once, so a commit of thousands of files is checked
whole — it was skipped past the argument limit.

**Branch policy is judged per segment of a command.** On a protected branch:

| Command | 0.22.0 | 0.23.0 |
|---|---|---|
| `git -C O status && git commit -m x` | allowed | **denied** (#61) |

A `cd` applies to the segments after it, a `git -C` to its own segment only, and a `cd`
inside `( … )` or `$( … )` ends at the `)`.

**Removing a `.env` is the one `.env` change allowed.** Both the agent guard and the git
hook refuse a `.env` that is added, edited, renamed away or retyped; templates
(`.env.example|sample|template|dist`, `.env.md`) are exempt.

| Command | 0.22.0 | 0.23.0 |
|---|---|---|
| `git rm .env && git commit -m x` (a tracked `.env`) | denied | **allowed** |
| editing a tracked `.env`, then `git commit -m x` | denied | denied |

A project that commits a `.env` on purpose does so with `--no-verify`, deliberately.

**A commit command visiting more than 24 directories is denied.** The scan now reads
every repo a command `cd`s into, and its cost grows with each. Past 24 the guard denies
and asks for the commit to be run on its own, rather than risk the timeout. None of 949
real commit commands came near it (the most was 6).

### Fixed

- **The guard was slow on long commands** — a heredoc splits into a segment per line, and
  it forked once or twice per segment. A 64 KB heredoc and a commit took 6s on 0.22.0
  and take 1s now; a large enough one could reach the hook timeout and run unchecked
  (#73).
- `commit-msg` glued the `Merge-authorisation:` line to the subject, so git never saw a
  trailer and `git log --oneline` showed it on every owner merge (#62).
- `post-merge` recorded `unknown` for "Merge remote-tracking branch 'origin/x'" subjects,
  and lost its "← just merged" line (#63). Its note now also says when `git branch -d`
  will refuse a branch because its upstream does not have it yet — "(refused until
  origin/dev has it — push that first)" — instead of offering it as safe to delete, and
  offers no `git branch -d` for a branch merged from `origin/` that has no local copy.
- `doctor` reported correctly wired hooks as missing when wired from `.claude/hooks/` or
  through a `$VAR` prefix — `$CLAUDE_PROJECT_DIR`, quoted or not, included (#66) — and
  "no agent guard wired" when the plugin was enabled at project scope (#67). A hook wired
  under `$HOME` or `~` is checked in the home directory, not the repo; a quoted path
  with a space is checked whole; and a `$VAR` or `~` the shell never expands (inside
  single quotes) is reported, since that hook never runs. It now also reports a `pre-commit.local` that is not
  executable, which the scan would skip silently.
- The session-start check ran once a day, so after an update that day `doctor` — which
  reports the missing git hook above — waited until the next. It now also runs on the
  first session after the plugin version changes.
- `install.sh` listed a directory under `.ai/hooks/` as an active hook; hook comments named
  paths that exist only in this repo.

### Changed

- `rules/engineering-principles.md` §4: a comment is stale when its reason has gone, not
  when it is old; unfinished work is an issue, not a TODO. `/pre-merge-check` item 15
  now fails an added TODO that cites no issue (#68).
- `rules/engineering-principles.md` had its release review, read as the assistant that
  receives it. Rewritten where the literal reading invited the failure: "skip error
  handling for scenarios that cannot occur" (a check's own failure must now fail
  loudly), "store and compute in UTC" (calendar arithmetic belongs in the owning zone),
  "every code change ships with tests" (refactors and new code had no workable reading).
  New: an action nothing can undo needs a person's yes; a universal claim names what was
  checked; a decision asked for carries its own reasoning, not a pointer to it; when two principles conflict, the blocked-command and irreversible-action
  stops win. Nothing cut. An advisory rule is no longer cut for being advisory or for
  not having fired lately — only when its reason is gone.
- The principles' two hard stops — a blocked command, an action nothing can undo — have
  their own section, first, headed "Not yours to override". They were bullets
  5–6 of §4, under a heading that says keep going. Wording unchanged; §1–§7 keep their
  numbers.
- The injected rules header names the plugin version, so a session still holding an
  older version's rules after an update can tell.
- `hooks/README.md` reads in order: install, configure, wire, then the per-hook reference
  (#64).
- `/dg`'s Codex pre-review example pipes the brief on stdin.
- `secret-scan.test.sh` — the git hook's suite. Ninth suite.

## 0.22.0 — 2026-09-14

### Behaviour changes

**A command is allowed only if every part of it is allowed.** The guard used to pick one
action for a whole command and judge only that, so a harmless-looking part could suppress
judgement of the rest. Standing on a feature branch:

| Command | 0.21.5 | 0.22.0 |
|---|---|---|
| `git commit -m x && git push --force origin main` | allowed | **denied** |
| `git commit -m x && git branch -D main` | allowed | **denied** |

Each half alone was already denied in 0.21.5. This is a coherence fix, not a security
one — naming a protected branch on a forced push is deliberate, and these hooks are
guardrails against mistakes, not a security boundary.

**Creating a branch in place is no longer refused on every branch.** It is refused while
you stand on a protected branch, which is where a branch made in place strands feature
work in the checkout you meant to keep clean.

| Command | 0.21.5 | 0.22.0 |
|---|---|---|
| `git checkout -b scratch` on a feature branch | denied | **allowed** |
| `git checkout -b scratch` on a protected branch | denied | denied |

The rule was nominally universal and was never actually enforced when a `git commit`
shared the command; made consistent, universal cost 7 of 405 real commands in the
author's own transcripts. Narrowed deliberately rather than left inconsistent.

**A flag belonging to one command no longer convicts another.** The matchers looked at
the whole command string, so an unrelated `-d`, `-f` or `--hard` elsewhere in a pipeline
changed the verdict.

| Command on a protected branch | 0.21.5 | 0.22.0 |
|---|---|---|
| `git clean -n && rm -f /tmp/x` | denied as `git clean -f` | **allowed** |
| `git push origin dev && … \| tr -d ' '` | denied as a branch deletion | **allowed** |

**A merge in progress waives less than it did.** The waiver covers the merge commit and
the working-tree commands that resolve a conflict. It used to be written as an exclusion,
which quietly waived a local delete of a protected branch — something no part of
committing a merge requires.

### Fixed

- **The guard failed open without `tr` on `PATH`.** The compound-command split shelled out
  to it, so the parsers that resolve which ref a push or a branch deletion names saw
  nothing, and a forced push at a protected branch from a feature branch was allowed —
  silently. The split is pure bash now.
- **`PROTECTED_BRANCHES=off` turns off more than it said.** It also stops branch creation
  being refused and — when `NOTE_GATED_BRANCHES` is unset — empties the note gate, because
  the note-gated set is derived as *protected but not PR-only*. **If you set `off` and rely
  on the note gate, name `NOTE_GATED_BRANCHES` explicitly.** `doctor` now warns. What `off`
  does *not* disable: the secret scan, and the PR-only local merge and rebase gates.
- `doctor` reported a healthy install for three states that enforced nothing: hooks
  replaced by empty stubs, a `.claude/settings.json` path that does not resolve, and a
  plugin listed but switched off.
- `/pre-merge-check`'s secrets scan had no patterns to run in a plugin install — none of
  the three paths it read them from exists there. It now carries the patterns.
- `post-merge`'s cleanup note emitted `git branch -d + <name>` for a branch held by
  another worktree, and dropped a branch whose name contained another's as a prefix.
- The stale-worktree reminder matched branch names loosely: `fix/auth-tokens` being merged
  reported a worktree on the unmerged `fix/auth`.

### Added

- **`/pr-create` step 2a** — a release PR runs the full test suite on the exact commit
  being pushed and reports its sha. Per-branch checks prove each change in isolation; the
  release ships the sum. Proposed by the AppliHawk project after a release PR went red on
  its first CI run with every merged branch individually green.
- A threat-model statement at the top of both READMEs: these are guardrails against
  workflow slips, not a security boundary, and an assistant given full control of a
  machine is beyond anything a repository of rules can reach.
- `docs-consistency.test.sh` — checks that this repo's documents agree with each other,
  with `.ai/flight-rules.conf` and with CI. Eighth suite.

### Changed

- `rules/engineering-principles.md`, injected into every session, had its release review:
  four bullets cut as duplicates or generic advice, two merged, one moved to the section
  it belonged in. No rule was dropped.
- `hooks/README.md` gained a contents block; at 430 lines it had no navigation.
