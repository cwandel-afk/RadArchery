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


# ---- the off-hand grip, and recovering it from a slot somebody else emptied ----------------
# Reported 2026-08-25: nock a bow, go prone with Lethal Stealth installed, stand back up, and the
# bow animates as a HANDGUN until re-equipped or nocked again.
#
# LS's prone transition (LTSProneTimedAction:start) calls removeFromHands() on BOTH hand items and
# puts back only what RET_LTS.isHandEquippableValid accepts -- an aimed firearm, bare hands or a
# WeaponPart. The bow passes; our display arrow (Type = Weapon, Ranged = FALSE) does not, so the
# off-hand is left EMPTY. sync() re-established the vanilla two-hand grip only when the off-hand
# still held our OWN display arrow, so nothing ran, and WeaponType.getWeaponType reports HANDGUN
# whenever inv1 ~= inv2 (an IDENTITY check, WeaponType.java:105-109).
#
# The decision now lives in RadArchery.offHandPlan so it can be exercised as a truth table
# offline. These checks keep it there and keep the recovery row reachable.
OFFHAND = MOD / '42/media/lua/shared/RadArcheryOffHand.lua'
NOCKED_HANDLER = MOD / '42/media/lua/client/RadArcheryNockedArrow.lua'

def _lua_code(text):
    """Comment-stripped Lua, so a file that only DESCRIBES the fix cannot satisfy these checks.

    Same discipline as arrow-selection-audit.py's _code(). Without it every check below can be
    passed by a comment mentioning the call -- and this handler's comments do mention it, which
    negative test N4 caught by passing when the real call site had been renamed away.
    """
    text = re.sub(r'--\[\[.*?\]\]', '', text, flags=re.S)
    return re.sub(r'--[^\n]*', '', text)


offhand_src = _lua_code(OFFHAND.read_text(encoding='utf-8')) if OFFHAND.is_file() else ''
handler_src = _lua_code(NOCKED_HANDLER.read_text(encoding='utf-8')) if NOCKED_HANDLER.is_file() else ''

if not offhand_src:
    problems.append('lua/shared/RadArcheryOffHand.lua is missing -- the off-hand decision is a '
                    'truth table and must stay where luajit tools/offhand-test.lua can load it')
else:
    for fn in ('function RadArchery.offHandPlan', 'function RadArchery.offHandClaimable'):
        if fn not in offhand_src:
            problems.append('RadArcheryOffHand.lua does not define %s' % fn.split()[-1])
    # The recovery row itself. Without it the handler cannot get the grip back from an off-hand
    # emptied by a third party, which is the entire reason this file exists.
    if 'kind == "empty"' not in offhand_src:
        problems.append(
            'RadArcheryOffHand.lua no longer decides anything about an EMPTY off-hand. A bow '
            'whose off-hand is empty is held one-handed, and WeaponType.getWeaponType reports '
            'HANDGUN for it -- the 2026-08-25 bug. The two-hand grip must be recoverable from a '
            'slot this mod did not empty.')

if not handler_src:
    problems.append('lua/client/RadArcheryNockedArrow.lua is missing')
else:
    if 'RadArchery.offHandPlan' not in handler_src:
        problems.append(
            'RadArcheryNockedArrow.lua does not call RadArchery.offHandPlan, so the off-hand '
            'decision has grown a second copy that offhand-test.lua cannot see.')
    if 'require "RadArcheryOffHand"' not in handler_src:
        problems.append(
            'RadArcheryNockedArrow.lua does not require RadArcheryOffHand. Lua load order is not '
            'guaranteed, so an unrequired dependency is nil at call time.')
    # The specific regression: gating the grip restore on the slot still holding OUR arrow.
    if 'elseif ours then' in handler_src:
        problems.append(
            'RadArcheryNockedArrow.lua restores the off-hand grip behind `elseif ours then`, '
            'which only fires when the slot still holds one of OUR display arrows. That is the '
            '2026-08-25 bug: Lethal Stealth empties the slot and refuses to put a non-firearm '
            'back, so the branch never ran and the bow stayed in a one-handed grip reading as a '
            'handgun. Route the decision through RadArchery.offHandPlan instead.')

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

for arrow, full in sorted(entries.items()):
    print('%-10s %s' % (arrow, full or '<none>'))

print('\n=== PROBLEMS (%d)' % len(problems))
for p in problems:
    print('  ' + p)
sys.exit(1 if problems else 0)
