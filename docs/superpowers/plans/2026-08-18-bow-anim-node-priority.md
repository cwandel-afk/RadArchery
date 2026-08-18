# Bow Animation Node Priority Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put every RadArchery animation node in one `m_ConditionPriority` band so bow animations
are selected over any other mod's, installed or not, and prove it with an offline audit rather than
by playing.

**Architecture:** Animation node selection ranks by `m_ConditionPriority` first, then condition
count. Today the bow nodes win the second tiebreak by accident of how many conditions other mods
carry. Moving all 21 nodes to a single band above everyone removes condition count from the contest
entirely, which in turn makes the 14 `femaleIdle_*` twins dead and deletable. The gates that keep us
out of other mods' postures move onto the base nodes, where they become the only safety mechanism.

**Tech Stack:** Project Zomboid Build 42 animation graph XML (`AnimSets/player/**`), Python 3
offline audits (stdlib only — `xml.etree.ElementTree`, `pathlib`), git.

**Spec:** `docs/superpowers/specs/2026-08-18-bow-anim-node-priority-design.md`

## Global Constraints

- **The band is exactly `500`.** Every RadArchery node carries
  `<m_ConditionPriority>500</m_ConditionPriority>` — not "at least 500".
- **Never change `m_Priority`.** It is animation *track* blend priority and has no role in
  selection. Every bow node keeps its existing `<m_Priority>10</m_Priority>`.
- **Never change a node's `<m_Name>`.** Names resolve transition targets
  (`AnimNode.findTransitionTo`, `AnimNode.java:224`), not rank. The bow nodes deliberately shadow
  vanilla names.
- **Every `<m_Conditions>` element this mod adds MUST carry a unique `x_name` GUID.** An unnamed
  element is merged by per-tag index and *overwrites* the entry at that index rather than appending
  (`PZXmlUtil.java:372-381`).
- **No clip, blend space, `m_2DBlendTri`, or `m_Transitions` block may change.** This is a selection
  change only. `anim-audit.py` is the check.
- **Python audits are stdlib-only.** No new dependencies.
- **`isCrawling` gates are forbidden** on bow nodes — see the spec's rejected candidates. Adding one
  turns four scenarios red by design.
- Line endings: the repo is checked out CRLF on Windows; write files with whatever the existing file
  uses and never reformat a file wholesale.

---

### Task 1: Audit infrastructure — the band constant, the adversary, and the band check

Adds the machinery the later checks need, plus the first failing check. Nothing in
`42/media/AnimSets/` changes yet, so at the end of this task the band check **fails** — that is the
point, it is the failing test for Task 3.

**Files:**
- Modify: `tools/node-selection-audit.py` (constants block near `SCALARS`; `load_state` around
  `:213-231`; `main` around `:246`)

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces, all used by Tasks 2 and 3:
  - `RAD_CP: int` — the band value, `500`.
  - `_add_node(ordered: list[Node], n: Node) -> list[Node]` — inserts `n` into an already-sorted
    list, replicating `AnimState.addNode`. Mutates and returns `ordered`.
  - `synthetic(name: str, cp: int, variables: dict, origin: str = 'SYNTHETIC') -> Node` — builds a
    `Node` with no backing file whose conditions are exactly `variables`.
  - `band_check() -> list[str]` — returns a list of failure strings, empty when every node is at
    `RAD_CP`.

- [ ] **Step 1: Add the band constant**

In `tools/node-selection-audit.py`, immediately after the `SCALARS` tuple near the top:

```python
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
```

- [ ] **Step 2: Extract the insertion loop into `_add_node`**

Replace the body of `load_state` (currently `tools/node-selection-audit.py:213-231`) so the
`AnimState.addNode` replication lives in its own function. The new function goes immediately
*above* `load_state`:

```python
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
```

and `load_state`'s ordering loop becomes:

```python
    ordered = []
    for n in nodes:                      # replicate AnimState.addNode
        _add_node(ordered, n)
    return ordered
```

Leave the file-loading half of `load_state` exactly as it is.

- [ ] **Step 3: Add the synthetic adversary factory**

Immediately after `_add_node`:

```python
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
```

- [ ] **Step 4: Add the band check**

Immediately after `synthetic`:

```python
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
```

- [ ] **Step 5: Wire the band check into `main`**

In `main`, the `fails` list is created just before the nested `run` function. Change that line from

```python
    fails = []
```

to

```python
    fails = []
    fails += band_check()
```

- [ ] **Step 6: Run the audit and confirm the band check fails**

Run: `python tools/node-selection-audit.py`

Expected: a new `=== priority band ===` section listing **all 35 files** as `**FAIL**` — 16 at
`cp=0` and 19 at `cp=150`. Every pre-existing scenario and guard must still `PASS`, and the summary
line must read `35 scenario failure(s)`. If any pre-existing scenario changed state, the refactor in
Step 2 is wrong — revert and redo it.

- [ ] **Step 7: Commit**

```bash
git add tools/node-selection-audit.py
git commit -m "$(cat <<'EOF'
test(radarchery): assert every bow anim node sits in one priority band

Adds RAD_CP = 500, the synthetic-adversary factory and a per-node band check
to node-selection-audit.py. The check fails for all 35 nodes right now, which
is the failing test for the node changes that follow.

Also lifts AnimState.addNode's insertion loop out of load_state into
_add_node so a fabricated adversary can be inserted into a real contest.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 2: Audit scenarios — crawling, the actions state, the adversary run and the ceiling

Adds every remaining check. At the end of this task the audit fails loudly in several places; Task 3
turns it green.

**Files:**
- Modify: `tools/node-selection-audit.py` (the `BOW` dict and `scen` list in `main`, around
  `:259-315`; the `run` helper around `:325-350`; the FYI block around `:390`)

**Interfaces:**
- Consumes: `RAD_CP`, `_add_node`, `synthetic`, `select`, `load_state` from Task 1.
- Produces: `run(title, cases, want_rad, adversary=False)` — the existing helper with a new keyword
  argument; and `ceiling_check(sources, scen) -> list[str]`.

- [ ] **Step 1: Add `isCrawling` to the shared `BOW` variable dict**

In `main`, the `BOW` dict currently ends `"isCrawling": False, "intrees": False}`. It already
carries `isCrawling`; confirm it does and leave it. If it does not, add `"isCrawling": False,` to it
so every scenario states the variable explicitly rather than relying on a missing lookup reading as
false.

- [ ] **Step 2: Add the crawling and actions scenarios**

Append these to the end of the `scen` list in `main`, after the two masking entries:

```python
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
        # "bownock". Worth recording HOW that was nearly missed: reading those
        # files' LITERAL <m_Conditions> shows only ltsproneposition, which makes
        # them look like they gate on prone alone and would swallow any prone
        # Reload. The inherited conditions are invisible until x_extends is
        # resolved -- the same undercount .claude/rules/animation-nodes.md
        # documents for LTS_SneakingFirearmSingle (1 literal, 7 effective).
        # Count effective conditions, never literal ones.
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
```

- [ ] **Step 3: Teach `run` to inject the adversary**

Change the nested `run` function's signature and the line that builds `ordered`. The signature
becomes:

```python
    def run(title, cases, want_rad, adversary=False):
```

and inside the `for gender, female in (...)` loop, replace

```python
                r = select(load_state(st, sources), dict(v, isFemale=female))
```

with

```python
                vv = dict(v, isFemale=female)
                ordered = load_state(st, sources)
                if adversary:
                    # A mod nobody here has installed, ranked just below the band
                    # and carrying every variable in play as a condition. Losing
                    # to it would mean our win depends on condition count.
                    ordered = _add_node(list(ordered),
                                        synthetic('ADVERSARY', RAD_CP - 1, vv))
                r = select(ordered, vv)
```

Everything below that line in `run` is unchanged and keeps using `r`.

- [ ] **Step 4: Add the adversary pass and the ceiling check to `main`**

Directly after the existing `run("scenario checks (winner must be RadArchery when a bow is held)",
scen, True)` call, add:

```python
    run("scenario checks WITH a synthetic adversary at cp %d "
        "(this is the check that covers mods nobody here has installed)"
        % (RAD_CP - 1), scen, True, adversary=True)
```

Then define `ceiling_check` at module level, immediately after `band_check`:

```python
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
```

and call it in `main` immediately after the `run("guard checks ...")` call:

```python
    fails += ceiling_check(sources, scen)
```

- [ ] **Step 5: Stop excluding `actions` from the informational listing**

In the FYI block near the end of `main`, delete these two lines so the state that hid the
handgun-rack bug is no longer invisible:

```python
        if st == 'actions':
            continue          # picked by WeaponReloadType, never by this contest
```

- [ ] **Step 6: Run the audit and confirm the new checks fail**

Run: `python tools/node-selection-audit.py`

Expected, against the still-unchanged nodes:
- the band check still fails for all 35 files;
- **every** scenario in the new adversary pass fails, because an adversary at cp 499 outranks nodes
  sitting at 0 and 150;
- `actions: PRONE nock + bow` fails in the plain pass, winner `LethalStealth` — this is the latent
  bug, now visible;
- `actions: nock + bow` and `un-nock + bow` pass in the plain pass;
- the four crawl scenarios pass in the plain pass;
- the ceiling check passes;
- all seven pre-existing guards still pass.

Record the exact summary count printed; Task 3 must drive it to 0.

- [ ] **Step 7: Commit**

```bash
git add tools/node-selection-audit.py
git commit -m "$(cat <<'EOF'
test(radarchery): cover crawling, the actions state and uninstalled mods

Three additions to node-selection-audit.py:

- A synthetic adversary ranked just below the band, carrying every scenario
  variable as a condition, run against all scenarios. Until now the suite
  could only show that we beat the three mods installed on this machine.
- The actions state, skipped outright on reasoning that does not hold:
  selection runs there like anywhere else. Nothing installed can take a bow
  nock -- every LethalStealth prone reload node inherits a WeaponReloadType
  of handgun or doublebarrelshotgun through x_extends -- so the prone
  scenario asserts the nock stays ours rather than fixing anything.
- Four crawling scenarios asserting we WIN, since no node anywhere is gated
  isCrawling == true and vanilla would otherwise pose a crawling archer with
  a rifle.

Plus a ceiling check proving an adversary inside the band still beats us, so
the suite cannot silently become one that only ever prints PASS.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 3: The node tree — band, gates, and deleting the twins

The single atomic change to `42/media/AnimSets/player/`. It must land in one commit: the twins
carry the prone gates today, so deleting them without migrating the gates leaves a window where the
guards fail.

**Files:**
- Modify: all 21 surviving `42/media/AnimSets/player/**/*.xml`
- Delete: the 14 `42/media/AnimSets/player/**/femaleIdle_*.xml`
- Create (scratchpad, **not committed**): a one-shot migration script

**Interfaces:**
- Consumes: `band_check`, the scenario suite from Tasks 1-2.
- Produces: a node tree where every file is at `cp=500`; no `x_extends` remains anywhere in the mod.

- [ ] **Step 1: Write the migration script**

Hand-editing 21 files with 22 new GUID-bearing conditions is where a typo silently lands a gate on
the wrong node. Write this to the scratchpad directory (path from the session's scratchpad; it is
deliberately not committed — the XML it produces is the artifact):

```python
"""One-shot: put every RadArchery anim node in the priority band and migrate gates."""
import re, uuid
from pathlib import Path

RAD = Path('42/media/AnimSets/player')
BAND = 500

# ltsproneposition == false. Fourteen full-body nodes.
#
# NOT here, all deliberately:
#   aim/sneakAim_bow.xml   -- its sneaking == true gate already excludes prone.
#                             LTSProneKeyHandler.lua calls setSneaking(false) when
#                             going prone, so the two are mutually exclusive.
#   actions/*              -- decided: the nock wins outright. We ship the clip and
#                             no mod ships a bow prone nock, so the carve-out
#                             principle ("stay out of postures we have no clip
#                             for") simply does not apply. No competitor can pass
#                             for bownock either way, so this changes no behaviour.
#   maskingleft, maskingright, ranged/firearm
#                          -- masked nodes. They own a few bones and COMPOSITE over
#                             whatever posture is playing rather than driving the
#                             body, so winning while prone is correct and is already
#                             the shipped behaviour at cp 150.
PRONE = [
    'aim/aim_bow.xml',
    'aim-strafe/aim_bow.xml',
    'idle/idle_bow.xml',
    'idle/sneakidleRifle_bow.xml',
    'idle/sneakIdleLowRifle_bow.xml',
    'movement/walk_bow.xml',
    'movement/sneakWalkRifle_bow.xml',
    'movement/sneakWalkLowRifle_bow.xml',
    'run/run_bow.xml',
    'run/sneakRunRifle_bow.xml',
    'run/sneakRunLowRifle_bow.xml',
    'sprint/sprint_bow.xml',
    'strafe/strafeRifle_bow.xml',
    'strafe/strafeRifle_NoAim_bow.xml',
]

# Gates that separate OUR OWN nodes inside one state. At a single flat band our
# nodes would otherwise resolve against each other on condition count -- safe,
# since nobody else reaches the band, but it makes each node's behaviour depend on
# its neighbours' condition counts, which is the mechanism this change removes.
# A negative gate only ever drops a node where it should already have lost.
INTERNAL = {
    'aim/aim_bow.xml':                  [('sneaking', 'false')],
    'idle/idle_bow.xml':                [('sneaking', 'false')],
    'idle/sneakidleRifle_bow.xml':      [('nearWallCrouching', 'false')],
    'movement/walk_bow.xml':            [('sneaking', 'false')],
    'movement/sneakWalkRifle_bow.xml':  [('nearWallCrouching', 'false')],
    'run/run_bow.xml':                  [('sneaking', 'false')],
    'run/sneakRunRifle_bow.xml':        [('nearWallCrouching', 'false')],
    'strafe/strafeRifle_bow.xml':       [('Aim', 'true')],
}

COND_LINES = ('\t<m_Conditions x_name="%s">',
              '\t\t<m_Name>%s</m_Name>',
              '\t\t<m_Type>BOOL</m_Type>',
              '\t\t<m_Value>%s</m_Value>',
              '\t</m_Conditions>')


def read(p):
    """Read WITHOUT newline translation.

    The repo is checked out CRLF on Windows. Reading with the default translation
    and writing back would rewrite every line of all 21 files, burying 22 real
    condition additions in a whole-file diff and breaking review.
    """
    with p.open('r', encoding='utf-8', newline='') as f:
        return f.read()


def write(p, text):
    with p.open('w', encoding='utf-8', newline='') as f:
        f.write(text)


def nl_of(text):
    return '\r\n' if '\r\n' in text else '\n'


def guid(rel, name):
    """Deterministic, unique, and stable across re-runs.

    Every condition this mod adds must carry an x_name: an unnamed element is
    merged by per-tag INDEX and overwrites the entry there instead of appending
    (PZXmlUtil.java:372-381).
    """
    return str(uuid.uuid5(uuid.NAMESPACE_URL,
                          'radarchery/animnode/%s/%s' % (rel, name)))


def has_cond(text, name):
    return re.search(r'<m_Name>\s*%s\s*</m_Name>' % re.escape(name), text, re.I) \
        is not None


def set_band(text, rel):
    if '<m_ConditionPriority>' in text:
        return re.sub(r'<m_ConditionPriority>\s*-?\d+\s*</m_ConditionPriority>',
                      '<m_ConditionPriority>%d</m_ConditionPriority>' % BAND, text)
    nl = nl_of(text)
    ins = '\t<m_ConditionPriority>%d</m_ConditionPriority>%s' % (BAND, nl)
    # Preferred anchor: directly after m_Priority, so the two ranking fields sit
    # together. actions/LoadBow.xml and actions/UnloadBow.xml carry NO m_Priority
    # element at all, so they need the fallback below -- without it the sub is a
    # silent no-op and those two nodes quietly stay at cp 0.
    out, n = re.subn(r'(<m_Priority>[^<]*</m_Priority>(?:\r?\n))',
                     lambda m: m.group(1) + ins, text, count=1)
    if n:
        return out
    # Fallback: after the node's own <m_Name>, the first element in every file.
    out, n = re.subn(r'(<m_Name>[^<]*</m_Name>(?:\r?\n))',
                     lambda m: m.group(1) + ins, text, count=1)
    assert n, 'no anchor for m_ConditionPriority in %s' % rel
    return out


def add_cond(text, rel, name, value):
    if has_cond(text, name):
        return text, False
    # Append after the LAST existing </m_Conditions>. All our conditions are
    # named, so position carries no meaning -- but keeping them contiguous keeps
    # the files readable.
    idx = text.rfind('</m_Conditions>')
    assert idx != -1, 'no conditions block in %s' % rel
    cut = text.index('\n', idx) + 1
    nl = nl_of(text)
    block = nl.join(COND_LINES) % (guid(rel, name), name, value) + nl
    return text[:cut] + block + text[cut:], True


added = 0
for p in sorted(RAD.rglob('*.xml')):
    rel = p.relative_to(RAD).as_posix()
    if 'femaleIdle_' in rel:
        continue
    text = original = read(p)
    text = set_band(text, rel)
    wanted = [('ltsproneposition', 'false')] if rel in PRONE else []
    wanted += INTERNAL.get(rel, [])
    for name, value in wanted:
        text, did = add_cond(text, rel, name, value)
        added += did
        if not did:
            print('  already present: %-42s %s' % (rel, name))
    if text != original:
        write(p, text)
        print('  updated %s' % rel)

for p in sorted(RAD.rglob('femaleIdle_*.xml')):
    p.unlink()
    print('  deleted %s' % p.relative_to(RAD).as_posix())

print('\n%d conditions added' % added)
```

- [ ] **Step 2: Run the migration and check the counts**

Run it from the repo root. Expected output ends with `22 conditions added`, and it must report
exactly 14 `deleted` lines and 21 `updated` lines. If `already present` appears for anything other
than a gate a node genuinely had, stop and inspect — it means a gate landed on the wrong file.

Then confirm the diff is small, which is the line-ending check:

```bash
git diff --stat -- 42/media/AnimSets/player
```

Expected: ~126 insertions and ~5 deletions across 21 files — 22 conditions × 5 lines, plus 16
`m_ConditionPriority` lines inserted (the 16 nodes that have none today) and 5 replaced (the 5
already at 150). **No file may show its entire length as changed.** A file reporting hundreds of changed lines means newline translation leaked in — discard
with `git checkout -- 42/media/AnimSets/player` and fix `read`/`write` before rerunning.

- [ ] **Step 3: Verify the resulting tree mechanically before trusting any audit**

Run:

```bash
python - <<'PY'
import xml.etree.ElementTree as ET
from pathlib import Path
RAD = Path('42/media/AnimSets/player')
n = 0
for p in sorted(RAD.rglob('*.xml')):
    r = ET.parse(p).getroot()          # also proves every file still parses
    cp = r.findtext('m_ConditionPriority')
    cs = [c.findtext('m_Name') for c in r.findall('m_Conditions')]
    assert cp == '500', (p, cp)
    assert r.get('x_extends') is None, ('x_extends survived', p)
    assert r.findtext('m_Priority') == '10', ('m_Priority changed', p)
    n += 1
    print("%-46s %s" % (p.relative_to(RAD).as_posix(), ', '.join(cs)))
print("\n%d nodes, all cp=500" % n)
PY
```

Expected: `21 nodes, all cp=500`, no assertion. The assertions are the real check — a node that
failed to parse, kept an `x_extends`, or had its `m_Priority` touched fails loudly here rather than
in game.

- [ ] **Step 4: Run the full node-selection audit**

Run: `python tools/node-selection-audit.py`

Expected: `=== SUMMARY: 0 scenario failure(s) ===`. Specifically the band check passes for 21 nodes;
every scenario passes in **both** the plain and the adversary pass; `actions: PRONE nock + bow` now
reports `RadArchery`; all seven guards still report a non-RadArchery winner; the ceiling check
passes. A `TIE with ...` note anywhere is a failure even if the winner is RadArchery.

- [ ] **Step 5: Run the other animation audits**

Run each and confirm it passes:

```bash
python tools/graph-audit.py
python tools/anim-audit.py
python tools/icon-audit.py
```

`anim-audit.py` is the guard that no clip reference changed. `graph-audit.py` may report the deleted
twins — if it fails on a dangling reference, that is a real finding; fix the reference rather than
the audit.

- [ ] **Step 6: Commit**

```bash
git add -A 42/media/AnimSets/player
git commit -m "$(cat <<'EOF'
fix(radarchery): make bow animations outrank every other mod's

Puts all 21 bow anim nodes at m_ConditionPriority 500 -- 5x LethalStealth's
100, 50x vanilla's 10 -- so node selection never reaches its condition-count
tiebreak. That tiebreak is how this mod lost crouch-aim to Lethal Stealth and
fourteen locomotion nodes to FemaleIdle: in both cases another mod simply
carried one more condition than we did.

Above the band the fourteen femaleIdle_* twins can never be selected, since
each is only its base plus isFemale == true. Deleted, with their
ltsproneposition gates migrated onto the bases -- where those gates are now
the ONLY thing keeping bows out of postures this mod ships no clip for, not a
tiebreak aid. Eight negative gates make each node's selection depend on its
own conditions rather than on its neighbours' condition counts.

Masked nodes (both hand masks, both release nodes) take no carve-out: they
composite over whatever posture is playing rather than driving the body, so
winning while prone is correct and already shipped. The actions nodes take
none either: no mod ships a bow prone nock, so there is no posture to cede.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 4: Documentation — the doctrine inverts

`animation-nodes.md` currently teaches "the number is not the safety; the gate is." After Task 3
that is backwards, and someone reading it against the new tree would be actively misled.

**Files:**
- Modify: `.claude/rules/animation-nodes.md`
- Modify: `.claude/rules/animation-masking.md`
- Modify: `.claude/rules/memory-project-history.md`
- Modify: `tools/graph-audit.py:106` and `:189` (stale twin comments)
- Modify: the header comments of 14 files under `42/media/AnimSets/player/` (see Step 5)

**Interfaces:**
- Consumes: the finished tree from Task 3.
- Produces: no code interface.

- [ ] **Step 1: Rewrite the ranking half of `animation-nodes.md`**

Keep unchanged: the "Bow node names shadow vanilla" section, the `m_Priority` warning, and the
`x_extends` merge semantics. Replace the bullets under "Node SELECTION ignores `m_Priority`
entirely" that describe the old `sneakAim_bow`/twin strategy with the new mechanism. It must state:

- Every RadArchery node sits at `m_ConditionPriority 500` — exactly, not "at least" — and
  `tools/node-selection-audit.py` fails on any node that drifts.
- **The doctrine inverted.** The number is now the mechanism; the gates are the carve-outs. The old
  text said the opposite and was right for the old design.
- The carve-outs are `ltsproneposition == false` on the fourteen full-body nodes and the `inTrees`
  gates the six `movement`/`run` nodes already carried. Masked nodes take none, by design.
- `isCrawling` is **forbidden** on bow nodes: no node anywhere is gated `isCrawling == true`,
  FemaleIdle uses it to exclude itself, and vanilla ships no crawl node in these states — so the
  gate would hand a crawling archer to vanilla's rifle pose. Four audit scenarios pin this.
- The fourteen twins are gone and must not be recreated; `x_extends` no longer appears in the mod.

- [ ] **Step 2: Note the masked-node exemption in `animation-masking.md`**

Add a bullet recording that the two masking shadows sit at the band and deliberately take no prone
carve-out, with the existing compositing argument as the reason.

- [ ] **Step 3: Record the deletion in `memory-project-history.md`**

Add an entry alongside the crossbow and quiver removals: the fourteen `femaleIdle_*` twins were
deleted on 2026-08-18 because the priority band made them unselectable; reverting the commit would
restore files that are dead against the new bases. Re-derive from the bases if ever revisited.

- [ ] **Step 4: Clean the stale comments in `graph-audit.py`**

At `:106` and `:189` the comments describe the `femaleIdle_*` twins as a live pattern. Reword to
past tense or drop the reference. Do not change any check.

- [ ] **Step 5: Correct the stale header comments inside the node XML**

Added after Task 3's review: these fall between the tasks otherwise. Fourteen surviving nodes carry
header comments that now contradict the XML directly beneath them, and **ten of them assert a claim
this project already knows is false** — that `m_Priority 10` is what outranks the vanilla node.
`animation-nodes.md` records that exact belief as having cost a failed fix on 2026-08-13. Leaving it
sitting above `<m_ConditionPriority>500</m_ConditionPriority>` in fourteen files is the same defect
the rule-file rewrite exists to prevent, at fourteen times the blast radius.

Comments only — **do not touch a single XML element.** `python tools/node-selection-audit.py` must
still report `0 scenario failure(s)` afterwards, and `git diff` must show no line that is not inside
an XML comment.

| File:line | Stale claim | Correct to |
|---|---|---|
| `aim/aim_bow.xml:19` | "m_Priority 10 outranks vanilla aim_rifle" | `m_ConditionPriority 500` is what outranks it; `m_Priority` plays no part in selection |
| `idle/idle_bow.xml:6` | same `m_Priority` claim | same correction |
| `idle/idle_bow.xml:28` | "Selection is priority first, then condition count" | selection ranks on `isAbstract`, then `m_ConditionPriority`, then condition count — and at 500 the count never decides |
| `idle/sneakIdleLowRifle_bow.xml:24` | same `m_Priority` claim | same correction |
| `idle/sneakidleRifle_bow.xml:9` | same `m_Priority` claim | same correction |
| `movement/sneakWalkLowRifle_bow.xml:9` | same `m_Priority` claim | same correction |
| `movement/sneakWalkRifle_bow.xml:9` | same `m_Priority` claim | same correction |
| `run/run_bow.xml:20` | same `m_Priority` claim | same correction |
| `run/sneakRunRifle_bow.xml:7` | same `m_Priority` claim | same correction |
| `sprint/sprint_bow.xml:14` | same `m_Priority` claim | same correction |
| `strafe/strafeRifle_bow.xml:22` | same `m_Priority` claim | same correction |
| `aim/sneakAim_bow.xml:30,35-36` | "WHY 150 … so 150 wins outright"; "aim_bow.xml has conditionPriority 0" | the band is 500 and `aim_bow.xml` is also at 500; what separates them now is this node's `sneaking == true` against `aim_bow.xml`'s `sneaking == false` |
| `maskingleft/offhandmask_bow.xml:39` | "This node is cp 150 with 4" | cp 500 |
| `ranged/firearm/FirearmSingle_Bow.xml:39,43` and `FirearmEmptySingle_Bow.xml:10` | "m_ConditionPriority 150 IS WHAT SELECTS THIS NODE" | keep the point — it is right that `m_ConditionPriority` selects and `m_Priority` does not — but the value is 500 |

Also correct `run/run_bow.xml:19`, which lists the node's gates as "isTurningAround==false AND
Weapon==firearm AND RadArcheryRangedType==bow" and now omits `intrees`, `ltsproneposition` and
`sneaking`.

Where a comment explains *why* a node beats another mod, keep the explanation and fix the number —
the reasoning is the valuable part and was correct. Do not delete these headers wholesale.

- [ ] **Step 6: Confirm nothing regressed**

Run: `python tools/graph-audit.py && python tools/node-selection-audit.py`

Expected: both pass, `0 scenario failure(s)`.

- [ ] **Step 7: Commit**

```bash
git add .claude/rules tools/graph-audit.py 42/media/AnimSets/player
git commit -m "$(cat <<'EOF'
docs(radarchery): invert the anim-node priority doctrine

animation-nodes.md taught "the number is not the safety; the gate is", which
was correct while the bow nodes fought for rank on condition count. With
every node at cp 500 it is backwards: the number is the mechanism and the
gates are the carve-outs. Read against the new tree the old text would send
the next reader to raise conditions instead of checking gates.

Also records that isCrawling gates are forbidden on bow nodes and why, that
the fourteen twins are gone for good, and that masked nodes take no carve-out.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 5: Port to RadArcheryMPTest and restore parity

`parity-audit.py` compares the **entire** tree except `.git`, `__pycache__`, `.vscode`,
`node_modules` and its five `ALLOW` entries — so the AnimSets tree, both audit scripts, the rule
files, the spec and this plan all have to cross.

**Files:**
- Modify: `../RadArcheryMPTest/42/media/AnimSets/player/**` (35 files → 21)
- Modify: `../RadArcheryMPTest/tools/node-selection-audit.py`, `../RadArcheryMPTest/tools/graph-audit.py`
- Modify: `../RadArcheryMPTest/.claude/rules/*.md`
- Create: `../RadArcheryMPTest/docs/superpowers/specs/` and `plans/` copies

**Interfaces:**
- Consumes: the finished RadArchery tree from Tasks 3-4.
- Produces: a green `parity-audit.py`.

- [ ] **Step 1: Confirm the sibling is where the audit expects**

Run: `python tools/parity-audit.py`

Expected before porting: it finds `../RadArcheryMPTest` and reports the AnimSets, tools and docs
files as drift. Record the list — it is the port checklist. If it prints `SKIP: no sibling twin`,
stop and ask; nothing below can proceed.

- [ ] **Step 2: Port the changed files**

Copy each file the audit named from `RadArchery` to `RadArcheryMPTest` at the same relative path,
and delete the 14 twins on the MPTest side. Do **not** copy anything in `ALLOW` — `mod.info`,
`42/mod.info`, `workshop.txt`, `tools/sync-workshop.ps1`, `.claude/settings.local.json`. Copying
`sync-workshop.ps1` would publish one mod over the other.

- [ ] **Step 3: Verify parity and re-run the audits on the twin**

Run:

```bash
python tools/parity-audit.py
cd ../RadArcheryMPTest && python tools/node-selection-audit.py && python tools/graph-audit.py
```

Expected: parity reports no drift outside `ALLOW`; the twin's own node-selection audit reports
`0 scenario failure(s)` and its band check passes for 21 nodes. The twin's audit reading its own
tree is the check that the port is complete rather than merely copied.

- [ ] **Step 4: Commit both repositories**

```bash
git -C ../RadArcheryMPTest add -A
git -C ../RadArcheryMPTest commit -m "$(cat <<'EOF'
fix(radarchery): port the anim-node priority band from RadArchery

Straight port: all 21 nodes at cp 500, the fourteen femaleIdle_* twins
deleted, carve-out gates on the bases, and the audit changes that prove it.
Kept in step so the next risky animation fix is developed against a current
baseline rather than a stale one.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>
EOF
)"
```

Then in `RadArchery`, commit the spec and plan if they are not already committed:

```bash
git add docs/superpowers
git commit -m "docs(radarchery): plan for the bow anim-node priority band

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 6: In-game verification

The audits replay the comparator but cannot see the renderer. Scripts, `AnimSets`, `perks.txt` and
translations parse at **startup only** — `/reloadlua` cannot reload any of this, so every pass needs
a full restart.

**Files:** none.

**Interfaces:** consumes the shipped tree.

- [ ] **Step 1: Launch with the collision mods enabled**

Enable RadArchery **plus** Lethal Stealth, Fancy Handwork and Female Idle Stance Fix. Testing
without them proves nothing — the entire defect class only exists when two mods are installed
together. Ensure `RadArcheryMPTest` is **disabled**: both mods define the same `Base.*` item IDs.

- [ ] **Step 2: Walk the matrix on two bows**

Spawn one carved bow and one compound via the debug spawner (`` ` ``). For each, confirm the bow
pose in: standing idle, crouched idle, low crouch (against a wall), walk, run, sprint, strafe,
sneak-walk, sneak-run, aim standing, aim crouched, fire, and nock. Check `console.txt` for parse or
Lua errors after loading.

- [ ] **Step 3: Verify the carve-outs still hold**

With Lethal Stealth: go prone with a bow and confirm prone locomotion and prone aim are still posed
by LS, not by the bow nodes. Walk through trees and confirm the in-trees pose still wins. Nock an
arrow while prone and confirm it plays the bow nock — it did before this change too, so this is a
regression check, not a fix to observe.

- [ ] **Step 4: Verify the off-hand grip with Fancy Handwork**

With a nocked arrow, confirm the bow and arrow are held correctly (the masking shadows still
release `Bip01_Prop1`/`Bip01_Prop2`). Then Ctrl+hotbar a *different* item into the off-hand and
confirm Fancy Handwork poses it — the masking guard.

- [ ] **Step 5: Record the result**

If everything passes, note it in the commit trail or the plan file. If anything fails, do not patch
the XML by eye: reproduce it as a scenario in `node-selection-audit.py` first, confirm the scenario
fails offline, then fix. The failure mode this codebase punishes hardest is a silent no-op that
reports success.

---

## Self-Review

**Spec coverage.** Every spec section maps to a task: band → Task 3 Step 2 (asserted Task 1 Step 4);
carve-outs → Task 3 Step 1 `PRONE`; rejected carve-outs → Task 2 Step 2 crawl scenarios plus Task 4
Step 1; prone nock → Task 2 Step 2, Task 3, Task 6 Step 3; twin deletion → Task 3 Step 1; internal
gates → Task 3 Step 1 `INTERNAL`; audit changes 1-6 → Tasks 1-2; docs → Task 4; parity → Task 5;
testing table → Task 3 Steps 4-5 and Task 5 Step 3.

**Counts, cross-checked against the live tree.** 35 files today − 14 twins = 21. Gates added:
14 prone + 8 internal = 22, matching the migration script's expected `22 conditions added`.
Prone list excludes `aim/sneakAim_bow.xml`, both `actions/`, both masking and both `ranged/firearm`
nodes — 21 − 7 = 14. ✔

**Type consistency.** `_add_node(ordered, n)` returns `ordered` and is used both bare (Task 1
Step 2) and for its return value (Task 2 Step 3, `ceiling_check`). `synthetic(name, cp, variables,
origin)` is called with three positional arguments in both call sites. `band_check()` and
`ceiling_check(sources, scen)` both return `list[str]` and are both accumulated into `fails`, which
`main` already prints and counts. `Node` attributes set by `synthetic` — `path, origin, name, anim,
cp, abstract, conds` — are exactly those `Node.__init__` sets and `rank`, `compare`, `check` and
`__repr__` read. ✔

**Known ordering constraint.** Task 3 must not be split. The twins hold the prone gates until the
migration runs, so deleting them in a separate commit from adding the gates leaves the prone guards
failing in between.
