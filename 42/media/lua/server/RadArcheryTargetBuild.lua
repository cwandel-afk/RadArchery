-- The archery target's OnCreate hook, named by the entity script's SpriteConfig. It runs on the
-- building host only: ISBuildAction:perform returns early on an MP client, before item:create.
-- See 2026-09-14-archery-target-v3-plan.md.

require "RadArcheryTarget"

RadArcheryTargetBuild = RadArcheryTargetBuild or {}

-- params.facing arrives LOWERCASE whatever the script says; stored upper to match getFacing().
function RadArcheryTargetBuild.OnCreate(params)
    local md = params.thumpable:getModData()
    md[RadArchery.TargetModDataKey] = true
    md[RadArchery.TargetFacingModDataKey] = string.upper(tostring(params.facing or "n"))
    -- Returns NIL on purpose: the build's own transmit then carries both keys to every client.
end
