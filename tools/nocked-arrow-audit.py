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
  * its StaticModel names a `model` block that exists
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
for line in body.group(1).splitlines():
    m = re.match(r'\s*(\w+)\s*=\s*\{(.*)\}\s*,?\s*$', line)
    if not m:
        continue
    d = re.search(r'nockedDisplay\s*=\s*"([^"]+)"', m.group(2))
    entries[m.group(1)] = d.group(1) if d else None

if not entries:
    problems.append('RadArchery.BowArrows parsed as empty -- registry format changed?')

# --- scripts: item and model blocks ------------------------------------------
text = '\n'.join(p.read_text(encoding='utf-8') for p in SCRIPTS.rglob('*.txt'))


def block(kind, name):
    """Return the body of `kind name { ... }`, brace-matched, or None."""
    m = re.search(r'\b%s\s+%s\s*\{' % (kind, re.escape(name)), text)
    if not m:
        return None
    i, depth = m.end(), 1
    while i < len(text) and depth:
        if text[i] == '{':
            depth += 1
        elif text[i] == '}':
            depth -= 1
        i += 1
    return text[m.end():i - 1]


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
    if (field(ib, 'Type') or '') != 'Weapon':
        problems.append('%s: Type is %r, must be Weapon -- a non-weapon renders nothing in the '
                        'off-hand (ModelManager.java:746)' % (item_name, field(ib, 'Type')))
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
    mesh, tex = field(mb, 'mesh'), field(mb, 'texture')
    if mesh and not (MODELS / (mesh + '.fbx')).is_file():
        problems.append('model %s: mesh %s -> models_x/%s.fbx not found' % (model_name, mesh, mesh))
    if tex and not (TEXTURES / (tex + '.png')).is_file():
        problems.append('model %s: texture %s -> textures/%s.png not found'
                        % (model_name, tex, tex))

for arrow, full in sorted(entries.items()):
    print('%-10s %s' % (arrow, full or '<none>'))

print('\n=== PROBLEMS (%d)' % len(problems))
for p in problems:
    print('  ' + p)
sys.exit(1 if problems else 0)
