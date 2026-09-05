-- Who owns the off-hand slot while a bow is held, and what to do with it. Extracted from
-- RadArcheryNockedArrow.lua so a MISSING ROW is testable offline -- which is what the 2026-08-25
-- prone-then-handgun bug turned out to be. A bow's resting state is the two-hand grip.

require "RadArcheryRegistry"

-- What is in the off-hand, resolved by the caller: "ours", "bow", "empty" or "foreign".
RadArchery.OffHandKinds = { ours = true, bow = true, empty = true, foreign = true }

-- Its own function because sync() gates the `Weapon` override on the same question.
function RadArchery.offHandClaimable(kind)
    return kind ~= "foreign"
end

-- Returns "claim", "restore" or "leave". `prone` gates ONLY the empty row (lethal-stealth.md).
function RadArchery.offHandPlan(bowInPrimary, wantType, kind, prone)
    if not RadArchery.offHandClaimable(kind) then
        return "leave"
    end

    if wantType and bowInPrimary then
        return "claim"
    end

    -- Take it back even when the primary hand is empty, or it strands in the next item's slot.
    if kind == "ours" then
        return "restore"
    end

    -- THE ROW THAT WAS MISSING: an empty off-hand under a bow is a grip the engine calls handgun.
    if bowInPrimary and kind == "empty" and not prone then
        return "restore"
    end

    -- "bow" is the resting state, and an empty slot under a non-bow is none of our business.
    return "leave"
end
