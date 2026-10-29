---
paths:
  - "42/media/scripts/literature/RadArcheryBowyerMagazines.txt"
  - "42/media/scripts/crafting/RadArcheryFast*.txt"
  - "42/media/scripts/crafting/RadArcheryShortcutRecipes.txt"
  - "42/media/scripts/crafting/RadArcheryFletchingSpecialRecipes.txt"
  - "tools/generate-bowyer-fast-recipes.py"
  - "tools/bowyer-magazine-gate-test.lua"
---

# The American Bowyer magazines

**Shipped 2026-09-16, verified in game the same day in single player and on an MP client with a
second player watching.** Design and the full verification record: the vault's
`2026-09-16-bowyer-magazines-v2-plan.md`.

Three lootable magazines, `Base.RadMagazineBowyerNockFletch` ("The Nock & Fletch"),
`Base.RadMagazineBowyerSkipShaft` ("Skip the Shaft") and, since 2026-10-06,
`Base.RadMagazineBowyerSpecialArrows` ("Crackling Crackshots, by Ada Harding" since 2026-10-29; was "Special Delivery"), using vanilla
`HuntingMag1`/`HuntingMag2`/`HuntingMag3` art.

- **The Nock & Fletch** teaches a **Fast** twin of all 27 Fletching-chain recipes. Each twin has
  the same name plus `Fast`, `time × 0.7`, `NeedToBeLearn = true`, and the same materials, output
  and XP. The display name gets a " (Practiced)" suffix.
- **Skip the Shaft** teaches 4 **Shortcut** recipes that turn wood + fletching material + binder
  into Fletched Arrow Shafts in one action. Each Shortcut also has its own Fast twin, making 8.
- **The player sees exactly one version of each recipe, and the other versions have no row at all
  (not a greyed row).** A reader of both magazines sees only the fastest version of everything,
  Shortcuts included.
- **Crackling Crackshots** teaches the special arrows — so far one recipe, `RigFirecrackerArrow`
  (`firecracker-arrow.md`). Future special arrows go in this magazine.

## `NeedToBeLearn` does not remove a row; only `OnAddToMenu` does

**`NeedToBeLearn = true` only sorts and greys a row.** `BaseCraftingLogic.java:852` sets
`info.isValid` on a row that is already listed. `CraftRecipeSort.validRecipes`
(`CraftRecipeSort.java:29-30`) reorders the list and removes nothing.
`ISRecipeScrollingListBox.lua:121-128` dims the book icon. What `NeedToBeLearn` does do is block
execution (`CraftRecipeManager.java:355`).

**The only thing that removes a row is `OnAddToMenu` returning false**
(`ISRecipeScrollingListBox.lua:344-356`, `ISTiledIconPanel.lua:193-206`, both skipping the add).
**So every one of the 35 new recipes, and every one of the 27 slow originals, carries an explicit
`OnAddToMenu`/`OnTest` pair.** `OnTest` is the enforcement: it runs per candidate input item in
engine Java (`CraftRecipeManager.java:793`), so a hidden recipe cannot be forced (see
`arrow-crafting.md`, *The Fletching tab*).

## Five conditions, ten gates

The five pure conditions live in `RadArcheryRegistry.lua` and take the character's known-recipes
list. Each has **two** bare-global wrappers:

| Condition | Recipes | Visible when |
|---|---|---|
| `bowyerSlowSingleVisible` | 27 slow singles | magazine 1 not known |
| `bowyerFastSingleVisible` | 27 Fast singles | magazine 1 known |
| `bowyerShortcutSlowVisible` | 4 slow Shortcuts | magazine 2 known **and** magazine 1 not known |
| `bowyerShortcutFastVisible` | 4 Fast Shortcuts | both magazines known |
| `bowyerSpecialVisible` | `RigFirecrackerArrow` | magazine 3 known — **independent of magazines 1 and 2** |

Gate names follow `RadArcheryBowyer<SlowSingle|FastSingle|ShortcutSlow|ShortcutFast|Special><Menu|Test>Gate`.
Magazine 3 does not interact with the first two: a magazine-3-only reader behaves as "read
neither" for the first four columns, and a reader of all three as "read both".

- **The two hooks have different call shapes, so one function cannot serve both.**
  - `OnAddToMenu` gets **one table** `{player, recipe, ...}`, through `callLuaBool`
    (`LuaManager.java:4996-4999`).
  - `OnTest` gets **two positional arguments** `(item, character)` and never the recipe
    (`CraftRecipe.java:1010-1032`, called at `:1027`).
  - The `...MenuGate` reads `params.player`; the `...TestGate` reads its second argument.
- **Every gate returns a real boolean.** `OnTestItem` is `aBoolean != null && aBoolean`, so a `nil`
  would hide a recipe that should be visible.
- **A missing character counts as "read nothing".** A nil known-list makes both markers read
  false, which is exactly the pre-magazine state. So a slow recipe stays visible and a Fast one
  hides, and no recipe is ever hidden on both sides. The helper is
  `character and character:getKnownRecipes() or nil`, with **no** check that the method exists:
  a missing method must error, not silently read as "read nothing".
- **Knowledge is read with `getKnownRecipes():contains(name)`, never `isRecipeKnown`.**
  `isRecipeKnown` has same-arity overloads (`Recipe`/`CraftRecipe`/`String`), and its `String` form
  answers `true` for everything under the Know All Recipes cheat (`IsoGameCharacter.java:12294-12303`).
- **`luajit tools/bowyer-magazine-gate-test.lua`** asserts the full truth table: 7 knowledge states
  × 5 columns = 35 cells (20 before magazine 3). It is a unit test, not one of the closed audits.

### A typo in a gate name fails silently, in opposite directions

- **`OnTest =` typo: the recipe becomes ungated.** An unresolved name leaves `functionObject`
  null, the call is skipped, and `OnTestItem` falls through to `return true` (`CraftRecipe.java:1032`).
  This is the dangerous case: an unlearned recipe becomes craftable.
- **`OnAddToMenu =` typo: the recipe disappears.** `rawget` returns null, `pcallBoolean` returns
  null, and `not nil` marks the row as failed.
- Neither case prints anything. **Nothing audits this; check it by hand** after touching any gate
  name. The following must print nothing:
  ```bash
  grep -ohE "(OnAddToMenu|OnTest) = [A-Za-z0-9_]+" 42/media/scripts/crafting/*.txt \
    | sed -E 's/^(OnAddToMenu|OnTest) = //' | sort -u > used.txt
  grep -oE "^function [A-Za-z0-9_]+" 42/media/lua/shared/RadArcheryRegistry.lua \
    | sed 's/^function //' | sort -u > defined.txt
  comm -23 used.txt defined.txt
  ```

## What the magazines teach, and the marker names

- **Magazine 1's `LearnedRecipes` has 32 entries:** the 27 Fast names, the 4
  `ShortcutShaft<Wood>Fast` names, and `RadArcheryBowyerMag1Learned`.
- **Magazine 2's has 5:** the 4 slow `ShortcutShaft<Wood>` names and `RadArcheryBowyerMag2Learned`.
- **Magazine 3's has 2:** `RigFirecrackerArrow` and `RadArcheryBowyerMag3Learned`.
- **All names go on one line with no module prefix**, as in vanilla's `SmithingMag1`.
- **The three `...Learned` names are synthetic markers, not recipes.** The gates test for them
  (`RadArchery.BowyerMag1Marker`/`BowyerMag2Marker`/`BowyerMag3Marker`). `learnRecipe` adds any string to the known
  list (`IsoGameCharacter.java:12317-12319`).
- **Why the Fast Shortcuts are on magazine 1's list:** `NeedToBeLearn` is satisfied by magazine 1,
  and the gate additionally requires magazine 2's marker.
- **The markers produce a harmless load-time message.** The engine's learnability check logs
  `Learnable CraftRecipe RadArcheryBowyerMag1Learned does not exist` (and the Mag2 and Mag3 ones), then its
  own "this may be a false positive" line. It only logs
  (`ScriptManager.java:982`, from `VerifyAllCraftRecipesAreLearnable`, `IsoWorld.java:2425`). **Do not "fix" it by
  turning a marker into a real recipe.**
- **Every marker needs a `Recipes.json` key, or it shows raw in the tooltip.** `Literature.DoTooltip`
  prints "Teaches: %1" for every `LearnedRecipes` entry through `Translator.getRecipeName`, which
  falls back to the raw name (`Literature.java:155-160`, `Translator.java:678-689`). Until
  2026-10-21 the three Bowyer lines read as the raw `RadArcheryBowyerMag{1,2,3}Learned` ids; each
  now has a summary key in all six languages, like the crossbow field guide's marker (`crossbow.md`,
  `translations.md`). The Bowyer keys are not yet seen in game. A new marker gets its key too.
- **A read is permanent and syncs to other players with no code of ours.** `ISReadABook`
  calls `ReadLiterature` (`ISReadABook.lua:344`) and syncs the recipe field
  (`sendSyncPlayerFields(..., 0x00000007)`, `:374`). In MP, player A's menu updated live, and an
  unread player B still saw the slow recipes.

### Testing: turn the Know All Recipes cheat OFF, on a fresh character

**With the debug cheat Know All Recipes on, reading a magazine teaches nothing.**
`learnRecipe` only adds when `!isRecipeKnown(name, true)`, and with the cheat on that is `true` for
every name (`IsoGameCharacter.java:12294-12303`), so nothing is added and nothing is logged. The
menu stays on the slow recipes, because the gates read the real list.

That read still marks the magazine as read (`addReadLiterature`, `ISReadABook.lua:359`), so a retest
needs a **fresh character with the cheat off**. This cost the first in-game test on 2026-09-16:
the known-recipes checks printed `false, false, false, true` and the magazine looked broken.

## Regenerating the Fast recipes

**`python tools/generate-bowyer-fast-recipes.py` is a dev-time generator, not an audit.** The two
`RadArcheryFast*.txt` files and the 27 `<Name>Fast` keys it writes to `Recipes.json` are its output. **Never
hand-edit them.**

1. **`--patch-sources`** gives each of the 27 source recipes its slow gate pair. It adds the
   SlowSingle pair after `category = Fletching,`. This was run once, is idempotent, and prints
   `0 block(s) patched` on a patched tree.
2. **Default mode** rewrites each source recipe into its Fast twin: name, `time`,
   `NeedToBeLearn`, and the slow gate pair swapped for the Fast one. It rebuilds the `Recipes.json`
   Fast keys beside their source keys.
   - Idempotent: a re-run on an unchanged tree reproduces every byte, which is the completeness
     proof.
   - It aborts, naming the recipe, on a missing gate pair, `NeedToBeLearn = false,` line, `time`
     line or EN key, and on a Fletching-chain count other than 6 / 15.

**Re-run default mode after ANY edit to a source recipe** (`RadArcheryFletchingRecipes.txt`,
`RadArcheryBowRecipes.txt`), or the Fast twin silently keeps the old numbers.
- **A new slow Fletching-chain recipe needs:**
  - `--patch-sources` or a hand-added slow pair;
  - the count bumped in the generator's `EXPECTED_COUNTS`;
  - a re-run;
  - its Fast name added to magazine 1's `LearnedRecipes`.
  Otherwise the Fast twin exists but can never be learned, and the slow one vanishes for magazine
  readers.
- **A special-arrow recipe has NO Fast twin.** It has one version, shown only to magazine-3
  readers, so there is no slow/fast pair to resolve. It lives in
  `RadArcheryFletchingSpecialRecipes.txt`, which the generator never reads, so `EXPECTED_COUNTS`
  is untouched. A magazine-1 reader gets no faster Firecracker Arrow — decided 2026-10-06.

## Shortcut pricing, time and XP

- **Wood consumption matches `CarveArrows<Wood>`.** A Plank or Large Branch gives 4 shafts, a Tree
  Branch 3, Scrap Wood 1.
- **Binder consumption matches `FletchShaft`:** 1 use per shaft, with no `mode:destroy`.
- **Fletching material:** one combined row prices all four families against the 3 Fletching each
  shaft needs, rounded **up**.

| Wood | Shafts | Row | Chicken | Turkey | Each card | Each bottle | time (Fast) | xpAward |
|---|---|---|---|---|---|---|---|---|
| Plank / LargeBranch | 4 | `item 6` | 6 | 3 | 4 | 1 | 800 (560) | `Carving:4;Fletching:39` |
| TreeBranch2 | 3 | `item 5` | 5 | 3 | 3 | 1 | 640 (448) | `Carving:3;Fletching:29` |
| UnusableWood | 1 | `item 2` | 2 | 1 | 1 | 1 | 240 (168) | `Carving:1;Fletching:9` |

- **Row amount rule:** the row amount is the dearest alternative, because a `N:` entry can only
  price down (`arrow-crafting.md`).
- **`flags[IsEmpty;ItemCount]`:** bottles need it; it does nothing for the other items.
- **Verified 2026-09-16:** every Shortcut used exactly **1 bottle**, and feather, turkey and card
  each gave the right shaft count.
- **Time** is the chain at chicken-feather prices: carve + 80 per charged feather + 40 per shaft
  (Plank 160 + 480 + 160). Fast is × 0.7.
- **Fletching XP is pegged to the bottle, the worst material**, at `8 XP / 13 Fletching` per vane
  plus `FletchShaft`'s 8 per shaft, rounded **down**: `floor(3S × 8/13 + 8S)` = 39 / 29 / 9. So no
  material earns more XP through a Shortcut than through the three-step chain.
  - Carving XP is the carve recipe's own.
  - Fast Shortcuts keep the same XP.
  - Checked in game against this table.

## Loot

`injectMagazines()` in `RadArcheryLoot.lua` adds all three magazines to every `BOOK_LISTS` list at
`baseWeight × MAGAZINE_SHARE`, under the `"books"` sandbox category, with no tier ladder.

**`MAGAZINE_SHARE = 0.02` since 2026-10-06 (0.03 with two magazines), not the designed 0.5.**
- **Why so low:** the skill books already leave `CampingStoreBooks` near the 25% per-list cap. At
  0.5 the loot audit failed CampingStoreBooks (28.9%) and LibrarySports (27.4%).
- **Probed values:** 0.035 still read 25.0% and failed; 0.03 is the highest uniform value that
  passes.
- **Result:** the best chance per container was 0.72% with two magazines.
- **The third magazine did not raise the total.** A third at 0.03 would have pushed
  `CampingStoreBooks` over the cap, so all three dropped to 0.02: three × 0.02 is the same weight
  as the old two × 0.03. Each magazine is about a third rarer (best chance per container about
  0.48%). A smaller share for the new magazine alone was rejected (`firecracker-arrow.md`).
- **`CampingStoreBooks` now sits at 25.0%, exactly the cap.** Any future weight increase there,
  from books or magazines, fails `loot-audit-offline.lua`. Lower something first, and do not
  special-case one list (`loot.md`).

**The crossbow field guide is NOT one of these magazines and is NOT in `MAGAZINES` /
`BOOK_LISTS`** (2026-10-21). It teaches no recipe, has no gate, and is absent from
`bowyer-magazine-gate-test.lua`. A fourth entry at `MAGAZINE_SHARE` would have pushed
`CampingStoreBooks` past the cap, so it has its own table, `injectCrossbowMagazine()`, keyed to
the crossbow's lists (`loot.md`, `crossbow.md`).

Related: [[arrow-crafting]], [[loot]], [[mod-inventory]], [[firecracker-arrow]], [[crossbow]].
