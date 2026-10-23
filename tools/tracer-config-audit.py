#!/usr/bin/env python3
"""Audit that every custom AmmoType has a bullet-tracer config registered.

The failure this catches is a HARD CRASH, and nothing warns you about it beforehand.

Every ranged shot runs CombatManager.fireWeapon -> addTracerEffect ->
IsoBulletTracerEffects.createEffect, which looks the firing weapon's AmmoType up in
isoBulletTracerEffectsConfigOptionsHashMap and dereferences the result with no null
check (IsoBulletTracerEffects.java:101-102, :106). A missing entry is a NullPointerException on
the AttackCollisionCheck anim event, thrown out through IsoWorld.updateWorld.

That map has exactly one populator in the engine: Item.resolveItemTypes()
(scripting/objects/Item.java:3634-3641), which ScriptManager runs over every parsed item
script. It calls IsoBulletTracerEffects.load() for any item that declares an AmmoType and
does not carry the FAKE_WEAPON tag. So an AmmoType is safe to fire ONLY if some item
script statically declares it.

Neither AmmoType.register() in registries.lua nor a runtime weapon:setAmmoType() call
populates that map. RadArcheryBow.lua rebinds the live AmmoType to whichever arrow the
player carries, so any type reachable through RadArchery.BowArrows can reach the fire
path -- and every one of them therefore needs a static declaration somewhere.

This is exactly how RadPinpointCarbonArrow and RadMetalTippedArrow crashed the game while
RadCarvedArrow worked: all 17 bows declare AmmoType = radarchery:carved_arrow, so carved was
the only type the parser ever registered.

Checks:
  * every ammoType in RadArchery.BowArrows is registered in media/registries.lua
  * every registered AmmoType is declared by at least one `AmmoType = ...` field on an
    item block in 42/media/scripts
  * no item declaring an AmmoType also carries the fake_weapon tag, which is the exact
    condition resolveItemTypes() skips on

Usage:  python RadArchery/tools/tracer-config-audit.py
Exit code 0 = clean, 1 = problems found.
"""

import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SCRIPTS = MOD / "42" / "media" / "scripts"
REGISTRIES = MOD / "42" / "media" / "registries.lua"
REGISTRY_LUA = MOD / "42" / "media" / "lua" / "shared" / "RadArcheryRegistry.lua"

# `item Foo { ... }` -- brace-matched so nested model blocks don't truncate the body.
ITEM_RE = re.compile(r"\bitem\s+([A-Za-z0-9_]+)\s*\{", re.I)


def item_blocks(text):
    """Yield (item_name, body) for each item block, matching braces properly."""
    for m in ITEM_RE.finditer(text):
        depth, i = 1, m.end()
        while i < len(text) and depth:
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
            i += 1
        yield m.group(1), text[m.end():i - 1]


def field(body, name):
    m = re.search(rf"^\s*{name}\s*=\s*([^,\r\n]+)", body, re.I | re.M)
    return m.group(1).strip() if m else None


def main():
    problems = []

    # 1. Types the bow handler can bind at runtime.
    reg = REGISTRY_LUA.read_text(encoding="utf-8", errors="replace")
    bound = set(re.findall(r'ammoType\s*=\s*"([^"]+)"', reg))

    # 2. Types registered as real AmmoTypes.
    registered = set(
        re.findall(r'AmmoType\.register\(\s*"([^"]+)"', REGISTRIES.read_text(encoding="utf-8", errors="replace"))
    )

    # 3. Types statically declared on an item script -- the only thing that builds a config.
    declared, faked = {}, []
    for path in sorted(SCRIPTS.rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for name, body in item_blocks(text):
            at = field(body, "AmmoType")
            if not at:
                continue
            declared.setdefault(at, []).append(f"{name} ({path.relative_to(MOD)})")
            tags = (field(body, "Tags") or "").lower()
            if "fake_weapon" in tags:
                faked.append(f"{name} ({path.relative_to(MOD)})")

    for t in sorted(bound - registered):
        problems.append(f"BowArrows binds {t!r} but registries.lua never registers it")

    for t in sorted(registered):
        if t not in declared:
            problems.append(
                f"{t!r} is registered but NO item script declares AmmoType = {t}. "
                f"Firing it will NPE in IsoBulletTracerEffects.createEffect -- add a "
                f"registrar to scripts/ammo/RadArcheryTracerRegistrars.txt"
            )

    for f in faked:
        problems.append(f"{f} declares an AmmoType but carries the fake_weapon tag, which makes resolveItemTypes() skip it")

    print(f"registered ammo types : {len(registered)}")
    print(f"statically declared   : {len(declared)}")
    for t in sorted(registered):
        mark = "ok  " if t in declared else "FAIL"
        who = ", ".join(declared.get(t, [])) or "-- nothing declares it --"
        print(f"  [{mark}] {t}  <-  {who}")

    if problems:
        print(f"\n{len(problems)} problem(s):")
        for p in problems:
            print(f"  * {p}")
        return 1

    print("\nclean -- every registered AmmoType has a tracer config")
    return 0


if __name__ == "__main__":
    sys.exit(main())
