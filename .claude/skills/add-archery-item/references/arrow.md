# Adding an arrow

**An arrow is four items, not one**: the arrow, its Broken twin, a tracer registrar and (usually) an
off-hand nocked display item. Plus one registry row that ties them together.

Worked example throughout: **`Base.RadBodkinArrow`**, arrow key `bodkin`, AmmoType
`radarchery:bodkin_arrow`, stem `Arrow_Bodkin`. Run `grep -rn -i bodkin 42 tools` to see every
surface a shipped arrow reaches; yours should match it row for row.

Name the four strings once, up front, and reuse them exactly:

| string | example | used by |
|---|---|---|
| item id | `RadObsidianArrow` | scripts, registry `item`, translations |
| arrow key | `obsidian` (camelCase) | `RadArchery.BowArrows` row key, every key list below |
| AmmoType | `radarchery:obsidian_arrow` | registry `ammoType`, `registries.lua`, the tracer registrar |
| sandbox key | `ObsidianArrowRecovery` | registry `sandboxKey`, `sandbox-options.txt`, `Sandbox.json` |

## 1. The arrow — `42/media/scripts/ammo/Arrow_<Stem>.txt`

Copy `Arrow_Bodkin.txt`. Required:

- `DisplayCategory = Ammo`, `Type = Normal`, `ItemType = base:normal`, `Weight = 0.05`, `count = 1`.
- **`StaticModel` AND `WorldStaticModel`, both `= <Id>`.** `WorldStaticModel` alone makes the arrow
  **invisible when lodged in a zombie** while looking fine on the ground (`arrow-recovery.md`).
- **`Tags = radarchery:arrow`** — the only tag. Never `base:ammo`: vanilla's GatherGunpowder eats
  anything carrying it (`item-tags.md`).
- `MetalValue = 0.2` **only** if the head is forged metal (`mod-inventory.md`).
- `Icon = <Stem>`, `Tooltip = Tooltip_<Id>`.

The model block (`model <Id>`) needs `mesh`, `texture`, `scale = 0.01` and four attachments —
`world`, `belt_right`, `belt_left`, `wrench_right`. The three hip anchors decide how the arrow sits
lodged in a zombie. Copy them from `Arrow_Bodkin.txt` (the shipped arrows do, with the comment
`Hip angles authored on the Bodkin`); re-author in the in-game attachment viewer only if the mesh
differs in length or origin — never compute them (`arrow-recovery.md`).

## 2. The Broken twin — `42/media/scripts/ammo/Arrow_<Stem>_Broken.txt`

Copy `Arrow_Bodkin_Broken.txt`. Item `RadBroken<Name>Arrow`:

- **no `Tags` line** — nothing may nock or quiver it;
- **no model block of its own** — `StaticModel` and `WorldStaticModel` point at the **whole
  arrow's** model;
- `Tooltip = Tooltip_RadBrokenArrow` (shared by all ten), `Icon = <Stem>_Broken`.

Repair needs nothing more: the Arrow Repair Modal finds it through the registry row's `broken`
field (`RadArchery.BrokenToArrowKey`).

## 3. The tracer registrar — `42/media/scripts/ammo/RadArcheryTracerRegistrars.txt`

**Skip this and the game crashes on the first shot** (`ammo-types.md`). Add `item RadTracer<Name>`
copied from `RadTracerBodkin`: `Type = Normal`, `DisplayCategory = Ammo`, `Weight = 0.0`,
`AmmoType = <ammoType>`. **Never** tag it `fake_weapon` — that is the exact skip condition.

## 4. Register the AmmoType — `42/media/registries.lua`

`AmmoType.register("<ammoType>", "Base.<Id>")`. Unguarded, never wrapped in `if AmmoType then`.

## 5. The nocked display item — `42/media/scripts/ammo/RadArcheryNockedArrows.txt`

Shown in the off hand while nocked, and **visible to other players**. Either reuse an existing
`RadNockedArrow*` whose mesh matches (chosen by **shaft material**, not arrow family —
`mod-inventory.md`), or add `RadNockedArrow<Name>` copied from `RadNockedArrowBodkin`:
`Type = Weapon` **with** `WeaponSprite` (a weapon without one NPEs), no `Tags`, `Icon` set.
Read `nocked-arrow-display.md` before tuning its attachments — alignment lives in the clips, and
the zeros are deliberate.

## 6. The registry row — `42/media/lua/shared/RadArcheryRegistry.lua`

Add to `RadArchery.BowArrows`, keyed by the arrow key:

```lua
obsidian = { ammoType = "radarchery:obsidian_arrow", item = "Base.RadObsidianArrow",
             recoverChance = 60, sandboxKey = "ObsidianArrowRecovery",
             damageMulti = 1.6, critMulti = 2.4, rangeMulti = 1.0, hitBonus = 3,
             nockedDisplay = "Base.RadNockedArrowObsidian",
             broken = "Base.RadBrokenObsidianArrow" },
```

- **`critMulti` must be >= 2.0** — the engine floors it and silently ignores anything lower.
- `damageMulti` **multiplies** the bow's roll. Place it on the ladder in `bow-damage-model.md`, and
  keep the two deliberate ties (`stoneTipped` = `boneTipped`, `broadhead` = `pinpointCarbon`).
- `recoverChance` must equal the sandbox option's `default` (step 7).
- `nockedDisplay` and `broken` typos fail silently.

Then insert the key into **`RadArchery.BowArrowPreference`** — the auto-pick order, strongest first.
**`carved` is the last *plain* arrow**: a plain arrow goes before it, and a special (`detonates`)
arrow goes after it, so a bare tap of R never auto-picks one over a plain arrow
(`firecracker-arrow.md`). An arrow missing from the list is never offered by the radial at all.

`ArrowByItemKey` and `BrokenToArrowKey` are built from the table — nothing to add.

## 7. Recovery sandbox option — `42/media/sandbox-options.txt`

```
option RadArchery.<sandboxKey>
{
    type    = integer,
    min     = 0,
    max     = 100,
    default = <recoverChance>,
    page    = RadArchery,
}
```

Plus `Sandbox_<sandboxKey>` and `Sandbox_<sandboxKey>_tooltip` in `Sandbox.json`, all six
languages. Copy the Bodkin tooltip's wording.

## 8. The recipe

An arrow is made by hafting a head onto a shaft — `craftRecipe TipArrow<Name>` in
`RadArcheryBowRecipes.txt`, copied from `TipArrowBodkin`. The head and shaft are their own items:
**read `materials.md` too**. `category = Fletching,` puts it in the Bowyer chain — the four-step
gate-pair / generator / magazine list in `bow.md` §5 applies to every such recipe. Read
`arrow-crafting.md`'s grammar traps first.

A loot-only arrow has no recipe; say so in the plan.

## 9. Loot — `42/media/lua/server/item/`

**Always**, whatever the arrow's source, add to `NEVER_LOOTABLE` in `RadArcheryLootAudit.lua`:
the nocked display item (if new) and the tracer registrar. They must never reach an inventory.

- **Craft-only arrow**: add the arrow id to `NEVER_LOOTABLE` too.
- **Lootable arrow**: a design decision — `ARROW_LISTS` / `VEHICLE_ARROWS` / `OUTFIT_ARROWS` in
  `RadArcheryLoot.lua`, plus its payload in `ARROW_PAYLOAD` for the supply ceiling. "Weight is not
  supply" — read `loot.md`, especially the pricing trap that shipped twice.

## 10. Handbook — `42/media/lua/client/RadArcheryHandbookPagesRoster.lua`

Add the arrow key to `ARROW_ORDER` at its place on the ladder. Its head gets a
`RadArchery.HandbookArrowheads` row (`materials.md`).

## 11. Translations (all six languages)

- `ItemName.json`: `"Base.<Id>"`, `"Base.RadBroken<Name>Arrow"`. (Nocked display items and tracer
  registrars carry **no** key — they never reach an inventory.)
- `Tooltip.json`: `"Tooltip_<Id>"`
- `Sandbox.json`: the two keys in step 7
- `Recipes.json`: `"TipArrow<Name>"`, and in the five non-EN languages `"TipArrow<Name>Fast"`
  too — the generator writes the Fast key to EN only

## 12. Offline tests

- `tools/recover-chance-test.lua`: add the key to `ORDER`.
- `tools/bow-balance-test.lua`: add it to the arrow tier `order` list if it belongs on the rising
  ladder; if it is a deliberate tie, assert the tie instead (see the `stoneTipped`/`boneTipped`
  block).
- `tools/handbook-tier-test.lua`: bump the hard-coded `RadArchery.BowArrows has 10 entries` count.

Run, and report each result:

```
luajit tools/handbook-tier-test.lua
python tools/tracer-config-audit.py
python tools/arrow-selection-audit.py
luajit tools/loaded-arrow-test.lua
luajit tools/recover-chance-test.lua
luajit tools/arrow-recovery-test.lua
luajit tools/bow-balance-test.lua
luajit tools/loot-audit-offline.lua
python tools/comment-audit.py
python tools/parity-audit.py
```

## 13. Hand back for the game (full restart)

- [ ] spawns with icon, name, tooltip; the Broken twin too
- [ ] nocks from the arrow picker; the off-hand display arrow shows
- [ ] **fires without crashing** (the tracer registrar), and hits register
- [ ] a hit lodges it **visibly** in the zombie; a lost roll lodges the Broken twin; both loot off
      the corpse
- [ ] the Broken twin repairs through the right-click Arrow Repair window
- [ ] goes into the Leather Quiver; the sandbox option shows on the RadArchery page
- [ ] the tipping recipe appears at its gate (Know All Recipes **off**, fresh character)
- [ ] the handbook lists it with live stats

## 14. Documentation — after verification

`mod-inventory.md` (roster, counts, `BowArrows` notes), `bow-damage-model.md` (arrow table),
`arrow-recovery.md` / `arrow-crafting.md` where the arrow adds a rule, `loot.md` if lootable,
`CLAUDE.md` (arrow counts), the vault release notes.
