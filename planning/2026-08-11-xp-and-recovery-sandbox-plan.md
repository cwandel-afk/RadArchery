# RadArchery Feedback Round Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the three issues reported after RadArchery v1.0 shipped — Archery XP never awarded, arrow recovery chance not configurable, and bow icons rendering giant and in the wrong slot on the vanilla hotbar.

**Architecture:** Three independent changes to an existing Build 42 Project Zomboid mod. (1) The Archery XP award moves from `OnWeaponHitCharacter` to `OnHitZombie` and drops an ambiguous overloaded-static guard. (2) Three new integer sandbox options are read through one new accessor in the shared registry, with the existing registry values kept as fallbacks. (3) Eighteen icon PNGs are downsampled to 32×32, the size the vanilla hotbar's unscaled draw arithmetic requires.

**Tech Stack:** Lua 5.1 (Kahlua, in-game) · Project Zomboid B42 script files (`.txt`) · JSON translations · Python 3 for offline audits · LuaJIT for offline Lua tests · PowerShell 5.1 + `System.Drawing` for image resizing.

## Global Constraints

- **Repo root for all paths:** `C:\Users\cwand\Zomboid\mods\RadArchery`. Every relative path in this plan is from there.
- **There is no build step and no automated test harness.** Verification is offline audit scripts plus manual in-game checks.
- **`perks.txt`, `sandbox-options.txt`, all `.txt` item scripts and all translation JSONs load at game STARTUP ONLY.** `/reloadlua` does not re-read any of them. Every in-game check of those needs a full game restart.
- **A bare `/reloadlua` is a silent no-op.** It requires a filename: `/reloadlua "RadArcheryBow.lua"`. `/reloadalllua` re-runs every loaded file.
- **`lua/server/` files execute on world load, not at the main menu.** Their `print` output appears in `%USERPROFILE%\Zomboid\console.txt` among the `WorldGen` warnings, not near the mod-load lines.
- **Never reference, read, or copy anything from the GaelGunStore mod.**
- **PowerShell here is 5.1.** `&&` and `||` are parser errors — use `;` or `if ($?) { }`.
- **Do not invoke `C:\Windows\system32\convert.exe`.** It is the Windows FAT-conversion utility, not ImageMagick. Neither ImageMagick nor PIL is installed.
- **Tooling paths confirmed present:** `python` (3.12), `luajit`, `powershell`.
- **Commit style:** conventional commits scoped `radarchery`, e.g. `fix(radarchery): ...`. End every commit message with `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>`.
- **Source of truth for this work:** `planning/2026-08-11-xp-and-recovery-sandbox-design.md` (commits `c289b45`, `3c7e832`).

---

### Task 1: Archery XP awards on every arrow that connects with a zombie

The award currently sits on `OnWeaponHitCharacter` and is guarded by `IsoPlayer.isLocalPlayer(wielder)`. That static is overloaded at the same arity on `(IsoGameCharacter)` (`IsoPlayer.java:6552`) and `(Object)` (`:6556`) — the same Kahlua dispatch shape that silently broke `ItemContainer.AddItem` in this mod before. Moving to `OnHitZombie` also changes the semantics from "every arrow that damages" to "every arrow that connects", which is what players asked for.

**Files:**
- Modify: `tools/archery-skill-audit.py` (add `XP_FILE` constant, `check_xp_hook`, and its `main()` call)
- Modify: `42/media/lua/server/RadArcheryXP.lua:157-211`

**Interfaces:**
- Consumes: `RadArchery.Bows` and `Perks.Archery`, both already used by this file.
- Produces: `RadArchery._xpHitHook` (the stored listener reference, replacing `RadArchery._xpDamageHook`). Nothing else in the mod reads it; it exists so re-running the file can remove its own previous listener.

- [ ] **Step 1: Write the failing check**

Add to `tools/archery-skill-audit.py`, immediately after the `REGISTRY_FILE` constant near the top of the file:

```python
XP_FILE = MEDIA / "lua" / "server" / "RadArcheryXP.lua"
```

Then add this function immediately before `def main():`

```python
def check_xp_hook(defects):
    """The Archery award must sit on OnHitZombie and must not use the ambiguous static.

    Both of these are regressions that are SILENT in game, which is why they are checked
    statically rather than left to play-testing:

      * OnWeaponHitCharacter fires from inside IsoGameCharacter.Hit (:6784), i.e. only
        for hits that actually resolve damage. OnHitZombie fires at the top of
        IsoZombie.Hit (:1363), before super.Hit and before avoidDamage / noDamage / the
        WeaponHitCharacter hook can zero the hit. Only the latter means "connected".
      * IsoPlayer.isLocalPlayer is overloaded at the same arity on (IsoGameCharacter)
        (IsoPlayer.java:6552) and (Object) (:6556). That is the same Kahlua overload
        shape that made ItemContainer.AddItem silently add nothing here -- no exception,
        no console output. The instance isLocalPlayer() (:6538) is arity-0 with one
        declaration and is absent from IsoGameCharacter, so it cannot be mis-dispatched.
    """
    if not XP_FILE.exists():
        defects.append("MISSING {} -- bow hits would train Aiming instead of Archery, "
                       "and no Archery XP would ever be awarded.".format(XP_FILE))
        return

    # Check the CODE, not the prose documenting it. RadArcheryXP.lua deliberately NAMES
    # the static IsoPlayer.isLocalPlayer(x) in a comment in order to warn against it, so a
    # raw substring search over the whole file would match that warning and fail forever.
    # Lua line comments run from '--' to end of line, and this file uses no --[[ ]] blocks.
    # A '--' inside a string literal would be stripped too; there is none here, and that
    # imprecision can only ever cause a false PASS on a pathological string, never a false
    # FAIL that blocks work.
    text = re.sub(r"--[^\n]*", "", XP_FILE.read_text(encoding="utf-8"))

    if "Events.OnHitZombie.Add(" not in text:
        defects.append("RadArcheryXP.lua never calls Events.OnHitZombie.Add(). The award "
                       "must sit on OnHitZombie, which fires at IsoZombie.java:1363 before "
                       "super.Hit and therefore before any damage gating -- that is what "
                       "makes 'the arrow connected' the trigger.")

    if "Events.OnWeaponHitCharacter.Add(" in text:
        defects.append("RadArcheryXP.lua still calls Events.OnWeaponHitCharacter.Add(). "
                       "That event fires only for hits that resolve damage, and sits after "
                       "the avoidDamage check at IsoGameCharacter.java:6786-6790. Registering "
                       "on it alongside OnHitZombie would also double every award.")

    if "IsoPlayer.isLocalPlayer(" in text:
        defects.append("RadArcheryXP.lua calls the STATIC IsoPlayer.isLocalPlayer(x), which "
                       "is overloaded at the same arity on (IsoGameCharacter) and (Object) "
                       "(IsoPlayer.java:6552, :6556). Kahlua overload dispatch across a "
                       "single argument is exactly what silently broke ItemContainer.AddItem "
                       "in this mod. Use the arity-0 instance method: "
                       "wielder.isLocalPlayer and wielder:isLocalPlayer().")

    if "RadArchery._xpHitHook" not in text:
        defects.append("RadArcheryXP.lua does not store its listener as "
                       "RadArchery._xpHitHook. Removal must be by stored reference, never a "
                       "boolean guard: /reloadlua re-runs this file, and a guard that made "
                       "it skip would leave the old closure registered and double the award.")
```

And register it in `main()`, after the `check_sandbox_translation(defects)` line:

```python
    check_xp_hook(defects)
```

- [ ] **Step 2: Run the audit to verify it fails**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py
```

Expected: `FAIL` with **four** defects — no `Events.OnHitZombie.Add(`, still calls `Events.OnWeaponHitCharacter.Add(`, still calls the static `IsoPlayer.isLocalPlayer(`, and no `RadArchery._xpHitHook`.

If it reports `OK`, the check was not wired into `main()`. Fix that before continuing.

- [ ] **Step 3: Replace the explanatory comment block**

In `42/media/lua/server/RadArcheryXP.lua`, replace the whole comment block that currently begins `-- WHY THE AWARD IS NOT ON OnWeaponHitXp.` and ends `-- the right side to err on given the bug this replaces.` (lines 157-187) with:

```lua
-- WHY THE AWARD IS ON OnHitZombie.
--
-- Not OnWeaponHitXp: that event does not fire for every arrow that damages a zombie. When
-- the hit-chance roll fails, CombatManager does NOT skip the hit -- with
-- FirearmUseDamageChance at its default of 2 (SandboxOptions.java:247) and the target a
-- zombie, the `continue` at CombatManager.java:728-734 is bypassed and
-- `ignoreHitCountDamage` is set instead. The engine still calls hitObject.Hit(...) at :1101
-- with the damage intact (`bIgnoreDamage |= ignoreHitCountDamage` does not happen until
-- :1177, far too late to spare the target), while the XP trigger at :1109 is gated on
-- `!ignoreHitCountDamage` and is skipped. So a bow shot that fails the roll kills the zombie
-- and awards nothing.
--
-- Not OnWeaponHitCharacter either, which is where this award lived until 2026-08-11. It is
-- triggered from inside IsoGameCharacter.Hit (:6784), which is past damage resolution and
-- immediately before the avoidDamage check and the "WeaponHitCharacter" Lua hook
-- (:6786-6790), either of which can still zero the hit. It means "damaged", not "connected".
--
-- OnHitZombie is triggered at the very top of IsoZombie.Hit (IsoZombie.java:1363), one line
-- before `wielder.setLastHitCharacter(this)` and three before the `super.Hit(...)` that
-- resolves damage and can kill. Nothing gates it but the tutorial-immortal early return. It
-- is the literal "an arrow connected with this zombie" signal, which is what players asked
-- for, and it is the same event RadArcheryBow.lua uses for arrow recovery -- confirmed
-- firing in game on 2026-08-09, so we know it reaches bow-on-zombie hits in this mod.
--
-- SCOPE IS ZOMBIES ONLY, deliberately. Bow hits on animals and NPCs no longer train
-- Archery. Adding OnWeaponHitCharacter back for the non-zombie case would reintroduce a
-- second award path needing de-duplication against this one, for no reported benefit.
--
-- Three guards, each load-bearing:
--   * isBow -- the event fires for every weapon in the game.
--   * wielder:isLocalPlayer() -- see the note at the guard itself. addXp takes an IsoPlayer
--     (LuaManager.java:9893) and there is no skill panel behind anyone else.
--   * isDoShove -- shoving with a bow in hand still routes through Hit() with the bow as
--     the weapon (CombatManager.java:1179-1181), and a shove is not archery.
```

- [ ] **Step 4: Replace `installDamageHook` and its call site**

In the same file, replace the entire `local function installDamageHook() ... end` block and the trailing `installDamageHook()` call (lines 188-211, i.e. everything from `local function installDamageHook()` to the end of the file) with:

```lua
local function installHitHook()
    if Perks.Archery == nil then
        print("[RadArchery] Archery award NOT installed: Perks.Archery is nil, so "
            .. "42/media/perks.txt failed to parse. Bow hits award no Archery XP.")
        return
    end

    -- Same remove-by-stored-reference discipline as install(), and for the same reason: a
    -- boolean guard would leave a stale closure registered after /reloadlua and double
    -- every award. Remove on an unregistered listener is a no-op.
    if RadArchery._xpHitHook then
        Events.OnHitZombie.Remove(RadArchery._xpHitHook)
        RadArchery._xpHitHook = nil
    end

    -- Dev-loop insurance only. A /reloadlua in a session that had already loaded the
    -- pre-2026-08-11 version of this file leaves that version's listener registered on
    -- OnWeaponHitCharacter, and both would then fire. Harmless on a fresh game.
    if RadArchery._xpDamageHook then
        Events.OnWeaponHitCharacter.Remove(RadArchery._xpDamageHook)
        RadArchery._xpDamageHook = nil
    end

    -- ARGUMENT ORDER: OnHitZombie passes (zombie, wielder, bodyPart, weapon) -- the ZOMBIE
    -- FIRST -- not OnWeaponHitCharacter's (wielder, victim, weapon, damage). Transcribing
    -- the old order onto this event fails SILENTLY: isBow(bodyPart) simply returns false,
    -- the award never fires, and nothing appears in console.txt. That is the exact class of
    -- failure this rewrite exists to fix, so do not "tidy" these parameter names.
    RadArchery._xpHitHook = function(zombie, wielder, bodyPart, weapon)
        if not isBow(weapon) then return end
        -- INSTANCE isLocalPlayer(), never the static IsoPlayer.isLocalPlayer(x). That
        -- static is overloaded at the same arity on (IsoGameCharacter) (IsoPlayer.java:6552)
        -- and (Object) (:6556) -- the same Kahlua overload shape that made
        -- ItemContainer.AddItem silently add nothing here, with no exception and nothing in
        -- console.txt. The instance method is arity-0 with a single declaration (:6538) and
        -- is not declared on IsoGameCharacter at all, so a zombie or NPC wielder falls out
        -- on the nil check before any call is dispatched.
        if not (wielder and wielder.isLocalPlayer and wielder:isLocalPlayer()) then return end
        if wielder.isDoShove and wielder:isDoShove() then return end
        awardArchery(wielder, 1)
    end

    Events.OnHitZombie.Add(RadArchery._xpHitHook)
    print("[RadArchery] Archery award installed on OnHitZombie: every arrow that connects "
        .. "with a zombie awards Archery XP.")
end

install()
installHitHook()
```

- [ ] **Step 5: Verify the Lua still parses**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && luajit -e "assert(loadfile('42/media/lua/server/RadArcheryXP.lua')); print('parses OK')"
```

Expected: `parses OK`. A syntax error prints the offending line number — fix it before continuing. (This only checks syntax; the file cannot be *executed* outside the game because it references engine globals.)

- [ ] **Step 6: Run the audit to verify it passes**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py
```

Expected: `OK`.

- [ ] **Step 7: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/lua/server/RadArcheryXP.lua RadArchery/tools/archery-skill-audit.py
git commit -m "fix(radarchery): award Archery XP on every arrow that connects

The award sat on OnWeaponHitCharacter behind a guard calling the STATIC
IsoPlayer.isLocalPlayer(wielder), which is overloaded at the same arity on
(IsoGameCharacter) and (Object) -- the same Kahlua dispatch shape that
silently broke ItemContainer.AddItem here before. No shipped player has
ever received Archery XP: the award landed before the v1.0 release commit.

Move it to OnHitZombie, which fires at the top of IsoZombie.Hit before
super.Hit and before avoidDamage can zero the hit, so every arrow that
connects pays -- not only ones that resolve damage. Guard with the arity-0
instance isLocalPlayer(), which is absent from IsoGameCharacter and so
cannot be mis-dispatched. Log on install; the dead award survived a whole
release partly because this hook printed nothing on any path.

Scope is zombies only, deliberately: animals and NPCs no longer train
Archery.

archery-skill-audit.py now fails on any of these regressions.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: Declare the three per-arrow recovery sandbox options

Data layer only — the options, their translations, and the registry keys that bind them. Nothing reads them yet; Task 3 wires them in.

**Files:**
- Modify: `tools/archery-skill-audit.py` (add `bow_arrow_rows`, `check_recovery_options`, and its `main()` call)
- Modify: `42/media/sandbox-options.txt` (append three option blocks)
- Modify: `42/media/lua/shared/Translate/EN/Sandbox.json` (seven new keys)
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua:20-24` (add `sandboxKey` to each `BowArrows` row)

**Interfaces:**
- Consumes: nothing from Task 1.
- Produces: `RadArchery.BowArrows[*].sandboxKey` — a string holding the sandbox option's shortName (`"CarvedArrowRecovery"`, `"TippedCarvedArrowRecovery"`, `"HuntingArrowRecovery"`). Task 3's `RadArchery.getRecoverChance` indexes `SandboxVars.RadArchery` with it.

- [ ] **Step 1: Write the failing check**

Add to `tools/archery-skill-audit.py`, immediately after the existing `lua_table_rows` function:

```python
def bow_arrow_rows(text):
    """RadArchery.BowArrows -> {"carved": {"recoverChance": "15", "sandboxKey": "..."}, ...}.

    lua_table_rows() captures numeric values only ([-\\d.]+), so it silently drops
    sandboxKey, ammoType and item. This variant captures quoted strings as well.
    """
    match = re.search(r"RadArchery\.BowArrows\s*=\s*\{(.*?)\n\}", text, flags=re.S)
    if match is None:
        return None
    rows = {}
    for name, body in re.findall(r"(\w+)\s*=\s*\{([^}]*)\}", match.group(1)):
        row = dict(re.findall(r"(\w+)\s*=\s*([-\d.]+)", body))
        row.update(dict(re.findall(r'(\w+)\s*=\s*"([^"]*)"', body)))
        rows[name] = row
    return rows
```

Then add this function immediately before `def main():`

```python
def check_recovery_options(defects):
    """The per-arrow recovery sandbox options. Every failure here is silent in game.

      * CustomIntegerSandboxOption.parse returns null unless min, max AND default are all
        present, and the option is then dropped with only a debug-log warning. Lua reads
        nil, RadArchery.getRecoverChance falls back to the registry, and the slider
        appears to do nothing.
      * Without page = RadArchery the option still registers, but
        ServerSettingsScreen.lua:5135 skips any custom option whose getPageName() is nil,
        so no row is drawn at all.
      * A default that has drifted from the registry's recoverChance means a fresh game
        silently plays at a different rate than the fallback path documents.
    """
    if not REGISTRY_FILE.exists() or not SANDBOX_FILE.exists():
        return                      # already reported by check_sandbox / check_scaling

    rows = bow_arrow_rows(REGISTRY_FILE.read_text(encoding="utf-8"))
    if rows is None:
        defects.append("RadArcheryRegistry.lua has no 'RadArchery.BowArrows = { ... }' table.")
        return

    sandbox = strip_comments(SANDBOX_FILE.read_text(encoding="utf-8"))
    try:
        translations = json.loads(SANDBOX_JSON.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        translations = {}           # already reported by check_sandbox_translation

    if "Sandbox_RadArchery" not in translations:
        defects.append("{} has no 'Sandbox_RadArchery' key -- the new sandbox page's TAB "
                       "would render that raw key, because ServerSettingsScreen.lua:5148 "
                       "resolves a page title with getText(\"Sandbox_\" .. page.name)."
                       .format(SANDBOX_JSON))

    for arrow, row in sorted(rows.items()):
        key = row.get("sandboxKey")
        if not key:
            defects.append("RadArchery.BowArrows.{} has no sandboxKey, so "
                           "RadArchery.getRecoverChance can only ever return the registry "
                           "default for it and its slider would do nothing.".format(arrow))
            continue

        option = "option RadArchery.{}".format(key)
        body = block_body(sandbox, option)
        if body is None:
            defects.append("sandbox-options.txt has no '{}' block, so "
                           "SandboxVars.RadArchery.{} is nil.".format(option, key))
            continue

        values = block_values(body)
        if values.get("type") != "integer":
            defects.append("{} type is {!r}, expected 'integer'."
                           .format(option, values.get("type")))
        for field_name in ("min", "max", "default"):
            if field_name not in values:
                defects.append("{} is missing {!r}. CustomIntegerSandboxOption.parse "
                               "returns null unless min, max and default are ALL present, "
                               "and the option is then dropped with only a debug-log "
                               "warning.".format(option, field_name))
        if values.get("page") != "RadArchery":
            defects.append("{} has page={!r}, expected 'RadArchery'. "
                           "ServerSettingsScreen.lua:5135 only adds a custom option to the "
                           "settings screen when getPageName() is non-nil."
                           .format(option, values.get("page")))
        if values.get("min") != "0" or values.get("max") != "100":
            defects.append("{} is min={!r} max={!r}, expected 0 and 100 -- the value is "
                           "rolled against ZombRand(100) in RadArcheryBow.lua."
                           .format(option, values.get("min"), values.get("max")))

        expected = row.get("recoverChance")
        if values.get("default") != expected:
            defects.append("{} default is {!r} but RadArchery.BowArrows.{}.recoverChance "
                           "is {!r}. They must match: recoverChance is the fallback used "
                           "whenever the option is unreadable, so drift means a fresh game "
                           "and a fallback game play at different rates."
                           .format(option, values.get("default"), arrow, expected))

        for suffix in ("", "_tooltip"):
            tkey = "Sandbox_{}{}".format(key, suffix)
            if tkey not in translations:
                defects.append("{} has no {!r} key -- that settings row would render the "
                               "raw key string.".format(SANDBOX_JSON, tkey))
```

And register it in `main()`, after the `check_xp_hook(defects)` line added in Task 1:

```python
    check_recovery_options(defects)
```

- [ ] **Step 2: Run the audit to verify it fails**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py
```

Expected: `FAIL` with four defects — a missing `Sandbox_RadArchery` key, plus one "has no sandboxKey" per arrow (carved, tipped, hunting).

- [ ] **Step 3: Append the three option blocks**

Append to the end of `42/media/sandbox-options.txt`:

```
/* Per-arrow recovery chance, as a percent. Read by RadArchery.getRecoverChance in
   lua/shared/RadArcheryRegistry.lua and rolled in lua/client/RadArcheryBow.lua.

   'min', 'max' AND 'default' are all mandatory. CustomIntegerSandboxOption.parse returns
   null unless all three are present, and the option is then dropped with only a debug-log
   warning -- in game, indistinguishable from a slider that does nothing.

   'page = RadArchery' creates a NEW settings tab. ServerSettingsScreen.lua:5136-5145 adds
   any custom option with a non-nil page name to the matching page, creating the page when
   it does not exist, and the single-player new-game screen builds from the same table
   (SandboxOptions.lua:530) so no separate wiring is needed for SP. The tab's own label is
   getText("Sandbox_RadArchery") (ServerSettingsScreen.lua:5148), so Translate/EN/Sandbox.json
   must carry that key too or the tab shows the raw string.

   Each row's label is Translator.getText("Sandbox_" + shortName), where shortName is the
   segment after the dot (SandboxOptions.java:1341-1342, :1367). The tooltip key is
   "Sandbox_<shortName>_tooltip" and must NOT restate the range: getTooltip() already
   appends Sandbox_MinMaxDefault with min, max and default filled in.

   The id before the dot is the Lua table name -- SandboxVars.RadArchery.<shortName>
   (IntegerSandboxOption.toTable). MultiplierConfig.Archery above deliberately stays on the
   'Character' page beside the vanilla XP multipliers; this mod having options on two pages
   is correct, not drift.

   The defaults mirror RadArchery.BowArrows[*].recoverChance in RadArcheryRegistry.lua,
   which is also the fallback when an option cannot be read. tools/archery-skill-audit.py
   fails on any drift between the two. */

option RadArchery.CarvedArrowRecovery
{
    type    = integer,
    min     = 0,
    max     = 100,
    default = 15,
    page    = RadArchery,
}

option RadArchery.TippedCarvedArrowRecovery
{
    type    = integer,
    min     = 0,
    max     = 100,
    default = 35,
    page    = RadArchery,
}

option RadArchery.HuntingArrowRecovery
{
    type    = integer,
    min     = 0,
    max     = 100,
    default = 90,
    page    = RadArchery,
}
```

- [ ] **Step 4: Add the seven translation keys**

Replace the entire contents of `42/media/lua/shared/Translate/EN/Sandbox.json` with:

```json
{
    "HEADER_Sandbox_EN_RadArchery": "RadArchery",
    "Sandbox_Archery": "Archery Multiplier",
    "Sandbox_Archery_tooltip": "Multiplies the XP gained in the Archery skill from landing bow hits.",
    "Sandbox_RadArchery": "RadArchery",
    "Sandbox_CarvedArrowRecovery": "Carved Arrow Recovery",
    "Sandbox_CarvedArrowRecovery_tooltip": "Percent chance a Carved Arrow survives hitting a zombie and lodges in the body, to be recovered by looting the corpse.",
    "Sandbox_TippedCarvedArrowRecovery": "Tipped Carved Arrow Recovery",
    "Sandbox_TippedCarvedArrowRecovery_tooltip": "Percent chance a Tipped Carved Arrow survives hitting a zombie and lodges in the body, to be recovered by looting the corpse.",
    "Sandbox_HuntingArrowRecovery": "Carbon Hunting Arrow Recovery",
    "Sandbox_HuntingArrowRecovery_tooltip": "Percent chance a Carbon Hunting Arrow survives hitting a zombie and lodges in the body, to be recovered by looting the corpse."
}
```

- [ ] **Step 5: Add `sandboxKey` to each registry row**

In `42/media/lua/shared/RadArcheryRegistry.lua`, replace the `RadArchery.BowArrows` table (lines 20-24) with:

```lua
RadArchery.BowArrows = {
    carved  = { ammoType = "radarchery:carved_arrow",        item = "Base.CarvedArrow",        recoverChance = 15, sandboxKey = "CarvedArrowRecovery",       minBonus = 0.00, maxBonus = 0.00, nockedDisplay = "Base.NockedArrowCarved" },
    tipped  = { ammoType = "radarchery:tipped_carved_arrow", item = "Base.TippedCarvedArrow",  recoverChance = 35, sandboxKey = "TippedCarvedArrowRecovery", minBonus = 0.15, maxBonus = 0.25, nockedDisplay = "Base.NockedArrowCarved" },
    hunting = { ammoType = "radarchery:hunting_arrow",       item = "Base.CarbonHuntingArrow", recoverChance = 90, sandboxKey = "HuntingArrowRecovery",      minBonus = 0.30, maxBonus = 0.50, nockedDisplay = "Base.NockedArrowHunting" },
}
```

Then update the field documentation directly above it — replace the `--   recoverChance -> ...` line with:

```lua
--   recoverChance -> DEFAULT % chance the fired arrow survives a zombie hit and lodges in
--                    the body. Players override it per arrow in the sandbox options; this
--                    value is the option's default AND the fallback used whenever the
--                    option cannot be read. See RadArchery.getRecoverChance below.
--   sandboxKey    -> shortName of this arrow's sandbox option, i.e. the key under
--                    SandboxVars.RadArchery. Must match an `option RadArchery.<key>` block
--                    in 42/media/sandbox-options.txt -- run tools/archery-skill-audit.py.
```

- [ ] **Step 6: Run the audit to verify it passes**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/archery-skill-audit.py
```

Expected: `OK`.

Also confirm the registry still parses:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && luajit -e "assert(loadfile('42/media/lua/shared/RadArcheryRegistry.lua')); print('parses OK')"
```

Expected: `parses OK`.

- [ ] **Step 7: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/sandbox-options.txt RadArchery/42/media/lua/shared/Translate/EN/Sandbox.json RadArchery/42/media/lua/shared/RadArcheryRegistry.lua RadArchery/tools/archery-skill-audit.py
git commit -m "feat(radarchery): declare per-arrow recovery sandbox options

Three integer options on a new RadArchery settings page, defaulting to
today's 15/35/90. An id of RadArchery.CarvedArrowRecovery is split into
tableName + shortName and surfaces as SandboxVars.RadArchery.CarvedArrowRecovery;
page = RadArchery creates the tab, and the SP new-game screen builds from
the same table so no separate wiring is needed.

Each BowArrows row gains a sandboxKey binding it to its option. Nothing
reads these yet.

archery-skill-audit.py now fails on a missing option, a missing min/max/
default (which drops the option with only a debug-log warning), a wrong
page, a missing translation key, and any drift between an option default
and the registry recoverChance it falls back to.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: Read the sandbox options at the recovery roll

`RadArchery.getRecoverChance` is pure Lua with no engine dependency, so unlike everything else in this mod it can genuinely be unit tested offline with LuaJIT.

**Files:**
- Create: `tools/recover-chance-test.lua`
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua` (append the accessor after the `BowArrowPreference` block)
- Modify: `42/media/lua/client/RadArcheryBow.lua:213-240` (the `onHitZombie` roll site)

**Interfaces:**
- Consumes: `RadArchery.BowArrows[*].sandboxKey` and `.recoverChance` from Task 2.
- Produces: `RadArchery.getRecoverChance(entry) -> number` — takes a `BowArrows` entry (or nil), returns the effective percent chance in 0..100. Returns `0` for a nil entry.

- [ ] **Step 1: Write the failing test**

Create `tools/recover-chance-test.lua`:

```lua
-- Offline unit test for RadArchery.getRecoverChance.
--
--   luajit tools/recover-chance-test.lua
--
-- getRecoverChance is pure Lua with no engine dependency, so it is the one piece of this
-- mod that can be genuinely unit tested without launching the game. The real registry file
-- is loaded rather than a copy, so these assertions exercise the sandboxKey values and the
-- recoverChance defaults that actually ship.
--
-- The fallback cases matter more than the happy path. A silent degrade to 0% recovery would
-- look exactly like the arrow-lodging bug that already cost a full debugging session, and
-- at a carved arrow's 15% nobody could tell the difference by playing.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryRegistry"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-46s got %s, want %s",
                            label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-46s %s", label, tostring(got)))
    end
end

local carved  = RadArchery.BowArrows.carved
local tipped  = RadArchery.BowArrows.tipped
local hunting = RadArchery.BowArrows.hunting

print("No SandboxVars global at all -- fall back to the registry defaults:")
SandboxVars = nil
check("carved",  RadArchery.getRecoverChance(carved),  15)
check("tipped",  RadArchery.getRecoverChance(tipped),  35)
check("hunting", RadArchery.getRecoverChance(hunting), 90)

print("SandboxVars present but no RadArchery table (all options dropped by the parser):")
SandboxVars = {}
check("carved falls back", RadArchery.getRecoverChance(carved), 15)

print("SandboxVars.RadArchery present but this arrow's key is missing:")
SandboxVars = { RadArchery = { HuntingArrowRecovery = 50 } }
check("carved falls back",    RadArchery.getRecoverChance(carved),  15)
check("hunting reads option", RadArchery.getRecoverChance(hunting), 50)

print("Player-set values are honoured, including both extremes:")
SandboxVars = { RadArchery = {
    CarvedArrowRecovery = 0, TippedCarvedArrowRecovery = 100, HuntingArrowRecovery = 73 } }
check("carved 0",   RadArchery.getRecoverChance(carved),  0)
check("tipped 100", RadArchery.getRecoverChance(tipped),  100)
check("hunting 73", RadArchery.getRecoverChance(hunting), 73)

print("Out-of-range values are clamped, never passed through:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = -20, TippedCarvedArrowRecovery = 1000 } }
check("carved -20 -> 0",    RadArchery.getRecoverChance(carved), 0)
check("tipped 1000 -> 100", RadArchery.getRecoverChance(tipped), 100)

print("A non-numeric value falls back rather than erroring or comparing wrongly:")
SandboxVars = { RadArchery = { CarvedArrowRecovery = "45" } }
check("carved string -> registry", RadArchery.getRecoverChance(carved), 15)

print("A nil entry returns 0 rather than erroring:")
check("nil entry", RadArchery.getRecoverChance(nil), 0)

print("")
if failures > 0 then
    print(string.format("FAIL %d assertion(s)", failures))
    os.exit(1)
end
print("OK")
```

- [ ] **Step 2: Run the test to verify it fails**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && luajit tools/recover-chance-test.lua
```

Expected: an error along the lines of `attempt to call field 'getRecoverChance' (a nil value)` — the function does not exist yet.

- [ ] **Step 3: Write the accessor**

In `42/media/lua/shared/RadArcheryRegistry.lua`, insert this immediately after the `RadArchery.BowArrowPreference = { ... }` line and before the `-- All bow item types` comment:

```lua
-- Effective recovery chance for an arrow entry, as a percent in 0..100.
--
-- Players set these per arrow in the sandbox options (42/media/sandbox-options.txt, the
-- "RadArchery" page). SandboxOptions.parseName splits an option id of
-- "RadArchery.CarvedArrowRecovery" into tableName "RadArchery" + shortName
-- "CarvedArrowRecovery", and IntegerSandboxOption.toTable writes it to the Lua globals as
-- SandboxVars.RadArchery.CarvedArrowRecovery -- which is exactly what entry.sandboxKey
-- indexes.
--
-- THE FALLBACK IS THE WHOLE POINT. If an option is ever dropped by the parser (a missing
-- min / max / default makes CustomIntegerSandboxOption.parse return null, with only a
-- debug-log warning), or SandboxVars is not populated yet, this returns the registry's own
-- recoverChance -- today's shipped behaviour -- and never 0. A silent degrade to 0%
-- recovery would be indistinguishable from the arrow-lodging bug that already cost a full
-- debugging session, and at a carved arrow's 15% no amount of play-testing would catch it.
--
-- The type check is load-bearing, not defensive noise: a non-numeric value compared with
-- `<` against a number is a hard error in Lua, and this runs on every zombie hit.
--
-- The clamp IS purely defensive. IntegerConfigOption.setValue logs an error and leaves the
-- previous value in place rather than storing an out-of-range one, and initSandboxVars
-- normalises the table at load, so the settings UI cannot produce one. A hand-edited
-- <server>_SandboxVars.lua or another mod writing the table can.
function RadArchery.getRecoverChance(entry)
    if entry == nil then return 0 end
    local vars = SandboxVars and SandboxVars.RadArchery
    local value = vars and entry.sandboxKey and vars[entry.sandboxKey]
    if type(value) == "number" then
        if value < 0 then return 0 end
        if value > 100 then return 100 end
        return value
    end
    return entry.recoverChance
end
```

- [ ] **Step 4: Run the test to verify it passes**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && luajit tools/recover-chance-test.lua
```

Expected: every line prefixed with spaces (no `***`), ending in `OK`.

- [ ] **Step 5: Wire it into the recovery roll**

In `42/media/lua/client/RadArcheryBow.lua`, replace the entire `local function onHitZombie(zombie, attacker, bodyPart, weapon) ... end` block (lines 213-240) with:

```lua
local function onHitZombie(zombie, attacker, bodyPart, weapon)
    if attacker ~= getPlayer() or not isBow(weapon) then return end

    local snapshot = weapon:getModData().RadArchery_firedArrow
    local key = snapshot or currentArrowKey(weapon)
    local arrow = key and byItemKey[key] or nil
    if DEBUG then
        print(("[RadArchery] bow hit: weapon=%s key=%s (%s) known=%s")
            :format(weapon:getType(), tostring(key),
                    snapshot and "swing snapshot" or "live ammo binding",
                    tostring(arrow ~= nil)))
    end
    if not arrow then return end

    -- Player-configurable per arrow; falls back to arrow.recoverChance when the sandbox
    -- option cannot be read. See RadArchery.getRecoverChance in RadArcheryRegistry.lua.
    local chance = RadArchery.getRecoverChance(arrow)
    if DEBUG then
        -- Report WHICH source won. "recovery feels wrong" is unanswerable otherwise: a
        -- dropped option and a deliberately low setting look identical from the roll alone.
        local vars = SandboxVars and SandboxVars.RadArchery
        local raw = vars and arrow.sandboxKey and vars[arrow.sandboxKey]
        print(("[RadArchery] bow hit: %s recovery chance %d%% (from %s)")
            :format(arrow.item, chance,
                    type(raw) == "number" and "sandbox option" or "registry default"))
    end

    -- ZombRand(100) yields 0..99, so chance = 0 never recovers and chance = 100 always
    -- does. Both extremes mean exactly what a player expects; no special-casing needed.
    local roll = ZombRand(100)
    if roll >= chance then
        if DEBUG then
            print(("[RadArchery] bow hit: not recovered (rolled %d, needed < %d)")
                :format(roll, chance))
        end
        return
    end

    local where = lodgeArrow(zombie, arrow)
    if DEBUG then
        print("[RadArchery] bow hit: " .. arrow.item .. " " .. (where or "lost -- no container and no square"))
    end
end
```

- [ ] **Step 6: Verify everything still parses and every audit passes**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && luajit -e "assert(loadfile('42/media/lua/client/RadArcheryBow.lua')); assert(loadfile('42/media/lua/shared/RadArcheryRegistry.lua')); print('parses OK')" && luajit tools/recover-chance-test.lua && python tools/archery-skill-audit.py && python tools/nocked-arrow-audit.py && python tools/tracer-config-audit.py
```

Expected: `parses OK`, then `OK` from each of the four scripts.

- [ ] **Step 7: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/42/media/lua/shared/RadArcheryRegistry.lua RadArchery/42/media/lua/client/RadArcheryBow.lua RadArchery/tools/recover-chance-test.lua
git commit -m "feat(radarchery): roll arrow recovery against the sandbox options

RadArchery.getRecoverChance reads SandboxVars.RadArchery[entry.sandboxKey]
and falls back to the registry's recoverChance whenever the option is
absent or non-numeric -- never to 0. A silent degrade to 0% recovery would
be indistinguishable from the arrow-lodging bug that already cost a full
debugging session, and at a carved arrow's 15% no play-testing would catch
it.

The accessor is pure Lua with no engine dependency, so tools/recover-chance-test.lua
unit tests it offline with LuaJIT against the real registry file: fallback
when SandboxVars is missing, missing per-arrow key, both extremes, clamping,
non-numeric values, and a nil entry.

The DEBUG log now reports which source supplied the chance; a dropped option
and a deliberately low setting are otherwise identical from the roll alone.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: Audit that every icon is exactly 32×32

Written before the resize so it fails on the 18 oversized icons that ship today, then passes once Task 5 fixes them.

**Files:**
- Create: `tools/icon-audit.py`

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces: `audit(scripts_dir, textures_dir) -> list[str]` — the defect strings. Split out from `main()` so the negative tests can run it against a temporary tree.

- [ ] **Step 1: Write the audit, with its own negative tests**

Create `tools/icon-audit.py`:

```python
#!/usr/bin/env python3
"""Offline audit: every inventory icon must exist and be exactly 32x32.

Both failures this catches are SILENT in game.

  * WRONG SIZE. ISHotbar:render() draws an attached item's icon with the UNSCALED
    drawTexture overload, and derives both position terms from the texture's own
    dimensions (ISHotbar.lua:51-52):

        self:drawTexture(tex, slotX + (tex:getWidth() / 2),
                              (self.height - tex:getHeight()) / 2, 1, 1, 1, 1)

    With the hotbar's slotWidth 60, slotPad 10, margins 10 and height 82
    (ISHotbar.lua:850-862), a 32x32 icon lands at y = (82-32)/2 = 25, which is exactly
    the slot's vertical centre. A 256x256 icon lands at x = slotX + 128 (about two slots
    to the right, the pitch is 70) and y = (82-256)/2 = -87, drawn at 4.3x the slot size.
    That is the "giant icon in the wrong slot" bug reported against v1.0.

    Bigger is never better here: ISInventoryPane.lua:2289 draws item icons scaled to
    math.min(self.itemHgt - 2, 32), hard-capped at 32px regardless of UI scale. Above
    32x32 the extra pixels are never displayed anywhere in the game.

  * MISSING FILE. `Icon = X` resolves to textures/Item_X.png. A missing file produces a
    blank inventory slot and no error of any kind.

Reads the PNG IHDR header directly so the tool has no third-party dependency -- neither
PIL nor ImageMagick is available in this environment.

Usage:  python RadArchery/tools/icon-audit.py
"""

import re
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"
SCRIPTS_DIR = MEDIA / "scripts"
TEXTURES_DIR = MEDIA / "textures"

REQUIRED_SIZE = (32, 32)


def png_size(path):
    """(width, height) from the IHDR chunk, or None if this is not a PNG.

    The IHDR is mandated to be the first chunk, so the first 24 bytes are always
    8-byte signature + 4-byte length + b"IHDR" + 4-byte width + 4-byte height.
    """
    try:
        with path.open("rb") as handle:
            header = handle.read(24)
    except OSError:
        return None
    if len(header) < 24:
        return None
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", header[16:24])


def icon_references(scripts_dir):
    """[(script_path, icon_name)] for every `Icon = X` field under scripts_dir."""
    references = []
    for path in sorted(scripts_dir.rglob("*.txt")):
        text = path.read_text(encoding="utf-8")
        # Strip /* ... */ so a commented-out Icon line is not audited. There is no '//'
        # comment form in the engine's parser, so none is stripped here either.
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        for name in re.findall(r"^\s*Icon\s*=\s*([^,\s]+)\s*,", text, flags=re.M):
            references.append((path, name))
    return references


def audit(scripts_dir, textures_dir):
    defects = []
    references = icon_references(scripts_dir)
    if not references:
        defects.append("No 'Icon = ...' field found anywhere under {} -- either the scripts "
                       "moved or the field regex no longer matches.".format(scripts_dir))
        return defects

    for path, name in references:
        icon = textures_dir / "Item_{}.png".format(name)
        if not icon.exists():
            defects.append("{}: Icon = {} but {} does not exist. The item renders a BLANK "
                           "inventory slot with no error. Note the 'Item_' prefix belongs to "
                           "the filename only and must never appear in the field."
                           .format(path.name, name, icon.name))
            continue
        size = png_size(icon)
        if size is None:
            defects.append("{} is not a readable PNG (no IHDR header).".format(icon.name))
            continue
        if size != REQUIRED_SIZE:
            defects.append("{} is {}x{}, expected {}x{}. ISHotbar:render() draws an attached "
                           "item's icon UNSCALED and positions it from the texture's own "
                           "dimensions (ISHotbar.lua:51-52), so this icon would render at "
                           "x = slotX + {} and y = {} in a 60px slot. Run "
                           "tools/resize-icons.ps1."
                           .format(icon.name, size[0], size[1],
                                   REQUIRED_SIZE[0], REQUIRED_SIZE[1],
                                   size[0] // 2, (82 - size[1]) // 2))
    return defects


def _png_bytes(width, height):
    """A real, minimal 8-bit greyscale PNG -- valid enough for any reader."""
    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    raw = b"".join(b"\x00" + b"\x00" * width for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def negative_tests():
    """An audit that can only ever pass proves nothing. Break a known-good tree on
    purpose and confirm each defect class is reported."""
    import shutil
    import tempfile

    print("")
    print("Negative tests (each must be detected):")
    all_ok = True
    root = Path(tempfile.mkdtemp(prefix="radarchery-icon-audit-"))
    try:
        scripts = root / "scripts"
        scripts.mkdir()
        textures = root / "textures"
        textures.mkdir()
        (scripts / "thing.txt").write_text(
            "module Base {\n    item Thing {\n        Icon = Thing,\n    }\n}\n",
            encoding="utf-8")
        good = textures / "Item_Thing.png"
        good.write_bytes(_png_bytes(32, 32))

        baseline = audit(scripts, textures)
        if baseline:
            print("  *** the known-good fixture already fails: {}".format(baseline))
            return False
        print("  {:<44} {}".format("known-good tree passes", "ok"))

        cases = [
            ("icon oversized (256x256)", lambda: good.write_bytes(_png_bytes(256, 256))),
            ("icon at the old 64x64",    lambda: good.write_bytes(_png_bytes(64, 64))),
            ("icon file missing",        lambda: good.unlink()),
            ("icon is not a PNG",        lambda: good.write_bytes(b"not a png at all!!!!!!!!")),
        ]
        for label, break_it in cases:
            good.write_bytes(_png_bytes(32, 32))
            break_it()
            detected = bool(audit(scripts, textures))
            print("  {:<44} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(SCRIPTS_DIR, TEXTURES_DIR)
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

- [ ] **Step 2: Run it to verify it fails on the real icons**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/icon-audit.py
```

Expected: `FAIL 22 defect(s)`. The audit reports one line per `Icon =` **reference**, not per file: 17 bow scripts each naming their own 256×256 icon, plus five scripts (`CarbonHuntingArrow.txt`, `CarvedArrow.txt`, `TippedCarvedArrow.txt` and both items in `RadArcheryNockedArrows.txt`) all naming the single 64×64 `Item_HuntingArrow.png`. 17 + 5 = 22.

The negative-test block must print `ok` on the known-good tree and `detected` on all four broken cases.

If any negative test says `*** MISSED ***`, the audit logic is wrong — fix it before proceeding, because a resize verified by a broken audit proves nothing.

- [ ] **Step 3: Commit the audit before the fix**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/tools/icon-audit.py
git commit -m "test(radarchery): audit that every inventory icon is 32x32

ISHotbar:render() draws an attached item's icon with the unscaled
drawTexture overload and derives both position terms from the texture's own
dimensions (ISHotbar.lua:51-52), so the arithmetic is only correct at 32px.
Our 256x256 bow icons land ~2 slots right, 87px above the panel, at 4.3x
the slot size. Bigger is never better: ISInventoryPane caps icon draws at
32px regardless of UI scale, so the extra pixels are never displayed
anywhere.

Also catches a missing icon file, which renders a blank slot with no error.

Reads the PNG IHDR directly -- neither PIL nor ImageMagick is available
here. Includes negative tests, since an audit that can only ever pass
proves nothing. Currently FAILS on all 18 shipped icons; the next commit
fixes them.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 5: Resize the icons to 32×32

**Files:**
- Create: `tools/resize-icons.ps1`
- Modify: all 18 PNGs in `42/media/textures/` matching `Item_*.png`

**Interfaces:**
- Consumes: `tools/icon-audit.py` from Task 4 as the pass/fail gate.
- Produces: nothing consumed by later tasks.

- [ ] **Step 1: Write the resize script**

Create `tools/resize-icons.ps1`:

```powershell
<#
.SYNOPSIS
    Downsample RadArchery inventory icons to the 32x32 the vanilla hotbar requires.

.DESCRIPTION
    ISHotbar:render() draws an attached item's icon with the UNSCALED drawTexture overload
    and derives both position terms from the texture's own dimensions (ISHotbar.lua:51-52).
    The arithmetic is exact only for a 32px icon: at slotWidth 60 / height 82, a 32x32 icon
    lands at y = (82-32)/2 = 25, precisely the slot's vertical centre. A 256x256 icon lands
    two slots right and 87px above the panel at 4.3x the slot size.

    Nothing is lost by shrinking: ISInventoryPane.lua:2289 scales item icons to
    math.min(itemHgt - 2, 32), hard-capped at 32px regardless of UI scale.

    Run this after adding any new icon, then verify with:
        python tools/icon-audit.py

.PARAMETER Size
    Target edge length. Defaults to 32 and there is no good reason to change it.

.NOTES
    Neither PIL nor ImageMagick is available in this environment, and
    C:\Windows\system32\convert.exe is the Windows FAT-conversion utility, NOT ImageMagick.
    This uses System.Drawing, matching tools/sync-workshop.ps1.
#>
[CmdletBinding()]
param(
    [int]$Size = 32
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing

$texturesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "42\media\textures"
if (-not (Test-Path $texturesDir)) {
    Write-Error "Textures directory not found: $texturesDir"
    exit 1
}

function Resize-Bitmap {
    param(
        [System.Drawing.Image]$Source,
        [int]$Width,
        [int]$Height
    )
    $dest = New-Object System.Drawing.Bitmap $Width, $Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($dest)
    try {
        $g.InterpolationMode  = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode    = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        # SourceCopy so the destination alpha is REPLACED rather than blended. With the
        # default SourceOver, transparent pixels blend toward the empty destination and
        # every icon picks up a dark halo along its edges.
        $g.CompositingMode    = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $rect = New-Object System.Drawing.Rectangle 0, 0, $Width, $Height
        $g.DrawImage($Source, $rect)
    } finally {
        $g.Dispose()
    }
    return $dest
}

$changed = 0
$skipped = 0

foreach ($file in Get-ChildItem -Path $texturesDir -Filter "Item_*.png" | Sort-Object Name) {
    # Read the whole file into memory FIRST. Image.FromFile keeps a lock on the source for
    # the lifetime of the Image, so saving back over the same path throws the notoriously
    # unhelpful "A generic error occurred in GDI+".
    $bytes  = [System.IO.File]::ReadAllBytes($file.FullName)
    $stream = New-Object System.IO.MemoryStream (,$bytes)
    $image  = [System.Drawing.Image]::FromStream($stream)

    try {
        if ($image.Width -eq $Size -and $image.Height -eq $Size) {
            Write-Host ("  {0,-44} already {1}x{1}" -f $file.Name, $Size)
            $skipped++
            continue
        }

        $original = "{0}x{1}" -f $image.Width, $image.Height

        # Halve repeatedly rather than reducing in one step. GDI+'s HighQualityBicubic does
        # not prefilter adequately at an 8:1 reduction (256 -> 32) and the single-step
        # result aliases badly on the thin bow limbs and string.
        $current = $image
        $owned = $false
        while ($current.Width -gt $Size * 2 -and $current.Height -gt $Size * 2) {
            $next = Resize-Bitmap -Source $current -Width ([int]($current.Width / 2)) -Height ([int]($current.Height / 2))
            if ($owned) { $current.Dispose() }
            $current = $next
            $owned = $true
        }

        $final = Resize-Bitmap -Source $current -Width $Size -Height $Size
        if ($owned) { $current.Dispose() }

        try {
            $image.Dispose()
            $stream.Dispose()
            $final.Save($file.FullName, [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $final.Dispose()
        }

        Write-Host ("  {0,-44} {1} -> {2}x{2}" -f $file.Name, $original, $Size)
        $changed++
    } finally {
        if ($image) { $image.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
}

Write-Host ""
Write-Host ("{0} resized, {1} already correct." -f $changed, $skipped)
Write-Host "Now run: python tools/icon-audit.py"
```

- [ ] **Step 2: Run the resize**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && powershell -ExecutionPolicy Bypass -File tools\resize-icons.ps1
```

Expected: 18 lines reading `Item_….png    256x256 -> 32x32` (or `64x64 -> 32x32` for `Item_HuntingArrow.png`), then `18 resized, 0 already correct.`

- [ ] **Step 3: Run the audit to verify it passes**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && python tools/icon-audit.py
```

Expected: no defect lines, four `detected` negative tests, `OK`.

Also confirm the sizes independently, so a bug in the audit cannot mask a bug in the resize:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery/42/media/textures && python -c "
import struct, glob
for f in sorted(glob.glob('Item_*.png')):
    d = open(f,'rb').read(24)
    print(struct.unpack('>II', d[16:24]), f)
"
```

Expected: `(32, 32)` on all 18 lines.

- [ ] **Step 4: Verify the resize is idempotent**

Run it a second time:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && powershell -ExecutionPolicy Bypass -File tools\resize-icons.ps1
```

Expected: `0 resized, 18 already correct.` If it re-processes files, the skip condition is wrong and repeated runs would degrade the art.

- [ ] **Step 5: Look at the icons**

Open several of the resized PNGs and check they are still recognisable — particularly `Item_CarvedBow_Crude.png` and `Item_CompoundBow_Heavy_Black.png`, the busiest and the darkest.

**This is a real decision point, not a formality.** A bow is a tall, thin silhouette and 256 → 32 is an 8:1 reduction. If any icon is an unreadable smudge, the fix is to re-crop and tighten that icon's source art at 32px — **not** to raise the icon size, which reintroduces the hotbar bug. If art work is needed, stop and report which icons need it rather than shipping them.

- [ ] **Step 6: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/tools/resize-icons.ps1 RadArchery/42/media/textures
git commit -m "fix(radarchery): resize inventory icons to 32x32 for the vanilla hotbar

Bows slung on the back rendered giant and about two slots to the right on
the vanilla hotbar. ISHotbar:render() draws an attached item's icon with
the unscaled drawTexture overload and derives both position terms from the
texture's own dimensions (ISHotbar.lua:51-52), so a 256x256 icon lands at
x = slotX + 128 and y = (82-256)/2 = -87, drawn at 4.3x a 60px slot. The
bug was masked during development by UI mods that replace that render path.

Resize all 17 bow icons, plus Item_HuntingArrow.png for consistency, to the
32x32 the arithmetic is built for. Nothing is lost: ISInventoryPane caps
icon draws at 32px regardless of UI scale.

resize-icons.ps1 uses System.Drawing (no PIL or ImageMagick here), reads
each file into memory first so saving back over it does not hit the GDI+
file lock, composites with SourceCopy so transparent edges do not halo, and
halves repeatedly rather than reducing 8:1 in one aliasing step.

Overriding ISHotbar:render() to scale was rejected: it is a vanilla
file-override with a known conflict class, and would fight the very UI mods
that masked this.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 6: Document the new engine facts and run full verification

**Files:**
- Modify: `CLAUDE.md` (Key mechanics + Testing sections)
- Modify: `mod.info` and `42/mod.info` (`modversion`)

**Interfaces:**
- Consumes: everything from Tasks 1-5.
- Produces: nothing.

- [ ] **Step 1: Update the Archery bullet in `CLAUDE.md`**

In the **Key mechanics** section, find the `- **Archery skill:**` bullet and the sentence beginning `The award lives on `OnWeaponHitCharacter` (`installDamageHook`)`. Replace from that sentence through `...moving the award back onto `OnWeaponHitXp` would require dropping the ×0.5 with it.` with:

```markdown
  **The award lives on `OnHitZombie`** (`installHitHook`), and the split from the
  `OnWeaponHitXp` wrapper is deliberate: `OnWeaponHitXp` does **not** fire for every arrow
  that damages a zombie. On a failed hit-chance roll, `FirearmUseDamageChance` at its default
  of 2 (`SandboxOptions.java:247`) makes `CombatManager` bypass the `continue` at `:728` and
  set `ignoreHitCountDamage`; it still calls `hitObject.Hit(...)` at `:1101` with damage
  intact (`bIgnoreDamage |= ignoreHitCountDamage` only lands at `:1177`, after the fact),
  while the XP trigger at `:1109` is gated on `!ignoreHitCountDamage` and skipped. So roughly
  half of all bow kills awarded nothing.
  `OnHitZombie` fires at the very top of `IsoZombie.Hit` (`IsoZombie.java:1363`), before the
  `super.Hit` that resolves damage and before `avoidDamage` / the `WeaponHitCharacter` hook
  can zero it — so it is the literal "an arrow connected" signal, which is what players asked
  for. **Zombies only, deliberately: bow hits on animals and NPCs no longer train Archery.**
  **The award sat on `OnWeaponHitCharacter` until 2026-08-11 and never fired once in the
  shipped v1.0**, because its guard called the STATIC `IsoPlayer.isLocalPlayer(wielder)` —
  overloaded at the same arity on `(IsoGameCharacter)` (`IsoPlayer.java:6552`) and `(Object)`
  (`:6556`). **That is the same Kahlua overload shape that made `ItemContainer.AddItem`
  silently add nothing here**, and it is now the second time it has cost this project a
  release. Use the arity-0 **instance** `isLocalPlayer()` (`:6538`), which is not declared on
  `IsoGameCharacter` at all, so a non-player wielder falls out on a nil check rather than a
  dispatch. `tools/archery-skill-audit.py` fails on the static form, on
  `Events.OnWeaponHitCharacter.Add`, and on a missing `Events.OnHitZombie.Add`.
  **The rate is `ARCHERY_XP_PER_HIT`, and it is the value that LANDS, not the value passed to
  `addXp`.** It is `0.8` per connecting hit below Archery 5, retuned from 1.35 on 2026-08-11
  after in-game testing. Change that one constant and nothing else. The distinction is
  load-bearing: `AddXP` sets `mod = 0.25` for any perk absent from the descriptor's XPBoostMap
  (`IsoGameCharacter.java:18169-18171`, exempting only Sprinting/Fitness/Strength), and
  **nothing in the game can ever put Archery in that map** — only professions populate it
  (`SurvivorDesc.java:151`). So the handler multiplies by **4** to cancel the quartering
  exactly, and hands `addXp` 3.2 to land 0.8. The ×4 is gated on `getPerkBoost(...) == 0` so it
  never stacks on a real boost. Above Archery 5 the award is **divided** by 2.7, mirroring
  vanilla's ranged shape where that bonus applies only below level 5 (`XpUpdate.lua:79-83`) —
  written as a division so the constant stays the literal landed value at the levels players
  actually occupy. **0.8 deliberately gives up vanilla parity:** the old ×0.5 existed because
  we award on every arrow that CONNECTS while vanilla awards only on arrows passing the
  hit-chance roll, so halving kept the rate per arrow *fired* equal to a firearm's. At 0.8 it
  is about 0.59× vanilla. That is a chosen balance decision. Player-facing rate tuning belongs
  in the `MultiplierConfig.Archery` sandbox slider.
```

- [ ] **Step 2: Add a recovery-options bullet to `CLAUDE.md`**

In the **Key mechanics** section, at the end of the `- **Recovery lodges the arrow IN the zombie...**` bullet's sub-list, add this sub-bullet:

```markdown
  - **The chance is player-configurable and the registry value is the FALLBACK, not the
    live value.** `RadArchery.getRecoverChance(entry)` in `RadArcheryRegistry.lua` reads
    `SandboxVars.RadArchery[entry.sandboxKey]` and falls back to `entry.recoverChance` when
    the option is absent or non-numeric — never to 0, because a silent degrade to 0%
    recovery is indistinguishable from the lodging bug above and unobservable by playing at
    a carved arrow's 15%. The option ids are `RadArchery.{Carved,TippedCarved,Hunting}ArrowRecovery`
    in `42/media/sandbox-options.txt` on their own `page = RadArchery` tab; `min`, `max`
    **and** `default` are all mandatory or `CustomIntegerSandboxOption.parse` drops the
    option with only a debug-log warning. `Sandbox.json` needs `Sandbox_RadArchery` for the
    tab itself plus a label and `_tooltip` per option. Adding an arrow means a registry
    `sandboxKey`, an option block, three translation keys — `tools/archery-skill-audit.py`
    fails on any of them missing, and on drift between an option default and its
    `recoverChance`. Unit tested offline: `luajit tools/recover-chance-test.lua`.
```

- [ ] **Step 3: Add an icon-size bullet to `CLAUDE.md`**

In the **Key mechanics** section, add this bullet immediately after the `- **One shared arrow model block:**` bullet:

```markdown
- **Inventory icons must be exactly 32×32, and the hotbar is why.** `ISHotbar:render()`
  draws an attached item's icon with the **unscaled** `drawTexture` overload and derives
  **both position terms from the texture's own dimensions** (`ISHotbar.lua:51-52`). With
  `slotWidth 60`, `slotPad 10`, `margins 10`, `height 82` (`:850-862`), a 32×32 icon lands at
  `y = (82-32)/2 = 25` — exactly the slot's vertical centre. The 256×256 icons this mod
  shipped in v1.0 landed at `x = slotX + 128` (about two slots right, the pitch is 70) and
  `y = -87`, drawn at 4.3× the slot: the "giant icon in the wrong slot" report. **Bigger is
  never better** — `ISInventoryPane.lua:2289` scales item icons to
  `math.min(itemHgt - 2, 32)`, hard-capped at 32px regardless of UI scale, so above 32×32 the
  extra pixels are never displayed anywhere in the game. Resize with
  `powershell -ExecutionPolicy Bypass -File tools\resize-icons.ps1`, check with
  `python tools/icon-audit.py`. **Do not "fix" this by overriding `ISHotbar:render()`** — a
  vanilla file-override, the same conflict class as RadBags vs CleanUI, and it would fight
  the UI mods that mask the bug. **Test hotbar changes with all UI mods disabled**; testing
  under one is what hid this for a whole release. RadGunMod still ships 64×64 icons and has a
  milder form of the same bug (half a slot right, 64px in a 60px slot) — unfixed, its own
  change. The workspace `CLAUDE.md`'s "typically 64×64" line is wrong and is where that came
  from.
```

- [ ] **Step 4: Document the new tools in `CLAUDE.md`**

In the **Testing** section, add after the `python tools/tracer-config-audit.py` paragraph:

```markdown
`python tools/icon-audit.py` checks that every `Icon = X` field resolves to a
`textures/Item_X.png` that exists and is exactly 32×32, reading the PNG IHDR directly so it
needs no PIL or ImageMagick (neither is installed; note `C:\Windows\system32\convert.exe` is
the Windows FAT utility, not ImageMagick). It carries its own negative tests. Both failures
it catches are silent in game — see the icon bullet in **Key mechanics**.

`luajit tools/recover-chance-test.lua` unit tests `RadArchery.getRecoverChance` against the
real registry file: fallback when `SandboxVars` is absent, a missing per-arrow key, both
extremes, clamping, non-numeric values and a nil entry. It is the only genuinely unit-testable
function in the mod — everything else needs the engine.
```

Then extend the `archery-skill-audit.py` paragraph by appending:

```markdown
It also fails if `RadArcheryXP.lua` registers on `OnWeaponHitCharacter`, fails to register on
`OnHitZombie`, or calls the ambiguous static `IsoPlayer.isLocalPlayer(x)`; and it checks each
arrow's recovery sandbox option — presence, `type = integer`, all three of min/max/default,
`page = RadArchery`, both translation keys, and that the option default matches the registry's
`recoverChance`.
```

- [ ] **Step 5: Bump the mod version**

In **both** `mod.info` and `42/mod.info` (they must stay identical), change:

```
modversion=1.0
```

to:

```
modversion=1.1
```

- [ ] **Step 6: Run every offline check**

Run each in turn — all seven must pass:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery
python tools/archery-skill-audit.py
python tools/icon-audit.py
python tools/nocked-arrow-audit.py
python tools/tracer-config-audit.py
python tools/anim-audit.py
luajit tools/recover-chance-test.lua
luajit tools/loot-audit-offline.lua
```

Expected: `OK` from every one. `nocked-arrow-audit.py`, `tracer-config-audit.py`, `anim-audit.py` and `loot-audit-offline.lua` are pure regression guards here — none of this work touches nocked arrows, ammo types, animations or loot, so a failure in any of them means something unintended changed. (`nocked-arrow-audit.py` does cross-check texture files on disk, so it is the one most likely to react to the icon resize.)

Confirm both mod.info files match:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && diff mod.info 42/mod.info && echo "mod.info files identical"
```

- [ ] **Step 7: Commit**

```bash
cd C:/Users/cwand/Zomboid/mods
git add RadArchery/CLAUDE.md RadArchery/mod.info RadArchery/42/mod.info
git commit -m "docs(radarchery): record the XP, recovery-option and icon-size mechanics

Documents three things that were each silent failures: OnHitZombie as the
'arrow connected' signal and why the OnWeaponHitCharacter award never fired
in v1.0; getRecoverChance falling back to the registry rather than to 0%;
and the 32x32 icon requirement the vanilla hotbar's unscaled draw imposes.

Notes that the IsoPlayer.isLocalPlayer static is the second time a
same-arity Kahlua overload has cost this project a release, after
ItemContainer.AddItem.

Bump modversion to 1.1 in both mod.info files.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 7: In-game verification

Nothing here is automatable. Every check needs a **full game restart** — `perks.txt`, `sandbox-options.txt`, the item scripts and the translation JSONs all load at startup only, and `/reloadlua` does not re-read any of them.

**Files:** none modified. This task gates the Workshop upload.

- [ ] **Step 1: Stage the Workshop folder and restart the game**

Run:
```bash
cd C:/Users/cwand/Zomboid/mods/RadArchery && powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1
```

Expected: every file verified by MD5, exit code 0. The script prints what it excluded — check `planning/` and `tools/` are both listed.

Then launch Project Zomboid with RadArchery enabled and **every UI mod disabled**. Testing the hotbar under a UI mod is what hid the icon bug for an entire release, so a pass under one proves nothing.

- [ ] **Step 2: Confirm the XP hook installed**

Load a world, then search `%USERPROFILE%\Zomboid\console.txt` for `[RadArchery]`. Expect both:

```
[RadArchery] XP hook installed: bow hits award Archery, Aiming untouched.
[RadArchery] Archery award installed on OnHitZombie: every arrow that connects with a zombie awards Archery XP.
```

These appear at **world load**, among the `WorldGen` warnings — not near the mod-load lines. If the second line reads `Archery award NOT installed`, `perks.txt` failed to parse; stop and fix that first.

- [ ] **Step 3: Confirm XP is awarded per connecting hit**

From the in-game Lua console, before and after each shot:

```lua
print(getPlayer():getXp():getXP(Perks.Archery))
```

Expected: **+0.8 per arrow that connects with a zombie** below Archery 5, including arrows that fail the hit-chance roll. At Archery 5 and above it drops to ~0.296, by design.

Read the number, not the skill bar. At 0.8 against a 75-XP first level the bar moves about 1% per hit, which is exactly why "works" and "doesn't work" looked identical to players.

- [ ] **Step 4: Confirm Aiming is untouched and firearms still work**

Shoot several zombies with a bow, checking:
```lua
print(getPlayer():getXp():getXP(Perks.Aiming))
```
Expected: unchanged.

Then equip any firearm, shoot a zombie, and confirm Aiming **does** increase. This proves the `OnWeaponHitXp` wrapper is still delegating non-bow weapons to vanilla.

- [ ] **Step 5: Confirm the sandbox page and the recovery extremes**

Start a **new game** (sandbox values are read at world creation) with Carved Arrow Recovery set to `100`:

- The **RadArchery** tab appears in the new-game sandbox screen with a translated label, not the raw string `Sandbox_RadArchery`.
- All three rows show translated names, and their tooltips show min/max/default.
- `MultiplierConfig.Archery` is still on the **Character** page and still works.

In game, shoot zombies with carved arrows and loot the corpses: **every** arrow should be recoverable.

Then start another new game with Carved Arrow Recovery set to `0` and confirm **none** are.

Do not test at the defaults. At 15% a handful of shots proves nothing either way — the same trap already documented for arrow lodging.

- [ ] **Step 6: Confirm the hotbar icons**

With all UI mods still disabled:

1. Sling a bow on the back. Its icon must sit **inside its own slot**, centred, at about the size of a vanilla weapon icon.
2. Put another item in the slot two to the right — that is where the old bug drew the bow — and confirm no overlap.
3. Repeat with a backpack worn.
4. Spawn and check **all 17 bows** for legibility at 32px. This is the step most likely to send work back to the art; if any is an unreadable smudge, re-crop that icon's source at 32px rather than raising the size.
5. Confirm the inventory list icons still look right. They were already downscaled to 32, so they should be unchanged.

- [ ] **Step 7: Report results**

Report which checks passed, which failed, and the exact console output for any failure. **Do not upload to the Workshop until every step above passes** — particularly Step 6.4, which may require art work that is outside this plan.

---

## Notes for the implementer

- **Tasks 1, 2+3, and 4+5 are independent.** If one is blocked, the others can still land.
- **The most likely surprise is Step 6.4 of Task 7** — some bow icons may not survive an 8:1 downscale. That is called out in the spec as a known risk. Stop and report rather than shipping unreadable icons or raising the icon size.
- **The second most likely surprise is that the XP fix does not fix it.** The `isLocalPlayer` overload is a strong hypothesis backed by the working-vs-broken handler differing on exactly that line, but it is a hypothesis. If Task 7 Step 3 still shows no XP, the install line from Step 2 tells you whether the hook registered; from there, add a `print` at the top of the `_xpHitHook` closure and re-check with `/reloadlua "RadArcheryXP.lua"` to see whether the event fires at all.
