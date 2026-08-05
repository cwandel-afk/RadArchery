# Archery Character Skill — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a ten-level **Archery** character skill to RadArchery that trains on bow hits and drives bow accuracy, fully replacing Aiming for bows.

**Architecture:** Three data files declare the skill to the engine (`perks.txt`, `sandbox-options.txt`, `IG_UI.json`). One server-side Lua file interposes on the `OnWeaponHitXp` event to redirect bow XP from Aiming to Archery. One client-side Lua file rewrites three weapon fields each tick so hit chance, crit and max range scale off Archery level instead of Aiming. An offline Python audit tool guards the data files, which fail silently at runtime.

**Tech Stack:** Project Zomboid Build 42 mod. Lua 5.1 (Kahlua). PZ script format (`.txt`) for engine data. Python 3 for the offline audit tool. **No build step and no test framework** — verification is the audit tool plus scripted in-game console probes.

**Approved spec:** `RadArchery/planning/2026-08-05-archery-skill-design.md` (commit `45751e8`).

## Global Constraints

- Branch: `archery-skill`, cut from `main`. **The nocked-arrow work is NOT on this branch** — `RadArcheryNockedArrow.lua`, `tools/nocked-arrow-audit.py` and the `nockedDisplay` registry fields exist only on the unmerged `bow-nocked-arrow-offhand`. Do not reference them. See "Merge follow-up" at the end.
- Never reference, read, or copy anything from the **GaelGunStore** mod. The only sources of truth are the decompiled engine (`OneDrive/Documents/ZomboidModStuff/DecompiledZomboid/zombie`) and shipped vanilla scripts under `D:\SteamLibrary\steamapps\common\ProjectZomboid\media`.
- Item ids stay in `module Base`. The mod id is `RadArchery`.
- Build 42 translations are **JSON** in `media/lua/shared/Translate/EN/`. The legacy `<Category>_EN.txt` format is not loaded.
- `perks.txt`, `sandbox-options.txt` and `IG_UI.json` are read at game **startup only**. `/reloadlua` does not re-read them — a full restart is required to test any change to those three files. `/reloadlua` does reload the two Lua handlers.
- XP curve values, verbatim from Aiming's `AddPerk` call at `PerkFactory.java:108`: `50, 100, 200, 500, 1000, 2000, 3000, 4000, 5000, 6000`. `PerkFactory.AddPerk` multiplies each by 1.5 internally (`:79-88`) — do **not** pre-apply that.
- Perk id and parent id are `Archery` and `Firearm`. The translation key is `IGUI_perks_Archery`. The sandbox option name is exactly `MultiplierConfig.Archery`.
- Debug logging convention: `print("[RadArchery] ...")`. Install/diagnostic lines are unconditional; per-tick logging must be behind a `local DEBUG = false` flag that ships `false`.
- **`//` is not a comment syntax in `perks.txt` or `sandbox-options.txt`.** `ScriptParser.stripComments` (`ScriptParser.java:52-87`) strips `/* ... */` and **nothing else** — there is no `//` handling anywhere in it. A `//` outside a block comment therefore survives into the token stream as literal text and corrupts the parse. It is made worse by the loaders building content with `stringBuilder.append(str)` per line and **never appending a newline** (`CustomPerks.java:84-86`, `CustomSandboxOptions.java:62-64`), so the file is a single line by then and there is not even a line break to contain the damage. Use `/* ... */` only. A `//` *inside* a block comment is safe — it is removed along with the block. This does not apply to `.lua` or `.json` files.
- Commit after every task. Conventional-commit prefixes (`feat(radarchery):`, `docs(radarchery):`, `test(radarchery):`).

## File Structure

| File | Responsibility | Task |
|---|---|---|
| `RadArchery/tools/archery-skill-audit.py` | Offline guard for the data files; the closest thing this repo has to a test harness | 1, 3 |
| `RadArchery/42/media/perks.txt` | Declares the perk to `CustomPerks.java` | 1 |
| `RadArchery/42/media/sandbox-options.txt` | Registers `MultiplierConfig.Archery`, preventing an engine NPE | 1 |
| `RadArchery/42/media/lua/shared/Translate/EN/IG_UI.json` | Skill display name | 1 |
| `RadArchery/42/media/lua/server/RadArcheryXP.lua` | Owns exactly one event: `OnWeaponHitXp` | 2 |
| `RadArchery/42/media/lua/client/RadArcheryAiming.lua` | Owns exactly three weapon fields: hit chance, crit, max range | 3 |
| `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua` | Gains `RadArchery.BowArcheryScaling` — **only if Task 3's probe takes Branch B** | 3 |
| `RadArchery/CLAUDE.md`, `RadArchery/README.md` | Docs | 4 |

`RadArcheryBow.lua` is deliberately **not** modified. It already carries three jobs (ammo binding, damage bonus, arrow recovery); the new handler touches disjoint weapon fields, so both can tick every frame without interfering.

## A note on testing in this repo

There is no pytest, no build, no CI. Red-green cycles are still real, but they come in two forms:

1. **The audit tool is the test harness.** Write the check first, run it, watch it fail, create the data file, watch it pass. This is genuine TDD and runs offline in under a second.
2. **Runtime behaviour is verified by scripted in-game probes.** Each task below gives an exact paste-able snippet and the exact expected output. Never verify by "it felt more accurate" — read numbers out of `console.txt`.

---

### Task 1: Declare the Archery perk

**Files:**
- Create: `RadArchery/tools/archery-skill-audit.py`
- Create: `RadArchery/42/media/perks.txt`
- Create: `RadArchery/42/media/sandbox-options.txt`
- Create: `RadArchery/42/media/lua/shared/Translate/EN/IG_UI.json`

**Interfaces:**
- Consumes: nothing.
- Produces: the Lua global `Perks.Archery` (a `PerkFactory.Perk`), available to Tasks 2 and 3. Also `python RadArchery/tools/archery-skill-audit.py` exiting 0, extended in Task 3.

- [ ] **Step 1: Write the failing audit tool**

Create `RadArchery/tools/archery-skill-audit.py`. Mirror the docstring-heavy style of the existing `tools/anim-audit.py`: explain *why* each check exists with engine line references, collect into a `defects` list, print `OK` or `FAIL`, return 0/1 from `main()`.

```python
#!/usr/bin/env python3
"""Offline audit: the Archery custom-skill data files must be well-formed.

Every failure this catches is SILENT at runtime, which is why it exists:

  * CustomPerks.parse (CustomPerks.java:98-123) warns to the debug log and DROPS a
    malformed perk block. The skill then simply does not exist, and every
    Perks.Archery lookup in Lua returns nil.
  * A missing IGUI_perks_Archery key makes the skills panel render the raw key
    string, because PerkFactory.AddPerk resolves the display name through
    Translator.getText("IGUI_perks_" + translation) (PerkFactory.java:78).
  * A missing MultiplierConfig.Archery sandbox option is worse than silent. AddXP
    dereferences getOptionByName("MultiplierConfig." + perk) with NO null check
    (IsoGameCharacter.java:18212). That branch is reached whenever a game has
    MultiplierConfig.GlobalToggle set to false, so every Archery XP award would
    throw NPE. Perk.toString() returns the perk id (PerkFactory.java:322-325), so
    the required option name is exactly "MultiplierConfig.Archery".

Usage:  python RadArchery/tools/archery-skill-audit.py
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

PERKS_FILE = MEDIA / "perks.txt"
SANDBOX_FILE = MEDIA / "sandbox-options.txt"
IGUI_FILE = MEDIA / "lua" / "shared" / "Translate" / "EN" / "IG_UI.json"

# Verbatim from Aiming's AddPerk call, PerkFactory.java:108. PerkFactory.AddPerk
# multiplies each by 1.5 internally (:79-88) -- these are the pre-multiplier values.
EXPECTED_XP = [50, 100, 200, 500, 1000, 2000, 3000, 4000, 5000, 6000]


def strip_comments(text):
    """PZ's ScriptParser.stripComments equivalent: /* */ and // forms."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def check_no_line_comments(path, defects):
    """A '//' comment destroys these files, so reject them outright.

    CustomPerks.readFile / CustomSandboxOptions.readFile build the content with
    stringBuilder.append(str) per line and NEVER append a newline
    (CustomPerks.java:84-86, CustomSandboxOptions.java:62-64). The file is therefore
    one single line by the time ScriptParser.stripComments sees it, so one '//'
    swallows the entire remainder of the file -- including the block it precedes.
    Use block comments instead.
    """
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        if "//" in line:
            defects.append("{}:{} uses a '//' comment. The engine concatenates this file "
                           "without newlines, so everything after it is swallowed and the "
                           "whole file is lost. Use /* ... */ instead.".format(path.name, number))


def block_body(text, header):
    """Body of the `{...}` following `header`, or None if absent."""
    match = re.search(re.escape(header) + r"\s*\{(.*?)\}", text, flags=re.S)
    return match.group(1) if match else None


def block_values(body):
    """Comma-separated `key = value` pairs into a lowercased-key dict."""
    values = {}
    for chunk in body.split(","):
        if "=" in chunk:
            key, _, value = chunk.partition("=")
            values[key.strip().lower()] = value.strip()
    return values


def check_perks(defects):
    if not PERKS_FILE.exists():
        defects.append("MISSING {} -- the engine entry point for the whole skill; "
                       "without it Perks.Archery is nil.".format(PERKS_FILE))
        return
    check_no_line_comments(PERKS_FILE, defects)
    text = strip_comments(PERKS_FILE.read_text(encoding="utf-8"))

    if not re.search(r"\bVERSION\s*=\s*1\b", text):
        defects.append("perks.txt lacks 'VERSION = 1'. CustomPerks.parse "
                       "(CustomPerks.java:107) throws on any other value and the "
                       "whole file is dropped.")

    body = block_body(text, "perk Archery")
    if body is None:
        defects.append("perks.txt has no 'perk Archery { ... }' block.")
        return

    values = block_values(body)
    if values.get("parent") != "Firearm":
        defects.append("perk Archery parent is {!r}, expected 'Firearm'. The parent is "
                       "what groups it beside Aiming and Reloading in the skills panel "
                       "(ISCharacterInfo.lua:265-283).".format(values.get("parent")))
    if values.get("translation") != "Archery":
        defects.append("perk Archery translation is {!r}, expected 'Archery' to match "
                       "the IGUI_perks_Archery key.".format(values.get("translation")))

    for index, expected in enumerate(EXPECTED_XP, start=1):
        key = "xp{}".format(index)
        raw = values.get(key)
        if raw is None:
            defects.append("perk Archery is missing {}. CustomPerks.parsePerk "
                           "(CustomPerks.java:151-159) leaves an absent level at 0, "
                           "which makes that level instantly complete.".format(key))
        elif raw != str(expected):
            defects.append("perk Archery {} is {!r}, expected {!r} to match every other "
                           "skill's curve.".format(key, raw, str(expected)))


def check_sandbox(defects):
    if not SANDBOX_FILE.exists():
        defects.append("MISSING {} -- without MultiplierConfig.Archery, any Archery XP "
                       "award NPEs at IsoGameCharacter.java:18212 on a game with the "
                       "global XP multiplier toggle off.".format(SANDBOX_FILE))
        return
    check_no_line_comments(SANDBOX_FILE, defects)
    text = strip_comments(SANDBOX_FILE.read_text(encoding="utf-8"))

    if not re.search(r"\bVERSION\s*=\s*1\b", text):
        defects.append("sandbox-options.txt lacks 'VERSION = 1'; the file is dropped "
                       "(CustomSandboxOptions.java:85-100).")

    body = block_body(text, "option MultiplierConfig.Archery")
    if body is None:
        defects.append("sandbox-options.txt has no 'option MultiplierConfig.Archery' "
                       "block. SandboxOptions.newCustomOption (SandboxOptions.java:1115) "
                       "uses the block id verbatim as the option name, so this string "
                       "must match exactly.")
        return

    values = block_values(body)
    if values.get("type") != "double":
        defects.append("MultiplierConfig.Archery type is {!r}, expected 'double' to "
                       "match the vanilla per-skill multipliers "
                       "(SandboxOptions.java:1787).".format(values.get("type")))
    for key in ("min", "max", "default"):
        if key not in values:
            defects.append("MultiplierConfig.Archery is missing '{}'. "
                           "CustomDoubleSandboxOption.parse returns None unless min, max "
                           "and default are all present, and the option is then "
                           "dropped.".format(key))


def check_translation(defects):
    if not IGUI_FILE.exists():
        defects.append("MISSING {} -- the skills panel would show the raw string "
                       "'IGUI_perks_Archery'.".format(IGUI_FILE))
        return
    try:
        data = json.loads(IGUI_FILE.read_text(encoding="utf-8"))
    except ValueError as error:
        defects.append("{} is not valid JSON: {}".format(IGUI_FILE, error))
        return

    if "IGUI_perks_Archery" not in data:
        defects.append("{} has no 'IGUI_perks_Archery' key.".format(IGUI_FILE))
    if not any(key.startswith("HEADER_IG_UI_EN_") for key in data):
        defects.append("{} has no 'HEADER_IG_UI_EN_<modid>' marker key; B42 merges "
                       "translation categories across mods and expects one.".format(IGUI_FILE))


def main():
    defects = []
    check_perks(defects)
    check_sandbox(defects)
    check_translation(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

- [ ] **Step 2: Run the audit to verify it fails**

```bash
python RadArchery/tools/archery-skill-audit.py
```

Expected: exit 1, and three `MISSING ...` lines — one each for `perks.txt`, `sandbox-options.txt` and `IG_UI.json` — followed by `FAIL 3 defect(s)`.

- [ ] **Step 3: Create `RadArchery/42/media/perks.txt`**

```
VERSION = 1,

/* The Archery character skill. Read at mod load by CustomPerks.init
   (CustomPerks.java:25-42), which looks for <mod>/<version>/media/perks.txt --
   this file's location is fixed by the engine and cannot move.

   parent = Firearm places it beside Aiming and Reloading: ISCharacterInfo.loadPerk
   (client/XpSystem/ISUI/ISCharacterInfo.lua:265-283) buckets perks by getParent().

   The xp values are verbatim from Aiming's AddPerk call (PerkFactory.java:108).
   AddPerk multiplies each by 1.5 internally (:79-88), so do NOT pre-apply that. */

perk Archery
{
    parent      = Firearm,
    translation = Archery,
    passive     = false,

    xp1  = 50,
    xp2  = 100,
    xp3  = 200,
    xp4  = 500,
    xp5  = 1000,
    xp6  = 2000,
    xp7  = 3000,
    xp8  = 4000,
    xp9  = 5000,
    xp10 = 6000,
}
```

- [ ] **Step 4: Create `RadArchery/42/media/sandbox-options.txt`**

```
VERSION = 1,

/* NOT optional -- this prevents a hard crash.

   IsoGameCharacter.XP.AddXP does this on every XP award, with no null check:

       SandboxOptions.instance.getOptionByName("MultiplierConfig." + perk.getType())
                              .asConfigOption().getValueAsString()      // :18212

   Perk.toString() returns the perk id (PerkFactory.java:322-325), so for our skill
   the lookup key is "MultiplierConfig.Archery" -- which is absent from the hard-coded
   MultiplierConfig.* options in SandboxOptions.java:1784+. The branch is only reached
   when MultiplierConfig.GlobalToggle is false (it defaults true, :1786), but in that
   configuration every Archery XP award would NPE.

   SandboxOptions.newCustomOption (:1115-1122) uses the block id verbatim as the option
   name, so declaring it here closes the hole -- and gives players the same per-skill XP
   slider every vanilla skill has. Shape copied from MultiplierConfig.Fitness (:1787). */

option MultiplierConfig.Archery
{
    type    = double,
    min     = 0,
    max     = 1000,
    default = 1,
}
```

- [ ] **Step 5: Create `RadArchery/42/media/lua/shared/Translate/EN/IG_UI.json`**

This is a new file — the mod currently ships only `ItemName.json` and `Tooltip.json`. The file is named `IG_UI` but keys keep the `IGUI_` prefix that `getText`/`Translator.getText` looks up.

```json
{
    "HEADER_IG_UI_EN_RadArchery": "RadArchery",
    "IGUI_perks_Archery": "Archery"
}
```

- [ ] **Step 6: Run the audit to verify it passes**

```bash
python RadArchery/tools/archery-skill-audit.py
```

Expected: `OK`, exit 0.

- [ ] **Step 7: Verify in-game**

Restart Project Zomboid completely — `/reloadlua` will not pick up any of these three files. Load a save, press the Toggle Skill Panel key.

Expected: an **Archery** row under the **Firearm** header, beside Aiming and Reloading, with ten level pips at level 0.

If the row reads `IGUI_perks_Archery` instead of `Archery`, the translation file is not being loaded — check its exact path and that the game was fully restarted. If there is no row at all, `perks.txt` was dropped; check `console.txt` for a `failed to parse custom perk` warning.

Then paste into the in-game Lua console:

```lua
print("[probe] Archery=" .. tostring(Perks.Archery)
   .. " level=" .. tostring(getPlayer():getPerkLevel(Perks.Archery))
   .. " xpForL1=" .. tostring(PerkFactory.getPerk(Perks.Archery):getTotalXpForLevel(1)))
```

Expected in `console.txt`: `[probe] Archery=Archery level=0 xpForL1=75.0`

`75` is `50 × 1.5` — that number confirms `AddPerk` applied its internal multiplier to our values, i.e. the curve matches every other skill. If it prints `0`, the `xp1` line was dropped.

- [ ] **Step 8: Commit**

```bash
git add RadArchery/tools/archery-skill-audit.py RadArchery/42/media/perks.txt RadArchery/42/media/sandbox-options.txt RadArchery/42/media/lua/shared/Translate/EN/IG_UI.json
git commit -m "feat(radarchery): declare the Archery character skill

Ten-level custom perk under the Firearm category, XP curve copied verbatim
from Aiming (PerkFactory.java:108). Ships MultiplierConfig.Archery because
AddXP dereferences that sandbox option with no null check
(IsoGameCharacter.java:18212) whenever the global XP toggle is off.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: Redirect bow hit XP from Aiming to Archery

**Files:**
- Create: `RadArchery/42/media/lua/server/RadArcheryXP.lua`

**Interfaces:**
- Consumes: `Perks.Archery` (Task 1); `RadArchery.Bows` (existing, `lua/shared/RadArcheryRegistry.lua:25-29`) — a set keyed by bow `getType()` string.
- Produces: `RadArchery._xpWrapper` — the currently-registered `OnWeaponHitXp` listener, stored so a `/reloadlua` can remove its own previous copy. Nothing else consumes it.

- [ ] **Step 1: Create `RadArchery/42/media/lua/server/RadArcheryXP.lua`**

Placed in `lua/server/` to mirror vanilla's own `server/XpSystem/XpUpdate.lua`, which is where the handler being replaced lives. In single-player the client runs server-side Lua too.

```lua
-- Redirects the XP a bow hit would award to Aiming into the Archery skill instead.
--
-- Vanilla awards ranged XP from LUA, not Java: IsoGameCharacter.XP.AddXP(HandWeapon, int)
-- is @Deprecated and empty (IsoGameCharacter.java:18309-18310). The live path is
-- CombatManager.java:1110 firing "OnWeaponHitXp", listened to by xpUpdate.onWeaponHitXp
-- (vanilla media/lua/server/XpSystem/XpUpdate.lua:48). Its ranged branch (:78-84) keys off
-- weapon:isRanged(), which is TRUE for every bow, so bows train Aiming today.
--
-- Because it is Lua, it can be interposed on: we remove vanilla's listener and register a
-- wrapper. Bows take the Archery path; everything else is delegated to the original
-- function untouched, which keeps the "favourite weapon" modData bookkeeping and the
-- Fitness/Strength awards working for guns and melee.
--
-- WHY NOT simply subtract the Aiming XP back afterwards: vanilla's award can cross a level
-- threshold, which fires LevelPerk and the level-up sound (IsoGameCharacter.java:18239-18250);
-- a compensating negative award then takes the level straight back, so the player would get a
-- phantom Aiming level-up on every bow hit near a threshold. It would also need a special case
-- at Aiming 10, where the newXP > maxXP clamp (:18224-18227) means vanilla awarded nothing but
-- the subtraction would still bite.
--
-- KNOWN LIMITATION: if another mod performs the same Remove+wrap on OnWeaponHitXp, both
-- wrappers delegate to vanilla and non-bow weapons receive DOUBLED XP. The Lua event API
-- cannot enumerate registered listeners, so this is undetectable in code. The install line
-- printed below is what makes it diagnosable from console.txt.

require "RadArcheryRegistry"

local function isBow(weapon)
    return weapon ~= nil and weapon.getType ~= nil and RadArchery.Bows[weapon:getType()] ~= nil
end

-- Same shape as vanilla's Aiming award (XpUpdate.lua:79-83), pointed at Archery.
local function awardArchery(owner, hitCount)
    local xp = hitCount
    if owner:getPerkLevel(Perks.Archery) < 5 then
        xp = xp * 2.7
    end
    addXp(owner, Perks.Archery, xp)
end

local function install()
    if Perks.Archery == nil then
        print("[RadArchery] XP hook NOT installed: Perks.Archery is nil, so 42/media/perks.txt "
            .. "failed to parse. Bows keep training Aiming.")
        return
    end

    -- Idempotent under /reloadlua. Every re-run removes OUR previous wrapper (if any) and
    -- re-removes vanilla's listener, then registers exactly one fresh wrapper.
    --
    -- A plain boolean "already installed" guard would be WRONG here: /reloadlua re-runs
    -- vanilla's XpUpdate.lua too, which re-adds xpUpdate.onWeaponHitXp. A guard that made us
    -- skip would leave vanilla registered alongside our wrapper -- bows would train Aiming
    -- again and guns would get doubled XP. Removing by stored reference has neither problem;
    -- Remove on a listener that is not registered is a no-op.
    if RadArchery._xpWrapper then
        Events.OnWeaponHitXp.Remove(RadArchery._xpWrapper)
        RadArchery._xpWrapper = nil
    end

    local vanilla = xpUpdate and xpUpdate.onWeaponHitXp

    if vanilla then
        Events.OnWeaponHitXp.Remove(vanilla)
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if not isBow(weapon) then
                return vanilla(owner, weapon, hitObject, damage, hitCount)
            end
            awardArchery(owner, hitCount)
        end
        print("[RadArchery] XP hook installed: bow hits award Archery, Aiming untouched.")
    else
        RadArchery._xpWrapper = function(owner, weapon, hitObject, damage, hitCount)
            if isBow(weapon) then
                awardArchery(owner, hitCount)
            end
        end
        print("[RadArchery] XP hook DEGRADED: xpUpdate.onWeaponHitXp was not found, so "
            .. "vanilla's Aiming award could not be removed. Bows now train BOTH Archery "
            .. "and Aiming. A game patch probably renamed that function.")
    end

    Events.OnWeaponHitXp.Add(RadArchery._xpWrapper)
end

install()
```

- [ ] **Step 2: Verify the redirect in-game**

`/reloadlua` is enough for this file. First confirm the install line: search `console.txt` for `[RadArchery] XP hook`.

Expected: exactly one occurrence of `XP hook installed: bow hits award Archery, Aiming untouched.` If it says `DEGRADED` or `NOT installed`, stop and fix — do not proceed.

Then, with a bow equipped and arrows in inventory, paste this before shooting:

```lua
RadArcheryProbe = function()
    print("[probe] archery=" .. tostring(getPlayer():getXp():getXP(Perks.Archery))
       .. " aiming=" .. tostring(getPlayer():getXp():getXP(Perks.Aiming)))
end
RadArcheryProbe()
```

Note both numbers. Shoot a zombie with the bow, land the hit, then run `RadArcheryProbe()` again.

Expected: `archery` has **increased**; `aiming` is **unchanged**.

- [ ] **Step 3: Verify firearms are unaffected**

This is the regression that matters — the delegation path. Equip any RadGunMod firearm (or a vanilla one), run `RadArcheryProbe()`, shoot a zombie, run it again.

Expected: `aiming` has **increased**; `archery` is **unchanged**.

Then verify melee still works, since melee also flows through the delegated function:

```lua
print("[probe] axe=" .. tostring(getPlayer():getXp():getXP(Perks.Axe)))
```

Equip an axe, hit a zombie, re-run. Expected: `axe` has increased.

- [ ] **Step 4: Verify `/reloadlua` idempotency**

Run `/reloadlua` three times, then repeat Step 3's firearm check.

Expected: `aiming` increases by the *same* amount per shot as it did before the reloads. If it increases by 2× or 3×, the wrapper is registered more than once — the `RadArchery._xpWrapper` removal is not working.

Also confirm `console.txt` shows one additional `XP hook installed` line per `/reloadlua` and never a `DEGRADED` line.

- [ ] **Step 5: Commit**

```bash
git add RadArchery/42/media/lua/server/RadArcheryXP.lua
git commit -m "feat(radarchery): bow hits train Archery instead of Aiming

Interposes on OnWeaponHitXp, delegating every non-bow weapon to vanilla's
xpUpdate.onWeaponHitXp untouched. Removal is by stored reference rather than
a boolean guard, because /reloadlua re-runs vanilla's XpUpdate.lua and would
otherwise leave its listener registered alongside ours.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: Scale bow accuracy off Archery level

**Files:**
- Create: `RadArchery/42/media/lua/client/RadArcheryAiming.lua`
- Modify (Branch B only): `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua` — append after the `RadArchery.Bows` table
- Modify (Branch B only): `RadArchery/tools/archery-skill-audit.py` — add `check_scaling`

**Interfaces:**
- Consumes: `Perks.Archery` (Task 1); `RadArchery.Bows` (existing).
- Produces: nothing other tasks consume.

- [ ] **Step 1: Probe whether script-item fields are readable from Lua — this decides Branch A or B**

`scripting/objects/Item.java` declares `hitChance`, `criticalChance`, `aimingPerkCritModifier`, `aimingPerkRangeModifier` and `aimingPerkHitChanceModifier` as **bare public fields** (`:214-218`) with no getters — unlike `getMinDamage()`/`getMaxDamage()`, which `RadArcheryBow.lua` already reads off `getScriptItem()`. Whether PZ's Kahlua exposes public Java fields for reading cannot be settled from the engine source, so measure it.

Equip the **HoytCarbonRX7** and paste into the in-game Lua console:

```lua
local s = getPlayer():getPrimaryHandItem():getScriptItem()
print("[probe] hitChance=" .. tostring(s.hitChance)
   .. " criticalChance=" .. tostring(s.criticalChance)
   .. " aimHit=" .. tostring(s.aimingPerkHitChanceModifier)
   .. " aimCrit=" .. tostring(s.aimingPerkCritModifier)
   .. " aimRange=" .. tostring(s.aimingPerkRangeModifier)
   .. " maxRange=" .. tostring(s:getMaxRange()))
```

- If it prints `[probe] hitChance=55 criticalChance=40 aimHit=5.0 aimCrit=8 aimRange=1.0 maxRange=26.0` → **take Branch A** (Step 2A). Field reads work; no duplicated numbers and no extra audit code.
- If any of the five field values prints `nil`, or the snippet throws in `console.txt` → **take Branch B** (Step 2B). Only `maxRange` is guaranteed, because `getMaxRange()` is a real getter (`Item.java:790`).

Record which branch was taken in the commit message.

- [ ] **Step 2A: BRANCH A — create `RadArcheryAiming.lua` reading bases from the script item**

Use this only if the probe printed real numbers for all five fields. Skip Step 2B and Step 3B entirely.

```lua
-- Archery replaces Aiming as the skill that drives bow accuracy.
--
-- Only three Aiming effects route through per-weapon fields, so only these three can be
-- moved from one skill to the other:
--
--   hit chance   CombatManager.java:2652  hitChance += getAimingPerkHitChanceModifier() * perkLevel(Aiming)
--   crit chance  IsoPlayer.java:3854      var14    += getAimingPerkCritModifier()      * perkLevel(Aiming)
--   max range    HandWeapon.java:966      maxRange  + getAimingPerkRangeModifier()     * (perkLevel(Aiming) / 2)
--
-- We zero those three weapon fields (so the Aiming level contributes nothing) and fold an
-- Archery-scaled bonus into the weapon's base HitChance / CriticalChance / MaxRange instead,
-- reusing the bow's OWN AimingPerk* values as the per-level rate so the power curve is
-- unchanged and only the driving skill differs.
--
-- AimingPerkMinAngleModifier is zeroed too, but it is NOT a lever: it is applied only at
-- IsoGameCharacter.java:8643-8644, which feeds the LineDrawer calls that draw the aim
-- outline. Real target selection uses the raw getMinAngle() (CombatManager.java:1407, :1585;
-- IsoLivingCharacter.java:107). Zeroing it just stops the drawn cone widening with a skill
-- that no longer applies to bows. MinAngle itself is deliberately left at its script value --
-- changing it would be a real targeting buff that vanilla never grants.
--
-- NOT removable, and knowingly left reading Aiming: recoil variance
-- (IsoGameCharacter.java:1246), recoil delay (HandWeapon.java:1576), aim sway (:11792),
-- effective sight range (HandWeapon.java:1887, :1902), the wind penalty
-- (CombatManager.java:2592) and the (aiming + nimble) / 40 hit-chance penalty scale
-- (CombatManager.java:2536). All read the perk off the CHARACTER, with no weapon field in
-- between. A rifle-trained character therefore still holds a bow marginally steadier.
--
-- HIT CHANCE CAPS AT 95. CombatManager.java:2651 reads min(weapon.getHitChance(), 95)
-- (MAXIMUM_START_TO_HIT_CHANCE, combat/CombatConfigKey.java:28) BEFORE adding the perk
-- modifier, so a bonus folded into the base saturates where vanilla's post-clamp modifier
-- would not. Only the Hoyt is affected: it reaches the cap at Archery 8 and its hit chance
-- stops improving there, while crit and range keep climbing. Accepted; see the design spec.
--
-- Separate file from RadArcheryBow.lua on purpose: that handler already carries three jobs
-- and touches damage and ammo, which are disjoint from the three fields written here, so
-- both can tick every frame without interfering.

require "RadArcheryRegistry"

-- Debug: set true to log the computed values every tick; false for release.
local DEBUG = false

local function isBow(weapon)
    return weapon ~= nil and weapon.getType ~= nil and RadArchery.Bows[weapon:getType()] ~= nil
end

-- Reset-then-apply on every tick: recompute from the script base each time rather than
-- accumulating, so unequipping, de-levelling or a debug level change always restores cleanly.
local function scaleBow(weapon, character)
    if not isBow(weapon) or Perks.Archery == nil then return end

    local script = weapon:getScriptItem()
    if script == nil then return end

    local level = character:getPerkLevel(Perks.Archery)

    -- setHitChance takes an int (HandWeapon.java:1547), hence the floor.
    weapon:setHitChance(math.floor(script.hitChance + script.aimingPerkHitChanceModifier * level))
    weapon:setCriticalChance(script.criticalChance + script.aimingPerkCritModifier * level)
    weapon:setMaxRange(script:getMaxRange() + script.aimingPerkRangeModifier * (level / 2))

    weapon:setAimingPerkHitChanceModifier(0)
    weapon:setAimingPerkCritModifier(0)
    weapon:setAimingPerkRangeModifier(0)
    weapon:setAimingPerkMinAngleModifier(0)

    if DEBUG then
        print("[RadArchery] archery=" .. tostring(level)
            .. " hitChance=" .. tostring(weapon:getHitChance())
            .. " crit=" .. tostring(weapon:getCriticalChance())
            .. " maxRange=" .. tostring(weapon:getMaxRange()))
    end
end

local function onEquip(player, item)
    scaleBow(item, player)
end

local function onPlayerUpdate(player)
    if player ~= getPlayer() then return end
    scaleBow(player:getPrimaryHandItem(), player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
```

- [ ] **Step 2B: BRANCH B — add the scaling registry, then create `RadArcheryAiming.lua`**

Use this only if the probe showed field reads returning `nil` or throwing.

First append to `RadArchery/42/media/lua/shared/RadArcheryRegistry.lua`, after the `RadArchery.Bows` table:

```lua
-- Archery-skill accuracy scaling, one row per bow.
--
-- These numbers are DUPLICATED from each bow's own script fields, because
-- scripting/objects/Item.java declares hitChance, criticalChance and the aimingPerk*
-- fields as bare public fields (:214-218) with no getters, and PZ's Kahlua does not
-- expose them for reading -- unlike getMinDamage()/getMaxDamage(), which
-- RadArcheryBow.lua reads straight off getScriptItem().
--
--   hitChance / crit / maxRange -> the bow's HitChance / CriticalChance / MaxRange
--   *PerLevel                   -> the bow's AimingPerk{HitChance,Crit,Range}Modifier
--
-- Drift here is silent. ALWAYS run `python tools/archery-skill-audit.py` after editing
-- either this table or a bow script. ADD EVERY NEW BOW.
RadArchery.BowArcheryScaling = {
    MakeshiftBow   = { hitChance = 30, hitChancePerLevel = 4, crit = 20, critPerLevel = 6, maxRange = 16.0, rangePerLevel = 1 },
    DiamondEdge320 = { hitChance = 45, hitChancePerLevel = 5, crit = 35, critPerLevel = 8, maxRange = 20.0, rangePerLevel = 1 },
    HoytCarbonRX7  = { hitChance = 55, hitChancePerLevel = 5, crit = 40, critPerLevel = 8, maxRange = 26.0, rangePerLevel = 1 },
}
```

Then create `RadArchery/42/media/lua/client/RadArcheryAiming.lua`. It is identical to Branch A's file **except** for the header note and the body of `scaleBow`; reproduce the whole file:

```lua
-- Archery replaces Aiming as the skill that drives bow accuracy.
--
-- Only three Aiming effects route through per-weapon fields, so only these three can be
-- moved from one skill to the other:
--
--   hit chance   CombatManager.java:2652  hitChance += getAimingPerkHitChanceModifier() * perkLevel(Aiming)
--   crit chance  IsoPlayer.java:3854      var14    += getAimingPerkCritModifier()      * perkLevel(Aiming)
--   max range    HandWeapon.java:966      maxRange  + getAimingPerkRangeModifier()     * (perkLevel(Aiming) / 2)
--
-- We zero those three weapon fields (so the Aiming level contributes nothing) and fold an
-- Archery-scaled bonus into the weapon's base HitChance / CriticalChance / MaxRange instead.
-- The base values and per-level rates come from RadArchery.BowArcheryScaling rather than the
-- script item, because Item.java exposes those fields with no getters -- see the registry
-- comment. They mirror each bow's own script values, so the power curve is unchanged and
-- only the driving skill differs.
--
-- AimingPerkMinAngleModifier is zeroed too, but it is NOT a lever: it is applied only at
-- IsoGameCharacter.java:8643-8644, which feeds the LineDrawer calls that draw the aim
-- outline. Real target selection uses the raw getMinAngle() (CombatManager.java:1407, :1585;
-- IsoLivingCharacter.java:107). Zeroing it just stops the drawn cone widening with a skill
-- that no longer applies to bows. MinAngle itself is deliberately left at its script value --
-- changing it would be a real targeting buff that vanilla never grants.
--
-- NOT removable, and knowingly left reading Aiming: recoil variance
-- (IsoGameCharacter.java:1246), recoil delay (HandWeapon.java:1576), aim sway (:11792),
-- effective sight range (HandWeapon.java:1887, :1902), the wind penalty
-- (CombatManager.java:2592) and the (aiming + nimble) / 40 hit-chance penalty scale
-- (CombatManager.java:2536). All read the perk off the CHARACTER, with no weapon field in
-- between. A rifle-trained character therefore still holds a bow marginally steadier.
--
-- HIT CHANCE CAPS AT 95. CombatManager.java:2651 reads min(weapon.getHitChance(), 95)
-- (MAXIMUM_START_TO_HIT_CHANCE, combat/CombatConfigKey.java:28) BEFORE adding the perk
-- modifier, so a bonus folded into the base saturates where vanilla's post-clamp modifier
-- would not. Only the Hoyt is affected: it reaches the cap at Archery 8 and its hit chance
-- stops improving there, while crit and range keep climbing. Accepted; see the design spec.
--
-- Separate file from RadArcheryBow.lua on purpose: that handler already carries three jobs
-- and touches damage and ammo, which are disjoint from the three fields written here, so
-- both can tick every frame without interfering.

require "RadArcheryRegistry"

-- Debug: set true to log the computed values every tick; false for release.
local DEBUG = false

-- Reset-then-apply on every tick: recompute from the registry base each time rather than
-- accumulating, so unequipping, de-levelling or a debug level change always restores cleanly.
local function scaleBow(weapon, character)
    if weapon == nil or weapon.getType == nil or Perks.Archery == nil then return end

    local scaling = RadArchery.BowArcheryScaling[weapon:getType()]
    if scaling == nil then return end

    local level = character:getPerkLevel(Perks.Archery)

    -- setHitChance takes an int (HandWeapon.java:1547), hence the floor.
    weapon:setHitChance(math.floor(scaling.hitChance + scaling.hitChancePerLevel * level))
    weapon:setCriticalChance(scaling.crit + scaling.critPerLevel * level)
    weapon:setMaxRange(scaling.maxRange + scaling.rangePerLevel * (level / 2))

    weapon:setAimingPerkHitChanceModifier(0)
    weapon:setAimingPerkCritModifier(0)
    weapon:setAimingPerkRangeModifier(0)
    weapon:setAimingPerkMinAngleModifier(0)

    if DEBUG then
        print("[RadArchery] archery=" .. tostring(level)
            .. " hitChance=" .. tostring(weapon:getHitChance())
            .. " crit=" .. tostring(weapon:getCriticalChance())
            .. " maxRange=" .. tostring(weapon:getMaxRange()))
    end
end

local function onEquip(player, item)
    scaleBow(item, player)
end

local function onPlayerUpdate(player)
    if player ~= getPlayer() then return end
    scaleBow(player:getPrimaryHandItem(), player)
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
```

Note this branch keys off `RadArchery.BowArcheryScaling` rather than `RadArchery.Bows`, so a bow with no scaling row simply gets base stats instead of erroring every frame. The audit tool added in Step 3B is what turns that silent gap into a loud failure.

- [ ] **Step 3B: BRANCH B ONLY — extend the audit tool to catch registry drift**

Skip entirely on Branch A. Add to `RadArchery/tools/archery-skill-audit.py`:

```python
BOWS_DIR = MEDIA / "scripts" / "bows"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"

# Registry key -> the bow script field it must mirror.
SCALING_FIELDS = {
    "hitChance": "HitChance",
    "hitChancePerLevel": "AimingPerkHitChanceModifier",
    "crit": "CriticalChance",
    "critPerLevel": "AimingPerkCritModifier",
    "maxRange": "MaxRange",
    "rangePerLevel": "AimingPerkRangeModifier",
}


def lua_table_rows(text, table_name):
    """{ Key = { a = 1, b = 2 }, ... } -> {"Key": {"a": "1", "b": "2"}}."""
    match = re.search(re.escape(table_name) + r"\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if match is None:
        return None
    rows = {}
    for name, body in re.findall(r"(\w+)\s*=\s*\{([^}]*)\}", match.group(1)):
        rows[name] = dict(re.findall(r"(\w+)\s*=\s*([-\d.]+)", body))
    return rows


def script_fields(path):
    text = strip_comments(path.read_text(encoding="utf-8"))
    return dict(re.findall(r"^\s*(\w+)\s*=\s*([-\d.]+)\s*,", text, flags=re.M))


def check_scaling(defects):
    if not REGISTRY_FILE.exists():
        defects.append("MISSING {}".format(REGISTRY_FILE))
        return
    text = REGISTRY_FILE.read_text(encoding="utf-8")

    scaling = lua_table_rows(text, "RadArchery.BowArcheryScaling")
    if scaling is None:
        defects.append("RadArcheryRegistry.lua has no RadArchery.BowArcheryScaling table.")
        return

    # RadArchery.Bows rows are `Name = true`, not sub-tables, so read the names directly.
    match = re.search(r"RadArchery\.Bows\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    bow_names = set(re.findall(r"(\w+)\s*=\s*true", match.group(1))) if match else set()

    for name in sorted(bow_names - set(scaling)):
        defects.append("Bow {!r} is in RadArchery.Bows but has no BowArcheryScaling row, so "
                       "it silently gets no Archery benefit at all.".format(name))
    for name in sorted(set(scaling) - bow_names):
        defects.append("BowArcheryScaling has a row for {!r}, which is not in "
                       "RadArchery.Bows.".format(name))

    for name in sorted(set(scaling) & bow_names):
        script_path = BOWS_DIR / "{}.txt".format(name)
        if not script_path.exists():
            defects.append("No bow script at {}".format(script_path))
            continue
        fields = script_fields(script_path)
        for registry_key, script_key in SCALING_FIELDS.items():
            registry_value = scaling[name].get(registry_key)
            script_value = fields.get(script_key)
            if registry_value is None:
                defects.append("{} scaling row is missing {!r}.".format(name, registry_key))
            elif script_value is None:
                defects.append("{}.txt has no {} field.".format(name, script_key))
            elif float(registry_value) != float(script_value):
                defects.append("{} DRIFT: registry {}={} but {}.txt {}={}. The Archery curve "
                               "no longer matches the bow's own script."
                               .format(name, registry_key, registry_value,
                                       name, script_key, script_value))
```

Call it from `main()` alongside the other checks:

```python
    check_translation(defects)
    check_scaling(defects)
```

Verify it works by deliberately breaking the registry: change `HoytCarbonRX7`'s `hitChance` to `56`, run the tool, confirm it prints a `HoytCarbonRX7 DRIFT: registry hitChance=56 but HoytCarbonRX7.txt HitChance=55` line and exits 1. Then change it back and confirm `OK`.

- [ ] **Step 4: Verify the scaling in-game (both branches)**

`/reloadlua` is enough for this file. Equip the **HoytCarbonRX7** and paste:

```lua
RadArcheryStats = function()
    local w = getPlayer():getPrimaryHandItem()
    print("[probe] level=" .. tostring(getPlayer():getPerkLevel(Perks.Archery))
       .. " hitChance=" .. tostring(w:getHitChance())
       .. " crit=" .. tostring(w:getCriticalChance())
       .. " maxRange=" .. tostring(w:getMaxRange())
       .. " aimHitMod=" .. tostring(w:getAimingPerkHitChanceModifier())
       .. " aimCritMod=" .. tostring(w:getAimingPerkCritModifier()))
end
RadArcheryStats()
```

Expected at Archery 0: `level=0 hitChance=55 crit=40.0 maxRange=26.0 aimHitMod=0.0 aimCritMod=0`

Then:

```lua
getPlayer():setPerkLevelDebug(Perks.Archery, 10)
RadArcheryStats()
```

Expected at Archery 10: `level=10 hitChance=105 crit=120.0 maxRange=31.0 aimHitMod=0.0 aimCritMod=0`

**`hitChance=105` is correct, not a bug.** `getHitChance()` returns the raw stored field (`HandWeapon.java:1543-1545`); the 95 cap is applied inside `CombatManager` at use time, so it is invisible here. Do not "fix" this to 95.

- [ ] **Step 5: Verify reset-then-apply is clean**

```lua
getPlayer():setPerkLevelDebug(Perks.Archery, 0)
RadArcheryStats()
```

Expected: back to `hitChance=55 crit=40.0 maxRange=26.0` on the very next tick. If any value is stuck high, the handler is accumulating instead of resetting.

Repeat the Archery 0 / Archery 10 check for `MakeshiftBow` (expect `30`/`70`, `20.0`/`80.0`, `16.0`/`21.0`) and `DiamondEdge320` (expect `45`/`95`, `35.0`/`115.0`, `20.0`/`25.0`).

- [ ] **Step 6: Verify Aiming no longer affects bows**

```lua
getPlayer():setPerkLevelDebug(Perks.Archery, 0)
getPlayer():setPerkLevelDebug(Perks.Aiming, 10)
RadArcheryStats()
```

Expected: `hitChance=55 crit=40.0 maxRange=26.0` — identical to Aiming 0. This is the whole point of the feature; if any value moved, a zeroing call is missing or is being overwritten.

Set Aiming back afterwards: `getPlayer():setPerkLevelDebug(Perks.Aiming, 0)`.

- [ ] **Step 7: Confirm `console.txt` is clean**

Expected: no Lua errors, and **no** `[RadArchery] archery=...` spam — `DEBUG` must ship `false`. Per-tick logging left on will flood the log.

- [ ] **Step 8: Commit**

Branch A:

```bash
git add RadArchery/42/media/lua/client/RadArcheryAiming.lua
git commit -m "feat(radarchery): bow accuracy scales off Archery, not Aiming

Zeroes the bow's four AimingPerk* fields and folds an Archery-scaled bonus
into HitChance, CriticalChance and MaxRange each tick, reusing each bow's own
AimingPerk* values as the per-level rate so the power curve is unchanged.
Base values are read off getScriptItem() -- the probe confirmed Kahlua exposes
Item.java's public fields, so no duplicated registry table is needed.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

Branch B:

```bash
git add RadArchery/42/media/lua/client/RadArcheryAiming.lua RadArchery/42/media/lua/shared/RadArcheryRegistry.lua RadArchery/tools/archery-skill-audit.py
git commit -m "feat(radarchery): bow accuracy scales off Archery, not Aiming

Zeroes the bow's four AimingPerk* fields and folds an Archery-scaled bonus
into HitChance, CriticalChance and MaxRange each tick. Item.java exposes those
script fields with no getters and the probe confirmed Kahlua cannot read them,
so the bases live in RadArchery.BowArcheryScaling; archery-skill-audit.py now
fails on any drift between that table and the bow scripts.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: Documentation and full regression pass

**Files:**
- Modify: `RadArchery/CLAUDE.md` — add a bullet to the `## Key mechanics` list (currently ends at the "Sound quirk" bullet) and a line to `## Testing`
- Modify: `RadArchery/README.md` — add to `## Notes`

**Interfaces:**
- Consumes: everything from Tasks 1-3.
- Produces: nothing.

- [ ] **Step 1: Add the Key mechanics bullet to `RadArchery/CLAUDE.md`**

Insert after the existing "Sound quirk" bullet, keeping the file's established voice — dense, engine-line-referenced, explaining why rather than what.

```markdown
- **Archery skill:** a custom ten-level perk declared in `42/media/perks.txt`, the only entry
  point the engine offers (`CustomPerks.init` reads `<mod>/<version>/media/perks.txt`,
  `CustomPerks.java:25-42`, then publishes it to the Lua `Perks` table, `:64-71`). `parent =
  Firearm` is what groups it beside Aiming and Reloading — `ISCharacterInfo.loadPerk` buckets
  by `getParent()`. XP persists by perk id with no save code (`IsoGameCharacter.java:18316`).
  **It fully replaces Aiming for bows**, in two halves. (1) `lua/server/RadArcheryXP.lua`
  removes vanilla's `xpUpdate.onWeaponHitXp` listener and registers a wrapper: bows award
  Archery, everything else is delegated to the original function untouched. Vanilla awards
  ranged XP from **Lua**, not Java — `XP.AddXP(HandWeapon, int)` is `@Deprecated` and empty
  (`IsoGameCharacter.java:18309`) — which is the only reason this is interceptable. Do not
  "simplify" it to subtracting the Aiming XP back: vanilla's award can cross a level
  threshold and fire `LevelPerk` plus the level-up sound (`:18239-18250`), so a compensating
  negative award produces a phantom Aiming level-up on every bow hit near a threshold.
  Removal is by stored reference (`RadArchery._xpWrapper`), never a boolean guard, because
  `/reloadlua` re-runs vanilla's `XpUpdate.lua` and re-adds its listener — a guard that made
  us skip would leave both registered and double every gun's Aiming XP. (2)
  `lua/client/RadArcheryAiming.lua` zeroes the bow's four `AimingPerk*` fields and folds an
  Archery-scaled bonus into `HitChance` / `CriticalChance` / `MaxRange` instead. Only those
  three Aiming effects route through per-weapon fields (`CombatManager.java:2652`,
  `IsoPlayer.java:3854`, `HandWeapon.java:966`); recoil, sway, sight range and the wind
  penalty read Aiming off the **character** and cannot be reached from Lua, so a
  rifle-trained character still holds a bow marginally steadier — accepted, not a bug.
  `AimingPerkMinAngleModifier` is zeroed but is cosmetic either way: only
  `IsoGameCharacter.java:8643` reads it, to draw the aim outline, while real target selection
  uses raw `getMinAngle()` (`CombatManager.java:1407`). **Hit chance caps at 95** —
  `CombatManager.java:2651` clamps `min(getHitChance(), 95)` *before* adding the perk
  modifier, so a base-folded bonus saturates where vanilla's would not; the Hoyt reaches it at
  Archery 8. `getHitChance()` still reads the raw `105` (`HandWeapon.java:1543`), which is
  expected, not a bug to fix. **`42/media/sandbox-options.txt` is load-bearing:** `AddXP`
  dereferences `getOptionByName("MultiplierConfig." + perk)` with no null check
  (`IsoGameCharacter.java:18212`), so without a `MultiplierConfig.Archery` option every
  Archery XP award NPEs on a game with the global XP multiplier toggle off. Custom perks also
  always train at 0.25× — `AddXP` applies that to any perk absent from the character's
  XP-boost map (`:18169`), which only professions populate (`SurvivorDesc.java:151`) — the
  same rate Aiming trains at for a character with no firearm profession.
```

- [ ] **Step 2: Add the audit line to the `## Testing` section of `RadArchery/CLAUDE.md`**

Append after the existing `nocked-arrow-audit.py` paragraph if present, otherwise after the `/reloadlua` paragraph:

```markdown
`python tools/archery-skill-audit.py` checks the Archery data files offline: `perks.txt`
parses with all ten XP levels and `parent = Firearm`, `sandbox-options.txt` declares
`MultiplierConfig.Archery`, and `IG_UI.json` has `IGUI_perks_Archery`. Every one of those
failures is silent at runtime. Note `perks.txt`, `sandbox-options.txt` and `IG_UI.json` load
at startup only — `/reloadlua` does not re-read them.
```

On Branch B only, add this sentence to that paragraph: `It also fails on any drift between RadArchery.BowArcheryScaling and the bow scripts' HitChance / CriticalChance / MaxRange / AimingPerk* fields.`

- [ ] **Step 3: Update `RadArchery/README.md`**

Add under `## Notes`:

```markdown
- Bows train **Archery**, a skill this mod adds, rather than Aiming. Archery has ten levels on
  the same XP curve as every other skill and improves bow hit chance, critical chance and
  range as it rises. Firearms are unaffected and still train Aiming as normal.
```

- [ ] **Step 4: Run the full offline audit suite**

```bash
python RadArchery/tools/archery-skill-audit.py
python RadArchery/tools/anim-audit.py
python RadArchery/tools/graph-audit.py
```

Expected: all three print `OK` and exit 0. The latter two are regression checks — this feature should not have touched animations, and if it did, something went wrong.

- [ ] **Step 5: Full in-game regression pass**

Restart the game completely, then walk the design spec's test list end to end:

1. Skills panel shows **Archery** under Firearm with ten level pips.
2. `console.txt` has the `XP hook installed` line and no Lua errors.
3. Bow hit raises `getXp():getXP(Perks.Archery)`.
4. The same bow hit leaves `getXp():getXP(Perks.Aiming)` unchanged.
5. Firearm hit still raises Aiming.
6. `setPerkLevelDebug(Perks.Archery, 10)` then the Hoyt reads `hitChance=105 crit=120.0 maxRange=31.0 aimHitMod=0.0`.
7. Back to Archery 0 and the Hoyt returns to `55` / `40.0` / `26.0`.
8. **Sandbox regression for the NPE:** start or edit a game with the sandbox option **Global XP multiplier toggle set to off**, land a bow hit, and confirm `console.txt` shows no `NullPointerException`. This is the specific crash `sandbox-options.txt` exists to prevent, and it is the only test that exercises it.
9. Load a pre-existing save: Archery present at level 0, previously banked Aiming XP intact.

Record any deviation before committing. Multiplayer is **unverified**, consistent with the rest of RadArchery.

- [ ] **Step 6: Commit**

```bash
git add RadArchery/CLAUDE.md RadArchery/README.md
git commit -m "docs(radarchery): document the Archery skill

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Merge follow-up

Two items are deferred because `archery-skill` was cut from `main` and the nocked-arrow work is unmerged. Do these when the two branches meet, not before:

1. **Audit assertion.** Add a check to `tools/archery-skill-audit.py` that the nocked-arrow display items (`Base.NockedArrowWooden`, `Base.NockedArrowHunting`) are **not** present in `RadArchery.Bows`. They are `Type = Weapon` items, so a stray entry would make the XP handler treat one as a bow.
2. **Verify the interaction, then record it.** `RadArcheryNockedArrow.lua` occupies the off-hand, which demotes the bow's `WeaponType` to `HANDGUN` (`WeaponType.java:105-109`). Both new paths should survive that — `HandWeapon.isRanged()` is a script field independent of `WeaponType`, and `HANDGUN` is ranged, so the crit branch at `IsoPlayer.java:3852-3855` still applies. Confirm in-game that a bow hit with an arrow visible in the off-hand still awards Archery XP and still reads the scaled `hitChance`, then add a sentence to the nocked-arrow `CLAUDE.md` bullet noting the interaction was checked.
