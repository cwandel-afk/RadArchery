---
paths:
  - "42/media/scripts/ammo/**/*.txt"
  - "42/media/registries.lua"
  - "tools/tracer-config-audit.py"
---

# Custom AmmoTypes — declare on a script or firing crashes the game

**Every custom AmmoType MUST be declared on an item script, or firing it crashes the game.**
Each ranged shot runs `CombatManager.fireWeapon` → `addTracerEffect` →
`IsoBulletTracerEffects.createEffect`, which looks the weapon's AmmoType up in
`isoBulletTracerEffectsConfigOptionsHashMap` and **dereferences the result with no null check**
(`IsoBulletTracerEffects.java:101-102` for the `.get`, `:106` for the unchecked
`projectileRed.getValue()`). A missing entry is an NPE raised on the
`AttackCollisionCheck` anim event, thrown out through `IsoWorld.updateWorld` — the frame dies and
the game goes down.

That map has exactly **one** populator in the whole engine: `Item.resolveItemTypes()`
(`scripting/objects/Item.java:3634-3641`), which `ScriptManager` runs over every parsed item
script and which calls `IsoBulletTracerEffects.load()` for any item declaring an `AmmoType`
**and not carrying the `FAKE_WEAPON` tag**. So a tracer config exists only if a *script*
statically declares that type. **`AmmoType.register()` in `registries.lua` does not do it, and
neither does a runtime `weapon:setAmmoType()`** — which was exactly the trap here, since
`RadArcheryBow.lua` rebound the live AmmoType from Lua at the time (that rebinding is itself gone
as of 2026-08-13; see `arrow-nocking.md`).

Every bow declares `AmmoType = radarchery:carved_arrow`, so carved was the only registered type
and `CarbonHuntingArrow`/`TippedCarvedArrow` crashed on the first shot while carved was flawless
(fixed 2026-08-07).

## The fix

`scripts/ammo/RadArcheryTracerRegistrars.txt` declares every type -- 16 registrars today, the bolts' and the slingshot's
`RadTracerMarble` (`radarchery:marble`), `RadTracerShotgunPrimer` (`radarchery:shotgun_primer`,
2026-10-25), `RadTracerBallBearing` (`radarchery:ball_bearing`) and `RadTracerSlingshotRock`
(`radarchery:slingshot_rock`, both 2026-10-26) included -- on parser-only
`Type = Normal` items:

- **`Normal`, not `Weapon`** — a weapon with no `WeaponSprite` NPEs in `ModelManager` if it is
  ever equipped.
- **`DisplayCategory = Ammo`** — `InventoryItem.getLootCategory` (`:4345`) and `ItemPickerJava`
  (`:1595`) both return early on that category before reaching their "a NORMAL item that has an
  AmmoType" branch.

**Add one registrar per new ammo type, never tag them `fake_weapon`** (that tag is the exact skip
condition), and run `python tools/tracer-config-audit.py`.

**Never let two registry rows share an AmmoType.** `loadedArrow`'s fallback for a launcher with no
modData key resolves the row through the weapon's live AmmoType (`at:getItemKey()`), so a primer
on `radarchery:marble` would resolve to the marble row. That is why the primer, the bearing and the rock each have their
own type and registrar even though the slingshot script's `AmmoType` stays the marble's
(`shotgun-primer.md`, `slingshot.md`).

Scripts parse at startup only, so this fix needs a full restart — `/reloadlua` cannot apply it.

## Audit

`python tools/tracer-config-audit.py` checks that every AmmoType `registries.lua` registers is
also declared by an `AmmoType = ...` field on some item script, and that no such item carries the
`fake_weapon` tag. Run it after adding an arrow or ammo type.
