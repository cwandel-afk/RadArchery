-- Taking the arrow off a bow's string DIRECTLY -- no timed action, no animation. The other
-- un-nock, RadArchery.unnock, QUEUES one instead; for prone that door is blocked outright.
-- lua/shared, because both callers run on the authoritative host. See arrow-nocking.md.

require "RadArcheryRegistry"
-- Owns WHERE the returned arrow goes, shared by every door so they cannot disagree.
require "RadArcheryQuiverStow"

-- Guards the method as well as the value: this runs for every hand change every player makes.
function RadArchery.isNocked(bow)
    return bow ~= nil and bow.getCurrentAmmoCount ~= nil and bow:getCurrentAmmoCount() > 0
end

-- Empties `bow` and gives the arrow back, but ONLY zeroes the count if the arrow landed.
function RadArchery.unnockNow(character, bow)
    local arrow = RadArchery.loadedArrow(bow)
    local landed = RadArchery.stowArrow(character, arrow and arrow.item or "Base.RadCarvedArrow")
    if landed == nil then
        print("[RadArchery] unnockNow: could not rebuild the nocked arrow for "
            .. tostring(bow:getType()) .. ", so the bow was left nocked rather than eating it")
        return false
    end

    bow:setCurrentAmmoCount(0)
    -- No-op unless GameServer.server; without it an MP client keeps drawing an emptied bow.
    syncHandWeaponFields(character, bow)
    if RadArchery.Debug then
        print("[RadArchery] unnockNow: un-nocked " .. tostring(bow:getType()))
    end
    return true
end
