-- Adds the quiver's display-arrow location to the Human body-location group.
--
-- Registering the location (registries.lua) and putting it in the group are two separate
-- steps: the registry makes the id resolvable, the group is what WornItems actually
-- iterates. Without this file the location resolves fine and nothing can ever be worn
-- there -- a silent no-op of exactly the kind this mod audits against.
--
-- lua/shared, not lua/client: a dedicated server builds body-location groups too, and
-- lua/client never executes there.
--
-- Vanilla's BodyLocations.lua opens with "Locations must be declared in render-order".
-- Appending puts ours last, so the bundle renders on top of the quiver -- correct for
-- arrows sitting in it.
--
-- No exclusivity or hide-model rules are declared. The location is ours alone and no
-- vanilla clothing can occupy it, so there is nothing to be exclusive with.

require "NPCs/BodyLocations"

local group = BodyLocations.getGroup("Human")
group:getOrCreateLocation(RadArchery.QuiverBodyLocation)
