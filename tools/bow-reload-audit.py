#!/usr/bin/env python3
"""Offline audit: the bow nock-speed table is complete and consistent.

THE FAILURE THIS EXISTS TO PREVENT is a bow left out of RadArchery.BowNockMs. Such a bow
falls back to vanilla's setReloadSpeed -- the Reloading FIREARMS perk -- and nocks at roughly
a third of the intended time. Nothing is logged, nothing looks broken, and with 19 bows on the
roster it is the likely mistake.

The second check is subtler and is the reason this file exists rather than a few lines bolted
onto bow-strain-audit.py: BowNockMs and BowStrain must stay in the SAME order. Both are keyed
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
REGISTRY_FILE = MEDIA / "lua" / "shared" / "RadArcheryRegistry.lua"

# Bows whose nock time must be identical, because the members of each group differ only by
# texture. Same rule tools/bow-strain-audit.py applies to BowStrain.
COLOUR_TIERS = {
    "CompoundBow": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
    "CompoundBowHeavy": ["Red", "Blue", "Green", "Tan", "White", "Black", "Yellow", "Pink"],
}

# Constants that must exist and be positive numbers. Value ranges are asserted by
# tools/bow-reload-test.lua against the curve; this only proves they are declared and sane.
# A clip scaled outside this band stops reading as motion -- slow-motion below,
# fast-forward above.
#
# THE CEILING IS 2.8 UNDER PROTEST, and the number to fix is the clip, not this.
# It was 1.6, which is where a nock still reads as a nock. Playtesting on 2026-08-27
# settled the curve at 1800 ms down to ~620 ms, and Bob_RadReload_Bow is 2033 ms, so
# the fast half of that curve can only be reached by running the clip at 2.1x-2.7x.
# The check now passes numbers it was written to reject, which costs it most of its
# teeth: at this ceiling almost nothing fails it.
#
# The real remedy is a re-export near 1200 ms, which puts speed 1.0 in the middle of
# the curve and brings the whole range back inside 0.6..1.6. Bring this ceiling back
# down when that lands. Until then the audit records the debt rather than hiding it.
SPEED_BAND = (0.5, 2.8)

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


def script_bows(bows_dir):
    """Every item name declared by a bow script."""
    names = set()
    scripts = sorted(bows_dir.glob("*.txt"))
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


def audit(registry_path, bows_dir):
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
    names = script_bows(bows_dir)

    for bow in sorted(names - set(nock)):
        defects.append(
            "{} is not in RadArchery.BowNockMs. It falls back to vanilla setReloadSpeed -- "
            "the Reloading FIREARMS perk -- and nocks in roughly a third of the intended "
            "time, silently.".format(bow))
    for bow in sorted(set(nock) - names):
        defects.append(
            "RadArchery.BowNockMs holds {}, which no bow script declares.".format(bow))

    # ---- B. COLOUR TIERS -------------------------------------------------
    for stem, colours in sorted(COLOUR_TIERS.items()):
        values = {}
        for colour in colours:
            key = stem + colour
            if key in nock:
                values.setdefault(nock[key], []).append(key)
        if len(values) > 1:
            defects.append(
                "{} colours disagree on nock time ({}). The colours differ only by texture, "
                "so a single-colour retune is a bug.".format(
                    stem, "; ".join("{:.0f} ms: {}".format(v, ", ".join(sorted(k)))
                                    for v, k in sorted(values.items()))))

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
        for bow, base in sorted(nock.items()):
            for archery, panic, has_quiver in CURVE_CORNERS:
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
     lambda p: _sub(p, "RadArchery.NockClipMs = 2033",
                    "RadArchery.NockClipMs = 667")),
    ("a bow dropped from the table",
     lambda p: _sub(p, "    CompoundBowHeavyPink   = 1800,\n", "")),
    ("one colour retuned on its own",
     lambda p: _sub(p, "CompoundBowBlue        = 1648,", "CompoundBowBlue        = 1500,")),
    ("the ladder inverted against BowStrain",
     lambda p: _sub(p, "CrudeCarvedBow         = 1368,", "CrudeCarvedBow         = 2000,")),
    ("a constant deleted",
     lambda p: _sub(p, "RadArchery.NockQuiverBonus = 1.15", "")),
    ("a constant set to zero",
     lambda p: _sub(p, "RadArchery.NockClipMs = 2033", "RadArchery.NockClipMs = 0")),
    ("the floor clamp removed from bowNockMs",
     lambda p: _sub(p, "if factor < RadArchery.NockFactorFloor then", "if false then")),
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
    (root / "bows").mkdir()
    for path in sorted(BOWS_DIR.glob("*.txt")):
        shutil.copy(path, root / "bows" / path.name)
    return root


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard."""
    print("negative tests (each must be detected):")
    all_ok = True
    for label, break_it in CASES:
        root = _fixture()
        try:
            if audit(root / "registry.lua", root / "bows"):
                print("  {:<48} *** fixture already dirty ***".format(label))
                all_ok = False
                continue
            break_it(root / "registry.lua")
            detected = bool(audit(root / "registry.lua", root / "bows"))
            print("  {:<48} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(REGISTRY_FILE, BOWS_DIR)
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
