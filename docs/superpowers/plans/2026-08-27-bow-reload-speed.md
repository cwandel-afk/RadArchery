# Bow Nock Speed Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make nocking an arrow take 1.5–2.5 seconds, keyed to the Archery skill and bow draw weight instead of the Reloading firearms perk, and fix the SP/MP timing divergence in the same change.

**Architecture:** The engine already scales the whole reload off one anim variable, `ReloadSpeed`, which `LoadBow.xml` and `UnloadBow.xml` name in `<m_SpeedScale>`. We take that variable over. The registry stores **target durations in milliseconds** and derives `ReloadSpeed` from them — the inverse of the obvious design, and the inversion is what makes the blend-out error cancel algebraically so single-player and multiplayer agree exactly.

**Tech Stack:** Project Zomboid Build 42, Lua 5.1 (Kahlua), Python 3 stdlib for audits, LuaJIT for unit tests, Blender for the `.glb` clip. No build step.

**Spec:** `docs/superpowers/specs/2026-08-27-bow-reload-speed-design.md`

## Global Constraints

- **Lua is 5.1 (Kahlua).** No `goto`, no integer division, no `#!` bit ops. Beware same-arity Java overloads.
- **Item IDs stay in `module Base`.** No new items in this feature.
- **Never guard an engine call** with `if fn then` — that converts a missing method into a silent no-op that reports success. It must fail loudly.
- **Ground every engine claim in the decompile or shipped vanilla scripts**, never another mod. Cite `File.java:line`.
- **Balance numbers live in the registry only.** Tests and audits read them; they never hardcode a second copy.
- **Every colour of a bow tier must carry the same number.** 8 `CompoundBow*`, 8 `CompoundBowHeavy*`.
- **Audits must be able to fail.** Every new check gets a negative test proving it fires.
- **`python tools/parity-audit.py` runs BEFORE work starts**, not just after — the failure mode is silent drift from the MP test twin.
- Bow roster (19): `CrudeCarvedBow`, `CarvedBow`, `FineCarvedBow`, `CompoundBow{Red,Blue,Green,Tan,White,Black,Yellow,Pink}`, `CompoundBowHeavy{Red,Blue,Green,Tan,White,Black,Yellow,Pink}`.

## Sequencing note — read before Task 1

`RadArchery.NockClipMs` starts at **667** (today's clip) and becomes **2033** in Task 4. This is deliberate and load-bearing for the ordering: because speed is *derived* from the target duration, every task before the re-export produces exactly correct durations and merely plays the clip at speed 0.25. Every task therefore ends green. The speed-band check that would fail at 0.25 is introduced in Task 4, alongside the clip that makes it pass.

---

## File Structure

| File | Responsibility | Task |
|---|---|---|
| `42/media/lua/shared/RadArcheryRegistry.lua` | The table, the constants, the three functions | 1, 4 |
| `tools/bow-reload-test.lua` | The curve's numbers, offline | 1, 4 |
| `tools/bow-reload-audit.py` | Table integrity: roster, colour tiers, `BowStrain` consistency, speed band | 2, 4 |
| `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua` | `initVars` + `serverStart` | 3 |
| `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua` | `initVars` (new) + `serverStart` | 3 |
| `tools/reload-timing-audit.py` | Clip↔constant derivation, the `getReloadTime` ban, the un-nock override | 3 |
| `42/media/anims_X/Bob/Bob_RadReload_Bow.glb` | The 61-frame clip | 4 |
| `42/media/AnimSets/player/actions/LoadBow.xml` | `playReloadSound` placement | 4 |
| `tools/anim-audit.py` | Comment correction only | 4 |
| `.claude/rules/reload-speed.md` | The rule | 5 |
| `CLAUDE.md` | Two audit rows, one rule row | 5 |

---

### Task 0: Baseline

**Files:** none modified.

- [ ] **Step 1: Confirm no drift from the MP twin**

Run: `python tools/parity-audit.py`
Expected: clean. If it reports differences outside the `ALLOW` table, **stop** — a missed port must be resolved before building on this baseline.

- [ ] **Step 2: Confirm the suite is green**

Run:
```bash
for f in tools/*.py;  do echo "== $f"; python  "$f" || echo "FAILED"; done
for f in tools/*.lua; do echo "== $f"; luajit  "$f" || echo "FAILED"; done
```
Expected: every one prints `OK` / `PASS` / clean. Record any pre-existing failure now so it is not mistaken for one of ours later.

---

### Task 1: The curve

**Files:**
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (insert after `RadArchery.BowReloadAnim`, around line 197)
- Create: `tools/bow-reload-test.lua`

**Interfaces:**
- Consumes: `RadArchery.BowStrain` (for the ladder's shape only — no code dependency), `RadArchery.wornQuiver(character)` from `RadArcheryQuiverStow.lua:78-84`, resolved at call time.
- Produces:
  - `RadArchery.BowNockMs` — table, bow type string → number (ms)
  - `RadArchery.NockClipMs`, `NockBlendOutMs`, `NockArcheryPerLevel`, `NockPanicPerLevel`, `NockQuiverBonus`, `NockFactorFloor` — numbers
  - `RadArchery.bowNockMs(bowType, archeryLevel, panicLevel, hasQuiver)` → number ms, or `nil` for an unknown bow. Pure.
  - `RadArchery.bowNockSpeed(ms)` → number. Pure.
  - `RadArchery.setBowNockSpeed(character, gun)` → number ms, or `nil`. Impure; writes the `ReloadSpeed` anim variable.

- [ ] **Step 1: Write the failing test**

Create `tools/bow-reload-test.lua`:

```lua
-- Offline unit test for RadArchery.bowNockMs / bowNockSpeed.
--
--   luajit tools/bow-reload-test.lua
--
-- Both are pure Lua with no engine dependency, and that purity is the point: a nock that
-- takes 2.2 seconds instead of 2.5 plays identically to the eye, so the numbers cannot be
-- checked by playing. This file is the only place they are checked at all.
--
-- BALANCE NUMBERS ARE READ FROM THE REGISTRY, NEVER HARDCODED HERE -- same rule as
-- tools/bow-strain-test.lua and tools/recover-chance-test.lua. What IS asserted literally are
-- the two CORNERS the feature was specified against (2500 ms and ~1496 ms), because those are
-- the design, not an implementation detail.
--
-- THE ROUND TRIP IS THE MOST IMPORTANT ASSERTION IN THIS FILE. The engine fires the clip's end
-- event at clipMs/speed - blendMs (AnimationTrack.java:425-431, where the blend is scaled by
-- speedDelta in TRACK time and so is constant in REAL time), while the server emulates at the
-- millisecond figure directly. Those two agree only because speed is DERIVED from the target.
-- If someone "simplifies" bowNockSpeed, that assertion is what catches it -- and the symptom
-- it prevents is a multiplayer-only timing drift nobody can see in single player.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-52s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-52s %s", label, tostring(got)))
    end
end

local function checkNear(label, got, want, tol)
    if type(got) ~= "number" or math.abs(got - want) > tol then
        print(string.format("  *** %-52s got %s, want %s +/- %s",
                            label, tostring(got), tostring(want), tostring(tol)))
        failures = failures + 1
    else
        print(string.format("      %-52s %.2f", label, got))
    end
end

local SLOW = "CompoundBowHeavyBlack"   -- heaviest draw
local FAST = "CrudeCarvedBow"          -- lightest draw

print("corners -- the two figures the feature was specified against")
checkNear("heavy compound, Archery 0, calm, no quiver",
          RadArchery.bowNockMs(SLOW, 0, 0, false), 2500, 1)
checkNear("crude carved, Archery 10, calm, no quiver",
          RadArchery.bowNockMs(FAST, 10, 0, false), 1496.06, 1)

print("\nmodifiers")
checkNear("crude carved, Archery 10, with quiver",
          RadArchery.bowNockMs(FAST, 10, 0, true), 1300.92, 1)
checkNear("heavy compound, Archery 0, panic 4",
          RadArchery.bowNockMs(SLOW, 0, 4, false), 3125, 1)

print("\nmonotonic in skill (slower is never faster at a higher level)")
local previous = nil
for level = 0, 10 do
    local ms = RadArchery.bowNockMs(SLOW, level, 0, false)
    if previous and ms >= previous then
        print(string.format("  *** Archery %d did not speed up: %.1f >= %.1f",
                            level, ms, previous))
        failures = failures + 1
    end
    previous = ms
end
print(string.format("      Archery 0 -> 10 falls %.0f ms to %.0f ms",
                    RadArchery.bowNockMs(SLOW, 0, 0, false), previous))

print("\nmonotonic in tier (heavier draw is never quicker)")
local ladder = { "CrudeCarvedBow", "CarvedBow", "FineCarvedBow",
                 "CompoundBowBlack", "CompoundBowHeavyBlack" }
previous = nil
for _, bow in ipairs(ladder) do
    local ms = RadArchery.bowNockMs(bow, 0, 0, false)
    if previous and ms <= previous then
        print(string.format("  *** %s did not slow down: %.1f <= %.1f", bow, ms, previous))
        failures = failures + 1
    end
    previous = ms
end
print(string.format("      crude -> heavy rises to %.0f ms", previous))

print("\nclamping -- a level outside 0..10 or a panic outside 0..4 must not escape")
check("Archery 99 equals Archery 10",
      RadArchery.bowNockMs(SLOW, 99, 0, false), RadArchery.bowNockMs(SLOW, 10, 0, false))
check("Archery -5 equals Archery 0",
      RadArchery.bowNockMs(SLOW, -5, 0, false), RadArchery.bowNockMs(SLOW, 0, 0, false))
check("panic 99 equals panic 4",
      RadArchery.bowNockMs(SLOW, 0, 99, false), RadArchery.bowNockMs(SLOW, 0, 4, false))
check("panic -1 equals panic 0",
      RadArchery.bowNockMs(SLOW, 0, -1, false), RadArchery.bowNockMs(SLOW, 0, 0, false))
check("a non-numeric level does not throw",
      type(RadArchery.bowNockMs(SLOW, nil, nil, false)), "number")

print("\nthe factor floor -- a zero factor would make the duration infinite")
-- Unreachable through clamped inputs by design, so it is provoked by editing the coefficient,
-- which is exactly how another mod or a bad retune would reach it. A non-positive duration is
-- not merely wrong: emulateAnimEvent repeats every duration (AnimEventEmulator.update,
-- LuaManager.java:10173-10178 passes isOnce = false), so it would fire every server tick.
local savedPanic = RadArchery.NockPanicPerLevel
RadArchery.NockPanicPerLevel = 0.25          -- panic 4 now drives the factor to exactly 0
checkNear("floor holds the duration finite",
          RadArchery.bowNockMs(SLOW, 0, 4, false),
          RadArchery.BowNockMs[SLOW] / RadArchery.NockFactorFloor, 1)
RadArchery.NockPanicPerLevel = savedPanic

print("\nunknown bow is inert, not a guess")
check("nil bow type", RadArchery.bowNockMs(nil, 0, 0, false), nil)
check("bow not in the table", RadArchery.bowNockMs("NotABow", 0, 0, false), nil)

print("\nROUND TRIP -- the client's clip end must equal the server's emulated duration")
-- The engine's own formula, verbatim: AnimationTrack.tickCurrentTimeInternal computes
-- earlyBlendOutAtTime = endDuration - earlyBlendOutTime * speedDelta in track time (:425-431),
-- which is clipMs/speed - blendMs in real time.
local function engineEndMs(speed)
    return RadArchery.NockClipMs / speed - RadArchery.NockBlendOutMs
end

for _, bow in ipairs(ladder) do
    for _, level in ipairs({ 0, 5, 10 }) do
        for _, quiver in ipairs({ false, true }) do
            local target = RadArchery.bowNockMs(bow, level, 0, quiver)
            local speed = RadArchery.bowNockSpeed(target)
            checkNear(string.format("%s A%d%s", bow, level, quiver and " +quiver" or ""),
                      engineEndMs(speed), target, 0.5)
        end
    end
end

print("")
if failures > 0 then
    print(string.format("FAIL %d check(s)", failures))
    os.exit(1)
end
print("OK")
```

- [ ] **Step 2: Run it to verify it fails**

Run: `luajit tools/bow-reload-test.lua`
Expected: FAIL — `attempt to call field 'bowNockMs' (a nil value)`, because the registry has no such function yet.

- [ ] **Step 3: Add the registry block**

In `42/media/lua/shared/RadArcheryRegistry.lua`, insert immediately **after** the closing `}` of `RadArchery.BowReloadAnim` (around line 197) and **before** the `RadArchery.BowActionEndMs` comment block:

```lua
-- ============================== BOW NOCK SPEED ==============================
--
-- How long nocking an arrow takes, in MILLISECONDS, at Archery 0, calm, no quiver.
--
-- WHY MILLISECONDS AND NOT A SPEED MULTIPLIER. The anim node scales off the ReloadSpeed
-- variable (<m_SpeedScale>ReloadSpeed</m_SpeedScale> in LoadBow.xml and UnloadBow.xml;
-- AnimNode.getSpeedScale reads a non-numeric m_SpeedScale as a variable name, :200-202), so
-- a multiplier is what the engine ultimately wants. Storing the multiplier is still wrong:
--
--   * The number a designer reasons about is "a heavy compound takes two and a half seconds",
--     and that should be the number in the file.
--   * The clip length then becomes a free variable. Re-export Bob_RadReload_Bow at a different
--     length and only NockClipMs changes -- every duration below stays exactly as designed.
--   * It makes the client and the server agree EXACTLY. See bowNockSpeed.
--
-- KEYED TO DRAW WEIGHT, ascending with the BowStrain ladder, so one physical property explains
-- both costs. Do NOT invert this. BowStrain's own header records that keying strain to
-- RecoilDelay -- which DESCENDS with bow quality -- made the heaviest bow the cheapest to
-- shoot, and calls that a defect; the same inversion here would earn the same verdict.
--
-- EVERY COLOUR OF A TIER MUST CARRY THE SAME NUMBER, and EVERY NEW BOW MUST BE ADDED. A bow
-- missing from this table falls back to vanilla's Reloading-perk speed, silently, which looks
-- like nothing at all in game.
--
-- Run `luajit tools/bow-reload-test.lua` and `python tools/bow-reload-audit.py` after editing.
RadArchery.BowNockMs = {
    CrudeCarvedBow         = 1900,
    CarvedBow              = 2070,
    FineCarvedBow          = 2130,

    CompoundBowRed         = 2290,
    CompoundBowBlue        = 2290,
    CompoundBowGreen       = 2290,
    CompoundBowTan         = 2290,
    CompoundBowWhite       = 2290,
    CompoundBowBlack       = 2290,
    CompoundBowYellow      = 2290,
    CompoundBowPink        = 2290,

    CompoundBowHeavyRed    = 2500,
    CompoundBowHeavyBlue   = 2500,
    CompoundBowHeavyGreen  = 2500,
    CompoundBowHeavyTan    = 2500,
    CompoundBowHeavyWhite  = 2500,
    CompoundBowHeavyBlack  = 2500,
    CompoundBowHeavyYellow = 2500,
    CompoundBowHeavyPink   = 2500,
}

-- Length of Bob_RadReload_Bow in milliseconds. tools/reload-timing-audit.py re-derives this
-- from the .glb, so a re-export cannot silently desynchronise it.
RadArchery.NockClipMs = 667

-- The nodes' effective blend-out, in milliseconds. AnimNode.getBlendOutTime falls back to
-- m_BlendTime when m_BlendOutTime is unset (:256-261), and m_EarlyTransitionOut makes the End
-- event fire when the blend-out STARTS rather than at the last frame
-- (AnimationTrack.java:425-431).
--
-- LoadBow.xml's own header says m_BlendTime does nothing VISUALLY on the action-anim path, and
-- that is true. It is still load-bearing for TIMING: delete it and the End event moves to the
-- last frame, shifting every duration below by 200 ms.
RadArchery.NockBlendOutMs = 200

-- Archery's payoff: +2.7% speed per level, so 1.27x at level 10.
RadArchery.NockArcheryPerLevel = 0.027

-- Panic's cost, MULTIPLICATIVE, unlike vanilla's flat subtraction (:82). Our speed band is
-- narrower than vanilla's 0.8..1.8, so a flat -0.20 would cost the slowest bow 26% and the
-- fastest 15% -- an asymmetry with no design behind it. Panic levels run 0..4
-- (Moodle.MoodleLevel, MinMoodleLevel..MaxMoodleLevel).
RadArchery.NockPanicPerLevel = 0.05

-- A worn quiver's bonus, filling the slot vanilla's ammo strap occupies. That strap check keys
-- off RELOAD_FAST_BULLETS / RELOAD_FAST_SHELLS and a magazine-or-shell test (:88-105) that no
-- arrow can satisfy, so for bows it is dead code.
RadArchery.NockQuiverBonus = 1.15

-- Floor on the COMPOSITE factor. Unreachable through clamped inputs, which is not a reason to
-- drop it: a zero factor makes the duration infinite and a negative one makes it negative, and
-- emulateAnimEvent with a non-positive duration fires every server tick rather than once
-- (AnimEventEmulator.update; LuaManager.java:10173-10178 passes isOnce = false). Another mod
-- writing these coefficients can produce one.
RadArchery.NockFactorFloor = 0.25

-- How long the nock should take for this bow and this character, in milliseconds.
--
-- PURE ON PURPOSE -- numbers in, a number out, no engine objects -- so
-- tools/bow-reload-test.lua can assert the whole curve offline. A nock that takes 2.2 seconds
-- instead of 2.5 plays identically to the eye.
--
-- Returns nil for an unknown bow rather than a default. The callers fall back to vanilla's
-- setReloadSpeed, which is inert-and-wrong rather than confidently-wrong; the audit is what
-- catches the omission.
function RadArchery.bowNockMs(bowType, archeryLevel, panicLevel, hasQuiver)
    local base = bowType and RadArchery.BowNockMs[bowType]
    if type(base) ~= "number" then return nil end

    local function clamp(value, lo, hi)
        if type(value) ~= "number" then return lo end
        if value < lo then return lo end
        if value > hi then return hi end
        return value
    end

    local factor = (1 + clamp(archeryLevel, 0, 10) * RadArchery.NockArcheryPerLevel)
                 * (1 - clamp(panicLevel, 0, 4) * RadArchery.NockPanicPerLevel)
    if hasQuiver then
        factor = factor * RadArchery.NockQuiverBonus
    end
    if factor < RadArchery.NockFactorFloor then
        factor = RadArchery.NockFactorFloor
    end

    return base / factor
end

-- The ReloadSpeed that lands the clip's end event exactly on `ms`.
--
-- THIS IS WHY THE TABLE IS IN MILLISECONDS. The engine fires the end event at
-- clipMs/speed - blendMs in real time; the server emulates at a millisecond figure directly.
-- Deriving speed from the target makes the blend term cancel:
--
--   clipMs/speed - blendMs = (ms + blendMs) - blendMs = ms
--
-- exactly, at every speed. The previous arrangement stored (clip - blend) pre-subtracted and
-- divided it by ReloadSpeed, which agrees with the engine ONLY at speed 1.0 and drifts in
-- OPPOSITE directions either side of it -- 50 ms early at Reloading 0, 88 ms late at Reloading
-- 10, single player against multiplayer. That was live and invisible.
function RadArchery.bowNockSpeed(ms)
    if type(ms) ~= "number" or ms <= 0 then return 1.0 end
    return RadArchery.NockClipMs / (ms + RadArchery.NockBlendOutMs)
end

-- Read the character, write the anim variable, hand back the duration the caller must emulate.
-- Returns nil for a non-bow, so the caller can fall back to vanilla.
--
-- RadArchery.wornQuiver is resolved AT CALL TIME rather than required at file scope, because
-- RadArcheryQuiverStow.lua requires this file -- a require here would be a cycle. Both files
-- assign into the same RadArchery global, so by the time an action runs, it is there.
--
-- Reading the moodle is exactly what vanilla setReloadSpeed does (:82), including on the
-- server inside serverStart, so this inherits vanilla's exposure rather than adding one.
function RadArchery.setBowNockSpeed(character, gun)
    local ms = RadArchery.bowNockMs(
        gun and gun:getType(),
        character:getPerkLevel(Perks.Archery),
        character:getMoodles():getMoodleLevel(MoodleType.PANIC),
        RadArchery.wornQuiver(character) ~= nil)
    if ms == nil then return nil end

    character:setVariable("ReloadSpeed", RadArchery.bowNockSpeed(ms))
    return ms
end
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `luajit tools/bow-reload-test.lua`
Expected: PASS — `OK`. The round-trip block should print 30 lines, all within 0.5 ms.

- [ ] **Step 5: Confirm nothing else regressed**

Run: `luajit tools/bow-strain-test.lua && python tools/reload-timing-audit.py && python tools/archery-skill-audit.py`
Expected: all `OK`. `reload-timing-audit.py` still passes because `BowActionEndMs` is untouched — this task only adds.

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/shared/RadArcheryRegistry.lua tools/bow-reload-test.lua
git commit -m "feat(radarchery): the bow nock speed curve, offline-testable

Target durations in MILLISECONDS keyed to draw weight and Archery, plus
the two pure functions that turn one into a ReloadSpeed. Nothing consumes
them yet.

Milliseconds rather than a multiplier because it makes the client and the
server agree exactly: the engine fires the clip end at clipMs/speed -
blendMs, so deriving speed from the target cancels the blend term.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: The table audit

**Files:**
- Create: `tools/bow-reload-audit.py`

**Interfaces:**
- Consumes: `RadArchery.BowNockMs`, `RadArchery.BowStrain`, `RadArchery.Bows` from the registry; the bow scripts in `42/media/scripts/bows/`.
- Produces: nothing consumed by later tasks. Task 4 extends this file with the speed-band check.

- [ ] **Step 1: Write the audit**

Create `tools/bow-reload-audit.py`. Model it on `tools/bow-strain-audit.py` — reuse its `strip_comments`, `lua_code`, `read` and `COLOUR_TIERS` shapes verbatim so the two read alike.

```python
#!/usr/bin/env python3
"""Offline audit: the bow nock-speed table is complete and consistent.

THE FAILURE THIS EXISTS TO PREVENT is a bow left out of RadArchery.BowNockMs. Such a bow
falls back to vanilla's setReloadSpeed -- the Reloading FIREARMS perk -- and nocks at roughly
a third of the intended time. Nothing is logged, nothing looks broken, and with 19 bows on the
roster it is the likely mistake.

The second check is subtler and is the reason this file exists rather than a few lines bolted
onto bow-strain-audit.py: BowNockMs and BowStrain must stay in the SAME order. Both are keyed
to draw weight, deliberately -- BowStrain's header records that keying cost to RecoilDelay,
which descends with bow quality, made the heaviest bow the cheapest to shoot, and calls that a
defect. Two tables encoding one physical property can drift apart silently. This says so.

Usage:  python RadArchery/tools/bow-reload-audit.py
"""

import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

BOWS_DIR = MEDIA / "scripts" / "bows"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"

# Bows whose nock time must be identical, because the members of each group differ only by
# texture. Same rule tools/bow-strain-audit.py applies to BowStrain.
COLOUR_TIERS = {
    "CompoundBow": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
    "CompoundBowHeavy": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
}

# Constants that must exist and be positive numbers. Value ranges are asserted by
# tools/bow-reload-test.lua against the curve; this only proves they are declared and sane.
REQUIRED_CONSTANTS = (
    "NockClipMs", "NockBlendOutMs", "NockArcheryPerLevel",
    "NockPanicPerLevel", "NockQuiverBonus", "NockFactorFloor",
)


def strip_comments(text):
    """Remove /* ... */ blocks. Only well-formed pairs, non-greedily."""
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def lua_code(text):
    """Lua source with comments removed. Block comments first, so a --[[ opener is not
    mistaken for a line comment. Every check runs against this: a 'must appear' check on raw
    text would pass on a file that merely mentions the name in prose."""
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects):
    if not path.exists():
        defects.append("{} is missing.".format(path))
        return None
    return path.read_text(encoding="utf-8")


def script_bows(defects):
    """Every item name declared by a bow script."""
    names = set()
    scripts = sorted(BOWS_DIR.glob("*.txt"))
    if not scripts:
        defects.append("{} contains no bow scripts.".format(BOWS_DIR))
        return names
    for path in scripts:
        text = strip_comments(path.read_text(encoding="utf-8"))
        names.update(re.findall(r"^\s*item\s+(\w+)", text, flags=re.M))
    return names


def lua_table(text, name):
    match = re.search(r"RadArchery\.%s\s*=\s*\{(.*?)\n\}" % re.escape(name), text, flags=re.S)
    if not match:
        return None
    return {k: float(v)
            for k, v in re.findall(r"(\w+)\s*=\s*([-\d.]+)\s*,", match.group(1))}


def lua_number(text, name):
    match = re.search(r"^\s*RadArchery\.%s\s*=\s*([-\d.]+)" % re.escape(name),
                      text, flags=re.M)
    return float(match.group(1)) if match else None


def audit(registry_path, bows_dir):
    defects = []

    text = read(registry_path, defects)
    if text is None:
        return defects
    code = lua_code(text)

    nock = lua_table(code, "BowNockMs")
    if nock is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.BowNockMs is not declared.")
        return defects

    strain = lua_table(code, "BowStrain")
    if strain is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.BowStrain is not declared -- "
                       "the nock ladder cannot be checked against it.")

    # ---- A. ROSTER -------------------------------------------------------
    names = set()
    for path in sorted(bows_dir.glob("*.txt")):
        body = strip_comments(path.read_text(encoding="utf-8"))
        names.update(re.findall(r"^\s*item\s+(\w+)", body, flags=re.M))

    for bow in sorted(names - set(nock)):
        defects.append(
            "{} is not in RadArchery.BowNockMs. It falls back to vanilla setReloadSpeed -- "
            "the Reloading FIREARMS perk -- and nocks in roughly a third of the intended "
            "time, silently.".format(bow))
    for bow in sorted(set(nock) - names):
        defects.append(
            "RadArchery.BowNockMs holds {}, which no bow script declares.".format(bow))

    # ---- B. COLOUR TIERS -------------------------------------------------
    for stem, colours in sorted(COLOUR_TIERS.items()):
        values = {}
        for colour in colours:
            key = stem + colour
            if key in nock:
                values.setdefault(nock[key], []).append(key)
        if len(values) > 1:
            defects.append(
                "{} colours disagree on nock time ({}). The colours differ only by texture, "
                "so a single-colour retune is a bug.".format(
                    stem, "; ".join("{:.0f} ms: {}".format(v, ", ".join(sorted(k)))
                                    for v, k in sorted(values.items()))))

    # ---- C. LADDER AGREES WITH BowStrain ---------------------------------
    # Both are keyed to draw weight. Heavier draw = more strain AND a slower nock, so ordering
    # one table must order the other. Compared pairwise rather than by sorting, so the message
    # names the two bows that disagree.
    if strain:
        shared = sorted(set(nock) & set(strain))
        for i, a in enumerate(shared):
            for b in shared[i + 1:]:
                if strain[a] == strain[b]:
                    if nock[a] != nock[b]:
                        defects.append(
                            "{} and {} carry the same BowStrain ({:.2f}) but different nock "
                            "times ({:.0f} vs {:.0f} ms). One draw weight, two answers."
                            .format(a, b, strain[a], nock[a], nock[b]))
                elif (strain[a] < strain[b]) != (nock[a] < nock[b]):
                    defects.append(
                        "{} and {} order differently in BowStrain ({:.2f} vs {:.2f}) than in "
                        "BowNockMs ({:.0f} vs {:.0f} ms). Both are keyed to draw weight; the "
                        "heavier bow must be the slower one to nock."
                        .format(a, b, strain[a], strain[b], nock[a], nock[b]))

    # ---- D. CONSTANTS ----------------------------------------------------
    for name in REQUIRED_CONSTANTS:
        value = lua_number(code, name)
        if value is None:
            defects.append("RadArcheryRegistry.lua: RadArchery.{} is not declared.".format(name))
        elif value <= 0:
            defects.append(
                "RadArchery.{} is {}, which must be positive.".format(name, value))

    # ---- E. THE FLOOR IS APPLIED, not merely declared ---------------------
    body = re.search(r"function RadArchery\.bowNockMs\b.*?\nend", code, flags=re.S)
    if not body:
        defects.append("RadArcheryRegistry.lua: RadArchery.bowNockMs is not defined.")
    elif "NockFactorFloor" not in body.group(0):
        defects.append(
            "RadArchery.bowNockMs never reads NockFactorFloor. A zero factor makes the "
            "duration infinite and a negative one makes it negative, and emulateAnimEvent "
            "with a non-positive duration fires every server tick.")

    return defects


CASES = [
    ("a bow dropped from the table",
     lambda p: _sub(p, "    CompoundBowHeavyPink   = 2500,\n", "")),
    ("one colour retuned on its own",
     lambda p: _sub(p, "CompoundBowBlue        = 2290,", "CompoundBowBlue        = 2100,")),
    ("the ladder inverted against BowStrain",
     lambda p: _sub(p, "CrudeCarvedBow         = 1900,", "CrudeCarvedBow         = 2600,")),
    ("a constant deleted",
     lambda p: _sub(p, "RadArchery.NockQuiverBonus = 1.15", "")),
    ("a constant set to zero",
     lambda p: _sub(p, "RadArchery.NockClipMs = 667", "RadArchery.NockClipMs = 0")),
    ("the floor clamp removed from bowNockMs",
     lambda p: _sub(p, "if factor < RadArchery.NockFactorFloor then", "if false then")),
]


def _sub(path, old, new):
    path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _fixture():
    root = Path(tempfile.mkdtemp(prefix="radarchery-nock-"))
    shutil.copy(REGISTRY_FILE, root / "registry.lua")
    (root / "bows").mkdir()
    for path in sorted(BOWS_DIR.glob("*.txt")):
        shutil.copy(path, root / "bows" / path.name)
    return root


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard."""
    print("negative tests (each must be detected):")
    all_ok = True
    for label, break_it in CASES:
        root = _fixture()
        try:
            if audit(root / "registry.lua", root / "bows"):
                print("  {:<48} *** fixture already dirty ***".format(label))
                all_ok = False
                continue
            break_it(root / "registry.lua")
            detected = bool(audit(root / "registry.lua", root / "bows"))
            print("  {:<48} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(REGISTRY_FILE, BOWS_DIR)
    for defect in defects:
        print(defect)

    negatives_ok = negative_tests()

    print("")
    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    if not negatives_ok:
        print("FAIL the audit failed to detect a defect it is supposed to catch")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

- [ ] **Step 2: Run it**

Run: `python tools/bow-reload-audit.py`
Expected: `OK`, with all six negative tests printing `detected`.

If any negative test prints `*** MISSED ***`, the check it exercises is vacuous — fix the check, not the case. If the real audit reports a defect, that is a genuine finding in Task 1's table: fix the table.

- [ ] **Step 3: Commit**

```bash
git add tools/bow-reload-audit.py
git commit -m "test(radarchery): audit the bow nock table against the roster and BowStrain

A bow missing from BowNockMs falls back to the Reloading firearms perk
silently. And BowNockMs and BowStrain both encode draw weight, so they
must stay in the same order -- two tables, one physical property, and
nothing otherwise stopping them drifting apart.

Six negative tests; each confirmed to fire.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: Wire the actions, retire `BowActionEndMs`

This task is a single atomic contract change. The audit rewrite is the failing test, and the wiring is what makes it pass — they cannot be split, because the old audit asserts the old contract and would fail the moment either half moved.

**Files:**
- Modify: `tools/reload-timing-audit.py`
- Modify: `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`
- Modify: `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (delete `BowActionEndMs`, rewrite the `UnnockReturnMs` comment)

**Interfaces:**
- Consumes: `RadArchery.bowNockMs`, `RadArchery.setBowNockSpeed` from Task 1.
- Produces: `RadArcheryNockAction:initVars`, `RadArcheryNockAction:serverStart`, `RadArcheryUnnockAction:initVars` (new), `RadArcheryUnnockAction:serverStart`. `RadArchery.BowActionEndMs` ceases to exist.

- [ ] **Step 1: Rewrite the audit to the new contract**

In `tools/reload-timing-audit.py`:

Replace the module docstring's final paragraph (the one beginning "RadArcheryNockAction closes it from both ends") with:

```
RadArcheryNockAction closes the replay from both ends: animEvent clears isLoading on the client
so the node cannot be re-entered at all, and serverStart supplies the duration itself.

WHAT CHANGED 2026-08-27, and why this audit's central check INVERTED. serverStart used to pass
RadArchery.BowActionEndMs through ISReloadWeaponAction.getReloadTime, which divides by
ReloadSpeed (:69-72). That is not the engine's formula. AnimationTrack fires the end event at
clipMs/speed - blendMs, because earlyBlendOutAtTime = endDuration - earlyBlendOutTime *
speedDelta is computed in TRACK time (:425-431) and the blend is therefore constant in REAL
time. (clip - blend)/speed and clip/speed - blend agree only at speed 1.0 and drift in OPPOSITE
directions either side of it -- so single player and multiplayer disagreed at every Reloading
level, by up to 88 ms, in both directions.

RadArchery.bowNockMs now returns the real duration directly and serverStart emulates at that
figure. So this audit no longer requires a constant to be USED; it requires getReloadTime NOT
to be called, because calling it would divide a second time and halve every nock.
```

Replace `node_end_ms` and the `ACTIONS`/`audit` bodies. The `glb_animations`, `node_fields` and `lua_number` helpers are unchanged and keep working.

```python
# Each action: (file, what, class, the anim variable its animEvent must clear on the client,
# the vanilla duration it is overriding, and where that hardcode lives).
ACTIONS = (
    ("RadArcheryNockAction.lua", "nock", "RadArcheryNockAction", "isLoading",
     "1000 ms", "ISReloadWeaponAction.lua:180"),
    ("RadArcheryUnnockAction.lua", "un-nock", "RadArcheryUnnockAction", "isUnloading",
     "2300 ms", "ISUnloadBulletsFromFirearm.lua:40"),
)


def clip_and_blend(label, node_path, anims_dir):
    """(clip ms, blend-out ms, defect) for one node. defect is None on success."""
    anim_name, blend_s = node_fields(node_path)
    if not anim_name:
        return None, None, "{}: no m_AnimName -- cannot derive its duration".format(label)

    animations = glb_animations(anims_dir / (anim_name + ".glb"))
    if animations is None:
        return None, None, "{}.glb: missing or unreadable".format(anim_name)
    if anim_name not in animations:
        return None, None, "{}.glb: holds no clip named {}".format(anim_name, anim_name)

    clip_ms = animations[anim_name] * 1000.0
    if clip_ms <= 0.0:
        return None, None, "{}: zero-duration clip".format(anim_name)

    return clip_ms, blend_s * 1000.0, None


def min_nock_ms(registry_text):
    """The shortest duration the curve can produce -- fastest bow, Archery 10, quiver, calm.

    Recomputed here rather than read from a constant, so UnnockReturnMs is checked against what
    the table ACTUALLY produces after a retune.
    """
    match = re.search(r"RadArchery\.BowNockMs\s*=\s*\{(.*?)\n\}", registry_text, flags=re.S)
    if not match:
        return None
    values = [float(v) for _, v in re.findall(r"(\w+)\s*=\s*([\d.]+)\s*,", match.group(1))]
    if not values:
        return None

    per = lua_number_text(registry_text, "NockArcheryPerLevel")
    quiver = lua_number_text(registry_text, "NockQuiverBonus")
    if per is None or quiver is None:
        return None
    return min(values) / ((1 + 10 * per) * quiver)
```

Add `lua_number_text(text, name)` — the existing `lua_number(path, name)` re-reads the file; the new checks need to work on text already in hand:

```python
def lua_number_text(text, name):
    """Read `RadArchery.<name> = <number>` out of Lua source already in memory."""
    match = re.search(r"^\s*RadArchery\.%s\s*=\s*([-\d.]+)" % re.escape(name),
                      text, re.MULTILINE)
    return float(match.group(1)) if match else None
```

Then the new `audit` body:

```python
def audit(node_paths, anims_dir, registry_path, action_paths):
    defects = []

    clips, blends = {}, {}
    for label, node_path in node_paths:
        clip_ms, blend_ms, defect = clip_and_blend(label, node_path, anims_dir)
        if defect:
            defects.append(defect)
        else:
            clips[label], blends[label] = clip_ms, blend_ms
    if not clips:
        return defects

    # One pair of constants covers both actions, so nodes that disagree invalidate them.
    if len(set(round(v) for v in clips.values())) > 1:
        defects.append(
            "the bow action nodes no longer play the same clip ({}) -- one shared "
            "RadArchery.NockClipMs cannot match both".format(
                ", ".join("{} at {:.0f} ms".format(k, v) for k, v in sorted(clips.items()))))
    if len(set(round(v) for v in blends.values())) > 1:
        defects.append(
            "the bow action nodes no longer blend out together ({}) -- one shared "
            "RadArchery.NockBlendOutMs cannot match both".format(
                ", ".join("{} at {:.0f} ms".format(k, v) for k, v in sorted(blends.items()))))

    try:
        registry_text = registry_path.read_text(encoding="utf-8")
    except OSError:
        defects.append("{}: unreadable".format(registry_path))
        return defects

    for name, derived, why in (
            ("NockClipMs", list(clips.values())[0],
             "the animation would play for a different span than the action lasts"),
            ("NockBlendOutMs", list(blends.values())[0],
             "the end event fires one blend-out early, so this term sets when the action ends")):
        declared = lua_number_text(registry_text, name)
        if declared is None:
            defects.append(
                "RadArcheryRegistry.lua: RadArchery.{} is not declared".format(name))
        elif abs(declared - derived) > TOLERANCE_MS:
            defects.append(
                "RadArchery.{} is {:.0f} but the files say {:.0f} ms -- {}".format(
                    name, declared, derived, why))

    if lua_number_text(registry_text, "BowActionEndMs") is not None:
        defects.append(
            "RadArchery.BowActionEndMs still exists. It pre-subtracted the blend into one "
            "number, which is exactly what hid the SP/MP divergence; NockClipMs and "
            "NockBlendOutMs replace it as two independently derivable facts.")

    ret = lua_number_text(registry_text, "UnnockReturnMs")
    floor = min_nock_ms(registry_text)
    if ret is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.UnnockReturnMs is not declared")
    elif ret <= 0:
        defects.append(
            "RadArchery.UnnockReturnMs is {:.0f}: an emulated event repeats every duration "
            "(AnimEventEmulator.update), so 0 fires it every server tick".format(ret))
    elif floor is not None and ret >= floor:
        defects.append(
            "RadArchery.UnnockReturnMs ({:.0f}) must be less than the SHORTEST nock the curve "
            "can produce ({:.0f} ms) -- the arrow has to be returned before unloadFinished is "
            "emulated, at every skill level".format(ret, floor))

    for filename, what, cls, variable, vanilla_ms, vanilla_ref in ACTIONS:
        try:
            text = action_paths[filename].read_text(encoding="utf-8")
        except (OSError, KeyError):
            text = ""

        if not re.search(r"function\s+%s:serverStart\b\s*\(" % cls, text):
            defects.append(
                "{}: no serverStart override -- the server would fall back to vanilla's "
                "hardcoded {} ({})".format(filename, vanilla_ms, vanilla_ref))
        elif "RadArchery.bowNockMs" not in text:
            defects.append(
                "{}: serverStart does not use RadArchery.bowNockMs".format(filename))

        # THE INVERTED CHECK. bowNockMs already returns the real duration, so passing it
        # through getReloadTime divides by ReloadSpeed a second time and halves every nock.
        # Restoring that call is the natural edit for someone matching vanilla's shape.
        if "getReloadTime" in re.sub(r"--[^\n]*", "", text):
            defects.append(
                "{}: still calls ISReloadWeaponAction.getReloadTime. bowNockMs returns the "
                "REAL duration; getReloadTime would divide it by ReloadSpeed again."
                .format(filename))

        # The speed has to be written before the node's track starts, and initVars is the only
        # hook that runs on BOTH sides (start() on the client, serverStart() on the server).
        if not re.search(r"function\s+%s:initVars\b\s*\(" % cls, text):
            defects.append(
                "{}: no initVars override, so it inherits vanilla's setReloadSpeed and nocks "
                "at the Reloading FIREARMS perk's speed. Nothing is logged.".format(filename))
        elif "RadArchery.setBowNockSpeed" not in text:
            defects.append(
                "{}: initVars does not call RadArchery.setBowNockSpeed".format(filename))

        if 'clearVariable("%s")' % variable not in text:
            defects.append(
                "{}: animEvent does not clear {} on the client, so the node can be re-entered "
                "and the {} plays twice on a server".format(filename, variable, what))

    return defects
```

Update `CASES` — drop the four that referenced `BowActionEndMs`, keep the rest, and add:

```python
CASES = [
    ("clip re-exported longer, constant left behind",
     lambda root: _set_clip_duration(root, 1.2)),
    ("m_BlendTime raised without updating the constant",
     lambda root: _set_node_field(root, "LoadBow.xml", "m_BlendTime", "0.40")),
    ("un-nock node given its own blend, breaking the shared constant",
     lambda root: _set_node_field(root, "UnloadBow.xml", "m_BlendTime", "0.05")),
    ("BowActionEndMs resurrected",
     lambda root: _set_lua(root, "RadArchery.NockClipMs = 667",
                           "RadArchery.NockClipMs = 667\nRadArchery.BowActionEndMs = 467")),
    ("arrow return moved after the shortest possible nock",
     lambda root: _set_lua(root, "RadArchery.UnnockReturnMs = 100",
                           "RadArchery.UnnockReturnMs = 2000")),
    ("arrow return set to 0, firing every server tick",
     lambda root: _set_lua(root, "RadArchery.UnnockReturnMs = 100",
                           "RadArchery.UnnockReturnMs = 0")),
    ("nock serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryNockAction:serverStart",
                           "function RadArcheryNockAction:serverStartDISABLED",
                           action="RadArcheryNockAction.lua")),
    ("nock serverStart no longer reads the curve",
     lambda root: _set_lua(root, "RadArchery.bowNockMs", "1000",
                           action="RadArcheryNockAction.lua")),
    ("nock serverStart puts getReloadTime back",
     lambda root: _set_lua(root, "emulateAnimEvent(self.netAction,",
                           "emulateAnimEvent(self.netAction, ISReloadWeaponAction.getReloadTime",
                           action="RadArcheryNockAction.lua")),
    ("nock initVars override deleted",
     lambda root: _set_lua(root, "function RadArcheryNockAction:initVars",
                           "function RadArcheryNockAction:initVarsDISABLED",
                           action="RadArcheryNockAction.lua")),
    ("client-side isLoading clear removed",
     lambda root: _set_lua(root, 'clearVariable("isLoading")', 'clearVariable("isNotLoading")',
                           action="RadArcheryNockAction.lua")),
    ("un-nock serverStart override deleted",
     lambda root: _set_lua(root, "function RadArcheryUnnockAction:serverStart",
                           "function RadArcheryUnnockAction:serverStartDISABLED",
                           action="RadArcheryUnnockAction.lua")),
    ("un-nock initVars override deleted -- the silent one",
     lambda root: _set_lua(root, "function RadArcheryUnnockAction:initVars",
                           "function RadArcheryUnnockAction:initVarsDISABLED",
                           action="RadArcheryUnnockAction.lua")),
    ("un-nock serverStart no longer reads the curve",
     lambda root: _set_lua(root, "RadArchery.bowNockMs", "2300",
                           action="RadArcheryUnnockAction.lua")),
    ("client-side isUnloading clear removed",
     lambda root: _set_lua(root, 'clearVariable("isUnloading")', 'clearVariable("isNotUnloading")',
                           action="RadArcheryUnnockAction.lua")),
]
```

- [ ] **Step 2: Run the audit to verify it fails**

Run: `python tools/reload-timing-audit.py`
Expected: FAIL. Specifically these defects, and no others:
- `RadArchery.BowActionEndMs still exists.`
- `RadArcheryNockAction.lua: serverStart does not use RadArchery.bowNockMs`
- `RadArcheryNockAction.lua: still calls ISReloadWeaponAction.getReloadTime.`
- `RadArcheryNockAction.lua: initVars does not call RadArchery.setBowNockSpeed`
- `RadArcheryUnnockAction.lua: serverStart does not use RadArchery.bowNockMs`
- `RadArcheryUnnockAction.lua: still calls ISReloadWeaponAction.getReloadTime.`
- `RadArcheryUnnockAction.lua: no initVars override, ...`

That list is the task's work order.

- [ ] **Step 3: Wire the nock action**

In `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`:

Add the quiver require beside the existing ones (around line 29) — `setBowNockSpeed` calls `RadArchery.wornQuiver`, and the registry cannot require that file itself without a cycle:

```lua
require "TimedActions/ISReloadWeaponAction"
require "RadArcheryRegistry"
-- setBowNockSpeed reads the worn quiver. RadArcheryQuiverStow requires the registry, so the
-- registry cannot require it back -- the dependency is named here instead of left to load order.
require "RadArcheryQuiverStow"
```

Replace the first line of `initVars` — currently `ISReloadWeaponAction.setReloadSpeed(self.character, false)` — with:

```lua
-- NOCK SPEED IS OURS, NOT THE RELOADING PERK'S. Vanilla setReloadSpeed computes
-- 0.8 + Perks.Reloading * 0.10 (:81), so a character who never touched a bow but maxed the
-- FIREARMS reloading skill nocked arrows 2.25x faster than a maxed archer. Same defect
-- archery-skill-aiming.md fixed for accuracy, arriving through a different door.
--
-- This runs on BOTH sides -- start() calls it on the client, serverStart() on the server --
-- so each host computes from its own copy and they agree, because perk levels and worn items
-- are synced. It must run before setActionAnim (:56-57): AnimLayer.startLiveNodeTracks samples
-- ReloadSpeed when the track starts (:913), not continuously.
--
-- Falls back to vanilla for anything not in RadArchery.BowNockMs. Inert beats confidently
-- wrong; tools/bow-reload-audit.py is what catches a missing bow.
if RadArchery.setBowNockSpeed(self.character, self.gun) == nil then
    ISReloadWeaponAction.setReloadSpeed(self.character, false)
end
```

Replace the `emulateAnimEvent` call at the end of `serverStart` with:

```lua
    emulateAnimEvent(self.netAction,
        RadArchery.bowNockMs(self.gun:getType(),
                             self.character:getPerkLevel(Perks.Archery),
                             self.character:getMoodles():getMoodleLevel(MoodleType.PANIC),
                             RadArchery.wornQuiver(self.character) ~= nil),
        "loadFinished", nil)
```

And replace that function's leading comment (the block beginning "Complete the nock when the clip ends instead of at vanilla's hardcoded 1000 ms") with:

```lua
-- Complete the nock when the CLIP ends, not at vanilla's hardcoded 1000 ms (:180).
--
-- NOT WRAPPED IN ISReloadWeaponAction.getReloadTime, and that is the whole point. bowNockMs
-- returns the REAL duration in milliseconds; getReloadTime divides by ReloadSpeed (:69-72),
-- which would halve every nock. Vanilla needs that divide because its constants are speed-1.0
-- durations. Ours are not.
--
-- The client reaches the same instant by a different road: the node plays at ReloadSpeed, set
-- in initVars, and AnimationTrack fires the end event one blend-out early
-- (:425-431). Because bowNockSpeed DERIVES the speed from this duration, the two land on the
-- same millisecond at every skill level -- see its comment for the algebra. The arrangement
-- this replaced agreed only at speed 1.0.
--
-- Faithful to vanilla serverStart (:163-182) apart from the duration. The ejectSpentRounds and
-- `not self.bullets -> forceComplete` guard are what make an MP nock terminate at all when the
-- chosen arrow cannot be found server-side; dropping either would hang the action.
```

- [ ] **Step 4: Wire the un-nock action**

In `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`, add a new `initVars` immediately after `new` (around line 30). `RadArcheryQuiverStow` is already required at line 22.

```lua
-- THE SILENT ONE. ISUnloadBulletsFromFirearm:initVars is exactly
-- `ISReloadWeaponAction.setReloadSpeed(self.character, false)` (:33-35), so without this
-- override the un-nock keeps the Reloading FIREARMS perk's speed while the nock uses the
-- Archery curve. The two share one clip and one pair of timing constants, so they would fall
-- out of step with each other -- and nothing is logged, in either deployment.
--
-- Same duration as the nock: UnloadBow.xml plays Bob_RadReload_Bow reversed off the same
-- ReloadSpeed variable, so this costs no second constant.
function RadArcheryUnnockAction:initVars()
    if RadArchery.setBowNockSpeed(self.character, self.gun) == nil then
        ISReloadWeaponAction.setReloadSpeed(self.character, false)
    end
end
```

Replace the body of `serverStart` with:

```lua
function RadArcheryUnnockAction:serverStart()
    self:initVars()
    local ms = RadArchery.bowNockMs(self.gun:getType(),
                                    self.character:getPerkLevel(Perks.Archery),
                                    self.character:getMoodles():getMoodleLevel(MoodleType.PANIC),
                                    RadArchery.wornQuiver(self.character) ~= nil)
    emulateAnimEvent(self.netAction, RadArchery.UnnockReturnMs, "playReloadSound", nil)
    emulateAnimEvent(self.netAction, ms, "unloadFinished", nil)
end
```

Fix the file header, which is now false. At lines 15-17 it reads *"serverStart below calls
ISReloadWeaponAction.getReloadTime, exactly as vanilla's own ISUnloadBulletsFromFirearm does
(:39-40). Vanilla leaves that dependency to load order; naming it here means a reordering cannot
turn it into a nil-index at world load."* Replace with:

```lua
-- initVars below falls back to ISReloadWeaponAction.setReloadSpeed for anything that is not a
-- bow. Vanilla leaves that cross-file dependency to load order; naming it here means a
-- reordering cannot turn it into a nil-index at world load. serverStart no longer calls
-- getReloadTime -- see its comment for why re-adding it would halve every un-nock.
```

Keep the `require "TimedActions/ISReloadWeaponAction"` line beneath it: the fallback still needs it.

Update `serverStart`'s leading comment's first paragraph to:

```lua
-- Match the server's timers to the clip instead of vanilla's 500 / 2300 ms
-- (ISUnloadBulletsFromFirearm.lua:37-41). 2300 against a 667 ms animation was the widest gap
-- in the mod, and every millisecond of it was a window for the graph to replay the un-nock.
--
-- NEITHER duration goes through getReloadTime any more. bowNockMs returns the real duration,
-- and UnnockReturnMs is a fixed "as good as immediately" stand-in for the single-player
-- behaviour of returning the arrow at m_Time = Start -- it is not a scaled figure, so scaling
-- it would only push it toward the completion it has to beat.
```

- [ ] **Step 5: Retire `BowActionEndMs`**

In `42/media/lua/shared/RadArcheryRegistry.lua`, delete the whole `RadArchery.BowActionEndMs` comment block and its assignment (the block starting "When the server should end a bow reload action").

In the `UnnockReturnMs` comment, replace `It only has to beat BowActionEndMs, because` with `It only has to beat the SHORTEST nock the curve can produce, because`.

- [ ] **Step 6: Run the audit to verify it passes**

Run: `python tools/reload-timing-audit.py`
Expected: PASS — `OK`, with all fifteen negative tests printing `detected`.

- [ ] **Step 7: Confirm nothing else regressed**

Run:
```bash
python tools/bow-reload-audit.py
python tools/arrow-selection-audit.py
python tools/archery-skill-audit.py
luajit tools/bow-reload-test.lua
luajit tools/loaded-arrow-test.lua
```
Expected: all `OK`. `arrow-selection-audit.py` matters here — it owns the nock path's other invariants (`derive()` naming, the `arrowType` parameter, the `complete()` override) and this task edited that file.

- [ ] **Step 8: Commit**

```bash
git add 42/media/lua/shared/RadArcheryRegistry.lua \
        42/media/lua/shared/TimedActions/RadArcheryNockAction.lua \
        42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua \
        tools/reload-timing-audit.py
git commit -m "feat(radarchery): nock speed comes from Archery and draw weight

Both action classes now write ReloadSpeed from RadArchery.bowNockMs and
emulate the server event at that same figure, and BowActionEndMs is gone.

The un-nock override is the one that would have been missed. It had no
initVars, so it inherited ISUnloadBulletsFromFirearm's -- one line of
setReloadSpeed -- and would have kept the Reloading perk's speed while the
nock used the Archery curve, on a clip the two share.

reload-timing-audit's central check inverts with this: it used to require
the constant be USED, and now requires getReloadTime NOT be called, since
bowNockMs already returns the real duration and dividing again halves the
nock.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: The clip

**This task needs a human with Blender.** Steps 1 and 2 are animation work; everything else an agent can do. The `.blend` sources are not in this repo (`docs/dev-setup.md` §6).

**Files:**
- Modify: `42/media/anims_X/Bob/Bob_RadReload_Bow.glb` (re-export)
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (`NockClipMs` 667 → 2033)
- Modify: `42/media/AnimSets/player/actions/LoadBow.xml` (`playReloadSound` placement)
- Modify: `tools/bow-reload-audit.py` (add the speed-band check)
- Modify: `tools/anim-audit.py` (comment correction)

**Interfaces:**
- Consumes: `RadArchery.NockClipMs`, `NockBlendOutMs`, `BowNockMs`, `NockArcheryPerLevel`, `NockPanicPerLevel`, `NockQuiverBonus` from Task 1.
- Produces: nothing new.

- [ ] **Step 1: Re-export `Bob_RadReload_Bow` at 61 frames / 30 fps**

Target 2.0333 s (61 frames at 30 fps = 9760 ticks at 4800 ticks/sec). Requirements, all pre-existing and recorded in `LoadBow.xml`'s header:

- **Starts and ends on the resting bow-hold pose.** The action-anim entry/exit blend is engine-fixed and is *not* governed by `m_BlendTime` / `m_BlendOutTime`, so any snap is a pose discontinuity — it cannot be fixed by blend fields.
- **Must read correctly played backwards.** `UnloadBow.xml` plays this same clip with `m_AnimReverse`.
- **Zero root travel.** It is an action clip; travel would move the character across the ground.
- **`Dummy01` and `Translation_Data` must survive the export.** A second rig in the Blender scene renames them, and the archer then renders enormous and crawls in place.
- **The internal action name must stay `Bob_RadReload_Bow`.** The engine keys clips by internal name, not filename. A name that does not resolve **hangs the player**: `AnimationPlayer.play()` returns null (`:427`), no track means `LiveAnimNode` fires no callbacks (`:519`), `loadFinished` never arrives, and the action waits forever.

Why 61 and not 60: it centres the derived `ReloadSpeed` band geometrically on 1.0, so the clip is authored at the speed the middle of the curve actually plays.

- [ ] **Step 2: Verify the exported length**

Run:
```bash
python -c "
import json,struct,pathlib
d=pathlib.Path('42/media/anims_X/Bob/Bob_RadReload_Bow.glb').read_bytes()
n=struct.unpack('<I',d[12:16])[0]
g=json.loads(d[20:20+n].decode('utf-8'))
for a in g['animations']:
    m=max(v for s in a['samplers'] for v in g['accessors'][s['input']].get('max',[]))
    print(a['name'], '%.4f s' % m, '%.0f ms' % (m*1000))
"
```
Expected: one animation named `Bob_RadReload_Bow`, `2.0333 s`, `2033 ms`.

If the export lands elsewhere — say 2.0000 s — that is fine and requires no redesign. Set `NockClipMs` to the measured figure instead of 2033 in Step 3; every target duration stays exactly as designed, and only the speed multipliers shift.

- [ ] **Step 3: Point the registry at it**

In `42/media/lua/shared/RadArcheryRegistry.lua`:

```lua
RadArchery.NockClipMs = 2033
```

(or the measured value from Step 2).

- [ ] **Step 4: Add the speed-band check**

This check is introduced now rather than in Task 2 because it is an animation-quality guard, and with the old 667 ms clip it would correctly have failed.

In `tools/bow-reload-audit.py`, add the band constants beside `REQUIRED_CONSTANTS`:

```python
# A clip scaled outside this band stops reading as motion -- slow-motion below, fast-forward
# above. The band is wider than the shipped curve needs (0.75..1.35 at NockClipMs 2033) so it
# fails on a real retune rather than on rounding.
SPEED_BAND = (0.5, 1.6)

# The corners of the curve. Panic is included because the slowest corner is a panicking novice
# with the heaviest bow, and that is the one most likely to fall off the bottom.
CURVE_CORNERS = (
    # (archery, panic, quiver)
    (0, 0, False), (0, 4, False), (0, 0, True),
    (10, 0, False), (10, 4, False), (10, 0, True),
)
```

and this check at the end of `audit()`, before `return defects`:

```python
    # ---- F. THE DERIVED SPEED STAYS WATCHABLE ----------------------------
    clip = lua_number(code, "NockClipMs")
    blend = lua_number(code, "NockBlendOutMs")
    per = lua_number(code, "NockArcheryPerLevel")
    panic_per = lua_number(code, "NockPanicPerLevel")
    quiver = lua_number(code, "NockQuiverBonus")
    floor_ = lua_number(code, "NockFactorFloor")
    if None not in (clip, blend, per, panic_per, quiver, floor_) and nock:
        lo, hi = SPEED_BAND
        for bow, base in sorted(nock.items()):
            for archery, panic, has_quiver in CURVE_CORNERS:
                factor = (1 + archery * per) * (1 - panic * panic_per)
                if has_quiver:
                    factor *= quiver
                factor = max(factor, floor_)
                speed = clip / (base / factor + blend)
                if not lo <= speed <= hi:
                    defects.append(
                        "{} at Archery {}, panic {}{} derives ReloadSpeed {:.2f}, outside "
                        "{:.1f}..{:.1f}. The clip is {:.0f} ms and the target {:.0f} ms; "
                        "either re-export Bob_RadReload_Bow nearer the middle of the curve or "
                        "narrow the curve.".format(
                            bow, archery, panic, " with a quiver" if has_quiver else "",
                            speed, lo, hi, clip, base / factor))
```

Add a negative test to `CASES`. The literal must match whatever Step 3 actually wrote — if the
export landed at a different length, use that number here:

```python
    ("clip length left behind after a curve retune",
     lambda p: _sub(p, "RadArchery.NockClipMs = 2033", "RadArchery.NockClipMs = 667")),
```

- [ ] **Step 5: Re-place the sound cue**

`playReloadSound` sits at `m_TimePc 0.3`, which was 200 ms on the old clip and is 610 ms on the new one. In `42/media/AnimSets/player/actions/LoadBow.xml`, set the `m_TimePc` of the `load` event to the fraction at which the arrow actually seats on the string in the new animation.

Leave the `m_Time = Start` cues (`insertAmmoStart` in `LoadBow.xml`; `unload` and `ejectAmmoStart` in `UnloadBow.xml`) alone — they are anchored, not proportional.

Note: no bow script declares an `InsertAmmoSound` family, so these cues currently play nothing. That is a real gap and is deliberately **out of scope** here; fixing the placement now means the sounds land correctly whenever they are added.

- [ ] **Step 6: Correct the `anim-audit.py` comment**

At `tools/anim-audit.py:141`, replace:

```python
# Every PZ clip is 3200 ticks at 4800 ticks/sec -- vanilla and this mod alike. 16
# frames at 24fps, 20 at 30fps. The 2D blends depend on that uniformity:
```

with:

```python
# Every LOCOMOTION clip is 3200 ticks at 4800 ticks/sec -- vanilla and this mod
# alike. 16 frames at 24fps, 20 at 30fps. The 2D blends depend on that uniformity:
#
# THIS IS NOT A GLOBAL RULE, and reading it as one blocks a change it should not.
# Vanilla's ACTION clips are whatever length the action takes: Bob_Reload_Shotgun_Load
# 0.700s, Bob_Reload_Handgun_Load 1.500s, Bob_Reload_Rifle_Load 1.733s,
# Bob_Reload_DBShotgun_Load 2.133s, Bob_Reload_Shotgun 4.000s. This mod's own
# Bob_RadReload_Bow is 2.033s. The check below already derives the exemption
# correctly -- only a clip sharing a blend space with a DIFFERENT clip can be forced
# out of phase by a sync track -- so it is only this comment that overstated it.
```

- [ ] **Step 7: Run everything**

Run:
```bash
python tools/bow-reload-audit.py
python tools/reload-timing-audit.py
python tools/anim-audit.py
python tools/graph-audit.py
luajit tools/bow-reload-test.lua
```
Expected: all `OK`.

`reload-timing-audit.py` is the one that proves the re-export and the constant agree — it derives 2033 from the `.glb` and compares. `anim-audit.py` should report the clip length as a **note**, not a defect (`LoadBow`/`UnloadBow` declare no `m_2DBlends`, so the clip shares no blend space).

- [ ] **Step 8: Commit**

```bash
git add 42/media/anims_X/Bob/Bob_RadReload_Bow.glb \
        42/media/lua/shared/RadArcheryRegistry.lua \
        42/media/AnimSets/player/actions/LoadBow.xml \
        tools/bow-reload-audit.py tools/anim-audit.py
git commit -m "feat(radarchery): a two-second nock animation

Bob_RadReload_Bow re-exported at 61 frames / 30 fps. 61 rather than 60
centres the derived ReloadSpeed band on 1.0, so the clip is authored at
the speed the middle of the curve plays.

Adds the band check that keeps a future retune from scaling the clip into
slow motion, and moves the playReloadSound cue, which was proportional and
so drifted from 200 ms to 610 ms.

Also corrects anim-audit's claim that every PZ clip is 3200 ticks. That is
true of locomotion and false of vanilla's action clips, which run 0.7s to
4.73s -- the code already derived the exemption correctly, only the comment
overstated it, and it would have told a future reader this change was
impossible.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 5: Documentation

**Files:**
- Create: `.claude/rules/reload-speed.md`
- Modify: `CLAUDE.md`
- Modify: `.claude/rules/arrow-nocking.md`, `.claude/rules/animation-clips.md` (cross-links)

- [ ] **Step 1: Write the rule**

Create `.claude/rules/reload-speed.md`. Cover, in this order, each with its `File.java:line`:

1. **`ReloadSpeed` is the lever.** `m_SpeedScale` is a String (`AnimNode.java:79-80`); `getSpeedScale` returns the parsed float if it parses and otherwise reads the string as an anim variable (`:200-202`). Sampled at track start by `AnimLayer.startLiveNodeTracks` (`:913`), not continuously — so it must be written before `setActionAnim`.
2. **Why the table is in milliseconds**, with the cancellation algebra, and the SP/MP divergence it replaced (50 ms early at Reloading 0, 88 ms late at Reloading 10, opposite signs either side of speed 1.0).
3. **Never pass `bowNockMs` through `getReloadTime`.** It divides a second time and halves the nock. This is the natural edit for someone matching vanilla's shape.
4. **`m_BlendTime` is inert visually and load-bearing for timing.** `LoadBow.xml`'s own header says the first half; both are true, and a reader who knows only the first will delete it.
5. **The un-nock needs its own `initVars`.** It inherits one line of vanilla otherwise, silently.
6. **The observer finding** — reload anim variables are not networked (`BaseAction.setAnimVariable:236-250`, `VariableSyncPacket.syncedVariables:24`, `NetTimedActionPacket.processServer:61-86`, `IsoPlayer.checkReloading:3506-3519`), so `ReloadSpeed` needs no registration. Mark it **provisional** until the jar check and MPTest confirm it, and record the one-line mitigation and its mod-wide cost.
7. **Audits:** `bow-reload-audit.py`, `bow-reload-test.lua`, `reload-timing-audit.py`, and that none of them can see multiplayer.

Link `[[arrow-nocking]]`, `[[animation-clips]]`, `[[animation-variable-sync]]`, `[[muscle-strain]]`, `[[archery-skill-aiming]]`.

- [ ] **Step 2: Register it in `CLAUDE.md`**

Add to the audits table, after the `reload-timing-audit.py` row:

```
| `python tools/bow-reload-audit.py` | the nock-speed table -- roster, colour tiers, agreement with the BowStrain ladder, and that the derived clip speed stays watchable |
| `luajit tools/bow-reload-test.lua` | the nock curve and its two corners -- 2.5 s at Archery 0 with a heavy compound, 1.5 s at Archery 10 with a crude bow |
```

Add to the rules table, after `muscle-strain.md`:

```
| `reload-speed.md` | how long a nock takes -- and why the table is in milliseconds rather than multipliers |
```

Update the existing `reload-timing-audit.py` row to describe the inverted contract:

```
| `python tools/reload-timing-audit.py` | server nock/un-nock timers still match the bow clip, and neither re-divides by ReloadSpeed |
```

- [ ] **Step 3: Cross-link**

Add a line to `.claude/rules/arrow-nocking.md` and `.claude/rules/animation-clips.md` pointing at `[[reload-speed]]` for how long the action lasts.

- [ ] **Step 4: Verify the rule files still parse**

Run: `python tools/archery-skill-audit.py && python tools/parity-audit.py`
Expected: `archery-skill-audit.py` `OK`. `parity-audit.py` will now report differences against the twin — expected, since nothing has been ported yet. Confirm the differing files are exactly the ones this plan touched.

- [ ] **Step 5: Commit**

```bash
git add .claude/rules/reload-speed.md .claude/rules/arrow-nocking.md \
        .claude/rules/animation-clips.md CLAUDE.md
git commit -m "docs(radarchery): rule for bow nock speed

Why the table is in milliseconds, the getReloadTime double-divide, why
m_BlendTime is inert visually but load-bearing for timing, and the
provisional finding that reload anim variables reach no observer.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 6: Multiplayer verification

**This task needs a running server and a second player.** No audit can substitute for it — see `CLAUDE.md`'s standing rule that risky bow, model-attachment and animation changes are developed in `RadArcheryMPTest` and only then ported.

**Files:** the sibling `RadArcheryMPTest` tree.

- [ ] **Step 1: Confirm the observer finding against the shipped jar**

The decompile is older than the install and this is a negative claim, so it does not stand on the decompile alone.

Run:
```bash
javap -c -cp projectzomboid.jar zombie.characters.CharacterTimedActions.BaseAction | grep -A5 setAnimVariable
javap -c -cp projectzomboid.jar zombie.network.packets.VariableSyncPacket | grep -B2 -A8 syncedVariables
```
Expected: `setAnimVariable` reaches only `setVariable` with no packet send; `syncedVariables` is initialised empty. If either differs, **stop** — `ReloadSpeed` then needs registering in `RadArchery.SyncedAnimVars`, and `animation-variable-sync.md`'s warning about registering a *vanilla* key applies (`GameServer.setCustomVariables`, `GameServer.java:2866-2872`, rebroadcasts it for every weapon in the game).

- [ ] **Step 2: Port to the twin**

Disable `RadArchery` first — the two mods define the same `Base.*` item IDs and the same Lua globals and must never be enabled together.

Copy the changed files into `RadArcheryMPTest`, then run `python tools/parity-audit.py` from this repo. Expected: clean, or differences confined to the `ALLOW` table (mod identity, the Workshop listing, upload script, local Claude settings).

- [ ] **Step 3: Measure that SP and MP now agree**

With a fresh Archery 0 character and a `CarvedBow`: nock an arrow in single player and time it, then do the same on the server. Expected: both ~2.07 s, within a frame or two of each other.

This is the assertion the whole millisecond-based design exists to buy, and it is the one thing no offline test can prove.

- [ ] **Step 4: Answer the observer question**

With a second player watching the archer nock:
- Does the watcher see a nock animation at all? The finding predicts **no**.
- If they do, is it faster than the archer's own? That would confirm `ReloadSpeed` reaching 1.0 on the observer, and the node would then be re-enterable — the double-play failure `RadArcheryNockAction:animEvent` exists to stop.

Record the answer in `.claude/rules/reload-speed.md`, replacing "provisional" with what was measured.

- [ ] **Step 5: Check whether panic survives the trip**

Panic the archer (a horde at night works) and nock on the server. Expected if moodles are server-authoritative: ~2.6 s instead of ~2.07 s on a `CarvedBow`.

If panic does *not* reach the server's copy, the penalty is silently single-player-only. That is vanilla parity, not a regression — vanilla's `serverStart` reads the same moodle — but it must be **recorded** in the rule file rather than left as an assumption. Whether to drop the term is a separate decision, made with the measurement in hand.

- [ ] **Step 6: Exercise the un-nock and the Gunworks path**

- Un-nock at Archery 0 and 10; confirm the durations match the nock's and that the arrow returns to the quiver, not the main inventory.
- With Gunworks Framework + Guns of Marz installed, nock and confirm the arrow is not instantly un-nocked. Task 3 rewrote `serverStart` on both classes but left both `complete()` overrides alone; this confirms nothing was disturbed.

- [ ] **Step 7: Port back and commit**

```bash
python tools/parity-audit.py
git add -A
git commit -m "test(radarchery): MP-verified nock speed, ported from the twin

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Done when

- Every audit in `tools/` prints `OK` / `PASS` / clean.
- A `CarvedBow` at Archery 0 nocks in ~2.07 s, and the same figure is measured in single player and on a server.
- `RadArchery.BowActionEndMs` appears nowhere in the tree.
- `parity-audit.py` is clean against `RadArcheryMPTest`.
- The observer and panic questions in `.claude/rules/reload-speed.md` are answered from measurement, not prediction.
