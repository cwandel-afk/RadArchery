# RadArchery Extraction — Design

**Date:** 2026-07-27
**Status:** Approved (design), pending implementation plan
**Author:** Christopher Wandel (with Claude Code)

## Goal

Extract all archery content — bows, crossbows, arrows, quivers, and their animations,
assets, and Lua — out of **RadGunMod** into a new, **fully standalone** mod named
**RadArchery**. After the split, RadGunMod contains only firearms and firearm attachments;
RadArchery is independently playable with no dependency on RadGunMod.

## Context

`Zomboid/mods/` is a single local git repo (no remote) containing multiple sibling mods
(RadGunMod, RadBags, RadVehicleMod, examplemod, …). RadArchery is therefore **not a new
repository** — it is a new top-level mod folder, `mods/RadArchery/`, in the same repo.

Archery was built inside RadGunMod on the `bows-and-arrows` branch. The two feature sets
are cleanly separable:

- **No archery Lua references any gun registry table** (`RadGunMod.Sights`, `.Suppressors`,
  `.GunSlots`, etc.). Verified by grep.
- **No archery item references a gun asset.** Bows share the `MakeshiftBow` model (the two
  compound bows reuse it); arrows share `MakeshiftArrow`; quivers use **vanilla** `FannyPack`
  models/icons. The asset move is self-contained.
- The one meaningful coupling is the **crossbow mounting 7 firearm scopes** through the gun
  attachment / Mod-Menu / Sight system. This is resolved by decision below.

## Key Decisions

1. **Standalone, drop crossbow optics.** RadArchery has zero dependency on RadGunMod. The
   crossbow loses scope-mounting (becomes iron-sighted). This avoids duplicating the gun
   attachment/Mod-Menu/Sight infrastructure and avoids `Base.<Scope>` item-ID collisions.
2. **Full Lua rename to `RadArchery`.** The global table `RadGunMod.*` → `RadArchery.*`, file
   prefixes `RadGunMod*` → `RadArchery*`, `AcceptItemFunction.RadGunMod_Arrows` →
   `AcceptItemFunction.RadArchery_Arrows`, loot guard `__RADGUNMOD_LOOT_DONE` →
   `__RADARCHERY_LOOT_DONE`.
3. **Item IDs stay in `module Base`** (`Base.WoodenArrow`, `Base.Crossbow`, …). Renaming them
   would break recipes, loot injection, and AmmoType bindings for no benefit. Two mods sharing
   `module Base` is fine as long as item names don't collide (they don't).
4. **Move planning docs + create a RadArchery `CLAUDE.md`.** The 5 archery planning docs move;
   RadArchery gets its own `CLAUDE.md` and short `README.md`; RadGunMod's `CLAUDE.md` archery
   sections are trimmed.

## Architecture

RadArchery mirrors the standard Build 42 mod layout. Because optics are dropped and no archery
Lua touches gun tables, RadArchery needs **none** of the gun infrastructure: no Mod-Menu UI,
no Sight/Suppressor/DynamicMag/Light/ReloadSound handlers, no `RadGunModAttachments.lua`.

```
mods/RadArchery/
  mod.info                       # id=RadArchery, no `require`
  42/
    mod.info                     # identical copy
    media/
      registries.lua             # 3 archery AmmoType registrations (moved whole)
      scripts/
        bows/{DiamondEdge320,HoytCarbonRX7,MakeshiftBow}.txt
        crossbows/Crossbow.txt   # optics stripped (see below)
        quivers/{HuntingQuiver,MakeshiftQuiver}.txt
        ammo/{WoodenArrow,CarbonHuntingArrow,CrossbowBolt}.txt
        crafting/{RadArcheryBowRecipes,RadArcheryCrossbowRecipes}.txt
        sounds/radarchery_sounds.txt   # NEW: only the CrossbowFire sound event
      lua/
        client/RadArchery{Bow,BowAnim,BowFireLock,BowFireSound,BowReload,BowUnload,
                          Crossbow,CrossbowReload,CrossbowUnload}.lua
        server/item/RadArcheryLoot.lua      # NEW: archery addItem calls
        shared/RadArcheryRegistry.lua       # NEW: only archery tables under `RadArchery` global
        shared/RadArcheryQuiver.lua         # AcceptItemFunction.RadArchery_Arrows
        shared/Translate/EN/{ItemName,Tooltip}.json  # archery keys only
      anims_X/Bob/            # all 13 clips (all bow/crossbow)
      AnimSets/              # entire tree (all bow/crossbow)
      models_x/{MakeshiftBow,MakeshiftArrow,Crossbow,CrossbowBolt}.fbx
      textures/{MakeshiftBow,MakeshiftArrow,Crossbow,CrossbowBolt,
                Item_Crossbow,Item_CrossbowBolt}.png
      sound/                # CrossbowFire.ogg intentionally NOT created (see Placeholders)
```

### RadArcheryRegistry.lua

New shared file exposing a fresh `RadArchery` global (not `RadGunMod`), containing only:
`Bows`, `BowReloadAnim`, `BowArrows`, `BowArrowPreference`, `Crossbows`. All archery client
handlers are updated to read `RadArchery.*` instead of `RadGunMod.*`.

### Sound handling

The bow fire sound **reuses the `CrossbowFire` sound event** (`RadArcheryBowFireSound.lua` sets
`BOW_FIRE_SOUND = "CrossbowFire"`). The source `radgunmod_sounds.txt` is a *mixed* file (gun
sounds + `CrossbowFire`). The split extracts **only** the `CrossbowFire` `sound {}` block into
the new `radarchery_sounds.txt`; the gun sound events stay in RadGunMod. Custom `file=` clips
must be played via `playSoundLocal()` (unchanged behavior).

## Changes to RadGunMod (leave-behind edits)

- `lua/shared/RadGunModRegistry.lua`: delete tables `Bows`, `BowReloadAnim`, `BowArrows`,
  `BowArrowPreference`, `Crossbows`, and the `Crossbow = { "Scope" }` entry in `GunSlots`.
- `lua/server/item/RadGunModLoot.lua`: delete the crossbow/bow/arrow/quiver `addItem` block.
- `scripts/sounds/radgunmod_sounds.txt`: delete the `CrossbowFire` sound.
- **7 scope scripts** (`AimpointPRO`, `EOTech512`, `HolosunHS510C`, `TrijiconACOG432`,
  `TrijiconMRO`, `VortexRazorGen3`, `VortexStrikeEagle`): strip `;Base.Crossbow` from `MountOn`.
- `Translate/EN/ItemName.json` + `Tooltip.json`: remove the archery keys.
- **Delete** `media/registries.lua` — it held only archery AmmoTypes; RadGunMod has none left.
- **Delete** all moved scripts/lua/anims/AnimSets/models/textures.
- `.claude/CLAUDE.md`: trim the archery sections.
- `planning/`: move the 5 `2026-07-10-bow-*` docs to `RadArchery/planning/`.
- `mod.info`: no change — its description never mentioned archery.

## Crossbow optics removal

In the moved `Crossbow.txt`:

- Remove the 7 `ModelWeaponPart Base.<Scope> Base.<Scope> Scope Scope` lines.
- Remove the `attachment Scope { … }` block from the `model Crossbow` definition.

The crossbow keeps `AttachmentType = Rifle` but has no player-mountable parts, and RadArchery
has no mod menu, so no optics UI appears. Junk file `textures/Item_Crossbow.png~` is not moved.

## Documentation

- New `RadArchery/CLAUDE.md` — archery authoring notes: dynamic `AmmoType` binding, the hunting-
  arrow damage bonus, arrow/bolt recovery, the quiver `base:fannypackback` body location and
  `AcceptItemFunction.RadArchery_Arrows` restriction, the bow/crossbow reload-anim redirect
  mechanism (`WeaponReloadType` → `LoadBow.xml`/`LoadCrossbow.xml`), and the quirk that the bow
  fire sound shares the `CrossbowFire` event.
- New `RadArchery/README.md` — short mod summary and content list.
- Relocate the 5 `2026-07-10-bow-*` planning docs into `RadArchery/planning/`.

## Git Approach

- Work on a new branch `extract-radarchery` off `bows-and-arrows`.
- Use `git mv` for relocated files (preserves history); plain edits for leave-behind trims;
  `git rm` for deletions.
- Group into a small number of logical commits.
- Do not push unless the user asks.

## Verification / Testing

There is no build step; the game loads mods at runtime.

1. Enable **both** mods in-game.
2. RadArchery: spawn a Makeshift Bow + wooden/carbon arrows, Diamond Edge 320, Hoyt Carbon RX-7,
   Crossbow + bolts, both quivers. Verify: firing, arrow/bolt recovery, reload + unload
   animations (bow nock, crossbow load), the hunting-arrow damage bonus, quivers accept only
   arrows and sit on the fannypack back slot.
3. RadGunMod: spawn a gun, fire it, mount a suppressor + a scope, open the Mod Menu — confirm
   nothing regressed and the 7 scopes no longer list a crossbow mount.
4. Check `%USERPROFILE%\Zomboid\console.txt` for script parse errors or Lua errors from either
   mod.

## Placeholders

Per the user's standing preference, no placeholder assets are fabricated. `CrossbowFire.ogg`
still does not exist; its sound event resolves to silence until a real `.ogg` is supplied —
identical to current behavior.

## Out of Scope

- No new archery content, sounds, or models.
- No gameplay retuning.
- No item-ID changes.
- No changes to RadGunMod firearms beyond removing the crossbow from the 7 scopes' `MountOn`.
```
