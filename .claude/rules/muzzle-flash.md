---
paths:
  - "42/media/lua/client/RadArcheryMuzzleFlash.lua"
---

# The muzzle flash — a light we delete in a one-frame window

> **Retired audits.** `muzzle-flash-test.lua` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**Not to be confused with `muzzle-attachment.md`.** That rule covers the `muzzle` attachment block
on each bow's model, which controls **hit registration**. This one covers the **light** the engine
throws when a bow is fired. They share a word and nothing else — do not "fix" one by editing the
other.

Fixed 2026-08-17: firing a bow at night lit the street up exactly like a gunshot.

## What the flash is

Not the flash **model**. Our bows declare no `MuzzleFlashModelKey`, so
`EffectsManager.initMuzzleFlashModel` takes the null-key branch and renders nothing
(`EffectsManager.java:90-93`). Adding that field would *add* a visible flash, not remove one.

It is the **light**. `CombatManager.attackCollisionCheck` calls `EffectsManager.startMuzzleFlash`
for any `weapon.isAimedFirearm()` (`CombatManager.java:662-663`) with an inverse probability of 1 —
`Rand.NextBool(1)` is always true, so it fires on **every** shot — and that pushes an

```
IsoLightSource(floor(x), floor(y), floor(z), 0.8·invAmb, 0.8·invAmb, 0.6·invAmb, radius 18, life 6)
```

onto the cell's lamppost stack (`EffectsManager.java:49-59`).

**There is no way to decline it.** No item-script field gates it — `Item.java`'s parser knows
`MuzzleFlashModelKey`, which only picks the model, and nothing else flash-related. And
`IsAimedFirearm = FALSE` is not a lever: the same `if` block wraps the ballistics update and
`fireWeapon`, so clearing it stops the bow shooting at all. The light must be created and then put
out.

## The one frame it can be put out in

`GameWindow`'s frame, in order:

| Step | Call | |
|---|---|---|
| 1 | `logic()` | the attack; the light is pushed onto the stack |
| 2 | `renderInternal()` | |
| 3 | `onRender()` → `"OnRenderTick"` | `GameWindow.java:774-775` — **the sweep** |
| 4 | `LightingThread.instance.update()` → `LightingJNI.checkLights()` | `GameWindow.java:725`, `LightingJNI.java:250` |

`checkLights` is the point of no return. For a temp light (`life != -1`) it reads `r/g/b`, passes
them to the native `addTempLight()`, and **removes the entry from the stack**
(`LightingJNI.java:298-314`). After that the light exists only in native code with no Lua-side
handle.

**`OnRenderTick` is the only hook that sits between steps 1 and 4.** Do not move this to `OnTick`,
`OnPlayerUpdate`, `OnPostRender` or a timed action — each runs either inside step 1 (before the
light exists) or after step 4 (after it is gone), and **both failure modes are silent**: the loop
runs, matches nothing, and the night still flashes.

Step 3 is synchronous with step 4 because the `DebugOptions` `Threading.Lighting` flag defaults to
`false` (`DebugOptions.java:183`). With it **on**, `checkLights` is dispatched async from
`LightingJNI.preUpdate()` during step 2 and the sweep becomes a race we usually but not always win.
A stray flash frame with lighting threading enabled is that, not a regression.

## How the sweep identifies the light

Two conditions, and it needs both:

- **An index window.** `OnWeaponSwingHitPoint` fires at `CombatManager.java:634` — same method as
  the `startMuzzleFlash` call at `:663`, before it, unconditionally — so the stack size recorded
  there is the index the flash is about to land on. Only ever *widen* the window: two local players
  firing in one frame need the **lower** of the two marks, or player 1's flash survives. That bug
  only shows up in split-screen.
- **`getRadius() == 18`**, the value `EffectsManager` hardcodes. It is the only property of the
  light Lua can read back — `getRadius()` is exposed, **`getLife()` does not exist**.

**Zero `r/g/b`; do not remove the entry.** `checkLights` still registers the temp light, at colour
0,0,0, contributing nothing — which leaves the stack's own bookkeeping, and the `id`/`JNILights`
bookkeeping keyed off it, untouched. `IsoLightSource` exposes `setR/setG/setB` and no `setLife`, so
this is also the only writable property that can do the job.

## Why it gates on the weapon, never the wielder

`OnWeaponSwingHitPoint` is not behind the `isAimedFirearm` check and not behind a local-player
check. Any host that creates a muzzle-flash light fired this event first, in the same call, with the
same `owner` — a remote archer's flash appears on our client because `attackCollisionCheck` ran on
our client for their animation, which means we were handed the event for them too.

So the **weapon** is the discriminator. Gating on `isLocalPlayer()` would leave every other player's
bow flashing and would look completely fixed in single-player.

`lua/client` is not executed on a dedicated server (`GameServer.java:1453` loads it with
`onlyChecksum = true`), which is correct here — a server renders no lights.

## The arrow tracer is NOT fixable — do not re-investigate

The streak that flies out of the bow is a bullet tracer, and it stays one. Ruled out 2026-08-17
against the shipped `projectzomboid.jar`, not just the decompile, and re-confirmed on 42.17 on
2026-09-07 (`2026-09-07-ggs-tracer-investigation.md`):

- It is not a sprite or a model. `IsoBulletTracerEffects.Effect.render()` draws three
  `LineDrawer.DrawIsoLine` segments (path, trail, projectile) under additive blending.
- Its 25 parameters are per-`AmmoType` and come from
  `ZomboidFileSystem.getMediaRootPath() + "/effects/bullet_tracer_effect_<ammotype>.txt"` — verified
  in the jar's bytecode as a raw concat against `<install>/media`, with **no mod-path resolution**.
  A Workshop mod cannot ship into there. Absent that file, the hardcoded defaults apply, which is
  the yellow-white bullet our eight `radarchery:*` types get.
- **The strongest single piece of evidence is `ConfigFile.read(String)`**, which does a bare
  `new File(path)` + `File.exists()`. It never calls `ZomboidFileSystem.getAbsolutePath` and never
  consults `activeFileMap` — the very mechanism that makes every *other* media path
  mod-overridable. This loader is the odd one out in the engine, and that is precisely why the
  usual "just ship it under `42/media/`" instinct fails here.
- Lua cannot write the file either. `LuaManager$GlobalObject.getFileWriter` roots every path at
  `getLuaCacheDir()` (the `Zomboid/` user dir), rejects `..` via `hasRelativePath`, and enforces an
  extension allowlist. There is no Lua route to `<install>/media/`.
- **`IsoBulletTracerEffects` is not exposed to Lua** — absent from `LuaManager$Exposer` in the jar's
  constant pool — so it cannot be retuned at runtime either.
- `FBORenderTracerEffects` *is* Lua-exposed and config-driven, but nothing in shipping code calls
  its `addEffect()`; only `ModelSlotRenderData` touches it, and it is gated behind a debug option.
- No tracer-related item-script params exist (`Item.java` has `ProjectileCount/Spread/WeightCenter`
  and `MuzzleFlashModelKey`, nothing else). `Item` *does* reference `IsoBulletTracerEffects`, in
  exactly one place — the `lambda$resolveItemTypes$0` that calls `load(ammoType)` once per
  registered type at script-parse time. That is the loader call, not a script field, so it changes
  nothing here. Earlier revisions of this page said `Item.java` had no tracer reference at all;
  that was wrong, and finding the reference is not a lead.

Drawing our own arrow along the flight path is possible, but the vanilla streak cannot be hidden, so
it would render an arrow flying *next to* a bullet. That is worse than what we ship now.

### GaelGunStore is not a counter-example

GGS ships 19 `bullet_tracer_effect_ggs_*.txt` files inside its own `42/media/effects/`, with
**correctly derived filenames** — the engine builds the name as
`AmmoType.toString().replaceAll("[.:]", "_")`, and theirs match. It looks exactly like proof the
effect is moddable. It is not: those files live in the Workshop folder, the loader only ever reads
`<install>/media/effects/`, and that directory contains nothing but the 8 vanilla files on a box
with GGS installed and enabled. Their tracer rounds render with the stock yellow-white streak while
their in-game info page advertises a bright coloured trace.

**Any other mod shipping these files is in the same position.** Seeing them is not a reason to
re-open this.

### The renderer is not the blocker — the file location is

`IsoBulletTracerEffects.render()` sets `glBlendFunc(GL_SRC_ALPHA, GL_ONE)`, so a segment drawn at
alpha 0 contributes *exactly* zero to the framebuffer. Zeroing `ProjectileAlpha`,
`ProjectileTrailAlpha` and `ProjectilePathAlpha` would genuinely hide the streak, which would in
turn make "hide the bullet, draw our own arrow" mechanically sound. Nothing about the renderer
stands in the way; only the config path does. If TIS ever routes that `ConfigFile.read` through
`getAbsolutePath`, this whole section becomes obsolete and the arrow tracer is ours.

Two smaller facts from the same pass, worth not rediscovering:

- `render()` re-runs `updateSettings()` per frame **only when `Core.debug` is true**. In a normal
  session the config is baked into the `Effect` at creation, so even a hypothetical runtime
  mutation would not touch tracers already in flight.
- `createEffect` does `map.get(ammoType)` and dereferences `.projectileRed` with **no null check**.
  The map is seeded for every registered type by `getOrCreate` during that `resolveItemTypes` load,
  which is exactly the invariant `tools/tracer-config-audit.py` guards — an unregistered `AmmoType`
  is a hard NPE on fire, not a cosmetic fault.

## Audit

`luajit tools/muzzle-flash-test.lua` drives the real listeners with a stubbed cell and lamppost
stack and asserts on the **light's colour**, not on whether the handler ran — every failure mode
here is silent. It covers the split-screen window, the radius guard, pre-existing lampposts, a
remote wielder, a drained stack, and every bow in `RadArchery.Bows`.
