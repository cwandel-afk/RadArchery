# Compatible-Attachments Hover Tooltip Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a per-slot hover tooltip to the weapon modding window that lists the attachments compatible with that slot on the current gun, color-coded by mounted / owned / not-owned.

**Architecture:** A lazily-built, cached reverse map (`RadGunMod.GunAttachments`) derives each gun's compatible parts from the real `MountOn` of a transient instance of every part already enumerated in the effect registries. The modding window tracks the hovered slot (reusing its existing `slotBoxAtMouse()`), and a dedicated `RadGunModCompatTooltip` child element — added last so it renders on top — draws the color-coded list near the cursor.

**Tech Stack:** Project Zomboid Build 42 Lua (Lua 5.1 / Kahlua), ISUI (`ISPanel`), engine `WeaponPart` / `ItemContainer` API, `instanceItem` global.

## Global Constraints

- **No build step.** Iterate with `/reloadlua`; **a full game restart is required only to load new `IG_UI.json` strings** (translation files load at startup, not via `/reloadlua`). Verify by watching `%USERPROFILE%\Zomboid\console.txt`. This codebase has **no automated test framework** — each task's "test" is an in-game observation with exact steps and expected results.
- **All new client code** lives under `RadGunMod/42/media/lua/client/`; shared data under `media/lua/shared/`; translations under `media/lua/shared/Translate/EN/` as **B42 JSON** (`IG_UI.json`), never the legacy `*_EN.txt` format.
- **Derive compatibility from real `MountOn`** — do not hand-write a per-gun compatibility table. The enumeration source is the existing `RadGunMod.Suppressors` (Canon), `RadGunMod.Sights` (Scope), and a new `RadGunMod.Lights` (Light) registry.
- **Color scheme (exact):** mounted = green `(0.5, 1.0, 0.5)` with a `(mounted)` suffix; owned (in inventory incl. bags) = white `(1, 1, 1)`; not owned = gray `(0.55, 0.55, 0.55)`. Color alone distinguishes owned vs. not-owned (no extra text).
- **Read-only & non-intrusive:** the tooltip must not alter the existing drag-to-attach, `[X]`, or drag-out behavior, and must hide while dragging and when the cursor is off all slots.
- **Owned check uses `containsTypeRecurse`** (bag-aware), matching the window's `containsRecursive` convention.

## File Structure

| File | Responsibility |
|------|----------------|
| `42/media/lua/shared/RadGunModRegistry.lua` *(modify)* | Append `RadGunMod.Lights` (the Light-slot part registry). |
| `42/media/lua/client/ui/RadGunModCompat.lua` *(create)* | Lazily build + cache `RadGunMod.GunAttachments`; expose `RadGunMod.getGunAttachments(gunType)`. |
| `42/media/lua/client/ui/RadGunModCompatTooltip.lua` *(create)* | The floating tooltip element: draws the color-coded compatible-parts list for one slot, auto-sized and positioned at the cursor. |
| `42/media/lua/client/ui/RadGunModModWindow.lua` *(modify)* | Create the tooltip child (last) and toggle its slot each frame in `prerender`. |
| `42/media/lua/shared/Translate/EN/IG_UI.json` *(modify)* | Add the tooltip header and `(mounted)` strings. |

---

### Task 1: Compatibility data layer

**Files:**
- Modify: `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua` (append at end)
- Create: `RadGunMod/42/media/lua/client/ui/RadGunModCompat.lua`

**Interfaces:**
- Consumes: `RadGunMod.Suppressors`, `RadGunMod.Sights` (existing registries, keyed by part item type); the `instanceItem(typeString)` global; `WeaponPart:getPartType()`, `:getMountOn()` (returns `List<string>` of `Base.<Gun>`), `:getName()`.
- Produces: `RadGunMod.Lights` — table keyed by Light-slot part type. `RadGunMod.GunAttachments` — `{ [gunType] = { [slot] = { { type=string, name=string }, ... } } }` (nil until built). `RadGunMod.getGunAttachments(gunType)` → that gun's `{ slot = {entries} }` table (empty table if none), building the cache on first call.

This task delivers the data the tooltip needs, verifiable from the Lua console with no UI.

- [ ] **Step 1: Add the `RadGunMod.Lights` registry**

Append to `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua`:

```lua

-- Light-slot weapon-part item types (the X300 is the only one today). Unlike
-- Suppressors/Sights this has no effect values; it exists so the compatible-parts
-- tooltip (RadGunModCompat.lua) can enumerate Light parts the same way it does the
-- others. Add new weapon lights here.
RadGunMod.Lights = {
    SureFireX300 = true,
}
```

- [ ] **Step 2: Create the compatibility builder**

Create `RadGunMod/42/media/lua/client/ui/RadGunModCompat.lua`:

```lua
-- Lazily builds and caches the per-gun, per-slot list of compatible attachments
-- for the modding window's hover tooltip. Derived from each part's real MountOn
-- (read off a transient instance), so adding a part to its effect registry
-- (Suppressors / Sights / Lights) makes it appear here automatically -- no
-- hand-maintained compatibility table.

RadGunMod = RadGunMod or {}

-- gunType -> slot -> { { type = "RuggedOctane9", name = "Rugged Octane 9" }, ... }
RadGunMod.GunAttachments = nil  -- built on first use

local function addPart(map, gunType, slot, entry)
    map[gunType] = map[gunType] or {}
    map[gunType][slot] = map[gunType][slot] or {}
    table.insert(map[gunType][slot], entry)
end

local function build()
    local map = {}
    -- Every mod weapon-part type that occupies a window slot is enumerated by one
    -- of these registries: Suppressors -> Canon, Sights -> Scope, Lights -> Light.
    local sources = { RadGunMod.Suppressors, RadGunMod.Sights, RadGunMod.Lights }
    for _, registry in ipairs(sources) do
        -- Guard: ipairs would silently stop at a nil registry; skip a missing one
        -- instead so a load-order change degrades gracefully rather than no-op.
        if registry then
        for partType, _ in pairs(registry) do
            local inst = instanceItem("Base." .. partType)
            if inst and instanceof(inst, "WeaponPart") then
                local slot = inst:getPartType()
                local mountOn = inst:getMountOn()
                local name = inst:getName() or partType  -- fallback so sort never sees nil
                if slot and mountOn then
                    for i = 0, mountOn:size() - 1 do
                        local gunType = tostring(mountOn:get(i)):gsub("^Base%.", "")
                        addPart(map, gunType, slot, { type = partType, name = name })
                    end
                end
            end
        end
        end
    end
    -- Stable display order: sort each list by display name.
    for _, slots in pairs(map) do
        for _, list in pairs(slots) do
            table.sort(list, function(a, b) return a.name < b.name end)
        end
    end
    return map
end

-- Returns slot -> { {type,name}, ... } for a gun, building the cache on first call.
function RadGunMod.getGunAttachments(gunType)
    if not RadGunMod.GunAttachments then
        RadGunMod.GunAttachments = build()
    end
    return RadGunMod.GunAttachments[gunType] or {}
end
```

- [ ] **Step 3: `/reloadlua` and verify no parse errors**

Run: in-game console → `/reloadlua`.
Expected: no error for `RadGunModRegistry.lua` or `RadGunModCompat.lua` in `console.txt`.

- [ ] **Step 4: Verify the derived compatibility lists**

Run in the in-game Lua console:
```lua
local b = RadGunMod.getGunAttachments("BerettaM9")
print("Beretta Canon", #(b.Canon or {}), "Scope", #(b.Scope or {}), "Light", #(b.Light or {}))
-- expect: Beretta Canon 8 Scope 6 Light 1
local s = RadGunMod.getGunAttachments("FNSCARH")
print("SCAR Canon", #(s.Canon or {}), "Scope", #(s.Scope or {}))
-- expect: SCAR Canon 6 Scope 7
print("first Beretta optic:", b.Scope[1].name)   -- a display name string, e.g. "Aimpoint ACRO P-2"
```
Expected: the counts in the comments (Beretta: 8 muzzle / 6 optic / 1 light; SCAR-H: 6 muzzle / 7 optic) and a real display-name string for the optic — confirming `MountOn` filtering, slot bucketing, and names all work.

- [ ] **Step 5: Commit**

```bash
git add RadGunMod/42/media/lua/shared/RadGunModRegistry.lua RadGunMod/42/media/lua/client/ui/RadGunModCompat.lua
git commit -m "Add compatible-attachments data layer derived from MountOn"
```

---

### Task 2: Slot hover tooltip

**Files:**
- Create: `RadGunMod/42/media/lua/client/ui/RadGunModCompatTooltip.lua`
- Modify: `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua` (`new`, `createChildren`, `prerender`)
- Modify: `RadGunMod/42/media/lua/shared/Translate/EN/IG_UI.json`

**Interfaces:**
- Consumes: `RadGunMod.getGunAttachments(gunType)` (Task 1); window fields `self.weapon`, `self.player`, `self:slotLabel(slot)`, `self:slotBoxAtMouse()` (existing); `weapon:getWeaponPart(slot)`, `part:getType()`, `getInventory():containsTypeRecurse(type)`; `getTextManager():MeasureStringX(font, str)`, `getCore():getScreenWidth/Height()`.
- Produces: `RadGunModCompatTooltip` (global, derives `ISPanel`) with `:new(window)` and `:setSlot(slot|nil)`. Window field `self.compatTooltip`.

Delivers the visible feature: hovering a slot shows the color-coded compatible-parts list; hidden while dragging and off-slot.

- [ ] **Step 1: Add the tooltip strings to IG_UI.json**

In `RadGunMod/42/media/lua/shared/Translate/EN/IG_UI.json`, add a comma after the last entry and two new keys. Replace:
```
    "IGUI_RadGunMod_Incompatible": "That part doesn't fit this weapon."
}
```
with:
```
    "IGUI_RadGunMod_Incompatible": "That part doesn't fit this weapon.",
    "IGUI_RadGunMod_CompatHeader": "%1 attachments:",
    "IGUI_RadGunMod_Mounted": "(mounted)"
}
```

- [ ] **Step 2: Create the tooltip element**

Create `RadGunMod/42/media/lua/client/ui/RadGunModCompatTooltip.lua`:

```lua
require "ISUI/ISPanel"

-- Floating tooltip listing the parts compatible with one slot of the gun being
-- modified. Color-coded: green "(mounted)" = the part in the slot; white = a part
-- the player owns (in inventory incl. bags); gray = a compatible part not owned.
-- The modding window owns this element: it calls setSlot() each frame and the
-- element sizes/positions itself at the cursor. Added as the window's LAST child
-- so it renders on top of the slot rows.
RadGunModCompatTooltip = ISPanel:derive("RadGunModCompatTooltip")

local PAD = 8
local LINE_H = 18

function RadGunModCompatTooltip:new(window)
    local o = ISPanel.new(self, 0, 0, 10, 10)
    o.window = window
    o.slot = nil
    o.background = true
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.85 }
    o.borderColor = { r = 0.5, g = 0.5, b = 0.5, a = 1 }
    o:setVisible(false)
    return o
end

-- Show the tooltip for `slot` (a PartType string) at the cursor; nil hides it.
function RadGunModCompatTooltip:setSlot(slot)
    self.slot = slot
    self:setVisible(slot ~= nil)
end

function RadGunModCompatTooltip:entries()
    return RadGunMod.getGunAttachments(self.window.weapon:getType())[self.slot] or {}
end

function RadGunModCompatTooltip:prerender()
    if not self.slot then return end
    local tm = getTextManager()
    local header = getText("IGUI_RadGunMod_CompatHeader", self.window:slotLabel(self.slot))
    local maxw = tm:MeasureStringX(UIFont.Small, header)
    local mountedSuffix = " " .. getText("IGUI_RadGunMod_Mounted")
    local list = self:entries()
    for _, e in ipairs(list) do
        local w = tm:MeasureStringX(UIFont.Small, e.name .. mountedSuffix)
        if w > maxw then maxw = w end
    end
    self:setWidth(maxw + PAD * 2)
    self:setHeight(PAD * 2 + LINE_H * (1 + #list))
    -- Position near the cursor (offset so the cursor is never over the tooltip,
    -- keeping clicks/drags on the slot underneath), clamped on-screen.
    local mx, my = getMouseX(), getMouseY()
    local sx = mx + 16
    local sy = my + 8
    if sx + self.width > getCore():getScreenWidth() then sx = mx - self.width - 8 end
    if sy + self.height > getCore():getScreenHeight() then sy = getCore():getScreenHeight() - self.height end
    if sx < 0 then sx = 0 end
    if sy < 0 then sy = 0 end
    self:setX(sx - self.window:getAbsoluteX())
    self:setY(sy - self.window:getAbsoluteY())
    ISPanel.prerender(self)
end

function RadGunModCompatTooltip:render()
    if not self.slot then return end
    local slot = self.slot
    local list = self:entries()
    local mounted = self.window.weapon:getWeaponPart(slot)
    local mountedType = mounted and mounted:getType() or nil
    local inv = self.window.player:getInventory()
    local y = PAD
    self:drawText(getText("IGUI_RadGunMod_CompatHeader", self.window:slotLabel(slot)),
        PAD, y, 0.8, 0.8, 0.8, 1, UIFont.Small)
    y = y + LINE_H
    for _, e in ipairs(list) do
        local label = e.name
        local r, g, b = 0.55, 0.55, 0.55                 -- not owned (gray)
        if e.type == mountedType then
            r, g, b = 0.5, 1.0, 0.5                       -- mounted (green)
            label = e.name .. " " .. getText("IGUI_RadGunMod_Mounted")
        elseif inv:containsTypeRecurse(e.type) then
            r, g, b = 1, 1, 1                             -- owned (white)
        end
        self:drawText(label, PAD, y, r, g, b, 1, UIFont.Small)
        y = y + LINE_H
    end
end
```

- [ ] **Step 3: Initialize the tooltip field in the window constructor**

In `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua`, replace:
```lua
    o.lastDragItems = nil   -- drag-drop state (Task 4): items captured while a drag is active
    o.dragActive = false
    return o
end
```
with:
```lua
    o.lastDragItems = nil   -- drag-drop state (Task 4): items captured while a drag is active
    o.dragActive = false
    o.compatTooltip = nil   -- compatible-parts hover tooltip (created in createChildren)
    return o
end
```

- [ ] **Step 4: Create the tooltip child last in `createChildren`**

In the same file, replace:
```lua
        y = y + 46
    end
    self:refreshSlots()
end
```
with:
```lua
        y = y + 46
    end
    self:refreshSlots()
    -- Added LAST so it renders on top of the slot rows.
    self.compatTooltip = RadGunModCompatTooltip:new(self)
    self.compatTooltip:initialise()
    self.compatTooltip:instantiate()
    self:addChild(self.compatTooltip)
end
```

- [ ] **Step 5: Toggle the tooltip's slot each frame in `prerender`**

In the same file, replace:
```lua
    if self.statusTimer > 0 then
        self.statusTimer = self.statusTimer - 1
        if self.statusTimer <= 0 then self.statusText = nil end
    end
end
```
with:
```lua
    -- Hover tooltip: when idle (not dragging), show the compatible-parts tooltip
    -- for the slot under the cursor; hide it while dragging or off any slot.
    if dragging and #dragging > 0 then
        self.compatTooltip:setSlot(nil)
    else
        local hoverBox = self:slotBoxAtMouse()
        self.compatTooltip:setSlot(hoverBox and hoverBox.slot or nil)
    end
    if self.statusTimer > 0 then
        self.statusTimer = self.statusTimer - 1
        if self.statusTimer <= 0 then self.statusText = nil end
    end
end
```

(`dragging` is the local already computed earlier in `prerender` for drag detection — reuse it.)

- [ ] **Step 6: `/reloadlua` and verify no parse errors**

Run: in-game console → `/reloadlua`.
Expected: no error for `RadGunModCompatTooltip.lua` or `RadGunModModWindow.lua` in `console.txt`. (The new IG_UI strings won't display until a full restart, but the tooltip and colors work after reloadlua — the header/`(mounted)` text will read as raw keys until then.)

- [ ] **Step 7: Full restart, then verify the tooltip behavior**

Run: quit PZ to desktop, relaunch, load save, open the modding window on a Beretta M9.
Expected:
- Hovering the **Optic** row shows a tooltip headed "Optic attachments:" listing the 6 pistol optics; hovering **Muzzle** lists the 8 pistol suppressors; on a **SCAR-H**, Muzzle lists the rifle cans (not pistol cans).
- A part you carry shows **white**, a part you don't shows **gray**. Attach one (drag it in): reopen/hover that slot — the attached part now shows **green** with "(mounted)".
- The tooltip shows on both empty and filled slots, disappears while you drag a part, and disappears when the cursor leaves the slot.
- Hovering a slot with the window near the screen edge keeps the tooltip fully on-screen.
- No Lua errors in `console.txt`.

- [ ] **Step 8: Commit**

```bash
git add RadGunMod/42/media/lua/client/ui/RadGunModCompatTooltip.lua RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua RadGunMod/42/media/lua/shared/Translate/EN/IG_UI.json
git commit -m "Show per-slot compatible-attachments hover tooltip"
```

---

## Plan-level verification (after both tasks)

In one session (full restart for strings), watching `console.txt`:
1. Each window slot's hover tooltip lists exactly the parts whose `MountOn` includes that gun (pistols show pistol cans/optics; the SCAR-H shows rifle cans/optics; the revolver shows optics + light, no muzzle).
2. Mounted = green "(mounted)", owned = white, not-owned = gray; states update after attaching/removing.
3. Tooltip shows on filled and empty slots; hides while dragging and off-slot; stays on-screen at window edges.
4. Drag-to-attach, `[X]`, and drag-out still work unchanged (the tooltip never intercepts a click — it's offset from the cursor).
5. No Lua errors.

## Rollback

Additive: delete `RadGunModCompat.lua` and `RadGunModCompatTooltip.lua`, remove the `RadGunMod.Lights` block, the three `compatTooltip` lines in the window (`new`/`createChildren`/`prerender`), and the two IG_UI keys. No existing interaction is modified.
