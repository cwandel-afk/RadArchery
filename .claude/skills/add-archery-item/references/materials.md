# Adding an arrowhead, a shaft, or a bow intermediate

Crafting components: never fired, never nocked, never worn. They are the cheapest items in the mod
to add and the easiest to strand — a component nothing consumes, or one whose recipe the Bowyer
magazine gates hide from every player.

Worked examples: arrowhead **`Base.RadBodkinArrowhead`** (`materials/Tip_Bodkin.txt`), bow
intermediate **`Base.RadCarvedHornLimb`** (`materials/Bow_Part_HornLimb.txt`), shaft
**`Base.RadCarbonArrowShaft`** (`materials/Shaft_Carbon.txt`).

**Every component has a consumer and a producer.** Before writing anything, name both: which recipe
makes it (or which pack carries it, for a loot-only one), and which recipe eats it. A new head
nobody hafts is a dead item; a new arrow with no head is a dead recipe. If the consumer is a new
arrow or bow, read `arrow.md` / `bow.md` as well.

## 1. The item script — `42/media/scripts/materials/<Stem>.txt`

Stems: `Tip_<Identity>`, `Shaft_<Identity>`, `Bow_Part_<Identity>`. Copy the nearest sibling.

- `DisplayCategory = Material`, `Type = Normal`, `ItemType = base:normal`.
- **No `Tags` line.** `radarchery:arrow` means exactly the eleven arrows; a tag on a component offers
  it to every installed mod's recipes (`item-tags.md`).
- `Icon =` always — a missing field destroys the item when dropped. A bow part may borrow a
  vanilla icon (`RadCarvedHornLimb` uses `AntlerFlint`) until art exists.
- A world model is optional: arrowheads ship their own (`WorldStaticModel` + a `model` block with
  an `attachment world`), shafts often borrow one (`Shaft_Fletched` uses `RadCarvedArrow`), and the
  two bow parts ship none. **If you borrow a vanilla model by
  name, open its block first** — one without a `texture =` line renders untextured
  (`models-and-icons.md`).
- A one-line `/* */` header saying what consumes it and which rule page owns it, as the siblings do.

## 2. The producing recipe — `42/media/scripts/crafting/RadArcheryBowRecipes.txt`

`craftRecipe MakeArrowhead<Name>` / `Make<Name>` / `Carve<Name>`, no `Rad`. Read
`arrow-crafting.md` first — every trap there is silent:

- **A forge recipe is gated by `Tags = PrimitiveForge` and nothing else**; the skill line alone
  does not require a forge.
- **Never `mode:destroy` on a drainable input** (glue, blowtorch, tape) — it is priced in uses.
- An input row is `tags[...]` **or** an item list, never both; an id that resolves to nothing is
  kept as a dead string with no error.
- Only a `variable[min:max]` output scales with skill; a plain count is exact.
- **Explicit id lists where a tag is too broad** — `RadCarvedHornLimb` takes
  `Base.Ram_Skull;Base.Bull_Skull;Base.Cow_Skull`, never `tags[base:animalskull]`, because that tag
  includes deer, which grow antler (`mod-inventory.md`).

**`category = Fletching,` puts it in the Bowyer chain**, even when the skill gate is Carving or
Blacksmithing (both shipped bow parts and every arrowhead recipe sit there). Then all four of
`bow.md` §5 apply: the slow gate pair, the `EXPECTED_COUNTS` bump, re-running
`python tools/generate-bowyer-fast-recipes.py`, and the Fast name in magazine 1's
`LearnedRecipes`. Miss the last one and the Fast twin exists but nobody can learn it, while the slow
one vanishes for magazine readers (`bowyer-magazines.md`).

**A loot-only component has no producing recipe.** It arrives in a sealed pack, and a pack is its
own job — the four MFD tip cases and the shaft pack are the pattern (`loot.md`, "The manufactured
tip chain", and its pricing trap that shipped twice).

## 3. The consuming recipe

- **Arrowhead** → a `TipArrow<Name>` hafting recipe, Fletching chain, output an arrow (`arrow.md`
  §8). Usually one head per arrow (`TipArrowStone` → `RadStoneTippedArrow`), but several heads may
  feed one arrow — scrap and welded metal both make `RadMetalArrowhead` → `RadMetalTippedArrow`.
- **Shaft** → the tipping recipes. A pre-fletched shaft (like carbon) skips `FletchShaft`.
- **Bow intermediate** → the bow's `Craft<Name>` recipe (`bow.md` §5), usually as the `Prop2`
  input.

## 4. Handbook — `42/media/lua/shared/RadArcheryHandbookData.lua`

- **Arrowhead**: a `RadArchery.HandbookArrowheads` row —
  `{ item = "Base.<Id>", arrowKey = "<arrow it hafts into>", gateText = "<Skill> <n>[, at a forge]" }`.
  `arrowKey` must be a real `RadArchery.BowArrows` key.
- **Shaft**: a `RadArchery.HandbookShafts` row with a `note`.
- **Bow intermediate**: no handbook table exists today — nothing to add.

## 5. Loot

Components are normally **in no loot list**. `NEVER_LOOTABLE` in `RadArcheryLootAudit.lua` lists
only the ones whose whole point is that they must come from a pack (the two MFD heads) — add a new
one there if that is the design. A component that *should* spawn loose is a `loot.md` design
decision; settle it in the plan.

## 6. Translations (all six languages)

- `ItemName.json`: `"Base.<Id>"`
- `Tooltip.json`: `"Tooltip_<Id>"`
- `Recipes.json`: the producing recipe's name — and, for a Fletching-chain recipe, its `<Name>Fast`
  key in the five non-EN languages by hand (the generator writes EN only)

## 7. Offline checks

```
python tools/generate-bowyer-fast-recipes.py   # re-run until idempotent: a second run changes nothing
python tools/comment-audit.py
luajit tools/loot-audit-offline.lua
python tools/parity-audit.py
```

No audit covers recipes or components — everything else is the sweep in `SKILL.md`.

## 8. Hand back for the game (full restart)

- [ ] the producing recipe appears at its gate, in the Fletching tab — and at a forge only, for a
      forge recipe
- [ ] with Know All Recipes **off** on a fresh character: the slow recipe shows unread, the Fast one
      appears after reading magazine 1 (`bowyer-magazines.md`)
- [ ] the item shows its icon, name and tooltip, and drops to the floor intact
- [ ] the consuming recipe accepts it and produces the arrow or bow

## 9. Documentation — after verification

`mod-inventory.md` (the materials roster and count), `arrow-crafting.md` (the chain), `CLAUDE.md`
if the material count it quotes changes.
