#!/usr/bin/env python3
"""Offline audit: the client's copy of a bow must spend its arrow when the shot goes.

THE BUG THIS EXISTS TO PREVENT is multiplayer-only, silent, and permanent for the session:
a bow that loses a point of condition becomes unreloadable until it leaves the hand.

The chain, verified against the installed media/lua and projectzomboid.jar:

  * ISReloadWeaponAction.onShoot wraps its subtraction in `if not isClient()` (:509-513),
    so an MP client's copy of the bow reads "still nocked" for a full round trip.

  * The same shot's condition loss runs client-side ONLY -- CombatManager
    .attackCollisionCheck is reached solely from SwipeStatePlayer.java:289, gated on
    IsoPlayer.isLocalPlayer -- and at :1186-1189 damageCheck -> reduceCondition ends in
    syncItemFields() (InventoryItem.java:4791-4794). That packet carries currentAmmoCount
    (SyncItemFieldsPacket.java:57, :127) and processServer applies it with no
    reconciliation (:520). The client's stale 1 overwrites the server's correct 0.

  * The order is deterministic rather than a race: the zombie hit packet leaves from inside
    the hit loop at CombatManager.java:1139, BEFORE the condition-loss block, so the
    server's own onShoot (network/fields/hit/Player.java:143) has already decremented by
    the time the client's packet lands.

  * Nothing corrects it -- processServer only rebroadcasts for a container with a null
    parent, i.e. the floor. RadArcheryNockAction:initVars then computes
    `MaxAmmo - currentAmmoCount` = 0 server-side and serverStart forceCompletes, forever.

lua/client/RadArcheryShotAmmo.lua closes it by putting the client's copy where the server is
about to put its own, one frame earlier, so the snapshot the condition-loss packet takes is
already right.

WHAT MAKES THIS AUDIT WORTH HAVING is the last check: it re-derives vanilla's
`if not isClient()` guard from the INSTALLED GAME rather than trusting this docstring. The
handler is a mirror, and a mirror is only correct while the thing it mirrors is unchanged --
if a future Build 42 patch decrements on the client too, the arrow would be spent twice and
the failure would look like "bows randomly un-nock themselves". Better to fail here.

Usage:  python RadArchery/tools/shot-ammo-sync-audit.py
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"
HANDLER = MEDIA / "lua" / "client" / "RadArcheryShotAmmo.lua"
REGISTRY = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"
SCRIPTS = MEDIA / "scripts" / "bows"
# The crossbow ships MaxAmmo = 1 too, and RadArcheryShotAmmo.lua serves it as a launcher.
CROSSBOW_SCRIPTS = MEDIA / "scripts" / "crossbows"
# So does the slingshot, a launcher on the bow path (slingshot.md).
SLINGSHOT_SCRIPTS = MEDIA / "scripts" / "slingshots"

PZ_CANDIDATES = [
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]

VANILLA_ONSHOOT = Path("media/lua/shared/TimedActions/ISReloadWeaponAction.lua")


def strip_comments(text):
    """Drop Lua line comments so a file that merely DESCRIBES the wiring cannot pass."""
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects, why):
    if not path.is_file():
        defects.append("{} is missing. {}".format(
            path.relative_to(ROOT).as_posix(), why))
        return None
    return strip_comments(path.read_text(encoding="utf-8"))


# --------------------------------------------------------------------------- the handler

def check_handler(defects):
    code = read(HANDLER, defects,
                "It is the whole fix: the client's copy of the bow must spend its arrow "
                "before CombatManager's condition-loss packet snapshots it.")
    if code is None:
        return

    if "Events.OnWeaponSwingHitPoint.Add" not in code:
        defects.append(
            "RadArcheryShotAmmo.lua does not register on Events.OnWeaponSwingHitPoint. That "
            "event is triggered at CombatManager.java:634, INSIDE attackCollisionCheck and "
            "ahead of the condition loss at :1188 -- which is the only reason the correction "
            "lands in time. OnPlayerAttackFinished and the mod's rising-edge anim variables "
            "are both a player-update tick too late.")

    # The deployment split is the mirror image of every other ammo mutation in the mod, and
    # inverting it is the single most likely bad edit: on the authoritative host vanilla has
    # already decremented, so running there spends the arrow twice.
    if not re.search(r"if\s+not\s+isClient\(\)\s+then\s+return\s+end", code):
        defects.append(
            "RadArcheryShotAmmo.lua has no `if not isClient() then return end` guard. Only an "
            "MP client is ever stale -- single player and a dedicated server have already run "
            "vanilla's own decrement (ISReloadWeaponAction.lua:511), so acting there spends "
            "the arrow twice. Note this guard is the OPPOSITE of RadArcheryUnequip.lua's and "
            "RadArcheryQuiverStow.lua's, which is correct: those files DECIDE something and "
            "must be the authority, this one only mirrors what the authority is computing.")

    # Launchers = bows and the crossbow: both ship MaxAmmo = 1, so both need the mirror.
    if "RadArchery.Launchers[" not in code:
        defects.append(
            "RadArcheryShotAmmo.lua does not restrict itself to RadArchery.Launchers (the bows "
            "and the crossbow). Every firearm in the game has the same divergence and survives "
            "it -- only MaxAmmo = 1 makes it fatal -- so widening this would put the mod in the "
            "middle of every gun mod's reload for nothing, and narrowing it back to "
            "RadArchery.Bows would leave the crossbow unreloadable after a condition loss.")


    if "RadArchery.ammoAfterShot" not in code:
        defects.append(
            "RadArcheryShotAmmo.lua does not call RadArchery.ammoAfterShot. The rule lives in "
            "the registry as a pure function so tools/shot-ammo-sync-test.lua can replay the "
            "whole two-host packet sequence against the REAL decision. An inline subtraction "
            "here would also drop vanilla's isRackAfterShoot and AmmoPerShoot guards.")

    if "isRackAfterShoot" not in code or "getAmmoPerShoot" not in code:
        defects.append(
            "RadArcheryShotAmmo.lua no longer feeds isRackAfterShoot()/getAmmoPerShoot() into "
            "ammoAfterShot. Those are vanilla's own guards (ISReloadWeaponAction.lua:499, :509) "
            "and dropping either makes the mirror diverge from the server it is mirroring -- a "
            "rack-after-shoot weapon is spent by ISRackFirearm instead, so decrementing it here "
            "would spend the round twice.")

    # Same trap arrow-selection-audit.py guards on the nock path, for the same two reasons.
    if re.search(r"IsoPlayer\.isLocalPlayer\s*\(", code):
        defects.append(
            "RadArcheryShotAmmo.lua uses the STATIC IsoPlayer.isLocalPlayer(x). That overload "
            "is ambiguous at the same arity on (IsoGameCharacter) and (Object) and Kahlua has "
            "already picked the wrong one twice in this mod. Use the arity-0 instance method.")

    if re.search(r"~=\s*getPlayer\s*\(\s*\)", code):
        defects.append(
            "RadArcheryShotAmmo.lua guards with `~= getPlayer()`. getPlayer() only ever returns "
            "player 0, so that silently excludes split-screen player 2. Use "
            "player:isLocalPlayer().")

    if "isUnlimitedAmmo" not in code:
        defects.append(
            "RadArcheryShotAmmo.lua does not exempt the debug unlimited-ammo cheat. Vanilla "
            "returns before its own subtraction (ISReloadWeaponAction.lua:489-491), so the "
            "server will not have decremented and neither may the mirror.")


# --------------------------------------------------------------------------- the rule

def check_registry(defects):
    code = read(REGISTRY, defects, "It owns RadArchery.ammoAfterShot.")
    if code is None:
        return

    # Anchored on the word boundary, not on the substring: `ammoAfterShotX` contains
    # `ammoAfterShot` and would otherwise satisfy this check while the handler's call site
    # resolved to nil -- which in Lua is a runtime error on the first shot, not a load error.
    if not re.search(r"function\s+RadArchery\.ammoAfterShot\s*\(", code):
        defects.append(
            "RadArcheryRegistry.lua does not define RadArchery.ammoAfterShot. It belongs in "
            "lua/shared and nowhere else: the handler is lua/client and a dedicated server "
            "never executes that, but the function is pure and is what "
            "tools/shot-ammo-sync-test.lua drives.")


# --------------------------------------------------------------------------- the severity

def check_bows_are_single_shot(defects):
    """MaxAmmo = 1 is what turns vanilla's harmless divergence into a dead bow.

    Not a style check. If a bow ever ships with a larger magazine the symptom softens into
    something far harder to recognise -- a bow that loses one arrow of capacity per condition
    point -- and whoever meets it should be pointed straight back here.
    """
    if not SCRIPTS.is_dir():
        defects.append("42/media/scripts/bows/ is missing.")
        return
    if not CROSSBOW_SCRIPTS.is_dir():
        defects.append("42/media/scripts/crossbows/ is missing.")
        return
    if not SLINGSHOT_SCRIPTS.is_dir():
        defects.append("42/media/scripts/slingshots/ is missing.")
        return

    for path in (sorted(SCRIPTS.glob("*.txt")) + sorted(CROSSBOW_SCRIPTS.glob("*.txt"))
                 + sorted(SLINGSHOT_SCRIPTS.glob("*.txt"))):
        text = strip_comments(path.read_text(encoding="utf-8"))
        match = re.search(r"\bMaxAmmo\s*=\s*(\d+)", text)
        if match is None:
            defects.append("{} declares no MaxAmmo.".format(path.name))
        elif match.group(1) != "1":
            defects.append(
                "{} declares MaxAmmo = {}. Bows and crossbows alike: the whole shot-ammo divergence "

                "(RadArcheryShotAmmo.lua) was diagnosed against MaxAmmo = 1, where the server "
                "sticking at a phantom nock blocks the reload outright. With a larger "
                "magazine it becomes a slow leak of capacity instead -- re-read that file's "
                "header before accepting this.".format(path.name, match.group(1)))


# --------------------------------------------------------------------------- vanilla itself

def check_vanilla_still_skips_the_client(defects):
    """Re-derive the guard the handler mirrors, from the installed game.

    The handler is only correct while vanilla declines to decrement on a client. If TIS ever
    changes that, this fails LOUDLY -- rather than the mod quietly spending every arrow twice.
    """
    pz = next((p for p in PZ_CANDIDATES if (p / "projectzomboid.jar").is_file()), None)
    if pz is None:
        defects.append(
            "Project Zomboid install not found, so the check that vanilla still skips the "
            "client-side ammo decrement did NOT run. That check is the reason this audit "
            "exists -- a silently-passing run here is worth nothing. Add this box's path to "
            "PZ_CANDIDATES (see dev-setup.md section 4, in the Obsidian vault).")
        return

    path = pz / VANILLA_ONSHOOT
    if not path.is_file():
        defects.append("{} not found under {}.".format(VANILLA_ONSHOOT.as_posix(), pz))
        return

    text = path.read_text(encoding="utf-8", errors="replace")
    match = re.search(r"ISReloadWeaponAction\.onShoot\s*=\s*function.*?\nend\b", text, re.S)
    if match is None:
        defects.append(
            "Could not find ISReloadWeaponAction.onShoot in the installed game. The handler "
            "mirrors that function; if it has been renamed or restructured, re-read "
            "lua/client/RadArcheryShotAmmo.lua before trusting it.")
        return

    body = match.group(0)

    if not re.search(r"if\s+not\s+isClient\(\)\s+then\s*\n\s*weapon:setCurrentAmmoCount", body):
        defects.append(
            "VANILLA HAS CHANGED. ISReloadWeaponAction.onShoot no longer guards its "
            "setCurrentAmmoCount with `if not isClient()`. RadArcheryShotAmmo.lua exists ONLY "
            "to supply the decrement vanilla skips on a client -- if vanilla now does it too, "
            "every shot spends the arrow twice and the handler must be deleted, not adjusted. "
            "Re-read that file's header and tools/shot-ammo-sync-test.lua before touching "
            "anything else.")

    if "Events.OnWeaponSwingHitPoint.Add(ISReloadWeaponAction.onShoot)" not in text:
        defects.append(
            "VANILLA HAS CHANGED. ISReloadWeaponAction.onShoot is no longer registered on "
            "OnWeaponSwingHitPoint. The mod's handler rides that same event and relies on "
            "running after vanilla's -- listener order is registration order, and mod Lua "
            "loads after the game's. Re-check the ordering before trusting the fix.")


def main():
    defects = []
    check_handler(defects)
    check_registry(defects)
    check_bows_are_single_shot(defects)
    check_vanilla_still_skips_the_client(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
