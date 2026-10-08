---
paths:
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/textures/**"
  - "42/media/lua/server/item/RadArcheryLoot.lua"
---

# Bow colour variants -- one item, colour rolled at spawn

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**A bow that comes in several colours is ONE item.** Since 2026-10-06
(`2026-10-06-single-item-compound-colours-plan.md`) `Base.RadCompoundBow` and
`Base.RadHeavyCompoundBow` each carry eight colours as eight `model` blocks in one script, and the
engine picks one per **instance** when the bow spawns. No mod Lua is involved: the colour is an
engine field of the item, and the engine saves it and sends it to other players. **Since
2026-10-07 `Base.RadManufacturedRecurveBow` uses the same pattern with four colours**
(`2026-10-07-manufactured-recurve-single-item-plan.md`): a loot-only bow, one script, four `model`
blocks on one mesh, verified in single player and on a dedicated server with an observer.

## The three lists

Each colour-variant `item` block carries three `;`-separated lists, all in the same colour order:

| Field | Drives | Engine |
|---|---|---|
| `WeaponSpritesByIndex` | the held model, the back-slot model, and therefore the `muzzle` the ballistics ray uses | `HandWeapon.getStaticModel()` returns `weaponSpritesByIndex.get(modelIndex)` (`HandWeapon.java:2257-2263`); the in-hand model is built from it (`ModelManager.java:710-722`), the back slot via `getStaticModelException()` (`AttachedModelNames.java:39`) |
| `WorldStaticModelsByIndex` | the model on the ground | `InventoryItem.getWorldStaticItem()` -> `tryGetWorldStaticModelByIndex` (`InventoryItem.java:4422-4437`, `:4751-4754`) |
| `IconsForTexture` | the inventory icon; values omit the `Item_` prefix | `synchWithVisual()` -> `Texture.trygetTexture("Item_" + icon)` (`InventoryItem.java:2370-2378`) |

**Do not ship `StaticModelsByIndex`.** `HandWeapon.getStaticModel` ignores it, so on a bow it looks
like a lever and does nothing. The back slot honours the index only because bows carry
`Tags = Firearm` alone; `ItemTag.USE_WORLD_STATIC_MODEL` would switch it to the world model.
Vanilla's precedent is `GuitarElectric` (`generated/items/weapon.txt:12569-12611`); no vanilla
firearm uses these fields, but the getters have no firearm branch.

**The roll.** `modelIndex` is a per-instance int, `-1` until set (`InventoryItem.java:294`).
`synchWithVisual()` rolls it as `Rand.Next(getWeaponSpritesByIndex().size())`
(`InventoryItem.java:2353-2357`), and every spawn path ends there — loot, the debug spawner, Lua
`instanceItem`. The roll is over the **sprite list's length only**.

## The colour-index order is FROZEN

**0 Red, 1 Blue, 2 Green, 3 Tan, 4 White, 5 Black, 6 Yellow, 7 Pink** — in all three lists, in both
tiers. `modelIndex` is saved as a bare int (`InventoryItem.java:1851-1854`, `:2173-2175`), so
**reordering any list after release recolours every bow in every save**, and removing an entry
shifts every colour after it. Add colours by appending only.

**`RadManufacturedRecurveBow` has its own frozen order: 0 Camo, 1 Carbon, 2 Purple, 3 Yellow** — in
all three of its lists. The two orders are independent; each item's index means only its own list.

## The lists must be the same length

The engine checks none of them against each other, and the two failures differ:

- **`IconsForTexture` too short -> a throw at item creation.** `getIconsForTexture().get(modelIndex)`
  is an unguarded `ArrayList.get` (`InventoryItem.java:2370-2378`).
- **`WorldStaticModelsByIndex` too short -> silent.** The lookup is bounds-checked and falls back to
  the single `WorldStaticModel`, so the ground shows the first colour and nothing logs
  (`InventoryItem.java:4751-4754`).
- **A list in a different order** is silent too: icon, held and ground colour disagree.

`muzzle-attachment-audit.py` fails on a length mismatch and on a by-index name with no `model`
block, and checks the `muzzle` of **every** `WeaponSpritesByIndex` model. Nothing checks the order.

## The single-value fields stay

`Icon`, `WeaponSprite`, `StaticModel` and `WorldStaticModel` still name the **Red** model (index 0).
They are the `modelIndex == -1` fallback, never reached once `synchWithVisual` has run; the muzzle
audit and the "every bow declares `StaticModel`" invariant read them; and a missing `Icon` field
destroys the item on drop (`mod-inventory.md`). `HandWeapon.load` resets only the single
`weaponSprite` field (`HandWeapon.java:1750`), which is why it must stay a valid model. The
Handbook reads the script's `Icon`, so it shows the Red icon for each tier — by decision. The
Manufactured Recurve's single-value fields name its **Camo** model (`RadManufacturedRecurveBow_Camo`,
`Icon = Bow_ManufacturedRecurve_Camo`), so the Handbook shows Camo.

## Naming

| What | Name |
|---|---|
| item id | `RadCompoundBow`, `RadHeavyCompoundBow`, `RadManufacturedRecurveBow` |
| script | `Bow_Compound.txt`, `Bow_Compound_Heavy.txt` (eight `model` blocks each), `Bow_ManufacturedRecurve.txt` (four) — one bow **item** per file |
| `model` block | `<Id>_<Colour>` — `RadCompoundBow_Tan`, `RadHeavyCompoundBow_Pink`, `RadManufacturedRecurveBow_Carbon` |
| mesh | `Bow_Compound`, `Bow_Compound_Heavy` (one per tier), `Bow_ManufacturedRecurve` |
| world texture | `Bow_Compound[_Heavy]_<Colour>.png`, `Bow_ManufacturedRecurve_<Colour>.png` |
| icon | `Item_Bow_Compound[_Heavy]_<Colour>.png`, `Item_Bow_ManufacturedRecurve_<Colour>.png`; listed in `IconsForTexture` without `Item_` |
| display name | "Compound Bow" / "Heavy Compound Bow" / "Manufactured Recurve Bow" — no colour word, no Lua override |

Model block names are not persisted (a save holds the item type and the int), so renaming one is
free; the item id is not (`mod-inventory.md`).

## Adding a colour

1. Drop the two PNGs: the 256×256 world texture and the 32×32 icon (see below).
2. **Append** one `model` block to the tier's script, copied from an existing colour's block with
   only the name and `texture` changed. **Every block of one script carries identical attachments** —
   `world`, `muzzle`, `Bip01_Prop1`, `rifle_back`, `rifle_back_bag` — so copy, do not re-derive
   (`bow-back-attachment.md`, `muzzle-attachment.md`).
3. **Append** the model name to `WeaponSpritesByIndex` and `WorldStaticModelsByIndex`, and the
   icon stem to `IconsForTexture`.

Nothing else: no registry row, no translation key, no loot change, no fixing block. Every
existing colour's share of the tier drops from 1/n to 1/(n+1).

## Multiplayer

**Verified 2026-10-07 on a dedicated server with an observer:** the observer saw the archer's
held, back-slot and dropped bows in the archer's colours, a container kept two colours of one tier
apart after the other player reopened it, and colours survived a full server restart. Why it
works, from the jar: the server rolls (loot and admin spawns); `EquipPacket` (`:58`, `:75`) and
`GameCharacterAttachedItemPacket` (`:60`) send the item with `saveWithSize`, and the receiver's
`loadItem` creates the item (rolling a local index) and then `load` **overwrites** it from the
stream (`InventoryItem.java:1875`). Container stacking cannot flatten it: `CompressIdenticalItems`
compares serialised bytes (`:72`, `:170`). **Never call `setModelIndex` to test multiplayer** — it
changes the local copy only and manufactures a mismatch that reads as a sync bug.
The Manufactured Recurve repeated the same checks on its own new mesh on 2026-10-07, in the MP twin
with a second player watching, and passed every one of them.

## Loot

One entry per tier at the **whole** tier weight (`TIER_SCALE`: normal 1, heavy 0.5); the colour is
not a loot concern (`loot.md`). Collapsing eight entries of `w/8` into one of `w` keeps the
expected bows per roll identical but raises the chance of **at least one** per roll by a
second-order amount — about +5% relative at weight 12, less elsewhere. Accepted; do not
compensate. The Manufactured Recurve is one entry per list too, at its own share and caps
(`loot.md`); its four colours split that single roll.

Item weights inside a list are fractional `Double`s (`ItemPickerJava.java:398-418`), evaluated by
`getActualSpawnChance` (`:2118`) as an independent percent per roll. An earlier version of this
page claimed an integer floor of 1 citing `:437` and `:764`; those lines govern a room's
`procList` `weightChance`, not an item weight.

## The two PNGs are not the same kind of image

The world texture (256×256) is a **palette atlas**, not a picture of a bow: exactly five flat
colours. The field is the bow's colour, and four 26px chips run down the left edge, 1px apart.
Chip 1 is an accent; chips 2-4 are a grey ramp (RGB 38 / 64 / 89) identical in all sixteen
textures. The accent is **not** a shade of the field, and several colours share one — Blue, Pink
and White use Yellow's field colour, and Yellow uses White's. Each colour's normal and heavy
textures are byte-identical: the meshes differ, the palette does not. The **icon** (32×32) is a
rendered image of the finished bow and cannot be derived from the atlas. Re-tinting another
colour's icon leaves visible fringing of the old colour at 32px. Render the icon; do not recolour
one.

**The Manufactured Recurve's four world textures were painted on 2026-09-14 for the crafted
`Bow_Recurve` mesh**, and were renamed, not repainted, for the new `Bow_ManufacturedRecurve.fbx`
(they had sat unused under `art/unused/` as `RecurveBow_<Colour>.png`). They landed correctly on the
new mesh in all four colours, so its UV layout is compatible with the crafted recurve's. Whether
they are palette atlases like the compounds' was never checked; only that they are 256×256.

## History: why the colours were sixteen items until 2026-10-06

`ModelScript` holds a single `textureName` (`scripting/objects/ModelScript.java:27`) — there is no
texture-choice list — so one colour meant one `model` block, and the mod read that as one `item`
per colour: `RadCompoundBow<Color>` / `RadHeavyCompoundBow<Color>`, sixteen scripts, sixteen
translation keys, eight rows per tier in each of five registry tables, a `COLORS` loop dividing
each loot weight by eight, and 32 compound fixing blocks. The single-`textureName` fact still
holds; the by-index item fields answer it, because they choose **which model block** to draw rather
than which texture. The sixteen ids were deleted, not aliased — free only because Reforged had no
saves (`mod-inventory.md`).
