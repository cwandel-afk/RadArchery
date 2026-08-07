# Compound Bow — design

Date: 2026-08-06
Status: implemented — scripted 2026-08-06, tuned in-game and merged 2026-08-07

## Summary

Replace RadArchery's two placeholder-art compound bows (`DiamondEdge320`, `HoytCarbonRX7`)
with a single compound-bow line built on the new `CompoundBow.fbx` mesh, in two tiers —
**Compound Bow** and **Heavy Compound Bow** — each available in cosmetic color variants that
share one mesh per tier and differ only by texture.

Red is the only color shipping now. The Heavy tier's mesh and textures do not exist yet; its
scripts ship ahead of the art (see "Shipping ahead of the art").

## Motivation

`DiamondEdge320` and `HoytCarbonRX7` were stat blocks wearing the crossbow's art
(`model Crossbow`, `Item_Crossbow` icon) because no compound-bow mesh existed. `CompoundBow.fbx`
now does. Rather than reskin two bows that were only ever distinguished by numbers, the compound
tier is rebuilt around the real art, with color as the axis of variety.

## Decisions

| Decision | Choice | Why |
| --- | --- | --- |
| Fate of the old compound bows | Deleted entirely | Their identity was placeholder art plus a stat spread; both are superseded. |
| Color variants | Purely cosmetic — identical stats, identical loot weight within a tier | Colors are visual flavor, not a balance axis. |
| Variant mechanism | One `item` + one `model` block per color | `ModelScript` holds a single `textureName` (`scripting/objects/ModelScript.java:27`); there is no texture-choice list, so one model = one color, and an item points at one model. |
| Registry rows | Literal, one line per variant per table | `tools/archery-skill-audit.py` regex-parses these tables as literal rows (`lua_table_rows`, :297). Loop-generating them would break the drift check and hide the values it exists to verify. |
| File layout | One script file per variant, named `<ItemID>.txt` | The audit globs `scripts/bows/*.txt` and requires each stem to be a key of `RadArchery.Bows` (:380-387), then reads that bow's fields from `BOWS_DIR/<name>.txt` (:390). A multi-item file fails it. |
| Heavy tier art | Its own mesh, `CompoundBow_Heavy.fbx` | Chosen over sharing `CompoundBow.fbx`; the Heavy reads as a visibly different bow. Delivered 2026-08-06. |
| Heavy tier balance | Better power/reach/accuracy, worse weight and draw speed | Keeps the normal compound bow relevant rather than pure filler. |
| Durability ceiling | Both tiers stay under Fine Carved's ~400 shots | `RadArchery/CLAUDE.md` calls durability the carved line's whole identity. |
| Crafting | None — both tiers are loot-only | Matches the compound bows they replace; the carved line remains the craftable ladder. |

## Removals

Delete, in full:

- `42/media/scripts/bows/DiamondEdge320.txt`
- `42/media/scripts/bows/HoytCarbonRX7.txt`
- Their rows in `RadArchery.Bows`, `RadArchery.BowReloadAnim`, `RadArchery.BowArcheryScaling`
  (`42/media/lua/shared/RadArcheryRegistry.lua:41-42, 52-53, 76-77`)
- Their four `addItem` lines in `42/media/lua/server/item/RadArcheryLoot.lua:19-23`
- `ItemName_Base.DiamondEdge320`, `ItemName_Base.HoytCarbonRX7` in `Translate/EN/ItemName.json`
- `Tooltip_DiamondEdge320`, `Tooltip_HoytCarbonRX7` in `Translate/EN/Tooltip.json`

Keep `model Crossbow` in `42/media/scripts/models/RadArcheryModels.txt` — `RadArchery/CLAUDE.md`
reserves it for the crossbow's return. Its header comment names `DiamondEdge320` and
`HoytCarbonRX7` as consumers; correct that comment to record that no item references the block
anymore and it is being held for the crossbow.

The `planning/` documents that mention the two bows are historical records of what was true when
written. Leave them unedited.

## New items

Two variants ship: `CompoundBowRed` and `CompoundBowHeavyRed`.

Every field not listed below is copied verbatim from the existing bow shape and is identical on
both variants:

```
DisplayCategory = Weapon,   Type = Weapon,   ItemType = base:weapon,
AmmoType = radarchery:carved_arrow,   MaxAmmo = 1,   ClipSize = 1,
HaveChamber = FALSE,   ManuallyRemoveSpentRounds = FALSE,   InsertAllBulletsReload = FALSE,
MinRange = 0.61,   CritDmgMultiplier = 4.0,   KnockdownMod = 3,
SoundGain = 0.6,   NPCSoundBoost = 1.0,   FireMode = Single,   FireModePossibilities = Single,
AimingPerkCritModifier = 8,   AimingPerkHitChanceModifier = 5,
AimingPerkMinAngleModifier = 0.05,   AimingPerkRangeModifier = 1,
JamGunChance = 0,   Tags = Firearm,   IsAimedFirearm = TRUE,   ProjectileCount = 1,
MultipleHitConditionAffected = FALSE,   Ranged = TRUE,   SubCategory = Firearm,
SwingAnim = Rifle,   WeaponReloadType = handgun,   SoundVolume = 7,
RequiresEquippedBothHands = TRUE,   TwoHandWeapon = TRUE,
SwingSound = null,   HitSound = BulletImpact,   ImpactSound = null,
```

`SwingSound = null` is load-bearing: bows route their release through
`RadArcheryBowFireSound.lua` because custom `file=` clips do not resolve on the world-emitter
path. `WeaponReloadType = handgun` is likewise correct on the script — `RadArcheryBowReload.lua`
forces `bownock` at runtime.

Fields that differ:

| Field | `CompoundBowRed` | `CompoundBowHeavyRed` |
| --- | --- | --- |
| `DisplayName` | Red Compound Bow | Red Heavy Compound Bow |
| `Tooltip` | `Tooltip_CompoundBowRed` | `Tooltip_CompoundBowHeavyRed` |
| `Icon` | `CompoundBow_Red` | `CompoundBow_Heavy_Red` |
| `WeaponSprite` / `StaticModel` / `WorldStaticModel` | `CompoundBowRed` | `CompoundBowHeavyRed` |
| `Weight` | 2.1 | 2.5 |
| `MinDamage` / `MaxDamage` | 1.25 / 1.9 | 1.45 / 2.2 |
| `MaxRange` | 23.0 | 26.0 |
| `HitChance` | 50 | 55 |
| `CriticalChance` | 38 | 42 |
| `MinAngle` | 0.93 | 0.95 |
| `ConditionMax` | 8 | 9 |
| `ConditionLowerChanceOneIn` | 45 | 42 |
| `ReloadTime` | 22 | 24 |
| `AimingTime` | 30 | 32 |
| `RecoilDelay` | 19 | 18 |
| `SoundRadius` | 9 | 10 |

`Icon = CompoundBow_Red` resolves to `textures/Item_CompoundBow_Red.png` — the `Item_` prefix
belongs to the filename only and must never appear in the field.

### Balance rationale

Expected shots to destruction is `ConditionMax × ConditionLowerChanceOneIn`: 360 for the normal
bow, 378 for the Heavy. Both sit under Fine Carved's 400 (`8 × 50`), preserving the rule that the
crafted line out-lasts the looted one while giving up power, reach and accuracy to it.

The old bows bracketed these: `DiamondEdge320` was 1.1/1.7 dmg, range 20, hit 45, crit 35, ~320
shots; `HoytCarbonRX7` was 1.4/2.2, range 26, hit 55, crit 40, ~500 shots. The normal Compound
Bow lands between them. The Heavy reaches the Hoyt's power and reach with a tighter durability
budget and a slower draw, so it is the best bow in the mod without being free of trade-offs.

Archery hit-chance saturation, given `CombatManager.java:2651` clamps `min(getHitChance(), 95)`:
the normal bow reaches 95 at Archery 9, the Heavy at Archery 8.

## Model blocks

Each variant's `model` block lives in its own script file, beside its `item` block, matching the
carved bows.

```
model CompoundBowRed
{
    mesh    = CompoundBow,
    texture = CompoundBow_Red,
    scale   = 0.01,

    attachment world      { offset = ..., rotate = ... }
    attachment Bip01_Prop1 { offset = ..., rotate = ... }
    attachment muzzle      { offset = ..., rotate = ... }
}
```

`CompoundBowHeavyRed` is identical but for `mesh = CompoundBow_Heavy` and
`texture = CompoundBow_Heavy_Red`.

The three attachment blocks are seeded from `FineCarvedBow`'s tuned values as a starting point.
**They are placeholders and both bows will need hand-tuning in-game** — `world` positions the
bow on the ground, `Bip01_Prop1` positions it in the hand, `muzzle` sets where the arrow spawns.
The two tiers are different meshes and will almost certainly need different values.

Attachment values are duplicated per color within a tier, since colors share a mesh but each
needs its own model block. When a second color is added to a tier, copy the tuned values from
the tier's existing variant rather than re-deriving them.

## Registry

`42/media/lua/shared/RadArcheryRegistry.lua`, four literal rows replacing the deleted four:

```lua
RadArchery.Bows = {
    ...
    CompoundBowRed      = true,
    CompoundBowHeavyRed = true,
}

RadArchery.BowReloadAnim = {
    ...
    CompoundBowRed      = "bownock",
    CompoundBowHeavyRed = "bownock",
}

RadArchery.BowArcheryScaling = {
    ...
    CompoundBowRed      = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowHeavyRed = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
}
```

Each scaling row mirrors its script exactly, per `SCALING_FIELDS` in the audit: `hitChance` ↔
`HitChance`, `hitChancePerLevel` ↔ `AimingPerkHitChanceModifier`, `crit` ↔ `CriticalChance`,
`critPerLevel` ↔ `AimingPerkCritModifier`, `maxRange` ↔ `MaxRange`, `rangePerLevel` ↔
`AimingPerkRangeModifier`. Drift is silent at runtime; the audit is the only guard.

## Loot

`42/media/lua/server/item/RadArcheryLoot.lua` — the compound bows remain the only lootable bows;
the carved line stays craft-only.

```lua
addItem("PawnShopGuns",  "Base.CompoundBowRed",      2)
addItem("GunStoreCases", "Base.CompoundBowRed",      2)

addItem("PawnShopGuns",  "Base.CompoundBowHeavyRed", 1)
addItem("GunStoreCases", "Base.CompoundBowHeavyRed", 1)
```

This inherits the weights the deleted bows held, so total mod pressure on both lists is
unchanged. When further colors are added, weights within a tier are split rather than stacked,
so a tier's overall spawn rate does not climb with each new color.

## Translations

`Translate/EN/ItemName.json`:

```json
"ItemName_Base.CompoundBowRed": "Red Compound Bow",
"ItemName_Base.CompoundBowHeavyRed": "Red Heavy Compound Bow"
```

`Translate/EN/Tooltip.json` — keys must match each script's `Tooltip` field:

```json
"Tooltip_CompoundBowRed": "A modern compound hunting bow. Cams and cables stack real power behind every arrow, with a fast draw and a steady hold. Silent, and its arrows are recoverable.",
"Tooltip_CompoundBowHeavyRed": "A heavy-limbed compound bow built for the long shot. Nothing here hits harder or reaches further, but those limbs take a slow, deliberate draw. Silent, with recoverable arrows."
```

Translation files load at startup only; `/reloadlua` does not re-read them.

## Art contract

All six art files are on disk as of 2026-08-06:

| File | Git state |
| --- | --- |
| `42/media/models_x/CompoundBow.fbx` | committed, locally modified |
| `42/media/textures/CompoundBow_Red.png` | committed |
| `42/media/textures/Item_CompoundBow_Red.png` | untracked |
| `42/media/models_x/CompoundBow_Heavy.fbx` | untracked |
| `42/media/textures/CompoundBow_Heavy_Red.png` | untracked |
| `42/media/textures/Item_CompoundBow_Heavy_Red.png` | untracked |

All four untracked files, plus the modified `CompoundBow.fbx`, must be `git add`ed with the
implementation.

`CompoundBow_Heavy_Red.png` is currently byte-identical to `CompoundBow_Red.png` — the two tiers
share one red material atlas. It is kept as a separate file rather than pointed at
`CompoundBow_Red` so the tiers can diverge later without a rename touching every script.

The stray `textures/CompoundBow_Heavy_Red.png~` editor backup should not be committed; the engine
ignores it (`activeFileMap` keys on `.png`), but several such files are already tracked in this
directory and the habit is worth breaking rather than extending.

FBX export must use `Forward = Y Forward`, `Up = Z Up`, per the workspace rule.

### Naming convention, fixed for all future variants

| Thing | Pattern | Example (Blue Heavy) |
| --- | --- | --- |
| Item ID / model block | `CompoundBow[Heavy]<Color>` | `CompoundBowHeavyBlue` |
| Script file | `<ItemID>.txt` in `scripts/bows/` | `CompoundBowHeavyBlue.txt` |
| Mesh | `CompoundBow[_Heavy]` (shared per tier) | `CompoundBow_Heavy` |
| Texture | `CompoundBow[_Heavy]_<Color>` | `CompoundBow_Heavy_Blue.png` |
| Icon field | `CompoundBow[_Heavy]_<Color>` | → `Item_CompoundBow_Heavy_Blue.png` |
| Display name | `<Color> [Heavy] Compound Bow` | Blue Heavy Compound Bow |

**Adding a color** is then: drop the two PNGs, copy the tier's existing script file and change
the item name, display name, tooltip key, icon and texture, add one row to each of the three
registry tables, add two translation keys, and split the tier's loot weights to include it.

## Documentation

`RadArchery/CLAUDE.md` needs three edits:

- **Contents** — it currently reads "Five bows … Three of the bows are the carved line". Restate
  as the three carved bows plus the compound line, and record that `DiamondEdge320` and
  `HoytCarbonRX7` were removed on 2026-08-06 and why, in the same style as the crossbow-removal
  paragraph.
- **"Shared art keeps crossbow names"** — the claim that "the two compound bows use `model
  Crossbow` and the `Item_Crossbow` icon" becomes false. `model Crossbow` is now referenced by
  nothing and is held purely for the crossbow's return; `model CrossbowBolt` is still live for
  `CarbonHuntingArrow`.
- **New note** — the compound-bow color-variant convention: one item, one model block and one
  `<ItemID>.txt` per color, the audit's requirement that a bow script's stem be a key of
  `RadArchery.Bows`, and the "adding a color" checklist from this document.

### Full file list

| File | Change |
| --- | --- |
| `42/media/scripts/bows/CompoundBowRed.txt` | new |
| `42/media/scripts/bows/CompoundBowHeavyRed.txt` | new |
| `42/media/scripts/bows/DiamondEdge320.txt` | deleted |
| `42/media/scripts/bows/HoytCarbonRX7.txt` | deleted |
| `42/media/scripts/models/RadArcheryModels.txt` | comment corrected |
| `42/media/lua/shared/RadArcheryRegistry.lua` | 4 rows out, 4 rows in, across 3 tables |
| `42/media/lua/server/item/RadArcheryLoot.lua` | 4 lines out, 4 lines in |
| `42/media/lua/shared/Translate/EN/ItemName.json` | 2 keys out, 2 in |
| `42/media/lua/shared/Translate/EN/Tooltip.json` | 2 keys out, 2 in |
| `42/media/models_x/CompoundBow.fbx` | modified → committed |
| `42/media/models_x/CompoundBow_Heavy.fbx` | untracked → tracked |
| `42/media/textures/Item_CompoundBow_Red.png` | untracked → tracked |
| `42/media/textures/CompoundBow_Heavy_Red.png` | untracked → tracked |
| `42/media/textures/Item_CompoundBow_Heavy_Red.png` | untracked → tracked |
| `CLAUDE.md` | three edits above |

## Missing-art behaviour, for reference

All art now exists, so this no longer applies to the implementation — but it is the reason the
Heavy could be specced ahead of its mesh, and it is worth keeping recorded. If a mesh or texture
a script names is absent:

- At script load, `ModelScript.checkMesh`/`checkTexture` emit `no such mesh "X"` /
  `no such texture "x"` warnings (`scripting/objects/ModelScript.java:251, 262`). Warnings only;
  the item still parses and registers.
- On equip, `ModelManager.newStaticInstance` fails to load the model, logs
  `Model not found. model:X tex:Y`, and returns `null`
  (`core/skinnedmodel/ModelManager.java:1196`). `addStatic` propagates the null to
  `chr.primaryHandModel`, a field the engine already nulls elsewhere.
- A missing icon file is silent — the item shows a blank inventory slot, no error.

Net effect: an item with missing art is spawnable, equippable and mechanically functional, but
invisible in hand and blank in the inventory. **None of those three lines should appear for the
compound bows now.** If any does, a name in a script does not match a file on disk.

## Verification

Offline, no game launch:

- `python tools/archery-skill-audit.py` — must print `OK`. Catches registry↔script drift, a bow
  script whose stem is not in `RadArchery.Bows`, and a scaling row with no matching bow.
- `python tools/nocked-arrow-audit.py` — must pass. The compound bows do not add arrows, so this
  is a regression check that nothing was disturbed.
- `python tools/anim-audit.py` — regression check; no anim nodes change.
- Grep the repo for `DiamondEdge320` and `HoytCarbonRX7`; only `planning/` should match.

In-game, after a full restart (scripts and translations load at startup only):

1. `console.txt` shows no parse errors and **no** `no such mesh` / `no such texture` /
   `Model not found` lines for either compound bow. Any of those means a script name and a
   filename disagree.
2. Spawn `Base.CompoundBowRed` — inventory icon renders, name reads "Red Compound Bow", tooltip
   text appears rather than the raw key `Tooltip_CompoundBowRed`.
3. Equip it — red compound mesh renders in hand, correctly oriented. Drop it — mesh renders on
   the ground. Record any offset corrections needed on `Bip01_Prop1` / `world`.
4. Nock an arrow — the off-hand display arrow appears, the arrow spawns from the `muzzle` point,
   the release sound plays, and the arrow is recoverable.
5. Confirm Archery XP is awarded, not Aiming, on a hit.
6. Repeat steps 2–4 for `Base.CompoundBowHeavyRed`, confirming its mesh is visibly the heavy bow
   and not the normal one — the two tiers share a texture, so the mesh is the only visual
   difference in hand.

## Risks

| Risk | Mitigation |
| --- | --- |
| Attachment offsets are seeded from `FineCarvedBow`, not tuned; either bow may sit wrong in hand or on the ground | Explicit in-game tuning step; values recorded back into the scripts. Not fixable offline. |
| The two tiers share a texture, so a mis-set `mesh` on either model block would render the wrong bow with no texture mismatch to give it away | Verification step 6 compares the two meshes in hand directly. |
| `CompoundBow_Heavy.fbx` is 8.2 MB against the normal bow's 1.65 MB | Not a blocker; flagged for a later poly-count review if load time or render cost becomes a concern. |
| Existing saves holding a `DiamondEdge320` or `HoytCarbonRX7` lose that item | Accepted — the mod is in active development and both items were placeholder-art. |
| A future color added to only some of the three registry tables | `archery-skill-audit.py` fails on any bow script whose stem is missing from `RadArchery.Bows`, and on any scaling/Bows mismatch. |

## Rollback

Every change is additive-or-deletive across the files listed above, with no schema or
save-format change.
Reverting the commit restores `DiamondEdge320` and `HoytCarbonRX7` in full, including their
registry rows, loot entries and translation keys. The new art files are inert once nothing
references them.
