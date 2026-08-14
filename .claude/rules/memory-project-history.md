---
paths:
  - "42/media/scripts/**/*.txt"
  - "42/media/models_x/**"
  - "42/media/textures/**"
  - "planning/**"
---

# Project history — what was removed, renamed or rebuilt

Rolling record of past decisions. Read this before assuming a removed feature can be restored by
reverting a commit; several of them cannot.

## Origin

Standalone Build 42 archery mod (id: `RadArchery`), extracted from RadGunMod on 2026-07-27. No
dependency on RadGunMod.

## Quivers — cut before v1 (2026-08-07)

Two arrow-only quivers (Hunting and Makeshift) were built and then cut before v1, untested and
unreleased. Their scripts, `lua/shared/RadArcheryQuiver.lua` (the `AcceptItemFunction` whitelist),
the `MakeMakeshiftQuiver` recipe, translations, loot entries and the `nocked-arrow-audit.py`
whitelist check were all removed — see that commit to restore them. They wore `base:fannypackback`
so they coexisted with a backpack.

## The compound line was rebuilt (2026-08-06)

`DiamondEdge320` and `HoytCarbonRX7` were removed entirely; they were stat blocks with no
compound-bow mesh of their own. Their replacements sit on real meshes and are structured for
cosmetic **color variants**: one mesh per tier, one texture per color. Existing saves holding
either removed item lose it — accepted.

The eight colors per tier arrived in two waves: Red, Blue, Green, Tan, White, Black and Yellow on
2026-08-07, plus Pink on 2026-08-11.

## The carved line replaced `MakeshiftBow` (2026-08-06)

Along with `WoodenArrow` -> `CarvedArrow` and the AmmoType rename `radarchery:wooden_arrow` ->
`radarchery:carved_arrow`.

## Arrow crafting reworked (2026-08-11)

Three arrows became six. Twigs were removed as an arrow source in response to near-unanimous v1.0
feedback — **do not add them back.** See `arrow-crafting.md`.

## The crossbow is fully gone (2026-08-07)

RadArchery ships no reference to one. The items, `Load`/`UnloadCrossbow.xml`,
`Bob_Reload_Crossbow.glb`, the three `RadArcheryCrossbow*.lua` handlers, `RadArchery.Crossbows`,
the `radarchery:crossbow_bolt` AmmoType, the bolt recipe, loot, tooltips and the `CrossbowFire`
sound event went on 2026-08-03; the leftover art followed on 2026-08-07. `Crossbow.fbx`/`.png`,
`Item_Crossbow.png`, `MakeshiftBow.fbx`/`.png` and the `model Crossbow` block were deleted
outright — all were orphaned.

The **bolt** art was not deleted but **renamed**, because three arrows and a nocked-arrow display
item render with it:

| was | is now | used by |
|---|---|---|
| `CrossbowBolt.fbx` / `.png`, `Item_CrossbowBolt.png` | `HuntingArrow.*` | `CarbonHuntingArrow`, `NockedArrowHunting`, and the `Icon` on all three arrows |
| `MakeshiftArrow.fbx` / `.png` | `CarvedArrow.*` | `CarvedArrow`, `TippedCarvedArrow`, `NockedArrowCarved` |

### When the crossbow comes back

**It needs new art** — `Crossbow.fbx`, `Crossbow.png` and `Item_Crossbow.png` were deleted, and
the bolt art was renamed to `HuntingArrow` because the arrows render with it. **Do not expect to
revert a commit and have a crossbow.** It was iron-sighted by design; the firearm scopes it once
mounted stayed in RadGunMod, so do not add `ModelWeaponPart … Scope` lines unless building an
archery-native optic system. Give it its own fire sound rather than reusing `BowRelease`, and
re-register `radarchery:crossbow_bolt` in `42/media/registries.lua` (plus a tracer registrar —
see `ammo-types.md`). See the 2026-08-07 commit for the model block's `attachment world` values.

## Deleted handlers

- `RadArcheryBowFireLock.lua` — deleted 2026-08-03 when the fire node moved to an upper-body mask.
- `RadArcheryBowReload.lua` / `RadArcheryBowUnload.lua` — absorbed 2026-08-13 into the two
  timed-action classes' `start` methods. See `arrow-nocking.md`.
