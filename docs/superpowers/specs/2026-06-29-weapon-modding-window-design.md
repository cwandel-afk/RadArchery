# Weapon Modding Window — Design (V1)

**Date:** 2026-06-29
**Mod:** RadGunMod (Project Zomboid Build 42)
**Status:** Approved — ready for implementation planning

## Summary

A custom in-game UI window for attaching and removing weapon attachments by
drag-and-drop. The window is opened by right-clicking a gun in the inventory and
shows, for that gun: its name, its inventory icon, and one slot per attachment
type the gun supports. The player drags compatible parts from their inventory
onto slots to attach them, and drags out (or clicks an `[X]`) to remove them.

The window is a **visual front-end** over the engine's existing weapon-part
system. It does not reimplement attach logic: it calls the same
`attachWeaponPart` / `detachWeaponPart` engine methods the native right-click
flow uses, so every existing mod handler (suppressor sound swap, sight hit-chance,
light toggle, dynamic magazine, model refresh) keeps working unchanged.

## Goals

- Right-click a gun → "Modify Weapon" → window opens pre-loaded with that gun.
- Show gun name + large inventory icon + the gun's supported attachment slots.
- Drag a compatible part from inventory onto a slot to attach it.
- Remove a mounted part by dragging it out **or** clicking an `[X]` on the slot.
- Enforce the mod's real rules: slot/`PartType` match, `MountOn` compatibility,
  and a screwdriver in inventory. Refused drops show a reason; nothing changes.
- Keep the display area a swappable component so a 3D model can replace the icon
  in a later refinement pass.

## Non-Goals (explicitly out of V1)

- Live 3D gun model (icon only; the display widget is built swap-ready).
- Standalone/empty window or hotkey entry (right-click entry only).
- Stat preview / before-after comparison of attachment effects.
- Search / filter / list of compatible parts.
- Controller support.
- Full multiplayer verification (built character-safe; MP testing deferred).

## Decisions Log

| # | Decision | Choice | Rationale |
|---|----------|--------|-----------|
| 1 | Entry point | Right-click gun → "Modify Weapon" | Most discoverable; matches how players already interact with items. No empty-window drop slot needed. |
| 2 | Gun display | Inventory icon now, built as a swappable widget for 3D later | Zero feasibility risk for V1; `ISUI3DScene` confirmed to exist for a future upgrade. |
| 3 | Drop validation | Full rules — slot/`PartType` + `MountOn` + screwdriver | Keeps the window consistent with the native flow and the rest of the mod. |
| 4 | Removal | Drag out **and** `[X]` button | Covers both player instincts; `[X]` is a clear affordance. |
| 5 | Slot set source | Explicit `RadGunMod.GunSlots` registry table | Matches existing explicit-registry style (`ModGuns`, `DynamicMags`); only 5 guns; avoids a script-scan and still allows label/order control. |

## Architecture

A single custom `ISPanel` window composed of small focused sub-widgets. PZ's
native inventory drag system is the drag **source** (`getDraggedItems()`); the
engine's `attachWeaponPart` / `detachWeaponPart` are the **action layer**.

Alternatives considered and rejected:
- Extending the native `ISInventoryPaneContextMenu` weapon-part submenu — it is a
  menu, not a window; cannot show the model/slots layout requested.
- A fully custom drag system — unnecessary; PZ's inventory drag already works and
  players know it.

### Component tree

```
RadGunModModWindow (ISPanel)          one instance, opened per-gun
 ├─ GunDisplay (swappable widget)      V1: large inventory icon + gun name; 3D-ready seam
 ├─ SlotRow (one per supported slot)   slot label + a SlotBox
 │    └─ SlotBox (drop target)         shows mounted part icon or "empty"; has [X] remove button
 └─ status line                        shows the reason a drop was refused
```

### Data layer (added to the shared registry)

```lua
-- which slots each gun exposes in the window, in display order.
-- A gun's list is the set of PartType values among parts whose MountOn
-- includes that gun. Each list is confirmed against the gun/part scripts
-- during planning; the values below are the expected shape, not final.
RadGunMod.GunSlots = {
  BerettaM9 = { "Canon", "Scope" },
  Glock19   = { "Canon", "Scope" },
  FNSCARH   = { "Canon", "Scope", "Clip" },
  HKG36C    = { "Canon", "Scope", "Clip" },
  -- SW327TRR8 (revolver): included only if it has compatible mod parts;
  -- if none, it is omitted (see rule below).
}

-- friendly slot labels (slot PartType -> display text)
RadGunMod.SlotLabels = {
  Canon = "Muzzle", Scope = "Optic", Clip = "Magazine",
  Light = "Light", RecoilPad = "Recoil Pad", Sling = "Sling", Stock = "Stock",
}
```

**Rule:** the "Modify Weapon" context entry appears only for a gun that has an
entry in `GunSlots` with at least one slot. A gun with no compatible mod
attachments (potentially the revolver) is simply omitted — no empty window is
ever shown. The label set covers all PZ part slots the mod uses, including the
mod's custom `Light` slot.

## Layout (V1)

```
┌─ Modify: FN SCAR-H ──────────────[X]┐
│                                      │
│            ┌──────────┐              │
│            │   gun    │              │
│            │   icon   │              │
│            └──────────┘              │
│                                      │
│   Muzzle   [ SureFire SOCOM762 ] [x] │
│   Optic    [   (empty slot)     ]    │
│   Magazine [ SCAR-H Magazine    ] [x]│
│                                      │
│  > Screwdriver required to attach    │
└──────────────────────────────────────┘
```

## Data Flow

1. **Open** — right-click a gun in inventory → "Modify Weapon" context entry →
   open `RadGunModModWindow` bound to `(weaponItem, player)`. Window reads
   `GunSlots[weapon:getType()]`, then `weapon:getWeaponPart(slot)` for each slot
   to render current contents.
2. **Drop a part** — player drags a part from inventory onto a `SlotBox`. On drop,
   validate in order: (a) dragged item is a `WeaponPart`; (b) its `PartType`
   matches the slot; (c) its `MountOn` includes this gun; (d) a non-broken
   screwdriver is in the player's inventory (reuse `RadGunMod.hasScrewdriver`
   logic). All pass → `weapon:attachWeaponPart(player, part)` (engine moves the
   part from inventory onto the gun and fires existing `OnAttach` / model-refresh
   hooks). Any fail → show the specific reason in the status line; no change.
3. **Remove** — drag the slot's part back to inventory **or** click its `[X]`.
   Validate screwdriver present → `weapon:detachWeaponPart(player, part)` (returns
   the part to inventory).
4. **Refresh** — after any attach/detach, and on a light `prerender` re-read, the
   window re-reads all slots so it stays correct even if the gun changes through
   the native menu or a handler (e.g. the dynamic SCAR-H magazine appearing on
   load). The window closes if the bound gun leaves the player's inventory.

## Reuse vs. New

**Reused, untouched:**
- All existing item scripts and their `CanAttach` / `CanDetach` / `OnAttach` /
  `OnDetach` wiring.
- `RadGunMod.hasScrewdriver`, `RadGunMod.onPartChanged` (model refresh).
- Every client handler (`RadGunModSuppressor`, `RadGunModSight`, `RadGunModLight`,
  `RadGunModDynamicMag`, `RadGunModReloadSound`) — they react to the same engine
  attach events, so they need zero changes.

**New:**
- `media/lua/client/ui/` — the window and widgets (`RadGunModModWindow`,
  `GunDisplay`, `SlotRow`/`SlotBox`).
- A context-menu hook (`OnFillInventoryObjectContextMenu`) adding "Modify Weapon"
  for mod guns.
- `RadGunMod.GunSlots` + `RadGunMod.SlotLabels` in the shared registry.
- Translation keys: window title, slot labels, and drop-refusal messages.

## Engine touchpoints (verified against Umbrella 42.17.0 stubs)

- `HandWeapon:attachWeaponPart(character, part, doChange)` — attach with character
  context (matches native timed-action/screwdriver semantics).
- `HandWeapon:detachWeaponPart(character, part, doChange)` — detach back to inventory.
- `HandWeapon:getWeaponPart(slotType)` — read current slot contents.
- `ISUI3DScene` exists (vehicle mechanics UI) — confirms the future 3D upgrade
  path is real; not used in V1.

## Testing / Success Criteria

Tested in-game (no build step; `/reloadlua` to iterate):

1. Right-clicking a mod gun that has compatible attachments shows "Modify
   Weapon"; non-mod items and guns with no compatible parts do not.
2. Window shows the correct name, icon, and slot set for each supported gun.
3. Dragging a compatible suppressor/sight/mag onto its slot attaches it; the part
   leaves inventory; the gun's existing handler effect applies (e.g. suppressor
   quiets the shot, sight changes hit chance).
4. Dragging an incompatible part (wrong gun / wrong slot) is refused with a reason
   and no change.
5. With no screwdriver, attach and detach are both refused with a reason.
6. Removing via drag-out and via `[X]` both return the part to inventory.
7. Window reflects changes made through the native right-click menu while open.
8. Window closes cleanly when the gun is dropped/removed from inventory.
9. `console.txt` shows no Lua errors through the above.

## Rollback

All new code is additive and isolated under `media/lua/client/ui/` plus two new
registry tables and one context-menu hook. Removing the new files, the two
registry tables, and the context-menu hook fully reverts the mod to its current
behavior; no existing file is modified destructively.
