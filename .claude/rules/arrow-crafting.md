---
paths:
  - "42/media/scripts/crafting/**/*.txt"
  - "42/media/lua/shared/Translate/**/Recipes.json"
---

# Arrow and bow crafting

**Arrow crafting is an upgrade chain, rebuilt 2026-08-11** in response to near-unanimous v1.0
feedback that twigs are not a plausible arrow shaft. **Twigs are no longer an arrow source at
all — do not add them back.** Design: `planning/2026-08-11-arrow-crafting-design.md`.

```
Plank/LargeBranch -> 4 \
TreeBranch2       -> 3  >- CarvedArrow -+feather/card-> FineCarvedArrow -+head+cordage-> Stone/Bone/TippedCarved
UnusableWood      -> 1 /
```

The **yield table lives only in the four base recipes**; flattening the chain into a
(wood × tier) matrix would restate it sixteen times with nothing to cross-check it. The
upgrade recipes are **1:1**, which makes the extras scale with the wood automatically and
never strands an odd shaft. Base recipes carry **no `SkillRequired` at all**; everything above
is `Carving:1`, because what gates a stone-tipped arrow is finding flint, not grinding.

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
- **An input row is either `tags[...]` or an item list `[Base.A;Base.B]`, never both** — no
  vanilla recipe mixes the forms. That is why fletching lists the two feathers, two credit cards
  and five ID cards explicitly instead of using `tags[base:feather]`, which the cards do not
  carry. (`tags[base:idcard]` would not serve either — `IDcard_Blank` lacks it.) Cost: other
  mods' feathers will not satisfy it.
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
- **The head recipes take no knife on purpose.** `Base.SharpedStone` carries the tag
  `base:sharpknife`, so a `tags[base:sharpknife] mode:keep` row could plausibly be satisfied
  by the same flake the recipe destroys as the head.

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

## Bow condition

**No carve recipe uses `RecipeCodeOnCreate.minorCondition`.** Its `max(ConditionMax *
(condPerc/100), ConditionMax/2)` floor (`RecipeCodeOnCreate.java:1061-1064`) dominates at low
skill and silently capped a level-1 Crude Carved Bow at 2/3 condition and a level-4 Carved Bow
at 3-4/5, both well under the shot counts this line is designed around. Do not add it back for
"vanilla flavour" — durability is the carved line's whole identity.
