# RadBags — Dark Pixel Theme (design)

Date: 2026-07-02
Mod: RadBags (`C:\Users\cwand\Zomboid\mods\RadBags`)

## Goal

Add a second, opt-in visual theme to RadBags called **Dark Pixel** — a dark-fantasy
retro-RPG aesthetic (Diablo / Grim Dawn / Path of Exile older-UI inspired): near-black
charcoal panels, forged-metal gold frames, riveted corners, and saturated red/blue/green
accents for high-contrast readability. The user selects it from the game's Options menu
(native Build 42 Mod Options), exactly like the existing tile width/height settings.

This replaces the previously-mooted "Retro Theme" idea (README mentions "a retro look" as
a placeholder example) — Dark Pixel is the concrete second theme.

## Current state (as-found)

- `RadBagsTheme.lua` is a registry: `register(id, tbl)` / `setActive(id)` / `active()`.
  A theme table holds flat colors (`tileBg`, `tileBorder`, `tileHover`, `text`, `badge`,
  `conditionGood`, `conditionBad`), a `font`, and spacing (`padX`, `padY`, `gap`, `iconSize`).
  **Only `"default"` is registered.**
- `RadBagsSettings.defaults.theme = "default"` exists, **but the setting is dead**:
  `RadBagsTheme.setActive()` is never called from settings, and Mod Options exposes no
  theme picker. No theme other than default can currently be chosen at runtime.
- `RadBagsTile.draw` (`RadBagsTile.lua`) renders each tile procedurally — `drawRect` bg,
  `drawRectBorder` 1px border, icon, wrapped name, `x{n}` badge, condition bar, weight.
  No textures.
- `RadBagsWindowChrome.lua` draws the tab strip with **hardcoded** colors
  (`self:drawRect(x, 2, tab._w, TAB_H, a, 0.2, 0.2, 0.25)`), not theme-driven.
- `zz_RadBagsModOptions.lua` builds the native Build 42 Mod Options page via
  `PZAPI.ModOptions` (sliders for tileWidth/tileHeight, tickboxes for the detail toggles).
  On Apply it mirrors values into `RadBagsSettings`, persists, and marks windows dirty.
  `PZAPI.ModOptions` supports `addComboBox` (`addItem` / `getValue` / `setValue`).

## Design

### 1. Theme schema extension (backward-compatible)

Add **optional** fields to the theme table. The renderer acts on each only when present,
so `"default"` — which omits them — renders pixel-identically to today.

| New field | Type | Effect |
|---|---|---|
| `innerPanel` | color `{r,g,b,a}` | darker inset fill inside the tile → recessed-slot depth |
| `frameBevel` | bool | draw a 2-tone forged border instead of the flat 1px border |
| `frameHighlight` | color | bevel light edge (top-left) — used when `frameBevel` |
| `frameShadow` | color | bevel dark edge (bottom-right) — used when `frameBevel` |
| `cornerPips` | `{color={r,g,b,a}, size=<px>}` | small squares in the 4 corners → riveted frame |
| `tabActiveBg` | color | active tab fill (window chrome) |
| `tabInactiveBg` | color | inactive tab fill |
| `tabBorder` | color | tab strip border/separator |
| `tabText` | color | tab label color |

Consumers read each with a guard and fall back to current behavior when absent:
`RadBagsTile.draw` and the tab renderer in `RadBagsWindowChrome`.

### 2. Dark Pixel palette

Colors are PZ 0.0–1.0 RGBA. Final values may be nudged during implementation for
readability, but stay within this intent:

- `tileBg` charcoal near-black `~0.06, 0.06, 0.07, 0.92`
- `innerPanel` darker `~0.03, 0.035, 0.04, 0.95`
- `tileBorder` muted gold `~0.62, 0.49, 0.20, 1.0`
- `frameBevel = true`; `frameHighlight` lighter gold `~0.80, 0.66, 0.32`; `frameShadow`
  near-black `~0.12, 0.10, 0.06`
- `cornerPips = { color = ~0.80,0.66,0.32,1.0, size = 3 }`
- `tileHover` warm gold glow `~0.34, 0.28, 0.14, 0.95`
- `text` warm parchment off-white `~0.86, 0.82, 0.70, 1.0`
- `badge` bright gold `~1.0, 0.84, 0.34, 1.0`
- `conditionGood` saturated green `~0.30, 0.75, 0.25, 1.0`
- `conditionBad` blood-red `~0.80, 0.15, 0.12, 1.0`
- Tabs: `tabInactiveBg ~0.05,0.05,0.06`, `tabActiveBg ~0.14,0.11,0.05` (warm),
  `tabBorder ~0.62,0.49,0.20`, `tabText ~0.86,0.82,0.70`
- `font = UIFont.Small`, spacing same as default (`padX=12, padY=12, gap=10, iconSize=40`)

**Known limitation:** PZ ships no true serif/engraved font exposed to Lua, so the
"engraved serif" descriptor is approximated by palette + framing, not typography. Documented,
not faked.

### 3. Renderer changes

**`RadBagsTile.draw`** (order preserved; all new steps guarded):
1. bg rect (hover uses `tileHover`) — unchanged.
2. If `theme.innerPanel`: draw an inset darker rect (a few px inset) before the icon.
3. Border: if `theme.frameBevel`, draw `frameHighlight` on the top/left edges and
   `frameShadow` on the bottom/right edges (2px) instead of the single `drawRectBorder`;
   else current flat border.
4. icon / name / badge / condition bar / weight — unchanged.
5. If `theme.cornerPips`: draw 4 small filled squares (`cornerPips.size`) at the corners.

**`RadBagsWindowChrome.lua`**: replace the hardcoded tab colors with
`theme.tabActiveBg` / `tabInactiveBg` / `tabBorder` / `tabText`, each falling back to the
current constants when the active theme lacks them (so default is unchanged).

### 4. Selection wiring (the game Options menu)

- Register `"darkpixel"` in `RadBagsTheme.lua` next to `"default"`.
- Apply the saved choice at load so it's live before the options screen is ever opened:
  after both themes register, call `RadBagsTheme.setActive(RadBagsSettings.get().theme)`.
  (`RadBagsSettings.get()` lazy-loads; the global exists because `RadBagsSettings.lua`
  loads before `RadBagsTheme.lua` alphabetically.)
- In `zz_RadBagsModOptions.lua`:
  - `addComboBox("theme", "Theme")` with items **Default** (id `default`) and
    **Dark Pixel** (id `darkpixel`); select the item matching current `s.theme`.
  - In `applyToSettings`: read the combo, map selection → theme id, write `s.theme`,
    `RadBagsSettings.save()`, `RadBagsTheme.setActive(s.theme)`, then mark windows dirty
    (existing logic) so open bags rebuild with the new look immediately.
- Keep `"default"` as the shipped default; Dark Pixel is opt-in.

An index↔id map lives in the Mod Options module (combo indices are integers); adding future
themes = one palette table + one `addItem` + one map entry.

### 5. Testing

- Extend `tests/settings_spec.lua`: `merge` preserves a valid `theme` string; a non-string
  `theme` falls back to the default.
- Add `tests/theme_spec.lua`: both `default` and `darkpixel` register; `darkpixel` has all
  required color keys; `setActive("bogus")` leaves the active theme unchanged and `active()`
  still returns a valid table; `active()` falls back to default when the active id is missing.
- Manual acceptance:
  1. Enable mod, open game Options → Mod Options → RadBags, set Theme = Dark Pixel, Apply.
  2. Open a bag: dark charcoal tiles with gold beveled frames + corner pips, warm text,
     blood-red low-condition bar, themed tab strip.
  3. Switch back to Default, Apply: grid is pixel-identical to pre-change behavior.
  4. Restart game: chosen theme persists and is active at first bag open.

## Blast radius

- `42/media/lua/client/RadBags/RadBagsTheme.lua` — new theme + apply-on-load
- `42/media/lua/client/RadBags/RadBagsTile.lua` — guarded frame/inner-panel/pip drawing
- `42/media/lua/client/RadBags/RadBagsWindowChrome.lua` — theme-driven tab colors
- `42/media/lua/client/RadBags/zz_RadBagsModOptions.lua` — theme combo + apply
- `README.md` — document the theme and the Options picker
- `tests/settings_spec.lua`, `tests/theme_spec.lua` — coverage

## Non-goals

- No image/texture frame assets (deferred per user preference on placeholder art).
- No custom fonts.
- No new theme-authoring UI beyond the Mod Options dropdown.
