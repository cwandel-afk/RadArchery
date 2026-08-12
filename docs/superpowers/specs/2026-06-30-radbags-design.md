# RadBags — Grid Inventory & Loot UI Overhaul

**Date:** 2026-06-30
**Status:** Implemented (Build 42). See "As-built deviations" below — several v1
decisions changed during in-game iteration.
**Mod id:** `RadBags` (new mod, separate from RadGunMod)
**Target:** Project Zomboid Build 42, public Steam Workshop release

## As-built deviations from this spec (v1, decided during implementation)

The body of this spec reflects the original design. The shipped v1 differs as follows:

- **Config UI → native Mod Options.** The in-window gear button/panel was dropped; all
  settings live in PZ's native `PZAPI.ModOptions` menu (`zz_RadBagsModOptions.lua`). More
  discoverable, no fragile in-window chrome.
- **Tile size instead of column count.** Instead of a configurable *column count* with
  width-filling tiles, v1 exposes a fixed **Tile width** and **Tile height** and derives
  how many columns fit the window (flex-wrap). Settings keys: `tileWidth`/`tileHeight`.
- **No "All" tab.** The aggregate All tab was implemented, then removed at the user's
  request (limited value + a marquee-vs-drag conflict on that tab). Tabs are one-per-
  container only; the active tab tracks the pane's current container.
- **Window geometry left to vanilla.** No custom move/resize persistence or forced
  default placement — vanilla `ISInventoryPage` already remembers window position/size,
  and our placement was overriding it.
- **Interaction seam is `self.mouseOverOption`, not `rowAt`.** (Also corrected in the
  plan.) `rowAt` is overridden only for mouse-wheel; the `mouseOverOption` writers
  (`onMouseMove`/`updateTooltip`/`onMouseUp`) are overridden for grid targeting. A
  `render()` override suppresses vanilla's list-row drag pass; the drag icon is drawn at
  the cursor in `renderGrid`.
- Unchanged and delivered: grid of uniform tiles with `xN` badges; wrapped names +
  condition + weight toggles; right-click / drag-drop / tooltip / equip parity;
  client-side + MP-safe; `withFallback` + capability-probe safety; single default theme
  with a registry seam.

## Summary

RadBags replaces Project Zomboid's default list-based inventory and loot windows
with a **grid of uniform item tiles**. The player's inventory opens as a movable
window (default bottom-right); loot opens as a movable window (default center
screen). Each window carries a **tab strip** across the top — one tab per
container/source plus an **All** tab — and a **gear** button opening a settings
panel. Players configure column count and how much detail each tile shows.
Theming is architected for but deferred past v1.

The mod is a **pure client-side reskin**: it reuses vanilla's context-menu,
drag-drop transfer, tooltip, stacking, sorting, and nearby-container discovery
by overriding only *rendering* and *hit-testing* on the vanilla UI classes.
This makes it multiplayer-safe and maximally compatible with other mods.

## Requirements (decided)

| Area | Decision |
|---|---|
| Audience | Public Workshop release — robustness, MP/co-op, mod compatibility matter |
| Scope of replacement | Fully replaces **both** the vanilla inventory and loot windows |
| Cell model | Uniform equal-sized square tiles; stacks of identical items show an always-on `xN` count badge |
| Interactions (v1) | Right-click context menu, drag & drop transfer, hover tooltips, equip/hotbar — all required |
| Tile detail toggles | Name label, Condition/durability, Weight & ammo/charge (each user-toggleable); stack count always-on |
| Layout | User-configurable column count; rows flex-wrap to fit (vertical scroll) |
| Inventory window | Movable/resizable; default bottom-right |
| Loot window | Movable/resizable; default center screen; tabs per nearby source (containers/corpse/floor) + All |
| Config UI | In-window gear button opens a live-applying settings panel |
| Config scope | Per-player client-side prefs (columns, detail toggles, window geometry, theme id) |
| Theming | Functional-first v1 (one clean default look); retro themes are a fast-follow, with the seam built now |

## Architecture

**Strategy: method-override, not fork.** RadBags loads after vanilla and replaces
specific methods on `ISInventoryPage` (the window frame) and `ISInventoryPane`
(the item area) with grid-aware versions. Originals are retained as `_vanilla`
references for fallback, and other mods' hooks continue to fire because we leave
the interaction methods intact.

**Two override surfaces:**

- **`ISInventoryPane`** — override `render` / `rendericons` / `renderdetails`
  (draw a flex-wrapping grid of uniform tiles) and `rowAt` + related
  hit-testing (map mouse → grid cell). **Do not touch** `onContext`,
  `onMouseDown` / `onMouseUp` / `ISInventoryPaneDraggedItems`, `updateTooltip`,
  `onMouseDoubleClick` / `doContextualDblClick`, `refreshContainer`, or sorting —
  they route through the hit-test, so re-pointing `rowAt` makes them operate on
  the grid unchanged.
- **`ISInventoryPage`** — override `createChildren` / layout to render the
  RadBags chrome: top tab strip + **All** tab, gear button, movable/resizable
  frame, and window placement (bottom-right for inventory, center for loot).
  Reuse the page's existing nearby-container discovery to populate the tabs.

**Safety flag.** A global `active` flag gates every override. Any override runs
inside a `withFallback()` wrapper: on error it logs once and reverts *that
window* to vanilla behavior for the session, so a RadBags bug can never brick a
player's inventory. On install, RadBags probes for the vanilla methods/fields it
depends on; if a required one is missing (e.g. after a game patch), it refuses to
activate and logs a clear message rather than half-patching.

## Components

Layered so pure/testable logic is separated from draw calls and vanilla coupling.
Dependencies point "downward" — `RadBagsCore` ← everything; `GridLayout`,
`Settings`, and `Theme` depend on nothing.

1. **`RadBagsCore`** — bootstrap + safety. Installs overrides on game start,
   holds `_vanilla` refs and the `active` flag, provides `withFallback()` and the
   install-time capability probe. Interface: `install()`, `isActive()`.
2. **`RadBagsGridLayout`** — pure geometry. Given pane width, column count, tile
   size, and item count → cell rects and total content height (flex-wrap).
   No drawing, no engine calls; **fully unit-testable**. Interface:
   `computeCells(width, opts, itemCount) -> {rects, contentHeight}`,
   `cellAt(x, y) -> index`.
3. **`RadBagsPaneSkin`** — `ISInventoryPane` override layer. `render` pulls the
   stacked, sorted item list from vanilla (`getActualUniqueItems`), asks
   `GridLayout` for rects, draws one `RadBagsTile` per rect. `rowAt`/hit-test
   delegates to `GridLayout.cellAt`. Depends on: GridLayout, Tile, Settings, Theme.
4. **`RadBagsTile`** — one-tile renderer. Given an item-stack + density settings
   + theme, draws icon, always-on stack badge, and enabled details
   (name / condition bar / weight+ammo/charge). Read-only on item data.
   Depends on: Theme, Settings.
5. **`RadBagsWindowChrome`** — `ISInventoryPage` override layer. Top tab strip,
   All tab, gear button, movable/resizable frame, per-window default placement.
   Depends on: Tabs, Settings, Theme.
6. **`RadBagsTabs`** — builds the tab list from the page's existing nearby-
   container/backpack discovery (inventory: pockets + equipped bags + All; loot:
   nearby containers/corpse/floor + All). Switching a per-container tab sets the
   pane's container via vanilla's container-switch path. Depends on: vanilla page data.
7. **`RadBagsSettings`** — per-player prefs + persistence. Column count, detail
   toggles, both windows' geometry, theme id. Interface: `get()`, `set(k,v)`,
   `save()`, `load()`. Depends on: nothing.
8. **`RadBagsSettingsPanel`** — the gear panel: column slider, detail on/off
   toggles, theme picker (default-only in v1). Live-applies via Settings.
   Depends on: Settings.
9. **`RadBagsTheme`** — skin abstraction. Central palette/font/border/tile-texture
   provider. v1 registers one `"default"` theme. Registry API
   (`register(id, tbl)`, `setActive(id)`) exists so retro themes register later
   with zero edits to Tile/Chrome/GridLayout. Depends on: nothing.

## Data flow

**Frame render (inventory or loot):**
1. Game shows the page — vanilla trigger (keybind for inventory, proximity for loot). Unchanged.
2. `RadBagsWindowChrome` lays out the tab strip from `RadBagsTabs`, reading the page's computed nearby-container/backpack list.
3. Active tab's container is set on the pane via vanilla's container-switch (or a merged view for **All**).
4. `RadBagsPaneSkin.render` gets the stacked/sorted list (`getActualUniqueItems`), calls `GridLayout.computeCells`, draws one `RadBagsTile` per rect.

**The "All" tab.** Per-container tabs simply set the pane container (no new logic).
"All" needs a read-only **aggregate** item list across the character's containers
(inventory) or nearby sources (loot). Display is merged; any *action* on an All
tile resolves back to that item's real container (the item knows its container),
so context menus and transfers stay correct. This aggregation is the **one place
RadBags adds data logic rather than inheriting it** — highest-care unit, guarded
and covered by the manual test matrix.

**Interaction seam — the hovered-item index (`self.mouseOverOption`).**
> **CORRECTION (2026-06-30, during Task 7):** An earlier draft of this spec said
> the seam is `rowAt`. Verified against real B42 `ISInventoryPane.lua`, that is
> wrong: `rowAt` is used only by `onMouseWheel`. The actual "which item is under
> the mouse" value is **`self.mouseOverOption`**, computed via an inline
> `(mouseY - headerHgt) / itemHgt` list formula and *written* in `onMouseMove`
> (line 795), `updateTooltip` (line 825), and `onMouseUp` (line 1261); every
> click/right-click/drag/double-click handler only *reads* it. So the reskin must
> override those `mouseOverOption` writers (not `rowAt`) to compute the index from
> `GridLayout.cellAt` in grid mode. `rowAt` is still overridden, but only to fix
> mouse-wheel scrolling. The rest of this section holds once the correct seam is
> repointed.

Vanilla interaction methods all resolve "which item is under the mouse?" via
`self.mouseOverOption`. Making that index grid-aware (via `GridLayout.cellAt`) yields:
- **Right-click** → `onContext` builds `ISInventoryPaneContextMenu` for the hit item — full vanilla menu **plus** actions injected by other mods (the compatibility win).
- **Drag & drop** → `onMouseDown` starts a drag of the hit stack; `onMouseUp` on a target pane/tab runs vanilla's transfer into that container. Dropping onto a *tab* transfers into that tab's container.
- **Hover tooltip** → `updateTooltip` shows the vanilla stat tooltip for the hovered item.
- **Equip / hotbar** → `onMouseDoubleClick`/`doContextualDblClick` and drag-to-equip resolve through the same hit-test.

**Config change.** Gear panel → `Settings.set` → mark pane dirty → next frame
`GridLayout` recomputes with new columns/tile size and `Tile` shows/hides detail
elements. Window drag/resize writes geometry to Settings on release. All local.

**Multiplayer.** RadBags reuses vanilla transfer actions (which already handle
client/server item movement) and adds no networked state, so it is a pure
client-side reskin — MP/co-op works with no extra work, and settings are per-client.

## Persistence

`RadBagsSettings` serializes a small table (column count, detail toggles,
per-window geometry, theme id) to a per-player file in the game write dir
(e.g. `Zomboid/Lua/RadBags_<username>.lua` via the standard file writer/reader).
Loaded into memory on game start; saved on change (debounced) and on window
drag/resize release. Missing/corrupt file → fall back to baked-in defaults and
rewrite a clean file. Not server- or save-bound; identical in SP and MP; survives
world deletion.

## Theming seam (built now, themes later)

Every color, font, border, and tile background flows through `RadBagsTheme` — no
component hard-codes a color. v1 registers exactly one theme (`"default"`, clean
and readable). The registry API and the gear panel's theme picker exist but list
only the default. Adding a retro theme later = one new registration file + assets,
zero edits to Tile/Chrome/GridLayout. Custom bitmap fonts and CRT/scanline
overlays are a documented future extension point on the theme table, **not v1 scope**.

## Error handling / safety

- `active` flag + `withFallback()` wraps each override; a runtime error logs once and reverts that window to vanilla for the session.
- Defensive guards on fragile bits: nil container, empty item list, missing expected vanilla field.
- Install-time capability probe: if a required vanilla method/field is absent, RadBags refuses to activate and logs a clear message rather than half-patching.

## Testing strategy

**Pure unit tests (no game running):**
- `RadBagsGridLayout` — column/flex-wrap math, `cellAt` boundary/rounding, empty and overflow item counts.
- `RadBagsSettings` — load/save round-trip, corrupt-file fallback to defaults.

**In-game manual test matrix (documented checklist):**
- Open/close inventory via keybind; open loot via proximity.
- Tab switching including All, on both windows.
- Each of the four interactions (right-click, drag-drop, tooltip, equip/hotbar) on both windows.
- Drag between inventory ↔ loot and drop onto tabs.
- Column-count change and each detail toggle applied live.
- Window move/resize geometry persists across a game restart.
- Fallback path: force an override error, confirm vanilla takes over cleanly.
- MP/co-op transfer sanity pass.

**Compatibility pass:**
- Load alongside a mod that injects right-click actions; confirm its menu items still appear (validates the inherited `onContext` claim).

## Out of scope for v1

- Tarkov-style size-based multi-cell items (uniform tiles only).
- Multiple shipped themes / theme-switching UI beyond the default entry.
- CRT/scanline overlay effects and custom bitmap fonts.
- Native Mod Options menu integration (gear panel only).

## Open items to resolve during planning

- Exact vanilla method/field names on `ISInventoryPage` / `ISInventoryPane` to
  override vs. leave, verified against the shipped B42 Lua (Umbrella stubs are
  type-only; confirm signatures against the real client scripts).
- Precise write-dir file API for per-player settings persistence in B42.
- How the pane receives the merged "All" item list without breaking vanilla
  assumptions that a pane maps to a single `ItemContainer`.
