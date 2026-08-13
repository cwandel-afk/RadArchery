#!/usr/bin/env python3
"""Does any OTHER mod's anim node outrank a RadArchery bow node?

graph-audit.py answers "is this node wired so the engine can reach it?".
anim-audit.py answers "does every clip it names exist?".
This answers "when a third-party animation mod is also installed, does OUR node
actually get SELECTED?" -- the defect class that made crouch-aiming a bow look
like holding a rifle, which no other tool here could see because it only exists
when two mods are installed together.

It is a faithful port of the engine's selection code, decompiled from
projectzomboid.jar with javap:

  AnimNode.compareSelectionConditions(a, b)
      1. isAbstract differs                -> the abstract node loses
      2. a.conditionPriority vs b.conditionPriority
      3. a.conditions.length vs b.conditions.length
      4. otherwise 0
    m_Priority is NOT part of this. Engine-wide it is read once, by AnimLayer,
    which copies AnimNode.getPriority() into StartAnimTrackParameters.priority
    -- animation TRACK blend priority. It never selects a node. Do not "fix" a
    selection problem by changing m_Priority; it cannot work.

  AnimState.addNode(n)
      inserts n at the first index where n outranks the node already there, so
      AnimState.nodes is kept sorted DESCENDING by that comparator.

  AnimState.getAnimNodes(src, out)
      best = null
      for n in nodes:                                  # sorted order
          if best != null and best.compare(n) > 0: break
          if not n.checkConditions(src): continue
          best = n; out.add(n)
    => the winner is the highest-RANKED node whose conditions pass, where rank
    is (conditionPriority, condition count) and nothing else.

x_extends is resolved the way the engine does it: the child inherits the
parent's element list and merges its own elements in BY THEIR x_name GUID
(verified against Lethal Stealth's LTS_SneakingFirearmSingle, whose lone
condition carries the parent's FireMode GUID and overrides only its value).
Counting a child's literal <m_Conditions> elements instead would badly
under-count its rank -- that node has 1 literal and 7 effective conditions.

Usage:  python tools/node-selection-audit.py
Exit 1 if any third-party node outranks a RadArchery bow node.
"""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from collections import defaultdict

MOD = Path(__file__).resolve().parent.parent
RAD = MOD / '42/media/AnimSets/player'
VAN = Path(r'D:/SteamLibrary/steamapps/common/ProjectZomboid/media/AnimSets/player')
WORKSHOP = Path(r'D:/SteamLibrary/steamapps/workshop/content/108600')

SCALARS = ('m_Name', 'm_AnimName', 'm_ConditionPriority', 'm_Priority', 'm_IsAbstract')


def _merge(child, parent):
    """Return an element list merged the way x_extends does: start from the
    parent's, then for each child element either override the parent element
    carrying the same x_name (field by field) or append it."""
    out = [dict(tag=e.tag, x=e.get('x_name'), sub={s.tag: s.text for s in e})
           for e in parent]
    for e in child:
        x = e.get('x_name')
        hit = next((o for o in out if x is not None and o['x'] == x and o['tag'] == e.tag), None)
        if hit:
            for s in e:
                hit['sub'][s.tag] = s.text
        else:
            out.append(dict(tag=e.tag, x=x, sub={s.tag: s.text for s in e}))
    return out


def _elements(path, depth=0):
    """Fully resolved (tag, x_name, subfields) list plus resolved scalars."""
    if depth > 8:
        raise RuntimeError('x_extends cycle at %s' % path)
    root = ET.parse(path).getroot()
    own = [dict(tag=e.tag, x=e.get('x_name'), sub={s.tag: s.text for s in e}) for e in root]
    scal = {t: root.findtext(t) for t in SCALARS}
    ext = root.get('x_extends')
    if ext:
        p = path.parent / ext
        if p.is_file():
            pel, pscal = _elements(p, depth + 1)
            # rebuild as elements for the merge helper
            class _E:
                def __init__(self, d):
                    self.tag = d['tag']; self._x = d['x']; self._s = d['sub']
                def get(self, k):
                    return self._x if k == 'x_name' else None
                def __iter__(self):
                    for k, v in self._s.items():
                        e = ET.Element(k); e.text = v; yield e
            own = _merge([_E(d) for d in own], [_E(d) for d in pel])
            for t in SCALARS:
                if scal.get(t) is None:
                    scal[t] = pscal.get(t)
    return own, scal


class Node:
    def __init__(self, path, origin):
        els, scal = _elements(path)
        self.path, self.origin = path, origin
        self.name = scal.get('m_Name')
        self.anim = scal.get('m_AnimName')
        cp = scal.get('m_ConditionPriority')
        self.cp = int(cp) if cp and cp.strip() else 0
        self.abstract = (scal.get('m_IsAbstract') or '').strip().lower() == 'true'
        self.conds = []
        for e in els:
            if e['tag'] != 'm_Conditions':
                continue
            s = e['sub']
            val = s.get('m_Value', s.get('m_BoolValue', s.get('m_StringValue')))
            self.conds.append((s.get('m_Name'), s.get('m_Type'), '' if val is None and 'm_Value' in s else val))

    def rank(self):
        return (0 if self.abstract else 1, self.cp, len(self.conds))

    def compare(self, o):
        return (self.rank() > o.rank()) - (self.rank() < o.rank())

    def check(self, v):
        for (nm, ty, val) in self.conds:
            if nm is None or ty == 'OR':
                return None
            actual = v.get(nm)
            if ty == 'BOOL':
                if bool(actual) is not (str(val).strip().lower() == 'true'):
                    return False
            elif ty == 'STRING':
                if str(actual if actual is not None else '').lower() != str(val or '').strip().lower():
                    return False
            else:
                return None
        return True

    def __repr__(self):
        return "%-24s cp=%-4d conds=%-2d [%s] %s" % (
            self.name, self.cp, len(self.conds), self.origin, self.path.name)


def _vkey(name):
    """Sort key for a build folder name ('42', '42.19', '42.9')."""
    return tuple(int(p) if p.isdigit() else -1 for p in name.split('.'))


def third_party():
    """Every installed workshop mod that ships player AnimSets, except ours.

    The build folder is globbed as '*', NOT '42'. Mods name it after the build
    they target -- Lethal Stealth ships '42', Fancy Handwork ships '42.19' -- so
    the old '42' literal silently skipped every mod that pinned a point release.
    That is why this audit reported "third-party anim mods detected: LethalStealth"
    while Fancy Handwork was installed and breaking the bow grip: the collision was
    in a folder the glob could not see. A mod that ships several build folders is
    reduced to its HIGHEST one, matching what the game loads, so its nodes are not
    counted twice.
    """
    best = {}
    if not WORKSHOP.is_dir():
        return []
    for info in WORKSHOP.glob('*/mods/*/*/media/AnimSets/player'):
        modname = info.parents[3].name
        if modname.lower().startswith('radarchery'):
            continue
        ver = info.parents[2].name
        if modname not in best or _vkey(ver) > _vkey(best[modname][0]):
            best[modname] = (ver, info)
    return [(m, p) for m, (_, p) in sorted(best.items())]


def load_state(state, sources):
    nodes = []
    for label, root in sources:
        d = root / state
        if not d.is_dir():
            continue
        for f in sorted(d.glob('*.xml')):
            try:
                nodes.append(Node(f, label))
            except (ET.ParseError, RuntimeError) as e:
                print("  PARSE-ERROR %s: %s" % (f, e))
    ordered = []
    for n in nodes:                      # replicate AnimState.addNode
        idx = len(ordered)
        for i, ex in enumerate(ordered):
            if n.compare(ex) > 0:
                idx = i
                break
        ordered.insert(idx, n)
    return ordered


def select(ordered, v):
    best, out = None, []
    for n in ordered:
        if best is not None and best.compare(n) > 0:
            break
        if n.check(v) is not True:
            continue
        best = n
        out.append(n)
    return out


def main():
    if not VAN.is_dir():
        print("SKIP: vanilla AnimSets not found at %s" % VAN)
        return 0

    tp = third_party()
    sources = [('vanilla', VAN), ('RadArchery', RAD)] + tp
    print("third-party anim mods detected: %s" % (", ".join(m for m, _ in tp) or "none"))

    # ---- scenario checks are the ONLY pass/fail signal -------------------
    # A third-party node merely out-RANKING one of ours is not a bug: LS's
    # _Prone nodes outrank every bow node and SHOULD win, because they only
    # fire while ltsproneposition is true. What matters is who actually wins
    # for a concrete set of variables, which is what these assert.
    BOW = {"Weapon": "firearm", "RadArcheryRangedType": "bow",
           "isTurning90": False, "isTurningAround": False, "ltsproneposition": False,
           "bDoShove": False, "AimFloorAnim": False, "RangedWeaponEmpty": False,
           "isRunning": False, "ismoving": False}
    scen = [
        ("aim", "crouch + aim + bow", dict(BOW, aim=True, sneaking=True)),
        ("aim", "stand  + aim + bow", dict(BOW, aim=True, sneaking=False)),
        ("idle", "crouch + idle + bow", dict(BOW, aim=False, sneaking=True,
                                             nearWallCrouching=False)),
        ("idle", "stand  + idle + bow", dict(BOW, aim=False, sneaking=False)),
        ("ranged/firearm", "crouch + FIRE + bow",
         dict(BOW, aim=True, sneaking=True, FireMode="Single")),
        ("ranged/firearm", "stand  + FIRE + bow",
         dict(BOW, aim=True, sneaking=False, FireMode="Single")),
        ("movement", "walk + bow", dict(BOW, aim=False, sneaking=False, ismoving=True)),
        ("run", "run  + bow", dict(BOW, aim=False, sneaking=False,
                                   ismoving=True, isRunning=True)),
        # The two MASKING layers. These are not locomotion: a node here owns a
        # handful of bones and composites them over whatever the base layer plays,
        # which is why a mod can wreck the grip while every animation still looks
        # like it is playing correctly.
        #
        # RadArchery holds the off-hand with a display arrow (Bip01_Prop2), so the
        # character reads as "an item in each hand" to any mod that checks
        # primary ~= secondary. Fancy Handwork then sets RightHandMask/LeftHandMask
        # and its masking nodes claim Bip01_Prop1 and Bip01_Prop2 at full weight --
        # the bones the BOW and the ARROW hang from -- reposing both from generic
        # handgun/item clips and discarding the alignment baked into Bob_Rad*_Bow.
        #
        # The mask values below are the exact strings aFancyHandwork.lua writes
        # (:271 and :299). With no such mod installed only our node exists in these
        # states and it still wins, so these scenarios are meaningful either way.
        ("maskingleft", "nocked arrow off-hand",
         dict(BOW, aim=False, sneaking=False, RadArcheryNocked="true",
              LeftHandMask="holdingitemleft")),
        ("maskingright", "bow in primary hand",
         dict(BOW, aim=False, sneaking=False, RadArcheryNocked="true",
              RightHandMask="holdinggunright")),
    ]
    print("\n=== scenario checks (winner must be RadArchery when a bow is held) ===")
    fails = []
    for st, lbl, v in scen:
        r = select(load_state(st, sources), v)
        w = r[0] if r else None
        got = w.origin if w else 'NONE'
        ok = got == 'RadArchery'
        if not ok:
            fails.append("%s: %s -> '%s' from %s (%s), not RadArchery"
                         % (st, lbl, w.name if w else '-', got,
                            (w.anim or '-') if w else '-'))
        print("  %-8s %-22s -> %-22s %-32s [%s]"
              % ("PASS" if ok else "**FAIL**", lbl,
                 w.name if w else '-', (w.anim or '-') if w else '-', got))

    # ---- guards: where our masking shadows must NOT win ------------------
    # The two maskingleft/maskingright nodes release Bip01_Prop1/Bip01_Prop2 back
    # to the base layer, which is right only while OUR display arrow holds the
    # off-hand. A bow in the primary hand with somebody else's item in the off
    # hand (Fancy Handwork's Ctrl+hotbar off-hand equip) is that other mod's pose
    # to make, and RadArcheryNockedArrow.lua's claimable test leaves the slot
    # alone in that case. RadArcheryNocked is what separates the two, so assert
    # the shadows stay out of it. With no masking mod installed nothing wins at
    # all, which passes for the same reason.
    guards = [
        ("maskingleft", "bow + FOREIGN off-hand item",
         dict(BOW, aim=False, sneaking=False, RadArcheryNocked="false",
              LeftHandMask="holdingitemleft")),
        ("maskingright", "bow + FOREIGN off-hand item",
         dict(BOW, aim=False, sneaking=False, RadArcheryNocked="false",
              RightHandMask="holdinggunright")),
    ]
    print("\n=== guard checks (winner must NOT be RadArchery) ===")
    for st, lbl, v in guards:
        r = select(load_state(st, sources), v)
        w = r[0] if r else None
        got = w.origin if w else 'NONE'
        ok = got != 'RadArchery'
        if not ok:
            guards_msg = ("%s: %s -> RadArchery's '%s' fired while we do not own the "
                          "off-hand" % (st, lbl, w.name))
            fails.append(guards_msg)
        print("  %-8s %-22s -> %-22s %-32s [%s]"
              % ("PASS" if ok else "**FAIL**", lbl,
                 w.name if w else '-', (w.anim or '-') if w else '-', got))

    # ---- informational: who could ever outrank us, ignoring prone -------
    print("\n=== FYI: highest third-party contender per RadArchery node ===")
    print("    (informational only. A contender wins solely when its own conditions")
    print("     pass; prone nodes are excluded because prone is mutually exclusive")
    print("     with every state a bow node covers.)")
    states = sorted({p.parent.relative_to(RAD).as_posix() for p in RAD.rglob('*.xml')})
    shown = 0
    for st in states:
        if st == 'actions':
            continue          # picked by WeaponReloadType, never by this contest
        ordered = load_state(st, sources)
        for o in [n for n in ordered if n.origin == 'RadArchery']:
            above = [n for n in ordered
                     if n.origin not in ('vanilla', 'RadArchery')
                     and n.compare(o) > 0
                     and 'prone' not in n.name.lower()
                     and not any(c[0] == 'ltsproneposition' for c in n.conds)]
            if above:
                a = above[0]
                shown += 1
                print("    %-16s %-22s <  %-26s [%s] cp=%d conds=%d"
                      % (st, o.name, a.name, a.origin, a.cp, len(a.conds)))
    if not shown:
        print("    (none)")

    print("\n=== SUMMARY: %d scenario failure(s) ===" % len(fails))
    for f in fails:
        print("  ! " + f)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
