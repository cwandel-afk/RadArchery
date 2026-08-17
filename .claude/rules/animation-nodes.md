---
paths:
  - "42/media/AnimSets/**/*.xml"
  - "tools/node-selection-audit.py"
  - "tools/graph-audit.py"
---

# Bow node names shadow vanilla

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
`m_Priority 10` is house style only; what actually makes them beat vanilla is carrying one more
condition (`RadArcheryRangedType == bow`) than the node they shadow.

- **This is the axis other animation mods collide on, and naming has nothing to do with it.**
  Vanilla's `m_ConditionPriority` tops out at 10; **Lethal Stealth** (workshop `3531611692`, id
  `RET_LethalStealth`) uses up to 100. Its `aim/LTS_SneakAimLongFireArm.xml` declares node
  `SneakingAimingLong` (`aim`+`sneaking`+`Weapon==firearm`, `m_ConditionPriority 100`) which beat
  our `aim/aim_bow.xml` at cp 0 outright, so crouch-aiming a bow posed it as a rifle. **Vanilla has
  no crouched-aim node at all** — not one node in vanilla's `aim/` carries a `sneaking` condition,
  because vanilla crouch-aiming reuses the standing `aim_rifle`. LS invented the node, so no new
  bow *clip* could ever have fixed it; only outranking it can.
- **The fix is `aim/sneakAim_bow.xml`** — a crouch-only twin of `aim_bow.xml` at
  `m_ConditionPriority 150` gated on `sneaking == true`. **The number is not the safety; the
  `sneaking` gate is.** LS's `LTSProneKeyHandler.lua` calls `player:setSneaking(false)` when going
  prone, so prone and sneaking are mutually exclusive and this node provably cannot disturb LS's
  prone nodes. **Do not "simplify" it by putting a high `m_ConditionPriority` on `aim_bow.xml`
  instead** — that node has no `sneaking` gate, so it would also outrank the prone nodes and break
  lying-down aiming.
- **The two fire nodes took the opposite approach on purpose.** `FirearmSingle_Bow.xml` and
  `FirearmEmptySingle_Bow.xml` just carry `m_ConditionPriority 150` directly, with no crouch twin,
  because both are masked by `m_SubStateBoneWeights` to the spine/neck/prop bones: they **compose**
  the release over whatever posture is playing rather than driving the body, so winning
  unconditionally is correct even while prone. **Masked node → raise cp in place; full-body node →
  add a narrowly-gated twin.** They needed it: LS's `LTS_SneakingFirearmSingle.xml` `x_extends`
  `LTS_SneakingFirearmDefault` and so carries **7 effective conditions** against our 5, and
  crouch-firing a bow played `Bob_SneakingAiming_LongFireArmShoot`.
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
beats vanilla exactly the way we do — it shadows the same vanilla `m_Name`s and outranks them by
carrying extra conditions (`isFemale == true` plus `isCrawling == false`) at `m_ConditionPriority
0`. So on any character it is posing, its node simply holds more conditions than the bow node
shadowing the same name, and **14 of our 19 selectable bow nodes lost**: idle, walk, run, sprint,
both strafe nodes, aim, aim-strafe and the five sneak/low variants. The five that survived were
exactly the five already at cp 150. Locomotion lost outright; the aim nodes landed on an exact
**tie**, which `AnimState.addNode` breaks by insertion order — i.e. by the player's **mod load
order** — which is why aiming while strafing read as subtly off rather than plainly wrong, while
the cp-150 release nodes kept winning and composited a bow release over a rifle aim pose.

- **Fixed by 14 `femaleIdle_*` twins**, one per losing node, each `x_extends`-ing its base and
  adding `isFemale == true` at `m_ConditionPriority 150`. They are the one place in the mod that
  uses `x_extends` on purpose: a twin is only ever its base plus a condition, and the bases carry
  blend spaces, triangles, events and transitions that a flattened copy would let drift.
- **The `isFemale` gate is the safety, not the number** — the same principle as `sneakAim_bow.xml`.
  `FemaleIdleSetVariable.lua:143-151` clears `isFemale` while crawling, prone or in trees, so a twin
  provably cannot be selected there.
- **`isFemale` does not mean "the character is female".** FemaleIdle also sets it for men when its
  `enableMaleIdle` option is on (`FemaleIdleShared.shouldApplyIdle:91-100`). It really means "that
  mod is posing this character", which is exactly when we must outrank it. **Gate on the variable,
  never on the character's gender.**
- **Every twin also carries `ltsproneposition == false`.** At cp 150 a twin outranks Lethal
  Stealth's prone nodes (cp 100), and LS ships prone nodes in *every* state the twins occupy. Only
  FemaleIdle's Lua would otherwise keep them apart — a third mod's code protecting a second mod's
  nodes, which is too fragile to leave implicit.
- **`aim/femaleIdle_aim_bow.xml` additionally gates `sneaking == false`**, because
  `aim/sneakAim_bow.xml` is also cp 150 and owns the crouched case with its own aim-out
  transitions. Without it the two would tie at cp 150 and load order would choose.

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
