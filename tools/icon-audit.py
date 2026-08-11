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


def audit(scripts_dir, textures_dir):
    defects = []
    references = icon_references(scripts_dir)
    if not references:
        defects.append("No 'Icon = ...' field found anywhere under {} -- either the scripts "
                       "moved or the field regex no longer matches.".format(scripts_dir))
        return defects

    for path, name in references:
        icon = textures_dir / "Item_{}.png".format(name)
        if not icon.exists():
            defects.append("{}: Icon = {} but {} does not exist. The item renders a BLANK "
                           "inventory slot with no error. Note the 'Item_' prefix belongs to "
                           "the filename only and must never appear in the field."
                           .format(path.name, name, icon.name))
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

        baseline = audit(scripts, textures)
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
            detected = bool(audit(scripts, textures))
            print("  {:<44} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(SCRIPTS_DIR, TEXTURES_DIR)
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
