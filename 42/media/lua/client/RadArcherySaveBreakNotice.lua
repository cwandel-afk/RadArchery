-- On every game load (until dismissed), tells the player that main RadArchery now takes
-- SAVE-BREAKING changes, and points an existing save at the frozen RadArchery19 instead.
-- See save-breaking-notice.md and radarchery19-legacy-split (project memory).

require "RadArcheryRegistry"

RadArcherySaveBreakNotice = ISModalRichText:derive("RadArcherySaveBreakNotice")

function RadArcherySaveBreakNotice:initialise()
    ISModalRichText.initialise(self)

    -- A captured reference (ISButton.lua:508, fired :47): overriding :onClick needs this rebind.
    self.ok.onclick = RadArcherySaveBreakNotice.onClick

    self.dontShowTick = ISTickBox:new(10, 0, self.width - 20, 20, "", nil, nil)
    self.dontShowTick:initialise()
    self.dontShowTick:addOption(getText("IGUI_RadArchery_SaveBreakNoticeDontShowAgain"))
    self:addChild(self.dontShowTick)
    self:layoutExtraRow()
end

-- Every frame: the base resets chatText's height unconditionally (ISModalRichText.lua:147).
function RadArcherySaveBreakNotice:layoutExtraRow()
    local tickHeight = self.dontShowTick:getHeight()
    self.dontShowTick:setY(self.ok:getY() - tickHeight - 4)
    self.chatText:setHeight(self.chatText:getHeight() - tickHeight - 4)
end

function RadArcherySaveBreakNotice:update()
    ISModalRichText.update(self)
    self:layoutExtraRow()
end

function RadArcherySaveBreakNotice:onClick(button)
    if self.dontShowTick:isSelected(1) then
        RadArchery.markSaveBreakNoticeDismissed()
    end
    ISModalRichText.onClick(self, button)
end

-- PER INSTALL, not per save or character -- so not ModData. Missing file = not dismissed.

-- createIfNull=false: nil when missing, and never creates it (LuaManager.java:5155-5184).
function RadArchery.isSaveBreakNoticeDismissed()
    local reader = getFileReader(RadArchery.SaveBreakNoticeFile, false)
    if reader == nil then return false end
    local line = reader:readLine()
    reader:close()
    return line == RadArchery.SaveBreakNoticeDismissedLine
end

-- Create if missing, OVERWRITE not append (LuaManager.java:5829-5865), like vanilla emote.ini.
function RadArchery.markSaveBreakNoticeDismissed()
    local writer = getFileWriter(RadArchery.SaveBreakNoticeFile, true, false)
    if writer == nil then return end
    writer:write(RadArchery.SaveBreakNoticeDismissedLine)
    writer:close()
end

-- Once per load (IngameState.java:763); the flag stops a second OnGameStart in one process.
local shownThisSession = false

local function buildNoticeText()
    local text = getText("IGUI_RadArchery_SaveBreakNotice",
        RadArchery.SaveBreakNoticeMainVersion, RadArchery.SaveBreakNoticeSplitDate,
        RadArchery.SaveBreakNoticeFrozenModName, RadArchery.SaveBreakNoticeFrozenWorkshopId)

    -- isClient() is false only in true SP: it adds the MP line, never gates the notice.
    if isClient() then
        text = text .. " <LINE> <LINE> " .. getText("IGUI_RadArchery_SaveBreakNoticeMP")
    end
    return text
end

local function onGameStart()
    if shownThisSession then return end
    shownThisSession = true
    if RadArchery.isSaveBreakNoticeDismissed() then return end

    -- Fixed, NOT (0,0): ISModalRichText.lua:168-183 mouse-centres on 0, as the anim modal does.
    local modal = RadArcherySaveBreakNotice:new(RadArchery.SaveBreakNoticeX,
        RadArchery.SaveBreakNoticeY, RadArchery.SaveBreakNoticeWidth,
        RadArchery.SaveBreakNoticeHeight, buildNoticeText(), false)
    modal:initialise()
    modal:addToUIManager()
end

Events.OnGameStart.Add(onGameStart)
