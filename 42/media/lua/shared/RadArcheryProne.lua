-- The mod's ONE contact point with Lethal Stealth (workshop 3531611692, id LethalStealth),
-- plus the constants the prone feature's three halves must agree on.
--
-- SHARED because all three deployments need it and they must not disagree:
--   lua/client/RadArcheryProneBlock.lua     detects prone, suppresses aim, sends the command
--   lua/server/RadArcheryProneCommand.lua   applies the un-nock to the server's copy
--   lua/client/RadArcheryNockedArrow.lua    writes the Weapon sentinel while prone
--
-- WHY A WRAPPER RATHER THAN CALLING RET_LTS DIRECTLY. Lethal Stealth is an OPTIONAL companion,
-- not a dependency, and the overwhelming majority of installs will not have it. Every direct
-- `RET_LTS.isPronePosition(player)` in a per-tick handler is a hard error on those installs --
-- OnPlayerUpdate throws once a frame -- which is invisible on a dev box that has LS installed.
-- One guarded wrapper means one place to be wrong, and one place to change if LS renames its
-- API. tools/prone-audit.py fails if RET_LTS is named anywhere else in this mod.
--
-- THE COMMAND MODULE AND NAME LIVE HERE, IN ONE PLACE, ON PURPOSE -- same discipline as
-- RadArcheryStrain.lua. A client sending "proneUnnock" to a server listening for "proneunnock"
-- fails on every server forever with nothing in console.txt, and the player's arrow is simply
-- stuck in a bow they cannot fire. Do not inline these strings into either handler;
-- tools/prone-audit.py fails if either carries a literal instead of referencing these.

require "RadArcheryRegistry"

RadArchery.ProneCommandModule = "RadArchery"
RadArchery.ProneCommandName   = "proneUnnock"

-- The value written into the vanilla `Weapon` anim variable while prone with a bow.
--
-- ITS ENTIRE JOB IS TO MATCH NOTHING. Every weapon-specific Lethal Stealth prone node gates on
-- `Weapon == firearm` (LTS_Idle_prone_rifle, LTS_aim_acostado_rifle, LTS_aim_rifle_Prone,
-- LTS_strafeRifle_Prone, LTS_ProneFirearm*), and each is an x_extends child of an UN-gated base
-- (LTS_Idle_prone on Bob_PronePosition, LTS_strafeDefault_Prone, LTS_Bite_Prone). Failing the
-- gate hands the pose to the base, which is the neutral prone this feature wants -- exactly the
-- state a player holding a knife is already in.
--
-- NOT "bow", which another mod could plausibly gate on, and NOT "" -- an empty value is a LIVE
-- gate in LS (aim/LTS_aim_acostado.xml gates Weapon on an empty m_Value), not a null.
RadArchery.ProneWeaponValue = "radarcheryprone"

-- How often the Weapon sentinel is RE-SENT while prone, in elapsed wall-clock milliseconds.
--
-- Elapsed time, never a frame count: OnPlayerUpdate fires per frame, so a tick counter would
-- make the packet rate track the observer's framerate instead of the guarantee. See
-- RadArcheryNockedArrow.lua's proneResync for why the write must be unconditional at all.
RadArchery.ProneResyncMs = 1000

-- "Is this character lying down, as far as Lethal Stealth is concerned?"
--
-- Returns false -- never errors -- when LS is not installed, so the whole prone feature is
-- inert on a plain RadArchery install.
--
-- BOTH HALVES OF THE GUARD ARE REQUIRED. `RET_LTS` is a plain Lua global, so it is nil without
-- LS; but LS also builds it incrementally across several files (`RET_LTS = RET_LTS or {}` at
-- the top of each), so the table can exist while the function does not -- during load order, or
-- if LS ever splits the file. Testing only the table would still throw.
--
-- The result is NORMALISED to a real boolean. LS returns
-- `((md.ret_lts_acostado or player:getVariableBoolean("ltsproneposition")) or false)`, a
-- truthiness expression, and callers here compare against booleans.
function RadArchery.isProne(character)
    if character == nil then return false end
    if RET_LTS == nil or RET_LTS.isPronePosition == nil then return false end
    return RET_LTS.isPronePosition(character) and true or false
end
