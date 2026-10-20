-- TEMPORARY PROBE: deleted by Task 4, never merged. 2026-10-20-crossbow-loaded-bolt-display-plan.md
-- Does a bolt set LOCALLY (AttachedItems:setItem skips setAttachedItem's send, :3921-3922) render
-- on a held crossbow, owner + remote? [ on me, ] on first remote (this client only), Delete clears

require "RadArcheryRegistry"

local LOCATION = "zRadBolt Rail"
local ATTACHMENT = "Bip01_Prop1"

local getOnlinePlayers = getOnlinePlayers

local rows = {}
for _, row in pairs(RadArchery.CrossbowBolts) do rows[#rows + 1] = row end
table.sort(rows, function(a, b) return a.lookIndex < b.lookIndex end)

local cursor = { me = 0, other = 0 }
local built = {}

local function register()
    local group = AttachedLocations.getGroup("Human")
    group:getOrCreateLocation(LOCATION):setAttachmentName(ATTACHMENT)
    local location = group:getLocation(LOCATION)
    print("[RadArchery] bolt probe: " .. LOCATION .. " -> "
        .. tostring(location and location:getAttachmentName()))
end

local function show(character, row, tag)
    local perCharacter = built[character]
    if perCharacter == nil then
        perCharacter = {}
        built[character] = perCharacter
    end
    local item = perCharacter[row.item]
    if item == nil then
        item = instanceItem(row.item)
        perCharacter[row.item] = item
    end
    local list = character:getAttachedItems()
    local before = list:size()
    list:setItem(LOCATION, item)
    character:resetEquippedHandsModels()
    print(("[RadArchery] bolt probe %s: %s before=%d after=%d same=%s model=%s"):format(
        tag, row.item, before, list:size(),
        tostring(character:getAttachedItem(LOCATION) == item), tostring(item:getStaticModel())))
end

local function clear(character, tag)
    local list = character:getAttachedItems()
    local before = list:size()
    list:setItem(LOCATION, nil)
    character:resetEquippedHandsModels()
    print(("[RadArchery] bolt probe %s: cleared before=%d after=%d"):format(tag, before, list:size()))
end

local function firstRemote()
    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if not p:isLocalPlayer() then return p end
    end
    return nil
end

local function onKey(key)
    local player = getSpecificPlayer(0)
    if player == nil then return end
    if key == Keyboard.KEY_LBRACKET then
        cursor.me = cursor.me % #rows + 1
        show(player, rows[cursor.me], "me")
    elseif key == Keyboard.KEY_RBRACKET then
        local other = firstRemote()
        if other == nil then
            print("[RadArchery] bolt probe: no remote player")
            return
        end
        cursor.other = cursor.other % #rows + 1
        show(other, rows[cursor.other], "other")
    elseif key == Keyboard.KEY_DELETE then
        clear(player, "me")
        local other = firstRemote()
        if other ~= nil then clear(other, "other") end
    end
end

if RadArchery._boltProbeKeyHook then Events.OnKeyStartPressed.Remove(RadArchery._boltProbeKeyHook) end
if RadArchery._boltProbeBootHook then
    Events.OnGameBoot.Remove(RadArchery._boltProbeBootHook)
    Events.OnGameStart.Remove(RadArchery._boltProbeBootHook)
end
RadArchery._boltProbeKeyHook = onKey
RadArchery._boltProbeBootHook = register
Events.OnKeyStartPressed.Add(RadArchery._boltProbeKeyHook)
Events.OnGameBoot.Add(RadArchery._boltProbeBootHook)
Events.OnGameStart.Add(RadArchery._boltProbeBootHook)
register()
