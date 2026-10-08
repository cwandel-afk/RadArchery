# Adding a bow

Worked example throughout: **`Base.RadHornBow`**, stem `Bow_Horn`. Copy the nearest existing bow
rather than writing from scratch — its comments and attachment values are the starting point.

`grep -rn RadHornBow 42 tools` shows every surface a shipped bow reaches; yours should match it row
for row.

## 1. The item script — `42/media/scripts/bows/Bow_<Stem>.txt`

**One bow *item* per file.** Nothing enforces it any more, and two bows in one file is how
colour-variant tooling broke before (`bow-color-variants.md`). A file may hold several `model`
blocks for that one item — see "A bow with colour variants" below.

Copy these **exactly** from the nearest bow — each one is load-bearing, and wrong values fail
silently:

| field | value | why |
|---|---|---|
| `AmmoType` | `radarchery:carved_arrow` | every bow; the real arrow binds at runtime through modData (`arrow-nocking.md`) |
| `MaxAmmo` / `ClipSize` | `1` | one nocked arrow |
| `StrainModifier` | `0` | hands strain to Lua; anything else re-enables the engine's Aiming-scaled strain (`muscle-strain.md`) |
| `MaxHitCount` | `1` | engine default is 1000 — one arrow hits every zombie in the cone (`mod-inventory.md`) |
| `JamGunChance` | `0` | jamming arms a trap (`arrow-nocking.md`) |
| `AttachmentType` | `Rifle` | the back slot (`bow-back-attachment.md`) |
| `WeaponReloadType` | `handgun` | `BowReloadAnim` swaps in the nock clip at runtime |
| `RequiresEquippedBothHands`, `TwoHandWeapon`, `IsAimedFirearm`, `Ranged` | `TRUE` | |
| `Tags` | `Firearm` | the only tag a bow carries |
| `WeaponSprite`, `StaticModel`, `WorldStaticModel` | `<Id>` | the model block name |
| `Tooltip` | `Tooltip_<Id>` | |
| `Icon` | `<Stem>` | resolves `textures/Item_<Stem>.png` |

### A bow with colour variants

**Colours are one item, never one item per colour** (2026-10-06; `RadCompoundBow` is the worked
example). The script carries one `model` block per colour, named `<Id>_<Colour>`, and three
equal-length lists in one frozen order — `WeaponSpritesByIndex`, `WorldStaticModelsByIndex`,
`IconsForTexture` — with `WeaponSprite` / `StaticModel` / `WorldStaticModel` / `Icon` naming index
0. The engine rolls the colour per instance at spawn and saves it. Everything else in this list is
**one** row per table, one translation key, one loot entry, one fixing family — the colours add
nothing. Every colour block carries identical attachments, including `muzzle`, which the muzzle
audit checks on each. Read `bow-color-variants.md` before writing the lists: a short
`IconsForTexture` throws at item creation, a short world list silently shows the first colour, and
the order can never change once saves exist.

**The second worked example is `Base.RadManufacturedRecurveBow`** (2026-10-07,
`Bow_ManufacturedRecurve.txt`): a bow that was colour-variant from its first commit, with four
colours (0 Camo, 1 Carbon, 2 Purple, 3 Yellow) on one new mesh. Copy it rather than a compound when
the new bow has **no let-off** (it is a stem in `StrainBowFamilyStems` but not a key of
`StrainLetOffFamilies`), its own loot share (`loot.md`), and a single self-repair block
(`bow-repair.md`). Its attachment values were copied from the nearest-shaped bow, `RadRecurveBow`,
and needed no tuning on the new mesh — but that was observed in game, not assumed.
| `ClickSound` | `BowDryFire` | |

Then the stats the user agreed on: `MinDamage`/`MaxDamage` (**x100 scale** — sheet 70/100 is
`0.70`/`1.00`, `bow-damage-model.md`), `MaxRange`, `HitChance`, `CriticalChance`, `ConditionMax`,
`ConditionLowerChanceOneIn`, `Weight`. `CritDmgMultiplier` is dead (overwritten per shot by the
arrow) — keep the line, do not tune it.

## 2. The model block — same file, `model <Id>`

- `mesh = <Stem>`, `texture = <Stem>`, `scale = 0.01`.
- **`attachment muzzle` is `offset = 0.0005 -0.0000 -0.0008`, `rotate = 180.0000 0.0000 0.0000`
  on every bow, never per-mesh.** A wrong value culls hits before damage (`muzzle-attachment.md`).
  Never set it in the in-game attachment editor.
- `world`, `Bip01_Prop1`, `rifle_back`, `rifle_back_bag`: copy from the nearest bow and label them
  `STARTING VALUES -- re-tune in-game` (see `Bow_Horn.txt`). The user tunes them in the attachment
  editor, which **rewrites the whole file and strips its comments** — diff afterwards and restore
  them (`models-and-icons.md`).

## 3. Assets — art-blocked, order these tasks last

- `42/media/models_x/<Stem>.fbx`
- `42/media/textures/<Stem>.png` (world texture)
- `42/media/textures/Item_<Stem>.png` — **32×32**

## 4. Registry — `42/media/lua/shared/RadArcheryRegistry.lua`

Every table is keyed by the **item id**. A bow missing from any one of them misbehaves silently.

| table | value | missing it means |
|---|---|---|
| `RadArchery.Bows` | `true` | not a bow to any handler — no nock, no recovery, no XP |
| `RadArchery.BowReloadAnim` | `"bownock"` | vanilla handgun reload animation |
| `RadArchery.BowNockMs` | ms; sits between its neighbours on the ladder (`reload-speed.md`) | falls back to vanilla timing |
| `RadArchery.BowArcheryScaling` | `{ hitChance, hitChancePerLevel, crit, maxRange }` — **must equal the script's** `HitChance` / `CriticalChance` / `MaxRange` | Archery scaling reads wrong base numbers; nothing checks the drift (`archery-skill-aiming.md`) |
| `RadArchery.BowStrain` | base per shot, keyed to **draw weight** | the bow tires nobody (`muscle-strain.md`) |
| `RadArchery.StrainBowFamilyStems` | the bow's stem string, inserted **longest-first**; check no stem prefixes another | falls out of its strain family |

`RadArchery.StrainLetOffFamilies` is **only** for compound-style bows with a let-off. A crafted bow
is deliberately absent — adding one there made Horn strictly better than the loot compound
(`bow-damage-model.md`).

## 5. Recipe — craft-only or both

In `42/media/scripts/crafting/RadArcheryBowRecipes.txt`, `craftRecipe Craft<Name>` (no `Rad`).
Copy the nearest bow's recipe. **Read `arrow-crafting.md`'s grammar traps** — `mode:destroy` on a
drainable, an id that resolves to nothing, mixing `tags[]` and an item list are all silent.

**If `category = Fletching,`** the recipe is in the Bowyer chain, and four more things follow
(`bowyer-magazines.md`):

- [ ] the slow gate pair: `OnAddToMenu = RadArcheryBowyerSlowSingleMenuGate,` and
      `OnTest = RadArcheryBowyerSlowSingleTestGate,` right after the category line;
- [ ] bump `RadArcheryBowRecipes.txt` in `EXPECTED_COUNTS` in `tools/generate-bowyer-fast-recipes.py`;
- [ ] run `python tools/generate-bowyer-fast-recipes.py` — it writes the `<Name>Fast` twin into
      `RadArcheryFastBowRecipes.txt` and the Fast `Recipes.json` keys. Never hand-edit those;
- [ ] add `<Name>Fast` to magazine 1's `LearnedRecipes` in
      `42/media/scripts/literature/RadArcheryBowyerMagazines.txt`;
- [ ] **the generator writes the Fast key to `EN/Recipes.json` only** — add `"<Name>Fast"` to the
      other five languages by hand, beside the slow key.

A `category = Carving,` recipe has none of that.

## 6. Repair — `42/media/scripts/fixing/RadArcheryFixing.txt`

Pick the family with the user (`bow-repair.md`): compound bows repair only from another compound;
the carved line from wood and cordage; each crafted bow gets **its own family of three blocks**
built from its own materials. **One fixer per block** — merging them drops every fixer after the
first onto the engine's 10% rung, silently. Never add `base:repairwithtape` /
`base:repairwithglue` tags.

## 7. Loot — `42/media/lua/server/item/RadArcheryLoot.lua` / `RadArcheryLootAudit.lua`

- **Craft-only**: add the id to `NEVER_LOOTABLE` in `RadArcheryLootAudit.lua`.
- **Lootable**: a design decision, not a row — which lists, what weight, and the combined weight
  with RadGunMod. Read `loot.md` and settle it in the plan. Run
  `luajit tools/loot-audit-offline.lua` and `luajit tools/loot-sandbox-scaling-test.lua`.

## 8. Handbook — `42/media/lua/client/RadArcheryHandbookPagesRoster.lua`

- `BOW_ORDER`: insert at its place on the ladder (a fixed order, never sorted — there are
  deliberate ties).
- `BOW_SOURCE`: `"Crafted: <Skill> <level>"` for a craftable bow. **A bow absent from this table
  reads as loot-only.**

## 9. Translations (all six languages)

- `ItemName.json`: `"Base.<Id>"`
- `Tooltip.json`: `"Tooltip_<Id>"`
- `Recipes.json`: `"Craft<Name>"`, and in the five non-EN languages `"Craft<Name>Fast"` too (the
  generator writes EN's)

## 10. Offline tests

- `tools/bow-balance-test.lua`: add `<Id> = "<Stem>.txt"` to the `BOW_FILE` map (it reads stats
  out of the script, so it needs the filename), and — for a crafted bow — to `bowOrder` at its rung.
  If the bow is a deliberate tie with another, assert the tie the way Horn/Compound is.
- `tools/handbook-tier-test.lua`: bump the hard-coded `RadArchery.Bows has 8 entries` count (one per bow item; colours do not
  count).

Run, and report each result:

```
luajit tools/handbook-tier-test.lua
python tools/muzzle-attachment-audit.py
python tools/bow-reload-audit.py
luajit tools/bow-reload-test.lua
luajit tools/bow-balance-test.lua
python tools/reload-timing-audit.py
luajit tools/loot-audit-offline.lua
python tools/comment-audit.py
python tools/parity-audit.py
```

## 11. Hand back for the game (full restart)

- [ ] spawns, shows its icon, name and tooltip in every language you can switch to
- [ ] equips, nocks (nock animation, not the handgun one), fires, and **hits register**
- [ ] sits right in the hands, on the ground, on the back with and without a backpack
- [ ] the recipe appears at the gate, in the right tab; for a Fletching recipe, test with Know All
      Recipes **off** on a fresh character (`bowyer-magazines.md`)
- [ ] repair menu shows its fixers
- [ ] holding aim reaches the Pain moodle at roughly the expected time
- [ ] the handbook lists it in the right place with the right source

## 12. Documentation — after verification

`mod-inventory.md` (roster, counts), `bow-damage-model.md` (ladder table), `muscle-strain.md`
(strain table), `bow-repair.md` (families), `CLAUDE.md` (bow counts), the vault release notes.
