---
description: Execute an existing plan doc — resume state, radarchery-implementer, hand-back and the verification record. The cold-start entry point at Stage 3.
argument-hint: [path or name of the plan doc in the vault's Planning/imp. plans/]
---

Execute the plan at **$1** with `radarchery-implementer`, then hand back.

**This is Stage 3 onward, entered cold.** `/fix-bug` and `/new-feature` end at Stage 2 with a plan
doc; the intended flow is to clear context and run this. The plan file is the contract, and it is
written to survive that clear — you do not need the session that produced it.

**Read the vault's `Documentation/pipeline-stages.md` first.** It holds Stage 3, Stage 4, the
`## Verification` record, the `Checkpoint:` line and the hard rules. What is below is what a *cold*
caller has to establish that a warm one already knew.

**You run the stage; you are not it.** `radarchery-implementer` does the work. Your job is to give
it a correct picture of where the tree already is, to read its report against the plan rather than
against itself, and to close the run.

```
PLANNING: C:/Users/cwand/OneDrive/Documents/Obsidian Vaults/RadArchery/Planning/imp. plans
```

The folder name contains a space and a period — **quote it in every shell command**. If `$1` is a
bare name or a vault-relative path, resolve it against `PLANNING`. If nothing was given, list the
folder and ask which one; **never guess at the most recent file** — a plan awaiting in-game
verification and a plan nobody has started look identical from a directory listing.

---

## Step 1 — read the plan, and establish where the tree already is

Read the **whole** plan yourself before dispatching anything. Then establish four things, and
**state all four to the user before the implementer runs**:

1. **Resume state.** Count the checkboxes — ticked against unticked. A plan with ticked boxes is a
   **resumed** run, and those tasks must not be redone: the implementer's contract says a step done
   but not ticked will be redone, and the mirror of that is that a step ticked but re-executed is an
   unreviewable double edit.
2. **Verification state.** Does a `## Verification` section exist? If yes, the change has been
   watched in game and the **documentation task is released**. If no, it is held, however finished
   the code looks.
3. **Is the tree dirty?** `git status --short` in the repo, and `git log --oneline -3`. Uncommitted
   changes on a plan with ticked boxes are the previous run's work; uncommitted changes on a plan
   with none are somebody else's, and the run stops until that is explained.
4. **Is Task 0 still a baseline?** It is only a baseline against an unmodified tree. **On a resumed
   run it is not one** — re-running it over half-implemented work invites the previous run's edits
   to be reported as pre-existing failures, which is precisely the confusion Task 0 exists to
   prevent. Say so in the dispatch: run the audits for context, and do not let a red one be called
   pre-existing without checking it against the ticked tasks.

## Step 2 — check the plan is self-sufficient

A cold session cannot fall back on the diagnosis in the previous conversation. Before dispatching,
confirm the plan carries what Stage 3 checks the work against:

- a **`## Root cause`** section for a bug, or **`## Approach`** for a feature, with cited
  `path:line`. Without it you cannot do the check that matters — *does the change address the proven
  mechanism, or the symptom?* — and no faithful implementer report will reveal that.
- **Global Constraints**, a **File Structure** table, and **a named verification per task**.

If a section is missing — plans written before this became part of the house format have no
root-cause block — **say so and put the choice to the user**: they supply the cause from what they
remember, or the run proceeds with that check reduced to what the task list implies. Do not
reconstruct the diagnosis yourself. You do not have the locator reports, and a re-derived cause that
happens to fit the plan is indistinguishable from the real one right up until it is wrong.

## Step 3 — dispatch `radarchery-implementer`

Give it, in the prompt itself:

- the **absolute** plan path, quoted;
- **which tasks are already ticked**, by number, and that they are done — not to be redone;
- **what has been verified in game**, plainly, or "nothing has been verified in game";
- the state of the working tree, and the Task 0 caveat above if this is a resume;
- anything the user answered in Step 2.

Three of its behaviours look like failures and are not: it **stops rather than improvising** when
the plan did not anticipate something, it **cannot run the game** so in-game tasks come back
un-ticked, and it **stops before the documentation task**, because documentation lands last.

## Step 4 — read the report against the plan

Relay to the user: files changed, audits run **with their real output**, and everything handed back.
Then check the three things the implementer's own report cannot tell you, because a faithful report
of the wrong work looks exactly like a faithful report of the right work:

- **Does the change match the cause or the goal**, rather than the symptom or a paraphrase of it?
- **Was any task quietly narrowed?** Compare the File Structure table against the files actually
  touched. For a per-item change, look for the **count** proving it reached all 19 bows.
- **Did the checkboxes in the plan file actually move** to match what the report claims? The plan doc
  is the shared state; a report that says done over an untouched checkbox means the next session
  redoes it.

## Step 5 — hand back

Per `Documentation/pipeline-stages.md`: what to do **in game**, on which host, with which mods
enabled, and whether a second player has to be watching; **restart or reload** — a full restart if
`scripts/`, `perks.txt`, `sandbox-options.txt` or a translation changed, since those parse at
startup only, otherwise `/reloadlua "<file>.lua"` **by name**, because a bare `/reloadlua` is a
silent no-op; the **MP twin**, if the work needs one; and what stays **open** — the documentation
task, any asset-blocked tasks, and for a feature the release tail (version bump, release notes,
`sync-workshop.ps1`), none of which run before verification.

**When they come back and it works, append the `## Verification` section to the plan doc** in the
shape `pipeline-stages.md` gives, tick the in-game tasks, and **only then** release the
documentation task. Nothing is finished until that section exists.

---

## When to stop instead of continuing

**Do not repair the plan from here.** This session has the plan and the repo; it does not have the
locator reports or the evidence behind the design. Stop and hand back to the user when:

- the implementer reports the plan's **premise is wrong** — the cited line does not say what the plan
  says. That is new evidence for `sherlock-stacktrace`, in a fresh run, not a patch for you;
- an audit fails for a reason nobody predicted;
- the change has spread beyond the plan's file list;
- the plan turns out to need a **new audit**, or a second pass at the same surface;
- the fix is *fighting* the engine — guards added to stop something firing, a value tuned to cancel
  another value.

A genuine pivot means a **new plan doc**, not edits to this one. A half-rewritten plan is
unreviewable, and it is the file the next cold session will trust.

**End every summary with the `Checkpoint:` line** — `proceeding`, with one clause on why this is
still the right shape, or `concern`, with the cheaper option and what it would cost.

## Hard rules

- **Execute the plan; do not redesign it.** Stages 0–2 already happened, in a session you cannot see.
- **Never tick a box for work that was not done**, and never present an in-game step as done.
- **Never fold a pre-existing failure into this change**, and never let a resumed run's own edits be
  reported as pre-existing.
- **A silent no-op that reports success is this project's worst failure mode** — an unverified claim
  in your summary is exactly that.
