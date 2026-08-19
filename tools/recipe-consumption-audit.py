#!/usr/bin/env python3
"""Audit that no recipe input row destroys a DRAINABLE item it only means to spend a use of.

The failure this catches is silent overcharging: the recipe crafts, the player gets the
output, and a full roll of twine vanishes where one fifth of it should have.

`mode:destroy` is not "consume the amount I asked for". It is a separate, unconditional
delete that runs AFTER the amount has already been deducted:

    CraftRecipeData.processDestroyAndUsedItems (:520-575)
        toConsume = (int)(ceil(requiredTally) * itemscale)     # the `item N` amount
        destroy   = input.isDestroy()                          # `mode:destroy`
        ItemUser.UseItem(item, true, false, toConsume, keep, destroy)

    ItemUser.UseItem (:27-79)
        consumed = min(item.getCurrentUses(), consumes)
        if (!keep) item.setCurrentUses(item.getCurrentUses() - consumed)   # 5 uses -> 4
        ...
        if (destroy)      RemoveItem(item)                                # ... then all 5 gone
        else if (item.getCurrentUses() <= 0 && !item.isKeepOnDeplete())
                          RemoveItem(item)

For a `base:normal` item the two branches agree -- one use is all it has, so it is removed
either way and `mode:destroy` is merely redundant. For a `base:drainable` with
UseDelta < 1 they disagree by the whole rest of the roll. Base.Twine and Base.DentalFloss
are both `ItemType = base:drainable, UseDelta = 0.2`, so `item 1 [Base.Twine] mode:destroy`
deducts one of five uses and then deletes the roll.

Vanilla never writes that combination. Its cordage rows carry no mode at all --
`item 1 [Base.Twine;Base.Thread_Sinew] flags[Prop1]` (recipes_bone.txt:510), which leaves
destroy = false and lets UseItem remove the roll only once it actually empties.

An alternates list may price each entry separately -- `item 2 [1:Base.Twine;2:Base.Thread]`
-- which is how one row can charge cordages that hold different numbers of uses the same
FRACTION of an item. InputScript.Load reads the `N:` prefix into a per-item amount
(:632-639) and getRelativeScale returns `entryAmount / rowAmount` (:438-441).

That grammar has its own silent trap. Consumption CLAMPS to the row amount:

    CraftRecipeData.processDestroyAndUsedItems (:562-564)
        itemscale = input.getRelativeScale(item.getFullName())   # entryAmount / rowAmount
        toConsume = (int)(reqtally * itemscale)
        toConsume = Math.min(toConsume, (int)reqtally)            # <-- never exceeds the row

So an entry priced ABOVE the row amount is quietly charged the row amount instead. There is
no error; the recipe just undercharges that alternative forever. A ratio can only ever make
an alternative CHEAPER than the row, which means the row amount must be set to the dearest
alternative and every other entry scaled down from it.

Checks:
  * no input row that can be satisfied by a drainable item carries `mode:destroy`
  * no input row mixes drainable and non-drainable alternates, where the same `item N`
    would mean N uses of one and N whole items of the other
  * no ratio entry exceeds its row amount, which the engine silently clamps away

Both need the vanilla item registry to know what is drainable, so a missing Project
Zomboid install is a FAILURE here, not a skipped check.

Usage:  python RadArchery/tools/recipe-consumption-audit.py
Exit code 0 = clean, 1 = problems found.
"""

import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SCRIPTS = MOD / "42" / "media" / "scripts"

PZ_CANDIDATES = [
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]

ITEM_RE = re.compile(r"\bitem\s+([A-Za-z0-9_]+)\s*\{", re.I)
RECIPE_RE = re.compile(r"\bcraftRecipe\s+([A-Za-z0-9_]+)\s*\{", re.I)
INPUTS_RE = re.compile(r"\b(inputs)\s*\{", re.I)
FLUID_COMPONENT_RE = re.compile(r"\bcomponent\s+FluidContainer\s*\{", re.I)
# An input row: `item <amount> [A;B] mode:... flags[...]`. Rows naming a bare item
# (`item 4 Base.CarvedArrow`) count too, hence the optional brackets.
INPUT_RE = re.compile(r"^[ \t]*item\s+(?P<amount>\S+)\s+(?P<rest>.*?),?[ \t]*$", re.I | re.M)


def blocks(text, header_re):
    """Yield (name, body, body_offset) for each brace-matched block matching header_re."""
    for m in header_re.finditer(text):
        depth, i = 1, m.end()
        while i < len(text) and depth:
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
            i += 1
        yield m.group(1), text[m.end():i - 1], m.end()


def field(body, name):
    m = re.search(rf"^\s*{name}\s*=\s*([^,\r\n]+)", body, re.I | re.M)
    return m.group(1).strip() if m else None


def scan_items(roots):
    """Scan every item script once.

    Returns (drainables, fluid_holders, known):
      drainables    name -> uses per full item, for base:drainable with UseDelta < 1.
                    UseDelta >= 1 (or absent) means one use is the whole item, so
                    destroying it is equivalent to spending it and the trap does not apply.
      fluid_holders set of names declaring a `component FluidContainer`.
      known         every item name that exists at all. Item ids are case sensitive and
                    vanilla's casing is not guessable -- `Base.IDcard` is real,
                    `Base.IDCard` is not. An id that resolves to nothing does not error:
                    InputScript.Load keeps the string and the alternative silently never
                    appears in the recipe.
    """
    drainables, fluid_holders, known = {}, set(), set()
    for root in roots:
        if not root.is_dir():
            continue
        for path in sorted(root.rglob("*.txt")):
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for name, body, _ in blocks(text, ITEM_RE):
                known.add(name)
                if FLUID_COMPONENT_RE.search(body):
                    fluid_holders.add(name)
                itype = (field(body, "ItemType") or "").lower()
                if "drainable" not in itype:
                    continue
                try:
                    delta = float(field(body, "UseDelta") or "1")
                except ValueError:
                    delta = 1.0
                if 0.0 < delta < 1.0:
                    drainables[name] = round(1 / delta)
    return drainables, fluid_holders, known


def split_entry(entry):
    """`1:Base.Twine` -> ("Twine", 1.0); `Base.Twine` -> ("Twine", None).

    The `N:` prefix is InputScript.Load's per-item amount (:632-639). None means the entry
    inherits the row amount, which is the ordinary unpriced form.
    """
    ratio = None
    m = re.match(r"\s*([0-9]*\.?[0-9]+)\s*:\s*(.+)$", entry)
    if m:
        ratio, entry = float(m.group(1)), m.group(2)
    return entry.strip().split(".")[-1], ratio


def input_rows(scripts_root):
    """Yield (path, recipe, lineno, line, amount, items, ratios, has_destroy, flags) per row.

    `ratios` maps item name -> the per-entry amount where one was written, and omits the
    entry where it was not. Callers read a missing key as "inherits the row amount".
    """
    for path in sorted(scripts_root.rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for recipe, body, body_off in blocks(text, RECIPE_RE):
            for _, inner, inner_off in blocks(body, INPUTS_RE):
                for m in INPUT_RE.finditer(inner):
                    line = m.group(0).strip().rstrip(",")
                    rest = m.group("rest").strip()
                    bracket = re.match(r"\[([^\]]*)\]", rest)
                    if bracket:
                        raw = [s.strip() for s in bracket.group(1).split(";") if s.strip()]
                    elif rest.lower().startswith("tags["):
                        raw = []            # tag rows are resolved by item-tag-audit.py
                    else:
                        raw = rest.split()[:1]
                    items, ratios = [], {}
                    for entry in raw:
                        name, ratio = split_entry(entry)
                        items.append(name)
                        if ratio is not None:
                            ratios[name] = ratio
                    has_destroy = bool(re.search(r"\bmode:destroy\b", rest, re.I))
                    fm = re.search(r"flags\[([^\]]*)\]", rest, re.I)
                    flags = {f.strip().lower() for f in fm.group(1).split(";")} if fm else set()
                    abs_off = body_off + inner_off + m.start()
                    lineno = text.count("\n", 0, abs_off) + 1
                    yield (path, recipe, lineno, line, m.group("amount"), items, ratios,
                           has_destroy, flags)


def main():
    problems = []

    pz = next((p for p in PZ_CANDIDATES if (p / "projectzomboid.jar").is_file()), None)
    if pz is None:
        print("FAIL: Project Zomboid install not found -- cannot tell which inputs are")
        print("      drainable, so this audit proves nothing. Add this box's path to")
        print("      PZ_CANDIDATES.")
        return 1

    drain, fluid, known = scan_items([pz / "media" / "scripts", SCRIPTS])
    rows = list(input_rows(SCRIPTS))
    print(f"item scripts known           : {len(known)}")
    print(f"partial-use drainables known : {len(drain)}")
    print(f"fluid-container items known  : {len(fluid)}")
    print(f"recipe input rows audited    : {len(rows)}")

    for path, recipe, lineno, line, _amount, items, _r, _d, _f in rows:
        for missing in (i for i in items if i not in known):
            near = [k for k in known if k.lower() == missing.lower()]
            hint = f" -- did you mean Base.{near[0]}?" if near else ""
            problems.append(
                f"{path.relative_to(MOD)}:{lineno} {recipe}: `{line}` names Base.{missing}, "
                f"which no item script defines{hint}. The alternative will silently never "
                f"appear in the recipe."
            )

    # A ratio entry priced above its row amount is silently clamped back down to the row
    # (CraftRecipeData.java:562-564), so the alternative undercharges forever with nothing
    # logged. Checked on every row, drainable or not -- the clamp is not drainable-specific.
    for path, recipe, lineno, line, amount, items, ratios, _d, _f in rows:
        if not ratios:
            continue
        rel = path.relative_to(MOD)
        try:
            row_amount = float(amount)
        except ValueError:
            problems.append(
                f"{rel}:{lineno} {recipe}: `{line}` prices entries with a `N:` ratio but the "
                f"row amount `{amount}` is not a plain number, so the per-entry scale "
                f"getRelativeScale computes cannot be checked. Use a fixed row amount."
            )
            continue
        for name, ratio in sorted(ratios.items()):
            if ratio > row_amount:
                problems.append(
                    f"{rel}:{lineno} {recipe}: `{line}` prices Base.{name} at {ratio:g} on a "
                    f"row of {row_amount:g}. Consumption clamps to the row amount "
                    f"(CraftRecipeData.java:564), so Base.{name} is charged {row_amount:g}, "
                    f"not {ratio:g} -- silently. Raise the row amount to {ratio:g} and scale "
                    f"the other entries down from it."
                )

    checked = 0
    for path, recipe, lineno, line, amount, items, ratios, has_destroy, flags in rows:
        hits = [i for i in items if i in drain]
        wet = [i for i in items if i in fluid]
        if not hits and not wet:
            continue
        checked += 1
        rel = path.relative_to(MOD)
        bad = False
        if hits and has_destroy:
            bad = True
            problems.append(
                f"{rel}:{lineno} {recipe}: `{line}` -- {'/'.join(hits)} is drainable "
                f"({drain[hits[0]]} uses per item), so mode:destroy deducts {amount} use(s) "
                f"and then deletes the whole item (ItemUser.java:68). Drop mode:destroy."
            )
        if hits and len(hits) != len(items):
            bad = True
            normal = [i for i in items if i not in drain]
            problems.append(
                f"{rel}:{lineno} {recipe}: `{line}` -- mixes drainable ({'/'.join(hits)}) "
                f"with non-drainable ({'/'.join(normal)}); `item {amount}` would mean "
                f"{amount} uses of one and {amount} whole items of the other."
            )
        if wet and "itemcount" not in flags:
            bad = True
            problems.append(
                f"{rel}:{lineno} {recipe}: `{line}` -- {'/'.join(wet)} declares a "
                f"FluidContainer, and processDestroyAndUsedItems skips any non-ItemCount "
                f"row whose item has one (CraftRecipeData.java:541-543), so it is validated "
                f"and NEVER consumed -- the craft succeeds and the player keeps it. "
                f"Add flags[ItemCount]."
            )
        print(f"  [{'FAIL' if bad else 'ok  '}] {recipe}: {line}")
        # Spell out what each drainable alternative actually costs. The whole point of a
        # ratio row is that `item N` is no longer the per-item price, so the accounting has
        # to be visible rather than inferred from the row amount.
        for name in hits:
            try:
                cost = min(float(ratios.get(name, amount)), float(amount))
            except ValueError:
                continue
            per_item = drain[name]
            print(f"           {name}: {cost:g} of {per_item} use(s) "
                  f"-> {per_item / cost:g} craft(s) per item")

    print(f"rows needing either check    : {checked}")

    if problems:
        print(f"\n{len(problems)} problem(s):")
        for p in problems:
            print(f"  * {p}")
        return 1

    print("\nclean -- drainables spend uses, and fluid-container inputs are actually consumed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
