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


def script_bows(defects):
    """Every item name declared by a bow script."""
    names = set()
    scripts = sorted(BOWS_DIR.glob("*.txt"))
    if not scripts:
        defects.append("{} contains no bow scripts.".format(BOWS_DIR))
        return names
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
    names = set()
    for path in sorted(bows_dir.glob("*.txt")):
        body = strip_comments(path.read_text(encoding="utf-8"))
        names.update(re.findall(r"^\s*item\s+(\w+)", body, flags=re.M))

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
    body = re.search(r"function RadArchery\.bowNockMs\b.*?\nend", code, flags=re.S)
    if not body:
        defects.append("RadArcheryRegistry.lua: RadArchery.bowNockMs is not defined.")
    elif "factor < RadArchery.NockFactorFloor" not in body.group(0):
        defects.append(
            "RadArchery.bowNockMs never reads NockFactorFloor. A zero factor makes the "
            "duration infinite and a negative one makes it negative, and emulateAnimEvent "
            "with a non-positive duration fires every server tick.")

    return defects


CASES = [
    ("a bow dropped from the table",
     lambda p: _sub(p, "    CompoundBowHeavyPink   = 2500,\n", "")),
    ("one colour retuned on its own",
     lambda p: _sub(p, "CompoundBowBlue        = 2290,", "CompoundBowBlue        = 2100,")),
    ("the ladder inverted against BowStrain",
     lambda p: _sub(p, "CrudeCarvedBow         = 1900,", "CrudeCarvedBow         = 2600,")),
    ("a constant deleted",
     lambda p: _sub(p, "RadArchery.NockQuiverBonus = 1.15", "")),
    ("a constant set to zero",
     lambda p: _sub(p, "RadArchery.NockClipMs = 667", "RadArchery.NockClipMs = 0")),
    ("the floor clamp removed from bowNockMs",
     lambda p: _sub(p, "if factor < RadArchery.NockFactorFloor then", "if false then")),
]


def _sub(path, old, new):
    path.write_text(path.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")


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
