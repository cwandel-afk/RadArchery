# Carved Bow Tiers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace RadArchery's `MakeshiftBow` with a three-tier Carved Bow line gated on the vanilla Carving skill at levels 1/4/9, and `WoodenArrow` with a single Carved Arrow at Carving 1.

**Architecture:** Project Zomboid Build 42 loads item definitions from static `.txt` scripts at startup and crafting recipes from `craftRecipe` blocks in the same format. Each bow is an independent `item` block in its own file under `42/media/scripts/bows/`, paired with a row in each of four Lua tables in `lua/shared/RadArcheryRegistry.lua` that the client handlers read. There is no build step and no unit-test framework — the automated gate is two offline Python audit scripts in `RadArchery/tools/` that parse the scripts and the registry and fail on drift the game would accept silently.

**Tech Stack:** Project Zomboid Build 42 item/recipe scripts (`.txt`); Lua 5.1 (Kahlua) shared/client/server handlers; B42 JSON translation files; Python 3 for the offline audits; git.

## Global Constraints

- **Spec is authoritative:** `docs/superpowers/specs/2026-08-06-carved-bow-tiers-design.md`. Every stat value below is copied from it verbatim.
- **Git repo root is `C:/Users/cwand/Zomboid/mods`.** All paths in `git add` commands are relative to it (`RadArchery/42/...`). The mod directory is `RadArchery/`.
- **One bow per script file, filename == item name.** `tools/archery-skill-audit.py` globs `bows/*.txt` and requires each stem to be a key in `RadArchery.Bows` (`:381-388`), then looks up `BOWS_DIR / "{name}.txt"` for every registered bow (`:392-395`). A multi-item bow file fails both directions.
- **`RadArchery.BowArcheryScaling` duplicates six fields from each bow script by design.** `Item.java` declares `hitChance` and the three `aimingPerk*` fields as bare public fields with no getters (`:214-218`), and `criticalChance` likewise (`:88`), and none are Kahlua-visible — so they cannot be read live. Drift is silent in-game; `archery-skill-audit.py` is the only thing that catches it.
- **Scripts and translation JSON load at game startup only.** `/reloadlua` does not re-read either. Any in-game check of this work needs a full game restart.
- **Never reference, read, or copy anything from the GaelGunStore mod.** The only valid references are the decompiled engine at `C:/Users/cwand/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid/zombie`, `RadGunMod/Documentation/vanilla/`, and shipped vanilla files under `D:/SteamLibrary/steamapps/common/ProjectZomboid/media/`.
- **Item IDs stay in `module Base`.**
- **The `attachment Bip01_Prop2` block in `RadArcheryNockedArrows.txt` stays all zeros.** Alignment is baked into the re-exported `Bob_Rad*_Bow` clips. Renaming the item is not a reason to touch it.
- **Real art landed 2026-08-06** — the interim `mesh = MakeshiftBow` plan is superseded. Each tier uses its own mesh and texture, and the **model block name and the mesh filename deliberately differ** (they are independent in PZ; the mod already ships `model NockedArrowHunting` with `mesh = CrossbowBolt`):

  | Item / model block | `mesh` and `texture` | Files on disk |
  |---|---|---|
  | `CrudeCarvedBow` | `CarvedBow_Crude` | `models_x/CarvedBow_Crude.fbx`, `textures/CarvedBow_Crude.png` |
  | `CarvedBow` | `CarvedBow` | `models_x/CarvedBow.fbx`, `textures/CarvedBow.png` |
  | `FineCarvedBow` | `CarvedBow_Fine` | `models_x/CarvedBow_Fine.fbx`, `textures/CarvedBow_Fine.png` |

  Do **not** rename any file on disk, and do not rename the item or model blocks to match the filenames.
- **A wrong `mesh` or `texture` name on a bow is silent.** `archery-skill-audit.py` does not check bow meshes (only `nocked-arrow-audit.py` checks them, and only for the two nocked arrows). Verify each name against the actual file with `ls` rather than trusting the script.
- **`MakeshiftBow.fbx` / `.png` are now unused** once Task 3 lands, but leave them on disk — removing art is out of scope for this plan.
- **Attachment offsets are inherited, not fitted.** The `attachment world` / `muzzle` / `Bip01_Prop1` values below are carried over from the Makeshift Bow and are a starting point only; they cannot be correct for three different meshes. Tuning them requires the running game and is the user's follow-up, not part of this plan.
- Run audits with `python` from the `RadArchery/` directory: `python tools/archery-skill-audit.py`.

---

## File Structure

**Created:**

| Path | Responsibility |
|---|---|
| `RadArchery/42/media/scripts/bows/CrudeCarvedBow.txt` | Tier 1 bow `item` + `model` block |
| `RadArchery/42/media/scripts/bows/CarvedBow.txt` | Tier 2 bow `item` + `model` block |
| `RadArchery/42/media/scripts/bows/FineCarvedBow.txt` | Tier 3 bow `item` + `model` block |
| `RadArchery/42/media/scripts/ammo/CarvedArrow.txt` | Carved Arrow `item` + `model` block |
| `RadArchery/42/media/lua/shared/Translate/EN/Recipes.json` | Recipe display names (file has never existed) |

**Modified:** `scripts/crafting/RadArcheryBowRecipes.txt`, `scripts/ammo/RadArcheryNockedArrows.txt`, `scripts/bows/DiamondEdge320.txt`, `scripts/bows/HoytCarbonRX7.txt`, `42/media/registries.lua`, `lua/shared/RadArcheryRegistry.lua`, `lua/shared/RadArcheryQuiver.lua`, `lua/server/item/RadArcheryLoot.lua`, `Translate/EN/ItemName.json`, `Translate/EN/Tooltip.json`, `tools/nocked-arrow-audit.py`, `tools/archery-skill-audit.py` (docstrings only), `RadArchery/CLAUDE.md`, `RadArchery/README.md`.

**Deleted:** `scripts/bows/MakeshiftBow.txt`, `scripts/ammo/WoodenArrow.txt`.

**Comments only:** `lua/client/RadArcheryBow.lua` and `lua/client/RadArcheryNockedArrow.lua` use `Base.WoodenArrow` as an illustrative example in three comment lines. No executable line changes — both are fully data-driven off the registry — but the strings are updated so the Task 2 grep comes back clean.

**Untouched:** all AnimSets XML, all `.glb` clips, `lua/client/RadArcheryAiming.lua`, `RadArcheryBowAnim.lua`, `RadArcheryBowReload.lua`, `RadArcheryBowFireSound.lua`, `lua/server/RadArcheryXP.lua`, both quiver item scripts, `CarbonHuntingArrow.txt`, `perks.txt`, `sandbox-options.txt`, `Sandbox.json`, `IG_UI.json`.

---

### Task 1: Guard the quiver whitelist in the audit

`RadArcheryQuiver.lua` holds a hardcoded `ALLOWED` table of bare arrow type names that backs `AcceptItemFunction.RadArchery_Arrows`. Nothing ties it to `RadArchery.BowArrows`, so renaming an arrow silently makes both quivers reject it — `AcceptItemFunction` returning false produces no error anywhere. This task adds the missing check **before** the rename in Task 2, so Task 2 has a real red/green signal.

**Files:**
- Modify: `RadArchery/tools/nocked-arrow-audit.py`

**Interfaces:**
- Consumes: nothing.
- Produces: `python tools/nocked-arrow-audit.py` now fails when a `RadArchery.BowArrows[*].item` bare type is absent from `RadArcheryQuiver.lua`'s `ALLOWED` table. Task 2 depends on this failing.

- [ ] **Step 1: Add the quiver path constant**

In `RadArchery/tools/nocked-arrow-audit.py`, after the `TEXTURES` line (`:40`), add:

```python
QUIVER = MOD / '42/media/lua/shared/RadArcheryQuiver.lua'
```

- [ ] **Step 2: Capture each arrow's item key while parsing the registry**

The parse loop currently records only `nockedDisplay`. At `:51`, beside `entries = {}`, add a second dict:

```python
entries = {}
arrow_items = {}
```

Then at `:106-108`, extend the per-entry extraction. Replace:

```python
    entry_content = text_body[start:i-1]
    d = re.search(r'nockedDisplay\s*=\s*"([^"]+)"', entry_content)
    entries[key] = d.group(1) if d else None
```

with:

```python
    entry_content = text_body[start:i-1]
    d = re.search(r'nockedDisplay\s*=\s*"([^"]+)"', entry_content)
    entries[key] = d.group(1) if d else None
    it = re.search(r'\bitem\s*=\s*"([^"]+)"', entry_content)
    arrow_items[key] = it.group(1) if it else None
```

Do not name the match variable `i` — `i` is the loop's cursor index and rebinding it corrupts the parse.

- [ ] **Step 3: Add the check**

Insert after the main `for arrow, full in sorted(entries.items()):` validation loop ends (after the texture check at `:194`) and before the summary print loop at `:196`. `ALLOWED` rows are bare names (`WoodenArrow = true`) while `BowArrows[*].item` values are module-qualified (`Base.WoodenArrow`), so strip the module prefix before comparing:

```python
# --- quiver whitelist ---------------------------------------------------------
# RadArcheryQuiver.lua's ALLOWED table is a hardcoded parallel list of arrow type
# names backing AcceptItemFunction.RadArchery_Arrows. Nothing ties it to the
# registry, and the failure is silent and total: AcceptItemFunction returning
# false just makes both quivers refuse the arrow, with no error logged anywhere.
if not QUIVER.is_file():
    problems.append('MISSING %s' % QUIVER)
else:
    quiver_text = QUIVER.read_text(encoding='utf-8')
    allowed_body = re.search(r'local ALLOWED\s*=\s*\{(.*?)\n\}', quiver_text, re.S)
    if allowed_body is None:
        problems.append('RadArcheryQuiver.lua has no `local ALLOWED = { ... }` table '
                        '-- the quiver whitelist check cannot run.')
    else:
        allowed = set(re.findall(r'(\w+)\s*=\s*true', allowed_body.group(1)))
        for arrow_key in sorted(arrow_items):
            item_key = arrow_items[arrow_key]
            if not item_key:
                problems.append('BowArrows.%s: no item field -- cannot check the quiver '
                                'whitelist for it.' % arrow_key)
                continue
            if item_key.rsplit('.', 1)[-1] not in allowed:
                problems.append(
                    'BowArrows.%s -> %s is not in RadArcheryQuiver.lua ALLOWED, so both '
                    'quivers will silently REFUSE it (AcceptItemFunction returns false '
                    'with no error).' % (arrow_key, item_key))
```

Also add a line to the module docstring's checklist (`:10-27`), after the mesh/texture bullet:

```
  * its item key appears in RadArcheryQuiver.lua's ALLOWED table -- that whitelist is
    a hardcoded parallel list with nothing tying it to the registry, and an arrow
    missing from it is silently refused by both quivers
```

- [ ] **Step 4: Run the audit — it must PASS**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/nocked-arrow-audit.py
```

Expected: PASS (exit 0). The codebase is currently consistent — `BowArrows.wooden.item` is `Base.WoodenArrow` and `ALLOWED` contains `WoodenArrow`. A failure here means the new parsing code is wrong, not that the mod is broken. Fix it before moving on.

- [ ] **Step 5: Prove the check actually fires**

Temporarily edit `RadArcheryQuiver.lua` line 7, changing `WoodenArrow = true,` to `WoodenArrowX = true,`. Re-run:

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/nocked-arrow-audit.py
```

Expected: FAIL, with a message naming `BowArrows.wooden -> Base.WoodenArrow`. **Then revert that edit** (`git checkout -- RadArchery/42/media/lua/shared/RadArcheryQuiver.lua`) and re-run to confirm PASS again. A check that cannot fail is worthless; this step is what proves it.

- [ ] **Step 6: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/tools/nocked-arrow-audit.py
git commit -m "test(radarchery): audit the quiver whitelist against BowArrows

RadArcheryQuiver.lua's ALLOWED table is a hardcoded parallel list of
arrow names with nothing tying it to the registry. Renaming an arrow
without it makes both quivers silently refuse the arrow -- an
AcceptItemFunction returning false logs nothing.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: Wooden Arrow becomes Carved Arrow

Renames the arrow item, its AmmoType, its off-hand display item and the quiver whitelist entry, and removes it from loot. Task 1's new check plus the existing `nockedDisplay` check make this red/green.

**Files:**
- Create: `RadArchery/42/media/scripts/ammo/CarvedArrow.txt`
- Delete: `RadArchery/42/media/scripts/ammo/WoodenArrow.txt`
- Modify: `RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt`
- Modify: `RadArchery/42/media/scripts/bows/DiamondEdge320.txt`, `HoytCarbonRX7.txt`, `MakeshiftBow.txt`
- Modify: `RadArchery/42/media/registries.lua`
- Modify: `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`
- Modify: `RadArchery/42/media/lua/shared/RadArcheryQuiver.lua`
- Modify: `RadArchery/42/media/lua/server/item/RadArcheryLoot.lua`
- Modify: `RadArchery/42/media/lua/shared/Translate/EN/ItemName.json`, `Tooltip.json`
- Modify: `RadArchery/tools/archery-skill-audit.py` (docstrings only)

**Interfaces:**
- Consumes: the quiver-whitelist check from Task 1.
- Produces: item `Base.CarvedArrow`; AmmoType id `radarchery:carved_arrow`; display item `Base.NockedArrowCarved`; registry key `RadArchery.BowArrows.carved`. Task 3's bow scripts set `AmmoType = radarchery:carved_arrow`.

- [ ] **Step 1: Rename the registry entry — this is the failing test**

In `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`, change the `wooden` row of `RadArchery.BowArrows` to:

```lua
    carved  = { ammoType = "radarchery:carved_arrow",  item = "Base.CarvedArrow",        recoverChance = 20, minBonus = 0.0, maxBonus = 0.0, nockedDisplay = "Base.NockedArrowCarved" },
```

Leave the `hunting` row untouched. Then update the preference list below it:

```lua
RadArchery.BowArrowPreference = { "hunting", "carved" }
```

- [ ] **Step 2: Run both audits to verify they fail**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/nocked-arrow-audit.py
```

Expected: FAIL with at least two defects — `BowArrows.carved -> Base.CarvedArrow` has no `item CarvedArrow` block in scripts, and `Base.CarvedArrow` is not in `RadArcheryQuiver.lua` ALLOWED. It may also flag the missing `NockedArrowCarved` item/model blocks.

- [ ] **Step 3: Create the Carved Arrow script**

Create `RadArchery/42/media/scripts/ammo/CarvedArrow.txt`:

```
module Base
{
	item CarvedArrow
    {
        DisplayCategory  = Ammo,
        Type             = Normal,
        ItemType         = base:normal,
        DisplayName      = Carved Arrow,
        Icon             = CrossbowBolt,
        Tooltip          = Tooltip_CarvedArrow,
        Weight           = 0.1,
        count            = 1,
        MetalValue       = 0.2,
        WorldStaticModel = CarvedArrow,
        Tags             = base:ammo,
    }
	model CarvedArrow
    {
        mesh    = MakeshiftArrow,
        texture = MakeshiftArrow,
        scale   = 0.01,

        attachment world
        {
            offset = 0.0000 -0.0000 0.0000,
            rotate = 0.0000 0.0000 0.0000,
        }
    }
}
```

`mesh`/`texture` stay `MakeshiftArrow` deliberately — those are art identifiers now, the same precedent `CLAUDE.md` sets for `model Crossbow`. No mesh file is renamed.

- [ ] **Step 4: Delete the old arrow script**

```bash
cd C:/Users/cwand/Zomboid/mods
git rm RadArchery/42/media/scripts/ammo/WoodenArrow.txt
```

- [ ] **Step 5: Rename the nocked display arrow**

In `RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt`, rename **only** the wooden one — `NockedArrowHunting` below it stays exactly as it is. Replace the `item`/`model` pair at lines 41-79 with:

```
	item NockedArrowCarved
    {
        DisplayCategory  = Ammo,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Nocked Arrow,
        Icon             = CrossbowBolt,
        Weight           = 0.0,
        WeaponSprite     = NockedArrowCarved,
        StaticModel      = NockedArrowCarved,
        WorldStaticModel = NockedArrowCarved,
        SwingAnim        = Rifle,
        Ranged           = FALSE,
        TwoHandWeapon    = FALSE,
    }
	model NockedArrowCarved
    {
        mesh    = MakeshiftArrow,
        texture = MakeshiftArrow,
        scale   = 0.01,

        attachment world
        {
            offset = 0.0000 -0.0000 -0.0069,
            rotate = 89.9072 0.0073 0.0000,
        }

        attachment Bip01_Prop2
        {
            /* INTENTIONALLY ZERO. Alignment is baked into the Bob_Rad*_Bow clips,
               which were re-exported so the hand meets the arrow at the bone origin.
               Do NOT "tune" these -- doing so moves the arrow away from the pose the
               animations were authored against. (This applies to THIS arrow's mesh
               origin only -- a future arrow with a different mesh origin tunes its
               own model block's Bip01_Prop2, which cannot disturb this one.) */
            offset = 0.0000 0.0000 0.0000,
            rotate = 0.0000 0.0000 0.0000,
        }
    }
```

Also update the file's header comment: the line reading `Art is shared with the existing arrows: mesh/texture MakeshiftArrow (wooden) and` should say `(carved)` instead of `(wooden)`.

- [ ] **Step 6: Rename the AmmoType registration**

In `RadArchery/42/media/registries.lua`, replace the `wooden_arrow` line:

```lua
AmmoType.register("radarchery:carved_arrow", "Base.CarvedArrow")
```

Leave the `hunting_arrow` line and the crossbow comment untouched.

- [ ] **Step 7: Update the quiver whitelist**

In `RadArchery/42/media/lua/shared/RadArcheryQuiver.lua`, change line 7:

```lua
local ALLOWED = {
    CarvedArrow        = true,
    CarbonHuntingArrow = true,
}
```

- [ ] **Step 8: Point all three existing bows at the new AmmoType**

Line 16 of each of `RadArchery/42/media/scripts/bows/DiamondEdge320.txt`, `HoytCarbonRX7.txt` and `MakeshiftBow.txt` currently reads `AmmoType         = radarchery:wooden_arrow,`. Change all three to:

```
        AmmoType         = radarchery:carved_arrow,
```

`MakeshiftBow.txt` is deleted in Task 3, but must be consistent now so the game is loadable between commits.

- [ ] **Step 9: Remove the wooden arrow from loot**

In `RadArchery/42/media/lua/server/item/RadArcheryLoot.lua`, delete these three lines:

```lua
    addItem("PawnShopGuns",     "Base.WoodenArrow",        4)
    addItem("GunStoreMagsAmmo", "Base.WoodenArrow",        4)
    addItem("GunStoreCases",    "Base.WoodenArrow",        3)
```

Then replace the comment above that block, which no longer describes reality:

```lua
    -- Arrows -- the carbon hunting arrow is loot-only. Carved arrows are craft-only
    -- (Carving 1) and deliberately spawn nowhere.
```

- [ ] **Step 10: Update the translations**

In `Translate/EN/ItemName.json`, replace the `WoodenArrow` line with:

```json
    "ItemName_Base.CarvedArrow": "Carved Arrow",
```

In `Translate/EN/Tooltip.json`, add (the wooden arrow had no tooltip; the carved one gets one):

```json
    "Tooltip_CarvedArrow": "A straight shaft whittled by hand and tipped with scrap metal. Cheap to make in batches, and it can usually be pulled back out of whatever you shot.",
```

Keep both files valid JSON — mind the trailing commas.

- [ ] **Step 11: Fix the stale docstrings in the other audit**

In `RadArchery/tools/archery-skill-audit.py`, update the two docstring mentions of the old name so the tool documents reality — `:316` (`"Base.NockedArrowWooden" -> "NockedArrowWooden"`) and `:329` (`NockedArrowWooden / NockedArrowHunting`) both become `NockedArrowCarved`. These are comments only; no logic changes.

- [ ] **Step 12: Run both audits to verify they pass**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/nocked-arrow-audit.py && python tools/archery-skill-audit.py
```

Expected: both PASS. `archery-skill-audit.py` still passes because `MakeshiftBow` remains registered and scripted at this point — the bow swap is Task 3.

- [ ] **Step 13: Confirm nothing still says "wooden"**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && grep -rn "WoodenArrow\|wooden_arrow" 42/ tools/ --include=*.txt --include=*.lua --include=*.json --include=*.py
```

Expected: **no matches**. Comments in `lua/client/RadArcheryBow.lua` and `RadArcheryNockedArrow.lua` use `Base.WoodenArrow` as illustrative examples — update those comment strings to `Base.CarvedArrow` so the grep comes back clean. No executable line in either file changes; both are fully data-driven off the registry.

- [ ] **Step 14: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/scripts/ammo/ RadArchery/42/media/scripts/bows/ RadArchery/42/media/registries.lua RadArchery/42/media/lua/ RadArchery/tools/archery-skill-audit.py
git commit -m "feat(radarchery)!: replace Wooden Arrow with Carved Arrow

Renames the item, the AmmoType (radarchery:wooden_arrow ->
radarchery:carved_arrow), the off-hand display arrow, and the quiver
whitelist entry, and drops the arrow from all three loot lists -- the
carved line is craft-only.

The mesh and texture keep the MakeshiftArrow name; they are art
identifiers now, same precedent as model Crossbow.

BREAKING: existing saves lose any wooden arrows on load.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: Three carved bows replace the Makeshift Bow

**Files:**
- Create: `RadArchery/42/media/scripts/bows/CrudeCarvedBow.txt`, `CarvedBow.txt`, `FineCarvedBow.txt`
- Delete: `RadArchery/42/media/scripts/bows/MakeshiftBow.txt`
- Modify: `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`
- Modify: `RadArchery/42/media/lua/server/item/RadArcheryLoot.lua`
- Modify: `RadArchery/42/media/lua/shared/Translate/EN/ItemName.json`, `Tooltip.json`

**Interfaces:**
- Consumes: `radarchery:carved_arrow` from Task 2.
- Produces: items `Base.CrudeCarvedBow`, `Base.CarvedBow`, `Base.FineCarvedBow`. Task 4's recipes output these exact names.

- [ ] **Step 1: Register the three bows — this is the failing test**

In `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`, replace the `MakeshiftBow` rows in all three tables:

```lua
RadArchery.Bows = {
    CrudeCarvedBow = true,
    CarvedBow      = true,
    FineCarvedBow  = true,
    DiamondEdge320 = true,
    HoytCarbonRX7  = true,
}
```

```lua
RadArchery.BowReloadAnim = {
    CrudeCarvedBow = "bownock",
    CarvedBow      = "bownock",
    FineCarvedBow  = "bownock",
    DiamondEdge320 = "bownock",
    HoytCarbonRX7  = "bownock",
}
```

```lua
RadArchery.BowArcheryScaling = {
    CrudeCarvedBow = { hitChance = 26, hitChancePerLevel = 4, crit = 18, critPerLevel = 6, maxRange = 15.0, rangePerLevel = 1 },
    CarvedBow      = { hitChance = 34, hitChancePerLevel = 4, crit = 24, critPerLevel = 6, maxRange = 18.0, rangePerLevel = 1 },
    FineCarvedBow  = { hitChance = 40, hitChancePerLevel = 5, crit = 28, critPerLevel = 8, maxRange = 19.0, rangePerLevel = 1 },
    DiamondEdge320 = { hitChance = 45, hitChancePerLevel = 5, crit = 35, critPerLevel = 8, maxRange = 20.0, rangePerLevel = 1 },
    HoytCarbonRX7  = { hitChance = 55, hitChancePerLevel = 5, crit = 40, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
}
```

- [ ] **Step 2: Run the audit to verify it fails**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py
```

Expected: FAIL with four defects — `No bow script at .../CrudeCarvedBow.txt`, the same for `CarvedBow.txt` and `FineCarvedBow.txt`, plus `MakeshiftBow.txt exists but 'MakeshiftBow' is not in RadArchery.Bows`.

- [ ] **Step 3: Create the Crude Carved Bow**

Create `RadArchery/42/media/scripts/bows/CrudeCarvedBow.txt`:

```
module Base
{
	item CrudeCarvedBow
    {
        DisplayCategory  = Weapon,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Crude Carved Bow,
        Icon             = Crossbow,
        WeaponSprite     = CrudeCarvedBow,
        StaticModel      = CrudeCarvedBow,
        WorldStaticModel = CrudeCarvedBow,
        Tooltip          = Tooltip_CrudeCarvedBow,
        Weight           = 1.4,

        AmmoType         = radarchery:carved_arrow,
        MaxAmmo          = 1,
        ClipSize         = 1,
        HaveChamber      = FALSE,
        ManuallyRemoveSpentRounds = FALSE,
        InsertAllBulletsReload = FALSE,

        MinDamage        = 0.6,
        MaxDamage        = 1.0,
        MinRange         = 0.61,
        MaxRange         = 15.0,
        CritDmgMultiplier = 3.0,

        SoundRadius      = 8,
        SoundVolume      = 6,
        SoundGain        = 0.6,
        NPCSoundBoost    = 1.0,

        FireMode              = Single,
        FireModePossibilities = Single,

        ReloadTime       = 32,
        AimingTime       = 42,
        RecoilDelay      = 25,

        HitChance        = 26,
        CriticalChance   = 18,
        MinAngle         = 0.90,
        KnockdownMod     = 2,
        AimingPerkCritModifier = 6,
        AimingPerkHitChanceModifier = 4,
        AimingPerkMinAngleModifier = 0.05,
        AimingPerkRangeModifier = 1,

        JamGunChance     = 0,
        ConditionLowerChanceOneIn = 15,
        ConditionMax     = 3,

        Tags             = Firearm,
        IsAimedFirearm   = TRUE,
        ProjectileCount  = 1,
        MultipleHitConditionAffected = FALSE,
        Ranged           = TRUE,
        SubCategory      = Firearm,
        SwingAnim        = Rifle,
        WeaponReloadType = handgun,
        RequiresEquippedBothHands = TRUE,
        TwoHandWeapon    = TRUE,

        SwingSound       = null,
        HitSound         = BulletImpact,
        ImpactSound      = null,
    }
	model CrudeCarvedBow
    {
        mesh    = CarvedBow_Crude,
        texture = CarvedBow_Crude,
        scale   = 0.01,

        attachment world
        {
            offset = 0.1000 0.0087 0.0448,
            rotate = -100.9539 0.0001 0.0000,
        }

        attachment muzzle
        {
            offset = -0.0263 0.0507 0.3505,
            rotate = 0.0000 0.0000 0.0000,
        }

        attachment Bip01_Prop1
        {
            offset = 0.0000 0.0099 0.0230,
            rotate = -90.3748 0.0000 0.0000,
        }
    }
}
```

`mesh`/`texture` are the interim `MakeshiftBow` art per the Global Constraints; the attachment offsets are carried over from `MakeshiftBow.txt` and will need re-tuning when the real mesh lands.

- [ ] **Step 4: Create the Carved Bow**

Create `RadArchery/42/media/scripts/bows/CarvedBow.txt`:

```
module Base
{
	item CarvedBow
    {
        DisplayCategory  = Weapon,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Carved Bow,
        Icon             = Crossbow,
        WeaponSprite     = CarvedBow,
        StaticModel      = CarvedBow,
        WorldStaticModel = CarvedBow,
        Tooltip          = Tooltip_CarvedBow,
        Weight           = 1.6,

        AmmoType         = radarchery:carved_arrow,
        MaxAmmo          = 1,
        ClipSize         = 1,
        HaveChamber      = FALSE,
        ManuallyRemoveSpentRounds = FALSE,
        InsertAllBulletsReload = FALSE,

        MinDamage        = 0.8,
        MaxDamage        = 1.3,
        MinRange         = 0.61,
        MaxRange         = 18.0,
        CritDmgMultiplier = 3.0,

        SoundRadius      = 8,
        SoundVolume      = 6,
        SoundGain        = 0.6,
        NPCSoundBoost    = 1.0,

        FireMode              = Single,
        FireModePossibilities = Single,

        ReloadTime       = 28,
        AimingTime       = 36,
        RecoilDelay      = 24,

        HitChance        = 34,
        CriticalChance   = 24,
        MinAngle         = 0.88,
        KnockdownMod     = 2,
        AimingPerkCritModifier = 6,
        AimingPerkHitChanceModifier = 4,
        AimingPerkMinAngleModifier = 0.05,
        AimingPerkRangeModifier = 1,

        JamGunChance     = 0,
        ConditionLowerChanceOneIn = 30,
        ConditionMax     = 5,

        Tags             = Firearm,
        IsAimedFirearm   = TRUE,
        ProjectileCount  = 1,
        MultipleHitConditionAffected = FALSE,
        Ranged           = TRUE,
        SubCategory      = Firearm,
        SwingAnim        = Rifle,
        WeaponReloadType = handgun,
        RequiresEquippedBothHands = TRUE,
        TwoHandWeapon    = TRUE,

        SwingSound       = null,
        HitSound         = BulletImpact,
        ImpactSound      = null,
    }
	model CarvedBow
    {
        mesh    = CarvedBow,
        texture = CarvedBow,
        scale   = 0.01,

        attachment world
        {
            offset = 0.1000 0.0087 0.0448,
            rotate = -100.9539 0.0001 0.0000,
        }

        attachment muzzle
        {
            offset = -0.0263 0.0507 0.3505,
            rotate = 0.0000 0.0000 0.0000,
        }

        attachment Bip01_Prop1
        {
            offset = 0.0000 0.0099 0.0230,
            rotate = -90.3748 0.0000 0.0000,
        }
    }
}
```

- [ ] **Step 5: Create the Fine Carved Bow**

Create `RadArchery/42/media/scripts/bows/FineCarvedBow.txt`. This is the only tier whose `AimingPerkCritModifier` and `AimingPerkHitChanceModifier` differ from the other two — 8 and 5, not 6 and 4:

```
module Base
{
	item FineCarvedBow
    {
        DisplayCategory  = Weapon,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Fine Carved Bow,
        Icon             = Crossbow,
        WeaponSprite     = FineCarvedBow,
        StaticModel      = FineCarvedBow,
        WorldStaticModel = FineCarvedBow,
        Tooltip          = Tooltip_FineCarvedBow,
        Weight           = 1.8,

        AmmoType         = radarchery:carved_arrow,
        MaxAmmo          = 1,
        ClipSize         = 1,
        HaveChamber      = FALSE,
        ManuallyRemoveSpentRounds = FALSE,
        InsertAllBulletsReload = FALSE,

        MinDamage        = 1.0,
        MaxDamage        = 1.4,
        MinRange         = 0.61,
        MaxRange         = 19.0,
        CritDmgMultiplier = 3.0,

        SoundRadius      = 8,
        SoundVolume      = 6,
        SoundGain        = 0.6,
        NPCSoundBoost    = 1.0,

        FireMode              = Single,
        FireModePossibilities = Single,

        ReloadTime       = 25,
        AimingTime       = 32,
        RecoilDelay      = 22,

        HitChance        = 40,
        CriticalChance   = 28,
        MinAngle         = 0.86,
        KnockdownMod     = 2,
        AimingPerkCritModifier = 8,
        AimingPerkHitChanceModifier = 5,
        AimingPerkMinAngleModifier = 0.05,
        AimingPerkRangeModifier = 1,

        JamGunChance     = 0,
        ConditionLowerChanceOneIn = 50,
        ConditionMax     = 8,

        Tags             = Firearm,
        IsAimedFirearm   = TRUE,
        ProjectileCount  = 1,
        MultipleHitConditionAffected = FALSE,
        Ranged           = TRUE,
        SubCategory      = Firearm,
        SwingAnim        = Rifle,
        WeaponReloadType = handgun,
        RequiresEquippedBothHands = TRUE,
        TwoHandWeapon    = TRUE,

        SwingSound       = null,
        HitSound         = BulletImpact,
        ImpactSound      = null,
    }
	model FineCarvedBow
    {
        mesh    = CarvedBow_Fine,
        texture = CarvedBow_Fine,
        scale   = 0.01,

        attachment world
        {
            offset = 0.1000 0.0087 0.0448,
            rotate = -100.9539 0.0001 0.0000,
        }

        attachment muzzle
        {
            offset = -0.0263 0.0507 0.3505,
            rotate = 0.0000 0.0000 0.0000,
        }

        attachment Bip01_Prop1
        {
            offset = 0.0000 0.0099 0.0230,
            rotate = -90.3748 0.0000 0.0000,
        }
    }
}
```

- [ ] **Step 6: Delete the Makeshift Bow script**

```bash
cd C:/Users/cwand/Zomboid/mods
git rm RadArchery/42/media/scripts/bows/MakeshiftBow.txt
```

Do **not** delete `RadArchery/42/media/models_x/MakeshiftBow.fbx` or its texture — all three new bows reference that mesh until the real art lands.

- [ ] **Step 7: Remove the Makeshift Bow from loot**

In `RadArchery/42/media/lua/server/item/RadArcheryLoot.lua`, delete these two lines:

```lua
    addItem("PawnShopGuns",    "Base.MakeshiftBow",   3)
    addItem("GunStoreCases",   "Base.MakeshiftBow",   2)
```

and replace the now-wrong comment above the bows block:

```lua
    -- Bows -- compound bows are the only lootable bows. The carved line is craft-only
    -- (Carving 1/4/9) and deliberately spawns nowhere.
```

- [ ] **Step 8: Update the translations**

In `Translate/EN/ItemName.json`, replace the `MakeshiftBow` line with three:

```json
    "ItemName_Base.CrudeCarvedBow": "Crude Carved Bow",
    "ItemName_Base.CarvedBow": "Carved Bow",
    "ItemName_Base.FineCarvedBow": "Fine Carved Bow",
```

In `Translate/EN/Tooltip.json`, replace `Tooltip_MakeshiftBow` with three. Each names its tier and says how it holds up, since durability is the differentiator:

```json
    "Tooltip_CrudeCarvedBow": "A bow hacked out of a green branch with a knife. It shoots, but the limbs are already splintering — expect to carve another before long. Silent, and its arrows are recoverable.",
    "Tooltip_CarvedBow": "A properly shaped bow, carved with some patience and a steadier hand. Stronger than a crude one and it will last you a good while. Silent, with recoverable arrows.",
    "Tooltip_FineCarvedBow": "A carefully carved bow, tillered even and bound with leather. It gives up some reach and punch to a compound bow, but nothing here outlasts it. Silent, with recoverable arrows.",
```

- [ ] **Step 9: Run the audit to verify it passes**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py && python tools/nocked-arrow-audit.py
```

Expected: both PASS. If `archery-skill-audit.py` reports a scaling mismatch, the script field and the `BowArcheryScaling` row disagree — fix whichever one departs from the spec's stat table, do not "make the audit happy" by editing only one side.

- [ ] **Step 10: Confirm the Makeshift Bow is fully gone**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && grep -rn "MakeshiftBow" 42/ tools/ --include=*.txt --include=*.lua --include=*.json --include=*.py
```

Expected: **exactly two matches, both in `42/media/scripts/crafting/RadArcheryBowRecipes.txt`** — the `MakeMakeshiftBow` recipe and its `Base.MakeshiftBow` output. That recipe is Task 4's to remove; leaving a craft recipe pointing at a deleted item is a real dangling reference, so if Task 4 is ever dropped this must be cleaned up regardless. Do not fix it here — Task 4 rewrites the entire file.

Any OTHER hit — a registry row, a loot line, a translation key, a leftover `mesh = MakeshiftBow` in a bow script — is a miss to fix now. (`models_x/MakeshiftBow.fbx` and `textures/MakeshiftBow.png` stay on disk unused and are not matched by this grep.)

Then confirm each bow's art actually exists on disk, since a wrong `mesh` name is silent — no audit checks bow meshes:

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery/42/media && ls models_x/CarvedBow_Crude.fbx models_x/CarvedBow.fbx models_x/CarvedBow_Fine.fbx textures/CarvedBow_Crude.png textures/CarvedBow.png textures/CarvedBow_Fine.png
```

Expected: all six listed, no "No such file" errors.

- [ ] **Step 11: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/scripts/bows/ RadArchery/42/media/lua/
git commit -m "feat(radarchery)!: replace Makeshift Bow with three carved tiers

Crude / Carved / Fine Carved Bow, gated on Carving 1/4/9 by the recipes
in the next commit. The curve trades power for longevity: Fine outlasts
the mid compound bow (~400 shots vs ~320) while staying under it on
damage, range and accuracy.

Fine tops out at 40 + 5x10 = 90 hit chance at Archery 10, under
CombatManager's 95 clamp, so the whole curve stays live.

Each tier carries its own art: mesh/texture CarvedBow_Crude, CarvedBow
and CarvedBow_Fine. The model block names and the mesh filenames differ
deliberately -- they are independent in PZ, as model NockedArrowHunting
using mesh = CrossbowBolt already shows. The art files themselves are
still untracked and get committed in Task 5.

Attachment offsets are inherited from the Makeshift Bow and will not fit
these meshes; they need in-game tuning.

BREAKING: existing saves lose any Makeshift Bow on load.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: Carving recipes and recipe names

**Files:**
- Modify: `RadArchery/42/media/scripts/crafting/RadArcheryBowRecipes.txt`
- Create: `RadArchery/42/media/lua/shared/Translate/EN/Recipes.json`

**Interfaces:**
- Consumes: `Base.CrudeCarvedBow`, `Base.CarvedBow`, `Base.FineCarvedBow` from Task 3; `Base.CarvedArrow` from Task 2.
- Produces: recipes `CarveCrudeBow`, `CarveBow`, `CarveFineBow`, `CarveArrows`.

- [ ] **Step 1: Rewrite the recipes file**

Replace the whole of `RadArchery/42/media/scripts/crafting/RadArcheryBowRecipes.txt` with:

```
module Base
{
    /* Carved bow line -- gated on the vanilla Carving skill at 1 / 4 / 9.
       All three are always visible in the Carving tab (NeedToBeLearn = false) and
       show greyed with their level requirement until the player qualifies, so the
       progression is discoverable from level 1.

       xpAward follows vanilla's ~10x-level convention for carving recipes
       (CarveShortBat = Carving:70 at level 7, CarveBat = Carving:90 at level 9,
       recipes_carving.txt).

       No bowstring item by design: twine stands in for the string, as vanilla does
       in its own cordage-using carving recipes. */

    craftRecipe CarveCrudeBow
    {
        time = 250,
        SkillRequired = Carving:1,
        NeedToBeLearn = false,
        OnCreate = RecipeCodeOnCreate.minorCondition,
        Tags = AnySurfaceCraft,
        timedAction = SharpenStakeWood,
        xpAward = Carving:10,
        category = Carving,
        inputs
        {
            item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight],
            item 1 [Base.TreeBranch2] flags[Prop2],
            item 1 [Base.Twine] mode:destroy,
        }
        outputs
        {
            item 1 Base.CrudeCarvedBow,
        }
    }

    craftRecipe CarveBow
    {
        time = 400,
        SkillRequired = Carving:4,
        NeedToBeLearn = false,
        OnCreate = RecipeCodeOnCreate.minorCondition,
        Tags = AnySurfaceCraft,
        timedAction = SharpenStakeWood,
        xpAward = Carving:40,
        category = Carving,
        inputs
        {
            item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight],
            item 1 [Base.LargeBranch] flags[Prop2],
            item 2 [Base.Twine] mode:destroy,
        }
        outputs
        {
            item 1 Base.CarvedBow,
        }
    }

    /* No minorCondition here, deliberately: a level-9 carver's bow comes out right.
       Vanilla applies it to both bat tiers; omitting it on Fine is a considered
       divergence so the top tier feels earned. */
    craftRecipe CarveFineBow
    {
        time = 600,
        SkillRequired = Carving:9,
        NeedToBeLearn = false,
        Tags = AnySurfaceCraft,
        timedAction = SharpenStakeWood,
        xpAward = Carving:90,
        category = Carving,
        inputs
        {
            item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight],
            item 1 [Base.LargeBranch] flags[Prop2],
            item 2 [Base.Twine] mode:destroy,
            item 1 [Base.LeatherStrips] mode:destroy,
        }
        outputs
        {
            item 1 Base.FineCarvedBow,
        }
    }

    /* No Prop2 on the wood: the input is a stack of two twigs, not a single held piece. */
    craftRecipe CarveArrows
    {
        time = 150,
        SkillRequired = Carving:1,
        NeedToBeLearn = false,
        Tags = AnySurfaceCraft,
        timedAction = SharpenStakeWood,
        xpAward = Carving:5,
        category = Carving,
        inputs
        {
            item 1 tags[base:sharpknife] mode:keep flags[Prop1;IsNotDull;MayDegradeLight],
            item 1 [Base.ScrapMetal] mode:destroy,
            item 2 [Base.Twigs] mode:destroy,
        }
        outputs
        {
            item 5 Base.CarvedArrow,
        }
    }

    craftRecipe MakeMakeshiftQuiver
    {
        time = 200,
        category = Weaponry,
        inputs
        {
            item 3 [Base.LeatherStrips] mode:destroy,
            item 1 [Base.Thread] mode:destroy,
            item 1 [Base.Needle] mode:keep flags[MayDegradeLight],
        }
        outputs
        {
            item 1 Base.MakeshiftQuiver,
        }
    }
}
```

`MakeMakeshiftQuiver` is carried over unchanged. `MakeMakeshiftBow` and `MakeWoodenArrows` are gone.

- [ ] **Step 2: Create the recipe-name translations**

Create `RadArchery/42/media/lua/shared/Translate/EN/Recipes.json`:

```json
{
    "HEADER_Recipes_EN_RadArchery": "RadArchery",
    "CarveCrudeBow": "Carve Crude Bow",
    "CarveBow": "Carve Bow",
    "CarveFineBow": "Carve Fine Bow",
    "CarveArrows": "Carve Arrows",
    "MakeMakeshiftQuiver": "Make Makeshift Quiver"
}
```

This file has never existed in the mod. `CraftRecipe.Load` resolves a recipe's display name through `Translator.getRecipeName` at parse time (`CraftRecipe.java:363`), and that returns the raw key on a miss (`Translator.java:560-571`) — which is why the crafting menu currently reads `MakeMakeshiftBow`.

- [ ] **Step 3: Verify every recipe input and output resolves**

Each output must be an item this mod now defines, and each input must exist in vanilla. Check the outputs first:

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && grep -rn "item CrudeCarvedBow\|item CarvedBow\|item FineCarvedBow\|item CarvedArrow\|item MakeshiftQuiver" 42/media/scripts/
```

Expected: five matches, one per recipe output. A typo'd output item is silent — the recipe simply never produces anything.

Then confirm the four vanilla inputs exist:

```bash
grep -rn "	item TreeBranch2$\|	item LargeBranch$\|	item Twine$\|	item LeatherStrips$\|	item ScrapMetal$\|	item Twigs$" "D:/SteamLibrary/steamapps/common/ProjectZomboid/media/scripts/generated/items/normal.txt"
```

Expected: a match for each. If `LargeBranch` or `TreeBranch2` does not appear there, search the other files under `generated/items/` before assuming it is missing.

- [ ] **Step 4: Validate the JSON parses**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python -c "import json,pathlib; [json.loads(pathlib.Path(p).read_text(encoding='utf-8')) and print('OK', p) for p in ['42/media/lua/shared/Translate/EN/Recipes.json','42/media/lua/shared/Translate/EN/ItemName.json','42/media/lua/shared/Translate/EN/Tooltip.json']]"
```

Expected: three `OK` lines. A trailing comma or a missing brace makes the whole category fail to load at startup, and the only symptom in-game is raw keys everywhere.

- [ ] **Step 5: Run both audits**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py && python tools/nocked-arrow-audit.py
```

Expected: both PASS. Neither inspects recipes, so this is a regression check that Tasks 2 and 3 still hold.

- [ ] **Step 6: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/scripts/crafting/RadArcheryBowRecipes.txt RadArchery/42/media/lua/shared/Translate/EN/Recipes.json
git commit -m "feat(radarchery): carve the bow tiers and arrows with the Carving skill

Four recipes gated at Carving 1/4/9/1, all visible from the start and
greyed until the level is met. Knife plus wood and twine -- no bowstring
item.

Also adds the Recipes.json the mod has never had. Without it
Translator.getRecipeName returns the raw key, so the crafting menu read
'MakeMakeshiftBow'.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 5: Documentation and full verification

**Files:**
- Modify: `RadArchery/CLAUDE.md`, `RadArchery/README.md`

**Interfaces:**
- Consumes: everything from Tasks 1-4.
- Produces: nothing downstream.

- [ ] **Step 1: Update `RadArchery/CLAUDE.md`**

In the `## Contents` section, replace the opening sentence `Three bows, two arrows, two arrow-only quivers.` with:

```markdown
Five bows, two arrows, two arrow-only quivers. Three of the bows are the **carved line** --
Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted with the vanilla **Carving** skill at
levels 1 / 4 / 9 and craft-only, in no loot table. They replaced the single `MakeshiftBow` on
2026-08-06, along with `WoodenArrow` -> `CarvedArrow` and the AmmoType rename
`radarchery:wooden_arrow` -> `radarchery:carved_arrow`. The carved curve trades power for
durability: Fine outlasts the mid compound bow (~400 shots vs ~320) while staying under it on
damage, range and accuracy.
```

Then add this bullet to `## Key mechanics`:

```markdown
- **The quiver whitelist is a hardcoded parallel list.** `RadArcheryQuiver.lua`'s `ALLOWED` table
  names arrow types directly, with nothing tying it to `RadArchery.BowArrows`. Renaming an arrow
  and missing it is silent and total — `AcceptItemFunction` returning false just makes both
  quivers refuse the arrow, logging nothing. `tools/nocked-arrow-audit.py` now cross-checks the
  two; that check exists because the rename on 2026-08-06 nearly shipped this bug.
- **`Recipes.json` is load-bearing for the crafting menu.** `CraftRecipe.Load` resolves a recipe's
  display name via `Translator.getRecipeName` at parse time (`CraftRecipe.java:363`), which
  returns the raw key on a miss (`Translator.java:560-571`). The mod shipped without the file
  until 2026-08-06, so its recipes read as `MakeMakeshiftBow` in-game. Add a key for every new
  recipe.
```

- [ ] **Step 2: Update `RadArchery/README.md`**

Three exact edits. Replace the two `## Contents` bullets at `:10-11`:

```markdown
- **Bows:** Crude Carved Bow, Carved Bow, Fine Carved Bow (carved with the Carving skill at
  levels 1 / 4 / 9), Diamond Edge 320 (loot, mid), Hoyt Carbon RX-7 (loot, high)
- **Arrows:** Carved Arrow (carved, Carving 1), Carbon Hunting Arrow (loot, damage bonus)
```

Replace the item-ID example at `:19`:

```markdown
- Item IDs live in `module Base` (e.g. `Base.CarvedArrow`).
```

Add a bullet to `## Notes`, after the Archery one:

```markdown
- The carved bows and arrows are **craft-only** — they spawn in no loot table. Each carved bow
  tier is tougher than the last; the Fine Carved Bow outlasts every other bow in the mod while
  giving up some damage, range and accuracy to the compound bows.
```

Do not restructure the document beyond these edits.

- [ ] **Step 3: Full offline verification**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py && python tools/nocked-arrow-audit.py && python tools/anim-audit.py
```

Expected: all three PASS. `anim-audit.py` is included because the bow item swap could in principle disturb an animation reference; it should be unaffected, and a failure here means something unexpected was touched.

- [ ] **Step 4: Final grep for stale names**

```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && grep -rn "MakeshiftBow\|WoodenArrow\|wooden_arrow\|MakeMakeshiftBow\|MakeWoodenArrows" 42/ tools/ *.md --include=*.txt --include=*.lua --include=*.json --include=*.py --include=*.md
```

Expected matches are **only** the historical mentions in `CLAUDE.md` and `README.md` describing the 2026-08-06 replacement. Anything else — especially anything under `42/media/scripts/` — is a miss.

- [ ] **Step 5: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/CLAUDE.md RadArchery/README.md
git commit -m "docs(radarchery): document the carved bow line

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

- [ ] **Step 6: In-game verification**

The audits cannot see any of this. Requires a **full game restart** — scripts and translation JSON load at startup only, and `/reloadlua` does not re-read either.

Launch Project Zomboid with RadArchery enabled, load into a world, and check each of the following. Report the result of every line rather than a summary; a partial pass is a finding, not a rounding error.

1. Debug spawner (`` ` ``): all three bows and Carved Arrow exist, and their names and tooltips read as English, not raw keys like `ItemName_Base.CarvedBow`.
2. Crafting menu → Carving tab lists all four recipes. `CarveBow` and `CarveFineBow` are greyed with their level requirement shown on a character below Carving 4 / 9.
3. Recipe names read "Carve Crude Bow", "Carve Bow", "Carve Fine Bow", "Carve Arrows" — not `CarveCrudeBow`.
4. Each bow renders in hand and dropped on the ground, and shows a nocked arrow in the off-hand when loaded.
5. Carved arrows can be placed into both the Makeshift Quiver and the Hunting Quiver. (This is the check that catches a missed `RadArcheryQuiver.lua` rename.)
6. Fire a Crude Carved Bow until it breaks — roughly 45 shots. If it breaks near 5 or survives past ~150, the condition fields are wrong.
7. Arrows recover from zombie hits at roughly the usual rate.
8. `%USERPROFILE%\Zomboid\console.txt` is free of script parse errors and Lua errors. Note that `lua/server/` output only appears once a world is loaded, among the `WorldGen` lines — not at the main menu.

- [ ] **Step 7: Commit the art and report its status**

The user authored all six art files on 2026-08-06 and they are already on disk, referenced by the three bow scripts. They are untracked — commit them:

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/models_x/CarvedBow_Crude.fbx RadArchery/42/media/models_x/CarvedBow.fbx RadArchery/42/media/models_x/CarvedBow_Fine.fbx RadArchery/42/media/textures/CarvedBow_Crude.png RadArchery/42/media/textures/CarvedBow.png RadArchery/42/media/textures/CarvedBow_Fine.png
git commit -m "feat(radarchery): add the carved bow meshes and textures

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

Do **not** `git add` the `.png~` editor backup files sitting beside them (`CarvedBow.png~`, `CarvedBow_Crude.png~`, `CarvedBow_Fine.png~`), and do not add `CompoundBow.fbx` / `CompoundBow_Red.png` — those belong to the user's separate compound-bow rework, not this plan. Stage the six files by name as shown rather than staging the directories.

Then report, as the one piece of this work that cannot be verified offline:

- **The attachment offsets are inherited from the Makeshift Bow and are almost certainly wrong for these three meshes.** Every bow's `attachment world`, `attachment muzzle` and `attachment Bip01_Prop1` values were copied over unchanged. They must be re-tuned in-game per bow — how the bow sits in the hand, where the nocked arrow meets it, and how it lies on the ground. This is the user's follow-up and needs the running game; nothing in this plan can do it.
- Confirm whether the FBX files were exported with **Forward = Y Forward, Up = Z Up** (the workspace rule; never the FBX defaults). If a bow renders rotated 90° in-game, a wrong export axis is the first thing to check, ahead of the attachment offsets.
