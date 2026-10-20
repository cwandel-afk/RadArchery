#!/usr/bin/env python3
"""Offline audit: every bow's `muzzle` attachment must aim down the actual bore.

The failure this catches is SILENT, and it costs hits rather than pixels.

CombatManager.getTargetList -> calculateBallistics (:1411, :1544-1553) builds the shot
ray from the weapon model's `muzzle` attachment. removeUnhittableBallisticsTargets
(:1509-1521) then DELETES every candidate target that fails isPointWithinDistance, whose
final clause is `dotProduct > 0.0F` (:1506) -- the target must lie in front of the muzzle
direction. Unlike :1569 there is NO reticle fallback. So a mis-aimed muzzle culls the
zombies you are aiming at before damage is ever considered, with no error anywhere.

Because the cull is direction-based, whether a target survives depends on which way the
character happens to face. That is why the original bug (fixed 2026-08-17) looked
intermittent, and why some shots appeared to travel exactly 180 degrees the wrong way.

HOW THE DIRECTION IS DERIVED. ModelInstance.getAttachmentWorldPosition (:332-354) builds
M = Bone * T(offset) * R(rotate), where getAttachmentMatrix (:287-292) composes
R = Rx*Ry*Rz (JOML rotateXYZ post-multiplies). The aim direction is then

    direction = BoneRotation * R * (0,0,1)        <- modelSpaceForward, ModelInstance:82

Since R acts on the fixed vector (0,0,1), `rotate` can only ever SELECT one bone-local
axis. This audit therefore does not string-compare the rotate triple -- it composes the
matrix and checks which axis comes out, so an equivalent-but-differently-written value
passes and a wrong one is reported with the axis it actually selects.

On our custom bow aim animation the bore is bone-local -Z. Every vanilla long gun instead
uses `rotate = -90 0 -180` with `offset = 0 <barrel-length> <~0.03>` (models_weapons.txt: M16
0.3993, M14 0.5004), which selects bone +Y -- wrong for a bow, and right for the rifle-posed
crossbow. Copying a vanilla value onto a bow is the most likely way to reintroduce the bug,
so it gets a dedicated message.

TWO WEAPON CLASSES. A script under a `crossbows/` directory is the `crossbow` class: it is
aimed and fired on the VANILLA rifle nodes, so its bore is bone-local +Y and its offset may
reach barrel length (0.60 m limit). Everything else is the `bow` class: -Z, 0.05 m. Drift is
checked within a class only -- the two classes are never compared. A muzzle on the other
class's axis culls every target exactly as a wrong bow axis does.

Checks, per ranged weapon:
  * EVERY model it can be drawn with: StaticModel, then each WeaponSpritesByIndex name.
    HandWeapon.getStaticModel (:2257-2263) returns weaponSpritesByIndex.get(modelIndex)
    once the spawn roll has set the index, so a colour-variant bow is held -- and aims --
    through one of those models, never through StaticModel. Auditing only StaticModel
    would check one colour of eight and report success.
  * the by-index lists agree: WorldStaticModelsByIndex and IconsForTexture, when present,
    are exactly as long as WeaponSpritesByIndex, and every world model name has a block.
    The roll is over the sprite list's length (InventoryItem.java:2353-2357);
    IconsForTexture.get(modelIndex) is unguarded (:2370-2378), so a short icon list throws
    at item creation; a short world list silently draws the fallback model on the ground
    (:4751-4754)
  * each such model block exists (ModelManager.java:718-719 resolves the in-hand model
    through weapon.getStaticModel())
  * it has a `muzzle` attachment at all -- without one, calculateMuzzlePosition leaves the
    position and direction stale and only whispers "muzzle attachment == null" into a
    Ballistics debug channel (BallisticsController.java:86-90)
  * `rotate` selects the class's bore: bone-local -Z for a bow, +Y for a crossbow
  * `offset` stays near the bone. It is in bone-local METRES, is NOT scaled by the model's
    `scale`, and is independent of `rotate`. A large value means somebody tried to
    compensate a wrong axis with position, which cannot work: offset moves where the ray
    starts, never where it points.
  * no drift within a class. Both fields live in the bone-local frame of the shared
    Bip01_Prop1 bone rather than in mesh space, so all bows must carry the SAME numbers
    even though they use different meshes, and so must all crossbow models. Divergence
    means one got retuned alone.
  * the explanatory comment is still present. AttachmentEditorState.writeScript rewrites
    the whole model block and deletes every comment inside it, which has already destroyed
    this documentation once. A muzzle block that has lost its comment is the fingerprint of
    an attachment-editor save, so the values around it should be distrusted.

See .claude/rules/muzzle-attachment.md for the full derivation.

Usage:  python RadArchery/tools/muzzle-attachment-audit.py
Exit code 0 = clean, 1 = problems found.
"""

import math
import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SCRIPTS = MOD / "42" / "media" / "scripts"

# The bore on our custom aim animation, in the bone-local frame of Bip01_Prop1.
REQUIRED_AXIS = (0.0, 0.0, -1.0)
REQUIRED_AXIS_NAME = "-Z"

# rotate is written to 4dp, so the composed axis lands well inside this.
AXIS_TOLERANCE = 1e-3

# offset is bone-local metres. The correct value sits at the hand, ~0.001 from the bone.
# The pre-fix value was 0.3505, and a barrel-length vanilla value is 0.4-0.5.
MAX_OFFSET_METRES = 0.05

# The crossbow is held on the vanilla rifle pose, whose bore is bone-local +Y, and its
# muzzle sits at the end of a barrel (vanilla long guns: 0.4-0.5 m).
CROSSBOW_AXIS = (0.0, 1.0, 0.0)
CROSSBOW_AXIS_NAME = "+Y"
CROSSBOW_MAX_OFFSET_METRES = 0.60

# class -> (required axis, its name, offset limit in metres)
CLASSES = {
    "bow": (REQUIRED_AXIS, REQUIRED_AXIS_NAME, MAX_OFFSET_METRES),
    "crossbow": (CROSSBOW_AXIS, CROSSBOW_AXIS_NAME, CROSSBOW_MAX_OFFSET_METRES),
}


def weapon_class(path):
    """A script under a `crossbows/` directory is the crossbow class; anything else a bow."""
    return "crossbow" if "crossbows" in Path(path).parts else "bow"

COMMENT_MARKER = "muzzle-attachment.md"


def blank_comments(text):
    """Replace /* ... */ comment bodies with spaces, preserving length and newlines.

    Structural parsing runs on this so a brace inside a comment cannot desynchronise the
    brace matcher, while offsets stay valid against the raw text for the comment canary.
    """
    out = list(text)
    for m in re.finditer(r"/\*.*?\*/", text, re.S):
        for i in range(m.start(), m.end()):
            if out[i] != "\n":
                out[i] = " "
    return "".join(out)


def blocks(text, keyword):
    """Yield (name, body, start, end) for each `keyword Name { ... }` block."""
    pattern = re.compile(r"\b" + keyword + r"\s+([A-Za-z0-9_]+)\s*\{", re.I)
    for m in pattern.finditer(text):
        depth, i = 1, m.end()
        while i < len(text) and depth:
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
            i += 1
        yield m.group(1), text[m.end():i - 1], m.start(), i


def field(body, name):
    m = re.search(rf"^\s*{name}\s*=\s*([^,\r\n]+)", body, re.I | re.M)
    return m.group(1).strip() if m else None


def triple(body, name):
    """Parse `name = a b c,` into a (a, b, c) float tuple, or None."""
    raw = field(body, name)
    if raw is None:
        return None
    parts = raw.replace(",", " ").split()
    if len(parts) != 3:
        return None
    try:
        return tuple(float(p) for p in parts)
    except ValueError:
        return None


def matmul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]


def selected_axis(rotate):
    """R * (0,0,1) for R = Rx*Ry*Rz, i.e. which bone-local axis `rotate` selects.

    Mirrors ModelInstance.getAttachmentMatrix (:290), which calls JOML rotateXYZ on an
    identity-rotation matrix; rotateXYZ post-multiplies, so R = Rx * Ry * Rz.
    """
    x, y, z = (math.radians(v) for v in rotate)
    rx = [[1, 0, 0], [0, math.cos(x), -math.sin(x)], [0, math.sin(x), math.cos(x)]]
    ry = [[math.cos(y), 0, math.sin(y)], [0, 1, 0], [-math.sin(y), 0, math.cos(y)]]
    rz = [[math.cos(z), -math.sin(z), 0], [math.sin(z), math.cos(z), 0], [0, 0, 1]]
    m = matmul(matmul(rx, ry), rz)
    return tuple(m[i][2] for i in range(3))


def axis_name(vec):
    """A readable name for a unit vector, or its components when it is not cardinal."""
    cardinals = {
        (1, 0, 0): "+X", (-1, 0, 0): "-X",
        (0, 1, 0): "+Y", (0, -1, 0): "-Y",
        (0, 0, 1): "+Z", (0, 0, -1): "-Z",
    }
    for ideal, name in cardinals.items():
        if all(abs(vec[i] - ideal[i]) < 1e-3 for i in range(3)):
            return name
    return "({:.3f}, {:.3f}, {:.3f})".format(*vec)


def name_list(body, name):
    """Parse a `;`-separated by-index field into a list of names, or None when absent."""
    raw = field(body, name)
    if raw is None:
        return None
    return [n.strip() for n in raw.split(";") if n.strip()]


def check_model(item, where, model_name, models, defects, cls="bow"):
    """Run the per-model muzzle checks on one model a weapon can be drawn with.

    Returns the report row, or None when the model could not be checked at all.
    """
    required_axis, required_name, max_offset = CLASSES[cls]
    if model_name not in models:
        defects.append("{}: names model {} but no `model {}` block exists"
                       .format(where, model_name, model_name))
        return None

    model_raw, model_body = models[model_name]
    muzzle = None
    for att_name, att_body, _, _ in blocks(model_body, "attachment"):
        if att_name.lower() == "muzzle":
            muzzle = att_body
            break

    if muzzle is None:
        defects.append(
            "{}: model {} has NO muzzle attachment. calculateMuzzlePosition leaves the "
            "ray stale and only logs to the Ballistics debug channel "
            "(BallisticsController.java:86-90)".format(where, model_name)
        )
        return None

    rotate = triple(muzzle, "rotate")
    offset = triple(muzzle, "offset")

    if rotate is None:
        defects.append("{}: model {} muzzle has no parsable `rotate`"
                       .format(where, model_name))
        return None
    if offset is None:
        defects.append("{}: model {} muzzle has no parsable `offset`"
                       .format(where, model_name))
        return None

    axis = selected_axis(rotate)
    name = axis_name(axis)
    ok = all(abs(axis[i] - required_axis[i]) < AXIS_TOLERANCE for i in range(3))

    if not ok:
        msg = ("{}: model {} muzzle rotate = {:g} {:g} {:g} selects bone-local {}, "
               "but the {} bore is {}. Shots will fire off-axis and "
               "removeUnhittableBallisticsTargets will cull the zombies you aim at."
               .format(where, model_name, rotate[0], rotate[1], rotate[2],
                       name, cls, required_name))
        if cls == "bow" and name == "+Y":
            msg += (" +Y is the vanilla long-gun value (rotate = -90 0 -180), which "
                    "assumes the vanilla rifle pose -- wrong for a bow, right only for "
                    "the rifle-posed crossbow. See .claude/rules/muzzle-attachment.md")
        if cls == "crossbow" and name == "-Z":
            msg += (" -Z is the bows' value (rotate = 180 0 0) for our custom bow aim "
                    "animation; the crossbow is aimed on the vanilla rifle pose, whose "
                    "bore is +Y (rotate = -90 0 -180). See .claude/rules/muzzle-attachment.md")
        defects.append(msg)

    magnitude = math.sqrt(sum(c * c for c in offset))
    if magnitude > max_offset:
        defects.append(
            "{}: model {} muzzle offset = {:g} {:g} {:g} is {:.4f}m from the bone, over "
            "the {:g}m sanity limit. offset is bone-local metres and cannot change what "
            "you hit -- if it was raised to correct the aim, the axis is what is wrong."
            .format(where, model_name, offset[0], offset[1], offset[2],
                    magnitude, max_offset)
        )

    if COMMENT_MARKER not in model_raw:
        defects.append(
            "{}: model {} has no comment referencing {} -- the fingerprint of an "
            "attachment-editor save, which rewrites the model block and deletes every "
            "comment in it. Distrust these numbers and restore the block."
            .format(where, model_name, COMMENT_MARKER)
        )

    return {
        "item": item,
        "model": model_name,
        "rotate": rotate,
        "offset": offset,
        "axis": name,
        "ok": ok,
        "class": cls,
    }


def audit(scripts_dir):
    """Return (defects, rows). Pure over a directory so negative tests can drive it."""
    defects = []
    models = {}          # model name -> (raw model text, comment-stripped body)
    ranged = []          # (item, path, StaticModel, WeaponSprites-, WorldStaticModels-, Icons-)

    for path in sorted(Path(scripts_dir).rglob("*.txt")):
        raw = path.read_text(encoding="utf-8", errors="replace")
        stripped = blank_comments(raw)

        for name, body, start, end in blocks(stripped, "model"):
            models[name] = (raw[start:end], body)

        for name, body, _, _ in blocks(stripped, "item"):
            is_ranged = (field(body, "Ranged") or "").upper() == "TRUE"
            if not is_ranged:
                continue
            ranged.append((name, path, field(body, "StaticModel"),
                           name_list(body, "WeaponSpritesByIndex"),
                           name_list(body, "WorldStaticModelsByIndex"),
                           name_list(body, "IconsForTexture")))

    if not ranged:
        defects.append(
            "found no ranged weapons under {} -- the audit scanned nothing and would "
            "have reported success".format(scripts_dir)
        )
        return defects, []

    rows = []
    for item, path, static_model, sprites, worlds, icons in sorted(ranged, key=lambda r: r[0]):
        where = "{} ({})".format(item, path.name)
        cls = weapon_class(path)

        if not static_model:
            defects.append("{}: Ranged = TRUE but no StaticModel, so it has no in-hand "
                           "model and no muzzle (ModelManager.java:718)".format(where))
            continue

        if sprites:
            if worlds is not None and len(worlds) != len(sprites):
                defects.append(
                    "{}: WorldStaticModelsByIndex has {} names but WeaponSpritesByIndex has "
                    "{}. The colour is rolled over the sprite list's length "
                    "(InventoryItem.java:2353-2357), and an index past the world list "
                    "silently draws the fallback WorldStaticModel on the ground (:4751-4754)"
                    .format(where, len(worlds), len(sprites)))
            if icons is not None and len(icons) != len(sprites):
                defects.append(
                    "{}: IconsForTexture has {} names but WeaponSpritesByIndex has {}. The "
                    "colour is rolled over the sprite list's length "
                    "(InventoryItem.java:2353-2357) and IconsForTexture.get(modelIndex) is "
                    "unguarded (:2370-2378), so a short icon list throws at item creation"
                    .format(where, len(icons), len(sprites)))
            for world in worlds or []:
                if world not in models:
                    defects.append("{}: WorldStaticModelsByIndex names {} but no `model {}` "
                                   "block exists".format(where, world, world))

        # Every model the bow can be held with; the held model's muzzle is the shot ray.
        models_to_check = []
        for model_name in [static_model] + (sprites or []):
            if model_name not in models_to_check:
                models_to_check.append(model_name)

        for model_name in models_to_check:
            row = check_model(item, where, model_name, models, defects, cls)
            if row is not None:
                rows.append(row)

    # Drift: bone-local values must not vary per mesh -- within a class. The bow and
    # crossbow classes are held on different poses, so they are never compared.
    for cls in sorted(CLASSES):
        variants = {}
        for row in rows:
            if row["class"] == cls:
                variants.setdefault((row["rotate"], row["offset"]), []).append(row["item"])
        if len(variants) > 1:
            summary = "; ".join(
                "rotate {:g} {:g} {:g} / offset {:g} {:g} {:g} on {}".format(
                    r[0], r[1], r[2], o[0], o[1], o[2],
                    "{} {}(s): {}".format(len(items), cls, ", ".join(sorted(items)[:4])
                                          + (" ..." if len(items) > 4 else "")))
                for (r, o), items in sorted(variants.items())
            )
            defects.append(
                "muzzle values diverge between {}s ({} distinct blocks). Both fields are in "
                "the bone-local frame of the shared Bip01_Prop1 bone, not mesh space, so "
                "every {} must carry identical numbers: {}"
                .format(cls, len(variants), cls, summary)
            )

    return defects, rows


def _fixture(root, rotate="180.0000 0.0000 0.0000", offset="0.0005 -0.0000 -0.0008",
             comment=True, extra=""):
    """A minimal known-good tree: one ranged item plus its model block."""
    note = "        /* see .claude/rules/muzzle-attachment.md */\n" if comment else ""
    (root / "bow.txt").write_text(
        "module Base\n{\n"
        "    item TestBow\n    {\n"
        "        Type = Weapon,\n"
        "        Ranged = TRUE,\n"
        "        StaticModel = TestBow,\n"
        "    }\n"
        "    model TestBow\n    {\n"
        "        mesh = TestBow,\n"
        "        scale = 0.01,\n"
        "        attachment world\n        {\n"
        "            offset = 0.0 0.0 0.0,\n"
        "            rotate = 0.0 0.0 90.0,\n"
        "        }\n"
        + note +
        "        attachment muzzle\n        {\n"
        "            offset = " + offset + ",\n"
        "            rotate = " + rotate + ",\n"
        "        }\n"
        + extra +
        "    }\n}\n",
        encoding="utf-8")


def _fixture_by_index(root, rotate_b="180.0000 0.0000 0.0000",
                      worlds="TestBow_A;TestBow_B", icons="Icon_A;Icon_B"):
    """A known-good colour-variant tree: one item drawn through two by-index models."""
    def model(name, rotate):
        return ("    model " + name + "\n    {\n"
                "        mesh = TestBow,\n"
                "        /* see .claude/rules/muzzle-attachment.md */\n"
                "        attachment muzzle\n        {\n"
                "            offset = 0.0005 -0.0000 -0.0008,\n"
                "            rotate = " + rotate + ",\n"
                "        }\n    }\n")
    (root / "bow.txt").write_text(
        "module Base\n{\n"
        "    item TestBow\n    {\n"
        "        Type = Weapon,\n"
        "        Ranged = TRUE,\n"
        "        StaticModel = TestBow_A,\n"
        "        WeaponSpritesByIndex = TestBow_A;TestBow_B,\n"
        + ("        WorldStaticModelsByIndex = " + worlds + ",\n" if worlds else "")
        + ("        IconsForTexture = " + icons + ",\n" if icons else "") +
        "    }\n"
        + model("TestBow_A", "180.0000 0.0000 0.0000")
        + model("TestBow_B", rotate_b) +
        "}\n",
        encoding="utf-8")


def _fixture_crossbow(root, name="TestCrossbow", rotate="-90.0000 0.0000 -180.0000",
                      offset="0.0000 0.4000 0.0300"):
    """A known-good crossbow: under crossbows/, with the vanilla rifle-frame muzzle (+Y)."""
    folder = root / "crossbows"
    folder.mkdir(exist_ok=True)
    (folder / (name + ".txt")).write_text(
        "module Base\n{\n"
        "    item " + name + "\n    {\n"
        "        Type = Weapon,\n"
        "        Ranged = TRUE,\n"
        "        StaticModel = " + name + ",\n"
        "    }\n"
        "    model " + name + "\n    {\n"
        "        mesh = TestCrossbow,\n"
        "        /* see .claude/rules/muzzle-attachment.md */\n"
        "        attachment muzzle\n        {\n"
        "            offset = " + offset + ",\n"
        "            rotate = " + rotate + ",\n"
        "        }\n    }\n}\n",
        encoding="utf-8")


def _clear(root):
    """Empty the fixture tree, the crossbows/ subdirectory included."""
    for stale in root.rglob("*.txt"):
        stale.unlink()


def negative_tests():
    """An audit that can only ever pass proves nothing. Break a known-good tree on
    purpose and confirm each defect class is reported."""
    import shutil
    import tempfile

    print("")
    print("Negative tests (each must be detected):")
    all_ok = True
    root = Path(tempfile.mkdtemp(prefix="radarchery-muzzle-audit-"))
    try:
        _fixture(root)
        baseline, rows = audit(root)
        if baseline:
            print("  *** the known-good fixture already fails: {}".format(baseline))
            return False
        if len(rows) != 1:
            print("  *** fixture produced {} rows, expected 1".format(len(rows)))
            return False
        print("  {:<46} {}".format("known-good tree passes", "ok"))

        _clear(root)
        _fixture_by_index(root)
        baseline, rows = audit(root)
        if baseline:
            print("  *** the known-good by-index fixture already fails: {}".format(baseline))
            return False
        if len(rows) != 2:
            print("  *** by-index fixture produced {} rows, expected 2".format(len(rows)))
            return False
        print("  {:<46} {}".format("known-good by-index tree passes (2 rows)", "ok"))

        cases = [
            ("second by-index model's muzzle rotated wrong",
             lambda: _fixture_by_index(root, rotate_b="0.0000 0.0000 0.0000")),
            ("WorldStaticModelsByIndex one shorter",
             lambda: _fixture_by_index(root, worlds="TestBow_A")),
            ("IconsForTexture one shorter",
             lambda: _fixture_by_index(root, icons="Icon_A")),
            ("WorldStaticModelsByIndex names no model block",
             lambda: _fixture_by_index(root, worlds="TestBow_A;NoSuchModel")),
            ("rotate zeroed (selects +Z)",
             lambda: _fixture(root, rotate="0.0000 0.0000 0.0000")),
            ("vanilla long-gun value (selects +Y)",
             lambda: _fixture(root, rotate="-90.0000 0.0000 -180.0000")),
            ("rotate selects -Y",
             lambda: _fixture(root, rotate="90.0000 0.0000 0.0000")),
            ("rotate off-axis by 10 degrees",
             lambda: _fixture(root, rotate="170.0000 0.0000 0.0000")),
            ("pre-fix compensating offset (0.3505)",
             lambda: _fixture(root, offset="-0.0263 0.0507 0.3505")),
            ("comment stripped by attachment editor",
             lambda: _fixture(root, comment=False)),
            ("muzzle attachment missing entirely",
             lambda: (root / "bow.txt").write_text(
                 "module Base\n{\n    item TestBow\n    {\n        Ranged = TRUE,\n"
                 "        StaticModel = TestBow,\n    }\n"
                 "    model TestBow\n    {\n        mesh = TestBow,\n    }\n}\n",
                 encoding="utf-8")),
            ("StaticModel names a nonexistent model",
             lambda: (root / "bow.txt").write_text(
                 "module Base\n{\n    item TestBow\n    {\n        Ranged = TRUE,\n"
                 "        StaticModel = NoSuchModel,\n    }\n}\n", encoding="utf-8")),
            ("ranged weapon with no StaticModel",
             lambda: (root / "bow.txt").write_text(
                 "module Base\n{\n    item TestBow\n    {\n        Ranged = TRUE,\n"
                 "    }\n}\n", encoding="utf-8")),
            ("crossbow with the bows' 180 0 0 (selects -Z)",
             lambda: _fixture_crossbow(root, rotate="180.0000 0.0000 0.0000")),
            ("crossbow offset of 0.9 m",
             lambda: _fixture_crossbow(root, offset="0.0000 0.9000 0.0300")),
            ("two crossbow models with different offsets",
             lambda: (_fixture_crossbow(root),
                      _fixture_crossbow(root, name="OtherCrossbow",
                                        offset="0.0000 0.4500 0.0300"))),
            # The loop below already empties the directory, so this case writes nothing.
            ("nothing scanned at all", lambda: None),
        ]
        for label, break_it in cases:
            _clear(root)
            break_it()
            detected = bool(audit(root)[0])
            print("  {:<46} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected

        # Drift between two bows that are individually valid.
        _clear(root)
        _fixture(root)
        (root / "other.txt").write_text(
            "module Base\n{\n    item OtherBow\n    {\n        Ranged = TRUE,\n"
            "        StaticModel = OtherBow,\n    }\n"
            "    model OtherBow\n    {\n"
            "        /* see .claude/rules/muzzle-attachment.md */\n"
            "        attachment muzzle\n        {\n"
            "            offset = 0.0100 0.0000 0.0000,\n"
            "            rotate = 180.0000 0.0000 0.0000,\n"
            "        }\n    }\n}\n", encoding="utf-8")
        detected = any("diverge" in d for d in audit(root)[0])
        print("  {:<46} {}".format("drift between two valid bows",
                                   "detected" if detected else "*** MISSED ***"))
        all_ok = all_ok and detected

        # The crossbow class: the known-good rifle-frame block passes on its own, and a
        # bow and a crossbow carrying different blocks are NOT drift.
        _clear(root)
        _fixture_crossbow(root)
        clean = not audit(root)[0]
        print("  {:<46} {}".format("known-good crossbow (+Y, 0.40 m) passes",
                                   "ok" if clean else "*** FALSE POSITIVE ***"))
        all_ok = all_ok and clean
        _fixture(root)
        clean = not audit(root)[0]
        print("  {:<46} {}".format("bow and crossbow blocks differ: not drift",
                                   "ok" if clean else "*** FALSE POSITIVE ***"))
        all_ok = all_ok and clean

        # An equivalent-but-differently-written rotate must NOT be flagged. 180 0 0 and
        # 180 0 -360 compose to the same matrix; a string comparison would reject it.
        _clear(root)
        _fixture(root, rotate="180.0000 0.0000 -360.0000")
        clean = not audit(root)[0]
        print("  {:<46} {}".format("equivalent rotate accepted (no false positive)",
                                   "ok" if clean else "*** FALSE POSITIVE ***"))
        all_ok = all_ok and clean
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects, rows = audit(SCRIPTS)

    print("ranged weapons checked : {}".format(len(rows)))
    print("bore must be bone-local {} for a bow (custom aim animation), {} for a crossbow "
          "(vanilla rifle pose)".format(REQUIRED_AXIS_NAME, CROSSBOW_AXIS_NAME))
    for row in sorted(rows, key=lambda r: (r["class"], r["item"])):
        print("  [{}] {:<8} {:<24} model {:<30} rotate {:>9g} {:>4g} {:>9g} -> {}".format(
            "ok  " if row["ok"] else "FAIL", row["class"], row["item"], row["model"],
            row["rotate"][0], row["rotate"][1], row["rotate"][2], row["axis"]))

    if defects:
        print("\n{} problem(s):".format(len(defects)))
        for d in defects:
            print("  * {}".format(d))

    negatives_ok = negative_tests()

    print("")
    if defects:
        print("FAIL {} problem(s)".format(len(defects)))
        return 1
    if not negatives_ok:
        print("FAIL the audit failed to detect a defect it is supposed to catch")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
