---
paths:
  - "42/media/scripts/crafting/**/*.txt"
  - "42/media/lua/shared/Translate/**/Recipes.json"
---

# Arrow and bow crafting

> **Retired audits.** `recipe-consumption-audit.py`, `bulk-recipe-audit.py` were removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you. `bulk-recipe-audit.py`'s seven checks were migrated into *Bulk batches* below rather than lost, so that section, not the tool, is now the record of what the bulk file must satisfy.

**Arrow crafting is an upgrade chain, rebuilt 2026-08-11** in response to near-unanimous v1.0
feedback that twigs are not a plausible arrow shaft. **Twigs are no longer an arrow source at
all — do not add them back.** Design: the vault's `2026-08-11-arrow-crafting-design.md`.

```
Plank/LargeBranch -> 4 \
TreeBranch2       -> 3  >- CarvedArrow -+feather/card-> FineCarvedArrow
UnusableWood      -> 1 /

SharpedStone      -[FlintKnapping]->  StoneArrowhead     (x2) \
SharpBoneFragment -[Carving]------->  BoneArrowhead      (x2)  >-+head+cordage/glue-> Stone/Bone/TippedCarved
Scrap/can         -[cut, no gate]-->  MetalArrowhead     (x2)  |
SmallSheetMetal   -[MetalWelding]-->  MetalArrowhead    (x10) /

IronPiece/SteelPiece -[Blacksmith:2 @forge]-> BodkinArrowhead    (x5) -+head+cordage/glue-> BodkinArrow
IronPiece/SteelPiece -[Blacksmith:3 @forge]-> BroadheadArrowhead (x5) -+head+cordage/glue-> BroadheadArrow
```

**Tipping is two steps, not one, since 2026-09-01** -- shape a loose head from raw material at
a real skill gate, then haft it onto the shaft. **Since 2026-09-02 the metal branch is four
recipes rather than one**, and the top two are forge-gated Blacksmithing feeding two new arrows
of their own. See *Arrowheads* below.

The **yield table is AUTHORED only in the four base recipes**; flattening the chain into a
(wood × tier) matrix would restate it sixteen times with nothing to cross-check it. The
upgrade recipes are **1:1**, which makes the extras scale with the wood automatically and
never strands an odd shaft. Base recipes carry **no `SkillRequired` at all**; everything above
is `Carving:1`, because what gates a stone-tipped arrow is finding flint, not grinding.

The **bulk recipes do restate it, sixty-three times** — a ×5/×10/×15 triple for each of the 21
singles, 45 in `RadArcheryBulkArrowRecipes.txt` and 18 in `RadArcheryFletchingBulkRecipes.txt`
— with nothing left to cross-check it. Read *Bulk
batches* below, in full, before touching a number in `RadArcheryBulkArrowRecipes.txt`: the rules
`bulk-recipe-audit.py` used to re-derive live there now, and nothing will catch a mistake.

Non-obvious item ids: `Base.TreeBranch2` is "Tree Branch", `Base.UnusableWood` is "Scrap
Wood", `Base.SharpedStone` is "Sharp Flint Flake" (there is no "flint stake").

## Recipe grammar traps

- **`item N` on a DRAINABLE input consumes N USES, NOT N ITEMS.** `Base.Twine` and
  `Base.DentalFloss` are `base:drainable` with `UseDelta = 0.2`, so a roll holds five uses;
  `CraftRecipeData.processDestroyAndUsedItems` (`:520-575`) hands the `item N` amount to
  `ItemUser.UseItem` as a use count, deducted at `ItemUser.java:33-35`. Hence one use of
  cordage = one fifth of a roll, and one roll hafts five heads. The carved bows'
  `item 2 [Base.Twine]` is likewise two fifths of a roll, not two rolls. On the tipped-arrow
  rows the amount a given cordage costs is set per alternative — see the next bullet.
- **A `N:` prefix prices one alternative apart from its row — and it can only ever price it
  DOWN.** `item 2 [1:Base.Twine;2:Base.Thread]` charges one use of twine and two of thread.
  `InputScript.Load` reads the prefix into a per-item amount (`:632-639`), `getRelativeScale`
  returns `entryAmount / rowAmount` (`:438-441`), and both consumption
  (`CraftRecipeData.java:562-564`) and availability (`:1045`, `CraftRecipeManager.java:555`)
  scale by it. **But consumption ends in `Math.min(toConsume, (int)reqtally)`** — an entry
  priced above its row is silently charged the row amount instead, with nothing logged. **The
  row amount must therefore equal the dearest alternative**, every other entry scaling down
  from it. This is what lets the three tipped-arrow recipes accept four cordages of different
  capacity at a flat five-or-ten arrows per item: `item 2 [1:Base.Twine;1:Base.DentalFloss;
  1:Base.Thread_Sinew;2:Base.Thread]`. `recipe-consumption-audit.py` fails on an entry above
  its row, on ratios over a variable row amount, and prints arrows-per-item for every row.
  Vanilla ships no example of this grammar — it is decompile-verified, not precedented.
- **NEVER put `mode:destroy` on a drainable input row.** It is not "consume the amount I
  asked for" — it is a separate, unconditional `if (destroy) RemoveItem(item)` at
  `ItemUser.java:68` that runs *after* the use deduction, so `item 1 [Base.Twine]
  mode:destroy` spends one use and then deletes the other four. All six cordage rows shipped
  that way until 2026-08-19; the craft succeeded and the output was correct, so the only
  symptom was a roll of twine disappearing. On a `base:normal` input both branches remove the
  item, which is exactly why the flag reads as harmless boilerplate and spread. Vanilla's own
  cordage rows carry no mode (`recipes_bone.txt:510`). `python tools/recipe-consumption-audit.py`
  fails on the combination, and on a row that mixes drainable with non-drainable alternates —
  where the same `item N` would mean N uses of one and N whole items of the other.
- **Drainables aggregate correctly across several items.** The ×15 tip asks 13 twine uses and a
  roll holds 5; the consumption loop walks the matched items decrementing `requiredTally` by
  `consumed / itemscale` each pass (`CraftRecipeData.java:565-566`), so three rolls are spent
  5 + 5 + 3 and the third keeps its last two uses. Decompile-verified, not assumed.
- **An input row is either `tags[...]` or an item list `[Base.A;Base.B]`, never both** — no
  vanilla recipe mixes the forms. That is why fletching lists the two feathers, two credit cards,
  five ID cards and three plastic bottles explicitly instead of using `tags[base:feather]`, which
  the cards do not carry. (`tags[base:idcard]` would not serve either — `IDcard_Blank` lacks it.)
  Cost: other mods' feathers will not satisfy it.
- **The fletching row takes plastic bottles, cut into vanes** (added 2026-08-27):
  `Base.PopBottle`, `Base.PopBottleRare`, `Base.WaterBottle` — every vanilla item whose fluid
  container is a `BottlePlastic`. `Base.PlasticCup` is the only other plastic container and is a
  cup, not a bottle. **They are why that row carries `flags[IsEmpty;ItemCount]`**: `ItemCount` is
  what makes a fluid-container input get consumed at all (see the `FluidContainer` bullet below),
  and `IsEmpty` keeps the recipe off a bottle holding clean water. **Both are inert for the other
  nine items** — every `IsEmpty` test in `InputScript` sits behind a type guard
  (`isFluidContainer()`, `instanceof InventoryContainer`, `instanceof DrainableComboItem`, radio,
  weapon part; `:1044-1125`), and `ItemCount` on a one-use `base:normal` item consumes exactly one
  and decrements the tally by exactly one. **One bottle fletches one arrow**, as one feather or
  one credit card does: a non-drainable cannot be priced below one item per row unit, since the
  `N:` prefix only ever scales an entry *down*, so a better rate would mean raising the row amount
  and tripling what a feather costs.
- **The fletching row must stay byte-identical across `FletchArrow` and `FletchArrows5/10/15`
  apart from the amount.** `bulk-recipe-audit.py` paired a batch row to its single by exact item
  list; with it gone this is an authoring rule only, and a diverging item list in one of the four
  recipes would be silent.
- **An item id that resolves to nothing is silent.** `InputScript.Load` keeps whatever string it
  is handed, so a misspelling just makes that alternative never appear. Ids are case sensitive
  and vanilla's casing is not guessable — the ID cards are `Base.IDcard*`, lowercase `c`.
  `recipe-consumption-audit.py` fails on an id no item script defines and suggests the right
  casing.
- **A row offering an item with a `component FluidContainer` MUST carry `flags[ItemCount]`, or
  the item is never consumed.** `CraftRecipeData.processDestroyAndUsedItems` (`:541-543`)
  `continue`s past any non-`ItemCount` row whose matched item has a fluid container, skipping
  `ItemUser.UseItem` — the craft succeeds, the output appears, and the input stays in the bag.
  This bites the empty cans on `TipArrowMetal`; every vanilla can recipe carries the flag
  (`recipes_improvised_weapons.txt:135`, `recipes_gasmasks.txt:108`). Pair it with
  `flags[IsEmpty]` so the recipe cannot eat a can the player is storing water in. The flag is a
  no-op for `base:normal` inputs like `Base.ScrapMetal`.
- **`MakeArrowheadStone` takes no knife on purpose**, and neither does any `TipArrow*`.
  `Base.SharpedStone` carries the tag `base:sharpknife`, so a `tags[base:sharpknife] mode:keep`
  row could plausibly be satisfied by the same flake the recipe destroys as the head — which is
  why that recipe's tool row is `base:hammerstone;base:mallet;base:knappingtool` instead.
  `MakeArrowheadBone` does carry a knife row and is safe: `Base.SharpBoneFragment` carries
  `base:animalbone;base:spearhead`, not `base:sharpknife`. **Since 2026-09-02 neither metal head
  recipe carries a knife row at all** -- `MakeArrowheadScrap` takes a cutting tool
  (`base:smallsaw;base:pliers;base:metalworkingpliers;base:lightmetalsnips`) and
  `MakeArrowheadWelded` a welding mask and a file -- and both material rows list item ids, not
  tags, so neither can be satisfied by the stock it destroys.

## Arrowheads

**Added 2026-09-01, verified in game on single player and a dedicated server the same day;
extended to five heads on 2026-09-02, verified on a dedicated server.** `Base.StoneArrowhead`,
`Base.BoneArrowhead`, `Base.MetalArrowhead`, `Base.BodkinArrowhead` and
`Base.BroadheadArrowhead` are loose heads in
`42/media/scripts/materials/` -- one file each, a new folder, because they are crafting components
and not ammo: never fired, never nocked, never in `RadArchery.BowArrows`. They took the
raw-material half of the three `TipArrow*` recipes, which now consume a head instead.

| recipe | gate | in | out (observed) |
|---|---|---|---|
| `MakeArrowheadStone` | FlintKnapping 1 | 1 `Base.SharpedStone` | 2 heads |
| `MakeArrowheadBone` | Carving 1 | 1 `Base.SharpBoneFragment` | 2 heads |
| `MakeArrowheadScrap` | **no gate** | 1 scrap or empty can | 2 heads |
| `MakeArrowheadWelded` | MetalWelding 1 | 1 `Base.SmallSheetMetal` | 10 heads |
| `MakeArrowheadBodkin` | Blacksmith 2, **forge only** | 1 charcoal + 1 iron/steel piece | 5 heads |
| `MakeArrowheadBroadhead` | Blacksmith 3, **forge only** | 1 charcoal + 1 iron/steel piece | 5 heads |

All six read `category = Fletching` since 2026-09-11 -- see *The Fletching tabs*.

**`MakeArrowheadMetal` no longer exists under that name** -- 2026-09-02 split it into the
un-gated `MakeArrowheadScrap` (yield 3 -> 2) and the new `MakeArrowheadWelded`. Only Bodkin and
Broadhead haft into arrows of their own; Scrap and Welded heads both still feed the existing
`TipArrowMetal` into `Base.TippedCarvedArrow`.

**A forge recipe is gated by `Tags = PrimitiveForge` and NOTHING else, and the trap is silent.**
`CraftRecipe.java:1599-1604` (jar-confirmed) returns `false` from `requiresSpecificWorkstation()`
the moment the recipe also carries `AnySurfaceCraft`, `InHandCraft`, `EntityRecipe` or
`Outdoors` -- the workstation requirement is **deleted with no error and no log line**, and the
recipe becomes craftable standing in a field. Every other recipe in this mod's two crafting files
carries `AnySurfaceCraft`, so copy-paste is exactly how this defect gets written. `PrimitiveForge`
alone is also the widest gate, not the narrowest: `entity_forge_i.txt:13` accepts it and
`entity_forge_ii`/`iii` stack `;Forge`/`;AdvancedForge` on top, so "or higher" falls out for free
(`CraftBench.getRecipes()`, `CraftBench.java:50-62`) -- listing more tags would *narrow* it.
Nothing audits this. Grep it by hand after touching either forge recipe:
`grep -rn "PrimitiveForge" 42/media/scripts/ | grep AnySurfaceCraft` must return nothing.

**`SkillRequired = Blacksmith` is the perk; `category = Blacksmithing` is the menu tab.** Both
strings exist, they mean different things, and swapping them ships an ungated recipe -- an
unknown perk name in `SkillRequired` resolves to nothing gating it, with no error
(`PerkFactory.java:355` registers the perk as `Blacksmith`).

**`category` is a free string, not an enum** -- `CraftRecipe.java:483-489` assigns it with no
validation, which is what lets a mod recipe open a tab of its own (`FletchingBulk`) and why a
typo in one opens a silent extra tab instead of an error. The
two-step shape is vanilla's own: `MakeLargeStoneAxeHead` then `MakeLargeStoneAxe`
(`recipes_knapping.txt:243-262`, `:86-106`).

**The yields are exact at every skill level.** Only a `variable[min:max]` output scales with skill
(`CraftRecipeData.java:1338-1350`, `OutputScript.java:273-313`); a fixed `item N` is what it says.
Do not "compensate" for a low-skill crafter.

**No `Tags =`, no `ConditionMax`, no `minorCondition` on any of the three.** `radarchery:arrow`
covers exactly the eight `BowArrows` items and an arrowhead is not one (`item-tags.md`); no vanilla
tag, because a tag is a promise to every recipe the player has installed; no
`base:showcondition`, because nothing reads the condition. Vanilla's own `StoneAxeHead` ships both
that tag and `RecipeCodeOnCreate.minorCondition`, but this mod's carved-arrow chain bans
`minorCondition` mod-wide (*Bow condition* below) and no item in the chain shows a condition bar --
match the chain, not vanilla. **`Item.conditionMax` still defaults to 10 whether or not a script
sets it** (`Item.java:134`, confirmed in the shipped jar as `bipush 10 / putfield conditionMax`),
so an unset field is an inert default rather than a hole.

**Glue joined the hafting row.** `Base.Glue` is `base:drainable`, `UseDelta = 0.2`, so it prices
identically to Twine and DentalFloss at one use per arrow and never exceeds `Base.Thread`'s `2` --
the row-amount ceiling in *Recipe grammar traps* above. Observed spending exactly 1 of a bottle's
5 uses.

**The blowtorch row must never carry `mode:destroy`.** `Base.BlowTorch` is `base:drainable`,
`UseDelta = 0.1` (10 uses per tank), `KeepOnDeplete = true`; `mode:destroy` would spend the 2 uses
and then delete the tank, exactly as it did to the cordage rolls in 2026-08-19. Vanilla's own row
is a bare `item 2 [Base.BlowTorch],` (`recipes_metalWelding.txt:54`) and ours copies it. Observed:
2 of 10 uses spent, tank kept. The batches therefore charge 10 / 20 / 30 -- one whole tank per ×5,
which is what makes those numbers legible.

**The head batches follow the CARVE pattern, not the TIP pattern**, and that is the number most
likely to be gotten wrong now that nothing re-derives it. The yield is not 1 (2, 2 and 3 heads per
unit), so a fixed heads-out batch has no integer raw-material count -- a 5-heads-out stone batch
would want 2.5 flakes. They are counted in **raw material in**, every input row including the
blowtorch scaling exactly, and the discount paid out as bonus heads, mirroring
`CarveArrowsPlank`/`LargeBranch`/`TreeBranch`/`ScrapWood`. Same reasoning as *Bulk batches* gives
for the carve family.

**Every one of the three ships an `Icon =`, and that is not cosmetic** -- an item script with no
icon crashes when the item is dropped and cannot be picked back up. See `models-and-icons.md`;
that is how the three shipped without one for a task and what the in-game pass caught.

## The quiver and the packing recipes

**`MakeLeatherQuiver` is vanilla's `SewHideSatchel` one level lower**
(`recipes_tailoring_leatherAndHide.txt:356`) -- a quiver is a simpler object than a shoulder bag,
and the satchel outputs `Bag_HideSatchel`, which wears on the same `base:satchel` slot. Tailoring,
not Carving and not Archery: Tailoring is unambiguously B42's leather skill (145 recipes to
Carving's 58), and a brand-new archer must be able to make the thing that carries their arrows.

- **The awl is deliberately omitted**, though `SewHideSatchel` requires one (`:369`). A ruled
  decision, not an oversight: this recipe sits a level below the satchel it is calibrated against,
  and the tooling is relaxed to match. A quiver is punched and threaded, not shaped. **Do not add
  the awl back to make it "match" `SewHideSatchel`** -- the two are calibrated one level apart.
- **`base:heavythread` is a drainable, so its row carries no `mode:destroy`** -- same trap as the
  cordage rows above. `Base.LeatherStrips` is not drainable and its flag is correct.

**The packing recipes are the one place `mode:destroy` is right.** `RadArcheryPackingRecipes.txt`
is modelled on vanilla's `OpenBoxOfBullets50` (`recipes_ammunition.txt:20`) and `OpenCarton12` /
`Place12BoxesInCarton` (`recipes_packing.txt:244`, `:332`). `Base.CarbonHuntingArrow` and
`Base.CarbonArrowPack` are `base:normal`, so both branches of `ItemUser` remove exactly the
counted items and the drainable trap above does not apply. **No `itemMapper`**: vanilla needs one
because a single recipe serves eleven calibres, and each of these has exactly one input type.

## Bulk batches

**Added 2026-08-27, extended 2026-09-01.** 63 batch recipes ship beside the 21 singles, one
×5 / ×10 / ×15 triple per single: `RadArcheryBulkArrowRecipes.txt` holds 45 (every carve wood, all
five tips and, since 2026-09-01, every arrowhead family) and `RadArcheryFletchingBulkRecipes.txt`
the fletching chain's 18. The 2026-09-02 forged line added
five families: Scrap, Welded, Bodkin and Broadhead heads, plus the two new tips. The singles are unchanged and
remain the authored source of every number.

**The batch unit differs by stage, and that is not an inconsistency.** Fletching and tipping are
1:1 chains, so their batches are counted in **arrows out** and the discount comes off an input.
Carving cannot be: a Plank yields 4, a Tree Branch 3, Scrap Wood 1, so a fixed 5-arrows-out batch
has no integer wood count near the right price — **one plank is 25% of a five-arrow batch**, so
the only choices are a 20% discount or a 20% *penalty*, and the Tree Branch tier lands on the
penalty. Carve batches are therefore counted in **wood in** and pay the discount out as bonus
arrows, where the larger output numbers make one arrow worth a few percent. Do not "unify" the
two; the asymmetry is what makes a slight discount expressible at all.

**Only two things may discount: feathers on fletching and cordage on tipping.** Wood is the carve
batch's own unit, and shafts and arrowheads are a physical 1:1 floor. `time` and `xpAward` scale
**strictly linearly** — a batch must never be a speed run or a better carving grind, and the
singles' uniform 40 time / 1 xp per arrow only survives if the batches multiply straight through.

**The ×5 tier pays 0% for Scrap Wood, fletching and tipping, on purpose.** One item is 20% of a
five-batch, so the integer options are 0% or −20%, and −20% is not slight. Those tiers are
click-savers and are the reference the ×10 / ×15 discounts are measured from. Rounding them down
to buy a discount reintroduces the 20% cliff the whole design avoids.

**The batch knife row carries `MayDegradeHeavy`, the singles' carries `MayDegradeLight`, and that
is deliberate.** `processKeepInputItem` runs the degrade check **once per matched inventory item**
(`CraftRecipeData.java:1264-1297`) and the tool row matches one knife however big the batch, so a
batch rolls for wear once where N singles roll N times. The flags are chances, not amounts — Heavy
passes multiplier `1.0` to `damageCheck`, `MayDegrade` `2.0`, Light `3.0`, VeryLight `6.0`, and a
**lower** multiplier means **more** wear — so Heavy is 3× Light and closes about a fifth of the
gap. Nothing in the grammar closes the rest; there is no "roll N times" flag. **Do not "correct"
the flag back to Light on the grounds that it does not match the single.**

**`CraftRecipeGroup` is a hardcoded Java enum with one value, `OpenBox`.** Mods cannot add
collapsible group headers to the crafting menu, so these 63 sit flat in the tab they name -- one
tab, `FletchingBulk`, for all of them since 2026-09-11 (*The Fletching tabs* below). If that
ever needs collapsing, the only lever is fewer recipes — for example three unified carve recipes
using a priced wood row (`item 12 [3:Base.Plank;3:Base.LargeBranch;4:Base.TreeBranch2;
12:Base.UnusableWood]`, decompile-verified to work at a uniform −7.7%), but the ratio arithmetic
then forces plank counts of 3 / 6 / 9 rather than 5 / 10 / 15.

**Nothing cross-checks this file — the seven properties above are hand-enforced.**
`bulk-recipe-audit.py` checked all seven on every run; with it gone, every one is a rule to walk
through by eye before a change to this file ships:

1. `time` and `xpAward` scale STRICTLY linearly with batch size from the single recipe.
2. `SkillRequired`, `timedAction` and `NeedToBeLearn` match the single exactly; `category` is
   `FletchingBulk` where the single's is `Fletching`, and both gate lines are present.
3. Every row that is not the one discountable row scales EXACTLY by the batch size — wood, the
   knife/tool row's amount (not its degrade flag, which is rule 6), shafts, arrowheads.
4. The one discountable row's discount is non-negative, at most 15%, and RISES ×5 → ×10 → ×15.
5. A row's priced alternatives keep the SAME relative price as the single — Thread stays twice
   Twine's price, at every tier.
6. The batch's `mode:keep` tool row carries `MayDegradeHeavy`, never the single's
   `MayDegradeLight`.
7. Every batch recipe has an EN key in `Translate/EN/Recipes.json`.

The discount ladder. The first four rows are `bulk-recipe-audit.py`'s final clean run
(2026-09-01, kept as the record that it was removed clean); the two arrowhead rows were
derived by hand after it went and their ×5 yields confirmed in game the same day:

| family | ×5 | ×10 | ×15 |
|---|---|---|---|
| CarveArrowsPlank / CarveArrowsLargeBranch | 4.8% | 7.0% | 9.1% |
| CarveArrowsTreeBranch | 6.2% | 9.1% | 10.0% |
| CarveArrowsScrapWood | 0.0% | 9.1% | 11.8% |
| FletchArrow / TipArrowStone / TipArrowBone / TipArrowMetal | 0.0% | 10.0% | 13.3% |
| MakeArrowheadStone / MakeArrowheadBone / MakeArrowheadScrap | 0.0% | 4.76% | 6.25% |
| MakeArrowheadWelded | 0.0% | 4.76% | 6.25% |
| MakeArrowheadBodkin / MakeArrowheadBroadhead | 0.0% | 5.66% | 6.25% |
| TipArrowBodkin / TipArrowBroadhead | 0.0% | 10.0% | 13.3% |

The `MakeArrowheadMetal` row is gone with the recipe (2026-09-02). The four forged rows scale
Stone/Bone's **+1 head at ×10, +2 at ×15** by the ratio of their own yield to 2 -- Bodkin and
Broadhead (yield 5) get +3/+5, Welded (yield 10) gets +5/+10. That ratio rule is a documented
hand-picked constant, not a closed formula; there never was one.

Any future edit to a single recipe's `time`, `xpAward` or a discountable row must be walked
through rules 1–7 by hand and this table updated to match — there is nothing else that will
notice if it is not.

**Every Fletching/FletchingBulk recipe, single or batch, now has a generated Fast twin** (the
`RadArcheryFast*.txt` files, taught by The Nock & Fletch). After ANY edit to one of the four
source files, re-run `python tools/generate-bowyer-fast-recipes.py`, or the twin silently keeps
the old numbers; a new recipe also needs its slow gate pair and a `LearnedRecipes` entry.
`bowyer-magazines.md`.

## The Fletching tabs

**Since 2026-09-11 the arrow chain is two crafting tabs.** All 21 singles read `category =
Fletching` -- the six arrowhead recipes included -- and all 63 batches read `category =
FletchingBulk`, labelled "Fletching in Bulk" by `IGUI_CraftingCategories_FletchingBulk` in
`IG_UI.json`. The widget builds that key by upper-casing the category's first letter
(`ISWidgetRecipeCategories.lua:100`), so the category needs no space. A category moves the tab and
nothing else: the forge filters on `Tags` alone, so Bodkin and Broadhead stay forge-only. A typo is
a silent extra tab, so `grep -c "category = Fletching,"` must sum to 21 over the two singles files
and `"category = FletchingBulk,"` to 63 over the two bulk files.

**`RadArchery.BulkRecipesEnabled` switches the batches off** -- `type = boolean`, default on, the
mod's first boolean option; one with no `default` is dropped with only a debug warning
(`CustomBooleanSandboxOption.java:14-23`). **Since 2026-09-16 every batch names
`RadArcheryBowyerSlowBulkMenuGate` / `RadArcheryBowyerSlowBulkTestGate`** (its Fast twin the
`FastBulk` pair), which fold `RadArchery.bulkRecipesEnabled()` together with the magazine check --
`bowyer-magazines.md`. The original `RadArcheryBulkRecipeGate` is still defined but referenced by
no recipe. `OnAddToMenu` only hides the row, and only the engine's client
recipe lists read it (`ISRecipeScrollingListBox.lua:344-348`, `ISTiledIconPanel.lua:193-198`).
`OnTest` is the enforcement: `CraftRecipeManager.consumeInputItem` tests each candidate item
against it (`CraftRecipeManager.java:793`) -- engine Java, on every host -- so `false` leaves every
input row unmatched and the craft cannot be forced.

- **The gate must be a bare global.** `OnAddToMenu` resolves through `callLuaBool`, one flat
  `env.rawget(name)` (`LuaManager.java:4996-4999`, jar-confirmed), so a dotted `RadArchery.Gate`
  finds nothing. `OnTest`'s `getFunctionObject` would split the dot, but the `OnAddToMenu`
  lookup is the flatter one and decides; the two fields now take different names because their
  call shapes differ (`bowyer-magazines.md`).
- **The gate must never return `nil`.** `OnTestItem` returns `aBoolean != null && aBoolean`
  (`CraftRecipe.java:1026-1028`, jar-confirmed), so `nil` blocks every batch with the option ON.
  The accessor type-checks the sandbox value and falls back to `RadArchery.BulkRecipesEnabledDefault`.
- **A gate name that resolves to nothing fails the other way, as silently** -- `OnTestItem` falls
  through to `return true` (`:1032`) and the batch is ungated. Each hook grep for the SlowBulk
  gate must sum to 63, and the `comm -23` gate-name check in `bowyer-magazines.md` must print nothing.
- **With the option off, "Fletching in Bulk" still shows as an empty tab -- a cost accepted when
  the feature was designed, not a bug.** `BaseCraftingLogic.getCategoryList()` lists every recipe's
  category with no hook of its own (`BaseCraftingLogic.java:98-110`). Hiding the tab would take a
  patch to vanilla crafting UI or two copies of every batch file; do not build either.

**Verified in game 2026-09-11**, user-reported with no per-check detail recorded: single player
with the option on and off, and a dedicated server with the admin setting it off.

## Recipe display names

**`Recipes.json` is load-bearing for the crafting menu.** `CraftRecipe.Load` resolves a recipe's
display name via `Translator.getRecipeName` at parse time (`CraftRecipe.java:363`), which
returns the raw key on a miss (`Translator.java:560-571`). The mod shipped without the file
until 2026-08-06, so every recipe read as its raw key in-game (`CarveCrudeBow` rather than
"Carve Crude Bow"). **Add a key for every new recipe.**

## Bow wood — the tier gate

**Only the crude bow takes a branch.** `CarveCrudeBow` takes `Base.TreeBranch2`; `CarveBow` and
`CarveFineBow` take **`Base.Sapling`** (changed 2026-08-26 — both took `Base.LargeBranch`
before). A branch is knotty with twisting grain, which is what a crude bow *is* and what a bow
you trust your life to is not; a sapling is one straight-grained young stem. The balance falls
out of the realism: `Sapling` forages at roughly half a branch's weight in every forest zone
(`Foraging/Categories/Firewood.lua:119`), where `LargeBranch` is everywhere.

**This deliberately diverges from vanilla, which never lists `Sapling` alone** — every vanilla
row is `[Base.LongStick;Base.Sapling]` (`recipes_spears.txt:13/59/109/163/216`,
`recipes_carving.txt:225`, `recipes_carpentry.txt:30`). `Base.LongStick` is a trimmed sapling and
fits the grain argument fine, but it is common enough that pairing it would leave the gate
unfelt. **The omission is the change — do not "restore" the pairing.**

**Three flags vanilla puts on this exact item and these recipes must not:**

- **No `mode:destroy`.** `Sapling` is `base:weapon`, not drainable, so `ItemUser.UseItem` removes
  it unprompted — same as the `LargeBranch` row it replaced. Adding the mode would be the cordage
  over-consumption bug above in a new coat.
- **No `flags[InheritCondition]`** (`InputScript.java:288`), though vanilla's spears use it on
  `Sapling`. A worn sapling would hand over a pre-damaged bow — the same defect the *Bow
  condition* section below rejects, reached from the ingredient side instead.
- **No `flags[AllowDestroyedItem]`** (`:252`), though `recipes_carving.txt:225` uses it. A
  **snapped** sapling must not become a Fine Carved Bow. A merely worn one still qualifies:
  `InputScript.java:998` excludes only `isBroken()` items.

`Sapling` also has `ConditionMax = 5` and a `WeaponSprite`, so `flags[Prop2]` renders it in the
craft animation as the branch did.

**No bowstring item, by design.** The `item 2 [Base.Twine]` row stands in for the string, as
vanilla's own cordage-using carving recipes do. There is nothing to add.

## Bow condition

**No carve recipe uses `RecipeCodeOnCreate.minorCondition`.** Its `max(ConditionMax *
(condPerc/100), ConditionMax/2)` floor (`RecipeCodeOnCreate.java:1061-1064`) dominates at low
skill and silently capped a level-1 Crude Carved Bow at 2/3 condition and a level-4 Carved Bow
at 3-4/5, both well under the shot counts this line is designed around. Do not add it back for
"vanilla flavour" — durability is the carved line's whole identity.
