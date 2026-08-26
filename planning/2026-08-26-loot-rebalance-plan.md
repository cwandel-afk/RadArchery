# Loot Rebalance and Arrow Packaging Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Raise every RadArchery loot weight and add two packaged arrow items (`CarbonArrowPack`, 12 arrows; `CarbonArrowCrate`, 5 packs) with open/re-pack recipes, guarded by a new arrow-supply invariant in the loot audit.

**Architecture:** Two new `base:normal` script items and four `Packing` craftRecipes, modelled on vanilla's `Bullets9mmBox` / `OpenBoxOfBullets50` pair. Loot weights are hand-edited in the existing four tables in `RadArcheryLoot.lua` — no new scaling layer. The guardrail lands *before* the numbers move: `RadArcheryLootAudit.lua` gains an arrow-equivalent supply check, because a packaging weight buys 12× or 60× the ammo a loose arrow's weight does and nothing in the repo can currently see that.

**Tech Stack:** Project Zomboid B42 item scripts (`.txt`), Lua 5.1 (Kahlua) for loot injection, LuaJIT and Python 3 for the offline audits, PowerShell + System.Drawing for placeholder icons.

**Spec:** `planning/2026-08-26-loot-rebalance-design.md` — read it alongside this plan.

## Global Constraints

- **No build step.** Changes are tested by running the offline audits; scripts, `perks.txt` and translations parse at game startup only.
- **Item IDs stay in `module Base`.** Both new items are `Base.CarbonArrowPack` and `Base.CarbonArrowCrate`.
- **Never verify loot by looting.** `addItem` returns silently on a misspelled list name. `luajit tools/loot-audit-offline.lua` is the arbiter for every number in this plan.
- **Icons must be exactly 32×32 PNG** at `42/media/textures/Item_<IconName>.png`, or `tools/icon-audit.py` fails (this is the giant-hotbar-icon bug from v1.0).
- **Neither new item may carry a `Tags` line** — in particular not `radarchery:arrow`, which would let packaging into the quiver and expose both items to every recipe in every installed mod.
- **A list shared with RadGunMod may not exceed 25% combined mod content.** `PawnShopGuns` is the binding list; RadArchery's total there must stay at or under **18.8**.
- **Lua is 5.1.** No `goto`, no integer division, no `#!` bit operators.
- **Every commit message ends with** the two trailer lines used by this repo:
  `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw`.
- **Work happens on branch `feat/loot-rebalance`**, already created, with the design doc committed as `a098176`.

### Correction to the spec, applied by this plan

The spec's *Translations* section says the six keys are needed "in EN and in CN, IT and PTBR or `tools/translation-audit.py` fails." **That is wrong and this plan does not do it.** `tools/translation-audit.py:27-28` reports a missing key in a non-EN language as an untranslated *count* that does not fail the audit — the engine falls back to English per key (`Translator.forLanguageStack`). What *is* a hard failure is a key present in a non-EN file but absent from EN (`:324-329`). So: **EN only.** Do not invent CN, IT or PTBR strings.

---

### Task 1: The two script items, their placeholder icons, and EN names

**Files:**
- Create: `42/media/scripts/ammo/RadArcheryArrowPacks.txt`
- Create: `42/media/textures/Item_CarbonArrowPack.png` (32×32)
- Create: `42/media/textures/Item_CarbonArrowCrate.png` (32×32)
- Modify: `42/media/lua/shared/Translate/EN/ItemName.json`
- Test: `tools/icon-audit.py`, `tools/item-tag-audit.py`, `tools/translation-audit.py`

**Interfaces:**
- Consumes: nothing.
- Produces: item full types `Base.CarbonArrowPack` and `Base.CarbonArrowCrate`, referenced by Tasks 2, 3, 4 and 5. Icon names `CarbonArrowPack` / `CarbonArrowCrate`.

- [ ] **Step 1: Write the failing test — create the item scripts that reference icons which do not exist yet**

Create `42/media/scripts/ammo/RadArcheryArrowPacks.txt`:

```
module Base
{
    /* Packaged carbon hunting arrows. Loot-only bulk, opened (and re-packed) with the
       Packing recipes in crafting/RadArcheryPackingRecipes.txt.

       NO Tags LINE, DELIBERATELY. A tag is a promise to every recipe in every installed
       mod -- see .claude/rules/item-tags.md and the vanilla GatherGunpowder recipe that
       once ate our arrows. In particular NOT radarchery:arrow: AcceptItemFunction.
       RadArchery_Quiver admits that tag and nothing else, so a pack cannot be stuffed
       into a quiver. Open it first, then fill the quiver. That is the intended flow, not
       an oversight.

       PACKED IS LIGHTER THAN LOOSE, which is vanilla's own convention and the only thing
       that makes re-packing worth doing: 50 x Bullets9mm = 1.0 against Bullets9mmBox 0.8,
       100 x Nails = 5.0 against NailsBox 2.0. Twelve arrows loose weigh 0.60 against this
       pack's 0.5; sixty weigh 3.00 against the crate's 2.0.

       WorldStaticModel points at VANILLA parcels, which are declared model blocks in the
       shipped install. This is the interim: the authored meshes land in a later pass and
       these two lines flip to CarbonArrowPack / CarbonArrowCrate then. See
       planning/2026-08-26-loot-rebalance-design.md, "Art handoff". */

    item CarbonArrowPack
    {
        DisplayCategory   = Ammo,
        Type              = Normal,
        ItemType          = base:normal,
        DisplayName       = Pack of Carbon Hunting Arrows,
        Icon              = CarbonArrowPack,
        Weight            = 0.5,
        MetalValue        = 3.6,
        WorldStaticModel  = Parcel_Small,
        DoubleClickRecipe = RadArcheryOpenArrowPack,
    }

    item CarbonArrowCrate
    {
        DisplayCategory   = Ammo,
        Type              = Normal,
        ItemType          = base:normal,
        DisplayName       = Crate of Carbon Hunting Arrows,
        Icon              = CarbonArrowCrate,
        Weight            = 2.0,
        MetalValue        = 18.0,
        WorldStaticModel  = Parcel_Ammo_Medium,
        DoubleClickRecipe = RadArcheryOpenArrowCrate,
    }
}
```

- [ ] **Step 2: Run the icon audit to verify it fails**

Run: `python tools/icon-audit.py`
Expected: FAIL, naming `Item_CarbonArrowPack.png` and `Item_CarbonArrowCrate.png` as missing. If it passes, the item file was not saved where the audit scans (`42/media/scripts/`).

- [ ] **Step 3: Generate the two placeholder icons**

Neither PIL nor ImageMagick exists in this environment; `System.Drawing` is what `tools/resize-icons.ps1` and `tools/sync-workshop.ps1` already use. Run from the repo root:

```powershell
Add-Type -AssemblyName System.Drawing
$colors = @{
    'CarbonArrowPack'  = @(150, 110, 65)
    'CarbonArrowCrate' = @(120, 85, 50)
}
foreach ($name in $colors.Keys) {
    $c = $colors[$name]
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
    $fill = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, $c[0], $c[1], $c[2]))
    $pen  = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 60, 42, 24)), 2
    $g.FillRectangle($fill, 4, 8, 24, 17)
    $g.DrawRectangle($pen, 4, 8, 24, 17)
    $g.Dispose()
    $bmp.Save((Join-Path (Get-Location) "42\media\textures\Item_$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    $fill.Dispose(); $pen.Dispose()
}
```

These are explicitly temporary — the authored art replaces them at the same two paths with no script change.

- [ ] **Step 4: Run the icon audit to verify it passes**

Run: `python tools/icon-audit.py`
Expected: PASS, with the icon count risen by two and both new files reported at 32×32.

- [ ] **Step 5: Add the two EN item names**

In `42/media/lua/shared/Translate/EN/ItemName.json`, after the `"Base.CarbonHuntingArrow"` entry, add:

```json
    "Base.CarbonArrowPack": "Pack of Carbon Hunting Arrows",
    "Base.CarbonArrowCrate": "Crate of Carbon Hunting Arrows",
```

Keys are the item's **full type** and nothing else — `Translator.getItemNameFromFullType` does a bare `map.get(fullType)`, so a key written `ItemName_Base.CarbonArrowPack` silently falls back to the script's `DisplayName` and looks correct in English while breaking every other language.

- [ ] **Step 6: Run the remaining audits**

Run: `python tools/translation-audit.py` — Expected: PASS (non-EN languages report 2 more untranslated keys each; that is a count, not a failure).
Run: `python tools/item-tag-audit.py` — Expected: PASS, unchanged; the new items carry no tags so no recipe can reach them.

- [ ] **Step 7: Commit**

```bash
git add 42/media/scripts/ammo/RadArcheryArrowPacks.txt \
        42/media/textures/Item_CarbonArrowPack.png \
        42/media/textures/Item_CarbonArrowCrate.png \
        42/media/lua/shared/Translate/EN/ItemName.json
git commit -m "feat(radarchery): add the arrow pack and arrow crate items

Two base:normal items holding 12 and 60 arrows. No Tags line on purpose:
radarchery:arrow would admit packaging into the quiver, and any tag is a
promise to every recipe in every installed mod.

Icons are placeholders at the final paths; WorldStaticModel points at
vanilla parcels until the authored meshes land.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"
```

---

### Task 2: The four packing recipes

**Files:**
- Create: `42/media/scripts/crafting/RadArcheryPackingRecipes.txt`
- Modify: `42/media/lua/shared/Translate/EN/Recipes.json`
- Test: `tools/recipe-consumption-audit.py`, `tools/translation-audit.py`

**Interfaces:**
- Consumes: `Base.CarbonArrowPack`, `Base.CarbonArrowCrate` from Task 1; `Base.CarbonHuntingArrow` which already exists.
- Produces: recipe names `RadArcheryOpenArrowPack`, `RadArcheryOpenArrowCrate`, `RadArcheryPackArrows`, `RadArcheryPackArrowCrate`. The first two are already referenced by the `DoubleClickRecipe` lines written in Task 1 — the spellings must match exactly.

- [ ] **Step 1: Write the failing test — confirm the recipe audit currently sees no packing recipes**

Run: `python tools/recipe-consumption-audit.py`
Expected: PASS, and its per-recipe output lists only the existing bow, arrow and quiver recipes — no `RadArcheryOpenArrowPack`. Note the recipe count; it must rise by four in Step 4. This is the baseline the next steps move.

- [ ] **Step 2: Create the recipe file**

Create `42/media/scripts/crafting/RadArcheryPackingRecipes.txt`:

```
module Base
{
    /* Opening and re-packing arrow packaging. Modelled on vanilla's ammo pair --
       craftRecipe OpenBoxOfBullets50 (recipes_ammunition.txt:20) and OpenCarton12 /
       Place12BoxesInCarton (recipes_packing.txt:244, :332).

       NO itemMapper. Vanilla needs one because a single recipe serves eleven calibres;
       each of these has exactly one input type, so a mapper would be four lines of
       indirection restating what the inputs block already says.

       NO SkillRequired, no crafting station, no magazine. Vanilla's own open-box recipes
       have none either -- opening a box is not a skill. NeedToBeLearn = false matches the
       rest of this mod's recipes and keeps them visible in the Packing tab from level 1.

       mode:destroy IS CORRECT HERE, unlike on a cordage row. The trap documented in
       .claude/rules/arrow-crafting.md is specific to DRAINABLES, where mode:destroy runs
       an unconditional RemoveItem AFTER the use deduction and eats the remaining uses.
       Base.CarbonHuntingArrow and Base.CarbonArrowPack are base:normal, so both branches
       of ItemUser remove exactly the counted items. flags[ItemCount] is a no-op for a
       base:normal input and is carried to match vanilla's PackBeerBottles. */

    craftRecipe RadArcheryOpenArrowPack
    {
        timedAction   = OpenAmmoBox,
        time          = 15,
        category      = Packing,
        recipeGroup   = OpenBox,
        NeedToBeLearn = false,
        Tags          = InHandCraft;CanBeDoneInDark,
        inputs
        {
            item 1 [Base.CarbonArrowPack] flags[AllowFavorite;InheritFavorite],
        }
        outputs
        {
            item 12 Base.CarbonHuntingArrow,
        }
    }

    craftRecipe RadArcheryOpenArrowCrate
    {
        timedAction   = UnPackBox,
        time          = 100,
        category      = Packing,
        recipeGroup   = OpenBox,
        NeedToBeLearn = false,
        Tags          = InHandCraft;CanBeDoneInDark,
        inputs
        {
            item 1 [Base.CarbonArrowCrate] flags[AllowFavorite;InheritFavorite],
        }
        outputs
        {
            item 5 Base.CarbonArrowPack,
        }
    }

    craftRecipe RadArcheryPackArrows
    {
        timedAction   = PackingBox,
        time          = 80,
        category      = Packing,
        NeedToBeLearn = false,
        Tags          = InHandCraft;CanBeDoneInDark,
        inputs
        {
            item 12 [Base.CarbonHuntingArrow] mode:destroy flags[AllowFavorite;InheritFavorite;ItemCount],
        }
        outputs
        {
            item 1 Base.CarbonArrowPack,
        }
    }

    craftRecipe RadArcheryPackArrowCrate
    {
        timedAction   = PackingBox,
        time          = 80,
        category      = Packing,
        NeedToBeLearn = false,
        Tags          = InHandCraft;CanBeDoneInDark,
        inputs
        {
            item 5 [Base.CarbonArrowPack] mode:destroy flags[AllowFavorite;InheritFavorite;ItemCount],
        }
        outputs
        {
            item 1 Base.CarbonArrowCrate,
        }
    }
}
```

- [ ] **Step 3: Add the four EN recipe names**

In `42/media/lua/shared/Translate/EN/Recipes.json`, add before the closing brace (add a comma to the current last entry, `"SewLeatherQuiver"`):

```json
    "SewLeatherQuiver": "Sew Leather Quiver",
    "RadArcheryOpenArrowPack": "Open Pack of Carbon Arrows",
    "RadArcheryOpenArrowCrate": "Open Crate of Carbon Arrows",
    "RadArcheryPackArrows": "Pack Carbon Arrows",
    "RadArcheryPackArrowCrate": "Pack Crate of Carbon Arrows"
```

- [ ] **Step 4: Run the audits to verify they pass**

Run: `python tools/recipe-consumption-audit.py`
Expected: PASS, recipe count four higher than the Step 1 baseline, all four new recipes listed, every `Base.*` id resolving to a script item. A failure naming an unresolvable id means a typo in an item name — ids are case sensitive.

Run: `python tools/translation-audit.py`
Expected: PASS.

Run: `python tools/icon-audit.py` and `python tools/item-tag-audit.py`
Expected: PASS, both unchanged.

- [ ] **Step 5: Commit**

```bash
git add 42/media/scripts/crafting/RadArcheryPackingRecipes.txt \
        42/media/lua/shared/Translate/EN/Recipes.json
git commit -m "feat(radarchery): open and re-pack recipes for arrow packaging

Four Packing recipes modelled on vanilla OpenBoxOfBullets50 and
OpenCarton12. mode:destroy is correct on these rows because both inputs
are base:normal -- the drainable trap in arrow-crafting.md does not
apply.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"
```

---

### Task 3: The arrow-equivalent supply invariant

This task lands **before** any weight changes, so the guardrail exists before the numbers it guards move.

**Files:**
- Modify: `42/media/lua/server/item/RadArcheryLootAudit.lua`
- Modify: `tools/loot-audit-offline.lua`
- Test: `luajit tools/loot-audit-offline.lua`

**Interfaces:**
- Consumes: `Base.CarbonArrowPack` / `Base.CarbonArrowCrate` from Task 1 (referenced by name only; the check reads the live distribution tables, so it works before Task 4 injects anything).
- Produces: `RadArchery.containerChance(weight, rolls)` exported from `RadArcheryLootAudit.lua`, used by Task 5's doc dump. Signature: takes a weight (number) and an optional roll count (number, default 1), returns a probability in `0..1`.

- [ ] **Step 1: Write the failing tests — two new negative tests in the offline harness**

In `tools/loot-audit-offline.lua`, immediately after the existing `"a list swamped past 25% mod content"` check (the last one before the `print("")` / RESULT block), add:

```lua
allOk = check("packaged arrows flooding a list's ammo supply",
    appendThenRemove(pdl.ShelfGeneric.items, "Base.CarbonArrowPack", 3)) and allOk
allOk = check("packaged arrows in a list holding no loose arrows",
    appendThenRemove(pdl.GunStoreCases.items, "Base.CarbonArrowPack", 1)) and allOk
```

Both are chosen so that **only** the new check can catch them. The first adds 36 arrow-equivalents to a list whose loose weight is well under 1, while adding just 3 weight — nowhere near the 25% crowding threshold, and the crowding check reads the injection log, which this mutation does not touch. The second targets `GunStoreCases`, which the mod injects nothing into, so no other check looks at it.

- [ ] **Step 2: Run the harness to verify the new tests fail**

Run: `luajit tools/loot-audit-offline.lua`
Expected: `RESULT: FAIL`, with the two new lines reading `*** MISSED ***` and every pre-existing line still reading `detected`. Exit code 1.

If either new line already says `detected`, stop — something *else* is failing on those mutations and the test would prove nothing about the code you are about to write.

- [ ] **Step 3: Add the payload constants to the audit**

In `42/media/lua/server/item/RadArcheryLootAudit.lua`, after the `NO_WEAPONS_LIST` declaration and before `local function say(msg)`, add:

```lua
-- Arrow payload per item, for the supply invariant below. Written out here rather than
-- imported from RadArcheryLoot.lua for the same reason as every other expectation in this
-- file: a check that reads its numbers from the code under test passes no matter what that
-- code does.
local ARROW_PAYLOAD = {
    CarbonHuntingArrow = 1,
    CarbonArrowPack    = 12,
    CarbonArrowCrate   = 60,
}

-- A list may not deliver more than this multiple of its LOOSE arrow weight once packaging
-- payload is counted. At the shipped weights the worst ratio is 3.5, so this leaves real
-- margin without being vacuous.
local SUPPLY_CEILING = 5
```

- [ ] **Step 4: Export `containerChance` for Task 5**

In the same file, immediately after the `local function containerChance(weight, rolls)` definition ends, add:

```lua
-- Exported so tools/loot-audit-offline.lua can print the player-facing loot table without
-- restating this formula. A second copy of it would drift from this one silently.
RadArchery.containerChance = containerChance
```

- [ ] **Step 5: Add the supply check to `RadArchery.auditLoot()`**

In `RadArchery.auditLoot()`, insert this block immediately after the per-list crowding `for` loop ends and **before** the `-- Negative check: craft-only and render-only items` comment:

```lua
    -- ARROW-EQUIVALENT SUPPLY. A weight buys its item -- but a PACK's weight buys twelve
    -- arrows and a CRATE's buys sixty, so a packaging weight that reads as rare on the
    -- table can quietly multiply a list's ammo supply. Nothing else in this file can see
    -- that: crowding counts weight, not payload, so a flooded list and a correct one look
    -- identical from every angle except playing for a week. Setting a pack to "half the
    -- loose arrow rate" would multiply a list's supply by about nine.
    say("--------------------------------------------")
    say("Arrow-equivalent supply per list (loose + 12x pack + 60x crate):")
    for _, listName in ipairs(sortedKeys(ProceduralDistributions.list)) do
        local list = ProceduralDistributions.list[listName]
        if type(list) == "table" and list.items then
            local loose, supply = 0, 0
            for bareType, payload in pairs(ARROW_PAYLOAD) do
                for _, w in ipairs(weightsOf(list.items, "Base." .. bareType)) do
                    supply = supply + w * payload
                    if payload == 1 then loose = loose + w end
                end
            end
            if supply > 0 then
                if loose == 0 then
                    fail(listName .. " carries packaged arrows but no loose ones --"
                        .. " packaging rides alongside the arrow it packages, never alone")
                else
                    if supply > SUPPLY_CEILING * loose then
                        fail(string.format("%s delivers %.1f arrow-equivalents against a"
                            .. " loose weight of %.2f (%.1fx, ceiling %dx) -- lower the pack"
                            .. " or crate weight", listName, supply, loose,
                            supply / loose, SUPPLY_CEILING))
                    end
                    say(string.format("  %-28s loose %5.2f  supply %6.2f  ratio %4.2fx",
                        listName, loose, supply, supply / loose))
                end
            end
        end
    end
```

Note it reads the **live tables**, not the injection log — that is what makes it catch an arrow weight added by any route, including another mod's injection into the same list.

- [ ] **Step 6: Run the harness to verify the new tests pass**

Run: `luajit tools/loot-audit-offline.lua`
Expected: `RESULT: PASS`, exit code 0, with all twelve negative tests reading `detected`, and a new "Arrow-equivalent supply per list" section listing the ~31 lists that currently carry arrows, every ratio exactly `1.00x` (no packaging is injected yet — that is Task 4).

- [ ] **Step 7: Commit**

```bash
git add 42/media/lua/server/item/RadArcheryLootAudit.lua tools/loot-audit-offline.lua
git commit -m "test(radarchery): fail on arrow supply flooded by packaging payload

A weight buys its item, but a pack's weight buys twelve arrows and a
crate's sixty, so packaging can multiply a list's ammo supply while
looking rare on the table. Crowding counts weight, not payload, and
could never see it.

Two negative tests, both chosen so only this check can catch them.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"
```

---

### Task 4: The loot rebalance and packaging injection

**Files:**
- Modify: `42/media/lua/server/item/RadArcheryLoot.lua`
- Test: `luajit tools/loot-audit-offline.lua`

**Interfaces:**
- Consumes: `Base.CarbonArrowPack` / `Base.CarbonArrowCrate` (Task 1); the supply invariant (Task 3).
- Produces: the shipped weights. Task 5 reads them back out of the audit.

- [ ] **Step 1: Replace the four weight tables**

In `42/media/lua/server/item/RadArcheryLoot.lua`, replace the body of `BOW_LISTS` with these values, keeping every existing comment line in place:

```lua
    Hunter = 12, HuntingLockers = 12,
    RangerStorageGuns = 8, RangerLockers = 6, RangerDesk = 3,
    PawnShopGuns = 6, PawnShopGunsSpecial = 6, GunStoreGuns = 6, GunStoreRifles = 5,
    ClosetSportsEquipment = 6, CrateSports = 4,
    CampingLockers = 4, CrateCamping = 4,
    SurvivalGear = 2.25, PlankStashGun = 2.25, DrugShackWeapons = 1.1,
    FirearmWeapons = 1.9, FirearmWeapons_Mid = 2.25, FirearmWeapons_Late = 3,
    GarageFirearms = 2.25,
    GarageCarpentry = 0.45, GarageMechanics = 0.45, GarageMetalwork = 0.45, GarageTools = 0.45,
    ShelfGeneric = 0.45, OtherGeneric = 0.45, Locker = 0.45, CrateRandomJunk = 0.45,
```

Add this note directly above the `PawnShopGuns` line, because the number is not derivable from the pattern:

```lua
    -- PawnShopGuns is the ONE list that does not get the full themed x2, and it is not a
    -- taste call: RadGunMod already holds 36.2 weight there against vanilla's 165.0, and
    -- tools/loot-audit-offline.lua:179-181 HARD FAILS a shared list over 25% combined mod
    -- content. That caps RadArchery's total in this list at 18.8. At x1.5 the list lands
    -- at 23.8% combined; at x2 it computes to 24.6% -- passing today and breaking the
    -- first time RadGunMod touches this list. Do not raise it without lowering a
    -- RadGunMod weight in the sibling repo first.
```

Replace `ARROW_LISTS` with:

```lua
    Hunter = 6.4, HuntingLockers = 6.4,
    RangerStorageGuns = 3.2, RangerLockers = 3.2, RangerDesk = 1.6,

    GunStoreMagsAmmo = 4.8, GunStoreAmmunition = 3.2, GunStoreAccessories = 3.2,
    GunStoreGuns = 1.6, GunStoreRifles = 1.6,
    PawnShopGuns = 3.2, PawnShopGunsSpecial = 2.4,

    ClosetSportsEquipment = 2.4, CrateSports = 1.6,
    CampingLockers = 2.4, CrateCamping = 2.4, SurvivalGear = 2.4,

    PlankStashGun = 1.6, DrugShackWeapons = 0.8,
    FirearmWeapons = 1.2, FirearmWeapons_Mid = 1.2, FirearmWeapons_Late = 1.6,

    GarageFirearms = 1.2,
    GarageCarpentry = 0.4, GarageMechanics = 0.4, GarageMetalwork = 0.4, GarageTools = 0.4,

    ShelfGeneric = 0.4, OtherGeneric = 0.4, Locker = 0.4, CrateRandomJunk = 0.4,
```

Replace `QUIVER_LISTS` with:

```lua
    Hunter = 6.5, HuntingLockers = 6.5,
    RangerStorageGuns = 3.9, RangerLockers = 3.9,
    ClosetSportsEquipment = 3.9, CrateSports = 2.6,
    PawnShopGuns = 2.6, GunStoreAccessories = 2.6,
    CampingLockers = 1.95, CrateCamping = 1.95, SurvivalGear = 1.95,
```

Replace `OUTFIT_BOWS` with:

```lua
    Outfit_Hunter = 2.25, Outfit_Ghillie = 1.5,
    Outfit_Ranger = 1.1, Outfit_Camper = 0.75, Outfit_Backpacker = 0.6,
    Outfit_Survivalist = 0.75, Outfit_Survivalist_Mid = 0.75, Outfit_Survivalist_Late = 0.75,
    Outfit_Survivalist02 = 0.75, Outfit_Survivalist02_Mid = 0.75, Outfit_Survivalist02_Late = 0.75,
    Outfit_Survivalist03 = 0.75, Outfit_Survivalist03_Mid = 0.75, Outfit_Survivalist03_Late = 0.75,
    Outfit_Survivalist04 = 0.75, Outfit_Survivalist04_Mid = 0.75, Outfit_Survivalist04_Late = 0.75,
    Outfit_Survivalist05 = 0.75, Outfit_Survivalist05_Mid = 0.75, Outfit_Survivalist05_Late = 0.75,
    Outfit_Redneck = 0.45, Outfit_Farmer = 0.45,
```

Replace `OUTFIT_ARROWS` with:

```lua
    Outfit_Hunter = 10.4, Outfit_Ghillie = 6.5,
    Outfit_Ranger = 5.2, Outfit_Camper = 2.6, Outfit_Backpacker = 1.95,
    Outfit_Survivalist = 2.6, Outfit_Survivalist_Mid = 2.6, Outfit_Survivalist_Late = 2.6,
    Outfit_Survivalist02 = 2.6, Outfit_Survivalist02_Mid = 2.6, Outfit_Survivalist02_Late = 2.6,
    Outfit_Survivalist03 = 2.6, Outfit_Survivalist03_Mid = 2.6, Outfit_Survivalist03_Late = 2.6,
    Outfit_Survivalist04 = 2.6, Outfit_Survivalist04_Mid = 2.6, Outfit_Survivalist04_Late = 2.6,
    Outfit_Survivalist05 = 2.6, Outfit_Survivalist05_Mid = 2.6, Outfit_Survivalist05_Late = 2.6,
    Outfit_Redneck = 1.3, Outfit_Farmer = 1.3,
```

- [ ] **Step 2: Add the two packaging tables**

Insert directly after the `ARROW_LISTS` table:

```lua
-- ---------------------------------------------------------------------------
-- Packaged arrows
--
-- WEIGHT IS NOT SUPPLY HERE. A pack is twelve arrows and a crate is sixty, so a pack's
-- weight buys twelve times the ammo the same weight of loose arrows buys. Every number
-- below is derived from a SUPPLY target, never from how often it feels right to find one:
-- 0.14 x the list's loose arrow weight is what lands total supply at ~2.7x the pre-2026-08-26
-- figure, with the crate at pack/12. Setting a pack to "half the arrow rate" would have
-- multiplied a list's ammo supply by about nine.
--
-- This mirrors vanilla, which ships NO loose rounds in any container at all --
-- "Bullets9mm", appears zero times in ProceduralDistributions.lua -- and weights a box of
-- 50 at 30 against a carton of 600 at 1 (:25918-25947), so the bulk container is 30x rarer
-- and delivers LESS total ammo than the boxes do.
--
-- RadArcheryLootAudit.lua enforces the ceiling: supply may not exceed 5x a list's loose
-- arrow weight, and packaging may never appear in a list with no loose arrows.
-- ---------------------------------------------------------------------------

local PACK_LISTS = {
    Hunter = 0.9, HuntingLockers = 0.9,
    RangerStorageGuns = 0.45, RangerLockers = 0.45, RangerDesk = 0.22,

    GunStoreMagsAmmo = 0.65, GunStoreAmmunition = 0.45, GunStoreAccessories = 0.45,
    GunStoreGuns = 0.22, GunStoreRifles = 0.22,
    PawnShopGuns = 0.45, PawnShopGunsSpecial = 0.35,

    ClosetSportsEquipment = 0.35, CrateSports = 0.22,
    CampingLockers = 0.35, CrateCamping = 0.35, SurvivalGear = 0.35,

    PlankStashGun = 0.22, DrugShackWeapons = 0.11,
    FirearmWeapons = 0.17, FirearmWeapons_Mid = 0.17, FirearmWeapons_Late = 0.22,

    GarageFirearms = 0.17,
    GarageCarpentry = 0.06, GarageMechanics = 0.06, GarageMetalwork = 0.06, GarageTools = 0.06,

    ShelfGeneric = 0.06, OtherGeneric = 0.06, Locker = 0.06, CrateRandomJunk = 0.06,
}

-- A crate is shipping stock, not personal kit, so it is DELIBERATELY absent from the
-- garage and generic-household lists a pack reaches, from PawnShopGuns (no headroom left
-- under the combined ceiling -- see the BOW_LISTS note), and from every zombie outfit: a
-- corpse yields a trickle, never a carton.
local CRATE_LISTS = {
    Hunter = 0.08, HuntingLockers = 0.08,
    RangerStorageGuns = 0.04, RangerLockers = 0.04,

    GunStoreMagsAmmo = 0.05, GunStoreAmmunition = 0.04, GunStoreAccessories = 0.04,
    GunStoreGuns = 0.02, GunStoreRifles = 0.02,
    PawnShopGunsSpecial = 0.03,

    ClosetSportsEquipment = 0.03, CrateSports = 0.02,
    CampingLockers = 0.03, CrateCamping = 0.03, SurvivalGear = 0.03,
}
```

- [ ] **Step 3: Inject them**

In `injectLoot()`, add the two calls after the existing `addFlat("CarbonHuntingArrow", ARROW_LISTS)` line:

```lua
    addFlat("CarbonArrowPack", PACK_LISTS)
    addFlat("CarbonArrowCrate", CRATE_LISTS)
```

Leave the `addOutfitFlat` calls untouched — neither packaging item reaches an outfit.

- [ ] **Step 4: Run the audit**

Run: `luajit tools/loot-audit-offline.lua`
Expected: `RESULT: PASS`, exit 0. Check these specific figures in the output before moving on:

- `Base.CompoundBowBlack` container **best ~3.6%** in `HuntingLockers` (was 1.79%).
- The supply section's **worst ratio is 3.50x**, on `ClosetSportsEquipment`, `CampingLockers`, `CrateCamping`, `SurvivalGear` and `PawnShopGunsSpecial`; `HuntingLockers` reads `3.44x`; the garage and generic lists read `2.80x`.
- Combined crowding: `PawnShopGuns` at **~23.8%**, and `worst combined share` at or under that. Anything over 25% is a hard failure and means a weight above was mistyped.
- All twelve negative tests still `detected`.

If the supply check fires, a `PACK_LISTS` or `CRATE_LISTS` entry is too high relative to its `ARROW_LISTS` sibling — fix the packaging number, never the ceiling.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/server/item/RadArcheryLoot.lua
git commit -m "balance(radarchery): raise every spawn weight, add packaged arrows

Bows x2 in the hunting, ranger, retail, sports and camping lists and
x1.5 elsewhere -- any compound bow in a hunting locker goes ~19% to
~35%. Quivers and zombie-carried gear up modestly.

Arrows follow vanilla's shape instead: loose weights drop to x0.8 while
packs and crates carry the supply, which nets ~2.7x the arrows found.
PawnShopGuns is capped at x1.5 by the combined-with-RadGunMod ceiling.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"
```

---

### Task 5: Regenerate the player-facing loot tables

`docs/loot-table.csv` (48 rows) and `docs/loot-table-discord.md` (10 Discord messages) quote per-container percentages that Task 4 invalidated wholesale. They are hand-maintained, so this task first makes the numbers dumpable rather than hand-computed.

**Files:**
- Modify: `tools/loot-audit-offline.lua`
- Modify: `docs/loot-table.csv`
- Modify: `docs/loot-table-discord.md`
- Test: `luajit tools/loot-audit-offline.lua`

**Interfaces:**
- Consumes: `RadArchery.containerChance(weight, rolls)` from Task 3; the shipped weights from Task 4.
- Produces: an env-gated CSV dump on stdout. No code depends on it.

- [ ] **Step 1: Add the dump to the offline tool**

In `tools/loot-audit-offline.lua`, immediately before the `-- Negative tests` section (the `print("")` followed by `print("Negative tests (each must be detected):")`), add:

```lua
-- Player-facing loot table dump. docs/loot-table.csv and docs/loot-table-discord.md quote
-- per-container percentages, and hand-computing them is how those two files drift from
-- what the mod actually ships. Uses the audit's own containerChance so there is exactly
-- one copy of the formula.
--
--   RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua
if os.getenv("RADARCHERY_LOOT_DUMP") then
    print("")
    print("scope,list,item,weight,chance_percent")
    for _, entry in ipairs(_G.__RADARCHERY_LOOT_LOG) do
        if entry.listExists then
            local list
            if entry.scope == "outfit" then
                list = Distributions[1].all[entry.list]
            else
                list = ProceduralDistributions.list[entry.list]
            end
            print(string.format("%s,%s,%s,%s,%.4f", entry.scope, entry.list, entry.item,
                tostring(entry.weight),
                RadArchery.containerChance(entry.weight, list.rolls) * 100))
        end
    end
end
```

- [ ] **Step 2: Verify the dump runs and the audit still passes**

Run: `luajit tools/loot-audit-offline.lua`
Expected: `RESULT: PASS`, and **no** CSV lines (the env var is unset — the dump must not pollute the normal run).

Run: `RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua`
Expected: `RESULT: PASS` plus a CSV block. Spot-check that `container,HuntingLockers,Base.CompoundBowBlack` shows a weight of `1.5` — the normal tier's 12 divided by 8 colours — and a chance near `3.6`. `Base.CompoundBowHeavyBlack` is half that weight, `0.75`.

- [ ] **Step 3: Regenerate `docs/loot-table.csv`**

Capture the dump to a scratch file and rewrite the CSV from it:

```bash
RADARCHERY_LOOT_DUMP=1 luajit tools/loot-audit-offline.lua \
  > "C:/Users/cwand/AppData/Local/Temp/claude/C--Users-cwand-Zomboid-mods-RadArchery/scratch-loot-dump.txt"
```

(Any scratch path outside the repo works; `$TMPDIR` is not set in this environment's Git Bash.)

Keep the existing column layout and the existing "Craft only" rows at the bottom verbatim. Update, for every existing row, the six percentage columns (`Any compound bow %`, `Standard compound %`, `Heavy compound %`, `One exact colour, standard %`, `One exact colour, heavy %`, `Carbon Hunting Arrow %`) from the dump, and add **two new columns** after `Carbon Hunting Arrow %`:

- `Arrow pack (12) %` — the `Base.CarbonArrowPack` chance for that list, blank where the list has none.
- `Arrow crate (60) %` — the `Base.CarbonArrowCrate` chance, blank where the list has none.

`Any compound bow %` is not in the dump directly — compute it as `100 × (1 − Π(1 − chance_i/100))` over all sixteen bow variants in that list, or read it off the audit's own `any mod item` figure only if no arrows or quivers are in the list (they usually are, so compute it).

Add rows for any list that now carries packaging but had no row before — there should be none, since `PACK_LISTS` spans the same lists as `ARROW_LISTS`.

- [ ] **Step 4: Regenerate `docs/loot-table-discord.md`**

Rewrite the ten messages against the new CSV. Three content changes beyond the numbers:

1. The MESSAGE 1 legend gains **PACK** = pack of 12 and **CRATE** = crate of 60, and the line "Arrows spawn one at a time" becomes an explanation that arrows are found loose, in packs of 12, or in crates of 5 packs.
2. Add a short paragraph to MESSAGE 1 saying loose arrows are slightly rarer than before while total arrows found is up substantially, because packs now carry the bulk — players comparing to the old table will otherwise read the lower loose numbers as a nerf.
3. Every message must stay under the 2000-character Discord limit, and the `MESSAGE n  (NNN chars)` header must be updated to the real count. Verify with:

```bash
awk '/^MESSAGE /{name=$0} {print}' docs/loot-table-discord.md | wc -c
```

then check each block individually rather than trusting the total.

- [ ] **Step 5: Commit**

```bash
git add tools/loot-audit-offline.lua docs/loot-table.csv docs/loot-table-discord.md
git commit -m "docs(radarchery): regenerate the loot tables for the rebalance

Every percentage in the player-facing tables moved, and both files gain
pack and crate columns. Adds an env-gated CSV dump to the offline audit
so these numbers come from the audit's own containerChance rather than
being hand-computed and drifting.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"
```

---

### Task 6: Rules documentation and the MPTest parity port

**Files:**
- Modify: `.claude/rules/loot.md`
- Create (by copying): the whole change set into `../RadArcheryMPTest/`
- Test: `python tools/parity-audit.py`, then every audit once more

**Interfaces:**
- Consumes: everything from Tasks 1–5.
- Produces: nothing downstream.

- [ ] **Step 1: Write the failing test — confirm parity is broken**

Run: `python tools/parity-audit.py`
Expected: FAIL, listing every file this branch created or modified as `ONLY IN RadArchery` or drifted. The design doc `planning/2026-08-26-loot-rebalance-design.md` already appears there before this task starts.

- [ ] **Step 2: Update `.claude/rules/loot.md`**

Add these three bullets to the existing "Rules, all enforced by the audit" list:

```markdown
- **Weight is not supply.** A weight is a per-roll percent chance for *one* spawn of that
  item, so a 12-arrow pack's weight buys twelve times the ammo the same weight of loose
  arrows buys, and a 60-arrow crate sixty times. Packaging weights are therefore derived
  from a supply target, never from how often it feels right to find one: `PACK_LISTS` is
  0.14 × the list's loose arrow weight and `CRATE_LISTS` is pack/12. The audit fails a list
  whose `loose + 12×pack + 60×crate` exceeds **5×** its loose weight, and fails packaging
  that appears in a list carrying no loose arrows.
- **Vanilla ships no loose ammo at all.** `"Bullets9mm",` appears zero times in
  `ProceduralDistributions.lua`; ammo is found only as boxes and cartons, weighted box 30 :
  carton 1 (`:25918-25947`), so the bulk container is 30× rarer and delivers *less* total
  ammo than the boxes. That ratio is where `CRATE_LISTS = pack/12` comes from.
- **`PawnShopGuns` is capped and the cap is not a taste call.** RadGunMod holds 36.2 weight
  there against vanilla's 165.0, so RadArchery's total cannot exceed 18.8 without tripping
  the 25% combined hard failure. It is the only list where the bow bump is ×1.5 rather than
  ×2, and it carries no crate.
```

Also update the sentence "A list receives sixteen bow colors at once" if the surrounding paragraph now reads inconsistently with the new weights — the count of colours has not changed, so no edit is expected; verify rather than assume.

- [ ] **Step 3: Port the whole change set to the twin**

The two trees must be byte-identical outside the `ALLOW` table. From the repo root:

```bash
cd /c/Users/cwand/Zomboid/mods/RadArchery
for f in \
  42/media/scripts/ammo/RadArcheryArrowPacks.txt \
  42/media/scripts/crafting/RadArcheryPackingRecipes.txt \
  42/media/textures/Item_CarbonArrowPack.png \
  42/media/textures/Item_CarbonArrowCrate.png \
  42/media/lua/shared/Translate/EN/ItemName.json \
  42/media/lua/shared/Translate/EN/Recipes.json \
  42/media/lua/server/item/RadArcheryLoot.lua \
  42/media/lua/server/item/RadArcheryLootAudit.lua \
  tools/loot-audit-offline.lua \
  docs/loot-table.csv \
  docs/loot-table-discord.md \
  .claude/rules/loot.md \
  planning/2026-08-26-loot-rebalance-design.md \
  planning/2026-08-26-loot-rebalance-plan.md ; do
    mkdir -p "../RadArcheryMPTest/$(dirname "$f")"
    cp "$f" "../RadArcheryMPTest/$f"
done
```

**Do not copy `mod.info`, `42/mod.info`, `workshop.txt`, `tools/sync-workshop.ps1` or `.claude/settings.local.json`** — those are the `ALLOW`ed divergences and copying one would make the test build advertise itself as the real mod, or publish over it.

- [ ] **Step 4: Verify parity and re-run every audit**

Run: `python tools/parity-audit.py`
Expected: PASS, no drift outside `ALLOW`.

Run the full sweep, all from the RadArchery root:

```bash
luajit tools/loot-audit-offline.lua
python tools/icon-audit.py
python tools/item-tag-audit.py
python tools/recipe-consumption-audit.py
python tools/translation-audit.py
python tools/parity-audit.py
```
Expected: every one PASS / exit 0.

- [ ] **Step 5: Commit both repos**

```bash
git add .claude/rules/loot.md planning/2026-08-26-loot-rebalance-plan.md
git commit -m "docs(radarchery): record the payload-vs-weight rule in the loot rules

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"

cd ../RadArcheryMPTest
git add -A
git commit -m "port(radarcherymptest): loot rebalance and arrow packaging from RadArchery

Keeps the twins byte-identical outside the parity ALLOW table.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01M2VGiS1r8Bw5W1X3FTBqBw"
```

---

## Deferred: the authored art

Out of scope for these six tasks, and blocked on the art itself. When
`Item_CarbonArrowPack.png`, `Item_CarbonArrowCrate.png` (both exactly 32×32),
`CarbonArrowPack.png`, `CarbonArrowCrate.png` and the two `.fbx` meshes land:

1. Overwrite the two placeholder icons at the same paths — no script change needed.
2. Drop the meshes into `42/media/models_x/` and the model textures into `42/media/textures/`.
3. Add a `model CarbonArrowPack` and `model CarbonArrowCrate` block to
   `42/media/scripts/ammo/RadArcheryArrowPacks.txt` at `scale = 0.01` with an
   `attachment world` offset/rotate pass, following `model LeatherQuiver` in
   `scripts/quivers/LeatherQuiver.txt`.
4. Flip both `WorldStaticModel` lines from `Parcel_Small` / `Parcel_Ammo_Medium` to
   `CarbonArrowPack` / `CarbonArrowCrate`.
5. Re-run `python tools/icon-audit.py` and `python tools/parity-audit.py`, then port to the twin.

The ground-item offsets can only be judged in game — drop the item and look at it. That is
the one part of this feature no offline audit can verify.
