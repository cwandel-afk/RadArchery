-- Accept function for the quivers: only mod arrows may go into a quiver. PZ accept
-- functions return TRUE to ACCEPT an item (see vanilla AcceptItemFunction.lua). Referenced
-- from the quiver scripts as: AcceptItemFunction = AcceptItemFunction.RadArchery_Arrows.
AcceptItemFunction = AcceptItemFunction or {}

local ALLOWED = {
    CarvedArrow        = true,
    TippedCarvedArrow  = true,
    CarbonHuntingArrow = true,
}

function AcceptItemFunction.RadArchery_Arrows(container, item)
    return item ~= nil and ALLOWED[item:getType()] == true
end
