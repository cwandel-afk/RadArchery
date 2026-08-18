# Bow animation nodes win outright — design

**Date:** 2026-08-18
**Status:** approved, not yet implemented
**Scope:** `42/media/AnimSets/player/**`, `tools/node-selection-audit.py`, `tools/graph-audit.py`,
`.claude/rules/animation-nodes.md`, `.claude/rules/animation-masking.md`,
`.claude/rules/memory-project-history.md`, and the `RadArcheryMPTest` port.

## Goal

While a RadArchery bow is in the primary hand, this mod's animation nodes must be selected over
any other mod's, **including mods that are not installed on the developer's machine**. Today they
win by a margin that depends on how many conditions somebody else's node happens to carry, which
has already silently broken twice (Lethal Stealth's crouch-aim node, FemaleIdle's fourteen
locomotion nodes).

## Non-goals

- Winning in postures where this mod ships no bow clip. Prone and pushing through trees stay with
  whoever owns them — see [Carve-outs](#2-carve-outs). Crawling was investigated and needs no
  carve-out; see [the rejected candidates](#two-candidate-carve-outs-both-rejected-on-evidence).
- Changing any clip, blend space, transition or pose. This is a *selection* change only.
- Guaranteeing a win against a mod that deliberately picks a higher priority than ours. No such
  guarantee exists in the engine; see [Known limits](#known-limits).

## Background: how selection actually ranks

`AnimNode.compareSelectionConditions(a, b)` (decompiled, `AnimNode.java`) is, in order:

1. if `isAbstract` differs, the abstract node loses;
2. `a.conditionPriority` vs `b.conditionPriority`;
3. `a.conditions.length` vs `b.conditions.length`;
4. otherwise 0.

`AnimState.addNode` keeps `AnimState.nodes` sorted descending by that comparator, and
`AnimState.getAnimNodes` walks the sorted list, skipping nodes whose conditions fail and breaking
as soon as an already-passing node strictly outranks the candidate. So the winner is the
highest-ranked node whose conditions pass.

`m_ConditionPriority` is a plain `int` (`AnimNode.java:32`), so the usable ceiling is 2³¹−1.
`m_Priority` is **not** part of selection — engine-wide it is read once, by `AnimLayer`, which
copies it into `StartAnimTrackParameters.priority` (animation *track* blend priority). Raising it
cannot fix a selection problem.

Highest `m_ConditionPriority` observed across everything installed:

| Source | max cp |
|---|---|
| LethalStealth | 100 |
| GaelGunStore | 36 |
| vanilla | 10 |
| FemaleIdle / FemaleIdleWalkRun / FancyHandwork / BrutalHandwork | 0 |
| **RadArchery today** | **150** on 19 nodes, **0** on the other 16 |

### Why the bows cannot simply be reclassified

Renaming nodes cannot help: `m_Name` decides which node a *transition* resolves to
(`AnimNode.findTransitionTo`, `AnimNode.java:224`), not rank. Shadowing the vanilla name is
mandatory and unrelated to this change.

Giving bows their own `Weapon` value — so that every third-party `Weapon == firearm` gate simply
misses — is also closed. `Weapon` is written by the engine from
`WeaponType.getWeaponType(this).getType()` (`IsoPlayer.java:1272`, `IsoGameCharacter.java:3722`
and `:4155`, `TeleportPacket.java:73`), and `WeaponType` is a hard Java enum
(`zombie/inventory/types/WeaponType.java:19`, `FIREARM("firearm", …)`). A script cannot mint a new
member, and a Lua `setVariable` would be overwritten by the engine on the next update.

**`m_ConditionPriority` is therefore the only lever.**

## Decisions

Three questions were settled before design:

1. **Carve-outs are kept.** Prone and in-trees stay with the mod that owns them. Crawling was
   part of this decision as put, but verification found no mod or vanilla node owns it in these
   states, so no gate is warranted — the decision stands, the gate does not.
2. **The fourteen `femaleIdle_*` twins are deleted**, not kept as dead files.
3. **Built in `RadArchery` first**, then ported to `RadArcheryMPTest` for parity. Selection is
   client-side and script-parsed at startup; nothing here crosses the wire, so the MP-only failure
   class that the twin exists to catch does not apply.

## Design

### 1. One priority band: `500`

Every RadArchery animation node carries **exactly `m_ConditionPriority = 500`** — all 21 that
remain after the twins are deleted, including the two `actions/` nock nodes, which sit at 0 today
and are excluded from the audit entirely.

`500` is 5× the highest value installed (LethalStealth's 100) and 50× vanilla's ceiling of 10 —
clearly deliberate rather than bumped-by-one, while staying a number a human reads at a glance.
It is defined once in the audit as `RAD_CP` and asserted per node.

The band's *size* is not what does the work; being above everyone is. A larger number would buy
more headroom against a hypothetical future mod that also escalates, but nothing prevents that at
any value (see [Known limits](#known-limits)), so the readable number is preferred.

The consequence is the point of the whole change: **condition count stops participating.** No node
below the band can win no matter how many conditions it stacks, so a third-party mod adding a
condition — the exact event that broke crouch-aim and the fourteen locomotion nodes — can no
longer change the outcome.

### 2. Carve-outs

At `500` these gates are no longer a tiebreak aid. They are **the only thing** keeping the mod
out of postures it ships no clip for. Which gates a node needs was determined by scanning every
installed source for nodes carrying each variable, restricted to the eleven states this mod ships
into:

| State | `ltsproneposition` | `inTrees` |
|---|---|---|
| `actions` | LethalStealth | — |
| `aim` | LethalStealth | — |
| `aim-strafe` | LethalStealth | — |
| `idle` | LethalStealth | — |
| `maskingleft` | LethalStealth | — |
| `maskingright` | LethalStealth | — |
| `movement` | LethalStealth | vanilla, FemaleIdle, LethalStealth |
| `ranged/firearm` | LethalStealth | — |
| `run` | LethalStealth | vanilla, FemaleIdle, LethalStealth |
| `sprint` | LethalStealth | LethalStealth (prone only) |
| `strafe` | LethalStealth | — |

The table says *where a competing node exists*, not where a gate is taken. The `actions` row is the
one place a gate is deliberately declined despite a competitor — see
[The prone nock](#the-prone-nock-a-bug-that-turned-out-not-to-exist).

**Full-body nodes get the gates; masked nodes do not.** This preserves the existing doctrine
(`animation-masking.md`): a node in `maskingleft`/`maskingright`, and the two `ranged/firearm`
release nodes, is masked by `m_SubStateBoneWeights` to a handful of bones and *composites* over
whatever posture is playing rather than driving the body. Winning there while prone is correct and
is already the shipped behaviour at cp 150. Adding a prone gate to them would be a regression.

#### Two candidate carve-outs, both rejected on evidence

An earlier revision of this spec called for two additional gates. Verification showed neither is
real, and adding them would have been actively harmful. They are recorded here so the question is
not reopened.

- **`isCrawling == false` — rejected.** **No node in vanilla or in any installed mod is gated
  `isCrawling == true`.** The variable is FemaleIdle's *self-exclusion* switch: every one of its
  nodes carries `isCrawling == false` so that it steps aside while crawling and lets a **vanilla**
  node pose the character. Vanilla in turn draws no distinction — it ships no crawl-specific node
  in `idle`, `movement`, `run` or `sprint`, and no `crawling` state folder exists. So gating our
  bow nodes on it would not hand crawling to a mod that owns it; it would hand a crawling bow
  player to **vanilla's rifle pose**. That is a regression, not a carve-out.
- **`inTrees == false` on `sprint/sprint_bow.xml` — rejected.** The only in-trees competitor in
  `sprint` is `LTS_proneSprint2.xml`, which is itself gated `ltsproneposition == true`. The prone
  gate already excludes it, and vanilla ships no in-trees sprint node. The gate would be dead
  weight.

The six `movement`/`run` nodes keep the `inTrees` gates they already carry: vanilla's
`inTreesRifle` is a genuine, non-prone competitor in exactly those two states.

**`actions/LoadBow.xml` and `actions/UnloadBow.xml` take no carve-out at all** — they win
unconditionally, like the masked nodes, and this deliberately *changes* behaviour. The carve-out
principle is "stay out of postures where this mod ships no clip"; here it ships one, and no other
mod ships a bow prone nock. An earlier revision also justified this as fixing a bug; that bug
turned out not to exist (see [The prone nock](#the-prone-nock-a-bug-that-turned-out-not-to-exist)),
and the principled rationale above is the whole of it. No competitor can pass for `bownock`, so
the gate's presence or absence changes no behaviour today; it is omitted because the carve-out
principle does not apply, not because anything is broken. Cost accepted: the nock clip is
full-body, so for its duration a prone player's pose reads as the standing nock.

`aim/sneakAim_bow.xml` needs no prone gate — LethalStealth's `LTSProneKeyHandler.lua` calls
`player:setSneaking(false)` when going prone, so its `sneaking == true` gate cannot pass there.
This is the existing argument for that file and is unchanged.

#### The prone nock — a bug that turned out not to exist

**An earlier revision of this spec claimed nocking a bow while prone plays a handgun rack
animation. That claim was false, and it was mine.** It is kept here, corrected, because the way it
was produced is a live trap that this repo has already been bitten by twice.

The claim came from scanning LethalStealth's `actions/` nodes for their conditions and finding
this:

```
cp=0   LTS_LoadDblBarrel_Prone.xml    [ltsproneposition=true]
cp=0   LTS_LoadHandgun_Prone.xml      [ltsproneposition=true]
cp=2   LTS_RackDblBarrel_Prone.xml    [ltsproneposition=true]
cp=2   LTS_RackHandgun_Prone.xml      [ltsproneposition=true]
```

Gated on prone alone, those would pass during *any* prone Reload — including a bow nock — and the
cp-2 pair would outrank `LoadBow` at cp 0. The reasoning was sound; the input was not. That scan
read each file's **literal** `<m_Conditions>` elements and never resolved `x_extends`. Resolved,
the same four nodes read:

```
cp=0   LTS_LoadHandgun_Prone.xml   [PerformingAction=Reload, WeaponReloadType=handgun,
                                    isLoading=true,  ltsproneposition=true]
cp=2   LTS_RackHandgun_Prone.xml   [PerformingAction=Reload, WeaponReloadType=handgun,
                                    isRacking=true,  ltsproneposition=true]
```

Every one of them inherits a `WeaponReloadType` of `handgun` or `doublebarrelshotgun`, so **none
can pass while `WeaponReloadType == bownock`.** `LoadBow` already wins a prone nock today and the
band changes nothing about it.

This is the identical undercount `animation-nodes.md` records for `LTS_SneakingFirearmSingle` — 1
literal condition, 7 effective. **Count effective conditions, never literal ones.** The audit's own
`Node` class resolves `x_extends` correctly; the mistake was scanning with a throwaway parse
instead of using it.

What survives: the `actions` state genuinely was excluded from the audit on faulty reasoning — its
nodes are "picked by `WeaponReloadType`, never by this contest", but selection runs there like
anywhere else and `WeaponReloadType` is just another condition. That exclusion is removed and the
state gets scenarios, including a prone one asserting the nock stays ours. It is an assertion about
a property worth holding, not a regression test for a defect.

Moving both nodes to `500` with no prone gate fixes this as a side effect. It is called out
here so the behaviour change is a recorded decision rather than an unexplained diff.

### 3. Delete the fourteen `femaleIdle_*` twins

Each twin is exactly its base plus `isFemale == true` plus a `ltsproneposition == false` gate
(and, on `aim/femaleIdle_aim_bow.xml`, `sneaking == false`). They exist only because the bases sat
at cp 0 and lost to FemaleIdle on condition count. Once a base carries `500` the twin can never
be selected — its base outranks it — so it is dead weight and a second file per state that can
drift.

Their `ltsproneposition == false` gates migrate to the bases (§2). Their `isFemale == true` is
dropped: at `500` the mod beats FemaleIdle regardless of which character it is posing.

Deleting these is deliberate and, like the crossbow and quivers, should not be undone by reverting
a commit. Recorded in `memory-project-history.md`.

### 4. Make ordering *within* the mod explicit

At a single flat band, our own nodes in one state still resolve by condition count. That is safe —
nobody else reaches the band, so an outsider cannot perturb it — but it makes each node's
behaviour depend on its neighbours' condition counts, which is the mechanism this change exists to
remove. Eight negative gates make every node's selection depend only on its own conditions:

| File | gate to add | so it stops competing with |
|---|---|---|
| `aim/aim_bow.xml` | `sneaking == false` | `aim/sneakAim_bow.xml` |
| `idle/idle_bow.xml` | `sneaking == false` | `idle/sneakidleRifle_bow.xml` |
| `idle/sneakidleRifle_bow.xml` | `nearWallCrouching == false` | `idle/sneakIdleLowRifle_bow.xml` |
| `movement/walk_bow.xml` | `sneaking == false` | `movement/sneakWalkRifle_bow.xml` |
| `movement/sneakWalkRifle_bow.xml` | `nearWallCrouching == false` | `movement/sneakWalkLowRifle_bow.xml` |
| `run/run_bow.xml` | `sneaking == false` | `run/sneakRunRifle_bow.xml` |
| `run/sneakRunRifle_bow.xml` | `nearWallCrouching == false` | `run/sneakRunLowRifle_bow.xml` |
| `strafe/strafeRifle_bow.xml` | `Aim == true` | `strafe/strafeRifle_NoAim_bow.xml` |

Adding a *negative* gate only ever removes a node from contention where it should already have
lost, so the direction is safe.

`ranged/firearm` and `actions` need nothing: `RangedWeaponEmpty` and `isLoading`/`isUnloading`
already make each pair mutually exclusive.

**Every condition this mod adds carries a unique `x_name` GUID.** An unnamed `<m_Conditions>` is
merged by per-tag index and *overwrites* the entry at that index rather than appending
(`PZXmlUtil.java:372-381`). This rule is unchanged and still applies to every edit here.

### 5. Resulting node inventory

21 files, all at `m_ConditionPriority = 500`:

| File | kind | carve-outs after this change |
|---|---|---|
| `actions/LoadBow.xml` | full-body | none, by decision |
| `actions/UnloadBow.xml` | full-body | none, by decision |
| `aim/aim_bow.xml` | full-body | prone |
| `aim/sneakAim_bow.xml` | full-body | — (sneaking gate covers prone) |
| `aim-strafe/aim_bow.xml` | full-body | prone |
| `idle/idle_bow.xml` | full-body | prone |
| `idle/sneakidleRifle_bow.xml` | full-body | prone |
| `idle/sneakIdleLowRifle_bow.xml` | full-body | prone |
| `movement/walk_bow.xml` | full-body | prone, trees |
| `movement/sneakWalkRifle_bow.xml` | full-body | prone, trees |
| `movement/sneakWalkLowRifle_bow.xml` | full-body | prone, trees |
| `run/run_bow.xml` | full-body | prone, trees |
| `run/sneakRunRifle_bow.xml` | full-body | prone, trees |
| `run/sneakRunLowRifle_bow.xml` | full-body | prone, trees |
| `sprint/sprint_bow.xml` | full-body | prone |
| `strafe/strafeRifle_bow.xml` | full-body | prone |
| `strafe/strafeRifle_NoAim_bow.xml` | full-body | prone |
| `ranged/firearm/FirearmSingle_Bow.xml` | masked | none, by design |
| `ranged/firearm/FirearmEmptySingle_Bow.xml` | masked | none, by design |
| `maskingleft/offhandmask_bow.xml` | masked | none; keeps `RadArcheryNocked` |
| `maskingright/primaryhandmask_bow.xml` | masked | none; keeps `RadArcheryNocked` |

Deleted: the fourteen `femaleIdle_*` files across `aim`, `aim-strafe`, `idle`, `movement`, `run`,
`sprint`, `strafe`.

Optional cosmetic normalisation: this mod spells the trees variable `intrees` in `walk_bow.xml`
and `run_bow.xml` and `inTrees` in the four sneak nodes. Both work — the lookup is case-insensitive
(`AnimationVariableHandlePool.java:41`, `AnimationVariableHandle.equals:18`) and **vanilla is
itself inconsistent** (`inTrees` ×6, `intrees` ×2). Standardise on `inTrees` for readability only;
this fixes nothing.

## Audit changes

`tools/node-selection-audit.py` is where the durability guarantee actually lives. Today it can
only prove "we beat the three mods installed on this machine".

1. **`RAD_CP = 500` constant**, plus a check that every RadArchery node carries exactly it.
   Fails on a node left behind.
2. **Synthetic adversary.** For each scenario, fabricate a node into the state at `RAD_CP - 1`
   whose conditions are exactly the scenario's variables — so it always passes, with maximal
   condition count — and assert RadArchery still wins. This is what upgrades the claim from
   *"we beat these three mods"* to *"we beat anything below the band, installed or not."*
3. **Ceiling test.** A second adversary at `RAD_CP` with one more condition must **win**,
   documenting exactly where the band ends and proving the audit can still detect a loss.
4. **New crawling *scenarios*, not guards.** Because no node anywhere owns crawling in these
   states, RadArchery must **win** with `isCrawling == true` in `idle`, `movement`, `run` and
   `sprint` — a crawling bow player should keep the bow pose, not fall back to vanilla's rifle.
   These are added to the must-win list, which also pins the rejected carve-out so a future reader
   cannot quietly reintroduce it without turning four scenarios red. Existing prone and in-trees
   guards stay — they are now the primary safety net for the carve-outs rather than a secondary
   check.
5. **Three new `actions/` scenarios** — nock, un-nock, and **nock while prone** — each with the
   synthetic adversary. This state is skipped outright today on the reasoning that it is "picked by
   `WeaponReloadType`, never by this contest"; that exclusion is what hid the handgun-rack bug, and
   it is removed. The prone scenario must show RadArchery winning, and would have failed before this
   change — it is the regression test for the fix.
6. **Twin expectations removed.** Both gender columns stay: `isFemale` must now be irrelevant, and
   the audit should prove that rather than assume it.

`tools/graph-audit.py`: remove the two stale `femaleIdle_*` comments (`:106`, `:189`). Its
`THIRD_PARTY_SHADOW` table is unaffected.

## Documentation changes

- **`.claude/rules/animation-nodes.md`** — the ranking half is rewritten. The current doctrine
  reads *"the number is not the safety; the gate is."* After this change it **inverts**: the number
  is the mechanism, and the gates are the carve-outs. Someone reading today's text against the new
  files would be actively misled, so this is not optional. The `m_Priority` warning, the node-naming
  rule and the `x_extends` merge semantics all stay as-is.
- **`.claude/rules/animation-masking.md`** — note that masked nodes deliberately take no carve-outs.
- **`.claude/rules/memory-project-history.md`** — record the twin deletion.

## Testing

| Check | Asserts |
|---|---|
| `python tools/node-selection-audit.py` | every scenario won, including against the synthetic adversary; every guard still lost |
| `python tools/graph-audit.py` | graph still wired; no orphaned reference to a deleted twin |
| `python tools/anim-audit.py` | every clip named still exists |
| `python tools/parity-audit.py` | no drift against `RadArcheryMPTest` after the port |

Then in-game, one carved bow and one compound: standing, crouched, low-crouch, walk, run, sprint,
strafe, aim, fire, nock. With Lethal Stealth installed, confirm prone locomotion and prone aim
still pose as LS, and that **nocking while prone now plays the bow nock rather than a handgun
rack** — the one behaviour this change deliberately takes from another mod. Scripts
and `AnimSets` parse at startup only, so each pass needs a full restart — `/reloadlua` cannot
reload any of this.

## Risks and known limits

- **No absolute guarantee exists.** A future mod that picks `m_ConditionPriority > 500` wins.
  The engine offers no "final say" mechanism. The band only has to sit above anyone reasonable, and
  the ceiling test documents where it ends.
- **The trade accepted here is directional.** Before: another mod could break our bow pose. After:
  we can break another mod's *newly invented* posture, if it introduces one that none of
  `ltsproneposition` / `inTrees` covers. Given the goal, this is the right side to
  err on, but it is a real exposure and the reason the carve-out list is written down.
- **The audit still cannot see multiplayer** — irrelevant here, since nothing in this change
  crosses the wire, but stated so the exclusion is not mistaken for coverage.
- **Deleting the twins is not revert-safe** in the sense that reverting the commit would restore
  files that are dead against the new bases. Treat the deletion as final and re-derive from the
  bases if the decision is ever revisited.
