-- SPENDS THE ARROW ON THE CLIENT'S OWN COPY OF THE BOW, THE INSTANT THE SHOT GOES -- vanilla does
-- not, and the condition-loss packet then hands that stale count back to the server as truth.
-- The isClient() guard is the MIRROR of every other ammo mutation here. See arrow-nocking.md.

require "RadArcheryRegistry"

local function isBow(item)
    return item ~= nil and item.getType ~= nil and RadArchery.Launchers[item:getType()] ~= nil
end

local function onWeaponSwingHitPoint(player, weapon)
    -- Only a client is ever stale. This one guard is the whole deployment split.
    if not isClient() then return end

    if not isBow(weapon) then return end

    -- The arity-0 INSTANCE method: getPlayer() is player 0, and the static form is a Kahlua trap.
    if not (player and player.isLocalPlayer and player:isLocalPlayer()) then return end

    -- Vanilla exempts the unlimited-ammo cheat before its subtraction; the server has not either.
    if getDebug() and player:isUnlimitedAmmo() then return end

    local after = RadArchery.ammoAfterShot(weapon:getCurrentAmmoCount(),
                                           weapon:getAmmoPerShoot(),
                                           weapon:isRackAfterShoot())
    if after == nil then return end

    -- A plain local write: setCurrentAmmoCount sends nothing, and the next sync is absolute.
    weapon:setCurrentAmmoCount(after)

    if RadArchery.Debug then
        print("[RadArchery] shot: local ammo -> " .. tostring(after)
              .. " on " .. tostring(weapon:getType()))
    end
end

Events.OnWeaponSwingHitPoint.Add(onWeaponSwingHitPoint)
