#!/usr/bin/env python3
"""Offline audit: the Archery skill books must be wired end to end.

A skill book is two halves that know nothing about each other, and the join between them is
a STRING. `SkillTrained = Archery` on the item is a free-form field -- Item.java:2970-2971
stores it verbatim and hands it to Literature.setSkillTrained (:2049); nothing in Java ever
resolves it to a perk. The resolution is a Lua table lookup, `SkillBook[getSkillTrained()]`,
in ISReadABook.lua:105. So the two halves can disagree and the game will not say so.

Every failure below is quiet, and most of them look like a balance decision rather than a bug:

  * THE ITEM AND THE TABLE SPELLING DIFFERENTLY -- `SkillTrained = Archery` against
    SkillBook["archery"] -- produces a book that reads to completion and trains nothing.
    There is no error: ISReadABook checks `if SkillBook[...] then` at :80 and simply skips
    the award. To the player it is a book that "does not work"; to a later reader it looks
    like the feature was never finished.
  * A WRONG `LvlSkillTrained` is worse than a wrong number. ISReadABook.lua:492-502 selects
    the XP multiplier by switching on exactly 1, 3, 5, 7 and 9, and prints
    'ERROR: book has unhandled skill level' for anything else -- after which the book still
    reads, still consumes the hours, and multiplies nothing.
  * A MISSING `ItemType = base:literature` does not produce a broken book. It produces a
    normal InventoryItem: Item.java:2043 is what selects the LITERATURE branch and constructs
    a Literature at all, so without it every literature field on the item is inert and the
    item cannot be read. Note that `Type = ...`, which the rest of this mod's items carry,
    has NO parse branch in Item.java -- it cannot substitute.
  * THE WRONG MULTIPLIER LADDER is invisible. Vanilla runs two: 3/5/8/12/16 for the crafting
    skills and 1.5/2.5/4/6/8 for the combat ones. Archery sits beside Aiming and Reloading
    under parent = Firearm, so it takes theirs -- and this tool re-derives that ladder from
    the INSTALLED GAME rather than hardcoding it, because a hardcoded copy of someone else's
    balance number is a copy that goes stale silently.
  * A TIER MULTIPLIER OF 1.0 OR LESS never applies at all: IsoGameCharacter$XP.AddXP guards
    the multiply with `if (multiplier > 1.0F)` (:18203-18206).
  * REGISTERING FROM `lua/client` works in single player and on the host, and does nothing on
    a dedicated server, which loads lua/client checksum-only (GameServer.java:1453).

  * ART THAT DRIFTS FROM THE BOOK IT BORROWS. These books ship no art: Icon, StaticModel and
    WorldStaticModel are BookReloading's, and all three are re-derived here from the
    INSTALLED GAME rather than hardcoded. An unresolvable model name is the quiet one --
    the script manager simply has nothing to draw and the book is invisible on the ground,
    with nothing in console.txt.

What this tool does NOT own: the loot placement, which is `luajit tools/loot-audit-offline.lua`
(it checks the books are findable in each camping, fishing, hunting store and library);
and whether an icon resolves at all, which is `python tools/icon-audit.py` (it knows to look
in the base game's texture packs for an icon a mod does not ship).

Usage:  python RadArchery/tools/skillbook-audit.py
"""

import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
MEDIA = MOD / "42" / "media"

BOOKS_SCRIPT = MEDIA / "scripts" / "literature" / "RadArcheryBooks.txt"
BOOKS_LUA = MEDIA / "lua" / "server" / "RadArcheryBooks.lua"
LOOT_LUA = MEDIA / "lua" / "server" / "item" / "RadArcheryLoot.lua"
PERKS = MEDIA / "perks.txt"
MODELS_DIR = MEDIA / "models_x"
TEXTURES_DIR = MEDIA / "textures"
ITEMNAME_EN = MEDIA / "lua" / "shared" / "Translate" / "EN" / "ItemName.json"

PZ_CANDIDATES = [
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]

SKILL = "Archery"
BOOK_PREFIX = "BookArchery"

# The vanilla book whose ART these items borrow. Deliberately NOT the same book as TWIN
# below: the loot placement and the multiplier ladder are copied from Aiming, while the
# icon and models are Reloading's. Aiming's art is Book12 and Reloading's is Book13, so
# collapsing these two constants into one would silently change what the books look like.
ART_TWIN = "BookReloading"

# Where vanilla declares the models those items name. Both files are read; the item defs
# give the names and the model file proves they resolve.
VANILLA_ITEMS = ("scripts", "generated", "items", "literature.txt")
VANILLA_MODELS = ("scripts", "generated", "models_items.txt")

# The vanilla twin whose ladder and tier shape this mod copies. Aiming and Reloading are
# identical in both, and Aiming is the one read. The loot placement no longer follows it --
# an archery manual belongs in a camping store, not on an army surplus shelf.
TWIN = "Aiming"

# Vanilla's tier shape, from media/scripts/generated/items/literature.txt. LvlSkillTrained is
# the load-bearing one -- see the ISReadABook switch in the docstring. NumberOfPages only sets
# how long the read takes, but it is part of "the same as the vanilla books" and drifts easily.
TIERS = {
    1: {"LvlSkillTrained": 1, "NumLevelsTrained": 2, "NumberOfPages": 220},
    2: {"LvlSkillTrained": 3, "NumLevelsTrained": 2, "NumberOfPages": 260},
    3: {"LvlSkillTrained": 5, "NumLevelsTrained": 2, "NumberOfPages": 300},
    4: {"LvlSkillTrained": 7, "NumLevelsTrained": 2, "NumberOfPages": 340},
    5: {"LvlSkillTrained": 9, "NumLevelsTrained": 2, "NumberOfPages": 380},
}

ITEM_RE = re.compile(r"\bitem\s+([A-Za-z0-9_]+)\s*\{", re.I)
MODEL_RE = re.compile(r"\bmodel\s+([A-Za-z0-9_]+)\s*\{", re.I)


# --------------------------------------------------------------------------- helpers

def strip_block_comments(text):
    """Remove /* ... */ blocks. PZ script files have no // form."""
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def lua_code(text):
    """Lua source with -- comments and --[[ ]] blocks removed.

    Every check on a Lua file runs against this, in both directions. A "must appear" check
    reading raw text passes on a file that only MENTIONS the call in a comment -- and the
    files here explain themselves at length, so that is not a hypothetical. A "must not
    appear" check reading raw text fails on the comment explaining the ban.
    """
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    return re.sub(r"--[^\n]*", "", text)


def blocks(text, header_re):
    """Yield (name, body) per `<kw> Name { ... }`, brace-matched so a nested model block
    inside an item does not truncate the item."""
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
    m = re.search(r"^\s*{}\s*=\s*([^,\n]+)".format(re.escape(name)), body, re.I | re.M)
    return m.group(1).strip() if m else None


def find_pz_root():
    for candidate in PZ_CANDIDATES:
        if (candidate / "media" / "scripts").is_dir():
            return candidate
    return None


# --------------------------------------------------------------------------- checks

def check_item_scripts(defects):
    """The five item blocks, against vanilla's tier shape. Returns the model names used."""
    if not BOOKS_SCRIPT.is_file():
        defects.append("{} does not exist -- the skill books ship no item scripts."
                       .format(BOOKS_SCRIPT))
        return set(), None

    text = strip_block_comments(BOOKS_SCRIPT.read_text(encoding="utf-8"))
    items = dict(blocks(text, ITEM_RE))
    models = set()
    skill_trained = None

    for tier, expected in sorted(TIERS.items()):
        name = "{}{}".format(BOOK_PREFIX, tier)
        if name not in items:
            defects.append(
                "{} declares no `item {}`. Vanilla ships five tiers per skill and the loot "
                "placement injects all five, so a missing one is an entry pointing at nothing."
                .format(BOOKS_SCRIPT.name, name))
            continue
        body = items[name]

        for key, want in expected.items():
            got = field(body, key)
            if got is None:
                defects.append("{}: no `{}` field.".format(name, key))
            elif got != str(want):
                extra = ""
                if key == "LvlSkillTrained":
                    extra = (" ISReadABook.lua:492-502 switches on exactly 1/3/5/7/9 and "
                             "prints 'ERROR: book has unhandled skill level' otherwise -- "
                             "the book would still read and still multiply nothing.")
                defects.append("{}: {} is {} but vanilla's tier {} uses {}.{}"
                               .format(name, key, got, tier, want, extra))

        item_type = field(body, "ItemType")
        if item_type != "base:literature":
            defects.append(
                "{}: ItemType is {!r}, not 'base:literature'. Item.java:2043 is what selects "
                "the LITERATURE branch and constructs a Literature at all; without it every "
                "literature field on this item is inert and the book cannot be read. `Type = "
                "...` has no parse branch in Item.java and cannot substitute."
                .format(name, item_type))

        category = field(body, "DisplayCategory")
        if category != "SkillBook":
            defects.append("{}: DisplayCategory is {!r}, not 'SkillBook' -- it would not sort "
                           "with the other skill books in the inventory."
                           .format(name, category))

        trained = field(body, "SkillTrained")
        if trained is None:
            defects.append("{}: no `SkillTrained` field -- it trains nothing.".format(name))
        else:
            if skill_trained is None:
                skill_trained = trained
            elif trained != skill_trained:
                defects.append("{}: SkillTrained is {!r} but a sibling tier uses {!r}. One "
                               "spelling per skill -- SkillBook is keyed on this string."
                               .format(name, trained, skill_trained))
            if trained != SKILL:
                defects.append("{}: SkillTrained is {!r}, expected {!r}."
                               .format(name, trained, SKILL))

        for key in ("StaticModel", "WorldStaticModel"):
            value = field(body, key)
            if value is None:
                defects.append("{}: no `{}` -- the book renders as nothing {}."
                               .format(name, key,
                                       "in hand while reading" if key == "StaticModel"
                                       else "on the ground"))
            else:
                models.add(value)

        if field(body, "Icon") is None:
            defects.append("{}: no `Icon` -- the inventory slot renders blank.".format(name))

    unexpected = [n for n in items if n.startswith(BOOK_PREFIX)
                  and n not in {"{}{}".format(BOOK_PREFIX, t) for t in TIERS}]
    for name in sorted(unexpected):
        defects.append(
            "{}: unexpected extra tier. Only {}1..{} are handled by ISReadABook's multiplier "
            "switch.".format(name, BOOK_PREFIX, len(TIERS)))

    return models, skill_trained


def vanilla_book_art(defects):
    """{tier: {"Icon":..., "StaticModel":..., "WorldStaticModel":...}} for the art twin.

    Read out of the installed game rather than written down here. These books deliberately
    ship no art of their own, so "the same as the Reloading book" is the entire
    specification -- and a specification restated as five literals in an audit is one that
    stops matching the thing it describes without anyone noticing.

    Returns None when the game cannot be found. That is a note, not a failure: every other
    check in this file still runs.
    """
    root = find_pz_root()
    if root is None:
        return None
    path = root.joinpath("media", *VANILLA_ITEMS)
    if not path.is_file():
        return None

    text = strip_block_comments(path.read_text(encoding="utf-8", errors="replace"))
    items = dict(blocks(text, ITEM_RE))
    art = {}
    for tier in TIERS:
        body = items.get("{}{}".format(ART_TWIN, tier))
        if body is None:
            continue
        art[tier] = {key: field(body, key)
                     for key in ("Icon", "StaticModel", "WorldStaticModel")}
    if len(art) != len(TIERS):
        defects.append(
            "could not read all {} tiers of {} out of {} -- found {}. The base game has "
            "changed that file; re-check the books' art by hand."
            .format(len(TIERS), ART_TWIN, path.name, len(art)))
        return None
    return art


def vanilla_model_names(pz_root):
    """Every `model X` the base game declares, so a borrowed model can be confirmed."""
    if pz_root is None:
        return None
    path = pz_root.joinpath("media", *VANILLA_MODELS)
    if not path.is_file():
        return None
    text = strip_block_comments(path.read_text(encoding="utf-8", errors="replace"))
    return {name for name, _ in blocks(text, MODEL_RE)} or None


def check_art(defects, models):
    """The art fields, against the vanilla book they borrow -- and the models they name.

    Two separate questions, and both matter:
      * do our five items name the same Icon / StaticModel / WorldStaticModel as the vanilla
        tier they copy (including vanilla's own open-to-closed ground split at tier 4)?
      * does every model name actually resolve, whether it is one of ours or vanilla's?
    """
    if not BOOKS_SCRIPT.is_file():
        return

    text = strip_block_comments(BOOKS_SCRIPT.read_text(encoding="utf-8"))
    items = dict(blocks(text, ITEM_RE))
    declared = dict(blocks(text, MODEL_RE))

    # --- the fields, tier by tier, against the twin -------------------------
    art = vanilla_book_art(defects)
    if art is None:
        print("note: Project Zomboid install not found -- the books' art could not be "
              "checked against vanilla's {} items.".format(ART_TWIN))
    else:
        for tier in sorted(TIERS):
            body = items.get("{}{}".format(BOOK_PREFIX, tier))
            if body is None:
                continue
            for key, want in sorted(art[tier].items()):
                got = field(body, key)
                if got != want:
                    extra = ""
                    if key == "WorldStaticModel":
                        extra = (" Vanilla splits the ground model at tier 4 -- an open book "
                                 "for tiers 1-3 and a closed one for 4-5 -- so a single value "
                                 "across all five is a visible difference from the books "
                                 "these copy.")
                    defects.append(
                        "{}{}: {} is {!r} but {}{} uses {!r}. These books borrow their art "
                        "wholesale; a field that drifts is one nobody chose.{}"
                        .format(BOOK_PREFIX, tier, key, got, ART_TWIN, tier, want, extra))

    # --- every model name must resolve somewhere ---------------------------
    vanilla_models = vanilla_model_names(find_pz_root())
    for model in sorted(models):
        if model in declared:
            body = declared[model]
            mesh = field(body, "mesh")
            texture = field(body, "texture")
            if not mesh:
                defects.append("model {}: no `mesh`.".format(model))
            elif not (MODELS_DIR / "{}.fbx".format(mesh)).is_file():
                defects.append("model {}: mesh = {} but {}/{}.fbx does not exist."
                               .format(model, mesh, MODELS_DIR.name, mesh))
            if not texture:
                defects.append("model {}: no `texture`.".format(model))
            elif not (TEXTURES_DIR / "{}.png".format(texture)).is_file():
                defects.append("model {}: texture = {} but {}/{}.png does not exist."
                               .format(model, texture, TEXTURES_DIR.name, texture))
            # Both attachments, and the reason each is required. `world` places the book on
            # the ground; Bip01_Prop2 is the prop bone vanilla's own book models attach to,
            # and it is what puts the book in the character's hands while reading. A model
            # with only `world` is not an error -- the book just reads with empty hands.
            #
            # This branch is dormant while the books borrow vanilla's models. It is kept
            # because the moment anyone declares a model here again these are the two things
            # they will forget, and the failure is silent both times.
            for attachment in ("world", "Bip01_Prop2"):
                if not re.search(r"\battachment\s+{}\b".format(re.escape(attachment)), body):
                    defects.append(
                        "model {}: no `attachment {}` block. {}"
                        .format(model, attachment,
                                "The book would lie at the tile origin rather than where it "
                                "was dropped." if attachment == "world"
                                else "Vanilla's book models attach to this prop bone; without "
                                     "it the reading animation plays with empty hands."))
        elif vanilla_models is None:
            print("note: vanilla model declarations could not be read -- {} was not confirmed "
                  "to resolve.".format(model))
        elif model not in vanilla_models:
            # Not ours and not vanilla's. This is the quiet one: an unresolved model name
            # does not error, the script manager just has nothing to draw.
            defects.append(
                "model {} is referenced by an item but declared neither in {} nor by the base "
                "game. An unresolved model name does not error -- the book is simply "
                "invisible on the ground.".format(model, BOOKS_SCRIPT.name))


def check_perk(defects, skill_trained):
    """The perk the books name must be the perk this mod actually declares."""
    if not PERKS.is_file():
        defects.append("{} does not exist.".format(PERKS))
        return

    text = strip_block_comments(PERKS.read_text(encoding="utf-8"))
    declared = re.findall(r"^\s*perk\s+([A-Za-z0-9_]+)", text, re.M)
    if skill_trained and skill_trained not in declared:
        defects.append(
            "the books declare SkillTrained = {} but perks.txt declares {}. The join is a "
            "string with no engine-side validation, so this mismatch is silent: the book "
            "reads to completion and awards nothing."
            .format(skill_trained, " / ".join(declared) or "no perk at all"))


def vanilla_ladder(defects):
    """Read the twin skill's multiplier ladder out of the installed game.

    Hardcoding 1.5/2.5/4/6/8 here would be a copy of someone else's balance number, and a
    copy is a thing that goes stale without saying so. Returning None means the game could
    not be located, which is a note rather than a failure -- the audit still runs everywhere
    else, it just cannot make this particular comparison.
    """
    root = find_pz_root()
    if root is None:
        return None
    path = root / "media" / "lua" / "server" / "XpSystem" / "XPSystem_SkillBook.lua"
    if not path.is_file():
        return None

    text = path.read_text(encoding="utf-8", errors="replace")
    ladder = {}
    for tier in TIERS:
        m = re.search(r'SkillBook\["{}"\]\.maxMultiplier{}\s*=\s*([\d.]+)'
                      .format(TWIN, tier), text)
        if m:
            ladder[tier] = float(m.group(1))
    if len(ladder) != len(TIERS):
        defects.append(
            "could not read {}'s full multiplier ladder out of {} -- found {} of {} tiers. "
            "The base game has changed the shape of that file; re-check the ladder by hand."
            .format(TWIN, path.name, len(ladder), len(TIERS)))
        return None
    return ladder


def check_registration(defects):
    """The Lua half: where it lives, what it registers, and that it fails loudly."""
    if not BOOKS_LUA.is_file():
        defects.append(
            "{} does not exist. Without it SkillBook has no {!r} entry, and the books read to "
            "completion and train nothing -- ISReadABook.lua:80 skips a missing entry without "
            "an error.".format(BOOKS_LUA, SKILL))
        return

    parts = BOOKS_LUA.relative_to(MEDIA / "lua").parts
    if parts[0] == "client":
        defects.append(
            "{} is under lua/client. A dedicated server loads lua/client checksum-only "
            "(GameServer.java:1453), so the registration would work in single player and on "
            "the host and silently not exist on a server.".format(BOOKS_LUA.name))

    raw = BOOKS_LUA.read_text(encoding="utf-8")
    code = lua_code(raw)

    if 'SkillBook["{}"]'.format(SKILL) not in code:
        defects.append('{} never assigns SkillBook["{}"] in code (a mention in a comment does '
                       "not count).".format(BOOKS_LUA.name, SKILL))
        return

    if not re.search(r"perk\s*=\s*Perks\.{}\b".format(SKILL), code):
        defects.append('{}: SkillBook["{}"] does not set `perk = Perks.{}`. ISReadABook passes '
                       "this straight to addXpMultiplier and to getPerkLevel; a nil perk "
                       "throws the moment the book is read."
                       .format(BOOKS_LUA.name, SKILL, SKILL))

    if "XPSystem_SkillBook" not in code:
        defects.append(
            "{} does not require 'XpSystem/XPSystem_SkillBook'. It happens to work today "
            "because mod Lua loads after the base game's, but that is load order rather than "
            "a guarantee, and assigning into a nil SkillBook throws at load."
            .format(BOOKS_LUA.name))

    # The failure branch must PRINT. A silent `if Perks.Archery == nil then return end` is the
    # exact failure class this codebase is designed against: the books would then be
    # unregistered, right-clicking one would error in ISInventoryPaneContextMenu.lua:1061, and
    # nothing would connect that error back to perks.txt.
    guard = re.search(r"if\s+Perks\.{}\s*==\s*nil\s+then(.{{0,400}}?)end".format(SKILL),
                      code, re.S)
    if not guard:
        defects.append(
            "{} does not guard on `Perks.{} == nil`. A malformed 42/media/perks.txt is dropped "
            "at startup with only a debug-log warning (CustomPerks.java:98-123), after which "
            "this file would register an entry whose perk is nil."
            .format(BOOKS_LUA.name, SKILL))
    elif "print" not in guard.group(1):
        defects.append(
            "{}: the `Perks.{} == nil` branch does not print. A silent return leaves the books "
            "unregistered, and the only symptom is an error from "
            "ISInventoryPaneContextMenu.lua:1061 on right-click that names nothing of this mod."
            .format(BOOKS_LUA.name, SKILL))

    ladder = vanilla_ladder(defects)
    got = {}
    for tier in TIERS:
        m = re.search(r"maxMultiplier{}\s*=\s*([\d.]+)".format(tier), code)
        if not m:
            defects.append('{}: SkillBook["{}"] has no maxMultiplier{}. ISReadABook.lua:'
                           "492-502 reads one per tier and leaves the multiplier nil "
                           "otherwise.".format(BOOKS_LUA.name, SKILL, tier))
        else:
            got[tier] = float(m.group(1))

    for tier, value in sorted(got.items()):
        if value <= 1.0:
            defects.append(
                "{}: maxMultiplier{} is {} -- IsoGameCharacter$XP.AddXP only applies the "
                "multiplier when it is strictly greater than 1.0 (:18203-18206), so this tier "
                "would read to completion and award nothing extra."
                .format(BOOKS_LUA.name, tier, value))

    if ladder is None:
        print("note: Project Zomboid install not found -- the multiplier ladder could not be "
              "checked against vanilla's {} books.".format(TWIN))
    else:
        for tier in sorted(TIERS):
            if tier in got and abs(got[tier] - ladder[tier]) > 1e-9:
                defects.append(
                    "{}: maxMultiplier{} is {} but vanilla's {} books use {}. Archery is a "
                    "combat skill under parent = Firearm and takes the combat ladder, not the "
                    "crafting one -- copying 3/5/8/12/16 would make archery books twice as "
                    "strong as the firearm books they are modelled on."
                    .format(BOOKS_LUA.name, tier, got[tier], TWIN, ladder[tier]))

    ordered = [got[t] for t in sorted(got)]
    if ordered != sorted(ordered) or len(set(ordered)) != len(ordered):
        defects.append("{}: the multiplier ladder does not rise strictly with tier ({}). A "
                       "later tier that is not stronger is a transcription slip."
                       .format(BOOKS_LUA.name, ordered))


def check_loot_wiring(defects):
    """The book placement's wiring only. The placement itself is loot-audit-offline.lua's."""
    if not LOOT_LUA.is_file():
        defects.append("{} does not exist.".format(LOOT_LUA))
        return

    code = lua_code(LOOT_LUA.read_text(encoding="utf-8"))

    if "injectBooks" not in code:
        defects.append("{} never injects the skill books -- they would spawn in no container "
                       "in the world.".format(LOOT_LUA.name))
        return

    if not re.search(r"^\s*injectBooks\s*\(\s*\)", code, re.M):
        defects.append("{} defines injectBooks but never calls it from injectLoot."
                       .format(LOOT_LUA.name))

    # The placement table itself. Checked as a table WITH ENTRIES rather than as a name: an
    # empty BOOK_LISTS leaves injectBooks looping over nothing, which is the same silent
    # never-spawns as deleting the call, in a file that still reads as fully wired up.
    #
    # The books were mirrored from vanilla's own BookAiming placement until 2026-08-28, and
    # this check used to pin the mirror's BOOK_EXPECTED counts. The mirror worked; it simply
    # put an archery manual where a firearm manual belongs. The placement is authored now,
    # so what needs pinning is that the table exists and reaches more than one room type.
    table = re.search(r"BOOK_LISTS\s*=\s*\{(.*?)\n\}", code, re.S)
    if not table:
        defects.append(
            "{} has no BOOK_LISTS table. The books are placed by name now, not mirrored from "
            "vanilla, so that table is the whole placement -- without it they spawn nowhere, "
            "which in game is indistinguishable from bad luck.".format(LOOT_LUA.name))
    else:
        entries = re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*=\s*[0-9.]+", table.group(1))
        if len(entries) < 5:
            defects.append(
                "{}: BOOK_LISTS holds only {} list(s). The brief is camping, fishing and "
                "hunting stores and libraries, and no single vanilla list serves all four."
                .format(LOOT_LUA.name, len(entries)))

    # Five tiers ship, so five must be injected. A loop bound to fewer puts Archery I-III in
    # the world and leaves IV and V unobtainable -- they have no recipe either.
    if not re.search(r"for\s+tier\s*=\s*1\s*,\s*5\b", code):
        defects.append(
            "{}: injectBooks does not loop tiers 1 to 5. Vanilla ships five tiers per skill "
            "and so does this mod; a shorter loop leaves the top tiers unfindable."
            .format(LOOT_LUA.name))

    # The ladder shape. Vanilla thins the higher tiers within a list rather than repeating one
    # weight, and BOOK_TIER_SCALE is what reproduces that. A table nothing multiplies by is a
    # table that has quietly stopped being applied, and every list would carry Archery V as
    # often as Archery I with nothing in game to reveal it.
    scale = re.search(r"BOOK_TIER_SCALE\s*=\s*\{([^}]*)\}", code)
    if not scale:
        defects.append("{} has no BOOK_TIER_SCALE -- every list would carry all five tiers "
                       "at one weight.".format(LOOT_LUA.name))
    else:
        ratios = [float(x) for x in re.findall(r"[0-9.]+", scale.group(1))]
        if len(ratios) != 5:
            defects.append("{}: BOOK_TIER_SCALE has {} entry(ies), not 5."
                           .format(LOOT_LUA.name, len(ratios)))
        elif ratios != sorted(ratios, reverse=True) or len(set(ratios)) != len(ratios):
            defects.append("{}: BOOK_TIER_SCALE does not thin strictly across the tiers ({}). "
                           "A later tier as common as an earlier one is a transcription slip."
                           .format(LOOT_LUA.name, ratios))
        if not re.search(r"BOOK_TIER_SCALE\s*\[\s*tier\s*\]", code):
            defects.append("{}: BOOK_TIER_SCALE is declared but never indexed by tier -- the "
                           "curve is not being applied.".format(LOOT_LUA.name))


def check_translations(defects):
    """Every tier needs an EN name; the item's DisplayName is only the fallback."""
    if not ITEMNAME_EN.is_file():
        defects.append("{} does not exist.".format(ITEMNAME_EN))
        return
    text = ITEMNAME_EN.read_text(encoding="utf-8-sig")
    for tier in sorted(TIERS):
        key = "Base.{}{}".format(BOOK_PREFIX, tier)
        if '"{}"'.format(key) not in text:
            defects.append("EN/ItemName.json has no {} key.".format(key))


def main():
    defects = []
    models, skill_trained = check_item_scripts(defects)
    check_art(defects, models)
    check_perk(defects, skill_trained)
    check_registration(defects)
    check_loot_wiring(defects)
    check_translations(defects)

    for defect in defects:
        print(defect)

    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
