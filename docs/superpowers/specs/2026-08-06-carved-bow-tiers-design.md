# Carved Bow tiers — design

**Date:** 2026-08-06
**Mod:** RadArchery
**Status:** approved, ready to plan

## Summary

Replace the single `MakeshiftBow` with a three-tier **Carved Bow** line crafted with the vanilla
**Carving** skill at levels 1, 4 and 9. Each tier is stronger and degrades slower than the last.
Replace `WoodenArrow` with a single **Carved Arrow** carved at Carving 1. Both old items are
deleted outright; the carved line is craft-only and appears in no loot table.

The two loot bows (`DiamondEdge320`, `HoytCarbonRX7`) keep all their stats. They will later be
reworked into a **Compound Bow** and a **Heavy Compound Bow**; the carved curve is tuned against
those future slots, not against today's names. Their only change here is one line each: both carry
`AmmoType = radarchery:wooden_arrow` (`DiamondEdge320.txt:16`, `HoytCarbonRX7.txt:16`) and must
follow the AmmoType rename, or they point at a type nothing registers.

## Goals

- Three carved bow tiers gated on Carving 1 / 4 / 9, differentiated primarily by durability.
- Fine Carved Bow out-lasts the Compound Bow while staying weaker than it in damage, range and
  accuracy — the crafted line's identity is longevity, not power.
- One carved arrow at Carving 1, replacing the wooden arrow.
- No dedicated "bowstring" item; a knife plus wood and cordage is the whole recipe.
- Recipes readable in the crafting UI (RadArchery currently has no `Recipes.json`, so its recipes
  display as raw keys).

## Non-goals

- Reworking `DiamondEdge320` / `HoytCarbonRX7` into the Compound / Heavy Compound bows. Separate work.
- Any change to quivers, the hunting arrow, the Archery perk, animation sets, or the nocked-arrow
  off-hand mechanic beyond the rename described below.
- Save migration. Deleted items are simply gone from existing saves (see Risks).

## Decisions

| Decision | Choice | Rationale |
|---|---|---|
| Old items | Delete `MakeshiftBow` and `WoodenArrow` entirely | Full replacement; no legacy overlap in the roster |
| Naming | `CrudeCarvedBow` / `CarvedBow` / `FineCarvedBow` | Matches vanilla's quality-prefix convention (Crude Wooden Tongs, Crude Fishing Rod) |
| Art | Three separate FBX + PNG per tier | User authoring them; interim mesh keeps commits playable |
| Recipe inputs | Wood + cordage, scaling by tier | No bowstring item; twine stands in for the string |
| Recipe unlock | `SkillRequired` only, `NeedToBeLearn = false` | All three visible from the start, greyed until qualified — progression is discoverable |
| Power curve | Fine beats Compound on durability, loses on damage/range/accuracy | Gives the crafted line its own identity rather than being a copy |
| Arrow | Keeps scrap-metal head; AmmoType renamed | No stale `wooden` naming survives anywhere |
| Loot | Nothing from the carved line spawns | A hand-carved bow shouldn't sit in a pre-outbreak pawn shop |
| File layout | One bow per file | `archery-skill-audit.py` requires filename == item name |

## Architecture

Three independent `item` scripts, one per tier, each with its own `craftRecipe` and its own row in
the four `RadArcheryRegistry.lua` tables. This is the shape the two loot bows already use and the
shape both audit tools understand.

**Rejected: one `CarvedBow` item with Lua-applied quality tiers.** `ConditionMax` is consumed at
item creation and is not meaningfully rewritable per instance, and `RadArcheryAiming.lua` already
runs a reset-then-apply every tick on `HitChance` / `CriticalChance` / `MaxRange` — a second writer
on those fields would fight it.

**Rejected: generating the three scripts from a data table.** Scripts are static `.txt` parsed at
startup; there is no generation hook.

## File changes

| Action | Path |
|---|---|
| New | `42/media/scripts/bows/CrudeCarvedBow.txt` |
| New | `42/media/scripts/bows/CarvedBow.txt` |
| New | `42/media/scripts/bows/FineCarvedBow.txt` |
| Delete | `42/media/scripts/bows/MakeshiftBow.txt` |
| New | `42/media/scripts/ammo/CarvedArrow.txt` |
| Delete | `42/media/scripts/ammo/WoodenArrow.txt` |
| Rewrite | `42/media/scripts/crafting/RadArcheryBowRecipes.txt` |
| Edit | `42/media/scripts/ammo/RadArcheryNockedArrows.txt` |
| Edit | `42/media/scripts/bows/DiamondEdge320.txt` (AmmoType line only) |
| Edit | `42/media/scripts/bows/HoytCarbonRX7.txt` (AmmoType line only) |
| Edit | `42/media/registries.lua` |
| Edit | `42/media/lua/shared/RadArcheryRegistry.lua` |
| Edit | `42/media/lua/shared/RadArcheryQuiver.lua` |
| Edit | `42/media/lua/server/item/RadArcheryLoot.lua` |
| Edit | `42/media/lua/shared/Translate/EN/ItemName.json` |
| Edit | `42/media/lua/shared/Translate/EN/Tooltip.json` |
| New | `42/media/lua/shared/Translate/EN/Recipes.json` |
| Edit | `tools/nocked-arrow-audit.py` (new quiver-whitelist check) |
| Edit | `CLAUDE.md`, `README.md` |

One bow per file is required, not stylistic: `archery-skill-audit.py` globs `bows/*.txt` and
requires each stem to be a key in `RadArchery.Bows` (`:381-388`), then looks up
`BOWS_DIR / "{name}.txt"` for every registered bow (`:392-395`). A multi-item bow file fails both
checks.

## Stat curve

Fields not listed carry over unchanged from `MakeshiftBow`: `MaxAmmo` / `ClipSize` 1,
`HaveChamber FALSE`, `ManuallyRemoveSpentRounds FALSE`, `InsertAllBulletsReload FALSE`,
`MinRange 0.61`, `CritDmgMultiplier 3.0`, `SoundRadius 8`, `SoundVolume 6`, `SoundGain 0.6`,
`NPCSoundBoost 1.0`, `FireMode`/`FireModePossibilities Single`, `KnockdownMod 2`,
`AimingPerkMinAngleModifier 0.05`, `JamGunChance 0`, `Tags Firearm`, `IsAimedFirearm TRUE`,
`ProjectileCount 1`, `MultipleHitConditionAffected FALSE`, `Ranged TRUE`, `SubCategory Firearm`,
`SwingAnim Rifle`, `WeaponReloadType handgun`, `RequiresEquippedBothHands TRUE`,
`TwoHandWeapon TRUE`, `SwingSound null`, `HitSound BulletImpact`, `ImpactSound null`.

`AmmoType` on all three is `radarchery:carved_arrow`.

**Icons (amended 2026-08-06, after implementation):** the three bows originally kept
`Icon = Crossbow`, sharing the compound bows' icon. The user supplied per-tier icons, so each bow
now sets its own: `CarvedBow_Crude`, `CarvedBow`, `CarvedBow_Fine`. `Icon = X` resolves to
`textures/Item_X.png`, so the `Item_` prefix appears in the filename only, never in the field.
The two compound bows still use `Icon = Crossbow`, and `CarvedArrow` still uses `CrossbowBolt`.

Each bow also carries its own `DisplayName` field ("Crude Carved Bow", "Carved Bow", "Fine Carved
Bow") alongside the `ItemName.json` key, as `MakeshiftBow` did — `DisplayName` still works in B42
and keeps the item readable if a translation ever fails to load.

| Field | Crude Carved Bow | Carved Bow | Fine Carved Bow |
|---|---|---|---|
| Carving level | 1 | 4 | 9 |
| `MinDamage` | 0.6 | 0.8 | 1.0 |
| `MaxDamage` | 1.0 | 1.3 | 1.4 |
| `MaxRange` | 15.0 | 18.0 | 19.0 |
| `HitChance` | 26 | 34 | 40 |
| `CriticalChance` | 18 | 24 | 28 |
| `MinAngle` | 0.90 | 0.88 | 0.86 |
| `ConditionMax` | 3 | 5 | 8 |
| `ConditionLowerChanceOneIn` | 15 | 30 | 50 |
| ≈ shots before breaking | 45 | 150 | 400 |
| `AimingTime` | 42 | 36 | 32 |
| `ReloadTime` | 32 | 28 | 25 |
| `RecoilDelay` | 25 | 24 | 22 |
| `Weight` | 1.4 | 1.6 | 1.8 |
| `AimingPerkHitChanceModifier` | 4 | 4 | 5 |
| `AimingPerkCritModifier` | 6 | 6 | 8 |
| `AimingPerkRangeModifier` | 1 | 1 | 1 |

For reference, the two loot bows today (and the slots they become): DiamondEdge 320 ≈ 320 shots,
1.1–1.7 damage, 20 range, 45 hit, 35 crit → **Compound Bow**. Hoyt Carbon RX-7 ≈ 500 shots,
1.4–2.2 damage, 26 range, 55 hit, 40 crit → **Heavy Compound Bow**.

### Hit-chance cap

`RadArcheryAiming.lua` folds the Archery bonus into base `HitChance`, and `CombatManager.java:2651`
clamps `min(getHitChance(), 95)` *before* adding the perk modifier. Fine Carved Bow tops out at
40 + 5×10 = **90 at Archery 10**, under the cap, so the whole curve stays live. (The Hoyt saturates
at Archery 8 today; the carved line never does.)

## Recipes

All four are `category = Carving`, `Tags = AnySurfaceCraft`,
`timedAction = SharpenStakeWood`, `NeedToBeLearn = false`, and take the knife as
`item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight]`.

On the three **bow** recipes the wood input carries `flags[Prop2]` so it shows in the craft
animation. `CarveArrows` omits `Prop2` — its wood input is a stack of 2 twigs, not a single held
piece, matching how vanilla's multi-input carving recipes handle it.

| Recipe | `SkillRequired` | `time` | `xpAward` | Materials besides the knife | Output |
|---|---|---|---|---|---|
| `CarveCrudeBow` | `Carving:1` | 250 | `Carving:10` | 1 `Base.TreeBranch2` + 1 `Base.Twine` | 1 `Base.CrudeCarvedBow` |
| `CarveBow` | `Carving:4` | 400 | `Carving:40` | 1 `Base.LargeBranch` + 2 `Base.Twine` | 1 `Base.CarvedBow` |
| `CarveFineBow` | `Carving:9` | 600 | `Carving:90` | 1 `Base.LargeBranch` + 2 `Base.Twine` + 1 `Base.LeatherStrips` | 1 `Base.FineCarvedBow` |
| `CarveArrows` | `Carving:1` | 150 | `Carving:5` | 1 `Base.ScrapMetal` + 2 `Base.Twigs` | 5 `Base.CarvedArrow` |

XP awards follow vanilla's ≈10×level convention (`CarveShortBat` = `Carving:70` at level 7,
`CarveBat` = `Carving:90` at level 9).

**Post-review correction:** none of the three recipes set `OnCreate = RecipeCodeOnCreate.minorCondition`.
The plan originally put it on `CarveCrudeBow` and `CarveBow` (vanilla applies it to both bat tiers),
but the final whole-branch review caught that its formula
(`max(ConditionMax * (condPerc/100), ConditionMax/2)`, `RecipeCodeOnCreate.java:1061-1064`) is
dominated by the `ConditionMax/2` floor at low skill: it silently capped a level-1 Crude Carved Bow
at 2/3 condition (~30 shots instead of the designed ~45) and a level-4 Carved Bow at 3-4/5 (~90-120
shots instead of ~150) every single time, not occasionally. Durability is this line's entire
identity, so the designed shot counts (45 / 150 / 400) govern over the vanilla flavour touch —
`minorCondition` was removed from both recipes rather than kept as a divergence.

`MakeMakeshiftQuiver` is unchanged apart from gaining a `Recipes.json` entry.

## Carved Arrow

`Base.CarvedArrow` is `WoodenArrow` renamed: `Type = Normal`, `ItemType = base:normal`,
`DisplayCategory = Ammo`, `Icon = CrossbowBolt`, `Weight = 0.1`, `count = 1`, `MetalValue = 0.2`,
`Tags = base:ammo`, `WorldStaticModel = CarvedArrow`, plus `DisplayName = Carved Arrow` and a
`Tooltip = Tooltip_CarvedArrow` field (`WoodenArrow` had no tooltip; the carved one gets one).

Its `model` block is renamed `CarvedArrow` but keeps `mesh = MakeshiftArrow` and
`texture = MakeshiftArrow`. Those are art identifiers now, exactly the precedent `CLAUDE.md` sets
for `model Crossbow` / `model CrossbowBolt`. No mesh or texture file is renamed or re-exported.

## Data plumbing

**`42/media/registries.lua`** — `AmmoType.register("radarchery:carved_arrow", "Base.CarvedArrow")`
replaces the `wooden_arrow` line. The `hunting_arrow` line is untouched.

**`RadArcheryRegistry.lua`** — four tables:

- `BowArrows`: the `wooden` key becomes `carved`, with
  `ammoType = "radarchery:carved_arrow"`, `item = "Base.CarvedArrow"`,
  `nockedDisplay = "Base.NockedArrowCarved"`. `recoverChance = 20` and the zero damage bonuses
  carry over unchanged.
- `BowArrowPreference` = `{ "hunting", "carved" }` — carved stays the last entry, and therefore the
  fallback, exactly as wooden was.
- `Bows`: drop `MakeshiftBow`, add `CrudeCarvedBow`, `CarvedBow`, `FineCarvedBow`.
- `BowReloadAnim`: same three additions, all `"bownock"`; drop `MakeshiftBow`.
- `BowArcheryScaling`: three rows mirroring the stat table —
  Crude `{ hitChance = 26, hitChancePerLevel = 4, crit = 18, critPerLevel = 6, maxRange = 15.0, rangePerLevel = 1 }`,
  Carved `{ hitChance = 34, hitChancePerLevel = 4, crit = 24, critPerLevel = 6, maxRange = 18.0, rangePerLevel = 1 }`,
  Fine `{ hitChance = 40, hitChancePerLevel = 5, crit = 28, critPerLevel = 8, maxRange = 19.0, rangePerLevel = 1 }`.
  These values are duplicated from the scripts by design (see the comment in the registry); drift is
  silent in-game and is exactly what `archery-skill-audit.py` exists to catch.

**`RadArcheryNockedArrows.txt`** — `NockedArrowWooden` → `NockedArrowCarved` on the `item` block,
on all three of `WeaponSprite` / `StaticModel` / `WorldStaticModel`, and on the `model` block.
`mesh` and `texture` stay `MakeshiftArrow`.

**The `attachment Bip01_Prop2` block stays all zeros.** `CLAUDE.md` is emphatic that alignment for
these two arrows lives in the re-exported `Bob_Rad*_Bow` clips, not in the attachment. Renaming the
item is not a reason to touch it.

**`RadArcheryQuiver.lua`** — the `ALLOWED` table at `:6-9` is a hardcoded whitelist of bare item
types (`WoodenArrow`, `CarbonHuntingArrow`) backing `AcceptItemFunction.RadArchery_Arrows`. Rename
`WoodenArrow` → `CarvedArrow`. Missing this is silent and total: `AcceptItemFunction` returning
false just makes both quivers refuse every carved arrow, with no error anywhere.

**`DiamondEdge320.txt` / `HoytCarbonRX7.txt`** — the `AmmoType` field on line 16 of each becomes
`radarchery:carved_arrow`. Nothing else on either bow changes.

**`RadArcheryLoot.lua`** — delete five `addItem` lines (2 × `MakeshiftBow`, 3 × `WoodenArrow`).
Nothing is added. The comment above the bows block is rewritten, since "Compound bows are rarer
than the Makeshift Bow" no longer refers to anything.

## Translations

All translation files load at game **startup only** — `/reloadlua` does not re-read them, so
testing these needs a full restart.

- `ItemName.json` — remove `ItemName_Base.MakeshiftBow` and `ItemName_Base.WoodenArrow`; add
  `ItemName_Base.CrudeCarvedBow` "Crude Carved Bow", `ItemName_Base.CarvedBow` "Carved Bow",
  `ItemName_Base.FineCarvedBow` "Fine Carved Bow", `ItemName_Base.CarvedArrow` "Carved Arrow".
- `Tooltip.json` — remove `Tooltip_MakeshiftBow`; add `Tooltip_CrudeCarvedBow`,
  `Tooltip_CarvedBow`, `Tooltip_FineCarvedBow`, `Tooltip_CarvedArrow`. Each bow tooltip names its
  tier and says roughly how well it holds up, since durability is the differentiator. Each item
  script carries the matching `Tooltip = Tooltip_<ItemName>` field.
- `Recipes.json` — **new file**, with `HEADER_Recipes_EN_RadArchery` plus `CarveCrudeBow`
  "Carve Crude Bow", `CarveBow` "Carve Bow", `CarveFineBow` "Carve Fine Bow", `CarveArrows`
  "Carve Arrows", and `MakeMakeshiftQuiver` "Make Makeshift Quiver".

The `Recipes.json` file is a genuine bug fix, not incidental: `CraftRecipe.Load` resolves a
recipe's display name through `Translator.getRecipeName` at parse time
(`CraftRecipe.java:363`), and that function returns the raw key on a miss
(`Translator.java:560-571`). With no `Recipes.json`, RadArchery's crafting menu currently reads
`MakeMakeshiftBow` / `MakeWoodenArrows` / `MakeMakeshiftQuiver`.

## Art

Three new meshes at `42/media/models_x/{CrudeCarvedBow,CarvedBow,FineCarvedBow}.fbx` with matching
`42/media/textures/{CrudeCarvedBow,CarvedBow,FineCarvedBow}.png`, exported from Blender with
**Forward = Y Forward, Up = Z Up** (never the FBX defaults), per the workspace export rule. Each
model block needs its own `attachment world`, `attachment muzzle` and `attachment Bip01_Prop1`
offsets, tuned in-game — the `MakeshiftBow` values are a starting point, not a fit.

Those six files are authored by the user and are not part of the implementation work. Until they
exist, all three model blocks point at `mesh = MakeshiftBow` / `texture = MakeshiftBow` and
`MakeshiftBow.fbx` / `.png` stay on disk as art only, so every commit is playable; swapping each
tier to its real mesh is a two-line edit per bow afterwards.

## Audits

- `nocked-arrow-audit.py` — needs **no rename**: it parses `RadArchery.BowArrows` out of the
  registry and hardcodes no arrow names, so it follows the rename automatically. It does gain one
  new check (below).
- `archery-skill-audit.py` — no code change (registry- and glob-driven), but it **must be run**.
  It is the only thing that catches drift between `BowArcheryScaling` and the three new bow
  scripts, and that drift produces no error in-game. Its two docstring mentions of
  `NockedArrowWooden` (`:316`, `:329`) are updated for accuracy only.

**New check in `nocked-arrow-audit.py`:** assert every `RadArchery.BowArrows[*].item` bare type
appears in `RadArcheryQuiver.lua`'s `ALLOWED` table. The quiver whitelist is a hardcoded parallel
list of arrow names with nothing tying it to the registry, and getting it wrong silently makes
quivers reject the arrow. This is the one piece of new tooling in this work, and it exists because
this exact defect was found while planning.

## Risks

1. **Existing saves lose items.** Deleting `MakeshiftBow`, `WoodenArrow` and the
   `radarchery:wooden_arrow` AmmoType means any save holding one drops it on load with an
   unknown-item warning in `console.txt`. Accepted: full replacement was chosen knowing this.
2. **Art is outstanding.** Six files. Mitigated by the interim `mesh = MakeshiftBow` above.
3. **`ConditionMax 3` is untested territory.** No bow in the mod has gone that low. If Crude breaks
   mid-fight rather than mid-day, `ConditionLowerChanceOneIn 15 → 20` is the dial to turn.

## Verification

Offline, no game launch:

```
python tools/archery-skill-audit.py
python tools/nocked-arrow-audit.py
```

In-game, after a **full restart** (scripts and translations do not hot-reload):

1. Spawn all three bows and the carved arrow — names and tooltips read as English, not raw keys.
2. Crafting menu → Carving tab shows all four recipes, with `CarveBow` and `CarveFineBow` greyed
   and labelled with their level requirement below Carving 4 / 9.
3. Recipe names read "Carve Crude Bow" etc., not `CarveCrudeBow`.
4. Each bow renders in hand and in the world, and nocks an arrow in the off-hand.
5. Fire a Crude Carved Bow until it breaks — roughly 45 shots, not 5 and not 500.
6. Arrows recover from zombie hits at the usual rate.
7. Carved arrows can be placed into both the Makeshift and Hunting quiver (guards the
   `RadArcheryQuiver.lua` whitelist rename).
8. `console.txt` clean of script parse errors and Lua errors.
