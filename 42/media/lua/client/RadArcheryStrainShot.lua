-- Detects a bow shot and charges the archer's arms for it.
--
-- WHY THIS EXISTS AT ALL: every bow ships StrainModifier = 0, which switches the engine's own
-- arm-strain contribution off completely for bows (see the block comment on any bow script, and
-- RadArchery.BowStrain in RadArcheryRegistry.lua for the full derivation). This file is the
-- replacement. Delete it and bows become the only weapon in the game that never tires anyone.
--
-- SHOT DETECTION IS BORROWED, NOT INVENTED. It is the same rising edge RadArcheryBowFireSound.lua
-- has used since the bow fire sound shipped, on the same two anim variables set by
-- AnimSets/player/ranged/firearm/FirearmSingle_Bow.xml:
--   RadArcheryFiring   true for the whole release clip (Start..End) -- gates us to an actual fire
--   RadArcheryBowShot  false at Start, true at TimePc 0.15 -- the release moment
-- Gating on both is what makes the edge safe: a stale RadArcheryBowShot left true between shots
-- or across a re-equip never re-triggers, and the =false at Start is what re-arms rapid fire.
--
-- NOT OnHitZombie, which is where XP and arrow recovery live. A missed shot tires the arm exactly
-- as much as a hit one -- that is the whole point of the mechanic -- and OnHitZombie fires only
-- on connections. Deliberate divergence from the other two handlers, not an oversight.
--
-- A SHOVE IS NOT A SHOT, and unlike the XP and recovery handlers this file needs no isDoShove
-- guard to say so: shoving does not play the bow release clip, so neither anim variable is ever
-- set and the edge simply never arms. Stated explicitly because the absence of that guard here,
-- next to two sibling handlers that both carry one, otherwise reads like an omission.

require "RadArcheryStrain"

-- Debug: set true to trace each application in console.txt; false for release.
local DEBUG = false

local FIRING_VAR = "RadArcheryFiring"
local SHOT_VAR = "RadArcheryBowShot"

-- Edge flag, keyed PER PLAYER rather than a bare boolean, for the same reason
-- RadArcheryBowFireSound.lua keys its own: two local split-screen players can be mid-shot on the
-- same tick, and a shared flag would have one player's rising edge suppress the other's.
local chargedThisShot = {}

local function isBow(item)
    return item and item.getType and RadArchery.Bows[item:getType()] ~= nil
end

-- WHERE THE STRAIN IS APPLIED, in each of the three deployments. This is the part to read
-- carefully; the mod has lost two releases to getting this exact question wrong elsewhere.
--
--   SINGLE PLAYER  -- there is one BodyDamage and it is this one. Apply locally, send nothing.
--   MP CLIENT      -- apply locally AND send. The local copy is what the player actually sees:
--                     BodyDamage.Update returns early for non-local players on a client
--                     (BodyDamage.java:2115-2118), so the Pain moodle the player watches is
--                     computed from the client's own copy. A server-only application would be
--                     invisible until some unrelated packet happened to resync body damage.
--   MP SERVER      -- this file never runs. GameServer loads lua/client with onlyChecksum = true
--                     (GameServer.java:1453), so it is hashed for the integrity check and never
--                     executed. lua/server/RadArcheryStrainCommand.lua is the server's half.
--
-- THE TWO COPIES ARE NOT SUMMED, and that is why applying on both sides is not double-counting.
-- They are separate BodyDamage objects on separate hosts, and every path that reconciles them --
-- PlayerDamagePacket -> BodyDamage.load -- REPLACES the table wholesale rather than merging, so a
-- resync makes one side adopt the other's value. Worst case the two drift by a shot or two after
-- a dropped packet and the next sync settles it.
--
-- `isClient()` is the right test rather than isLocalPlayer(): it returns GameClient.client
-- verbatim (LuaManager.java:3921-3934), i.e. literally "there is a server to tell". The same
-- distinction RadArcheryXP.lua's awardRunsHere() and RadArcheryRecovery.lua's recoveryRunsHere()
-- are built on.
local function chargeShot(player, bowType)
    local applied = RadArchery.applyBowStrain(player, bowType)

    if isClient() then
        -- FOUR ARGUMENTS SELECTS THE PLAYER-AWARE OVERLOAD. sendClientCommand is declared at
        -- both (String, String, KahluaTable) and (IsoPlayer, String, String, KahluaTable)
        -- (LuaManager.java:7592, :7613). The arities differ, so Kahlua picks correctly -- but
        -- the three-argument form associates the command with no player, and the server handler
        -- would then have nobody to strain. Do not "tidy" the player argument away.
        --
        -- ONLY THE BOW TYPE CROSSES THE WIRE. Perk levels are read server-side from the
        -- server's own copy of the player, so a modified client cannot dictate its own strain
        -- -- see RadArchery.applyBowStrain.
        sendClientCommand(player, RadArchery.StrainCommandModule, RadArchery.StrainCommandName,
                          { bow = bowType })
    end

    if DEBUG then
        print("[RadArchery] bow strain " .. tostring(bowType) .. " -> "
            .. string.format("%.3f", applied) .. " per arm part"
            .. (isClient() and " (local copy; command sent to server)" or " (single player)"))
    end
end

local function onPlayerUpdate(player)
    -- getPlayer() only ever returns player 0, so comparing against it silently excluded
    -- split-screen player 2 from every one of this mod's handlers. Use the ARITY-0 INSTANCE
    -- method, never the static IsoPlayer.isLocalPlayer(x) -- that one is overloaded at the same
    -- arity on (IsoGameCharacter) and (Object), and Kahlua's dispatch across it has already
    -- cost this mod two releases.
    if not (player.isLocalPlayer and player:isLocalPlayer()) then return end

    local primary = player:getPrimaryHandItem()
    local shot = isBow(primary)
        and player:getVariableString(FIRING_VAR) == "true"
        and player:getVariableString(SHOT_VAR) == "true"

    if shot and not chargedThisShot[player] then
        chargedThisShot[player] = true
        chargeShot(player, primary:getType())
    elseif not shot then
        chargedThisShot[player] = false
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
