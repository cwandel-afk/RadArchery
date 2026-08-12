# RadBags Dark Pixel Theme Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an opt-in "Dark Pixel" theme (dark-fantasy ARPG look) to RadBags, selectable from the game's Options → Mod Options menu alongside the existing tile settings.

**Architecture:** RadBags already has a theme registry (`RadBagsTheme.register/setActive/active`) that only ships a `"default"` theme, and a `theme` setting that is currently never applied. This plan registers a second `"darkpixel"` theme, extends the theme schema with **optional** fields the tile/tab renderers act on only when present (so `"default"` is byte-identical to today), wires the dead `theme` setting to a Mod Options combo box, and applies the saved theme at load.

**Tech Stack:** Project Zomboid Build 42 Lua (Kahlua/Lua 5.1), `PZAPI.ModOptions` native mod-options API, stock-lua5.1 offline test harness (`tests/run.lua`).

## Global Constraints

- **Default theme unchanged:** the `"default"` theme must render pixel-identically to today. All new theme fields are optional; every consumer guards on their presence and falls back to current behavior when absent. `"default"` does NOT set any new field.
- **No image/texture assets** and **no custom fonts** — the ARPG look is achieved procedurally (drawn rects) with `font = UIFont.Small`.
- **Colors are PZ RGBA floats 0.0–1.0**, tables of the form `{ r=, g=, b=, a= }`.
- **`"default"` remains the shipped default**; Dark Pixel is opt-in.
- **File load order (alphabetical, client):** `00_RadBagsCore` → `RadBagsSettings` → `RadBagsTheme` → … → `zz_RadBagsModOptions` (last). Do not add a load-time call that requires a game-only global (e.g. `getFileReader`) into a file that the offline tests `require`.
- **Offline tests** run with stock Lua 5.1 and have no game globals; any spec that requires `RadBagsTheme.lua` must first stub `UIFont`.
- Base mod path: `C:\Users\cwand\Zomboid\mods\RadBags`. Paths below are relative to that unless noted.

---

### Task 1: Register the Dark Pixel theme + apply-from-settings hook

**Files:**
- Modify: `42/media/lua/client/RadBags/RadBagsTheme.lua`
- Create: `tests/theme_spec.lua`
- Modify: `tests/run.lua`

**Interfaces:**
- Consumes: `RadBagsTheme.register/setActive/active` (existing), `RadBagsSettings.get()` (existing, runtime-only).
- Produces:
  - A registered theme id `"darkpixel"` whose table includes the new optional fields: `innerPanel`, `frameBevel` (bool), `frameHighlight`, `frameShadow` (colors), `cornerPips` (`{color={r,g,b,a}, size=<int>}`), `tabActiveBg`, `tabInactiveBg`, `tabBorder`, `tabText` (colors) — consumed by Tasks 3 & 4.
  - `RadBagsTheme.applyFromSettings()` — reads `RadBagsSettings.get().theme` and calls `setActive`; safe to call when `RadBagsSettings` is absent. Called by Task 5.

- [ ] **Step 1: Write the failing test** — create `tests/theme_spec.lua`:

```lua
-- Stub the game-only UIFont global BEFORE requiring RadBagsTheme (it reads UIFont.Small
-- at module load). Offline stock-lua5.1 has no game globals.
UIFont = UIFont or { Small = "Small", Medium = "Medium", Large = "Large" }

package.path = package.path .. ";../42/media/lua/client/RadBags/?.lua"
require("RadBagsTheme")

describe("RadBagsTheme registry", function()
    it("registers both default and darkpixel", function()
        assertTrue(RadBagsTheme._themes["default"] ~= nil, "default registered")
        assertTrue(RadBagsTheme._themes["darkpixel"] ~= nil, "darkpixel registered")
    end)

    it("darkpixel has the required base + frame color keys", function()
        local t = RadBagsTheme._themes["darkpixel"]
        for _, k in ipairs({ "tileBg", "tileBorder", "tileHover", "text", "badge",
                             "conditionGood", "conditionBad",
                             "innerPanel", "frameHighlight", "frameShadow", "cornerPips",
                             "tabActiveBg", "tabInactiveBg", "tabBorder", "tabText" }) do
            assertTrue(t[k] ~= nil, "darkpixel has " .. k)
        end
        assertEqual(t.frameBevel, true, "darkpixel frameBevel on")
    end)

    it("setActive switches the active theme", function()
        RadBagsTheme.setActive("darkpixel")
        assertEqual(RadBagsTheme.active(), RadBagsTheme._themes["darkpixel"])
    end)

    it("setActive ignores an unknown id (active unchanged)", function()
        RadBagsTheme.setActive("darkpixel")
        RadBagsTheme.setActive("does-not-exist")
        assertEqual(RadBagsTheme.active(), RadBagsTheme._themes["darkpixel"])
    end)

    it("active() falls back to default when the active id is missing", function()
        RadBagsTheme._activeId = "ghost"
        assertEqual(RadBagsTheme.active(), RadBagsTheme._themes["default"])
        RadBagsTheme.setActive("default")
    end)

    it("applyFromSettings applies the settings theme", function()
        local realSettings = RadBagsSettings
        RadBagsSettings = { get = function() return { theme = "darkpixel" } end }
        RadBagsTheme.applyFromSettings()
        assertEqual(RadBagsTheme.active(), RadBagsTheme._themes["darkpixel"])
        RadBagsSettings = realSettings
        RadBagsTheme.setActive("default")
    end)

    it("applyFromSettings is a no-op when RadBagsSettings is absent", function()
        local realSettings = RadBagsSettings
        RadBagsSettings = nil
        RadBagsTheme.applyFromSettings()   -- must not error
        assertEqual(RadBagsTheme.active(), RadBagsTheme._themes["default"])
        RadBagsSettings = realSettings
    end)
end)
```

- [ ] **Step 2: Register the spec in the runner** — edit `tests/run.lua`, add after the `require("settings_spec")` line (line 31):

```lua
require("theme_spec")
```

- [ ] **Step 3: Run the tests to verify they fail**

Run (from the `tests` directory):
```bash
cd "/c/Users/cwand/Zomboid/mods/RadBags/tests" && lua run.lua
```
Expected: FAIL — `theme_spec` errors/asserts because `darkpixel` is not registered and `RadBagsTheme.applyFromSettings` is nil (e.g. `attempt to call field 'applyFromSettings' (a nil value)` or `darkpixel registered: expected truthy got nil`).

- [ ] **Step 4: Implement — register `darkpixel` and add `applyFromSettings`** in `42/media/lua/client/RadBags/RadBagsTheme.lua`. Append AFTER the existing `RadBagsTheme.register("default", { ... })` block (after line 25):

```lua

RadBagsTheme.register("darkpixel", {
    -- Dark-fantasy ARPG palette (Diablo / Grim Dawn / PoE older-UI inspired).
    tileBg         = { r = 0.06,  g = 0.06,  b = 0.07, a = 0.92 },
    innerPanel     = { r = 0.03,  g = 0.035, b = 0.04, a = 0.95 }, -- recessed slot
    tileBorder     = { r = 0.62,  g = 0.49,  b = 0.20, a = 1.0  }, -- muted gold keyline
    frameBevel     = true,
    frameHighlight = { r = 0.80,  g = 0.66,  b = 0.32, a = 1.0  }, -- top/left forged edge
    frameShadow    = { r = 0.12,  g = 0.10,  b = 0.06, a = 1.0  }, -- bottom/right edge
    cornerPips     = { color = { r = 0.80, g = 0.66, b = 0.32, a = 1.0 }, size = 3 },
    tileHover      = { r = 0.34,  g = 0.28,  b = 0.14, a = 0.95 }, -- warm gold glow
    text           = { r = 0.86,  g = 0.82,  b = 0.70, a = 1.0  }, -- warm parchment
    badge          = { r = 1.0,   g = 0.84,  b = 0.34, a = 1.0  },
    conditionGood  = { r = 0.30,  g = 0.75,  b = 0.25, a = 1.0  },
    conditionBad   = { r = 0.80,  g = 0.15,  b = 0.12, a = 1.0  }, -- blood red
    -- Window-chrome tab strip (RadBagsWindowChrome reads these).
    tabInactiveBg  = { r = 0.05,  g = 0.05,  b = 0.06, a = 0.85 },
    tabActiveBg    = { r = 0.14,  g = 0.11,  b = 0.05, a = 0.95 },
    tabBorder      = { r = 0.62,  g = 0.49,  b = 0.20, a = 1.0  },
    tabText        = { r = 0.86,  g = 0.82,  b = 0.70, a = 1.0  },
    font           = UIFont.Small,
    padX = 12, padY = 12, gap = 10, iconSize = 40,
})

-- Apply the saved theme id from settings. Safe to call before settings exist (no-op).
-- NOT called at file-load here: the offline tests require this file with no getFileReader
-- global, and RadBagsSettings.get() would crash. zz_RadBagsModOptions calls this at real
-- game load (after settings + all themes are registered).
function RadBagsTheme.applyFromSettings()
    if not (RadBagsSettings and RadBagsSettings.get) then return end
    local s = RadBagsSettings.get()
    if s and type(s.theme) == "string" then RadBagsTheme.setActive(s.theme) end
end
```

- [ ] **Step 5: Run the tests to verify they pass**

Run:
```bash
cd "/c/Users/cwand/Zomboid/mods/RadBags/tests" && lua run.lua
```
Expected: PASS — all `theme_spec` cases pass; `gridlayout_spec` and `settings_spec` still pass; final line `N tests, 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add "RadBags/42/media/lua/client/RadBags/RadBagsTheme.lua" "RadBags/tests/theme_spec.lua" "RadBags/tests/run.lua"
git commit -m "feat(radbags): register Dark Pixel theme + applyFromSettings hook"
```

---

### Task 2: Lock theme-setting merge behavior with tests

**Files:**
- Modify: `tests/settings_spec.lua`

**Interfaces:**
- Consumes: `RadBagsSettings.merge` (existing; generic type-checked merge). No production change — this task pins the behavior the Mod Options combo relies on (a valid theme string survives a load/merge; a corrupt value falls back to `"default"`).

- [ ] **Step 1: Write the tests** — in `tests/settings_spec.lua`, inside the existing `describe("RadBagsSettings.merge", ...)` block, add after the "ignores unknown and wrong-typed keys" `it(...)` (after line 43):

```lua
    it("preserves a valid theme string", function()
        local m = RadBagsSettings.merge({ theme = "darkpixel" })
        assertEqual(m.theme, "darkpixel", "valid theme kept")
    end)

    it("falls back to default for a non-string theme", function()
        local m = RadBagsSettings.merge({ theme = 123 })
        assertEqual(m.theme, "default", "non-string theme falls back")
    end)
```

- [ ] **Step 2: Run the tests to verify they pass** (behavior already correct — this pins it)

Run:
```bash
cd "/c/Users/cwand/Zomboid/mods/RadBags/tests" && lua run.lua
```
Expected: PASS — both new cases pass (`merge` already keeps a same-typed value and drops a wrong-typed one), final line `N tests, 0 failures`.

- [ ] **Step 3: Commit**

```bash
git add "RadBags/tests/settings_spec.lua"
git commit -m "test(radbags): pin theme-setting merge fallback behavior"
```

---

### Task 3: Procedural forged frame in the tile renderer

**Files:**
- Modify: `42/media/lua/client/RadBags/RadBagsTile.lua`

**Interfaces:**
- Consumes: the active theme's optional `innerPanel`, `frameBevel`, `frameHighlight`, `frameShadow`, `cornerPips` (from Task 1).
- Produces: no new symbols. Rendering-only change; verified manually in-game (this codebase unit-tests only pure geometry/settings, never draw code — `RadBagsTile`/`RadBagsWindowChrome` have no offline tests).

- [ ] **Step 1: Replace the background + border block.** In `RadBagsTile.draw`, replace the current block (lines 59–63):

```lua
    -- background + border
    local bg = isHover and theme.tileHover or theme.tileBg
    pane:drawRect(cell.x, cell.y, cell.w, cell.h, bg.a, bg.r, bg.g, bg.b)
    local bd = theme.tileBorder
    pane:drawRectBorder(cell.x, cell.y, cell.w, cell.h, bd.a, bd.r, bd.g, bd.b)
```

with:

```lua
    -- background
    local bg = isHover and theme.tileHover or theme.tileBg
    pane:drawRect(cell.x, cell.y, cell.w, cell.h, bg.a, bg.r, bg.g, bg.b)

    -- recessed inner panel (optional; skipped on hover so the hover glow reads as one fill)
    if theme.innerPanel and not isHover then
        local ip = theme.innerPanel
        local pi = 2
        pane:drawRect(cell.x + pi, cell.y + pi, cell.w - pi * 2, cell.h - pi * 2,
            ip.a, ip.r, ip.g, ip.b)
    end

    -- border: 2-tone forged bevel when the theme asks for it, else the flat 1px border
    local bd = theme.tileBorder
    if theme.frameBevel and theme.frameHighlight and theme.frameShadow then
        local hi, sh = theme.frameHighlight, theme.frameShadow
        pane:drawRect(cell.x, cell.y, cell.w, 2, hi.a, hi.r, hi.g, hi.b)              -- top
        pane:drawRect(cell.x, cell.y, 2, cell.h, hi.a, hi.r, hi.g, hi.b)              -- left
        pane:drawRect(cell.x, cell.y + cell.h - 2, cell.w, 2, sh.a, sh.r, sh.g, sh.b) -- bottom
        pane:drawRect(cell.x + cell.w - 2, cell.y, 2, cell.h, sh.a, sh.r, sh.g, sh.b) -- right
        -- thin gold keyline just inside the bevel
        pane:drawRectBorder(cell.x + 1, cell.y + 1, cell.w - 2, cell.h - 2, bd.a, bd.r, bd.g, bd.b)
    else
        pane:drawRectBorder(cell.x, cell.y, cell.w, cell.h, bd.a, bd.r, bd.g, bd.b)
    end
```

- [ ] **Step 2: Add corner pips at the end of `draw`.** Append this block at the very end of `RadBagsTile.draw`, immediately BEFORE the closing `end` of the function (after the weight block, currently line 119):

```lua

    -- riveted corner accents (optional). Drawn last so they sit atop the frame; the
    -- 3px corners clear the condition bar / badge (both inset by 5px).
    if theme.cornerPips then
        local p = theme.cornerPips
        local c = p.color or theme.tileBorder
        local ps = p.size or 3
        pane:drawRect(cell.x + 1, cell.y + 1, ps, ps, c.a, c.r, c.g, c.b)
        pane:drawRect(cell.x + cell.w - ps - 1, cell.y + 1, ps, ps, c.a, c.r, c.g, c.b)
        pane:drawRect(cell.x + 1, cell.y + cell.h - ps - 1, ps, ps, c.a, c.r, c.g, c.b)
        pane:drawRect(cell.x + cell.w - ps - 1, cell.y + cell.h - ps - 1, ps, ps, c.a, c.r, c.g, c.b)
    end
```

- [ ] **Step 3: Sanity-check nothing else references the removed local.** Confirm `bd` is still declared once (it now lives above the `if theme.frameBevel` branch and is used in both branches). Grep:

Run:
```bash
cd "/c/Users/cwand/Zomboid/mods/RadBags" && grep -n "local bd" "42/media/lua/client/RadBags/RadBagsTile.lua"
```
Expected: exactly ONE match (the new `local bd = theme.tileBorder` line). If two, delete the stray one.

- [ ] **Step 4: Manual in-game verification** (rendering has no offline test):
  1. Ensure the `RadBags` folder is in `ProjectZomboid/mods/` (symlink is fine), launch PZ, enable RadBags.
  2. With theme still `"default"`: open a bag — tiles look **identical to before** (flat rect + 1px border, no inner panel, no pips).
  3. Set theme to Dark Pixel (Task 5 wires the menu; until then, temporarily test by editing `RadBags_settings.txt` `theme` to `"darkpixel"` or calling `RadBagsTheme.setActive("darkpixel")` in the in-game Lua console, then reopen the bag): tiles show a dark charcoal fill, gold beveled frame, recessed inner panel, and gold corner pips; hover shows the warm gold glow.

- [ ] **Step 5: Commit**

```bash
git add "RadBags/42/media/lua/client/RadBags/RadBagsTile.lua"
git commit -m "feat(radbags): procedural forged-frame tile rendering for themed frames"
```

---

### Task 4: Theme-drive the window tab strip

**Files:**
- Modify: `42/media/lua/client/RadBags/RadBagsWindowChrome.lua`

**Interfaces:**
- Consumes: the active theme's optional `tabActiveBg`, `tabInactiveBg`, `tabBorder`, `tabText` (from Task 1).
- Produces: no new symbols. Rendering-only; manual verification.

- [ ] **Step 1: Replace the hardcoded tab draw.** In `ISInventoryPage:prerender`, replace these three lines (currently 93–95):

```lua
                local a = active and 0.9 or 0.4
                self:drawRect(x, 2, tab._w, TAB_H, a, 0.2, 0.2, 0.25)
                self:drawText(tab.label, x + 6, 5, 0.9, 0.9, 0.9, 1.0, UIFont.Small)
```

with:

```lua
                -- Theme-driven tab colors; fall back to the original constants when the
                -- active theme sets none (so the "default" theme is unchanged). No theme
                -- sets only one of active/inactive, so `active and X or Y` is safe here.
                local theme = RadBagsTheme.active()
                local tbg = active and theme.tabActiveBg or theme.tabInactiveBg
                if tbg then
                    self:drawRect(x, 2, tab._w, TAB_H, tbg.a, tbg.r, tbg.g, tbg.b)
                else
                    local a = active and 0.9 or 0.4
                    self:drawRect(x, 2, tab._w, TAB_H, a, 0.2, 0.2, 0.25)
                end
                if theme.tabBorder then
                    local tb = theme.tabBorder
                    self:drawRectBorder(x, 2, tab._w, TAB_H, tb.a, tb.r, tb.g, tb.b)
                end
                local tt = theme.tabText
                if tt then
                    self:drawText(tab.label, x + 6, 5, tt.r, tt.g, tt.b, tt.a, UIFont.Small)
                else
                    self:drawText(tab.label, x + 6, 5, 0.9, 0.9, 0.9, 1.0, UIFont.Small)
                end
```

- [ ] **Step 2: Manual in-game verification:**
  1. With theme `"default"`: the tab strip looks **identical to before** (grey `0.2,0.2,0.25`, active alpha 0.9 / inactive 0.4, light-grey labels, no border).
  2. With theme `"darkpixel"`: tabs are near-black with a gold border, the active tab warmer than inactive, parchment labels.

- [ ] **Step 3: Commit**

```bash
git add "RadBags/42/media/lua/client/RadBags/RadBagsWindowChrome.lua"
git commit -m "feat(radbags): theme-drive the window tab strip colors"
```

---

### Task 5: Theme picker in Mod Options + apply wiring

**Files:**
- Modify: `42/media/lua/client/RadBags/zz_RadBagsModOptions.lua`

**Interfaces:**
- Consumes: `PZAPI.ModOptions` combo API (`opt:addComboBox(id, name)`, `combo:addItem(name, selectedBool)`, `combo:getValue()` → 1-based index), `RadBagsSettings.get/save`, `RadBagsTheme.setActive`, `RadBagsTheme.applyFromSettings` (Task 1).
- Produces: no new symbols. Adds the `Theme` combo to the RadBags Mod Options page and makes the saved theme live at game load and on Apply.

- [ ] **Step 1: Add the index↔id map.** In `zz_RadBagsModOptions.lua`, after the `local MOD_ID = "RadBags"` line (line 13), add:

```lua

-- Combo index <-> theme id. Order MUST match the addItem order in build().
local THEME_IDS    = { "default", "darkpixel" }
local THEME_LABELS = { "Default", "Dark Pixel" }
```

- [ ] **Step 2: Add the combo to `build()`.** In `RadBagsModOptions.build()`, after the `RadBagsModOptions.showWeightAmmo = opt:addTickBox(...)` line (line 27) and before the `opt.apply = ...` line, add:

```lua
    RadBagsModOptions.theme = opt:addComboBox("theme", "Theme")
    for i = 1, #THEME_IDS do
        RadBagsModOptions.theme:addItem(THEME_LABELS[i], s.theme == THEME_IDS[i])
    end
```

- [ ] **Step 3: Map the combo back on Apply.** In `RadBagsModOptions.applyToSettings()`, after the `s.showWeightAmmo = ...` line (line 43) and before `RadBagsSettings.save()`, add:

```lua
    local ti = RadBagsModOptions.theme and RadBagsModOptions.theme:getValue() or 1
    s.theme = THEME_IDS[ti] or "default"
```

- [ ] **Step 4: Activate the theme on Apply.** In the same function, immediately AFTER `RadBagsSettings.save()` (line 44), add:

```lua
    RadBagsTheme.setActive(s.theme)
```

- [ ] **Step 5: Apply the saved theme at game load.** At the very END of the file, replace the final line:

```lua
RadBagsModOptions.build()
```

with:

```lua
RadBagsModOptions.build()
-- Make the saved theme live at game start, before the options screen is ever opened.
RadBagsTheme.applyFromSettings()
```

- [ ] **Step 6: Manual in-game verification:**
  1. Launch PZ, enable RadBags. Open **Options → Mod Options → RadBags**: a **Theme** dropdown appears under the detail tickboxes, showing the current theme (Default on a fresh install).
  2. Set Theme = **Dark Pixel**, click **Apply/OK**. Open a bag: the dark forged look (Task 3) and themed tabs (Task 4) are active immediately, no restart.
  3. Set Theme = **Default**, Apply: grid + tabs revert to the original look.
  4. Set Dark Pixel, Apply, fully **restart** PZ: on first bag open the theme is already Dark Pixel (persisted + applied at load).

- [ ] **Step 7: Regression — offline tests still green** (this task touches no pure unit, but confirm nothing broke):

Run:
```bash
cd "/c/Users/cwand/Zomboid/mods/RadBags/tests" && lua run.lua
```
Expected: PASS — final line `N tests, 0 failures`.

- [ ] **Step 8: Commit**

```bash
git add "RadBags/42/media/lua/client/RadBags/zz_RadBagsModOptions.lua"
git commit -m "feat(radbags): Theme picker in Mod Options + apply saved theme at load"
```

---

### Task 6: Documentation

**Files:**
- Modify: `README.md`

**Interfaces:** none — docs only.

- [ ] **Step 1: Update the Theming section.** In `README.md`, replace the paragraph (lines 60–63):

```markdown
All colors, fonts, spacing, and the icon size come from `RadBagsTheme`, which ships one
`"default"` theme and exposes a registry (`RadBagsTheme.register(id, tbl)` /
`RadBagsTheme.setActive(id)`). Additional themes (e.g. a retro look) can be added later by
registering a new theme table — no changes to the tile/grid/window code required.
```

with:

```markdown
All colors, fonts, spacing, and the icon size come from `RadBagsTheme`, which exposes a
registry (`RadBagsTheme.register(id, tbl)` / `RadBagsTheme.setActive(id)`) and ships two
themes:

- **Default** — the original neutral dark grid.
- **Dark Pixel** — a dark-fantasy ARPG look (Diablo / Grim Dawn inspired): charcoal panels,
  forged-metal gold frames with corner rivets, recessed inner slots, warm parchment text,
  and a themed tab strip. Drawn procedurally (no image assets).

Pick a theme in **Options → Mod Options → RadBags → Theme**; the choice persists and is
applied at game start (`RadBagsTheme.applyFromSettings`). A theme table may set optional
fields — `innerPanel`, `frameBevel`/`frameHighlight`/`frameShadow`, `cornerPips`, and the
`tab*` colors — that the tile and tab renderers act on only when present, so themes that
omit them fall back to the flat default rendering. Adding another theme is one
`RadBagsTheme.register` call plus an entry in the Mod Options `THEME_IDS`/`THEME_LABELS`
lists.
```

- [ ] **Step 2: Update the Known limitations bullet.** Replace the line (line 70):

```markdown
- One built-in theme (the theming registry is in place for future themes).
```

with:

```markdown
- Two built-in themes (Default, Dark Pixel); the registry supports adding more.
```

- [ ] **Step 3: Commit**

```bash
git add "RadBags/README.md"
git commit -m "docs(radbags): document the Dark Pixel theme and Options picker"
```

---

## Self-Review

**Spec coverage:**
- Schema extension (§1) → Task 1 (fields defined on the darkpixel table) + Tasks 3/4 (consumers).
- Dark Pixel palette (§2) → Task 1.
- Renderer changes (§3): tile → Task 3; tab strip → Task 4.
- Selection wiring / game Options menu (§4) → Task 5 (combo + apply + applyFromSettings), Task 1 (applyFromSettings + darkpixel registration).
- Testing (§5): settings theme merge → Task 2; theme registry/setActive/active fallback → Task 1; manual acceptance → Tasks 3/4/5 manual steps.
- Docs → Task 6.
- Non-goals (no assets, no custom fonts, no extra UI) respected throughout.

**Placeholder scan:** none — every code step shows complete code; manual-verification steps are explicit because draw code has no offline harness (consistent with the existing repo, which unit-tests only `RadBagsSettings`/`RadBagsGridLayout`).

**Type consistency:** color tables are `{r,g,b,a}` everywhere; `cornerPips = { color = {r,g,b,a}, size = int }` defined in Task 1 and consumed with `p.color`/`p.size` in Task 3; `frameBevel`/`frameHighlight`/`frameShadow` names match between Task 1 and Task 3; `tabActiveBg`/`tabInactiveBg`/`tabBorder`/`tabText` match between Task 1 and Task 4; `THEME_IDS`/`THEME_LABELS` and `combo:getValue()` (1-based index) consistent within Task 5; `RadBagsTheme.applyFromSettings` defined in Task 1 and called in Task 5.
