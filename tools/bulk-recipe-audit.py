#!/usr/bin/env python3
"""Audit the bulk arrow recipes against the single recipes they batch.

`.claude/rules/arrow-crafting.md` states the arrow yield table lives in exactly ONE place
-- the four base carve recipes -- because flattening it into a matrix "would restate it
sixteen times with nothing to cross-check it". RadArcheryBulkArrowRecipes.txt restates it
twenty-four times. THIS AUDIT IS THE CROSS-CHECK that buys that restatement back: every
number in the bulk file is re-derived here from the single it batches, and a batch that
drifts fails.

The failure mode being designed against is the usual one for this codebase: a bulk recipe
with a wrong figure is not a crash and not a parse error. It crafts, it hands over arrows,
and the only symptom is that one wood path quietly became the best in the mod -- or that a
batch is a worse deal than crafting singly and nobody ever picks it.

WHAT A BATCH IS ALLOWED TO CHANGE

  * The amount of the consumable that the design says may discount -- feathers on
    fletching, cordage on tipping -- and, for carving, the arrow OUTPUT.
  * Nothing else. Wood is the carve batch's own unit, so 5 planks must buy a 5-plank
    batch exactly; shafts and arrowheads are physically 1:1 and must scale exactly.

WHY CARVING DISCOUNTS THE OUTPUT AND THE OTHER TWO STAGES DISCOUNT AN INPUT

  Fletching and tipping are 1:1 chains, so a batch can be counted in arrows out and the
  discount taken off an input. Carving cannot: a Plank yields 4, a Tree Branch 3, Scrap
  Wood 1, so a fixed 5-arrows-out batch has no integer wood count near the right price --
  one plank IS 25% of it, so the only choices are a 20% discount or a 20% penalty. The
  carve batches are therefore counted in wood and pay the discount out as bonus arrows,
  where the larger output numbers make a single arrow worth a few percent.

CHECKS

  * every bulk recipe pairs with a single, by name
  * time and xpAward scale STRICTLY linearly with the batch -- a batch must never be a
    speed run or a carving-XP exploit
  * SkillRequired, category, timedAction and NeedToBeLearn match the single -- a batch
    must never be a way around a gate
  * rows that must scale exactly do: wood, shafts, arrowheads, and the single knife
  * the discount on each ladder is non-negative, at most MAX_DISCOUNT, and NON-DECREASING
    from x5 to x10 to x15 -- "the bigger the bulk, the less mats per arrow" is the whole
    design goal and is otherwise unenforced
  * Plank and Large Branch agree at every tier -- they share a yield, so a divergence
    would silently make one the strictly better source
  * the cordage row keeps the single's relative pricing, so Thread still costs twice what
    Twine does per arrow rather than becoming the cheapest binding in the mod
  * the batch knife row carries MayDegradeHeavy, not the single's MayDegradeLight. The
    degrade check runs once per matched item (CraftRecipeData.java:1264-1297) and the tool
    row matches one knife however big the batch, so a batch rolls for wear once where the
    singles roll N times. Heavy is 3x Light's per-craft wear (multiplier 1.0 vs 3.0, and
    LOWER means MORE) and closes about a fifth of that gap; nothing in the grammar closes
    the rest. The flag is the only lever, so the audit pins it.
  * every bulk recipe has an EN display name. Translator.getRecipeName returns the raw
    key on a miss, so a missing key ships as "CarveArrowsPlank15" in the crafting menu.

Usage:  python RadArchery/tools/bulk-recipe-audit.py
Exit code 0 = clean, 1 = problems found.
"""

import json
import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
CRAFTING = MOD / "42" / "media" / "scripts" / "crafting"
SINGLES_FILE = CRAFTING / "RadArcheryBowRecipes.txt"
BULK_FILE = CRAFTING / "RadArcheryBulkArrowRecipes.txt"
EN_RECIPES = MOD / "42" / "media" / "lua" / "shared" / "Translate" / "EN" / "Recipes.json"

BATCHES = (5, 10, 15)
MAX_DISCOUNT = 0.15          # a "slight" gap, per the feature's design
TOLERANCE = 1e-6

RECIPE_RE = re.compile(r"\bcraftRecipe\s+([A-Za-z0-9_]+)\s*\{", re.I)
INPUTS_RE = re.compile(r"\b(inputs)\s*\{", re.I)
OUTPUTS_RE = re.compile(r"\b(outputs)\s*\{", re.I)
ROW_RE = re.compile(r"^[ \t]*item\s+(?P<amount>\S+)\s+(?P<rest>.*?),?[ \t]*$", re.I | re.M)

# Rows a batch is allowed to discount, identified by the FIRST item of the row in the
# single recipe. Everything else must scale exactly: wood is the carve batch's own unit,
# and shafts and arrowheads are a physical 1:1 floor. Carve recipes appear here with a
# None marker because their discount is taken on the output, not on an input row.
DISCOUNTABLE = {
    "FletchArrow": "ChickenFeather",     # the nine-item feather / plastic-card list
    "TipArrowStone": "Twine",            # the four-cordage priced list
    "TipArrowBone": "Twine",
    "TipArrowMetal": "Twine",
}

# Bulk recipe name -> single recipe name. Fletch and tip pluralise; carve does not,
# because CarveArrowsPlank was already plural.
def single_of(bulk):
    m = re.match(r"^(.*?)(\d+)$", bulk)
    if not m:
        return None, None
    stem, n = m.group(1), int(m.group(2))
    if stem.startswith("CarveArrows"):
        return stem, n
    if stem == "FletchArrows":
        return "FletchArrow", n
    m2 = re.match(r"^TipArrows(Stone|Bone|Metal)$", stem)
    if m2:
        return "TipArrow" + m2.group(1), n
    return None, n


def blocks(text, header_re):
    """Yield (name, body) for each brace-matched block matching header_re."""
    for m in header_re.finditer(text):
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


def parse_rows(section):
    """Rows of an inputs/outputs block -> list of dicts.

    `ratios` holds the `N:` per-entry amounts (InputScript.Load :632-639); an entry with
    no prefix inherits the row amount.
    """
    rows = []
    for m in ROW_RE.finditer(section):
        rest = m.group("rest").strip()
        bracket = re.match(r"\[([^\]]*)\]", rest)
        if bracket:
            raw = [s.strip() for s in bracket.group(1).split(";") if s.strip()]
        elif rest.lower().startswith("tags["):
            raw = []
        else:
            raw = rest.split()[:1]
        items, ratios = [], {}
        for entry in raw:
            rm = re.match(r"\s*([0-9]*\.?[0-9]+)\s*:\s*(.+)$", entry)
            amt = None
            if rm:
                amt, entry = float(rm.group(1)), rm.group(2)
            name = entry.strip().split(".")[-1]
            items.append(name)
            if amt is not None:
                ratios[name] = amt
        fm = re.search(r"flags\[([^\]]*)\]", rest, re.I)
        rows.append({
            "amount": float(m.group("amount")),
            "items": items,
            "ratios": ratios,
            "keep": bool(re.search(r"\bmode:keep\b", rest, re.I)),
            "tagrow": rest.lower().startswith("tags["),
            "flags": {f.strip().lower() for f in fm.group(1).split(";")} if fm else set(),
            "line": m.group(0).strip().rstrip(","),
        })
    return rows


def parse_recipes(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    out = {}
    for name, body in blocks(text, RECIPE_RE):
        ins, outs = [], []
        for _, sec in blocks(body, INPUTS_RE):
            ins = parse_rows(sec)
        for _, sec in blocks(body, OUTPUTS_RE):
            outs = parse_rows(sec)
        xp = field(body, "xpAward") or ""
        out[name] = {
            "time": float(field(body, "time") or 0),
            "xp": float(xp.split(":")[-1]) if ":" in xp else 0.0,
            "skill": field(body, "SkillRequired"),
            "category": field(body, "category"),
            "timedAction": field(body, "timedAction"),
            "learn": field(body, "NeedToBeLearn"),
            "inputs": ins,
            "outputs": outs,
        }
    return out


def match_row(rows, items):
    """Find the row whose item list matches, or the tag row when items is empty."""
    for r in rows:
        if not items and r["tagrow"]:
            return r
        if items and r["items"] == items:
            return r
    return None


def main():
    problems = []
    for p in (SINGLES_FILE, BULK_FILE, EN_RECIPES):
        if not p.is_file():
            print(f"FAIL: missing {p.relative_to(MOD)}")
            return 1

    singles = parse_recipes(SINGLES_FILE)
    bulks = parse_recipes(BULK_FILE)
    names = json.loads(EN_RECIPES.read_text(encoding="utf-8"))

    def fail(recipe, msg):
        problems.append(f"{recipe}: {msg}")

    ladders = {}        # family -> {batch: discount}

    for bulk_name in sorted(bulks, key=lambda s: (re.sub(r"\d+$", "", s), int(re.search(r"\d+$", s).group()) if re.search(r"\d+$", s) else 0)):
        bulk = bulks[bulk_name]
        single_name, n = single_of(bulk_name)
        if single_name is None or single_name not in singles:
            fail(bulk_name, f"no single recipe to batch (looked for {single_name!r})")
            continue
        if n not in BATCHES:
            fail(bulk_name, f"batch size {n} is not one of {BATCHES}")
            continue
        single = singles[single_name]

        if bulk_name not in names:
            fail(bulk_name, "no EN display name in Translate/EN/Recipes.json -- "
                            "the raw key would show in the crafting menu")

        # --- time and xp scale strictly linearly ------------------------------------
        for key, label in (("time", "time"), ("xp", "xpAward")):
            want = single[key] * n
            if abs(bulk[key] - want) > TOLERANCE:
                fail(bulk_name, f"{label} is {bulk[key]:g}, must be {want:g} "
                                f"({single[key]:g} x {n}) -- batches never discount "
                                f"{label}")

        # --- gates match the single --------------------------------------------------
        for key in ("skill", "category", "timedAction", "learn"):
            if (bulk[key] or "") != (single[key] or ""):
                fail(bulk_name, f"{key} is {bulk[key]!r}, single has {single[key]!r} -- "
                                "a batch must never differ from the single it batches here")

        # --- pair the input rows ------------------------------------------------------
        discountable = DISCOUNTABLE.get(single_name)
        for srow in single["inputs"]:
            brow = match_row(bulk["inputs"], srow["items"])
            if brow is None:
                fail(bulk_name, f"no row matching the single's `{srow['line']}`")
                continue

            if srow["keep"]:
                # The knife. One per craft either way; only the degrade flag may differ.
                if brow["amount"] != srow["amount"]:
                    fail(bulk_name, f"tool row amount {brow['amount']:g} != the single's "
                                    f"{srow['amount']:g}")
                if "maydegradeheavy" not in brow["flags"]:
                    fail(bulk_name, "tool row must carry MayDegradeHeavy -- the degrade "
                                    "check runs once per craft, so a batch that keeps the "
                                    "single's MayDegradeLight makes knives ~N times more "
                                    "durable per arrow")
                continue

            is_discountable = discountable and srow["items"] and srow["items"][0] == discountable
            want = srow["amount"] * n
            if not is_discountable:
                if abs(brow["amount"] - want) > TOLERANCE:
                    fail(bulk_name, f"`{brow['line']}` is {brow['amount']:g}, must be "
                                    f"{want:g} -- wood is the batch unit and shafts and "
                                    f"arrowheads are 1:1, so this row cannot discount")
                continue

            discount = 1.0 - brow["amount"] / want
            ladders.setdefault(single_name, {})[n] = discount
            if discount < -TOLERANCE:
                fail(bulk_name, f"`{brow['line']}` costs MORE per arrow than the single "
                                f"({discount * -100:.1f}% penalty)")
            if discount > MAX_DISCOUNT + TOLERANCE:
                fail(bulk_name, f"`{brow['line']}` discounts {discount * 100:.1f}%, over "
                                f"the {MAX_DISCOUNT * 100:.0f}% ceiling this feature is "
                                f"specified against")

            # Relative pricing of the alternatives must survive the batch, or a batch
            # quietly re-ranks the cordages against each other.
            for item, samt in srow["ratios"].items():
                bamt = brow["ratios"].get(item)
                if bamt is None:
                    fail(bulk_name, f"`{item}` lost its `N:` price in the batch row")
                    continue
                s_scale = samt / srow["amount"]
                b_scale = bamt / brow["amount"]
                if abs(s_scale - b_scale) > 1e-4:
                    fail(bulk_name, f"`{item}` is priced {b_scale:.3f} of its row, the "
                                    f"single prices it {s_scale:.3f} -- the batch re-ranks "
                                    f"the alternatives against each other")

        # --- the output ----------------------------------------------------------------
        if len(single["outputs"]) != 1 or len(bulk["outputs"]) != 1:
            fail(bulk_name, "expected exactly one output row on both the batch and its single")
            continue
        sout, bout = single["outputs"][0], bulk["outputs"][0]
        if sout["items"] != bout["items"]:
            fail(bulk_name, f"produces {bout['items']}, the single produces {sout['items']}")
            continue

        want_out = sout["amount"] * n
        if discountable is not None:
            # fletch / tip: the batch is counted in arrows out, so the output is exact.
            if abs(bout["amount"] - want_out) > TOLERANCE:
                fail(bulk_name, f"outputs {bout['amount']:g}, must be {want_out:g}")
        else:
            # carve: the batch is counted in wood, so the discount lands here.
            discount = 1.0 - want_out / bout["amount"]
            ladders.setdefault(single_name, {})[n] = discount
            if discount < -TOLERANCE:
                fail(bulk_name, f"outputs {bout['amount']:g} where {want_out:g} singles "
                                f"would yield -- a {discount * -100:.1f}% penalty")
            if discount > MAX_DISCOUNT + TOLERANCE:
                fail(bulk_name, f"outputs {bout['amount']:g} against {want_out:g}, a "
                                f"{discount * 100:.1f}% discount, over the "
                                f"{MAX_DISCOUNT * 100:.0f}% ceiling")

    # --- the ladders rise -------------------------------------------------------------
    print("=== DISCOUNT LADDERS (materials per arrow vs the single recipe) ===")
    for family in sorted(ladders):
        rung = ladders[family]
        cells = "  ".join(f"x{b}: {rung[b] * 100:5.1f}%" if b in rung else f"x{b}:   --  "
                          for b in BATCHES)
        print(f"  {family:<24} {cells}")
        missing = [b for b in BATCHES if b not in rung]
        if missing:
            problems.append(f"{family}: no batch recipe for {missing}")
            continue
        for a, b in zip(BATCHES, BATCHES[1:]):
            if rung[b] < rung[a] - TOLERANCE:
                problems.append(
                    f"{family}: the x{b} batch discounts {rung[b] * 100:.1f}%, LESS than "
                    f"x{a}'s {rung[a] * 100:.1f}% -- the ladder must rise with batch size")

    # --- the two 4-arrow woods must agree ----------------------------------------------
    a, b = "CarveArrowsPlank", "CarveArrowsLargeBranch"
    if a in ladders and b in ladders and ladders[a] != ladders[b]:
        problems.append(f"{a} and {b} share a yield but not a ladder -- one becomes the "
                        f"strictly better arrow source")

    print()
    if problems:
        print(f"=== PROBLEMS ({len(problems)}) ===")
        for p in problems:
            print(f"  {p}")
        return 1
    print(f"clean -- {len(bulks)} batch recipes agree with the {len(DISCOUNTABLE) + 4} "
          f"singles they batch")
    return 0


if __name__ == "__main__":
    sys.exit(main())
