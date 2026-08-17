# Custom arrow tracer — NOT VIABLE FROM LUA

**Date:** 2026-08-16
**Mod:** RadArcheryMPTest
**Status:** ❌ closed — blocked by engine Lua exposure. Do not re-attempt without reading this.

## Goal

Make the fired projectile read as an arrow rather than the engine's yellow-white bullet streak,
on every client, for every player's shots.

## Verdict

**Unreachable from Lua in B42.** `zombie.iso.objects.IsoBulletTracerEffects` is not exposed to
Kahlua, and it is the only door to both the styling and the suppression of the vanilla tracer.

This is a hard blocker, not a difficulty. Recorded here so nobody spends the design work twice.

## Why the design looked viable, and what killed it

The mechanism was sound on paper, and every step below is still true:

- The tracer's whole appearance is per-`AmmoType` config in a `HashMap` on
  `IsoBulletTracerEffects` (`:31`), exposed by the **public**
  `getIsoBulletTracerEffectsConfigOptionsHashMap()` (`:40`).
- `IsoBulletTracerEffectsConfigOptions` is a public static class (`:430`) with public
  `getOptionByName` (`:514`) / `getOptionByIndex` (`:510`).
- `ConfigOption` and `DoubleConfigOption` are public, annotated `@UsedFromLua`, **and are
  explicitly exposed** (`LuaManager.java:2453-2456`).
- `createEffect` copies config values into each `Effect` at creation (`:100-127`), so a config
  write before a shot styles that shot.
- **MP would have come for free:** `TracerInfo.process()` calls the same
  `IsoBulletTracerEffects.addEffect()` local shots use, so each client styling its own config
  would style every remote player's arrows too — no custom netcode, no custom rendering.

All of that is real. The one thing that is not: **you cannot get the singleton.**

`IsoBulletTracerEffects.getInstance()` is the only accessor, no other class returns the type, and
the class appears nowhere in the exposer. Verified against the **shipped jar**, not just the
decompile, per the project convention that the decompile lags the install:

```
javap -p -c -cp projectzomboid.jar 'zombie.Lua.LuaManager$Exposer'   # 3098 lines
  DoubleConfigOption     -> 1 hit   (control: exposure works, grep is sound)
  IsoBulletTracerEffects -> 0 hits  (NOT exposed)
  LineDrawer             -> 0 hits  (NOT exposed)
```

From Lua, `IsoBulletTracerEffects.getInstance()` is an index into a nil global.

## Consequences

1. **The vanilla tracer cannot be restyled.** No access to the config map.
2. **The vanilla tracer cannot be suppressed either.** Suppression was the same map (zeroing the
   alphas). So any custom arrow visual would be drawn *in addition to* the bullet streak, not
   instead of it — which is worse than doing nothing.
3. **No world-space line drawing.** `LineDrawer` is not exposed either, so "draw the streak
   ourselves" has no primitive to draw with.
4. **Shipping a config file does not work.** `load()` builds its path from
   `ZomboidFileSystem.getMediaRootPath()` (`:219-225`), and `workdir` is `<install>/media`
   (`ZomboidFileSystem.java:98`) — the game install, not a mod folder. It is also a raw path
   concat, not the mod-aware resolver, so no mod can contribute to it.

## Per-arrow styling was independently blocked anyway

Worth recording, because it kills the feature a second time even if exposure changed.

`createEffect` keys the config lookup on `getAttackingWeapon().getAmmoType()` (`:96`). All 19 bows
statically declare `AmmoType = radarchery:carved_arrow`, and the mod deliberately never rebinds
the live AmmoType — `setAmmoType` appears nowhere in `lua/`, and `.claude/rules/arrow-nocking.md`
records why it can never return (absent from `SyncHandWeaponFieldsPacket` and `HandWeapon.save`,
so a server bow keeps the script value and `initVars` `forceComplete`s the reload).

So the engine can only ever look up **one** config entry. Six arrow styles were never reachable,
only one.

## What we keep

The muzzle-attachment fix, which was the actual bug and is unaffected by any of this:

- `rotate = -90 0 -180` on the bow's `muzzle` attachment is **load-bearing for hit
  registration**, not cosmetic. `CombatManager.getTargetList` → `calculateBallistics`
  (`:1411`, `:1544-1553`) builds a ray from that attachment, and
  `removeUnhittableBallisticsTargets` (`:1509-1521`) deletes every target failing
  `isPointWithinDistance`, which ends in `dotProduct > 0.0F` (`:1506`) — the target must be in
  front of the muzzle. No reticle fallback, unlike `:1569`. A backward muzzle culls everything
  you are aiming at.
- `offset` is cosmetic only and should stay `0 0 0`. The same cull runs against
  `BALLISTICS_CONTROLLER_DISTANCE_THRESHOLD = 2.75` tiles (`CombatConfigKey.java:67`) and the
  whole bow is ~0.4 m, so no value here changes what you hit. At zero, the muzzle resolves to the
  `parentBone` transform (`ModelInstance.java:338`) — the hand holding the bow, which is a
  perfectly reasonable tracer origin and needs no tuning.

## If this is revisited

Exposed and potentially useful for a from-scratch projectile visual: `IsoWorldInventoryObject`,
`IsoObject`, `IsoLightSource`, `ModelManager`, `SpriteRenderer`, `Model`. Not exposed:
`ModelInstance`, `LineDrawer`, `TextureDraw`, particle classes.

Any such attempt still stacks on top of an un-suppressible vanilla tracer. Confirm exposure
against the shipped jar first — that check costs one command and would have saved this design.
