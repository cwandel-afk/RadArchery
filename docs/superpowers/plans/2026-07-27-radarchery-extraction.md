# RadArchery Extraction Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Extract all archery content (bows, crossbows, arrows, quivers, animations, assets, Lua) out of RadGunMod into a new, fully standalone `RadArchery` mod in the same monorepo.

**Architecture:** RadArchery is a new top-level mod folder `mods/RadArchery/` (same git repo, no `require` on RadGunMod). Archery files are `git mv`'d to preserve history, then all `RadGunMod`/`radgunmod:` tokens are blanket-renamed to `RadArchery`/`radarchery:` across the moved Lua **and** AnimSets XML in one coordinated pass (they share anim-variable name strings). Extracted-from-mixed-files data (registry tables, loot rules, the `CrossbowFire` sound, translation keys) is written fresh into RadArchery and deleted from RadGunMod. The crossbow drops its 7 firearm-scope mounts.

**Tech Stack:** Project Zomboid Build 42 mod (no build step; game loads at runtime). Lua 5.1 (Kahlua), `.txt` script definitions, JSON translations, XML AnimSets, `.glb` anims, `.fbx` models, `.png` textures, `.ogg` sound.

## Global Constraints

- **Repo root:** `C:/Users/cwand/Zomboid/mods` (the `mods/` folder is one git repo; no remote). All `git` paths below are absolute so they work from any cwd.
- **Branch:** all work on `extract-radarchery`, branched from `bows-and-arrows`.
- **Item IDs stay in `module Base`** (`Base.WoodenArrow`, `Base.Crossbow`, …). Never rename item IDs — it breaks recipes, loot, and AmmoType bindings.
- **AmmoType namespace** renames `radgunmod:` → `radarchery:` everywhere it appears (registries.lua, both bow/crossbow AmmoType script fields, and the `RadArchery.BowArrows` table). All references must change together.
- **Lua/XML identifier rename:** every literal `RadGunMod` in a moved archery file → `RadArchery` (global table, file names, `AcceptItemFunction` name, loot guard, AND the three shared anim-variable tokens `RadGunModRangedType`/`RadGunModBowShot`/`RadGunModFiring` that appear in both AnimSets XML and Lua).
- **No placeholder assets.** `CrossbowFire.ogg` still does not exist and is NOT fabricated; its sound event resolves to silence until a real file is supplied (unchanged behavior).
- **`mod.info` version floor:** `versionMin=42.12.13` (match RadGunMod).
- **Verification is grep + git + in-game** (there is no unit-test framework). Each task ends with a concrete check; final runtime verification is Task 9.
- **Commit after each task.** Do not push unless the user asks.

---

### Task 1: Branch and scaffold the RadArchery mod

**Files:**
- Create: `RadArchery/mod.info`
- Create: `RadArchery/42/mod.info`
- Create: directory skeleton under `RadArchery/42/media/`

**Interfaces:**
- Produces: the `RadArchery/` mod folder that all later tasks move files into. Mod id `RadArchery`.

- [ ] **Step 1: Create the branch**

```bash
git -C "C:/Users/cwand/Zomboid/mods" checkout -b extract-radarchery
```
Expected: `Switched to a new branch 'extract-radarchery'`

- [ ] **Step 2: Create the directory skeleton**

```bash
mkdir -p "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/scripts" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/client" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/server/item" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/shared/Translate/EN" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/models_x" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/textures" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/42/media/sound" \
         "C:/Users/cwand/Zomboid/mods/RadArchery/planning"
```

- [ ] **Step 3: Write `RadArchery/mod.info`** (identical copy goes in `42/`)

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/mod.info`:
```
name=RadArchery
id=RadArchery
author=cwand
modversion=1.0
versionMin=42.12.13
description=Adds bows and crossbows to Project Zomboid: three bows (Makeshift Bow, Diamond Edge 320, Hoyt Carbon RX-7), a crossbow, wooden and carbon hunting arrows, crossbow bolts, and two arrow quivers. Dynamic arrow binding, recoverable arrows/bolts, custom draw/fire/reload animations, and craftable low-tier gear. Fully standalone.
```

- [ ] **Step 4: Write the identical `RadArchery/42/mod.info`**

Write the exact same content to `C:/Users/cwand/Zomboid/mods/RadArchery/42/mod.info`.

- [ ] **Step 5: Verify and commit**

```bash
ls "C:/Users/cwand/Zomboid/mods/RadArchery/42/media"
git -C "C:/Users/cwand/Zomboid/mods" add RadArchery
git -C "C:/Users/cwand/Zomboid/mods" commit -m "feat(radarchery): scaffold standalone mod folder + mod.info"
```
Expected: the skeleton dirs list; commit succeeds.

---

### Task 2: Move archery assets (anims, animsets, models, textures, registries.lua)

**Files:**
- Move (whole dir): `RadGunMod/42/media/AnimSets` → `RadArchery/42/media/AnimSets`
- Move (whole dir): `RadGunMod/42/media/anims_X` → `RadArchery/42/media/anims_X`
- Move (4 files): `RadGunMod/42/media/models_x/{MakeshiftBow,MakeshiftArrow,Crossbow,CrossbowBolt}.fbx` → `RadArchery/42/media/models_x/`
- Move (6 files): `RadGunMod/42/media/textures/{MakeshiftBow,MakeshiftArrow,Crossbow,CrossbowBolt,Item_Crossbow,Item_CrossbowBolt}.png` → `RadArchery/42/media/textures/`
- Move (whole file): `RadGunMod/42/media/registries.lua` → `RadArchery/42/media/registries.lua`

**Interfaces:**
- Produces: all archery binary assets + the AmmoType registration file under RadArchery. `AnimSets/` and `anims_X/` are 100% archery (verified) so they move whole.

- [ ] **Step 1: Move the whole-dir assets and registries.lua**

```bash
M="C:/Users/cwand/Zomboid/mods"
git -C "$M" mv RadGunMod/42/media/AnimSets   RadArchery/42/media/AnimSets
git -C "$M" mv RadGunMod/42/media/anims_X    RadArchery/42/media/anims_X
git -C "$M" mv RadGunMod/42/media/registries.lua RadArchery/42/media/registries.lua
```

- [ ] **Step 2: Move the 4 model files**

```bash
M="C:/Users/cwand/Zomboid/mods"
for f in MakeshiftBow MakeshiftArrow Crossbow CrossbowBolt; do
  git -C "$M" mv "RadGunMod/42/media/models_x/$f.fbx" "RadArchery/42/media/models_x/$f.fbx"
done
```

- [ ] **Step 3: Move the 6 texture files**

```bash
M="C:/Users/cwand/Zomboid/mods"
for f in MakeshiftBow MakeshiftArrow Crossbow CrossbowBolt Item_Crossbow Item_CrossbowBolt; do
  git -C "$M" mv "RadGunMod/42/media/textures/$f.png" "RadArchery/42/media/textures/$f.png"
done
```

- [ ] **Step 4: Verify no archery assets remain in RadGunMod, and gun assets untouched**

```bash
M="C:/Users/cwand/Zomboid/mods"
echo "should be empty:"; ls "$M/RadGunMod/42/media/AnimSets" "$M/RadGunMod/42/media/anims_X" 2>&1
echo "gun models still present:"; ls "$M/RadGunMod/42/media/models_x/BerettaM9.fbx"
echo "archery models moved:"; ls "$M/RadArchery/42/media/models_x"
```
Expected: the two dirs error as "No such file"; `BerettaM9.fbx` still lists; the 4 archery `.fbx` list under RadArchery.

- [ ] **Step 5: Commit**

```bash
git -C "C:/Users/cwand/Zomboid/mods" commit -m "refactor(radarchery): move archery anims, models, textures, registries.lua"
```

---

### Task 3: Move archery scripts, strip crossbow optics, add sound script

**Files:**
- Move (dirs): `scripts/bows`, `scripts/quivers` → RadArchery
- Move (files): `scripts/crossbows/Crossbow.txt`, `scripts/ammo/{WoodenArrow,CarbonHuntingArrow,CrossbowBolt}.txt` → RadArchery
- Move+rename: `scripts/crafting/RadGunModBowRecipes.txt` → `RadArchery/.../scripts/crafting/RadArcheryBowRecipes.txt`; `RadGunModCrossbowRecipes.txt` → `RadArcheryCrossbowRecipes.txt`
- Modify: `RadArchery/42/media/scripts/crossbows/Crossbow.txt` (remove 7 `ModelWeaponPart … Scope` lines + `attachment Scope` block)
- Create: `RadArchery/42/media/scripts/sounds/radarchery_sounds.txt`

**Interfaces:**
- Produces: archery item/recipe scripts under RadArchery and a `CrossbowFire` sound event scoped to RadArchery. Note: recipe *IDs* (`MakeMakeshiftBow`, etc.) are unchanged; inputs are all vanilla items.
- Consumes: nothing yet (token rename happens in Task 5).

- [ ] **Step 1: Create script subdirs and move scripts**

```bash
M="C:/Users/cwand/Zomboid/mods"
mkdir -p "$M/RadArchery/42/media/scripts/crossbows" \
         "$M/RadArchery/42/media/scripts/ammo" \
         "$M/RadArchery/42/media/scripts/crafting" \
         "$M/RadArchery/42/media/scripts/sounds"
git -C "$M" mv RadGunMod/42/media/scripts/bows    RadArchery/42/media/scripts/bows
git -C "$M" mv RadGunMod/42/media/scripts/quivers RadArchery/42/media/scripts/quivers
git -C "$M" mv RadGunMod/42/media/scripts/crossbows/Crossbow.txt RadArchery/42/media/scripts/crossbows/Crossbow.txt
git -C "$M" mv RadGunMod/42/media/scripts/ammo/WoodenArrow.txt        RadArchery/42/media/scripts/ammo/WoodenArrow.txt
git -C "$M" mv RadGunMod/42/media/scripts/ammo/CarbonHuntingArrow.txt RadArchery/42/media/scripts/ammo/CarbonHuntingArrow.txt
git -C "$M" mv RadGunMod/42/media/scripts/ammo/CrossbowBolt.txt       RadArchery/42/media/scripts/ammo/CrossbowBolt.txt
git -C "$M" mv RadGunMod/42/media/scripts/crafting/RadGunModBowRecipes.txt       RadArchery/42/media/scripts/crafting/RadArcheryBowRecipes.txt
git -C "$M" mv RadGunMod/42/media/scripts/crafting/RadGunModCrossbowRecipes.txt  RadArchery/42/media/scripts/crafting/RadArcheryCrossbowRecipes.txt
```

- [ ] **Step 2: Strip the 7 optics `ModelWeaponPart` lines from the crossbow**

In `C:/Users/cwand/Zomboid/mods/RadArchery/42/media/scripts/crossbows/Crossbow.txt`, delete these 7 lines exactly:
```
        ModelWeaponPart = Base.TrijiconMRO Base.TrijiconMRO Scope Scope,
        ModelWeaponPart = Base.AimpointPRO Base.AimpointPRO Scope Scope,
        ModelWeaponPart = Base.HolosunHS510C Base.HolosunHS510C Scope Scope,
        ModelWeaponPart = Base.EOTech512 Base.EOTech512 Scope Scope,
        ModelWeaponPart = Base.TrijiconACOG432 Base.TrijiconACOG432 Scope Scope,
        ModelWeaponPart = Base.VortexStrikeEagle Base.VortexStrikeEagle Scope Scope,
        ModelWeaponPart = Base.VortexRazorGen3 Base.VortexRazorGen3 Scope Scope,
```

- [ ] **Step 3: Remove the `attachment Scope` block from the crossbow model**

In the same file, delete this block from the `model Crossbow { … }` section:
```
        attachment Scope
        {
            offset = 0.0000 0.0815 -0.1147,
            rotate = -0.1344 0.0000 0.0000,
            scale = 1.3009,
        }
```
Keep the `world`, `Bip01_Prop1`, and `muzzle` attachment blocks and `AttachmentType = Rifle`.

- [ ] **Step 4: Create `radarchery_sounds.txt`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/42/media/scripts/sounds/radarchery_sounds.txt`:
```
module Base
{
    /* RadArchery custom sounds.

       CrossbowFire — the crossbow's release/thwip, ALSO reused as the bow release cue
       (lua/client/RadArcheryBowFireSound.lua plays it on the arrow-release frame).
       Points at media/sound/CrossbowFire.ogg, which does not exist yet; until the .ogg is
       dropped in, the event resolves to no audio (harmless). Custom file= clips must be
       played with character:playSoundLocal(), not the world-emitter path. distanceMax is
       short: a bow/crossbow is quiet and should not carry like a gunshot. */
    sound CrossbowFire
    {
        category = Item,
        maxInstancesPerEmitter = 2,
        clip
        {
            file = media/sound/CrossbowFire.ogg,
            volume = 0.6,
            distanceMax = 40,
        }
    }
}
```

- [ ] **Step 5: Verify optics gone, scripts moved, sound present**

```bash
M="C:/Users/cwand/Zomboid/mods"
echo "crossbow optics (expect none):"; grep -c "ModelWeaponPart" "$M/RadArchery/42/media/scripts/crossbows/Crossbow.txt"
echo "crossbow Scope attachment (expect 0):"; grep -c "attachment Scope" "$M/RadArchery/42/media/scripts/crossbows/Crossbow.txt"
echo "RadGunMod crossbows dir (expect empty):"; ls "$M/RadGunMod/42/media/scripts/crossbows" 2>&1
echo "sound script:"; ls "$M/RadArchery/42/media/scripts/sounds/radarchery_sounds.txt"
```
Expected: `0`, `0`, "No such file"/empty, the sound file path.

- [ ] **Step 6: Commit**

```bash
git -C "C:/Users/cwand/Zomboid/mods" add RadArchery RadGunMod
git -C "C:/Users/cwand/Zomboid/mods" commit -m "refactor(radarchery): move archery scripts, drop crossbow optics, add sound script"
```

---

### Task 4: Move and rename archery Lua handler files

**Files:**
- Move+rename (client): the 9 `RadGunMod{Bow,BowAnim,BowFireLock,BowFireSound,BowReload,BowUnload,Crossbow,CrossbowReload,CrossbowUnload}.lua` → `RadArchery*.lua`
- Move+rename (shared): `RadGunModQuiver.lua` → `RadArcheryQuiver.lua`

**Interfaces:**
- Produces: renamed handler files in place (their file *contents* still say `RadGunMod` — the blanket token rename is Task 5). Splitting the move from the token-rename keeps each step reviewable.

- [ ] **Step 1: Move + rename the 9 client handlers**

```bash
M="C:/Users/cwand/Zomboid/mods"
for f in Bow BowAnim BowFireLock BowFireSound BowReload BowUnload Crossbow CrossbowReload CrossbowUnload; do
  git -C "$M" mv "RadGunMod/42/media/lua/client/RadGunMod$f.lua" "RadArchery/42/media/lua/client/RadArchery$f.lua"
done
```

- [ ] **Step 2: Move + rename the shared quiver handler**

```bash
M="C:/Users/cwand/Zomboid/mods"
mkdir -p "$M/RadArchery/42/media/lua/shared"
git -C "$M" mv RadGunMod/42/media/lua/shared/RadGunModQuiver.lua RadArchery/42/media/lua/shared/RadArcheryQuiver.lua
```

- [ ] **Step 3: Verify RadGunMod client dir has no archery handlers left**

```bash
M="C:/Users/cwand/Zomboid/mods"
echo "expect none:"; ls "$M/RadGunMod/42/media/lua/client" | grep -iE "bow|crossbow" || echo "(clean)"
echo "moved (expect 9):"; ls "$M/RadArchery/42/media/lua/client" | wc -l
```
Expected: `(clean)`; `9`.

- [ ] **Step 4: Commit**

```bash
git -C "C:/Users/cwand/Zomboid/mods" commit -m "refactor(radarchery): move + rename archery Lua handler files"
```

---

### Task 5: Blanket-rename tokens across the moved RadArchery tree

**Files (modify in place, all under `RadArchery/42/media/`):**
- All 9 client handlers + `lua/shared/RadArcheryQuiver.lua`
- All `AnimSets/**/*.xml`
- `registries.lua`
- `scripts/bows/*.txt`, `scripts/crossbows/Crossbow.txt`
- `scripts/quivers/HuntingQuiver.txt`, `scripts/quivers/MakeshiftQuiver.txt`

**Interfaces:**
- Produces: a RadArchery tree with zero `RadGunMod`/`radgunmod:` tokens. The `RadGunMod.*` reads in handlers become `RadArchery.*` (satisfied by the registry created in Task 6); the shared anim-variable tokens are renamed in XML setters and Lua readers simultaneously so they stay in sync; `AcceptItemFunction.RadGunMod_Arrows` becomes `RadArchery_Arrows` in both the Lua definition and the two quiver scripts.

- [ ] **Step 1: Rename `RadGunMod` → `RadArchery` across Lua + AnimSets XML**

```bash
M="C:/Users/cwand/Zomboid/mods/RadArchery/42/media"
grep -rl "RadGunMod" "$M/lua" "$M/AnimSets" | while read -r f; do
  sed -i 's/RadGunMod/RadArchery/g' "$f"
done
```
This covers: the `RadArchery = RadArchery or {}` global, every `RadArchery.Bows/.Crossbows/.BowArrows/…` read, the `AcceptItemFunction.RadArchery_Arrows` definition, the loot-guard/comment references, and the shared anim-variable tokens `RadArcheryRangedType`/`RadArcheryBowShot`/`RadArcheryFiring` in both the XML `SetVariable` events and the Lua that reads them.

- [ ] **Step 2: Rename the AmmoType namespace `radgunmod:` → `radarchery:`**

```bash
M="C:/Users/cwand/Zomboid/mods/RadArchery/42/media"
grep -rl "radgunmod:" "$M/lua" "$M/scripts" "$M/registries.lua" | while read -r f; do
  sed -i 's/radgunmod:/radarchery:/g' "$f"
done
```
This updates `registries.lua` (3 `AmmoType.register` calls), the 3 bow `AmmoType = …` fields, the crossbow `AmmoType = …` field, and the `RadArcheryBow.lua` comment. (The `RadArchery.BowArrows` `ammoType` values are set in Task 6 already using `radarchery:`.)

- [ ] **Step 3: Rename `AcceptItemFunction.RadGunMod_Arrows` in the two quiver scripts**

The quiver `.txt` scripts reference the function; the sed in Step 1 only touched `lua`+`AnimSets`. Update the scripts:
```bash
M="C:/Users/cwand/Zomboid/mods/RadArchery/42/media"
sed -i 's/AcceptItemFunction.RadGunMod_Arrows/AcceptItemFunction.RadArchery_Arrows/g' \
  "$M/scripts/quivers/HuntingQuiver.txt" "$M/scripts/quivers/MakeshiftQuiver.txt"
```

- [ ] **Step 4: Verify zero stale tokens remain in RadArchery**

```bash
M="C:/Users/cwand/Zomboid/mods/RadArchery"
echo "RadGunMod (expect 0):"; grep -rc "RadGunMod" "$M" | grep -v ":0" || echo "(none)"
echo "radgunmod: (expect 0):"; grep -rc "radgunmod:" "$M" | grep -v ":0" || echo "(none)"
echo "anim var setter/reader match (expect matching counts):"
grep -rc "RadArcheryBowShot" "$M/42/media/AnimSets" "$M/42/media/lua/client/RadArcheryBowFireSound.lua"
```
Expected: `(none)` for both token checks; `RadArcheryBowShot` present in both the XML and the fire-sound handler.

- [ ] **Step 5: Commit**

```bash
git -C "C:/Users/cwand/Zomboid/mods" add RadArchery
git -C "C:/Users/cwand/Zomboid/mods" commit -m "refactor(radarchery): rename RadGunMod->RadArchery tokens across lua, xml, scripts"
```

---

### Task 6: Create RadArchery's extracted data files (registry, loot, translations)

**Files:**
- Create: `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`
- Create: `RadArchery/42/media/lua/server/item/RadArcheryLoot.lua`
- Create: `RadArchery/42/media/lua/shared/Translate/EN/ItemName.json`
- Create: `RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json`

**Interfaces:**
- Produces: the `RadArchery` global tables (`Bows`, `BowReloadAnim`, `BowArrows`, `BowArrowPreference`, `Crossbows`) consumed by the handlers renamed in Task 5; the archery loot injection; and archery item names/tooltips.

- [ ] **Step 1: Write `RadArcheryRegistry.lua`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`:
```lua
-- Shared registry for RadArchery. The archery client handlers read these tables and
-- never need to change when you add a bow/crossbow/arrow — just edit the data here.

RadArchery = RadArchery or {}

-- Crossbows: gun item type (getType()) -> per-crossbow profile.
--   * lua/client/RadArcheryCrossbow.lua rolls bolt recovery on each zombie hit:
--       recoverChance -> % chance the fired bolt is recoverable from that hit
--       bolt          -> full item key of the bolt dropped on recovery
--   * lua/client/RadArcheryCrossbowReload.lua + RadArcheryCrossbowUnload.lua give the
--     crossbow custom reload/unload anims via the "WeaponReloadType" redirect ("crossbow"
--     -> AnimSets/player/actions/LoadCrossbow.xml / UnloadCrossbow.xml).
RadArchery.Crossbows = {
    Crossbow = {
        recoverChance = 35,
        bolt          = "Base.CrossbowBolt",
        reloadAnim    = "crossbow",
    },
}

-- Bows: arrow types the dynamic-binding handler (lua/client/RadArcheryBow.lua) can load.
--   ammoType      -> the registered AmmoType id (see registries.lua)
--   item          -> full item key dropped on recovery / counted in inventory
--   recoverChance -> % chance the fired arrow is recoverable from a zombie hit
--   minBonus/maxBonus -> flat damage added to the bow's Min/MaxDamage while this arrow is bound
RadArchery.BowArrows = {
    wooden  = { ammoType = "radarchery:wooden_arrow",  item = "Base.WoodenArrow",        recoverChance = 20, minBonus = 0.0, maxBonus = 0.0 },
    hunting = { ammoType = "radarchery:hunting_arrow", item = "Base.CarbonHuntingArrow", recoverChance = 45, minBonus = 0.3, maxBonus = 0.5 },
}

-- Order the handler tries when auto-picking which arrow to bind while the bow is empty:
-- first match found in the player's inventory wins. The LAST entry is also the fallback.
RadArchery.BowArrowPreference = { "hunting", "wooden" }

-- All bow item types (getType()) handled by RadArcheryBow.lua. ADD EVERY NEW BOW.
RadArchery.Bows = {
    MakeshiftBow   = true,
    DiamondEdge320 = true,
    HoytCarbonRX7  = true,
}

-- Bow reload animation redirect: bow item type -> the "WeaponReloadType" anim-variable
-- value RadArcheryBowReload.lua forces during reload ("bownock" -> LoadBow.xml). Bows keep
-- WeaponReloadType = handgun on their item script; this parallel table adds the nock anim.
RadArchery.BowReloadAnim = {
    MakeshiftBow   = "bownock",
    DiamondEdge320 = "bownock",
    HoytCarbonRX7  = "bownock",
}
```

- [ ] **Step 2: Write `RadArcheryLoot.lua`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/server/item/RadArcheryLoot.lua`:
```lua
require 'Items/ProceduralDistributions'

if _G.__RADARCHERY_LOOT_DONE then return end
_G.__RADARCHERY_LOOT_DONE = true

local function addItem(listName, itemName, weight)
    local pd = ProceduralDistributions and ProceduralDistributions.list
    if not (pd and pd[listName]) then return end
    table.insert(pd[listName].items, itemName)
    table.insert(pd[listName].items, weight)
end

local function injectLoot()
    -- Crossbow — a civilian/survivalist stealth arm, NOT military (no ArmyStorageGuns).
    addItem("PawnShopGuns",    "Base.Crossbow", 3)
    addItem("GunStoreCases",   "Base.Crossbow", 2)

    -- Crossbow bolts — weighted higher than the crossbow (players want a supply).
    addItem("PawnShopGuns",    "Base.CrossbowBolt", 5)
    addItem("GunStoreMagsAmmo","Base.CrossbowBolt", 5)
    addItem("GunStoreCases",   "Base.CrossbowBolt", 4)

    -- Bows — civilian/survivalist arms. Compound bows are rarer than the Makeshift Bow.
    addItem("PawnShopGuns",    "Base.MakeshiftBow",   3)
    addItem("GunStoreCases",   "Base.MakeshiftBow",   2)

    addItem("PawnShopGuns",    "Base.DiamondEdge320", 2)
    addItem("GunStoreCases",   "Base.DiamondEdge320", 2)

    addItem("PawnShopGuns",    "Base.HoytCarbonRX7",  1)
    addItem("GunStoreCases",   "Base.HoytCarbonRX7",  1)

    -- Arrows — weighted higher than the bows. Wooden arrows are also craftable; carbon
    -- hunting arrows are loot-only and slightly rarer.
    addItem("PawnShopGuns",     "Base.WoodenArrow",        4)
    addItem("GunStoreMagsAmmo", "Base.WoodenArrow",        4)
    addItem("GunStoreCases",    "Base.WoodenArrow",        3)

    addItem("PawnShopGuns",     "Base.CarbonHuntingArrow", 3)
    addItem("GunStoreMagsAmmo", "Base.CarbonHuntingArrow", 3)
    addItem("GunStoreCases",    "Base.CarbonHuntingArrow", 2)

    -- Quivers — the Hunting Quiver is loot-only; the Makeshift Quiver is craftable but also
    -- turns up occasionally.
    addItem("PawnShopGuns",  "Base.HuntingQuiver",   2)
    addItem("GunStoreCases", "Base.HuntingQuiver",   2)
    addItem("PawnShopGuns",  "Base.MakeshiftQuiver", 2)
end

Events.OnInitWorld.Add(injectLoot)
```

- [ ] **Step 3: Write archery `ItemName.json`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/shared/Translate/EN/ItemName.json`:
```json
{
    "HEADER_ItemName_EN_RadArchery": "RadArchery",
    "ItemName_Base.MakeshiftBow": "Makeshift Bow",
    "ItemName_Base.DiamondEdge320": "Diamond Edge 320",
    "ItemName_Base.HoytCarbonRX7": "Hoyt Carbon RX-7",
    "ItemName_Base.WoodenArrow": "Wooden Arrow",
    "ItemName_Base.CarbonHuntingArrow": "Carbon Hunting Arrow",
    "ItemName_Base.MakeshiftQuiver": "Makeshift Quiver",
    "ItemName_Base.HuntingQuiver": "Hunting Quiver"
}
```

- [ ] **Step 4: Write archery `Tooltip.json`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/shared/Translate/EN/Tooltip.json`:
```json
{
    "HEADER_Tooltip_EN_RadArchery": "RadArchery",
    "Tooltip_Crossbow": "A crossbow. Nearly silent, hits hard, and its bolts can be recovered and reused — a survivalist's stealth weapon. Reloads slowly, one bolt at a time.",
    "Tooltip_CrossbowBolt": "A short, heavy bolt for a crossbow. Quiet, reusable, and craftable from scrap — you can often pull one back out of what you shot.",
    "Tooltip_MakeshiftBow": "A crude bow lashed together from a plank, twine, and tape. Weak and fragile, but silent and easy to make — and its arrows can be pulled back out of what you shoot.",
    "Tooltip_DiamondEdge320": "A modern compound hunting bow. Cams and cables stack real power behind every arrow, with a fast draw and a steady hold. Silent, and its arrows are recoverable.",
    "Tooltip_HoytCarbonRX7": "A top-tier carbon compound bow. The hardest-hitting, longest-reaching, fastest-drawing bow here — a hunter's dream. Silent, with recoverable arrows.",
    "Tooltip_MakeshiftQuiver": "A small improvised quiver of leather strips. Worn on the back and holds a handful of arrows — leaves your backpack slot free.",
    "Tooltip_HuntingQuiver": "A proper hunting quiver. Worn on the back alongside a pack and carries a healthy supply of arrows."
}
```

- [ ] **Step 5: Validate JSON and commit**

```bash
M="C:/Users/cwand/Zomboid/mods/RadArchery/42/media/lua/shared/Translate/EN"
python -c "import json,sys; [json.load(open(p,encoding='utf-8')) for p in [r'$M/ItemName.json', r'$M/Tooltip.json']]; print('JSON OK')"
git -C "C:/Users/cwand/Zomboid/mods" add RadArchery
git -C "C:/Users/cwand/Zomboid/mods" commit -m "feat(radarchery): add registry, loot, and translation files"
```
Expected: `JSON OK`. (If `python` is unavailable, open each file and confirm it starts with `{` and ends with `}` with no trailing comma.)

---

### Task 7: Trim archery out of RadGunMod (leave-behind edits)

**Files:**
- Modify: `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua`
- Modify: `RadGunMod/42/media/lua/server/item/RadGunModLoot.lua`
- Modify: `RadGunMod/42/media/scripts/sounds/radgunmod_sounds.txt`
- Modify: the 7 scope scripts under `RadGunMod/42/media/scripts/attachments/scope/`
- Modify: `RadGunMod/42/media/lua/shared/Translate/EN/ItemName.json`
- Modify: `RadGunMod/42/media/lua/shared/Translate/EN/Tooltip.json`

**Interfaces:**
- Produces: a RadGunMod with zero archery references. Firearms behavior unchanged except the crossbow disappears from the 7 scopes' `MountOn`.

- [ ] **Step 1: Remove the 5 archery tables + crossbow slot from `RadGunModRegistry.lua`**

In `RadGunModRegistry.lua`, delete these table definitions entirely (including their comment blocks): `RadGunMod.Crossbows`, `RadGunMod.BowArrows`, `RadGunMod.BowArrowPreference`, `RadGunMod.Bows`, `RadGunMod.BowReloadAnim`. Also, in `RadGunMod.GunSlots`, delete this line:
```
    Crossbow  = { "Scope" },                    -- crossbow: rifle-class optics only
```
Leave all firearm tables (`Suppressors`, `SuppressedSounds`, `DynamicMags`, `ModGuns`, `Sights`, `GunSlots` minus the crossbow line, `SlotLabels`, `Lights`) intact.

- [ ] **Step 2: Remove the archery loot block from `RadGunModLoot.lua`**

In `RadGunModLoot.lua`, delete every `addItem(...)` line for `Base.Crossbow`, `Base.CrossbowBolt`, `Base.MakeshiftBow`, `Base.DiamondEdge320`, `Base.HoytCarbonRX7`, `Base.WoodenArrow`, `Base.CarbonHuntingArrow`, `Base.HuntingQuiver`, `Base.MakeshiftQuiver` (the entire "Crossbow …" through "Quivers …" comment-and-code block near the end). Keep all firearm/suppressor/optic/X300 injections.

- [ ] **Step 3: Remove the `CrossbowFire` sound from `radgunmod_sounds.txt`**

In `radgunmod_sounds.txt`, delete the `/* CrossbowFire … */` comment and its `sound CrossbowFire { … }` block. Keep the gun sounds (`M9ShootSuppressed`, `SilencedARGunshot`, `FlashlightClick`, `EjectMag`, `InsertMag`, `InsertRoundIntoMag`).

- [ ] **Step 4: Strip `Base.Crossbow` from the 7 scope scripts' `MountOn`**

For each of `AimpointPRO.txt`, `EOTech512.txt`, `HolosunHS510C.txt`, `TrijiconACOG432.txt`, `TrijiconMRO.txt`, `VortexRazorGen3.txt`, `VortexStrikeEagle.txt` under `scripts/attachments/scope/`, remove `Base.Crossbow` from the `MountOn = …` list (delete the `;Base.Crossbow` segment; if it is the only or last entry, delete it and fix the surrounding semicolons so the list stays valid):
```bash
M="C:/Users/cwand/Zomboid/mods/RadGunMod/42/media/scripts/attachments/scope"
for f in AimpointPRO EOTech512 HolosunHS510C TrijiconACOG432 TrijiconMRO VortexRazorGen3 VortexStrikeEagle; do
  sed -i 's/;Base\.Crossbow//g; s/Base\.Crossbow;//g' "$M/$f.txt"
done
echo "remaining crossbow mounts (expect 0):"; grep -rc "Base.Crossbow" "$M" | grep -v ":0" || echo "(none)"
```
Expected: `(none)`.

- [ ] **Step 5: Reduce RadGunMod `ItemName.json` to its HEADER**

RadGunMod's `ItemName.json` is entirely archery names (guns use `DisplayName`). Replace its whole content with:
```json
{
    "HEADER_ItemName_EN_RadGunMod": "RadGunMod"
}
```

- [ ] **Step 6: Remove the 7 archery keys from RadGunMod `Tooltip.json`**

In RadGunMod's `Tooltip.json`, delete these keys: `Tooltip_Crossbow`, `Tooltip_CrossbowBolt`, `Tooltip_MakeshiftBow`, `Tooltip_DiamondEdge320`, `Tooltip_HoytCarbonRX7`, `Tooltip_MakeshiftQuiver`, `Tooltip_HuntingQuiver`. Keep every firearm/attachment tooltip (`Tooltip_BerettaM9` onward) and the HEADER. Ensure the last remaining entry has no trailing comma.

- [ ] **Step 7: Verify RadGunMod is archery-free and JSON is valid**

```bash
M="C:/Users/cwand/Zomboid/mods/RadGunMod"
echo "archery refs in RadGunMod (expect none):"
grep -rilE "crossbow|makeshiftbow|diamondedge|hoytcarbon|woodenarrow|carbonhunting|quiver|bownock|radgunmodbow|radgunmodranged" "$M/42/media/lua" "$M/42/media/scripts" || echo "(none)"
python -c "import json; json.load(open(r'$M/42/media/lua/shared/Translate/EN/ItemName.json',encoding='utf-8')); json.load(open(r'$M/42/media/lua/shared/Translate/EN/Tooltip.json',encoding='utf-8')); print('JSON OK')"
```
Expected: `(none)`; `JSON OK`. (The dead legacy `ItemName_EN.txt` may still contain `Crossbow` lines — it is not loaded by B42 and is intentionally left untouched.)

- [ ] **Step 8: Commit**

```bash
git -C "C:/Users/cwand/Zomboid/mods" add RadGunMod
git -C "C:/Users/cwand/Zomboid/mods" commit -m "refactor(radgunmod): remove archery content; drop crossbow from scope MountOn"
```

---

### Task 8: Documentation

**Files:**
- Move (5): `RadGunMod/planning/2026-07-10-bow-*.md` → `RadArchery/planning/`
- Create: `RadArchery/CLAUDE.md`, `RadArchery/README.md`
- Modify: `C:/Users/cwand/Zomboid/mods/.claude/CLAUDE.md` (trim archery, point to RadArchery)

**Interfaces:**
- Produces: RadArchery's own authoring docs; the workspace CLAUDE.md no longer describes archery as RadGunMod content.

- [ ] **Step 1: Move the 5 archery planning docs**

```bash
M="C:/Users/cwand/Zomboid/mods"
for f in 2026-07-10-bow-aim-draw-pose-design 2026-07-10-bow-aim-draw-pose-plan 2026-07-10-bow-fire-animation-design 2026-07-10-bow-fire-animation-plan 2026-07-10-bow-movement-clips-todo; do
  git -C "$M" mv "RadGunMod/planning/$f.md" "RadArchery/planning/$f.md"
done
```

- [ ] **Step 2: Write `RadArchery/README.md`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/README.md`:
```markdown
# RadArchery

A standalone Project Zomboid (Build 42) archery mod. Adds bows and crossbows with
recoverable ammo and custom animations. No dependency on any other mod.

## Contents
- **Bows:** Makeshift Bow (craftable, low tier), Diamond Edge 320 (loot, mid), Hoyt Carbon RX-7 (loot, high)
- **Crossbow:** loot, iron-sighted, one bolt at a time
- **Arrows:** Wooden Arrow (craftable), Carbon Hunting Arrow (loot, damage bonus)
- **Bolts:** Crossbow Bolt (craftable, recoverable)
- **Quivers:** Makeshift Quiver (craftable), Hunting Quiver (loot) — worn on the fannypack back slot

## Notes
- `CrossbowFire.ogg` is not yet included; the fire sound is silent until the asset is added.
- Item IDs live in `module Base` (e.g. `Base.WoodenArrow`).
```

- [ ] **Step 3: Write `RadArchery/CLAUDE.md`**

Write to `C:/Users/cwand/Zomboid/mods/RadArchery/CLAUDE.md`:
```markdown
# CLAUDE.md — RadArchery

Standalone Build 42 archery mod (id: `RadArchery`), extracted from RadGunMod on 2026-07-27.
No dependency on RadGunMod. Item IDs stay in `module Base`.

## Contents
Three bows, one crossbow, two arrows, crossbow bolts, two arrow-only quivers. Data-driven by
`RadArchery.Bows` / `RadArchery.BowArrows` / `RadArchery.BowArrowPreference` /
`RadArchery.BowReloadAnim` / `RadArchery.Crossbows` in `lua/shared/RadArcheryRegistry.lua`.
AmmoTypes registered in `42/media/registries.lua` under the `radarchery:` namespace.

## Key mechanics
- **Dynamic arrow binding:** `lua/client/RadArcheryBow.lua` binds an AmmoType to the bow from
  inventory (prefers the hunting arrow) and applies the hunting-arrow damage bonus (reset-then-apply).
- **Recovery:** arrows/bolts have a per-hit `recoverChance`; the recovered item is the same one fired.
- **Quivers:** worn on `base:fannypackback` (coexists with a backpack), restricted to arrows via
  `AcceptItemFunction.RadArchery_Arrows` in `lua/shared/RadArcheryQuiver.lua`.
- **Anim redirects:** bows/crossbows keep `WeaponReloadType = handgun` on the item script; the
  reload/unload handlers force a `WeaponReloadType` value (`bownock` / `crossbow`) that selects the
  matching `AnimSets/player/actions` node (`LoadBow.xml` / `LoadCrossbow.xml` and their Unload
  siblings, which play the reload clip reversed via `m_AnimReverse`).
- **Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates the bow
  idle/walk/run/aim/fire nodes), `RadArcheryFiring` (fire lock, `RadArcheryBowFireLock.lua`),
  `RadArcheryBowShot` (release cue, `RadArcheryBowFireSound.lua`). Each is set in the AnimSets XML
  and read in Lua — rename in both places together if ever changed.
- **Sound quirk:** the bow fire sound REUSES the `CrossbowFire` sound event (defined in
  `scripts/sounds/radarchery_sounds.txt`). Custom `file=` clips must be played with
  `player:playSoundLocal()`. `CrossbowFire.ogg` does not exist yet → silent until supplied.

## Crossbow has no optics
The crossbow is iron-sighted by design; the firearm scopes it once mounted stayed in RadGunMod.
Do not add `ModelWeaponPart … Scope` lines back unless building an archery-native optic system.

## Testing
No build step. Symlink/copy into `ProjectZomboid/mods/`, enable, spawn via the debug spawner (`` ` ``),
check `%USERPROFILE%\Zomboid\console.txt` for parse/Lua errors. `/reloadlua` reloads Lua (not scripts
or translations — translations load at startup only).
```

- [ ] **Step 4: Trim archery from the workspace `.claude/CLAUDE.md`**

In `C:/Users/cwand/Zomboid/mods/.claude/CLAUDE.md`, update the archery description so it no longer
presents bows/crossbows as RadGunMod content: in the "Current Mod Contents" section, replace the
"Bows & arrows (first content rebuilt): …" paragraph with a one-line pointer:
```
**Archery (bows, crossbows, arrows, quivers)** was split out into the standalone **RadArchery**
mod (`mods/RadArchery/`) on 2026-07-27 — see `RadArchery/CLAUDE.md`. RadGunMod is firearms only.
```
Leave the firearms-focused sections unchanged. (Search the file for other "bow"/"crossbow"/"arrow"
mentions and remove or redirect them the same way.)

- [ ] **Step 5: Verify and commit**

```bash
M="C:/Users/cwand/Zomboid/mods"
echo "planning docs moved (expect 5):"; ls "$M/RadArchery/planning" | wc -l
echo "RadGunMod planning bow docs (expect none):"; ls "$M/RadGunMod/planning" | grep -i bow || echo "(none)"
git -C "$M" add RadArchery RadGunMod .claude
git -C "$M" commit -m "docs(radarchery): move planning docs, add CLAUDE.md/README, trim workspace docs"
```
Expected: `5`; `(none)`.

---

### Task 9: Full runtime verification (both mods in-game)

**Files:** none (manual verification).

**Interfaces:**
- Consumes: everything. This is the end-to-end gate that the split works and nothing regressed.

- [ ] **Step 1: Static cross-check that the two mods are cleanly separated**

```bash
M="C:/Users/cwand/Zomboid/mods"
echo "== RadArchery must contain NO RadGunMod tokens =="
grep -rc "RadGunMod\|radgunmod:" "$M/RadArchery/42" | grep -v ":0" || echo "(clean)"
echo "== RadGunMod must contain NO archery tokens =="
grep -rilE "crossbow|makeshiftbow|hoytcarbon|diamondedge|woodenarrow|carbonhunting|quiver|bownock|radgunmodbow|radgunmodranged|crossbowfire" "$M/RadGunMod/42/media/lua" "$M/RadGunMod/42/media/scripts" || echo "(clean)"
```
Expected: `(clean)` for both.

- [ ] **Step 2: Ensure both mods are in the game's mods folder**

Confirm `ProjectZomboid/mods/RadGunMod` and `ProjectZomboid/mods/RadArchery` exist (copy or symlink `mods/RadArchery/` alongside the existing `RadGunMod` if the game reads from a different location than this repo).

- [ ] **Step 3: Launch PZ, enable BOTH mods, start a test world**

Enable RadGunMod and RadArchery in the Mods menu. Watch the loading log / `console.txt` for script parse failures or Lua errors from either mod. Expected: no errors referencing either mod.

- [ ] **Step 4: Verify RadArchery in-game (debug spawner `` ` ``)**

Spawn and test:
- Makeshift Bow + Wooden Arrows + Carbon Hunting Arrows: equip, draw, fire; confirm the draw/fire animations play, the hunting arrow shows a higher damage min/max than wooden, and arrows are sometimes recoverable off a zombie hit.
- Diamond Edge 320 and Hoyt Carbon RX-7: equip and fire (share the Makeshift Bow model).
- Crossbow + Crossbow Bolts: fire, confirm the custom load (reload) and unload animations play and bolts are recoverable. Confirm the crossbow offers **no** scope/optic attachment.
- Makeshift Quiver + Hunting Quiver: worn on the back (fannypack slot, coexists with a backpack); accepts arrows only (try inserting a non-arrow — it should be rejected).
- Craft: Makeshift Bow, Wooden Arrows, Crossbow Bolts, Makeshift Quiver from the crafting menu.

- [ ] **Step 5: Verify RadGunMod did not regress**

Spawn a Beretta M9 (or any gun), fire it, mount a suppressor and a scope, open the Weapon Modding
menu. Confirm firearms work as before and that the 7 previously crossbow-compatible scopes now list
no crossbow mount.

- [ ] **Step 6: Final commit if any verification fixes were needed**

If Steps 1–5 required no code changes, there is nothing to commit. Otherwise commit the fixes:
```bash
git -C "C:/Users/cwand/Zomboid/mods" commit -am "fix(radarchery): resolve issues found in runtime verification"
```

---

## Self-Review

**Spec coverage** (against `2026-07-27-radarchery-extraction-design.md`):
- Standalone mod, no `require` → Task 1. ✓
- Scripts (bows/crossbow/quivers/ammo/crafting rename/new sound) → Task 3. ✓
- Lua handlers + registry split + quiver + loot + registries.lua + translations → Tasks 4, 5, 6. ✓
- Assets (anims, AnimSets, models, textures) → Task 2. ✓
- CrossbowFire extracted to RadArchery, removed from RadGunMod → Tasks 3 & 7. ✓
- Full `RadGunMod`→`RadArchery` rename incl. AmmoType namespace and shared anim-var tokens → Task 5. ✓ (Plan extends the rename to the three XML/Lua anim-variable tokens, consistent with the spec's "all RadGunMod-branded identifiers"; called out explicitly.)
- Item IDs stay `Base.*` → Global Constraints. ✓
- Crossbow optics dropped (7 ModelWeaponPart + attachment Scope + 7 scope MountOn) → Tasks 3 & 7. ✓
- Docs (move planning, RadArchery CLAUDE.md/README, trim workspace CLAUDE.md) → Task 8. ✓
- Git on `extract-radarchery` branch, `git mv` for moves → Task 1 + throughout. ✓
- Verification (grep sweep + in-game both mods) → Task 9. ✓

**Placeholder scan:** No TBD/TODO; every created file has full content; every edit names exact lines/keys. `CrossbowFire.ogg` absence is intentional and documented, not a placeholder.

**Type/name consistency:** Global `RadArchery`; tables `Bows`/`BowArrows`/`BowArrowPreference`/`BowReloadAnim`/`Crossbows`; `AcceptItemFunction.RadArchery_Arrows`; guard `__RADARCHERY_LOOT_DONE`; AmmoType namespace `radarchery:`; anim vars `RadArcheryRangedType`/`RadArcheryBowShot`/`RadArcheryFiring` — used identically across Tasks 5, 6, and the CLAUDE.md.
