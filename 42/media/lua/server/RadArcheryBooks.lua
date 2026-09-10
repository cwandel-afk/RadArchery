-- Registers the Archery skill books with vanilla's SkillBook table, which is the WHOLE mechanic:
-- reading, progress, the multiplier and its expiry are all vanilla and work on a mod perk.
-- The ladder, the MP path and why registration is conditional: skill-books.md.

require "XpSystem/XPSystem_SkillBook"

local function registerSkillBook()
    -- CONDITIONAL, AND LOUD. Both choices break, in different places (skill-books.md).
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

-- Fletching mirrors Archery's registration exactly; crafting ladder, not combat. skill-books.md.
local function registerFletchingSkillBook()
    if Perks.Fletching == nil then
        print("[RadArchery] Fletching skill books NOT registered: Perks.Fletching is nil, so "
            .. "42/media/perks.txt failed to parse. The Fletching books will not train "
            .. "anything and right-clicking one will error.")
        return
    end

    SkillBook["Fletching"] = {
        perk           = Perks.Fletching,
        maxMultiplier1 = 3,
        maxMultiplier2 = 5,
        maxMultiplier3 = 8,
        maxMultiplier4 = 12,
        maxMultiplier5 = 16,
    }

    print("[RadArchery] Skill books registered: SkillBook[\"Fletching\"] -> Perks.Fletching.")
end

registerFletchingSkillBook()
