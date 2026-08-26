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
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from collections import defaultdict

MOD = Path(__file__).resolve().parent.parent
RAD = MOD / '42/media/AnimSets/player'
VAN = Path(r'D:/SteamLibrary/steamapps/common/ProjectZomboid/media/AnimSets/player')
WORKSHOP = Path(r'D:/SteamLibrary/steamapps/workshop/content/108600')

# The prone sentinel this file's scenarios write into the `Weapon` variable.
# RadArcheryProne.lua owns the real value (RadArchery.ProneWeaponValue); this is
# a Python tool and cannot read a Lua constant, so it is duplicated here and
# check_sentinel_matches_lua() below asserts the two still agree. If they drift,
# every prone scenario silently tests a value nothing writes and passes
# vacuously -- the worst outcome available, because it reports success.
PRONE_FILE = MOD / '42' / 'media' / 'lua' / 'shared' / 'RadArcheryProne.lua'
PRONE_WEAPON = "radarcheryprone"

# A prone archer must not be posed as a rifleman. "Rifle pose" is matched on the
# node name AND the clip name, case-insensitively, because on the installed mod
# set neither alone is sufficient -- both halves were established by probing the
# real node set, not by guessing at names:
#   * FemaleIdle's IdleRifleKate carries no separator before "Rifle", so a
#     '_rifle' pattern misses it; its clip Bob_IdleRifle gives it away.
#   * LethalStealth's LTS_strafeRifle_NoAim_Prone plays Bob_LTSCrawl -- the SAME
#     clip as the clean LTS_strafeDefault_Prone. Its rifle-ness lives in the node,
#     not the clip, so clip matching alone misses it.
# Every observed clean winner is clear of the word (LTS_Idle_prone/
# Bob_PronePosition, IdleKate/Kate_Idle, LTS_strafeDefault_Prone/Bob_LTSCrawl,
# strafeDefaultKate/Bob_IdleAim1Hand, aim_default/Bob_IdleAim1Hand); every
# observed rifle winner carries it.
#
# RadArchery's OWN bow nodes are named after the vanilla rifle nodes they shadow
# (IdleRifle, walkrifle, runRifle...), so they match too. That is correct, not a
# false positive: every bow node gates on `Weapon == firearm`, so the sentinel
# makes all 19 unreachable, and one of them winning while prone means the
# sentinel is not being applied. prone_matrix() flags that case separately so the
# message says so rather than blaming the node's name.
RIFLE_POSE = re.compile(r'rifle', re.I)


def check_sentinel_matches_lua(defects):
    """This tool hardcodes the sentinel; RadArcheryProne.lua owns it. They must agree.

    If they drift, every prone scenario below silently tests a value the mod never writes and
    passes vacuously -- the worst outcome available, because it reports success.
    """
    print("\n=== sentinel check (PRONE_WEAPON here must match RadArcheryProne.lua) ===")
    text = PRONE_FILE.read_text(encoding='utf-8')
    found = re.search(r'RadArchery\.ProneWeaponValue\s*=\s*"([^"]*)"', text)
    if found is None:
        msg = ("RadArcheryProne.lua does not define RadArchery.ProneWeaponValue, so the prone "
               "scenarios in this file are testing a value nothing writes.")
        print("  **FAIL** " + msg)
        defects.append(msg)
    elif found.group(1) != PRONE_WEAPON:
        msg = ("PRONE_WEAPON in this file is {!r} but RadArcheryProne.lua writes {!r}. Every "
               "prone scenario below would pass vacuously."
               .format(PRONE_WEAPON, found.group(1)))
        print("  **FAIL** " + msg)
        defects.append(msg)
    else:
        print("  PASS     PRONE_WEAPON == %r matches RadArcheryProne.lua" % PRONE_WEAPON)

SCALARS = ('m_Name', 'm_AnimName', 'm_ConditionPriority', 'm_Priority', 'm_IsAbstract')

# ---- the priority band -------------------------------------------------------
# Every RadArchery node sits at exactly this value. Nothing else installed comes
# close: LethalStealth tops out at 100, GaelGunStore at 36, vanilla at 10.
#
# The point is not the number, it is what the number REMOVES. Selection ranks by
# conditionPriority first and condition count second; while the bow nodes shared
# a priority with everyone else, every contest was decided by the second key, so
# a third-party mod adding one condition to its own node could silently take a
# bow animation. That happened twice (Lethal Stealth's crouch-aim node, then
# FemaleIdle's fourteen locomotion nodes). Above the band, condition count no
# longer participates.
RAD_CP = 500


def _dicts(elements):
    """Flatten to dicts, tagging each with its per-tag running index.

    The index is PZXmlUtil.TagTable.getTagIndex (:420-428): a counter kept per
    TAG NAME, incremented for every element of that tag whether or not it carries
    an x_name. It is what an unnamed element is matched on -- see _merge.
    """
    out, counts = [], {}
    for e in elements:
        i = counts.get(e.tag, 0)
        counts[e.tag] = i + 1
        out.append(dict(tag=e.tag, x=e.get('x_name'), i=i,
                        sub={s.tag: s.text for s in e}))
    return out


def _merge(child, parent):
    """Merge an element list the way x_extends does, per PZXmlUtil.TagTable.resolveWith
    (:430-439) and TagTable.getEntry (:372-381).

    Start from the parent's list, then for each child element:
      * if it carries an x_name -> override the parent element with the SAME
        x_name, field by field;
      * if it does NOT -> override the parent element of the same tag at the same
        per-tag INDEX. Matching is POSITIONAL, not by append:
            StringUtils.isNullOrWhitespace(childElement.name)
                ? find(values, value -> value.index == childElement.index)
                : namedTags.get(childElement.name)
        (NamedTagEntry.getUniqueKey at :344-346 keys an unnamed entry as
        "node_" + index, which is what makes this positional.)
      * only if neither lookup hits is the element appended.

    Getting the unnamed case wrong DOUBLE-COUNTS conditions, and condition count
    is the tiebreak that decides node selection. FemaleIdle's walkrifleKate.xml
    restates its parent defaultWalkKate.xml's unnamed isFemale condition at the
    same index: the engine overwrites and sees 4 conditions, while an
    append-always merge scores 5. This audit reported the inflated number until
    2026-08-17, which mis-stated a genuine TIE on the aim nodes as a clean loss.
    """
    out = [dict(p, sub=dict(p['sub'])) for p in parent]
    for e in child:
        if e['x']:
            hit = next((o for o in out if o['tag'] == e['tag'] and o['x'] == e['x']), None)
        else:
            hit = next((o for o in out if o['tag'] == e['tag'] and o['i'] == e['i']), None)
        if hit:
            hit['sub'].update(e['sub'])
        else:
            out.append(dict(e, sub=dict(e['sub'])))
    return out


def _elements(path, depth=0):
    """Fully resolved (tag, x_name, subfields) list plus resolved scalars."""
    if depth > 8:
        raise RuntimeError('x_extends cycle at %s' % path)
    root = ET.parse(path).getroot()
    own = _dicts(list(root))
    scal = {t: root.findtext(t) for t in SCALARS}
    ext = root.get('x_extends')
    if ext:
        p = path.parent / ext
        if p.is_file():
            pel, pscal = _elements(p, depth + 1)
            own = _merge(own, pel)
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
        # Variable names are matched CASE-INSENSITIVELY: the engine interns every
        # handle through AnimationVariableHandlePool, which lowercases the key
        # (AnimationVariableHandlePool.java:41, "String keyLc = key.toLowerCase()"),
        # and AnimationVariableHandle.equals compares with equalsIgnoreCase (:18).
        # A case-sensitive lookup here silently reads a missing variable as false,
        # which quietly passes every "== false" condition and can hand the contest
        # to the wrong node: our strafe nodes gate on "Aim", vanilla sets "aim".
        lut = {str(k).lower(): val for k, val in v.items()}
        for (nm, ty, val) in self.conds:
            if nm is None or ty == 'OR':
                return None
            actual = lut.get(str(nm).lower())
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


def _add_node(ordered, n):
    """Replicate AnimState.addNode: insert n at the first index it outranks.

    AnimState.nodes is kept sorted DESCENDING by compareSelectionConditions, and
    a node that ties an existing one lands AFTER it -- which is why a tie is
    decided by mod load order and why this audit treats a tie as a failure.
    """
    idx = len(ordered)
    for i, ex in enumerate(ordered):
        if n.compare(ex) > 0:
            idx = i
            break
    ordered.insert(idx, n)
    return ordered


def synthetic(name, cp, variables, origin='SYNTHETIC'):
    """An adversary node built from a variable dict instead of from a file.

    Its conditions are EXACTLY the scenario's variables, so it always passes and
    carries the largest condition count any node in that contest could possibly
    have. That is the whole idea: it stands in for a mod nobody here has
    installed. If a RadArchery node still wins against it, the win comes from the
    priority band alone and not from out-counting whichever mods happen to be in
    this machine's workshop folder -- which is the only thing the rest of this
    audit can otherwise show.
    """
    n = Node.__new__(Node)          # bypass __init__; there is no file to parse
    n.path = Path('<synthetic>/%s.xml' % name)
    n.origin = origin
    n.name = name
    n.anim = 'Bob_%s' % name
    n.cp = cp
    n.abstract = False
    n.conds = []
    for key, val in variables.items():
        if isinstance(val, bool):
            n.conds.append((key, 'BOOL', 'true' if val else 'false'))
        else:
            n.conds.append((key, 'STRING', str(val)))
    return n


def band_check():
    """Every RadArchery node must carry EXACTLY RAD_CP.

    'At least RAD_CP' would not do. Nodes at different heights inside the mod
    reintroduce an ordering that depends on the numbers rather than on the
    conditions, which is the failure mode this whole change exists to delete.
    """
    paths = sorted(RAD.rglob('*.xml'))
    bad = []
    for p in paths:
        n = Node(p, 'RadArchery')
        if n.cp != RAD_CP:
            bad.append((p.relative_to(RAD).as_posix(), n.cp))
    print("\n=== priority band (every node must be cp=%d) ===" % RAD_CP)
    if bad:
        for rel, cp in bad:
            print("  **FAIL** %-46s cp=%d" % (rel, cp))
    else:
        print("  PASS     all %d nodes at cp=%d" % (len(paths), RAD_CP))
    return ["priority band: %s is cp=%d, want %d" % (r, c, RAD_CP) for r, c in bad]


def ceiling_check(sources, scen):
    """An adversary INSIDE the band must BEAT us.

    This is a documentation test, not a safety property. It records that the band
    has a top and that nothing in the engine stops a mod from escalating past it,
    and -- the practical half -- it proves this suite can still SEE a loss. A
    check that can only ever print PASS is not a check.
    """
    st, lbl, v = scen[0]
    vv = dict(v, isFemale=False)
    ordered = _add_node(list(load_state(st, sources)),
                        synthetic('CEILING', RAD_CP, vv))
    w = select(ordered, vv)
    got = w[0].origin if w else 'NONE'
    ok = (got == 'SYNTHETIC')
    print("\n=== ceiling: an adversary at cp=%d must WIN ===" % RAD_CP)
    print("  %-8s %-22s -> %s" % ("PASS" if ok else "**FAIL**", lbl, got))
    return [] if ok else ["ceiling: adversary at cp=%d lost to %s" % (RAD_CP, got)]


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
        _add_node(ordered, n)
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


# ---- the prone bow pose ------------------------------------------------------
# Variables shared by every prone row. `ltsproneposition` is Lethal Stealth's own
# anim variable and is what puts the character on the floor at all.
PRONE_BASE = {
    "RadArcheryRangedType": "bow",
    "isTurning90": False, "isTurningAround": False,
    "ltsproneposition": True,
    "bDoShove": False, "AimFloorAnim": False, "RangedWeaponEmpty": False,
    "isRunning": False, "ismoving": False, "isCrawling": False,
    "intrees": False, "sneaking": False,
}

# (state, aim). idle and strafe are the states a prone archer can actually stand
# in. aim and aim-strafe are unreachable by construction -- the feature calls
# setIgnoreAimingInput while prone, so `aim` never goes true -- but they are
# asserted anyway, because they are where the original bug was ugliest
# (LTS_aim_acostado_rifle on Bob_AimProneRifle). Keeping them means the Lua guard
# regressing costs us the shot but not also the pose.
#
# `ranged/firearm` is deliberately absent. Firing is blocked outright
# (setBannedAttacking), and no set of variables reaches a node in that state
# without guessing -- shipping it would add a row that is NONE on both sides of
# the differential and so could never fail.
PRONE_STATES = (("idle", False), ("movement", False), ("run", False), ("sprint", False),
                ("strafe", False), ("turning", False), ("turningIdle180", False),
                ("turningMovement180", False), ("aim", True), ("aim-strafe", True))


# States where this mod now ships its OWN full-body prone pose, and therefore
# where the "no RadArchery node may win while prone" rule is inverted: the node
# MUST win, and it must be playing this clip. Added 2026-08-25 with
# AnimSets/player/idle/prone_bow.xml and anims_X/Bob/Bob_RadIdleProne_Bow.glb.
#
# Every other prone state stays a differential assertion, because the mod still
# ships no pose for it and the correct outcome there is still that nothing of
# ours wins. Naming the clip rather than just the origin is deliberate: a node of
# ours winning the idle state while playing a STANDING bow clip would be the
# original bug wearing this feature's clothes, and origin alone would pass it.
PRONE_OWN_POSE = {
    'idle':               'Bob_RadIdleProne_Bow',
    # Crawling. LS points movement, run AND sprint at one clip and varies only
    # m_SpeedScale, and this mod does the same, so one clip must win three states.
    'movement':           'Bob_RadCrawl_Move_Bow',
    'run':                'Bob_RadCrawl_Move_Bow',
    'sprint':             'Bob_RadCrawl_Move_Bow',
    # Strafing deliberately reuses the crawl. LS has a second clip here
    # (Bob_LTSCrawl); this mod does not, and that is a decision, not a gap.
    'strafe':             'Bob_RadCrawl_Move_Bow',
    # Every LS prone turn node plays a STATIC pose while the engine rotates the
    # character, so ours do too. Turning was the visible bug: selection left our
    # idle node and landed on a turn node holding LS's empty-handed pose.
    'turning':            'Bob_RadProne_Bow',
    'turningIdle180':     'Bob_RadProne_Bow',
    'turningMovement180': 'Bob_RadProne_Bow',
}

# A clip re-exported on its own for tuning, under a name that cannot collide with
# the shipped one. Nodes may point at one while an animation is being iterated, so
# the comparison below strips the marker rather than failing -- graph-audit.py owns
# the "do not SHIP a scratch clip" rule, and it is the one that knows about --ship.
TEST_CLIP_PREFIX = 'aBob_'


def _shipping_name(clip):
    return clip[1:] if clip and clip.startswith(TEST_CLIP_PREFIX) else clip


def _rifle_pose(n):
    return RIFLE_POSE.search(n.name) or RIFLE_POSE.search(n.anim or '')


def _desc(r):
    if not r:
        return 'NONE'
    return '%s / %s' % (r[0].name, r[0].anim or '-')


def prone_matrix(sources):
    """The prone bow pose -- the defect no other check in this file can see.

    Every other check here asks "did a RadArchery node win?". That question
    cannot express this bug, because the correct prone outcome is that NO
    RadArchery node wins: the fix works by writing a sentinel into the vanilla
    `Weapon` variable so that all 19 bow nodes -- which gate on
    `Weapon == firearm` -- fall out along with every third-party rifle node, and
    the character lands on whatever un-gated weaponless pose the prone mod ships.

    So this asserts a DIFFERENTIAL instead of a winner. For each state it selects
    twice from the identical variables, changing only `Weapon`:

        pre-fix   Weapon = "firearm"        (what shipped, and what the bug is)
        post-fix  Weapon = PRONE_WEAPON     (what the feature writes)

    and requires that the post-fix winner is not a rifle pose. Naming the
    expected winner outright would be wrong: which node wins depends on which
    OTHER anim mods are installed. On this box FemeleIdle's IdleKate (5
    conditions, cp 0) outranks LethalStealth's LTS_Idle_prone (3 conditions,
    cp 0), so a female lands on Kate's standing idle where a male lands on LS's
    prone one. That is a pre-existing FemaleIdle/LethalStealth conflict which
    reproduces with no RadArchery variable in play at all, and is not this
    feature's to fix -- but both outcomes are weaponless, which is all the
    feature promises.

    AMENDED 2026-08-25. That is still true of every state EXCEPT the ones in
    PRONE_OWN_POSE. This mod now ships a full-body prone idle pose of its own
    (idle/prone_bow.xml), so for `idle` the assertion inverts: our node must win,
    and must be playing Bob_RadIdleProne_Bow. The sentinel did not go away -- it
    is what SELECTS that node now, as well as what drops the archer out of every
    third-party rifle pose, so the differential still holds for the rest.

    The pre-fix column is not decoration: it is the vacuity proof. If no row
    reaches a rifle pose pre-fix, this whole block is testing nothing on the
    installed mod set and it FAILS rather than reporting a screen of passes.
    """
    fails = []
    print("\n=== prone bow pose: the sentinel vs. the pre-fix `Weapon == firearm` ===")
    print("    (a DIFFERENTIAL, except for the states in PRONE_OWN_POSE, where")
    print("     this mod ships a pose and must win. See prone_matrix.__doc__.)")
    saw_bug = []
    for state, aim in PRONE_STATES:
        ordered = load_state(state, sources)
        for gender, female in (("male", False), ("female", True)):
            base = dict(PRONE_BASE, isFemale=female, aim=aim)
            pre = select(ordered, dict(base, Weapon="firearm"))
            post = select(ordered, dict(base, Weapon=PRONE_WEAPON))

            note, ok = '', True
            if pre and _rifle_pose(pre[0]):
                saw_bug.append("%s/%s" % (state, gender))

            own = PRONE_OWN_POSE.get(state)
            if own:
                # This mod ships a pose for this state: it must WIN, outright and
                # with its own clip. See PRONE_OWN_POSE.
                if not post:
                    ok, note = False, '  NOTHING matches -- our prone pose is unreachable'
                elif post[0].origin != 'RadArchery':
                    ok, note = False, '  a THIRD-PARTY node won where our prone pose should'
                elif _shipping_name(post[0].anim) != own:
                    ok, note = False, ('  wrong clip: expected %s (a standing bow clip here '
                                       'is the original bug in disguise)' % own)
                elif len(post) > 1:
                    ok, note = False, ('  TIE with %s -- decided by mod load order'
                                       % ','.join(sorted(n.name for n in post[1:])))
                else:
                    note = '  OUR prone pose (required to win)'
            elif post and _rifle_pose(post[0]):
                ok = False
                if post[0].origin == 'RadArchery':
                    note = '  RadArchery node won while prone -- sentinel not applied'
                else:
                    note = '  RIFLE POSE'
            elif post and post[0].origin == 'RadArchery':
                ok = False
                note = '  RadArchery node won while prone -- sentinel not applied'
            elif len(post) > 1:
                # A tie is engine-list-order dependent, so it matters -- but only
                # if WE introduced it. Control: an unarmed prone character of the
                # same gender, carrying none of this mod's variables. If the
                # control ties the same way, the tie is pre-existing between two
                # third-party mods and is out of scope; if it does not, the
                # sentinel created it and that is ours.
                ctl = select(ordered, dict(base, Weapon="unarmed",
                                           RadArcheryRangedType="none"))
                if {n.name for n in ctl} == {n.name for n in post}:
                    note = '  tie with %s (pre-existing: unarmed ties identically)' %                            ','.join(sorted(n.name for n in post[1:]))
                else:
                    ok = False
                    note = '  TIE introduced by the sentinel: %s' %                            ','.join(sorted(n.name for n in post[1:]))
            elif not post:
                note = '  no node matches (state unreachable while prone)'

            if not ok:
                fails.append("prone %s (%s): sentinel -> %s%s"
                             % (state, gender, _desc(post), note))
            print("  %-8s %-11s %-7s %-34s => %-34s%s"
                  % ("PASS" if ok else "**FAIL**", state, gender,
                     _desc(pre), _desc(post), note))

    print("  ---- vacuity proof: rows that reached a rifle pose pre-fix: %d ----"
          % len(saw_bug))
    if not saw_bug:
        msg = ("no prone row reached a rifle pose with Weapon=firearm, so this block "
               "proves nothing on the installed mod set (is a prone mod installed?)")
        print("  **FAIL** " + msg)
        fails.append(msg)
    else:
        print("           " + ", ".join(saw_bug))
    return fails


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
           "isRunning": False, "ismoving": False, "isCrawling": False, "intrees": False}
    scen = [
        ("aim", "crouch + aim + bow", dict(BOW, aim=True, sneaking=True)),
        ("aim", "stand  + aim + bow", dict(BOW, aim=True, sneaking=False)),
        ("aim-strafe", "aim-strafe + bow", dict(BOW, aim=True, sneaking=False, ismoving=True)),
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
        # sprint, strafe and the four sneak locomotion states were missing until
        # 2026-08-17. Every one of them was losing to FemaleIdle on a female
        # character while this audit reported a clean pass.
        ("sprint", "sprint + bow", dict(BOW, aim=False, sneaking=False,
                                        ismoving=True, isRunning=True, isSprinting=True)),
        ("strafe", "strafe aiming + bow", dict(BOW, aim=True, sneaking=False, ismoving=True)),
        ("strafe", "strafe no-aim + bow", dict(BOW, aim=False, sneaking=False, ismoving=True)),
        ("movement", "sneak walk + bow", dict(BOW, aim=False, sneaking=True, ismoving=True)),
        ("run", "sneak run  + bow", dict(BOW, aim=False, sneaking=True,
                                         ismoving=True, isRunning=True)),
        # nearWallCrouching == true is what picks the "Low" crouch variants.
        ("idle", "low idle + bow", dict(BOW, aim=False, sneaking=True,
                                        nearWallCrouching=True)),
        ("movement", "low walk + bow", dict(BOW, aim=False, sneaking=True,
                                            nearWallCrouching=True, ismoving=True)),
        ("run", "low run   + bow", dict(BOW, aim=False, sneaking=True,
                                        nearWallCrouching=True, ismoving=True,
                                        isRunning=True)),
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
        # PRONE + bow, and this row is why the state is audited twice.
        #
        # Going prone with Lethal Stealth installed breaks BOTH gates of the shadow
        # above at once, from two independent directions:
        #   1. the prone sentinel writes Weapon = radarcheryprone, so its
        #      Weapon == firearm condition fails; and
        #   2. LS empties the off-hand and RadArchery.offHandPlan deliberately does
        #      not take it back while prone, so no display arrow holds the slot and
        #      RadArcheryNocked reads false.
        # Meanwhile Fancy Handwork sees primary ~= secondary (bow vs nil) and still
        # writes RightHandMask = holdinggunright (aFancyHandwork.lua:271), so ITS
        # node is selected and claims Bip01_Prop1 at weight 1.0 from Bob_FH_Hgun -- a
        # PISTOL clip. The bow is then gripped like a handgun for the whole time the
        # archer is lying down. Reported 2026-08-25 as "the bow sits a little off".
        #
        # animation-masking.md states the intent plainly: the masking shadows take no
        # ltsproneposition carve-out because winning even while prone "never overrides
        # posture, only the grip". The sentinel silently voided that intent.
        ("maskingright", "PRONE + bow",
         dict(BOW, Weapon=PRONE_WEAPON, aim=False, sneaking=False,
              RadArcheryNocked="false", ltsproneposition=True,
              RightHandMask="holdinggunright")),
        # The same row with the arrow STILL NOCKED. This state was unmodelled until
        # 2026-08-25 and being unmodelled is what let the bug ship: the design assumed
        # Lethal Stealth strips the off-hand on the way down, so prone always implied
        # RadArcheryNocked == false. It does strip it -- but the mod re-claims the slot
        # on the very next tick whenever the bow is still nocked, so both values are
        # reachable while prone.
        #
        # pronehandmask_bow.xml deliberately carries NO RadArcheryNocked gate, which is
        # what makes it cover both. That omission is load-bearing and nothing else
        # asserted it; this row does. See animation-masking.md.
        ("maskingright", "PRONE + bow, arrow still NOCKED",
         dict(BOW, Weapon=PRONE_WEAPON, aim=False, sneaking=False,
              RadArcheryNocked="true", ltsproneposition=True,
              RightHandMask="holdinggunright")),
        # ---- crawling ----------------------------------------------------
        # These are must-WIN scenarios, not guards, and the distinction is the
        # whole finding. No node in vanilla or in any installed mod is gated
        # isCrawling == true. FemaleIdle uses the variable to exclude ITSELF --
        # every one of its nodes carries isCrawling == false so it steps aside
        # while crawling -- and vanilla draws no distinction at all: it ships no
        # crawl-specific node in these four states and no crawling state folder
        # exists. So there is nobody to hand crawling to, and a crawling bow
        # player must keep the bow pose rather than drop to vanilla's RIFLE node.
        # These four also pin the rejected carve-out: adding isCrawling == false
        # to the bow nodes turns all four red.
        ("idle", "crawl idle + bow", dict(BOW, aim=False, sneaking=False,
                                          isCrawling=True)),
        ("movement", "crawl walk + bow", dict(BOW, aim=False, sneaking=False,
                                              ismoving=True, isCrawling=True)),
        ("run", "crawl run  + bow", dict(BOW, aim=False, sneaking=False,
                                         ismoving=True, isRunning=True,
                                         isCrawling=True)),
        ("sprint", "crawl sprint + bow", dict(BOW, aim=False, sneaking=False,
                                              ismoving=True, isRunning=True,
                                              isSprinting=True, isCrawling=True)),
        # ---- the actions state -------------------------------------------
        # Skipped entirely until now, on the reasoning that its nodes are "picked
        # by WeaponReloadType, never by this contest". That reasoning is wrong on
        # its own terms -- selection runs here like anywhere else and
        # WeaponReloadType is just another condition -- so the state gets covered.
        #
        # It turns out nothing installed can actually take a bow nock: every
        # LethalStealth prone reload node inherits a WeaponReloadType of "handgun"
        # or "doublebarrelshotgun" through x_extends, so none of them passes for
        # "bownock". Worth recording HOW that was nearly missed, because the trap
        # is live: reading those files' literal <m_Conditions> elements shows only
        # ltsproneposition, which makes them look like they gate on prone alone and
        # would swallow any prone Reload. The inherited conditions are invisible
        # until x_extends is resolved -- the same undercount .claude/rules/
        # animation-nodes.md documents for LTS_SneakingFirearmSingle (1 literal
        # condition, 7 effective). Count effective conditions, never literal ones.
        ("actions", "nock + bow", dict(BOW, PerformingAction="Reload",
                                       WeaponReloadType="bownock",
                                       isLoading=True, isUnloading=False)),
        ("actions", "un-nock + bow", dict(BOW, PerformingAction="Reload",
                                          WeaponReloadType="bownock",
                                          isLoading=False, isUnloading=True)),
        # Not a regression test -- there is no bug here. It asserts the nock stays
        # ours while prone, which is what the deliberate absence of a prone gate on
        # LoadBow/UnloadBow is supposed to buy.
        ("actions", "PRONE nock + bow", dict(BOW, PerformingAction="Reload",
                                             WeaponReloadType="bownock",
                                             isLoading=True, isUnloading=False,
                                             ltsproneposition=True)),
    ]
    # Every scenario runs for BOTH genders. "isFemale" is a variable invented by
    # FemaleIdle ([b42]Female Idle Stance Fix, workshop 3782704301); it is absent
    # -- and so reads false -- when that mod is not installed, which is why the
    # male column alone was green for months while every female locomotion node
    # lost. Note the variable does NOT mean "the character is female": FemaleIdle
    # also sets it for men when its enableMaleIdle option is on
    # (FemaleIdleShared.shouldApplyIdle), so this column is really "that mod is
    # actively posing this character".
    fails = []
    fails += band_check()
    check_sentinel_matches_lua(fails)

    def run(title, cases, want_rad, adversary=False):
        print("\n=== %s ===" % title)
        for st, lbl, v in cases:
            for gender, female in (("male", False), ("female", True)):
                vv = dict(v, isFemale=female)
                ordered = load_state(st, sources)
                if adversary:
                    # A mod nobody here has installed, ranked just below the band
                    # and carrying every variable in play as a condition. Losing
                    # to it would mean our win depends on condition count.
                    ordered = _add_node(list(ordered),
                                        synthetic('ADVERSARY', RAD_CP - 1, vv))
                r = select(ordered, vv)
                w = r[0] if r else None
                got = w.origin if w else 'NONE'
                # select() collects every node that passed at the winner's rank,
                # so more than one origin in r means an exact rank TIE. Ties are
                # broken by insertion order, i.e. by the player's mod load order
                # -- a coin flip, not a win. Fail them either way.
                tied = sorted({n.origin for n in r} - {got})
                ok = (got == 'RadArchery') if want_rad else (got != 'RadArchery')
                note = ''
                if tied:
                    ok = False
                    note = '  TIE with ' + ','.join(tied)
                if not ok:
                    fails.append("%s: %s (%s) -> '%s' from %s%s"
                                 % (st, lbl, gender, w.name if w else '-', got, note))
                print("  %-8s %-22s %-7s -> %-22s %-30s [%s]%s"
                      % ("PASS" if ok else "**FAIL**", lbl, gender,
                         w.name if w else '-', (w.anim or '-') if w else '-', got, note))

    run("scenario checks (winner must be RadArchery when a bow is held)", scen, True)
    run("scenario checks WITH a synthetic adversary at cp %d "
        "(this is the check that covers mods nobody here has installed)"
        % (RAD_CP - 1), scen, True, adversary=True)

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
        # PRONE with somebody else's item in the off-hand. maskingright/
        # pronehandmask_bow.xml gates on the prone sentinel ALONE -- no
        # RadArcheryNocked, because that is false while prone by design -- so this
        # row is what proves the sentinel is a sufficient guard on its own.
        # RadArcheryNockedArrow.lua writes it only when `isBow(primary) and claimable
        # and RadArchery.isProne(player)`, and `claimable` is false for a foreign
        # off-hand item, so Weapon is never overwritten and stays whatever
        # WeaponType.getWeaponType computed -- "handgun", since inv1 ~= inv2
        # (WeaponType.java:105-109). Our node cannot match that, and the other mod
        # keeps the grip for the item it put there.
        ("maskingright", "PRONE + bow + FOREIGN off-hand item",
         dict(BOW, Weapon="handgun", aim=False, sneaking=False,
              RadArcheryNocked="false", ltsproneposition=True,
              RightHandMask="holdinggunright")),
        # The femaleIdle_* twins sit at m_ConditionPriority 150, which outranks
        # Lethal Stealth's prone nodes (100) and vanilla's in-trees nodes (0), so
        # each twin carries an explicit ltsproneposition == false gate and, where
        # its base lacks one, intrees == false. These assert those gates hold: a
        # bow player who is prone or pushing through trees must be posed by the
        # mod that owns that state, never by us. Note the female column is the
        # one that matters here -- with isFemale false the twins are inert anyway.
        ("movement", "PRONE + bow", dict(BOW, aim=False, sneaking=False,
                                         ismoving=True, ltsproneposition=True)),
        ("run", "PRONE + bow", dict(BOW, aim=False, sneaking=False, ismoving=True,
                                    isRunning=True, ltsproneposition=True)),
        ("aim", "PRONE + aim + bow", dict(BOW, aim=True, sneaking=False,
                                          ltsproneposition=True)),
        ("movement", "IN TREES + bow", dict(BOW, aim=False, sneaking=False,
                                            ismoving=True, intrees=True)),
        ("run", "IN TREES + bow", dict(BOW, aim=False, sneaking=False, ismoving=True,
                                       isRunning=True, intrees=True)),
    ]
    run("guard checks (winner must NOT be RadArchery)", guards, False)

    fails += prone_matrix(sources)

    fails += ceiling_check(sources, scen)

    # ---- informational: who could ever outrank us, ignoring prone -------
    print("\n=== FYI: highest third-party contender per RadArchery node ===")
    print("    (informational only. A contender wins solely when its own conditions")
    print("     pass; prone nodes are excluded because prone is mutually exclusive")
    print("     with every state a bow node covers.)")
    states = sorted({p.parent.relative_to(RAD).as_posix() for p in RAD.rglob('*.xml')})
    shown = 0
    for st in states:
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
