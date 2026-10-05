---
description: Diagnose a bug report — analyse, locate with the explorer agents, root-cause and plan with sherlock-stacktrace; ends at the plan, which /implement-plan executes in a fresh session
argument-hint: [path to the bug report .md]
---

Work the bug report at **$1** through Stages 0-2 of this project's development lifecycle: analyse it
yourself, gather context with the three locator agents, and get a proven root cause and a plan from
`sherlock-stacktrace`. **It ends there** — implementation is `/implement-plan`, run from a cleared
session, and Stage 2½ below is the hand-off.

**Read the vault's `Documentation/pipeline-stages.md` first.** It holds Stage 3, Stage 4, the verification record, the
`Checkpoint:` line and the hard rules — the half this command shares with `/new-feature`. What is
below is the bug-specific half.

If no path was given, ask for one before doing anything else — do not guess at a recent file.
The vault's `Planning/templates/bug-report.md` is the shape a good report takes, if the user
wants one.

**You run the pipeline; you are not a stage of it.** Your job between stages is to carry context
forward (subagents start cold and their reports never reach the user), to ask the questions that
change what happens next, and to notice when the approach itself is wrong.

## What the report should contain

The issue, steps to reproduce, extra info, and a mod list. Any of these may be missing — that is
normal, not a blocker. Note what is absent and decide whether it is worth one question.

**A missing mod list is not "vanilla only".** It means unknown. Confirm it rather than assuming it,
because the wrong answer sends the whole run down the wrong branch.

---

## Stage 0 — read and analyse, yourself

1. **Read the whole file.** Then restate the symptom in one **observable** sentence — what a person
   sees or what `console.txt` prints, not a theory about why.
2. **Decide the deployment.** Single player / MP client / MP dedicated server / visible only to
   *another* player. This single decision routes everything after it: `lua/client` never runs on a
   dedicated server, no anim variable is implicitly networked, and an observer-only symptom cannot
   be reproduced by the person reporting it.
3. **Check what is already known** before spending an agent on it: `.claude/rules/` (27 pages),
   `MEMORY.md`, the vault's `Planning/`, and `git log -S "<identifier>"`. Several of this project's bugs are
   diagnosed and **closed** — reopening one as though it were new is worse than finding nothing.
   `memory-project-history.md` also records what was deliberately removed, so a "restore it" fix is
   never proposed by accident.
4. **Ask your clarifying questions now**, batched into one round rather than dripped out. Ask only
   what changes what you do next. The ones that usually do:
   - which deployment, and whether a second player saw it;
   - the exact console line, verbatim — paraphrased errors have sent this project down wrong paths;
   - does it still happen with **only** RadArchery enabled;
   - did it ever work, and what changed;
   - which mod versions, if compatibility is implicated.

### Then size the job

**The pipeline is skippable, and skipping it is a decision you state — not a shortcut you take.**
Five stages and three cold-started agents cost more than some fixes are worth, and a plan doc for a
one-line recipe fix is how a process gets abandoned instead of used.

Go straight to the work when **all** of these hold:

- a `.claude/rules/` page or a memory **already answers the question** — you are not discovering a
  cause, you are applying a known one;
- the change is one or two files;
- an existing audit or `luajit` test covers it, so the fix is verifiable offline.

Then do it directly and say in your summary **which stages you skipped and why**. If any of the
three fails — especially the first — run the pipeline. The bugs this project has lost the most time
to are the ones that looked like a one-liner.

---

## Stage 1 — the locator agents

All three are read-only and return cited `path:line` findings plus a **Read next** list. They start
cold: give each one the symptom, the deployment, and **one sentence naming what to find**. Never
write "see the bug report" — they cannot see it.

| Agent | When | Give it |
|---|---|---|
| `decompiled-zomboid-explorer` | whenever the answer turns on how the engine behaves | the one-sentence engine question, and any class or method already suspected |
| `radarchery-mod-explorer` | essentially always — it maps our side | the symptom and the subsystem, so it can name the files and the rule page |
| `mod-conflict-explorer` | **only** when the report names mods *and* the symptom implicates them | the **explicit mod list**, copied from the report |

`mod-conflict-explorer` refuses to sweep every subscribed mod, by design — hand it names or do not
run it. If the report has no list and the symptom smells like a conflict, ask. If you skip it,
**record why**; the next stage has a slot for that and will otherwise assume it was run.

Run the ones that do not depend on each other **in the same message**. Then **relay a short summary
to the user** — a few lines per agent — because their reports are invisible to them.

---

## Stage 2 — `sherlock-stacktrace`

Hand it, in the prompt itself:

- the symptom sentence and the deployment;
- each locator's **full report, pasted verbatim** — findings and **Read next** list, not
  summarised (the short summary you relay to the user is separate);
- **which locators you did not run, and why** — its Inputs table expects that, and "often absent,
  and that is normal" is the two-locator case working as intended;
- anything the user answered in Stage 0.

It **gates on root cause**: no plan until the causal chain reaches a specific line. If it returns
ranked hypotheses plus the one observation that would discriminate between them, **that is a
complete and correct result, not a failure.** Take that observation to the user — it is usually a
one-line console check, a single in-game action, or a two-player test — and do not push it to plan
anyway. A plan built on the most plausible-sounding guess produces changes that run fine and
silently do nothing, which is this codebase's worst failure mode.

If it recommends a **new audit** under *Open questions*, that is the user's call, not yours. Put the
recommendation and its cost to them.

Relay the root cause and the plan shape to the user, and **get a go-ahead before implementing.**

---

## Stage 2½ — stop here and hand off

**This command ends when the plan doc exists.** Implementation runs in a fresh session:

```
Plan written to `Planning/imp. plans/<file>.md`.
Clear context, then run:  /implement-plan <file>.md
```

Stages 0-2 are the expensive half of this window — the report, three locator reports, the ranked
hypotheses, everything already answered. None of it is needed to execute the plan, and the plan file
is written to stand alone precisely so it can be dropped. Carrying it into Stage 3 buys nothing and
crowds out the plan.

Before you hand off, make sure the plan file carries the **`## Root cause`** section with its cited
lines. `sherlock-stacktrace` is required to put it there, and it is what the cold session checks the
change against: **a plan can be executed faithfully and still address the symptom rather than the
mechanism, and that is invisible in the implementer's own report.** If it is missing, say so in the
hand-off line so the next session does not have to discover it.

`/implement-plan` owns Stage 3 and Stage 4 from there — the dispatch, the report check, the
hand-back and the `## Verification` record. Only continue in this session if the user asks you to;
then follow `/implement-plan` from its Step 3, since nothing is ticked and the tree is clean.

---

## Stage 4 — when the fix comes back

`/implement-plan` closes the run. What is bug-specific: the *In game* line is what to do to
**reproduce the original symptom**, so a pass means the exact steps from the report no longer
produce it.

### If they come back and it is still broken

**Do not send it to the implementer again.** What they just told you is the discriminating
observation Stage 2 was missing — take it back to `sherlock-stacktrace` with the failed attempt
attached. A second pass at the same symptom also trips the checkpoint below.

---

## The checkpoint

Write the `Checkpoint:` line at every stage boundary (see the vault's
`Documentation/pipeline-stages.md`), and stop to
ask **immediately** on any of these:

- `sherlock-stacktrace` could not close the chain twice;
- the implementer stopped, or an audit failed for a reason nobody predicted;
- the change has spread beyond the plan's file list;
- second attempt at the same symptom;
- the fix is *fighting* the engine — guards added to stop something firing, a value tuned to cancel
  another value.

Ask: **are we fixing this correctly? is there an easier or more effective way to implement it?**
Concretely, in this codebase:

- Is the reported symptom the bug, or the visible end of a simpler one upstream?
- **Is there a script field or a data lever instead of Lua?** `StrainModifier = 0` on 19 bows *was*
  the entire muscle-strain feature; the code version of it was going to be months.
- **Does the engine already do this?** Taking vanilla's mechanism over beats adding one beside it —
  that is how nock speed ended up as one `setVariable` call on `ReloadSpeed`.
- Would a table in `RadArcheryRegistry.lua` do what a new handler is being written to do?
- Is this a conflict to **avoid** rather than win?
- Is the cost of the fix worse than the bug? If so, say so and recommend leaving it.

---

## Hard rules

The vault's `Documentation/pipeline-stages.md` holds them. The one that bites hardest
here: **a fix is not finished until
the `## Verification` section exists in the plan doc**, however obviously correct the change looks.
