# Prone With A Bow — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** With Lethal Stealth installed, a prone archer holding a bow is posed neutrally rather than as a rifleman, cannot aim or shoot, and has any nocked arrow returned to their quiver.

**Architecture:** No new animation node and no new clip. A namespaced sentinel is written into the vanilla `Weapon` anim variable while prone with a bow, which makes every weapon-specific Lethal Stealth prone node fail its `Weapon == firearm` gate so LS's own weaponless prone nodes win. Aiming is suppressed with `setIgnoreAimingInput` + `setBannedAttacking`, which makes the prone aim/strafe/fire nodes structurally unreachable. The arrow is returned through the mod's existing `RadArchery.stowArrow`, server-authoritative in multiplayer via a client→server command.

**Tech Stack:** Project Zomboid Build 42, Lua 5.1 (Kahlua). No build step. Offline verification is `python tools/*-audit.py` and `luajit tools/*-test.lua`.

**Spec:** `planning/2026-08-24-prone-bow-design.md` — read it before Task 1. Every task below cites the section it implements.

## Global Constraints

- **Lua is 5.1 (Kahlua).** Beware same-arity Java overloads — this mod has lost a release to Kahlua picking the wrong one twice. Never use the static `IsoPlayer.isLocalPlayer(x)`; use the arity-0 instance method `player:isLocalPlayer()`.
- **Never compare a player against `getPlayer()`** — it only ever returns player 0, which silently excludes split-screen player 2.
- **`lua/client` is NOT executed on a dedicated server** (`GameServer.java:1453`, loaded with `onlyChecksum = true`). **`lua/server` IS executed in all three deployments** (`GameLoadingState.java:150`, `GameServer.java:1454`), so it must guard on `isServer()`.
- **Anything that CREATES AN ITEM THAT SURVIVES belongs in `lua/server` or behind `not isClient()`.**
- **`sendClientCommand` loops back in single player** through `SinglePlayerServer.java:198`. Four arguments selects the player-aware overload (`LuaManager.java:7592` vs `:7613`); three associates the command with no player.
- **The command module and name live once**, in `lua/shared/RadArcheryProne.lua`. Neither handler may spell either string as a literal; `tools/prone-audit.py` fails on one.
- **Ground every engine claim in the decompile or the shipped jar**, citing `File.java:line`. Decompile is at `~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid`.
- **Never reference or copy from the GaelGunStore mod.**
- **New comment blocks match house style**: explain *why*, cite engine line numbers, and name the silent failure the code prevents.
- **Exact constant values** (Task 1 defines them; every later task uses them by name, never as literals):
  - `RadArchery.ProneCommandModule = "RadArchery"`
  - `RadArchery.ProneCommandName = "proneUnnock"`
  - `RadArchery.ProneWeaponValue = "radarcheryprone"`
  - `RadArchery.ProneResyncMs = 1000`
- **Where the work happens:** per `mptest-then-port-workflow`, risky bow/anim changes are developed in the sibling `../RadArcheryMPTest`, tested on a real server, then ported. Task 0 and Task 11 bracket that. Tasks 1–10 are written once and end up in both trees.

---

## File Structure

| File | Responsibility |
|---|---|
| `42/media/lua/shared/RadArcheryProne.lua` | **new.** The only place that names `RET_LTS`. Owns `RadArchery.isProne` and the four constants above. |
| `42/media/lua/shared/RadArcheryUnnock.lua` | **new.** Owns `RadArchery.isNocked` and `RadArchery.unnockNow` — the direct (non-timed-action) un-nock, extracted from `RadArcheryUnequip.lua` so prone and unequip share one implementation. |
| `42/media/lua/shared/RadArcheryUnequip.lua` | **modify.** Deletes its private `nocked`/`unnock` and delegates to `RadArcheryUnnock.lua`. |
| `42/media/lua/client/RadArcheryProneBlock.lua` | **new.** Suppresses aim/attack while prone with a bow; detects the prone rising edge and either un-nocks (single player) or sends the command (MP client). |
| `42/media/lua/server/RadArcheryProneCommand.lua` | **new.** Applies the un-nock to the server's authoritative copy. |
| `42/media/lua/client/RadArcheryNockedArrow.lua` | **modify.** Stays sole owner of the `Weapon` variable; gains the prone sentinel and its heartbeat. |
| `42/media/lua/shared/RadArcheryAnimVars.lua` | **modify.** Comment only — document the second legal `Weapon` value. |
| `tools/prone-test.lua` | **new.** luajit unit test for `RadArchery.isProne`. |
| `tools/prone-audit.py` | **new.** Owns the wiring for the whole feature. |
| `tools/node-selection-audit.py` | **modify.** Three prone scenarios. |
| `tools/anim-var-sync-audit.py` | **modify.** Widen `Weapon` to two legal values. |
| `tools/arrow-selection-audit.py` | **modify.** The fourth un-nock door. |
| `.claude/rules/lethal-stealth.md` | **new.** The LS integration surface. |
| `.claude/rules/animation-variable-sync.md` | **modify.** Rewrite the `Weapon` justification. |
| `.claude/rules/animation-nodes.md` | **modify.** The prone-with-bow case. |
| `.claude/rules/arrow-nocking.md` | **modify.** The fourth door. |
| `CLAUDE.md` | **modify.** Two new audit rows, one new rule row. |

---

### Task 0: Establish the baseline

**Files:** none modified.

**Interfaces:**
- Consumes: nothing.
- Produces: a green baseline. If any audit is red *before* you start, that is pre-existing and must be reported, not fixed silently inside this feature.

- [ ] **Step 1: Confirm the twins have not drifted**

`parity-audit.py` must be run *before* starting a fix, not just after. The failure mode is silent: the two trees drift and the next fix gets developed against a stale baseline. This has already happened once in this repo.

```bash
cd /c/Users/cwand/Zomboid/mods/RadArchery
python tools/parity-audit.py
```

Expected: `OK`. If it reports drift, **stop and report it** — do not start the feature.

- [ ] **Step 2: Record the current audit baseline**

```bash
python tools/arrow-selection-audit.py
python tools/anim-var-sync-audit.py
python tools/node-selection-audit.py
python tools/quiver-audit.py
```

Expected: all `OK`. Note any that skip (`node-selection-audit.py` skips cleanly if the game is not installed at `D:/SteamLibrary/...`). **If it skips, say so in your report** — the most important check in this plan is one of its scenarios.

- [ ] **Step 3: Read the spec**

Read `planning/2026-08-24-prone-bow-design.md` end to end. No commit for this task.

---

### Task 1: The prone predicate and the shared constants

Implements spec §3.

**Files:**
- Create: `42/media/lua/shared/RadArcheryProne.lua`
- Create: `tools/prone-test.lua`

**Interfaces:**
- Consumes: `RadArchery` table from `RadArcheryRegistry.lua`.
- Produces:
  - `RadArchery.isProne(character) -> boolean` — false unless Lethal Stealth is installed.
  - `RadArchery.ProneCommandModule : string = "RadArchery"`
  - `RadArchery.ProneCommandName : string = "proneUnnock"`
  - `RadArchery.ProneWeaponValue : string = "radarcheryprone"`
  - `RadArchery.ProneResyncMs : number = 1000`

- [ ] **Step 1: Write the failing test**

Create `tools/prone-test.lua`:

```lua
-- Offline unit test for RadArchery.isProne and the prone constants.
--
--   luajit tools/prone-test.lua
--
-- isProne is the mod's ONLY contact point with Lethal Stealth, and its whole job is to be
-- inert when LS is absent. That is the case worth testing offline, because it is the case a
-- developer with LS installed can never see: a missing guard would make every RadArchery
-- install without LS throw on the first OnPlayerUpdate tick, which is a hard crash for the
-- majority of users and invisible on the machine that shipped it.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryProne"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-56s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-56s ok", label))
    end
end

-- A character stand-in. isProne must never call anything on it directly; everything goes
-- through RET_LTS, so an empty table is enough and proves we are not poking the character.
local character = {}

print("Lethal Stealth absent:")
RET_LTS = nil
check("no RET_LTS at all", RadArchery.isProne(character), false)

RET_LTS = {}
check("RET_LTS exists but has no isPronePosition", RadArchery.isProne(character), false)

print("Lethal Stealth present:")
RET_LTS = { isPronePosition = function() return true end }
check("LS says prone", RadArchery.isProne(character), true)

RET_LTS = { isPronePosition = function() return false end }
check("LS says not prone", RadArchery.isProne(character), false)

-- LS returns `((md.ret_lts_acostado) or false)`, which is a Lua truthiness expression rather
-- than a guaranteed boolean. Anything truthy must normalise to exactly `true`, because callers
-- compare against booleans and a table would silently pass `== true` checks nowhere else.
RET_LTS = { isPronePosition = function() return "yes" end }
check("truthy non-boolean normalises to true", RadArchery.isProne(character), true)

RET_LTS = { isPronePosition = function() return nil end }
check("nil normalises to false", RadArchery.isProne(character), false)

print("Nil character:")
RET_LTS = { isPronePosition = function() error("must not be called for a nil character") end }
check("nil character short-circuits", RadArchery.isProne(nil), false)

print("Constants:")
check("command module", RadArchery.ProneCommandModule, "RadArchery")
check("command name", RadArchery.ProneCommandName, "proneUnnock")
check("weapon sentinel", RadArchery.ProneWeaponValue, "radarcheryprone")
check("resync interval ms", RadArchery.ProneResyncMs, 1000)

-- The sentinel exists to match NOTHING. An empty string is a live gate value in LS
-- (aim/LTS_aim_acostado.xml gates Weapon on an empty m_Value), and every real weapon class
-- below is a value some node in vanilla or LS gates on.
print("Sentinel collides with no real weapon class:")
for _, real in ipairs({ "", "firearm", "handgun", "1handed", "2handed", "heavy",
                        "knife", "spear", "chainsaw", "throwing", "unarmed" }) do
    check("  differs from '" .. real .. "'",
          RadArchery.ProneWeaponValue ~= real, true)
end

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
```

- [ ] **Step 2: Run it to make sure it fails**

```bash
cd /c/Users/cwand/Zomboid/mods/RadArchery
luajit tools/prone-test.lua
```

Expected: FAIL — `module 'RadArcheryProne' not found`.

- [ ] **Step 3: Write the minimal implementation**

Create `42/media/lua/shared/RadArcheryProne.lua`:

```lua
-- The mod's ONE contact point with Lethal Stealth (workshop 3531611692, id LethalStealth),
-- plus the constants the prone feature's three halves must agree on.
--
-- SHARED because all three deployments need it and they must not disagree:
--   lua/client/RadArcheryProneBlock.lua     detects prone, suppresses aim, sends the command
--   lua/server/RadArcheryProneCommand.lua   applies the un-nock to the server's copy
--   lua/client/RadArcheryNockedArrow.lua    writes the Weapon sentinel while prone
--
-- WHY A WRAPPER RATHER THAN CALLING RET_LTS DIRECTLY. Lethal Stealth is an OPTIONAL companion,
-- not a dependency, and the overwhelming majority of installs will not have it. Every direct
-- `RET_LTS.isPronePosition(player)` in a per-tick handler is a hard error on those installs --
-- OnPlayerUpdate throws once a frame -- which is invisible on a dev box that has LS installed.
-- One guarded wrapper means one place to be wrong, and one place to change if LS renames its
-- API. tools/prone-audit.py fails if RET_LTS is named anywhere else in this mod.
--
-- THE COMMAND MODULE AND NAME LIVE HERE, IN ONE PLACE, ON PURPOSE -- same discipline as
-- RadArcheryStrain.lua. A client sending "proneUnnock" to a server listening for "proneunnock"
-- fails on every server forever with nothing in console.txt, and the player's arrow is simply
-- stuck in a bow they cannot fire. Do not inline these strings into either handler;
-- tools/prone-audit.py fails if either carries a literal instead of referencing these.

require "RadArcheryRegistry"

RadArchery.ProneCommandModule = "RadArchery"
RadArchery.ProneCommandName   = "proneUnnock"

-- The value written into the vanilla `Weapon` anim variable while prone with a bow.
--
-- ITS ENTIRE JOB IS TO MATCH NOTHING. Every weapon-specific Lethal Stealth prone node gates on
-- `Weapon == firearm` (LTS_Idle_prone_rifle, LTS_aim_acostado_rifle, LTS_aim_rifle_Prone,
-- LTS_strafeRifle_Prone, LTS_ProneFirearm*), and each is an x_extends child of an UN-gated base
-- (LTS_Idle_prone on Bob_PronePosition, LTS_strafeDefault_Prone, LTS_Bite_Prone). Failing the
-- gate hands the pose to the base, which is the neutral prone this feature wants -- exactly the
-- state a player holding a knife is already in.
--
-- NOT "bow", which another mod could plausibly gate on, and NOT "" -- an empty value is a LIVE
-- gate in LS (aim/LTS_aim_acostado.xml gates Weapon on an empty m_Value), not a null.
RadArchery.ProneWeaponValue = "radarcheryprone"

-- How often the Weapon sentinel is RE-SENT while prone, in elapsed wall-clock milliseconds.
--
-- Elapsed time, never a frame count: OnPlayerUpdate fires per frame, so a tick counter would
-- make the packet rate track the observer's framerate instead of the guarantee. See
-- RadArcheryNockedArrow.lua's proneResync for why the write must be unconditional at all.
RadArchery.ProneResyncMs = 1000

-- "Is this character lying down, as far as Lethal Stealth is concerned?"
--
-- Returns false -- never errors -- when LS is not installed, so the whole prone feature is
-- inert on a plain RadArchery install.
--
-- BOTH HALVES OF THE GUARD ARE REQUIRED. `RET_LTS` is a plain Lua global, so it is nil without
-- LS; but LS also builds it incrementally across several files (`RET_LTS = RET_LTS or {}` at
-- the top of each), so the table can exist while the function does not -- during load order, or
-- if LS ever splits the file. Testing only the table would still throw.
--
-- The result is NORMALISED to a real boolean. LS returns
-- `((md.ret_lts_acostado or player:getVariableBoolean("ltsproneposition")) or false)`, a
-- truthiness expression, and callers here compare against booleans.
function RadArchery.isProne(character)
    if character == nil then return false end
    if RET_LTS == nil or RET_LTS.isPronePosition == nil then return false end
    return RET_LTS.isPronePosition(character) and true or false
end
```

- [ ] **Step 4: Run the test to verify it passes**

```bash
luajit tools/prone-test.lua
```

Expected: `OK`, every assertion `ok`.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/shared/RadArcheryProne.lua tools/prone-test.lua
git commit -m "feat(radarchery): add the guarded Lethal Stealth prone predicate

RadArchery.isProne is the mod's only contact point with RET_LTS, so an
install without Lethal Stealth is inert rather than throwing once a frame.
The command module, command name, Weapon sentinel and resync interval live
here too, so the feature's three halves cannot disagree on a string.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 2: Extract the direct un-nock so prone and unequip share it

Implements spec §6 (the extraction half).

**Files:**
- Create: `42/media/lua/shared/RadArcheryUnnock.lua`
- Modify: `42/media/lua/shared/RadArcheryUnequip.lua`

**Interfaces:**
- Consumes: `RadArchery.loadedArrow`, `RadArchery.stowArrow` (from `RadArcheryQuiverStow.lua`), `RadArchery.Debug`.
- Produces:
  - `RadArchery.isNocked(bow) -> boolean`
  - `RadArchery.unnockNow(character, bow) -> boolean` — true if the bow ended up empty.

This is a **pure extraction**: the body moves verbatim, only the name and scope change. Do not take the opportunity to alter behaviour.

- [ ] **Step 1: Read the code being moved**

Read `42/media/lua/shared/RadArcheryUnequip.lua`. The two locals to extract are `nocked(bow)` and `unnock(character, bow)`. Read the header comments on both — they carry the reasoning that must travel with the code.

- [ ] **Step 2: Write the failing audit check**

Append to `tools/arrow-selection-audit.py`. Find the function that owns the unequip door (search for `RadArcheryUnequip`) and add these checks alongside it, using the same `defects.append(...)` style the file already uses:

```python
UNNOCK_FILE = MEDIA / "lua" / "shared" / "RadArcheryUnnock.lua"


def check_unnock_extraction(defects):
    """The direct un-nock must live once, in lua/shared, and every door must share it.

    There are now FOUR ways an arrow leaves a bow -- the radial/R, the rack key x, unequip,
    and going prone -- and the last two both need the DIRECT un-nock rather than the queued
    timed action. A second copy of this function is a second place to miss when the
    destination rules change, and the failure is silent: the copy that was not updated
    quietly puts arrows somewhere else.
    """
    if not UNNOCK_FILE.is_file():
        defects.append(
            "lua/shared/RadArcheryUnnock.lua is missing. The direct un-nock must live in "
            "lua/shared: RadArcheryProneCommand.lua calls it server-side, and lua/client is "
            "loaded checksum-only on a dedicated server (GameServer.java:1453).")
        return

    unnock = strip_comments(UNNOCK_FILE.read_text(encoding="utf-8"))

    for needed, why in (
        ("function RadArchery.unnockNow",
         "the direct un-nock is not exported, so no other door can reach it"),
        ("function RadArchery.isNocked",
         "the nocked test is not exported, so each caller would re-implement it"),
        ("RadArchery.stowArrow",
         "the returned arrow does not route through the shared destination decision, so it "
         "would bypass the worn quiver"),
        ("syncHandWeaponFields",
         "the emptied bow is not pushed to the owning client, so an MP client keeps its copy "
         "at 1 and goes on drawing the off-hand arrow"),
        ("setCurrentAmmoCount(0)",
         "the ammo count is not zeroed, so the bow still reads nocked"),
    ):
        if needed not in unnock:
            defects.append(
                "RadArcheryUnnock.lua does not contain {!r}: {}.".format(needed, why))

    unequip = strip_comments(
        (MEDIA / "lua" / "shared" / "RadArcheryUnequip.lua").read_text(encoding="utf-8"))
    if "RadArchery.unnockNow" not in unequip:
        defects.append(
            "RadArcheryUnequip.lua does not delegate to RadArchery.unnockNow. Two copies of "
            "the un-nock is two places to miss.")
    if "local function unnock" in unequip:
        defects.append(
            "RadArcheryUnequip.lua still defines its own local unnock(). It was extracted to "
            "RadArcheryUnnock.lua so the prone door shares one implementation; a re-introduced "
            "private copy will drift.")
    if 'require "RadArcheryUnnock"' not in unequip:
        defects.append(
            "RadArcheryUnequip.lua does not require RadArcheryUnnock. Lua file load order is "
            "not guaranteed, so an unrequired dependency is nil at call time.")
```

Register it in `main()` next to the other `check_*` calls.

- [ ] **Step 3: Run it to make sure it fails**

```bash
python tools/arrow-selection-audit.py
```

Expected: FAIL, reporting `lua/shared/RadArcheryUnnock.lua is missing`.

- [ ] **Step 4: Create the shared file**

Create `42/media/lua/shared/RadArcheryUnnock.lua`:

```lua
-- Taking the arrow off a bow's string DIRECTLY -- no timed action, no animation.
--
-- Extracted from RadArcheryUnequip.lua on 2026-08-24, unchanged, because a second door now
-- needs it: going prone with Lethal Stealth installed. See
-- planning/2026-08-24-prone-bow-design.md section 6.
--
-- ============================ WHY THERE ARE TWO UN-NOCKS ============================
-- RadArchery.unnock (lua/shared/RadArcheryRack.lua) QUEUES RadArcheryUnnockAction -- the
-- player-facing un-nock, with its clip and its 467 ms timer. That is the right door for the
-- radial slice and for the rack key.
--
-- RadArchery.unnockNow (here) mutates immediately. It is the right door when there is no
-- animation to play and no player intent to honour: a bow leaving the hand, a bow arriving
-- already nocked from a previous session, and a player lying down.
--
-- FOR PRONE THE QUEUED DOOR IS NOT MERELY WRONG, IT IS BLOCKED. Lethal Stealth overwrites
-- ISTimedActionQueue.add (LTSProneTimedActionsController.lua) and denies any action whose Type
-- is absent from RET_LTS.validTimedActionsOnPronePositionTypes -- the default for an unlisted
-- action is deny, and neither RadArcheryNockAction nor RadArcheryUnnockAction is in that table.
-- Queueing while prone silently enqueues nothing and says "I can't do this".
--
-- The two names differ by four letters, which is a hazard; each header points at the other.
--
-- lua/shared, NOT lua/client: RadArcheryProneCommand.lua and RadArcheryUnequip.lua both call
-- this from the authoritative host, which in multiplayer is the SERVER, and a dedicated server
-- loads lua/client with onlyChecksum = true (GameServer.java:1453) and never executes it.

require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes -- the worn quiver first, the main inventory as a
-- fallback. Shared with RadArcheryUnnockAction and ISRackFirearm:removeBullet so that every
-- way an arrow leaves a bow puts it in the same place. See that file's header.
require "RadArcheryQuiverStow"

-- "Is there an arrow on this bow's string, as far as THIS host is concerned?" Guards the
-- method as well as the value: a non-weapon reaching here would otherwise be a hard error, and
-- this runs on the server for every hand change every player makes.
function RadArchery.isNocked(bow)
    return bow ~= nil and bow.getCurrentAmmoCount ~= nil and bow:getCurrentAmmoCount() > 0
end

-- Empty `bow` and give the arrow back. Returns true if the bow ended up empty.
--
-- THE AMMO COUNT IS ZEROED ONLY IF THE ARROW ACTUALLY LANDED SOMEWHERE. stowArrow returns the
-- container it used, or nil when instanceItem could not build the arrow at all -- a broken
-- registry entry, which the audits are supposed to make impossible. Zeroing regardless would
-- delete the arrow to tidy up a state the player cannot see, and this mod's rule is that a
-- failure must leave the loud symptom rather than a quiet loss.
--
-- RadArchery_loadedArrow is deliberately NOT cleared. The key is the bow's memory of what was
-- last nocked in it and RadArchery.loadedArrow documents both of its readings; the ammo count
-- is what says "an arrow is on the string", and that is the field being corrected here.
--
-- CALLERS MUST BE THE AUTHORITATIVE HOST. stowArrow instanceItem()s a real arrow, so calling
-- this on an MP client conjures one the server has no record of. Both callers gate on
-- `not isClient()` or send a command instead; do not add one that does neither.
function RadArchery.unnockNow(character, bow)
    local arrow = RadArchery.loadedArrow(bow)
    local landed = RadArchery.stowArrow(character, arrow and arrow.item or "Base.CarvedArrow")
    if landed == nil then
        print("[RadArchery] unnockNow: could not rebuild the nocked arrow for "
            .. tostring(bow:getType()) .. ", so the bow was left nocked rather than eating it")
        return false
    end

    bow:setCurrentAmmoCount(0)
    -- Push the emptied bow to the owning client. syncHandWeaponFields is a no-op unless
    -- GameServer.server (LuaManager.java:10252-10256), so single player pays nothing; without
    -- it an MP client keeps its own copy at 1 and goes on drawing the off-hand arrow for a bow
    -- the server has already emptied.
    syncHandWeaponFields(character, bow)
    if RadArchery.Debug then
        print("[RadArchery] unnockNow: un-nocked " .. tostring(bow:getType()))
    end
    return true
end
```

- [ ] **Step 5: Delegate from the unequip door**

In `42/media/lua/shared/RadArcheryUnequip.lua`:

1. Add `require "RadArcheryUnnock"` next to the existing `require "RadArcheryQuiverStow"`, with this comment above it:

```lua
-- Owns the direct un-nock itself, shared with the prone door added 2026-08-24. Extracted so
-- the two cannot drift on where the arrow goes or on whether the bow is synced. See that
-- file's header for why the QUEUED un-nock (RadArchery.unnock) is a different door.
require "RadArcheryUnnock"
```

2. Delete the `local function nocked(bow) ... end` block and the `local function unnock(character, bow) ... end` block entirely, moving any reasoning in their headers that is not already reproduced in `RadArcheryUnnock.lua`.

3. Replace the three call sites: `nocked(previous)` → `RadArchery.isNocked(previous)`, `nocked(item)` → `RadArchery.isNocked(item)`, and both `unnock(character, ...)` → `RadArchery.unnockNow(character, ...)`.

Leave `isBow`, `lastBow` and `onEquipPrimary` exactly as they are.

- [ ] **Step 6: Run the audit to verify it passes**

```bash
python tools/arrow-selection-audit.py
python tools/quiver-audit.py
```

Expected: both `OK`. `quiver-audit.py` is included because it checks that both un-nock call sites route through `stowArrow` and do not add to the inventory themselves — it will catch a botched extraction.

- [ ] **Step 7: Commit**

```bash
git add 42/media/lua/shared/RadArcheryUnnock.lua 42/media/lua/shared/RadArcheryUnequip.lua tools/arrow-selection-audit.py
git commit -m "refactor(radarchery): extract the direct un-nock to lua/shared

Going prone needs the same immediate un-nock the unequip door already had,
and the queued action cannot serve it: Lethal Stealth's ISTimedActionQueue.add
override denies any action absent from its prone allowlist, which both of this
mod's action classes are.

Pure extraction -- the body is unchanged.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 3: Start the prone audit, and block the shot

Implements spec §4.

**Files:**
- Create: `tools/prone-audit.py`
- Create: `42/media/lua/client/RadArcheryProneBlock.lua`

**Interfaces:**
- Consumes: `RadArchery.isProne`, `RadArchery.isNocked`, `RadArchery.unnockNow`, `RadArchery.ProneCommandModule`, `RadArchery.ProneCommandName`, `RadArchery.Bows`.
- Produces: no Lua API. Registers one `Events.OnPlayerUpdate` listener.

- [ ] **Step 1: Write the failing audit**

Create `tools/prone-audit.py`:

```python
#!/usr/bin/env python3
"""Offline audit: the prone-with-a-bow feature must be wired end to end.

Every defect this catches is SILENT, and most are silent only in multiplayer or only on an
install that does not have Lethal Stealth -- which is to say, never on the machine that
shipped them:

  * A DIRECT `RET_LTS` CALL outside RadArcheryProne.lua is a hard error once per frame on
    every install WITHOUT Lethal Stealth, and cannot happen on a dev box that has it.
  * THE COMMAND MODULE OR NAME DIVERGING between the client and server halves means the arrow
    is never returned on any server, ever, with nothing in console.txt.
  * A CHANGE-GUARDED Weapon WRITE stops the heartbeat re-sending, so an observer whose engine
    recomputed Weapon locally is stuck watching a rifle forever. Invisible in single player,
    invisible to the person testing, visible only to a SECOND PLAYER WATCHING.
  * A MISSING FALLING EDGE leaves the sentinel written after standing up, so every bow node in
    the mod fails its `Weapon == firearm` gate and the archer silently reverts to vanilla.
  * A MISSING isServer() GUARD double-applies the un-nock in single player, because
    sendClientCommand LOOPS BACK there (SinglePlayerServer.java:198).

The prone POSE itself is not checked here -- tools/node-selection-audit.py owns that, by
replaying the real node comparator against every installed mod. This tool owns the wiring.

Usage:  python RadArchery/tools/prone-audit.py
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"
LUA = MEDIA / "lua"

SHARED_FILE = LUA / "shared" / "RadArcheryProne.lua"
UNNOCK_FILE = LUA / "shared" / "RadArcheryUnnock.lua"
BLOCK_FILE = LUA / "client" / "RadArcheryProneBlock.lua"
COMMAND_FILE = LUA / "server" / "RadArcheryProneCommand.lua"
NOCKED_FILE = LUA / "client" / "RadArcheryNockedArrow.lua"

# Values some node in vanilla or Lethal Stealth actually gates `Weapon` on. The sentinel must
# match none of them, or it would select a real pose instead of falling through to the
# un-gated base. "" is included deliberately: LS's aim/LTS_aim_acostado.xml gates on an empty
# m_Value, so empty is a live gate, not a null.
REAL_WEAPON_VALUES = {
    "", "firearm", "handgun", "1handed", "2handed", "heavy",
    "knife", "spear", "chainsaw", "throwing", "unarmed",
}


def strip_comments(text):
    """Drop Lua line comments so a file that merely DESCRIBES the wiring cannot pass."""
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects, why):
    if not path.is_file():
        defects.append("{} is missing. {}".format(
            path.relative_to(ROOT).as_posix(), why))
        return None
    return strip_comments(path.read_text(encoding="utf-8"))


def check_shared(defects):
    text = read(SHARED_FILE, defects,
                "It owns RadArchery.isProne and the four prone constants.")
    if text is None:
        return

    if "function RadArchery.isProne" not in text:
        defects.append("RadArcheryProne.lua does not define RadArchery.isProne.")

    # Both halves of the guard. LS builds RET_LTS incrementally with `RET_LTS = RET_LTS or {}`
    # in several files, so the table can exist while the function does not.
    if "RET_LTS == nil" not in text:
        defects.append(
            "RadArcheryProne.lua does not guard on RET_LTS being nil. Without Lethal Stealth "
            "installed that is a hard error once per frame.")
    if "RET_LTS.isPronePosition == nil" not in text:
        defects.append(
            "RadArcheryProne.lua does not guard on RET_LTS.isPronePosition being nil. LS "
            "builds RET_LTS incrementally across files, so the table can exist before the "
            "function does.")

    for const, want in (
        ("RadArchery.ProneCommandModule", '"RadArchery"'),
        ("RadArchery.ProneCommandName", '"proneUnnock"'),
        ("RadArchery.ProneWeaponValue", '"radarcheryprone"'),
        ("RadArchery.ProneResyncMs", "1000"),
    ):
        if "{} = {}".format(const, want) not in text.replace("   ", " ").replace("  ", " "):
            defects.append(
                "RadArcheryProne.lua does not define {} = {}. Every handler references these "
                "by name; a changed value must change here and only here."
                .format(const, want))

    sentinel = re.search(r'RadArchery\.ProneWeaponValue\s*=\s*"([^"]*)"', text)
    if sentinel and sentinel.group(1) in REAL_WEAPON_VALUES:
        defects.append(
            "RadArchery.ProneWeaponValue is {!r}, which is a value real anim nodes gate on. "
            "The sentinel's entire job is to match NOTHING, so that LS's un-gated prone base "
            "wins.".format(sentinel.group(1)))


def check_no_stray_lts(defects):
    """RET_LTS may be named in exactly one file."""
    for path in sorted(LUA.rglob("*.lua")):
        if path == SHARED_FILE:
            continue
        if "RET_LTS" in strip_comments(path.read_text(encoding="utf-8")):
            defects.append(
                "{} names RET_LTS directly. Every prone question goes through "
                "RadArchery.isProne, or an install without Lethal Stealth throws once a frame "
                "-- which is invisible on a dev box that has it."
                .format(path.relative_to(ROOT).as_posix()))


def check_block(defects):
    text = read(BLOCK_FILE, defects,
                "It suppresses aiming and firing while prone with a bow.")
    if text is None:
        return

    for needed, why in (
        ("setIgnoreAimingInput",
         "aiming is not suppressed, so the shot is not blocked -- IsoGameCharacter.isAiming() "
         "short-circuits on this and IsoPlayer.java:2558 gates the ranged attack on it"),
        ("setBannedAttacking",
         "the backstop is missing. LS rewrites setIgnoreAimingInput(false) from its own "
         "handlers whenever a prone player stops moving, leaving a one-tick window"),
        ("RadArchery.isProne",
         "prone is not detected through the guarded wrapper"),
        ("RadArchery.isNocked",
         "the nocked test is not shared, so it will drift"),
        ("Events.OnPlayerUpdate.Add",
         "nothing is registered, so the file does nothing"),
    ):
        if needed not in text:
            defects.append("RadArcheryProneBlock.lua does not contain {!r}: {}."
                           .format(needed, why))

    # The falling edge. Without it the block persists after standing up.
    if not re.search(r"setIgnoreAimingInput\s*\(\s*(false|[a-zA-Z_]\w*)\s*\)", text):
        defects.append(
            "RadArcheryProneBlock.lua never passes a restoring value to "
            "setIgnoreAimingInput. Blocking on the rising edge without restoring on the "
            "falling edge leaves the archer permanently unable to aim.")

    if "RadArchery.ProneCommandModule" not in text or "RadArchery.ProneCommandName" not in text:
        defects.append(
            "RadArcheryProneBlock.lua does not reference the shared command constants. A "
            "literal here can diverge from the server half, and the failure is silent.")
    for literal in ('"proneUnnock"', "'proneUnnock'"):
        if literal in text:
            defects.append(
                "RadArcheryProneBlock.lua spells the command name as a literal ({}). Use "
                "RadArchery.ProneCommandName.".format(literal))

    # An MP client must not create the arrow; stowArrow instanceItem()s a real one.
    if "unnockNow" in text and "isClient" not in text:
        defects.append(
            "RadArcheryProneBlock.lua calls unnockNow without an isClient() split. On an MP "
            "client that conjures an arrow the server never issued; the client must SEND and "
            "let the server mutate.")

    if "isLocalPlayer" not in text:
        defects.append(
            "RadArcheryProneBlock.lua does not restrict itself to the local player. "
            "OnPlayerUpdate is local-only in practice, but the guard is the mod's convention "
            "and split-screen player 2 depends on the arity-0 instance form.")
    if re.search(r"IsoPlayer\.isLocalPlayer\s*\(", text):
        defects.append(
            "RadArcheryProneBlock.lua uses the STATIC IsoPlayer.isLocalPlayer(x). It is "
            "overloaded at the same arity on (IsoGameCharacter) and (Object) and Kahlua's "
            "dispatch across it has already cost this mod two releases. Use the arity-0 "
            "instance method.")
    if "getPlayer()" in text:
        defects.append(
            "RadArcheryProneBlock.lua compares against getPlayer(), which only ever returns "
            "player 0 and silently excludes split-screen player 2.")


def main():
    defects = []
    check_shared(defects)
    check_no_stray_lts(defects)
    check_block(defects)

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

- [ ] **Step 2: Run it to make sure it fails**

```bash
python tools/prone-audit.py
```

Expected: FAIL, reporting `42/media/lua/client/RadArcheryProneBlock.lua is missing`. `check_shared` and `check_no_stray_lts` should already pass from Task 1.

- [ ] **Step 3: Write the handler**

Create `42/media/lua/client/RadArcheryProneBlock.lua`:

```lua
-- You cannot draw a bow lying down.
--
-- With Lethal Stealth installed a prone archer could aim and fire a bow exactly as if standing
-- -- LS's own CheckAllowAttack permits it, because it asks item:isAimedFirearm() and every bow
-- in this mod declares IsAimedFirearm = TRUE. This file takes that back, and doing so is what
-- makes the POSE problem tractable: with aiming suppressed, LS's prone aim, aim-strafe, strafe
-- and fire nodes are all structurally unreachable, so the only node left to solve is the idle
-- one -- which RadArcheryNockedArrow.lua handles with a variable rather than a node.
-- See planning/2026-08-24-prone-bow-design.md.
--
-- WHY TWO LEVERS, when either would nearly do:
--
--   setIgnoreAimingInput  IsoGameCharacter.isAiming() returns false outright whenever this is
--                         set (:14454), and the ranged attack branch is gated on
--                         `this.isAiming() && this.CanAttack()` (IsoPlayer.java:2558). This is
--                         the lever LETHAL STEALTH ITSELF uses to stop prone melee
--                         (LTSProneMovementAimingBehavior.lua), so it is not a new mechanism.
--   setBannedAttacking    The same branch is additionally gated on !this.bannedAttacking
--                         (IsoPlayer.java:2559). It is here because LS writes
--                         setIgnoreAimingInput(false) from its OWN event handlers every time a
--                         prone player stops moving (CheckAimingMoving), so between LS's write
--                         and our next tick there is a one-frame window. bannedAttacking is not
--                         in that fight.
--
-- ACCEPTED SIDE EFFECT: bannedAttacking also gates the melee and shove branches
-- (IsoPlayer.java:2516, :2532), so a prone archer cannot shove while holding a bow. LS
-- otherwise permits that for aimed firearms. Judged consistent with "you cannot fight with a
-- bow lying down" and accepted deliberately -- this is not an oversight, do not "fix" it
-- without revisiting the spec.
--
-- setIsAiming(true) at IsoPlayer.java:2407 is NOT a hole: pressing aim+attack does set the
-- field, but isAiming() is the gate and it consults isIgnoringAimingInput() unconditionally.
--
-- THE BLOCK IS RE-ASSERTED EVERY TICK, not on the rising edge, for the LS-fight reason above.
-- The UN-NOCK is on the rising edge only, because it is a mutation.
--
-- WHY POLL RATHER THAN LISTEN TO Events.OnLTSProneAction: that event does not reach a
-- dedicated server or any observer. LS suppresses it on both -- LTSSyncProneStatesFromClient
-- and LTSSyncProneStatesFromServer both call setPronePosition with ignoreTriggerEvent = true --
-- so it fires only on the archer's own client. Polling a rising edge in OnPlayerUpdate is also
-- what RadArcheryBowAnim.lua and RadArcheryStrainShot.lua already do.

require "RadArcheryProne"
require "RadArcheryUnnock"

-- Debug: set true to trace prone transitions in console.txt; false for release.
local DEBUG = false

-- Per-player, not bare booleans: two local split-screen players can be in different postures
-- on the same tick, and a shared flag would have one player's state drive the other's.
local blocked = {}
local wasProne = {}

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Bows[item:getType()] ~= nil
end

local function setBlock(player, on)
    player:setIgnoreAimingInput(on)
    player:setBannedAttacking(on)
end

-- Return the arrow, from wherever this deployment's authority actually lives.
--
--   SINGLE PLAYER  -- we are the authority. Mutate directly, send nothing. Sending would loop
--                     back through SinglePlayerServer.java:198 and the server handler would
--                     un-nock a bow that is already empty.
--   MP CLIENT      -- we are NOT the authority, and unlike muscle strain we must not act
--                     locally "for responsiveness": RadArchery.unnockNow reaches stowArrow,
--                     which instanceItem()s a REAL arrow, and doing that here would conjure one
--                     the server has no record of. Send only. The display arrow clears itself a
--                     moment later, when the server's syncHandWeaponFields drops our copy of
--                     the bow to zero and RadArcheryNockedArrow.sync() sees it.
--   MP SERVER      -- this file never runs (GameServer.java:1453, onlyChecksum = true).
--                     lua/server/RadArcheryProneCommand.lua is the server's half.
local function returnArrow(player, bow)
    if isClient() then
        -- FOUR ARGUMENTS SELECTS THE PLAYER-AWARE OVERLOAD. sendClientCommand is declared at
        -- both (String, String, KahluaTable) and (IsoPlayer, String, String, KahluaTable)
        -- (LuaManager.java:7592, :7613); the three-argument form associates the command with
        -- no player and the server would have nobody to un-nock.
        sendClientCommand(player, RadArchery.ProneCommandModule, RadArchery.ProneCommandName,
                          { bow = bow:getType() })
        if DEBUG then print("[RadArchery] prone: asked the server to un-nock "
            .. tostring(bow:getType())) end
    else
        RadArchery.unnockNow(player, bow)
        if DEBUG then print("[RadArchery] prone: un-nocked " .. tostring(bow:getType())
            .. " (single player)") end
    end
end

local function onPlayerUpdate(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    local prone = isBow(primary) and RadArchery.isProne(player)

    if prone then
        setBlock(player, true)
        blocked[player] = true
    elseif blocked[player] then
        -- Falling edge only. Writing false unconditionally every tick would fight LS, which
        -- legitimately sets both while prone with any other weapon.
        setBlock(player, false)
        blocked[player] = false
        if DEBUG then print("[RadArchery] prone: aim restored") end
    end

    if prone and not wasProne[player] and RadArchery.isNocked(primary) then
        returnArrow(player, primary)
    end
    wasProne[player] = prone
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
```

- [ ] **Step 4: Run the audit to verify it passes**

```bash
python tools/prone-audit.py
luajit tools/prone-test.lua
```

Expected: both `OK`.

- [ ] **Step 5: Commit**

```bash
git add tools/prone-audit.py 42/media/lua/client/RadArcheryProneBlock.lua
git commit -m "feat(radarchery): stop the archer shooting a bow while prone

setIgnoreAimingInput is the lever Lethal Stealth itself uses for prone melee;
setBannedAttacking is the backstop for the one-tick window LS opens when it
rewrites the first from its own handlers. Suppressing the aim is also what
makes LS's prone aim, strafe and fire nodes unreachable, so the pose problem
reduces to the idle node alone.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 4: The server half of the un-nock

Implements spec §6 (the deployment split).

**Files:**
- Create: `42/media/lua/server/RadArcheryProneCommand.lua`
- Modify: `tools/prone-audit.py`

**Interfaces:**
- Consumes: `RadArchery.ProneCommandModule`, `RadArchery.ProneCommandName`, `RadArchery.isProne`, `RadArchery.isNocked`, `RadArchery.unnockNow`, `RadArchery.Bows`.
- Produces: no Lua API. Registers one `Events.OnClientCommand` listener, stored on `RadArchery._proneCommandHook`.

- [ ] **Step 1: Write the failing audit checks**

Add to `tools/prone-audit.py`, and register `check_command(defects)` in `main()` after `check_block(defects)`:

```python
def check_command(defects):
    text = read(COMMAND_FILE, defects,
                "It applies the un-nock to the server's authoritative copy of the bow.")
    if text is None:
        return

    # The exact shape matters: lua/server IS executed on an MP client too
    # (GameLoadingState.java:150), where this must do nothing.
    if not re.search(r"if\s+not\s+isServer\(\)\s+then\s+return\s+end", text):
        defects.append(
            "RadArcheryProneCommand.lua is missing `if not isServer() then return end`. "
            "lua/server runs in ALL THREE deployments, and sendClientCommand LOOPS BACK in "
            "single player (SinglePlayerServer.java:198) -- without the guard the arrow is "
            "returned twice there.")

    if "RadArchery.ProneCommandModule" not in text or "RadArchery.ProneCommandName" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not reference the shared command constants. A "
            "literal here can diverge from the client half, and the failure is silent.")
    for literal in ('"proneUnnock"', "'proneUnnock'"):
        if literal in text:
            defects.append(
                "RadArcheryProneCommand.lua spells the command name as a literal ({}). Use "
                "RadArchery.ProneCommandName.".format(literal))

    if "RadArchery.Bows[" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not validate the bow type from the wire against "
            "RadArchery.Bows. Nothing from a client is trusted.")

    if "RadArchery.unnockNow" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not call RadArchery.unnockNow, so the server's "
            "copy of the bow keeps the arrow and the client's un-nock never sticks.")

    if "Events.OnClientCommand.Remove" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not remove its previous listener before "
            "registering. /reloadlua would then leave the old closure registered alongside the "
            "new one and return the arrow twice -- server-side only, so single-player testing "
            "would never show it.")
```

- [ ] **Step 2: Run it to make sure it fails**

```bash
python tools/prone-audit.py
```

Expected: FAIL, reporting `42/media/lua/server/RadArcheryProneCommand.lua is missing`.

- [ ] **Step 3: Write the server handler**

Create `42/media/lua/server/RadArcheryProneCommand.lua`:

```lua
-- Server half of the prone un-nock: returns the arrow on the server's authoritative copy of
-- the bow when a client reports that its player has gone prone.
--
-- lua/client/RadArcheryProneBlock.lua detects the prone rising edge and sends
-- RadArchery.ProneCommandName; this applies it.
--
-- UNLIKE MUSCLE STRAIN, THE CLIENT DOES NOT ALSO APPLY IT LOCALLY, and the difference is that
-- an arrow is an ITEM rather than a stat. RadArchery.unnockNow reaches RadArchery.stowArrow,
-- which instanceItem()s a real arrow; running that on an MP client would conjure one the
-- server has no record of. So on a client the handler sends and nothing else, and the visual
-- correction arrives for free: syncHandWeaponFields drops the client's copy of the bow to zero
-- and RadArcheryNockedArrow.sync() releases the off-hand display arrow on its next tick.
--
-- lua/server IS EXECUTED IN ALL THREE DEPLOYMENTS -- GameLoadingState.java:150 loads it
-- unconditionally, MP clients included, and GameServer.java:1454 loads it on the server. So
-- this file runs on an MP client too, where it must do nothing; see the isServer() guard.
-- (lua/client, by contrast, is loaded with onlyChecksum = true on a dedicated server,
-- GameServer.java:1453, which is why the prone detection cannot live there.)
--
-- Server-side print output reaches console.txt only once a world is loaded -- lua/server runs
-- on world load, not at the main menu -- so look for the install line below among the WorldGen
-- warnings, not at the top of the file.

require "RadArcheryProne"
require "RadArcheryUnnock"

-- Debug: set true to trace each applied command in console.txt; false for release.
local DEBUG = false

-- WHY THIS HANDLER REFUSES TO RUN ANYWHERE BUT A REAL SERVER.
--
-- sendClientCommand LOOPS BACK IN SINGLE PLAYER. The player-aware overload routes through
-- SinglePlayerClient -> SinglePlayerServer, which triggers OnClientCommand locally
-- (SinglePlayerServer.java:198) -- so in single player a sent command WOULD reach this handler,
-- and since single player has exactly one bow it would un-nock a bow the client half has
-- already emptied, handing the player a second arrow out of nothing.
--
-- The client half is what actually prevents that: it sends only under isClient(). This guard is
-- the second lock on the same door, and it is cheap. Do not remove it on the grounds that the
-- client "already checks" -- that reasoning is exactly how the two halves drift apart.
--
-- isServer() returns GameServer.server verbatim (LuaManager.java:3921-3934), so it is true on a
-- dedicated server and false on an MP client, which is the split this needs.
local function onClientCommand(module, command, player, args)
    if module ~= RadArchery.ProneCommandModule then return end
    if command ~= RadArchery.ProneCommandName then return end
    if not isServer() then return end
    if player == nil then return end

    -- NOTHING FROM THE WIRE IS TRUSTED. args.bow is whatever the client chose to send, so it is
    -- checked against the registry rather than passed through. What a forged command would buy
    -- an attacker is having their OWN arrow taken off their OWN bow, so this is consistency
    -- rather than security -- but it is also what makes an out-of-date client visible in the
    -- log instead of silently mis-firing.
    local bowType = args and args.bow
    if type(bowType) ~= "string" or RadArchery.Bows[bowType] == nil then
        if DEBUG then
            print("[RadArchery] prone un-nock REJECTED: " .. tostring(bowType)
                .. " is not a known bow.")
        end
        return
    end

    -- The player must actually be holding that bow, and it must actually be nocked. Both drop
    -- the genuine case of a command arriving a tick after the player swapped or fired, which
    -- would otherwise hand back an arrow that was never on the string.
    local primary = player:getPrimaryHandItem()
    if primary == nil or primary.getType == nil or primary:getType() ~= bowType then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: player is not holding " .. bowType)
        end
        return
    end
    if not RadArchery.isNocked(primary) then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: " .. bowType .. " is already empty.")
        end
        return
    end

    -- The server's own view of the posture, not the client's word for it. LS keeps
    -- md.ret_lts_acostado up to date server-side through its own sync commands, and
    -- RadArchery.isProne reads it there. If LS is not installed on the server this is false and
    -- the command is refused -- which is correct: without LS nobody can be prone.
    if not RadArchery.isProne(player) then
        if DEBUG then
            print("[RadArchery] prone un-nock IGNORED: the server does not think "
                .. tostring(player:getUsername()) .. " is prone.")
        end
        return
    end

    RadArchery.unnockNow(player, primary)

    if DEBUG then
        print("[RadArchery] prone un-nock (server) " .. bowType .. " for "
            .. tostring(player:getUsername()))
    end
end

-- Removal by stored reference, never a boolean "already installed" guard. /reloadlua re-runs
-- this file, and a guard that made us skip would leave the previous closure registered
-- alongside the new one -- every prone would then return two arrows, on the server only, which
-- is precisely the kind of defect that survives single-player testing. Remove on an
-- unregistered listener is a no-op, so this is safe on first load.
--
-- /reloadlua takes a filename: /reloadlua "RadArcheryProneCommand.lua". A bare /reloadlua is a
-- silent no-op, and neither form reloads scripts, perks.txt or the sandbox options -- those
-- parse at startup only.
if RadArchery._proneCommandHook then
    Events.OnClientCommand.Remove(RadArchery._proneCommandHook)
    RadArchery._proneCommandHook = nil
end

RadArchery._proneCommandHook = onClientCommand
Events.OnClientCommand.Add(RadArchery._proneCommandHook)

if isServer() then
    print("[RadArchery] prone un-nock installed: a player going prone with a nocked bow has "
        .. "the arrow returned on the server's copy.")
end
```

- [ ] **Step 4: Run the audit to verify it passes**

```bash
python tools/prone-audit.py
```

Expected: `OK`.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/server/RadArcheryProneCommand.lua tools/prone-audit.py
git commit -m "feat(radarchery): return the arrow server-side when an archer goes prone

The server is the sole authority here, unlike muscle strain: unnockNow reaches
stowArrow, which instanceItems a real arrow, so an MP client that applied it
locally would conjure one the server never issued. The client sends; this
mutates; syncHandWeaponFields carries it back.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 5: The prone pose — the `Weapon` sentinel and its heartbeat

Implements spec §5 and §7. **This is the task the whole feature turns on.**

**Files:**
- Modify: `42/media/lua/client/RadArcheryNockedArrow.lua`
- Modify: `42/media/lua/shared/RadArcheryAnimVars.lua` (comment only)
- Modify: `tools/prone-audit.py`

**Interfaces:**
- Consumes: `RadArchery.isProne`, `RadArchery.ProneWeaponValue`, `RadArchery.ProneResyncMs`, `RadArchery.AnimVars.Weapon`.
- Produces: no new Lua API.

- [ ] **Step 1: Write the failing audit checks**

Add to `tools/prone-audit.py`, and register `check_weapon_sentinel(defects)` in `main()` after `check_command(defects)`:

```python
def check_weapon_sentinel(defects):
    """The Weapon sentinel, its heartbeat, and its falling edge.

    This is the check that protects the OBSERVER, and the observer is the only party who can
    see the bug it protects against. setVariable emits a VariableSync packet on EVERY call
    when the key is registered (IsoGameCharacter.java:13070-13072), not only when the value
    changes -- so an unconditional re-send is what bounds an observer's staleness. Converting
    it back into a compare-then-set is the obvious "optimisation" for a later reader, and it
    silently reopens the hole.
    """
    text = read(NOCKED_FILE, defects,
                "It is the sole owner of the Weapon anim variable.")
    if text is None:
        return

    if "RadArchery.ProneWeaponValue" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua never writes RadArchery.ProneWeaponValue. Without the "
            "sentinel a prone archer keeps Weapon == firearm and Lethal Stealth's "
            "LTS_Idle_prone_rifle wins, which IS the reported bug.")
    if '"radarcheryprone"' in text or "'radarcheryprone'" in text:
        defects.append(
            "RadArcheryNockedArrow.lua spells the sentinel as a literal. Use "
            "RadArchery.ProneWeaponValue -- the value lives once, in RadArcheryProne.lua.")

    if "RadArchery.ProneResyncMs" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua does not use RadArchery.ProneResyncMs. The prone Weapon "
            "write must be a timed heartbeat, not a one-shot.")
    if "getTimestampMs" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua does not read getTimestampMs "
            "(LuaManager.java:7870-7873). The heartbeat interval must be elapsed wall-clock "
            "milliseconds, not a frame count -- OnPlayerUpdate fires per frame, so a tick "
            "counter would make the packet rate track framerate instead of the guarantee.")

    # The heartbeat must not be change-guarded. Find the statement that writes the sentinel and
    # confirm it is not the consequent of a `getVariableString(...) ~= ...` test.
    for match in re.finditer(
            r"[^\n]*getVariableString[^\n]*~=[^\n]*\n(?:[^\n]*\n){0,2}?"
            r"[^\n]*setVariable\([^)]*ProneWeaponValue", text):
        defects.append(
            "RadArcheryNockedArrow.lua guards the prone Weapon write on the value having "
            "changed. setVariable only emits a VariableSync packet when it is CALLED, so a "
            "change-guard stops re-sending and leaves an observer whose engine recomputed "
            "Weapon locally (IsoGameCharacter.java:4155) watching a rifle forever. Invisible "
            "in single player, invisible to the person testing, visible only to a second "
            "player. Found near: {!r}".format(match.group(0).strip()[:120]))

    # The falling edge. Leaving the sentinel written after standing up fails every bow node's
    # `Weapon == firearm` gate and reverts the archer to vanilla animations.
    if "WEAPON_BOW" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua no longer defines WEAPON_BOW. Standing up must restore "
            "Weapon to \"firearm\", or all 19 bow nodes fail their gate.")


def check_anim_vars_documented(defects):
    """The sync-list file must name the second legal Weapon value."""
    path = LUA / "shared" / "RadArcheryAnimVars.lua"
    raw = path.read_text(encoding="utf-8") if path.is_file() else ""
    if "ProneWeaponValue" not in raw and "radarcheryprone" not in raw:
        defects.append(
            "RadArcheryAnimVars.lua does not document the prone Weapon value. That file is "
            "where the next reader looks to learn what may legally be written to Weapon, and "
            "its current text asserts the value sent is always one a remote would have "
            "computed anyway -- which this feature makes false on purpose.")
```

Register `check_anim_vars_documented(defects)` in `main()` too.

- [ ] **Step 2: Run it to make sure it fails**

```bash
python tools/prone-audit.py
```

Expected: FAIL with at least `never writes RadArchery.ProneWeaponValue` and the `RadArcheryAnimVars.lua` defect.

- [ ] **Step 3: Add the sentinel and heartbeat to the nocked-arrow handler**

In `42/media/lua/client/RadArcheryNockedArrow.lua`:

**3a.** Add the require, next to the existing ones:

```lua
require "RadArcheryProne"
```

**3b.** Below the `local NOCKED_VAR = ...` line, add the heartbeat state and function:

```lua
-- When we last WROTE the prone sentinel for each player, in getTimestampMs() milliseconds.
-- Per-player for the same split-screen reason as every other table in this mod's handlers.
local proneWrittenAt = {}

-- Write the prone Weapon sentinel, at most once per RadArchery.ProneResyncMs.
--
-- ============================ WHY THIS IS NOT COMPARE-THEN-SET ============================
-- Every other setVariable in this file is guarded on the value having changed, and this one
-- deliberately is not. Do not "tidy" it into line with the others.
--
-- setVariable emits a VariableSync packet when it is CALLED -- the branch is
-- `GameClient.client && this instanceof IsoPlayer && isLocalPlayer() && syncedVariables
-- .contains(key)` (IsoGameCharacter.java:13070-13072) -- and Weapon is in that set, registered
-- by lua/shared/RadArcheryAnimVars.lua. There is no "resend the current value" call.
--
-- Meanwhile every OTHER client recomputes Weapon on its own copy of this player at
-- IsoGameCharacter.java:4155 on any hand-item change, and the header above lists BaseAction
-- start/stop, save load and teleport as further triggers. Hand-item changes are mirrored here
-- and so heal within a tick. The others cannot be shown to be. With a change-guard, an
-- observer clobbered by one of them would never be corrected: our copy already reads the
-- sentinel, so we never call setVariable, so nothing is ever re-sent, and that player watches
-- a prone rifleman until they stand up.
--
-- An unconditional re-assert bounds that to RadArchery.ProneResyncMs from ANY cause, for one
-- small packet per second per prone archer. tools/prone-audit.py fails if a change-guard is
-- reintroduced.
--
-- Elapsed milliseconds rather than a tick count: OnPlayerUpdate fires per frame
-- (getTimestampMs is System.currentTimeMillis, LuaManager.java:7870-7873), so a frame counter
-- would make the packet rate track the player's framerate instead of the guarantee. A player
-- who has never been written gets the sentinel immediately, on the tick they go down.
local function proneResync(player)
    local now = getTimestampMs()
    local last = proneWrittenAt[player]
    if last ~= nil and now - last < RadArchery.ProneResyncMs then return end

    player:setVariable(WEAPON_VAR, RadArchery.ProneWeaponValue)
    proneWrittenAt[player] = now
    if DEBUG then
        print("[RadArchery] prone " .. WEAPON_VAR .. " -> " .. RadArchery.ProneWeaponValue)
    end
end
```

**3c.** Inside `sync(player)`, immediately after the existing `local claimable = ...` line, add:

```lua
    -- Lying down with a bow. The bow must stop reading as a firearm, so that every
    -- weapon-specific Lethal Stealth prone node fails its `Weapon == firearm` gate and LS's
    -- own UN-gated base wins instead -- LTS_Idle_prone on Bob_PronePosition rather than
    -- LTS_Idle_prone_rifle on Bob_AimProneRifle. That is the whole prone pose fix: no node of
    -- ours, no clip of ours, and no reference to an LS asset name.
    -- See planning/2026-08-24-prone-bow-design.md section 5.
    --
    -- Gated on `claimable` for the same reason the firearm override below is: if another mod
    -- owns the off-hand slot, the slot and the variable are not ours to touch. That case does
    -- not produce the reported bug anyway -- a foreign off-hand item makes
    -- WeaponType.getWeaponType report "handgun" (WeaponType.java:105-109, an identity check),
    -- so LS poses the player with its handgun prone node, not its rifle one.
    local prone = isBow(primary) and claimable and RadArchery.isProne(player)
```

**3d.** Still inside `sync(player)`, replace the existing `Weapon` force block. Find:

```lua
        if player:getVariableString(WEAPON_VAR) ~= WEAPON_BOW then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] forced " .. WEAPON_VAR .. " -> " .. WEAPON_BOW) end
        end
```

and replace it with:

```lua
        if not prone and player:getVariableString(WEAPON_VAR) ~= WEAPON_BOW then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] forced " .. WEAPON_VAR .. " -> " .. WEAPON_BOW) end
        end
```

(The prone case cannot normally reach this branch, because Task 3 un-nocks on going down and
this branch requires a nocked arrow — but the two run on different ticks, and a single frame
of `firearm` fighting the sentinel is exactly the flicker this guard removes.)

**3e.** Immediately before the final `NOCKED_VAR` block at the end of `sync`, add the prone
branch and its falling edge:

```lua
    -- The prone sentinel and its falling edge. Both live AFTER the branches above so they see
    -- the settled off-hand state, and both are the last word on WEAPON_VAR.
    if prone then
        proneResync(player)
    elseif proneWrittenAt[player] ~= nil then
        -- Standing up. The sentinel must be taken back explicitly: the engine recomputes
        -- Weapon only on hand-item changes, action start/stop, save load and teleport (see the
        -- header), so getting to your feet on its own would leave the sentinel written -- and
        -- then ALL 19 bow nodes fail their `Weapon == firearm` gate and the archer silently
        -- reverts to vanilla rifle animations. This is the exact defect class the mod's
        -- carve-outs exist to avoid, arrived at from the other direction.
        proneWrittenAt[player] = nil
        if isBow(primary) and claimable then
            player:setVariable(WEAPON_VAR, WEAPON_BOW)
            if DEBUG then print("[RadArchery] prone ended, " .. WEAPON_VAR .. " -> "
                .. WEAPON_BOW) end
        end
    end
```

- [ ] **Step 4: Document the second legal value in the sync-list file**

In `42/media/lua/shared/RadArcheryAnimVars.lua`, replace the `Weapon` entry's comment in the
`RadArchery.AnimVars` table:

```lua
    -- Vanilla's weapon-class variable. TWO values are legally written to it by this mod:
    --   "firearm"                   -- forced while our display arrow holds the off-hand
    --   RadArchery.ProneWeaponValue -- while prone with a bow, so that Lethal Stealth's
    --                                  weapon-specific prone nodes fail their gate and its
    --                                  un-gated weaponless base poses the archer instead
    -- Both are written by RadArcheryNockedArrow.lua, which is the sole owner of this key.
    -- See the note above, and planning/2026-08-24-prone-bow-design.md section 5.
    Weapon     = "Weapon",
```

And in the block comment above, replace the sentence

> It is a vanilla key; the value sent is what a remote would have computed anyway in every case except the nocked bow, which is the case we are correcting.

with

```
-- It is a vanilla key, and it is written with a value NO remote would ever compute in one case
-- on purpose: RadArchery.ProneWeaponValue, while prone with a bow (2026-08-24). That is not a
-- violation of the reasoning above but an application of it -- the whole point of registering
-- the key is that whatever this mod decides Weapon means reaches the machines doing the
-- drawing. What it does mean is that the sync is now load-bearing for the POSE as well as for
-- the grip: an unregistered Weapon would leave every observer of a prone archer looking at
-- Lethal Stealth's rifle prone node. See planning/2026-08-24-prone-bow-design.md section 7 for
-- why the prone write is an unconditional heartbeat rather than compare-then-set.
```

- [ ] **Step 5: Run the audits to verify they pass**

```bash
python tools/prone-audit.py
python tools/anim-var-sync-audit.py
python tools/nocked-arrow-audit.py
python tools/arrow-selection-audit.py
```

Expected: all `OK`. If `anim-var-sync-audit.py` fails on the new `setVariable` call, that is Task 7's job — note it and continue; it must be green by the end of Task 7.

- [ ] **Step 6: Commit**

```bash
git add 42/media/lua/client/RadArcheryNockedArrow.lua 42/media/lua/shared/RadArcheryAnimVars.lua tools/prone-audit.py
git commit -m "feat(radarchery): pose a prone archer neutrally instead of as a rifleman

While prone with a bow, Weapon carries a namespaced sentinel instead of
\"firearm\", so every weapon-specific Lethal Stealth prone node fails its gate
and LS's own un-gated base poses the character. No new node, no new clip, no
reference to an LS asset name.

The write is an unconditional ~1 Hz heartbeat, not compare-then-set: setVariable
only emits a VariableSync packet when called, so a change-guard would leave an
observer whose engine recomputed Weapon locally watching a rifle forever.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 6: Prove the pose offline against the real comparator

Implements spec §9. **This is the only check in the repo that can see the actual bug.**

**Files:**
- Modify: `tools/node-selection-audit.py`

**Interfaces:**
- Consumes: the `Weapon` sentinel value from Task 1.
- Produces: three new scenarios in the audit's scenario table.

- [ ] **Step 1: Read how scenarios are declared**

```bash
grep -n "def .*scenario\|SCENARIOS\|isFemale" tools/node-selection-audit.py | head -40
```

Read enough of the file to see the exact shape of one existing scenario entry — the variable
dict, the state, the expected winner, and how "we must NOT win" guards are expressed. The three
new scenarios must match that shape exactly; do not invent a parallel mechanism.

- [ ] **Step 2: Write the failing scenarios**

Add three scenarios, following the file's existing structure:

1. **`prone bow idle`** — state `idle`, variables: `ltsproneposition` true, `sneaking` false,
   `Weapon` = `radarcheryprone`, `RadArcheryRangedType` = `bow`, `isTurning90` false,
   `isTurningAround` false. **Expected winner: Lethal Stealth's `LTS_Idle_prone`** (the
   un-gated weaponless base). A RadArchery node winning here is a failure, and so is
   `LTS_Idle_prone_rifle` winning.

2. **`prone bow does not reach any rifle node`** — the same variables, asserted across the
   states `idle`, `aim`, `aim-strafe`, `strafe` and `ranged/firearm`: **no node whose name
   ends in `_rifle`, `Rifle_Prone`, or begins `LTS_ProneFirearm` may win.** These are
   structurally unreachable once aiming is blocked, so this is belt-and-braces — but it is
   cheap and it is what catches a future LS update that adds a gate we did not survey.

3. **`prone rifleman is unaffected`** — `ltsproneposition` true, `Weapon` = `firearm`,
   `RadArcheryRangedType` = `none`. **Expected winner: `LTS_Idle_prone_rifle`.** This is the
   regression guard: it proves the change costs Lethal Stealth's actual riflemen nothing.

Every scenario must run **twice, once with `isFemale` false and once true**, exactly as the
existing scenarios do, and a scenario whose winner merely **ties** a third-party node must fail
as loudly as one it loses — a tie is decided by mod load order, which is a coin flip.

Use `RadArchery.ProneWeaponValue`'s literal string `"radarcheryprone"` here; this is a Python
tool and cannot read the Lua constant, so add a comment naming
`42/media/lua/shared/RadArcheryProne.lua` as the source of truth and a check that the two agree:

```python
PRONE_FILE = ROOT / "42" / "media" / "lua" / "shared" / "RadArcheryProne.lua"
PRONE_WEAPON = "radarcheryprone"


def check_sentinel_matches_lua(defects):
    """This tool hardcodes the sentinel; RadArcheryProne.lua owns it. They must agree.

    If they drift, every prone scenario below silently tests a value the mod never writes and
    passes vacuously -- the worst outcome available, because it reports success.
    """
    text = PRONE_FILE.read_text(encoding="utf-8")
    found = re.search(r'RadArchery\.ProneWeaponValue\s*=\s*"([^"]*)"', text)
    if found is None:
        defects.append(
            "RadArcheryProne.lua does not define RadArchery.ProneWeaponValue, so the prone "
            "scenarios in this file are testing a value nothing writes.")
    elif found.group(1) != PRONE_WEAPON:
        defects.append(
            "PRONE_WEAPON in this file is {!r} but RadArcheryProne.lua writes {!r}. Every "
            "prone scenario below would pass vacuously."
            .format(PRONE_WEAPON, found.group(1)))
```

- [ ] **Step 3: Run it to confirm the scenarios are meaningful**

```bash
python tools/node-selection-audit.py
```

Two possible outcomes, and they need different responses:

- **It skips** (game not installed at `D:/SteamLibrary/steamapps/common/ProjectZomboid`) — then
  this task cannot be verified on this machine. **Say so explicitly in your report.** Do not
  claim the scenarios pass.
- **It runs** — the three new scenarios must pass. If scenario 1 or 3 fails, the failure is
  real: re-read the winner it reports against `.claude/rules/animation-nodes.md`'s comparator
  description before changing anything.

To confirm the scenarios are not vacuous, temporarily change `PRONE_WEAPON` to `"firearm"` and
re-run: scenario 1 must now FAIL (LS's `_rifle` node wins). Change it back and re-run: it must
pass. **Do not commit the temporary change.**

- [ ] **Step 4: Commit**

```bash
git add tools/node-selection-audit.py
git commit -m "test(radarchery): assert the prone bow pose against the real comparator

Three scenarios: a prone archer must land on Lethal Stealth's un-gated
weaponless prone node, must reach no _rifle prone node in any state, and a
prone rifleman must be entirely unaffected. Each runs with isFemale both ways,
and a tie fails as loudly as a loss.

Also checks that this tool's hardcoded sentinel still matches the one
RadArcheryProne.lua writes -- if they drift, every scenario passes vacuously.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 7: Bring the existing audits up to date

Implements spec §9 (the remaining two tools).

**Files:**
- Modify: `tools/anim-var-sync-audit.py`
- Modify: `tools/arrow-selection-audit.py`

**Interfaces:**
- Consumes: everything built so far.
- Produces: no API.

- [ ] **Step 1: Widen the `Weapon` expectation in the sync audit**

```bash
grep -n "Weapon\|setVariable" tools/anim-var-sync-audit.py | head -40
```

That tool resolves `setVariable` calls through three forms — a literal, `RadArchery.AnimVars.Key`
inline, and a local alias — and asserts every variable the mod writes *and* gates a node on is in
the sync list. It must now accept **two** legal values for `Weapon` rather than one, and must not
treat `RadArchery.ProneWeaponValue` as an unregistered variable **name** — it is a *value*.

Make the minimum change that keeps every existing check firing. If the tool asserts a specific
written value anywhere, add `radarcheryprone` beside `firearm` with a comment pointing at
`RadArcheryProne.lua` as the source of truth.

- [ ] **Step 2: Run it**

```bash
python tools/anim-var-sync-audit.py
```

Expected: `OK`.

- [ ] **Step 3: Add the fourth un-nock door to the nocking audit**

In `tools/arrow-selection-audit.py`, extend the door checks (they already cover the radial/`R`,
the rack key `x`, and unequip) with the prone door:

```python
PRONE_BLOCK = MEDIA / "lua" / "client" / "RadArcheryProneBlock.lua"
PRONE_COMMAND = MEDIA / "lua" / "server" / "RadArcheryProneCommand.lua"


def check_prone_door(defects):
    """The FOURTH way an arrow leaves a bow: the archer lies down.

    Listed here beside the other three because the invariant is the same for all of them --
    the arrow goes back through RadArchery.stowArrow, the ammo count reaches exactly 0, and
    the owning client is told. The prone door's own wiring is tools/prone-audit.py's job.
    """
    if not PRONE_BLOCK.is_file() or not PRONE_COMMAND.is_file():
        defects.append(
            "The prone un-nock door is missing a half. Both "
            "lua/client/RadArcheryProneBlock.lua and lua/server/RadArcheryProneCommand.lua "
            "must exist: the client cannot mutate the bow in MP and the server never sees the "
            "prone event.")
        return

    block = strip_comments(PRONE_BLOCK.read_text(encoding="utf-8"))
    command = strip_comments(PRONE_COMMAND.read_text(encoding="utf-8"))

    if "RadArchery.unnockNow" not in command:
        defects.append(
            "RadArcheryProneCommand.lua does not route through RadArchery.unnockNow, so the "
            "prone door does not share the destination decision with the other three and an "
            "archer wearing a quiver would not get the arrow back into it.")

    if "sendClientCommand" not in block:
        defects.append(
            "RadArcheryProneBlock.lua never sends the command, so on a server the arrow stays "
            "on a bow the player can neither fire nor un-nock -- Lethal Stealth blocks the "
            "un-nock timed action while prone.")

    # The client must not create the item. stowArrow instanceItem()s a real arrow.
    if re.search(r"^\s*RadArchery\.unnockNow", block, re.M) and "isClient" not in block:
        defects.append(
            "RadArcheryProneBlock.lua calls unnockNow with no isClient() split, which on an MP "
            "client conjures an arrow the server never issued.")
```

Register it in `main()`.

- [ ] **Step 4: Run everything**

```bash
python tools/arrow-selection-audit.py
python tools/anim-var-sync-audit.py
python tools/prone-audit.py
python tools/quiver-audit.py
python tools/nocked-arrow-audit.py
luajit tools/prone-test.lua
luajit tools/loaded-arrow-test.lua
```

Expected: all `OK`.

- [ ] **Step 5: Commit**

```bash
git add tools/anim-var-sync-audit.py tools/arrow-selection-audit.py
git commit -m "test(radarchery): teach the existing audits about the prone door

Weapon now has two legal values, and there is a fourth way an arrow leaves a
bow. Both tools would otherwise pass while the new path was unguarded.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 8: Negative-test the new audits

House rule: every audit in this repo has been negative-tested, and each check confirmed to fire.
An audit nobody has watched fail is a check that reports success.

**Files:** none committed. This task produces a report.

**Interfaces:**
- Consumes: `tools/prone-audit.py`, `tools/prone-test.lua`.
- Produces: a written confirmation that every check fires, recorded in the Task 9 rule file.

- [ ] **Step 1: Break each check in turn and confirm it fires**

For each row below: make the edit, run the command, confirm the **specific** defect message
appears, then `git checkout --` the file before the next row. Work in order; never leave two
breakages in place at once.

| # | Break this | Run | Must report |
|---|---|---|---|
| 1 | Delete `RET_LTS == nil or` from `RadArcheryProne.lua` | `python tools/prone-audit.py` | "does not guard on RET_LTS being nil" |
| 2 | Delete `RET_LTS.isPronePosition == nil` from the same guard | same | "builds RET_LTS incrementally across files" |
| 3 | Change `ProneWeaponValue` to `"firearm"` | same | "is a value real anim nodes gate on" |
| 4 | Add `RET_LTS.isPronePosition(player)` to `RadArcheryProneBlock.lua` | same | "names RET_LTS directly" |
| 5 | Delete the `setBannedAttacking` line | same | "the backstop is missing" |
| 6 | Delete the `setIgnoreAimingInput` line | same | "aiming is not suppressed" |
| 7 | Replace `RadArchery.ProneCommandName` with `"proneUnnock"` in the client half | same | "spells the command name as a literal" |
| 8 | Delete `if not isServer() then return end` from the server half | same | "sendClientCommand LOOPS BACK in single player" |
| 9 | Delete the `Events.OnClientCommand.Remove` block | same | "does not remove its previous listener" |
| 10 | Wrap the `proneResync` write in `if player:getVariableString(WEAPON_VAR) ~= RadArchery.ProneWeaponValue then ... end` | same | "guards the prone Weapon write on the value having changed" |
| 11 | Delete the `getTimestampMs` call, using a frame counter instead | same | "must be elapsed wall-clock milliseconds" |
| 12 | Delete the `elseif proneWrittenAt[player] ~= nil then` falling-edge branch, and the `WEAPON_BOW` local | same | "Standing up must restore Weapon" |
| 13 | Revert the `RadArcheryAnimVars.lua` comment | same | "does not document the prone Weapon value" |
| 14 | Delete `lua/shared/RadArcheryUnnock.lua` | `python tools/arrow-selection-audit.py` | "must live in lua/shared" |
| 15 | Restore the private `local function unnock` in `RadArcheryUnequip.lua` | same | "still defines its own local unnock()" |
| 16 | Delete `RadArcheryProneCommand.lua` | same | "missing a half" |
| 17 | Make `RadArchery.isProne` return `RET_LTS.isPronePosition(character)` unnormalised | `luajit tools/prone-test.lua` | "truthy non-boolean normalises to true" fails |

- [ ] **Step 2: Confirm the tree is clean**

```bash
git status --porcelain
```

Expected: empty. If not, you left a breakage in place — revert it.

- [ ] **Step 3: Re-run everything green**

```bash
python tools/prone-audit.py && python tools/arrow-selection-audit.py && luajit tools/prone-test.lua
```

Expected: three `OK`s.

- [ ] **Step 4: Record the result**

No commit here — the confirmation is written into `.claude/rules/lethal-stealth.md` in Task 9.
Carry the count forward: **17 negative tests, each check confirmed to fire.** If any row did
*not* fire, that check is broken — fix the check, re-run the row, and report the discrepancy.

---

### Task 9: The rules, and the CLAUDE.md index

Implements spec §10.

**Files:**
- Create: `.claude/rules/lethal-stealth.md`
- Modify: `.claude/rules/animation-variable-sync.md`
- Modify: `.claude/rules/animation-nodes.md`
- Modify: `.claude/rules/arrow-nocking.md`
- Modify: `CLAUDE.md`

**Interfaces:**
- Consumes: everything above.
- Produces: documentation. No code.

- [ ] **Step 1: Write the new rule file**

Create `.claude/rules/lethal-stealth.md`, with a frontmatter `paths:` block matching the style of
the sibling rules (see the top of `.claude/rules/animation-nodes.md`), scoped to
`42/media/lua/**/*.lua` and `tools/prone-audit.py`. It must record, each with its engine or LS
citation:

- **The one contact point.** `RadArchery.isProne` in `lua/shared/RadArcheryProne.lua`, and that
  `RET_LTS` may be named nowhere else. LS is optional; a direct call throws once a frame on every
  install without it, which is invisible on a dev box that has it.
- **`OnLTSProneAction` does not reach the server or any observer.** Both
  `LTSSyncProneStatesFromClient` and `LTSSyncProneStatesFromServer` call `setPronePosition` with
  `ignoreTriggerEvent = true`. Poll a rising edge instead.
- **LS blocks both of this mod's timed-action classes while prone.** Its
  `ISTimedActionQueue.add` override (`LTSProneTimedActionsController.lua`) denies anything absent
  from `RET_LTS.validTimedActionsOnPronePositionTypes`, and the default for an unlisted action is
  deny. Hence `RadArchery.unnockNow` rather than `RadArchery.unnock`.
- **LS never calls `addVariableToSyncList`.** It relays prone state through its own
  `sendClientCommand`/`sendServerCommand` pair, and the receiving client calls `setPronePosition`
  on its local copy of the remote player — which is why `ltsproneposition` is nevertheless present
  on every client for every prone player, and why this mod's `ltsproneposition == false`
  carve-outs work for observers.
- **LS's cp band is ≤ 100**, with 34 of its nodes at 10 — well under this mod's uniform 500.
- **Every LS `_rifle` prone node uses `x_extends`**, so per `animation-nodes.md` they
  `FileNotFound` at startup on a Linux dedicated server and never load there at all. Prone with
  any firearm already falls back to the weaponless pose on Linux servers, which is useful when
  reading bug reports: a player on such a server may never have seen this bug.
- **The audit and its negative testing.** `python tools/prone-audit.py`, and the sentence
  *"Seventeen negative tests were run against it; each check was confirmed to fire."*
- **What the audits cannot see.** Multiplayer. The observer view in particular — verify on a real
  server via `RadArcheryMPTest`, with a **second player watching**, before porting.

- [ ] **Step 2: Rewrite the `Weapon` justification**

In `.claude/rules/animation-variable-sync.md`, the section "The three variables, and why `Weapon`
is one of them" currently ends:

> The value sent is what a remote would have computed anyway in every case except the nocked bow, which is the case being corrected.

Replace that sentence. The new text must say that `Weapon` now carries **two** mod-written values
— `"firearm"` while the display arrow holds the off-hand, and `RadArchery.ProneWeaponValue` while
prone with a bow — that the second is a value no remote would ever compute, deliberately, and that
this makes the registration load-bearing for the **pose** as well as the grip. Add the heartbeat
rule as a bullet under **Traps**:

> **The prone `Weapon` write is an unconditional heartbeat, never compare-then-set.**
> `setVariable` emits a `VariableSync` packet when it is *called*; there is no "resend the current
> value". A change-guard therefore stops re-sending, and an observer whose engine recomputed
> `Weapon` locally (`IsoGameCharacter.java:4155`) watches a prone rifleman until the archer stands
> up. Invisible in single player, invisible to the person testing, visible only to a second
> player. `tools/prone-audit.py` fails on a reintroduced guard.

Also update the variable table in that file: `Weapon` is now set by `RadArcheryNockedArrow.lua`
for two distinct reasons, and `RadArcheryProneBlock.lua` is a new reader of prone state (though
not a writer of anim variables).

- [ ] **Step 3: Add the prone case to the node rules**

In `.claude/rules/animation-nodes.md`, under the carve-out discussion, add a short section
recording that **prone with a bow is solved by a variable, not a node**, that this was chosen over
shipping a node shadowing `LTS_Idle_prone_rifle` because that node would have had to name LS's
`Bob_PronePosition` clip — a dependency `anim-audit.py` structurally cannot check — and that the
approach is verified instead by three scenarios in `node-selection-audit.py`. State explicitly
that **no bow node was added or changed** for this feature, so a reader looking for a prone node
does not conclude one was lost.

- [ ] **Step 4: Add the fourth door**

In `.claude/rules/arrow-nocking.md`, add a section after "The unequip door" recording the prone
door: that going prone returns the arrow, that it routes through `RadArchery.stowArrow` like the
other three, that the **queued** un-nock cannot serve it because LS blocks the action outright,
and the client-sends/server-mutates split with the reason (`stowArrow` creates a real item).
Update the sentence that calls unequip "the third and last way an arrow comes back out of a bow"
— it is now the third of four.

- [ ] **Step 5: Update the CLAUDE.md index**

In `CLAUDE.md`:

1. Add two rows to the audit table, in the style of the existing rows:
   - `| `python tools/prone-audit.py` | prone-with-a-bow end to end (a direct RET_LTS call crashes every install WITHOUT Lethal Stealth) |`
   - `| `luajit tools/prone-test.lua` | `RadArchery.isProne` — above all, that it is inert without Lethal Stealth |`
2. Add one row to the "Detailed rules" table:
   - `| `lethal-stealth.md` | the Lethal Stealth integration surface — prone, and what its API does not reach |`
3. In the `node-selection-audit.py` row, no change is needed; its description already covers
   "node selection *with other anim mods installed*".

- [ ] **Step 6: Verify nothing regressed**

```bash
python tools/prone-audit.py && python tools/arrow-selection-audit.py && python tools/anim-var-sync-audit.py && python tools/node-selection-audit.py && luajit tools/prone-test.lua
```

Expected: all `OK` (or `node-selection-audit.py` skipping, reported as such).

- [ ] **Step 7: Commit**

```bash
git add .claude/rules/lethal-stealth.md .claude/rules/animation-variable-sync.md .claude/rules/animation-nodes.md .claude/rules/arrow-nocking.md CLAUDE.md
git commit -m "docs(radarchery): record the Lethal Stealth integration surface

The Weapon justification in animation-variable-sync.md is rewritten rather than
extended: the key now carries a value no remote would ever compute, on purpose,
which makes the registration load-bearing for the pose and not just the grip.

New lethal-stealth.md collects what LS's API does and does not reach -- the
prone event never gets to the server, its timed-action allowlist blocks both of
this mod's action classes, and its _rifle prone nodes x_extends themselves out
of existence on a Linux server.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_016CdZQJ5HhRAKthkZsWyUY1"
```

---

### Task 10: Single-player verification in the real game

**Files:** none.

**Interfaces:**
- Consumes: the whole feature.
- Produces: a report. Anything red here stops the port.

- [ ] **Step 1: Install and launch**

Symlink or copy the mod into `ProjectZomboid/mods/`, enable **RadArchery and Lethal Stealth
together**, and start a new sandbox game. There is no build step, but **scripts, `perks.txt`,
`sandbox-options.txt` and translations parse at startup only** — a full restart is required, and
`/reloadlua` will not do.

- [ ] **Step 2: Check the console for load errors**

```bash
tail -n 200 "$USERPROFILE/Zomboid/console.txt" | grep -i "radarchery\|error\|exception"
```

Expected: the `[RadArchery] prone un-nock installed:` line (it is printed on world load, so look
among the `WorldGen` warnings), and **no** stack traces.

- [ ] **Step 3: Walk the single-player matrix**

Spawn a bow, arrows and a quiver with the debug spawner (`` ` ``). Check each row and record the
result:

| Check | Expected |
|---|---|
| Stand, bow equipped, nock an arrow | Unchanged — nock plays, display arrow appears |
| Go prone (LS key) while nocked | Arrow returns to the **quiver**; bow reads empty; display arrow gone |
| Prone, bow in hand | Neutral prone pose — flat, arms in, **not** the rifle prone pose |
| Prone, press aim | Nothing. No draw, no aim reticle |
| Prone, press aim + attack | No shot, no arrow spent, no thwip |
| Prone, try to nock | LS refuses with its own "I can't do this" message |
| Prone, crawl around | Unchanged crawl animation |
| Stand back up | Aiming works, firing works, bow still empty |
| Nock again after standing | Works normally; display arrow returns |
| Prone with a **rifle** instead | Unchanged LS rifle prone pose, can still aim and fire |
| Prone with **no quiver** worn, nocked | Arrow returns to main inventory |
| Save, quit, reload while prone with a bow | State consistent; no console error |

- [ ] **Step 4: Verify the `Weapon` value directly**

The pose is the symptom; the variable is the mechanism. Confirm the mechanism rather than
inferring it — this codebase's rule is to count state, not to trust that a call worked. With the
debug console open, while prone with a bow:

```lua
getPlayer():getVariableString("Weapon")
```

Expected: `radarcheryprone`. Stand up and re-check: `firearm`.

- [ ] **Step 5: Report**

Report every row's actual result. **Do not proceed to Task 11 with any row red**, and do not
describe a row as passing that you did not actually run.

---

### Task 11: Port to the MP twin and test on a real server

Implements spec §11. **This is the only step that can see the bug this feature's hardest check
protects against.**

**Files:** the same file set, in `../RadArcheryMPTest`.

**Interfaces:**
- Consumes: the finished feature.
- Produces: a tested release candidate.

- [ ] **Step 1: Port every file to the twin**

Copy all files created or modified in Tasks 1–9 into `../RadArcheryMPTest`, preserving paths.
The two mods are byte-identical outside `parity-audit.py`'s `ALLOW` table (`mod.info`,
`42/mod.info`, `workshop.txt`, `tools/sync-workshop.ps1`, `.claude/settings.local.json`) — none of
which this feature touches, so **every** file ports verbatim.

- [ ] **Step 2: Confirm parity**

```bash
cd /c/Users/cwand/Zomboid/mods/RadArchery && python tools/parity-audit.py
```

Expected: `OK`. Any file reported as differing or new-on-one-side is a missed port.

- [ ] **Step 3: Run the twin's own audits**

```bash
cd /c/Users/cwand/Zomboid/mods/RadArcheryMPTest
python tools/prone-audit.py && python tools/arrow-selection-audit.py && python tools/anim-var-sync-audit.py && python tools/node-selection-audit.py && luajit tools/prone-test.lua
```

Expected: all `OK`.

- [ ] **Step 4: Test on a real server, with a second player watching**

**Disable RadArchery. Enable RadArcheryMPTest and Lethal Stealth.** The two mods define the same
`Base.*` item IDs and the same Lua globals and must never be enabled together.

Start a dedicated server, join with **two** clients. With player A holding a bow and player B
watching:

| Check | Watched by | Expected |
|---|---|---|
| A goes prone with a bow | **B** | B sees the neutral prone pose, not a rifle |
| A stays prone for 60+ seconds | **B** | Pose stays correct — this is the heartbeat |
| A goes prone while nocked | A and B | Arrow lands in A's quiver on the **server's** copy; A's display arrow clears within a moment |
| A presses aim + attack while prone | A and B | No shot, no arrow spent, on either screen |
| B walks out of range and back | **B** | Pose still correct on return (`GameServer.setCustomVariables`) |
| B disconnects and rejoins while A is prone | **B** | Pose correct from the moment A renders |
| A stands up | A and B | Both see normal bow stance; A can aim and fire |
| A relogs while prone with a bow | A and B | Bow still empty, pose correct, no duplicate arrow |
| A goes prone with a **rifle** | A and B | Unchanged LS rifle prone pose on both screens |

**The duplicate-arrow check is the one to be most careful about.** Count the arrows in A's quiver
before and after going prone — before: *n*, after: *n* + 1, never *n* + 2. Counting is the check;
"it looked right" is not.

- [ ] **Step 5: Report, then port back if anything changed**

If any fix was needed in the twin, port it back to `RadArchery`, re-run `parity-audit.py` from
both trees, and re-run every audit in both. Report the full matrix result — every row, with its
actual outcome, and any row not run said plainly.

---

## Self-Review

**Spec coverage.** §1 (diagnosis) is background, no task. §2 (decisions) → Tasks 3, 5. §3 (prone
detection) → Task 1. §4 (blocking the shot) → Task 3. §5 (the pose) → Task 5. §6 (the nocked
arrow) → Tasks 2, 3, 4. §7 (the observer guarantee) → Task 5 steps 3b/3e, Task 8 rows 10–11, Task
11 step 4. §8 (files) → the File Structure table. §9 (audits) → Tasks 3, 4, 5, 6, 7, 8. §10 (rules)
→ Task 9. §11 (testing) → Tasks 0, 10, 11.

**Type consistency.** `RadArchery.isProne(character) -> boolean` (Task 1), `RadArchery.isNocked(bow)
-> boolean` and `RadArchery.unnockNow(character, bow) -> boolean` (Task 2) are the only new Lua
functions, and every later task calls them by exactly those names. The four constants are spelled
identically in Tasks 1, 3, 4, 5 and in both audits. `WEAPON_VAR`, `WEAPON_BOW`, `DEBUG`, `isBow`,
`sync` and `claimable` are pre-existing names in `RadArcheryNockedArrow.lua` and Task 5 uses them
as they already are.

**Known non-obvious ordering.** Task 5's `prone` local must be computed after `claimable` (it
reads it) and before the `wantType and claimable` branch (which now tests it). Task 7 may
temporarily fail while Task 5 is committed and Task 7 is not; Task 5 step 5 says so explicitly.
