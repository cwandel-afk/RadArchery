# CLAUDE.md — RadArchery

Standalone Build 42 archery mod (id: `RadArchery`), extracted from RadGunMod on 2026-07-27.
No dependency on RadGunMod. Item IDs stay in `module Base`.

## Contents
Three bows, one crossbow, two arrows, crossbow bolts, two arrow-only quivers. Data-driven by
`RadArchery.Bows` / `RadArchery.BowArrows` / `RadArchery.BowArrowPreference` /
`RadArchery.BowReloadAnim` / `RadArchery.Crossbows` in `lua/shared/RadArcheryRegistry.lua`.
AmmoTypes registered in `42/media/registries.lua` under the `radarchery:` namespace.

## Key mechanics
- **Dynamic arrow binding:** `lua/client/RadArcheryBow.lua` binds an AmmoType to the bow from
  inventory (prefers the hunting arrow) and applies the hunting-arrow damage bonus (reset-then-apply).
- **Recovery:** arrows/bolts have a per-hit `recoverChance`; the recovered item is the same one fired.
- **Quivers:** worn on `base:fannypackback` (coexists with a backpack), restricted to arrows via
  `AcceptItemFunction.RadArchery_Arrows` in `lua/shared/RadArcheryQuiver.lua`.
- **Anim redirects:** bows/crossbows keep `WeaponReloadType = handgun` on the item script; the
  reload/unload handlers force a `WeaponReloadType` value (`bownock` / `crossbow`) that selects the
  matching `AnimSets/player/actions` node (`LoadBow.xml` / `LoadCrossbow.xml` and their Unload
  siblings, which play the reload clip reversed via `m_AnimReverse`).
- **Bow node names shadow vanilla:** every bow node under `AnimSets/player/` (idle, walk, run,
  sprint, the four sneak states, both strafe nodes, aim, aim-strafe and both fire nodes) sets
  `<m_Name>` to the **exact** vanilla node name it shadows — `IdleRifle`, `walkrifle`, `runRifle`,
  `strafeRifle`, `FirearmSingle` and so on — while keeping its own `*_bow.xml` **filename**. This is
  required, not cosmetic: `AnimNode.findTransitionTo` matches a transition's `m_Target` against the
  **destination node's `m_Name`** (`AnimNode.java:224`), not against a state or a folder. A bow node
  with a unique name would never be the target of any transition, so every state change into it
  would silently degrade to a raw crossfade at `m_BlendTime` and each transition's clip, blend times
  and speed scale would be discarded. Sharing the name is safe because node identity is
  `parentState` + `name` (vanilla itself reuses `aim_rifle` in both `aim/` and `aim-strafe/`), and
  selection is priority then condition count (`AnimNode.compareSelectionConditions`), so `m_Priority
  10` + `RadArcheryRangedType == bow` wins for bows and the vanilla node stays the fallback for
  every other firearm. When adding a bow node, read the target `<m_Name>` out of the vanilla XML —
  several vanilla names differ in case from their filename. The `actions/` reload nodes are the
  exception: they are picked by a `WeaponReloadType` condition, never by a transition target, so
  their distinct names (`LoadBow`, `UnloadBow`, …) are load-bearing and must stay unique.
- **Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates every bow
  node: idle, walk, run, sprint, the four sneak states, both strafe nodes, aim and fire),
  `RadArcheryFiring` and `RadArcheryBowShot` (fire bracket + release cue, both read by
  `RadArcheryBowFireSound.lua`). Each is set in the AnimSets XML and read in Lua — rename in both
  places together if ever changed.
- **Anim clips:** the `Bob_Rad*` set in `42/media/anims_X/Bob/`. The engine resolves a clip by its
  INTERNAL action name, not its filename, and merges every clip in a `.glb` into one global map — so
  internal name must equal filename on every export. `RadArcheryBowFireLock.lua` was deleted on
  2026-08-03 when the fire node moved to an upper-body mask. Run `python tools/anim-audit.py` to
  check every node reference resolves without launching the game; it also verifies each mod clip's
  internal name and duration.
- **Never export a held pose as a single keyframe.** A zero-duration clip breaks any blend space it
  sits in: `AnimLayer.findSyncTrack` (`AnimLayer.java:1047`) picks the highest-weight track as the
  sync track without checking duration, `getCurrentTimeFraction()` then returns `0/0 = NaN`, and
  `AnimLayer.java:340` forces every other looping track in the layer to that NaN time — the skeleton
  collapses. Give a static pose two identical keyframes spanning the usual 0.667s. `Bob_RadBow_Aim`
  shipped with one keyframe and collapsed the character's upper body when strafing while aiming;
  `tools/anim-audit.py` now fails on any zero-duration clip.
- **Sound quirk:** the bow fire sound REUSES the `CrossbowFire` sound event (defined in
  `scripts/sounds/radarchery_sounds.txt`). Custom `file=` clips must be played with
  `player:playSoundLocal()`. `CrossbowFire.ogg` does not exist yet → silent until supplied.

## Crossbow has no optics
The crossbow is iron-sighted by design; the firearm scopes it once mounted stayed in RadGunMod.
Do not add `ModelWeaponPart … Scope` lines back unless building an archery-native optic system.

## Testing
No build step. Symlink/copy into `ProjectZomboid/mods/`, enable, spawn via the debug spawner (`` ` ``),
check `%USERPROFILE%\Zomboid\console.txt` for parse/Lua errors. `/reloadlua` reloads Lua (not scripts
or translations — translations load at startup only).
