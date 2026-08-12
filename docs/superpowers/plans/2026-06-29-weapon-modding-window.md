# Weapon Modding Window Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a right-click-launched UI window that lets the player attach and remove weapon attachments by drag-and-drop, as a thin visual front-end over Project Zomboid's existing weapon-part system.

**Architecture:** A single `ISCollapsableWindow` subclass (`RadGunModModWindow`) shows the gun's icon, name, and one slot row (`RadGunModSlotBox`) per attachment slot the gun supports. Parts are dragged from the normal inventory; the window detects the drop by polling PZ's drag globals (`ISMouseDrag.dragging`) each frame, validates it, and queues the **same** engine timed-actions the native right-click menu uses (`ISUpgradeWeapon` to attach, `ISRemoveWeaponUpgrade` to detach). No attach logic is reimplemented, so every existing handler (suppressor sound, sight hit-chance, light toggle, dynamic mag, model refresh) keeps working untouched.

**Tech Stack:** Project Zomboid Build 42 Lua (Lua 5.1 / Kahlua), ISUI framework (`ISCollapsableWindow`, `ISPanel`, `ISButton`), engine `HandWeapon` / `WeaponPart` API.

## Global Constraints

- **No build step.** Iterate with `/reloadlua` in the in-game console; verify by watching `%USERPROFILE%\Zomboid\console.txt` for Lua parse/runtime errors. This codebase has **no automated test framework** — every task's "test" is an in-game observation with the exact actions and expected result spelled out.
- **All new client code lives under** `RadGunMod/42/media/lua/client/`. Shared data lives under `media/lua/shared/`. Translations under `media/lua/shared/Translate/EN/`.
- **Never reference, read, or copy from the GaelGunStore mod.** Use only vanilla/engine values and this mod's own scripts.
- **Reuse the native engine attach/detach path** (`ISUpgradeWeapon`, `ISRemoveWeaponUpgrade`, `part:canAttach`, `weapon:getWeaponPart`). Do not call `attachWeaponPart`/`detachWeaponPart` directly — the timed actions handle the screwdriver gate, MP sync, inventory move, and model refresh for free.
- **Translation files use the format** `Table_EN = { key = "value" }` — newline-separated, **no commas**, UTF-8, matching the existing `ItemName_EN.txt`.
- **Slot set is data-driven** from `RadGunMod.GunSlots` (defined in Task 1). The `Clip` slot is deliberately excluded from every gun: the SCAR-H/G36C magazine part is engine-managed (`CanDetach = RadGunMod.never`) and must never be a user-facing slot.

## File Structure

| File | Responsibility |
|------|----------------|
| `42/media/lua/shared/RadGunModRegistry.lua` *(modify)* | Add `RadGunMod.GunSlots` (gun type → ordered slot list) and `RadGunMod.SlotLabels` (slot → IGUI key). |
| `42/media/lua/shared/Translate/EN/IGUI_EN.txt` *(create)* | All window UI strings: menu entry, title, slot labels, refusal messages. |
| `42/media/lua/client/RadGunModModMenu.lua` *(create)* | `OnFillInventoryObjectContextMenu` hook that adds "Modify Weapon" for supported guns and opens the window. |
| `42/media/lua/client/ui/RadGunModModWindow.lua` *(create)* | The window: icon/name display, slot-row layout, drag-drop detection, attach/detach orchestration, status line, lifecycle. |
| `42/media/lua/client/ui/RadGunModSlotBox.lua` *(create)* | One slot row: label, mounted-part icon/name, `[X]` remove button, drag-out gesture. |

---

### Task 1: Slot data + UI translations

**Files:**
- Modify: `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua` (append at end)
- Create: `RadGunMod/42/media/lua/shared/Translate/EN/IGUI_EN.txt`

**Interfaces:**
- Produces: `RadGunMod.GunSlots` — table `{ [gunType:string] = { slot:string, ... } }`. Slot strings are PZ `PartType` values (`"Canon"`, `"Scope"`, `"Light"`).
- Produces: `RadGunMod.SlotLabels` — table `{ [slot:string] = iguiKey:string }`.
- Produces: IGUI translation keys consumed by Tasks 2–5 (listed in the file below).

The slot lists below were derived from the actual `PartType`/`MountOn` of every attachment script (suppressors → `Canon`, optics → `Scope`, SureFire X300 → `Light`). The revolver has optics + light but no suppressor, so no `Canon`.

- [ ] **Step 1: Append the slot-data tables to the registry**

Append to `RadGunMod/42/media/lua/shared/RadGunModRegistry.lua`:

```lua

-- Per-gun attachment slots shown in the Weapon Modding window, in display order.
-- A slot is listed only when the gun has at least one PLAYER-attachable part for it.
-- "Clip" is intentionally omitted everywhere: the SCAR-H/G36C magazine part is engine-
-- managed (CanDetach = RadGunMod.never, driven by RadGunModDynamicMag.lua) and must never
-- appear as a user-facing slot. Slot strings are PZ PartType values.
RadGunMod.GunSlots = {
    BerettaM9 = { "Canon", "Scope", "Light" }, -- 9mm pistol: suppressors + micro red dots + X300
    Glock19   = { "Canon", "Scope", "Light" },
    SW327TRR8 = { "Scope", "Light" },          -- revolver: optics + X300, no suppressor mounts
    FNSCARH   = { "Canon", "Scope", "Light" }, -- rifle: rifle cans + long-gun optics + X300
    HKG36C    = { "Canon", "Scope", "Light" },
}

-- Slot PartType -> IGUI translation key for its display label. Covers every PZ part slot
-- the mod might use, so adding a slot to a gun above needs no change here.
RadGunMod.SlotLabels = {
    Canon     = "IGUI_RadGunMod_Slot_Muzzle",
    Scope     = "IGUI_RadGunMod_Slot_Optic",
    Light     = "IGUI_RadGunMod_Slot_Light",
    Clip      = "IGUI_RadGunMod_Slot_Magazine",
    RecoilPad = "IGUI_RadGunMod_Slot_RecoilPad",
    Sling     = "IGUI_RadGunMod_Slot_Sling",
    Stock     = "IGUI_RadGunMod_Slot_Stock",
}
```

- [ ] **Step 2: Create the IGUI translation file**

Create `RadGunMod/42/media/lua/shared/Translate/EN/IGUI_EN.txt` (UTF-8, no commas — match `ItemName_EN.txt` style):

```
IGUI_EN = {
    IGUI_RadGunMod_ModifyWeapon = "Modify Weapon"
    IGUI_RadGunMod_WindowTitle = "Modify: %1"
    IGUI_RadGunMod_Slot_Muzzle = "Muzzle"
    IGUI_RadGunMod_Slot_Optic = "Optic"
    IGUI_RadGunMod_Slot_Light = "Light"
    IGUI_RadGunMod_Slot_Magazine = "Magazine"
    IGUI_RadGunMod_Slot_RecoilPad = "Recoil Pad"
    IGUI_RadGunMod_Slot_Sling = "Sling"
    IGUI_RadGunMod_Slot_Stock = "Stock"
    IGUI_RadGunMod_Empty = "(empty)"
    IGUI_RadGunMod_NotAPart = "That isn't a weapon attachment."
    IGUI_RadGunMod_WrongSlot = "That part doesn't go in the %1 slot."
    IGUI_RadGunMod_SlotOccupied = "That slot is already occupied."
    IGUI_RadGunMod_NeedScrewdriver = "A screwdriver is required."
    IGUI_RadGunMod_Incompatible = "That part doesn't fit this weapon."
}
```

- [ ] **Step 3: Load the game (or `/reloadlua`) and verify it parses**

Run: launch PZ with the mod enabled, load a save, open the console (`` ` ``), type `/reloadlua`.
Expected: `console.txt` shows no parse error mentioning `RadGunModRegistry.lua` or `IGUI_EN.txt`.

- [ ] **Step 4: Verify the data and translations resolve**

Run in the in-game Lua console (the debug `Lua` command box, or via a test print):
```lua
print(RadGunMod.GunSlots.BerettaM9[1])          -- expect: Canon
print(#RadGunMod.GunSlots.SW327TRR8)            -- expect: 2
print(getText("IGUI_RadGunMod_ModifyWeapon"))  -- expect: Modify Weapon
print(getText("IGUI_RadGunMod_WindowTitle", "Beretta M9")) -- expect: Modify: Beretta M9
```
Expected: each prints the value shown in the comment, with no `nil`.

- [ ] **Step 5: Commit**

```bash
git add RadGunMod/42/media/lua/shared/RadGunModRegistry.lua RadGunMod/42/media/lua/shared/Translate/EN/IGUI_EN.txt
git commit -m "Add weapon modding window slot data and UI translations"
```

---

### Task 2: Context-menu entry + window shell

**Files:**
- Create: `RadGunMod/42/media/lua/client/RadGunModModMenu.lua`
- Create: `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua`

**Interfaces:**
- Consumes: `RadGunMod.GunSlots` (Task 1); `getText` keys `IGUI_RadGunMod_ModifyWeapon`, `IGUI_RadGunMod_WindowTitle`.
- Produces: `RadGunModModWindow` (global, derives `ISCollapsableWindow`) with static `RadGunModModWindow.open(playerObj, weapon)` and `RadGunModModWindow.instance`. Tasks 3–5 add methods to this class.
- Produces: window fields used by later tasks — `self.player` (IsoPlayer), `self.weapon` (HandWeapon InventoryItem), `self.slotBoxes` (list, created in Task 3), `self.iconY` (number).

This task delivers a window that opens for the correct guns, shows title + gun icon + gun name + a working close button, is single-instance, and auto-closes if the gun leaves the inventory. No slots yet.

- [ ] **Step 1: Create the window shell**

Create `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua`:

```lua
require "ISUI/ISCollapsableWindow"

RadGunModModWindow = ISCollapsableWindow:derive("RadGunModModWindow")
RadGunModModWindow.instance = nil

local ICON_SIZE = 96

function RadGunModModWindow:new(x, y, width, height, playerObj, weapon)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.player = playerObj
    o.weapon = weapon
    o.slotBoxes = {}
    o.statusText = nil
    o.statusTimer = 0
    o.title = getText("IGUI_RadGunMod_WindowTitle", weapon:getName())
    o.resizable = false
    o.iconY = 0
    o.lastDragItems = nil   -- drag-drop state (used by Task 4); explicit init for clarity
    o.dragActive = false
    return o
end

function RadGunModModWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.iconY = self:titleBarHeight() + 12
end

function RadGunModModWindow:render()
    ISCollapsableWindow.render(self)
    -- Gun display seam: V1 draws the inventory icon here. To upgrade to a 3D model
    -- later, replace this icon block with an ISUI3DScene child added in createChildren
    -- at (iconY, ICON_SIZE) -- nothing else in the window depends on how the gun is drawn.
    local tex = self.weapon:getTex()
    if tex then
        self:drawTextureScaled(tex, self.width / 2 - ICON_SIZE / 2, self.iconY, ICON_SIZE, ICON_SIZE, 1, 1, 1, 1)
    end
    self:drawTextCentre(self.weapon:getName(), self.width / 2, self.iconY + ICON_SIZE + 4, 1, 1, 1, 1, UIFont.Medium)
    if self.statusText then
        self:drawTextCentre(self.statusText, self.width / 2, self.height - 22, 1, 0.5, 0.5, 1, UIFont.Small)
    end
end

function RadGunModModWindow:prerender()
    ISCollapsableWindow.prerender(self)
    -- Close if the gun is no longer in the player's inventory (dropped/destroyed).
    if not self.player:getInventory():containsRecursive(self.weapon) then
        self:close()
        return
    end
    if self.statusTimer > 0 then
        self.statusTimer = self.statusTimer - 1
        if self.statusTimer <= 0 then self.statusText = nil end
    end
end

function RadGunModModWindow:setStatus(text)
    self.statusText = text
    self.statusTimer = text and 240 or 0
end

function RadGunModModWindow:slotLabel(slot)
    local key = RadGunMod.SlotLabels[slot]
    return key and getText(key) or slot
end

function RadGunModModWindow:close()
    RadGunModModWindow.instance = nil
    ISCollapsableWindow.close(self)
end

function RadGunModModWindow.open(playerObj, weapon)
    if RadGunModModWindow.instance then
        RadGunModModWindow.instance:close()
    end
    local w, h = 480, 420
    local x = getCore():getScreenWidth() / 2 - w / 2
    local y = getCore():getScreenHeight() / 2 - h / 2
    local win = RadGunModModWindow:new(x, y, w, h, playerObj, weapon)
    win:initialise()
    win:addToUIManager()
    RadGunModModWindow.instance = win
    return win
end
```

- [ ] **Step 2: Create the context-menu hook**

Create `RadGunMod/42/media/lua/client/RadGunModModMenu.lua`:

```lua
-- Adds a "Modify Weapon" entry to a gun's inventory right-click menu, opening the
-- weapon modding window pre-loaded with that gun. Only guns that have at least one
-- supported attachment slot (RadGunMod.GunSlots) get the entry.

RadGunMod = RadGunMod or {}

local function onModifyWeapon(weapon, playerNum)
    local playerObj = getSpecificPlayer(playerNum)
    if playerObj then
        RadGunModModWindow.open(playerObj, weapon)
    end
end

local function onFillMenu(playerNum, context, items)
    if not items then return end
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return end
    for i = 1, #items do
        local item = items[i]
        -- Entries may be a raw InventoryItem or a stack table { items = { ... } }.
        if not instanceof(item, "InventoryItem") and item.items then
            item = item.items[1]
        end
        if item and instanceof(item, "HandWeapon") then
            local slots = RadGunMod.GunSlots[item:getType()]
            -- Only offer for a gun the player is actually carrying. The menu fires for
            -- foreign containers (floor, crate, vehicle) too; the window's auto-close
            -- requires the gun in the player's inventory, so offering it for a gun in a
            -- crate would just flash the window open and shut.
            if slots and #slots > 0 and playerObj:getInventory():containsRecursive(item) then
                context:addOption(getText("IGUI_RadGunMod_ModifyWeapon"), item, onModifyWeapon, playerNum)
                return
            end
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFillMenu)
```

- [ ] **Step 3: `/reloadlua` and verify no parse errors**

Run: in-game console → `/reloadlua`.
Expected: `console.txt` shows no error for `RadGunModModWindow.lua` or `RadGunModModMenu.lua`.

- [ ] **Step 4: Verify the menu entry appears only for supported guns**

Run: spawn a Beretta M9, the SW327 revolver, and a non-mod item (e.g. a Hammer) into inventory (debug item spawner). Right-click each.
Expected: Beretta M9 and SW327 show **"Modify Weapon"**; the Hammer does **not**.

- [ ] **Step 5: Verify the window opens, displays, and closes**

Run: right-click the Beretta M9 → "Modify Weapon".
Expected: a window titled **"Modify: Beretta M9"** opens centred, showing the gun's inventory icon and name. Clicking the title-bar **X** closes it. Re-opening, then right-clicking another gun and choosing "Modify Weapon", replaces it (only one window at a time). Dropping the gun on the ground while the window is open closes the window. No errors in `console.txt`.

- [ ] **Step 6: Commit**

```bash
git add RadGunMod/42/media/lua/client/RadGunModModMenu.lua RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua
git commit -m "Add modding window shell and Modify Weapon context entry"
```

---

### Task 3: Slot rows (read-only display)

**Files:**
- Create: `RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua`
- Modify: `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua` (add `createChildren` slot build + `refreshSlots`)

**Interfaces:**
- Consumes: `self.weapon`, `self.iconY`, `self.slotBoxes`, `self:slotLabel(slot)` (Task 2); `RadGunMod.GunSlots` (Task 1).
- Produces: `RadGunModSlotBox` (global, derives `ISPanel`) with fields `self.window`, `self.slot` (string), `self.part` (mounted InventoryItem or nil). Tasks 4–5 add the `[X]` button and gesture handling.
- Produces: `RadGunModModWindow:refreshSlots()` — re-reads `weapon:getWeaponPart(slot)` into each box's `.part`. Called every frame by Tasks 4/5 via `prerender`; this task calls it once after build and on a `prerender` poll.

This task delivers a window that lists each supported slot with its label and shows any part already mounted (e.g. a suppressor attached via the native menu shows up here). Still read-only — no attach/detach.

- [ ] **Step 1: Create the slot-box widget (display only)**

Create `RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua`:

```lua
require "ISUI/ISPanel"

-- One attachment slot row in the modding window: a label on the left and a framed area
-- showing the currently-mounted part (icon + name) or "(empty)". Attach happens via the
-- window's drag detection (Task 4); the [X] button and drag-out gesture are added in Task 5.
RadGunModSlotBox = ISPanel:derive("RadGunModSlotBox")

RadGunModSlotBox.LABEL_W = 84

function RadGunModSlotBox:new(x, y, width, height, window, slot)
    local o = ISPanel.new(self, x, y, width, height)
    o.window = window
    o.slot = slot
    o.part = nil
    o.background = false
    o.pressX = nil
    o.pressY = nil
    return o
end

function RadGunModSlotBox:render()
    local labelW = RadGunModSlotBox.LABEL_W
    local fx = labelW
    local fw = self.width - labelW
    -- slot label
    self:drawText(self.window:slotLabel(self.slot), 2, (self.height - 14) / 2, 1, 1, 1, 1, UIFont.Small)
    -- slot frame
    self:drawRectBorder(fx, 2, fw, self.height - 4, 0.6, 0.5, 0.5, 0.5)
    if self.part then
        local tex = self.part:getTex()
        local s = self.height - 10
        if tex then
            self:drawTextureScaled(tex, fx + 4, 5, s, s, 1, 1, 1, 1)
        end
        self:drawText(self.part:getName(), fx + s + 10, (self.height - 14) / 2, 0.9, 0.9, 0.9, 1, UIFont.Small)
    else
        self:drawText(getText("IGUI_RadGunMod_Empty"), fx + 6, (self.height - 14) / 2, 0.5, 0.5, 0.5, 1, UIFont.Small)
    end
end
```

- [ ] **Step 2: Build slot rows in the window and add `refreshSlots`**

In `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua`, replace the existing `createChildren` with the version below (it keeps the `iconY` line and adds the slot build), and add `refreshSlots` plus a `prerender` poll.

Replace:
```lua
function RadGunModModWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.iconY = self:titleBarHeight() + 12
end
```
with:
```lua
function RadGunModModWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.iconY = self:titleBarHeight() + 12
    local pad = 12
    local y = self.iconY + 96 + 22 + pad   -- below icon (96) + name line (22) + gap
    local slots = RadGunMod.GunSlots[self.weapon:getType()] or {}
    for _, slot in ipairs(slots) do
        local box = RadGunModSlotBox:new(pad, y, self.width - pad * 2, 40, self, slot)
        box:initialise()
        box:instantiate()
        self:addChild(box)
        table.insert(self.slotBoxes, box)
        y = y + 46
    end
    self:refreshSlots()
end

function RadGunModModWindow:refreshSlots()
    for _, box in ipairs(self.slotBoxes) do
        box.part = self.weapon:getWeaponPart(box.slot)
    end
end
```

Then add a `refreshSlots()` call to `prerender` by replacing:
```lua
function RadGunModModWindow:prerender()
    ISCollapsableWindow.prerender(self)
    -- Close if the gun is no longer in the player's inventory (dropped/destroyed).
    if not self.player:getInventory():containsRecursive(self.weapon) then
        self:close()
        return
    end
```
with:
```lua
function RadGunModModWindow:prerender()
    ISCollapsableWindow.prerender(self)
    -- Close if the gun is no longer in the player's inventory (dropped/destroyed).
    if not self.player:getInventory():containsRecursive(self.weapon) then
        self:close()
        return
    end
    self:refreshSlots()
```

- [ ] **Step 3: `/reloadlua` and verify no parse errors**

Run: in-game console → `/reloadlua`.
Expected: no error for `RadGunModSlotBox.lua` or `RadGunModModWindow.lua` in `console.txt`.

- [ ] **Step 4: Verify slots render with correct labels**

Run: right-click a Beretta M9 → "Modify Weapon".
Expected: three rows beneath the icon/name — **Muzzle**, **Optic**, **Light** — each showing **(empty)**. Open the SW327 revolver instead: two rows — **Optic**, **Light** (no Muzzle).

- [ ] **Step 5: Verify an already-attached part shows in its slot**

Run: with a Beretta M9 in hand, use the **native** right-click "Add Weapon Upgrade" to attach a suppressor (e.g. Rugged Octane 9). Then right-click → "Modify Weapon".
Expected: the **Muzzle** row shows the suppressor's icon and name (not "(empty)"). Detaching it via the native menu and reopening shows "(empty)" again.

- [ ] **Step 6: Commit**

```bash
git add RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua
git commit -m "Render supported attachment slots and show mounted parts"
```

---

### Task 4: Drag-to-attach

**Files:**
- Modify: `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua` (add drag detection, hit-test, attach validation; extend `prerender`)
- Modify: `RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua` (add drag-over highlight in `render`)

**Interfaces:**
- Consumes: `ISMouseDrag.dragging` (global drag list), `ISInventoryPane.getActualItems(list)` (resolves drag list → InventoryItem list), `ISTimedActionQueue.add`, `ISUpgradeWeapon:new(player, weapon, part)`, `part:getPartType()`, `part:canAttach(player, weapon)`, `weapon:getWeaponPart(slot)`, `RadGunMod.hasScrewdriver(player, weapon, part)`.
- Produces: `RadGunModModWindow:slotBoxAtMouse()`, `:isDragOverBox(box)`, `:tryAttach(box, items)`.

**Drag model (verified against shipped `ISInventoryPane.lua`):** PZ does not deliver a drop to a custom element via `onMouseUp`. Instead, while an inventory drag is in progress, the global `ISMouseDrag.dragging` holds the dragged stack list. We capture the resolved items every frame in `prerender`; when the drag ends (list goes nil/empty) and the mouse is over one of our slot boxes, we treat it as a drop on that slot. Validation order gives a specific refusal message: not-a-part → wrong-slot → occupied → no-screwdriver → incompatible.

- [ ] **Step 1: Add hit-testing, drag-over query, and attach logic to the window**

In `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua`, add these methods (anywhere after `refreshSlots`):

```lua
function RadGunModModWindow:slotBoxAtMouse()
    local mx, my = getMouseX(), getMouseY()
    for _, box in ipairs(self.slotBoxes) do
        local ax, ay = box:getAbsoluteX(), box:getAbsoluteY()
        if mx >= ax and mx <= ax + box.width and my >= ay and my <= ay + box.height then
            return box
        end
    end
    return nil
end

function RadGunModModWindow:isDragOverBox(box)
    if not (ISMouseDrag.dragging and #ISMouseDrag.dragging > 0) then return false end
    return self:slotBoxAtMouse() == box
end

function RadGunModModWindow:tryAttach(box, items)
    local slot = box.slot
    local part = nil
    for i = 1, #items do
        local it = items[i]
        if it and instanceof(it, "WeaponPart") then
            part = it
            break
        end
    end
    if not part then
        self:setStatus(getText("IGUI_RadGunMod_NotAPart"))
        return
    end
    if part:getPartType() ~= slot then
        self:setStatus(getText("IGUI_RadGunMod_WrongSlot", self:slotLabel(slot)))
        return
    end
    if self.weapon:getWeaponPart(slot) then
        self:setStatus(getText("IGUI_RadGunMod_SlotOccupied"))
        return
    end
    if not RadGunMod.hasScrewdriver(self.player, self.weapon, part) then
        self:setStatus(getText("IGUI_RadGunMod_NeedScrewdriver"))
        return
    end
    if not part:canAttach(self.player, self.weapon) then
        self:setStatus(getText("IGUI_RadGunMod_Incompatible"))
        return
    end
    ISTimedActionQueue.add(ISUpgradeWeapon:new(self.player, self.weapon, part))
    self:setStatus(nil)
end
```

- [ ] **Step 2: Extend `prerender` to detect the drop**

In the same file, extend `prerender`. Replace:
```lua
    self:refreshSlots()
    if self.statusTimer > 0 then
        self.statusTimer = self.statusTimer - 1
        if self.statusTimer <= 0 then self.statusText = nil end
    end
end
```
with:
```lua
    self:refreshSlots()
    -- Capture the dragged items each frame; act on the frame the drag ends over a slot.
    local dragging = ISMouseDrag.dragging
    if dragging and #dragging > 0 then
        self.lastDragItems = ISInventoryPane.getActualItems(dragging)
        self.dragActive = true
    elseif self.dragActive then
        self.dragActive = false
        local box = self:slotBoxAtMouse()
        if box and self.lastDragItems then
            self:tryAttach(box, self.lastDragItems)
        end
        self.lastDragItems = nil
    end
    if self.statusTimer > 0 then
        self.statusTimer = self.statusTimer - 1
        if self.statusTimer <= 0 then self.statusText = nil end
    end
end
```

- [ ] **Step 3: Add the drag-over highlight to the slot box**

In `RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua`, add to the **end** of `render` (just before the closing `end`):

```lua
    if self.window:isDragOverBox(self) then
        self:drawRectBorder(RadGunModSlotBox.LABEL_W, 2, self.width - RadGunModSlotBox.LABEL_W, self.height - 4, 1, 0.4, 0.8, 0.4)
    end
```

- [ ] **Step 4: `/reloadlua` and verify no parse errors**

Run: in-game console → `/reloadlua`.
Expected: no errors in `console.txt`.

- [ ] **Step 5: Verify a compatible part attaches by drag**

Run: have a Beretta M9, a compatible suppressor (Rugged Octane 9), and a screwdriver in inventory. Open "Modify Weapon". Drag the suppressor from the inventory list onto the **Muzzle** slot and release.
Expected: while dragging over the slot it highlights green; on release the character performs the attach action; within ~1s the **Muzzle** row shows the suppressor. The part is gone from the inventory list. `getPlayer():getPrimaryHandItem():getSoundRadius()` reflects the suppressor handler still working.

- [ ] **Step 6: Verify each refusal message**

Run, observing the red status line at the bottom of the window each time:
- Drag the suppressor onto the **Optic** slot → "That part doesn't go in the Optic slot."
- With a suppressor already in Muzzle, drag a second compatible suppressor onto **Muzzle** → "That slot is already occupied."
- Remove the screwdriver from inventory, drag a suppressor onto an empty **Muzzle** → "A screwdriver is required."
- With a screwdriver present, drag a **rifle** can (e.g. SureFire SOCOM762, which does not mount the Beretta) onto **Muzzle** → "That part doesn't fit this weapon."
- Drag a non-attachment item (e.g. a bandage) onto any slot → "That isn't a weapon attachment."

Expected: each shows exactly the message above and makes no change to the gun.

- [ ] **Step 7: Commit**

```bash
git add RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua
git commit -m "Attach parts by dragging them onto modding window slots"
```

---

### Task 5: Remove a mounted part (X button + drag-out)

**Files:**
- Modify: `RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua` (add `[X]` button + drag-out gesture)
- Modify: `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua` (add `detachSlot`)

**Interfaces:**
- Consumes: `ISButton`, `ISTimedActionQueue.add`, `ISRemoveWeaponUpgrade:new(player, weapon, partType)`, `weapon:getWeaponPart(slot)`, `RadGunMod.hasScrewdriver(player, weapon, part)`.
- Produces: `RadGunModModWindow:detachSlot(box)`; `RadGunModSlotBox.removeBtn` (ISButton, shown only when filled); slot-box `onMouseDown`/`onMouseUp` drag-out gesture.

Delivers both removal paths from the spec: click the `[X]` on a filled slot, or press the filled slot and drag the cursor out of it. Both queue `ISRemoveWeaponUpgrade`, which returns the part to inventory (screwdriver gated).

- [ ] **Step 1: Add `detachSlot` to the window**

In `RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua`, add:

```lua
function RadGunModModWindow:detachSlot(box)
    local part = self.weapon:getWeaponPart(box.slot)
    if not part then return end
    if not RadGunMod.hasScrewdriver(self.player, self.weapon, part) then
        self:setStatus(getText("IGUI_RadGunMod_NeedScrewdriver"))
        return
    end
    ISTimedActionQueue.add(ISRemoveWeaponUpgrade:new(self.player, self.weapon, box.slot))
    self:setStatus(nil)
end
```

- [ ] **Step 2: Add the `[X]` button and gesture to the slot box**

In `RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua`, add `createChildren`, the button callback, and the gesture handlers:

```lua
require "ISUI/ISButton"

function RadGunModSlotBox:createChildren()
    self.removeBtn = ISButton:new(self.width - 22, (self.height - 18) / 2, 18, 18, "X", self, RadGunModSlotBox.onRemove)
    self.removeBtn:initialise()
    self.removeBtn:instantiate()
    self.removeBtn.borderColor = { r = 0.7, g = 0.25, b = 0.25, a = 1 }
    self:addChild(self.removeBtn)
    self.removeBtn:setVisible(false)
end

function RadGunModSlotBox:onRemove()
    self.window:detachSlot(self)
end

function RadGunModSlotBox:onMouseDown(x, y)
    if self.part then
        self.pressX, self.pressY = x, y
    end
    return true
end

function RadGunModSlotBox:onMouseUp(x, y)
    if self.part and self.pressX then
        local outside = x < 0 or y < 0 or x > self.width or y > self.height
        local moved = math.abs(x - self.pressX) > 12 or math.abs(y - self.pressY) > 12
        if outside or moved then
            self.window:detachSlot(self)
        end
    end
    self.pressX, self.pressY = nil, nil
    return true
end
```

- [ ] **Step 3: Toggle the button's visibility with the slot's filled state**

In `RadGunModSlotBox:render`, set the button visibility in both branches. Replace the `if self.part then ... else ... end` block with:

```lua
    if self.part then
        local tex = self.part:getTex()
        local s = self.height - 10
        if tex then
            self:drawTextureScaled(tex, fx + 4, 5, s, s, 1, 1, 1, 1)
        end
        self:drawText(self.part:getName(), fx + s + 10, (self.height - 14) / 2, 0.9, 0.9, 0.9, 1, UIFont.Small)
        self.removeBtn:setVisible(true)
    else
        self:drawText(getText("IGUI_RadGunMod_Empty"), fx + 6, (self.height - 14) / 2, 0.5, 0.5, 0.5, 1, UIFont.Small)
        self.removeBtn:setVisible(false)
    end
```

- [ ] **Step 4: `/reloadlua` and verify no parse errors**

Run: in-game console → `/reloadlua`.
Expected: no errors in `console.txt`.

- [ ] **Step 5: Verify removal by `[X]`**

Run: attach a suppressor (via Task 4 drag or native menu) so **Muzzle** is filled; ensure a screwdriver is in inventory. Open the window and click the red **X** on the Muzzle row.
Expected: the character performs the remove action; the row returns to **(empty)** and the suppressor reappears in inventory.

- [ ] **Step 6: Verify removal by drag-out, and the screwdriver gate**

Run: re-attach the suppressor. Press and hold on the filled **Muzzle** slot, drag the cursor off the slot, and release.
Expected: the part detaches back to inventory (row shows "(empty)"). Then remove the screwdriver, attach a part again via the native menu, and try `[X]`: status shows "A screwdriver is required." and nothing changes. No errors in `console.txt`.

- [ ] **Step 7: Commit**

```bash
git add RadGunMod/42/media/lua/client/ui/RadGunModSlotBox.lua RadGunMod/42/media/lua/client/ui/RadGunModModWindow.lua
git commit -m "Remove mounted parts via X button and drag-out gesture"
```

---

## Plan-level verification (after all tasks)

Run the full spec acceptance pass in one session (single-player), watching `console.txt` throughout:

1. "Modify Weapon" appears for all five guns that have slots; not for non-mod items.
2. Each gun shows the correct slot set (pistols/rifles: Muzzle/Optic/Light; revolver: Optic/Light).
3. Dragging a compatible suppressor, then a compatible optic, attaches each; the suppressor still quiets the shot and the optic still changes hit chance (handlers unaffected).
4. Incompatible part, wrong slot, occupied slot, missing screwdriver, and non-part each show the correct refusal and make no change.
5. Removal works by both `[X]` and drag-out; parts return to inventory; screwdriver gate enforced on removal.
6. Changes made through the native right-click menu while the window is open are reflected within a frame.
7. The window closes cleanly when the gun leaves the inventory.
8. No Lua errors anywhere in `console.txt` across the above.

## Rollback

All changes are additive. To fully revert: delete `RadGunModModMenu.lua`, `ui/RadGunModModWindow.lua`, `ui/RadGunModSlotBox.lua`, and `Translate/EN/IGUI_EN.txt`, and remove the `RadGunMod.GunSlots` / `RadGunMod.SlotLabels` blocks appended to `RadGunModRegistry.lua`. No existing file is modified destructively, so the mod returns to its current behavior.
