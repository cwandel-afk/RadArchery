-- The loaded bolt's AttachedLocation. Client-only: each client applies the bolt to its own copy of
-- a player and never sends it, so the server needs none (crossbow.md). Re-run on boot: Reset()
-- empties the group on a Lua reset and on exit to menu (Core.java:3918, IngameState.java:982).

require "RadArcheryRegistry"

RadArchery.boltDisplayReady = false

-- Count state, never a return value: the location must read back bound to the attachment.
function RadArchery.registerBoltLocation()
    RadArchery.boltDisplayReady = false
    local group = AttachedLocations.getGroup("Human")
    group:getOrCreateLocation(RadArchery.CrossbowBoltLocation)
         :setAttachmentName(RadArchery.CrossbowBoltAttachment)
    local location = group:getLocation(RadArchery.CrossbowBoltLocation)
    if location == nil or location:getAttachmentName() ~= RadArchery.CrossbowBoltAttachment then
        print("[RadArchery] bolt display: location did not bind; display disabled")
        return
    end
    RadArchery.boltDisplayReady = true
    print("[RadArchery] bolt display: " .. RadArchery.CrossbowBoltLocation .. " ready")
end

-- Boot re-fires after a Lua reset, Start on a re-entered world; removed by reference (/reloadlua).
if RadArchery._boltLocationHook then
    Events.OnGameBoot.Remove(RadArchery._boltLocationHook)
    Events.OnGameStart.Remove(RadArchery._boltLocationHook)
end
RadArchery._boltLocationHook = RadArchery.registerBoltLocation
Events.OnGameBoot.Add(RadArchery._boltLocationHook)
Events.OnGameStart.Add(RadArchery._boltLocationHook)
RadArchery.registerBoltLocation()
