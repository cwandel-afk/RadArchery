---
paths:
  - "42/media/scripts/crafting/**/*.txt"
  - "42/media/lua/shared/TimedActions/RadArcheryArrowRepairAction.lua"
  - "42/media/lua/client/RadArcheryArrowRepair*.lua"
  - "42/media/lua/shared/Translate/**/Recipes.json"
---

# Arrow and bow crafting

> **Retired audits.** `recipe-consumption-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**Arrow crafting is an upgrade chain, rebuilt 2026-08-11** in response to near-unanimous v1.0
feedback that twigs are not a plausible arrow shaft. **Twigs are no longer an arrow source at
all — do not add them back.** Design: the vault's `2026-08-11-arrow-crafting-design.md`.

```
Plank/LargeBranch -> 4 \
TreeBranch2       -> 3  >- RadCarvedArrow -+feather/card-> RadFletchedArrow
UnusableWood      -> 1 /

SharpedStone      -[FlintKnapping]->  RadStoneArrowhead     (x2) \
SharpBoneFragment -[Carving]------->  RadBoneArrowhead      (x2)  >-+head+cordage/glue-> Stone/Bone/MetalTipped
Scrap/can         -[cut, no gate]-->  RadMetalArrowhead     (x2)  |
SmallSheetMetal   -[MetalWelding]-->  RadMetalArrowhead    (x10) /

IronPiece/SteelPiece -[Blacksmith:2 @forge]-> RadBodkinArrowhead    (x5) -+head+cordage/glue-> RadBodkinArrow
IronPiece/SteelPiece -[Blacksmith:3 @forge]-> RadBroadheadArrowhead (x5) -+head+cordage/glue-> RadBroadheadArrow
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
- **Drainables aggregate correctly across several items.** A row asking more uses than one roll
  holds walks the matched items decrementing `requiredTally` by `consumed / itemscale` each pass
  (`CraftRecipeData.java:565-566`), so 13 twine uses against 5-use rolls spend 5 + 5 + 3 and the
  third keeps its last two uses. Decompile-verified, not assumed.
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
- **`ChiselSlingshotRocks` (`RadArcherySlingshotRecipes.txt`, 2026-10-26) is the any-of tool row
  done right.** `item 1 tags[base:carpentrychisel;base:masonschisel;base:metalworkingchisel;base:crudechisel]
  mode:keep flags[MayDegradeLight]` accepts any of the four vanilla chisels: `InputScript.java:726-737`
  splits the list on `;` and `:888-893` unions each tag's items into the input set (a tag with zero
  items throws at load). `MayDegradeLight` on a kept tool is a wear **roll**,
  `inventoryItem.damageCheck(skill, 3.0F, false)` (`CraftRecipeData.java:1290-1296`), vanilla's norm
  for chisels. The stone is taken **by id**, `[Base.Stone2]`, because `base:stone` also tags
  `FlintNodule` and `Limestone`. No `xpAward` key means no XP (`CraftRecipe.java:462-464`), and
  `category = Miscellaneous` is a free string. **It is not a Fletching recipe**, so it carries no
  gate pair, Fast variant or magazine (`bowyer-magazines.md`). Verified in game with all four
  chisels; Limestone and Flint refused (`slingshot.md`).

## Arrowheads

**Added 2026-09-01, verified in game on single player and a dedicated server the same day;
extended to five heads on 2026-09-02, verified on a dedicated server.** `Base.RadStoneArrowhead`,
`Base.RadBoneArrowhead`, `Base.RadMetalArrowhead`, `Base.RadBodkinArrowhead` and
`Base.RadBroadheadArrowhead` are loose heads in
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

All six read `category = Fletching` since 2026-09-11 -- see *The Fletching tab*.

### The manufactured chain has no raw-material step at all

**Added 2026-09-21** (`2026-09-21-arrow-tip-packs-plan.md`). Every chain above starts at something
the world grows or the player smelts. This one starts at a **sealed case**, and that is its whole
identity -- a pre-collapse factory made these, and nobody is making more.

```
RadBulletPointArrowheadPack5/10     -[double-click]-> 5 or 10 RadBulletPointArrowhead    \
RadBroadheadCarbonArrowheadPack5/10  -[double-click]-> 5 or 10 RadBroadheadCarbonArrowhead  >- + RadCarbonArrowShaft
RadCarbonArrowShaftPack           -[double-click]-> 12 RadCarbonArrowShaft           /
                                                                                    -> Bullet Point / Broadhead Carbon Arrow
```

- **There are exactly two tipping recipes, not a three-step chain**, because
  `Base.RadCarbonArrowShaft` arrives **pre-fletched**. It plays `Base.RadFletchedArrowShaft`'s role,
  not `Base.RadArrowShaft`'s, so it needs no `FletchShaft` step of its own. `TipArrowBodkin`
  already takes `[Base.RadFletchedArrowShaft]` as its shaft input, which is the precedent.
- **`TipArrowBulletPointCarbon`/`TipArrowBroadheadCarbon` take NO binder at all** (2026-09-23) -- a
  manufactured tip screws onto a manufactured shaft, so the cordage row every other tipping
  recipe carries was dropped from all four (slow + Fast). They are the only tipping recipes
  whose inputs are just shaft + head. Repair still accepts the grab-bag of materials; see
  *Repairing a broken arrow*.
- **The ten packing recipes are the one place a gate is actively forbidden.** Eight open/re-pack
  the tip cases (`RadArcheryTipPackingRecipes.txt`) and two the shaft pack
  (`RadArcheryPackingRecipes.txt`). All ten carry `NeedToBeLearn = false` and **no
  `OnAddToMenu`/`OnTest` at all**: `DoubleClickRecipe` runs full craft validation
  (`Item.java:3401-3402` -> `ISInventoryPane.lua:1118-1127` -> `CraftRecipeManager.java:355-361`,
  which honours `needToBeLearn()` and both gates), so a gated pack **silently breaks its own
  double-click**. Nothing offline catches that -- it is observable only by crafting.

**`MakeArrowheadMetal` no longer exists under that name** -- 2026-09-02 split it into the
un-gated `MakeArrowheadScrap` (yield 3 -> 2) and the new `MakeArrowheadWelded`. Only Bodkin and
Broadhead haft into arrows of their own; Scrap and Welded heads both still feed the existing
`TipArrowMetal` into `Base.RadMetalTippedArrow`.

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
validation, which is what lets a mod recipe open a tab of its own and why a
typo in one opens a silent extra tab instead of an error. The
two-step shape is vanilla's own: `MakeLargeStoneAxeHead` then `MakeLargeStoneAxe`
(`recipes_knapping.txt:243-262`, `:86-106`).

**The yields are exact at every skill level.** Only a `variable[min:max]` output scales with skill
(`CraftRecipeData.java:1338-1350`, `OutputScript.java:273-313`); a fixed `item N` is what it says.
Do not "compensate" for a low-skill crafter.

**No `Tags =`, no `ConditionMax`, no `minorCondition` on any of the three.** `radarchery:arrow`
covers exactly the ten `BowArrows` items and an arrowhead is not one (`item-tags.md`); no vanilla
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
2 of 10 uses spent, tank kept.

**Every one of the three ships an `Icon =`, and that is not cosmetic** -- an item script with no
icon crashes when the item is dropped and cannot be picked back up. See `models-and-icons.md`;
that is how the three shipped without one for a task and what the in-game pass caught.

## Repairing a broken arrow

**The Arrow Repair Modal, shipped 2026-09-29 and verified in single player and on a dedicated
server with a second player watching** (`2026-09-29-arrow-repair-modal-plan.md`). A lost recovery
roll lodges `Base.Broken<Arrow>` in the zombie instead of destroying the arrow
(`arrow-recovery.md`). Right-click a broken arrow, choose **Repair**, and a window offers one or
the whole stack. **Repair is no longer a crafting recipe anywhere.** The ten `RepairBroken*`
recipes of 2026-09-20 and their `OnCreate` roll were deleted with their files and their
`Recipes.json` keys. Do not bring them back: `OnCreate` cannot veto a craft, so the old roll had to
destroy an item the engine had just handed over.

| File | Deployment | Does |
|---|---|---|
| `lua/shared/TimedActions/RadArcheryArrowRepairAction.lua` | all three | the action, the surface scan, and the roll in `complete()` |
| `lua/client/RadArcheryArrowRepairModal.lua` | clients | the window: icon, material combo, chance, "can repair N", buttons, result |
| `lua/client/RadArcheryArrowRepairAccess.lua` | clients | the context option, the queue, the batch tally, the `OnServerCommand` listener |

**The window class is file-local** (`local RadArcheryArrowRepairModal`, since the 2026-10-05 Lua
standards pass). Every other file reaches it only through the `RadArchery.ArrowRepairModal` facade
(`open`, `updateResult`, `finish`).

**The action is a plain `ISBaseTimedAction` that the engine replicates. There is no command pair.**
Three requirements, all learned from the nock actions (`arrow-nocking.md`):

- **It lives in `lua/shared`.** `NetTimedAction.parse` resolves the class server-side by name
  (`NetTimedAction.java:143-172`). From `lua/client` the server finds nothing, and the repair
  silently never happens.
- **It defines `complete()` on its own class.** `LuaTimedActionNew.java:77-79` looks for it with a
  RAW lookup that does not walk `__index`. If the method is only inherited,
  `useCustomRemoteTimedActionSync` flips on and generic MP replication is skipped.
- **`new()`'s parameter names are the wire format.** `NetTimedAction.java:37-56` serialises the
  field with each parameter's name, so `new(character, brokenItem, materialType, batchId)` stores
  each one verbatim.

**`complete()` runs exactly once, on the authoritative host.** On a client,
`LuaTimedActionNew.java:161-168` skips it, and the server's `NetTimedAction.perform()` calls it.
The host re-validates everything and trusts nothing the client sent: the arrow is still in the
character's inventory, it is still a broken type, the host's own material uses still cover the
cost, and a surface is in reach. A refusal spends nothing, prints
`[RadArchery] arrow repair refused:`, and reports `refused` back. The roll uses the host's own
Fletching level. `getDuration()` returns a real number (50 per arrow), so no `serverStart` is
needed, the same as `ISRepairClothing`.

**The result comes back over two routes, and exactly one of them fires.** When `isServer()`:
`sendServerCommand` with the 4-argument player-targeted form. When neither client nor server (true
single player only): a direct call to the client-only `RadArchery.reportArrowRepairResult`.
**Never gate the direct call on "the client global exists"** — a hosting player has `lua/client`
loaded too and would see every result twice. A game started with the in-game Host button was tested
and shows the result once. The module and command strings live once, in the action file.

**Any interruption ends the batch.** Walking away, Escape, losing the surface and the Cancel button
all reach the Lua `stop()` (`LuaTimedActionNew.java:144`). The override calls vanilla's `stop()`,
which already resets the queue, then the client-only `RadArchery.onArrowRepairStopped`, which
shows the summary and re-enables the buttons. This was added during SP testing: without it, walking
away left the window stuck until Cancel was pressed. Cancel removes the batch's queued actions one
by one, but it has to `forceStop` the running one, and vanilla's `stop()` then resets the rest of
the queue — so an unrelated action queued behind a repair is cancelled too. That was accepted.

**The surface check reproduces vanilla's general crafting window, not a workbench.**
`RadArchery.arrowRepairHasSurface` is `ISEntityUI.FindCraftSurface`'s ring scan
(`ISEntityUI.lua:589-620`) at radius `ArrowRepairSurfaceRadius = 2`, the radius
`ISHandCraftPanel.lua:153` uses. It skips object index 0, the floor, and asks
`canUseAsGenericCraftingSurface` (`IsoGameCharacter.java:16909-16911`). Every call it makes is a
world method, so the identical scan runs on the client (to disable the buttons, with a reason) and
on the host (to refuse). The replaced recipes were `AnySurfaceCraft`, and
`BaseCraftingLogic.java:920-933` enforced the same range check on them.

- **Materials are `RadArchery.ArrowRepairMaterials`,** an ordered grab-bag: twine, dental floss,
  sinew, glue and duct tape at 1 use each, and thread at 2. Any part of an arrow could be the break,
  so any of those could plausibly be the fix — **do not narrow it**. Rows are keyed `material`, not
  `item`, because `arrow-selection-audit.py` treats every `item = "Base.X"` in the registry as an
  arrow. Uses are spent one `UseAndSync()` at a time, moving to the next item when one runs dry.
- **The chosen material decides only what is spent, never the chance.**
- **The chance is `20 + 4.5 x Fletching`, 20..65%** (`ArrowRepairChanceBase`,
  `ArrowRepairChancePerLevel`), unchanged from the recipe era. **It is deliberately not a sandbox
  option and deliberately never reaches 100.** `recover-chance-test.lua` asserts the ceiling, the
  three material helpers and the `BrokenToArrowKey` round trip for all ten plain arrows (the Firecracker Arrow shares the
  Fletched twin and is deliberately absent from the map, `firecracker-arrow.md`). `ZombRand(100)`
  is 0..99.
- **XP is a flat `ArrowRepairXpPerAttempt = 6` Fletching per arrow, win or lose.** It is awarded
  with arity-3 `addXp`, which dodges the `AddXP(HandWeapon, int)` overload. The recipe era's
  `xpAward = Fletching:3` is gone. A **Bowyer** (Fletching boost 1) is not quartered and lands
  the full 6, by design (`archery-traits.md`).
- **`RadArchery.BrokenToArrowKey` is the only roster.** It is built from `BowArrows[*].broken`, and
  both the context menu and the action look an item up there. Never write a second list of the ten
  ids.
- **Repair is offered only on arrows in the player's own inventory, bags included**, because the
  host re-finds the arrow there. A stack's `items[1]` duplicates `items[2]`
  (`ISInventoryPane.lua:2180-2184`), so the queue counts the clicked item's own container and
  **never** `#items`.
- **Known gap, accepted:** the window counts material in open loot containers
  (`ISInventoryPaneContextMenu.getContainers`), but the host counts only the character's own
  inventory. Material in a floor crate reads as available, and the repair is then refused with
  nothing spent.
- **In MP, a result arriving after Cancel is dropped from the tally.** The repair itself still
  happened on the host.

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
`Place12BoxesInCarton` (`recipes_packing.txt:244`, `:332`). `Base.RadPinpointCarbonArrow` and
`Base.RadPinpointCarbonArrowPack` are `base:normal`, so both branches of `ItemUser` remove exactly the
counted items and the drainable trap above does not apply. **No `itemMapper`**: vanilla needs one
because a single recipe serves eleven calibres, and each of these has exactly one input type.

**The marble pouch pair copies them** (`slingshot.md`): `RadArcheryOpenMarblePouch` (1 pouch ->
20 `Base.RadMarble`) and `RadArcheryPackMarbles` (20 -> 1, `mode:destroy` on a `base:normal`
input), ungated, so the double-click works. So does the bearing pack pair (2026-10-26):
`RadArcheryOpenBallBearingPack` (1 pack -> 20 `Base.RadBallBearing`) and
`RadArcheryPackBallBearings` (20 -> 1).

## The Fletching tab

**The arrow chain is one crafting tab.** All 27 singles read `category = Fletching` -- the six
arrowhead recipes included -- and so do their generated Fast twins.
`BaseCraftingLogic.getCategoryList()` lists every loaded recipe's category with no hook of its own
(`BaseCraftingLogic.java:98-110`), so a tab exists exactly as long as one recipe names it. A
category moves the tab and nothing else: the forge filters on `Tags` alone, so Bodkin and Broadhead
stay forge-only. A typo is a silent extra tab, so `grep -c "category = Fletching,"` must sum to 27
over the two singles files (6 + 21) — **27 since the 2026-09-22 craftable bow ladder**, 23 before
it. `generate-bowyer-fast-recipes.py`'s `EXPECTED_COUNTS` holds the same split. Repair is a modal, not
a recipe, since 2026-09-29, so it adds nothing to the tab. **Since 2026-10-06 the tab also holds
`RigFirecrackerArrow`** from a third file, `RadArcheryFletchingSpecialRecipes.txt`, which that
count and `EXPECTED_COUNTS` deliberately do not include (below).

**Every recipe in the tab carries an `OnAddToMenu`/`OnTest` gate pair.** It decides whether the
slow, Fast or Shortcut version is shown -- `bowyer-magazines.md`. `OnAddToMenu` only hides the row,
and only the engine's client recipe lists read it (`ISRecipeScrollingListBox.lua:344-348`,
`ISTiledIconPanel.lua:193-198`). `OnTest` is the enforcement: `CraftRecipeManager.consumeInputItem`
tests each candidate item against it (`CraftRecipeManager.java:793`) -- engine Java, on every host
-- so `false` leaves every input row unmatched and the craft cannot be forced.

- **The gate must be a bare global.** `OnAddToMenu` resolves through `callLuaBool`, one flat
  `env.rawget(name)` (`LuaManager.java:4996-4999`, jar-confirmed), so a dotted `RadArchery.Gate`
  finds nothing. `OnTest`'s `getFunctionObject` would split the dot, but the `OnAddToMenu`
  lookup is the flatter one and decides; the two fields now take different names because their
  call shapes differ (`bowyer-magazines.md`).
- **The gate must never return `nil`.** `OnTestItem` returns `aBoolean != null && aBoolean`
  (`CraftRecipe.java:1026-1028`, jar-confirmed), so `nil` blocks a recipe that should be craftable.
- **A gate name that resolves to nothing fails the other way, as silently** -- `OnTestItem` falls
  through to `return true` (`:1032`) and the recipe is ungated. The `comm -23` gate-name check in
  `bowyer-magazines.md` must print nothing.

**Every Fletching-chain recipe has a generated Fast twin** (the
`RadArcheryFast*.txt` files, taught by The Nock & Fletch). After ANY edit to one of the two
source files, re-run `python tools/generate-bowyer-fast-recipes.py`, or the twin silently keeps
the old numbers; a new recipe also needs its slow gate pair and a `LearnedRecipes` entry.
`bowyer-magazines.md`.

### Special arrows — one version, magazine 3, and a binder row priced at 1

**`RigFirecrackerArrow`** (2026-10-06, verified in SP) turns a Fletched Arrow, a firecracker and a
binder into a `Base.RadFirecrackerArrow`, `time = 34`, `xpAward = Fletching:18` (the `TipArrow*`
figures), **no `SkillRequired`** — `NeedToBeLearn = true` plus magazine 3's
`RadArcheryBowyerSpecial*Gate` pair is the whole gate. It has **no Fast twin** and lives outside
the generator's two source files (`bowyer-magazines.md`).

- **The firecracker row is `[Base.Firecracker;Base.Firecracker_Crafted]` with `mode:destroy` and no
  `Prop` flag**: the item has `WorldStaticModel` only and no `StaticModel`, and the held-prop render
  reads `getStaticModel()`. Either firecracker makes the same arrow (`firecracker-arrow.md`).
- **The binder row is `item 1 [Base.DuctTape;Base.Scotchtape;Base.Twine]`, unprefixed, and carries
  no `mode:destroy`** (the drainable trap above). The row amount equals the dearest alternative:
  duct tape and twine cost one use each, and `Base.Scotchtape` is `base:normal`, which cannot be
  priced under one whole item — so the row is 1 and nothing takes an `N:` prefix. Verified: one use
  off the duct tape or twine, the whole Scotch tape. A mixed drainable/normal row at amount 1 has
  vanilla precedent (`recipes_electrical.txt:170`); the danger is amounts above 1, where `item N`
  means N uses of one alternative and N whole items of another.
- **Its leftover repairs to a plain Fletched Arrow**, never a Firecracker Arrow, because
  `BrokenToArrowKey` skips detonating rows (`firecracker-arrow.md`).

## Recipe display names

**`Recipes.json` is load-bearing for the crafting menu.** `CraftRecipe.Load` resolves a recipe's
display name via `Translator.getRecipeName` at parse time (`CraftRecipe.java:363`), which
returns the raw key on a miss (`Translator.java:560-571`). The mod shipped without the file
until 2026-08-06, so every recipe read as its raw key in-game (`CarveCrudeBow` rather than
"Carve Crude Bow"). **Add a key for every new recipe.**

**The tab label is `IGUI_CraftingCategories_Fletching` in `IG_UI.json`, not `Recipes.json`.** The
widget builds that key by upper-casing the category's first letter
(`ISWidgetRecipeCategories.lua:100`), so the category needs no space.

## Bow wood — the tier gate

**Only the crude bow takes a branch.** `CarveCrudeBow` takes `Base.TreeBranch2`; `CarveBow` and
`CarveFineBow` take **`Base.Sapling`** (changed 2026-08-26 — both took `Base.LargeBranch`
before). The two 2026-09-22 craftable bows extend the same rule rather than breaking it:
`MakeFiberglassBowStave` and `CraftHornBow` both take a `Base.Sapling` as the wood core, so every
bow above the crude tier is built on straight grain. A branch is knotty with twisting grain, which is what a crude bow *is* and what a bow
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
