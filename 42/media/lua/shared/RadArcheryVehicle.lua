-- The mod's ONE contact point for "is this character in a vehicle", the vehicle un-nock command
-- constants, and the single door both the entry poller and the manual doors route through so the
-- two cannot drift. Why a nock cannot survive being seated at all: arrow-nocking.md.

require "RadArcheryRegistry"
require "RadArcheryUnnock"

RadArchery.VehicleCommandModule = "RadArchery"
RadArchery.VehicleCommandName   = "vehicleUnnock"

-- getVehicle(), not isSeatedInVehicle(): IsoPlayer.java:4255 switches trees on exactly this.
function RadArchery.inVehicle(character)
    return character ~= nil and character.getVehicle ~= nil and character:getVehicle() ~= nil
end

-- An MP client SENDS only: unnockNow instanceItem()s a real arrow it has no right to conjure.
function RadArchery.vehicleUnnockNow(character, bow)
    if isClient() then
        -- FOUR ARGUMENTS selects the player-aware overload (LuaManager.java:7592); three do not.
        sendClientCommand(character, RadArchery.VehicleCommandModule,
                          RadArchery.VehicleCommandName, { bow = bow:getType() })
    else
        RadArchery.unnockNow(character, bow)
    end
end
