# The development pipeline — the shared half

`/fix-bug` and `/new-feature` run the same five-stage pipeline over the same five agents. The two
commands differ in their first half — how the work is scoped, which locators are asked what, and
what `sherlock-stacktrace` must prove before it plans. **Everything from Stage 3 onward is
identical, and lives here** so the two cannot drift apart the way two copies of anything in this
project eventually do.

**Read this once at the start of a run.** Each command names the sections that apply to it.

## The agents, in order

| Stage | Agent | Model | Does |
|---|---|---|---|
| 1 | `decompiled-zomboid-explorer` | haiku | locates engine + vanilla content, cited `File.java:line` |
| 1 | `radarchery-mod-explorer` | haiku | locates this mod's own files, tables and rule pages |
| 1 | `mod-conflict-explorer` | haiku | locates collisions in **named** third-party mods — never sweeps |
| 2 | `sherlock-stacktrace` | sonnet | proves the cause / finds the lever, writes the plan doc |
| 3 | `radarchery-implementer` | opus | executes the plan, runs the audits, ticks the boxes |

All three locators are read-only. `sherlock-stacktrace` writes one plan doc and nothing else. Only
the implementer edits the mod.

---

## The `Checkpoint:` line

**Every stage summary you write ends with one of these.** A checkpoint that is only thought about is
not a checkpoint — momentum eats it, and a stage boundary is exactly where momentum is highest:

```
Checkpoint: proceeding — <one clause on why this is still the right shape>
```
```
Checkpoint: concern — <the simpler or cheaper option, and what it would cost>
```

Each command lists its own triggers and its own set of questions to ask at that moment. What is
common to both:

**If there is a better option, stop and put it to the user with both costs.** Do not pivot
silently. A genuine pivot means a **new plan doc** from `sherlock-stacktrace`, not edits to the old
one — the plan file is the shared state between the stages, and a half-rewritten one is
unreviewable.

---

## Stage 3 — `radarchery-implementer`

Give it the plan path and say plainly what, if anything, has been verified in game.

**Three of its behaviours look like failures and are not:**

- **it stops rather than improvising** when the plan did not anticipate something;
- **it cannot run the game**, so in-game verification tasks come back un-ticked;
- **it stops before the documentation task**, because documentation lands last — *after* the change
  is verified in game.

Relay to the user: files changed, audits run **with their real output**, and everything handed back.
Each command adds its own watch-items on top of this.

---

## Stage 4 — hand back

Close the run with exactly what the user has to do:

- **In game:** what to do, what to look for, on which host, and with which mods enabled — with a
  second player watching if any part of this is visible to someone other than the actor.
- **Restart or reload:** a **full restart** if `scripts/`, `perks.txt`, `sandbox-options.txt` or a
  translation changed, since those parse at startup only. Otherwise `/reloadlua "<file>.lua"` **by
  name** — a bare `/reloadlua` is a silent no-op, and `/reloadalllua` re-runs everything.
- **MP twin:** whether this needs `RadArcheryMPTest` and a real server first — risky bow,
  model-attachment and animation work always does. Never enable both mods at once: same `Base.*`
  IDs, same Lua globals.
- **Still open:** the documentation task, and whatever else that command holds behind verification.

### When they come back and it works — record it

**This is the step the whole convention rests on, and it is the one that gets dropped.** Append a
`## Verification` section to the plan doc:

```markdown
## Verification
- **Date:** <YYYY-MM-DD>
- **Host:** SP / MP client / MP dedicated server — <which mods were enabled>
- **Second player watching:** yes / no  <required if any part of this is visible to others>
- **Observed:** <what actually happened, in the same terms the symptom or the goal was stated in>
- **Numbers checked:** <values that were meant to be *felt*, and whether they were — or "n/a">
- **Verdict:** <plain verdict>
```

Then **tick the in-game tasks the implementer handed back**, and **only now release the
documentation task** — the rule page, the `CLAUDE.md` rows, the cross-links.

Un-ticked boxes with no verification record are unreadable a week later: they cannot be told apart
from work nobody did, so the next session either re-does them or assumes they are done. The record
is also what makes the documentation honest — a rule page written after this section exists
describes what was **observed**, which is the entire reason documentation lands last.

---

## Hard rules for any run

- **Each agent's report is context for the next one, and the user sees none of it.** Carry it
  forward verbatim where it is a path, and summarise it for the user at every stage.
- **Every stage summary ends with the `Checkpoint:` line.** No exceptions — the stage that feels
  least worth checkpointing is the one already running on momentum.
- **State any stage you skipped, and why.** Skipping is allowed; skipping silently is not.
- **Nothing is finished until the `## Verification` section exists in the plan doc.** Until then the
  documentation task stays held, however obviously correct the change looks.
- **Never let a stage invent a new audit.** Extending an existing one when the plan says to is fine;
  a new one is proposed to the user and decided by them. The suite deliberately does not cover every
  feature.
- **Never enable, disable or launch anything.** Never edit another mod's files. Never reference or
  copy from GaelGunStore — its assets do not exist here, so borrowed values break silently.
- **Ground every engine claim in the decompile or the shipped jar**, cited `File.java:line`. Another
  mod is evidence of what that mod does, never of how the engine behaves.
- **Report what happened, not what was intended.** If a stage was skipped, say so. If an audit was
  not run, say so. **A silent no-op that reports success is this project's worst failure mode** —
  an unverified claim in your summary is exactly that.
