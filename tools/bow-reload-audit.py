#!/usr/bin/env python3
"""Offline audit: the bow nock-speed table is complete and consistent.

THE FAILURE THIS EXISTS TO PREVENT is a bow left out of RadArchery.BowNockMs. Such a bow
falls back to vanilla's setReloadSpeed -- the Reloading FIREARMS perk -- and nocks at roughly
a third of the intended time. Nothing is logged, nothing looks broken, and with 19 bows on the
roster it is the likely mistake.

The second check is subtler and is the reason this file exists rather than a few lines bolted
onto the retired bow-strain audit: BowNockMs and BowStrain must stay in the SAME order. Both are keyed
to draw weight, deliberately -- BowStrain's header records that keying cost to RecoilDelay,
which descends with bow quality, made the heaviest bow the cheapest to shoot, and calls that a
defect. Two tables encoding one physical property can drift apart silently. This says so.

Usage:  python RadArchery/tools/bow-reload-audit.py
"""

import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

BOWS_DIR = MEDIA / "scripts" / "bows"
# The slingshot nocks on the bow path, so it must be on the same nock table (slingshot.md).
SLINGSHOTS_DIR = MEDIA / "scripts" / "slingshots"
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"

# Constants that must exist and be positive numbers. Value ranges are asserted by
# tools/bow-reload-test.lua against the curve; this only proves they are declared and sane.
# A clip scaled outside this band stops reading as motion -- slow-motion below,
# fast-forward above.
#
# The ceiling was briefly held open at 2.8 while the curve was tuned against a 2033 ms
# clip that could only reach the fast end by running at 2.1x-2.7x. Bob_RadReload_Bow
# was re-exported at 34 frames / 1133 ms on 2026-08-27 to close exactly that gap, so
# the ceiling is back where it belongs. The clip length was chosen to centre speed 1.0
# geometrically on the curve: sqrt((slowest + blend) * (fastest + blend)). If the curve
# is retuned far enough that this check fails again, re-derive the clip length that way
# rather than widening the band -- widening it is what a debt looks like here.
SPEED_BAND = (0.5, 1.6)

# The corners of the curve. Panic is included because the slowest corner is a panicking
# novice with the heaviest bow, and that is the one most likely to fall off the bottom.
CURVE_CORNERS = (
    # (archery, panic, quiver)
    (0, 0, False), (0, 4, False), (0, 0, True),
    (10, 0, False), (10, 4, False), (10, 0, True),
)

REQUIRED_CONSTANTS = (
    "NockClipMs", "NockBlendOutMs", "NockArcheryPerLevel",
    "NockPanicPerLevel", "NockQuiverBonus", "NockFactorFloor",
)


def strip_comments(text):
    """Remove /* ... */ blocks. Only well-formed pairs, non-greedily."""
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def lua_code(text):
    """Lua source with comments removed. Block comments first, so a --[[ opener is not
    mistaken for a line comment. Every check runs against this: a 'must appear' check on raw
    text would pass on a file that merely mentions the name in prose."""
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)


def read(path, defects):
    if not path.exists():
        defects.append("{} is missing.".format(path))
        return None
    return path.read_text(encoding="utf-8")


def script_bows(script_dirs):
    """Every item name declared by a bow (or bow-like) script, across the given directories."""
    names = set()
    scripts = sorted(p for d in script_dirs for p in d.glob("*.txt"))
    for path in scripts:
        text = strip_comments(path.read_text(encoding="utf-8"))
        names.update(re.findall(r"^\s*item\s+(\w+)", text, flags=re.M))
    return names


def lua_table(text, name):
    match = re.search(r"RadArchery\.%s\s*=\s*\{(.*?)\n\}" % re.escape(name), text, flags=re.S)
    if not match:
        return None
    return {k: float(v)
            for k, v in re.findall(r"(\w+)\s*=\s*([-\d.]+)\s*,", match.group(1))}


def lua_number(text, name):
    match = re.search(r"^\s*RadArchery\.%s\s*=\s*([-\d.]+)" % re.escape(name),
                      text, flags=re.M)
    return float(match.group(1)) if match else None


def audit(registry_path, script_dirs):
    defects = []

    text = read(registry_path, defects)
    if text is None:
        return defects
    code = lua_code(text)

    nock = lua_table(code, "BowNockMs")
    if nock is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.BowNockMs is not declared.")
        return defects

    strain = lua_table(code, "BowStrain")
    if strain is None:
        defects.append("RadArcheryRegistry.lua: RadArchery.BowStrain is not declared -- "
                       "the nock ladder cannot be checked against it.")

    # ---- A. ROSTER -------------------------------------------------------
    names = script_bows(script_dirs)

    for bow in sorted(names - set(nock)):
        defects.append(
            "{} is not in RadArchery.BowNockMs. It falls back to vanilla setReloadSpeed -- "
            "the Reloading FIREARMS perk -- and nocks in roughly a third of the intended "
            "time, silently.".format(bow))
    for bow in sorted(set(nock) - names):
        defects.append(
            "RadArchery.BowNockMs holds {}, which no bow script declares.".format(bow))

    # ---- C. LADDER AGREES WITH BowStrain ---------------------------------
    # Both are keyed to draw weight. Heavier draw = more strain AND a slower nock, so ordering
    # one table must order the other. Compared pairwise rather than by sorting, so the message
    # names the two bows that disagree.
    if strain:
        shared = sorted(set(nock) & set(strain))
        for i, a in enumerate(shared):
            for b in shared[i + 1:]:
                if strain[a] == strain[b]:
                    if nock[a] != nock[b]:
                        defects.append(
                            "{} and {} carry the same BowStrain ({:.2f}) but different nock "
                            "times ({:.0f} vs {:.0f} ms). One draw weight, two answers."
                            .format(a, b, strain[a], nock[a], nock[b]))
                elif (strain[a] < strain[b]) != (nock[a] < nock[b]):
                    defects.append(
                        "{} and {} order differently in BowStrain ({:.2f} vs {:.2f}) than in "
                        "BowNockMs ({:.0f} vs {:.0f} ms). Both are keyed to draw weight; the "
                        "heavier bow must be the slower one to nock."
                        .format(a, b, strain[a], strain[b], nock[a], nock[b]))

    # ---- D. CONSTANTS ----------------------------------------------------
    for name in REQUIRED_CONSTANTS:
        value = lua_number(code, name)
        if value is None:
            defects.append("RadArcheryRegistry.lua: RadArchery.{} is not declared.".format(name))
        elif value <= 0:
            defects.append(
                "RadArchery.{} is {}, which must be positive.".format(name, value))

    # ---- E. THE FLOOR IS APPLIED, not merely declared ---------------------
    # The regex assumes the function's closing 'end' is unindented while nested ends are indented.
    body = re.search(r"function RadArchery\.bowNockMs\b.*?\nend", code, flags=re.S)
    if not body:
        defects.append("RadArcheryRegistry.lua: RadArchery.bowNockMs is not defined.")
    elif "factor < RadArchery.NockFactorFloor" not in body.group(0):
        defects.append(
            "RadArchery.bowNockMs never clamps against NockFactorFloor. The floor is "
            "declared but not applied. A zero factor makes the duration infinite and a "
            "negative one makes it negative, and emulateAnimEvent with a non-positive "
            "duration fires every server tick.")

    # ---- F. THE DERIVED SPEED STAYS WATCHABLE ----------------------------
    clip = lua_number(code, "NockClipMs")
    blend = lua_number(code, "NockBlendOutMs")
    per = lua_number(code, "NockArcheryPerLevel")
    panic_per = lua_number(code, "NockPanicPerLevel")
    quiver = lua_number(code, "NockQuiverBonus")
    floor_ = lua_number(code, "NockFactorFloor")
    if None not in (clip, blend, per, panic_per, quiver, floor_) and nock:
        lo, hi = SPEED_BAND
        # A slingshot skips the quiver corner only while bowNockMs really exempts it.
        slings = re.search(r"RadArchery\.Slingshots\s*=\s*\{(.*?)\}", code, flags=re.S)
        slings = set(re.findall(r"(\w+)\s*=\s*true", slings.group(1))) if slings else set()
        guarded = body is not None and "not RadArchery.Slingshots[bowType]" in body.group(0)
        exempt = slings if guarded else set()
        for bow, base in sorted(nock.items()):
            for archery, panic, has_quiver in CURVE_CORNERS:
                if has_quiver and bow in exempt:
                    continue
                factor = (1 + archery * per) * (1 - panic * panic_per)
                if has_quiver:
                    factor *= quiver
                factor = max(factor, floor_)
                speed = clip / (base / factor + blend)
                if not lo <= speed <= hi:
                    defects.append(
                        "{} at Archery {}, panic {}{} derives ReloadSpeed {:.2f}, outside "
                        "{:.1f}..{:.1f}. The clip is {:.0f} ms and the target {:.0f} ms; "
                        "either re-export Bob_RadReload_Bow nearer the middle of the curve "
                        "or narrow the curve.".format(
                            bow, archery, panic, " with a quiver" if has_quiver else "",
                            speed, lo, hi, clip, base / factor))
    return defects


CASES = [
    ("clip length left behind after a curve retune",
     lambda p: _sub(p, "RadArchery.NockClipMs = 1133",
                    "RadArchery.NockClipMs = 2033")),
    ("a bow dropped from the table",
     lambda p: _sub(p, "    RadHeavyCompoundBow       = 1550,\n", "")),
    ("the light compound retuned alone against BowStrain",
     lambda p: _sub(p, "RadCompoundBow            = 1486,", "RadCompoundBow            = 1350,")),
    ("the ladder inverted against BowStrain",
     lambda p: _sub(p, "RadCrudeCarvedBow         = 1368,", "RadCrudeCarvedBow         = 2000,")),
    ("a constant deleted",
     lambda p: _sub(p, "RadArchery.NockQuiverBonus = 1.15", "")),
    ("a constant set to zero",
     lambda p: _sub(p, "RadArchery.NockClipMs = 1133", "RadArchery.NockClipMs = 0")),
    ("the floor clamp removed from bowNockMs",
     lambda p: _sub(p, "if factor < RadArchery.NockFactorFloor then", "if false then")),
    ("a slingshot dropped from BowNockMs",
     lambda p: _sub(p, "    RadSlingshot              = 1118,\n", "")),
    ("the quiver bonus applied to a slingshot",
     lambda p: _sub(p, "if hasQuiver and not RadArchery.Slingshots[bowType] then",
                    "if hasQuiver then")),
]


def _sub(path, old, new):
    """Mutate a fixture, and refuse to silently do nothing.

    Every case below is anchored on a literal from the registry, and several of those
    literals are balance numbers that change. When NockClipMs went 667 -> 2033 the case
    below still named 667, str.replace found nothing, the fixture came back UNMUTATED and
    the audit passed it -- reported as a MISSED detection only because the harness checks
    that each case provokes a defect. A mutation that matches nothing is a broken test, so
    say so here rather than leaving it to be inferred from a detection that never fires.
    """
    text = path.read_text(encoding="utf-8")
    if old not in text:
        raise AssertionError(
            "negative test anchor not found in {}: {!r}. The literal it names has "
            "changed -- update the case.".format(path.name, old))
    path.write_text(text.replace(old, new), encoding="utf-8")


def _fixture():
    root = Path(tempfile.mkdtemp(prefix="radarchery-nock-"))
    shutil.copy(REGISTRY_FILE, root / "registry.lua")
    for src, name in ((BOWS_DIR, "bows"), (SLINGSHOTS_DIR, "slingshots")):
        (root / name).mkdir()
        for path in sorted(src.glob("*.txt")):
            shutil.copy(path, root / name / path.name)
    return root


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard."""
    print("negative tests (each must be detected):")
    all_ok = True
    for label, break_it in CASES:
        root = _fixture()
        try:
            dirs = [root / "bows", root / "slingshots"]
            if audit(root / "registry.lua", dirs):
                print("  {:<48} *** fixture already dirty ***".format(label))
                all_ok = False
                continue
            break_it(root / "registry.lua")
            detected = bool(audit(root / "registry.lua", dirs))
            print("  {:<48} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(REGISTRY_FILE, [BOWS_DIR, SLINGSHOTS_DIR])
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
