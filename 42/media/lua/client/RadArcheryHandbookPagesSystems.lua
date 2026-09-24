-- The Archery Handbook's seven "how it works" pages. Each body is ONE translated prose block,
-- with the live numbers substituted in so a retune can never leave the text stale. The muscle
-- strain page also appends the roster page's own per-bow strain table, never a second copy.

require "RadArcheryHandbookPanel"

local function body(key)
    return getText("IGUI_RadArcheryHandbook_Body_" .. key)
end

-- Banner art sits in its own folder so 12 files do not bury the 108 item icons.
local function banner(name)
    return "media/textures/Handbook/Handbook_" .. name .. ".png"
end

-- A FUNCTION replacement, never a string: a raw "%" in a percentage is gsub escape syntax.
local function fill(text, placeholder, value)
    local out = text:gsub(placeholder, function() return value end)
    return out
end

-- Spaces in a <KEY:> name ship as &nbsp;, vanilla's own encoding (ISRichTextPanel.lua:357-367).
local function keyTag()
    local binding = RadArchery.HandbookKeyBindingValue:gsub(" ", "&nbsp;")
    return "<KEY:" .. binding .. ">"
end

local function buildStartHere()
    return fill(body("StartHere"), "{KEY}", keyTag())
end

RadArchery.HandbookPanel.registerPage("startHere",
    "IGUI_RadArcheryHandbook_Page_StartHere", buildStartHere, banner("StartHere"))

local function buildArcherySkill()
    return body("ArcherySkill")
end

RadArchery.HandbookPanel.registerPage("archerySkill",
    "IGUI_RadArcheryHandbook_Page_ArcherySkill", buildArcherySkill, banner("ArcherySkill"))

local function buildNocking()
    return body("Nocking")
end

RadArchery.HandbookPanel.registerPage("nocking",
    "IGUI_RadArcheryHandbook_Page_Nocking", buildNocking, banner("Nocking"))

local function buildRecoveryBreakage()
    return body("RecoveryBreakage")
end

RadArchery.HandbookPanel.registerPage("recoveryBreakage",
    "IGUI_RadArcheryHandbook_Page_RecoveryBreakage", buildRecoveryBreakage, banner("Recovery"))

-- Calls the ROSTER page's generator so the two pages cannot disagree about a bow's strain.
local function buildMuscleStrain()
    return body("MuscleStrain") .. " <BR> <BR> " .. RadArchery.HandbookRosterBowStrainTable()
end

RadArchery.HandbookPanel.registerPage("muscleStrain",
    "IGUI_RadArcheryHandbook_Page_MuscleStrain", buildMuscleStrain, banner("MuscleStrain"))

-- The quiver's nock bonus is a plain percentage, not a tier -- there is only one quiver.
local function buildQuiver()
    local percent = math.floor((RadArchery.NockQuiverBonus - 1) * 100 + 0.5)
    return fill(body("Quiver"), "{QUIVERBONUS}", "+" .. percent .. "%")
end

RadArchery.HandbookPanel.registerPage("quiver",
    "IGUI_RadArcheryHandbook_Page_Quiver", buildQuiver, banner("Quiver"))

-- getTargetRecoverChance is the LIVE sandbox value, like the Arrows page's own recovery column.
local function buildBuildableTarget()
    local text = fill(body("BuildableTarget"), "{TARGETXP}",
        string.format("%.1f", RadArchery.TargetArcheryXpPerHit))
    return fill(text, "{TARGETRECOVERY}",
        string.format("%d%%", RadArchery.getTargetRecoverChance()))
end

RadArchery.HandbookPanel.registerPage("buildableTarget",
    "IGUI_RadArcheryHandbook_Page_BuildableTarget", buildBuildableTarget, banner("Target"))
