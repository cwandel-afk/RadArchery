-- Accept function for the quivers: this mod's arrows, and nothing else.
-- lua/server is mandatory -- vanilla resets the AcceptItemFunction table after lua/shared runs.
-- The tag object, and why there is no count limit: quiver.md.

require "RadArcheryRegistry"

AcceptItemFunction = AcceptItemFunction or {}

function AcceptItemFunction.RadArchery_Quiver(container, item)
    if container == nil or item == nil then return false end
    return item:hasTag(RadArchery.ArrowTag)
end
