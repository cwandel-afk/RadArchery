---
paths:
  - "42/media/scripts/**/*.txt"
  - "42/media/registries.lua"
  - "42/media/lua/shared/RadArcheryRegistry.lua"
---

# Item roster

**Nineteen bow items, but only five distinct bows** -- the two compound tiers each ship in eight
colors. Plus **six arrows**.

Three bows are the **carved line** -- Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted
with the vanilla **Carving** skill at levels 1 / 4 / 9 and craft-only, in no loot table. The other
two are the **compound line** -- Compound Bow and Heavy Compound Bow -- loot-only, and the only
lootable bows. Each compound tier exists in Red, Blue, Green, Tan, White, Black, Yellow and Pink
(`CompoundBow<Color>` and `CompoundBowHeavy<Color>`). **The colors are purely cosmetic** -- every
color within a tier is mechanically identical, sharing one mesh and differing only by texture.
When rebalancing a tier, change every one of its eight scripts and eight registry rows together;
the audit fails on any you miss. See `bow-color-variants.md`.

The carved curve trades power for durability: Fine outlasts the mid compound bow (~400 shots vs
~360) while staying under it on damage, range and accuracy.

Data-driven by `RadArchery.Bows` / `RadArchery.BowArrows` / `RadArchery.BowArrowPreference` /
`RadArchery.BowReloadAnim` in `lua/shared/RadArcheryRegistry.lua`. AmmoTypes registered in
`42/media/registries.lua` under the `radarchery:` namespace.

**There is no crossbow and there are no quivers.** Both were removed before/around v1 — see
`memory-project-history.md` before assuming either can be restored by reverting a commit.

## Invariants

- Item IDs stay in `module Base`.
- Every bow declares `AmmoType = radarchery:carved_arrow`; per-arrow binding happens at runtime
  through modData, never `setAmmoType`. See `arrow-nocking.md`.
- Every custom AmmoType needs a parser-only registrar item or firing it crashes the game. See
  `ammo-types.md`.
- **A tag you cannot register is a null on the item, and a tag you can is a promise to every
  recipe the player has installed.** The six arrows carry `radarchery:arrow`, registered in
  `registries.lua`; they carried `base:ammo` until it turned out vanilla's GatherGunpowder eats
  it. See `item-tags.md`.
- **`tools/archery-skill-audit.py` requires each bow's script file to be named `<ItemID>.txt`**
  (it globs `scripts/bows/*.txt` and fails on any stem missing from `RadArchery.Bows`), so never
  put two bow items in one file.
