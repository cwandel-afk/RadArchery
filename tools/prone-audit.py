#!/usr/bin/env python3
"""Offline audit: the prone-with-a-bow feature must be wired end to end.

Every defect this catches is SILENT, and most are silent only in multiplayer or only on an
install that does not have Lethal Stealth -- which is to say, never on the machine that
shipped them:

  * A DIRECT `RET_LTS` CALL outside RadArcheryProne.lua is a hard error once per frame on
    every install WITHOUT Lethal Stealth, and cannot happen on a dev box that has it.
  * THE COMMAND MODULE OR NAME DIVERGING between the client and server halves means the arrow
    is never returned on any server, ever, with nothing in console.txt.
  * A CHANGE-GUARDED Weapon WRITE stops the heartbeat re-sending, so an observer whose engine
    recomputed Weapon locally is stuck watching a rifle forever. Invisible in single player,
    invisible to the person testing, visible only to a SECOND PLAYER WATCHING.
  * A MISSING FALLING EDGE leaves the sentinel written after standing up, so every bow node in
    the mod fails its `Weapon == firearm` gate and the archer silently reverts to vanilla.
  * A MISSING isServer() GUARD double-applies the un-nock in single player, because
    sendClientCommand LOOPS BACK there (SinglePlayerServer.java:198).

The prone POSE itself is not checked here -- tools/node-selection-audit.py owns that, by
replaying the real node comparator against every installed mod. This tool owns the wiring.

Usage:  python RadArchery/tools/prone-audit.py
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"
LUA = MEDIA / "lua"

SHARED_FILE = LUA / "shared" / "RadArcheryProne.lua"
UNNOCK_FILE = LUA / "shared" / "RadArcheryUnnock.lua"
BLOCK_FILE = LUA / "client" / "RadArcheryProneBlock.lua"
COMMAND_FILE = LUA / "server" / "RadArcheryProneCommand.lua"
NOCKED_FILE = LUA / "client" / "RadArcheryNockedArrow.lua"

# Values some node in vanilla or Lethal Stealth actually gates `Weapon` on. The sentinel must
# match none of them, or it would select a real pose instead of falling through to the
# un-gated base. "" is included deliberately: LS's aim/LTS_aim_acostado.xml gates on an empty
# m_Value, so empty is a live gate, not a null.
REAL_WEAPON_VALUES = {
    "", "firearm", "handgun", "1handed", "2handed", "heavy",
    "knife", "spear", "chainsaw", "throwing", "unarmed",
}


def strip_comments(text):
    """Drop Lua line comments so a file that merely DESCRIBES the wiring cannot pass."""
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects, why):
    if not path.is_file():
        defects.append("{} is missing. {}".format(
            path.relative_to(ROOT).as_posix(), why))
        return None
    return strip_comments(path.read_text(encoding="utf-8"))


def check_shared(defects):
    text = read(SHARED_FILE, defects,
                "It owns RadArchery.isProne and the four prone constants.")
    if text is None:
        return

    if "function RadArchery.isProne" not in text:
        defects.append("RadArcheryProne.lua does not define RadArchery.isProne.")

    # Both halves of the guard. LS builds RET_LTS incrementally with `RET_LTS = RET_LTS or {}`
    # in several files, so the table can exist while the function does not.
    if "RET_LTS == nil" not in text:
        defects.append(
            "RadArcheryProne.lua does not guard on RET_LTS being nil. Without Lethal Stealth "
            "installed that is a hard error once per frame.")
    if "RET_LTS.isPronePosition == nil" not in text:
        defects.append(
            "RadArcheryProne.lua does not guard on RET_LTS.isPronePosition being nil. LS "
            "builds RET_LTS incrementally across files, so the table can exist before the "
            "function does.")

    # Per-constant regex rather than a whitespace-normalised substring match: the substring
    # approach only tolerates the one alignment width it happens to collapse to, and silently
    # passes for any other formatting the constants are written in.
    for const, pattern, want_display in (
        ("RadArchery.ProneCommandModule",
         r'RadArchery\.ProneCommandModule\s*=\s*"RadArchery"', '"RadArchery"'),
        ("RadArchery.ProneCommandName",
         r'RadArchery\.ProneCommandName\s*=\s*"proneUnnock"', '"proneUnnock"'),
        ("RadArchery.ProneWeaponValue",
         r'RadArchery\.ProneWeaponValue\s*=\s*"radarcheryprone"', '"radarcheryprone"'),
        ("RadArchery.ProneResyncMs",
         r'RadArchery\.ProneResyncMs\s*=\s*1000', "1000"),
    ):
        if not re.search(pattern, text):
            defects.append(
                "RadArcheryProne.lua does not define {} = {}. Every handler references these "
                "by name; a changed value must change here and only here."
                .format(const, want_display))

    sentinel = re.search(r'RadArchery\.ProneWeaponValue\s*=\s*"([^"]*)"', text)
    if sentinel and sentinel.group(1) in REAL_WEAPON_VALUES:
        defects.append(
            "RadArchery.ProneWeaponValue is {!r}, which is a value real anim nodes gate on. "
            "The sentinel's entire job is to match NOTHING, so that LS's un-gated prone base "
            "wins.".format(sentinel.group(1)))


def check_no_stray_lts(defects):
    """RET_LTS may be named in exactly one file."""
    for path in sorted(LUA.rglob("*.lua")):
        if path == SHARED_FILE:
            continue
        if "RET_LTS" in strip_comments(path.read_text(encoding="utf-8")):
            defects.append(
                "{} names RET_LTS directly. Every prone question goes through "
                "RadArchery.isProne, or an install without Lethal Stealth throws once a frame "
                "-- which is invisible on a dev box that has it."
                .format(path.relative_to(ROOT).as_posix()))


def check_block(defects):
    text = read(BLOCK_FILE, defects,
                "It suppresses aiming and firing while prone with a bow.")
    if text is None:
        return

    for needed, why in (
        ("setIgnoreAimingInput",
         "aiming is not suppressed, so the shot is not blocked -- IsoGameCharacter.isAiming() "
         "short-circuits on this and IsoPlayer.java:2558 gates the ranged attack on it"),
        ("setBannedAttacking",
         "the backstop is missing. LS rewrites setIgnoreAimingInput(false) from its own "
         "handlers whenever a prone player stops moving, leaving a one-tick window"),
        ("RadArchery.isProne",
         "prone is not detected through the guarded wrapper"),
        ("RadArchery.isNocked",
         "the nocked test is not shared, so it will drift"),
        ("Events.OnPlayerUpdate.Add",
         "nothing is registered, so the file does nothing"),
    ):
        if needed not in text:
            defects.append("RadArcheryProneBlock.lua does not contain {!r}: {}."
                           .format(needed, why))

    # The falling edge. The brief's version of this check --
    #   re.search(r"setIgnoreAimingInput\s*\(\s*(false|[a-zA-Z_]\w*)\s*\)", text)
    # -- is vacuous: that alternation also matches setIgnoreAimingInput(true), since `true` is
    # itself an [a-zA-Z_]\w* token. An implementation that blocks aiming and never restores it
    # would pass. Test for both call forms the handler actually writes instead: setBlock(...,
    # true) on the rising edge and setBlock(..., false) on the falling edge.
    if "setBlock(player, true)" not in text:
        defects.append(
            "RadArcheryProneBlock.lua never calls setBlock(player, true). Aiming is never "
            "suppressed on the rising edge, so the shot is not blocked.")
    if "setBlock(player, false)" not in text:
        defects.append(
            "RadArcheryProneBlock.lua never calls setBlock(player, false). Blocking on the "
            "rising edge without restoring on the falling edge leaves the archer permanently "
            "unable to aim.")

    if "RadArchery.ProneCommandModule" not in text or "RadArchery.ProneCommandName" not in text:
        defects.append(
            "RadArcheryProneBlock.lua does not reference the shared command constants. A "
            "literal here can diverge from the server half, and the failure is silent.")
    for literal in ('"proneUnnock"', "'proneUnnock'"):
        if literal in text:
            defects.append(
                "RadArcheryProneBlock.lua spells the command name as a literal ({}). Use "
                "RadArchery.ProneCommandName.".format(literal))

    # An MP client must not create the arrow; stowArrow instanceItem()s a real one.
    if "unnockNow" in text and "isClient" not in text:
        defects.append(
            "RadArcheryProneBlock.lua calls unnockNow without an isClient() split. On an MP "
            "client that conjures an arrow the server never issued; the client must SEND and "
            "let the server mutate.")

    if "isLocalPlayer" not in text:
        defects.append(
            "RadArcheryProneBlock.lua does not restrict itself to the local player. "
            "OnPlayerUpdate is local-only in practice, but the guard is the mod's convention "
            "and split-screen player 2 depends on the arity-0 instance form.")
    if re.search(r"IsoPlayer\.isLocalPlayer\s*\(", text):
        defects.append(
            "RadArcheryProneBlock.lua uses the STATIC IsoPlayer.isLocalPlayer(x). It is "
            "overloaded at the same arity on (IsoGameCharacter) and (Object) and Kahlua's "
            "dispatch across it has already cost this mod two releases. Use the arity-0 "
            "instance method.")
    if "getPlayer()" in text:
        defects.append(
            "RadArcheryProneBlock.lua compares against getPlayer(), which only ever returns "
            "player 0 and silently excludes split-screen player 2.")


def check_command(defects):
    text = read(COMMAND_FILE, defects,
                "It applies the un-nock to the server's authoritative copy of the bow.")
    if text is None:
        return

    # The exact shape matters: lua/server IS executed on an MP client too
    # (GameLoadingState.java:150), where this must do nothing.
    if not re.search(r"if\s+not\s+isServer\(\)\s+then\s+return\s+end", text):
        defects.append(
            "RadArcheryProneCommand.lua is missing `if not isServer() then return end`. "
            "lua/server runs in ALL THREE deployments, and sendClientCommand LOOPS BACK in "
            "single player (SinglePlayerServer.java:198) -- without the guard the arrow is "
            "returned twice there.")

    if "RadArchery.ProneCommandModule" not in text or "RadArchery.ProneCommandName" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not reference the shared command constants. A "
            "literal here can diverge from the client half, and the failure is silent.")
    for literal in ('"proneUnnock"', "'proneUnnock'"):
        if literal in text:
            defects.append(
                "RadArcheryProneCommand.lua spells the command name as a literal ({}). Use "
                "RadArchery.ProneCommandName.".format(literal))

    if "RadArchery.Bows[" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not validate the bow type from the wire against "
            "RadArchery.Bows. Nothing from a client is trusted.")

    if "RadArchery.unnockNow" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not call RadArchery.unnockNow, so the server's "
            "copy of the bow keeps the arrow and the client's un-nock never sticks.")

    if "Events.OnClientCommand.Remove" not in text:
        defects.append(
            "RadArcheryProneCommand.lua does not remove its previous listener before "
            "registering. /reloadlua would then leave the old closure registered alongside the "
            "new one and return the arrow twice -- server-side only, so single-player testing "
            "would never show it.")


def extract_prone_resync(text):
    """proneResync's body, or None. Ends at the first `end` at the function's own indent."""
    start = text.find("local function proneResync(player)")
    if start < 0:
        return None
    lines = text[start:].splitlines()
    out = []
    for line in lines[1:]:
        if line.rstrip() == "end":
            return chr(10).join(out)
        out.append(line)
    return None


def classify_sentinel_writes(body):
    """Split proneResync's ProneWeaponValue writes into (unguarded, value-guarded).

    A write is value-guarded when one of the three preceding CODE lines tests the variable
    with getVariableString(...) ~= . Comment lines are skipped so that documenting a write
    never changes how it is classified.
    """
    lines = body.splitlines()
    unguarded, guarded = [], []
    for i, line in enumerate(lines):
        if "setVariable(" not in line or "ProneWeaponValue" not in line:
            continue
        seen = 0
        is_guarded = False
        for j in range(i - 1, -1, -1):
            stripped = lines[j].strip()
            if not stripped or stripped.startswith("--"):
                continue
            if "getVariableString" in stripped and "~=" in stripped:
                is_guarded = True
                break
            seen += 1
            if seen >= 3:
                break
        (guarded if is_guarded else unguarded).append(line.strip())
    return unguarded, guarded


def check_weapon_sentinel(defects):
    """The Weapon sentinel, its heartbeat, and its falling edge.

    This is the check that protects the OBSERVER, and the observer is the only party who can
    see the bug it protects against. setVariable emits a VariableSync packet on EVERY call
    when the key is registered (IsoGameCharacter.java:13070-13072), not only when the value
    changes -- so an unconditional re-send is what bounds an observer's staleness. Converting
    it back into a compare-then-set is the obvious "optimisation" for a later reader, and it
    silently reopens the hole.
    """
    text = read(NOCKED_FILE, defects,
                "It is the sole owner of the Weapon anim variable.")
    if text is None:
        return

    if "RadArchery.ProneWeaponValue" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua never writes RadArchery.ProneWeaponValue. Without the "
            "sentinel a prone archer keeps Weapon == firearm and Lethal Stealth's "
            "LTS_Idle_prone_rifle wins, which IS the reported bug.")
    if '"radarcheryprone"' in text or "'radarcheryprone'" in text:
        defects.append(
            "RadArcheryNockedArrow.lua spells the sentinel as a literal. Use "
            "RadArchery.ProneWeaponValue -- the value lives once, in RadArcheryProne.lua.")

    if "RadArchery.ProneResyncMs" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua does not use RadArchery.ProneResyncMs. The prone Weapon "
            "write must be a timed heartbeat, not a one-shot.")
    if "getTimestampMs" not in text:
        defects.append(
            "RadArcheryNockedArrow.lua does not read getTimestampMs "
            "(LuaManager.java:7870-7873). The heartbeat interval must be elapsed wall-clock "
            "milliseconds, not a frame count -- OnPlayerUpdate fires per frame, so a tick "
            "counter would make the packet rate track framerate instead of the guarantee.")

    # The sentinel is written TWICE in proneResync and the two writes have opposite
    # failure modes, so they are checked separately rather than with one blanket rule.
    #
    #   HEARTBEAT -- reached on elapsed time alone. Bounds a REMOTE observer's staleness,
    #   because setVariable emits a VariableSync packet when it is CALLED
    #   (IsoGameCharacter.java:13070-13072), not when the value changes. Guarding this one on
    #   the value stops the re-send and leaves an observer watching a rifle forever: invisible
    #   in single player, invisible to the person testing.
    #
    #   REPAIR -- guarded on the value, deliberately, and only ever ADDS writes. Bounds the
    #   LOCAL player's staleness. Added 2026-08-25: Lethal Stealth's prone timed action calls
    #   setPrimaryHandItem in its restore loop after rejecting our display arrow, which
    #   recomputes Weapon to "handgun" (a bow with an empty off-hand fails
    #   WeaponType.getWeaponType's identity test). Measured landing on the SAME FRAME as a
    #   heartbeat write, costing the full ProneResyncMs -- 59 frames of LTS_Idle_prone_handgun
    #   on Bob_AimPronePistol. Deleting the repair reopens that; the old blanket "no
    #   compare-then-set anywhere" rule would have demanded exactly that deletion.
    body = extract_prone_resync(text)
    if body is None:
        defects.append(
            "RadArcheryNockedArrow.lua has no `local function proneResync(player)` whose body "
            "this audit can read. The heartbeat and its repair cannot be checked.")
    else:
        unguarded, guarded = classify_sentinel_writes(body)
        if not unguarded:
            defects.append(
                "RadArcheryNockedArrow.lua has no UNGUARDED write of RadArchery.ProneWeaponValue "
                "in proneResync. Every write is behind a getVariableString(...) ~= test, so the "
                "periodic re-send is gone: setVariable only emits a VariableSync packet when it "
                "is CALLED, and an observer whose engine recomputed Weapon locally "
                "(IsoGameCharacter.java:4155) then watches a rifle forever. Visible only to a "
                "second player.")
        if not guarded:
            defects.append(
                "RadArcheryNockedArrow.lua has no value-guarded REPAIR write of "
                "RadArchery.ProneWeaponValue in proneResync. The heartbeat alone leaves the "
                "LOCAL player wrong for up to RadArchery.ProneResyncMs after anything recomputes "
                "Weapon -- and Lethal Stealth's own setPrimaryHandItem does exactly that, on the "
                "same frame as the heartbeat, every time you go prone with a nocked bow. "
                "Measured 2026-08-25 as 59 frames of a handgun prone pose.")

    # The heartbeat's CALL SITE must also be unconditional -- not just proneResync's body. A
    # later reader can defeat the guarantee here just as easily, arguably more easily, since
    # this line carries none of proneResync's comments, by rewriting
    #   if prone then
    #       proneResync(player)
    # into
    #   if prone and player:getVariableString(WEAPON_VAR) ~= RadArchery.ProneWeaponValue then
    #       proneResync(player)
    # which stops calling proneResync once the value already matches, silently ending the
    # periodic re-send -- the exact same hole, reopened from the other direction. Assert the
    # actual invariant (proneResync(player) is reached whenever `prone` is true, with nothing
    # else in the condition) rather than chasing one shape of violation with a second regex.
    # A comment line between the two is allowed. The invariant is that proneResync is the
    # sole UNCONDITIONAL consequent of `if prone then`, not that it is physically the next
    # line -- failing the audit for someone who explains the heartbeat is not a defect.
    if not re.search(r"if\s+prone\s+then\s*\n(?:\s*--[^\n]*\n)*\s*proneResync\(\s*player\s*\)", text):
        defects.append(
            "RadArcheryNockedArrow.lua does not call proneResync(player) as the sole, "
            "unconditional consequent of `if prone then`. A guard added at the CALL SITE "
            "(e.g. `if prone and player:getVariableString(...) ~= ... then`) defeats the "
            "heartbeat exactly as a guard inside proneResync's body would -- and is the more "
            "natural edit for a later reader to make, since it requires touching none of "
            "proneResync's comments.")

    # The falling edge. Leaving the sentinel written after standing up fails every bow node's
    # `Weapon == firearm` gate and reverts the archer to vanilla animations.
    #
    # This was a bare `"WEAPON_BOW" not in text` presence test until negative testing caught it:
    # WEAPON_BOW is ALSO used by the non-prone firearm force higher up the same function, so
    # deleting the entire falling-edge branch left the identifier defined and the check passing.
    # Disabling the branch (`elseif false then`) passed too. Assert the branch's actual shape
    # instead -- the same discipline as the call-site check above, and for the same reason.
    #
    # The gap bound keeps the match inside the branch. The only setVariable(WEAPON_VAR,
    # WEAPON_BOW) after the elseif is the one this branch owns; the other lives above it.
    if not re.search(
            r"elseif\s+proneWrittenAt\[player\]\s*~=\s*nil\s+then"
            r"[\s\S]{0,800}?proneWrittenAt\[player\]\s*=\s*nil"
            r"[\s\S]{0,800}?setVariable\(\s*WEAPON_VAR\s*,\s*WEAPON_BOW\s*\)", text):
        defects.append(
            "RadArcheryNockedArrow.lua has no working falling edge. Standing up must restore "
            "Weapon to \"firearm\", or all 19 bow nodes fail their gate and the archer silently "
            "reverts to vanilla rifle animations on their feet. The branch must test "
            "proneWrittenAt[player] ~= nil, clear it, and set WEAPON_VAR back to WEAPON_BOW -- "
            "a disabled or deleted branch leaves WEAPON_BOW defined for the non-prone force "
            "above and so cannot be caught by looking for the identifier alone.")


def check_anim_vars_documented(defects):
    """The sync-list file must name the second legal Weapon value."""
    path = LUA / "shared" / "RadArcheryAnimVars.lua"
    raw = path.read_text(encoding="utf-8") if path.is_file() else ""
    if "ProneWeaponValue" not in raw and "radarcheryprone" not in raw:
        defects.append(
            "RadArcheryAnimVars.lua does not document the prone Weapon value. That file is "
            "where the next reader looks to learn what may legally be written to Weapon, and "
            "its current text asserts the value sent is always one a remote would have "
            "computed anyway -- which this feature makes false on purpose.")


def main():
    defects = []
    check_shared(defects)
    check_no_stray_lts(defects)
    check_block(defects)
    check_command(defects)
    check_weapon_sentinel(defects)
    check_anim_vars_documented(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
