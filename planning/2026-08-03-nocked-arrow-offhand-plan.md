# Nocked Arrow in the Off-Hand — Implementation Plan

> **Superseded by the shipped result (2026-08-03):** this plan's Task 2 and Task 5 describe the
> `attachment Bip01_Prop2` zeros in `RadArcheryNockedArrows.txt` as "placeholders" that get
> in-game tuning later. That never happened, and it was never going to work: the zeros are final,
> and alignment lives entirely in the re-exported `Bob_Rad*` animation clips instead (see
> `RadArchery/CLAUDE.md`'s "Nocked arrow in the off-hand" bullet). Separately, the item template
> in Task 2 omitted `WeaponSprite`, which crashed the game — `Type = Weapon` items read
> `getStaticModel()` from `WeaponSprite`, not `StaticModel`. Both corrections are recorded in
> `2026-08-03-nocked-arrow-offhand-design.md`'s own header note. The body below is left as the
> historical record of what was planned; do not read the "placeholder" wording as current.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Render the loaded arrow at the character's off-hand bone (`Bip01_Prop2`) whenever a RadArchery bow has an arrow nocked, matched to whichever arrow is actually loaded.

**Architecture:** One new client handler becomes the sole owner of the off-hand slot and the `Weapon` anim variable. It puts a display-only `Type = Weapon` arrow item into the secondary hand (the only way the engine will draw anything at `Bip01_Prop2`), then forces `Weapon` back to `"firearm"` because occupying that slot otherwise demotes the bow to `HANDGUN` and silently kills all 16 `Bob_RadBow_*` animation nodes. A `Events.onItemFall` guard stops the display item leaking into the world.

**Tech Stack:** Project Zomboid Build 42 · Lua 5.1 (Kahlua) · PZ `.txt` script definitions · Python 3.12 for offline audits · LuaJIT for parse checks.

**Spec:** `RadArchery/planning/2026-08-03-nocked-arrow-offhand-design.md` — read it before starting. It contains the engine-level reasoning (with decompiled line numbers) behind every non-obvious choice here, plus two dead ends that must not be retried.

## Global Constraints

- **Lua 5.1 (Kahlua).** No `goto`, no integer division, no `#!` bitops. Varargs and `string.match` are fine.
- **Never reference the GaelGunStore mod.** Vanilla scripts and the decompiled engine are the only reference sources.
- **Every new attachment/handler that changes a stat needs a Lua handler** — but this feature changes no stats, only the rendered model and one anim variable.
- **No build step.** Mods load from disk at runtime. `/reloadlua` reloads Lua only — not `.txt` scripts and not translations, which need a full game restart.
- **`DEBUG` flags ship `false`.** Every handler in this mod has a local `DEBUG` at the top; it must be `false` in the committed version.
- **Debug logging** goes through the handler-local `DEBUG` + `print("[RadArchery] …")` pattern used by the four existing bow handlers.
- **FBX export rule:** fit and rotation are fixed on the **model script's attachment block**, never by re-exporting the FBX.
- **Both existing audits must stay at 0 problems:** `python tools/anim-audit.py` and `python tools/graph-audit.py`.
- Commit messages end with `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>`.

## A note on testing, read this before Task 1

**This codebase has no unit-test framework and cannot have one for this feature.** There is no
headless PZ runtime; `ModelManager`, the animation graph, and `setSecondaryHandItem` only exist
inside the running game. Do not invent a mock harness — it would test nothing real.

What *is* genuinely automatable, and what each task's cycle uses:

| Check | Command | Catches |
|---|---|---|
| Cross-reference audit (**new, Task 1**) | `python tools/nocked-arrow-audit.py` | typo'd/missing display item names, wrong `Type`, missing `Bip01_Prop2` attachment, missing mesh/texture |
| Lua parse check | `luajit -bl <file> /dev/null` | syntax errors, before the game ever sees the file |
| Anim clip audit | `python tools/anim-audit.py` | regression: clip references and durations |
| Anim graph audit | `python tools/graph-audit.py` | regression: all 16 bow nodes still gated `Weapon == firearm` |

Everything else — does the arrow actually render, is it positioned right, do the bow animations
survive — is **manual in-game verification**, and the plan states exactly what to do and what to
look for. Report those results honestly; "I ran the audits" is not "the arrow appears."

## File Structure

| File | Status | Responsibility |
|---|---|---|
| `RadArchery/tools/nocked-arrow-audit.py` | **create** | Offline registry↔script cross-reference audit. The test harness for Tasks 2–5. |
| `RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt` | **create** | The two display-only items + their model blocks with `Bip01_Prop2` attachments. |
| `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua` | modify | Add `nockedDisplay` to the two `BowArrows` entries. |
| `RadArchery/42/media/lua/client/RadArcheryNockedArrow.lua` | **create** | The reconcile state machine, the `Weapon` override, and the `onItemFall` leak guard. Sole owner of the off-hand slot. |
| `RadArchery/CLAUDE.md` | modify | Document the mechanic and the `Weapon` override under "Key mechanics". |

Deliberately **not** touched: `RadArcheryBow.lua`, `RadArcheryBowAnim.lua`, `RadArcheryBowFireSound.lua`, `RadArcheryBowReload.lua`, `RadArcheryBowUnload.lua`, and every bow `.txt` and AnimSets `.xml`. They are read-only inputs. If you find yourself editing one, stop and re-read the spec.

---

### Task 1: Offline cross-reference audit

The failure mode this feature is most exposed to is silent: the handler looks a display item up by
name, and a typo makes `instanceItem()` return `nil`, the handler falls through to its "no
display" branch, and the arrow just never appears — no Lua error, no parse failure, nothing in
`console.txt`. Same class of defect as a misspelled loot list. Build the detector first.

**Files:**
- Create: `RadArchery/tools/nocked-arrow-audit.py`

**Interfaces:**
- Consumes: nothing.
- Produces: a CLI audit. Exit 0 = clean, exit 1 = problems, one per line under `=== PROBLEMS (n)`. Tasks 2–5 use it as their pass/fail gate.

- [ ] **Step 1: Write the audit**

Create `RadArchery/tools/nocked-arrow-audit.py`:

```python
#!/usr/bin/env python3
"""Cross-reference audit for the RadArchery off-hand nocked arrow.

The failure this catches is silent. RadArcheryNockedArrow.lua looks a display item
up by name; a typo'd or missing name makes instanceItem() return nil, the handler
falls through to its "no display" branch, and the arrow simply never appears -- no
Lua error, no script parse failure, nothing in console.txt. Same class of defect as
a misspelled loot list in RadGunMod's loot audit.

Checks, for each RadArchery.BowArrows entry:
  * it declares nockedDisplay
  * that "Base.X" resolves to an `item X` block in 42/media/scripts
  * that item is Type = Weapon -- ModelManager.java:746 renders a non-weapon in the
    off-hand only when overrideHandModels is set, which never happens in play
  * its StaticModel names a `model` block that exists
  * that model declares an `attachment Bip01_Prop2` -- without it the arrow renders
    at the bone origin with identity rotation, i.e. visibly wrong
  * the model's mesh and texture files exist on disk

Usage:  python RadArchery/tools/nocked-arrow-audit.py
Exit code 0 = clean, 1 = problems found.
"""
import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
REGISTRY = MOD / '42/media/lua/shared/RadArcheryRegistry.lua'
SCRIPTS = MOD / '42/media/scripts'
MODELS = MOD / '42/media/models_x'
TEXTURES = MOD / '42/media/textures'

problems = []

# --- registry: arrow key -> nockedDisplay ------------------------------------
reg = REGISTRY.read_text(encoding='utf-8')
body = re.search(r'RadArchery\.BowArrows\s*=\s*\{(.*?)\n\}', reg, re.S)
if not body:
    print('FATAL: could not find RadArchery.BowArrows in %s' % REGISTRY)
    sys.exit(1)

entries = {}
for line in body.group(1).splitlines():
    m = re.match(r'\s*(\w+)\s*=\s*\{(.*)\}\s*,?\s*$', line)
    if not m:
        continue
    d = re.search(r'nockedDisplay\s*=\s*"([^"]+)"', m.group(2))
    entries[m.group(1)] = d.group(1) if d else None

if not entries:
    problems.append('RadArchery.BowArrows parsed as empty -- registry format changed?')

# --- scripts: item and model blocks ------------------------------------------
text = '\n'.join(p.read_text(encoding='utf-8') for p in SCRIPTS.rglob('*.txt'))


def block(kind, name):
    """Return the body of `kind name { ... }`, brace-matched, or None."""
    m = re.search(r'\b%s\s+%s\s*\{' % (kind, re.escape(name)), text)
    if not m:
        return None
    i, depth = m.end(), 1
    while i < len(text) and depth:
        if text[i] == '{':
            depth += 1
        elif text[i] == '}':
            depth -= 1
        i += 1
    return text[m.end():i - 1]


def field(body_text, key):
    m = re.search(r'\b%s\s*=\s*([^,\n}]+)' % key, body_text)
    return m.group(1).strip() if m else None


for arrow, full in sorted(entries.items()):
    if not full:
        problems.append('BowArrows.%s: no nockedDisplay -- no arrow will show for it' % arrow)
        continue
    item_name = full.split('.', 1)[-1]
    ib = block('item', item_name)
    if ib is None:
        problems.append('BowArrows.%s -> %s: no `item %s` block in 42/media/scripts'
                        % (arrow, full, item_name))
        continue
    if (field(ib, 'Type') or '') != 'Weapon':
        problems.append('%s: Type is %r, must be Weapon -- a non-weapon renders nothing in the '
                        'off-hand (ModelManager.java:746)' % (item_name, field(ib, 'Type')))
    model_name = field(ib, 'StaticModel')
    if not model_name:
        problems.append('%s: no StaticModel field' % item_name)
        continue
    mb = block('model', model_name)
    if mb is None:
        problems.append('%s: StaticModel = %s but no `model %s` block exists'
                        % (item_name, model_name, model_name))
        continue
    if not re.search(r'\battachment\s+Bip01_Prop2\s*\{', mb):
        problems.append('model %s: no `attachment Bip01_Prop2` -- the arrow would render at the '
                        'bone origin with identity rotation' % model_name)
    mesh, tex = field(mb, 'mesh'), field(mb, 'texture')
    if mesh and not (MODELS / (mesh + '.fbx')).is_file():
        problems.append('model %s: mesh %s -> models_x/%s.fbx not found' % (model_name, mesh, mesh))
    if tex and not (TEXTURES / (tex + '.png')).is_file():
        problems.append('model %s: texture %s -> textures/%s.png not found'
                        % (model_name, tex, tex))

for arrow, full in sorted(entries.items()):
    print('%-10s %s' % (arrow, full or '<none>'))

print('\n=== PROBLEMS (%d)' % len(problems))
for p in problems:
    print('  ' + p)
sys.exit(1 if problems else 0)
```

- [ ] **Step 2: Run it to verify it fails, and fails for the right reason**

Run: `cd RadArchery && python tools/nocked-arrow-audit.py`

Expected: exit 1, and **exactly** these two problems (nothing has been implemented yet):

```
hunting    <none>
wooden     <none>

=== PROBLEMS (2)
  BowArrows.hunting: no nockedDisplay -- no arrow will show for it
  BowArrows.wooden: no nockedDisplay -- no arrow will show for it
```

If it prints `FATAL` or `parsed as empty`, the registry-parsing regex is wrong — fix that before moving on, because a vacuously-passing audit is worse than none.

- [ ] **Step 3: Commit**

```bash
git add RadArchery/tools/nocked-arrow-audit.py
git commit -m "test(radarchery): offline audit for off-hand nocked arrow wiring

Detects the silent failure mode this feature is exposed to: a typo'd display
item name makes instanceItem() return nil and the arrow never appears, with
nothing in console.txt. Currently reports 2 problems, as expected.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: Display items and registry wiring

Scripts and registry are two halves of one deliverable — neither is meaningful alone, and the
audit only goes green when both exist. One task.

**Files:**
- Create: `RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt`
- Modify: `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua:15-18`
- Test: `RadArchery/tools/nocked-arrow-audit.py`

**Interfaces:**
- Consumes: the Task 1 audit.
- Produces:
  - Item full types `Base.NockedArrowWooden` and `Base.NockedArrowHunting`, both `Type = Weapon`.
  - `RadArchery.BowArrows.wooden.nockedDisplay  == "Base.NockedArrowWooden"`
  - `RadArchery.BowArrows.hunting.nockedDisplay == "Base.NockedArrowHunting"`
  - Task 3 reads **only** the `nockedDisplay` string fields; it never hardcodes an item name.

- [ ] **Step 1: Create the display items script**

Create `RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt`. The offsets in the
`Bip01_Prop2` blocks are deliberate first guesses — Task 5 tunes them in-game.

```
module Base
{
    /* Display-only arrows for the off-hand nock, driven by
       lua/client/RadArcheryNockedArrow.lua. These are NEVER lootable, never craftable,
       and never enter any container -- the handler creates an instance with instanceItem()
       and puts it straight into the secondary hand slot. Same engine-managed-part pattern
       as RadGunMod's FNSCARHMag / HKG36CMag.

       Type = Weapon is MANDATORY and is not a stylistic choice. ModelManager's
       addEquippedModelInstance renders a HandWeapon in the off-hand unconditionally, but
       renders a non-weapon only when overrideHandModels is set (ModelManager.java:746),
       which never happens in normal play. A Type = Normal arrow here renders NOTHING.

       Art is shared with the existing arrows: mesh/texture MakeshiftArrow (wooden) and
       CrossbowBolt (carbon hunting). No new assets.

       The attachment Bip01_Prop2 block is what positions and rotates the arrow in the
       hand. Tune fit HERE, never by re-exporting the FBX. */

	item NockedArrowWooden
    {
        DisplayCategory  = Ammo,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Nocked Arrow,
        Icon             = CrossbowBolt,
        Weight           = 0.0,
        StaticModel      = NockedArrowWooden,
        WorldStaticModel = NockedArrowWooden,
        SwingAnim        = Rifle,
        Ranged           = FALSE,
        TwoHandWeapon    = FALSE,
    }
	model NockedArrowWooden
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
            offset = 0.0000 0.0000 0.0000,
            rotate = 0.0000 0.0000 0.0000,
        }
    }

	item NockedArrowHunting
    {
        DisplayCategory  = Ammo,
        Type             = Weapon,
        ItemType         = base:weapon,
        DisplayName      = Nocked Arrow,
        Icon             = CrossbowBolt,
        Weight           = 0.0,
        StaticModel      = NockedArrowHunting,
        WorldStaticModel = NockedArrowHunting,
        SwingAnim        = Rifle,
        Ranged           = FALSE,
        TwoHandWeapon    = FALSE,
    }
	model NockedArrowHunting
    {
        mesh    = CrossbowBolt,
        texture = CrossbowBolt,
        scale   = 0.01,

        attachment world
        {
            offset = 0.0000 -0.0000 -0.0069,
            rotate = 89.9072 0.0073 0.0000,
        }

        attachment Bip01_Prop2
        {
            offset = 0.0000 0.0000 0.0000,
            rotate = 0.0000 0.0000 0.0000,
        }
    }
}
```

- [ ] **Step 2: Wire the registry**

In `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`, extend the doc comment and the two
entries. Replace lines 10–18 (the comment block plus `RadArchery.BowArrows`) with:

```lua
-- Bows: arrow types the dynamic-binding handler (lua/client/RadArcheryBow.lua) can load.
--   ammoType      -> the registered AmmoType id (see registries.lua)
--   item          -> full item key dropped on recovery / counted in inventory
--   recoverChance -> % chance the fired arrow is recoverable from a zombie hit
--   minBonus/maxBonus -> flat damage added to the bow's Min/MaxDamage while this arrow is bound
--   nockedDisplay -> display-only Type = Weapon item shown in the OFF-HAND while this arrow is
--                    nocked (lua/client/RadArcheryNockedArrow.lua). Never lootable, never in a
--                    container. A typo here fails silently -- run tools/nocked-arrow-audit.py.
RadArchery.BowArrows = {
    wooden  = { ammoType = "radarchery:wooden_arrow",  item = "Base.WoodenArrow",        recoverChance = 20, minBonus = 0.0, maxBonus = 0.0, nockedDisplay = "Base.NockedArrowWooden" },
    hunting = { ammoType = "radarchery:hunting_arrow", item = "Base.CarbonHuntingArrow", recoverChance = 45, minBonus = 0.3, maxBonus = 0.5, nockedDisplay = "Base.NockedArrowHunting" },
}
```

- [ ] **Step 3: Run the audit to verify it now passes**

Run: `cd RadArchery && python tools/nocked-arrow-audit.py`

Expected: exit 0.

```
hunting    Base.NockedArrowHunting
wooden     Base.NockedArrowWooden

=== PROBLEMS (0)
```

- [ ] **Step 4: Confirm nothing else regressed**

Run: `cd RadArchery && python tools/anim-audit.py && python tools/graph-audit.py`
Expected: `OK` / `resolved 31 / referenced 31` from the first, `=== PROBLEMS (0)` from the second.

- [ ] **Step 5: Commit**

```bash
git add RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt \
        RadArchery/42/media/lua/shared/RadArcheryRegistry.lua
git commit -m "feat(radarchery): display-only nocked arrow items

Two Type = Weapon items reusing the existing MakeshiftArrow and CrossbowBolt
art, plus a nockedDisplay field on each BowArrows entry pointing at them.
Type = Weapon is mandatory: ModelManager renders a non-weapon in the off-hand
only when overrideHandModels is set, which never happens in play.

Bip01_Prop2 offsets are placeholders pending in-game tuning.
nocked-arrow-audit.py: 0 problems.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: The handler — reconcile state machine and `Weapon` override

**Files:**
- Create: `RadArchery/42/media/lua/client/RadArcheryNockedArrow.lua`

**Interfaces:**
- Consumes: `RadArchery.Bows`, `RadArchery.BowArrows[*].item`, `RadArchery.BowArrows[*].nockedDisplay` from `RadArcheryRegistry.lua`. The anim variables `RadArcheryFiring` and `RadArcheryBowShot`, set by `AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml` and already read by `RadArcheryBowFireSound.lua`.
- Produces: nothing other handlers consume. This file is a leaf.

- [ ] **Step 1: Write the handler**

Create `RadArchery/42/media/lua/client/RadArcheryNockedArrow.lua`:

```lua
-- Nocked arrow in the off-hand.
--
-- While a bow has an arrow nocked, show that arrow in the character's off-hand so it tracks the
-- Bip01_Prop2 bone through every animation. The displayed arrow matches the loaded one.
--
-- WHY THIS TAKES A HAND SLOT RATHER THAN A MODEL OVERRIDE:
-- ModelManager draws the secondary hand only when getSecondaryHandItem() is non-null AND a
-- DIFFERENT OBJECT from the primary (ModelManager.java:707). With a bow equipped, vanilla puts the
-- same bow instance in both hands, so Bip01_Prop2 is never drawn. IsoGameCharacter has
-- overrideSecondaryHandModel, which would do this render-only with no equip state involved, but it
-- is a public field with no setter and PZ's Lua exposer binds methods only; the reflection globals
-- that could reach it (getClassField / getClassFieldVal) all throw unless Core.debug
-- (LuaManager.java:6588-6610). That door is closed -- do not go looking for it again.
--
-- WHY THE Weapon VARIABLE IS FORCED:
-- WeaponType.getWeaponType returns FIREARM only when `inv1 == inv2 && inv1.isTwoHandWeapon()`
-- (WeaponType.java:105-109) -- an IDENTITY check. The instant our arrow occupies the off-hand the
-- bow evaluates to HANDGUN and the "Weapon" anim variable becomes "handgun", at which point ALL 16
-- bow nodes fail their `Weapon == firearm` gate and the whole Bob_RadBow_* suite silently reverts
-- to vanilla handgun animations. Forcing it back works because "Weapon" is a bound variable backed
-- by the plain field weaponT (IsoPlayer.java:3812-3818); the engine recomputes it only on hand-item
-- changes, BaseAction start/stop, save load and teleport -- never per tick. Same "let vanilla set
-- it, then override" lever RadArcheryBowReload.lua uses for WeaponReloadType.
--
-- Known, accepted: direct WeaponType.getWeaponType() callers still see HANDGUN. Only two matter --
-- calculateCombatSpeed() x0.77 (IsoGameCharacter.java:10340, melee path only, so it applies solely
-- if you melee with the bow) and retained vehicle steering while aiming (IsoPlayer.java:4372).
--
-- This file is the SOLE owner of the off-hand slot and of the "Weapon" variable. Nothing else in
-- the mod touches either. Data-driven by RadArchery.BowArrows[*].nockedDisplay; a third arrow needs
-- no change here. Run tools/nocked-arrow-audit.py after editing the registry -- a bad name here
-- fails silently.

require "RadArcheryRegistry"

-- Debug: set true to trace off-hand swaps in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR   = "RadArcheryBowShot"
local WEAPON_VAR = "Weapon"
local WEAPON_BOW = "firearm"

-- Arrow item key ("Base.WoodenArrow") -> display item full type ("Base.NockedArrowWooden").
local displayByArrowKey = {}
-- Set of display item full types, for "is this ours?" tests.
local isDisplayType = {}

for _, e in pairs(RadArchery.BowArrows) do
    if e.nockedDisplay then
        displayByArrowKey[e.item] = e.nockedDisplay
        isDisplayType[e.nockedDisplay] = true
    end
end

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function isDisplayItem(item)
    return item ~= nil and item.getFullType ~= nil and isDisplayType[item:getFullType()] == true
end

-- The display item the bow's currently-bound arrow calls for, or nil. Mirrors the AmmoType ->
-- item-key resolution in RadArcheryBow.lua: getAmmoType() returns an AmmoType object (or nil) and
-- getItemKey() is the stable string identity.
local function wantedDisplayType(weapon)
    local at = weapon:getAmmoType()
    if at == nil then return nil end
    return displayByArrowKey[at:getItemKey()]
end

-- True across the release frame. RadArcheryBowFireSound.lua reads the same two variables: the fire
-- node sets RadArcheryBowShot at TimePc 0.15, the same frame as its AttackCollisionCheck. Hiding on
-- this cue rather than on ammo reaching 0 makes the arrow leave the hand on the frame the projectile
-- spawns instead of a tick later. If you retune the shot frame, that node moves both this and the
-- thwip together.
local function isMidRelease(player)
    return player:getVariableString(FIRING_VAR) == "true"
       and player:getVariableString(SHOT_VAR) == "true"
end

local function sync(player)
    if player ~= getPlayer() then return end

    local primary   = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    local ours      = isDisplayItem(secondary)

    local wantType = nil
    if isBow(primary) and primary:getCurrentAmmoCount() > 0 and not isMidRelease(player) then
        wantType = wantedDisplayType(primary)
    end

    -- The off-hand is ours to claim only when it holds the bow itself (the vanilla two-hand grip),
    -- is empty, or already holds one of our display arrows. If anything else owns that slot -- another
    -- mod, some path we did not foresee -- leave it completely alone, including the Weapon override,
    -- which would be both meaningless and rude there.
    local claimable = ours or secondary == nil or secondary == primary

    if wantType and claimable then
        if not ours or secondary:getFullType() ~= wantType then
            local display = instanceItem(wantType)
            if display then
                player:setSecondaryHandItem(display)
                if DEBUG then print("[RadArchery] off-hand arrow -> " .. wantType) end
            end
        end
        -- setSecondaryHandItem ENDS by writing Weapon from WeaponType.getWeaponType
        -- (IsoGameCharacter.java:4155), which reports "handgun" while our arrow holds the slot.
        -- Compare-then-set, never an unconditional per-tick write -- same discipline as
        -- RadArcheryBowAnim.lua's lastSet cache.
        if player:getVariableString(WEAPON_VAR) ~= WEAPON_BOW then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] forced " .. WEAPON_VAR .. " -> " .. WEAPON_BOW) end
        end
    elseif ours then
        -- Restore the true grip. With the bow still in hand this re-establishes the vanilla
        -- two-hand hold; once it has been unequipped primary is nil and this clears the slot.
        -- Either way setSecondaryHandItem recomputes Weapon correctly on its own, so we do NOT
        -- force it here. It also calls resetEquippedHandsModels() (IsoGameCharacter.java:4154),
        -- which is why this handler never calls that itself.
        player:setSecondaryHandItem(primary)
        if DEBUG then print("[RadArchery] off-hand arrow cleared") end
    end
end

local function onEquip(player, item)
    sync(player)
end

local function onPlayerUpdate(player)
    sync(player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
```

- [ ] **Step 2: Parse-check the file**

Run: `cd RadArchery && luajit -bl 42/media/lua/client/RadArcheryNockedArrow.lua /dev/null`
Expected: no output, exit 0. Any syntax error prints a `file:line:` message — fix before continuing.

- [ ] **Step 3: Confirm the audits are still clean**

Run: `cd RadArchery && python tools/nocked-arrow-audit.py && python tools/anim-audit.py && python tools/graph-audit.py`
Expected: `PROBLEMS (0)`, `OK`, `PROBLEMS (0)`.

- [ ] **Step 4: In-game verification — the core behavior**

Launch PZ with RadArchery enabled, spawn a bow and both arrow types via the debug spawner
(`` ` ``). **This step cannot be skipped or simulated** — it is the only check that the arrow
renders at all.

Set `DEBUG = true` temporarily for this step to get the swap traced in `console.txt`.

  1. Equip a bow, nock a wooden arrow → an arrow appears in the off-hand. Position will be wrong (offsets are placeholders, Task 5 fixes that); **presence** is what is being tested here.
  2. In the Lua console: `print(getPlayer():getVariableString("Weapon"))` → must print `firearm`. **This is the single most important assertion in the feature.** If it prints `handgun`, stop — the override is not working and every bow animation is broken.
  3. Fire → the arrow disappears on the release frame, together with the thwip, not a tick later.
  4. Nock a carbon hunting arrow → the off-hand model swaps to the `CrossbowBolt` mesh.
  5. Unload the bow → arrow disappears. Unequip the bow → arrow gone and the bow returns to a two-handed hold.
  6. `console.txt` has no Lua errors.

- [ ] **Step 5: In-game verification — the animation suite**

This is what the `Weapon` override exists to protect. With an arrow nocked, exercise every state
and confirm the bow clips still play (nothing reverts to a handgun pose). All 16 gated nodes:

| State to exercise | Nodes covered |
|---|---|
| stand still | `IdleRifle` |
| walk | `walkrifle` |
| run | `runRifle` |
| sprint | `sprintFirearm` |
| sneak: idle, low idle | `sneakidleRifle`, `sneakIdleLowRifle` |
| sneak: walk, low walk | `sneakWalkRifle`, `sneakWalkLowRifle` |
| sneak: run, low run | `sneakRunRifle`, `sneakRunLowRifle` |
| strafe, strafe without aiming | `strafeRifle`, `strafeRifle_NoAim` |
| aim, aim while strafing | both `aim_rifle` nodes |
| fire loaded, fire empty | `FirearmSingle`, `FirearmEmptySingle` |

Then repeat **without** an arrow nocked to confirm the un-nocked path is unchanged.

- [ ] **Step 6: Set `DEBUG` back to `false`**

Confirm: `grep -n "^local DEBUG" 42/media/lua/client/RadArcheryNockedArrow.lua` → `local DEBUG = false`

- [ ] **Step 7: Commit**

```bash
git add RadArchery/42/media/lua/client/RadArcheryNockedArrow.lua
git commit -m "feat(radarchery): show the nocked arrow in the off-hand

Puts a display-only arrow into the secondary hand while a bow is loaded, so
it renders at Bip01_Prop2 and tracks the off-hand bone. Occupying that slot
breaks WeaponType's inv1 == inv2 identity check and demotes the bow to
HANDGUN, which would fail the Weapon == firearm gate on all 16 Bob_RadBow_*
nodes -- so the handler forces the variable back. That holds because Weapon
is backed by the stored field weaponT, recomputed only on hand-item changes.

Hides on the RadArcheryBowShot cue rather than on ammo count so the arrow
leaves the hand on the release frame, not a tick later.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: Leak guard

`dropHandItems()` force-drops both hand items into the world and would strand a display arrow on
the ground as a pickup-able fake item.

**Files:**
- Modify: `RadArchery/42/media/lua/client/RadArcheryNockedArrow.lua` (append)

**Interfaces:**
- Consumes: `isDisplayItem()` from Task 3.
- Produces: nothing.

- [ ] **Step 1: Append the guard**

In `RadArcheryNockedArrow.lua`, insert this **above** the existing `Events.OnEquipPrimary.Add(onEquip)` line:

```lua
-- Leak guard. dropHandItems() (IsoGameCharacter.java:12003) force-drops BOTH hand items into the
-- world and would strand a display arrow on the ground as a pickup-able fake item. It is reachable
-- from a fall above a light one (IsoGameCharacter.java:2508), tripping over a fence (:14522), a
-- botched sprint-vault landing (ClimbOverFenceState.java:359) and death (IsoPlayer.java:6607).
-- Every dropped item fires onItemFall, so catch ours there and delete the world item. The next
-- sync() re-creates a fresh one if the bow is somehow still nocked -- after a fence trip it will
-- not be, because the bow was dropped too.
local function onItemFall(item)
    if not isDisplayItem(item) then return end
    local world = item:getWorldItem()
    if world then
        local square = world:getSquare()
        if square then square:transmitRemoveItemFromSquare(world) end
    end
    if DEBUG then print("[RadArchery] discarded dropped off-hand arrow") end
end

Events.onItemFall.Add(onItemFall)
```

Note the event name is `onItemFall` with a lowercase `o` — that is the engine's spelling
(`LuaEventManager.triggerEvent("onItemFall", …)`), not a typo.

- [ ] **Step 2: Parse-check**

Run: `cd RadArchery && luajit -bl 42/media/lua/client/RadArcheryNockedArrow.lua /dev/null`
Expected: no output, exit 0.

- [ ] **Step 3: In-game verification**

Set `DEBUG = true` for this step.

  1. Nock an arrow, then sprint-vault a fence repeatedly until you trip (it is a `Rand.NextBool(4 + Nimble)` then `Rand.NextBool(4)` roll, so expect several attempts).
  2. On a trip: the bow drops to the ground as normal, and **no arrow item is on the ground next to it**. `console.txt` shows `[RadArchery] discarded dropped off-hand arrow`.
  3. Pick the bow back up, re-nock → the arrow reappears in the off-hand.
  4. As a second path, take fall damage from a height with an arrow nocked and confirm the same.

- [ ] **Step 4: Set `DEBUG` back to `false` and confirm**

Run: `cd RadArchery && grep -n "^local DEBUG" 42/media/lua/client/RadArcheryNockedArrow.lua`
Expected: `local DEBUG = false`

- [ ] **Step 5: Commit**

```bash
git add RadArchery/42/media/lua/client/RadArcheryNockedArrow.lua
git commit -m "fix(radarchery): stop the off-hand arrow leaking into the world

dropHandItems() force-drops both hand items -- reachable from falls, fence
trips, botched sprint-vaults and death -- which would strand a display-only
arrow on the ground as a pickup-able fake item. Catch it on onItemFall and
delete the world item.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 5: Attachment tuning and documentation

The `Bip01_Prop2` offsets committed in Task 2 are zeroed placeholders; the arrow renders at the
bone origin with identity rotation. This task makes it look right and records the mechanic.

**Files:**
- Modify: `RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt` (the two `Bip01_Prop2` blocks only)
- Modify: `RadArchery/CLAUDE.md`

**Interfaces:**
- Consumes: a working render from Tasks 3–4.
- Produces: nothing.

- [ ] **Step 1: Tune the wooden arrow's offset**

Edit only the `offset` and `rotate` values inside `model NockedArrowWooden`'s `attachment
Bip01_Prop2` block. `.txt` scripts are **not** reloaded by `/reloadlua` — each iteration needs a
full game restart, so change both axes you suspect at once rather than one value per restart.

Target: the arrow sits in the off-hand as if nocked — shaft roughly along the forearm, fletching
toward the body, not intersecting the hand mesh. Check it in idle, aim, and run.

Per the workspace export rule, fix fit **here**; never re-export the FBX.

- [ ] **Step 2: Tune the hunting arrow's offset**

Same for `model NockedArrowHunting`'s `attachment Bip01_Prop2`. It uses a different mesh
(`CrossbowBolt` vs `MakeshiftArrow`) with a different origin, so it needs its own values — do not
assume the wooden arrow's numbers transfer.

- [ ] **Step 3: Re-run every audit**

Run: `cd RadArchery && python tools/nocked-arrow-audit.py && python tools/anim-audit.py && python tools/graph-audit.py`
Expected: `PROBLEMS (0)`, `OK`, `PROBLEMS (0)`.

- [ ] **Step 4: Document the mechanic**

Add to the **Key mechanics** list in `RadArchery/CLAUDE.md`, after the "Dynamic arrow binding" bullet:

```markdown
- **Nocked arrow in the off-hand:** `lua/client/RadArcheryNockedArrow.lua` puts a display-only
  `Type = Weapon` arrow (`Base.NockedArrow{Wooden,Hunting}`, mapped by
  `RadArchery.BowArrows[*].nockedDisplay`) into the SECONDARY hand while a bow has ammo, because
  `ModelManager` draws `Bip01_Prop2` only when the secondary item is a different object from the
  primary (`ModelManager.java:707`) and renders a non-weapon there only under `overrideHandModels`
  (`:746`). `overrideSecondaryHandModel` cannot be reached from Lua — public field, no setter, and
  every reflection global is `Core.debug`-gated (`LuaManager.java:6588`). **Occupying the off-hand
  breaks `WeaponType`'s `inv1 == inv2` identity check and demotes the bow to `HANDGUN`
  (`WeaponType.java:105-109`), which fails the `Weapon == firearm` gate on all 16 bow nodes**, so
  the handler forces `Weapon` back to `firearm` every tick; that holds because the variable is
  backed by the stored field `weaponT` and is recomputed only on hand-item changes, `BaseAction`
  start/stop, save load and teleport (`IsoPlayer.java:3812`). Accepted side effects: melee
  `calculateCombatSpeed()` ×0.77 and retained vehicle steering while aiming. The arrow hides on the
  `RadArcheryBowShot` release cue, not on ammo count, so it leaves the hand on the frame the
  projectile spawns. `Events.onItemFall` deletes the display item if `dropHandItems()` ever throws
  it on the ground. Run `python tools/nocked-arrow-audit.py` after touching the registry — a bad
  `nockedDisplay` name fails silently. MULTIPLAYER UNVERIFIED.
```

Also add to the **Testing** section:

```markdown
`python tools/nocked-arrow-audit.py` cross-checks every `nockedDisplay` against the item and model
blocks, their `attachment Bip01_Prop2`, and the mesh/texture files on disk.
```

- [ ] **Step 5: Commit**

```bash
git add RadArchery/42/media/scripts/ammo/RadArcheryNockedArrows.txt RadArchery/CLAUDE.md
git commit -m "tune(radarchery): off-hand arrow placement, and document the mechanic

Bip01_Prop2 offsets for both display arrows, tuned in-game against idle, aim
and run. Records the Weapon = firearm override and the two dead ends
(overrideSecondaryHandModel, Type = Normal) in CLAUDE.md so they are not
rediscovered the hard way.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Definition of done

- All five tasks committed on `bow-nocked-arrow-offhand`.
- `python tools/nocked-arrow-audit.py`, `python tools/anim-audit.py`, `python tools/graph-audit.py` — all clean.
- `luajit -bl 42/media/lua/client/RadArcheryNockedArrow.lua /dev/null` — clean.
- `DEBUG = false` in the committed handler.
- In-game: arrow appears on nock, matches the loaded arrow, sits correctly in the hand, disappears on the release frame, survives a fence trip without leaking, and **all 16 bow animation nodes still play**.
- `console.txt` free of Lua errors and script parse failures.
- Multiplayer remains explicitly unverified — do not claim otherwise.
