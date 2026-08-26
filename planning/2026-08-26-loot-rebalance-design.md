# Loot rebalance, arrow packs and arrow crates — design

**Date:** 2026-08-26
**Status:** approved, not yet implemented

Players report that compound bows are effectively unfindable. This raises every RadArchery
spawn weight, and adds two packaged arrow items so an arrow find is a haul rather than a
single shaft.

## Goals

1. Bows appreciably commoner, weighted toward hunting, ranger, gun/pawn retail, sporting and
   camping lists.
2. A new `Base.CarbonArrowPack` (12 arrows) and `Base.CarbonArrowCrate` (5 packs, 60 arrows),
   both lootable, both openable and re-packable.
3. Everything else — quivers, zombie-carried gear — up modestly.

## Decisions, and the one tradeoff that was chosen deliberately

**Arrow distribution follows vanilla's shape: packaging carries the supply, loose arrows thin
out.** Vanilla ships *no* loose rounds in any container — `"Bullets9mm",` appears zero times in
`ProceduralDistributions.lua`; ammo is found only as boxes and cartons. Where both a box and a
carton exist, the weights are **box 30 : carton 1** (`ProceduralDistributions.lua:25918-25947`),
so the 12× bulk container is 30× rarer and delivers *less* total ammo than the boxes do.

**This means loose arrow weights go DOWN (×0.8) while total arrows found goes UP ~2.7×.** That
is a deliberate departure from the opening request ("arrows spawn a bit more frequently") and
was chosen with the tradeoff stated. The ×0.8 (rather than ×0.6) keeps the chance a container
yields *any* arrows at roughly today's level, so the early game before the first pack does not
feel thinner than it does now.

**Weight is not supply.** A pack is 12 arrows, so its weight buys twelve times the ammo a loose
arrow's weight does. This is the trap the design nearly walked into: a pack at "half the arrow
rate" would have multiplied a list's ammo supply by ~9. Every packaging weight below is derived
from a supply target, never from a find-frequency intuition. See the invariant below.

**Art is mod-native.** Icons, model textures and meshes are authored for the mod rather than
borrowed from vanilla. See *Art handoff* for the interim.

## New items

New file `42/media/scripts/ammo/RadArcheryArrowPacks.txt`, `module Base`.

| | `CarbonArrowPack` | `CarbonArrowCrate` |
|---|---|---|
| Contents | 12 `CarbonHuntingArrow` | 5 `CarbonArrowPack` (60 arrows) |
| `Weight` | 0.5 (loose = 0.60) | 2.0 (loose = 3.00) |
| `DisplayCategory` | Ammo | Ammo |
| `Type` / `ItemType` | Normal / `base:normal` | Normal / `base:normal` |
| `Icon` | `CarbonArrowPack` | `CarbonArrowCrate` |
| `WorldStaticModel` | `CarbonArrowPack` | `CarbonArrowCrate` |
| `MetalValue` | 3.6 | 18.0 |
| `DoubleClickRecipe` | `RadArcheryOpenArrowPack` | `RadArcheryOpenArrowCrate` |

Packed is lighter than loose, which is vanilla's convention (50 × `Bullets9mm` = 1.0 loose,
`Bullets9mmBox` = 0.8; 100 × `Nails` = 5.0, `NailsBox` = 2.0) and is what gives re-packing a
point beyond tidiness.

**Neither item carries a `Tags` line, and that is load-bearing.** A tag is a promise to every
recipe in every installed mod (`.claude/rules/item-tags.md`, and the vanilla `GatherGunpowder`
recipe that once ate our arrows). Specifically **no `radarchery:arrow`**, so
`AcceptItemFunction.RadArchery_Quiver` rejects a pack: a quiver holds arrows, not packaging.
Open the pack, then fill the quiver.

## New recipes

New file `42/media/scripts/crafting/RadArcheryPackingRecipes.txt`. All four are
`category = Packing`, `Tags = InHandCraft;CanBeDoneInDark`, no `SkillRequired`, no crafting
station, and no learning requirement — vanilla's `OpenBoxOfBullets50` has none either, so they
are known from the start.

| Recipe | In | Out | `timedAction` | `time` |
|---|---|---|---|---|
| `RadArcheryOpenArrowPack` | 1 pack | 12 arrows | `OpenAmmoBox` | 15 |
| `RadArcheryOpenArrowCrate` | 1 crate | 5 packs | `UnPackBox` | 100 |
| `RadArcheryPackArrows` | 12 arrows | 1 pack | `PackingBox` | 80 |
| `RadArcheryPackArrowCrate` | 5 packs | 1 crate | `PackingBox` | 80 |

No `itemMapper`. Vanilla needs mappers only because one recipe serves eleven calibres; each of
ours has a single input type.

The two packing recipes take `mode:destroy flags[AllowFavorite;InheritFavorite;ItemCount]`.
Arrows and packs are `base:normal`, not drainable, so the `mode:destroy` trap in
`.claude/rules/arrow-crafting.md` (which silently deletes the remaining uses of a drainable)
does not apply. `flags[ItemCount]` is a no-op here but matches vanilla's `PackBeerBottles`.

## Loot weights

All in `42/media/lua/server/item/RadArcheryLoot.lua`. A `BOW_LISTS` entry is the weight for the
**whole normal tier**, halved for heavy and split eight ways by colour, exactly as today — the
numbers are hand-edited rather than scaled by a new multiplier table, so the file keeps its
one-number-per-list contract and the audit remains the source of truth for final weights.

### `BOW_LISTS` — ×2 themed, ×1.5 elsewhere

```
Hunter 12,  HuntingLockers 12
RangerStorageGuns 8,  RangerLockers 6,  RangerDesk 3
PawnShopGuns 6,  PawnShopGunsSpecial 6,  GunStoreGuns 6,  GunStoreRifles 5
ClosetSportsEquipment 6,  CrateSports 4
CampingLockers 4,  CrateCamping 4
SurvivalGear 2.25,  PlankStashGun 2.25,  DrugShackWeapons 1.1
FirearmWeapons 1.9,  FirearmWeapons_Mid 2.25,  FirearmWeapons_Late 3
GarageFirearms 2.25
GarageCarpentry 0.45,  GarageMechanics 0.45,  GarageMetalwork 0.45,  GarageTools 0.45
ShelfGeneric 0.45,  OtherGeneric 0.45,  Locker 0.45,  CrateRandomJunk 0.45
```

`PawnShopGuns` is the ×1.5 exception; see *Crowding* below.

Expected effect: one bow colour peaks at ~3.6% per hunting-locker container, so **any compound
bow goes ~19% → ~35%** in that list.

### `ARROW_LISTS` — ×0.8 throughout

```
Hunter 6.4,  HuntingLockers 6.4
RangerStorageGuns 3.2,  RangerLockers 3.2,  RangerDesk 1.6
GunStoreMagsAmmo 4.8,  GunStoreAmmunition 3.2,  GunStoreAccessories 3.2
GunStoreGuns 1.6,  GunStoreRifles 1.6
PawnShopGuns 3.2,  PawnShopGunsSpecial 2.4
ClosetSportsEquipment 2.4,  CrateSports 1.6
CampingLockers 2.4,  CrateCamping 2.4,  SurvivalGear 2.4
PlankStashGun 1.6,  DrugShackWeapons 0.8
FirearmWeapons 1.2,  FirearmWeapons_Mid 1.2,  FirearmWeapons_Late 1.6
GarageFirearms 1.2
GarageCarpentry 0.4,  GarageMechanics 0.4,  GarageMetalwork 0.4,  GarageTools 0.4
ShelfGeneric 0.4,  OtherGeneric 0.4,  Locker 0.4,  CrateRandomJunk 0.4
```

### `PACK_LISTS` — 0.14 × the list's new arrow weight, same spread

The ratio is **derived, not chosen**: with loose arrows at ×0.8 and the crate at pack/12, 0.14
is the factor that lands total supply at the agreed ~2.7× of today.

```
Hunter 0.9,  HuntingLockers 0.9
RangerStorageGuns 0.45,  RangerLockers 0.45,  RangerDesk 0.22
GunStoreMagsAmmo 0.65,  GunStoreAmmunition 0.45,  GunStoreAccessories 0.45
GunStoreGuns 0.22,  GunStoreRifles 0.22
PawnShopGuns 0.45,  PawnShopGunsSpecial 0.35
ClosetSportsEquipment 0.35,  CrateSports 0.22
CampingLockers 0.35,  CrateCamping 0.35,  SurvivalGear 0.35
PlankStashGun 0.22,  DrugShackWeapons 0.11
FirearmWeapons 0.17,  FirearmWeapons_Mid 0.17,  FirearmWeapons_Late 0.22
GarageFirearms 0.17
GarageCarpentry 0.06,  GarageMechanics 0.06,  GarageMetalwork 0.06,  GarageTools 0.06
ShelfGeneric 0.06,  OtherGeneric 0.06,  Locker 0.06,  CrateRandomJunk 0.06
```

### `CRATE_LISTS` — pack/12, retail and storage only

Mirrors vanilla's 30:1 box-to-carton ratio. **Absent from the garage lists, the generic
household lists, `PawnShopGuns` and every zombie outfit** — a crate is shipping stock, not
something on a bedroom shelf or in a corpse's pockets.

```
Hunter 0.08,  HuntingLockers 0.08
RangerStorageGuns 0.04,  RangerLockers 0.04
GunStoreMagsAmmo 0.05,  GunStoreAmmunition 0.04,  GunStoreAccessories 0.04
GunStoreGuns 0.02,  GunStoreRifles 0.02
PawnShopGunsSpecial 0.03
ClosetSportsEquipment 0.03,  CrateSports 0.02
CampingLockers 0.03,  CrateCamping 0.03,  SurvivalGear 0.03
```

### `QUIVER_LISTS` — ×1.3

```
Hunter 6.5,  HuntingLockers 6.5
RangerStorageGuns 3.9,  RangerLockers 3.9
ClosetSportsEquipment 3.9,  CrateSports 2.6
PawnShopGuns 2.6,  GunStoreAccessories 2.6
CampingLockers 1.95,  CrateCamping 1.95,  SurvivalGear 1.95
```

### Zombie outfits — bows ×1.5, arrows ×1.3, no packaging

```
OUTFIT_BOWS    Hunter 2.25, Ghillie 1.5, Ranger 1.1, Camper 0.75, Backpacker 0.6,
               every Survivalist* 0.75, Redneck 0.45, Farmer 0.45
OUTFIT_ARROWS  Hunter 10.4, Ghillie 6.5, Ranger 5.2, Camper 2.6, Backpacker 1.95,
               every Survivalist* 2.6, Redneck 1.3, Farmer 1.3
```

A corpse yields a trickle, not a carton. Neither packaging item reaches an outfit list.

## Crowding, and why `PawnShopGuns` is capped

`tools/loot-audit-offline.lua:179-181` sets `passed = false` when a list shared with RadGunMod
exceeds **25% combined mod content** — a hard failure, not a warning. `PawnShopGuns` is the only
list that binds: vanilla 165.0 with RadGunMod already holding 36.2 caps RadArchery's total there
at **18.8**.

At the weights above it lands at 9 (bows) + 3.2 (arrows) + 2.6 (quiver) + 0.45 (pack) =
**15.25**, i.e. 23.8% combined. Giving pawn shops the full ×2 bow bump computes to 24.6% — it
passes today and breaks the first time RadGunMod changes anything in that list, so it is not
taken. The alternative, trimming a RadGunMod weight in the sibling repo, was left open and not
chosen.

## New invariant: arrow-equivalent supply

`42/media/lua/server/item/RadArcheryLootAudit.lua` gains a per-list **arrow-equivalent supply**
report and a hard check:

```
supply(list) = arrowWeight + 12 × packWeight + 60 × crateWeight
FAIL if supply(list) > 5 × arrowWeight(list)
FAIL if a list has packaging weight but no loose arrow weight
```

At the weights above the worst ratio is **3.5**, on the five lists whose arrow weight is 2.4
(`ClosetSportsEquipment`, `CampingLockers`, `CrateCamping`, `SurvivalGear`,
`PawnShopGunsSpecial`); `HuntingLockers` is 3.44 and the garage and household lists are 2.8. A
ceiling of 5 therefore leaves real margin without being vacuous. This exists because payload-multiplied supply is invisible from a weights table — the
exact "silent no-op that reports success" failure class this codebase is designed against, and
nothing currently catches it. It ships with a negative test alongside the existing ten: inflate
a pack weight and confirm the check fires.

## Art handoff

Author-supplied, following the arrow's existing three-file split:

| | icon, exactly 32×32 | model texture | mesh |
|---|---|---|---|
| Pack | `textures/Item_CarbonArrowPack.png` | `textures/CarbonArrowPack.png` | `models_x/CarbonArrowPack.fbx` |
| Crate | `textures/Item_CarbonArrowCrate.png` | `textures/CarbonArrowCrate.png` | `models_x/CarbonArrowCrate.fbx` |

Both get a `model` block at `scale = 0.01` with an `attachment world` offset/rotate pass, as
`LeatherQuiver` needed. The 32×32 rule is enforced by `tools/icon-audit.py`; a larger icon is
the giant-hotbar-icon bug from v1.0.

**Sequencing, so the art is not a blocker:** items, recipes and loot land first with
`WorldStaticModel` pointed at vanilla `Parcel_Small` / `Parcel_Ammo_Medium` (both are declared
`model` blocks in the shipped install) and a temporary 32×32 PNG at the final icon paths, which
keeps the mod playable and `icon-audit.py` green. When the authored files land, the two `model`
blocks are added and `WorldStaticModel` is flipped to them; the icons are already at the right
paths, so no script edit is needed for those.

## Translations

Six new keys, in EN and in CN, IT and PTBR or `tools/translation-audit.py` fails:

- `ItemName.json` — `Base.CarbonArrowPack`, `Base.CarbonArrowCrate`
- `Recipes.json` — `RadArcheryOpenArrowPack`, `RadArcheryOpenArrowCrate`, `RadArcheryPackArrows`,
  `RadArcheryPackArrowCrate`

## Verification

- `luajit tools/loot-audit-offline.lua` — the arbiter for every number here, including the new
  supply check and the combined-with-RadGunMod ceiling. **Never verify loot by looting**; a
  misspelled list name makes `addItem` return silently and the item spawns nowhere.
- `python tools/icon-audit.py` — both icons exist and are 32×32.
- `python tools/recipe-consumption-audit.py` — the four recipes' item ids resolve.
- `python tools/item-tag-audit.py` — unchanged, re-run to confirm the untagged items introduce
  no recipe interaction.
- `python tools/translation-audit.py` — the six keys in all four languages.
- `python tools/parity-audit.py` — **will fail until the change is ported to
  `RadArcheryMPTest`**; new files count as drift. Loot injection carries no bow, model or
  animation surface, so no live MP session is required, only the port.
- Regenerate the player-facing `docs/loot-table.csv` and `docs/loot-table-discord.md`, which
  quote per-container percentages that this change invalidates wholesale.
- Update `.claude/rules/loot.md` with the payload/supply rule and the vanilla 30:1 precedent.

## Out of scope

- No sandbox option for loot rarity — vanilla's own Loot Rarity setting already scales all of
  this.
- No change to arrow recovery, crafting, or the carved arrow line.
- Craft-only items stay craft-only: the three carved bows and five carved-line arrows appear in
  no list, and `RadArcheryLootAudit.lua` still fails if one ever does.
