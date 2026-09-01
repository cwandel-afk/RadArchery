---
paths:
  - "42/media/AnimSets/**/*.xml"
---

# Bow node names shadow vanilla

> **Retired audits.** `anim-audit.py`, `graph-audit.py`, `node-selection-audit.py` were removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Every bow node under `AnimSets/player/` (idle, walk, run, sprint, the four sneak states, both
strafe nodes, aim, aim-strafe and both fire nodes) sets `<m_Name>` to the **exact** vanilla node
name it shadows — `IdleRifle`, `walkrifle`, `runRifle`, `strafeRifle`, `FirearmSingle` and so on
— while keeping its own `*_bow.xml` **filename**. This is required, not cosmetic:
`AnimNode.findTransitionTo` matches a transition's `m_Target` against the **destination node's
`m_Name`** (`AnimNode.java:224`), not against a state or a folder. A bow node with a unique name
would never be the target of any transition, so every state change into it would silently degrade
to a raw crossfade at `m_BlendTime` and each transition's clip, blend times and speed scale would
be discarded. Sharing the name is safe because node identity is `parentState` + `name` (vanilla
itself reuses `aim_rifle` in both `aim/` and `aim-strafe/`), and the extra
`RadArcheryRangedType == bow` condition is what makes the bow node outrank the vanilla node it
shadows while the vanilla node stays the fallback for every other firearm.

**A condition is only as good as the variable's presence on the machine doing the drawing, and no
anim variable is implicitly networked.** A node gated on a variable this mod writes needs that
name registered in `RadArcheryAnimVars.lua`, or the node selects correctly for the archer and
fails for every other player — see [[animation-variable-sync]], which is the whole account. That
page no longer loads automatically when you edit an AnimSet XML, so follow this link when adding
or re-gating a condition.

When adding a bow node, read the target `<m_Name>` out of the vanilla XML — several vanilla names
differ in case from their filename. The `actions/` reload nodes are the exception: they are picked
by a `WeaponReloadType` condition, never by a transition target, so their distinct names
(`LoadBow`, `UnloadBow`, …) are load-bearing and must stay unique.

# Node SELECTION ignores `m_Priority` entirely

**It ranks by `m_ConditionPriority`, then condition count — nothing else.** This is decompiled
fact, not inference (`javap -c` over `projectzomboid.jar`); an earlier version of this file
claimed "selection is priority then condition count" and that claim cost a whole failed fix on
2026-08-13. `AnimNode.compareSelectionConditions(a,b)` is, in order: (1) if `isAbstract` differs
the abstract node loses; (2) `a.conditionPriority` vs `b.conditionPriority`; (3)
`a.conditions.length` vs `b.conditions.length`; (4) else 0. `AnimState.addNode` keeps
`AnimState.nodes` sorted **descending** by that comparator, and `AnimState.getAnimNodes` walks the
sorted list, skipping nodes whose conditions fail and **breaking** as soon as an already-passing
node strictly outranks the candidate — so the winner is the highest-ranked node whose conditions
pass, and a node that is outranked is never even evaluated.

`m_Priority` is read exactly once engine-wide: `AnimLayer` copies `AnimNode.getPriority()` into
`StartAnimTrackParameters.priority`, i.e. animation **track** blend priority. **Never try to fix a
selection problem by raising `m_Priority` — it cannot work.** The bow nodes' uniform
`m_Priority 10` is house style only; what actually makes them beat vanilla and every other mod is
the `m_ConditionPriority 500` band described below.

- **Every RadArchery node sits at `m_ConditionPriority 500` — exactly, not "at least".**
  `tools/node-selection-audit.py` fails on any node that drifts from that value. It sits well above
  the highest condition-priority anywhere else installed: vanilla tops out at 10, **Lethal Stealth**
  (workshop `3531611692`, id `RET_LethalStealth`) at 100, **GaelGunStore** at 36 (a cp fact only —
  never reference or copy that mod's assets, they do not exist here and would break silently). At
  500 a RadArchery node wins the *first* comparator term outright against every third-party node
  currently installed, before condition count is ever read.
- **The doctrine inverted.** This file used to teach "the number is not the safety; the gate is" —
  correct while bow nodes fought for rank on condition count against specific rivals (Lethal
  Stealth's invented crouch-aim node `aim/LTS_SneakAimLongFireArm.xml`, FemaleIdle's locomotion
  nodes). With every node uniformly at 500 that is backwards: **the number is now the mechanism
  that wins the contest, and the gates are the carve-outs that keep this mod from steamrolling
  postures it has no business overriding** — a prone Lethal Stealth player, a crawling character.
  Reading the old text against the current tree sends the next person to raise conditions instead
  of checking gates.
- **The carve-outs are `ltsproneposition == false`** on the fourteen *standing* full-body nodes
  (every node except the two masked fire nodes, the three masking shadows, and
  `idle/prone_bow.xml` — see below) **and the `inTrees` gates** the six `movement`/`run` nodes
  already carried. `idle/prone_bow.xml` is the mirror image: it gates `ltsproneposition == **true**`
  and is the one full-body node meant to win while lying down. Without `ltsproneposition == false` a full-body node at 500 would also outrank Lethal
  Stealth's own prone nodes and pose a prone archer standing up; `LTSProneKeyHandler.lua` sets
  `ltsproneposition` (and clears `sneaking`) on going prone, so the gate provably cannot disturb LS's
  prone posing.
- **Masked nodes take no carve-out, on purpose.** `FirearmSingle_Bow.xml`, `FirearmEmptySingle_Bow.xml`
  and the three `maskingleft`/`maskingright` shadows are masked by `m_SubStateBoneWeights` to a few
  bones: they **compose** over whatever posture is playing rather than driving the body, so winning
  unconditionally — even while prone — is correct. **Masked node → no carve-out needed; full-body
  node → needs one**, because a full-body node replaces the whole pose if it wins. A full-body
  node's carve-out is normally `ltsproneposition == false`; `idle/prone_bow.xml` inverts it to
  `true` rather than omitting it, which is the same discipline pointed the other way.
- **`isCrawling` is forbidden on bow nodes.** No node in vanilla or any installed mod is gated
  `isCrawling == true` — FemaleIdle gates `isCrawling == false` to exclude *itself* while crawling,
  and vanilla ships no crawl node in these states at all. Gating a bow node on `isCrawling == true`
  would hand a crawling archer to vanilla's rifle pose instead of leaving crawling alone. Four
  scenarios in `tools/node-selection-audit.py` pin this.
- **`aim/sneakAim_bow.xml` still needs its own `sneaking == true` gate against `aim/aim_bow.xml`'s
  `sneaking == false`.** Both now sit at the same `m_ConditionPriority 500` and are mutually
  exclusive by that gate rather than by a cp difference — see that file's header for the full
  reasoning, including why LS's invented crouch-aim node no longer needs a higher number to beat,
  only the uniform band.
- **The fourteen `femaleIdle_*` twins are gone and must not be recreated.** They existed to
  out-condition FemaleIdle node-by-node at the old per-rival cp values; the 500 band makes that
  unnecessary, since every base node now beats FemaleIdle's `m_ConditionPriority 0` outright before
  condition count is read. `x_extends` no longer appears anywhere in this mod, and **cannot** —
  see the ban below. See
  `memory-project-history.md` for the deletion record — re-derive a twin from its base if this is
  ever revisited, do not resurrect the deleted file.
- **`x_extends` and `x_include` are BANNED in this mod, and the reason is not style — they are
  unusable from inside any mod on a case-sensitive filesystem.** A node carrying one loads
  perfectly on Windows and throws `FileNotFoundException` out of `refreshAnimSets` at **server
  startup** on Linux. The mechanics, and why the failure is invisible from a Windows dev box, are
  below under "Why `x_extends` FileNotFounds on a Linux server". `tools/graph-audit.py` fails on
  either attribute; write every node as a self-contained merge instead, as all 19 already are.
- **`x_extends` merges a NAMED child element by its `x_name` GUID and an UNNAMED one by
  POSITION.** A child `<m_Conditions>` carrying an `x_name` overrides the parent entry with that
  GUID; one *without* an `x_name` is matched against the parent element at the same **per-tag
  index** and **overwrites it** — it is not appended (`PZXmlUtil.java:372-381`, and
  `NamedTagEntry.getUniqueKey` at `:344-346`, which keys an unnamed entry as `"node_" + index`).
  Two consequences, both of which have already bitten:
  - Counting a child's literal `<m_Conditions>` elements badly under-counts its rank —
    `LTS_SneakingFirearmSingle` has 1 literal and 7 effective.
  - Counting an unnamed child element as an *addition* badly **over**-counts it.
    `node-selection-audit.py` did exactly that until 2026-08-17 and scored FemaleIdle's
    `walkrifleKate` at 5 conditions where the engine sees 4, which mis-reported a genuine
    load-order **tie** on the aim nodes as a clean loss.
  - **Every condition this mod adds must therefore carry a unique `x_name`.** An unnamed one in a
    `femaleIdle_*` twin would silently overwrite its base's first gate instead of adding to it.

# The second cross-mod collision axis: `isFemale`

**[b42]Female Idle Stance Fix** (workshop `3782704301`, ids `FemaleIdle` and `FemaleIdleWalkRun`)
shadows the same vanilla `m_Name`s we do and outranks vanilla by carrying extra conditions
(`isFemale == true` plus `isCrawling == false`) at `m_ConditionPriority 0`. Before the
`m_ConditionPriority 500` band existed, that used to cost this mod 14 of its 19 selectable bow
nodes on any character it was posing — idle, walk, run, sprint, both strafe nodes, aim, aim-strafe
and the five sneak/low variants — because at parity on cp (both 0), selection fell through to
condition count and FemaleIdle's extra `isFemale` gate won outright, or tied it and left the result
to load order (which is why aiming while strafing used to read as subtly off rather than plainly
wrong).

**Fixed by moving every RadArchery node into the `m_ConditionPriority 500` band** (2026-08-18), not
by out-conditioning FemaleIdle node-by-node. At 500 every bow node now beats FemaleIdle's cp `0` on
the *first* comparator term, before condition count is ever read, so the fourteen `femaleIdle_*`
twins this mod used to ship (each `x_extends`-ing its base plus `isFemale == true` at
`m_ConditionPriority 150`) were deleted — a base node now wins on its own, and a twin that can
never win a selection contest is dead weight kept alive only by inertia. **Do not recreate them.**
`x_extends` no longer appears anywhere in this mod, and must not come back — quite apart from
being dead weight, every one of those twins was a Linux server boot error (next section); see
`memory-project-history.md` for the deletion record.

# Why `x_extends` FileNotFounds on a Linux server

Diagnosed 2026-08-18 from a dedicated-server boot log. The fourteen `femaleIdle_*` twins each threw

```
AnimNode.Parse threw an exception reading file:
  /home/container/.cache/mods/RadArcheryMPTest/42/media/AnimSets/player/movement/femaleIdle_walk_bow.xml
zombie.util.PZXmlParserException: Exception thrown while parsing XML file
  ".cache/mods/radarcherymptest/42/media/animsets/player/movement/walk_bow.xml"
Caused by: java.io.FileNotFoundException
```

— note the second path is the first one's **`x_extends` target, lowercased**. The chain:

1. `PZXmlUtil.parseXml` reads the child fine, then resolves its `x_extends` with
   `ZomboidFileSystem.resolveRelativePath(fileName, "walk_bow.xml")`.
2. `resolveRelativePath` ends in `getRelativeFile(base.lowercaseUri, …)`, which does
   `new File(absolutePath.toLowerCase(Locale.ENGLISH)).toURI()` before relativising
   (`ZomboidFileSystem.java:906-908` — confirmed in the shipped jar, not just the decompile).
   **The whole path is lowercased, mod folder and filename included.**
3. On a dedicated server the mod cache sits **under** the game base (`/home/container/.cache/mods/…`),
   so `URI.relativize` *succeeds* and returns `.cache/mods/radarchery/42/media/animsets/…` instead of
   bailing out and returning the argument untouched.
4. `resolveFileOrGUID` (`:1114-1122`) cannot repair it: `activeFileMap` is keyed by paths relative to
   the mod's **own** version dir (`media/animsets/player/movement/walk_bow.xml`), never by
   `.cache/mods/…` ones, so the lookup misses and the mangled string is returned verbatim.
5. `parseXmlInternal` opens it as a literal path. NTFS resolves it case-insensitively; ext4 does not.

**This is why it is startup-only and invisible in play.** The server parses AnimSets exactly once,
in `LuaManager.refreshAnimSets` from `GameServer.main`, before any player connects; animations
themselves are computed on each *client*, which on Windows never hits the bug. A Windows dev box,
a Windows client and even a Windows dedicated server all pass.

There is no casing of our own files that fixes this — the engine lowercases the path it built, not
one we supply. The only fix is not to use the attribute. Note the same trap applies to third-party
mods: `LTS_SneakingFirearmSingle.xml` `x_extends` a base, so on a Linux server that node does not
load at all, which `node-selection-audit.py` models as present.

- **`isFemale` does not mean "the character is female".** FemaleIdle also sets it for men when its
  `enableMaleIdle` option is on (`FemaleIdleShared.shouldApplyIdle:91-100`). It really means "that
  mod is posing this character", which is exactly when this mod must outrank it. Nothing here gates
  on `isFemale` any longer; the 500 band makes doing so unnecessary.
- **`FemaleIdleSetVariable.lua:143-151` clears `isFemale` while crawling, prone or in trees** — this
  is no longer load-bearing for RadArchery's own selection (the band wins regardless), but it is why
  FemaleIdle itself never contests this mod's `ltsproneposition`/`isCrawling` carve-outs on those
  states.
- **`aim/sneakAim_bow.xml` still needs its own `sneaking == true` gate against `aim/aim_bow.xml`'s
  `sneaking == false`**, now that both sit at the identical `m_ConditionPriority 500` — the two are
  kept apart by that gate, not by a cp difference. See that file's header for the full reasoning.

## Prone with a bow: a variable first, and now a pose of our own

**Read this whole section before adding anything prone-related** -- the design changed on
2026-08-25 and half the original reasoning still stands.

### What the sentinel does, and still does

While prone with a bow, `RadArcheryNockedArrow.lua` writes `RadArchery.ProneWeaponValue` into the
vanilla `Weapon` variable instead of `"firearm"`. That fails the `Weapon == firearm` gate on all
19 of this mod's bow nodes **and** on every third-party prone *rifle* node at once. Originally
that was the entire fix: nothing of ours won, and the archer fell through to whatever un-gated
weaponless prone pose the prone mod ships. **No bow node was added or changed for it** (2026-08-24)
-- a reader looking for a prone node in that commit should not conclude one was lost.

### Why there is one now

The weaponless fallback is *correct* but not good-looking: LS's `Bob_PronePosition` is a body lying
flat with empty hands and a bow attached to one of them. Chasing the bow's angle through
`maskingright/pronehandmask_bow.xml`'s `m_AnimName` was tried and abandoned -- that knob is a menu
of seven fixed poses, not a dial, and it can only turn the bow, never the arm.

`AnimSets/player/idle/prone_bow.xml` (2026-08-25) is a **full-body** node playing this mod's own
`Bob_RadIdleProne_Bow`. It shadows LS's `LTS_Idle_prone` name for the usual transition-reachability
reason and wins on the cp 500 band. **The sentinel did not go away -- it is now what *selects* that
node**, as well as what drops the archer out of third-party rifle poses.

**The old objection was specific, and it is worth understanding rather than repeating.** A node was
considered and rejected in 2026-08-24 because it would have had to name Lethal Stealth's
`Bob_PronePosition` -- an asset in another mod, which `anim-audit.py` structurally cannot check, so
a rename or unsubscribe on their side would have broken it silently. **That objection is about the
CLIP, not about the node.** Naming one of our own `Bob_Rad*` clips dissolves it entirely, and
`graph-audit.py` now pins exactly that: a full-body third-party shadow whose `m_AnimName` is not a
`Bob_Rad*` clip fails. What still comes from LS is the `ltsproneposition` variable -- a name, not an
asset, and one the node needs anyway to stay out of every standing state.

**Eight states are ours now, and `aim` is deliberately not.** The set grew on 2026-08-25 from the
idle pose to the whole prone posture:

| state(s) | clip | shadows |
|---|---|---|
| `idle` | `Bob_RadIdleProne_Bow` | `LTS_Idle_prone` |
| `movement`, `run`, `sprint` | `Bob_RadCrawl_Move_Bow` | `LTS_proneRun`, `LTS_proneSprint` |
| `strafe` | `Bob_RadCrawl_Move_Bow` | `LTS_strafeDefault_Prone` |
| `turning`, `turningIdle180`, `turningMovement180` | `Bob_RadProne_Bow` | `LTS_turn_*_prone` |

Three things in that table are LS's structure copied on purpose, not shortcuts:

- **The blend triangles are copied whole.** LS tessellates its prone spaces with four triangles
  (movement/run/sprint) and eight (strafe); the first version of these nodes shipped one each.
  `Anim2DBlendPicker.Pick` clamps a point outside every triangle to the convex hull rather than
  extrapolating, and all six slots name the same clip, so the under-tessellation was invisible --
  and would have stayed invisible right up until a second clip was added to a slot. Copy the full
  set.
- **One crawl clip drives movement, run AND sprint**, because LS does exactly that and varies only
  `m_SpeedScale` -- and that scale is LS's own `crawlNormalScale` / `crawlFastScale` **anim
  variable**, copied verbatim rather than resolved to a number, so an archer stays in step with
  every other prone character if LS retunes it.
- **Strafing reuses the crawl.** LS has a second clip there (`Bob_LTSCrawl`); this mod does not, and
  that is a decision. The archer's limbs cycle as though crawling forward while sidestepping.
- **Every prone turn is a STATIC pose.** All of LS's turn nodes play `Bob_PronePosition` while the
  *engine* rotates the character; there is no turn animation to match. That is also what made
  turning look wrong before these nodes existed: selection left our idle node and landed on a turn
  node holding LS's **empty-handed** pose, so the bow snapped away mid-turn and back afterwards.
  The L/R variants LS ships are not reproduced -- they differ only by a `targetTwist` gate and both
  play the same clip, so one node at cp 500 covers every twist direction.

**`aim` and `aim-strafe` stay LS's**, and should: prone with a bow blocks the shot
([[lethal-stealth]]), so an aim pose of ours would be dead weight. The sentinel still works by
absence there, which is why `prone_matrix()` keeps its differential assertion for those two rows.

### How it is verified

`node-selection-audit.py`'s `prone_matrix()` asserts a **differential** for every prone state
except those in its `PRONE_OWN_POSE` table: it selects twice from identical variables with only
`Weapon` changed and requires the sentinel's winner not be a rifle pose. For `idle` the assertion
inverts -- our node must win outright **and be playing `Bob_RadIdleProne_Bow`**. Naming the clip
matters: our node winning while playing a *standing* bow clip would be the original bug wearing
this feature's clothes, and checking the origin alone would pass it. That docstring carries the
rest of the reasoning, including why a differential is right everywhere else.

A side effect worth knowing: the node also fixes female archers, who previously lost prone idle to
FemaleIdle's `IdleRifleKate` -- a **standing** pose -- entirely independently of this mod.

### Scratch clips

An animator iterating on one clip re-exports it alone under an `aBob_*` name, so it cannot collide
with the shipped clip in the engine's global name map (the engine merges every clip in every `.glb`
into one map keyed by INTERNAL name, so two files claiming `Bob_RadIdleProne_Bow` is a real
collision). A node may point at one of those while tuning. **It must never ship** -- the node would
reference a working copy. `graph-audit.py` prints every scratch reference on each run and turns it
into a hard failure under `python tools/graph-audit.py --ship`; `node-selection-audit.py` strips the
marker before comparing so its clip assertions keep working mid-tune.

## Audit

**Run `python tools/node-selection-audit.py` after touching any bow node.** It replays the real
comparator against vanilla + RadArchery + every installed workshop mod that ships AnimSets, and
asserts a RadArchery node wins for nineteen bow scenarios (plus guards that assert we do *not*
win). Nothing else in the repo can see this defect class, because it only exists when two mods
are installed together.

**Every scenario runs twice, once with `isFemale` false and once true**, and a scenario whose
winner merely *ties* a third-party node fails just as loudly as one we lose — a tie is decided by
mod load order, which is a coin flip, not a win. Both behaviours were added on 2026-08-17: the
audit had no `isFemale` key at all, and `Node.check` reads a missing variable as `false`, so every
FemaleIdle node failed its own gate and the whole suite was green while a female character's bow
locomotion was broken in fourteen nodes. **Adding a scenario is not optional when adding a node**:
sprint, strafe, aim-strafe and the four sneak states had no scenario either, which is why they
went unnoticed.

The audit's variable lookup is **case-insensitive**, matching
`AnimationVariableHandlePool.java:41` (`key.toLowerCase()`) and `AnimationVariableHandle.equals`
(`:18`, `equalsIgnoreCase`). It was case-sensitive until 2026-08-17, which silently read our
strafe nodes' `Aim` gate as absent — i.e. as `false` — and handed the contest to the wrong node. Its "highest third-party contender" listing is **informational only** — a
node merely out-ranking ours is not a bug, since LS's prone nodes outrank every bow node and
should. Requires the game installed at the `VAN` path; skips cleanly otherwise.

**The workshop glob is `*/mods/*/*/media/AnimSets/player`, and the third `*` is load-bearing.**
It was the literal `42` until 2026-08-13, which silently skipped every mod pinning a point
release — Lethal Stealth ships `42`, **Fancy Handwork ships `42.19`**. The audit cheerfully
reported "third-party anim mods detected: LethalStealth" while Fancy Handwork sat installed and
breaking the bow grip. A mod shipping several build folders is reduced to its highest.
