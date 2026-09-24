-- The Archery Handbook window: an ISScrollingListBox of pages on the left, one ISRichTextPanel
-- body on the right. Modelled on vanilla's SurvivalGuide.lua, minus the video panel and minus
-- the joypad machinery -- this feature has no controller requirement.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISRichTextPanel"
require "RadArcheryHandbookData"

-- ISCollapsableWindow is ISPanel-derived; ISCollapsableWindowJoypad is a SIBLING on ISPanelJoypad.
RadArcheryHandbookPanel = ISCollapsableWindow:derive("RadArcheryHandbookPanel")

RadArchery.HandbookPanel = RadArchery.HandbookPanel or {}
RadArchery.HandbookPanel.pages = RadArchery.HandbookPanel.pages or {}

-- IDEMPOTENT BY id: PZ's require has NO cache and re-runs the file (LuaManager.java:4943-4959).

-- The Roster file requires Systems AND the loader runs it, so table.insert would double 7 pages.
function RadArchery.HandbookPanel.registerPage(id, titleKey, build, banner)
    for _, page in ipairs(RadArchery.HandbookPanel.pages) do
        if page.id == id then
            page.titleKey = titleKey
            page.build = build
            page.banner = banner
            return
        end
    end
    table.insert(RadArchery.HandbookPanel.pages,
        { id = id, titleKey = titleKey, build = build, banner = banner })
end

local PANEL_WIDTH = 900
local PANEL_HEIGHT = 600
local LIST_WIDTH = 220

-- Body text is inset past the scroll bar, the same allowance vanilla's own guide makes.
local BODY_MARGIN = 10
local SCROLLBAR_WIDTH = 13

function RadArcheryHandbookPanel:initialise()
    ISCollapsableWindow.initialise(self)
end

function RadArcheryHandbookPanel:createChildren()
    ISCollapsableWindow.createChildren(self)
    self:setTitle(getText("IGUI_RadArcheryHandbook_Title"))
    self:setResizable(true)

    local th = self:titleBarHeight()
    self.listBox = ISScrollingListBox:new(0, th, LIST_WIDTH, self.height - th)
    self.listBox:initialise()
    self.listBox:instantiate()
    self.listBox:setAnchorsTBLR(true, true, true, false)
    self.listBox.itemheight = getTextManager():getFontHeight(UIFont.Small) + 6
    self.listBox.drawBorder = true
    self.listBox.backgroundColor = { r = 0, g = 0, b = 0, a = 0.5 }
    self.listBox.font = UIFont.Small
    self.listBox:setOnMouseDownFunction(self, RadArcheryHandbookPanel.onClickList)
    self:addChild(self.listBox)

    self.body = ISRichTextPanel:new(LIST_WIDTH, th, self.width - LIST_WIDTH, self.height - th)
    self.body:initialise()
    self.body:setAnchorsTBLR(true, true, true, true)
    self.body.autosetheight = false
    self.body:setMargins(BODY_MARGIN, BODY_MARGIN, BODY_MARGIN + SCROLLBAR_WIDTH, BODY_MARGIN)
    self.body.clip = true
    self.body.doRepaintStencil = true
    self:addChild(self.body)
    self.body:addScrollBars()

    for _, page in ipairs(RadArchery.HandbookPanel.pages) do
        self.listBox:addItem(getText(page.titleKey), page)
    end
    self.listBox.selected = 1
    self:onClickList()
end

-- A MISSING banner is skipped, never an error: getTexture returns nil rather than throwing
-- (Texture.java:479-484), so a half-finished art pass still leaves every page readable.

-- Sized from the texture's OWN dimensions against the live body width, so neither a resize nor a
-- banner authored at a different height can push it past the margin and get clipped.
function RadArcheryHandbookPanel:bannerTag(path)
    if path == nil then return "" end

    local texture = getTexture(path)
    if texture == nil then return "" end

    local available = self.body.width - (BODY_MARGIN * 2 + SCROLLBAR_WIDTH)
    local width = math.min(texture:getWidth(), available)
    if width < 1 then return "" end

    local height = math.floor(texture:getHeight() * width / texture:getWidth() + 0.5)
    return " <LINE> <IMAGECENTRE:" .. path .. "," .. math.floor(width) .. "," .. height
        .. "> <LINE> "
end

-- build() runs FRESH on every selection, which keeps the stat rows live, never snapshotted.
function RadArcheryHandbookPanel:onClickList()
    local selected = self.listBox.items[self.listBox.selected]
    local entry = selected and selected.item
    if not entry then return end

    self.body.text = " <SIZE:medium> " .. getText(entry.titleKey) .. " <BR> "
        .. self:bannerTag(entry.banner) .. " <BR> " .. entry.build()
    self.body:paginate()
end

-- Hidden, never removed from the UI manager: the singleton is reused for the rest of the session.
function RadArcheryHandbookPanel:close()
    self:setVisible(false)
end

function RadArcheryHandbookPanel:new()
    local o = ISCollapsableWindow:new(
        getCore():getScreenWidth() / 2 - PANEL_WIDTH / 2,
        getCore():getScreenHeight() / 2 - PANEL_HEIGHT / 2,
        PANEL_WIDTH, PANEL_HEIGHT)
    setmetatable(o, self)
    self.__index = self
    return o
end

-- Select the page with this id, or leave the current selection if pageId is nil or unknown.
local function selectPage(panel, pageId)
    if not pageId then return end
    for index, entry in ipairs(panel.listBox.items) do
        if entry.item.id == pageId then
            panel.listBox.selected = index
            return
        end
    end
end

-- Always OPENS, never toggles closed -- the context-menu entry point reads as "show me this".
function RadArchery.HandbookPanel.open(pageId)
    if not RadArcheryHandbookPanel.instance then
        RadArcheryHandbookPanel.instance = RadArcheryHandbookPanel:new()
        RadArcheryHandbookPanel.instance:initialise()
        RadArcheryHandbookPanel.instance:addToUIManager()
    end

    local panel = RadArcheryHandbookPanel.instance
    selectPage(panel, pageId)
    panel:setVisible(true)
    panel:bringToTop()
    panel:onClickList()
end

-- TOGGLES: closes if already open. Used by the keybind, matching vanilla's SurvivalGuide shape.
function RadArchery.HandbookPanel.toggle()
    if RadArcheryHandbookPanel.instance and RadArcheryHandbookPanel.instance:isVisible() then
        RadArcheryHandbookPanel.instance:setVisible(false)
        return
    end

    RadArchery.HandbookPanel.open(nil)
end
