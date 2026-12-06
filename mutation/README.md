# Mutation kit

The suites say the hooks work; this checks that the suites would notice if they did
not. Each mutant in `mutants.py` breaks one decision in a hook, a wiring file or the
release-review workflow — a refusal that exits 0, a pattern that never matches, a flag
dropped — and `run.sh` runs the suites that should notice. A mutant is **killed** when
one of them fails (an abort, exit 2, counts and is shown as one), and **survives** when
all pass: a guard the tests do not hold.

It began as the 2026-11 test sweep's three kits and the targeted mutants after them,
merged here, re-anchored on text and pruned to one mutant per distinct guard or
decision.

## When it runs

Before every `dev` → `main` promotion, on the commit being promoted (`AGENTS.md` →
*Releasing*); and before a major change merges into `dev`, when the owner calls for it
(owner, 2026-11-04). It takes hours, so it is not a per-branch check, and it is not one
of `{TEST_COMMANDS}`.

For a release it belongs on `dev` once every change is in, just before the `dev` →
`main` PR (owner, 2026-11-16). A whole-kit run checks this before its baseline, and
stops, naming what is off and leaving nothing behind, unless all of these hold:
- HEAD is the tip of local `dev` (the conf's `INTEGRATION_BRANCH`);
- no tracked file differs from it;
- origin's `dev` holds nothing HEAD lacks. This is read with `ls-remote`, so it needs
  the network and writes nothing.

The stop prints the route and the way past. `MUTATION_ANY_COMMIT=1` runs it on any
commit: for the major change before it merges, say. The run then says, at the start
and at the end, that it was not checked. A selection is not checked. Each way past a
stop prints carries the `MUTATION_*` settings the run was given, so a second stop's
command keeps the first one's.

A whole-kit run starts with the suites on Linux as well. After the baseline, it runs
them once in Docker's `ubuntu:latest` (`MUTATION_LINUX_IMAGE` names another, which
must be pullable), pulled fresh each run. That is the newest Ubuntu LTS, which GitHub's `ubuntu-latest` runner
tracks with a lag of its own. The container is close to the runner, not the same: on
Apple silicon it is arm64 where the runner is x86_64, and it has only the tools the
run installs. Each suite is cut off after `MUTATION_TIMEOUT` seconds. It adds about a
minute to set up, then one pass of the suites, and needs the network for the image
and its packages.

Unless every suite passes there, the run stops before any mutant. So does a leg that
cannot run: no Docker, an image that cannot be pulled, a container that cannot be set
up. Every such stop prints the way on, `MUTATION_LINUX=skip`. It is the person's to
set, and the release PR's CI is then the first Linux run. The closing lines say how
the leg went, a skip included. A selection skips the leg. The suites' own cases of
the leg run a stand-in for Docker, and check what it is handed; the release run is the
only run of the real container.

Why: CI sees `dev` only once it is pushed. In 0.29.0 the runner had moved to Ubuntu
26.04 since the last push, and its failures surfaced on the release PR after a stamped
run, which had to be made again (2026-11-16).

For a release, it runs last: on the final head, after the release's `/dg` (`pr-create`
2b) and every finding it applied, just before the push — one run, not one per applied
finding (owner, 2026-11-07). The run stamps the commit. After a clean run of the whole kit on a
commit with no tracked file changed, `run.sh` writes a git note on it
(`refs/notes/mutation`): its summary line and one row per mutant. It prints the push
the note needs, and the owner makes it with `dev`'s. The `release review` check fetches
the note and holds it to the kit as the PR's head commit has it (`mutants.py verify`):
every mutant once, every mutant expected killed was killed, the run clean, of the whole kit
and of that commit (owner, 2026-11-05: a pasted line could be typed; the stamp is written only
by the run). A known gap now killed passes — the kit got stronger — and the check's ok
line names it, to have its expect updated; one killed only by an abort or a timeout is
named apart, to be run alone before its expect changes. A commit pushed after the run has no stamp, so the run is made
again. A selection, a dirty tree or a failed run is not stamped, and the run says why.
An assistant never writes this note by hand, as with the `pre-merge-check` note: the
note says the run happened. Each machine keeps its own copy of the notes, so before
stamping the run merges origin's in; if that fails, or the push is rejected because
another machine pushed since, the run prints the fetch-and-merge to make first. Never
force the push: it drops the other machine's stamps. Run it from a worktree of the commit, so nothing else in a
checkout is in the way. One left from an earlier run is removed first, with `git
worktree remove .flight-rules/worktrees/mutation`. The push is printed at the end of a stamped
run, and the remove after it, once the stamp is pushed, is printed too:

```bash
git worktree add --detach .flight-rules/worktrees/mutation <sha>
cd .flight-rules/worktrees/mutation && mutation/run.sh -j 4
git push origin refs/notes/mutation
git worktree remove .flight-rules/worktrees/mutation
```

The gaps the suites are known to leave — the `survives: not held` mutants — are #133: a
release run passes with them, and fails on any new one.

## How to run it

```bash
mutation/run.sh -j 4           # all of them; -j sets how many run at once
mutation/run.sh P01 C49 S010   # some of them, by id
```

Every mutant runs in its own copy of the tree, made once at the start from the files
git tracks, as they stand — an untracked file is neither copied nor counted, and a new
one is in once `git add`ed; the checkout is only read, but for the stamp a clean
whole-kit run writes. A tracked file that differs from
the commit is named at the start, with the route above, and marks the summary line
"+ uncommitted changes". Before any mutant, each suite in use runs unmutated and must
pass: in a whole-kit run every suite in `{TEST_COMMANDS}` (`mutants.py suites`), one no
mutant names included, and in a selection those its mutants name — then once more down the path a mutant takes (its own copy of the tree, `TMPDIR`
under it, `MUTATION_UNDER_TEST` set), with nothing applied: the control. A kill is any
non-zero suite exit, so a fault in that path alone would read as every mutant killed;
a suite failing there is named with its log, and the run exits 2 with no stamp. The
control proves the path passes unmutated, once, with nothing else running; it does not
prove a kill made under load is the mutant's — the kills re-run alone below are for
that, and one made only by load, in a case outside those, is not caught. A suite run is cut off after `MUTATION_TIMEOUT` seconds (default 1200) and
counted as a kill. The run ends with a summary — killed by suite,
each abort and timeout by id with the line it failed on, the survivors, what did not
apply — and the work directory, whose `logs/` hold every suite's output.

Exit 0: every mutant expected killed was killed, and every mutant applied. Exit 1: one
survived that should not have, or one's `old` text did not occur exactly once — an
error, never a skip. Exit 2: usage, or a suite failing with no mutant applied, at the baseline or the control.

More than about six suites at once and `merge-gate.test.sh` fails cases that have
nothing to do with the mutant, which reads as a kill: the sweep recorded eight such on
commit-msg, post-merge and pre-commit mutants, and each survives run alone. So with
`-j` above 1, every kill by an abort, a timeout, merge-gate, or a case with a time bound
is run again alone, and counts only if it repeats; one that does not is named in the
summary. That adds about two hours at `-j 4`. Keep `-j` at 4 or so.

### How far it has got

```bash
mutation/run.sh --status              # the newest run under $TMPDIR
mutation/run.sh --status <work dir>   # a given run; its first lines name the directory
```

`--status` reads the run's work directory and writes nothing (`status.py`). It reports:
- whether the run is running, finished, or stopped with no summary;
- the commit, the scope, `-j` and the suite timeout;
- the machine: OS, kernel, CPUs, load, and the bash, git and Python versions;
- each phase and how long it took (baseline, Linux, control, mutants, re-runs);
- progress, and the mutants running now;
- the results so far, unexpected survivors named;
- the kills waiting to be re-run alone;
- the rate, and the time left;
- the mutants by file and the kills by suite.

While the mutants run, the run prints a one-line form of it every `MUTATION_PROGRESS`
seconds (default 600; `0` for none). The facts it reads are written at the start
(`run.info`) and as each phase begins (`phases`). A run from before this has neither,
and its report says so. Asked for by the owner, 2026-11-15: a release run is hours
long, and until then the only view of it was counting `res/` by hand.

## Upkeep

- **A hook edit that moves a mutant's anchor updates that mutant in the same change.**
  `python3 -I mutation/mutants.py check .` says which no longer occur exactly once;
  `docs-consistency.test.sh` runs it, so a moved anchor fails the suites on the branch
  that moved it, and `run.sh` refuses a whole-kit run with one, before its baseline.
  A mutant whose target is gone is deleted with it.
- A mutant expected `killed` that survives is a gap in the suites: close it there, not
  by changing the expectation. `survives: not held — <what>` marks a gap the suites are
  known to leave; a test that closes one makes the run say so, and its expectation
  becomes `killed`. A mutant equivalent to the hook (no behaviour a test could see) is
  deleted, not kept as a survivor.
- Add a mutant for a new guard or decision, not a second one for a guard already held.
- Nothing here is named `*.test.sh`: `docs-consistency.test.sh` would take it for a suite.
