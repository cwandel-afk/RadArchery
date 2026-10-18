-- The arrow's damage and crit MULTIPLIERS, reset-then-applied per tick (bow-damage-model.md).
-- Client-only on purpose: these are tweaks to the local weapon copy and they create nothing.
-- Recovery moved out (arrow-recovery.md); AmmoType must never be touched here (arrow-nocking.md).

require "RadArcheryRegistry"

local function isBow(weapon)
    return weapon and weapon.getType and RadArchery.Launchers[weapon:getType()] ~= nil
end

local function syncBow(weapon)
    if not isBow(weapon) then return end

    local script = weapon:getScriptItem()
    if not script then return end

    -- Reset-then-apply every tick, same discipline as RadArcheryAiming.lua's scaleBow.
    local active = RadArchery.loadedArrow(weapon)
    weapon:setMinDamage(script:getMinDamage() * active.damageMulti)
    weapon:setMaxDamage(script:getMaxDamage() * active.damageMulti)
    weapon:setCriticalDamageMultiplier(active.critMulti)
end

local function onEquip(player, item)
    syncBow(item)
end

local function onPlayerUpdate(player)
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end
    syncBow(player:getPrimaryHandItem())
end

Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
