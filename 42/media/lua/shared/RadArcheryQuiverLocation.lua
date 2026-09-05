-- Puts the quiver display-arrow location into the Human body-location group.
-- Registering the id and joining the group are separate steps; without this nothing can ever be
-- worn there. See quiver.md.

require "NPCs/BodyLocations"

local group = BodyLocations.getGroup("Human")
group:getOrCreateLocation(RadArchery.QuiverBodyLocation)
