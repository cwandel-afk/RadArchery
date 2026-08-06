# Compound Bow Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace RadArchery's two placeholder-art compound bows with a two-tier compound bow line
(`CompoundBowRed`, `CompoundBowHeavyRed`) built on real meshes, structured so cosmetic color
variants can be added by copying one file.

**Architecture:** Project Zomboid Build 42 mod. Items are declared in `.txt` script files parsed at
game startup; behaviour comes from Lua handlers that read shared registry tables. Each bow needs a
script file, three parallel registry rows, loot entries and two translation keys. Nothing is
generated or compiled.

**Tech Stack:** PZ B42 item scripts (`module Base { item ... }`), Lua 5.1 (Kahlua), JSON translation
files, Python 3 audit tools.

## Global Constraints

- **Design doc:** `RadArchery/planning/2026-08-06-compound-bow-design.md`. It is the source of
  truth for every number in this plan.
- **Repo root:** `C:\Users\cwand\Zomboid\mods`. All paths below are relative to `RadArchery/`.
- **There is no build step and no unit-test framework.** The verification cycle is the repo's own
  Python audit tools plus in-game checks. `python tools/archery-skill-audit.py` printing `OK` is
  this plan's equivalent of a green test run — run it from the `RadArchery/` directory.
- **The audit requires one bow script per bow item, named `<ItemID>.txt`.** It globs
  `scripts/bows/*.txt` and fails on any stem that is not a key of `RadArchery.Bows`
  (`tools/archery-skill-audit.py:380-387`), then reads that bow's fields from
  `BOWS_DIR/<name>.txt` (:390). Never put two items in one bow script.
- **Registry rows must stay literal.** The audit regex-parses `RadArchery.Bows` and
  `RadArchery.BowArcheryScaling` as literal table rows. Do not loop-generate them.
- **Registry↔script mirroring is exact** and drift is silent at runtime. `hitChance`↔`HitChance`,
  `hitChancePerLevel`↔`AimingPerkHitChanceModifier`, `crit`↔`CriticalChance`,
  `critPerLevel`↔`AimingPerkCritModifier`, `maxRange`↔`MaxRange`,
  `rangePerLevel`↔`AimingPerkRangeModifier`.
- **`Icon = X` resolves to `textures/Item_X.png`.** The `Item_` prefix belongs to the filename only
  and must never appear in the field. A missing icon file is silent.
- **`SwingSound = null` and `WeaponReloadType = handgun` are correct on every bow script** and must
  not be "fixed". The fire sound is routed through `RadArcheryBowFireSound.lua`; the nock animation
  is forced to `bownock` at runtime by `RadArcheryBowReload.lua`.
- **Scripts and translations load at game startup only.** `/reloadlua` does not re-read them; the
  in-game task requires a full game restart.
- **Commit messages** end with `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>`.

## File Structure

| File | Responsibility |
| --- | --- |
| `42/media/scripts/bows/CompoundBowRed.txt` | **create** — the normal-tier red bow: one `item` block and one `model` block |
| `42/media/scripts/bows/CompoundBowHeavyRed.txt` | **create** — the heavy-tier red bow, same shape |
| `42/media/scripts/bows/DiamondEdge320.txt` | **delete** |
| `42/media/scripts/bows/HoytCarbonRX7.txt` | **delete** |
| `42/media/scripts/models/RadArcheryModels.txt` | **modify** — header comment only; `model Crossbow` loses its last consumer |
| `42/media/lua/shared/RadArcheryRegistry.lua` | **modify** — 3 parallel tables, 2 rows out and 2 rows in each |
| `42/media/lua/server/item/RadArcheryLoot.lua` | **modify** — 4 `addItem` lines out, 4 in |
| `42/media/lua/shared/Translate/EN/ItemName.json` | **modify** — 2 keys out, 2 in |
| `42/media/lua/shared/Translate/EN/Tooltip.json` | **modify** — 2 keys out, 2 in |
| `CLAUDE.md` | **modify** — Contents, the stale shared-art note, and the new color-variant convention |

Art files already exist on disk and only need staging; no task creates or edits binary assets.

---

### Task 1: Remove the two placeholder-art compound bows

Removing first means the audit is green at every point afterwards, and no task ever has to reason
about five bows at once.

**Files:**
- Delete: `42/media/scripts/bows/DiamondEdge320.txt`
- Delete: `42/media/scripts/bows/HoytCarbonRX7.txt`
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (3 tables)
- Modify: `42/media/lua/server/item/RadArcheryLoot.lua:19-23`
- Modify: `42/media/lua/shared/Translate/EN/ItemName.json`
- Modify: `42/media/lua/shared/Translate/EN/Tooltip.json`

**Interfaces:**
- Consumes: nothing.
- Produces: a `RadArchery.Bows` / `BowReloadAnim` / `BowArcheryScaling` trio containing exactly
  `CrudeCarvedBow`, `CarvedBow`, `FineCarvedBow`. Tasks 2 and 3 append to these.

- [ ] **Step 1: Confirm the audit is green before touching anything**

Run from `RadArchery/`:

```bash
python tools/archery-skill-audit.py
```

Expected: `OK`. If it already fails, stop and report — this plan assumes a clean baseline.

- [ ] **Step 2: Delete both bow scripts**

```bash
git rm RadArchery/42/media/scripts/bows/DiamondEdge320.txt
git rm RadArchery/42/media/scripts/bows/HoytCarbonRX7.txt
```

- [ ] **Step 3: Run the audit to verify it now fails**

```bash
python tools/archery-skill-audit.py
```

Expected: FAIL with exactly two defects, one per deleted bow, of the form
`No bow script at <path>/DiamondEdge320.txt`. Both bows are still in `RadArchery.Bows` and
`BowArcheryScaling`, so the audit finds a registered bow whose script has vanished. This is the
audit proving it catches the drift we are about to fix.

- [ ] **Step 4: Remove the registry rows**

In `42/media/lua/shared/RadArcheryRegistry.lua`, three edits.

Replace:

```lua
RadArchery.Bows = {
    CrudeCarvedBow = true,
    CarvedBow      = true,
    FineCarvedBow  = true,
    DiamondEdge320 = true,
    HoytCarbonRX7  = true,
}
```

with:

```lua
RadArchery.Bows = {
    CrudeCarvedBow = true,
    CarvedBow      = true,
    FineCarvedBow  = true,
}
```

Replace:

```lua
RadArchery.BowReloadAnim = {
    CrudeCarvedBow = "bownock",
    CarvedBow      = "bownock",
    FineCarvedBow  = "bownock",
    DiamondEdge320 = "bownock",
    HoytCarbonRX7  = "bownock",
}
```

with:

```lua
RadArchery.BowReloadAnim = {
    CrudeCarvedBow = "bownock",
    CarvedBow      = "bownock",
    FineCarvedBow  = "bownock",
}
```

Delete these two lines from `RadArchery.BowArcheryScaling`:

```lua
    DiamondEdge320 = { hitChance = 45, hitChancePerLevel = 5, crit = 35, critPerLevel = 8, maxRange = 20.0, rangePerLevel = 1 },
    HoytCarbonRX7  = { hitChance = 55, hitChancePerLevel = 5, crit = 40, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
```

- [ ] **Step 5: Run the audit to verify it passes again**

```bash
python tools/archery-skill-audit.py
```

Expected: `OK`.

- [ ] **Step 6: Remove the loot entries**

In `42/media/lua/server/item/RadArcheryLoot.lua`, replace:

```lua
    -- Bows -- compound bows are the only lootable bows. The carved line is craft-only
    -- (Carving 1/4/9) and deliberately spawns nowhere.
    addItem("PawnShopGuns",    "Base.DiamondEdge320", 2)
    addItem("GunStoreCases",   "Base.DiamondEdge320", 2)

    addItem("PawnShopGuns",    "Base.HoytCarbonRX7",  1)
    addItem("GunStoreCases",   "Base.HoytCarbonRX7",  1)
```

with:

```lua
    -- Bows -- compound bows are the only lootable bows. The carved line is craft-only
    -- (Carving 1/4/9) and deliberately spawns nowhere.
    -- DiamondEdge320 and HoytCarbonRX7 were removed on 2026-08-06; the compound bows that
    -- replace them are added in the next commit.
```

- [ ] **Step 7: Remove the translation keys**

In `42/media/lua/shared/Translate/EN/ItemName.json`, delete these two lines:

```json
    "ItemName_Base.DiamondEdge320": "Diamond Edge 320",
    "ItemName_Base.HoytCarbonRX7": "Hoyt Carbon RX-7",
```

In `42/media/lua/shared/Translate/EN/Tooltip.json`, delete these two lines:

```json
    "Tooltip_DiamondEdge320": "A modern compound hunting bow. Cams and cables stack real power behind every arrow, with a fast draw and a steady hold. Silent, and its arrows are recoverable.",
    "Tooltip_HoytCarbonRX7": "A top-tier carbon compound bow. The hardest-hitting, longest-reaching, fastest-drawing bow here — a hunter's dream. Silent, with recoverable arrows.",
```

Both files must remain valid JSON — check that the line before your deletion does not now end in a
trailing comma before the closing `}`.

- [ ] **Step 8: Verify both JSON files still parse**

```bash
python -c "import json;[json.load(open(p,encoding='utf-8')) for p in ['RadArchery/42/media/lua/shared/Translate/EN/ItemName.json','RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json']];print('JSON OK')"
```

Run from the repo root. Expected: `JSON OK`. A trailing-comma mistake fails here with
`Expecting property name`.

- [ ] **Step 9: Verify no live references remain**

```bash
grep -rn "DiamondEdge320\|HoytCarbonRX7" RadArchery --include=*.txt --include=*.lua --include=*.json
```

Run from the repo root. Expected: exactly one hit — the header comment in
`42/media/scripts/models/RadArcheryModels.txt`, which Task 4 corrects. `planning/` is excluded by
the file filters and must not be edited; those documents are historical records.

- [ ] **Step 10: Run the other audits as a regression check**

```bash
python tools/nocked-arrow-audit.py
python tools/anim-audit.py
```

Expected: both pass. Neither should be affected; a failure means something unrelated was disturbed.

- [ ] **Step 11: Commit**

```bash
git add -A RadArchery/42/media
git commit -m "$(cat <<'EOF'
feat(radarchery)!: remove the placeholder-art compound bows

DiamondEdge320 and HoytCarbonRX7 were stat blocks wearing the crossbow's
art because no compound-bow mesh existed. Real meshes now do, so both are
removed ahead of the compound bow line that replaces them.

Existing saves holding either item will lose it. Accepted.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 2: Add the normal-tier Compound Bow

**Files:**
- Create: `42/media/scripts/bows/CompoundBowRed.txt`
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (3 tables)
- Modify: `42/media/lua/server/item/RadArcheryLoot.lua`
- Modify: `42/media/lua/shared/Translate/EN/ItemName.json`
- Modify: `42/media/lua/shared/Translate/EN/Tooltip.json`
- Stage (already on disk): `42/media/models_x/CompoundBow.fbx`,
  `42/media/textures/CompoundBow_Red.png`, `42/media/textures/Item_CompoundBow_Red.png`

**Interfaces:**
- Consumes: the three-bow registry trio from Task 1.
- Produces: item id `Base.CompoundBowRed`; model block name `CompoundBowRed`; registry key
  `CompoundBowRed` in all three tables; translation keys `ItemName_Base.CompoundBowRed` and
  `Tooltip_CompoundBowRed`. Task 3 mirrors this shape exactly.

- [ ] **Step 1: Create the bow script**

Create `42/media/scripts/bows/CompoundBowRed.txt` with exactly this content. Indentation matches
the existing bow scripts (a tab before `item`/`model`, four spaces inside).

```
module Base
{
	item CompoundBowRed
    {
        DisplayCategory  = Weapon,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Red Compound Bow,
        Icon             = CompoundBow_Red,
        WeaponSprite     = CompoundBowRed,
        StaticModel      = CompoundBowRed,
        WorldStaticModel = CompoundBowRed,
        Tooltip          = Tooltip_CompoundBowRed,
        Weight           = 2.1,

        AmmoType         = radarchery:carved_arrow,
        MaxAmmo          = 1,
        ClipSize         = 1,
        HaveChamber      = FALSE,
        ManuallyRemoveSpentRounds = FALSE,
        InsertAllBulletsReload = FALSE,

        MinDamage        = 1.25,
        MaxDamage        = 1.9,
        MinRange         = 0.61,
        MaxRange         = 23.0,
        CritDmgMultiplier = 4.0,

        SoundRadius      = 9,
        SoundVolume      = 7,
        SoundGain        = 0.6,
        NPCSoundBoost    = 1.0,

        FireMode              = Single,
        FireModePossibilities = Single,

        ReloadTime       = 22,
        AimingTime       = 30,
        RecoilDelay      = 19,

        HitChance        = 50,
        CriticalChance   = 38,
        MinAngle         = 0.93,
        KnockdownMod     = 3,
        AimingPerkCritModifier = 8,
        AimingPerkHitChanceModifier = 5,
        AimingPerkMinAngleModifier = 0.05,
        AimingPerkRangeModifier = 1,

        JamGunChance     = 0,
        ConditionLowerChanceOneIn = 45,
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
	model CompoundBowRed
    {
        mesh    = CompoundBow,
        texture = CompoundBow_Red,
        scale   = 0.01,

        /* Seeded from FineCarvedBow's tuned values -- these are PLACEHOLDERS for a different
           mesh and are expected to be wrong. Tune them in-game (see the plan's final task):
           world positions the bow on the ground, Bip01_Prop1 positions it in the hand, and
           muzzle sets where the arrow spawns. */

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

- [ ] **Step 2: Run the audit to verify it fails**

```bash
python tools/archery-skill-audit.py
```

Expected: FAIL with exactly one defect —
`<path>/CompoundBowRed.txt exists but 'CompoundBowRed' is not in RadArchery.Bows -- this bow is invisible to RadArcheryBow.lua, RadArcheryXP.lua's isBow() and the Archery scaling, and will always train (or leak) Aiming, never Archery.`

This is the check that catches a bow added to the scripts but never registered — the failure mode
this task exists to avoid.

- [ ] **Step 3: Add the three registry rows**

In `42/media/lua/shared/RadArcheryRegistry.lua`:

```lua
RadArchery.Bows = {
    CrudeCarvedBow = true,
    CarvedBow      = true,
    FineCarvedBow  = true,
    CompoundBowRed = true,
}
```

```lua
RadArchery.BowReloadAnim = {
    CrudeCarvedBow = "bownock",
    CarvedBow      = "bownock",
    FineCarvedBow  = "bownock",
    CompoundBowRed = "bownock",
}
```

Append to `RadArchery.BowArcheryScaling`, after the `FineCarvedBow` row:

```lua
    CompoundBowRed = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
```

- [ ] **Step 4: Run the audit to verify it passes**

```bash
python tools/archery-skill-audit.py
```

Expected: `OK`.

- [ ] **Step 5: Prove the drift check is live on the new bow**

Temporarily change `hitChance = 50` to `hitChance = 51` in the new scaling row and run:

```bash
python tools/archery-skill-audit.py
```

Expected: FAIL with
`CompoundBowRed DRIFT: registry hitChance=51 but CompoundBowRed.txt HitChance=50.`
Change it back to `50` and confirm `OK` again. Do not commit with `51` in place.

- [ ] **Step 6: Add the loot entries**

In `42/media/lua/server/item/RadArcheryLoot.lua`, replace the placeholder comment left by Task 1:

```lua
    -- DiamondEdge320 and HoytCarbonRX7 were removed on 2026-08-06; the compound bows that
    -- replace them are added in the next commit.
```

with:

```lua
    -- Weights are per TIER, not per item: when a second color is added to a tier, split these
    -- weights between the colors rather than giving each color the full weight, or the tier's
    -- overall spawn rate climbs with every color added.
    addItem("PawnShopGuns",  "Base.CompoundBowRed", 2)
    addItem("GunStoreCases", "Base.CompoundBowRed", 2)
```

- [ ] **Step 7: Add the translation keys**

In `42/media/lua/shared/Translate/EN/ItemName.json`, after the `FineCarvedBow` line:

```json
    "ItemName_Base.CompoundBowRed": "Red Compound Bow",
```

In `42/media/lua/shared/Translate/EN/Tooltip.json`, after the `Tooltip_FineCarvedBow` line:

```json
    "Tooltip_CompoundBowRed": "A modern compound hunting bow. Cams and cables stack real power behind every arrow, with a fast draw and a steady hold. Silent, and its arrows are recoverable.",
```

- [ ] **Step 8: Verify the JSON still parses**

```bash
python -c "import json;[json.load(open(p,encoding='utf-8')) for p in ['RadArchery/42/media/lua/shared/Translate/EN/ItemName.json','RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json']];print('JSON OK')"
```

Run from the repo root. Expected: `JSON OK`.

- [ ] **Step 9: Verify the tooltip key matches the script field**

```bash
grep -n "Tooltip_CompoundBowRed" RadArchery/42/media/scripts/bows/CompoundBowRed.txt RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json
```

Expected: one hit in each file. A mismatch renders the raw key in-game instead of the text.

- [ ] **Step 10: Verify every art file the script names exists on disk**

```bash
ls RadArchery/42/media/models_x/CompoundBow.fbx \
   RadArchery/42/media/textures/CompoundBow_Red.png \
   RadArchery/42/media/textures/Item_CompoundBow_Red.png
```

Expected: all three listed, no `No such file`. These correspond to `mesh = CompoundBow`,
`texture = CompoundBow_Red` and `Icon = CompoundBow_Red` respectively.

- [ ] **Step 11: Commit, staging the art**

```bash
git add RadArchery/42/media/scripts/bows/CompoundBowRed.txt \
        RadArchery/42/media/lua/shared/RadArcheryRegistry.lua \
        RadArchery/42/media/lua/server/item/RadArcheryLoot.lua \
        RadArchery/42/media/lua/shared/Translate/EN/ItemName.json \
        RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json \
        RadArchery/42/media/models_x/CompoundBow.fbx \
        RadArchery/42/media/textures/CompoundBow_Red.png \
        RadArchery/42/media/textures/Item_CompoundBow_Red.png
git commit -m "$(cat <<'EOF'
feat(radarchery): add the Red Compound Bow

The normal tier of the compound line, on the new CompoundBow mesh. Sits
between the two bows it replaces on damage, reach and accuracy, and stays
under Fine Carved's ~400 shots so the carved line keeps its durability
identity.

Model attachment offsets are seeded from FineCarvedBow and still need
in-game tuning.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 3: Add the heavy-tier Compound Bow

Structurally identical to Task 2. The code is repeated in full rather than referenced, because the
two bows differ in fourteen field values and a diff-by-description invites transcription errors.

**Files:**
- Create: `42/media/scripts/bows/CompoundBowHeavyRed.txt`
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (3 tables)
- Modify: `42/media/lua/server/item/RadArcheryLoot.lua`
- Modify: `42/media/lua/shared/Translate/EN/ItemName.json`
- Modify: `42/media/lua/shared/Translate/EN/Tooltip.json`
- Stage (already on disk): `42/media/models_x/CompoundBow_Heavy.fbx`,
  `42/media/textures/CompoundBow_Heavy_Red.png`,
  `42/media/textures/Item_CompoundBow_Heavy_Red.png`

**Interfaces:**
- Consumes: the four-bow registry trio from Task 2.
- Produces: item id `Base.CompoundBowHeavyRed`; model block `CompoundBowHeavyRed`; registry key
  `CompoundBowHeavyRed` in all three tables; translation keys `ItemName_Base.CompoundBowHeavyRed`
  and `Tooltip_CompoundBowHeavyRed`.

- [ ] **Step 1: Create the bow script**

Create `42/media/scripts/bows/CompoundBowHeavyRed.txt` with exactly this content.

```
module Base
{
	item CompoundBowHeavyRed
    {
        DisplayCategory  = Weapon,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Red Heavy Compound Bow,
        Icon             = CompoundBow_Heavy_Red,
        WeaponSprite     = CompoundBowHeavyRed,
        StaticModel      = CompoundBowHeavyRed,
        WorldStaticModel = CompoundBowHeavyRed,
        Tooltip          = Tooltip_CompoundBowHeavyRed,
        Weight           = 2.5,

        AmmoType         = radarchery:carved_arrow,
        MaxAmmo          = 1,
        ClipSize         = 1,
        HaveChamber      = FALSE,
        ManuallyRemoveSpentRounds = FALSE,
        InsertAllBulletsReload = FALSE,

        MinDamage        = 1.45,
        MaxDamage        = 2.2,
        MinRange         = 0.61,
        MaxRange         = 26.0,
        CritDmgMultiplier = 4.0,

        SoundRadius      = 10,
        SoundVolume      = 7,
        SoundGain        = 0.6,
        NPCSoundBoost    = 1.0,

        FireMode              = Single,
        FireModePossibilities = Single,

        ReloadTime       = 24,
        AimingTime       = 32,
        RecoilDelay      = 18,

        HitChance        = 55,
        CriticalChance   = 42,
        MinAngle         = 0.95,
        KnockdownMod     = 3,
        AimingPerkCritModifier = 8,
        AimingPerkHitChanceModifier = 5,
        AimingPerkMinAngleModifier = 0.05,
        AimingPerkRangeModifier = 1,

        JamGunChance     = 0,
        ConditionLowerChanceOneIn = 42,
        ConditionMax     = 9,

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
	model CompoundBowHeavyRed
    {
        mesh    = CompoundBow_Heavy,
        texture = CompoundBow_Heavy_Red,
        scale   = 0.01,

        /* Seeded from FineCarvedBow's tuned values -- these are PLACEHOLDERS for a different
           mesh and are expected to be wrong. The heavy mesh differs from CompoundBow, so these
           will need DIFFERENT values from CompoundBowRed's. Tune in-game. */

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

- [ ] **Step 2: Run the audit to verify it fails**

```bash
python tools/archery-skill-audit.py
```

Expected: FAIL with exactly one defect —
`<path>/CompoundBowHeavyRed.txt exists but 'CompoundBowHeavyRed' is not in RadArchery.Bows ...`

- [ ] **Step 3: Add the three registry rows**

In `42/media/lua/shared/RadArcheryRegistry.lua`:

```lua
RadArchery.Bows = {
    CrudeCarvedBow      = true,
    CarvedBow           = true,
    FineCarvedBow       = true,
    CompoundBowRed      = true,
    CompoundBowHeavyRed = true,
}
```

```lua
RadArchery.BowReloadAnim = {
    CrudeCarvedBow      = "bownock",
    CarvedBow           = "bownock",
    FineCarvedBow       = "bownock",
    CompoundBowRed      = "bownock",
    CompoundBowHeavyRed = "bownock",
}
```

And in `RadArchery.BowArcheryScaling`, replace the `CompoundBowRed` row with both rows so the
alignment stays consistent:

```lua
    CompoundBowRed      = { hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1 },
    CompoundBowHeavyRed = { hitChance = 55, hitChancePerLevel = 5, crit = 42, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
```

- [ ] **Step 4: Run the audit to verify it passes**

```bash
python tools/archery-skill-audit.py
```

Expected: `OK`. If it reports a `CompoundBowRed DRIFT` line, the realignment in Step 3 altered a
value — restore it to `hitChance = 50, hitChancePerLevel = 5, crit = 38, critPerLevel = 8, maxRange = 23.0, rangePerLevel = 1`.

- [ ] **Step 5: Add the loot entries**

In `42/media/lua/server/item/RadArcheryLoot.lua`, after the two `CompoundBowRed` lines:

```lua

    addItem("PawnShopGuns",  "Base.CompoundBowHeavyRed", 1)
    addItem("GunStoreCases", "Base.CompoundBowHeavyRed", 1)
```

The heavy tier is rarer than the normal tier, mirroring the weights the two removed bows held, so
total mod pressure on both lists is unchanged from before Task 1.

- [ ] **Step 6: Add the translation keys**

In `42/media/lua/shared/Translate/EN/ItemName.json`, after the `CompoundBowRed` line:

```json
    "ItemName_Base.CompoundBowHeavyRed": "Red Heavy Compound Bow",
```

In `42/media/lua/shared/Translate/EN/Tooltip.json`, after the `Tooltip_CompoundBowRed` line:

```json
    "Tooltip_CompoundBowHeavyRed": "A heavy-limbed compound bow built for the long shot. Nothing here hits harder or reaches further, but those limbs take a slow, deliberate draw. Silent, with recoverable arrows.",
```

- [ ] **Step 7: Verify the JSON still parses**

```bash
python -c "import json;[json.load(open(p,encoding='utf-8')) for p in ['RadArchery/42/media/lua/shared/Translate/EN/ItemName.json','RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json']];print('JSON OK')"
```

Run from the repo root. Expected: `JSON OK`.

- [ ] **Step 8: Verify every art file the script names exists on disk**

```bash
ls RadArchery/42/media/models_x/CompoundBow_Heavy.fbx \
   RadArchery/42/media/textures/CompoundBow_Heavy_Red.png \
   RadArchery/42/media/textures/Item_CompoundBow_Heavy_Red.png
```

Expected: all three listed. Note the mesh name in the script is `CompoundBow_Heavy` (underscore),
while the item and model block are `CompoundBowHeavyRed` (no underscores) — that asymmetry is
deliberate and matches the naming convention in the design doc.

- [ ] **Step 9: Confirm the two tiers point at different meshes**

```bash
grep -n "mesh\s*=" RadArchery/42/media/scripts/bows/CompoundBowRed.txt RadArchery/42/media/scripts/bows/CompoundBowHeavyRed.txt
```

Expected: `mesh = CompoundBow,` for the first and `mesh = CompoundBow_Heavy,` for the second. The
two tiers share a texture, so a copy-paste error here would render the wrong bow with nothing else
to give it away.

- [ ] **Step 10: Commit, staging the art but not the editor backup**

```bash
git add RadArchery/42/media/scripts/bows/CompoundBowHeavyRed.txt \
        RadArchery/42/media/lua/shared/RadArcheryRegistry.lua \
        RadArchery/42/media/lua/server/item/RadArcheryLoot.lua \
        RadArchery/42/media/lua/shared/Translate/EN/ItemName.json \
        RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json \
        RadArchery/42/media/models_x/CompoundBow_Heavy.fbx \
        RadArchery/42/media/textures/CompoundBow_Heavy_Red.png \
        RadArchery/42/media/textures/Item_CompoundBow_Heavy_Red.png
git commit -m "$(cat <<'EOF'
feat(radarchery): add the Red Heavy Compound Bow

The top tier of the compound line, on its own heavier mesh. Hits harder,
reaches further and aims truer than the normal compound bow, paying for it
in weight and draw speed, and still lands under Fine Carved's ~400 shots.

Model attachment offsets are seeded from FineCarvedBow and still need
in-game tuning.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

Do **not** stage `RadArchery/42/media/textures/CompoundBow_Heavy_Red.png~` — it is an editor backup
that the engine ignores.

---

### Task 4: Correct the stale documentation

The two removed bows are named in prose that is now false. This is its own task because it is the
one change a reviewer might reject on wording alone without touching any behaviour.

**Files:**
- Modify: `42/media/scripts/models/RadArcheryModels.txt:10-12`
- Modify: `CLAUDE.md`

**Interfaces:**
- Consumes: the finished item set from Tasks 1–3.
- Produces: nothing consumed by later tasks.

- [ ] **Step 1: Correct the model script's header comment**

In `42/media/scripts/models/RadArcheryModels.txt`, replace:

```
         model Crossbow      <- StaticModel / WorldStaticModel on DiamondEdge320 and
                                HoytCarbonRX7, whose own model blocks also use
                                mesh = Crossbow, texture = Crossbow.
```

with:

```
         model Crossbow      <- NO LONGER REFERENCED BY ANY ITEM. Its last consumers,
                                DiamondEdge320 and HoytCarbonRX7, were removed on
                                2026-08-06 when the compound bows moved to their own
                                meshes. The block is kept solely for the crossbow's
                                return; do not delete it as "dead", and do not
                                redefine it in the crossbow's own script.
```

- [ ] **Step 2: Verify the grep from Task 1 Step 9 is now fully clean**

```bash
grep -rn "DiamondEdge320\|HoytCarbonRX7" RadArchery --include=*.txt --include=*.lua --include=*.json
```

Run from the repo root. Expected: exactly two hits, both inside the comment you just wrote in
`RadArcheryModels.txt`, and both describing the removal rather than claiming a live reference.

- [ ] **Step 3: Update the Contents section of `CLAUDE.md`**

Replace the first paragraph under `## Contents`:

```
Five bows, three arrows, two arrow-only quivers. Three of the bows are the **carved line** --
Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted with the vanilla **Carving** skill at
levels 1 / 4 / 9 and craft-only, in no loot table.
```

with:

```
Five bows, three arrows, two arrow-only quivers. Three of the bows are the **carved line** --
Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted with the vanilla **Carving** skill at
levels 1 / 4 / 9 and craft-only, in no loot table. The other two are the **compound line** --
Red Compound Bow and Red Heavy Compound Bow -- loot-only, and the only lootable bows.

**The compound line was rebuilt on 2026-08-06.** `DiamondEdge320` and `HoytCarbonRX7` were
removed entirely; they were stat blocks wearing the crossbow's art because no compound-bow mesh
existed. Their replacements sit on real meshes and are structured for cosmetic **color
variants**: one mesh per tier, one texture per color. Existing saves holding either removed item
lose it -- accepted.
```

- [ ] **Step 4: Correct the stale claim in the shared-art note**

In the `- **Shared art keeps crossbow names:**` bullet, replace:

```
The two
  compound bows use `model Crossbow` and the `Item_Crossbow` icon; `CarbonHuntingArrow` uses
  `model CrossbowBolt` and both arrows use the `Item_CrossbowBolt` icon.
```

with:

```
`model Crossbow` is no longer referenced by any item as of 2026-08-06 -- the two compound bows
  that used it were removed -- and is kept only for the crossbow's return. `model CrossbowBolt`
  is still live: `CarbonHuntingArrow` uses it, and both arrows use the `Item_CrossbowBolt` icon.
```

- [ ] **Step 5: Add the color-variant convention to `CLAUDE.md`**

Add this bullet to `## Key mechanics`, immediately after the `**Shared art keeps crossbow names:**`
bullet:

```
- **Compound bow color variants are separate items, one script file each.** `ModelScript` holds a
  single `textureName` (`scripting/objects/ModelScript.java:27`) -- there is no texture-choice
  list -- so one color means one `model` block, and one `model` block means one `item`. Colors
  within a tier share a mesh and differ only by texture, and are mechanically identical;
  **`tools/archery-skill-audit.py` requires each bow's script file to be named `<ItemID>.txt`**
  (it globs `scripts/bows/*.txt` and fails on any stem missing from `RadArchery.Bows`, :380-387),
  so never put two bow items in one file. Naming: item `CompoundBow[Heavy]<Color>`, mesh
  `CompoundBow[_Heavy]`, texture `CompoundBow[_Heavy]_<Color>`, icon field the same as the
  texture, display name "`<Color>` \[Heavy\] Compound Bow". **Adding a color:** drop the two
  PNGs, copy the tier's existing script file and change the item name, display name, tooltip key,
  icon and texture, add one row to each of `RadArchery.Bows` / `BowReloadAnim` /
  `BowArcheryScaling`, add the two translation keys, and **split the tier's existing loot weights
  between the colors** rather than giving each the full weight. Copy the tuned attachment offsets
  from the tier's existing variant; do not re-derive them.
```

- [ ] **Step 6: Re-run all three audits as a final regression check**

```bash
python tools/archery-skill-audit.py
python tools/nocked-arrow-audit.py
python tools/anim-audit.py
```

Expected: `OK` / pass / pass. Documentation edits cannot affect these, so any failure means an
earlier task's change was disturbed.

- [ ] **Step 7: Commit**

```bash
git add RadArchery/42/media/scripts/models/RadArcheryModels.txt RadArchery/CLAUDE.md
git commit -m "$(cat <<'EOF'
docs(radarchery): record the compound bow rebuild

Corrects two now-false claims about model Crossbow's consumers, and adds
the color-variant convention: why each color must be its own item and its
own <ItemID>.txt file, and the checklist for adding one.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 5: In-game verification and attachment tuning

**This task cannot be completed by an agent** — it needs the game running and a human eye on where
the bow sits in the character's hand. Everything before it is verifiable offline; nothing after it
depends on it. Hand this task to the user.

**Files:**
- Modify (values only): `42/media/scripts/bows/CompoundBowRed.txt` — the three `attachment` blocks
- Modify (values only): `42/media/scripts/bows/CompoundBowHeavyRed.txt` — the three `attachment`
  blocks

**Interfaces:**
- Consumes: both committed bow scripts, with seeded placeholder offsets.
- Produces: tuned offsets. No other file depends on these values.

- [ ] **Step 1: Restart the game completely**

Not `/reloadlua` — scripts and translation JSON load at startup only. Enable RadArchery, load a
world.

- [ ] **Step 2: Check the console for art-name mismatches**

Open `%USERPROFILE%\Zomboid\console.txt` and search for `CompoundBow`.

Expected: **no** `no such mesh`, `no such texture`, or `Model not found` lines. Any of them means a
name in a script disagrees with a filename on disk — the string in the warning is the name the
script asked for.

- [ ] **Step 3: Spawn both bows and an arrow**

In the in-game Lua console:

```lua
local inv = getPlayer():getInventory()
inv:AddItem("Base.CompoundBowRed")
inv:AddItem("Base.CompoundBowHeavyRed")
inv:AddItems("Base.CarbonHuntingArrow", 20)
```

Expected: two distinct items appear. Each shows its own inventory icon (a blank slot means the
`Icon` field and the `Item_*.png` filename disagree), and each reads "Red Compound Bow" /
"Red Heavy Compound Bow" rather than a raw `ItemName_Base.*` key.

- [ ] **Step 4: Confirm the tooltips resolve**

Hover each bow. Expected: prose text, not the raw keys `Tooltip_CompoundBowRed` /
`Tooltip_CompoundBowHeavyRed`. A raw key means the script's `Tooltip` field and the JSON key
disagree, or the game was not fully restarted.

- [ ] **Step 5: Verify the stats the registry claims**

Equip each bow in turn, with Archery at 0, and run:

```lua
local w = getPlayer():getPrimaryHandItem()
print(w:getType() .. " hit=" .. tostring(w:getHitChance())
    .. " crit=" .. tostring(w:getCriticalChance())
    .. " range=" .. tostring(w:getMaxRange())
    .. " dmg=" .. tostring(w:getMinDamage()) .. "-" .. tostring(w:getMaxDamage()))
```

| Bow | Archery 0 | Archery 10 |
| --- | --- | --- |
| `CompoundBowRed` | hit 50, crit 38.0, range 23.0 | hit 100, crit 118.0, range 28.0 |
| `CompoundBowHeavyRed` | hit 55, crit 42.0, range 26.0 | hit 105, crit 122.0, range 31.0 |

Damage is unaffected by Archery and reads 1.25–1.9 and 1.45–2.2 respectively, **plus the bound
arrow's bonus** — `CarbonHuntingArrow` adds +0.30/+0.50, so expect 1.55–2.4 and 1.75–2.7 with
hunting arrows bound.

Archery 10 uses `maxRange + rangePerLevel * (level / 2)` (`RadArcheryAiming.lua:101`), which is why
range gains 5 and not 10. Set the level with the same call the Archery regression doc uses:

```lua
getPlayer():setPerkLevelDebug(Perks.Archery, 10)
```

and back down with `setPerkLevelDebug(Perks.Archery, 0)`. Re-equip the bow after changing the
level — `RadArcheryAiming.lua` rescales on equip and on player update, so the printed values
follow within a tick.

The `hit` values above exceed 95 deliberately; `CombatManager.java:2651` clamps at 95 when firing,
but `getHitChance()` reports the raw field.

- [ ] **Step 6: Tune the in-hand offset for each bow**

Equip a bow. Judge whether it sits correctly in the hand. If not, edit `attachment Bip01_Prop1` in
that bow's script — `offset` is `x y z` in metres at the model's 0.01 scale, `rotate` is degrees
`x y z`. Each edit needs a **full game restart** to take effect.

Record the values that look right. Expect the two bows to need different values; they are different
meshes.

- [ ] **Step 7: Tune the ground offset for each bow**

Drop each bow. If it floats, sinks or lies at a wrong angle, edit that bow's `attachment world`
block and restart. `FineCarvedBow`'s seeded value is a reasonable starting point for a bow-shaped
mesh lying flat.

- [ ] **Step 8: Tune the arrow spawn point for each bow**

Nock an arrow and fire. The arrow should leave from the bow's centre, not from the limb tip or
mid-air. If not, edit that bow's `attachment muzzle` block and restart.

While here, confirm the rest of the firing loop: the off-hand display arrow appears while nocked
and disappears on release, the release sound plays, and the arrow is recoverable from a hit.

- [ ] **Step 9: Confirm Archery XP, not Aiming**

With Archery reset to 0 via `getPlayer():setPerkLevelDebug(Perks.Archery, 0)`, hit a zombie with
each bow and check the skills panel. Expected: Archery
gains XP; Aiming does not. If Aiming gains instead, the bow is missing from `RadArchery.Bows` —
but Task 2 and Task 3 both proved the audit catches that, so this is a belt-and-braces check.

- [ ] **Step 10: Commit the tuned offsets**

Only if Steps 6–8 changed any values:

```bash
git add RadArchery/42/media/scripts/bows/CompoundBowRed.txt \
        RadArchery/42/media/scripts/bows/CompoundBowHeavyRed.txt
git commit -m "$(cat <<'EOF'
fix(radarchery): tune the compound bow attachment offsets

Replaces the FineCarvedBow-seeded placeholders with values tuned in-game
for each mesh: in-hand position, ground pose and arrow spawn point.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

- [ ] **Step 11: Update the design doc's status**

In `RadArchery/planning/2026-08-06-compound-bow-design.md`, change the header line
`Status: approved, not yet implemented` to `Status: implemented 2026-08-06` and commit it with the
message `docs(radarchery): mark the compound bow design implemented`.

---

## Deferred, deliberately

Not in scope for this plan, recorded so they are not mistaken for oversights:

- **More colors.** Only red art exists. The convention and the "adding a color" checklist ship in
  `CLAUDE.md` (Task 4 Step 5); the second color is a separate, small piece of work.
- **A shared-texture audit.** The two tiers currently share a byte-identical texture, so a
  mis-set `mesh` would be visually subtle. Task 3 Step 9 greps for it once; a permanent tool check
  is not worth building for two files.
- **Heavy mesh poly count.** `CompoundBow_Heavy.fbx` is 8.2 MB against the normal bow's 1.65 MB.
  Flagged in the design doc's risk table for a later look if load or render cost becomes a problem.
