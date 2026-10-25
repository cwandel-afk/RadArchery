#!/usr/bin/env python3
"""Offline audit for RadArchery's arrow-selection and nock path.

Every defect here is silent, and three of them are silent ONLY in multiplayer -- meaning no
amount of single-player testing can find them. That asymmetry is the whole reason this file
exists: the bug it was written for shipped in v1.0 and survived because the author could not
reproduce it locally.

Checks:
  * Both timed-action classes live under 42/media/lua/shared/TimedActions/. NetTimedAction.parse
    resolves the class server-side with LuaManager.get(type) (:150); a client-only class leaves
    action = null and the reload never happens on a server. Nothing is logged.
  * Each action's derive() name matches its global name and its filename. NetTimedAction.set
    reads the type off the metatable's "Type" field (:38), which derive() sets.
  * Each action's new() parameter names match the field names it assigns. The serialiser pairs
    them BY NAME (:41-52), so a rename on one side only sends nil to the server.
  * No Lua in the mod calls setAmmoType. The dynamic rebinding is retired; reintroducing it
    restores the multiplayer bug.
  * No client or server handler guards on `~= getPlayer()`, which excludes split-screen player 2,
    and none calls the ambiguous static IsoPlayer.isLocalPlayer(x).
  * Every RadArchery.BowArrows entry's item resolves to an `item X` block in 42/media/scripts.
  * Every bow declares the same AmmoType, so no bow can restrict which arrows it accepts, and no
    bow declares a MagazineType, which would route it down vanilla's magazine path instead.
  * THE RACK DOOR IS SHUT. 'x' is bound to "Rack Firearm", which fires Events.OnPressRackButton
    -> vanilla ISRackFirearm, whose removeBullet builds the returned item from
    getAmmoType():getItemKey() (ISRackFirearm.lua:82-87). Every bow's AmmoType is permanently the
    script value radarchery:carved_arrow, so an un-intercepted rack hands back a carved arrow
    whatever is nocked. That shipped. The audit requires the interception, requires the
    removeBullet correction to live in lua/shared (rackBullet runs under `not isClient()`, and
    lua/client never executes on a dedicated server), and requires the listener swap to REMOVE
    vanilla's callback rather than merely reassign the function -- Events.Add captured the
    original value at load, so reassignment is a silent no-op.
  * Every getText key the selection module uses exists in EN/IG_UI.json.
  * THE THREE FIELD HOOKS STAY OURS, AND CANNOT CYCLE. BeginAutomaticReload, fillMenu and
    removeBullet are plain fields on shared vanilla tables, not methods resolved through a
    metatable, so a file-scope capture only wins while RadArchery happens to parse LAST.
    ModernFirearmsSystem's ReloadAmmoInBox.lua reassigns one of them with no call-through of any
    kind, so the mod that loads later silently owns tap-R for every bow -- and nothing is logged,
    because vanilla's own reload machinery ran to completion on the wrong item. All three must
    route through RadArchery.installTableHook (RadArcheryHookGuard.lua), which re-asserts on
    Events.OnGameBoot as well as Events.OnGameStart -- OnGameStart/OnLoad never fire on a
    dedicated server and removeBullet runs there -- and whose re-entrancy flag is what stops a
    foreign mod's capture of OUR wrapper, plus our own reassert, from trampolining forever.

Usage:  python tools/arrow-selection-audit.py
Exit code 0 = clean, 1 = problems found.
"""
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent

# The crossbow's three are held to the identical rules: each is rebuilt server-side by name.
ACTIONS = ["RadArcheryNockAction", "RadArcheryUnnockAction",
           "RadArcheryCrossbowCockAction", "RadArcheryCrossbowLoadAction",
           "RadArcheryCrossbowUnloadAction"]


def _read(path):
    return path.read_text(encoding="utf-8") if path.exists() else None


def _code(src):
    """Lua source with -- line comments stripped.

    The rack checks below are presence tests, and a presence test that reads comments passes on
    a file that only TALKS about the call it is supposed to make. The retired quiver audit learned this
    the same way (commit 09604be).
    """
    return "\n".join(line.split("--", 1)[0] for line in (src or "").splitlines())


def _hook_call(code, field, table):
    """(handler name, handler body) for a field routed through RadArchery.installTableHook.

    Returns (None, None) when the file does not route that field at all, and (name, None) when it
    names a handler that is not a `local function name(callThrough, ...)` the installer can call.
    """
    call = re.search(
        r'RadArchery\.installTableHook\(\s*"%s"\s*,\s*%s\s*,\s*"%s"\s*,\s*(\w+)\s*\)'
        % (re.escape(field), re.escape(table), re.escape(field)), code)
    if not call:
        return None, None
    handler = call.group(1)
    body = re.search(
        r"local function %s\(callThrough[^)]*\)(.*?)\nend" % re.escape(handler), code, re.S)
    return handler, (body.group(1) if body else None)


def _local_fn_body(code, name):
    """Body of a top-level `local function name(...)`, or None when no such function exists."""
    body = re.search(r"local function %s\([^)]*\)(.*?)\nend" % re.escape(name), code, re.S)
    return body.group(1) if body else None


def _swallow_body(code):
    """The reload hook's swallow branch: everything after its idle-bow `return vanilla` guard.

    The guard is matched on one line or across three, and the span runs to the first `end` indented
    less than the guard -- the closure's own. Returns None when either boundary cannot be found.
    """
    guard = re.search(
        r"^([ \t]*)if not \(loading or unloading\) then\s*return vanilla\(player, gun\)\s*end"
        r"[ \t]*$", code, re.M)
    if not guard:
        return None
    indent = len(guard.group(1))
    body = []
    for line in code[guard.end():].split("\n")[1:]:
        if line.strip() == "end" and len(line) - len(line.lstrip(" \t")) < indent:
            return "\n".join(body)
        body.append(line)
    return None


def audit(mod):
    problems = []

    shared_actions = mod / "42/media/lua/shared/TimedActions"
    lua_root = mod / "42/media/lua"
    scripts = mod / "42/media/scripts"

    # --- timed action classes -------------------------------------------------
    for name in ACTIONS:
        path = shared_actions / (name + ".lua")
        src = _read(path)
        if src is None:
            # A class in the wrong folder is the failure worth naming precisely, because the
            # file exists and looks fine -- it is only invisible to the server.
            stray = list(lua_root.rglob(name + ".lua"))
            if stray:
                problems.append(
                    "%s.lua is at %s -- it MUST be under lua/shared/TimedActions/ or the "
                    "server cannot resolve the class and the action silently no-ops in MP"
                    % (name, stray[0].relative_to(mod).as_posix()))
            else:
                problems.append("%s.lua is missing from lua/shared/TimedActions/" % name)
            continue

        if not re.search(r'^\s*%s\s*=\s*\w+:derive\("%s"\)' % (name, name), src, re.M):
            problems.append(
                "%s does not assign itself with derive(\"%s\") -- NetTimedAction.set reads the "
                "class name off the metatable's Type field, so a mismatch breaks MP silently"
                % (name, name))

        # Each action DEFINES complete() itself rather than inheriting it.
        #
        # Both actions are derive()s, so an undefined method resolves through the metatable AT
        # CALL TIME and lands on whatever the last-loading mod left on the base class. Gunworks
        # Framework (SWMG) wraps ISReloadWeaponAction:complete and
        # ISUnloadBulletsFromFirearm:complete with an unguarded Animations.CallAnimate, whose
        # CallSyncHandWeaponFields half does setPrimaryHandItem(nil) -> setPrimaryHandItem(weapon)
        # on EVERY ranged weapon to force a model refresh. Those synthetic hand changes fire
        # OnEquipPrimary, which RadArcheryUnequip.lua reads as the bow leaving the hand -- so the
        # arrow was un-nocked one line after being nocked. Shipped in 1.5; reproduced in single
        # player 2026-08-22 with Gunworks + Guns of Marz.
        #
        # Vanilla's own complete() is exactly `return true` on both base classes, so defining it
        # here loses nothing and ends the metatable lookup at our table for EVERY load order.
        # Deliberately a DEFINITION test, not a "captured original" test: capturing the base
        # method into a file-scope local would only work while RadArchery loads first, and would
        # re-break silently the day it did not.
        #
        # Reads comment-stripped source -- a file that merely explains the override must fail.
        if not re.search(r"^\s*function\s+%s:complete\s*\(" % name, _code(src), re.M):
            problems.append(
                "%s does not define complete() -- it would inherit it through the metatable at "
                "call time, and Gunworks (SWMG) wraps the base complete() with an unguarded "
                "hand-item swap that fires OnEquipPrimary and makes RadArcheryUnequip un-nock "
                "the arrow that was just nocked. Invisible without that mod installed."
                % name)

        m = re.search(r"function\s+%s:new\(([^)]*)\)(.*?)\nend" % name, src, re.S)
        if not m:
            problems.append("%s declares no new() -- NetTimedAction cannot serialise it" % name)
            continue

        params = [p.strip() for p in m.group(1).split(",") if p.strip()]
        body = m.group(2)
        for param in params:
            if param in ("character", "gun"):
                continue  # assigned by the base class constructor
            if not re.search(r"\bo\.%s\s*=\s*%s\b" % (re.escape(param), re.escape(param)), body):
                problems.append(
                    "%s:new takes '%s' but never assigns o.%s = %s -- NetTimedAction pairs "
                    "parameters to fields BY NAME, so nil crosses to the server"
                    % (name, param, param, param))

    # --- the retirement of the dynamic AmmoType -------------------------------
    for path in lua_root.rglob("*.lua"):
        src = _read(path)
        rel = path.relative_to(mod).as_posix()
        for line_no, line in enumerate(src.splitlines(), 1):
            code = line.split("--", 1)[0]
            if "setAmmoType" in code:
                problems.append(
                    "%s:%d calls setAmmoType -- the live AmmoType is neither synced nor saved, "
                    "so rebinding it restores the MP reload bug" % (rel, line_no))
            if re.search(r"~=\s*getPlayer\(\)", code):
                problems.append(
                    "%s:%d guards on ~= getPlayer(), which only ever returns player 0 and so "
                    "excludes split-screen player 2 -- use p.isLocalPlayer and p:isLocalPlayer()"
                    % (rel, line_no))
            if re.search(r"IsoPlayer\.isLocalPlayer\s*\(", code):
                problems.append(
                    "%s:%d calls the STATIC IsoPlayer.isLocalPlayer(x), overloaded at the same "
                    "arity on (IsoGameCharacter) and (Object) -- use the arity-0 instance method"
                    % (rel, line_no))

    # --- arrows resolve to real item scripts ----------------------------------
    registry = _read(mod / "42/media/lua/shared/RadArcheryRegistry.lua") or ""
    declared = set()
    for block in re.finditer(r"item\s+(\w+)", "\n".join(
            _read(p) or "" for p in scripts.rglob("*.txt"))):
        declared.add(block.group(1))

    arrows = re.findall(r'\bitem\s*=\s*"Base\.(\w+)"', registry)
    if not arrows:
        problems.append("could not parse any arrow item keys out of RadArcheryRegistry.lua")
    for arrow in arrows:
        if arrow not in declared:
            problems.append(
                "RadArchery.BowArrows names Base.%s but no item script declares it" % arrow)

    # The broken counterpart is what a LOST recovery roll lodges, so a missing item script does
    # not crash -- instanceItem() returns nil and the arrow silently vanishes, which is exactly
    # the pre-2026-09-19 behaviour this feature replaced. Nothing in game would say so.
    # A groundOnly row (the slingshot's marble) or a bang row (the primer, which leaves nothing)
    # is never lodged and has no twin BY DESIGN, so it is left out of the pairing -- but only
    # while its own line still says so (slingshot.md).
    broken = re.findall(r'\bbroken\s*=\s*"Base\.(\w+)"', registry)
    paired = [m for line in registry.splitlines()
              if "groundOnly = true" not in line and "bang = true" not in line
              for m in re.findall(r'\bitem\s*=\s*"Base\.(\w+)"', line)]
    if len(broken) != len(paired):
        problems.append(
            "RadArchery.BowArrows has %d arrows but %d broken counterparts -- every arrow needs "
            "a broken = \"Base.Broken...\" field" % (len(paired), len(broken)))
    for item in broken:
        if item not in declared:
            problems.append(
                "RadArchery.BowArrows names broken Base.%s but no item script declares it -- a "
                "lost roll would lodge nothing at all" % item)

    # --- bows accept every arrow ----------------------------------------------
    ammo_types = {}
    for path in (scripts / "bows").glob("*.txt"):
        src = _read(path)
        m = re.search(r"AmmoType\s*=\s*([\w:]+)\s*,", src)
        ammo_types[path.stem] = m.group(1) if m else None
        if re.search(r"MagazineType\s*=", src):
            problems.append(
                "%s declares a MagazineType, which routes it down vanilla's magazine reload "
                "path instead of the nock action" % path.name)
    distinct = {v for v in ammo_types.values()}
    if len(distinct) > 1:
        problems.append(
            "bows declare more than one AmmoType (%s) -- every bow must accept every arrow, "
            "and the type is only a tracer-config anchor now" % ", ".join(sorted(map(str, distinct))))

    # --- the rack door: pressing 'x' ------------------------------------------
    # Vanilla offers THREE ways into ISRackFirearm -- the 'x' key (Events.OnPressRackButton),
    # the inventory context menu's "Unload Round From" (ISInventoryPaneContextMenu.lua:1904-1906)
    # and the radial's CRack slice -- and all three return getAmmoType():getItemKey(). Routing
    # the key is not enough on its own, which is why the removeBullet correction is required
    # separately: it is the backstop under every door at once.
    rack_overrides = []
    rack_add = []
    rack_remove = set()
    rack_routes = set()
    rack_code = {}
    for path in lua_root.rglob("*.lua"):
        code = _code(_read(path))
        rel = path.relative_to(mod).as_posix()
        # removeBullet is installed indirectly now, so the body these checks read is the bow
        # handler RadArchery.installTableHook was handed -- see the harness section below.
        handler, body = _hook_call(code, "removeBullet", "ISRackFirearm")
        if handler:
            rack_overrides.append((rel, body or ""))
        if "Events.OnPressRackButton.Add(" in code:
            rack_add.append(rel)
            rack_code[rel] = code
            if "RadArcheryUnnockAction" in code:
                rack_routes.add(rel)
        if "Events.OnPressRackButton.Remove(" in code:
            rack_remove.add(rel)
        for line_no, line in enumerate(code.splitlines(), 1):
            if re.search(r"ISReloadWeaponAction\.OnPressRackButton\s*=", line):
                problems.append(
                    "%s:%d reassigns ISReloadWeaponAction.OnPressRackButton -- vanilla already "
                    "registered the ORIGINAL function value with Events.Add (ISReloadWeaponAction"
                    ".lua:541), so the reassignment is a silent no-op and 'x' still racks"
                    % (rel, line_no))

    if not rack_overrides:
        problems.append(
            "nothing overrides ISRackFirearm:removeBullet -- vanilla returns "
            "getAmmoType():getItemKey(), which is radarchery:carved_arrow on every bow, so "
            "racking a nocked bow hands back a carved arrow whatever was nocked")
    for rel, body in rack_overrides:
        if not rel.startswith("42/media/lua/shared/"):
            problems.append(
                "the ISRackFirearm:removeBullet override is at %s -- it MUST be under "
                "lua/shared/, because rackBullet runs under `not isClient()` and lua/client is "
                "loaded checksum-only on a dedicated server (GameServer.java:1453)" % rel)
        if "RadArchery.loadedArrow" not in body:
            problems.append(
                "%s overrides ISRackFirearm:removeBullet but never asks RadArchery.loadedArrow "
                "for the nocked arrow -- the bow's modData is the only place that knows it" % rel)
        if "getAmmoType" in body:
            problems.append(
                "%s's ISRackFirearm:removeBullet still reads getAmmoType -- that field is "
                "permanently the script value on every bow, which is the whole defect" % rel)

    if not rack_add:
        problems.append(
            "nothing registers a listener on Events.OnPressRackButton -- 'x' is bound to "
            "\"Rack Firearm\" (keyBinding.lua:84) and falls straight through to vanilla, which "
            "plays the handgun unload clip instead of UnloadBow")
    for rel in rack_add:
        if rel not in rack_remove:
            problems.append(
                "%s adds an Events.OnPressRackButton listener without removing vanilla's -- "
                "Events keeps BOTH, so 'x' would queue our un-nock AND vanilla's ISRackFirearm"
                % rel)
        if rel not in rack_routes:
            problems.append(
                "%s intercepts Events.OnPressRackButton but never names RadArcheryUnnockAction "
                "-- the interception has to route the bow somewhere or 'x' does nothing" % rel)
        if 'RadArchery.recordHookStatus("OnPressRackButton"' not in rack_code.get(rel, ""):
            problems.append(
                "%s installs the rack listener but never calls "
                'RadArchery.recordHookStatus("OnPressRackButton", ...) -- its outcome would be '
                "invisible in the unified startup report" % rel)
        if "isJammed" not in rack_code.get(rel, ""):
            problems.append(
                "%s intercepts Events.OnPressRackButton without a jammed-bow branch -- a bow "
                "jams EMPTY (checkJam runs after the shot's decrement), and then 'R' returns at "
                "BeginAutomaticReload's `if gun:isJammed()` while 'x' lands on RadArchery.unnock, "
                "which refuses an empty bow. Both keys dead-end and the jam is unclearable except "
                "through the radial. Hand a jammed bow back to vanilla's ISRackFirearm. The "
                "branch is DORMANT (JamGunChance = 0 on all 19 bows) and so reads as dead code, "
                "which is exactly why this check exists -- see item 3 of that file's header "
                "comment, and `git log` it before concluding it was removed on purpose" % rel)

    # --- the reload-button door: 'R'/gamepad RB spam mid-nock ------------------
    # checkReloading (IsoPlayer.java:3525-3539) fires OnPressReloadButton on every press-edge of
    # the reload input, keyboard AND gamepad, with no check that a nock/un-nock is already
    # running. Vanilla's own listener then clears the queue and racks whenever isLoading is
    # true (ISReloadWeaponAction.lua:378-380), and racking force-completes doing nothing on an
    # empty chamberless bow -- so a second tap of R silently kills the nock.
    reload_add = []
    reload_remove = {}
    reload_code = {}
    for path in lua_root.rglob("*.lua"):
        code = _code(_read(path))
        rel = path.relative_to(mod).as_posix()
        if "Events.OnPressReloadButton.Add(" in code:
            reload_add.append(rel)
            reload_code[rel] = code
        # By argument, not presence: the tail's own self-Remove would otherwise stand in for
        # vanilla's, and a file that only ever removes what it added would pass as swapped.
        reload_remove[rel] = set(
            re.findall(r"Events\.OnPressReloadButton\.Remove\(\s*([\w.]+)\s*\)", code))
        for line_no, line in enumerate(code.splitlines(), 1):
            if re.search(r"ISReloadWeaponAction\.OnPressReloadButton\s*=", line):
                problems.append(
                    "%s:%d reassigns ISReloadWeaponAction.OnPressReloadButton -- vanilla "
                    "already registered the ORIGINAL function value with Events.Add "
                    "(ISReloadWeaponAction.lua:540), so the reassignment is a silent no-op and "
                    "'R' still cancels a bow's nock" % (rel, line_no))

    if not reload_add:
        problems.append(
            "nothing intercepts Events.OnPressReloadButton -- checkReloading "
            "(IsoPlayer.java:3525-3539) fires it on every reload keypress with no check that a "
            "bow is already nocking, and vanilla's listener clears the queue and racks whenever "
            "isLoading is true, which force-completes doing nothing on an empty bow")
    for rel in reload_add:
        code = reload_code.get(rel, "")
        if not rel.startswith("42/media/lua/shared/"):
            problems.append(
                "the OnPressReloadButton interception is at %s -- house convention keeps every "
                "reference-swapped Events listener under lua/shared/, matching the rack door"
                % rel)
        own_adds = set(re.findall(r"Events\.OnPressReloadButton\.Add\(\s*([\w.]+)\s*\)", code))
        if not reload_remove.get(rel, set()) - own_adds:
            problems.append(
                "%s adds an Events.OnPressReloadButton listener without removing vanilla's -- "
                "Events keeps BOTH, so a bow would run vanilla's cancel-and-rack AND ours" % rel)
        if "isLoading" not in code or "isUnloading" not in code:
            problems.append(
                "%s does not check both isLoading and isUnloading -- an un-nock sets "
                "isUnloading, never isLoading, and would not be swallowed" % rel)
        if re.search(r"ISTimedActionQueue\.clear", code):
            problems.append(
                "%s calls ISTimedActionQueue.clear -- for a bow with a nock or un-nock in "
                "flight this must swallow the press, never cancel the running action" % rel)
        if "RadArchery.BowReloadAnim" not in code:
            problems.append(
                "%s never reads RadArchery.BowReloadAnim -- checkReloading stomps "
                "WeaponReloadType to the script value before this listener runs "
                "(IsoPlayer.java:3531), and nothing puts the bow's own clip back" % rel)
        if 'RadArchery.recordHookStatus("OnPressReloadButton"' not in code:
            problems.append(
                "%s installs the reload listener but never calls "
                'RadArchery.recordHookStatus("OnPressReloadButton", ...) -- its outcome would '
                "be invisible in the unified startup report" % rel)

        # Returning ends only OUR listener. Events has no "consumed" signal, so a sibling listener
        # on the same event (Hot Brass Tactical Reload's magazine-less fallback) still calls raw
        # vanilla's cancel-and-rack afterwards -- unless disableReloading is true when it runs.
        # Event.trigger runs each listener to completion before the next (Event.java:54-66), so a
        # restore inside our own function lands before any sibling looks: the block must be undone
        # by a tail Add()ed mid-dispatch, which the loop's re-read bound (Event.java:54) reaches
        # after every sibling. 1. the restore is not inline in the swallow branch.
        swallow = _swallow_body(code)
        if swallow is None:
            problems.append(
                "%s: cannot locate the reload hook's swallow branch -- expected `if not (loading "
                "or unloading) then return vanilla(player, gun) end` followed by the closure's "
                "closing `end`, so nothing can tell whether disableReloading is restored inline"
                % rel)
        elif not re.search(r"ISReloadWeaponAction\.disableReloading[ \t]*=[ \t]*true\b", swallow):
            problems.append(
                "%s's swallow branch never sets ISReloadWeaponAction.disableReloading = true -- a "
                "sibling OnPressReloadButton listener (Hot Brass Tactical Reload's magazine-less "
                "fallback) then calls raw vanilla after ours returns, clearing the queue and "
                "silently killing the nock" % rel)
        elif len(re.findall(r"ISReloadWeaponAction\.disableReloading[ \t]*=(?!=)", swallow)) > 1:
            problems.append(
                "%s restores ISReloadWeaponAction.disableReloading inline, in the swallow branch "
                "itself -- Event.trigger runs each listener to completion before the next "
                "(Event.java:54-66), so every sibling listener already sees the flag restored and "
                "the block is a silent no-op. Restore it from a tail Add()ed mid-dispatch" % rel)

        # 2. a separately-armed tail that removes itself, so it never lingers into later presses.
        tails = [name for name in own_adds if _local_fn_body(code, name) is not None]
        if len(own_adds) < 2:
            problems.append(
                "%s has only one Events.OnPressReloadButton.Add( call site -- besides the permanent "
                "hook it needs a tail Add()ed from inside the swallow branch, since only a listener "
                "appended mid-dispatch runs after every sibling (Event.java:54 re-reads its bound)"
                % rel)
        elif not any(re.search(r"Events\.OnPressReloadButton\.Remove\(\s*%s\s*\)" % re.escape(name),
                               _local_fn_body(code, name)) for name in tails):
            problems.append(
                "%s's tail OnPressReloadButton listener never removes itself -- it stays "
                "registered and re-runs its restore on every later press of R" % rel)

        # 3. a one-shot OnTick backstop, for a tail that never fires this dispatch.
        tick_adds = set(re.findall(r"Events\.OnTick\.Add\(\s*(\w+)\s*\)", code))
        if not tick_adds:
            problems.append(
                "%s arms no Events.OnTick failsafe -- if the tail never fires, disableReloading "
                "stays true and shuts vanilla's reload-press and rack-press handlers "
                "(ISReloadWeaponAction.lua:374, :395) for every firearm for the session" % rel)
        elif not any(re.search(r"Events\.OnTick\.Remove\(\s*%s\s*\)" % re.escape(name),
                               _local_fn_body(code, name) or "") for name in tick_adds):
            problems.append(
                "%s's Events.OnTick failsafe never removes itself -- it must be one-shot, not a "
                "permanent per-tick poll" % rel)

        # 4. every restore puts back the SAVED prior value, never a literal.
        restores = [rhs.strip().rstrip(";").strip() for rhs in re.findall(
            r"ISReloadWeaponAction\.disableReloading[ \t]*=(?!=)[ \t]*([^\n]*)", code)]
        restores = [rhs for rhs in restores if rhs != "true"]
        if not restores:
            problems.append(
                "%s sets ISReloadWeaponAction.disableReloading but never restores it -- the first "
                "spammed R leaves vanilla's reload-press and rack-press handlers "
                "(ISReloadWeaponAction.lua:374, :395) shut for every firearm" % rel)
        for rhs in restores:
            if rhs in ("false", "nil"):
                problems.append(
                    "%s restores ISReloadWeaponAction.disableReloading to a hardcoded `%s` -- it "
                    "must put back the saved prior value, or it clobbers the Tutorial's own "
                    "long-lived disableReloading = true (Tutorial1.lua:316)" % (rel, rhs))
            elif not re.search(r"prev", rhs, re.I):
                problems.append(
                    "%s restores ISReloadWeaponAction.disableReloading to `%s`, which is not a "
                    "saved prior value -- save it before the block and put exactly that back"
                    % (rel, rhs))

    # The gamepad-only duplicate: RB has no queue gate (ISFirearmRadialMenu.checkKey guards
    # keyboard only), so RadArchery.Select.nock can be reached a second time while a nock, an
    # un-nock, or the quiver transfer ahead of a nock is still queued.
    select_code = _code(_read(mod / "42/media/lua/client/RadArcheryArrowSelect.lua") or "")
    m = re.search(
        r"local function beginAutomaticReloadBow\(callThrough[^)]*\)(.*?)\nend",
        select_code, re.S)
    if not m or "ISTimedActionQueue.queues" not in m.group(1):
        problems.append(
            "beginAutomaticReloadBow does not check ISTimedActionQueue.queues before nocking "
            "-- gamepad RB's onJoypadButtonReleased has no queue gate (unlike keyboard's "
            "checkKey), so RB spam mid-nock/mid-unnock can queue a second RadArcheryNockAction")

    # --- the un-nock extraction: prone and unequip must share one implementation ---------------
    # There are now FOUR ways an arrow leaves a bow -- the radial/R, the rack key x, unequip,
    # and going prone -- and the last two both need the DIRECT un-nock rather than the queued
    # timed action. A second copy of this function is a second place to miss when the
    # destination rules change, and the failure is silent: the copy that was not updated
    # quietly puts arrows somewhere else.
    unnock_path = mod / "42/media/lua/shared/RadArcheryUnnock.lua"
    unnock_src = _read(unnock_path)
    if unnock_src is None:
        problems.append(
            "lua/shared/RadArcheryUnnock.lua is missing. The direct un-nock must live in "
            "lua/shared: RadArcheryProneCommand.lua calls it server-side, and lua/client is "
            "loaded checksum-only on a dedicated server (GameServer.java:1453).")
        unnock_code = ""
    else:
        unnock_code = _code(unnock_src)
        for needed, why in (
            ("function RadArchery.unnockNow",
             "the direct un-nock is not exported, so no other door can reach it"),
            ("function RadArchery.isNocked",
             "the nocked test is not exported, so each caller would re-implement it"),
            ("RadArchery.stowArrow",
             "the returned arrow does not route through the shared destination decision, so "
             "it would bypass the worn quiver"),
            ("syncHandWeaponFields",
             "the emptied bow is not pushed to the owning client, so an MP client keeps its "
             "copy at 1 and goes on drawing the off-hand arrow"),
            ("setCurrentAmmoCount(0)",
             "the ammo count is not zeroed, so the bow still reads nocked"),
        ):
            if needed not in unnock_code:
                problems.append(
                    "RadArcheryUnnock.lua does not contain %r: %s." % (needed, why))

    unequip_code = _code(_read(mod / "42/media/lua/shared/RadArcheryUnequip.lua") or "")
    if "RadArchery.unnockNow" not in unequip_code:
        problems.append(
            "RadArcheryUnequip.lua does not delegate to RadArchery.unnockNow. Two copies of "
            "the un-nock is two places to miss.")
    if "local function unnock" in unequip_code:
        problems.append(
            "RadArcheryUnequip.lua still defines its own local unnock(). It was extracted to "
            "RadArcheryUnnock.lua so the prone door shares one implementation; a re-introduced "
            "private copy will drift.")
    if 'require "RadArcheryUnnock"' not in unequip_code:
        problems.append(
            "RadArcheryUnequip.lua does not require RadArcheryUnnock. Lua file load order is "
            "not guaranteed, so an unrequired dependency is nil at call time.")

    # --- the unequip door ------------------------------------------------------
    # A bow taken out of the hand must not keep an arrow on the string. Every failure below is
    # silent, and three of them are silent only on a dedicated server.
    unequip = []
    for path in lua_root.rglob("*.lua"):
        code = _code(_read(path))
        if "Events.OnEquipPrimary.Add(" in code and (
                "setCurrentAmmoCount" in code or "RadArchery.unnockNow" in code):
            unequip.append((path.relative_to(mod).as_posix(), code))
    if not unequip:
        problems.append(
            "nothing un-nocks a bow when it leaves the primary hand -- the bow keeps "
            "getCurrentAmmoCount() == 1 across an unequip, and re-equipping it races "
            "RadArcheryNockedArrow.lua for the off-hand slot, which is how vanilla rifle "
            "animations get selected for a bow (reported 2026-08-21)")
    for rel, code in unequip:
        if not rel.startswith("42/media/lua/shared/"):
            problems.append(
                "the un-nock-on-unequip handler is at %s -- it MUST be under lua/shared/, "
                "because the ammo count belongs to the authoritative host and in multiplayer "
                "that is the SERVER, which loads lua/client checksum-only "
                "(GameServer.java:1453) and never executes it" % rel)
        if "isClient()" not in code:
            problems.append(
                "%s un-nocks on unequip without an isClient() guard -- OnEquipPrimary also "
                "fires on an MP client for REMOTE players (EquipPacket.processClient), so an "
                "unguarded handler hands somebody else's character an arrow out of our copy "
                "of the world, and desyncs our own bow from the server's" % rel)
        # The handler may now DELEGATE to RadArchery.unnockNow rather than doing the work
        # itself -- the extraction above moved stowArrow, syncHandWeaponFields and the
        # setCurrentAmmoCount(0) call into RadArcheryUnnock.lua. When it delegates, these three
        # checks must also look at the delegate's own code, or a correct extraction would fail
        # them on every run. The invariant survives one level of delegation; the extraction
        # section above independently pins the delegate's own contents.
        delegates = "RadArchery.unnockNow" in code
        combined = code + "\n" + unnock_code if delegates else code

        if "RadArchery.stowArrow" not in combined:
            problems.append(
                "%s un-nocks on unequip but does not route the arrow through "
                "RadArchery.stowArrow -- that function owns WHERE a returned arrow goes (the "
                "worn quiver, then the inventory) for all the other doors, and a fourth door "
                "with its own answer is exactly the drift this mod keeps losing releases to"
                % rel)
        if "syncHandWeaponFields" not in combined:
            problems.append(
                "%s empties the bow without calling syncHandWeaponFields -- the server's copy "
                "goes to 0 and the owning client's stays at 1, so the client keeps drawing the "
                "off-hand arrow and still thinks the bow is loaded" % rel)
        if not re.search(r"setCurrentAmmoCount\s*\(\s*0\s*\)", combined):
            problems.append(
                "%s never sets the bow's ammo count to exactly 0 -- returning the arrow while "
                "leaving the count non-zero is the reported bug with an extra arrow spent on it"
                % rel)

    # --- the prone door --------------------------------------------------------
    # The FOURTH way an arrow leaves a bow: the archer lies down. Listed here beside the other
    # three because the invariant is the same for all of them -- the arrow goes back through
    # RadArchery.stowArrow, the ammo count reaches exactly 0, and the owning client is told.
    # The prone door's own wiring (the predicate, the aim block, the sentinel) is
    # was prone-audit.py's job (retired); what belongs here is only that it is a door at all.
    prone_block_path = lua_root / "client" / "RadArcheryProneBlock.lua"
    prone_cmd_path = lua_root / "server" / "RadArcheryProneCommand.lua"
    prone_block = _code(_read(prone_block_path))
    prone_cmd = _code(_read(prone_cmd_path))

    if not prone_block or not prone_cmd:
        problems.append(
            "the prone un-nock door is missing a half -- both lua/client/RadArcheryProneBlock.lua "
            "and lua/server/RadArcheryProneCommand.lua must exist, because the client cannot "
            "mutate the bow in multiplayer and without the client half the server never learns "
            "the archer went prone")
    else:
        if "RadArchery.unnockNow" not in prone_cmd:
            problems.append(
                "RadArcheryProneCommand.lua does not route through RadArchery.unnockNow, so the "
                "prone door does not share the destination decision with the other three and an "
                "archer wearing a quiver would not get the arrow back into it")
        if "sendClientCommand" not in prone_block:
            problems.append(
                "RadArcheryProneBlock.lua never sends the command, so on a server the arrow stays "
                "on a bow the player can neither fire nor un-nock -- Lethal Stealth denies the "
                "un-nock timed action while prone, so the queued path cannot reach it either")
        # The client must not create the item: unnockNow reaches stowArrow, which instanceItem()s
        # a REAL arrow. An MP client doing that conjures an arrow the server never issued.
        if re.search(r"^\s*RadArchery\.unnockNow", prone_block, re.M) and "isClient" not in prone_block:
            problems.append(
                "RadArcheryProneBlock.lua calls RadArchery.unnockNow with no isClient() split -- "
                "on an MP client that conjures an arrow the server never issued, because "
                "unnockNow reaches stowArrow and stowArrow instanceItem()s a real one")

    # --- translation keys ------------------------------------------------------
    select = _read(mod / "42/media/lua/client/RadArcheryArrowSelect.lua") or ""
    en_path = mod / "42/media/lua/shared/Translate/EN/IG_UI.json"
    try:
        en = json.loads(_read(en_path) or "{}")
    except ValueError as exc:
        en = {}
        problems.append("EN/IG_UI.json does not parse: %s" % exc)
    for key in sorted(set(re.findall(r'getText\("(IGUI_RadArchery_\w+)"', select))):
        if key not in en:
            problems.append(
                "RadArcheryArrowSelect.lua asks for %s but EN/IG_UI.json has no such key -- "
                "getText returns the raw key in game, with no error" % key)

    # --- the shared hook-install harness ---------------------------------------
    # Hooks 1-3 are plain vanilla table fields; assignment IS the whole mechanism, so the last
    # mod to assign owns the field for the session. A frozen file-scope capture (what shipped for
    # fillMenu and removeBullet, and what BeginAutomaticReload shipped as before 2026-09-06) only
    # wins while RadArchery happens to load last. Naively generalising the OLD tap-R re-assert
    # shape onto all three opens a delegate CYCLE if a later mod captures OUR wrapper as ITS
    # "original" and we then reassert over IT -- see arrow-nocking.md.
    guard_path = mod / "42/media/lua/shared/RadArcheryHookGuard.lua"
    guard_src = _read(guard_path)
    if guard_src is None:
        problems.append(
            "42/media/lua/shared/RadArcheryHookGuard.lua is missing -- without it, every field "
            "hook is back to a frozen capture with no re-entrancy guard and no reassert")
    else:
        guard_code = _code(guard_src)
        for needed, why in (
            ("function RadArchery.installTableHook",
             "the shared installer is not exported, so nothing can route through it"),
            ("state.inFlight",
             "no re-entrancy flag -- a foreign mod that captures OUR wrapper as its own "
             "\"original\", combined with our own reassert, cycles forever on the first "
             "non-bow call and nothing in console.txt names RadArchery"),
            ("pcall(state.delegate",
             "the call-through is not pcall-guarded, so one throwing foreign mod leaves the "
             "re-entrancy flag stuck true and silently disables every later mod's own feature "
             "for the rest of the session"),
            ("Events.OnGameBoot.Add(install)",
             "OnGameStart/OnLoad never fire on a dedicated server (IngameState.enter() is never "
             "called there) -- OnGameBoot is the one point proven to fire, once, after every "
             "mod's Lua has parsed, on all three deployments, and it is required for "
             "removeBullet (shared, runs server-side)"),
            ("Events.OnGameStart.Add(install)",
             "a mod that reasserts on OnGameStart after OnGameBoot (GaelGunStore does, on both) "
             "gets no second chance to be caught on SP/MP client"),
            ("function RadArchery.recordHookStatus",
             "hook 4's install-or-refuse outcome has nowhere to report through"),
        ):
            if needed not in guard_code:
                problems.append("RadArcheryHookGuard.lua does not contain %r: %s." % (needed, why))

    field_hooks = (
        ("BeginAutomaticReload", "ISReloadWeaponAction",
         mod / "42/media/lua/client/RadArcheryArrowSelect.lua"),
        ("fillMenu", "ISFirearmRadialMenu",
         mod / "42/media/lua/client/RadArcheryArrowSelect.lua"),
        ("removeBullet", "ISRackFirearm",
         mod / "42/media/lua/shared/RadArcheryRack.lua"),
    )
    for field, table, path in field_hooks:
        src = _code(_read(path) or "")
        rel = path.relative_to(mod).as_posix()
        handler, body = _hook_call(src, field, table)
        if not handler:
            problems.append(
                "%s does not route %s.%s through RadArchery.installTableHook -- a bare or "
                "hand-rolled assignment has no re-entrancy guard and, for removeBullet "
                "specifically, no working reassert on a dedicated server at all"
                % (rel, table, field))
        elif body is None:
            problems.append(
                "%s's %s handler for %s is not a local function taking callThrough as its "
                "first parameter -- RadArchery.installTableHook cannot call through correctly"
                % (rel, handler, field))
        elif "callThrough(" not in body:
            problems.append(
                "%s's %s handler for %s never calls callThrough -- a non-bow weapon reaching "
                "this hook would get no vanilla behaviour at all instead of being delegated"
                % (rel, handler, field))

    return problems


# The smallest rack interception the audit accepts, kept as one string so the negative cases can
# break exactly one line of it at a time.
RACK_FIXTURE = """require "RadArcheryHookGuard"

local function installRackHook()
    local vanilla = ISReloadWeaponAction.OnPressRackButton
    if not vanilla then
        RadArchery.recordHookStatus("OnPressRackButton",
            "NOT installed: ISReloadWeaponAction.OnPressRackButton was not found.")
        return
    end
    Events.OnPressRackButton.Remove(vanilla)
    RadArchery._rackHook = function(player, gun, shift)
        if gun:isJammed() then return vanilla(player, gun, shift) end
        ISTimedActionQueue.add(RadArcheryUnnockAction:new(player, gun))
    end
    Events.OnPressRackButton.Add(RadArchery._rackHook)
    RadArchery.recordHookStatus("OnPressRackButton", "installed.")
end

installRackHook()

local function removeBulletBow(callThrough, self)
    if not isBow(self.gun) then
        return callThrough(self)
    end
    local arrow = RadArchery.loadedArrow(self.gun)
end

RadArchery.installTableHook("removeBullet", ISRackFirearm, "removeBullet", removeBulletBow)
"""


# The smallest reload-button interception the audit accepts.
RELOAD_FIXTURE = """require "RadArcheryHookGuard"

local function reassertBowAnim(player, gun)
    local anim = RadArchery.BowReloadAnim[gun:getType()]
    if anim then
        player:setVariable("WeaponReloadType", anim)
    end
end

RadArchery._reloadTailPending = RadArchery._reloadTailPending or false

local function reloadTail(player, gun)
    if not RadArchery._reloadTailPending then return end
    ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev
    reassertBowAnim(player, gun)
    RadArchery._reloadTailPending = false
    Events.OnPressReloadButton.Remove(reloadTail)
end

local function reloadTailFailsafe()
    Events.OnTick.Remove(reloadTailFailsafe)
    if not RadArchery._reloadTailPending then return end
    ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev
    RadArchery._reloadTailPending = false
    Events.OnPressReloadButton.Remove(reloadTail)
end

local function armReloadTail(prevDisableReloading)
    if RadArchery._reloadTailPending then return end
    RadArchery._reloadTailPrev = prevDisableReloading
    RadArchery._reloadTailPending = true
    Events.OnPressReloadButton.Add(reloadTail)
    Events.OnTick.Add(reloadTailFailsafe)
end

local function installReloadHook()
    local vanilla = ISReloadWeaponAction.OnPressReloadButton
    if not vanilla then
        RadArchery.recordHookStatus("OnPressReloadButton",
            "NOT installed: ISReloadWeaponAction.OnPressReloadButton was not found.")
        return
    end
    Events.OnPressReloadButton.Remove(vanilla)
    RadArchery._reloadHook = function(player, gun)
        if not isBow(gun) then return vanilla(player, gun) end
        local loading = player:getVariableBoolean("isLoading")
        local unloading = player:getVariableBoolean("isUnloading")
        if not (loading or unloading) then return vanilla(player, gun) end
        local prevDisableReloading = ISReloadWeaponAction.disableReloading
        ISReloadWeaponAction.disableReloading = true
        reassertBowAnim(player, gun)
        armReloadTail(prevDisableReloading)
    end
    Events.OnPressReloadButton.Add(RadArchery._reloadHook)
    RadArchery.recordHookStatus("OnPressReloadButton", "installed.")
end

installReloadHook()
"""


# The smallest shared installer the audit accepts, holding all six strings the harness check
# requires -- so one negative case can break exactly one of them at a time.
GUARD_FIXTURE = """function RadArchery.installTableHook(name, obj, field, handleBow)
    local state = { obj = obj, field = field, inFlight = false }
    local ours

    local function callThrough(...)
        if state.inFlight then
            return state.trueOriginal(...)
        end
        state.inFlight = true
        local ok, result = pcall(state.delegate, ...)
        state.inFlight = false
        if not ok then error(result, 0) end
        return result
    end

    ours = function(...)
        return handleBow(callThrough, ...)
    end

    local function install()
        local current = obj[field]
        if current == ours then return end
        if state.trueOriginal == nil then state.trueOriginal = current end
        state.delegate = current
        obj[field] = ours
    end

    install()
    Events.OnGameBoot.Add(install)
    Events.OnGameStart.Add(install)
    return install
end

function RadArchery.recordHookStatus(name, status)
    RadArchery._hookStatus[name] = status
end
"""


UNNOCK_FIXTURE = """function RadArchery.isNocked(bow)
    return bow ~= nil and bow.getCurrentAmmoCount ~= nil and bow:getCurrentAmmoCount() > 0
end

function RadArchery.unnockNow(character, bow)
    RadArchery.stowArrow(character, "Base.CarvedArrow")
    bow:setCurrentAmmoCount(0)
    syncHandWeaponFields(character, bow)
    return true
end
"""


UNEQUIP_FIXTURE = """require "RadArcheryUnnock"

local lastBow = {}
Events.OnEquipPrimary.Add(function(character, item)
    local previous = lastBow[character]
    lastBow[character] = item
    if isClient() then return end
    if previous ~= nil and RadArchery.isNocked(previous) then
        RadArchery.unnockNow(character, previous)
    end
end)
"""


# The two halves of the prone door, at the smallest shape the audit accepts. The client half
# SENDS on a client and applies directly otherwise -- unnockNow reaches stowArrow, which
# instanceItem()s a real arrow, so a client applying locally would conjure one the server never
# issued. The server half is what actually mutates the bow in multiplayer.
PRONE_BLOCK_FIXTURE = """require "RadArcheryProne"
require "RadArcheryUnnock"

local function returnArrow(player, bow)
    if isClient() then
        sendClientCommand(player, RadArchery.ProneCommandModule, RadArchery.ProneCommandName,
                          { bow = bow:getFullType() })
        return
    end
    RadArchery.unnockNow(player, bow)
end

Events.OnPlayerUpdate.Add(function(player)
    if RadArchery.isProne(player) then returnArrow(player, player:getPrimaryHandItem()) end
end)
"""


PRONE_COMMAND_FIXTURE = """require "RadArcheryProne"
require "RadArcheryUnnock"

if not isServer() then return end

RadArchery._proneCommandHook = function(module, command, player, args)
    if module ~= RadArchery.ProneCommandModule then return end
    if command ~= RadArchery.ProneCommandName then return end
    local bow = player:getPrimaryHandItem()
    if not RadArchery.isNocked(bow) then return end
    if not RadArchery.isProne(player) then return end
    RadArchery.unnockNow(player, bow)
end
Events.OnClientCommand.Remove(RadArchery._proneCommandHook)
Events.OnClientCommand.Add(RadArchery._proneCommandHook)
"""

# The two client field hooks at the smallest shape the audit accepts. Each routing is one
# literal string, so a negative case can swap a WHOLE routing for the bare field assignment this
# check exists to reject -- the shape that shipped and lost tap-R to the later-loading mod.
SELECT_FIXTURE = """require "RadArcheryHookGuard"

local function fillMenuBow(callThrough, self)
    local weapon = self:getWeapon()
    if not isBow(weapon) then
        return callThrough(self)
    end
    local t = getText("IGUI_RadArchery_Nock", "x")
end

RadArchery.installTableHook("fillMenu", ISFirearmRadialMenu, "fillMenu", fillMenuBow)

local function beginAutomaticReloadBow(callThrough, playerObj, gun)
    if not isBow(gun) then
        return callThrough(playerObj, gun)
    end
    local queue = ISTimedActionQueue.queues[playerObj]
    if queue and #queue.queue > 0 then return end
    RadArchery.Select.nock(playerObj, gun, RadArchery.Select.autoPick(playerObj, gun))
end

RadArchery.installTableHook("BeginAutomaticReload", ISReloadWeaponAction,
    "BeginAutomaticReload", beginAutomaticReloadBow)
"""


def _fixture():
    """A minimal tree that passes cleanly, for the negative tests to break."""
    root = Path(tempfile.mkdtemp())
    actions = root / "42/media/lua/shared/TimedActions"
    client = root / "42/media/lua/client"
    shared = root / "42/media/lua/shared"
    server = root / "42/media/lua/server"
    bows = root / "42/media/scripts/bows"
    ammo = root / "42/media/scripts/ammo"
    en = root / "42/media/lua/shared/Translate/EN"
    for d in (actions, client, server, shared, bows, ammo, en):
        d.mkdir(parents=True, exist_ok=True)

    (actions / "RadArcheryNockAction.lua").write_text(
        'RadArcheryNockAction = ISReloadWeaponAction:derive("RadArcheryNockAction")\n'
        "function RadArcheryNockAction:new(character, gun, arrowType)\n"
        "    local o = ISReloadWeaponAction.new(self, character, gun)\n"
        "    o.arrowType = arrowType\n"
        "    return o\n"
        "end\n"
        "function RadArcheryNockAction:complete()\n"
        "    return true\n"
        "end\n", encoding="utf-8")
    (actions / "RadArcheryUnnockAction.lua").write_text(
        'RadArcheryUnnockAction = ISUnloadBulletsFromFirearm:derive("RadArcheryUnnockAction")\n'
        "function RadArcheryUnnockAction:new(character, gun)\n"
        "    return ISUnloadBulletsFromFirearm.new(self, character, gun)\n"
        "end\n"
        "function RadArcheryUnnockAction:complete()\n"
        "    return true\n"
        "end\n", encoding="utf-8")
    (actions / "RadArcheryCrossbowCockAction.lua").write_text(
        'RadArcheryCrossbowCockAction = ISReloadWeaponAction:derive('
        '"RadArcheryCrossbowCockAction")\n'
        "function RadArcheryCrossbowCockAction:new(character, gun)\n"
        "    return ISReloadWeaponAction.new(self, character, gun)\n"
        "end\n"
        "function RadArcheryCrossbowCockAction:complete()\n"
        "    return true\n"
        "end\n", encoding="utf-8")
    (actions / "RadArcheryCrossbowLoadAction.lua").write_text(
        'RadArcheryCrossbowLoadAction = ISReloadWeaponAction:derive('
        '"RadArcheryCrossbowLoadAction")\n'
        "function RadArcheryCrossbowLoadAction:new(character, gun, boltType)\n"
        "    local o = ISReloadWeaponAction.new(self, character, gun)\n"
        "    o.boltType = boltType\n"
        "    return o\n"
        "end\n"
        "function RadArcheryCrossbowLoadAction:complete()\n"
        "    return true\n"
        "end\n", encoding="utf-8")
    (actions / "RadArcheryCrossbowUnloadAction.lua").write_text(
        'RadArcheryCrossbowUnloadAction = ISUnloadBulletsFromFirearm:derive('
        '"RadArcheryCrossbowUnloadAction")\n'
        "function RadArcheryCrossbowUnloadAction:new(character, gun)\n"
        "    return ISUnloadBulletsFromFirearm.new(self, character, gun)\n"
        "end\n"
        "function RadArcheryCrossbowUnloadAction:complete()\n"
        "    return true\n"
        "end\n", encoding="utf-8")
    (shared / "RadArcheryRegistry.lua").write_text(
        'RadArchery.BowArrows = { carved = { item = "Base.CarvedArrow",\n'
        '    broken = "Base.BrokenCarvedArrow" } }\n', encoding="utf-8")
    (client / "RadArcheryArrowSelect.lua").write_text(SELECT_FIXTURE, encoding="utf-8")
    (ammo / "CarvedArrow.txt").write_text("module Base { item CarvedArrow { } }\n", encoding="utf-8")
    (ammo / "BrokenCarvedArrow.txt").write_text(
        "module Base { item BrokenCarvedArrow { } }\n", encoding="utf-8")
    (bows / "CompoundBow.txt").write_text(
        "module Base { item CompoundBow { AmmoType = radarchery:carved_arrow, } }\n",
        encoding="utf-8")
    (en / "IG_UI.json").write_text('{"IGUI_RadArchery_Nock": "Nock %1"}', encoding="utf-8")
    (shared / "RadArcheryRack.lua").write_text(RACK_FIXTURE, encoding="utf-8")
    (shared / "RadArcheryReload.lua").write_text(RELOAD_FIXTURE, encoding="utf-8")
    (shared / "RadArcheryHookGuard.lua").write_text(GUARD_FIXTURE, encoding="utf-8")
    (shared / "RadArcheryUnnock.lua").write_text(UNNOCK_FIXTURE, encoding="utf-8")
    (shared / "RadArcheryUnequip.lua").write_text(UNEQUIP_FIXTURE, encoding="utf-8")
    (client / "RadArcheryProneBlock.lua").write_text(PRONE_BLOCK_FIXTURE, encoding="utf-8")
    (server / "RadArcheryProneCommand.lua").write_text(PRONE_COMMAND_FIXTURE, encoding="utf-8")
    return root


def _drop_ground_only_flag(root):
    """A marble row with no broken twin whose groundOnly flag was lost: it must pair again."""
    _write(root, "42/media/lua/shared/RadArcheryRegistry.lua",
           'RadArchery.BowArrows = { carved = { item = "Base.CarvedArrow",\n'
           '    broken = "Base.BrokenCarvedArrow" } }\n'
           'RadArchery.SlingshotAmmo = { marble = { item = "Base.Marble", launcher = "slingshot" } }\n')
    _write(root, "42/media/scripts/ammo/Marble.txt", "module Base { item Marble { } }\n")


def _drop_bang_flag(root):
    """A primer row with no broken twin whose bang flag was lost: it must pair again."""
    _write(root, "42/media/lua/shared/RadArcheryRegistry.lua",
           'RadArchery.BowArrows = { carved = { item = "Base.CarvedArrow",\n'
           '    broken = "Base.BrokenCarvedArrow" } }\n'
           'RadArchery.SlingshotAmmo = { primer = { item = "Base.Primer", launcher = "slingshot" } }\n')
    _write(root, "42/media/scripts/ammo/Primer.txt", "module Base { item Primer { } }\n")


# Each case takes a fresh fixture root and breaks exactly one thing in it. Every case gets its
# own tree, built and torn down inside the loop, so one case can never leave the next one dirty.
def _move_action_to_client(root):
    nock = root / "42/media/lua/shared/TimedActions/RadArcheryNockAction.lua"
    (root / "42/media/lua/client/RadArcheryNockAction.lua").write_text(
        nock.read_text(encoding="utf-8"), encoding="utf-8")
    nock.unlink()


def _move_crossbow_action_to_client(root):
    load = root / "42/media/lua/shared/TimedActions/RadArcheryCrossbowLoadAction.lua"
    (root / "42/media/lua/client/RadArcheryCrossbowLoadAction.lua").write_text(
        load.read_text(encoding="utf-8"), encoding="utf-8")
    load.unlink()


def _patch_crossbow_cock(root, old, new):
    cock = root / "42/media/lua/shared/TimedActions/RadArcheryCrossbowCockAction.lua"
    cock.write_text(cock.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _patch_nock(root, old, new):
    nock = root / "42/media/lua/shared/TimedActions/RadArcheryNockAction.lua"
    nock.write_text(nock.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _write(root, rel, text):
    (root / rel).write_text(text, encoding="utf-8")


RACK = "42/media/lua/shared/RadArcheryRack.lua"


def _patch_rack(root, old, new):
    rack = root / RACK
    rack.write_text(rack.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _move_rack_to_client(root):
    rack = root / RACK
    _write(root, "42/media/lua/client/RadArcheryRack.lua", rack.read_text(encoding="utf-8"))
    rack.unlink()


RELOAD = "42/media/lua/shared/RadArcheryReload.lua"


def _patch_reload(root, old, new):
    f = root / RELOAD
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _move_reload_to_client(root):
    f = root / RELOAD
    _write(root, "42/media/lua/client/RadArcheryReload.lua", f.read_text(encoding="utf-8"))
    f.unlink()


UNEQUIP = "42/media/lua/shared/RadArcheryUnequip.lua"
UNNOCK = "42/media/lua/shared/RadArcheryUnnock.lua"


def _patch_unequip(root, old, new):
    f = root / UNEQUIP
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _patch_unnock(root, old, new):
    f = root / UNNOCK
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _move_unequip_to_client(root):
    f = root / UNEQUIP
    _write(root, "42/media/lua/client/RadArcheryUnequip.lua", f.read_text(encoding="utf-8"))
    f.unlink()


# Each row is (label, break_it, expected). `expected` is a distinctive fragment of the defect
# the row is supposed to provoke, and negative_tests() requires THAT message rather than merely
# a non-empty defect list.
#
# The bare `bool(audit(root))` this replaced was the repo's own stated failure mode -- a passing
# run for the wrong reason -- sitting inside the harness meant to prevent it: all three door
# content checks could be disabled at once and every row still reported `detected`, because the
# extraction checks caught the same mutations first and nothing compared WHICH defect appeared.
def _patch_prone_block(root, old, new):
    f = root / "42/media/lua/client/RadArcheryProneBlock.lua"
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


GUARD = "42/media/lua/shared/RadArcheryHookGuard.lua"


def _patch_guard(root, old, new):
    f = root / GUARD
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _patch_select(root, old, new):
    f = root / "42/media/lua/client/RadArcheryArrowSelect.lua"
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


def _patch_prone_cmd(root, old, new):
    f = root / "42/media/lua/server/RadArcheryProneCommand.lua"
    f.write_text(f.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


CASES = [
    ("action class under client/ instead of shared/", _move_action_to_client,
     "MUST be under lua/shared/TimedActions/"),
    ("a crossbow action class under client/", _move_crossbow_action_to_client,
     "MUST be under lua/shared/TimedActions/"),
    ("a crossbow action loses its own complete()",
     lambda root: _patch_crossbow_cock(root, "function RadArcheryCrossbowCockAction:complete()",
                                       "function cockComplete()"),
     "RadArcheryCrossbowCockAction does not define complete()"),
    ("new() parameter renamed but field not",

     lambda root: _patch_nock(root, "(character, gun, arrowType)", "(character, gun, arrowKey)"),
     "pairs parameters to fields BY NAME"),
    ("derive() name does not match the global",
     lambda root: _patch_nock(root, 'derive("RadArcheryNockAction")', 'derive("NockAction")'),
     "reads the class name off the metatable"),
    ("a handler calls setAmmoType again",
     lambda root: _write(root, "42/media/lua/client/RadArcheryBow.lua",
                         "weapon:setAmmoType(obj)\n"),
     "calls setAmmoType"),
    ("a handler guards on ~= getPlayer()",
     lambda root: _write(root, "42/media/lua/client/RadArcheryBow.lua",
                         "if player ~= getPlayer() then return end\n"),
     "guards on ~= getPlayer()"),
    ("a handler calls the static IsoPlayer.isLocalPlayer(x)",
     lambda root: _write(root, "42/media/lua/client/RadArcheryBow.lua",
                         "if not IsoPlayer.isLocalPlayer(w) then return end\n"),
     "calls the STATIC IsoPlayer.isLocalPlayer"),
    ("an arrow has no item script",
     lambda root: (root / "42/media/scripts/ammo/CarvedArrow.txt").unlink(),
     "but no item script declares it"),
    # A distinct message from the row above: a missing BROKEN item is silent where a missing good
    # one is not, so the two must never be confusable in the audit's output.
    ("an arrow's broken counterpart has no item script",
     lambda root: (root / "42/media/scripts/ammo/BrokenCarvedArrow.txt").unlink(),
     "a lost roll would lodge nothing at all"),
    ("two bows declare different AmmoTypes",
     lambda root: _write(root, "42/media/scripts/bows/CarvedBow.txt",
                         "module Base { item CarvedBow { AmmoType = radarchery:hunting_arrow, } }\n"),
     "bows declare more than one AmmoType"),
    ("a bow declares a MagazineType",
     lambda root: _write(root, "42/media/scripts/bows/CompoundBow.txt",
                         "module Base { item CompoundBow { AmmoType = radarchery:carved_arrow,\n"
                         "MagazineType = Base.Mag, } }\n"),
     "declares a MagazineType"),
    ("a getText key is missing from EN",
     lambda root: _write(root, "42/media/lua/shared/Translate/EN/IG_UI.json", "{}"),
     "but EN/IG_UI.json has no such key"),
    ("nothing intercepts the rack button at all",
     lambda root: (root / RACK).unlink(),
     "nothing registers a listener on Events.OnPressRackButton"),
    ("the rack correction sits under lua/client", _move_rack_to_client,
     "the ISRackFirearm:removeBullet override is at"),
    ("removeBullet still reads the bow's AmmoType",
     lambda root: _patch_rack(root, "RadArchery.loadedArrow(self.gun)",
                              "self.gun:getAmmoType():getItemKey()"),
     "still reads getAmmoType"),
    ("the rack listener is added without removing vanilla's",
     lambda root: _patch_rack(root, "Events.OnPressRackButton.Remove(vanilla)", ""),
     "without removing vanilla's"),
    ("the rack listener is registered but routes nowhere",
     lambda root: _patch_rack(root, "RadArcheryUnnockAction:new(player, gun)",
                              "ISRackFirearm:new(player, gun)"),
     "never names RadArcheryUnnockAction"),
    ("the interception reassigns OnPressRackButton instead of swapping the listener",
     lambda root: _patch_rack(root, "RadArchery._rackHook = function",
                              "ISReloadWeaponAction.OnPressRackButton = function"),
     "reassigns ISReloadWeaponAction.OnPressRackButton"),
    ("the rack hook drops its jammed-bow branch",
     lambda root: _patch_rack(root, "if gun:isJammed() then return vanilla(player, gun, shift) end",
                              ""),
     "without a jammed-bow branch"),
    ("nothing un-nocks a bow when it leaves the hand",
     lambda root: (root / UNEQUIP).unlink(),
     "nothing un-nocks a bow when it leaves the primary hand"),
    ("the unequip handler sits under lua/client", _move_unequip_to_client,
     "the un-nock-on-unequip handler is at"),
    ("the unequip handler drops its isClient() guard",
     lambda root: _patch_unequip(root, "if isClient() then return end", ""),
     "without an isClient() guard"),
    # These three break the shared DELEGATE, not the unequip handler -- they were mislabelled as
    # the handler until the expectations below made it obvious which check was answering.
    ("the shared un-nock bypasses RadArchery.stowArrow",
     lambda root: _patch_unnock(root, "RadArchery.stowArrow(character,",
                                "character:getInventory():AddItem("),
     "RadArcheryUnnock.lua does not contain 'RadArchery.stowArrow'"),
    ("the shared un-nock never syncs the emptied bow",
     lambda root: _patch_unnock(root, "syncHandWeaponFields(character, bow)", ""),
     "RadArcheryUnnock.lua does not contain 'syncHandWeaponFields'"),
    ("the shared un-nock leaves the count non-zero",
     lambda root: _patch_unnock(root, "setCurrentAmmoCount(0)", "setCurrentAmmoCount(1)"),
     "RadArcheryUnnock.lua does not contain 'setCurrentAmmoCount(0)'"),
    # The delegates == False path: a handler that does the work INLINE rather than delegating is
    # still a legal shape, and the door's content checks must still hold it to the invariant.
    # Without this row that branch was unreachable from any fixture, so it could have been
    # deleted or broken with every negative test still green.
    ("the unequip handler inlines the un-nock and skips stowArrow",
     lambda root: _patch_unequip(root, "RadArchery.unnockNow(character, previous)",
                                 "previous:setCurrentAmmoCount(0)\n"
                                 "        syncHandWeaponFields(character, previous)"),
     "un-nocks on unequip but does not route the arrow through RadArchery.stowArrow"),
    ("RadArcheryUnnock.lua is missing",
     lambda root: (root / UNNOCK).unlink(),
     "lua/shared/RadArcheryUnnock.lua is missing"),
    ("RadArcheryUnnock.lua no longer exports RadArchery.unnockNow",
     lambda root: _patch_unnock(root, "function RadArchery.unnockNow",
                                "function RadArchery.doUnnockNow"),
     "does not contain 'function RadArchery.unnockNow'"),
    ("RadArcheryUnequip.lua no longer delegates to RadArchery.unnockNow",
     lambda root: _patch_unequip(root, "RadArchery.unnockNow(character, previous)",
                                 "-- removed"),
     "does not delegate to RadArchery.unnockNow"),
    ("RadArcheryUnequip.lua drops its require of RadArcheryUnnock",
     lambda root: _patch_unequip(root, 'require "RadArcheryUnnock"\n', ""),
     "does not require RadArcheryUnnock"),
    ("RadArcheryUnequip.lua keeps a private local function unnock",
     lambda root: _patch_unequip(root, 'require "RadArcheryUnnock"',
                                 'require "RadArcheryUnnock"\n\n'
                                 'local function unnock(character, bow) end'),
     "still defines its own local unnock()"),
    ("the nock action inherits complete() instead of defining it",
     lambda root: _patch_nock(root, "function RadArcheryNockAction:complete()", "local unused = 1 --"),
     "does not define complete()"),
    ("the complete() override is only described in a comment",
     lambda root: _patch_nock(root, "function RadArcheryNockAction:complete()",
                              "-- function RadArcheryNockAction:complete()"),
     "does not define complete()"),
    ("the rack correction is only described in a comment",
     lambda root: _patch_rack(root, "    local arrow = RadArchery.loadedArrow(self.gun)",
                              "    -- local arrow = RadArchery.loadedArrow(self.gun)"),
     "never asks RadArchery.loadedArrow"),
    # The prone door. Its own wiring is unaudited since 2026-09-01; these pin only that it IS a door.
    ("the prone command half is missing",
     lambda root: (root / "42/media/lua/server/RadArcheryProneCommand.lua").unlink(),
     "the prone un-nock door is missing a half"),
    ("the prone server half stops routing through unnockNow",
     lambda root: _patch_prone_cmd(root, "RadArchery.unnockNow(player, bow)",
                                   "bow:setCurrentAmmoCount(0)"),
     "does not route through RadArchery.unnockNow"),
    ("the prone client half never sends the command",
     lambda root: _patch_prone_block(root, "sendClientCommand", "noSuchCall"),
     "never sends the command"),
    ("the prone client half applies locally with no isClient() split",
     lambda root: _patch_prone_block(root, "    if isClient() then",
                                     "    RadArchery.unnockNow(player, bow)\n    if false then"),
     "no isClient() split"),
    # The shared hook-install harness. A bare field assignment is the shape that actually
    # shipped for two of these three fields -- correct in every load order except the one the
    # reporter happened to run, and, once re-asserted, the precondition for the delegate cycle.
    ("RadArcheryHookGuard.lua is missing",
     lambda root: (root / GUARD).unlink(),
     "RadArcheryHookGuard.lua is missing"),
    ("the shared installer is no longer exported",
     lambda root: _patch_guard(root, "function RadArchery.installTableHook",
                               "function RadArchery.installHook"),
     "does not contain 'function RadArchery.installTableHook'"),
    ("the installer drops its re-entrancy flag",
     lambda root: _patch_guard(root, "state.inFlight", "state.busy"),
     "does not contain 'state.inFlight'"),
    ("the call-through is no longer pcall-guarded",
     lambda root: _patch_guard(root, "pcall(state.delegate, ...)", "true, state.delegate(...)"),
     "does not contain 'pcall(state.delegate'"),
    ("the installer never re-asserts on Events.OnGameBoot",
     lambda root: _patch_guard(root, "    Events.OnGameBoot.Add(install)\n", ""),
     "does not contain 'Events.OnGameBoot.Add(install)'"),
    ("the installer never re-asserts on Events.OnGameStart",
     lambda root: _patch_guard(root, "    Events.OnGameStart.Add(install)\n", ""),
     "does not contain 'Events.OnGameStart.Add(install)'"),
    ("hook 4 has nowhere to record its outcome",
     lambda root: _patch_guard(root, "function RadArchery.recordHookStatus",
                               "function RadArchery.setHookStatus"),
     "does not contain 'function RadArchery.recordHookStatus'"),
    ("tap-R is a bare field assignment again",
     lambda root: _patch_select(
         root,
         'RadArchery.installTableHook("BeginAutomaticReload", ISReloadWeaponAction,\n'
         '    "BeginAutomaticReload", beginAutomaticReloadBow)',
         "ISReloadWeaponAction.BeginAutomaticReload = beginAutomaticReloadBow"),
     "does not route ISReloadWeaponAction.BeginAutomaticReload through"),
    ("the hold-R radial is a bare field assignment again",
     lambda root: _patch_select(
         root,
         'RadArchery.installTableHook("fillMenu", ISFirearmRadialMenu, "fillMenu", fillMenuBow)',
         "ISFirearmRadialMenu.fillMenu = fillMenuBow"),
     "does not route ISFirearmRadialMenu.fillMenu through"),
    ("removeBullet is a bare field assignment again",
     lambda root: _patch_rack(
         root,
         'RadArchery.installTableHook("removeBullet", ISRackFirearm, "removeBullet", '
         "removeBulletBow)",
         "ISRackFirearm.removeBullet = removeBulletBow"),
     "does not route ISRackFirearm.removeBullet through"),
    ("a bow handler no longer takes callThrough first",
     lambda root: _patch_select(root, "local function fillMenuBow(callThrough, self)",
                                "local function fillMenuBow(self)"),
     "is not a local function taking callThrough as its first parameter"),
    ("a bow handler never calls callThrough",
     lambda root: _patch_rack(root, "        return callThrough(self)", "        return nil"),
     "never calls callThrough"),
    ("the rack listener is installed without recording its outcome",
     lambda root: _patch_rack(root, 'RadArchery.recordHookStatus("OnPressRackButton"',
                              'RadArchery.noteHookStatus("OnPressRackButton"'),
     "never calls RadArchery.recordHookStatus"),
    ("nothing intercepts the reload button at all",
     lambda root: (root / RELOAD).unlink(),
     "nothing intercepts Events.OnPressReloadButton"),
    ("the reload interception sits under lua/client", _move_reload_to_client,
     "house convention keeps every reference-swapped Events listener under lua/shared"),
    ("the reload listener is added without removing vanilla's",
     lambda root: _patch_reload(root, "Events.OnPressReloadButton.Remove(vanilla)", ""),
     "without removing vanilla's"),
    ("the reload hook only checks isLoading, not isUnloading",
     lambda root: _patch_reload(
         root,
         'local unloading = player:getVariableBoolean("isUnloading")\n'
         '        if not (loading or unloading) then return vanilla(player, gun) end',
         "if not loading then return vanilla(player, gun) end"),
     "does not check both isLoading and isUnloading"),
    ("the reload hook still clears the queue for a bow",
     lambda root: _patch_reload(
         root,
         "if not (loading or unloading) then return vanilla(player, gun) end",
         "if not (loading or unloading) then return vanilla(player, gun) end\n"
         "        ISTimedActionQueue.clear(player)"),
     "calls ISTimedActionQueue.clear"),
    ("the reload hook never reasserts the bow's own clip",
     lambda root: _patch_reload(root, "RadArchery.BowReloadAnim[gun:getType()]",
                                "gun:getWeaponReloadType()"),
     "never reads RadArchery.BowReloadAnim"),
    ("the reload listener is installed without recording its outcome",
     lambda root: _patch_reload(root, 'RadArchery.recordHookStatus("OnPressReloadButton"',
                                'RadArchery.noteHookStatus("OnPressReloadButton"'),
     "invisible in the unified startup report"),
    ("the reload hook restores disableReloading inline, not from a tail",
     lambda root: _patch_reload(root, "        armReloadTail(prevDisableReloading)\n",
                                "        ISReloadWeaponAction.disableReloading = "
                                "prevDisableReloading\n"),
     "restores ISReloadWeaponAction.disableReloading inline"),
    ("the swallow branch never sets disableReloading",
     lambda root: _patch_reload(root, "        ISReloadWeaponAction.disableReloading = true\n", ""),
     "never sets ISReloadWeaponAction.disableReloading = true"),
    ("the swallow branch arms no tail listener",
     lambda root: _patch_reload(root, "    Events.OnPressReloadButton.Add(reloadTail)\n", ""),
     "has only one Events.OnPressReloadButton.Add( call site"),
    ("the tail listener never removes itself",
     lambda root: _patch_reload(
         root,
         "    reassertBowAnim(player, gun)\n"
         "    RadArchery._reloadTailPending = false\n"
         "    Events.OnPressReloadButton.Remove(reloadTail)\n",
         "    reassertBowAnim(player, gun)\n"
         "    RadArchery._reloadTailPending = false\n"),
     "tail OnPressReloadButton listener never removes itself"),
    ("the tail has no OnTick failsafe",
     lambda root: _patch_reload(root, "    Events.OnTick.Add(reloadTailFailsafe)\n", ""),
     "arms no Events.OnTick failsafe"),
    ("the OnTick failsafe never removes itself",
     lambda root: _patch_reload(root, "    Events.OnTick.Remove(reloadTailFailsafe)\n", ""),
     "Events.OnTick failsafe never removes itself"),
    ("the restore hardcodes false",
     lambda root: _patch_reload(
         root, "ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev",
         "ISReloadWeaponAction.disableReloading = false"),
     "restores ISReloadWeaponAction.disableReloading to a hardcoded `false`"),
    ("the restore hardcodes nil",
     lambda root: _patch_reload(
         root, "ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev",
         "ISReloadWeaponAction.disableReloading = nil"),
     "restores ISReloadWeaponAction.disableReloading to a hardcoded `nil`"),
    ("the restore puts back something other than the saved value",
     lambda root: _patch_reload(
         root, "ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev",
         "ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPending"),
     "which is not a saved prior value"),
    ("disableReloading is set but never restored",
     lambda root: _patch_reload(
         root, "    ISReloadWeaponAction.disableReloading = RadArchery._reloadTailPrev\n", ""),
     "sets ISReloadWeaponAction.disableReloading but never restores it"),
    ("a ground-only row losing its flag while still having no broken twin",
     _drop_ground_only_flag,
     "broken counterparts"),
    ("a bang row losing its flag while still having no broken twin",
     _drop_bang_flag,
     "broken counterparts"),
    ("beginAutomaticReloadBow drops its queue gate against gamepad RB spam",
     lambda root: _patch_select(
         root,
         "local queue = ISTimedActionQueue.queues[playerObj]\n"
         "    if queue and #queue.queue > 0 then return end\n", ""),
     "does not check ISTimedActionQueue.queues before nocking"),
]


def negative_tests():
    print("negative tests:")

    root = _fixture()
    try:
        baseline = audit(root)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    if baseline:
        print("  *** the known-good fixture already fails: {}".format(baseline))
        return False
    print("  {:<52} {}".format("known-good tree passes", "ok"))

    all_ok = True
    for label, break_it, expected in CASES:
        root = _fixture()
        try:
            break_it(root)
            problems = audit(root)
        finally:
            shutil.rmtree(root, ignore_errors=True)
        # Require the defect this row exists to provoke, not merely SOME defect. A row reporting
        # `detected` because an unrelated check fired is a green light over a broken one.
        hit = [x for x in problems if expected in x]
        if hit:
            verdict = "detected"
        elif problems:
            verdict = "*** WRONG DEFECT *** (wanted {!r}, got {!r})".format(
                expected, problems[0][:90])
        else:
            verdict = "*** MISSED ***"
        print("  {:<52} {}".format(label, verdict))
        all_ok = all_ok and bool(hit)
    return all_ok


def main():
    defects = audit(MOD)
    for defect in defects:
        print(defect)

    negatives_ok = negative_tests()

    print("")
    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    if not negatives_ok:
        print("FAIL the audit failed to detect a defect it is supposed to catch")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
