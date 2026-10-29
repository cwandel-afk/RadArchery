---
paths:
  - "42/media/AnimSets/**/*.xml"
---

# Bow node names shadow vanilla

> **Retired audits.** `anim-audit.py`, `graph-audit.py`, `node-selection-audit.py` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Every bow node under `AnimSets/player/` (idle, walk, run, sprint, the sneak states, both strafe
nodes, aim, aim-strafe, both fire nodes, and since 2026-10-14 the get-up, vault, shove and sit
nodes -- see "State-folder bow nodes" below) sets `<m_Name>` to the **exact** vanilla node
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
node strictly outranks the candidate — so the highest-ranked passing node wins, and a node that is
outranked is never even evaluated. **Nodes that TIE at the top rank are all made live, not broken**
(`AnimState.java:43-56`: equal rank does not break the loop), so two passing nodes with the same cp
and the same condition count both play. Any new node must be checked for an equal-count peer that
can pass with it.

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
- **The carve-outs are `ltsproneposition == false`** on the twenty-seven *standing* full-body
  nodes (fourteen locomotion/aim nodes, the ten full-body state-folder nodes of 2026-10-14, and the
  three full-body slingshot copies of 2026-10-23) -- 35 files carry the condition, the eight prone
  nodes included -- every node except the four masked fire nodes, the two masked shoves, the five masking shadows,
  the eight prone nodes (which gate it `true`), `aim/sneakAim_bow.xml` (kept out of prone by its
  `sneaking == true` gate, which LS clears) and the two `actions/` reload nodes. Re-count with
  `grep -rl "<m_Name>ltsproneposition</m_Name>" 42/media/AnimSets/player` before trusting the
  number -- **and the `inTrees` gates** the six `movement`/`run` nodes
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
  either attribute; write every node as a self-contained merge instead, as every node in the tree already is.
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

# `aim-strafe` is a second layer, not a state change

While aiming and moving, `aim-strafe/aim_bow.xml` (`aim_rifle`) plays on a **sub-layer** over the
root `strafe` node (`to_aim-strafe.xml`, `asSubstate`). A probe that logs only layer 0 never sees
it. With no `m_SubStateBoneWeights` it takes the engine defaults (`AnimNode.java:167-173`), which
cover the neck, head and both arms. On release it fades over its `m_BlendTime` 0.30, but the
engine's twist correction stops in one frame (`IsoPlayer.allowsTwist()`). So any disagreement
between the overlay clip and the base strafe clips shows as a snap at release. The clip side of
this, and the 0.01 release blend-in, are in `animation-clips.md` ("The aim-strafe overlay and the
twist cancel").

# State-folder bow nodes (getup, climbfence, shoveAim, shoveWithFirearm, sitonground-sitting)

Added 2026-10-14 (Bow Animation Rework), verified in single player; the dedicated-server and
second-observer pass is still owed before the 2.0 release. Twelve nodes in five new state
folders, each named byte for byte after the vanilla rifle node it shadows. **Folder casing is
vanilla's exactly** -- the engine walks these literally on Linux (`AnimState.java:75`), so
`sitonground-sitting`, `shoveAim`, `shoveWithFirearm` and the `firearm` sub-folder must never be
"tidied".

| File | `m_Name` | Clip | Gates beyond `Weapon` + `RadArcheryRangedType` |
|---|---|---|---|
| `getup/fromScrambleRifle_bow.xml` | `fromScrambleRifle` | `Bob_Rad_ScrambleFloorToIdle_Bow` | LTS, **`getUpWalk == false`** |
| `getup/fromScrambleToWalkRifle_bow.xml` | `fromScrambleToWalkRifle` | `Bob_Rad_ScrambleFloorToWalk_Bow` | LTS |
| `getup/fromScrambleToRunRifle_bow.xml` | `fromScrambleToRunRifle` | `Bob_Rad_ScrambleFloorToRun_Bow` | LTS |
| `getup/fromSitOnGround_Rifle_bow.xml` | `fromSitOnGround_Rifle` | `Bob_Rad_SitGround_Out_Bow` | LTS, **`getUpQuick == false`** |
| `climbfence/climbFenceStartFirearm_bow.xml` | `climbFenceStartFirearm` | `Bob_Rad_VaultOver_Start_Bow` | LTS, **`ClimbFenceOutcome STRNEQ fall`** |
| `climbfence/climbFenceEndFirearm_bow.xml` | `climbFenceEndFirearm` | `Bob_Rad_VaultOver_End_Bow` | LTS |
| `climbfence/vaultOverRunFirearm_bow.xml` | `vaultOverRunFirearm` | `Bob_Rad_VaultOver_Run_Bow` | LTS |
| `climbfence/vaultOverRunFailFirearm_bow.xml` | `vaultOverRunFailFirearm` | `Bob_Rad_VaultOver_RunFail_Bow` | LTS |
| `climbfence/vaultOverSprintFirearm_bow.xml` | `vaultOverSprintFirearm` | `Bob_Rad_VaultOver_Sprint_Bow` | LTS |
| `shoveAim/firearm/FirearmShove_bow.xml` | `FirearmShove` | `Bob_Rad_Shove_Bow` | none (masked); vanilla's `AttackFromBehind == false` **dropped** |
| `shoveWithFirearm/firearm/FirearmShoveNoAim_bow.xml` | `FirearmShoveNoAim` | `Bob_Rad_Shove_Bow` | none (masked); `Weapon` itself is **added** -- vanilla has zero conditions |
| `sitonground-sitting/sit_loop_Rifle_bow.xml` | `sit_loop_Rifle` | `Bob_Rad_SitGround_Idle_Bow` | LTS, **`hasTimedActions == false`**, **`ExtPlaying == false`** |

LTS = `ltsproneposition == false`. Every added condition carries its own `x_name`.

**They are flattened, not `x_extends`.** Every vanilla rifle node in these states is a fragment
extending a base, sometimes two deep, and the attribute is banned here (above). So each file is
the fully resolved vanilla node -- `PZXmlUtil.resolve` rules: the child wins per tag, a child
element with an `x_name` merges into the parent element of that name, an unnamed one into the
parent element at the same per-tag index (`PZXmlUtil.java:105-170, 430-440`) -- with only
`m_AnimName`, `m_ConditionPriority 500` and the gates changed. Every event, transition, bone weight
and speed scale is vanilla's. **The events are not decoration**: a node's events come from its
XML, not its clip (`AnimNode.java:107-108`), and the states listen for them --
`ClimbOverFenceState.java:70-79` (`VaultOverStarted`, `SetCollidable`, `FallenOnKnees`, and the
`SetVariable` steps that advance the climb), `PlayerSitOnGroundState.java:150-160`,
`SwipeStatePlayer.java:96` (`PistolWhipAnim`). A node that drops one breaks its state, not its
look. The nodes were generated by a scratch resolver rather than hand-flattened, and the resolver
was not kept (the audit set is closed); regenerate from the vanilla files, never by hand-merging.

**A flattened node must keep every field the merge supplied -- transitions included.** Learned on
`sprint/sprint_bow.xml`, which predates this section: vanilla `sprintFirearm` inherits
`<m_speedScale>1</m_speedScale>` on its `strafeRifle` and `aim_rifle` transitions from
`defaultSprint.xml:98,105` by the unnamed index merge, and our copy kept their blend times but
dropped it. The transition track's speed then fell back to the destination node's
(`AnimLayer.java:723-725`); sprint -> aim started two transition tracks, one stalled at weight
1.0, and the strafe node never left `isTransitioningIn` (`LiveAnimNode.java:675-677`), so the
archer froze in the last sprint frame. Restored 2026-10-14 (`sprint_bow.xml:148,154`). It only
surfaced once the transition played our own clip; **why the vanilla clip did not stall is
unproven.**

**The trap: cp 500 outranks more specific vanilla siblings the rifle node never beat.** Vanilla's
rifle nodes sit at cp 0 and lose, correctly, to siblings with more conditions. A bow node at 500
with only the usual gates would win those too, so each bold gate above re-excludes exactly the
case the vanilla rifle node lost:

- **`ClimbFenceOutcome STRNEQ fall`** -- vanilla `vaultOverSprintFail` (3 conditions) beats
  `climbFenceStartFirearm` (2) and carries `VaultSprintFallLanded`, whose handler drops the hand
  items and knocks the player to their knees (`ClimbOverFenceState.java:358-361`). Stealing it
  would skip the fall. **Accepted, not excluded:** outcome `falling` (no floor beyond the fence)
  lets our Start beat vanilla `climbFenceStartFalling` -- both play a plain Start and set
  `ClimbFenceStarted` at End, so only the clip differs. Excluding it would take Start to six
  conditions and **tie** it with Run/Sprint/RunFail, two live nodes. Start must stay below six.
- **`getUpWalk == false`** on the idle scramble get-up -- vanilla's `fromScramble` base has that
  gate, but `fromScrambleRifle` reuses the base's condition GUID for its `Weapon` condition, so the
  merge **overwrites** the gate instead of adding one. Flattened faithfully, the idle and walk
  get-ups tie whenever the player gets up walking. Vanilla tolerates its own tie; ours restores
  the gate.
- **`getUpQuick == false`** -- the quick stand-up (`fromSitOnGroundQuick_Rifle`, 3 conditions,
  its own clip) stays vanilla's.
- **`hasTimedActions == false`, `ExtPlaying == false`** -- vanilla's timed-action pose
  `sit_action` ties `sit_loop_Rifle` and `sit_ext_Rifle` beats it; both stay vanilla's.

**`STRNEQ` passes when the variable is unset** (`AnimCondition.java:114-130`), so
`ClimbFenceOutcome STRNEQ fall` is safe on a character that never climbed.

**The shoves are masked, so they take no `ltsproneposition` carve-out** (the rule above). The
unaimed shove keeps vanilla's upper-body mask: `Bip01_Spine1`, `Bip01_Neck`, `Bip01_BackPack`,
`Bip01_Prop1`, `Bip01_Prop2` with descendants; `Bip01_Spine` without descendants at the default
weight; `Bip01_Pelvis` without descendants at 0.5. **The aimed shove departs from vanilla twice,
by the user's decision (2026-10-14).** It masks the whole body with a single `Bip01` binding,
because the clip's motion is mostly the right leg and under the upper-body mask it read as a
twitch. And it drops vanilla's `AttackFromBehind == false`, so at cp 500 it outranks
`FirearmShoveBehind`: a bow never plays vanilla's rifle-butt `Bob_AttackRifleButt02_Hit`, and the
shove plays whether or not a zombie is near or behind. A non-bow firearm still gets vanilla's.

**Copied targets that name vanilla nodes a bow never lands on stay as they are** (`Idle`,
`climbFenceStart`, `defaultSprint`, `runRifle`); those transitions crossfade at `m_BlendTime`,
exactly as for a vanilla rifle. The vanilla transition clips copied in (`Bob_AimToIdle_Rifle` in
both shoves, `Bob_SitGround_toActionIdle` in the sit loop) are deliberate. **The sit-DOWN
(`sitonground/sit_in_Rifle`) has no bow node by decision** -- the snap into the rifle sit pose is
accepted.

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

## Slingshot nodes (2026-10-23)

Six nodes give the slingshot its own pose while every bow and the crossbow stay unchanged. **Each is
a byte copy of one bow node plus ONE condition, `RadArcherySlingshotLook STRNEQ ""`, with only its
clips changed.** Verified in SP and on a dedicated server with a watcher (`slingshot.md`).

| File | Copies | Conditions | Clip |
|---|---|---|---|
| `aim/aim_slingshot.xml` | `aim/aim_bow.xml` | 5 | `Bob_RadSlingshot_Aim` |
| `aim/sneakAim_slingshot.xml` | `aim/sneakAim_bow.xml` | 4 | `Bob_RadSlingshot_Aim` |
| `aim-strafe/aim_slingshot.xml` | `aim-strafe/aim_bow.xml` | 4 | `Bob_RadSlingshot_AimStrafe` |
| `strafe/strafeRifle_slingshot.xml` | `strafe/strafeRifle_bow.xml` | 5 | root + centre slot only |
| `ranged/firearm/FirearmEmptySingle_Slingshot.xml` | `FirearmEmptySingle_Bow.xml` | 6 | `Bob_RadSlingshot_Aim` |
| `ranged/firearm/FirearmSingle_Slingshot.xml` | `FirearmSingle_Bow.xml` | 6 | `Bob_RadSlingshot_Release` |

- **Why it outranks and why no bow can pass it.** Same cp 500, one more condition, so the copy
  sorts above its original: it wins when the gate passes and the original is picked up unchanged
  when it fails. A bow never writes the variable, and an unset variable fails `STRNEQ ""`
  (`AnimCondition.java:120-128`); `"0"` and `"1"` pass. An empty `<m_Value></m_Value>` parses to
  `""`, as vanilla `aim/aim.xml` uses it.
- **The gate is identity, not aim.** `RadArcherySlingshotLook` is written `"0"`/`"1"` for as long
  as a slingshot is held and `""` once it leaves (`slingshot-drawn-look.md`); both values pass, so
  the gate does not flip on the aim edge or during a release. **Keep it non-empty while a slingshot
  is held** or every slingshot node drops to its bow original.
- **Ties, checked exhaustively** (576 variable combinations x 4 states offline, 0 violations; 112
  with the gate removed). Every pair at an equal count is exclusive by a boolean that cannot be true
  together: `sneakAim_slingshot` (4) vs `aim_bow` (4) by `sneaking`; the two fire nodes (6) by
  `RangedWeaponEmpty`.
- **The vanilla `m_Name`s are kept** (`aim_rifle`, `strafeRifle`, `FirearmEmptySingle`,
  `FirearmSingle`) with their transitions verbatim, so the bow raise and lower clips still play
  into and out of the slingshot pose (`AnimNode.java:224`).
- **`strafeRifle_slingshot.xml` changes the root `m_AnimName` and slot 1 together**, and leaves
  slots 2-9 on the bow walk clips: the root must equal the slot carrying the primary track
  (`animation-clips.md`).
- **The two fire nodes are masked and take no carve-out**; the four full-body copies keep their
  originals' `ltsproneposition == false` where the original has it. No prone slingshot node: Lethal
  Stealth blocks a prone shot (`lethal-stealth.md`).
- **The gaps fall back to the bow pose**, never an empty one: after an equip an observer may get
  `RangedType` a few frames before the look variable; the reverse (a bow briefly in the slingshot
  pose after a swap) is cosmetic and bounded. Neither was visible on the server pass.
- `FirearmSingle_Slingshot.xml` keeps the bow node's `0.15` shot cue and sound cue, tuned on the
  bow clip; no mistimed shot was reported in SP or MP. Retune both together if the clip changes.

## Audit

**Run `python tools/node-selection-audit.py` after touching any bow node.** It replays the real
comparator against vanilla + RadArchery + every installed workshop mod that ships AnimSets, and
asserted a RadArchery node wins for nineteen bow scenarios when it was retired (plus guards that assert we do *not*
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
