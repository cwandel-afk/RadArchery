# Suppressor-Swapped Firing Sound — Design

**Date:** 2026-06-16
**Mod:** RadGunMod (Project Zomboid Build 42)
**Status:** Approved design, pending implementation plan

## Problem

When a suppressor is attached to a gun, it sounds identical to firing without one.
The existing suppressor handler reduces `SoundRadius` and `SoundVolume` (zombie
hearing range and loudness), but the actual audio event that plays is unchanged, so
to the player it sounds the same. We want a distinct suppressed firing sound while a
suppressor occupies the gun's `Canon` slot, reverting to the normal sound when removed.

## Approach

Extend the existing `RadGunModSuppressor.lua` reset-then-reapply tick (approach A of
three considered). The handler already walks the `Canon` slot every tick and resets
then re-applies radius/volume; we add the swing-sound swap into the same pass. No new
event wiring, no new files. Rejected alternatives: a separate handler file (duplicates
slot-detection and tick wiring) and an attach/detach-only event swap (must independently
re-cover re-equip, save/load, and pick-up-already-suppressed edge cases the tick already
handles — more fragile for no gain at this scale).

The firing sound is keyed **per gun** (not per suppressor, not a single global sound): a
suppressed Beretta and a future suppressed rifle should sound different, but the specific
can matters far less than the gun/caliber.

## Components

### 1. Registry table — `lua/shared/RadGunModRegistry.lua`

Add a new table mapping gun item type to its suppressed `SwingSound` event name:

```lua
RadGunMod.SuppressedSounds = {
    Beretta = "M9ShootSuppressed",   -- gunType (getType()) -> suppressed SwingSound event
}
```

A gun absent from this table keeps its normal sound even when suppressed — a safe
default so unfinished/new guns never break. Currently only the Beretta mounts
suppressors (revolvers get none by design), so it is the only initial entry.

### 2. Handler — extend `applySuppressors()` in `lua/client/RadGunModSuppressor.lua`

Mirror the existing radius/volume logic within the same function:

- **Reset (every tick):** `weapon:setSwingSound(scriptItem:getSwingSound())` — restores
  the script base so detaching always cleanly reverts. Guard against a nil/empty base so
  the live sound is never set to nil.
- **Reapply:** inside the existing loop that detects a suppressor in the `Canon` slot, if
  `RadGunMod.SuppressedSounds[weapon:getType()]` is set, call `weapon:setSwingSound(...)`
  with that event.

No changes to the event registration — `OnEquipPrimary`, `OnEquipSecondary`, and
`OnPlayerUpdate` already invoke `applySuppressors`.

### 3. DEBUG logging

Extend the existing change-only debug log (currently prints `soundRadius`/`soundVolume`)
to also print the active swing sound, so attach/detach transitions are visible in
`console.txt` without spamming every tick.

## Data Flow

```
OnPlayerUpdate (per tick)
  -> applySuppressors(primaryHandItem)
       -> reset: setSwingSound(scriptItem base), setSoundRadius/Volume(base)
       -> if Canon-slot suppressor present:
            -> subtract radius/volume reduction
            -> if gun in SuppressedSounds map: setSwingSound(suppressed event)
  -> next shot: engine reads instance swing sound -> plays suppressed event
```

## Asset Contract (user-supplied, deferred)

For each gun listed in `SuppressedSounds`, the user provides:

1. A suppressed-shot `.ogg` audio asset.
2. A sound-script entry defining the referenced event name (e.g. `M9ShootSuppressed`).

Per project convention, no placeholder audio is scaffolded. The Lua is harmless without
the asset; until the event resolves, the registry entry can be present (event simply does
not play) or omitted. The mechanism and the asset land independently.

## Error Handling / Edge Cases

- Gun not in the map → no swap, normal sound plays.
- Suppressor detached → reset line restores the script base sound on the next tick.
- `getSwingSound()` returns nil/empty → guard so the live swing sound is never set to nil.
- `/reloadlua` → handler re-registers cleanly; tick reapplies current slot state.

## Verification (in-game)

1. Spawn a Beretta and a suppressor. Fire unsuppressed — note the sound.
2. Attach the suppressor, fire — the suppressed event plays.
3. Detach, fire — the original sound returns.
4. Steps 2–3 confirm the engine reads the **instance** swing sound at fire time (the one
   technical risk). If it instead caches from the script item, fall back to setting the
   sound in attach/detach callbacks — same registry table, same values, same event names.

## Out of Scope (YAGNI)

- Per-suppressor sounds — design chose per-gun keying.
- Multiplayer remote-shot audio — inherits the same local-client limitation the existing
  radius/volume handler already has; not addressed here.
- Revolver / S&W 327 TRR8 — mounts no suppressors by design.
