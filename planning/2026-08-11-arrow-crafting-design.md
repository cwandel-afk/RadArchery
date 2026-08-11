# Design — Arrow crafting rework: realistic wood, a fletching tier, and three heads

Date: 2026-08-11
Status: approved, not yet implemented

Driven by post-release feedback on RadArchery v1.0. Arrow crafting is the single most
complained-about part of the mod, and the complaint is specific: **twigs are not a plausible
arrow shaft**. The same threads asked for fletching and for stone and bone heads.

Three changes, one coherent feature:

1. **The base arrow recipe is rebuilt around real wood** — plank, large branch, tree branch or
   scrap wood, each yielding a different number of arrows. Twigs are removed as an arrow
   source entirely.
2. **A fletching tier and three head tiers are added**, arranged as an upgrade chain, taking
   the mod from three arrows to six.
3. **Every new arrow gets a recovery sandbox option**, and two existing recovery defaults move
   to keep the ladder monotonic.

---

## 1. The ladder

```
  Plank        -> 4  \
  Large Branch -> 4   \
  Tree Branch  -> 3    >-- Carved Arrow
  Scrap Wood   -> 1   /        |
                             + feather or credit card
                               |
                               v
                        Fine Carved Arrow
                               |
        +----------------------+----------------------+
        |                      |                      |
   + Sharp Flint Flake    + Sharp Bone Fragment   + Scrap Metal
   + cordage              + cordage               + cordage
        |                      |                      |
        v                      v                      v
   Stone-Tipped           Bone-Tipped          Tipped Carved
```

`Carbon Hunting Arrow` remains loot-only and outside the craft chain, unchanged.

**Why an upgrade chain rather than standalone recipes per tier.** The wood-yield table is the
only thing that varies by wood type, and in a chain it lives in exactly one place — the four
base recipes. Standalone tiers would have multiplied it out to sixteen recipes, each restating
the yield, and any future change to the yield of a plank would have to be made in four places
that the audits cannot cross-check. The cost is that reaching a stone-tipped arrow takes three
craft actions instead of one. That is accepted.

**Why 1:1 batches on the upgrade recipes.** One shaft plus one feather makes one fletched
arrow; one fletched arrow plus one head makes one tipped arrow. This satisfies the requirement
that the extra ingredients scale with the recipe used — fletching a plank's four arrows costs
four feathers, a scrap-wood arrow costs one — without any per-wood duplication of the upgrade
recipes, and it never strands a player holding an odd number of shafts. The crafting panel's
repeat control handles bulk.

---

## 2. Recipes

Eight recipes in `42/media/scripts/crafting/RadArcheryBowRecipes.txt`. The existing
`CarveArrows` and `CarveTippedArrows` are **deleted** and replaced. Recipes are not saved
state and both were `NeedToBeLearn = false`, so removing them has no save impact.

All eight share `NeedToBeLearn = false`, `Tags = AnySurfaceCraft`,
`timedAction = SharpenStakeWood`, `category = Carving`, matching the three carved-bow recipes
already in that file.

### 2.1 Base tier — four recipes, no skill requirement

**`SkillRequired` is omitted entirely**, not set to `Carving:0`. Making a plain arrow out of a
stick is the one thing a survivor should be able to do on day one, and the carved-bow line
already covers skill progression at 1 / 4 / 9.

Each takes a sharp knife plus one piece of wood:

```
item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight],
item 1 [<wood>] mode:destroy flags[Prop2],
```

| Recipe | Wood item | Output | `time` | `xpAward` |
|---|---|---|---|---|
| `CarveArrowsPlank` | `Base.Plank` | 4 `Base.CarvedArrow` | 160 | `Carving:4` |
| `CarveArrowsLargeBranch` | `Base.LargeBranch` | 4 `Base.CarvedArrow` | 160 | `Carving:4` |
| `CarveArrowsTreeBranch` | `Base.TreeBranch2` | 3 `Base.CarvedArrow` | 120 | `Carving:3` |
| `CarveArrowsScrapWood` | `Base.UnusableWood` | 1 `Base.CarvedArrow` | 40 | `Carving:1` |

`Base.UnusableWood` is the item whose display name is "Scrap Wood"; `Base.TreeBranch2` is
"Tree Branch". Neither id is guessable from the in-game name.

Time and XP are both held at **40 time and 1 xp per arrow**, which is the rate the deleted
`CarveArrows` used (150 time / 5 xp for 5 arrows, rounded). No wood path is therefore a
better XP-per-second grind than another, and the mod's existing carving economy is unchanged.

`flags[Prop2]` on the wood is correct here and was correctly *absent* on the old recipe: these
inputs are a single held piece, where the old one was a stack of two twigs.

### 2.2 Fletch tier — one recipe

```
FletchArrow                     SkillRequired = Carving:1, time 60, xpAward = Carving:1
    item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight],
    item 1 [Base.CarvedArrow] mode:destroy flags[Prop2],
    item 1 [Base.ChickenFeather;Base.TurkeyFeather;Base.CreditCard;Base.CreditCard_Stolen] mode:destroy,
  outputs
    item 1 Base.FineCarvedArrow
```

**The feather input is an explicit item list, not `tags[base:feather]`, and this is forced.**
An input row is either a tag row or an item-list row; no vanilla recipe mixes the two forms,
and the credit cards carry no feather tag. Listing the four items covers both vanilla feathers
and both credit cards in one row. The trade-off is that feathers added by other mods will not
satisfy it — accepted, and worth knowing before someone "simplifies" this to a tag.

### 2.3 Head tier — three recipes

```
TipArrow<X>                     SkillRequired = Carving:1, time 70, xpAward = Carving:2
    item 1 [Base.FineCarvedArrow] mode:destroy flags[Prop2],
    item 1 [<head>] mode:destroy,
    item 1 [Base.Twine;Base.DentalFloss] mode:destroy,
  outputs
    item 1 <arrow>
```

| Recipe | Head item | Output |
|---|---|---|
| `TipArrowStone` | `Base.SharpedStone` | `Base.StoneTippedArrow` |
| `TipArrowBone` | `Base.SharpBoneFragment` | `Base.BoneTippedArrow` |
| `TipArrowMetal` | `Base.ScrapMetal` | `Base.TippedCarvedArrow` |

`Base.SharpedStone` is the item whose display name is "Sharp Flint Flake". There is no item
called a flint stake.

**Cordage costs one *use*, not one item.** `Base.Twine` and `Base.DentalFloss` are both
`base:drainable` with `UseDelta = 0.2`, so a full roll holds five uses. For a drainable input
the engine reads `input.getAmount()` directly as a use count —
`CraftRecipeManager.java:765-772` does `comboItem.setCurrentUses(getCurrentUses() - useAmount)`
— so `item 1` deducts one fifth of a roll and **one roll of twine hafts five heads.** This is
non-obvious and is the reason the count is 1 rather than something larger. It also means the
existing carved-bow recipes' `item 2 [Base.Twine]` consumes two fifths of a roll, not two
rolls; that is pre-existing and is not changed here.

Both cordage items share `UseDelta = 0.2`, so the two alternatives cost the same and the OR
row needs no special handling.

**The head recipes take no knife, deliberately.** Two reasons. Hafting a point onto a finished
shaft is a binding operation, not a carving cut. More concretely, `Base.SharpedStone` carries
the tag `base:sharpknife` — with a `tags[base:sharpknife] mode:keep` row present, a single
flint flake could plausibly satisfy both the tool row and the `mode:destroy` head row. Omitting
the row removes the ambiguity rather than depending on how the engine resolves it.

---

## 3. Items and ammo types

### 3.1 Three new item scripts

Each is a near-copy of the existing `TippedCarvedArrow` block and, like it, declares **no
`model` block of its own** — all six carved-line arrows share `model CarvedArrow`, defined in
`scripts/ammo/CarvedArrow.txt`. Redefining a model block of the same name in a second file
collides.

```
DisplayCategory  = Ammo,
Type             = Normal,
ItemType         = base:normal,
Icon             = HuntingArrow,
Weight           = 0.1,
count            = 1,
WorldStaticModel = CarvedArrow,
Tags             = base:ammo,
```

| Item | `DisplayName` | `Tooltip` | `MetalValue` |
|---|---|---|---|
| `Base.FineCarvedArrow` | Fine Carved Arrow | `Tooltip_FineCarvedArrow` | none |
| `Base.StoneTippedArrow` | Stone-Tipped Arrow | `Tooltip_StoneTippedArrow` | none |
| `Base.BoneTippedArrow` | Bone-Tipped Arrow | `Tooltip_BoneTippedArrow` | none |

No new art: all three reuse the shared `CarvedArrow` mesh, the existing 32×32
`Item_HuntingArrow.png` icon, and the existing `Base.NockedArrowCarved` off-hand display item.
Six arrows therefore look alike in the inventory and are told apart by name. Distinct art can
be added later per arrow without touching any other system.

### 3.2 Three new AmmoTypes — mandatory, and a crash if missed

`RadArcheryBow.lua` binds the live AmmoType from Lua, and an AmmoType with no
statically-declared item script has **no bullet-tracer config**, which the engine dereferences
with no null check on every shot (`IsoBulletTracerEffects.java:204`). That is a hard
game-down NPE on the arrow's first shot, not a warning. `AmmoType.register()` does not close
it and neither does `setAmmoType()`. See `CLAUDE.md`, "Key mechanics".

So each new arrow needs **both**:

- a line in `42/media/registries.lua`:
  ```lua
  AmmoType.register("radarchery:fine_carved_arrow",  "Base.FineCarvedArrow")
  AmmoType.register("radarchery:stone_tipped_arrow", "Base.StoneTippedArrow")
  AmmoType.register("radarchery:bone_tipped_arrow",  "Base.BoneTippedArrow")
  ```
- a parser-only registrar item in `scripts/ammo/RadArcheryTracerRegistrars.txt`, following the
  three already there: `Type = Normal`, `DisplayCategory = Ammo`, `Weight = 0.0`, an
  `AmmoType` field, and **never** the `base:fake_weapon` tag, which is the exact condition
  `Item.resolveItemTypes()` skips on.

---

## 4. Stats

### 4.1 `RadArchery.BowArrows`

The table gains a **new `hitBonus` field** and three rows. Two existing recovery values change.

| key | item | `minBonus` | `maxBonus` | `hitBonus` | `recoverChance` | `sandboxKey` |
|---|---|---|---|---|---|---|
| `carved` | `Base.CarvedArrow` | 0.00 | 0.00 | 0 | **25** (was 15) | `CarvedArrowRecovery` |
| `fine` | `Base.FineCarvedArrow` | 0.00 | 0.00 | 3 | 40 | `FineCarvedArrowRecovery` |
| `stone` | `Base.StoneTippedArrow` | 0.20 | 0.30 | 3 | 50 | `StoneTippedArrowRecovery` |
| `bone` | `Base.BoneTippedArrow` | 0.20 | 0.30 | 3 | 50 | `BoneTippedArrowRecovery` |
| `tipped` | `Base.TippedCarvedArrow` | 0.15 | 0.25 | 3 | **55** (was 35) | `TippedCarvedArrowRecovery` |
| `hunting` | `Base.CarbonHuntingArrow` | 0.30 | 0.50 | 5 | 90 | `HuntingArrowRecovery` |

All six keep `nockedDisplay = "Base.NockedArrowCarved"` except `hunting`, which keeps
`Base.NockedArrowHunting`.

**Why `tipped` moved from 35 to 55.** Recovery rises monotonically up the ladder, so it cannot
sit below `fine`'s 40. It lands above stone and bone because a metal shard survives an impact
that chips flint or snaps bone. The counterweight is damage: stone and bone out-damage metal,
because a knapped point is sharper and wider than a scrap shard. Urban players get durability,
rural players get damage — the two heads are a genuine choice rather than a strict ordering.

`carved` remains the 0.00 damage baseline every bow's `MinDamage`/`MaxDamage` was designed
against. Do not make it negative without restating every bow.

### 4.2 `hitBonus` is applied in `RadArcheryAiming.lua`, not `RadArcheryBow.lua`

This is load-bearing. Both handlers tick on the same bow instance every frame and only coexist
because they write **disjoint fields** — `RadArcheryAiming.lua` owns accuracy
(`HitChance`, `CriticalChance`, `MaxRange`), `RadArcheryBow.lua` owns damage and ammo binding.
Putting an accuracy term in the damage handler would have the two fighting over `HitChance` on
alternating ticks.

`scaleBow` currently computes:

```lua
weapon:setHitChance(math.floor(scaling.hitChance + scaling.hitChancePerLevel * level))
```

It gains the bound arrow's `hitBonus` as a third term. The arrow is resolved from
`weapon:getAmmoType()` through a **new `RadArchery.ArrowByItemKey` reverse map**, built once
in `RadArcheryRegistry.lua` from `BowArrows`, defaulting to a bonus of 0 when the type is
unrecognised or nothing is bound. The map is keyed by **item key**, not ammo id, because
`getAmmoType()` returns an AmmoType *object*: `at:getItemKey()` is the stable string identity,
and keying on the ammo id would miss on every tick with no error — the same silent-failure
class as the `AddItem` and `isLocalPlayer` overload bugs. The reset-then-apply shape is preserved: the base still comes
from `BowArcheryScaling`, never from the live weapon, so unbinding an arrow cleanly restores
the unbonused value.

Two consequences, both expected:

- **Hit chance caps at 95.** `CombatManager.java:2651` clamps `min(getHitChance(), 95)` before
  adding the perk modifier. `CompoundBowRed` already reaches the cap at Archery 9 and
  `CompoundBowHeavyRed` at Archery 8, so at high Archery the arrow bonus is absorbed by the
  clamp and does nothing. It matters most where it should: early, and on the carved bows.
- **A one-tick lag is possible.** If the aiming handler runs before `RadArcheryBow.lua` rebinds
  the AmmoType on an arrow switch, hit chance reflects the previous arrow for one frame.
  Harmless; not worth ordering the handlers to fix.

`archery-skill-audit.py`'s existing drift check compares `BowArcheryScaling` against the bow
*scripts*, so adding a runtime term does not disturb it.

### 4.3 Auto-bind order

`RadArchery.BowArrowPreference` becomes, best first:

```lua
{ "hunting", "stone", "bone", "tipped", "fine", "carved" }
```

The last entry remains the fallback, so `carved` must stay last.

---

## 5. Sandbox options

`42/media/sandbox-options.txt` gains three blocks and two edited defaults. All stay on
`page = RadArchery`, `type = integer`, `min = 0`, `max = 100`. All three of `min`, `max` and
`default` are mandatory: without them `CustomIntegerSandboxOption.parse` returns null and the
option is dropped with only a debug-log warning, which in game is indistinguishable from a
slider that does nothing.

| option | default |
|---|---|
| `RadArchery.CarvedArrowRecovery` | 15 → **25** |
| `RadArchery.FineCarvedArrowRecovery` | **40** (new) |
| `RadArchery.StoneTippedArrowRecovery` | **50** (new) |
| `RadArchery.BoneTippedArrowRecovery` | **50** (new) |
| `RadArchery.TippedCarvedArrowRecovery` | 35 → **55** |

Each default must equal its registry `recoverChance`; `archery-skill-audit.py` fails on drift.
The registry value is also the fallback `RadArchery.getRecoverChance` returns when the option
cannot be read — never 0, because a silent degrade to 0% recovery is unobservable in play.

---

## 6. Translations

All translation files load at **startup only**; `/reloadlua` does not re-read them, so testing
any of this needs a full restart.

- **`Recipes.json`** — remove `CarveArrows` and `CarveTippedArrows`; add `CarveArrowsPlank`,
  `CarveArrowsLargeBranch`, `CarveArrowsTreeBranch`, `CarveArrowsScrapWood`, `FletchArrow`,
  `TipArrowStone`, `TipArrowBone`, `TipArrowMetal`. `CraftRecipe.Load` resolves a recipe's
  display name at parse time and returns the raw key on a miss, so a missing key shows
  `TipArrowStone` in the crafting menu.
- **`ItemName.json`** — `ItemName_Base.FineCarvedArrow`, `..StoneTippedArrow`,
  `..BoneTippedArrow`.
- **`Tooltip.json`** — `Tooltip_FineCarvedArrow`, `Tooltip_StoneTippedArrow`,
  `Tooltip_BoneTippedArrow`, each matching the `Tooltip =` field on its item script.
- **`Sandbox.json`** — `Sandbox_FineCarvedArrowRecovery`, `Sandbox_StoneTippedArrowRecovery`,
  `Sandbox_BoneTippedArrowRecovery`, plus a `_tooltip` key for each. Tooltips must **not**
  restate the range: `getTooltip()` already appends min, max and default.

---

## 7. Loot

The three new arrows are **craft-only** and must appear in no distribution list, alongside the
three carved bows, the two existing carved arrows and the two `NockedArrow*` display items.
Their names are added to the craft-only exclusion set in `tools/loot-audit-offline.lua` so this
is asserted rather than assumed.

No loot weights change anywhere.

---

## 8. Verification

### 8.1 Offline audits

**Deferred by decision on 2026-08-11 — not run as part of this change.** The data edits below
were made to satisfy them, but verification is manual and in-game for this pass. Run them
before the next Workshop upload.

| Command | What it catches here |
|---|---|
| `python tools/tracer-config-audit.py` | A new AmmoType missing from `registries.lua` or lacking a registrar item. **This is the crash check.** |
| `python tools/archery-skill-audit.py` | A missing or malformed recovery option, a missing `Sandbox.json` key, or drift between an option default and its registry `recoverChance`. |
| `python tools/nocked-arrow-audit.py` | A `nockedDisplay` on a new row that does not resolve. |
| `luajit tools/loot-audit-offline.lua` | A new arrow accidentally reaching a loot list. |
| `python tools/icon-audit.py` | Expected to pass unchanged — all three reuse the existing 32×32 icon. |

`tracer-config-audit.py`, `archery-skill-audit.py` and `nocked-arrow-audit.py` all parse
`RadArchery.BowArrows` generically, so the three new rows are picked up with no changes to the
audits themselves. Only `loot-audit-offline.lua` needs editing.

### 8.2 In-game, after a full restart

Scripts, translations, `perks.txt` and `sandbox-options.txt` parse at startup only, so a
restart is required — `/reloadlua` proves nothing about any of this.

1. Spawn a plank, a large branch, a tree branch and scrap wood. Confirm four base recipes
   appear in the Carving tab **with no level requirement shown**, and that yields are 4 / 4 /
   3 / 1.
2. Confirm twigs no longer offer any arrow recipe.
3. Fletch one arrow with a feather and one with a credit card. Confirm both work and that
   neither the recipe names nor the item names render as raw keys.
4. Tip one arrow with each of flint, bone and scrap metal. Confirm a full roll of twine hafts
   five heads rather than being consumed whole.
5. **Fire every one of the three new arrows at least once.** A missing tracer config is a hard
   crash on first shot and nothing earlier in this list can detect it.
6. Confirm the RadArchery sandbox tab shows five recovery sliders with the new defaults.
7. Sanity-check the accuracy bonus on a carved bow at low Archery — the compound bows are at
   or near the 95 cap and will show little or nothing.

---

## 9. Decisions log

| Decision | Chosen | Why |
|---|---|---|
| Tier structure | Upgrade chain | Wood-yield table lives in one place; 8 recipes instead of 16 |
| Upgrade batch size | 1:1 | Extras scale with wood yield automatically; never strands an odd shaft |
| Existing `TippedCarvedArrow` | Folded in as a fourth head | Keeps the item for existing saves; removes its twigs recipe |
| Base-tier skill gate | None at all | Day-one craftable; the bow line already carries progression |
| Upper-tier skill gate | `Carving:1` | Material availability is the intended gate, not grinding |
| Twigs | Removed entirely | The actual complaint |
| Plank tool | Knife only, no saw | Keeps the four base recipes uniform |
| Head cordage | 1 use of twine or dental floss | User request; drainable, so a roll covers five |
| Head knife input | Omitted | Avoids `SharpedStone`'s `base:sharpknife` tag satisfying both rows |
| Fletching effect | Accuracy + recovery, new `hitBonus` field | "Feathers make it hit harder" was the same realism problem in a new coat |
| `hitBonus` handler | `RadArcheryAiming.lua` | Preserves the disjoint-fields invariant between the two per-tick handlers |
| Art for new arrows | Reuse carved mesh, icon and nocked display | Ships now; distinct art is additive later |
| Feather input form | Explicit item list | Tag and item-list rows cannot be mixed; credit cards carry no feather tag |

## 10. Rollback

Every change is additive or a value edit except the deletion of `CarveArrows` and
`CarveTippedArrows`. Reverting the commit restores both; recipes are not saved state, so no
save is affected. Players holding the three new arrow items after a rollback would hold items
with no script — they would vanish on load, the same accepted outcome as the removed compound
bows in 2026-08-06.
