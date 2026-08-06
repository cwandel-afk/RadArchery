#!/usr/bin/env python3
"""Cross-reference audit for the RadArchery off-hand nocked arrow.

The failure this catches is silent. RadArcheryNockedArrow.lua looks a display item
up by name; a typo'd or missing name makes instanceItem() return nil, the handler
falls through to its "no display" branch, and the arrow simply never appears -- no
Lua error, no script parse failure, nothing in console.txt. Same class of defect as
a misspelled loot list in RadGunMod's loot audit.

Checks, for each RadArchery.BowArrows entry:
  * it declares nockedDisplay
  * that "Base.X" resolves to an `item X` block in 42/media/scripts
  * that item is Type = Weapon -- ModelManager.java:746 renders a non-weapon in the
    off-hand only when overrideHandModels is set, which never happens in play
  * it declares a WeaponSprite naming a `model` block that exists -- for a
    Type = Weapon item this is the field the engine actually renders from.
    HandWeapon.getStaticModel() is `staticModel != null ? staticModel : weaponSprite`,
    and HandWeapon.staticModel is never assigned anywhere in the class (Item.java's
    HandWeapon-creation block calls setWeaponSprite() but never setStaticModel()), so
    StaticModel is silently ignored for weapons and getStaticModel() returns null if
    WeaponSprite is missing -- an NPE in ModelManager.addStaticForcedTex on every
    render frame once the item is equipped.
  * its StaticModel names a `model` block that exists -- harmless to also set, and
    still read for the world/inventory paths, but on its own is not enough
  * that model declares an `attachment Bip01_Prop2` -- without it the arrow renders
    at the bone origin with identity rotation, i.e. visibly wrong
  * the model's mesh and texture files exist on disk
  * its item key appears in RadArcheryQuiver.lua's ALLOWED table -- that whitelist is
    a hardcoded parallel list with nothing tying it to the registry, and an arrow
    missing from it is silently refused by both quivers

Usage:  python RadArchery/tools/nocked-arrow-audit.py
Exit code 0 = clean, 1 = problems found.
"""
import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
REGISTRY = MOD / '42/media/lua/shared/RadArcheryRegistry.lua'
SCRIPTS = MOD / '42/media/scripts'
MODELS = MOD / '42/media/models_x'
TEXTURES = MOD / '42/media/textures'
QUIVER = MOD / '42/media/lua/shared/RadArcheryQuiver.lua'

problems = []

# --- registry: arrow key -> nockedDisplay ------------------------------------
reg = REGISTRY.read_text(encoding='utf-8')
body = re.search(r'RadArchery\.BowArrows\s*=\s*\{(.*?)\n\}', reg, re.S)
if not body:
    print('FATAL: could not find RadArchery.BowArrows in %s' % REGISTRY)
    sys.exit(1)

entries = {}
arrow_items = {}
i = 0
text_body = body.group(1)

# Parse entries manually to handle multi-line entries and detect unparseable content
while i < len(text_body):
    # Skip whitespace
    while i < len(text_body) and text_body[i] in ' \t\n\r':
        i += 1
    if i >= len(text_body):
        break

    # Skip comments
    if i < len(text_body) - 1 and text_body[i:i+2] == '--':
        i = text_body.find('\n', i)
        if i == -1:
            break
        i += 1
        continue

    # Skip commas and other separators
    if text_body[i] in ',;':
        i += 1
        continue

    # Try to match: key = {
    m = re.match(r'(\w+)\s*=\s*\{', text_body[i:])
    if not m:
        # Unparseable content - report it
        line_end = text_body.find('\n', i)
        if line_end == -1:
            line_end = len(text_body)
        snippet = text_body[i:line_end].strip()
        if snippet:
            problems.append('RadArchery.BowArrows: could not parse: %s' % snippet)
        i = line_end + 1 if line_end < len(text_body) else len(text_body)
        continue

    key = m.group(1)
    i += m.end()

    # Find matching closing brace
    depth = 1
    start = i
    while i < len(text_body) and depth > 0:
        if text_body[i] == '{':
            depth += 1
        elif text_body[i] == '}':
            depth -= 1
        i += 1

    if depth != 0:
        problems.append('RadArchery.BowArrows: unterminated brace for %s' % key)
        continue

    entry_content = text_body[start:i-1]
    d = re.search(r'nockedDisplay\s*=\s*"([^"]+)"', entry_content)
    entries[key] = d.group(1) if d else None
    it = re.search(r'\bitem\s*=\s*"([^"]+)"', entry_content)
    arrow_items[key] = it.group(1) if it else None

if not entries:
    problems.append('RadArchery.BowArrows parsed as empty -- registry format changed?')

# --- scripts: item and model blocks ------------------------------------------
text = '\n'.join(p.read_text(encoding='utf-8') for p in SCRIPTS.rglob('*.txt'))


def block(kind, name):
    """Return the body of `kind name { ... }`, brace-matched, or None.

    Returns None if the block is not found or if braces are unterminated.
    """
    m = re.search(r'\b%s\s+%s\s*\{' % (kind, re.escape(name)), text)
    if not m:
        return None
    i, depth = m.end(), 1
    start = m.end()
    while i < len(text) and depth:
        if text[i] == '{':
            depth += 1
        elif text[i] == '}':
            depth -= 1
        i += 1

    # Detect unterminated block (depth != 0 means we ran out of text without closing)
    if depth != 0:
        problems.append('%s %s: unterminated block (unclosed braces)' % (kind, name))
        return None

    return text[start:i - 1]


def field(body_text, key):
    m = re.search(r'\b%s\s*=\s*([^,\n}]+)' % key, body_text)
    return m.group(1).strip() if m else None


for arrow, full in sorted(entries.items()):
    if not full:
        problems.append('BowArrows.%s: no nockedDisplay -- no arrow will show for it' % arrow)
        continue
    item_name = full.split('.', 1)[-1]
    ib = block('item', item_name)
    if ib is None:
        problems.append('BowArrows.%s -> %s: no `item %s` block in 42/media/scripts'
                        % (arrow, full, item_name))
        continue
    item_type = field(ib, 'Type') or ''
    if item_type != 'Weapon':
        problems.append('%s: Type is %r, must be Weapon -- a non-weapon renders nothing in the '
                        'off-hand (ModelManager.java:746)' % (item_name, item_type))
    weapon_sprite = field(ib, 'WeaponSprite')
    if not weapon_sprite:
        problems.append('%s: no WeaponSprite field -- Type = Weapon items render from '
                        'WeaponSprite; StaticModel is ignored by HandWeapon.getStaticModel()'
                        % item_name)
    else:
        wb = block('model', weapon_sprite)
        if wb is None:
            problems.append('%s: WeaponSprite = %s but no `model %s` block exists'
                            % (item_name, weapon_sprite, weapon_sprite))
    model_name = field(ib, 'StaticModel')
    if not model_name:
        problems.append('%s: no StaticModel field' % item_name)
        continue
    mb = block('model', model_name)
    if mb is None:
        problems.append('%s: StaticModel = %s but no `model %s` block exists'
                        % (item_name, model_name, model_name))
        continue
    if not re.search(r'\battachment\s+Bip01_Prop2\s*\{', mb):
        problems.append('model %s: no `attachment Bip01_Prop2` -- the arrow would render at the '
                        'bone origin with identity rotation' % model_name)
    mesh = field(mb, 'mesh')
    if not mesh:
        problems.append('model %s: no mesh field' % model_name)
    elif not (MODELS / (mesh + '.fbx')).is_file():
        problems.append('model %s: mesh %s -> models_x/%s.fbx not found' % (model_name, mesh, mesh))

    tex = field(mb, 'texture')
    if not tex:
        problems.append('model %s: no texture field' % model_name)
    elif not (TEXTURES / (tex + '.png')).is_file():
        problems.append('model %s: texture %s -> textures/%s.png not found'
                        % (model_name, tex, tex))

# --- quiver whitelist ---------------------------------------------------------
# RadArcheryQuiver.lua's ALLOWED table is a hardcoded parallel list of arrow type
# names backing AcceptItemFunction.RadArchery_Arrows. Nothing ties it to the
# registry, and the failure is silent and total: AcceptItemFunction returning
# false just makes both quivers refuse the arrow, with no error logged anywhere.
if not QUIVER.is_file():
    problems.append('MISSING %s' % QUIVER)
else:
    quiver_text = QUIVER.read_text(encoding='utf-8')
    allowed_body = re.search(r'local ALLOWED\s*=\s*\{(.*?)\n\}', quiver_text, re.S)
    if allowed_body is None:
        problems.append('RadArcheryQuiver.lua has no `local ALLOWED = { ... }` table '
                        '-- the quiver whitelist check cannot run.')
    else:
        allowed = set(re.findall(r'(\w+)\s*=\s*true', allowed_body.group(1)))
        for arrow_key in sorted(arrow_items):
            item_key = arrow_items[arrow_key]
            if not item_key:
                problems.append('BowArrows.%s: no item field -- cannot check the quiver '
                                'whitelist for it.' % arrow_key)
                continue
            if item_key.rsplit('.', 1)[-1] not in allowed:
                problems.append(
                    'BowArrows.%s -> %s is not in RadArcheryQuiver.lua ALLOWED, so both '
                    'quivers will silently REFUSE it (AcceptItemFunction returns false '
                    'with no error).' % (arrow_key, item_key))

for arrow, full in sorted(entries.items()):
    print('%-10s %s' % (arrow, full or '<none>'))

print('\n=== PROBLEMS (%d)' % len(problems))
for p in problems:
    print('  ' + p)
sys.exit(1 if problems else 0)
