---
paths:
  - "42/media/scripts/bows/**/*.txt"
  - "42/media/textures/**"
  - "42/media/lua/server/item/RadArcheryLoot.lua"
---

# Compound bow color variants

> **Retired audits.** `archery-skill-audit.py` was removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**Compound bow color variants are separate items, one script file each.** `ModelScript` holds a
single `textureName` (`scripting/objects/ModelScript.java:27`) -- there is no texture-choice
list -- so one color means one `model` block, and one `model` block means one `item`. Colors
within a tier share a mesh and differ only by texture, and are mechanically identical;
**Never put two bow items in one file.** `archery-skill-audit.py` used to enforce this by
requiring each bow's script to be named `<ItemID>.txt`; it was retired on 2026-09-01 and the
filenames stopped matching IDs on 2026-09-23, so **nothing checks this any more** — the rule is
now yours to keep. Bow scripts are named `Bow_<Identity>[_<Variant>].txt`
(`models-and-icons.md`).

Naming: item id `CompoundBow[Heavy]<Color>` (an ID, unchanged by the filename convention);
script file `Bow_Compound[_Heavy]_<Color>.txt`, mesh `Bow_Compound[_Heavy]`, texture
`Bow_Compound[_Heavy]_<Color>`, icon field the same as the texture, display name
"`<Color>` \[Heavy\] Compound Bow". Eight colors ship per tier: Red, Blue, Green, Tan, White,
Black, Yellow, Pink.

**Adding a color:** drop the two PNGs, copy the tier's existing script file and change the item
name, display name, icon and texture, add one row to each of `RadArchery.Bows` / `BowReloadAnim`
/ `BowArcheryScaling`, add ONE translation key (`ItemName_Base.<ItemID>`), and add the color to
`COLORS` in `RadArcheryLoot.lua` and `BOW_COLORS` in `RadArcheryLootAudit.lua` (no loot weight
changes — see below). Copy the tuned attachment offsets from the tier's existing variant; do not
re-derive them.

- **The two PNGs are not the same kind of image, and only one of them is bow art.** The
  world texture (`Bow_Compound[_Heavy]_<Color>.png`, 256×256) is a **palette atlas**, not a
  picture of a bow: exactly five flat colours. The whole field is the colour the bow is named
  for, and four 26px chips run down the left edge, 1px apart. Chip 1 is an accent; chips 2-4
  are a grey ramp (RGB 38 / 64 / 89) identical in all sixteen textures. The accent is **not**
  a shade of the field, and several colours share one outright — Blue, Pink and White all use
  Yellow's field colour, and Yellow uses White's. Each colour's normal and heavy textures are
  byte-identical: the meshes differ between tiers, the palette does not. The **icon**
  (`Item_CompoundBow[_Heavy]_<Color>.png`, 32×32) is a rendered image of the finished bow and
  cannot be derived from the atlas. Re-tinting another colour's icon is possible but is a
  lossy approximation — body-colour pixels blended with the grey riser only fit the source
  colour approximately, and the leftovers read as visible fringing of the old colour at 32px.
  Render the icon; do not recolour one.
- **Tooltips are shared per tier, not per item.** All eight normal colors set
  `Tooltip = Tooltip_CompoundBow` and all eight heavy colors `Tooltip = Tooltip_CompoundBowHeavy`.
  The engine only requires the field to match *some* key in `Tooltip.json` — the key need not be
  named after the item — and the colors are mechanically identical, so per-color tooltips would
  be sixteen copies of two sentences waiting to drift. Do not "fix" this to match the
  `Tooltip_<ItemName>` convention the other items use.
- **Loot weights ARE fractional, and a tier's weight is split evenly across its colors.**
  `RadArcheryLoot.lua` declares one weight per list for the whole normal tier; `addBows`
  multiplies it by the tier scale (normal 1, heavy 0.5) and divides by `#COLORS`. Adding a
  color therefore changes **no number in the loot file** — add it to `COLORS` there and
  to `BOW_COLORS` in `RadArcheryLootAudit.lua`, and every color's share divides by one more
  (Pink, the eighth, took each from 1/7 to 1/8).
  An earlier version of this file claimed weights were integers with a floor of 1, citing
  `ItemPickerJava.java:437` and `:764`, and split the colors across `PawnShopGuns` and
  `GunStoreCases` to work around it. That was wrong on the engine and is fixed. Those two
  lines govern `weightChance` on a room's **`procList`** entry (`Distributions.lua`), which
  picks which *list* a container draws from. An item weight inside a list is parsed at
  `ItemPickerJava.java:398-418` as a `Double` into `ItemPickerItem.chance` (a float), and
  `getActualSpawnChance` (`:2118`) evaluates `chance * 100` against `Rand.Next(10000)` — an
  independent fractional percent per roll, no truncation, no clamp. Vanilla uses
  `Key1, 0.5`, `Katana, 0.1` and `ArmorMag6, 0.001` in these same lists.
