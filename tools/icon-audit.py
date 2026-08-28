#!/usr/bin/env python3
"""Offline audit: every inventory icon must exist and be exactly 32x32.

Both failures this catches are SILENT in game.

  * WRONG SIZE. ISHotbar:render() draws an attached item's icon with the UNSCALED
    drawTexture overload, and derives both position terms from the texture's own
    dimensions (ISHotbar.lua:51-52):

        self:drawTexture(tex, slotX + (tex:getWidth() / 2),
                              (self.height - tex:getHeight()) / 2, 1, 1, 1, 1)

    With the hotbar's slotWidth 60, slotPad 10, margins 10 and height 82
    (ISHotbar.lua:850-862), a 32x32 icon lands at y = (82-32)/2 = 25, which is exactly
    the slot's vertical centre. A 256x256 icon lands at x = slotX + 128 (about two slots
    to the right, the pitch is 70) and y = (82-256)/2 = -87, drawn at 4.3x the slot size.
    That is the "giant icon in the wrong slot" bug reported against v1.0.

    Bigger is never better here: ISInventoryPane.lua:2289 draws item icons scaled to
    math.min(self.itemHgt - 2, 32), hard-capped at 32px regardless of UI scale. Above
    32x32 the extra pixels are never displayed anywhere in the game.

  * MISSING FILE. `Icon = X` resolves to textures/Item_X.png. A missing file produces a
    blank inventory slot and no error of any kind.

An item may also point at a VANILLA icon, which this mod neither ships nor should
(RadArcheryBooks.txt uses BookReloading's `Icon = Book13`). Those resolve through the base
game's texture packs rather than as loose files, so a mod-tree-only check would report a
correct item as broken and invite someone to "fix" it by copying vanilla art into the mod.
The vanilla names are read out of media/texturepacks/*.pack; the size rule does not apply
to them, because the base game owns those files and already draws them correctly.

The vanilla lookup is a FALLBACK, deliberately: a name that exists in both places is
checked as the mod's own, since that is the file the engine loads
(ZomboidFileSystem.activeFileMap resolves mod content over base content).

Reads the PNG IHDR header directly so the tool has no third-party dependency -- neither
PIL nor ImageMagick is available in this environment.

Usage:  python RadArchery/tools/icon-audit.py
"""

import re
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"
SCRIPTS_DIR = MEDIA / "scripts"
TEXTURES_DIR = MEDIA / "textures"

REQUIRED_SIZE = (32, 32)

PZ_CANDIDATES = [
    Path(r"D:/SteamLibrary/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"),
    Path(r"C:/Program Files/Steam/steamapps/common/ProjectZomboid"),
]

# Icon names in a .pack are stored as plain ASCII runs separated by bytes that are not part
# of a name, so a maximal-run scan yields exact entries rather than substrings -- verified
# against UI2.pack, which returns Item_Book1 and Item_Book13 as two separate names rather
# than one run. That matters: a substring test would report Item_Book1 as present purely
# because Item_Book13 is, and every typo ending in a digit would pass.
ICON_NAME_RE = re.compile(rb"Item_[A-Za-z0-9_]+")


def png_size(path):
    """(width, height) from the IHDR chunk, or None if this is not a PNG.

    The IHDR is mandated to be the first chunk, so the first 24 bytes are always
    8-byte signature + 4-byte length + b"IHDR" + 4-byte width + 4-byte height.
    """
    try:
        with path.open("rb") as handle:
            header = handle.read(24)
    except OSError:
        return None
    if len(header) < 24:
        return None
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", header[16:24])


def find_pz_root():
    for candidate in PZ_CANDIDATES:
        if (candidate / "media" / "texturepacks").is_dir():
            return candidate
    return None


def vanilla_icon_names(pz_root):
    """Every `Item_*` texture name the base game ships, read from its texture packs.

    Returns None when the game cannot be found, which is a NOTE rather than a failure --
    the audit still checks every icon this mod ships, it just cannot confirm that a
    vanilla-owned one exists. Returning an empty set instead would fail every vanilla
    reference on a machine without the game installed.
    """
    if pz_root is None:
        return None
    packs = sorted((pz_root / "media" / "texturepacks").glob("*.pack"))
    if not packs:
        return None
    names = set()
    for pack in packs:
        try:
            names.update(m.decode("ascii") for m in ICON_NAME_RE.findall(pack.read_bytes()))
        except OSError:
            continue
    return names or None


def icon_references(scripts_dir):
    """[(script_path, icon_name)] for every `Icon = X` field under scripts_dir."""
    references = []
    for path in sorted(scripts_dir.rglob("*.txt")):
        text = path.read_text(encoding="utf-8")
        # Strip /* ... */ so a commented-out Icon line is not audited. There is no '//'
        # comment form in the engine's parser, so none is stripped here either.
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        for name in re.findall(r"^\s*Icon\s*=\s*([^,\s]+)\s*,", text, flags=re.M):
            references.append((path, name))
    return references


def audit(scripts_dir, textures_dir, vanilla_names=None):
    defects = []
    references = icon_references(scripts_dir)
    if not references:
        defects.append("No 'Icon = ...' field found anywhere under {} -- either the scripts "
                       "moved or the field regex no longer matches.".format(scripts_dir))
        return defects

    for path, name in references:
        icon = textures_dir / "Item_{}.png".format(name)
        if not icon.exists():
            # The item may be pointing at a vanilla icon on purpose. Only accept that when
            # the name is actually in the base game's packs -- "it is not ours, so it must
            # be vanilla's" would turn every typo into a pass, which is the precise failure
            # this file exists to prevent.
            if vanilla_names is not None and "Item_{}".format(name) in vanilla_names:
                continue
            extra = ""
            if vanilla_names is None:
                extra = (" (Project Zomboid was not found, so a vanilla-owned icon could not "
                         "be confirmed either -- check by hand before treating this as real.)")
            defects.append("{}: Icon = {} but {} does not exist, and the base game ships no "
                           "Item_{} texture. The item renders a BLANK inventory slot with no "
                           "error. Note the 'Item_' prefix belongs to the filename only and "
                           "must never appear in the field.{}"
                           .format(path.name, name, icon.name, name, extra))
            continue
        size = png_size(icon)
        if size is None:
            defects.append("{} is not a readable PNG (no IHDR header).".format(icon.name))
            continue
        if size != REQUIRED_SIZE:
            defects.append("{} is {}x{}, expected {}x{}. ISHotbar:render() draws an attached "
                           "item's icon UNSCALED and positions it from the texture's own "
                           "dimensions (ISHotbar.lua:51-52), so this icon would render at "
                           "x = slotX + {} and y = {} in a 60px slot. Run "
                           "tools/resize-icons.ps1."
                           .format(icon.name, size[0], size[1],
                                   REQUIRED_SIZE[0], REQUIRED_SIZE[1],
                                   size[0] // 2, (82 - size[1]) // 2))
    return defects


def _png_bytes(width, height):
    """A real, minimal 8-bit greyscale PNG -- valid enough for any reader."""
    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    raw = b"".join(b"\x00" + b"\x00" * width for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def negative_tests():
    """An audit that can only ever pass proves nothing. Break a known-good tree on
    purpose and confirm each defect class is reported."""
    import shutil
    import tempfile

    print("")
    print("Negative tests (each must be detected):")
    all_ok = True
    root = Path(tempfile.mkdtemp(prefix="radarchery-icon-audit-"))
    try:
        scripts = root / "scripts"
        scripts.mkdir()
        textures = root / "textures"
        textures.mkdir()
        (scripts / "thing.txt").write_text(
            "module Base {\n    item Thing {\n        Icon = Thing,\n    }\n}\n",
            encoding="utf-8")
        good = textures / "Item_Thing.png"
        good.write_bytes(_png_bytes(32, 32))

        baseline = audit(scripts, textures, {"Item_VanillaBook"})
        if baseline:
            print("  *** the known-good fixture already fails: {}".format(baseline))
            return False
        print("  {:<44} {}".format("known-good tree passes", "ok"))

        cases = [
            ("icon oversized (256x256)", lambda: good.write_bytes(_png_bytes(256, 256))),
            ("icon at the old 64x64",    lambda: good.write_bytes(_png_bytes(64, 64))),
            ("icon file missing",        lambda: good.unlink()),
            ("icon is not a PNG",        lambda: good.write_bytes(b"not a png at all!!!!!!!!")),
        ]
        for label, break_it in cases:
            good.write_bytes(_png_bytes(32, 32))
            break_it()
            detected = bool(audit(scripts, textures, {"Item_VanillaBook"}))
            print("  {:<44} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected

        # The vanilla fallback, both ways round. A mod may legitimately point at a base-game
        # icon it does not ship -- but only at one that EXISTS, or the fallback becomes a
        # blanket excuse for every misspelling.
        good.write_bytes(_png_bytes(32, 32))
        (scripts / "vanilla.txt").write_text(
            "module Base {\n    item Borrowed {\n        Icon = VanillaBook,\n    }\n}\n",
            encoding="utf-8")
        if audit(scripts, textures, {"Item_VanillaBook"}):
            print("  {:<44} {}".format("a real vanilla icon is accepted", "*** REJECTED ***"))
            all_ok = False
        else:
            print("  {:<44} {}".format("a real vanilla icon is accepted", "ok"))

        detected = bool(audit(scripts, textures, {"Item_SomethingElse"}))
        print("  {:<44} {}".format("a typo'd icon in neither tree",
                                   "detected" if detected else "*** MISSED ***"))
        all_ok = all_ok and detected

        # A name present in BOTH must be checked as the mod's own, since that is the file
        # the engine loads. Without this the size rule could be dodged by shadowing.
        (textures / "Item_VanillaBook.png").write_bytes(_png_bytes(256, 256))
        detected = bool(audit(scripts, textures, {"Item_VanillaBook"}))
        print("  {:<44} {}".format("an oversized icon shadowing a vanilla name",
                                   "detected" if detected else "*** MISSED ***"))
        all_ok = all_ok and detected
        (textures / "Item_VanillaBook.png").unlink()
        (scripts / "vanilla.txt").unlink()
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    pz_root = find_pz_root()
    vanilla_names = vanilla_icon_names(pz_root)
    if vanilla_names is None:
        print("note: Project Zomboid texture packs not found -- an icon this mod does not "
              "ship cannot be confirmed as a vanilla one.")
    defects = audit(SCRIPTS_DIR, TEXTURES_DIR, vanilla_names)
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
