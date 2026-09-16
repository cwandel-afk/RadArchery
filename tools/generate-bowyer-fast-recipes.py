"""Generate the Bowyer magazine 1 "Fast" twins of every Fletching-chain recipe.

A dev-time generator, NOT one of the closed audits -- run by hand, never by the game.

  python tools/generate-bowyer-fast-recipes.py --patch-sources
      One-time, idempotent. Gives each of the 84 source recipes its SLOW gate pair:
      adds RadArcheryBowyerSlowSingleMenuGate/TestGate to the 21 Fletching singles, and
      swaps RadArcheryBulkRecipeGate for RadArcheryBowyerSlowBulkMenuGate/TestGate on the
      63 FletchingBulk batches.

  python tools/generate-bowyer-fast-recipes.py
      Reads the patched sources and writes the 4 RadArcheryFast*.txt files (name + Fast,
      NeedToBeLearn = true, time x 0.7, Slow gate pair rewritten to the Fast pair, every
      other line verbatim) and the 84 "<Name>Fast" keys in Translate/EN/Recipes.json.
      Deterministic: re-running against an unchanged tree reproduces every byte, which is
      how completeness is proven (regenerate, then git diff must be empty).

Every unexpected shape aborts with a non-zero exit naming the block -- a silently skipped
or half-rewritten twin ships the slow time, or an ungated recipe, with nothing to notice.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CRAFTING = ROOT / "42" / "media" / "scripts" / "crafting"
RECIPES_JSON = ROOT / "42" / "media" / "lua" / "shared" / "Translate" / "EN" / "Recipes.json"

NL = "\r\n"
FAST_SUFFIX = "Fast"
EN_SUFFIX = " (Practiced)"

# source file -> generated file
FILE_MAP = [
    ("RadArcheryFletchingRecipes.txt", "RadArcheryFastFletchingRecipes.txt"),
    ("RadArcheryBowRecipes.txt", "RadArcheryFastBowRecipes.txt"),
    ("RadArcheryFletchingBulkRecipes.txt", "RadArcheryFastFletchingBulkRecipes.txt"),
    ("RadArcheryBulkArrowRecipes.txt", "RadArcheryFastBulkArrowRecipes.txt"),
]

EXPECTED_COUNTS = {
    "RadArcheryFletchingRecipes.txt": 6,
    "RadArcheryBowRecipes.txt": 15,
    "RadArcheryFletchingBulkRecipes.txt": 18,
    "RadArcheryBulkArrowRecipes.txt": 45,
}

CATEGORY_KIND = {
    "category = Fletching,": "single",
    "category = FletchingBulk,": "bulk",
}

LEGACY_BULK_PAIR = ("RadArcheryBulkRecipeGate", "RadArcheryBulkRecipeGate")

SLOW_PAIR = {
    "single": ("RadArcheryBowyerSlowSingleMenuGate", "RadArcheryBowyerSlowSingleTestGate"),
    "bulk": ("RadArcheryBowyerSlowBulkMenuGate", "RadArcheryBowyerSlowBulkTestGate"),
}

FAST_PAIR = {
    "single": ("RadArcheryBowyerFastSingleMenuGate", "RadArcheryBowyerFastSingleTestGate"),
    "bulk": ("RadArcheryBowyerFastBulkMenuGate", "RadArcheryBowyerFastBulkTestGate"),
}

RECIPE_HEADER = re.compile(r"^    craftRecipe (\w+)\s*$")
TIME_LINE = re.compile(r"^(\s*)time = (\d+),$")
GATE_LINE = re.compile(r"^(\s*)(OnAddToMenu|OnTest) = (\S*)$")


def die(msg):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(1)


def read_lines(path):
    raw = path.read_bytes().decode("utf-8")
    if "\r\n" not in raw:
        die("%s: expected CRLF line endings" % path.name)
    return raw.split("\r\n")


def write_lines(path, lines):
    path.write_bytes(NL.join(lines).encode("utf-8"))


def parse_blocks(fname, lines):
    """Return [(name, start, end)] -- end inclusive -- by brace-depth counting."""
    blocks = []
    i = 0
    while i < len(lines):
        m = RECIPE_HEADER.match(lines[i])
        if not m:
            i += 1
            continue
        name = m.group(1)
        depth = 0
        opened = False
        j = i + 1
        while j < len(lines):
            depth += lines[j].count("{") - lines[j].count("}")
            if lines[j].count("{"):
                opened = True
            if opened and depth == 0:
                break
            if depth < 0:
                die("%s: %s: unbalanced braces" % (fname, name))
            j += 1
        if not opened or depth != 0:
            die("%s: %s: block never closes" % (fname, name))
        blocks.append((name, i, j))
        i = j + 1
    return blocks


def block_kind(fname, name, body):
    kinds = [CATEGORY_KIND[l.strip()] for l in body if l.strip() in CATEGORY_KIND]
    if len(kinds) > 1:
        die("%s: %s: more than one category line" % (fname, name))
    return kinds[0] if kinds else None


def gate_lines(body):
    """[(index_in_body, field, value)] for every OnAddToMenu/OnTest line."""
    out = []
    for k, line in enumerate(body):
        m = GATE_LINE.match(line)
        if m:
            out.append((k, m.group(2), m.group(3)))
    return out


def gate_pair(fname, name, body):
    """The block's (menu, test) value pair, or None when it carries no gate lines."""
    gates = gate_lines(body)
    if not gates:
        return None
    menus = [g for g in gates if g[1] == "OnAddToMenu"]
    tests = [g for g in gates if g[1] == "OnTest"]
    if len(menus) != 1 or len(tests) != 1:
        die("%s: %s: expected exactly one OnAddToMenu and one OnTest line, found %d and %d"
            % (fname, name, len(menus), len(tests)))
    for g in gates:
        if not g[2].endswith(","):
            die("%s: %s: gate line without its trailing comma: %s = %s" % (fname, name, g[1], g[2]))
    return (menus[0][2][:-1], tests[0][2][:-1])


def in_scope_blocks(fname, lines):
    blocks = []
    for name, start, end in parse_blocks(fname, lines):
        body = lines[start:end + 1]
        kind = block_kind(fname, name, body)
        if kind is None:
            pair = gate_pair(fname, name, body)
            if pair and any(v.startswith("RadArcheryBowyer") for v in pair):
                die("%s: %s: out-of-scope block carries a Bowyer gate" % (fname, name))
            continue
        blocks.append((name, start, end, kind))
    if len(blocks) != EXPECTED_COUNTS[fname]:
        die("%s: expected %d Fletching-chain blocks, found %d"
            % (fname, EXPECTED_COUNTS[fname], len(blocks)))
    return blocks


def patch_sources():
    staged = []
    changed = 0
    for src, _ in FILE_MAP:
        path = CRAFTING / src
        lines = read_lines(path)
        new_lines = list(lines)
        # walk bottom-up so insertions never shift a block not yet visited
        for name, start, end, kind in reversed(in_scope_blocks(src, lines)):
            body = lines[start:end + 1]
            pair = gate_pair(src, name, body)
            slow = SLOW_PAIR[kind]
            if pair == slow:
                continue
            if kind == "single":
                if pair is not None:
                    die("%s: %s: single carries an unexpected gate pair %r" % (src, name, pair))
                cats = [k for k, l in enumerate(body) if l.strip() == "category = Fletching,"]
                indent = body[cats[0]][:len(body[cats[0]]) - len(body[cats[0]].lstrip())]
                at = start + cats[0] + 1
                new_lines[at:at] = [
                    indent + "OnAddToMenu = %s," % slow[0],
                    indent + "OnTest = %s," % slow[1],
                ]
                changed += 1
            else:
                if pair != LEGACY_BULK_PAIR:
                    die("%s: %s: bulk block carries an unexpected gate pair %r" % (src, name, pair))
                for k, field, _ in gate_lines(body):
                    line = body[k]
                    indent = line[:len(line) - len(line.lstrip())]
                    value = slow[0] if field == "OnAddToMenu" else slow[1]
                    new_lines[start + k] = indent + "%s = %s," % (field, value)
                changed += 1
        staged.append((path, lines, new_lines))
    # every file validated before any is written -- never leave the sources half-patched
    for path, lines, new_lines in staged:
        if new_lines != lines:
            write_lines(path, new_lines)
            print("patched  %s" % path.name)
        else:
            print("unchanged %s" % path.name)
    print("%d block(s) patched" % changed)


def fast_time(n):
    # round half up, minimum 1 -- never truncate; every current source time is a multiple of 10
    return max(1, (n * 7 + 5) // 10)


def fast_block(src, name, body, kind):
    pair = gate_pair(src, name, body)
    if pair != SLOW_PAIR[kind]:
        die("%s: %s: expected the slow gate pair %r, found %r -- run --patch-sources first"
            % (src, name, SLOW_PAIR[kind], pair))
    learn = [k for k, l in enumerate(body) if l.strip() == "NeedToBeLearn = false,"]
    if len(learn) != 1:
        die("%s: %s: expected exactly one 'NeedToBeLearn = false,' line, found %d"
            % (src, name, len(learn)))
    times = [k for k, l in enumerate(body) if TIME_LINE.match(l)]
    if len(times) != 1:
        die("%s: %s: expected exactly one 'time = N,' line, found %d" % (src, name, len(times)))
    out = list(body)
    head = RECIPE_HEADER.match(out[0])
    out[0] = out[0][:head.start(1)] + name + FAST_SUFFIX + out[0][head.end(1):]
    line = out[learn[0]]
    out[learn[0]] = line.replace("NeedToBeLearn = false,", "NeedToBeLearn = true,")
    m = TIME_LINE.match(out[times[0]])
    out[times[0]] = "%stime = %d," % (m.group(1), fast_time(int(m.group(2))))
    fast = FAST_PAIR[kind]
    for k, field, _ in gate_lines(body):
        indent = body[k][:len(body[k]) - len(body[k].lstrip())]
        out[k] = indent + "%s = %s," % (field, fast[0] if field == "OnAddToMenu" else fast[1])
    return out


def generate():
    names = []
    outputs = []
    for src, dst in FILE_MAP:
        lines = read_lines(CRAFTING / src)
        text = [
            "module Base",
            "{",
            "    /* GENERATED from %s -- do not edit by hand." % src,
            "       Re-run generate-bowyer-fast-recipes.py after any source change. bowyer-magazines.md */",
        ]
        for name, start, end, kind in in_scope_blocks(src, lines):
            text.append("")
            text.extend(fast_block(src, name, lines[start:end + 1], kind))
            names.append(name)
        text.extend(["}", ""])
        outputs.append((CRAFTING / dst, text))

    raw = RECIPES_JSON.read_bytes().decode("utf-8")
    data = json.loads(raw)
    missing = [n for n in names if n not in data]
    if missing:
        die("Recipes.json has no EN key for: %s" % ", ".join(missing))
    fast_keys = {n + FAST_SUFFIX: n for n in names}
    rebuilt = []
    for key, value in data.items():
        if key in fast_keys:
            continue  # re-inserted beside its source below, so re-runs are byte-identical
        rebuilt.append((key, value))
        if key + FAST_SUFFIX in fast_keys:
            rebuilt.append((key + FAST_SUFFIX, value + EN_SUFFIX))
    json_text = "{" + NL + ("," + NL).join(
        "    %s: %s" % (json.dumps(k, ensure_ascii=False), json.dumps(v, ensure_ascii=False))
        for k, v in rebuilt) + NL + "}" + NL

    # everything validated before anything is written
    for path, text in outputs:
        write_lines(path, text)
        print("wrote %s" % path.name)
    RECIPES_JSON.write_bytes(json_text.encode("utf-8"))
    print("wrote Recipes.json (%d Fast keys)" % len(fast_keys))
    print("%d Fast recipe(s) generated" % len(names))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args == ["--patch-sources"]:
        patch_sources()
    elif args == []:
        generate()
    else:
        die("usage: generate-bowyer-fast-recipes.py [--patch-sources]")
