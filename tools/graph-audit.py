#!/usr/bin/env python3
"""Structural audit of the RadArchery player animation graph.

anim-audit.py answers "does every clip a node names actually exist and load?".
This answers "is the node itself wired so the engine can ever reach it?" -- the
class of defect that is silent at parse time and invisible in game except as
wrong-looking movement. It checks, per node:

  * m_Name matches a vanilla node in the same state directory. Transitions are
    matched against the DESTINATION NODE name (AnimNode.java:224), so a uniquely
    named node is unreachable by every transition in the game.
  * m_Priority 10 (house style, kept uniform) and both gating conditions, so the
    node cannot hijack non-bow firearms.
    m_Priority does NOT decide which node the engine picks -- that is
    m_ConditionPriority then condition count (AnimNode.compareSelectionConditions;
    m_Priority is only AnimLayer's animation-TRACK blend priority). Selection
    against other installed mods is audited by node-selection-audit.py, not here.
  * no x_extends / x_include AT ALL. Both are unresolvable from inside a mod on
    a case-sensitive filesystem, so a node carrying one loads on Windows and
    FileNotFounds at boot on a Linux dedicated server. See the check itself.
  * every state FOLDER is spelt exactly as vanilla spells it -- the engine walks
    those by literal path, so a case difference is two states on Linux and one on
    Windows. Same failure family as the point above, different mechanism.
  * every m_2DBlendTri references a blend slot that exists.
  * no looping node plays a zero-duration clip (currentTimeValue %= 0 -> NaN
    every tick, which collapses the skeleton).
  * two nodes in one state may share a name ONLY if their conditions differ.
    Sharing is legitimate and sometimes required: aim/aim_bow.xml and
    aim/sneakAim_bow.xml are both "aim_rifle" because transitions resolve
    against the destination node's NAME, so a crouch-specific specialisation
    still has to answer to the same name. Identical conditions on a shared
    name, though, is a copy-paste duplicate: one of the two can never win.

Usage:  python RadArchery/tools/graph-audit.py
"""
import re
import sys
import json
import struct
import xml.etree.ElementTree as ET
from pathlib import Path
from collections import defaultdict

MOD = Path(__file__).resolve().parent.parent
SETS = MOD / '42/media/AnimSets/player'
ANIMS = MOD / '42/media/anims_X/Bob'
VAN = Path(r'D:/SteamLibrary/steamapps/common/ProjectZomboid/media/AnimSets/player')

# Nodes that are mod-only by design (selected by a WeaponReloadType condition,
# never reached by a transition target), so they must NOT shadow a vanilla name.
MOD_ONLY = {'LoadBow', 'UnloadBow'}

# The prone Weapon sentinel, read from the Lua rather than spelled here. It is the
# ONLY gate on maskingright/pronehandmask_bow.xml, so a rename on one side and not
# the other would silently un-reach that node and hand the bow's Bip01_Prop1 bone
# back to Fancy Handwork's pistol clip -- with nothing in console.txt, and visible
# only while lying down. Same discipline as node-selection-audit.py's
# check_sentinel_matches_lua().
_prone_lua = (MOD / '42/media/lua/shared/RadArcheryProne.lua').read_text(encoding='utf-8')
_m = re.search(r'RadArchery\.ProneWeaponValue\s*=\s*"([^"]+)"', _prone_lua)
if _m is None:
    raise SystemExit("graph-audit: cannot find RadArchery.ProneWeaponValue in "
                     "lua/shared/RadArcheryProne.lua -- the prone masking node's only "
                     "gate cannot be verified")
PRONE_WEAPON = _m.group(1)



# Nodes that shadow a THIRD-PARTY node instead of a vanilla one, as
# state -> {m_Name: what it shadows}.
#
# The usual rule below ("m_Name must match a vanilla node in the same state") is
# about transition reachability, and it assumes the node we are outranking is a
# vanilla one. These two are not: vanilla ships nothing in maskingleft/maskingright
# that our gating variables could ever reach, because vanilla never writes the mask
# value they match. They exist purely to take Bip01_Prop1/Bip01_Prop2 back from a
# mod that claimed them, and they carry that mod's node name for the same
# transition-reachability reason (AnimNode.java:224). Whether they actually WIN is
# not knowable from this file at all -- it depends on which mods are installed --
# so node-selection-audit.py is what checks it. Each file's header comment carries
# the full mechanism.
#
# 'idle' is the odd one out and the newest: idle/prone_bow.xml is a FULL-BODY node,
# not a mask. It shadows Lethal Stealth's LTS_Idle_prone so that transitions into the
# prone idle reach it (AnimNode.java:224), and it wins on the mod's cp 500 band. The
# design was rejected once, for naming an LS ASSET; it is allowed now only because it
# names one of this mod's own clips, which is what full_body_shadow_checks() pins.
THIRD_PARTY_SHADOW = {
    'maskingleft': {'FHholdingitemleft': 'FancyHandwork'},
    'maskingright': {'FHholdinggunright': 'FancyHandwork'},
    'idle': {'LTS_Idle_prone': 'LethalStealth'},
    # The prone locomotion set, added 2026-08-25 alongside the idle pose. LS points
    # movement, run AND sprint at one clip and varies only m_SpeedScale, hence the
    # repeated name; every prone TURN node of theirs plays a static pose, so ours do
    # too. See each file's header.
    'movement': {'LTS_proneRun': 'LethalStealth'},
    'run': {'LTS_proneRun': 'LethalStealth'},
    'sprint': {'LTS_proneSprint': 'LethalStealth'},
    'strafe': {'LTS_strafeDefault_Prone': 'LethalStealth'},
    'turning': {'LTS_turn_idle_prone': 'LethalStealth'},
    'turningIdle180': {'LTS_turn_idle_180_prone': 'LethalStealth'},
    'turningMovement180': {'LTS_turn_walk_prone_180': 'LethalStealth'},
}

# A scratch export: one clip re-exported on its own, under a name that cannot collide
# with the shipped one, so an animator can iterate without re-exporting the whole set.
# Legitimate while tuning and NEVER shippable -- the file is a working copy, and a node
# pointing at it would ship the working copy as the asset. Not a hard failure by default
# (a permanently red suite hides the next real one), but --ship makes it fatal, and
# tools/sync-workshop.ps1 passes --ship.
TEST_CLIP_PREFIX = 'aBob_'
SHIP = '--ship' in sys.argv
test_clips = []

problems, notes = [], []

def clip_duration(name):
    p = ANIMS / (name + '.glb')
    if not p.is_file():
        return None
    d = p.read_bytes()
    off, n = 12, len(d)
    g = None
    while off < n:
        clen, ctype = struct.unpack_from('<I4s', d, off)
        if ctype == b'JSON':
            g = json.loads(d[off+8:off+8+clen].decode('utf-8')); break
        off += 8 + clen
    if not g:
        return None
    for a in g.get('animations', []):
        if a.get('name') == name:
            dur = 0.0
            for s in a.get('samplers', []):
                acc = g['accessors'][s['input']]
                dur = max(dur, float((acc.get('max') or [0])[0]))
            return dur
    return None

# vanilla node names per state directory
van_names = defaultdict(set)
for p in VAN.rglob('*.xml'):
    try:
        r = ET.parse(p).getroot()
    except ET.ParseError:
        continue
    nm = r.findtext('m_Name')
    if nm:
        van_names[p.parent.name].add(nm)

def _chain(path):
    """[child, parent, grandparent, ...] roots along the x_extends chain.

    Every field this audit checks -- m_Name, m_Priority, the Weapon/bow gates --
    can be INHERITED rather than restated, so reading only the file's own root
    reports a node that extends a sibling as nameless, priority-less and
    ungated. The femaleIdle_* nodes were exactly that shape before their
    2026-08-18 deletion; this walk still guards against any future node that
    x_extends a sibling, in this mod or a third party's.
    """
    out, p, visited = [], path, set()
    while p is not None and p.is_file() and p not in visited:
        visited.add(p)
        r = ET.parse(p).getroot()
        out.append(r)
        ext = r.get('x_extends')
        p = (p.parent / ext) if ext else None
    return out


def _field(chain, tag):
    """First value found walking child -> parent, which is how x_extends resolves
    a text-only element (the child's copy replaces the parent's)."""
    for r in chain:
        t = r.findtext(tag)
        if t is not None:
            return t
    return None


def _conditions(chain):
    """Resolved {(m_Name, m_Value)} set, merged the way PZXmlUtil.TagTable does.

    A child <m_Conditions> carrying an x_name overrides the parent element with
    that same x_name. One WITHOUT an x_name is matched POSITIONALLY, against the
    parent element at the same per-tag index, and overrides it -- it is NOT
    appended (PZXmlUtil.java:372-381; NamedTagEntry.getUniqueKey :344-346 keys an
    unnamed entry as "node_" + index). This is why every added condition in this
    mod must carry a unique x_name: an unnamed one silently overwrites the
    parent's first condition instead of adding to it, which would quietly delete
    a Weapon or RadArcheryRangedType gate.
    """
    merged = []
    for r in reversed(chain):                       # deepest parent first
        for i, e in enumerate(r.findall('m_Conditions')):
            x = e.get('x_name')
            hit = None
            for j, (hx, _) in enumerate(merged):
                if (hx == x) if x else (j == i):
                    hit = j
                    break
            sub = {c.tag: c.text for c in e}
            if hit is None:
                merged.append((x, sub))
            else:
                merged[hit][1].update(sub)
    return {(d.get('m_Name'), d.get('m_Value')) for _, d in merged}


# The engine walks AnimSet state folders by LITERAL relative path -- AnimationSet.Load
# lists "media/AnimSets/<set>" (AnimationSet.java:52) and AnimState.Parse then lists each
# state folder it found (AnimState.java:75), passing the name straight into
# new File(root, relPath) per game/mod root (ZomboidFileSystem.walkGameAndModFilesInternal).
# Nothing lowercases it, so on a Linux server a state folder whose casing differs from
# vanilla's is a SEPARATE state: our files load, vanilla's do not join them, and because
# AnimationSet.Load keys states by name.toLowerCase() the two folders then collide on one
# key and the later one silently wins. On Windows the same two folders are one folder.
# Every state name this mod ships must therefore be byte-identical to vanilla's.
_van_dirs = {d.name for d in VAN.iterdir() if d.is_dir()}
for d in sorted({q.parent for q in SETS.rglob('*.xml')}):
    top = d.relative_to(SETS).parts[0]
    if top not in _van_dirs:
        hit = next((v for v in _van_dirs if v.lower() == top.lower()), None)
        if hit:
            problems.append("AnimSets/player/%s: vanilla spells this state '%s' -- on a Linux "
                            "server the two are different folders and one silently shadows the "
                            "other" % (top, hit))

seen = defaultdict(list)
print("%-42s %-22s %-4s %-5s %-5s %s" %
      ("file", "m_Name", "pri", "loop", "sync", "gates"))
print("-" * 104)

for path in sorted(SETS.rglob('*.xml')):
    rel = str(path.relative_to(SETS)).replace('\\', '/')
    root = ET.parse(path).getroot()
    state = path.parent.name
    chain = _chain(path)
    name = _field(chain, 'm_Name') or '(none)'
    pri = _field(chain, 'm_Priority') or '-'
    loop = _field(chain, 'm_Looped') or 'true*'
    sync = _field(chain, 'm_SyncTrackingEnabled') or 'true*'
    conds = _conditions(chain)
    seen[(state, name.lower())].append((rel, frozenset(conds)))
    gates = []
    if ('Weapon', 'firearm') in conds:
        gates.append('weapon')
    # A masking node that must keep working WHILE PRONE cannot gate on
    # Weapon == firearm: RadArcheryNockedArrow.lua has overwritten Weapon with the
    # sentinel by then. The sentinel is an equally strong gate -- stronger, in fact,
    # since no other mod can compute that value -- so it counts as the weapon gate.
    prone_gate = ('Weapon', PRONE_WEAPON) in conds
    if prone_gate:
        gates.append('weapon:prone')
    if ('RadArcheryRangedType', 'bow') in conds:
        gates.append('bow')
    print("%-42s %-22s %-4s %-5s %-5s %s" %
          (rel, name, pri, loop, sync, ",".join(gates) or "-"))

    # x_extends / x_include CANNOT be used from inside a mod. Both route through
    # PZXmlUtil.parseXml -> ZomboidFileSystem.resolveRelativePath -> getRelativeFile,
    # which LOWERCASES the whole absolute path before relativising it against the
    # game base URI (ZomboidFileSystem.java:906-908, confirmed in the shipped jar,
    # not just the decompile). On a Linux dedicated server the mod cache lives UNDER
    # the game base, so that relativise succeeds and hands back an all-lowercase
    # relative path such as
    #   .cache/mods/radarchery/42/media/animsets/player/movement/walk_bow.xml
    # which resolveFileOrGUID (:1114-1122) cannot repair, because activeFileMap is
    # keyed by paths relative to the MOD's own version dir (media/animsets/...),
    # never by .cache/mods/... ones. The miss returns the mangled string verbatim
    # and parseXmlInternal opens it as a literal path: NTFS resolves it, ext4 does
    # not. Diagnosed 2026-08-18 from a Linux server boot log -- every one of the
    # fourteen femaleIdle_* twins threw PZXmlParserException/FileNotFoundException
    # out of LuaManager.refreshAnimSets, i.e. at STARTUP, before any player joined.
    # Whether the base is shipped alongside is irrelevant; it always was here.
    # Flatten the node into a self-contained merge instead, as every other node in
    # this mod already is.
    for attr in ('x_extends', 'x_include'):
        ext = root.get(attr)
        if ext:
            problems.append("%s: %s=%s -- unusable from inside a mod. The engine lowercases "
                            "the resolved path, so this node loads on Windows and throws "
                            "FileNotFoundException at boot on a Linux server. Flatten it into "
                            "a self-contained node." % (rel, attr, ext))

    shadows = THIRD_PARTY_SHADOW.get(state, {})
    if name in MOD_ONLY:
        if name in van_names.get(state, set()):
            problems.append("%s: mod-only node '%s' collides with a vanilla name" % (rel, name))
    elif name in shadows:
        notes.append("%s: shadows %s's '%s' rather than a vanilla node -- reachability and "
                     "rank are audited by node-selection-audit.py, not here"
                     % (rel, shadows[name], name))
        if pri != '10':
            problems.append("%s: m_Priority is %s, expected 10 (house style)" % (rel, pri))
        if 'bow' not in gates:
            problems.append("%s: missing RadArcheryRangedType==bow gate" % rel)
        if 'weapon' not in gates and not prone_gate:
            problems.append("%s: missing Weapon==firearm gate (or the prone sentinel "
                            "Weapon==%s)" % (rel, PRONE_WEAPON))
        bw = root.findall('m_SubStateBoneWeights')
        if not state.startswith('masking'):
            # A FULL-BODY third-party shadow. idle/prone_bow.xml is the only one.
            if bw:
                problems.append("%s: a full-body shadow must not carry m_SubStateBoneWeights -- "
                                "masking it would let the pose it replaces show through" % rel)
            # The gate that keeps it out of every standing state. Without it a cp 500
            # full-body node would outrank the standing bow nodes as well.
            if ('ltsproneposition', 'true') not in conds:
                problems.append("%s: missing ltsproneposition==true gate -- a full-body node at "
                                "cp 500 without it would win while STANDING too" % rel)
            # The whole reason a node of our own is permissible here. A node naming an LS
            # asset was considered and rejected for the original prone fix, because
            # anim-audit.py structurally cannot check another mod's clips: a rename or an
            # unsubscribe on their side would break it with nothing in console.txt.
            clip = root.findtext('m_AnimName') or ''
            if clip.startswith(TEST_CLIP_PREFIX):
                test_clips.append((rel, clip))
                clip = clip[1:]  # 'aBob_X' -> 'Bob_X': strip the scratch marker only
            if not clip.startswith('Bob_Rad'):
                problems.append("%s: m_AnimName '%s' is not one of this mod's own clips. A node "
                                "shadowing a third party must name a Bob_Rad* clip from "
                                "anims_X/Bob -- naming THEIR asset is the design that was "
                                "rejected, since nothing offline can verify it still exists"
                                % (rel, clip))
            continue_masking = False
        else:
            continue_masking = True

        # EVERY masking shadow needs the Bip01 @ 0.00 binding, whatever else it does.
        # AnimNode.Parse (:167-173) swaps an EMPTY m_SubStateBoneWeights for a default
        # set that claims Bip01_Prop1 AND Bip01_Prop2 at weight 1.0, so an empty list
        # is never how you say "leave the arrow alone".
        bound = {b.findtext('boneName'): float(b.findtext('weight') or 1.0) for b in bw}
        if not continue_masking:
            pass
        elif not bw:
            problems.append("%s: no m_SubStateBoneWeights -- the engine substitutes a default "
                            "set that claims Bip01_Prop1/Bip01_Prop2 at weight 1.0, which is "
                            "the opposite of what this node is for" % rel)
        elif bound.get('Bip01') != 0.0:
            problems.append("%s: expected a Bip01 binding at weight 0.00 to zero the "
                            "whole skeleton (includeDescendants defaults true)" % rel)
        else:
            # ALL THREE masking shadows hand BOTH prop bones back to the base layer.
            # The prone one claimed Bip01_Prop1 until 2026-08-25, when idle/prone_bow.xml
            # put this mod's own full-body clip on the base layer and gave it something
            # correct to defer to. Claiming either bone is now the defect in every case.
            for bone in ('Bip01_Prop1', 'Bip01_Prop2'):
                if bound.get(bone, 0.0) != 0.0:
                    problems.append("%s: claims %s at weight %s -- this shadow exists to "
                                    "RELEASE the prop bones to the base layer, which is "
                                    "where the Bob_Rad*_Bow alignment lives"
                                    % (rel, bone, bound[bone]))
    else:
        if name not in van_names.get(state, set()):
            problems.append("%s: m_Name '%s' matches no vanilla node in state '%s' -- "
                            "transitions target node names, so it is unreachable" % (rel, name, state))
        if pri != '10':
            problems.append("%s: m_Priority is %s, expected 10 (must outrank the vanilla node it shadows)" % (rel, pri))
        if 'bow' not in gates:
            problems.append("%s: missing RadArcheryRangedType==bow gate -- would hijack non-bow firearms" % rel)
        if 'weapon' not in gates:
            problems.append("%s: missing Weapon==firearm gate" % rel)

    # blend-space integrity
    slots = {}
    for b in root.findall('m_2DBlends'):
        rid = b.get('referenceID')
        if rid is None:
            problems.append("%s: an m_2DBlends has no referenceID" % rel)
            continue
        slots[rid] = b.findtext('m_AnimName')
        if b.findtext('m_XPos') is None or b.findtext('m_YPos') is None:
            problems.append("%s: blend slot %s missing m_XPos/m_YPos" % (rel, rid))
    for tri in root.findall('m_2DBlendTri'):
        for tag in ('node1', 'node2', 'node3'):
            v = tri.findtext(tag)
            if v is None:
                problems.append("%s: an m_2DBlendTri is missing %s" % (rel, tag))
            elif v not in slots:
                problems.append("%s: m_2DBlendTri references slot %s which does not exist" % (rel, v))

    # duplicate coordinates would make a degenerate triangle
    coords = defaultdict(list)
    for b in root.findall('m_2DBlends'):
        coords[(b.findtext('m_XPos'), b.findtext('m_YPos'))].append(b.get('referenceID'))
    for c, ids in coords.items():
        if len(ids) > 1:
            notes.append("%s: slots %s share coordinate %s" % (rel, "+".join(ids), c))

    # zero-duration clip in a looping node = NaN
    looping = (root.findtext('m_Looped') or 'true') != 'false'
    for clip in {root.findtext('m_AnimName')} | set(slots.values()):
        if not clip:
            continue
        dur = clip_duration(clip)
        if dur is not None and dur <= 0.0 and looping:
            problems.append("%s: looping node plays zero-duration clip '%s' -- "
                            "currentTimeValue %%= 0 gives NaN every tick" % (rel, clip))

for (state, lname), entries in sorted(seen.items()):
    if len(entries) < 2:
        continue
    names = [rel for rel, _ in entries]
    condsets = [cs for _, cs in entries]
    if len(set(condsets)) == len(condsets):
        # every one differs -> deliberate specialisation, which is how a
        # crouch-only variant coexists with its standing sibling
        notes.append("state '%s' has %d nodes named '%s' with DIFFERENT conditions "
                     "(deliberate specialisation): %s" %
                     (state, len(entries), lname, ", ".join(names)))
    else:
        problems.append("state '%s' has %d nodes named '%s' and at least two share an "
                        "identical condition set, so one can never be selected: %s" %
                        (state, len(entries), lname, ", ".join(names)))

if test_clips:
    print("\n=== SCRATCH CLIPS STILL WIRED UP (%d) %s" %
          (len(test_clips), "-- FATAL, --ship was passed" if SHIP else "-- fine while tuning"))
    for rel, clip in test_clips:
        print("   %s -> %s   (re-export as %s before shipping)"
              % (rel, clip, clip[1:]))
    if SHIP:
        problems.append("%d node(s) still point at a scratch %s* clip; re-export under the "
                        "shipping name and repoint them" % (len(test_clips), TEST_CLIP_PREFIX))

print("\n=== PROBLEMS (%d)" % len(problems))
for p in problems:
    print(" ! " + p)
print("\n=== NOTES (%d)" % len(notes))
for n in notes:
    print(" - " + n)

sys.exit(1 if problems else 0)
