#!/usr/bin/env python3
"""Audit every item tag this mod declares -- that it RESOLVES, and that nothing
vanilla eats the item because of it.

Two silent failures live here, and the mod has shipped one of them.

WHAT SHIPPED. All six arrows carried `Tags = base:ammo`, copied off the vanilla loose-
bullet template. That tag has exactly one consumer game-wide -- craftRecipe
GatherGunpowder (media/scripts/generated/recipes/recipes_ammunition.txt) takes
`item 1 tags[base:ammo] mode:destroy` and hands back Base.GunPowder. Tag inputs match by
tag, not by item list, so every arrow in the mod could be disassembled into gunpowder by
anyone holding pliers. Nothing in console.txt, nothing in the recipe files we own.

WHAT COULD SHIP NEXT. You cannot invent a tag from an item script. Item.doParam resolves
the Tags field with `this.itemTags.add(ItemTag.get(ResourceLocation.of(tag)))`
(Item.java:2829), ItemTag.get is a plain registry map lookup (ItemTag.java:473 ->
Registry.java:42), and HashSet.add accepts the null it returns for an unregistered name.
No throw, no log -- I grepped the engine for an unknown-tag warning and there is none.
The item just holds a null tag: hasTag() is false forever, and ItemFilterScript.java:201
NPEs on `Registries.ITEM_TAG.getLocation(t).getPath()` the moment a tag-based item filter
iterates that set.

Custom tags ARE possible, but only through media/registries.lua. ModRegistries.init()
runs each enabled mod's registries.lua BEFORE scripts parse -- verified in the shipped jar,
not just the decompile, at GameWindow.initShared():

    127: invokestatic  zombie/scripting/objects/ModRegistries.init:()V
    145: invokevirtual zombie/scripting/ScriptManager.Load:()V

so a tag registered there exists by the time the Tags field is read. The base namespace is
refused for mods (RegistryReset.createLocation throws IllegalArgumentException), which is
also why mod tags survive only until Registry.reset() drops every non-base entry
(Registry.java:58-68, fired from Core.java:3902 / IngameState.java:958) and registries.lua
re-adds them next boot.

Checks:
  * every tag on every RadArchery item resolves -- base: names against the shipped jar's
    ItemTag registry, namespaced ones against registries.lua. An unresolvable tag is a
    null in the item's tag set.
  * no tag we carry is consumed by a vanilla recipe (any tags[...] input row that is not
    mode:keep). This is the gunpowder regression guard.
  * ItemTag.register calls are namespaced, unguarded, and live in registries.lua -- the
    only file that runs early enough.
  * no dead registration: every registered tag is carried by at least one item.
  * the arrow tag is on exactly the arrows in RadArchery.BowArrows -- not on the off-hand
    display arrows, which are engine-managed props and must never be a crafting input.

The vanilla checks degrade to a NOTE when the game install is not present, the same way
translation-audit.py treats its vanilla folder. The mod-only checks always run.

Usage:  python tools/item-tag-audit.py
Exit code 0 = clean, 1 = problems found.
"""

import re
import struct
import sys
import zipfile
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SCRIPTS = MOD / "42" / "media" / "scripts"
REGISTRIES = MOD / "42" / "media" / "registries.lua"
REGISTRY_LUA = MOD / "42" / "media" / "lua" / "shared" / "RadArcheryRegistry.lua"

PZ_CANDIDATES = [
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]

ARROW_TAG = "radarchery:arrow"

ITEM_RE = re.compile(r"\bitem\s+([A-Za-z0-9_]+)\s*\{", re.I)
RECIPE_RE = re.compile(r"\bcraftRecipe\s+([A-Za-z0-9_]+)\s*\{", re.I)
TAGS_INPUT_RE = re.compile(r"tags\[([^\]]*)\]", re.I)


# --------------------------------------------------------------------------- helpers

def blocks(text, header_re):
    """Yield (name, body) per `<kw> Name { ... }`, brace-matched so nested blocks
    (model blocks inside an item, inputs blocks inside a recipe) do not truncate it."""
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


def normalize(tag):
    """ResourceLocation.of: split once on ':', default the namespace to base, lowercase
    both halves (ResourceLocation.java:19-26,29-34). `Firearm` IS `base:firearm`."""
    tag = tag.strip()
    ns, sep, path = tag.partition(":")
    if not sep:
        ns, path = "base", ns
    return f"{ns.lower()}:{path.lower()}"


# ------------------------------------------------------- the vanilla ItemTag registry

def _constant_pool(data):
    """Parse a .class constant pool -> list indexed by pool index."""
    n = struct.unpack_from(">H", data, 8)[0]
    pool, i, off = [None] * n, 1, 10
    while i < n:
        tag = data[off]
        off += 1
        if tag == 1:                                   # Utf8
            ln = struct.unpack_from(">H", data, off)[0]
            pool[i] = data[off + 2:off + 2 + ln].decode("utf-8", "replace")
            off += 2 + ln
        elif tag in (3, 4, 9, 10, 11, 12, 17, 18):     # int/float/refs/NameAndType/dynamic
            pool[i] = struct.unpack_from(">HH", data, off)
            off += 4
        elif tag in (5, 6):                            # long/double take two slots
            pool[i] = None
            off += 8
            i += 1
        elif tag in (7, 8, 16, 19, 20):                # class/string/methodtype/module
            pool[i] = struct.unpack_from(">H", data, off)[0]
            off += 2
        elif tag == 15:                                # methodhandle
            off += 3
        else:
            raise ValueError(f"unknown constant pool tag {tag}")
        i += 1
    return pool, off


def _clinit_code(data, pool, off):
    """Byte code of <clinit>, or None."""
    off += 6                                                    # access, this, super
    off += 2 + 2 * struct.unpack_from(">H", data, off)[0]       # interfaces

    def skip_members():
        nonlocal off
        count = struct.unpack_from(">H", data, off)[0]
        off += 2
        out = []
        for _ in range(count):
            name = pool[struct.unpack_from(">H", data, off + 2)[0]]
            off += 6
            attrs, code = struct.unpack_from(">H", data, off)[0], None
            off += 2
            for _ in range(attrs):
                aname = pool[struct.unpack_from(">H", data, off)[0]]
                alen = struct.unpack_from(">I", data, off + 2)[0]
                body = data[off + 6:off + 6 + alen]
                if aname == "Code":
                    clen = struct.unpack_from(">I", body, 4)[0]
                    code = body[8:8 + clen]
                off += 6 + alen
            out.append((name, code))
        return out

    skip_members()                                              # fields
    for name, code in skip_members():                           # methods
        if name == "<clinit>":
            return code
    return None


def vanilla_item_tags(pz_root):
    """Every ItemTag the engine registers, read out of the shipped jar.

    The registry is closed: ItemTag's ~459 constants all come from a PRIVATE
    registerBase(), and no engine code calls the public register(). So the static
    initializer IS the list. Each entry compiles to `ldc "Name"; invokestatic
    registerBase`, which is what we scan for -- then confirm the constant really is a
    String and the method really is registerBase, so a stray opcode-shaped operand byte
    cannot fake a match.
    """
    jar = pz_root / "projectzomboid.jar"
    with zipfile.ZipFile(jar) as z:
        data = z.read("zombie/scripting/objects/ItemTag.class")

    pool, off = _constant_pool(data)
    code = _clinit_code(data, pool, off)
    if code is None:
        raise ValueError("ItemTag.class has no <clinit>")

    def utf8_of_string(idx):
        entry = pool[idx] if 0 < idx < len(pool) else None
        return pool[entry] if isinstance(entry, int) else None

    def is_register_base(idx):
        ref = pool[idx] if 0 < idx < len(pool) else None
        if not isinstance(ref, tuple):
            return False
        nat = pool[ref[1]]
        return isinstance(nat, tuple) and pool[nat[0]] == "registerBase"

    names, i = set(), 0
    while i < len(code) - 3:
        if code[i] == 0x12:                                     # ldc <u1>
            s, nxt = utf8_of_string(code[i + 1]), i + 2
        elif code[i] == 0x13:                                   # ldc_w <u2>
            s, nxt = utf8_of_string(struct.unpack_from(">H", code, i + 1)[0]), i + 3
        else:
            i += 1
            continue
        if s and nxt + 2 < len(code) and code[nxt] == 0xB8:      # invokestatic
            if is_register_base(struct.unpack_from(">H", code, nxt + 1)[0]):
                names.add(normalize(s))
        i += 1
    return names


# ------------------------------------------------------ vanilla tag-consuming recipes

def consuming_recipes(pz_root):
    """{normalized tag -> [recipe names]} for every vanilla input row that eats the item.

    A row is consuming unless it says mode:keep. The default is ItemApplyMode.Normal
    (InputScript.java:69), not Keep -- vanilla's own unmoded rows (tags[base:concrete],
    the leather rows) are consumed -- so only an explicit keep is safe.
    """
    out = {}
    for path in sorted((pz_root / "media" / "scripts").rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        if "craftRecipe" not in text:
            continue
        for name, body in blocks(text, RECIPE_RE):
            for line in body.splitlines():
                if "tags[" not in line or "mode:keep" in line.lower():
                    continue
                for m in TAGS_INPUT_RE.finditer(line):
                    for tag in m.group(1).split(";"):
                        if tag.strip():
                            out.setdefault(normalize(tag), []).append(name)
    return out


# --------------------------------------------------------------------------- the mod

def mod_item_tags():
    """{normalized tag -> [item names]} across every shipped item script."""
    out = {}
    for path in sorted(SCRIPTS.rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for name, body in blocks(text, ITEM_RE):
            raw = field(body, "Tags")
            if not raw:
                continue
            for tag in raw.split(";"):
                if tag.strip():
                    out.setdefault(normalize(tag), []).append(name)
    return out


def registered_tags():
    """Tags registries.lua registers, plus defects in HOW it registers them."""
    text = REGISTRIES.read_text(encoding="utf-8", errors="replace")
    tags, problems = set(), []

    for line in text.splitlines():
        stripped = line.strip()
        if "ItemTag.register" not in stripped or stripped.startswith("--"):
            continue
        # A guarded call is a silent no-op that reports success -- the exact failure class
        # this mod's audits exist to prevent. Same rule as addVariableToSyncList.
        if re.search(r"\bif\b.*\bItemTag\b", stripped):
            problems.append(f"guarded ItemTag.register -- it must fail loudly: {stripped}")
        m = re.search(r'ItemTag\.register\(\s*"([^"]+)"', stripped)
        if not m:
            problems.append(f"cannot read the tag id out of: {stripped}")
            continue
        tag = normalize(m.group(1))
        if tag.startswith("base:"):
            problems.append(
                f"{tag!r} registers in the base namespace -- RegistryReset.createLocation "
                f"throws IllegalArgumentException at boot, before any script parses"
            )
        tags.add(tag)
    return tags, problems


def arrow_items():
    """Item names (bare, no module) from RadArchery.BowArrows."""
    reg = REGISTRY_LUA.read_text(encoding="utf-8", errors="replace")
    body = reg.split("RadArchery.BowArrows", 1)[-1]
    body = body.split("\n}", 1)[0]
    return {k.split(".")[-1] for k in re.findall(r'item\s*=\s*"([^"]+)"', body)}


# ----------------------------------------------------------------------------- main

def main():
    problems, notes = [], []

    carried = mod_item_tags()
    registered, reg_problems = registered_tags()
    problems.extend(reg_problems)

    pz = next((p for p in PZ_CANDIDATES if (p / "projectzomboid.jar").is_file()), None)
    vanilla, consumed = None, None
    if pz is None:
        notes.append(
            "Project Zomboid install not found -- the vanilla checks (tag resolves, no "
            "recipe eats it) did NOT run. Add this box's path to PZ_CANDIDATES."
        )
    else:
        try:
            vanilla = vanilla_item_tags(pz)
            consumed = consuming_recipes(pz)
        except Exception as exc:                       # noqa: BLE001 -- report, don't mask
            vanilla, consumed = None, None
            notes.append(f"could not read the vanilla registry from {pz}: {exc!r}")

    # 1. every carried tag resolves to a real ItemTag.
    for tag, items in sorted(carried.items()):
        if tag in registered:
            continue
        if tag.startswith("base:"):
            if vanilla is None:
                continue                                # covered by the note above
            if tag not in vanilla:
                problems.append(
                    f"{tag!r} on {', '.join(sorted(items))} is not a registered ItemTag. "
                    f"ItemTag.get returns null and the item silently holds a null tag "
                    f"(hasTag always false; ItemFilterScript.java:201 NPEs on it). "
                    f"Mod tags must be namespaced and registered in registries.lua."
                )
        else:
            problems.append(
                f"{tag!r} on {', '.join(sorted(items))} is namespaced but registries.lua "
                f"never registers it -- it resolves to null at parse time"
            )

    # 2. nothing vanilla eats an item because of a tag we chose.
    if consumed is not None:
        for tag, items in sorted(carried.items()):
            eaters = consumed.get(tag)
            if eaters:
                problems.append(
                    f"{tag!r} on {', '.join(sorted(items))} is a consumed input to vanilla "
                    f"craftRecipe {', '.join(sorted(set(eaters)))} -- the item can be "
                    f"crafted away by anyone who has the other inputs"
                )

    # 3. no dead registrations.
    for tag in sorted(registered - set(carried)):
        problems.append(f"registries.lua registers {tag!r} but no item carries it")

    # 4. the arrow tag sits on exactly the arrows.
    expected = arrow_items()
    actual = set(carried.get(ARROW_TAG, []))
    for miss in sorted(expected - actual):
        problems.append(f"{miss} is in RadArchery.BowArrows but does not carry {ARROW_TAG}")
    for extra in sorted(actual - expected):
        problems.append(
            f"{extra} carries {ARROW_TAG} but is not in RadArchery.BowArrows -- the "
            f"off-hand display arrows are engine-managed props, never crafting inputs"
        )

    print(f"tags carried by mod items : {len(carried)}")
    for tag, items in sorted(carried.items()):
        if tag in registered:
            where = "registries.lua"
        elif vanilla is not None and tag in vanilla:
            where = "vanilla"
        elif vanilla is None:
            where = "unchecked"
        else:
            where = "UNRESOLVED"
        eaters = sorted(set((consumed or {}).get(tag, [])))
        eaten = f"  <- eaten by {', '.join(eaters)}" if eaters else ""
        print(f"  [{where:>14}] {tag}  on {len(items)} item(s){eaten}")
    print(f"arrow tag on             : {len(actual)} of {len(expected)} BowArrows items")

    for n in notes:
        print(f"\nNOTE: {n}")

    if problems:
        print(f"\n{len(problems)} problem(s):")
        for p in problems:
            print(f"  * {p}")
        return 1

    print("\nclean -- every tag resolves, and nothing vanilla eats an item for carrying one")
    return 0


if __name__ == "__main__":
    sys.exit(main())
