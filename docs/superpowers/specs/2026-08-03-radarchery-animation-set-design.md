# RadArchery — New Animation Set

**Date:** 2026-08-03
**Mod:** RadArchery (`mods/RadArchery/`)

## Goal

Replace RadArchery's entire bow animation set with newly authored clips, and extend the
animation graph to cover states the old set never had (sneak walk/run/idle at both crouch
levels, directional strafe with and without aim). The old clips are deleted; the crossbow
reload clip is the sole survivor.

## Asset inventory

All new clips live in `42/media/anims_X/Bob/` as `.glb`, are 0.667s (20 frames @ 30fps —
the vanilla loop length), and carry an internal action name identical to their filename.

The engine resolves clips by **internal action name**, not filename: `FileTask_LoadAnimation`
loads `media/anims_X/Bob/<m_AnimName>.glb`, then `ModelManager.java:1740` merges *every* clip
in that file into one global map keyed by internal name, which `AnimationPlayer.java:427`
looks up. Names matching filenames is what makes this work — keep that invariant on every
future export.

**Present (15):**

`Bob_RadIdle_Bow`, `Bob_RadIdleSneak_Bow`, `Bob_RadIdleLowSneak_Bow`,
`Bob_RadWalk_Bow`, `Bob_RadWalkSneak`, `Bob_RadWalkLowSneak_Bow`,
`Bob_RadRun_Bow`, `Bob_RadRunSneak_Bow`, `Bob_RadRunLowSneak_Bow`,
`Bob_RadStrafeAimRifle_Left_Bow`, `Bob_RadStrafeAimRifle_Right_Bow`,
`Bob_RadStrafe_Left_Bow`, `Bob_RadStrafe_Right_Bow`,
`Bob_RadBow_Aim`, `Bob_RadBow_Release`

**Pending (2)** — nodes stay wired; these states show bind pose until the files land:

- `Bob_RadBow_Reload` — the nock, for `LoadBow.xml` / `UnloadBow.xml`
- `Bob_RadSprint_Bow` — for `sprint/sprint_bow.xml`

**Restored (1):** `Bob_Reload_Crossbow` (2.767s), recovered from git history. The crossbow
keeps working exactly as it does today; its nodes are untouched.

**Naming convention:** actions are `Bob_RadBow_<Action>`; locomotion is `Bob_Rad<State>_Bow`.
`Bob_RadWalkSneak` breaks the convention (no `_Bow` suffix) but its internal name matches its
filename, so it resolves correctly and is left as-is.

## Node map

| Node file | Clip(s) | Action |
|---|---|---|
| `idle/idle_bow.xml` | `Bob_RadIdle_Bow` | retarget |
| `idle/sneakidleRifle_bow.xml` | `Bob_RadIdleSneak_Bow` | retarget (drops `Bob_BowStrafe` placeholder) |
| `idle/sneakIdleLowRifle_bow.xml` | `Bob_RadIdleLowSneak_Bow` | new |
| `movement/walk_bow.xml` | `Bob_RadWalk_Bow` | retarget |
| `movement/sneakWalkRifle_bow.xml` | `Bob_RadWalkSneak` | new |
| `movement/sneakWalkLowRifle_bow.xml` | `Bob_RadWalkLowSneak_Bow` | new |
| `run/run_bow.xml` | `Bob_RadRun_Bow` | retarget |
| `run/sneakRunRifle_bow.xml` | `Bob_RadRunSneak_Bow` | new |
| `run/sneakRunLowRifle_bow.xml` | `Bob_RadRunLowSneak_Bow` | new |
| `aim/aim_bow.xml` | `Bob_RadBow_Aim` | retarget |
| `aim-strafe/aim_bow.xml` | `Bob_RadBow_Aim` | retarget |
| `strafe/strafeRifle_bow.xml` | `Bob_RadStrafeAimRifle_Left/Right_Bow`, `Bob_RadWalk_Bow`, `Bob_RadBow_Aim` | new |
| `strafe/strafeRifle_NoAim_bow.xml` | `Bob_RadStrafe_Left/Right_Bow`, `Bob_RadWalk_Bow`, `Bob_RadIdle_Bow` | new |
| `ranged/firearm/FirearmSingle_Bow.xml` | `Bob_RadBow_Release` | retarget + retime + mask |
| `ranged/firearm/FirearmEmptySingle_Bow.xml` | `Bob_RadBow_Aim` | retarget |
| `sprint/sprint_bow.xml` | `Bob_RadSprint_Bow` | retarget (pending clip) |
| `actions/LoadBow.xml`, `UnloadBow.xml` | `Bob_RadBow_Reload` | retarget (pending clip) |
| `actions/LoadCrossbow.xml`, `UnloadCrossbow.xml` | `Bob_Reload_Crossbow` | unchanged |

Every new node keeps the existing gating pattern: `Weapon == firearm` AND
`RadArcheryRangedType == bow` (set by `RadArcheryBowAnim.lua`), with `m_Priority 10` so the
bow node outranks its vanilla counterpart. Non-bow firearms report
`RadArcheryRangedType == none`, fail the condition, and fall through to vanilla.

### Correction to the previous mapping

`aim-strafe/aim_bow.xml` was pointed at a strafe clip. Vanilla's `aim/aim_rifle.xml` and
`aim-strafe/aim_rifle.xml` are the same pose-by-vertical-angle node and both use
`Bob_IdleAimRifle` — neither is directional. Both bow copies therefore take `Bob_RadBow_Aim`.
The genuinely directional clips belong in `strafe/`, which the mod did not override at all:

- `Bob_RadStrafeAimRifle_Left/Right_Bow` → replaces vanilla `Bob_StrafeAimRifle_Left/Right`
- `Bob_RadStrafe_Left/Right_Bow` → replaces vanilla `Bob_StrafeNoAimRifle_Left/Right`

Both strafe nodes have nine directional blend slots (mirroring vanilla `strafeRifle.xml`).
Following the mod's established pattern of filling every slot from the clips on hand (see
`movement/walk_bow.xml`), the assignments are:

| Vanilla slot | `strafeRifle_bow.xml` | `strafeRifle_NoAim_bow.xml` |
|---|---|---|
| idle / centre | `Bob_RadBow_Aim` | `Bob_RadIdle_Bow` |
| walk forward | `Bob_RadWalk_Bow` | `Bob_RadWalk_Bow` |
| walk backward | `Bob_RadWalk_Bow` | `Bob_RadWalk_Bow` |
| strafe left | `Bob_RadStrafeAimRifle_Left_Bow` | `Bob_RadStrafe_Left_Bow` |
| strafe right | `Bob_RadStrafeAimRifle_Right_Bow` | `Bob_RadStrafe_Right_Bow` |
| fwd diagonal L | `Bob_RadStrafeAimRifle_Left_Bow` | `Bob_RadStrafe_Left_Bow` |
| fwd diagonal R | `Bob_RadStrafeAimRifle_Right_Bow` | `Bob_RadStrafe_Right_Bow` |
| bwd diagonal L | `Bob_RadStrafeAimRifle_Left_Bow` | `Bob_RadStrafe_Left_Bow` |
| bwd diagonal R | `Bob_RadStrafeAimRifle_Right_Bow` | `Bob_RadStrafe_Right_Bow` |

`m_XPos`/`m_YPos` for each slot are copied verbatim from the vanilla node so the blend
triangles stay valid. No new assets required.

## Fire node

`Bob_BowFire` was 2.5s of stance→nock→draw→release, so the shot resolved at `TimePc 0.95`.
`Bob_RadBow_Release` is 0.667s and contains only the loose — the draw is now held by the aim
node — so the shot resolves near the clip start.

| Event | Old `TimePc` | New `TimePc` | Approx. time |
|---|---|---|---|
| `SetVariable RadArcheryBowShot=true` (sound cue) | 0.84 | 0.10 | ~0.067s |
| `AttackCollisionCheck Shot` (projectile, damage) | 0.95 | 0.15 | ~0.10s |

These are derived from clip length alone, not from observing which frame the string releases.
They are a single-number tune once seen in-game: `TimePc = release_seconds / 0.667`. The sound
cue stays slightly ahead of the collision check so the thwip is not perceptibly late through
the Lua polling tick.

`m_EarlyTransitionOut` stays `false` with a fixed `m_SpeedScale` so the release always plays
in full.

### Upper-body mask

The fire node gains `m_SubStateBoneWeights`, matching vanilla `FirearmSingle.xml`, so the
release composes over whatever locomotion is playing instead of driving the whole body. The
old node deliberately omitted it and rooted the player, on the reasoning that a 2.5s
draw-and-loose is a committed action. That reasoning does not survive a 0.667s release clip,
and rooting would prevent the new strafe-aim clips from ever being seen.

Consequently `RadArcheryBowFireLock.lua` is **deleted**. The `RadArcheryFiring` SetVariable
events at clip Start/End remain — `RadArcheryBowFireSound.lua` gates on them to avoid
replaying a stale shot cue.

If `Bob_RadBow_Release` turns out to carry meaningful lower-body motion that the mask
discards, the revert is to restore the lock file and drop `m_SubStateBoneWeights` again.

## Aim node

`Bob_RadBow_Aim` is a **zero-duration single-keyframe pose**. For a pose-sampled, non-looping
aim node this is safe: `AnimationTrack.advance` clamps rather than taking a modulo on the
non-looping path, and `isFinished()` returns false for a zero-length clip, so the pose holds
indefinitely — which is what an aim hold wants.

It is not safe for the aim-out, which currently plays the aim clip reversed via
`m_AnimReverse`; reversing a zero-length clip yields nothing. The three aim-out transitions
(`IdleRifle`, `sneakIdle`, `sneakIdleLow`) switch to vanilla `Bob_AimToIdle_Rifle`, which is
what `aim/aim_rifle.xml` uses. If a bow-specific lower is wanted later, re-export the aim pose
with at least two keyframes and restore the reversed transition.

## Lua changes

| File | Change |
|---|---|
| `RadArcheryBowFireLock.lua` | Deleted (see Upper-body mask) |
| `RadArcheryBowFireSound.lua` | Header comment: `TimePc 0.95`/`0.84` → new values; note the full-body claim no longer holds |
| `RadArcheryBowAnim.lua` | Header comment: "custom draw pose" → the aim pose, now a distinct clip from the release |

No behavioural Lua change beyond the deletion. `RadArcheryRangedType`, `RadArcheryFiring`, and
`RadArcheryBowShot` keep their names and semantics in both the XML and the handlers.

## Export hygiene

Ten of the fifteen clips still carry one stray `[Action Stash].011` action from the Blender
NLA export (`Bob_RadBow_Aim`, `_Release`, and the three idles are clean). These are harmless —
nothing looks them up by name, and identical names across files simply overwrite each other in
the global clip map — but they account for most of the ~420KB per-file size. Exporting with
only the active action selected would cut it roughly tenfold. Not blocking; noted for the next
export pass.

## Success criteria

1. No `Anim Clip not found` warnings in `console.txt` for any of the 15 present clips. The two
   pending names (`Bob_RadBow_Reload`, `Bob_RadSprint_Bow`) *will* warn until authored; that is
   the expected state, and those two warnings are the only ones tolerated.
2. Idle, walk, run, and all four sneak states (walk/run × sneak/low-sneak) show bow-specific
   poses, not the rifle fallback or bind pose.
3. Aiming holds the drawn-bow pose; lowering plays `Bob_AimToIdle_Rifle` without snapping.
4. Strafing while aimed plays the directional aim-strafe clips; strafing unaimed plays the
   non-aim pair.
5. Firing plays the release over the current locomotion — the player is not rooted — and the
   arrow spawns and the thwip plays at the visual loose.
6. Crossbow reload is unchanged from current behaviour.
7. Sprint and bow reload show bind pose and warn once per clip (expected until the two pending
   clips are authored); no other errors, and no Lua errors from the handlers.

## Out of scope

- Authoring `Bob_RadBow_Reload` and `Bob_RadSprint_Bow`.
- A bow-native `aim-sneak/` override. Vanilla `aimsneak_default.xml` is not per-weapon, so a
  bow variant would need its own conditioned node; deferred.
- Re-exporting clips to strip `[Action Stash]` actions.
- Any change to bow items, ammo, loot, quivers, or the crossbow beyond restoring its clip.
