# Compatible-Attachments Hover Tooltip — Design

**Date:** 2026-06-30
**Mod:** RadGunMod (Project Zomboid Build 42)
**Status:** Approved — ready for implementation planning
**Builds on:** the Weapon Modding Window (`docs/superpowers/specs/2026-06-29-weapon-modding-window-design.md`)

## Summary

Add an informational hover tooltip to each slot row of the weapon modding window.
Hovering a slot (filled or empty) while not dragging shows a small tooltip near
the cursor listing every attachment that fits **that slot on the gun being
modified**, color-coded by the player's current state (mounted / owned / not
owned). It is read-only and does not affect the existing drag-to-attach, `[X]`,
or drag-out interactions.

## Goals

- Hovering any slot row shows the parts compatible with that slot **on this gun**
  (filtered by each part's real `MountOn`, so a 9mm pistol shows pistol cans, not
  rifle cans).
- Each listed part is color-coded:
  - **Green**, suffixed **"(mounted)"** — the part currently in that slot.
  - **White** — a compatible part the player has in inventory (including bags).
  - **Gray/dim** — a compatible part the player does not currently have.
- The tooltip shows on **filled and empty** slots alike.
- The tooltip hides when the cursor leaves the slot or a drag begins (never
  obscures a drop).

## Non-Goals (V1)

- No icons in the tooltip (text + color only).
- No scrolling (per-slot lists are short, ≤ ~8 entries).
- No interactivity — purely informational, no click-through to attach.
- No text marker for owned vs. not-owned (color alone distinguishes them; only the
  mounted entry gets a "(mounted)" suffix).
- Only the three window slots (`Canon`, `Scope`, `Light`). The engine-managed
  `Clip` slot remains excluded from the window entirely.

## Decisions Log

| # | Decision | Choice | Rationale |
|---|----------|--------|-----------|
| 1 | Trigger | Hover a slot row → tooltip for that slot | User choice; contextual and tidy vs. one global list. |
| 2 | Content | Compatible part names + owned/mounted markers | User choice; useful at a glance, not just a reference list. |
| 3 | Owned vs. not-owned | Color only (white vs. gray) | User choice; keep it clean, no extra text. |
| 4 | Filled slots | Always show (mounted entry marked) | User choice; lets the player see alternatives + current. |
| 5 | Compatibility data source | Lazily-built, cached reverse map derived from real `MountOn` | DRY — reads the scripts' source of truth; no hand-maintained duplicate table. |

## Architecture

### Compatibility data (`RadGunMod.GunAttachments`)

A cached reverse map, built **once, lazily** on first use (not at file-load time,
to avoid load-order issues):

```lua
-- RadGunMod.GunAttachments[gunType][slot] = { { type = "RuggedOctane9", name = "Rugged Octane 9" }, ... }
```

**Build procedure:** iterate the attachment item types already enumerated by the
existing effect registries — `RadGunMod.Suppressors` (Canon), `RadGunMod.Sights`
(Scope), plus the X300 light (a small explicit `RadGunMod.Lights` list, since
lights have no effect registry yet). For each type:

1. Create a transient instance: `instanceItem("Base." .. type)` (global; takes a
   type string, returns an `InventoryItem`).
2. Read `part:getPartType()` (slot) and `part:getMountOn()` (a `List<string>` of
   `Base.<Gun>` entries), and `part:getName()` (display name).
3. For every gun in the `MountOn` list, append `{ type, name }` to
   `GunAttachments[gun][slot]`.

Because the enumeration source is the same registry a developer already edits when
adding a suppressor/sight (for its effect handler), new parts appear here
automatically — nothing to keep in sync. The cost (~30 transient items) is paid
once and cached.

**Alternative considered:** a hand-written `GunAttachments` table — rejected as
duplicated `MountOn` data and a third place to maintain alongside the scripts and
the compatibility docs.

### Per-state lookups (at hover time)

- **mounted:** `weapon:getWeaponPart(slot)`; compare its `getType()` to the entry.
- **owned:** `player:getInventory():containsTypeRecurse(type)` — recurse includes
  bags/holsters, matching the window's existing `containsRecursive` convention.

### Hover detection & rendering

- The window already computes `slotBoxAtMouse()` every frame for drag detection.
  Reuse it: in `prerender`, when **not** dragging (`ISMouseDrag.dragging` empty)
  and the cursor is over a slot box, record that slot as the hover target;
  otherwise clear it.
- The window renders the tooltip panel **on top** (after slots) near the cursor
  when a hover target is set. Rendering lives in a small dedicated helper so the
  window file stays focused.

### Components

- **New:** a compatibility module that lazily builds and caches
  `RadGunMod.GunAttachments` (and the small `RadGunMod.Lights` list).
- **Modified:** `RadGunModModWindow` — track the hovered slot in `prerender`
  (only when idle), and draw the tooltip in a helper called from `render`.
- The tooltip's per-line color/text logic (mounted/owned/not-owned) is contained
  in the helper.

## Data Flow

1. First time a tooltip is needed → build & cache `RadGunMod.GunAttachments`.
2. Each frame, `prerender`: if a drag is active, clear the hover target; else set
   it to `slotBoxAtMouse()` (or nil).
3. `render`: if a hover target is set, look up
   `GunAttachments[weapon:getType()][slot]`; for each entry compute its state
   (mounted via `getWeaponPart`, owned via `containsTypeRecurse`) and draw a line
   in the matching color; draw the panel sized to the longest line, positioned
   near the cursor and kept on-screen.

## Reuse vs. New

- **Reused:** `slotBoxAtMouse()` (hover hit-testing), `ISMouseDrag.dragging`
  (idle check), the `Suppressors`/`Sights` registries (part enumeration),
  `weapon:getWeaponPart`, `getInventory():containsTypeRecurse`, the window's
  `render`/`prerender` loop.
- **New:** the lazy `GunAttachments` builder + `RadGunMod.Lights`; the hover-target
  tracking; the tooltip render helper; IG_UI strings for the tooltip header and
  the "(mounted)" suffix.

## Testing / Success Criteria

In-game (`/reloadlua` for Lua; full restart only if new IG_UI strings are added),
watching `console.txt`:

1. Hovering the **Optic** slot on a Beretta M9 lists the pistol red dots (the ones
   whose `MountOn` includes `Base.BerettaM9`), not the rifle optics.
2. Hovering the **Canon** slot on the SCAR-H lists the rifle cans, not pistol cans.
3. A mounted part shows green with "(mounted)"; a part in the player's bag shows
   white; a part the player lacks shows gray.
4. The list updates correctly after attaching/removing a part (mounted/owned states
   change).
5. The tooltip appears on both filled and empty slots, and disappears while
   dragging a part and when the cursor leaves the slot.
6. The tooltip stays on-screen when hovering a slot near the screen edge.
7. No Lua errors in `console.txt`.

## Rollback

Additive: a new compatibility module, hover-target tracking + a render helper in
the window, and new IG_UI keys. Removing them restores the window to its current
behavior; no existing interaction is modified.
