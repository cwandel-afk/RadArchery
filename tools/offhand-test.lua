-- Offline unit test for RadArchery.offHandPlan -- who owns the off-hand slot, and what to do
-- with it.
--
--   luajit tools/offhand-test.lua
--
-- This exists because the decision it covers is a TRUTH TABLE, and the bug that prompted it was
-- a missing row rather than a wrong line. Reported 2026-08-25: nock a bow, go prone, stand back
-- up, and the bow animates as a HANDGUN until you re-equip it or nock again.
--
-- Root cause: Lethal Stealth's prone transition (LTSProneTimedAction:start) calls
-- removeFromHands() on BOTH hand items, and its perform() puts each back only if
-- RET_LTS.isHandEquippableValid says so -- an aimed firearm, bare hands, or a WeaponPart. The
-- bow passes. Our off-hand display arrow (Type = Weapon, Ranged = FALSE, no IsAimedFirearm)
-- does not, so the off-hand is left EMPTY.
--
-- RadArcheryNockedArrow.lua then had no row for "a bow is in the primary hand and the off-hand
-- is empty": it re-established the vanilla two-hand grip only when the off-hand still held our
-- OWN display arrow. With the slot empty and the bow un-nocked it did nothing, forever, and
-- WeaponType.getWeaponType returns HANDGUN whenever inv1 ~= inv2 -- an IDENTITY check
-- (WeaponType.java:105-109). Only re-equipping (the engine sets both hands for a two-hand
-- weapon) or nocking again cleared it.
--
-- The lesson generalises past Lethal Stealth: the off-hand can be emptied by ANY third party,
-- and this mod must be able to recover the grip from that state rather than assuming its own
-- code is the only thing that ever touches the slot.

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

require "RadArcheryOffHand"

local failures = 0

local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-58s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-58s ok", label))
    end
end

local ARROW = "Base.NockedArrowCarved"

-- (bowInPrimary, wantType, secondaryKind) -> plan, with prone false unless stated
local function plan(bow, want, kind)
    return RadArchery.offHandPlan(bow, want, kind, false)
end

local function planProne(bow, want, kind)
    return RadArchery.offHandPlan(bow, want, kind, true)
end

print("A bow is in the primary hand and it WANTS a display arrow:")
check("off-hand already ours          -> claim", plan(true, ARROW, "ours"), "claim")
check("off-hand holds the bow         -> claim", plan(true, ARROW, "bow"), "claim")
check("off-hand empty                 -> claim", plan(true, ARROW, "empty"), "claim")
check("off-hand foreign               -> leave", plan(true, ARROW, "foreign"), "leave")

print("A bow is in the primary hand and it wants NO display arrow:")
check("off-hand ours                  -> restore", plan(true, nil, "ours"), "restore")
check("off-hand already the bow       -> leave", plan(true, nil, "bow"), "leave")
-- THE REGRESSION ROW. Empty is not "nothing to do": the vanilla two-hand grip is the resting
-- state for a bow, and without it the bow reads as a handgun to WeaponType.getWeaponType.
check("off-hand EMPTY                 -> restore", plan(true, nil, "empty"), "restore")
check("off-hand foreign               -> leave", plan(true, nil, "foreign"), "leave")

print("No bow in the primary hand (unequipped, or something else entirely):")
-- Our display arrow must still be taken back, or it is stranded in the off-hand of whatever the
-- player is now holding. This is the case that made the branch `elseif ours` in the first place.
check("off-hand ours                  -> restore", plan(false, nil, "ours"), "restore")
check("off-hand empty                 -> leave", plan(false, nil, "empty"), "leave")
check("off-hand foreign               -> leave", plan(false, nil, "foreign"), "leave")
check("off-hand mirrors primary       -> leave", plan(false, nil, "bow"), "leave")

print("A wanted type without a bow cannot claim:")
-- wantType is only ever derived from a bow in the primary hand, so this is a defensive row: if
-- that ever stops being true, claiming the off-hand for a non-bow must not be the failure mode.
check("wantType but no bow, ours      -> restore", plan(false, ARROW, "ours"), "restore")
check("wantType but no bow, empty     -> leave", plan(false, ARROW, "empty"), "leave")

print("Prone gates ONLY the empty-off-hand row:")
-- Lethal Stealth empties the off-hand for its prone transition and will not put a non-firearm
-- back. Grabbing the slot mid-prone would make setSecondaryHandItem rewrite `Weapon` from
-- WeaponType.getWeaponType, clobbering the prone sentinel, and the heartbeat would not re-assert
-- it for up to RadArchery.ProneResyncMs -- a rifle prone pose for up to a second. The grip is
-- recovered on standing up, which is the only state it matters in.
check("prone, bow, off-hand empty     -> leave", planProne(true, nil, "empty"), "leave")
check("STANDING, bow, off-hand empty  -> restore", plan(true, nil, "empty"), "restore")
-- Every other row is unchanged by prone: the display arrow is still claimed and still taken back
-- while lying down, exactly as before this gate existed.
check("prone, bow, wants arrow        -> claim", planProne(true, ARROW, "empty"), "claim")
check("prone, off-hand ours, none wanted -> restore", planProne(true, nil, "ours"), "restore")
check("prone, off-hand foreign        -> leave", planProne(true, nil, "foreign"), "leave")
check("prone, off-hand already bow    -> leave", planProne(true, nil, "bow"), "leave")

print("Claimability is exactly 'not foreign':")
check("ours is claimable", RadArchery.offHandClaimable("ours"), true)
check("bow is claimable", RadArchery.offHandClaimable("bow"), true)
check("empty is claimable", RadArchery.offHandClaimable("empty"), true)
check("foreign is NOT claimable", RadArchery.offHandClaimable("foreign"), false)

print("")
if failures > 0 then
    print(string.format("FAIL %d check(s)", failures))
    os.exit(1)
end
print("OK")
