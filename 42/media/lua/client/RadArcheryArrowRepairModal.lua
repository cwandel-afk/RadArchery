-- The Arrow Repair window: the arrow, a material picker, the live chance and count, and the result.
-- Pure client UI, never networked -- the roll is RadArcheryArrowRepairAction's, on the host.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISComboBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "RadArcheryRegistry"
require "TimedActions/RadArcheryArrowRepairAction"

local RadArcheryArrowRepairModal = ISCollapsableWindow:derive("RadArcheryArrowRepairModal")

RadArchery.ArrowRepairModal = RadArchery.ArrowRepairModal or {}

local PANEL_WIDTH = 380
local PANEL_HEIGHT = 250
local PAD = 10
local ICON_SIZE = 32
local BUTTON_HEIGHT = 25
-- The surface scan walks up to 25 squares, so it is polled, not run every frame.
local REFRESH_MS = 500

-- Uses of one material across the OPEN panes only (lua/client); the server re-counts its own.
local function availableUses(character, materialType)
    local containers = ISInventoryPaneContextMenu.getContainers(character)
    if containers == nil then return 0 end
    local total = 0
    for c = 0, containers:size() - 1 do
        -- NOT recursive: each open bag is its own pane already, so a recurse would count it twice.
        local items = containers:get(c):getAllType(materialType)
        for i = 0, items:size() - 1 do
            total = total + items:get(i):getCurrentUses()
        end
    end
    return total
end

function RadArcheryArrowRepairModal:initialise()
    ISCollapsableWindow.initialise(self)
end

function RadArcheryArrowRepairModal:createChildren()
    ISCollapsableWindow.createChildren(self)
    self:setTitle(getText("IGUI_RadArcheryRepair_Title"))
    self:setResizable(false)

    local th = self:titleBarHeight()
    local fontH = getTextManager():getFontHeight(UIFont.Small)
    local textX = PAD + ICON_SIZE + PAD
    local y = th + PAD

    self.nameLabel = ISLabel:new(textX, y, fontH, "", 1, 1, 1, 1, UIFont.Small, true)
    self:addChild(self.nameLabel)
    self.chanceLabel = ISLabel:new(textX, y + fontH + 2, fontH, "", 1, 1, 1, 1, UIFont.Small, true)
    self:addChild(self.chanceLabel)

    y = th + PAD + ICON_SIZE + PAD
    local materialText = getText("IGUI_RadArcheryRepair_Material")
    local materialW = getTextManager():MeasureStringX(UIFont.Small, materialText)
    self.materialLabel = ISLabel:new(PAD, y + 2, fontH, materialText, 1, 1, 1, 1,
                                     UIFont.Small, true)
    self:addChild(self.materialLabel)

    -- A combo, not a radio row: six materials fit one line, and each option carries its uses.
    local comboX = PAD + materialW + PAD
    self.materialCombo = ISComboBox:new(comboX, y, self.width - comboX - PAD, fontH + 6,
                                        self, RadArcheryArrowRepairModal.onMaterialChanged)
    self.materialCombo:initialise()
    self:addChild(self.materialCombo)

    y = y + fontH + 6 + PAD
    self.countLabel = ISLabel:new(PAD, y, fontH, "", 1, 1, 1, 1, UIFont.Small, true)
    self:addChild(self.countLabel)

    y = y + fontH + PAD
    local buttonW = math.floor((self.width - PAD * 4) / 3)
    self.repairOneButton = ISButton:new(PAD, y, buttonW, BUTTON_HEIGHT,
        getText("IGUI_RadArcheryRepair_RepairOne"), self, RadArcheryArrowRepairModal.onRepairOne)
    self.repairOneButton:initialise()
    self:addChild(self.repairOneButton)
    self.repairStackButton = ISButton:new(PAD * 2 + buttonW, y, buttonW, BUTTON_HEIGHT,
        getText("IGUI_RadArcheryRepair_RepairStack"), self,
        RadArcheryArrowRepairModal.onRepairStack)
    self.repairStackButton:initialise()
    self:addChild(self.repairStackButton)
    self.cancelButton = ISButton:new(PAD * 3 + buttonW * 2, y, buttonW, BUTTON_HEIGHT,
        getText("IGUI_RadArcheryRepair_Cancel"), self, RadArcheryArrowRepairModal.onCancel)
    self.cancelButton:initialise()
    self:addChild(self.cancelButton)

    y = y + BUTTON_HEIGHT + PAD
    self.reasonLabel = ISLabel:new(PAD, y, fontH, "", 1, 0.4, 0.4, 1, UIFont.Small, true)
    self:addChild(self.reasonLabel)
    self.resultLabel = ISLabel:new(PAD, y + fontH + 4, fontH, "", 1, 1, 1, 1, UIFont.Small, true)
    self:addChild(self.resultLabel)
end

-- The icon is read off the live item, never a path built from its id (models-and-icons.md).
function RadArcheryArrowRepairModal:render()
    ISCollapsableWindow.render(self)
    if self.texture then
        self:drawTextureScaledAspect(self.texture, PAD, self:titleBarHeight() + PAD,
                                     ICON_SIZE, ICON_SIZE, 1, 1, 1, 1)
    end
end

-- The clicked arrow, or another of its type from the same container once that one is repaired.
function RadArcheryArrowRepairModal:representative()
    if self.container == nil then return nil end
    if self.brokenItem and self.brokenItem:getContainer() == self.container then
        return self.brokenItem
    end
    local items = self.container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item:getFullType() == self.fullType then
            self.brokenItem = item
            return item
        end
    end
    return nil
end

-- Direct children only: the stack button repairs what sits in the clicked container.
function RadArcheryArrowRepairModal:brokenCount()
    if self.container == nil then return 0 end
    local count = 0
    local items = self.container:getItems()
    for i = 0, items:size() - 1 do
        if items:get(i):getFullType() == self.fullType then count = count + 1 end
    end
    return count
end

function RadArcheryArrowRepairModal:selectedMaterial()
    return self.materialCombo:getOptionData(self.materialCombo.selected)
end

-- Rebuilt in place so the chosen row survives; the option text carries the live use count.
function RadArcheryArrowRepairModal:refreshMaterials()
    local keep = self:selectedMaterial()
    self.materialCombo:clear()
    for _, row in ipairs(RadArchery.ArrowRepairMaterials) do
        local uses = availableUses(self.character, row.material)
        self.materialCombo:addOptionWithData(
            getItemNameFromFullType(row.material) .. " (" .. uses .. ")", row.material)
    end
    if keep then self.materialCombo:selectData(keep) end
end

function RadArcheryArrowRepairModal:canRepairCount()
    local material = self:selectedMaterial()
    local cost = RadArchery.arrowRepairMaterialCost(material)
    if cost == nil then return 0 end
    local fromMaterial = RadArchery.arrowRepairMaxFromUses(
        availableUses(self.character, material), cost)
    return RadArchery.arrowRepairCappedCount(self:brokenCount(), fromMaterial)
end

function RadArcheryArrowRepairModal:refresh()
    self.lastRefresh = getTimestampMs()
    self:refreshMaterials()

    local item = self:representative()
    self.texture = item and item:getTex() or self.texture
    self.nameLabel:setName(getItemNameFromFullType(self.fullType))
    local chance = RadArchery.arrowRepairChance(self.character:getPerkLevel(Perks.Fletching))
    self.chanceLabel:setName(getText("IGUI_RadArcheryRepair_Chance",
                                     string.format("%g%%", chance)))

    self.canRepair = self:canRepairCount()
    self.countLabel:setName(getText("IGUI_RadArcheryRepair_CanRepair", self.canRepair))

    -- Stage-0 #6: the window still opens and still shows the numbers, only the buttons refuse.
    local hasSurface = RadArchery.arrowRepairHasSurface(self.character)
    local inFlight = self.batchId ~= nil
    local enable = hasSurface and not inFlight and self.canRepair >= 1
    self.repairOneButton:setEnable(enable)
    self.repairStackButton:setEnable(enable)
    self.cancelButton:setEnable(inFlight)
    if not hasSurface then
        self.reasonLabel:setName(getText("IGUI_RadArcheryRepair_NoSurface"))
    elseif not self.refusedShown then
        self.reasonLabel:setName("")
    end
end

function RadArcheryArrowRepairModal:update()
    ISCollapsableWindow.update(self)
    if not self:isVisible() then return end
    if getTimestampMs() - (self.lastRefresh or 0) >= REFRESH_MS then
        self:refresh()
    end
end

function RadArcheryArrowRepairModal:onMaterialChanged()
    self:refresh()
end

function RadArcheryArrowRepairModal:startBatch(wantCount)
    local item = self:representative()
    if item == nil or wantCount < 1 then return end
    local batchId = RadArchery.queueArrowRepair(self.character, item, self:selectedMaterial(),
                                                wantCount)
    if batchId == nil then return end
    self.batchId = batchId
    self.repaired, self.destroyed = 0, 0
    self.refusedShown = false
    self.reasonLabel:setName("")
    self.resultLabel:setName(getText("IGUI_RadArcheryRepair_Result", 0, 0))
    self:refresh()
end

function RadArcheryArrowRepairModal:onRepairOne()
    self:startBatch(1)
end

-- The count is re-derived at click time, never the number the label showed a moment ago.
function RadArcheryArrowRepairModal:onRepairStack()
    self:startBatch(self:canRepairCount())
end

function RadArcheryArrowRepairModal:onCancel()
    if self.batchId ~= nil then
        RadArchery.cancelArrowRepair(self.batchId)
    end
end

-- Hidden, never removed from the UI manager: the singleton is reused for the rest of the session.
function RadArcheryArrowRepairModal:close()
    self:setVisible(false)
end

function RadArcheryArrowRepairModal:new()
    local o = ISCollapsableWindow:new(
        getCore():getScreenWidth() / 2 - PANEL_WIDTH / 2,
        getCore():getScreenHeight() / 2 - PANEL_HEIGHT / 2,
        PANEL_WIDTH, PANEL_HEIGHT)
    setmetatable(o, self)
    self.__index = self
    return o
end

-- Retargets the singleton; a batch still in flight keeps reporting against its own id.
function RadArchery.ArrowRepairModal.open(character, brokenItem)
    if not RadArcheryArrowRepairModal.instance then
        RadArcheryArrowRepairModal.instance = RadArcheryArrowRepairModal:new()
        RadArcheryArrowRepairModal.instance:initialise()
        RadArcheryArrowRepairModal.instance:addToUIManager()
    end

    local panel = RadArcheryArrowRepairModal.instance
    panel.character = character
    panel.brokenItem = brokenItem
    panel.fullType = brokenItem:getFullType()
    panel.container = brokenItem:getContainer()
    panel.texture = brokenItem:getTex()
    if panel.batchId == nil then
        panel.resultLabel:setName("")
        panel.reasonLabel:setName("")
        panel.refusedShown = false
    end
    panel:setVisible(true)
    panel:bringToTop()
    panel:refresh()
end

local function panelFor(batchId)
    local panel = RadArcheryArrowRepairModal.instance
    if panel == nil or batchId == nil or panel.batchId ~= batchId then return nil end
    return panel
end

-- success is true, false, or nil for a repair the host refused -- which spent nothing.
function RadArchery.ArrowRepairModal.updateResult(batchId, success)
    local panel = panelFor(batchId)
    if panel == nil then return end
    if success == true then
        panel.repaired = panel.repaired + 1
    elseif success == false then
        panel.destroyed = panel.destroyed + 1
    else
        panel.refusedShown = true
        panel.reasonLabel:setName(getText("IGUI_RadArcheryRepair_Refused"))
    end
    panel.resultLabel:setName(getText("IGUI_RadArcheryRepair_Result",
                                      panel.repaired, panel.destroyed))
end

-- Finishing and cancelling end the same way: the counts so far are the final line.
function RadArchery.ArrowRepairModal.finish(batchId)
    local panel = panelFor(batchId)
    if panel == nil then return end
    panel.resultLabel:setName(getText("IGUI_RadArcheryRepair_Result",
                                      panel.repaired, panel.destroyed))
    panel.batchId = nil
    panel:refresh()
end
