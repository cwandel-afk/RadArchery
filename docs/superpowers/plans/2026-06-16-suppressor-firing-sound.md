# Suppressor-Swapped Firing Sound Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make a gun fire with a distinct suppressed sound while a suppressor occupies its `Canon` slot, reverting to the normal sound when the suppressor is removed.

**Architecture:** Extend the existing `RadGunModSuppressor.lua` reset-then-reapply tick. Add a per-gun map (`RadGunMod.SuppressedSounds`) from gun item type to a suppressed `SwingSound` event name. In the same per-tick pass that already resets and re-applies `SoundRadius`/`SoundVolume`, reset the weapon's swing sound to its script base and, if a suppressor is in the `Canon` slot and the gun is in the map, swap in the suppressed event.

**Tech Stack:** Project Zomboid Build 42 Lua (Lua 5.1 / Kahlua). No build or unit-test harness — verification is in-game via `/reloadlua` and `%USERPROFILE%\Zomboid\console.txt`. The `HandWeapon:setSwingSound(string)` / `getSwingSound()` API (Umbrella stubs confirm both) is the swap mechanism.

---

## Testing note

There is no automated test framework for this mod. Each task ends with an **in-game verification** step and a **commit**. The verification loop:

1. Ensure `RadGunMod` is in `ProjectZomboid/mods/` (symlink or copy) and enabled.
2. In the in-game console run `/reloadlua` to reload without restarting.
3. Spawn items with the debug spawner (`` ` `` key): a `Base.Beretta`, a `Base.BerettaClip`, `Base.Bullets9mm`, and a suppressor such as `Base.Octane9`.
4. Watch `%USERPROFILE%\Zomboid\console.txt` for Lua errors and the handler's `[RadGunMod]` debug lines.

The handler's `DEBUG` flag is already `true`, so attach/detach changes print to `console.txt`.

---

## File Structure

- **Modify** `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua` — add the `RadGunMod.SuppressedSounds` table (gun type -> suppressed `SwingSound` event). One responsibility: data the client handlers read.
- **Modify** `RadGunMod/42/media/lua/client/RadGunModSuppressor.lua` — extend `applySuppressors()` to reset + reapply the swing sound, and extend the DEBUG log line. One responsibility: apply suppressor runtime effects to the equipped weapon.

No new files. No new event registrations (`OnEquipPrimary` / `OnEquipSecondary` / `OnPlayerUpdate` already drive `applySuppressors`).

---

## Task 1: Add the `SuppressedSounds` registry table

**Files:**
- Modify: `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua` (append after the `RadGunMod.Suppressors` table, before the `RadGunMod.Sights` block)

- [ ] **Step 1: Add the table**

Insert this block immediately after the closing `}` of `RadGunMod.Suppressors` (currently line 28) and before the `-- Sights:` comment (currently line 30):

```lua

-- Suppressed firing sounds: gun item type (getType()) -> the SwingSound event the gun
-- uses while ANY suppressor occupies its Canon slot. The client handler swaps the live
-- weapon's swing sound to this when a suppressor is mounted, and restores the script base
-- when it is removed. A gun NOT listed here keeps its normal sound even when suppressed
-- (safe default). Each event name here must be backed by a sound-script entry + .ogg asset;
-- until that asset exists the swap is harmless (the event simply does not resolve to audio).
RadGunMod.SuppressedSounds = {
    Beretta = "M9ShootSuppressed", -- Beretta M9: normal SwingSound is M9Shoot
}
```

- [ ] **Step 2: Verify it loads without error**

In the in-game console run:

```
/reloadlua
```

Then run:

```lua
for k,v in pairs(RadGunMod.SuppressedSounds) do print(k, v) end
```

Expected console output:

```
Beretta	M9ShootSuppressed
```

Expected: no Lua error in `console.txt` referencing `RadGunModRegistry.lua`.

- [ ] **Step 3: Commit**

```bash
git add RadGunMod/42/media/lua/shared/RadGunModRegistry.lua
git commit -m "Add SuppressedSounds registry mapping gun type to suppressed SwingSound"
```

---

## Task 2: Swap the swing sound in `applySuppressors()`

**Files:**
- Modify: `RadGunMod/42/media/lua/client/RadGunModSuppressor.lua` (the `applySuppressors` function, currently lines 14-40)

This task changes only the reset and reapply logic. The DEBUG log line is updated in Task 3.

- [ ] **Step 1: Reset the swing sound to the script base**

In `applySuppressors`, find the reset block (currently lines 20-22):

```lua
    -- Reset to the gun's base (script) values so removal always restores vanilla.
    weapon:setSoundRadius(scriptItem:getSoundRadius())
    weapon:setSoundVolume(scriptItem:getSoundVolume())
```

Replace it with (adds the swing-sound reset, guarded so we never set a nil/empty sound):

```lua
    -- Reset to the gun's base (script) values so removal always restores vanilla.
    weapon:setSoundRadius(scriptItem:getSoundRadius())
    weapon:setSoundVolume(scriptItem:getSoundVolume())
    local baseSwingSound = scriptItem:getSwingSound()
    if baseSwingSound and baseSwingSound ~= "" then
        weapon:setSwingSound(baseSwingSound)
    end
```

- [ ] **Step 2: Reapply the suppressed sound when a suppressor is mounted**

Find the reapply loop (currently lines 24-31):

```lua
    -- Re-apply for the suppressor currently in its slot.
    for itemType, profile in pairs(RadGunMod.Suppressors) do
        local part = weapon:getWeaponPart(profile.slot)
        if part and part:getType() == itemType then
            weapon:setSoundRadius(math.max(0, weapon:getSoundRadius() - profile.radiusReduction))
            weapon:setSoundVolume(math.max(0, weapon:getSoundVolume() - profile.volumeReduction))
        end
    end
```

Replace it with (adds the swing-sound swap for the mounted-suppressor case, keyed by gun type):

```lua
    -- Re-apply for the suppressor currently in its slot.
    for itemType, profile in pairs(RadGunMod.Suppressors) do
        local part = weapon:getWeaponPart(profile.slot)
        if part and part:getType() == itemType then
            weapon:setSoundRadius(math.max(0, weapon:getSoundRadius() - profile.radiusReduction))
            weapon:setSoundVolume(math.max(0, weapon:getSoundVolume() - profile.volumeReduction))
            local suppressedSound = RadGunMod.SuppressedSounds[weapon:getType()]
            if suppressedSound then
                weapon:setSwingSound(suppressedSound)
            end
        end
    end
```

- [ ] **Step 3: Verify the swap and restore in-game**

Run `/reloadlua`. Spawn a Beretta (loaded) and an Octane9. Equip the Beretta as the primary hand item, then in the console check the live swing sound with no suppressor:

```lua
print(getPlayer():getPrimaryHandItem():getSwingSound())
```

Expected: `M9Shoot`

Attach the Octane9 to the Beretta's Canon slot (via the gun's right-click attach menu), then run the same line again:

```lua
print(getPlayer():getPrimaryHandItem():getSwingSound())
```

Expected: `M9ShootSuppressed`

Detach the Octane9, run the line a third time:

Expected: `M9Shoot`

Expected: no Lua errors in `console.txt`.

- [ ] **Step 4: Verify the audible behavior**

With the Octane9 attached, fire the Beretta. The engine should play the `M9ShootSuppressed` event. (If you have not yet supplied the `.ogg` + sound-script entry for `M9ShootSuppressed`, the shot will be silent or fall back — that is expected and confirms the swap is reaching the engine. The asset is delivered separately; see the design's Asset Contract.) Detach and fire again: the normal `M9Shoot` plays.

This step confirms the one technical risk from the design — that the engine reads the **instance** swing sound at fire time. If the suppressed event does NOT play with the asset present (normal sound plays despite `getSwingSound()` returning `M9ShootSuppressed`), STOP and apply the fallback in Task 2b before continuing.

- [ ] **Step 5: Commit**

```bash
git add RadGunMod/42/media/lua/client/RadGunModSuppressor.lua
git commit -m "Swap gun firing sound to suppressed variant when suppressor mounted"
```

---

## Task 2b: Fallback — ONLY if Task 2 Step 4 shows the instance swing sound is not read at fire time

Skip this task entirely if the suppressed sound plays correctly in Task 2 Step 4. It exists only for the documented technical risk.

If firing ignores the instance swing sound, the swap must happen on attach/detach instead of (or in addition to) the tick. The registry table and event names are unchanged; only the trigger moves.

**Files:**
- Modify: `RadGunMod/42/media/lua/client/RadGunModSuppressor.lua`
- Inspect: `RadGunMod/42/media/scripts/attachments/canon/octane_9.txt` (and the other `canon/*.txt`) for the existing `OnAttach` / `OnDetach` hook names

- [ ] **Step 1: Find the existing attach/detach Lua hooks**

Read one suppressor script to see how attach is already wired:

Run: `Grep` for `OnAttach|OnDetach|onPartChanged` in `RadGunMod/42/media/scripts/attachments/canon/`.
Expected: the scripts reference a callback (per CLAUDE.md, `RadGunMod.onPartChanged`). Note the exact function name and where it is defined.

- [ ] **Step 2: Re-apply the swing sound from that callback**

In the existing part-changed callback (the function the `OnAttach`/`OnDetach` fields point at), after its current body, call `applySuppressors` on the affected weapon so the swing sound is set at attach/detach time. Add this line inside that callback (replace `weapon` with the callback's actual weapon variable):

```lua
    applySuppressors(weapon)
```

If `applySuppressors` is local to `RadGunModSuppressor.lua` and the callback lives elsewhere, expose it by assigning it to the shared table at the top of `RadGunModSuppressor.lua`:

```lua
RadGunMod.applySuppressors = applySuppressors
```

and call `RadGunMod.applySuppressors(weapon)` from the callback.

- [ ] **Step 3: Re-verify Task 2 Step 4** (audible suppressed shot on attach, normal on detach). Expected: suppressed event plays when mounted.

- [ ] **Step 4: Commit**

```bash
git add RadGunMod/42/media/lua/client/RadGunModSuppressor.lua
git commit -m "Apply suppressed swing sound on attach/detach (engine ignores instance swing sound at fire time)"
```

---

## Task 3: Include the swing sound in DEBUG logging

**Files:**
- Modify: `RadGunMod/42/media/lua/client/RadGunModSuppressor.lua` (the DEBUG block, currently lines 33-39)

- [ ] **Step 1: Update the debug log line**

Find the DEBUG block (currently lines 33-39):

```lua
    -- Debug: log only when the value changes (on attach/detach), so it doesn't spam every tick.
    if DEBUG and debugLastRadius[weapon] ~= weapon:getSoundRadius() then
        debugLastRadius[weapon] = weapon:getSoundRadius()
        print("[RadGunMod] " .. tostring(weapon:getType())
            .. ": soundRadius=" .. weapon:getSoundRadius()
            .. " soundVolume=" .. weapon:getSoundVolume())
    end
```

Replace it with (adds the active swing sound to the same change-gated line):

```lua
    -- Debug: log only when the value changes (on attach/detach), so it doesn't spam every tick.
    if DEBUG and debugLastRadius[weapon] ~= weapon:getSoundRadius() then
        debugLastRadius[weapon] = weapon:getSoundRadius()
        print("[RadGunMod] " .. tostring(weapon:getType())
            .. ": soundRadius=" .. weapon:getSoundRadius()
            .. " soundVolume=" .. weapon:getSoundVolume()
            .. " swingSound=" .. tostring(weapon:getSwingSound()))
    end
```

- [ ] **Step 2: Verify the log includes the swing sound**

Run `/reloadlua`. With the Beretta equipped, attach then detach the Octane9 and check `console.txt`. Expected lines resembling:

```
[RadGunMod] Beretta: soundRadius=40 soundVolume=15 swingSound=M9ShootSuppressed
[RadGunMod] Beretta: soundRadius=100 soundVolume=30 swingSound=M9Shoot
```

(The radius/volume numbers depend on the suppressor used; the point is `swingSound` is present and toggles.)

- [ ] **Step 3: Commit**

```bash
git add RadGunMod/42/media/lua/client/RadGunModSuppressor.lua
git commit -m "Log active swing sound in suppressor DEBUG output"
```

---

## Task 4: Final end-to-end verification

**Files:** none (verification only)

- [ ] **Step 1: Full attach/fire/detach cycle**

Run `/reloadlua`. Spawn a loaded Beretta and each suppressor in turn (`Octane9`, `GM9`, `WolfmanFull`, etc.). For each:

1. Fire unsuppressed — normal `M9Shoot`.
2. Attach the suppressor — `getSwingSound()` returns `M9ShootSuppressed`; firing plays the suppressed event (or is silent if the asset is not yet supplied).
3. Detach — `getSwingSound()` returns `M9Shoot`; normal sound returns.

Expected: behavior is identical across all suppressors (the swap is keyed by gun, not by can), and `console.txt` shows no Lua errors.

- [ ] **Step 2: Negative case — gun not in the map**

Spawn the S&W 327 TRR8 revolver. Confirm it has no suppressor option (revolvers mount none by design) and that equipping/firing it produces no Lua error from the handler. Expected: `RadGunMod.SuppressedSounds["SW327TRR8"]` is `nil`, so no swap is attempted.

- [ ] **Step 3: No commit** (verification only — nothing changed).

---

## Self-Review

- **Spec coverage:**
  - Registry table (design component 1) → Task 1.
  - Handler reset + reapply swap (design component 2) → Task 2.
  - DEBUG logging (design component 3) → Task 3.
  - Verification steps (design "Verification") → Tasks 2 and 4.
  - Technical risk / fallback (design "Verification" step 4) → Task 2 Step 4 + Task 2b.
  - Edge cases: gun-not-in-map → Task 4 Step 2; nil swing sound guard → Task 2 Step 1; detach restore → Task 2 Step 3. All covered.
  - Asset contract is user-supplied and deferred (design), so no task creates audio — intentional, matches the "no placeholder assets" convention.
- **Placeholder scan:** No TBD/TODO; every code step shows full code; commands and expected output are concrete.
- **Type consistency:** `RadGunMod.SuppressedSounds` keyed by `weapon:getType()`; event names (`M9Shoot`, `M9ShootSuppressed`) consistent across Tasks 1–4; `applySuppressors` name matches the existing function and the Task 2b reference.
