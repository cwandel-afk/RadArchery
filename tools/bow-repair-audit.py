#!/usr/bin/env python3
"""Audit bow repair -- the `fixing` blocks in 42/media/scripts/fixing/.

The feature is pure script data, so every failure it can have is a silent one: a block
that parses fine and repairs the wrong amount, names a skill the engine resolves to
nothing, or points at an item id that does not exist. None of it reaches console.txt.

THE INVARIANT THIS FILE EXISTS FOR: ONE FIXER PER BLOCK.

FixingManager.getCondRepaired ranks donors by POSITION within their block, not by kind
(FixingManager.java:205-210, confirmed against the shipped jar -- `javap -c` shows the
indexOf tableswitch over 50.0 / 20.0 / 10.0, and the getConditionModifier multiply at
:193):

    switch (fixing.getFixers().indexOf(fixer)) {
        case 0 -> 50.0 * (1.0 / (haveBeenRepaired + 1));
        case 1 -> 20.0 * (1.0 / (haveBeenRepaired + 1));
        default -> 10.0 * (1.0 / (haveBeenRepaired + 1));
    }
    ...
    result *= fixing.getConditionModifier();     // :223

So the mod's "same bow 50%, any other compound bow 20%, never 10%" only holds while every
block carries exactly ONE fixer -- which puts it at index 0, a flat 50 -- with
ConditionModifier setting the real number. Merging the 16 donor blocks into one 16-fixer
block is the obvious tidy-up and it silently drops fourteen of the sixteen bows onto the
10% rung. That edit is what check 1 is here to reject.

Checks:
  1. every fixing block declares exactly one Fixer, and a ConditionModifier in (0, 1]
  2. every item id named by Require / Fixer / GlobalItem exists, in this mod or vanilla
  3. every skill named on a fixer is a real perk -- PerkFactory.Perks.FromString returns
     the MAX sentinel for an unknown name rather than failing, so a typo silently stops
     gating and stops awarding XP (PerkFactory.java:386)
  4. every bow in RadArchery.Bows is repairable by something
  5. the compound matrix is complete and colour-blind: each of the 16 compound bows is
     repaired by all 16, its own item at 50% and the other fifteen at 20%
  6. no (target, donor) pair is offered by two blocks, which would show the player the
     same donor twice at two different percentages in one submenu
  7. the two families stay separate -- no compound bow repaired by materials, no carved
     bow repaired by cannibalising a bow
  8. drainable fixers are priced in USES, and fixers sharing a tier buy the same number of
     repairs per item, so one cordage cannot outclass the rest

Checks 2 and 8 need vanilla's item registry to know what exists and what is drainable. A
missing Project Zomboid install degrades those to a loud NOTE, as translation-audit.py
does; every mod-only check still runs.

Usage:  python RadArchery/tools/bow-repair-audit.py
Exit code 0 = clean, 1 = problems found.
"""

import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SCRIPTS = MOD / "42" / "media" / "scripts"
REGISTRY = MOD / "42" / "media" / "lua" / "shared" / "RadArcheryRegistry.lua"

PZ_CANDIDATES = [
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]

FIXING_RE = re.compile(r"\bfixing\s+([A-Za-z0-9_ ]+?)\s*\{", re.I)
ITEM_RE = re.compile(r"\bitem\s+([A-Za-z0-9_]+)\s*\{", re.I)

# The rung a lone fixer always lands on. Everything here is expressed against it.
BASE_RUNG = 50.0
SELF_PCT = 50.0
DONOR_PCT = 20.0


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
        yield m.group(1).strip(), text[m.end():i - 1]


def strip_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\r\n]*", "", text)


def field_all(body, name):
    return [m.group(1).strip() for m in
            re.finditer(rf"^\s*{name}\s*=\s*([^,\r\n]+)", body, re.I | re.M)]


def parse_fixer(value):
    """`Base.Twine=1; Carving=1; Maintenance=1` -> (item, uses, {skill: level}).

    Mirrors Fixing.Load (Fixing.java:61-83): the segment before the first ';' is the item,
    optionally `=<numberOfUse>`; every later segment is a `Skill=Level` pair.
    """
    parts = [p.strip() for p in value.split(";")]
    head = parts[0]
    if "=" in head:
        item, _, uses = head.partition("=")
        item, uses = item.strip(), int(uses.strip())
    else:
        item, uses = head, 1
    skills = {}
    for seg in parts[1:]:
        if "=" not in seg:
            continue
        name, _, lvl = seg.partition("=")
        skills[name.strip()] = int(lvl.strip())
    return item, uses, skills


def scan_vanilla_items(pz):
    """(known item names, drainable name -> uses per whole item)."""
    known, drainables = set(), {}
    for path in sorted((pz / "media" / "scripts").rglob("*.txt")):
        try:
            text = strip_comments(path.read_text(encoding="utf-8", errors="replace"))
        except OSError:
            continue
        for name, body in blocks(text, ITEM_RE):
            known.add(name)
            itype = (field_all(body, "ItemType") or [""])[0].lower()
            if "drainable" not in itype:
                continue
            try:
                delta = float((field_all(body, "UseDelta") or ["1"])[0])
            except ValueError:
                delta = 1.0
            if 0.0 < delta < 1.0:
                drainables[name] = round(1 / delta)
    return known, drainables


def vanilla_perks(pz):
    """Perk names vanilla itself uses, harvested from its own scripts.

    Two sources, because they do not overlap: recipes name perks in SkillRequired /
    xpAward, while the firearm repair blocks name Aiming only on a Fixer line.
    """
    perks = set()
    for path in sorted((pz / "media" / "scripts").rglob("*.txt")):
        try:
            text = strip_comments(path.read_text(encoding="utf-8", errors="replace"))
        except OSError:
            continue
        for m in re.finditer(r"\b(?:SkillRequired|xpAward)\s*=\s*([^,\r\n]+)", text, re.I):
            for seg in m.group(1).split(";"):
                if ":" in seg:
                    perks.add(seg.split(":")[0].strip())
        for _name, body in blocks(text, FIXING_RE):
            for value in field_all(body, "Fixer"):
                perks.update(parse_fixer(value)[2])
    return {p for p in perks if p}


def mod_perks():
    path = MOD / "42" / "media" / "perks.txt"
    if not path.is_file():
        return set()
    text = strip_comments(path.read_text(encoding="utf-8", errors="replace"))
    return set(re.findall(r"^\s*perk\s+([A-Za-z0-9_]+)", text, re.I | re.M))


def registry_bows():
    text = strip_comments(REGISTRY.read_text(encoding="utf-8", errors="replace"))
    m = re.search(r"RadArchery\.Bows\s*=\s*\{(.*?)\}", text, re.S)
    if not m:
        return set()
    return set(re.findall(r"([A-Za-z0-9_]+)\s*=\s*true", m.group(1)))


def main():
    problems = []
    note = []

    pz = next((p for p in PZ_CANDIDATES if (p / "projectzomboid.jar").is_file()), None)
    if pz:
        vanilla_known, drainables = scan_vanilla_items(pz)
        perks = vanilla_perks(pz) | mod_perks()
    else:
        vanilla_known, drainables, perks = set(), {}, mod_perks()
        note.append("no Project Zomboid install found -- item-existence, drainable pricing "
                    "and vanilla perk-name checks were SKIPPED")

    mod_known = set()
    for path in sorted(SCRIPTS.rglob("*.txt")):
        text = strip_comments(path.read_text(encoding="utf-8", errors="replace"))
        for name, _body in blocks(text, ITEM_RE):
            mod_known.add(name)
    known = mod_known | vanilla_known

    # ---- parse every fixing block the mod ships -------------------------------------
    parsed = []
    for path in sorted(SCRIPTS.rglob("*.txt")):
        text = strip_comments(path.read_text(encoding="utf-8", errors="replace"))
        for name, body in blocks(text, FIXING_RE):
            require = []
            for value in field_all(body, "Require"):
                require += [r.strip() for r in value.split(";") if r.strip()]
            fixers = [parse_fixer(v) for v in field_all(body, "Fixer")]
            globals_ = [parse_fixer(v) for v in field_all(body, "GlobalItem")]
            mods = field_all(body, "ConditionModifier")
            parsed.append({
                "name": name, "file": path.name, "require": require,
                "fixers": fixers, "globals": globals_, "mods": mods,
            })

    if not parsed:
        print("no fixing blocks found -- nothing to audit")
        return 1

    print(f"fixing blocks: {len(parsed)}\n")

    bows = registry_bows()
    compounds = {b for b in bows if b.startswith("CompoundBow")}
    carved = bows - compounds

    def bare(full):
        return full.split(".")[-1]

    # ---- 1. one fixer per block, modifier present and sane ---------------------------
    for b in parsed:
        if len(b["fixers"]) != 1:
            problems.append(
                f"{b['name']}: declares {len(b['fixers'])} Fixer lines, must be exactly 1. "
                f"A second fixer lands on the engine's 20% rung and a third on 10% "
                f"(FixingManager.java:205-210) -- which is precisely the ladder this mod "
                f"does not use. Split it into one block per fixer and set the percentage "
                f"with ConditionModifier."
            )
        if len(b["mods"]) != 1:
            problems.append(
                f"{b['name']}: has {len(b['mods'])} ConditionModifier lines, must be 1. "
                f"It defaults to 1.0 when absent (Fixing.java:22), so an omitted one is a "
                f"silent 50% repair."
            )
            continue
        try:
            value = float(b["mods"][0])
        except ValueError:
            problems.append(f"{b['name']}: ConditionModifier '{b['mods'][0]}' is not a number")
            continue
        b["mod"] = value
        if not 0.0 < value <= 1.0:
            problems.append(
                f"{b['name']}: ConditionModifier {value} is outside (0, 1]. It multiplies "
                f"the 50% rung (FixingManager.java:223); above 1.0 repairs more than half "
                f"the missing condition per attempt, at or below 0 repairs nothing."
            )

    # ---- 2 & 3. item ids and skill names resolve -------------------------------------
    for b in parsed:
        refs = [(r, "Require") for r in b["require"]]
        refs += [(f[0], "Fixer") for f in b["fixers"]]
        refs += [(g[0], "GlobalItem") for g in b["globals"]]
        for full, where in refs:
            if known and bare(full) not in known:
                problems.append(
                    f"{b['name']}: {where} names {full}, which no item script defines. "
                    f"Item ids are case sensitive and nothing warns -- the entry simply "
                    f"never matches."
                )
        for item, _uses, skills in b["fixers"] + b["globals"]:
            for skill in skills:
                if perks and skill not in perks:
                    problems.append(
                        f"{b['name']}: fixer {item} names skill '{skill}', which is not a "
                        f"registered perk. PerkFactory.Perks.FromString returns the MAX "
                        f"sentinel for an unknown name (PerkFactory.java:386), so it would "
                        f"neither gate the repair nor award XP -- silently."
                    )

    # ---- build the target -> donor ladder --------------------------------------------
    ladder = {}          # target bare name -> {donor bare name: [(block, pct)]}
    for b in parsed:
        if "mod" not in b:
            continue
        pct = BASE_RUNG * b["mod"]
        for target in b["require"]:
            for item, _uses, _skills in b["fixers"]:
                ladder.setdefault(bare(target), {}).setdefault(bare(item), []).append(
                    (b["name"], pct))

    # ---- 4. every bow is repairable --------------------------------------------------
    for bow in sorted(bows):
        if bow not in ladder:
            problems.append(
                f"{bow} is in RadArchery.Bows but no fixing block lists it in Require, so "
                f"it can never be repaired by anything."
            )

    # ---- 6. no duplicate (target, donor) pair ----------------------------------------
    for target, donors in sorted(ladder.items()):
        for donor, entries in sorted(donors.items()):
            if len(entries) > 1:
                where = ", ".join(f"{n} ({p:g}%)" for n, p in entries)
                problems.append(
                    f"{target} can be repaired by {donor} from {len(entries)} blocks: "
                    f"{where}. getFixes returns every matching block and they share one "
                    f"submenu (FixingManager.java:22-34), so the player is offered the same "
                    f"donor twice at different percentages."
                )

    # ---- 5. the compound matrix ------------------------------------------------------
    if compounds:
        print("compound matrix (target <- donor):")
        for target in sorted(compounds):
            donors = {d: e[0][1] for d, e in ladder.get(target, {}).items()}
            missing = compounds - set(donors)
            extra = set(donors) - compounds
            if missing:
                problems.append(
                    f"{target}: not repairable by {', '.join(sorted(missing))}. The matrix "
                    f"is meant to be complete -- any compound bow repairs any other."
                )
            if extra:
                problems.append(
                    f"{target}: repairable by non-compound donor(s) "
                    f"{', '.join(sorted(extra))}. Compound bows are cannibalise-only."
                )
            for donor, pct in sorted(donors.items()):
                want = SELF_PCT if donor == target else DONOR_PCT
                if abs(pct - want) > 1e-6:
                    problems.append(
                        f"{target} <- {donor}: {pct:g}%, expected {want:g}%. "
                        f"{'The same bow is the 50% rung.' if donor == target else 'Every other compound bow is worth 20%, colour and tier irrelevant.'}"
                    )
            # Every branch here must survive a BROKEN matrix -- this line runs before the
            # problems are printed, so a crash here hides the very findings it precedes.
            selfpct = donors.get(target)
            others = sorted({p for d, p in donors.items() if d != target})
            self_txt = f"{selfpct:g}%" if selfpct is not None else "--"
            if not others:
                others_txt = "--"
            elif len(others) == 1:
                others_txt = f"{others[0]:g}%"
            else:
                others_txt = ", ".join(f"{p:g}%" for p in others)
            print(f"  {target:<24} self {self_txt:>5}   others {others_txt:<12}"
                  f"   donors {len(donors)}")
        print()

    # ---- 7. the two families stay separate -------------------------------------------
    for target in sorted(carved):
        for donor in ladder.get(target, {}):
            if donor in bows:
                problems.append(
                    f"{target} is repaired by the bow {donor}. Carved bows are repaired "
                    f"from vanilla materials, not by cannibalising a bow."
                )

    # ---- 8. drainable fixers are priced in uses --------------------------------------
    if drainables:
        print("drainable fixers (repairs per whole item):")
        tiers = {}
        for b in parsed:
            if "mod" not in b:
                continue
            for item, uses, _skills in b["fixers"]:
                name = bare(item)
                if name not in drainables:
                    continue
                total = drainables[name]
                if uses <= 0:
                    problems.append(f"{b['name']}: fixer {item} charges {uses} uses")
                    continue
                if uses > total:
                    problems.append(
                        f"{b['name']}: fixer {item} charges {uses} uses but a whole one "
                        f"holds only {total}, so it can never be afforded."
                    )
                    continue
                per_item = total / uses
                key = (b["mod"], tuple(sorted(b["require"])))
                tiers.setdefault(key, []).append((name, uses, total, per_item))
                print(f"  {name:<18} {uses} of {total} use(s) -> {per_item:g} repair(s) "
                      f"per item   ({BASE_RUNG * b['mod']:g}%)")
        for (mod, _req), entries in sorted(tiers.items()):
            rates = {round(e[3], 6) for e in entries}
            if len(rates) > 1:
                detail = ", ".join(f"{n} {r:g}/item" for n, _u, _t, r in entries)
                problems.append(
                    f"fixers at the same tier ({BASE_RUNG * mod:g}%) buy different numbers "
                    f"of repairs per item: {detail}. Equalise them with the fixer's "
                    f"`=<uses>` count, or the cheapest one outclasses the rest."
                )
        print()

    # ---- derived assertion -----------------------------------------------------------
    max_fixers = max(len(b["fixers"]) for b in parsed)
    print(f"max fixers in any one block  : {max_fixers} "
          f"({'10% rung unreachable' if max_fixers <= 1 else 'RUNG 2/3 REACHABLE'})")
    print(f"bows covered                 : {len(bows & set(ladder))}/{len(bows)}")

    for n in note:
        print(f"\nNOTE: {n}")

    if problems:
        print(f"\n{len(problems)} problem(s):")
        for p in problems:
            print(f"  * {p}")
        return 1

    print("\nclean -- one fixer per block, the compound matrix is complete and "
          "colour-blind, and no repair lands on the engine's 10% rung")
    return 0


if __name__ == "__main__":
    sys.exit(main())
