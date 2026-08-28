-- Registers the Archery skill books with vanilla's SkillBook table.
--
-- This file is the whole book mechanic. Everything else -- the reading action, the timed
-- progress, the "you have already read this" greying, the XP multiplier and its expiry --
-- is vanilla's and works on a MOD perk with no help, provided the perk is in this table.
--
-- WHY A TABLE ENTRY IS ALL IT TAKES. `SkillTrained` on the item is a free string
-- (Item.java:2970-2971); nothing in Java resolves it to a perk. The resolution is Lua, and
-- it is a single table lookup -- ISReadABook.lua:105 reads SkillBook[item:getSkillTrained()]
-- and calls addXpMultiplier(character, entry.perk, ...). From there the multiplier is
-- applied inside IsoGameCharacter$XP.AddXP at :18203-18206, which is written against
-- PerkFactory.Perk generically and has no vanilla-only branch:
--
--     float multiplier = this.getMultiplier(type);
--     if (multiplier > 1.0F) { amount *= multiplier; }
--
-- so the bonus lands on this mod's own award in lua/server/RadArcheryXP.lua without that
-- file knowing books exist. Note the `> 1.0F` guard: every tier below is 1.5 or higher, so
-- all five apply. A tier of 1.0 would be silently inert.
--
-- MULTIPLAYER. The award path crosses correctly in both directions. GameServer.addXp
-- passes doXPBoost = true (GameServer.java:1914), so the server's AddXP applies the same
-- multiplier; and the global addXpMultiplier routes through GameServer.addXpMultiplier when
-- isServer(), which both applies it server-side and sends the AddXPMultiplier packet on to
-- the client (:1923-1926). On an MP client the global applies it locally only
-- (LuaManager.java:9903-9909) -- that is vanilla's own behaviour for every skill book in
-- the game, not a gap in this mod.
--
-- WHY THE LADDER IS 1.5/2.5/4/6/8 AND NOT 3/5/8/12/16. Vanilla runs two ladders. The
-- crafting skills get the high one; the COMBAT skills -- Aiming and Reloading, and nothing
-- else -- get this halved one (XPSystem_SkillBook.lua:164-179). Archery is a combat skill
-- and sits beside those two under parent = Firearm in 42/media/perks.txt, so it takes their
-- ladder. Copying the crafting numbers would make archery books twice as strong as the
-- firearm books they are modelled on.
--
-- The multiplier is not permanent: AddXP removes it once the perk passes the book's
-- maxLevel (:18229-18234), which is what makes a tier's two levels the extent of its help.

require "XpSystem/XPSystem_SkillBook"

local function registerSkillBook()
    -- REGISTRATION IS CONDITIONAL, AND THE FAILURE CASE IS LOUD. If 42/media/perks.txt did
    -- not parse, Perks.Archery is nil and there is no safe entry to write. Both choices are
    -- bad and they break in different places, so this is a deliberate pick rather than an
    -- oversight:
    --
    --   * registering with perk = nil keeps the inventory context menu safe -- it guards
    --     with `SkillBook[...].perk and ...` (ISInventoryPaneContextMenu.lua:1061) and
    --     short-circuits -- but ISReadABook.lua:39 does NOT guard, and calls
    --     getPerkLevel(nil), which throws the moment the book is read;
    --   * not registering throws in the context menu instead (:1061 indexes the nil entry),
    --     on right-click, before anything is read.
    --
    -- Neither is good. We take the second, because a missing perks.txt is a hard-broken
    -- install that RadArcheryXP.lua already reports twice, and a book that cannot be read
    -- at all is a better outcome than one that appears readable and errors mid-action.
    -- What matters is that this prints. Do NOT convert it to a silent `if ... then return`.
    if Perks.Archery == nil then
        print("[RadArchery] Skill books NOT registered: Perks.Archery is nil, so "
            .. "42/media/perks.txt failed to parse. The Archery books will not train "
            .. "anything and right-clicking one will error.")
        return
    end

    SkillBook["Archery"] = {
        perk           = Perks.Archery,
        maxMultiplier1 = 1.5,
        maxMultiplier2 = 2.5,
        maxMultiplier3 = 4,
        maxMultiplier4 = 6,
        maxMultiplier5 = 8,
    }

    print("[RadArchery] Skill books registered: SkillBook[\"Archery\"] -> Perks.Archery.")
end

registerSkillBook()
