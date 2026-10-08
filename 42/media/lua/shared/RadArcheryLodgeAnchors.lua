-- Registers this mod's OWN 24 arrow anchors on Base.MaleBody/Base.FemaleBody at runtime, and binds
-- each to a "Human" AttachedLocation -- an unregistered location THROWS in both getAttachedItem and
-- setAttachedItem (arrow-recovery.md). 2026-10-07-arrow-lodging-by-body-part-plan.md.

require "RadArcheryRegistry"

-- Hand-authored by the contributor against the in-game attachment viewer, adopted verbatim.
local MALE_BODY = {
    -- Head
    zradarrow_head1     = { bone = "Bip01_Head",
                           offset = { 0.080, 0.020, 0.300 }, rotate = { 3.0, 84.0, -99.0 } },
    zradarrow_head2     = { bone = "Bip01_Head",
                           offset = { -0.003, 0.020, 0.300 }, rotate = { 3.0, 82.0, -96.0 } },
    zradarrow_head3     = { bone = "Bip01_Head",
                           offset = { 0.045, 0.002, 0.300 }, rotate = { 3.0, 83.0, -97.0 } },
    zradarrow_head4     = { bone = "Bip01_Head",
                           offset = { 0.045, 0.045, 0.300 }, rotate = { 3.0, 85.0, -100.0 } },

    -- Torso_Upper (shoulder)
    zradarrow_shoulder1 = { bone = "Bip01_L_Clavicle",
                           offset = { 0.001, 0.056, -0.270 }, rotate = { -72.0, -1.0, 185.0 } },
    zradarrow_shoulder2 = { bone = "Bip01_L_Clavicle",
                           offset = { -0.021, 0.006, -0.270 }, rotate = { -72.0, -2.0, 195.0 } },
    zradarrow_shoulder3 = { bone = "Bip01_R_Clavicle",
                           offset = { 0.045, 0.050, -0.270 }, rotate = { 3.0, 84.0, 95.0 } },
    zradarrow_shoulder4 = { bone = "Bip01_R_Clavicle",
                           offset = { 0.055, 0.050, -0.270 }, rotate = { 3.0, 83.0, 99.0 } },
    zradarrow_shoulder5 = { bone = "Bip01_Spine",
                           offset = { 0.100, -0.012, 0.300 }, rotate = { 3.0, 84.0, -89.0 } },

    -- Torso_Lower (stomach)
    zradarrow_stomach1  = { bone = "Bip01_Spine",
                           offset = { 0.040, 0.032, 0.300 }, rotate = { 3.0, 84.0, -89.0 } },
    zradarrow_stomach2  = { bone = "Bip01_Spine",
                           offset = { -0.024, 0.092, 0.300 }, rotate = { 3.0, 84.0, -109.0 } },
    zradarrow_stomach3  = { bone = "Bip01_Spine",
                           offset = { 0.014, -0.022, 0.300 }, rotate = { 3.0, 84.0, -99.0 } },

    -- LeftArm
    zradarrow_leftarm1  = { bone = "Bip01_L_UpperArm",
                           offset = { 0.050, 0.072, -0.270 }, rotate = { -72.0, -30.0, 190.0 } },
    zradarrow_leftarm2  = { bone = "Bip01_L_UpperArm",
                           offset = { 0.017, 0.067, -0.270 }, rotate = { -72.0, -1.0, 195.0 } },
    zradarrow_leftarm3  = { bone = "Bip01_L_UpperArm",
                           offset = { 0.005, 0.065, -0.270 }, rotate = { -74.0, 0.0, 185.0 } },

    -- RightArm
    zradarrow_rightarm1 = { bone = "Bip01_R_UpperArm",
                           offset = { 0.050, 0.072, -0.270 }, rotate = { -72.0, -30.0, 190.0 } },
    zradarrow_rightarm2 = { bone = "Bip01_R_UpperArm",
                           offset = { 0.017, 0.067, -0.270 }, rotate = { -72.0, -1.0, 195.0 } },
    zradarrow_rightarm3 = { bone = "Bip01_R_UpperArm",
                           offset = { 0.005, 0.065, -0.270 }, rotate = { -74.0, 0.0, 185.0 } },

    -- LeftLeg
    zradarrow_leftleg1  = { bone = "Bip01_L_Thigh",
                           offset = { 0.12, 0.034, 0.277 }, rotate = { -102.0, -1.0, 0.0 } },
    zradarrow_leftleg2  = { bone = "Bip01_L_Thigh",
                           offset = { 0.16, 0.038, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },
    zradarrow_leftleg3  = { bone = "Bip01_L_Thigh",
                           offset = { 0.11, 0.046, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },

    -- RightLeg
    zradarrow_rightleg1 = { bone = "Bip01_R_Thigh",
                           offset = { 0.12, 0.034, 0.277 }, rotate = { -102.0, -1.0, 0.0 } },
    zradarrow_rightleg2 = { bone = "Bip01_R_Thigh",
                           offset = { 0.16, 0.038, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },
    zradarrow_rightleg3 = { bone = "Bip01_R_Thigh",
                           offset = { 0.11, 0.030, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },
}

local FEMALE_BODY = {
    -- Head
    zradarrow_head1     = { bone = "Bip01_Head",
                           offset = { 0.080, 0.020, 0.300 }, rotate = { 3.0, 84.0, -99.0 } },
    zradarrow_head2     = { bone = "Bip01_Head",
                           offset = { -0.003, 0.020, 0.300 }, rotate = { 3.0, 82.0, -96.0 } },
    zradarrow_head3     = { bone = "Bip01_Head",
                           offset = { 0.045, 0.002, 0.300 }, rotate = { 3.0, 83.0, -97.0 } },
    zradarrow_head4     = { bone = "Bip01_Head",
                           offset = { 0.045, 0.045, 0.300 }, rotate = { 3.0, 85.0, -100.0 } },

    -- Torso_Upper (shoulder)
    zradarrow_shoulder1 = { bone = "Bip01_L_Clavicle",
                           offset = { 0.001, 0.056, -0.270 }, rotate = { -72.0, -1.0, 185.0 } },
    zradarrow_shoulder2 = { bone = "Bip01_L_Clavicle",
                           offset = { -0.021, 0.006, -0.270 }, rotate = { -72.0, -2.0, 195.0 } },
    zradarrow_shoulder3 = { bone = "Bip01_R_Clavicle",
                           offset = { 0.045, 0.050, -0.270 }, rotate = { 3.0, 84.0, 95.0 } },
    zradarrow_shoulder4 = { bone = "Bip01_R_Clavicle",
                           offset = { 0.055, 0.050, -0.270 }, rotate = { 3.0, 83.0, 99.0 } },
    zradarrow_shoulder5 = { bone = "Bip01_Spine",
                           offset = { 0.100, -0.012, 0.300 }, rotate = { 3.0, 84.0, -89.0 } },

    -- Torso_Lower (stomach)
    zradarrow_stomach1  = { bone = "Bip01_Spine",
                           offset = { 0.040, 0.022, 0.300 }, rotate = { 3.0, 84.0, -89.0 } },
    zradarrow_stomach2  = { bone = "Bip01_Spine",
                           offset = { -0.024, 0.052, 0.300 }, rotate = { 3.0, 84.0, -109.0 } },
    zradarrow_stomach3  = { bone = "Bip01_Spine",
                           offset = { 0.014, -0.012, 0.300 }, rotate = { 3.0, 84.0, -99.0 } },

    -- LeftArm
    zradarrow_leftarm1  = { bone = "Bip01_L_UpperArm",
                           offset = { 0.050, 0.082, -0.270 }, rotate = { -72.0, -1.0, 190.0 } },
    zradarrow_leftarm2  = { bone = "Bip01_L_UpperArm",
                           offset = { 0.027, 0.087, -0.270 }, rotate = { -72.0, -1.0, 195.0 } },
    zradarrow_leftarm3  = { bone = "Bip01_L_UpperArm",
                           offset = { 0.005, 0.065, -0.270 }, rotate = { -74.0, 0.0, 185.0 } },

    -- RightArm
    zradarrow_rightarm1 = { bone = "Bip01_R_UpperArm",
                           offset = { 0.050, 0.082, -0.270 }, rotate = { -72.0, -1.0, 190.0 } },
    zradarrow_rightarm2 = { bone = "Bip01_R_UpperArm",
                           offset = { 0.027, 0.087, -0.270 }, rotate = { -72.0, -1.0, 195.0 } },
    zradarrow_rightarm3 = { bone = "Bip01_R_UpperArm",
                           offset = { 0.005, 0.065, -0.270 }, rotate = { -74.0, 0.0, 185.0 } },

    -- LeftLeg
    zradarrow_leftleg1  = { bone = "Bip01_L_Thigh",
                           offset = { 0.12, 0.038, 0.277 }, rotate = { -102.0, -1.0, 0.0 } },
    zradarrow_leftleg2  = { bone = "Bip01_L_Thigh",
                           offset = { 0.16, 0.042, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },
    zradarrow_leftleg3  = { bone = "Bip01_L_Thigh",
                           offset = { 0.11, 0.048, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },

    -- RightLeg
    zradarrow_rightleg1 = { bone = "Bip01_R_Thigh",
                           offset = { 0.12, 0.034, 0.277 }, rotate = { -102.0, -1.0, 0.0 } },
    zradarrow_rightleg2 = { bone = "Bip01_R_Thigh",
                           offset = { 0.16, 0.038, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },
    zradarrow_rightleg3 = { bone = "Bip01_R_Thigh",
                           offset = { 0.11, 0.030, 0.277 }, rotate = { -98.0, -3.0, 0.0 } },
}

-- Female is NOT derivable from male: 10 of the 24 rows genuinely differ, so both tables ship.
RadArchery.LodgeAnchorGeometry = {
    ["Base.MaleBody"] = MALE_BODY,
    ["Base.FemaleBody"] = FEMALE_BODY,
}
local BODIES = { "Base.MaleBody", "Base.FemaleBody" }

-- False until a registrar run confirms all 48 attachments and 24 bindings by reading them back.
RadArchery.lodgeAnchorsReady = false

-- Vector3f is float: 0.08 reads back as 0.0799999982, so equality would fail every row.
local function near(a, b)
    return type(a) == "number" and math.abs(a - b) < 0.0001
end

-- x() not .x: Kahlua indexes Java methods, never fields (vanilla AttachmentEditorUI.lua:731-736).
local function vectorMatches(vector, want)
    return near(vector:x(), want[1]) and near(vector:y(), want[2]) and near(vector:z(), want[3])
end

-- Vector3f references to the attachment's own fields: mutate via set(), never reassign.
local function setGeometry(attachment, data)
    attachment:setBone(data.bone)
    attachment:getOffset():set(data.offset[1], data.offset[2], data.offset[3])
    attachment:getRotate():set(data.rotate[1], data.rotate[2], data.rotate[3])
end

-- A repeat addAttachment DUPLICATES the list entry (ModelScript.java:195-198): update in place.
local function addAttachment(modelScript, name, data)
    local attachment = modelScript:getAttachmentById(name)
    if attachment then
        setGeometry(attachment, data)
        return false, attachment
    end
    attachment = ModelAttachment.new(name)
    setGeometry(attachment, data)
    modelScript:addAttachment(attachment)
    return true, modelScript:getAttachmentById(name)
end

-- Unguarded on purpose: a missing AttachedLocations must fail loudly here, not at attach time.
function RadArchery.registerLodgeAnchors()
    RadArchery.lodgeAnchorsReady = false
    local group = AttachedLocations.getGroup("Human")
    local added, existed, failed = 0, 0, 0
    local anchors = RadArchery.LodgeAnchors

    for _, bodyName in ipairs(BODIES) do
        local modelScript = getScriptManager():getModelScript(bodyName)
        local geometry = RadArchery.LodgeAnchorGeometry[bodyName]
        if not modelScript then
            print("[RadArchery] lodge anchors: no model script " .. bodyName)
            failed = failed + #anchors
        else
            for _, anchor in ipairs(anchors) do
                local data = geometry and geometry[anchor.attachment]
                if not data then
                    print("[RadArchery] lodge anchors: no geometry for " .. anchor.attachment)
                    failed = failed + 1
                else
                    local isNew, attachment = addAttachment(modelScript, anchor.attachment, data)
                    if isNew then added = added + 1 else existed = existed + 1 end
                    -- Count state, never a return value: the attachment must read back as written.
                    if not (attachment and vectorMatches(attachment:getOffset(), data.offset)
                            and vectorMatches(attachment:getRotate(), data.rotate)) then
                        print("[RadArchery] lodge anchors: read-back mismatch " .. anchor.attachment)
                        failed = failed + 1
                    end
                    -- The binding layer AttachedItems.setItem checks (AttachedItems.java:40).
                    group:getOrCreateLocation(anchor.location):setAttachmentName(anchor.attachment)
                    local location = group:getLocation(anchor.location)
                    if not (location and location:getAttachmentName() == anchor.attachment) then
                        print("[RadArchery] lodge anchors: unbound location " .. anchor.location)
                        failed = failed + 1
                    end
                end
            end
        end
    end

    RadArchery.lodgeAnchorsReady = (failed == 0)
    print(("[RadArchery] lodge anchors: %d added, %d already existed, %d failed")
        :format(added, existed, failed))
end

-- OnGameBoot re-fires after a Lua reset; OnGameStart covers a re-entered world. Both idempotent.
if RadArchery._lodgeAnchorsHook then
    Events.OnGameBoot.Remove(RadArchery._lodgeAnchorsHook)
    Events.OnGameStart.Remove(RadArchery._lodgeAnchorsHook)
end
RadArchery._lodgeAnchorsHook = RadArchery.registerLodgeAnchors
Events.OnGameBoot.Add(RadArchery._lodgeAnchorsHook)
Events.OnGameStart.Add(RadArchery._lodgeAnchorsHook)
