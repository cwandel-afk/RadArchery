#!/usr/bin/env python3
"""Offline audit: every non-EN translation folder must actually be loadable.

EN is the reference. Every other folder under 42/media/lua/shared/Translate is
checked against it. Community-contributed translations arrive as pasted text from
editors we do not control, so most of what this catches is an encoding or naming
mistake that no amount of proofreading the words would find.

The engine path being audited, verified against the shipped jar
(`javap -c -cp projectzomboid.jar zombie.core.Translator`):

    Translator.tryFillMapFromFile:
        new File("%s/media/lua/shared/Translate/%s/%s.json".formatted(root, language, fileName))
        String content = Files.readString(file.toPath());
        new JSONObject(content, ...).toMap().forEach((k, v) -> {
            if (!map.containsKey(k) || !StringUtils.isNullOrEmpty(v.toString())) {
                map.put(k, format.apply((String)v));
            }
        });

and Translator.forLanguageStack, which walks the selected language's base() chain,
appends the default language, then feeds them to that loader in REVERSE -- so EN is
always loaded first and the selected language overwrites it key by key. Three
consequences this tool is built around:

  * A MISSING OR EMPTY VALUE FALLS BACK TO ENGLISH, silently and by design. A partial
    translation is safe to ship. That is why untranslated keys are reported as a count
    and do not fail the audit.

  * A KEY THE EN FILE DOES NOT HAVE IS A TYPO, and it is silent. The misspelled key
    lands in the map where nothing reads it, and the correctly spelled key falls back
    to English. The item just quietly stays English in-game with no error anywhere.
    This is a hard failure here, and it is the main reason the tool exists.

  * A WRONG FOLDER NAME IS SILENT TOO. The folder name is interpolated straight into
    the path from Language.toString(), so `PT-BR`, `BR` or `ITA` produce a path that
    never exists, tryFillMapFromFile's `file.exists()` returns false, and the whole
    language is skipped without a word in console.txt.

  * AN ItemName KEY IN THE WRONG SHAPE IS SILENT, AND LOOKS CORRECT IN ENGLISH. The
    itemName map is keyed by the item's FULL TYPE and nothing else --
    Translator.getItemNameFromFullType(fullType) demands a "." and then does a bare
    map.get(fullType) (verified in the shipped jar). On a miss it falls back to
    ScriptManager.getItem(fullType).getDisplayName() -- the item script's own DisplayName
    field -- and caches THAT under the full type. So a key written `ItemName_Base.Foo` or
    bare `Foo` is never read, English still renders perfectly because DisplayName is
    English, and every other language quietly shows English item names forever. This mod
    shipped both wrong shapes, one after the other, before the key format was checked
    against the vanilla file (`Base.3030Box`) and the bytecode.

Two more are loud rather than silent, but they take down translation loading for the
entire game rather than just this mod, so they are worth catching before upload:

  * NOT UTF-8. `Files.readString(Path)` is the single-argument overload, which is fixed
    to UTF-8 and is CodingErrorAction.REPORT -- it throws MalformedInputException on any
    invalid byte, which tryFillMapFromFile rethrows as
    RuntimeException("JSON Error in: ..."). A file saved as ANSI/Cp1252 by a Windows
    editor dies here the moment it contains an accented character, which for Italian and
    Brazilian Portuguese means immediately.

  * A UTF-8 BOM. readString does not strip it, so the JSONObject constructor is handed a
    string whose first character is U+FEFF and throws "A JSONObject text must begin with
    '{'".

Usage:  python RadArchery/tools/translation-audit.py
"""

import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TRANSLATE_DIR = ROOT / "42" / "media" / "lua" / "shared" / "Translate"

REFERENCE_LANG = "EN"
MOD_ID = "RadArchery"

# The one category whose keys the engine looks up by item full type rather than by a name
# the mod chooses for itself. Every other category is free-form.
ITEM_NAME_CATEGORY = "ItemName"

# item blocks, not the `item 1 Base.Foo,` input rows inside a craftRecipe -- hence the
# end-of-line anchor.
SCRIPT_ITEM = re.compile(r"^[ 	]*item[ 	]+([A-Za-z0-9_]+)[ 	]*$", re.M)

SCRIPTS_DIR = ROOT / "42" / "media" / "scripts"

# Items that ship without a translated name ON PURPOSE, with the reason. Everything else
# in the roster must have one, or it renders its English DisplayName in every language.
UNTRANSLATED_ITEMS = {
    "Base.NockedArrowCarved": "off-hand display prop, never in a container or a tooltip",
    "Base.NockedArrowHunting": "off-hand display prop, never in a container or a tooltip",
    "Base.RadArcheryTracerRegistrarCarved": "AmmoType registrar, never held",
    "Base.RadArcheryTracerRegistrarFineCarved": "AmmoType registrar, never held",
    "Base.RadArcheryTracerRegistrarStoneTipped": "AmmoType registrar, never held",
    "Base.RadArcheryTracerRegistrarBoneTipped": "AmmoType registrar, never held",
    "Base.RadArcheryTracerRegistrarTipped": "AmmoType registrar, never held",
    "Base.RadArcheryTracerRegistrarHunting": "AmmoType registrar, never held",
}

# Used only to validate folder names. The audit degrades to a note if absent.
VANILLA_TRANSLATE = Path(
    r"D:/SteamLibrary/steamapps/common/ProjectZomboid/media/lua/shared/Translate")

UTF8_BOM = b"\xef\xbb\xbf"

# Translator applies a printf-style rewrite to any value matching this, turning %1 into
# %1$s and then feeding it the getText() arguments. Three EN strings use that on purpose
# (the nock/un-nock menu entries take the arrow or bow name), so the rule is not "no
# placeholders" but "the same placeholders EN has": a translator writing "50%1 chance"
# gets mangled output, and one who drops the %1 silently loses the item name.
FORMAT_PLACEHOLDER = re.compile(r"%\d")


def read_json_object(path):
    """(mapping, defects) for one translation file, checked the way the engine reads it."""
    defects = []
    try:
        raw = path.read_bytes()
    except OSError as exc:
        return None, ["{}: unreadable ({})".format(path.name, exc)]

    if raw.startswith(UTF8_BOM):
        defects.append(
            "{}: starts with a UTF-8 BOM. Files.readString does not strip it, so the "
            "JSONObject constructor sees U+FEFF and throws. Re-save as UTF-8 without "
            "BOM.".format(path.name))
        return None, defects

    try:
        text = raw.decode("utf-8", errors="strict")
    except UnicodeDecodeError as exc:
        defects.append(
            "{}: not valid UTF-8 (byte {} at offset {}). Files.readString throws "
            "MalformedInputException on this and translation loading dies for the whole "
            "game. Re-save as UTF-8 -- an editor saving 'ANSI'/Cp1252 is the usual "
            "cause.".format(path.name, hex(raw[exc.start]), exc.start))
        return None, defects

    try:
        data = json.loads(text)
    except ValueError as exc:
        defects.append("{}: invalid JSON ({})".format(path.name, exc))
        return None, defects

    if not isinstance(data, dict):
        defects.append("{}: top level is {}, must be a JSON object".format(
            path.name, type(data).__name__))
        return None, defects

    for key, value in data.items():
        if not isinstance(value, str):
            defects.append("{}: key {!r} has a {} value, must be a string".format(
                path.name, key, type(value).__name__))
    if defects:
        # The engine casts every value to String unconditionally, so a non-string is
        # already fatal there. Bail out rather than run the key checks over bad types.
        return None, defects

    return data, defects


def shipped_item_ids(scripts_dir):
    """Full types of every item the mod declares, or None when the scripts are absent."""
    if not scripts_dir.is_dir():
        return None
    ids = set()
    for path in sorted(scripts_dir.rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        module = re.search(r"^[ 	]*module[ 	]+([A-Za-z0-9_]+)", text, re.M)
        prefix = module.group(1) if module else "Base"
        for match in SCRIPT_ITEM.finditer(text):
            ids.add("{}.{}".format(prefix, match.group(1)))
    return ids


def known_vanilla_languages(vanilla_dir):
    """Folder names the base game ships, or None when the game is not installed here."""
    if not vanilla_dir.is_dir():
        return None
    return {p.name for p in vanilla_dir.iterdir() if p.is_dir()}


def audit(translate_dir, vanilla_dir=VANILLA_TRANSLATE, scripts_dir=SCRIPTS_DIR,
          exempt=UNTRANSLATED_ITEMS):
    defects = []
    notes = []

    reference_dir = translate_dir / REFERENCE_LANG
    if not reference_dir.is_dir():
        return ["no {} reference folder at {}".format(REFERENCE_LANG, reference_dir)], []

    reference = {}
    for path in sorted(reference_dir.glob("*.json")):
        data, file_defects = read_json_object(path)
        defects.extend("{}/{}".format(REFERENCE_LANG, d) for d in file_defects)
        if data is not None:
            reference[path.stem] = data
    if not reference:
        return defects or ["{} reference folder has no readable files".format(
            REFERENCE_LANG)], []

    # ItemName is keyed by the item's full type. A key in any other shape is never read,
    # and English hides it completely because the engine falls back to the script's own
    # DisplayName. Only EN needs checking: a key EN does not have is already a hard
    # failure below, so every other language's ItemName keys are a subset of these.
    item_ids = shipped_item_ids(scripts_dir)
    if item_ids is None:
        notes.append(
            "no scripts at {} -- ItemName keys not checked against the item roster".format(
                scripts_dir))
    elif ITEM_NAME_CATEGORY not in reference:
        notes.append("no {}/{}.json -- item names not checked".format(
            REFERENCE_LANG, ITEM_NAME_CATEGORY))
    else:
        named = {k for k in reference[ITEM_NAME_CATEGORY] if not k.startswith("HEADER_")}
        for key in sorted(named - item_ids):
            hint = ""
            bare = key.rsplit(".", 1)[-1].replace("ItemName_", "")
            for candidate in sorted(item_ids):
                if candidate.rsplit(".", 1)[-1] == bare:
                    hint = " Did you mean {!r}?".format(candidate)
                    break
            defects.append(
                "{}/{}.json: key {!r} is not the full type of any item this mod ships. "
                "Translator.getItemNameFromFullType does a bare map.get(fullType) and, on "
                "a miss, falls back to the item script's own English DisplayName -- so "
                "this key is never read and every non-English player sees the English "
                "name, with nothing in console.txt. Keys look like 'Base.CarvedArrow', "
                "exactly as in the game's own ItemName.json.{}".format(
                    REFERENCE_LANG, ITEM_NAME_CATEGORY, key, hint))
        for item in sorted(item_ids - named - set(exempt)):
            defects.append(
                "{}/{}.json: no key for {!r}. Every item a player can see needs one, or "
                "it renders its English DisplayName in all four languages. If it is a "
                "prop or a registrar nobody ever holds, add it to UNTRANSLATED_ITEMS in "
                "this script with the reason.".format(
                    REFERENCE_LANG, ITEM_NAME_CATEGORY, item))
        for stale in sorted(set(exempt) - item_ids):
            defects.append(
                "UNTRANSLATED_ITEMS lists {!r}, which this mod no longer ships. Remove "
                "the entry -- a stale exemption silently covers for the next item that "
                "happens to reuse the id.".format(stale))

    vanilla_languages = known_vanilla_languages(vanilla_dir)
    if vanilla_languages is None:
        notes.append(
            "game not installed at {} -- language folder names not validated".format(
                vanilla_dir))

    languages = sorted(
        p.name for p in translate_dir.iterdir()
        if p.is_dir() and p.name != REFERENCE_LANG)
    if not languages:
        notes.append("no non-{} languages present".format(REFERENCE_LANG))

    for lang in languages:
        lang_dir = translate_dir / lang

        if vanilla_languages is not None and lang not in vanilla_languages:
            defects.append(
                "{}: not a language folder the game recognises. Translator interpolates "
                "this name straight into the file path, so the folder is silently never "
                "read. Valid names are the folder names under the game's own "
                "Translate/ ({}...).".format(
                    lang, ", ".join(sorted(vanilla_languages)[:6])))

        present = {p.stem: p for p in sorted(lang_dir.glob("*.json"))}

        for stem in sorted(set(present) - set(reference)):
            defects.append(
                "{}/{}.json: no such category in {}. The engine only reads the category "
                "names it asks for, so this file is never loaded.".format(
                    lang, stem, REFERENCE_LANG))

        for category in sorted(reference):
            if category not in present:
                notes.append(
                    "{}/{}.json missing -- that whole category falls back to {}".format(
                        lang, category, REFERENCE_LANG))
                continue

            path = present[category]
            data, file_defects = read_json_object(path)
            defects.extend("{}/{}".format(lang, d) for d in file_defects)
            if data is None:
                continue

            header = "HEADER_{}_{}_{}".format(category, lang, MOD_ID)
            if header not in data:
                stray_headers = [k for k in data if k.startswith("HEADER_")]
                defects.append("{}/{}.json: missing marker key {!r}{}".format(
                    lang, category, header,
                    " (found {!r} instead)".format(stray_headers[0])
                    if stray_headers else ""))

            expected = {k for k in reference[category] if not k.startswith("HEADER_")}
            actual = {k for k in data if not k.startswith("HEADER_")}

            for key in sorted(actual - expected):
                defects.append(
                    "{}/{}.json: key {!r} is not in {}. Almost certainly a typo -- it "
                    "goes into the map where nothing reads it, while the real key falls "
                    "back to English with no error.".format(
                        lang, category, key, REFERENCE_LANG))

            missing = sorted(expected - actual)
            untranslated = sorted(k for k in expected & actual if not data[k].strip())
            if missing:
                notes.append("{}/{}.json: {} key(s) absent -> English".format(
                    lang, category, len(missing)))
            if untranslated:
                notes.append("{}/{}.json: {} key(s) still empty -> English".format(
                    lang, category, len(untranslated)))

            for key in sorted(actual & expected):
                if not data[key].strip():
                    continue
                mine = set(FORMAT_PLACEHOLDER.findall(data[key]))
                theirs = set(FORMAT_PLACEHOLDER.findall(reference[category][key]))
                for extra in sorted(mine - theirs):
                    defects.append(
                        "{}/{}.json: key {!r} contains {!r}, which {} does not have. "
                        "Translator rewrites a %<digit> sequence as a printf placeholder "
                        "({} -> {}$s) and mangles the output. Reword it.".format(
                            lang, category, key, extra, REFERENCE_LANG, extra, extra))
                for lost in sorted(theirs - mine):
                    defects.append(
                        "{}/{}.json: key {!r} drops the {!r} placeholder {} has. The "
                        "getText() argument it names -- an item or weapon name -- just "
                        "vanishes from the string, with no error.".format(
                            lang, category, key, lost, REFERENCE_LANG))

    return defects, notes


def _write(path, mapping, encoding="utf-8", bom=False):
    payload = json.dumps(mapping, ensure_ascii=False, indent=4).encode(encoding)
    path.write_bytes((UTF8_BOM if bom else b"") + payload)


def negative_tests():
    """Break a known-good fixture every way that matters and confirm each is caught."""
    print("negative tests:")
    all_ok = True
    sandbox = Path(tempfile.mkdtemp(prefix="radarchery-translation-audit-"))
    try:
        # Kept outside `root`, or the audit would scan it as a language folder.
        root = sandbox / "Translate"
        root.mkdir()
        en = root / "EN"
        it = root / "IT"
        en.mkdir()
        it.mkdir()

        # A miniature item roster, laid out and read exactly as the shipped scripts are.
        scripts = sandbox / "scripts"
        scripts.mkdir()
        (scripts / "items.txt").write_text("\n".join([
            "module Base",
            "{",
            "\titem CarvedArrow",
            "    {",
            "        DisplayName = Carved Arrow,",
            "    }",
            "\titem Placeheld",
            "    {",
            "        DisplayName = Placeheld,",
            "    }",
            "\titem NockedProp",
            "    {",
            "        DisplayName = Nocked Arrow,",
            "    }",
            "    /* an input row, which must NOT read as an item block */",
            "    craftRecipe Carve",
            "    {",
            "        item 1 Base.CarvedArrow,",
            "    }",
            "}",
            "",
        ]), encoding="utf-8")
        exempt = {"Base.NockedProp": "off-hand display prop, never seen in a tooltip"}

        en_good = {
            "HEADER_ItemName_EN_RadArchery": "RadArchery",
            "Base.CarvedArrow": "Carved Arrow",
            # Stands in for the nock strings: EN carries a placeholder here on purpose,
            # so the good fixture keeps it and the audit must not flag it.
            "Base.Placeheld": "Nock %1",
        }
        good = {
            "HEADER_ItemName_IT_RadArchery": "RadArchery",
            "Base.CarvedArrow": "Freccia Intagliata",
            "Base.Placeheld": "Incocca %1",
        }
        source = en / "ItemName.json"
        target = it / "ItemName.json"
        _write(source, en_good)
        _write(target, good)

        # The fixture cannot see a real game install, so pin the language list.
        vanilla = sandbox / "vanilla-Translate"
        for name in ("EN", "IT", "PTBR"):
            (vanilla / name).mkdir(parents=True)

        def run(exempt_override=None):
            return audit(root, vanilla, scripts,
                         exempt if exempt_override is None else exempt_override)[0]

        baseline = run()
        if baseline:
            print("  *** the known-good fixture already fails: {}".format(baseline))
            return False
        print("  {:<46} {}".format("known-good fixture passes", "ok"))

        def rename_lang_dir():
            it.rename(root / "PT-BR")

        def rekey(mapping, old, new):
            return {new if k == old else k: v for k, v in mapping.items()}

        def both(old, new):
            """Rewrite one ItemName key in EN and IT alike -- a shape mistake, not a typo."""
            _write(source, rekey(en_good, old, new))
            _write(target, rekey(good, old, new))

        cases = [
            ("UTF-8 BOM on the file",
             lambda: _write(target, good, bom=True)),
            ("saved as Cp1252 instead of UTF-8",
             lambda: _write(target, {**good, "Base.CarvedArrow": "Freccìa"},
                            encoding="cp1252")),
            ("malformed JSON",
             lambda: target.write_bytes(b'{"a": ')),
            ("top level is a list",
             lambda: target.write_bytes(b'["nope"]')),
            ("non-string value",
             lambda: _write(target, {**good, "Base.CarvedArrow": 7})),
            ("missing HEADER marker key",
             lambda: _write(target, {k: v for k, v in good.items()
                                     if not k.startswith("HEADER_")})),
            ("HEADER marker names the wrong language",
             lambda: _write(target, {"HEADER_ItemName_EN_RadArchery": "RadArchery",
                                     "Base.CarvedArrow": "Freccia"})),
            ("typo'd key not present in EN",
             lambda: _write(target, {**good, "Base.CarvedArow": "Freccia"})),
            ("category filename EN does not have",
             lambda: _write(it / "Tooltips.json", good)),
            ("%<digit> placeholder EN does not have",
             lambda: _write(target, {**good, "Base.CarvedArrow": "50%1"})),
            ("placeholder EN has dropped from the translation",
             lambda: _write(target, {**good, "Base.Placeheld": "Incocca"})),
            ("language folder name the game has no entry for", rename_lang_dir),
            # The shape mistakes. Both of these shipped, one after the other, and both
            # render correctly in English because the engine falls back to DisplayName.
            ("ItemName key with no module prefix",
             lambda: both("Base.CarvedArrow", "CarvedArrow")),
            ("ItemName key carrying the category name",
             lambda: both("Base.CarvedArrow", "ItemName_Base.CarvedArrow")),
            ("ItemName key for an item that does not exist",
             lambda: both("Base.CarvedArrow", "Base.CarvedArrowe")),
            ("shipped item with no ItemName key at all",
             lambda: (_write(source, {k: v for k, v in en_good.items()
                                      if k != "Base.CarvedArrow"}),
                      _write(target, {k: v for k, v in good.items()
                                      if k != "Base.CarvedArrow"}))),
            ("exemption for an item no longer shipped",
             lambda: {**exempt, "Base.Removed": "deleted two releases ago"}),
        ]
        for label, break_it in cases:
            shutil.rmtree(it, ignore_errors=True)
            for stale in (root / "PT-BR",):
                shutil.rmtree(stale, ignore_errors=True)
            it.mkdir(exist_ok=True)
            _write(source, en_good)
            _write(target, good)
            override = break_it()
            found = run(override if isinstance(override, dict) else None)
            print("  {:<46} {}".format(
                label, "detected" if found else "*** MISSED ***"))
            all_ok = all_ok and bool(found)
    finally:
        shutil.rmtree(sandbox, ignore_errors=True)
    return all_ok


def main():
    defects, notes = audit(TRANSLATE_DIR)
    for defect in defects:
        print(defect)
    if notes:
        if defects:
            print("")
        for note in notes:
            print("note: {}".format(note))

    print("")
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
