# RadArchery New Animation Set Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Repoint every RadArchery bow animation node at the newly authored `Bob_Rad*` clip set, add the sneak and strafe nodes the old graph never had, and retime the fire node for a release-only clip.

**Architecture:** Project Zomboid picks a player animation by walking `media/AnimSets/player/<state>/*.xml`, evaluating each node's `m_Conditions` against live anim variables and choosing the highest `m_Priority` match. RadArchery ships mod-side nodes gated on `Weapon == firearm` AND `RadArcheryRangedType == bow` (the latter set by `lua/client/RadArcheryBowAnim.lua`) at `m_Priority 10`, so they outrank their vanilla rifle counterparts; non-bow firearms report `none`, fail the condition, and fall through to vanilla. Work is XML-only apart from deleting one Lua file and updating comments in two others.

**Tech Stack:** Project Zomboid Build 42 AnimSets XML; Lua 5.1 (Kahlua) client handlers; glTF-binary (`.glb`) animation clips; Python 3.12 for the offline audit tool; git.

## Global Constraints

- **Mod nodes must never use `x_extends`.** It resolves against the mod folder, and the mod does not ship the vanilla base files, so extending would FileNotFound. Every mod node is a self-contained merge of its vanilla base + override chain.
- **Every mod node carries `<m_Priority>10</m_Priority>`** plus the two gating conditions `Weapon == firearm` (STRING) and `RadArcheryRangedType == bow` (STRING).
- **Transition `m_Target` values are copied verbatim from the vanilla rifle node.** They name rifle states (`IdleRifle`, `walkrifle`, `strafeRifle`, `sneakWalkRifle`, …); node selection inside the target state then re-runs conditions and priority, which routes back to the bow node. Do not rename targets to the bow node names.
- **Clip resolution is by internal action name, not filename.** `FileTask_LoadAnimation` loads `media/anims_X/Bob/<m_AnimName>.glb`, then `ModelManager.java:1740` merges every clip in that file into one global map keyed by internal name, which `AnimationPlayer.java:427` looks up. The invariant that makes this work: internal action name == filename. Do not rename a `.glb` without re-exporting.
- **Two clips do not exist yet** and are authored by the user later — `Bob_RadBow_Reload` and `Bob_RadSprint_Bow`. Nodes are wired to them anyway; those two names are the only tolerated `Anim Clip not found` warnings.
- `Bob_RadWalkSneak` intentionally has **no** `_Bow` suffix. Its internal name matches its filename, so it resolves. Do not "fix" it.
- **Never reference, read, or copy anything from the GaelGunStore mod.** The only valid references are the decompiled engine at `C:/Users/cwand/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid/zombie`, `RadGunMod/Documentation/vanilla/`, and the shipped vanilla files under `D:/SteamLibrary/steamapps/common/ProjectZomboid/media/`.
- **Never write `--` inside an XML comment.** The XML spec forbids a double hyphen anywhere in a comment except as part of the closing `-->`, and both Python's parser and the audit tool reject the file outright. Use a single hyphen where an em-dash reads naturally. This bit the first attempt at Task 3.
- Git repo root is `C:/Users/cwand/Zomboid/mods`. All git paths below are relative to it (`RadArchery/42/...`).
- Vanilla clips live at `D:/SteamLibrary/steamapps/common/ProjectZomboid/media/anims_X/Bob/` as `.x`/`.X`; mod clips at `RadArchery/42/media/anims_X/Bob/` as `.glb`.

---

## File Structure

**Created:**

| Path | Responsibility |
|---|---|
| `RadArchery/tools/anim-audit.py` | Offline check: every `m_AnimName` referenced by a mod node resolves to a mod `.glb` or a vanilla `.x`. The plan's test harness. |
| `RadArchery/42/media/AnimSets/player/idle/sneakIdleLowRifle_bow.xml` | Bow low-crouch idle pose |
| `RadArchery/42/media/AnimSets/player/movement/sneakWalkRifle_bow.xml` | Bow crouch walk |
| `RadArchery/42/media/AnimSets/player/movement/sneakWalkLowRifle_bow.xml` | Bow low-crouch walk |
| `RadArchery/42/media/AnimSets/player/run/sneakRunRifle_bow.xml` | Bow crouch run |
| `RadArchery/42/media/AnimSets/player/run/sneakRunLowRifle_bow.xml` | Bow low-crouch run |
| `RadArchery/42/media/AnimSets/player/strafe/strafeRifle_bow.xml` | Bow directional strafe, aiming |
| `RadArchery/42/media/AnimSets/player/strafe/strafeRifle_NoAim_bow.xml` | Bow directional strafe, not aiming |

**Modified:** `idle/idle_bow.xml`, `idle/sneakidleRifle_bow.xml`, `movement/walk_bow.xml`, `run/run_bow.xml`, `sprint/sprint_bow.xml`, `aim/aim_bow.xml`, `aim-strafe/aim_bow.xml`, `ranged/firearm/FirearmSingle_Bow.xml`, `ranged/firearm/FirearmEmptySingle_Bow.xml`, `actions/LoadBow.xml`, `actions/UnloadBow.xml`, `lua/client/RadArcheryBowFireSound.lua`, `lua/client/RadArcheryBowAnim.lua`, `RadArchery/CLAUDE.md`.

**Deleted:** `lua/client/RadArcheryBowFireLock.lua`, twelve `Bob_Bow*`/`Bob_Draw_Arrow`/`Bob_HoldDraw`/`Bob_WalkAimBow` `.glb` files.

**Restored:** `42/media/anims_X/Bob/Bob_Reload_Crossbow.glb`.

**Untouched:** `actions/LoadCrossbow.xml`, `actions/UnloadCrossbow.xml`, all item/ammo/loot/quiver scripts.

---

### Task 1: Anim audit tool and asset ledger

**Files:**
- Create: `RadArchery/tools/anim-audit.py`
- Restore: `RadArchery/42/media/anims_X/Bob/Bob_Reload_Crossbow.glb`
- Delete (stage): twelve old `.glb` clips
- Add (stage): fifteen new `Bob_Rad*.glb` clips

**Interfaces:**
- Consumes: nothing.
- Produces: `python RadArchery/tools/anim-audit.py` — prints one unresolved anim name per line to stdout, prefixed `MISSING `, plus a `resolved N / referenced M` summary line. Exits 0 when the unresolved set is a subset of the script's `EXPECTED_MISSING` constant, else 1. Every later task uses it as its test.

- [ ] **Step 1: Write the audit tool (the failing test)**

Create `RadArchery/tools/anim-audit.py`:

```python
#!/usr/bin/env python3
"""Offline audit: every m_AnimName referenced by a RadArchery AnimSets node must
resolve to a clip file.

The engine loads media/anims_X/Bob/<m_AnimName>.glb for mod clips and the vanilla
.x files for stock clips, so a typo in a node file is silent at parse time and only
shows up as an 'Anim Clip not found' warning in console.txt at runtime. This checks
it without launching the game.

Usage:  python RadArchery/tools/anim-audit.py
        RADARCHERY_VANILLA_ANIMS=<path> python RadArchery/tools/anim-audit.py
"""

import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

# Clips the user has not authored yet. Nodes are wired to them on purpose; these
# are the only tolerated 'Anim Clip not found' warnings. Remove a name from here
# once its .glb lands.
EXPECTED_MISSING = {
    "Bob_RadBow_Reload",
    "Bob_RadSprint_Bow",
}

DEFAULT_VANILLA_ANIMS = (
    r"D:/SteamLibrary/steamapps/common/ProjectZomboid/media/anims_X/Bob"
)

MOD_ROOT = Path(__file__).resolve().parent.parent
ANIMSETS = MOD_ROOT / "42" / "media" / "AnimSets"
MOD_ANIMS = MOD_ROOT / "42" / "media" / "anims_X" / "Bob"


def clip_index(directory):
    """Map lowercased clip stem -> filename, for one anims directory."""
    index = {}
    if not directory.is_dir():
        return index
    for entry in directory.iterdir():
        if entry.is_file():
            index[entry.stem.lower()] = entry.name
    return index


def referenced_names():
    """Every non-empty m_AnimName in every mod AnimSets XML, with its source file."""
    found = {}
    for path in sorted(ANIMSETS.rglob("*.xml")):
        try:
            tree = ET.parse(path)
        except ET.ParseError as exc:
            print("PARSE-ERROR {}: {}".format(path, exc))
            sys.exit(2)
        for element in tree.iter("m_AnimName"):
            name = (element.text or "").strip()
            if name:
                found.setdefault(name, set()).add(
                    str(path.relative_to(MOD_ROOT)).replace("\\", "/")
                )
    return found


def main():
    vanilla_dir = Path(os.environ.get("RADARCHERY_VANILLA_ANIMS", DEFAULT_VANILLA_ANIMS))
    mod_index = clip_index(MOD_ANIMS)
    vanilla_index = clip_index(vanilla_dir)

    if not vanilla_index:
        print("WARN vanilla anims not found at {} -- vanilla clip names will be "
              "reported as MISSING. Set RADARCHERY_VANILLA_ANIMS.".format(vanilla_dir))

    references = referenced_names()
    unresolved = []
    for name in sorted(references):
        key = name.lower()
        if key not in mod_index and key not in vanilla_index:
            unresolved.append(name)

    for name in unresolved:
        print("MISSING {}  <- {}".format(name, ", ".join(sorted(references[name]))))

    print("resolved {} / referenced {}".format(
        len(references) - len(unresolved), len(references)))

    unexpected = [n for n in unresolved if n not in EXPECTED_MISSING]
    if unexpected:
        print("FAIL {} unexpected missing clip(s)".format(len(unexpected)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

- [ ] **Step 2: Run it and record the baseline**

Run: `python RadArchery/tools/anim-audit.py`

Expected: exit 1, and the `MISSING` lines include at minimum these nine names, because the nodes still point at the deleted clip set:

```
Bob_BowDraw
Bob_BowFire
Bob_BowIdle
Bob_BowReload
Bob_BowRun
Bob_BowSprint
Bob_BowStrafe
Bob_BowWalk
Bob_Reload_Crossbow
```

Copy the full `MISSING` list into your notes. If any **vanilla** `Bob_*` name (one this plan never touches, e.g. `Bob_IdleToSprint_Rifle`) also appears, that is pre-existing and out of scope — record it and carry it forward as tolerated noise in every later task's expected output. Do not add it to `EXPECTED_MISSING`.

- [ ] **Step 3: Restore the crossbow clip**

The crossbow keeps working exactly as it does today; only its file was caught in the bulk delete.

```bash
git checkout HEAD -- RadArchery/42/media/anims_X/Bob/Bob_Reload_Crossbow.glb
```

- [ ] **Step 4: Stage the new clips and the deletions**

```bash
git add -A RadArchery/42/media/anims_X/Bob/
git status --short RadArchery/42/media/anims_X/Bob/
```

Expected `git status --short`: twelve `D ` lines (`Bob_BowDraw`, `Bob_BowFire`, `Bob_BowIdle`, `Bob_BowMoving`, `Bob_BowReload`, `Bob_BowRun`, `Bob_BowSprint`, `Bob_BowStrafe`, `Bob_BowWalk`, `Bob_Draw_Arrow`, `Bob_HoldDraw`, `Bob_WalkAimBow`), fifteen `A ` lines for the `Bob_Rad*` clips, and **no** line for `Bob_Reload_Crossbow.glb`.

- [ ] **Step 5: Run the audit again**

Run: `python RadArchery/tools/anim-audit.py`

Expected: still exit 1, but `Bob_Reload_Crossbow` is gone from the `MISSING` list — eight `Bob_Bow*` names remain (plus any pre-existing vanilla noise from Step 2).

- [ ] **Step 6: Commit**

```bash
git add RadArchery/tools/anim-audit.py
git commit -m "chore(radarchery): swap in new bow clips, add offline anim audit

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: Retarget the three standing locomotion nodes

Straight `m_AnimName` substitutions in three existing self-contained nodes. Structure, conditions, events, blend triangles and transitions are already correct — only the clip name changes, in the node header and in every `m_2DBlends` slot.

**Files:**
- Modify: `RadArchery/42/media/AnimSets/player/idle/idle_bow.xml`
- Modify: `RadArchery/42/media/AnimSets/player/movement/walk_bow.xml`
- Modify: `RadArchery/42/media/AnimSets/player/run/run_bow.xml`
- Test: `RadArchery/tools/anim-audit.py`

**Interfaces:**
- Consumes: `anim-audit.py` from Task 1.
- Produces: nodes `idle_bow`, `walk_bow`, `run_bow` playing `Bob_RadIdle_Bow`, `Bob_RadWalk_Bow`, `Bob_RadRun_Bow`. `Bob_RadWalk_Bow` is reused by both strafe nodes in Task 4.

- [ ] **Step 1: Substitute the clip names**

In each file replace **every** occurrence, including the `<m_AnimName>` directly under `<animNode>` and each one inside `<m_2DBlends>`:

| File | Old | New | Occurrences |
|---|---|---|---|
| `idle/idle_bow.xml` | `Bob_BowIdle` | `Bob_RadIdle_Bow` | 4 |
| `movement/walk_bow.xml` | `Bob_BowWalk` | `Bob_RadWalk_Bow` | 7 |
| `run/run_bow.xml` | `Bob_BowRun` | `Bob_RadRun_Bow` | 9 |

Do **not** touch the `<m_AnimName>` inside any `<m_Transitions>` block — those name vanilla transition clips (`Bob_IdleToAim_Rifle`, `Bob_IdleToRun_Rifle`, `Bob_IdleToSprint_Rifle`, `Bob_WalkToWalkAimRifle`, `Bob_RunToStop_Rifle`) and stay as they are.

- [ ] **Step 2: Update the header comments**

Each file's leading `<!-- ... -->` block names the old clip. Replace those mentions with the new name and drop the stale asset warnings, which no longer apply:

- `idle/idle_bow.xml` — "with the idle clip + all three blend slots repointed to `Bob_BowIdle`" → "…repointed to `Bob_RadIdle_Bow`"; "Requires `42/media/anims_X/Bob/Bob_BowIdle.glb` (batch-exported so DEF bones are baked)" → "Requires `42/media/anims_X/Bob/Bob_RadIdle_Bow.glb`".
- `movement/walk_bow.xml` — replace the whole "That clip MUST have a Bip01 (root) translation channel … re-check `Bob_BowWalk`'s root/translation channel." passage with: "`Bob_RadWalk_Bow` carries a Bip01 root translation channel with a loopable ~0.667s stride; an in-place clip with no root channel leaves the character unable to walk."
- `run/run_bow.xml` — "pointed at the custom bow run pose `Bob_BowRun` (must have forward root motion…)" → "…`Bob_RadRun_Bow` (carries forward root motion…)".

- [ ] **Step 3: Run the audit**

Run: `python RadArchery/tools/anim-audit.py`

Expected: exit 1 still, but `Bob_BowIdle`, `Bob_BowWalk` and `Bob_BowRun` are gone from `MISSING`. Five `Bob_Bow*` names remain: `Bob_BowDraw`, `Bob_BowFire`, `Bob_BowReload`, `Bob_BowSprint`, `Bob_BowStrafe`.

- [ ] **Step 4: Commit**

```bash
git add RadArchery/42/media/AnimSets/player/idle/idle_bow.xml \
        RadArchery/42/media/AnimSets/player/movement/walk_bow.xml \
        RadArchery/42/media/AnimSets/player/run/run_bow.xml
git commit -m "feat(radarchery): point idle/walk/run bow nodes at the new clips

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: Sneak nodes — retarget crouch idle, add the five missing crouch states

The existing `sneakidleRifle_bow.xml` was a **test** of an upper-body-mask overlay: it played `Bob_BowStrafe` masked to `Bip01_Spine1` so bow arms composed over vanilla crouch legs, because no bow-specific crouch clip existed. Six now do, and they are full-body crouch poses. **The mask must be removed** — leaving it would discard the authored crouch legs and re-expose the vanilla rifle lower body. Delete the whole `<m_SubStateBoneWeights>` group from that file and do not add one to any of the five new nodes.

**Files:**
- Modify: `RadArchery/42/media/AnimSets/player/idle/sneakidleRifle_bow.xml`
- Create: `RadArchery/42/media/AnimSets/player/idle/sneakIdleLowRifle_bow.xml`
- Create: `RadArchery/42/media/AnimSets/player/movement/sneakWalkRifle_bow.xml`
- Create: `RadArchery/42/media/AnimSets/player/movement/sneakWalkLowRifle_bow.xml`
- Create: `RadArchery/42/media/AnimSets/player/run/sneakRunRifle_bow.xml`
- Create: `RadArchery/42/media/AnimSets/player/run/sneakRunLowRifle_bow.xml`
- Test: `RadArchery/tools/anim-audit.py`

**Interfaces:**
- Consumes: `anim-audit.py`.
- Produces: nodes `sneakidleRifle_bow`, `sneakIdleLowRifle_bow`, `sneakWalkRifle_bow`, `sneakWalkLowRifle_bow`, `sneakRunRifle_bow`, `sneakRunLowRifle_bow`. Task 4's strafe transitions target the vanilla state names these override (`sneakWalkRifle`, `sneakWalkLowRifle`, `sneakRunRifle`, `sneakRunLowRifle`).

- [ ] **Step 1: Retarget the crouch idle and strip the mask**

In `idle/sneakidleRifle_bow.xml`:

1. Replace all four occurrences of `Bob_BowStrafe` (node header + three `m_2DBlends`) with `Bob_RadIdleSneak_Bow`.
2. Delete the four `<m_SubStateBoneWeights>` blocks at the end of the node (`Bip01_Spine1`, `Bip01_BackPack`, `Bip01_Prop1`, `Bip01_Prop2`).
3. Replace the entire header comment with:

```xml
<!-- RadArchery: bow crouch-idle node. Self-contained merge of vanilla idle/sneakIdle.xml +
     idle/sneakidleRifle.xml with the pose repointed to the authored full-body crouch clip
     Bob_RadIdleSneak_Bow. This node used to play Bob_BowStrafe masked to the upper body
     (m_SubStateBoneWeights) so bow arms composed over vanilla crouch legs, because no bow crouch
     clip existed. Bob_RadIdleSneak_Bow contains the crouch itself, so the mask is gone - adding
     one back would discard the authored legs and re-expose the vanilla rifle lower body.
     Selected when sneaking==true AND Weapon==firearm AND RadArcheryRangedType==bow (set by
     lua/client/RadArcheryBowAnim.lua); m_Priority 10 outranks vanilla sneakidleRifle. Transition
     targets are the vanilla RIFLE state names, so priority routes them back to the bow nodes.
     Revert by deleting this file. -->
```

- [ ] **Step 2: Create the low-crouch idle node**

Create `idle/sneakIdleLowRifle_bow.xml`. This is the same merge one crouch level lower: vanilla `sneakIdleLow` adds `nearWallCrouching == true` and `m_BlendTime 0.40`, and `sneakIdleLowRifle` retargets the walk transition to `sneakWalkLowRifle`.

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow LOW-crouch idle node. Self-contained merge of vanilla idle/sneakIdle.xml +
     idle/sneakIdleLow.xml + idle/sneakIdleLowRifle.xml, pose repointed to Bob_RadIdleLowSneak_Bow.
     Sibling of idle/sneakidleRifle_bow.xml one crouch level down: the extra nearWallCrouching==true
     condition and the longer 0.40 blend come from sneakIdleLow, and the walk transition targets
     sneakWalkLowRifle. Full-body clip, so no m_SubStateBoneWeights mask.
     ONE DELIBERATE DEVIATION from vanilla: the aim transition targets aim_rifle via
     Bob_IdleToAim_Rifle rather than aim_default via Bob_IdleToAim_1Hand. Vanilla sneakIdleLowRifle
     never overrides that transition, so it still inherits the one-handed raise from sneakIdle -
     but a bow raises on the rifle path, and this matches what vanilla sneakidleRifle (the non-low
     sibling) does override it to. Selected when
     sneaking==true AND nearWallCrouching==true AND Weapon==firearm AND RadArcheryRangedType==bow;
     m_Priority 10 outranks vanilla sneakIdleLowRifle. Revert by deleting this file. -->
<animNode>
	<m_Name>sneakIdleLowRifle_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadIdleLowSneak_Bow</m_AnimName>
	<m_BlendTime>0.40</m_BlendTime>
	<m_SpeedScale>0.48</m_SpeedScale>
	<m_maxTorsoTwist>70.00</m_maxTorsoTwist>
	<m_Scalar>IdleSpeed</m_Scalar>
	<m_Scalar2>IdleSpeed</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadIdleLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadIdleLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadIdleLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.04</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000001">
		<m_Name>sneaking</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000002">
		<m_Name>nearWallCrouching</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000003">
		<m_Name>isTurning90</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000004">
		<m_Name>isTurningAround</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000005">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000006">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>2</node2>
		<node3>3</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>sneakWalkLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000101">
			<m_Name>isTurningAround</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunRifle</m_Target>
		<m_AnimName>Bob_SneakToSneakRun_Sgun</m_AnimName>
		<m_blendInTime>0.1</m_blendInTime>
	</m_Transitions>
	<m_Transitions>
		<m_Target>aim_rifle</m_Target>
		<m_AnimName>Bob_IdleToAim_Rifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_speedScale>1.3</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>defaultSprint</m_Target>
		<m_AnimName>Bob_IdleToSprint</m_AnimName>
		<m_blendInTime>0.5</m_blendInTime>
		<m_Conditions x_name="a1c74d90-3e62-4b18-8f01-000000000102">
			<m_Name>isTurningAround</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>climbFenceStart</m_Target>
		<m_blendInTime>0.1</m_blendInTime>
	</m_Transitions>
	<m_Transitions>
		<m_Target>turn_idle_sneak</m_Target>
		<m_blendInTime>0.1</m_blendInTime>
	</m_Transitions>
	<m_Transitions>
		<m_Target>IdleRifle</m_Target>
		<m_blendInTime>0.35</m_blendInTime>
		<m_blendOutTime>0.35</m_blendOutTime>
	</m_Transitions>
</animNode>
```

- [ ] **Step 3: Create the crouch walk node**

Create `movement/sneakWalkRifle_bow.xml`. Blend positions and triangles are copied verbatim from vanilla `movement/sneakWalk.xml`; transition targets from `movement/sneakWalkRifle.xml`. Note the clip name has no `_Bow` suffix — that is correct.

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow crouch-walk node. Self-contained merge of vanilla movement/sneakWalk.xml +
     movement/sneakWalkRifle.xml with all six blend slots repointed to Bob_RadWalkSneak. That clip
     name intentionally has no _Bow suffix; its internal action name matches its filename, which is
     what the engine resolves on, so it loads correctly. Full-body clip carrying its own crouch and
     root motion, so no m_SubStateBoneWeights mask. m_XPos/m_YPos and the blend triangles are
     verbatim from sneakWalk.xml so the blend space stays valid. Selected when sneaking==true AND
     inTrees==false AND isTurningAround==false AND Weapon==firearm AND RadArcheryRangedType==bow;
     m_Priority 10 outranks vanilla sneakWalkRifle. Transition targets are the vanilla RIFLE state
     names, so priority routes them back to the bow nodes. Revert by deleting this file. -->
<animNode>
	<m_Name>sneakWalkRifle_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadWalkSneak</m_AnimName>
	<m_BlendTime>0.50</m_BlendTime>
	<m_SpeedScale>sneakLimpSpeedScale</m_SpeedScale>
	<m_Scalar>WalkInjury</m_Scalar>
	<m_Scalar2>WalkSpeed</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000001">
		<m_Name>sneaking</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000002">
		<m_Name>inTrees</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000003">
		<m_Name>isTurningAround</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000004">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000005">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_Events x_name="b2d85ea1-4f73-4c29-9012-000000000101">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.2</m_TimePc>
		<m_ParameterValue>sneak_walk</m_ParameterValue>
	</m_Events>
	<m_Events x_name="b2d85ea1-4f73-4c29-9012-000000000102">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.65</m_TimePc>
		<m_ParameterValue>sneak_walk</m_ParameterValue>
	</m_Events>
	<m_2DBlendTri>
		<node1>5</node1>
		<node2>3</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>2</node1>
		<node2>5</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>2</node2>
		<node3>4</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>4</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>sneakIdleRifle</m_Target>
		<m_AnimName>Bob_WalkSneakToStop_Sgun</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000201">
			<m_Name>isTurning</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_AnimName>Bob_WalkToWalkAimRifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000202">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sprintRifle</m_Target>
		<m_AnimName>Bob_IdleToSprint_Rifle</m_AnimName>
		<m_blendInTime>0.5</m_blendInTime>
		<m_blendOutTime>0.5</m_blendOutTime>
		<m_speedScale>1.3</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>walkrifle</m_Target>
		<m_blendInTime>0.35</m_blendInTime>
		<m_blendOutTime>0.35</m_blendOutTime>
	</m_Transitions>
	<m_Transitions>
		<m_Target>turn_walk_sneak_180</m_Target>
		<m_blendInTime>0.1</m_blendInTime>
	</m_Transitions>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_blendInTime>0.2</m_blendInTime>
		<m_Conditions x_name="b2d85ea1-4f73-4c29-9012-000000000203">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
</animNode>
```

- [ ] **Step 4: Create the low-crouch walk node**

Create `movement/sneakWalkLowRifle_bow.xml`. Same blend positions and triangles as Step 3; from `sneakWalkLow.xml` come `m_BlendTime 0.70` and the extra `nearWallCrouching == true` condition; from `sneakWalkLowRifle.xml` come the five transitions.

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow LOW-crouch-walk node. Self-contained merge of vanilla movement/sneakWalkLow.xml
     + movement/sneakWalkLowRifle.xml with all six blend slots repointed to Bob_RadWalkLowSneak_Bow.
     Sibling of sneakWalkRifle_bow.xml one crouch level down: the extra nearWallCrouching==true
     condition and the longer 0.70 blend come from sneakWalkLow. Full-body clip with its own crouch
     and root motion, so no m_SubStateBoneWeights mask. m_XPos/m_YPos and blend triangles verbatim
     from sneakWalkLow.xml. Selected when sneaking==true AND nearWallCrouching==true AND
     inTrees==false AND isTurningAround==false AND Weapon==firearm AND RadArcheryRangedType==bow;
     m_Priority 10 outranks vanilla sneakWalkLowRifle. Revert by deleting this file. -->
<animNode>
	<m_Name>sneakWalkLowRifle_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
	<m_BlendTime>0.70</m_BlendTime>
	<m_SpeedScale>sneakLimpSpeedScale</m_SpeedScale>
	<m_Scalar>WalkInjury</m_Scalar>
	<m_Scalar2>WalkSpeed</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000001">
		<m_Name>sneaking</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000002">
		<m_Name>nearWallCrouching</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000003">
		<m_Name>inTrees</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000004">
		<m_Name>isTurningAround</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000005">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000006">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_Events x_name="c3e96fb2-5084-4d3a-a123-000000000101">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.2</m_TimePc>
		<m_ParameterValue>sneak_walk</m_ParameterValue>
	</m_Events>
	<m_Events x_name="c3e96fb2-5084-4d3a-a123-000000000102">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.65</m_TimePc>
		<m_ParameterValue>sneak_walk</m_ParameterValue>
	</m_Events>
	<m_2DBlendTri>
		<node1>5</node1>
		<node2>3</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>2</node1>
		<node2>5</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>2</node2>
		<node3>4</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>4</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_AnimName>Bob_WalkToWalkAimRifle</m_AnimName>
		<m_blendInTime>0.4</m_blendInTime>
		<m_blendOutTime>0.4</m_blendOutTime>
		<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000201">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sprintRifle</m_Target>
		<m_AnimName>Bob_IdleToSprint_Rifle</m_AnimName>
		<m_blendInTime>0.5</m_blendInTime>
		<m_blendOutTime>0.5</m_blendOutTime>
		<m_speedScale>1.3</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakIdleLowRifle</m_Target>
		<m_blendInTime>0.4</m_blendInTime>
		<m_blendOutTime>0.4</m_blendOutTime>
		<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000202">
			<m_Name>isTurning</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>walkrifle</m_Target>
		<m_blendInTime>0.35</m_blendInTime>
		<m_blendOutTime>0.35</m_blendOutTime>
	</m_Transitions>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_blendInTime>0.2</m_blendInTime>
		<m_Conditions x_name="c3e96fb2-5084-4d3a-a123-000000000203">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
</animNode>
```

- [ ] **Step 5: Create the crouch run node**

Create `run/sneakRunRifle_bow.xml`. Eight blend slots and six triangles, verbatim positions from vanilla `run/sneakRun.xml`.

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow crouch-run node. Self-contained merge of vanilla run/sneakRun.xml +
     run/sneakRunRifle.xml with all eight blend slots repointed to Bob_RadRunSneak_Bow. Full-body
     clip with its own crouch and forward root motion, so no m_SubStateBoneWeights mask. The eight
     m_XPos/m_YPos pairs and six blend triangles are verbatim from sneakRun.xml so the blend space
     stays valid. Selected when sneaking==true AND inTrees==false AND isTurningAround==false AND
     Weapon==firearm AND RadArcheryRangedType==bow; m_Priority 10 outranks vanilla sneakRunRifle.
     Transition targets are the vanilla RIFLE state names. Revert by deleting this file. -->
<animNode>
	<m_Name>sneakRunRifle_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
	<m_BlendTime>0.50</m_BlendTime>
	<m_SpeedScale>0.92</m_SpeedScale>
	<m_Scalar>WalkInjury</m_Scalar>
	<m_Scalar2>WalkSpeed</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
		<m_XPos>-0.50</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
		<m_XPos>-0.50</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
		<m_XPos>0.50</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_RadRunSneak_Bow</m_AnimName>
		<m_XPos>0.50</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="7">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="8">
		<m_AnimName>Bob_RadWalkSneak</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000001">
		<m_Name>sneaking</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000002">
		<m_Name>inTrees</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000003">
		<m_Name>isTurningAround</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000004">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000005">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_Events x_name="d40a71c3-6195-4e4b-b234-000000000101">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.2</m_TimePc>
		<m_ParameterValue>sneak_run</m_ParameterValue>
	</m_Events>
	<m_Events x_name="d40a71c3-6195-4e4b-b234-000000000102">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.65</m_TimePc>
		<m_ParameterValue>sneak_run</m_ParameterValue>
	</m_Events>
	<m_2DBlendTri>
		<node1>4</node1>
		<node2>7</node2>
		<node3>3</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>2</node1>
		<node2>4</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>3</node1>
		<node2>1</node2>
		<node3>4</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>5</node2>
		<node3>8</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>5</node1>
		<node2>6</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>5</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>sneakIdleRifle</m_Target>
		<m_AnimName>Bob_RunSneakToStop_Shotgun</m_AnimName>
		<m_blendInTime>0.2</m_blendInTime>
		<m_blendOutTime>0.2</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000201">
			<m_Name>isTurning</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_AnimName>Bob_WalkToWalkAimRifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000202">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_blendInTime>0.2</m_blendInTime>
		<m_Conditions x_name="d40a71c3-6195-4e4b-b234-000000000203">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>defaultSprint</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
	</m_Transitions>
</animNode>
```

- [ ] **Step 6: Create the low-crouch run node**

Create `run/sneakRunLowRifle_bow.xml`. Same eight positions and six triangles as Step 5; from `sneakRunLow.xml` come `m_SpeedScale 1.04` and `nearWallCrouching == true`. Note transition 2 targets `sneakIdleLow`, not a rifle state — vanilla `sneakRunLowRifle` does not override it, and this plan keeps vanilla targets verbatim.

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow LOW-crouch-run node. Self-contained merge of vanilla run/sneakRunLow.xml +
     run/sneakRunLowRifle.xml with all eight blend slots repointed to Bob_RadRunLowSneak_Bow.
     Sibling of sneakRunRifle_bow.xml one crouch level down: the extra nearWallCrouching==true
     condition and m_SpeedScale 1.04 come from sneakRunLow. Full-body clip with its own crouch and
     forward root motion, so no m_SubStateBoneWeights mask. Positions and triangles verbatim from
     sneakRunLow.xml. The sneakIdleLow transition target is NOT a rifle state - vanilla
     sneakRunLowRifle leaves that one un-overridden and this node keeps vanilla targets verbatim.
     Selected when sneaking==true AND nearWallCrouching==true AND inTrees==false AND
     isTurningAround==false AND Weapon==firearm AND RadArcheryRangedType==bow; m_Priority 10
     outranks vanilla sneakRunLowRifle. Revert by deleting this file. -->
<animNode>
	<m_Name>sneakRunLowRifle_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
	<m_BlendTime>0.50</m_BlendTime>
	<m_SpeedScale>1.04</m_SpeedScale>
	<m_Scalar>WalkInjury</m_Scalar>
	<m_Scalar2>WalkSpeed</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
		<m_XPos>-0.50</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
		<m_XPos>-0.50</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
		<m_XPos>0.50</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_RadRunLowSneak_Bow</m_AnimName>
		<m_XPos>0.50</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="7">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="8">
		<m_AnimName>Bob_RadWalkLowSneak_Bow</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000001">
		<m_Name>sneaking</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000002">
		<m_Name>nearWallCrouching</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>true</m_Value>
	</m_Conditions>
	<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000003">
		<m_Name>inTrees</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000004">
		<m_Name>isTurningAround</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000005">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000006">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_Events x_name="e517820d-72a6-4f5c-c345-000000000101">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.2</m_TimePc>
		<m_ParameterValue>sneak_run</m_ParameterValue>
	</m_Events>
	<m_Events x_name="e517820d-72a6-4f5c-c345-000000000102">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.65</m_TimePc>
		<m_ParameterValue>sneak_run</m_ParameterValue>
	</m_Events>
	<m_2DBlendTri>
		<node1>4</node1>
		<node2>7</node2>
		<node3>3</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>2</node1>
		<node2>4</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>3</node1>
		<node2>1</node2>
		<node3>4</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>5</node2>
		<node3>8</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>5</node1>
		<node2>6</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>5</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_AnimName>Bob_WalkToWalkAimRifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000201">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakIdleLow</m_Target>
		<m_blendInTime>0.4</m_blendInTime>
		<m_blendOutTime>0.4</m_blendOutTime>
		<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000202">
			<m_Name>isTurning</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>strafeRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_Conditions x_name="e517820d-72a6-4f5c-c345-000000000203">
			<m_Name>isMoving</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>defaultSprint</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
	</m_Transitions>
</animNode>
```

- [ ] **Step 7: Run the audit**

Run: `python RadArchery/tools/anim-audit.py`

Expected: exit 1, with the `MISSING` list **unchanged** from after Task 2 — five names: `Bob_BowDraw`, `Bob_BowFire`, `Bob_BowReload`, `Bob_BowSprint`, `Bob_BowStrafe`.

`Bob_BowStrafe` surviving this task is correct, not a failure. The crouch-idle node was one of its two referrers; the other is `aim-strafe/aim_bow.xml`, which Task 5 retargets. That name clears in Task 5, not here.

What this step actually proves is a negative: none of the six sneak clip names appears in the list. They all resolve, so the six nodes are wired to real files.

If any of `Bob_RadIdleSneak_Bow`, `Bob_RadIdleLowSneak_Bow`, `Bob_RadWalkSneak`, `Bob_RadWalkLowSneak_Bow`, `Bob_RadRunSneak_Bow`, `Bob_RadRunLowSneak_Bow` shows up as `MISSING`, you have a typo — the file exists in `42/media/anims_X/Bob/`.

- [ ] **Step 8: Commit**

```bash
git add RadArchery/42/media/AnimSets/player/idle/ \
        RadArchery/42/media/AnimSets/player/movement/ \
        RadArchery/42/media/AnimSets/player/run/
git commit -m "feat(radarchery): bow crouch idle/walk/run at both sneak levels

The crouch-idle node dropped its upper-body mask: the authored clips are
full-body crouch poses, so masking would discard their legs.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: Directional strafe nodes

The mod never overrode `strafe/` at all, so bows fell back to vanilla rifle strafe clips. Vanilla `strafeRifle.xml` extends `strafeDefault.xml`; `strafeRifle_NoAim.xml` extends `strafeDefault_NoAim.xml`. Both mod copies are self-contained merges. The nine `m_XPos`/`m_YPos` pairs and eight blend triangles come verbatim from the vanilla parents so the blend space stays valid.

Slot assignment (from the spec):

| Slot | XPos, YPos | `strafeRifle_bow.xml` | `strafeRifle_NoAim_bow.xml` |
|---|---|---|---|
| 1 idle / centre | 0.00, 0.00 | `Bob_RadBow_Aim` | `Bob_RadIdle_Bow` |
| 2 walk forward | 0.00, 1.00 | `Bob_RadWalk_Bow` | `Bob_RadWalk_Bow` |
| 3 walk backward | 0.00, -1.00 | `Bob_RadWalk_Bow` | `Bob_RadWalk_Bow` |
| 4 strafe right | 1.00, 0.00 | `Bob_RadStrafeAimRifle_Right_Bow` | `Bob_RadStrafe_Right_Bow` |
| 5 strafe left | -1.00, 0.00 | `Bob_RadStrafeAimRifle_Left_Bow` | `Bob_RadStrafe_Left_Bow` |
| 6 bwd diagonal L | -0.55, -0.55 | `Bob_RadStrafeAimRifle_Left_Bow` | `Bob_RadStrafe_Left_Bow` |
| 7 bwd diagonal R | 0.55, -0.55 | `Bob_RadStrafeAimRifle_Right_Bow` | `Bob_RadStrafe_Right_Bow` |
| 8 fwd diagonal R | 0.55, 0.55 | `Bob_RadStrafeAimRifle_Right_Bow` | `Bob_RadStrafe_Right_Bow` |
| 9 fwd diagonal L | -0.55, 0.55 | `Bob_RadStrafeAimRifle_Left_Bow` | `Bob_RadStrafe_Left_Bow` |

**Files:**
- Create: `RadArchery/42/media/AnimSets/player/strafe/strafeRifle_bow.xml`
- Create: `RadArchery/42/media/AnimSets/player/strafe/strafeRifle_NoAim_bow.xml`
- Test: `RadArchery/tools/anim-audit.py`

**Interfaces:**
- Consumes: `Bob_RadWalk_Bow` and `Bob_RadIdle_Bow` (retargeted in Task 2), `Bob_RadBow_Aim` (also used by the aim nodes in Task 5). Transition targets `sneakWalkRifle`, `sneakWalkLowRifle`, `sneakRunRifle`, `sneakRunLowRifle` are the states Task 3's nodes override.
- Produces: nodes `strafeRifle_bow`, `strafeRifle_NoAim_bow`.

- [ ] **Step 1: Create the aiming strafe node**

Create `strafe/strafeRifle_bow.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow directional strafe while AIMING. Self-contained merge of vanilla
     strafe/strafeDefault.xml + strafe/strafeRifle.xml. The mod never overrode strafe/ before, so
     bows strafed with vanilla rifle clips (Bob_StrafeAimRifle_Left/Right). The nine m_XPos/m_YPos
     pairs and eight blend triangles are copied verbatim from strafeDefault.xml so the blend
     triangles stay valid; only the clips change. Slots without a dedicated authored clip borrow
     the nearest one on hand: forward and backward walk both take Bob_RadWalk_Bow, and each diagonal
     takes the cardinal strafe clip on its side. The centre slot holds the drawn-bow pose
     Bob_RadBow_Aim, the same clip aim/aim_bow.xml uses. Selected when Weapon==firearm AND
     RadArcheryRangedType==bow (set by lua/client/RadArcheryBowAnim.lua); m_Priority 10 outranks
     vanilla strafeRifle. Transition targets are the vanilla RIFLE state names, so priority routes
     them back to the bow nodes. Revert by deleting this file. -->
<animNode>
	<m_Name>strafeRifle_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadBow_Aim</m_AnimName>
	<m_BlendTime>0.20</m_BlendTime>
	<m_SpeedScale>StrafeSpeed</m_SpeedScale>
	<m_Scalar>DeltaX</m_Scalar>
	<m_Scalar2>DeltaY</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadBow_Aim</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadWalk_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadWalk_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>-1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_RadStrafeAimRifle_Right_Bow</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_RadStrafeAimRifle_Left_Bow</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_RadStrafeAimRifle_Left_Bow</m_AnimName>
		<m_XPos>-0.55</m_XPos>
		<m_YPos>-0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="7">
		<m_AnimName>Bob_RadStrafeAimRifle_Right_Bow</m_AnimName>
		<m_XPos>0.55</m_XPos>
		<m_YPos>-0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="8">
		<m_AnimName>Bob_RadStrafeAimRifle_Right_Bow</m_AnimName>
		<m_XPos>0.55</m_XPos>
		<m_YPos>0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="9">
		<m_AnimName>Bob_RadStrafeAimRifle_Left_Bow</m_AnimName>
		<m_XPos>-0.55</m_XPos>
		<m_YPos>0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="f628931e-83b7-406d-d456-000000000001">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="f628931e-83b7-406d-d456-000000000002">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_Events x_name="f628931e-83b7-406d-d456-000000000101">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.15</m_TimePc>
		<m_ParameterValue>strafe</m_ParameterValue>
	</m_Events>
	<m_Events x_name="f628931e-83b7-406d-d456-000000000102">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.6</m_TimePc>
		<m_ParameterValue>strafe</m_ParameterValue>
	</m_Events>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>1</node2>
		<node3>5</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>5</node1>
		<node2>1</node2>
		<node3>9</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>6</node2>
		<node3>3</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>4</node1>
		<node2>1</node2>
		<node3>7</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>3</node1>
		<node2>7</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>2</node1>
		<node2>1</node2>
		<node3>8</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>4</node1>
		<node2>8</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>9</node1>
		<node2>1</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>walkRifle</m_Target>
		<m_AnimName>Bob_WalkAimRifleToWalk</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000201">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000202">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000203">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>runRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000204">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000205">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000206">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>aim_rifle</m_Target>
		<m_blendInTime>0.5</m_blendInTime>
		<m_speedScale>1</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>walkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000207">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000208">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000209">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>runRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000210">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000211">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="f628931e-83b7-406d-d456-000000000212">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
</animNode>
```

- [ ] **Step 2: Create the non-aiming strafe node**

Create `strafe/strafeRifle_NoAim_bow.xml`. Same skeleton as Step 1 with the non-aim clip set, the centre slot on `Bob_RadIdle_Bow`, no `m_AnimName` on the first transition, and an added `Aim == false` condition.

Vanilla `strafeDefault_NoAim` gates on `(Weapon=="" AND Aim==false) OR (Weapon=="1handed" AND Aim==false)`, and `strafeRifle_NoAim` rewrites both `Weapon` values to `firearm`, making the two OR branches identical. The bow node collapses that to one AND-group — same effective gate, and it avoids having to duplicate the bow condition into both branches.

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- RadArchery: bow directional strafe while NOT aiming. Self-contained merge of vanilla
     strafe/strafeDefault_NoAim.xml + strafe/strafeRifle_NoAim.xml. Sibling of strafeRifle_bow.xml;
     the nine m_XPos/m_YPos pairs and eight blend triangles are verbatim from strafeDefault_NoAim.xml.
     Slots without a dedicated authored clip borrow the nearest on hand: forward and backward walk
     both take Bob_RadWalk_Bow, each diagonal takes the cardinal strafe clip on its side, and the
     centre slot holds the lowered-bow idle Bob_RadIdle_Bow.
     CONDITION NOTE: vanilla gates on (Weapon=="" AND Aim==false) OR (Weapon=="1handed" AND
     Aim==false), and strafeRifle_NoAim rewrites both Weapon values to "firearm", which makes the two
     OR branches identical. This node collapses that to a single AND-group - same effective gate,
     and the bow condition does not have to be duplicated into both branches.
     Selected when Weapon==firearm AND Aim==false AND RadArcheryRangedType==bow; m_Priority 10
     outranks vanilla strafeRifle_NoAim. Revert by deleting this file. -->
<animNode>
	<m_Name>strafeRifle_NoAim_bow</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>Bob_RadIdle_Bow</m_AnimName>
	<m_BlendTime>0.20</m_BlendTime>
	<m_SpeedScale>StrafeSpeed</m_SpeedScale>
	<m_Scalar>DeltaX</m_Scalar>
	<m_Scalar2>DeltaY</m_Scalar2>
	<m_2DBlends referenceID="1">
		<m_AnimName>Bob_RadIdle_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="2">
		<m_AnimName>Bob_RadWalk_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="3">
		<m_AnimName>Bob_RadWalk_Bow</m_AnimName>
		<m_XPos>0.00</m_XPos>
		<m_YPos>-1.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="4">
		<m_AnimName>Bob_RadStrafe_Right_Bow</m_AnimName>
		<m_XPos>1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="5">
		<m_AnimName>Bob_RadStrafe_Left_Bow</m_AnimName>
		<m_XPos>-1.00</m_XPos>
		<m_YPos>0.00</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="6">
		<m_AnimName>Bob_RadStrafe_Left_Bow</m_AnimName>
		<m_XPos>-0.55</m_XPos>
		<m_YPos>-0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="7">
		<m_AnimName>Bob_RadStrafe_Right_Bow</m_AnimName>
		<m_XPos>0.55</m_XPos>
		<m_YPos>-0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="8">
		<m_AnimName>Bob_RadStrafe_Right_Bow</m_AnimName>
		<m_XPos>0.55</m_XPos>
		<m_YPos>0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_2DBlends referenceID="9">
		<m_AnimName>Bob_RadStrafe_Left_Bow</m_AnimName>
		<m_XPos>-0.55</m_XPos>
		<m_YPos>0.55</m_YPos>
		<m_SpeedScale>0.80</m_SpeedScale>
	</m_2DBlends>
	<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000001">
		<m_Name>Weapon</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>firearm</m_Value>
	</m_Conditions>
	<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000002">
		<m_Name>Aim</m_Name>
		<m_Type>BOOL</m_Type>
		<m_Value>false</m_Value>
	</m_Conditions>
	<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000003">
		<m_Name>RadArcheryRangedType</m_Name>
		<m_Type>STRING</m_Type>
		<m_Value>bow</m_Value>
	</m_Conditions>
	<m_Events x_name="0739a42f-94c8-417e-e567-000000000101">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.15</m_TimePc>
		<m_ParameterValue>strafe</m_ParameterValue>
	</m_Events>
	<m_Events x_name="0739a42f-94c8-417e-e567-000000000102">
		<m_EventName>Footstep</m_EventName>
		<m_TimePc>0.6</m_TimePc>
		<m_ParameterValue>strafe</m_ParameterValue>
	</m_Events>
	<m_2DBlendTri>
		<node1>6</node1>
		<node2>1</node2>
		<node3>5</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>5</node1>
		<node2>1</node2>
		<node3>9</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>1</node1>
		<node2>6</node2>
		<node3>3</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>4</node1>
		<node2>1</node2>
		<node3>7</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>3</node1>
		<node2>7</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>2</node1>
		<node2>1</node2>
		<node3>8</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>4</node1>
		<node2>8</node2>
		<node3>1</node3>
	</m_2DBlendTri>
	<m_2DBlendTri>
		<node1>9</node1>
		<node2>1</node2>
		<node3>2</node3>
	</m_2DBlendTri>
	<m_Transitions>
		<m_Target>walkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000201">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000202">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000203">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>runRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000204">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000205">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000206">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>false</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>aim_rifle</m_Target>
		<m_blendInTime>0.5</m_blendInTime>
		<m_speedScale>1</m_speedScale>
	</m_Transitions>
	<m_Transitions>
		<m_Target>walkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000207">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000208">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakWalkLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000209">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>runRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000210">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000211">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
	<m_Transitions>
		<m_Target>sneakRunLowRifle</m_Target>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1</m_speedScale>
		<m_Conditions x_name="0739a42f-94c8-417e-e567-000000000212">
			<m_Name>isTurning90</m_Name>
			<m_Type>BOOL</m_Type>
			<m_Value>true</m_Value>
		</m_Conditions>
	</m_Transitions>
</animNode>
```

- [ ] **Step 3: Run the audit**

Run: `python RadArchery/tools/anim-audit.py`

Expected: exit 1, same five `Bob_Bow*` names as after Task 3 (`Bob_BowDraw`, `Bob_BowFire`, `Bob_BowReload`, `Bob_BowSprint`, `Bob_BowStrafe`). The four new strafe clip names and the vanilla `Bob_WalkAimRifleToWalk` transition clip must **not** appear.

- [ ] **Step 4: Commit**

```bash
git add RadArchery/42/media/AnimSets/player/strafe/
git commit -m "feat(radarchery): directional bow strafe nodes, aimed and unaimed

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 5: Aim nodes and the dry-fire node

`Bob_RadBow_Aim` is a **zero-duration single-keyframe pose**. For a pose-sampled, non-looping aim node that is safe — `AnimationTrack.advance` clamps rather than taking a modulo on the non-looping path, and `isFinished()` requires `getDuration() > 0`, so the pose holds indefinitely. It is *not* safe for the aim-out, which currently plays the aim clip reversed via `m_AnimReverse`: reversing a zero-length clip yields nothing. Those three transitions switch to the vanilla `Bob_AimToIdle_Rifle`, which is what `aim/aim_rifle.xml` uses.

**Files:**
- Modify: `RadArchery/42/media/AnimSets/player/aim/aim_bow.xml`
- Modify: `RadArchery/42/media/AnimSets/player/aim-strafe/aim_bow.xml`
- Modify: `RadArchery/42/media/AnimSets/player/ranged/firearm/FirearmEmptySingle_Bow.xml`
- Test: `RadArchery/tools/anim-audit.py`

**Interfaces:**
- Consumes: `Bob_RadBow_Aim`, already referenced by Task 4's `strafeRifle_bow`.
- Produces: nodes `aim_bow` (both folders) and `FirearmEmptySingle_Bow` holding the drawn-bow pose.

- [ ] **Step 1: Retarget the stationary aim node**

In `aim/aim_bow.xml`, replace the seven `Bob_BowDraw` occurrences that are the node header plus the six `m_2DBlends` slots with `Bob_RadBow_Aim`. Leave the three inside `m_Transitions` for Step 2.

- [ ] **Step 2: Fix the three aim-out transitions**

Still in `aim/aim_bow.xml`, in each of the three `<m_Transitions>` blocks (targets `IdleRifle`, `sneakIdle`, `sneakIdleLow`): change `<m_AnimName>Bob_BowDraw</m_AnimName>` to `<m_AnimName>Bob_AimToIdle_Rifle</m_AnimName>` and **delete** the `<m_AnimReverse>true</m_AnimReverse>` line. Leave `m_blendInTime`, `m_blendOutTime` and `m_speedScale` as they are.

Result for the first block:

```xml
	<m_Transitions>
		<m_Target>IdleRifle</m_Target>
		<m_AnimName>Bob_AimToIdle_Rifle</m_AnimName>
		<m_blendInTime>0.3</m_blendInTime>
		<m_blendOutTime>0.3</m_blendOutTime>
		<m_speedScale>1.2</m_speedScale>
	</m_Transitions>
```

- [ ] **Step 3: Replace the stationary aim node's header comment**

The existing comment describes `Bob_BowDraw` and the reversed lower. Replace the whole `<!-- ... -->` block with:

```xml
<!-- RadArchery: bow aim node. SELF-CONTAINED merge of vanilla aim/aim.xml + aim/aim_rifle.xml,
     repointed to the full-draw hold pose Bob_RadBow_Aim. No x_extends (it resolves against the mod
     folder, and the mod does not ship aim.xml or aim_rifle.xml, so extending would FileNotFound).
     The aim state samples a POSE blended by aim angle; it does NOT play a clip forward in time, so
     a single-keyframe zero-duration clip is correct here: AnimationTrack.advance clamps on the
     non-looping path and isFinished() requires getDuration() > 0, so the pose holds indefinitely.
     The m_BlendTime interpolation from idle into that pose is the "raise". All six aim-angle blend
     slots use the same clip (no up/down aim blend on bows, intended).
     AIM-OUT: the three lowering transitions play vanilla Bob_AimToIdle_Rifle, NOT this clip
     reversed. Reversing a zero-duration clip yields nothing. To get a bow-specific lower, re-export
     the aim pose with at least two keyframes and restore m_AnimReverse on those transitions.
     Selected when Weapon==firearm AND RadArcheryRangedType==bow (set by RadArcheryBowAnim.lua);
     m_Priority 10 outranks vanilla aim_rifle. Revert by deleting this file. -->
```

- [ ] **Step 4: Retarget the moving-aim overlay**

In `aim-strafe/aim_bow.xml`, replace **all ten** occurrences of `Bob_BowStrafe` — node header, six `m_2DBlends` slots, and the three inside `m_Transitions` — with `Bob_RadBow_Aim` for the first seven and `Bob_AimToIdle_Rifle` for the three transition ones, deleting each transition's `<m_AnimReverse>true</m_AnimReverse>` line exactly as in Step 2.

Then replace its header comment with:

```xml
<!-- RadArchery: bow MOVING-aim (aim-strafe) upper-body overlay. Sibling of aim/aim_bow.xml for the
     aim-strafe LAYER: while aiming AND moving, the engine plays the base locomotion node
     (strafe/strafeRifle_bow.xml -> legs/head/root) and layers this overlay on top to drive the arms
     and torso toward the target. Without a bow entry here the overlay falls back to vanilla
     aim-strafe/aim_rifle.xml -> rifle arms on a drawn bow. SELF-CONTAINED merge of vanilla
     aim-strafe/aim.xml + aim-strafe/aim_rifle.xml, all six verticalAimAngle slots on Bob_RadBow_Aim
     - the same pose the stationary aim node uses; the old design had a separate strafe-tuned pose
     and the new clip set does not. No up/down arm blend on bows (all six slots identical). Aim-out
     plays vanilla Bob_AimToIdle_Rifle, not this clip reversed (Bob_RadBow_Aim is zero-duration; see
     aim/aim_bow.xml). Node name "aim_bow" intentionally matches the stationary node (vanilla reuses
     "aim_rifle" across both folders the same way). Selected when Weapon==firearm AND
     RadArcheryRangedType==bow; m_Priority 10 outranks vanilla aim_rifle. -->
```

- [ ] **Step 5: Retarget the dry-fire node**

In `ranged/firearm/FirearmEmptySingle_Bow.xml`, replace all seven `Bob_BowDraw` occurrences (node header + six `m_2DBlends`) with `Bob_RadBow_Aim`. **Keep** the `m_SubStateBoneWeights` block — this node is vanilla-masked by design and that is unchanged.

In its header comment, change "all six blend slots are repointed to `Bob_BowDraw` so an empty bow shows the draw pose instead" to "…repointed to `Bob_RadBow_Aim` so an empty bow shows the drawn-bow pose instead".

- [ ] **Step 6: Run the audit**

Run: `python RadArchery/tools/anim-audit.py`

Expected: exit 1, and `Bob_BowDraw` and `Bob_BowStrafe` are both gone. Three `Bob_Bow*` names remain: `Bob_BowFire`, `Bob_BowReload`, `Bob_BowSprint`.

- [ ] **Step 7: Commit**

```bash
git add RadArchery/42/media/AnimSets/player/aim/aim_bow.xml \
        RadArchery/42/media/AnimSets/player/aim-strafe/aim_bow.xml \
        RadArchery/42/media/AnimSets/player/ranged/firearm/FirearmEmptySingle_Bow.xml
git commit -m "feat(radarchery): aim and dry-fire nodes hold the new drawn-bow pose

Aim-out plays vanilla Bob_AimToIdle_Rifle: the aim pose is a single
zero-duration keyframe, so reversing it yields nothing.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 6: Fire node — retarget, retime, mask

`Bob_BowFire` was 2.5s of stance→nock→draw→release, so the shot resolved at `TimePc 0.95` and the player was rooted for the duration by a Lua movement lock. `Bob_RadBow_Release` is 0.667s and contains only the loose — the draw is now held by the aim node — so the shot resolves near the clip start, and rooting the player for a two-thirds-of-a-second release would prevent the new strafe-aim clips from ever being seen. The node therefore gains a vanilla-style upper-body mask and the lock file is deleted.

| Event | Old `TimePc` | New `TimePc` | Approx. time |
|---|---|---|---|
| `SetVariable RadArcheryBowShot=true` (sound cue) | 0.84 | **0.10** | ~0.067s |
| `AttackCollisionCheck Shot` (projectile, damage) | 0.95 | **0.15** | ~0.10s |

These are derived from clip length alone, not from observing which frame the string releases. They are a single-number tune once seen in-game: `TimePc = release_seconds / 0.667`. The sound cue stays slightly ahead of the collision check so the thwip is not perceptibly late through the Lua polling tick.

**Files:**
- Modify: `RadArchery/42/media/AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml`
- Delete: `RadArchery/42/media/lua/client/RadArcheryBowFireLock.lua`
- Test: `RadArchery/tools/anim-audit.py`

**Interfaces:**
- Consumes: `Bob_RadBow_Release`.
- Produces: anim variables `RadArcheryFiring` (Start/End) and `RadArcheryBowShot` (Start=false, 0.10=true) — both still read by `RadArcheryBowFireSound.lua`, whose comments Task 7 updates.

- [ ] **Step 1: Retarget the clip**

In `ranged/firearm/FirearmSingle_Bow.xml`, replace all seven `Bob_BowFire` occurrences (node header + six `m_2DBlends`) with `Bob_RadBow_Release`. Leave the `Bob_AimToIdle_Rifle` inside `m_Transitions` alone.

- [ ] **Step 2: Retime the two shot events**

Change:

```xml
	<m_Events x_name="b8e11f10-0a20-4c31-8a41-000000000103">
		<m_EventName>AttackCollisionCheck</m_EventName>
		<m_TimePc>0.95</m_TimePc>
		<m_ParameterValue>Shot</m_ParameterValue>
	</m_Events>
```

to `<m_TimePc>0.15</m_TimePc>`, and:

```xml
	<m_Events x_name="b8e11f10-0a20-4c31-8a41-000000000109">
		<m_EventName>SetVariable</m_EventName>
		<m_TimePc>0.84</m_TimePc>
		<m_ParameterValue>RadArcheryBowShot=true</m_ParameterValue>
	</m_Events>
```

to `<m_TimePc>0.10</m_TimePc>`.

Leave every other event untouched: `RadArcheryFiring=true` at Start, `RadArcheryBowShot=false` at Start, `ZombieHitReaction=Shot` at 0.0001, `ShotDone=true` at 0.98, `AttackAnim` TRUE/FALSE at Start/End, `RadArcheryFiring=false` at End.

- [ ] **Step 3: Shorten the blend-out**

Change `<m_BlendOutTime>0.8</m_BlendOutTime>` to `<m_BlendOutTime>0.15</m_BlendOutTime>` — the vanilla `FirearmDefault` value. 0.8s was tuned for the 2.5s committed shot; leaving it on a 0.667s clip would smear the release across longer than the clip itself. Keep `m_EarlyTransitionOut` at `false` and `m_SpeedScale` at `1.00` so the release always plays in full.

- [ ] **Step 4: Add the upper-body mask**

Insert this block immediately before the closing `</animNode>`, after the final `<m_Transitions>` block. It is copied verbatim from vanilla `ranged/firearm/FirearmDefault.xml`, which is where `FirearmSingle` inherits its mask.

```xml
	<m_SubStateBoneWeights>
		<boneName>Bip01_Spine1</boneName>
	</m_SubStateBoneWeights>
	<m_SubStateBoneWeights>
		<boneName>Bip01_Neck</boneName>
	</m_SubStateBoneWeights>
	<m_SubStateBoneWeights>
		<boneName>Bip01_BackPack</boneName>
	</m_SubStateBoneWeights>
	<m_SubStateBoneWeights>
		<boneName>Bip01_Prop1</boneName>
	</m_SubStateBoneWeights>
	<m_SubStateBoneWeights>
		<boneName>Bip01_Prop2</boneName>
	</m_SubStateBoneWeights>
	<m_SubStateBoneWeights>
		<boneName>Bip01_Spine</boneName>
		<weight>0.40</weight>
		<includeDescendants>false</includeDescendants>
	</m_SubStateBoneWeights>
	<m_SubStateBoneWeights>
		<boneName>Bip01</boneName>
		<weight>0.20</weight>
		<includeDescendants>false</includeDescendants>
	</m_SubStateBoneWeights>
```

- [ ] **Step 5: Replace the header comment**

The existing comment states the node is full-body and that the lock file roots the player — both now false. Replace the whole `<!-- ... -->` block with:

```xml
<!-- RadArchery: bow fire node. Self-contained merge of vanilla ranged/firearm/FirearmDefault.xml +
     FirearmSingle.xml, changed for bows in three ways:
       1. Clip is Bob_RadBow_Release (0.667s), which contains ONLY the loose - the nock and draw are
          held by the aim node (aim/aim_bow.xml), not replayed on every shot.
       2. AttackCollisionCheck "Shot" sits at TimePc 0.15 and the RadArcheryBowShot sound cue at
          0.10. TimePc is a FRACTION of the clip, so these track the release regardless of clip
          length. Both are derived from clip length, not from the actual release frame; retune with
          TimePc = release_seconds / 0.667 once seen in-game. The sound cue leads the collision
          check so the thwip is not perceptibly late through the lua polling tick.
       3. m_EarlyTransitionOut=false with a fixed m_SpeedScale, so the release always plays in full.
     The m_SubStateBoneWeights mask is vanilla's, verbatim from FirearmDefault.xml: the release
     composes over whatever locomotion is playing instead of driving the whole body. An earlier
     version deliberately omitted it and rooted the player via RadArcheryBowFireLock.lua, on the
     reasoning that a 2.5s draw-and-loose is a committed action. That does not survive a 0.667s
     release clip, and rooting would prevent the strafe-aim clips from ever being seen - so the lock
     file is gone. If Bob_RadBow_Release turns out to carry meaningful lower-body motion that the
     mask discards, the revert is to restore that file and drop this block.
     SetVariable events still bracket the clip: RadArcheryFiring=true at Start / =false at End, and
     RadArcheryBowShot=false at Start / =true at 0.10, both read by RadArcheryBowFireSound.lua, which
     plays the release thwip (the engine SwingSound is nulled on the bow item scripts because the
     engine fires it at clip start, not at the release).
     Selected when Weapon==firearm AND FireMode==Single AND RangedWeaponEmpty==false AND
     RadArcheryRangedType==bow (set by RadArcheryBowAnim.lua); m_Priority 10 outranks vanilla
     FirearmSingle. Revert by deleting this file. -->
```

- [ ] **Step 6: Delete the movement lock**

```bash
git rm RadArchery/42/media/lua/client/RadArcheryBowFireLock.lua
```

- [ ] **Step 7: Confirm nothing else references it**

Run: `grep -rn "RadArcheryBowFireLock" RadArchery/`

Expected: exactly two hits, neither a live dependency.

- `RadArchery/CLAUDE.md` — stale documentation, fixed in Task 7.
- `RadArchery/42/media/AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml` — the header comment you just wrote in Step 5, which names the deleted handler on purpose: it records why the mask replaced the lock and what to restore if the release clip turns out to carry lower-body motion. Leave it.

**No hit in any `.lua` file.** One there would mean live code still depends on the deleted handler — stop and report.

`RadArcheryFiring` still appearing in `RadArcheryBowFireSound.lua` and in the fire node is correct and unrelated: that variable is the sound handler's cue and it stays.

- [ ] **Step 8: Run the audit**

Run: `python RadArchery/tools/anim-audit.py`

Expected: exit 1, `Bob_BowFire` gone. Two `Bob_Bow*` names remain: `Bob_BowReload` and `Bob_BowSprint`.

- [ ] **Step 9: Commit**

```bash
git add RadArchery/42/media/AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml
git commit -m "feat(radarchery): retime and mask the bow fire node for a release-only clip

The shot resolves near clip start instead of at 95%, and the release
composes over locomotion via the vanilla upper-body mask, so the movement
lock that rooted the player for the old 2.5s clip is deleted.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 7: Pending-clip nodes, Lua comments, docs

The last two nodes point at clips the user has not authored yet. Wiring them now means the states go live the moment the `.glb` files land, with no further code change — the cost is one `Anim Clip not found` warning per name until then, which is the expected and only tolerated warning state.

**Files:**
- Modify: `RadArchery/42/media/AnimSets/player/sprint/sprint_bow.xml`
- Modify: `RadArchery/42/media/AnimSets/player/actions/LoadBow.xml`
- Modify: `RadArchery/42/media/AnimSets/player/actions/UnloadBow.xml`
- Modify: `RadArchery/42/media/lua/client/RadArcheryBowFireSound.lua`
- Modify: `RadArchery/42/media/lua/client/RadArcheryBowAnim.lua`
- Modify: `RadArchery/CLAUDE.md`
- Test: `RadArchery/tools/anim-audit.py`

**Interfaces:**
- Consumes: the `EXPECTED_MISSING` set in `anim-audit.py` from Task 1.
- Produces: a green audit run — the final gate for the whole plan.

- [ ] **Step 1: Retarget the sprint node**

In `sprint/sprint_bow.xml`, replace all six `Bob_BowSprint` occurrences (node header + five `m_2DBlends`) with `Bob_RadSprint_Bow`. Leave the transition clips (`Bob_SprintToStop_Rifle`, `Bob_SprintToAimRifle`, `Bob_RunSneakToStop_Shotgun`) alone.

In its header comment, replace "clip + all blend slots pointed at the custom bow sprint pose `Bob_BowSprint` (must have forward root motion; an in-place clip would sprint on the spot)" with:

```
     clip + all blend slots pointed at Bob_RadSprint_Bow. THAT CLIP IS NOT AUTHORED YET: until
     42/media/anims_X/Bob/Bob_RadSprint_Bow.glb exists, sprinting with a bow shows the bind pose and
     logs one "Anim Clip not found" warning per session. It must carry forward root motion; an
     in-place clip would sprint on the spot.
```

- [ ] **Step 2: Retarget the nock and un-nock nodes**

In both `actions/LoadBow.xml` and `actions/UnloadBow.xml`, change `<m_AnimName>Bob_BowReload</m_AnimName>` to `<m_AnimName>Bob_RadBow_Reload</m_AnimName>` (one occurrence each). `UnloadBow.xml` keeps its `<m_AnimReverse>true</m_AnimReverse>` — that clip will have a real duration, so reversing works.

In `LoadBow.xml`, update the comment: replace "Plays `Bob_BowReload` (the authored grab-arrow / nock clip)" with "Plays `Bob_RadBow_Reload` (the grab-arrow / nock clip; NOT AUTHORED YET - until the .glb lands, reloading a bow shows the bind pose and logs one 'Anim Clip not found' warning per session)". Keep the closing NOTE paragraph, but update the `Bob_BowReload` inside it to `Bob_RadBow_Reload`. The lesson is unchanged and still load-bearing — a start/end snap is a pose discontinuity, not a blend-time problem, and `m_BlendTime`/`m_BlendOutTime` cannot fix it because the engine's action-anim system owns that blend. It is exactly the constraint the new clip must satisfy: it has to start **and** end on the resting bow-hold pose. The clip name has to move with the lesson, because that is now the clip the constraint binds.

In `UnloadBow.xml`, replace the two `Bob_BowReload` mentions in the comment with `Bob_RadBow_Reload`.

- [ ] **Step 3: Fix the fire-sound handler's comments**

`RadArcheryBowFireSound.lua` has no behavioural change — only its header describes a node that no longer exists. Replace lines 7-11 (the paragraph beginning "The full-body bow fire node"):

```lua
-- The bow fire node (AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml) plays the release clip
-- Bob_RadBow_Release masked to the upper body, so firing composes over locomotion instead of
-- rooting the player. It fires the shot (projectile + this sound cue) near the start of that clip
-- and brackets it with two anim variables this handler reads:
--   RadArcheryFiring   = true for the whole clip (Start..End) -- gates us to an actual fire
--   RadArcheryBowShot  = false at Start, true at TimePc 0.10 -- marks the release moment
```

Leave everything from line 12 (`-- On the rising edge…`) down untouched.

- [ ] **Step 4: Fix the anim-redirect handler's comment**

In `RadArcheryBowAnim.lua`, replace lines 5-7 (the sentence ending "play the custom draw pose while aiming"):

```lua
-- RadArcheryRangedType, to "bow" while a bow is in the primary hand and "none" otherwise. Every
-- bow node in media/AnimSets/player/ -- idle, walk, run, sprint, the four sneak states, both strafe
-- nodes, aim, and fire -- is gated on RadArcheryRangedType == bow, so bows (and only bows) get the
-- bow clip set. Parallel to RadArcheryBowReload.lua (nock).
```

- [ ] **Step 5: Fix the last stale clip name in the unload handler**

`RadArcheryBowUnload.lua` line 8 still names the deleted clip. Change:

```lua
-- it x_extends LoadBow and plays Bob_BowReload REVERSED via m_AnimReverse) and here redirect bows
```

to:

```lua
-- it x_extends LoadBow and plays Bob_RadBow_Reload REVERSED via m_AnimReverse) and here redirect bows
```

No behavioural change — the clip name only appears in the AnimSets node, which Step 2 already retargeted.

- [ ] **Step 6: Update the mod's CLAUDE.md**

`RadArchery/CLAUDE.md` line 23 still names the deleted file. Change:

```
- **Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates the bow
  idle/walk/run/aim/fire nodes), `RadArcheryFiring` (fire lock, `RadArcheryBowFireLock.lua`),
  `RadArcheryBowShot` (release cue, `RadArcheryBowFireSound.lua`). Each is set in the AnimSets XML
  and read in Lua — rename in both places together if ever changed.
```

to:

```
- **Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates every bow
  node: idle, walk, run, sprint, the four sneak states, both strafe nodes, aim and fire),
  `RadArcheryFiring` and `RadArcheryBowShot` (fire bracket + release cue, both read by
  `RadArcheryBowFireSound.lua`). Each is set in the AnimSets XML and read in Lua — rename in both
  places together if ever changed.
- **Anim clips:** the `Bob_Rad*` set in `42/media/anims_X/Bob/`. The engine resolves a clip by its
  INTERNAL action name, not its filename, and merges every clip in a `.glb` into one global map — so
  internal name must equal filename on every export. `RadArcheryBowFireLock.lua` was deleted on
  2026-08-03 when the fire node moved to an upper-body mask. Run `python tools/anim-audit.py` to
  check every node reference resolves without launching the game.
```

- [ ] **Step 7: Run the audit — this is the green gate**

Run: `python RadArchery/tools/anim-audit.py`

Expected: **exit 0**, ending with `OK`. The only `MISSING` lines are the two pending clips:

```
MISSING Bob_RadBow_Reload  <- 42/media/AnimSets/player/actions/LoadBow.xml, 42/media/AnimSets/player/actions/UnloadBow.xml
MISSING Bob_RadSprint_Bow  <- 42/media/AnimSets/player/sprint/sprint_bow.xml
```

plus any pre-existing vanilla noise recorded in Task 1 Step 2 — if such noise exists the exit code will still be 1; in that case confirm the only *new* names are these two and treat the pre-existing ones as out of scope.

- [ ] **Step 8: Verify no dead clip is still wired up**

Run: `grep -rn "<m_AnimName>Bob_Bow\|<m_AnimName>Bob_HoldDraw\|<m_AnimName>Bob_Draw_Arrow\|<m_AnimName>Bob_WalkAimBow" RadArchery/42/`

Expected: no output. This checks the invariant that actually matters — that no node still *plays* a deleted clip. The audit tool covers the same ground from the other direction; this is the cheap direct assertion.

The old names do still appear inside two header comments, deliberately, and must survive:

- `ranged/firearm/FirearmSingle_Bow.xml` records that the node was full-body and rooted the player via the deleted `RadArcheryBowFireLock.lua`, and what to restore if the mask turns out wrong.
- `idle/sneakidleRifle_bow.xml` records that the node used to play `Bob_BowStrafe` under an upper-body mask, and why that approach was abandoned once real crouch clips existed.

Both are the reasoning behind a non-obvious decision, which is exactly what a comment is for. `RadArchery/planning/` also mentions old names in historical notes; that is outside `42/` and out of scope.

- [ ] **Step 9: Commit**

```bash
git add RadArchery/42/media/AnimSets/player/sprint/sprint_bow.xml \
        RadArchery/42/media/AnimSets/player/actions/LoadBow.xml \
        RadArchery/42/media/AnimSets/player/actions/UnloadBow.xml \
        RadArchery/42/media/lua/client/RadArcheryBowFireSound.lua \
        RadArchery/42/media/lua/client/RadArcheryBowAnim.lua \
        RadArchery/42/media/lua/client/RadArcheryBowUnload.lua \
        RadArchery/CLAUDE.md
git commit -m "feat(radarchery): wire sprint and nock nodes to the pending clips

Both names are authored later; the nodes go live when the .glb files land.
Until then each logs one Anim Clip not found warning, the only tolerated ones.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## In-Game Verification

The audit proves every reference resolves; it cannot prove the graph looks right. Run this pass once after Task 7. Translations and AnimSets load at **startup only** — a full restart is required, `/reloadlua` will not do.

1. Launch Project Zomboid, enable RadArchery, spawn a bow and arrows via the debug spawner (`` ` ``).
2. Tail `%USERPROFILE%\Zomboid\console.txt`. Expect `Anim Clip not found` for `Bob_RadBow_Reload` and `Bob_RadSprint_Bow` only, and no Lua errors from `RadArcheryBow*.lua`.
3. **Idle, walk, run** — bow-specific poses, not the rifle fallback or bind pose.
4. **Sneak** — crouch and low-crouch (against a wall), idle / walk / run in each. Six distinct bow crouch poses; the character stays low and the legs are not bind pose. If legs go to bind pose, a `m_SubStateBoneWeights` block survived somewhere in Task 3.
5. **Aim** — holds the drawn-bow pose; releasing aim lowers via `Bob_AimToIdle_Rifle` without a snap.
6. **Strafe** — aimed and unaimed, all eight directions. Left/right play their directional clips; diagonals borrow the matching side.
7. **Fire** — the player is *not* rooted; the release composes over walking. The arrow spawns and the thwip plays at the visual loose. If the shot lands visibly early or late, adjust the two `TimePc` values with `TimePc = release_seconds / 0.667`.
8. **Dry fire** — empty bow shows the drawn pose plus the click.
9. **Crossbow** — reload unchanged from current behaviour.
10. **Sprint and bow reload** — bind pose, expected until the two clips are authored.
