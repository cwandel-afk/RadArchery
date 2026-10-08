---
description: Design a new feature — scope it, locate the engine lever with the explorer agents, design and plan with sherlock-stacktrace; ends at the plan, which /implement-plan executes in a fresh session
argument-hint: [path to a feature request .md, or describe the feature]
---

Take the feature described in **$1** through Stages 0-2 of this project's development lifecycle:
scope it with the user, find out what the engine already gives you, and get a design and a plan from
`sherlock-stacktrace`. **It ends there** — implementation is `/implement-plan`, run from a cleared
session, and Stage 2½ below is the hand-off.

**Read the vault's `Documentation/pipeline-stages.md` first.** It holds Stage 3, Stage 4, the verification record, the
`Checkpoint:` line and the hard rules — the half this command shares with `/fix-bug`. What is below
is the feature-specific half.

If `$1` is a path, read it. If it is prose, treat it as the request itself — and if the feature is
big enough to need one, offer to write it up as a design doc in the vault's
`Planning/imp. plans/` (`<YYYY-MM-DD>-<name>-design.md`) before planning, matching the docs
already in `Planning/archive/`. The vault's `Planning/templates/feature-request.md` is the shape a
good request takes. If nothing was given, ask.

**You run the pipeline; you are not a stage of it.** Your job between stages is to carry context
forward (subagents start cold and their reports never reach the user), to hold the scope line, and
to notice when the design is more expensive than the feature is worth.

## What the request should contain

What the feature does, why, how the player experiences it, and anything already decided (numbers,
item names, which bows it applies to). Most requests are a sentence or two — that is normal. The
gap between "a sentence" and "a spec" is Stage 0, and it is yours to close **with the user**, not
by assuming.

---

## Stage 0 — scope it, yourself

1. **Read the request.** Restate it as what the *player* ends up able to do. A feature described in
   implementation terms ("add a modData field") usually hides a design decision nobody has made.
2. **Check the history first.** `memory-project-history.md` records what was **removed** and why —
   the crossbow is gone and cannot come back by reverting a commit, and quivers were cut before v1
   (the Leather Quiver is a rebuild, not that code revived). A request that is really a
   resurrection has to be told apart from a new build **before** anyone plans it. Then check
   the vault's `Planning/` for prior art: several features here have a design doc that was never built, or was
   built differently.
3. **Draw the scope line explicitly.** Write down what is in and what is out, and say the out-list
   to the user. Feature work fails by growing, not by being wrong.
4. **Decide the deployment surface early.** Does this need to work on a dedicated server, and is it
   visible to *other* players? `lua/client` never runs on a dedicated server, no anim variable is
   implicitly networked, and an item that must survive is created in `lua/server`. Retrofitting
   this is expensive; deciding it now is free.
5. **Ask your clarifying questions in one round.** Only the ones that change the design:
   - which items it applies to — one bow, a tier, or **all 19**;
   - the numbers, and whether the player is meant to *feel* them (if they cannot be felt, they need
     a test, not a playtest);
   - sandbox-configurable or fixed;
   - does it need new art, models, animations or sound — see below;
   - does it have to work in multiplayer, and does a second player have to see it.

**Do not start locating until the scope line is agreed.** An agent pointed at an unscoped feature
returns everything.

### If it needs new art, models, animations or sound

**Nothing in this pipeline can produce a `.glb`, a texture, a 32×32 icon or a sound file.** That is
the user's Blender and paint time, and it is a **hard dependency, not a task** — so it gets
sequenced, not planned around.

- **Say so at Stage 0**, before the design exists. An asset dependency discovered at Stage 3 has
  already been planned around wrongly.
- **Split the plan in two**: the code half that is auditable without the asset, and the tasks the
  asset blocks. Tell `sherlock-stacktrace` to order the blocked tasks **last**, so the tree is never
  left with a red audit in the middle of a run. (Icons and clips are no longer audited — those
  tools were retired on 2026-09-01 — but the ordering rule still holds: a half-landed asset is
  worse than an un-started one.)
- **Name what the asset must satisfy when it arrives**, so the user is not exporting blind:
  - icons are **exactly 32×32** PNG (`models-and-icons.md` — check by hand, nothing audits it);
  - clips need the right name, a non-zero duration, and the `Dummy01` / `Translation_Data` rig
    objects intact — **a second rig in the Blender scene renames them, and the archer then renders
    enormous and crawls in place**;
  - **root motion is the character's ground speed** — compare every blend corner's root travel
    against vanilla's by hand (`animation-clips.md`); a wrong one animates perfectly and moves wrong;
  - re-exporting the nock clip is a **multiplayer** change, not an art one: `reload-timing-audit.py`
    re-derives `NockClipMs` from the `.glb` and fails if the constant is left behind.
- **Hand the blocked tasks back at Stage 4** with the asset spec, and pick them up when the file
  lands. Do not tick them, and do not let the feature reach `## Verification` without them.

### Then size the job

**The pipeline is skippable, and skipping it is a decision you state — not a shortcut you take.**
Five stages and three cold-started agents cost more than some features are worth.

Go straight to the work when **all** of these hold:

- the feature is a **documented, mechanical extension** of something that already exists — adding a
  compound colour is the clearest case, and `bow-color-variants.md` is the recipe for it;
- no new engine behaviour is involved — you are not asking whether the lever exists, you are using
  a lever this mod already pulls;
- an existing audit covers the result, so completeness is provable offline rather than by eye.

Then do it directly and say in your summary **which stages you skipped and why**. If any of the
three fails, run the pipeline: a feature that *looks* like an extension but touches a new engine
surface is exactly the case that produces code which runs fine and does nothing.

---

## Stage 1 — the locator agents

For a feature the question is not "what is broken" but **"what already exists that I should be
taking over instead of building beside"**. That is the framing to give them.

| Agent | Ask it | Give it |
|---|---|---|
| `decompiled-zomboid-explorer` | does the engine already do this, and what is the lever? | the one-sentence capability question, plus any script field or class already suspected — and ask for **vanilla precedent**, which its output contract already covers |
| `radarchery-mod-explorer` | what does this mod already have that this attaches to? | the feature and its surface, so it can name the registry tables, the subsystem files and the rule page |
| `mod-conflict-explorer` | will this collide with what is installed? | an **explicit mod list** — run it only when the feature touches a known integration surface (anim nodes, hand slots, hand masking, prone, item IDs, recipes matching on tags) |

Two things worth asking for by name, because they decide the design and are cheap to get now:

- **the script field**, if there is one. A field the engine already reads is worth months of Lua —
  `StrainModifier = 0` on 19 bows *was* the whole muscle-strain feature.
- **the overload set** of any engine method Lua will call. Kahlua picks wrong among same-arity
  overloads and this project has lost a release to it **twice**.

Run the independent ones **in the same message**. Then **relay a short summary to the user** — a
few lines per agent — because their reports are invisible to them.

---

## Stage 2 — `sherlock-stacktrace`

It plans features as well as bugs; in feature mode it designs **against the engine's actual
behaviour** rather than proving a causal chain. Hand it, in the prompt itself:

- the agreed scope, including the out-list;
- the deployment surface decided in Stage 0, and any asset dependency;
- each locator's **full report, pasted verbatim** — findings and **Read next** list, not
  summarised (the short summary you relay to the user is separate);
- **which locators you did not run, and why**;
- every number and name the user has already fixed, so it does not invent competing ones.

What to expect back, and what to insist on:

- **A named lever, cited.** "We will hook X" with a `File.java:line` behind it. A design with no
  engine citation is a guess, and a guess here produces code that runs fine and silently does
  nothing.
- **A file-structure table covering all of it** — the completeness checklist below is what to test
  it against.
- **Where the numbers live and how they are verified.** House pattern: the values go in a table in
  `RadArcheryRegistry.lua`, the logic stays pure (numbers in, number out, no engine objects), and a
  `luajit` test asserts the curve offline. That purity is the only reason a balance number that is
  invisible for fifteen shots is testable at all.
- **If the lever does not exist, that is a finding, not a failure.** Take it back to the user with
  what it would cost to build one — that is a scope decision, and it is theirs.

If it recommends a **new audit** under *Open questions*, that is the user's call. Extending an
existing audit is for core-path changes only (`CLAUDE.md`).

Relay the design and the plan shape, and **get a go-ahead before implementing.**

---

## Completeness — check the plan against this before implementing

New content fails by being *almost* complete, and the missing half is silent. **A new bow, arrow,
arrowhead, shaft or bow intermediate has its own per-item checklist** — the `add-archery-item`
skill (`.claude/skills/add-archery-item/`); hand `sherlock-stacktrace` that path, and check the
plan's file-structure table against it row by row. Walk this list too and strike out what does not
apply:

| Surface | Watch for |
|---|---|
| Item scripts | IDs stay in `module Base`; a per-bow change touches **every** file in `scripts/bows/`; a colour is rolled per instance on one item, never a separate id |
| Icons | exactly 32×32 PNG, and `Icon =` resolves |
| Translations | EN written first, then every other language — compare them by hand (`translations.md`) |
| Tags | a **closed registry** — an unresolved tag is silent, and a vanilla recipe matching on one has eaten our arrows before |
| AmmoType | every type needs a script-declared registrar; a missing one is a **hard crash on fire** |
| Models / muzzle | the `muzzle` block controls **hit registration**, not visuals — a wrong one culls hits |
| Fixing | exactly **one fixer per block**; a merged block silently drops 14 of 16 bows onto the engine's 10% rung |
| Recipes | a Fletching-chain recipe's Fast twin is GENERATED, not hand-written — re-run `tools/generate-bowyer-fast-recipes.py` after any edit to a source recipe or the twin silently keeps stale numbers |
| Loot | distribution injection, and the combined weight with RadGunMod |
| Sandbox / perks | `sandbox-options.txt` and `perks.txt` parse at **startup only**, and a malformed `perks.txt` is dropped with only a debug warning — surfacing much later as a `getPerkLevel(nil)` throw |
| Anim clips / nodes | node naming and selection ranking; `x_extends` / `x_include` are **banned** (they lowercase the path and `FileNotFound` on a Linux server) |
| Anim variables | any variable a node gates on must be registered with `addVariableToSyncList`, **from `lua/shared`** — client-only registration works until someone joins |
| Constants | command names, variable names and shared values live **once**, in a shared file, referenced by name — never spelled as a literal in a handler |
| Comments in `.txt` | `/* */` only; a `//` or an unpaired `/*` drops the **whole file** at parse time |

---

## Stage 2½ — stop here and hand off

**This command ends when the plan doc exists.** Implementation runs in a fresh session:

```
Plan written to `Planning/imp. plans/<file>.md`.
Clear context, then run:  /implement-plan <file>.md
```

Stages 0-2 are the expensive half of this window — the scoping round, three locator reports, the
rejected designs. None of it is needed to execute the plan, and the plan file is written to stand
alone precisely so it can be dropped. Carrying it into Stage 3 buys nothing and crowds out the plan,
which for a feature is the longest document in the run.

Before you hand off, check the plan file carries the **`## Approach`** section with its cited engine
lines, the **File Structure** table covering everything the completeness list above turned up, and
the **asset-blocked tasks last** with their specs. The cold session reads the file and nothing else;
a scope line agreed only in this conversation is a scope line that does not exist.

`/implement-plan` owns Stage 3 and Stage 4 from there — the dispatch, the report check (including
the **count** proving a per-item change reached every bow), the hand-back and the
`## Verification` record. Only continue in this session if the user asks you to; then follow
`/implement-plan` from its Step 3, since nothing is ticked and the tree is clean.

---

## Stage 4 — when the work comes back

`/implement-plan` closes the run, including the `## Verification` record. Two additions for a
feature:

- **Still open** also covers the **release tail**: the version bump, the release notes and
  `tools/sync-workshop.ps1`. The verification record gates these too — none of it should run against
  a feature nobody has watched work. Do not do them unprompted.
- **Any asset-blocked tasks** stay handed back with their spec until the file lands.

### If it does not work in game

That report is new evidence about the engine, not a reason to patch. Take it back to
`sherlock-stacktrace` with what was observed — a feature that "works but does nothing visible" is
almost always a lever that was never really connected, and a second round of edits on top will hide
it rather than fix it.

---

## The checkpoint

Write the `Checkpoint:` line at every stage boundary (see the vault's
`Documentation/pipeline-stages.md`), and stop to
ask **immediately** on any of these:

- the plan is growing new tasks during implementation;
- the design needs a mechanism the engine does not have;
- the file list has outgrown what the feature is worth;
- the same surface is being reworked a second time;
- the design is *fighting* the engine — guards to stop something firing, a value tuned to cancel
  another value, a hook re-registered to beat someone else's.

Ask: **are we building this the right way? is there an easier or more effective way?** Concretely:

- **Is there a script field or a data lever instead of Lua?**
- **Does the engine already do this?** Taking vanilla's mechanism over beats adding one beside it —
  that is how nock speed became one `setVariable` on `ReloadSpeed`, a field every vanilla firearm
  reload node already reads.
- Would a table in `RadArcheryRegistry.lua` do what a new handler is being written to do?
- Is a **sandbox option** the real request — the player wanting to tune it, not to be given a
  number?
- Is a smaller version of this feature worth 90% of it? Say which 10% is being dropped.
- Is this worth building at all right now? Recommending "not yet" is a legitimate outcome.

---

## Hard rules

The vault's `Documentation/pipeline-stages.md` holds them. One more that is specific to feature
work:

- **Never widen the scope line without asking.** The out-list from Stage 0 is a commitment, and
  quietly satisfying it is how a two-file feature becomes a twelve-file one.
