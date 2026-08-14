# CLAUDE.md

> **Archived copy — read `RadArchery/CLAUDE.md` first.**
>
> This is a preserved copy of the shared *workspace* guide that used to live at
> `Zomboid/mods/.claude/CLAUDE.md`, back when all five mods shared one repository. It is kept
> here so its cross-mod knowledge is not lost, but it describes the **workspace**, not this repo:
>
> - Every mod is now its own standalone git repo. There is no longer a repo containing all of them.
> - Paths like `RadGunMod/Documentation/...` are relative to `Zomboid/mods/`, i.e. `../RadGunMod/…`
>   from here — they do **not** exist inside RadArchery.
> - `examplemod/` was deliberately not copied into this repo.
>
> For RadArchery itself, `CLAUDE.md` plus `.claude/rules/` are the authoritative guide.
>
> Moved here from `.claude/CLAUDE.md` on 2026-08-13. It lived there as a second project-instructions
> file, so Claude Code loaded all 18KB of it into **every** session — while the original it was
> copied from (`../.claude/CLAUDE.md`, i.e. `Zomboid/mods/.claude/CLAUDE.md`) still exists and is
> still picked up by the ancestor-directory walk. It was duplicate context describing a different
> mod. Under `docs/` it is read on demand instead.

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

This is a Project Zomboid (Build 42) mod development workspace. The primary mod under development is **RadGunMod**, a firearms mod (mod id: `RadGunMod`). The `examplemod` directory is a vanilla example shipped with the game.

Sibling mods in the workspace, each standalone with its own `CLAUDE.md` and its own repository:
**RadArchery** (bows and crossbows), **RadBags** (grid inventory UI), **RadVehicleMod**, and
**RadVision** (outlines zombies the player can see but that buildings are drawn in front of).

The complete authoring guide lives at `RadGunMod/Documentation/README.md` (decompiled-engine-grounded reference docs in `vanilla/`, step-by-step how-to guides in `guides/`) — read it before making structural changes.

## Current Mod Contents

RadGunMod ships **38 items** as of Version 1:

- **5 firearms** — Beretta M9 and Glock 19 (9mm pistols), S&W Model 327 TRR8 (.357 revolver),
  FN SCAR-H (7.62x51), H&K G36C (5.56x45). All use vanilla ammo.
- **4 ammo magazines** — one per magazine-fed gun. The TRR8 loads rounds directly.
- **2 model-only magazines** (`FNSCARHMag`, `HKG36CMag`) — engine-managed parts driven by
  `RadGunModDynamicMag.lua`. Never lootable, never shown in the Modify Weapon window.
- **13 suppressors** — 8 pistol (9mm), 5 rifle (.30-cal). The Dead Air Wolfman mounts both.
- **13 optics** — 6 pistol micro red dots, 7 long-gun optics.
- **1 weapon light** — SureFire X300, mounts every gun.

All 27 attachments spawn in world loot, weighted by rarity tier (see
`lua/server/item/RadGunModLoot.lua`). Compatibility is caliber-accurate — see
`Documentation/ATTACHMENT-LIST.md` for the full roster and mount table.

**Archery (bows, crossbows, arrows, quivers)** was split out into the standalone **RadArchery**
mod (`mods/RadArchery/`) on 2026-07-27 — see `RadArchery/CLAUDE.md`. RadGunMod is firearms only.

When you add the next gun, follow `Documentation/guides/02-creating-a-gun.md` and update this
section, `ATTACHMENT-LIST.md`, and every attachment's `MountOn` list.

## Testing / Iteration Loop

There is no build step. Mods are loaded directly by the game at runtime.

1. Place (or symlink) the `RadGunMod` folder into `ProjectZomboid/mods/`
2. Launch Project Zomboid → **Mods** menu → enable the mod
3. In-game: open the debug item spawner (tilde key `` ` ``) or use admin commands to spawn items
4. Check `%USERPROFILE%\Zomboid\console.txt` for Lua errors and script parse failures

Reload Lua without restarting: `/reloadlua "<filename>"` in the in-game console — it **requires**
a filename (`@CommandArgs(required = "(\\S+)")` on `commands/serverCommands/ReloadLuaCommand.java`),
matches it by suffix against `LuaManager.loaded`, and re-runs only that file. A bare `/reloadlua`
is a silent no-op, so a test that depends on it may prove nothing. `/reloadalllua` (alias
`/reloadluaall`) re-runs every loaded file. Neither re-reads scripts or translations.

Note also that `media/lua/server/` files execute on world load, not at the main menu — their
`print` output will not appear in `console.txt` until you are actually in-game.

**Testing stat effects via in-game Lua console:**
```lua
print(getPlayer():getPrimaryHandItem():getAimingPerkHitChanceModifier())
print(getPlayer():getPrimaryHandItem():getSoundRadius())
```

## Mod Structure (Build 42)

```
YourModName/
  mod.info          # Root metadata — id must be globally unique
  42/               # Build-42-specific content
    mod.info        # Identical copy of root mod.info
    media/
      scripts/      # Item/weapon/model/sound definitions (.txt)
      lua/
        client/       # Client-side handlers (attachment effects)
        server/item/  # Loot distribution scripts
        shared/Translate/EN/  # B42 JSON: ItemName.json, Tooltip.json, IG_UI.json
      textures/     # Inventory icons (PNG, typically 64×64)
      models_X/     # 3D models (.fbx preferred for mods)
      sound/        # Audio (.ogg)
```

## Script Files (`.txt` — item definitions)

All items go in `module Base { ... }`. The prior mod organized scripts by category
(`scripts/<category>/<gun>.txt`, `scripts/ammo/`, `scripts/attachments/<slot>/...`); follow
the same convention or whatever the new build establishes. Key file types:

- **Firearms** — `item` blocks with `Type = Weapon`, `SubCategory = Firearm`, `Ranged = TRUE`. Full field reference: `Documentation/vanilla/weapon-properties.md`.
- **Ammo/magazines** — magazines need `GunType = Base.<ItemName>` matching the weapon's `item` name. See `Documentation/vanilla/ammo-and-magazines.md`.
- **Attachments** — `Type = WeaponPart`, `ItemType = base:weaponpart`; `MountOn` lists compatible guns. See `Documentation/vanilla/weapon-parts.md`.
- **Models** — `model` blocks (mesh path, texture, named attachment points) live in the same `.txt` as the gun's `item` block, or a separate model script. See `Documentation/vanilla/models.md`. **Export rule:** every gun and attachment FBX is exported from Blender with `Forward = Y Forward`, `Up = Z Up` (never the FBX defaults). Fix an attachment's fit/rotation on the **gun's** `attachment <Slot>` config, never by re-exporting the attachment. Full convention: `Documentation/guides/05-models-and-textures.md`.

## Weapon Category Quick Reference

| Type | `WeaponReloadType` | `SwingAnim` | `AttachmentType` | Magazine? |
|---|---|---|---|---|
| Pistol | `handgun` | `Handgun` | `Holster` | Yes (`MagazineType`) |
| Revolver | `revolver` | `Handgun` | `Holster` | No (loads direct) |
| Shotgun | `shotgun` | `Rifle` | `Rifle` | No (tube-fed) |
| Rifle / Assault Rifle | `boltaction` | `Rifle` | `Rifle` | Yes (`MagazineType`) |
| Bolt-action (no mag) | `boltactionnomag` | `Rifle` | `Rifle` | No (loads direct) |
| SMG | `handgun` | `Handgun` or `Rifle` | `Rifle` | Yes |

Revolvers omit `MagazineType`; they use `AmmoType` directly. Shotguns use `AmmoType = base:shotgun_shells` (internal type path, not `Base.ShotgunShells`). For a multi-pellet shotgun set `ProjectileCount = 9`, a `ProjectileSpread`, and `MultipleHitConditionAffected = FALSE`. (Note: `ShareDamage` is **not** an engine-parsed field — it has no branch in `Item.java` and appears in no vanilla script — so do not rely on it; see `RadGunMod/Documentation/vanilla/combat-mechanics.md`.)

## Engine Quirks — A Custom AmmoType Not Declared On A Script Crashes On Fire

**Critical, and it is a hard crash, not a warning.** Every ranged shot looks the weapon's AmmoType
up in `IsoBulletTracerEffects`'s config map and dereferences the result **with no null check**
(`IsoBulletTracerEffects.java:204`), so a missing entry NPEs out through `IsoWorld.updateWorld`.
That map's only populator in the entire engine is `Item.resolveItemTypes()`
(`scripting/objects/Item.java:3634-3641`), which fires for any parsed item script declaring an
`AmmoType` and not tagged `FAKE_WEAPON`.

So: **a custom AmmoType is safe to fire only if some item script statically declares it.**
`AmmoType.register()` does not populate it, and neither does a runtime `weapon:setAmmoType()` from
Lua — the dangerous combination is registering a type and only ever binding it dynamically. RadGunMod
is not exposed today (all five guns use vanilla ammo) but would be the moment a custom caliber is
added. RadArchery hit this in 2026-08 and fixes it with parser-only registrar items; see its
`CLAUDE.md` "Key mechanics" and `RadArchery/tools/tracer-config-audit.py` for the full write-up and
an offline check. Scripts parse at startup only, so a fix here always needs a full restart.

## Engine Quirks — Weapon Part Modifiers Don't Apply Automatically

**Critical:** The engine does NOT apply `SoundRadiusModifier` or `AimingPerkHitChanceModifier` declared in weapon part (attachment) scripts. These fields are parsed but silently ignored at runtime. Any modifier that needs to take effect must be applied via a Lua client handler.

Full explanation and the canonical handler walkthrough: `Documentation/guides/04-attachments.md` and `Documentation/vanilla/combat-mechanics.md` (which lists exactly which `*Modifier` fields are honored vs. inert). These handlers exist: `RadGunModSuppressor.lua`, `RadGunModSight.lua`, `RadGunModLight.lua`, `RadGunModDynamicMag.lua`, and `RadGunModReloadSound.lua`. The pattern:

1. Define a registry table mapping item type → slot + modifier values
2. On `OnEquipPrimary`, `OnEquipSecondary`, and `OnPlayerUpdate`: read the **base value from `weapon:getScriptItem()`** (not from the weapon instance), reset the weapon instance to that base, then re-apply bonuses for any parts currently in their slots
3. The reset-then-apply pattern on every update tick is intentional — it ensures removal always cleanly restores vanilla values

```lua
local RADGUNMOD_SUPPRESSORS = {
    LightSuppressor = { slot = "Canon", radiusReduction = 30, volumeReduction = 8 },
}
-- getScriptItem() returns static script values; weapon:setSoundRadius() sets live values
```

When adding a new attachment with a stat modifier, always create a corresponding Lua handler file in `media/lua/client/`.

Debug logging is centralized: set `RadGunMod.Debug = true` in `lua/shared/RadGunModRegistry.lua`
and use `RadGunMod.log(msg)` from any handler. It ships `false`.

## Attachment System

Weapon part items (`Type = WeaponPart`) use these fields to control compatibility and tool requirements:

- `PartType` — attachment slot name. Valid slots (from `WeaponPartType.java`): `Canon`, `Scope`, `Clip`, `RecoilPad`, `Sling`, `Stock`.
- `MountOn` — semicolon-separated list of gun item IDs (e.g. `MountOn = Base.SomeGun;Base.OtherGun`)
- `CanAttach` / `CanDetach` — Lua test functions gating attach/detach. Note: vanilla `ItemCodeOnTest.hasScrewdriver` does NOT require a screwdriver (only fails on a broken one); use a custom test like `RadGunMod.hasScrewdriver` to truly gate on a tool.
- `OnAttach` / `OnDetach` — Lua callbacks fired on attach/detach; use `RadGunMod.onPartChanged` (calls `resetEquippedHandsModels()`) so a part's model updates immediately on an equipped gun
- `ModelWeaponPart` on the gun script — declares which part occupies which slot in the 3D model: `ModelWeaponPart = Base.PartItem Base.PartItem SlotName SlotName`

When adding a new gun, update `MountOn` in every existing attachment script that should be compatible. Full grammar and slot table: `Documentation/vanilla/weapon-parts.md`. For **suppressors specifically**, `Documentation/SUPPRESSOR-COMPATIBILITY.md` gives a caliber-based rule for which cans a new gun should mount (all eight for 9mm pistols; the Dead Air Wolfman plus the five rifle cans for rifle calibers) plus the per-gun compatibility table — keep both in sync when adding a gun or suppressor. For **sights/optics**, `Documentation/SIGHTS-COMPATIBILITY.md` gives the optic-class → gun-class rule (pistol micro red dots are pistol-only; rifles/shotguns/bolt guns get their own optic classes) plus the gun × sight table; the planned long-gun optics roster is in `SIGHTS.MD`.

## Loot Distribution (Lua)

Scripts live in `media/lua/server/item/` and run on the server. `RadGunModLoot.lua` uses this canonical `addItem` pattern, driven by rarity-tier tables (full walkthrough in `Documentation/guides/06-spawning-and-loot.md`):

```lua
if _G.__RADGUNMOD_LOOT_DONE then return end
_G.__RADGUNMOD_LOOT_DONE = true

local function addItem(listName, itemName, weight)
    local pd = ProceduralDistributions and ProceduralDistributions.list
    if not (pd and pd[listName]) then return end
    table.insert(pd[listName].items, itemName)
    table.insert(pd[listName].items, weight)
end

Events.OnInitWorld.Add(injectLoot)
```

The global guard (`_G.__RADGUNMOD_LOOT_DONE`) prevents double-injection on `/reloadlua`. Weights are relative within each list — higher = more common.

**Never verify loot by looting.** Container contents are random, and the worst failure mode
is silent: a misspelled list name makes `addItem` return without an error, so the item never
spawns anywhere. Run `luajit RadGunMod/tools/loot-audit-offline.lua` (no game launch needed),
or call `RadGunMod.auditLoot()` from the in-game Lua console.

Two rules the audit enforces, both learned the hard way:

- **Pick lists by contents, not by name.** `ArmyBunkerStorage` is a tool room, `GunStoreCases`
  holds only bags, `ArmyBunkerLockers` is barracks kit — none contains a vanilla firearm.
  Dump a list's items before adding to it.
- **Watch the sum, not the single weight.** Mod weight accumulates across every item targeting
  a list. Keep each list at or under a quarter mod content; the audit flags anything above 25%.

Vanilla has ~1400 distribution lists. The gun-relevant ones: `GunStoreGuns`, `GunStorePistols`,
`GunStoreRifles`, `GunStoreAccessories`, `GunStoreMagsAmmo`, `GunStoreAmmunition`,
`FirearmWeapons`(`_Mid`/`_Late`), `GarageFirearms`, `PawnShopGuns`, `PawnShopGunsSpecial`,
`ArmyStorageGuns`, `ArmyStorageAmmunition`, `SWATStorageGuns`, `SWATStorageAmmunition`,
`PoliceStorageGuns`, `PoliceStorageAmmunition`, `PoliceLockers`, `PoliceEvidence`,
`PrisonStorageGuns`, `RangerStorageGuns`, `SecurityLockers`, `DrugLabGuns`, `DrugShackWeapons`,
`PlankStashGun`, and the `BedroomDresser`/`BedroomSidetable` family.

## Translations

**Build 42 uses JSON translation files — the legacy B41 `<Category>_EN.txt` format is NOT loaded.**
Files live in `media/lua/shared/Translate/EN/` and are flat JSON objects that merge per-category
with vanilla (and other mods). Each should start with a `HEADER_<Category>_EN_<modid>` marker key.

- `ItemName.json` — display names keyed as `ItemName_Base.<ItemName>`. (Note: item names can also
  come from a `DisplayName = ...` field on the item script, which **does** still work in B42 — so a
  gun can show the right name even with no/dead ItemName translation. Don't let that mask a broken
  translation file.)
- `Tooltip.json` — tooltip text keyed as `Tooltip_<ItemName>`. The key must match a
  `Tooltip = Tooltip_<ItemName>` field on the item script to display in-game.
- `IG_UI.json` — in-game UI strings (the file is named `IG_UI`, but keys keep the `IGUI_` prefix
  that `getText("IGUI_...")` looks up). Used for custom window/menu text.

Example (`IG_UI.json`):
```json
{
    "HEADER_IG_UI_EN_RadGunMod": "RadGunMod",
    "IGUI_RadGunMod_ModifyWeapon": "Modify Weapon"
}
```

Symptom of using the dead `.txt` format: `getText` returns the raw key string in-game (e.g. the UI
shows `IGUI_RadGunMod_WindowTitle` instead of "Modify: ..."). Translation files load at game
**startup only** — `/reloadlua` does not re-read them; a full restart is required to test changes.

## Reference Mod — DO NOT USE GaelGunStore

**Never reference, read, or copy anything from the GaelGunStore mod.** Do not open its files,
do not borrow field values, sound names, registries, animation sets, or loot logic from it, and
do not cite it as an example. It defines its own custom assets (e.g. sound names like
`Revolver44Shoot`, `Magnum*`) that **do not exist in this mod**, so anything copied from it
silently breaks at runtime — a value that "works" in GaelGunStore resolves to nothing here.

The **only** reference for vanilla-grounded values is the decompiled engine and the shipped
vanilla scripts:

- Decompiled-engine docs: `RadGunMod/Documentation/vanilla/`
- Vanilla item/weapon scripts: `<ProjectZomboid install>/media/scripts/generated/items/weapon.txt`
- Vanilla sound banks: `<ProjectZomboid install>/media/scripts/generated/sounds/`

When you need a sound set, animation set, or stat baseline for a new gun, copy it from the
matching **vanilla** weapon in `generated/items/weapon.txt` (e.g. the vanilla `Revolver` uses the
`M625*` sound family), never from another mod.

## Attachment Compatibility Documentation

`RadGunMod/Documentation/ATTACHMENT-LIST.md` lists every mod attachment and the guns it can be mounted on. **Note:** it currently describes the prior (now-deleted) attachment set — treat it as a template and rewrite it as new attachments are added.

**Keep this file in sync when:**
- Adding a new gun — check every attachment's `MountOn` list and add the gun to relevant entries; update the doc to reflect which attachments the new gun supports (or add it to the "no mod attachments" table if none apply)
- Adding a new attachment — add a full entry with slot, effects, and compatible gun list
- Changing an existing attachment's `MountOn` list — keep the doc in sync

## Planning Documents

Completed and in-progress plans live in `RadGunMod/planning/`. Each plan documents the implementation phases, success criteria, decisions log, and rollback steps. Prompts that generated plans are in `RadGunMod/planning/prompts/`.

## Lua Umbrella Library

This project uses the Umbrella type definitions for the PZ Lua API.
Type stubs are located at "library\Umbrella-42.17.0\library"

When writing or reviewing Lua code:
Reference "library\Umbrella-42.17.0\library" for available classes, methods, events, and type signatures
The game uses Lua 5.1 (Kahlua JVM implementation)
Events are registered via Events.OnX.Add(callback)
Java classes are exposed as Lua globals (e.g. HandWeapon, IsoPlayer, IsoGridSquare)
