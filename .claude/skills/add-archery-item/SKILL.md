---
name: add-archery-item
description: Use when adding a new bow, arrow, arrowhead, arrow shaft or bow intermediate (stave, limb) to RadArchery — planning one in /new-feature, executing one from a plan, or just "add a X bow/arrow". The completeness checklist of every file, registry table, translation, loot list and test a new item must reach; each miss is silent in game. Not for a compound colour (bow-color-variants.md) or a rebalance of an existing item.
---

# Add an archery item

A new item here fails by being **almost** complete. The craftable-bow ladder touched 43 files and
the tip packs 53, and almost every miss is silent: a bow absent from `RadArchery.BowStrain` tires
nobody, an arrow with no tracer registrar crashes the game on its first shot, an arrow with no
`StaticModel` lodges in a zombie invisibly. This skill is the list. It does not replace the rule
pages — those still load when you touch the files and carry the *why* — it makes sure you touch
all of them.

## Pick the reference

| Adding | Read |
|---|---|
| a bow | `references/bow.md` |
| an arrow (and its Broken twin) | `references/arrow.md` |
| an arrowhead, a shaft, or a bow intermediate (stave, limb) | `references/materials.md` |
| a colour of an existing bow | not this skill — append a `model` block; `bow-color-variants.md` is the recipe |

A new arrow usually brings a new head or shaft with it, and a new craftable bow usually brings an
intermediate. Read both references and build one combined list.

## Decide these first — every reference branches on them

Ask the user in **one round** for whatever the request leaves open. Each answer changes which rows
apply, so guessing one silently drops a block of work.

1. **Item id and display name.** The id is `Rad`-prefixed and lives in `module Base`
   (`Base.RadYewBow`, "Yew Bow"). Recipe names are **not** prefixed (`CraftYewBow`).
2. **Filename stem**, `<Class>_<Identity>[_<Variant>]` — `Bow_Yew`, `Arrow_Obsidian`,
   `Tip_Obsidian`, `Bow_Part_YewStave`. It deliberately does **not** match the id
   (`models-and-icons.md`). Never build a path by concatenating an id.
3. **Source**: craft-only, loot-only, or both. This decides loot, `NEVER_LOOTABLE`, the recipe and
   the handbook's source text.
4. **Skill gate and crafting tab** for a craftable item — Carving or Fletching, and the level.
   A Fletching-tab recipe pulls in the Bowyer magazine gates and the Fast-recipe generator.
5. **Stats** — and which existing item it sits between. Bows and arrows sit on a balance ladder
   (`bow-damage-model.md`) with two *deliberate* ties; ask where it slots rather than inventing
   numbers. The vault's balance sheet is the source; ask for a paste, never trust its CSV export.
6. **Art**: does a mesh, texture and 32×32 icon exist yet? Nothing here can make one. If they do
   not, the art-blocked tasks go **last** and are handed back, never ticked.

## Shared by every item kind

These apply on top of whichever reference you read.

- **Translations — six languages, every one.** `42/media/lua/shared/Translate/{EN,CN,ES,FR,IT,PTBR}/`.
  Write EN first, then add the same keys to the other five (a translated value, or the English
  text if no translation is to hand — a missing key silently shows the English `DisplayName` and is
  invisible to an English tester). Keys: `ItemName.json` → `"Base.<Id>"`; `Tooltip.json` →
  `"Tooltip_<Id>"` (follows the id since 2026-10-02); `Recipes.json` → one per recipe name.
  UTF-8 with **no BOM** (a BOM kills translation loading for the whole game). `translations.md`.
- **`Icon =` on every item a player can hold.** A missing *field* throws on drop and destroys the
  item. The PNG is `42/media/textures/Item_<Stem>.png`, **exactly 32×32** — nothing audits that.
- **Script comments are `/* */` only.** One `//` or an unpaired `/*` silently drops the **whole
  file** at parse time. `python tools/comment-audit.py` catches it.
- **No `Tags` line unless the reference says so.** The tag registry is closed and every tag is a
  promise to every installed mod's recipes (`item-tags.md`). Only real arrows carry
  `radarchery:arrow`.
- **Every model block a player can see needs `texture =`** — a missing one falls back to the mesh
  name, which here never matches (`models-and-icons.md`).
- **Scripts, translations, `sandbox-options.txt` and `registries.lua` parse at startup only.**
  `/reloadlua` does not reach them; in-game checks need a full restart.

## When you think you are done

1. **Sweep for the id.** `grep -rn "<Id>" 42 tools` and hold the hits against the reference's
   checklist — every row should appear. Then grep the **arrow key** (`obsidian`) for an arrow, and
   the **filename stem** for its asset files. A row with no hit is a miss.
2. **Run the audits the reference names**, plus `python tools/comment-audit.py`. Report each one's
   result, pass or fail, with its output.
3. **List what is left for the game.** Everything here is offline-checkable except: the item
   appears and renders (hand, ground, back, lodged in a zombie), the recipe shows at the right gate,
   the attachment fits, and — for an arrow — it fires without crashing. Hand those back as
   un-ticked tasks; the user verifies in game.
4. **Documentation comes after that verification, not before** (`CLAUDE.md`, Conventions): the
   rule-page rows (`mod-inventory.md`, `bow-damage-model.md`, …), the `CLAUDE.md` roster counts
   (8 bow items, 11 arrows, …) and the vault docs. Name them as the final task; do not write them
   against unverified behaviour.
5. **The player-facing counts** ("eight bows", "eleven arrows") are in `mod.info`, `42/mod.info`,
   `workshop.txt` and the handbook's `IGUI_RadArcheryHandbook_Body_*` text in `IG_UI.json` (all six
   languages). Update them with the documentation; grep for the number in words and digits.

## Inside the pipeline

- **`/new-feature`**: Stage 0 asks the six questions above. `sherlock-stacktrace` reads this file
  and the relevant reference, and the plan's file-structure table must cover every applicable row.
  A plain stat-clone of an existing item with art in hand passes the pipeline's skip test — say so
  and work straight from the reference.
- **`/implement-plan`**: `radarchery-implementer` checks its finished work against the reference
  and the sweep above before handing back.
- **MP twin**: a new bow touches model attachments, which is the class of change developed in
  `RadArcheryMPTest` first (`CLAUDE.md`). Run `python tools/parity-audit.py` before starting and
  port the item to the twin before release.
