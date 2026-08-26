-- The anim variables this mod's animation nodes are selected on, and the one thing that makes
-- them exist on OTHER players' screens in multiplayer.
--
-- SHARED because all three deployments need it and they must not disagree:
--   client  -- so setVariable on the local player actually emits a VariableSync packet
--   server  -- so a player who walks into range later is told the current values
--
-- ============================ THE MULTIPLAYER BUG THIS FIXES ============================
-- Every bow node in media/AnimSets/player/ is gated on anim-variable conditions:
--   RadArcheryRangedType == bow   19 nodes -- set by lua/client/RadArcheryBowAnim.lua
--   Weapon               == firearm  19 nodes -- forced by lua/client/RadArcheryNockedArrow.lua
--   RadArcheryNocked     == true      2 nodes -- the two masking shadow nodes
--
-- Animations are computed independently on EVERY client that renders a character, from that
-- client's own copy of the character's variables. Nothing about a variable is implicitly
-- networked. IsoGameCharacter.setVariable(String,String) emits a VariableSync packet ONLY when
-- the key is already in VariableSyncPacket.syncedVariables (IsoGameCharacter.java:13070-13072;
-- verified against the shipped jar, not just the decompile -- the branch is
-- GameClient.client && this instanceof IsoPlayer && isLocalPlayer() && syncedVariables.contains(key)).
-- That set is populated from exactly two places: this Lua global
-- (LuaManager$GlobalObject.addVariableToSyncList, LuaManager.java:7673-7676) and the server
-- adding a key the first time it receives one (VariableSyncPacket.java:93-95).
--
-- The mod never called it. So on every OTHER player's machine RadArcheryRangedType was simply
-- absent, its condition failed, and the vanilla rifle nodes -- which need only Weapon == firearm,
-- and the engine computes that locally from the synced hand items -- won instead. The archer saw
-- their bow animations; everyone else watched them use a rifle. Exactly the reported symptom.
--
-- Weapon is here for the second half of the same symptom. WeaponType.getWeaponType returns
-- FIREARM only when `inv1 == inv2 && inv1.isTwoHandWeapon()` (WeaponType.java:105-109), an
-- IDENTITY check, so the moment the display arrow takes the off-hand the bow evaluates to
-- HANDGUN. RadArcheryNockedArrow.lua forces it back -- but only on the local copy. Remote
-- clients ran setSecondaryHandItem themselves (hand items propagate;
-- IsoGameCharacter.java:4152 sets handItemShouldSendToClients) and recomputed "handgun"
-- (:4155) with nothing to force it back. Syncing the key means the ENGINE'S OWN setVariable at
-- :4155 carries the corrected value, so this is driven by the engine rather than by our
-- per-tick Lua. It is a vanilla key, and it is written with a value NO remote would ever compute in one case
-- on purpose: RadArchery.ProneWeaponValue, while prone with a bow (2026-08-24). That is not a
-- violation of the reasoning above but an application of it -- the whole point of registering
-- the key is that whatever this mod decides Weapon means reaches the machines doing the
-- drawing. What it does mean is that the sync is now load-bearing for the POSE as well as for
-- the grip: an unregistered Weapon would leave every observer of a prone archer looking at
-- Lethal Stealth's rifle prone node. See planning/2026-08-24-prone-bow-design.md section 7 for
-- why the prone write is an unconditional heartbeat rather than compare-then-set.
--
-- Late joiners and players walking into range are covered without extra code:
-- GameServer.setCustomVariables iterates syncedVariables and re-sends each one on connect
-- (GameServer.java:2866-2872) -- which is why the SERVER must register these too, not just
-- clients, and therefore why this file is shared rather than client-side.
--
-- No feedback loop: VariableSyncPacket.processClient/processServer apply the value to a player
-- that is not the local player, and the send branch requires isLocalPlayer(), so an applied
-- value never re-sends.
--
-- ============================ WHY NOT DO IT IN LUA PER PLAYER ============================
-- The obvious-looking alternative -- drop the isLocalPlayer() guard in RadArcheryBowAnim.lua and
-- compute the variable for every rendered player from their (synced) primary hand item -- CANNOT
-- WORK. OnPlayerUpdate is triggered inside the else-branch of `if (this.updateRemotePlayer())`
-- in IsoPlayer.update (IsoPlayer.java:2238-2287); a remote player returns early at :2240 and
-- never reaches the trigger. The event does not fire for other players' characters at all.
-- Do not "fix" this by removing that guard; it would still be a no-op, just a less obvious one.
--
-- THE NAMES LIVE HERE, IN ONE PLACE, ON PURPOSE -- same discipline as the command constants in
-- RadArcheryStrain.lua. A handler setting "RadArcheryRangedType" while this file registered
-- "RadArcheryRangedtype" would desync animations on every server forever with nothing in
-- console.txt. tools/anim-var-sync-audit.py fails if a handler carries a literal instead of
-- referencing these, and if any of them is not registered below.

require "RadArcheryRegistry"

RadArchery.AnimVars = {
    -- "bow" while one of RadArchery.Bows is in the primary hand, else "none".
    RangedType = "RadArcheryRangedType",
    -- Vanilla's weapon-class variable. TWO values are legally written to it by this mod:
    --   "firearm"                   -- forced while our display arrow holds the off-hand
    --   RadArchery.ProneWeaponValue -- while prone with a bow, so that Lethal Stealth's
    --                                  weapon-specific prone nodes fail their gate and its
    --                                  un-gated weaponless base poses the archer instead
    -- Both are written by RadArcheryNockedArrow.lua, which is the sole owner of this key.
    -- See the note above, and planning/2026-08-24-prone-bow-design.md section 5.
    Weapon     = "Weapon",
    -- "true" while OUR display arrow is the off-hand item. Read only by the masking shadow nodes.
    Nocked     = "RadArcheryNocked",
}

-- Registered in a fixed order so the audit can assert the list rather than a set.
RadArchery.SyncedAnimVars = {
    RadArchery.AnimVars.RangedType,
    RadArchery.AnimVars.Weapon,
    RadArchery.AnimVars.Nocked,
}

-- Called unguarded and at file load, both deliberately.
--
-- Unguarded: addVariableToSyncList is a global bound by LuaManager and confirmed present in the
-- shipped build. Wrapping it in `if addVariableToSyncList then` would turn a missing engine
-- method into a silent no-op that reports success -- the exact failure class this codebase is
-- built to avoid. If it is ever removed, this must fail loudly on load.
--
-- At load: the send branch tests the set at the moment setVariable is called, so registration
-- must happen before the first write. lua/shared loads ahead of lua/client, so it does.
for _, key in ipairs(RadArchery.SyncedAnimVars) do
    addVariableToSyncList(key)
end
