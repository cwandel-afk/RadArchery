# Bow Fire Animation Implementation Plan

> **Superseded (2026-07-10):** the fire node this plan builds was removed; the custom clip now plays on the AIM state instead — see `2026-07-10-bow-aim-draw-pose-plan.md`. The `x_extends` approach here does not work (resolves against the mod folder); `FirearmBow.xml` was made self-contained before removal.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make a bow play the custom clip `Bob_Draw_Arrow` when it fires, for bows only, without changing fire mechanics or affecting any other weapon.

**Architecture:** Mirror the existing nock/reload wiring. A client Lua handler sets a mod anim variable `RadGunModRangedType = "bow"` while a bow is equipped. A new ranged-fire anim node `FirearmBow.xml` (`x_extends FirearmDefault.xml`) is gated on that variable, out-prioritizes the vanilla node, and repoints its clip(s) to `Bob_Draw_Arrow`. The vanilla node's shot events are inherited, so only the visual clip changes.

**Tech Stack:** Project Zomboid Build 42 — Lua 5.1 (Kahlua), PZ animation-graph XML (`media/AnimSets/`). No build step; mods load at runtime. Anim/XML files load at **game startup only** (a full restart, NOT `/reloadlua`, is required to test them).

## Global Constraints

- Bow item types are the keys of `RadGunMod.Bows` in `42/media/lua/shared/RadGunModRegistry.lua` (`MakeshiftBow`, `DiamondEdge320`, `HoytCarbonRX7`). Do not hardcode bow names elsewhere.
- The fire clip is `Bob_Draw_Arrow` (already present at `42/media/anims_X/Bob/Bob_Draw_Arrow.glb`; also used by the nock node `LoadBow.xml`). Reusing it means draw and fire look identical — intended for now.
- Must not alter fire mechanics: the shot's gameplay events (`AttackCollisionCheck=Shot`, `ShotDone`, `AttackAnim`, `ZombieHitReaction=Shot`) come from the inherited vanilla node and must stay intact.
- Must not affect any non-bow weapon (SCAR-H, G36C, Crossbow, vanilla guns keep the vanilla rifle fire animation).
- Anim variable name is exactly `RadGunModRangedType`; bow value is exactly `"bow"`, non-bow value is exactly `"none"`. These strings must match between the Lua handler and the XML condition.
- No automated test harness exists for this project; every task's verification is an in-game observation and/or a `console.txt` / in-game Lua-console check, per `Documentation/guides/08-debugging-and-testing.md`.

---

### Task 1: Client redirect — set `RadGunModRangedType` while a bow is equipped

**Files:**
- Create: `42/media/lua/client/RadGunModBowFire.lua`

**Interfaces:**
- Consumes: `RadGunMod.Bows` (table: bow item type string -> `true`) from `RadGunModRegistry.lua`.
- Produces: sets the local player's animation variable `RadGunModRangedType` to `"bow"` (bow in primary hand) or `"none"` (otherwise). Task 2's `FirearmBow.xml` reads this variable as a condition.

This task is independently verifiable without the XML node: the anim variable can be inspected in the in-game Lua console even though nothing visual changes yet.

- [ ] **Step 1: Write the handler file**

Create `42/media/lua/client/RadGunModBowFire.lua` with exactly this content:

```lua
-- Bow fire-animation redirect.
--
-- Firing a ranged weapon in B42 is driven by the animation graph's ranged-attack state, NOT by a
-- discrete swing clip. The graph selects a node from media/AnimSets/player/ranged/firearm/ by
-- matching anim-variable conditions. This handler sets a mod anim variable, RadGunModRangedType,
-- to "bow" while a bow is in the primary hand and "none" otherwise. The FirearmBow.xml node
-- (added alongside this file) is gated on RadGunModRangedType == bow, so bows -- and only bows --
-- play the custom fire clip. Parallel to RadGunModBowReload.lua (nock) and the crossbow redirects.
--
-- Data-driven by RadGunMod.Bows in RadGunModRegistry.lua; adding a bow there needs no change here.

require "RadGunModRegistry"

-- Debug: set true to trace variable changes in console.txt; false for release.
local DEBUG = false

local RANGED_VAR = "RadGunModRangedType"

-- Per-player cache of the last value we wrote, so we only call setVariable on an actual change
-- (OnPlayerUpdate runs every tick; a redundant set every tick is wasteful).
local lastSet = {}

-- "bow" when the player's primary-hand item is one of the mod's bows, else "none".
local function wantedValue(player)
    local item = player and player:getPrimaryHandItem()
    if item and item.getType and RadGunMod.Bows[item:getType()] then
        return "bow"
    end
    return "none"
end

local function sync(player)
    if player ~= getPlayer() then return end
    local want = wantedValue(player)
    if lastSet[player] ~= want then
        player:setVariable(RANGED_VAR, want)
        lastSet[player] = want
        if DEBUG then print("[RadGunMod] " .. RANGED_VAR .. " -> " .. want) end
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

- [ ] **Step 2: Load the change in-game**

Lua-only change, so no restart needed. In the in-game console run:

```
/reloadlua
```

Expected: reload completes with no error mentioning `RadGunModBowFire`. (If it fails to parse, the error names this file and a line number — fix and re-run.)

- [ ] **Step 3: Verify the variable tracks the equipped weapon**

In-game: spawn a `MakeshiftBow` (backtick spawner). With the bow in hand, open the Lua console and run:

```lua
print(getPlayer():getVariableString("RadGunModRangedType"))
```

Expected: prints `bow`.

Then unequip the bow (or equip any other item) and run the same line again.
Expected: prints `none`.

- [ ] **Step 4: Commit**

```bash
git add 42/media/lua/client/RadGunModBowFire.lua
git commit -m "feat(bows): set RadGunModRangedType anim var while a bow is equipped

Client redirect that drives the bow fire-animation node. Sets the mod anim
variable to bow/none from RadGunMod.Bows on equip + OnPlayerUpdate, writing
only on change. No visual effect yet -- consumed by FirearmBow.xml (next task).

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Fire node — `FirearmBow.xml` plays `Bob_Draw_Arrow` for bows

**Files:**
- Create: `42/media/AnimSets/player/ranged/firearm/FirearmBow.xml`

**Interfaces:**
- Consumes: the anim variable `RadGunModRangedType == "bow"` set by Task 1; the vanilla node `FirearmDefault.xml` (via `x_extends`) for inherited shot events and blend structure.
- Produces: none (terminal — this is the visual behavior).

**Why these specific overrides:** `FirearmDefault` gates on `FireMode == ""`; the single-fire variant `FirearmSingle.xml` overrides that condition to `Single`. Bows have `FireMode = Single`, so `FirearmBow` must likewise override the inherited `FireMode` condition to `Single` or it will never match. It then adds the `RadGunModRangedType == bow` condition and a high `m_Priority` so it beats `FirearmSingle` when a bow is equipped, and is simply not a candidate (condition fails) for every other weapon. All six `m_2DBlends` are repointed to `Bob_Draw_Arrow` (overridden positionally, matching how `FirearmSingle` overrides blends) so the release plays that one clip at any aim angle.

- [ ] **Step 1: Write the anim node file**

Create `42/media/AnimSets/player/ranged/firearm/FirearmBow.xml` with exactly this content:

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadGunMod: bow fire node. Parallel to LoadBow.xml (nock). Extends the vanilla single-fire
     rifle node so ALL shot events (AttackCollisionCheck=Shot, ShotDone, AttackAnim,
     ZombieHitReaction=Shot) are inherited unchanged; only the played clip differs, and only for
     bows. Selected when RadGunModRangedType == bow (set by lua/client/RadGunModBowFire.lua) AND
     FireMode == Single; m_Priority outranks FirearmSingle so the bow node wins while a bow is
     equipped. Every non-bow weapon fails the RadGunModRangedType condition and falls back to
     vanilla. All six aim-blend clips point at Bob_Draw_Arrow so the release plays that clip at any
     aim angle (no up/down aim blend on bows, intended for now).
     TODO: when a dedicated release clip exists, change the six m_2DBlends + base m_AnimName below
     from Bob_Draw_Arrow to it. No Lua change needed. -->
<animNode x_extends="FirearmDefault.xml">
	<m_Name>FirearmBow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	<m_2DBlends>
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	</m_2DBlends>
	<m_2DBlends>
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	</m_2DBlends>
	<m_2DBlends>
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	</m_2DBlends>
	<m_2DBlends>
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	</m_2DBlends>
	<m_2DBlends>
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	</m_2DBlends>
	<m_2DBlends>
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	</m_2DBlends>
	<!-- override inherited FireMode condition (by its FirearmDefault x_name) to match single-fire -->
	<m_Conditions x_name="3d783c9f-e709-425a-b52e-66cf27cd6a49">
		<m_Value>Single</m_Value>
	</m_Conditions>
	<!-- new bow-only condition, driven by RadGunModBowFire.lua -->
	<m_Conditions x_name="d5f0e1a2-b0c3-4d44-9e55-6f77aa88bb01">
		<m_Name>RadGunModRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
</animNode>
```

- [ ] **Step 2: Restart the game (anim XML loads at startup)**

Fully quit and relaunch Project Zomboid, load the save. `/reloadlua` does NOT reload anim XML.

- [ ] **Step 3: Watch `console.txt` at load for parse errors**

Open `%USERPROFILE%\Zomboid\console.txt` and search for `FirearmBow`.
Expected: no `ERROR` / `Exception` line referencing `FirearmBow.xml`. (A malformed node reports here and is silently skipped.)

- [ ] **Step 4: Verify the bow plays the custom fire clip**

In-game: equip the Makeshift Bow, nock an arrow, and fire at a zombie or into the open.
Expected (PASS): the release plays the `Bob_Draw_Arrow` motion (the same custom bow motion as the nock), the arrow fires, and the shot resolves normally (hit/consume, and arrow recovery still works on a zombie hit).

If the vanilla rifle attack plays instead, the bow node lost node-selection. Tune **only** `FirearmBow.xml`: raise `<m_Priority>` (e.g. to `50`), and re-check. Do not touch any other file. Restart to re-test. This is the design's flagged risk (see `planning/2026-07-10-bow-fire-animation-design.md`).

- [ ] **Step 5: Verify no bleed-through to other weapons**

In-game: equip a `FNSCARH` (and a `Crossbow`), load and fire.
Expected (PASS): normal vanilla rifle fire animation — the bow clip does NOT play. Confirm `getPlayer():getVariableString("RadGunModRangedType")` prints `none` while the SCAR-H is equipped.

- [ ] **Step 6: Commit**

```bash
git add 42/media/AnimSets/player/ranged/firearm/FirearmBow.xml
git commit -m "feat(bows): custom fire animation node (Bob_Draw_Arrow) for bows

FirearmBow.xml extends the vanilla single-fire rifle node, inherits its shot
events, and repoints all clips to Bob_Draw_Arrow. Gated on RadGunModRangedType
== bow (set by RadGunModBowFire.lua) with priority above FirearmSingle, so only
bows use it; every other firearm keeps the vanilla fire animation.

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

## Self-Review

**Spec coverage:**
- Custom clip on bow fire → Task 2 (`FirearmBow.xml` → `Bob_Draw_Arrow`). ✓
- Bows only, no other weapon affected → Task 1 gates the variable to bows; Task 2 conditions on it; Task 2 Step 5 verifies no bleed-through. ✓
- Fire mechanics unchanged → Task 2 inherits the vanilla node's events via `x_extends`; verification confirms shot resolves + recovery. ✓
- Data-driven for the other two bows → Task 1 reads `RadGunMod.Bows`; no per-bow code. ✓
- Node-selection/priority risk → Task 2 Step 4 validates and gives the confined tuning fallback. ✓
- Future draw≠fire is a one-file swap → documented in the `FirearmBow.xml` header comment (TODO) + design spec. ✓

**Placeholder scan:** No TBD/TODO-in-code beyond the intentional future-work comment; both files are given in full. ✓

**Type/name consistency:** `RadGunModRangedType`, `"bow"`, `"none"`, `Bob_Draw_Arrow`, and `RadGunMod.Bows` are used identically across both tasks and match the design spec. ✓

## Notes

- Verification is manual/in-game because this project has no automated test harness (`Documentation/guides/08-debugging-and-testing.md`); the `console.txt` and Lua-console checks above are the available evidence.
- Related design spec: `planning/2026-07-10-bow-fire-animation-design.md`.
