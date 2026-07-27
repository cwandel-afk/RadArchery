# Bow Draw Pose on Aim Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Play `Bob_Draw_Arrow` when a bow raises into aim and hold the drawn pose while aiming; firing reverts to the vanilla rifle release.

**Architecture:** Retire the custom fire node and repurpose the existing anim-variable handler, then add a self-contained bow aim node gated on `RadGunModRangedType == bow` that plays the draw clip and holds it. Same self-contained-node technique proven on the (now-removed) fire node.

**Tech Stack:** Project Zomboid Build 42 — Lua 5.1 (Kahlua), PZ animation-graph XML (`media/AnimSets/`). No build step; anim/XML files load at **game startup only** (full restart to test, NOT `/reloadlua`).

## Global Constraints

- Clip is `Bob_Draw_Arrow` (exists at `42/media/anims_X/Bob/Bob_Draw_Arrow.glb`; also the nock clip via `LoadBow.xml`).
- Bow item types are the keys of `RadGunMod.Bows` in `42/media/lua/shared/RadGunModRegistry.lua` (`MakeshiftBow`, `DiamondEdge320`, `HoytCarbonRX7`). Do not hardcode bow names.
- Anim variable is exactly `RadGunModRangedType`; bow value exactly `"bow"`, non-bow exactly `"none"`. Set by the client handler; read by the aim node's condition.
- **No `x_extends` against a vanilla file.** `x_extends` resolves relative to the mod folder; the mod does not ship `aim.xml`/`aim_rifle.xml`, so the bow aim node MUST be self-contained (this is why the fire node failed with `FileNotFoundException` and was made self-contained).
- **No `--` (double hyphen) inside any XML comment** — it is illegal and a strict parser rejects the whole node.
- Bows aim on the rifle path: their runtime `Weapon` anim variable is `firearm` (from `SwingAnim = Rifle`).
- No automated test harness. Every task's verification is in-game (deferred to the human) plus static validation (Lua parse via `luajit`; XML well-formedness via `python -c "import xml.etree.ElementTree as ET; ET.parse(...)"`). Do not attempt to launch the game.
- `player:setVariable(key,value)` (string,string) and `player:getVariableString(key)` are valid engine methods (already used in this mod).

---

### Task 1: Retire the fire node and repurpose the handler

**Files:**
- Delete: `42/media/AnimSets/player/ranged/firearm/FirearmBow.xml`
- Rename: `42/media/lua/client/RadGunModBowFire.lua` → `42/media/lua/client/RadGunModBowAnim.lua` (via `git mv`)
- Modify: the header comment of the renamed `RadGunModBowAnim.lua` (code body unchanged)
- Modify: `planning/2026-07-10-bow-fire-animation-design.md` and `planning/2026-07-10-bow-fire-animation-plan.md` (add a superseded banner)

**Interfaces:**
- Consumes: nothing from other tasks.
- Produces: `42/media/lua/client/RadGunModBowAnim.lua` still sets player anim variable `RadGunModRangedType` to `"bow"`/`"none"` from `RadGunMod.Bows`. Task 2's `aim_bow.xml` reads that variable. The file no longer references the deleted fire node.

After this task: firing a bow plays the vanilla rifle release; the handler still sets the variable (no node reads it yet — harmless intermediate state).

- [ ] **Step 1: Delete the fire node and rename the handler**

```bash
cd "C:/Users/cwand/Zomboid/mods/RadGunMod"
git rm 42/media/AnimSets/player/ranged/firearm/FirearmBow.xml
git mv 42/media/lua/client/RadGunModBowFire.lua 42/media/lua/client/RadGunModBowAnim.lua
```

- [ ] **Step 2: Update the renamed handler's header comment**

In `42/media/lua/client/RadGunModBowAnim.lua`, replace the entire top comment block (everything from the first line down to but NOT including the `require "RadGunModRegistry"` line) with:

```lua
-- Bow animation redirect.
--
-- Some bow animations cannot be selected by the item script alone; the player animation graph
-- picks a node by matching anim-variable conditions. This handler sets a mod anim variable,
-- RadGunModRangedType, to "bow" while a bow is in the primary hand and "none" otherwise. The bow
-- aim node (media/AnimSets/player/aim/aim_bow.xml) is gated on RadGunModRangedType == bow, so bows
-- (and only bows) play the custom draw pose while aiming. Parallel to RadGunModBowReload.lua (nock).
--
-- Data-driven by RadGunMod.Bows in RadGunModRegistry.lua; adding a bow there needs no change here.
```

Leave everything from `require "RadGunModRegistry"` onward (the `DEBUG`, `RANGED_VAR`, `lastSet`, `wantedValue`, `sync`, `onEquip`, `onPlayerUpdate`, and the three `Events.*.Add` lines) exactly as-is.

- [ ] **Step 3: Mark the fire-animation docs superseded**

In `planning/2026-07-10-bow-fire-animation-design.md`, replace this line:

```
# Bow Fire Animation — Design Spec
```

with:

```
# Bow Fire Animation — Design Spec

> **Superseded (2026-07-10):** the custom clip moved from the fire state to the AIM state — see `2026-07-10-bow-aim-draw-pose-design.md`. Also correcting this doc: the `x_extends="FirearmDefault.xml"` approach described below does NOT work (x_extends resolves against the mod folder), so `FirearmBow.xml` was reworked self-contained and then removed entirely.
```

In `planning/2026-07-10-bow-fire-animation-plan.md` (the FIRE plan — not this file), replace its title line:

```
# Bow Fire Animation Implementation Plan
```

with:

```
# Bow Fire Animation Implementation Plan

> **Superseded (2026-07-10):** the fire node this plan builds was removed; the custom clip now plays on the AIM state instead — see `2026-07-10-bow-aim-draw-pose-plan.md`. The `x_extends` approach here does not work (resolves against the mod folder); `FirearmBow.xml` was made self-contained before removal.
```

- [ ] **Step 4: Static validation**

```bash
cd "C:/Users/cwand/Zomboid/mods/RadGunMod"
# Handler still parses as Lua 5.1 (skip if no luajit on PATH — acceptable):
luajit -bl 42/media/lua/client/RadGunModBowAnim.lua /dev/null && echo "LUA_PARSE_OK"
# Fire node is gone and nothing references the old handler name or the deleted node:
test ! -e 42/media/AnimSets/player/ranged/firearm/FirearmBow.xml && echo "FIRE_NODE_REMOVED"
grep -rn "RadGunModBowFire\|FirearmBow" 42/ || echo "NO_STALE_REFERENCES"
```

Expected: `LUA_PARSE_OK` (or skipped if no luajit), `FIRE_NODE_REMOVED`, `NO_STALE_REFERENCES`.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "refactor(bows): retire fire node, repurpose handler for aim anim

Removes FirearmBow.xml so bows fire with the vanilla rifle release, and renames
RadGunModBowFire.lua -> RadGunModBowAnim.lua (header updated; logic unchanged) since
the RadGunModRangedType variable now drives the bow AIM node instead of a fire node.
Marks the fire-animation design/plan docs superseded and corrects their x_extends claim.

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Add the self-contained bow aim node

**Files:**
- Create: `42/media/AnimSets/player/aim/aim_bow.xml`

**Interfaces:**
- Consumes: the anim variable `RadGunModRangedType == "bow"` set by `RadGunModBowAnim.lua` (Task 1).
- Produces: none (terminal — this is the visible behavior).

**Why self-contained:** `x_extends` would try to load `aim.xml`/`aim_rifle.xml` from the mod folder (not present) and fail with `FileNotFoundException`, exactly like the fire node did. So this node inlines the merged vanilla `aim.xml` + `aim_rifle.xml` content. `m_Looped = false` makes the draw play once on aim-in and hold its final frame while the aim state persists. The condition `Weapon == firearm` uses the same GUID vanilla `aim.xml` uses for that condition; the new `RadGunModRangedType == bow` condition plus `m_Priority = 10` make the node win only for bows.

- [ ] **Step 1: Create the aim node file**

Create `42/media/AnimSets/player/aim/aim_bow.xml` with exactly this content:

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadGunMod: bow aim node. SELF-CONTAINED merge of vanilla aim/aim.xml + aim/aim_rifle.xml with
     every clip repointed to Bob_Draw_Arrow. No x_extends (it resolves against the mod folder, and
     the mod does not ship aim.xml or aim_rifle.xml, so extending them would fail with FileNotFound).
     m_Looped is false so the draw plays once as the bow raises into aim, then the aim state holds
     its final drawn frame while aiming. Selected when Weapon == firearm (bows aim on the rifle path)
     AND RadGunModRangedType == bow (set by lua/client/RadGunModBowAnim.lua); m_Priority 10 outranks
     vanilla aim_rifle so the bow node wins while a bow is equipped. Every non-bow firearm has
     RadGunModRangedType == none, fails that condition, and plays the vanilla rifle aim. All six
     aim-angle blends point at Bob_Draw_Arrow (no up/down aim blend on bows, intended for now).
     Aim-out transitions use the vanilla Bob_AimToIdle_Rifle so lowering the bow looks right.
     TODO: when a dedicated hold pose exists, repoint m_AnimName + the six m_2DBlends to it. -->
<animNode>
	<m_Name>aim_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_Draw_Arrow</m_AnimName>
	<m_Looped>false</m_Looped>
	<m_BlendTime>0.30</m_BlendTime>
	<m_SpeedScale>IdleSpeed</m_SpeedScale>
	<m_maxTorsoTwist>45.00</m_maxTorsoTwist>
	<m_Scalar>verticalAimAngle</m_Scalar>
	<m_SyncTrackingEnabled>false</m_SyncTrackingEnabled>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
		<m_XPos>75.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>1.00</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
		<m_XPos>45.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>1.00</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>1.00</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
		<m_XPos>-45.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>1.00</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
		<m_XPos>-75.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>1.00</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_Draw_Arrow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>1.00</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="f2c28b85-d9e4-4170-8194-bda2b233bd1a">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="d5f0e1a2-b0c3-4d44-9e55-6f77aa88bb01">
		<m_Name>RadGunModRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>5</node2>
		<node3>4</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>4</node2>
		<node3>3</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>6</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>3</node1>
		<node2>2</node2>
		<node3>6</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>IdleRifle</m_Target>
		<m_AnimName>Bob_AimToIdle_Rifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1.2</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakIdle</m_Target>
		<m_AnimName>Bob_AimToIdle_Rifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.6</m_blendOutTime>
		<m_speedScale>1.2</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakIdleLow</m_Target>
		<m_AnimName>Bob_AimToIdle_Rifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.6</m_blendOutTime>
		<m_speedScale>1.2</m_speedScale>
	</m_Transitions>
</animNode>
```

- [ ] **Step 2: Static validation (well-formed XML, no illegal `--`, no x_extends, clips repointed)**

```bash
cd "C:/Users/cwand/Zomboid/mods/RadGunMod"
F="42/media/AnimSets/player/aim/aim_bow.xml"
python -c "
import re, xml.etree.ElementTree as ET
ET.parse('$F'); print('XML_WELLFORMED')
s=open('$F',encoding='utf-8').read()
print('node has no x_extends:', 'x_extends=' not in s)
print('Bob_IdleAimRifle removed:', 'Bob_IdleAimRifle' not in s)
print('bow condition present:', 'RadGunModRangedType' in s and '<m_Value>bow</m_Value>' in s)
print('m_Looped false present:', '<m_Looped>false</m_Looped>' in s)
body=re.sub(r'<!--.*?-->','',s,flags=re.S); print('illegal -- in body:', '--' in body)
"
```

Expected: `XML_WELLFORMED`; `node has no x_extends: True`; `Bob_IdleAimRifle removed: True`; `bow condition present: True`; `m_Looped false present: True`; `illegal -- in body: False`.

- [ ] **Step 3: Commit**

```bash
git add 42/media/AnimSets/player/aim/aim_bow.xml
git commit -m "feat(bows): draw pose on aim (self-contained aim_bow node)

aim_bow.xml is a self-contained merge of vanilla aim.xml + aim_rifle.xml with all
clips repointed to Bob_Draw_Arrow and m_Looped false, so the draw plays once on
aim-in and holds the drawn pose. Gated on Weapon==firearm + RadGunModRangedType==bow
with priority above aim_rifle; bows only, other firearms keep the vanilla aim.

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

- [ ] **Step 4: Hand off to the human for in-game verification (full restart)**

Not runnable by the implementer. The human restarts PZ and checks:
1. Aim the Makeshift Bow → `Bob_Draw_Arrow` plays once and holds the drawn pose while aiming.
2. Release → vanilla rifle release; arrow fires + resolves; recovery works.
3. Stop aiming → bow lowers cleanly (no snap).
4. Aim a SCAR-H / Crossbow → vanilla rifle aim (no draw-clip bleed-through); `getPlayer():getVariableString("RadGunModRangedType")` == `none`.
5. `console.txt` clean: no parse error referencing `aim_bow.xml`; no `FirearmBow` references remain.

**Known risk to watch (Step 4.1):** if the non-looped node does NOT hold its final frame (snaps back or re-triggers), the fix is confined to `aim_bow.xml` — e.g. add a short looped hold tail or a dedicated hold clip. Report the behavior and I will adjust this one file.

---

## Self-Review

**Spec coverage:**
- Draw plays on aim-in + holds drawn pose → Task 2 (`aim_bow.xml`, `m_AnimName`/6 blends = `Bob_Draw_Arrow`, `m_Looped=false`). ✓
- Fire reverts to vanilla → Task 1 deletes `FirearmBow.xml`. ✓
- Bows only, no bleed-through → Task 2 conditions `Weapon==firearm` + `RadGunModRangedType==bow`, priority 10; Task 1 keeps the handler that sets `none` for non-bows; verified in Step 4.4. ✓
- Self-contained (no `x_extends`) → Task 2 inlines vanilla content; Step 2 asserts `no x_extends`. ✓
- Rename handler for accuracy → Task 1 `git mv` + header rewrite. ✓
- Docs cleanup (supersede + x_extends correction) → Task 1 Step 3. ✓
- Hold-frame risk flagged with confined fallback → Task 2 Step 4. ✓

**Placeholder scan:** No TBD/TODO-in-code except the intentional future-work comment; both file bodies given in full. ✓

**Type/name consistency:** `RadGunModRangedType`, `"bow"`/`"none"`, `Bob_Draw_Arrow`, `RadGunMod.Bows`, `aim_bow`, `RadGunModBowAnim.lua` used identically across tasks and match the design spec. ✓

## Notes

- Verification is manual/in-game (no automated harness, per prior Crossbow/fire SDD runs).
- Related design spec: `planning/2026-07-10-bow-aim-draw-pose-design.md`.
