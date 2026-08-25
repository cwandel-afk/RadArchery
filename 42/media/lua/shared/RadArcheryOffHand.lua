-- Who owns the off-hand slot while a bow is held, and what to do with it.
--
-- Extracted from RadArcheryNockedArrow.lua's sync() on 2026-08-25 so that the decision can be
-- tested offline (luajit tools/offhand-test.lua). It is a truth table, and the bug that prompted
-- the extraction was a MISSING ROW rather than a wrong line -- the class of defect a per-tick
-- function full of engine objects cannot be made to demonstrate.
--
-- ============================ THE BUG THIS ROW EXISTS FOR ============================
-- Reported 2026-08-25: nock a bow, go prone with Lethal Stealth installed, stand back up, and
-- the bow animates as a HANDGUN until the player re-equips it or nocks again.
--
-- LS's prone transition (LTSProneTimedAction:start, :44-45) calls removeFromHands() on BOTH hand
-- items, and its perform() (:107-119) puts each back only when RET_LTS.isHandEquippableValid
-- accepts it -- an aimed firearm, bare hands, or a WeaponPart. The bow passes. Our display arrow
-- (Type = Weapon, Ranged = FALSE, no IsAimedFirearm) does not, so **the off-hand is left empty**.
--
-- sync() had no row for that state. It re-established the vanilla two-hand grip only when the
-- off-hand still held our OWN display arrow, because it assumed this mod's code was the only
-- thing that ever emptied the slot. With the slot empty and the bow un-nocked, nothing ran, and
-- WeaponType.getWeaponType reports HANDGUN whenever inv1 ~= inv2 -- an IDENTITY check
-- (WeaponType.java:105-109), so a bow held in one hand only is not a firearm to the engine.
-- Nothing re-asserted it afterwards, which is why it persisted until an action that sets both
-- hands (re-equip, or nocking again) happened to fix it.
--
-- **A bow's resting state is the two-hand grip, and this mod must be able to recover it from an
-- off-hand emptied by ANYONE.** That is the general rule; Lethal Stealth is only the first third
-- party observed to do it.
--
-- lua/shared rather than lua/client: it is pure logic with no engine objects, the offline test
-- loads it directly, and nothing about it is client-specific.

require "RadArcheryRegistry"

-- What is in the off-hand, from this mod's point of view. The caller resolves the real items
-- into one of these four, so that everything below is a string comparison and testable.
--
--   "ours"    -- one of our display arrows
--   "bow"     -- the same object as the primary hand item: the vanilla two-hand grip
--   "empty"   -- nothing at all
--   "foreign" -- somebody else's item
RadArchery.OffHandKinds = { ours = true, bow = true, empty = true, foreign = true }

-- The slot is ours to touch unless another mod is using it. Kept as its own function because
-- sync() gates the `Weapon` override on the same question, and the two must never disagree.
function RadArchery.offHandClaimable(kind)
    return kind ~= "foreign"
end

-- Returns what should happen to the off-hand:
--
--   "claim"   -- put the wanted display arrow in it
--   "restore" -- write the primary hand item into it: the two-hand grip when a bow is held, and
--                a clear when the primary hand is empty
--   "leave"   -- do nothing, either because it is already correct or because it is not ours
--
-- `wantType` is the display arrow the bow calls for, or nil. It is only ever non-nil when a bow
-- is in the primary hand, but "claim" is gated on bowInPrimary anyway: if that ever stops being
-- true, claiming the off-hand for a non-bow must not be the failure mode.
--
-- `prone` gates ONLY the empty-off-hand row. While the archer is lying down the off-hand being
-- empty is Lethal Stealth's own doing and is harmless: the prone pose is decided by the `Weapon`
-- sentinel, not by the grip, and both "firearm" and "handgun" are equally wrong there. Grabbing
-- the slot back mid-prone would make setSecondaryHandItem write `Weapon` from
-- WeaponType.getWeaponType (IsoGameCharacter.java:4155), clobbering the sentinel, and
-- proneResync's heartbeat would not re-assert it for up to RadArchery.ProneResyncMs -- a rifle
-- prone pose for up to a second. The grip is recovered on standing up instead, which is the only
-- state it actually matters in.
function RadArchery.offHandPlan(bowInPrimary, wantType, kind, prone)
    if not RadArchery.offHandClaimable(kind) then
        return "leave"
    end

    if wantType and bowInPrimary then
        return "claim"
    end

    -- Our arrow is in the slot and is no longer wanted. Take it back even when the primary hand
    -- is empty -- especially then, or it is stranded in the off-hand of whatever is picked up
    -- next.
    if kind == "ours" then
        return "restore"
    end

    -- THE ROW THAT WAS MISSING. An empty off-hand under a bow is not "nothing to do": it is the
    -- one-handed grip the engine reads as a handgun. Re-establish the two-hand hold -- but not
    -- while prone, for the reason in the header.
    if bowInPrimary and kind == "empty" and not prone then
        return "restore"
    end

    -- kind == "bow" is already the resting state, and an empty slot under a non-bow is none of
    -- our business. Writing either every tick would be a pointless model reset.
    return "leave"
end
