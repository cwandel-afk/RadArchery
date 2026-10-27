#!/usr/bin/env python3
"""Pull RadArchery's own errors out of a Project Zomboid log.

    python scan.py [LOG ...] [--repo PATH] [--last] [--info] [--others N]

LOG defaults to %USERPROFILE%/Zomboid/console.txt. It also reads
coop-console.txt (the server of a game hosted from the client),
server-console.txt (a dedicated server) and the timestamped
Zomboid/Logs/**/<date>_DebugLog.txt archives, whose lines carry a
"[dd-mm-yy hh:mm:ss.mmm] " prefix and a trailing ".".

A log is split into load passes: each run of "LOG : Mod" lines is the game
(re)loading its mod list -- at the main menu, on entering a world, on joining
a server. Per pass it prints which of our three mods loaded, which hook
banners printed, and every record that is ours, deduplicated with a count and
the first line it appeared on. A Lua stack dump is folded into the error that
follows it, so one failure is one entry. Engine and other-mod noise is
counted, not listed; --others N lists the N most frequent other-mod Lua
exceptions (a conflict suspect, never proof).

"Ours" means the record names RadArchery, one of our item ids (current or the
frozen 1.9.1 set), a Bob_Rad clip, or one of our mod folders. The item ids
come from --repo (default: the RadArchery checkout this script sits in).
"""
import argparse
import os
import re
import sys
from collections import OrderedDict
from pathlib import Path

OUR_MODS = {   # mod.info id -> the name= that Lua frames print as MOD:<name>
    'RadArcheryRestrung': 'RadArchery Restrung',   # this repo
    'RadArcheryReforged': 'RadArchery Reforged',   # this repo's id 2026-10-01 to 2026-10-27
    'RadArcheryMPTest': 'RadArchery MP Test',
    'RadArchery': 'RadArchery',          # the frozen 1.9.1 original
}
WORKSHOP_IDS = {'3828438336': 'RadArchery Restrung',
                '3811905927': 'the deleted RadArchery Reforged item (stale)', '3783042290': 'RadArchery MP Test',
                '3775407541': 'the frozen RadArchery 1.9.1'}
# The frozen 1.9.1 ids never change again; matched only as Base.<id>.
LEGACY_IDS = '''ArrowShaft BodkinArrow BodkinArrowhead BoneArrowhead BoneTippedArrow
BroadheadArrow BroadheadArrowhead BrokenBodkinArrow BrokenBoneTippedArrow BrokenBroadheadArrow
BrokenCarbonHuntingArrow BrokenCarvedArrow BrokenFineCarvedArrow BrokenStoneTippedArrow
BrokenTippedCarvedArrow CarbonArrowCrate CarbonArrowPack CarbonHuntingArrow CarvedArrow CarvedBow
CompoundBow\\w* CrudeCarvedBow FineCarvedArrow FineCarvedBow FletchedArrowShaft LeatherQuiver\\w*
MagazineBowyer\\w+ MetalArrowhead NockedArrow\\w+ StoneArrowhead StoneTippedArrow
TippedCarvedArrow BookArchery\\d BookFletching\\d'''.split()

# The hook banners RadArcheryHookGuard and the rack/reload hooks print on every Lua load.
HOOKS = ('removeBullet', 'fillMenu', 'BeginAutomaticReload', 'OnPressRackButton',
         'OnPressReloadButton')

HEAD = re.compile(r'^(LOG|WARN|ERROR|DEBUG|TRACE)\s*:\s*(\w+)\s+(.*)$')
STAMP = re.compile(r'^\[\d\d-\d\d-\d\d \d\d:\d\d:\d\d\.\d+\] ')
FRAME = re.compile(r'Lua\(\(MOD:([^)]*)\)\)\.([\w.:]+)\(([^:()]+):(\d+)\)'
                   r'|Lua\.([\w.]+)\(([^:()]+\.lua):(\d+)\)'
                   r'|Lua\(Vanilla\)\.([\w.:]+)\(([^:()]+):(\d+)\)')
OWN_WARN = re.compile(r'\[RadArchery[^\]]*\].*(WARNING|NOT installed|NOT registered|DEGRADED|'
                      r'IGNORED|refused|could not|did not|cannot|watchdog)')

# (pattern, hint). First match wins; a hint names the rule page that explains it.
HINTS = [
    (r'KahluaException: \S+\.lua:\d+:', 'Lua PARSE error: that whole file failed to load, so '
     'everything it defines is nil. Later errors are fallout ONLY if their call chain reaches '
     'something this file defines -- check the frames before blaming it.'),
    (r'steamapps.workshop.content.108600', 'loaded from a Steam Workshop SUBSCRIPTION, not the '
     'local tree -- the local edit never ran (memory: workshop-copy-shadows-local-dev-tree).'),
    (r'Zomboid.Workshop.[^\\/]+.Contents.mods', 'loaded from the Workshop STAGING folder, not '
     'mods/ -- the staged copy is what ran (release-and-workshop.md).'),
    (r"couldn't find \"[a-z]:\\\\[^\"]*animsets", 'a lowercased AnimSet path: x_extends / '
     'x_include, which FileNotFounds on a Linux server (animation-nodes.md).'),
    (r'Anim Clip not found: Bob_Rad|Failed to load asset: AssetPath\{ "bob/bob_rad',
     'a bow clip did not load (animation-clips.md); the health check falls back '
     '(bow-anim-health-check.md).'),
    (r'no such function "AcceptItemFunction\.RadArchery', 'the quiver accept function was not '
     'defined when the script parsed (quiver.md).'),
    (r'Learnable CraftRecipe \S+ does not exist', 'a magazine teaches a recipe name that does '
     'not exist (bowyer-magazines.md).'),
    (r'cannot create item|item == null, skipped bytes', 'the save holds an item whose id this '
     'build no longer defines, so the game DELETED it from the save. A Base.* id has no alias: '
     'the save predates a rename or removal (mod-inventory.md). Old save, or a real save break.'),
    (r'unknown SandboxOption "RadArchery\.', 'the world or server settings still carry a '
     'sandbox key this build no longer has -- usually the frozen 1.9.1 names. Dropped '
     'silently; harmless on a new game, a real bug only if the key is a current one.'),
    (r'IntegerConfigOption|DoubleConfigOption|BooleanConfigOption|EnumConfigOption',
     'a sandbox value the save holds no longer fits sandbox-options.txt -- renamed key, '
     'changed range, or an old world. Harmless on a new game.'),
    (r'adding unknown item param', 'an item script field the engine does not know; it is '
     'ignored silently (mod-inventory.md).'),
    (r'no such sound', 'an item script names a sound that does not exist.'),
    (r'tried to call nil', 'called a nil function: a missing global, a load-order gap, or a '
     'file that failed to parse earlier.'),
    (r'attempted index: \w+ of non-table', 'indexed a nil or a Java object that does not '
     'expose that member to Lua (check the jar, not the decompile).'),
    (r'non-table: null|of non-table: nil', 'indexed nil.'),
]
HINT_RX = [(re.compile(p, re.I), h) for p, h in HINTS]
BENIGN = re.compile(r'NoSuchFileException: .*\\media\\(actiongroups|AnimSets)\b'
                    r'|AdvancedAnimator\$\d\.visitFileFailed', re.I)
# Ours, expected, and not worth a line each: (pattern, one-line reason).
KNOWN = [
    (re.compile(r'no such sound "null" in item'), 'every bow script sets SwingSound = null and '
     'ImpactSound = null on purpose; the engine warns once per bow per load'),
    (re.compile(r'Learnable CraftRecipe RadArcheryBowyerMag\d+Learned does not exist'),
     'the Bowyer magazine markers are synthetic names, not recipes, on purpose '
     '(bowyer-magazines.md)'),
    (re.compile(r'adding unknown item param "Type"'), 'every item keeps a legacy Type = beside '
     'ItemType; Item.java has no branch for it (skill-books.md). Logged only with DetailedInfo on'),
]
# Only in a server log: a server loads no textures and not every translation file.
KNOWN_SERVER = [
    (re.compile(r'Missing translation|Could not find icon'), 'server log: a server loads no '
     'textures and not every translation -- check a client log before calling these bugs'),
]
# Where a copy of ours was loaded from, when a path names it: a Steam subscription or the
# Workshop staging folder. Either one is not the mods/ checkout.
SOURCE = re.compile(r'steamapps[\\/]workshop[\\/]content[\\/]108600[\\/]\d+[\\/]mods[\\/]RadArchery\w*'
                    r'|Zomboid[\\/]Workshop[\\/][^\\/]+[\\/]Contents[\\/]mods[\\/]RadArchery\w*',
                    re.I)
REMOVED = re.compile(r'cannot create item|item == null, skipped bytes')
TRACE_LINE = re.compile(r'\s*(Lua\(|Lua\.|se\.krka\.|java\.|zombie\.|org\.luaj|'
                        r'DEBUG-MODE STACK TRACE|Stack trace:)')


def read_records(path):
    """[(lineno, level, category, header_msg, body_lines)]."""
    recs = []
    stamped = None
    # newline='\n': only LF ends a line. Universal newlines would also split on a bare CR inside
    # a message, and every line number after it would drift from what an editor shows.
    with open(path, encoding='utf-8', errors='replace', newline='\n') as fh:
        for n, raw in enumerate(fh, 1):
            if stamped is None:
                stamped = bool(STAMP.match(raw))
            line = STAMP.sub('', raw.rstrip('\r\n'))
            if stamped and line.endswith('.'):
                line = line[:-1]
            m = HEAD.match(line)
            if m:
                msg = m.group(3)
                msg = re.sub(r'^f:\d+(, t:\d+)?( st:[\d,]+)?(\s+at\s+\S+\s*)?>?\s*', '', msg)
                # With -debug the engine logs each line of a Lua trace as its own ERROR
                # record; fold those back into the error they belong to.
                # "Lua((MOD:x)).f> Exception thrown" starts like a frame but opens a new error.
                if (recs and m.group(1) == 'ERROR' and TRACE_LINE.match(msg)
                        and '> ' not in msg):
                    recs[-1][4].append(msg)
                    continue
                recs.append([n, m.group(1), m.group(2), msg, []])
            elif recs:
                recs[-1][4].append(line)
    return recs


def repo_ids(repo):
    ids = set()
    scripts = repo / '42' / 'media' / 'scripts'
    for p in scripts.rglob('*.txt') if scripts.is_dir() else []:
        for l in p.read_text(encoding='utf-8', errors='replace').splitlines():
            m = re.match(r'\s*item\s+([A-Za-z]\w*)', l)
            if m:
                ids.add(m.group(1))
    return ids


def ours_regex(repo):
    ids = sorted(repo_ids(repo), key=len, reverse=True)
    alts = [re.escape(i) for i in ids] + LEGACY_IDS
    return re.compile(r'RadArchery|[Bb]ob_[Rr]ad|bob/bob_rad|Base\.Rad[A-Z]'
                      r'|Base\.(?:%s)\b' % '|'.join(alts))


ID_TOKEN = r'Base\.\w+|RadArchery\.\w+(?=")'


def repo_lua(repo):
    lua = repo / '42' / 'media' / 'lua'
    return {p.name for p in lua.rglob('*.lua')} if lua.is_dir() else set()


def norm(s):
    s = re.sub(r'@[0-9a-f]{4,}|0x[0-9a-f]+', '@', s)
    s = re.sub(r'\b\d+(\.\d+)?\b', 'N', s)
    return s.strip()


def summarize(rec, stack):
    """(message, frames) for one record, stack = frames from a preceding dump."""
    msg, body = rec[3], rec[4]
    text = msg
    if 'Exception thrown' in msg and body:
        text = body[0].strip()
        text = re.sub(r' at \w+\.\w+\([\w.]+:-?\d+\)\.?$', '', text)
    text = re.sub(r'^at [\w.$]+\s*>\s*', '', text)
    # The same failure is logged as "Lua fail. Message: X" and "RuntimeException: X".
    text = re.sub(r'^(Lua fail\. Message: |java\.lang\.RuntimeException: )', '', text)
    frames = []
    for l in stack + [msg] + body:
        for m in FRAME.finditer(l):
            if m.group(1) is not None:
                frames.append((m.group(1), m.group(2), m.group(3), m.group(4)))
            elif m.group(5) is not None:
                frames.append(('', m.group(5), m.group(6), m.group(7)))
            else:
                frames.append(('Vanilla', m.group(8), m.group(9), m.group(10)))
    seen, out = set(), []
    for f in frames:
        if f not in seen:
            seen.add(f)
            out.append(f)
    return text, out


def hint_for(blob):
    for rx, h in HINT_RX:
        if rx.search(blob):
            return h
    return None


def scan(path, ours, args):
    recs = read_records(path)
    passes = []          # dicts
    cur = None
    run_loading = False
    pending_stack = []
    for rec in recs:
        n, level, cat, msg, body = rec
        loading = cat == 'Mod' and msg.startswith('loading ')
        if cur is None or (loading and not run_loading):
            cur = {'start': n if cur else 1, 'mods': [], 'hooks': OrderedDict(),
                   'ours': OrderedDict(), 'own_info': 0, 'noise': {'ERROR': 0, 'WARN': 0},
                   'others': {}, 'benign': 0, 'known': {}, 'save': None,
                   'workshop': set(), 'source': set(), 'terminated': None, 'last_err': None}
            passes.append(cur)
        run_loading = cat == 'Mod' and (loading or run_loading)
        if cat == 'Mod':
            m = re.match(r'loading (\S+)$', msg)
            if m:
                cur['mods'].append(m.group(1))
            continue
        if 'dumping Lua stack trace' in msg:
            pending_stack = body
            continue
        if re.match(r'-{5,}$', msg):     # the close of a flushErrorMessage dump, already counted
            continue
        stack, pending_stack = pending_stack, []
        if level != 'ERROR':
            stack = []                   # a dump belongs to the error that follows it, only
        if level not in ('ERROR', 'WARN'):
            # Unheaded lines after a LOG line are usually someone else's trace printed
            # without a header; they would pin that trace on our print.
            body = []
            rec = [n, level, cat, msg, body]
        blob = '\n'.join([msg] + stack + body)
        hm = re.search(r'\[RadArchery\] (\w+) hook: installed', msg)
        if hm:
            cur['hooks'][hm.group(1)] = cur['hooks'].get(hm.group(1), 0) + 1
        sm = re.search(r'Loading WorldDictionary:.*[\\/]Saves[\\/](.+)[\\/]WorldDictionary', msg)
        if sm:
            cur['save'] = sm.group(1).replace('\\', '/')
        if 'WorldDictionary.init() start' in msg or sm:     # SP and MP client alike
            cur['world'] = True
        wm = re.search(r'(?:Downloading|download \d+/\d+) ID=(\d+)|ID=(\d+) installed to', msg)
        if wm:
            cur['workshop'].add(wm.group(1) or wm.group(2))
        for src_m in SOURCE.finditer(msg + '\n' + '\n'.join(body)):
            cur['source'].add(src_m.group(0).lower())
        if re.search(r'Server Terminated|SERVER TERMINATED', msg) and not cur['terminated']:
            cur['terminated'] = (n, cur['last_err'])
        if level == 'ERROR':
            cur['last_err'] = (n, (body[0].strip() if body else msg)[:160])
        is_ours = bool(ours.search(blob))
        text, frames = summarize(rec, stack)
        if not is_ours:
            if level in ('ERROR', 'WARN') or 'ERROR' in msg:
                cur['noise']['ERROR' if level != 'WARN' else 'WARN'] += 1
                mods = [f[0] for f in frames if f[0]]
                if mods and level == 'ERROR':
                    key = (mods[0], norm(text))
                    o = cur['others'].setdefault(key, [0, n, text, frames])
                    o[0] += 1
            continue
        if BENIGN.search(blob):
            cur['benign'] += 1
            continue
        kn = next((why for rx, why in KNOWN + (KNOWN_SERVER if args.server else [])
                   if rx.search(blob)), None)
        sk = re.search(r'unknown SandboxOption "([^"]+)"', msg)
        if not kn and sk and sk.group(1) not in args.sandbox_keys:
            kn = ('stale sandbox keys in the world/server settings (none is in this tree\'s '
                  'sandbox-options.txt; dropped, harmless on a new game)')
        if kn:
            cur['known'][kn] = cur['known'].get(kn, 0) + 1
            continue
        bad = (level in ('ERROR', 'WARN') or re.search(r'\bERROR\b|Exception', msg)
               or OWN_WARN.search(msg) or REMOVED.search(msg))
        if not bad:
            cur['own_info'] += 1
            if not args.info:
                continue
        sev = 'INFO' if not bad else ('ERROR' if level == 'ERROR' or 'ERROR' in msg
                                      or 'Exception' in blob else 'WARN')
        mine = [f for f in frames if f[0] in OUR_MODS.values() or
                (f[0] == '' and f[2].startswith('RadArchery'))]
        where = '%s:%s' % (mine[0][2], mine[0][3]) if mine else ''
        # One entry per kind of failure: the item id or sandbox key it names is collected
        # rather than splitting the entry, so 21 bows are one line, not 21. The location is
        # not in the key either: a re-thrown error reports its outer frame the second time.
        ids = re.findall(ID_TOKEN, text)
        key = (sev, norm(re.sub(ID_TOKEN, '<id>', text)))
        e = cur['ours'].get(key)
        if e:
            e['count'] += 1
            e['last'] = n
            e['ids'].update(ids)
            if not e['where']:
                e['where'] = where
        else:
            cur['ours'][key] = {'sev': sev, 'count': 1, 'first': n, 'last': n, 'text': text,
                                'where': where, 'frames': frames, 'hint': hint_for(blob),
                                'ids': set(ids)}
    return passes


REFORGED_SPLIT = '2026-10-01'   # the id RadArchery became the frozen copy (memory-project-history.md)
RESTRUNG_SPLIT = '2026-10-27'   # this repo's id became RadArcheryRestrung
HOOKS_SINCE = '2026-09-07'      # RadArcheryHookGuard's banners, 03b8bee


def log_date(path):
    """YYYY-MM-DD from the log's first dated line, or '9999' when there is none."""
    with open(path, encoding='utf-8', errors='replace') as fh:
        for _, line in zip(range(20), fh):
            m = re.search(r'> (\d\d)-(\d\d)-(\d{4}) \d\d:\d\d', line)
            if m:
                return '%s-%s-%s' % (m.group(3), m.group(2), m.group(1))
    return '9999'


def save_created(save):
    d = Path(os.environ.get('USERPROFILE', Path.home())) / 'Zomboid' / 'Saves' / save
    if not d.is_dir():
        return None
    import datetime
    return datetime.datetime.fromtimestamp(os.path.getctime(d)).strftime('%Y-%m-%d %H:%M')


def report(path, passes, args):
    total = sum(1 for _ in open(path, encoding='utf-8', errors='replace', newline='\n'))
    print('%s  (%d lines, %d load passes)' % (path, total, len(passes)))
    shown = passes[-1:] if args.last else passes
    for idx, p in enumerate(passes, 1):
        if p not in shown:
            continue
        nxt = passes[idx].get('start', total + 1) - 1 if idx < len(passes) else total
        ourmods = [m for m in p['mods'] if m in OUR_MODS]
        print('\n== pass %d  lines %d-%d  mods: %s%s' % (
            idx, p['start'], nxt, ', '.join(ourmods) or 'NONE OF OURS',
            ' (+%d others)' % (len(p['mods']) - len(ourmods))
            if len(p['mods']) > len(ourmods) else ''))
        if len(set(ourmods)) > 1:
            print('   !! %s loaded TOGETHER -- same Base.* ids and Lua globals; never enable '
                  'two of them at once.' % ' + '.join(sorted(set(ourmods))))
        if 'RadArchery' in ourmods and args.log_date >= REFORGED_SPLIT:
            print('   note: RadArchery is the FROZEN 1.9.1 mod, not this repo '
                  '(RadArcheryRestrung).')
        elif 'RadArchery' in ourmods:
            print('   note: before %s the id RadArchery WAS this repo; map the log to the code '
                  'with git log --until=%s' % (REFORGED_SPLIT, args.log_date))
        if 'RadArcheryReforged' in ourmods and args.log_date >= RESTRUNG_SPLIT:
            print('   note: RadArcheryReforged is a stale copy: this repo is RadArcheryRestrung '
                  'now (Workshop subscription to 3811905927?)')
        elif 'RadArcheryReforged' in ourmods:
            print('   note: before %s the id RadArcheryReforged WAS this repo; map the log to the '
                  'code with git log --until=%s' % (RESTRUNG_SPLIT, args.log_date))
        if p['save']:
            made = save_created(p['save'])
            print('   save: %s%s' % (p['save'], ('  (created %s)' % made) if made else
                                     '  (not on this machine; ask its age)'))
        elif ourmods and not args.server and not p.get('world'):
            print('   world: NOT loaded in this pass -- server/ Lua and world-load code never ran, '
                  'so "no errors" says nothing about them')
        if p['terminated']:
            n, last = p['terminated']
            print('   !! the server TERMINATED at line %d%s' % (n, (' -- last error before it, '
                  'line %d: %s' % last) if last else ''))
        for src in sorted(p['source']):
            print('   !! a path shows our mod loaded from %s -- that copy ran, not the mods/ '
                  'checkout' % src)
        for wid in sorted(p['workshop']):
            label = WORKSHOP_IDS.get(wid)
            if label:
                print('   !! the server sent Workshop item %s (%s): the pass after this join runs '
                      'that copy, not the local folder' % (wid, label))
        if ourmods and args.server:
            print('   hooks: n/a (server log; the hook banners are client Lua)')
        elif ourmods and args.log_date < HOOKS_SINCE:
            print('   hooks: n/a (the banners only exist since %s)' % HOOKS_SINCE)
        elif ourmods:
            got = [h for h in HOOKS if h in p['hooks']]
            miss = [h for h in HOOKS if h not in p['hooks']]
            print('   hooks: %d/%d%s' % (len(got), len(HOOKS),
                                         ('  MISSING: ' + ' '.join(miss)) if miss else ''))
        entries = list(p['ours'].values())
        order = {'ERROR': 0, 'WARN': 1, 'INFO': 2}
        entries.sort(key=lambda e: (order[e['sev']], e['first']))
        if not [e for e in entries if e['sev'] != 'INFO']:
            print('   ours: no errors or warnings')
        for e in entries:
            print('   %-5s x%-4d line %-6d %s%s' % (e['sev'], e['count'], e['first'],
                                                   (e['where'] + '  ') if e['where'] else '',
                                                   e['text'][:220]))
            if len(e['ids']) > 1:
                print('         ids (%d): %s' % (len(e['ids']), ' '.join(sorted(e['ids']))))
            chain = [f for f in e['frames'] if f[0] != 'Vanilla' or not e['where']]
            if len(chain) > 1:
                print('         frames: ' + ' < '.join('%s(%s:%s)' % (str(f[1]).split('.')[-1],
                      f[2], f[3]) for f in chain[:6]))
            if e['hint']:
                print('         hint: ' + e['hint'])
            if 'unknown SandboxOption' in e['text']:     # stale keys were filed as known
                print('         !! these keys ARE in this tree\'s sandbox-options.txt, so the '
                      'engine failed to register a current option: a real bug')
        # A frame in a Lua file neither checkout has means the code that ran came from somewhere
        # else -- a Workshop subscription, the staging folder, or an older copy.
        live = (OUR_MODS['RadArcheryRestrung'], OUR_MODS['RadArcheryMPTest'])
        stray = sorted({f[2] for e in entries for f in e['frames']
                        if f[0] in live and f[2] not in args.lua_known})
        if stray:
            print('   !! ran Lua that is in NEITHER checkout: %s -- the code that ran is not '
                  'this tree (Workshop subscription, staging folder or an old copy).'
                  % ' '.join(stray))
        for why, c in p['known'].items():
            print('   known x%d: %s' % (c, why))
        extra = []
        if p['own_info'] and not args.info:
            extra.append('%d info lines of ours (--info)' % p['own_info'])
        if p['benign']:
            extra.append('%d benign folder probes (actiongroups/AnimSets)' % p['benign'])
        extra.append('engine/other mods: %d ERROR, %d WARN' % (p['noise']['ERROR'],
                                                              p['noise']['WARN']))
        print('   ' + '; '.join(extra))
        if args.others and p['others']:
            top = sorted(p['others'].items(), key=lambda kv: -kv[1][0])[:args.others]
            print('   other-mod Lua exceptions (suspects, not proof):')
            for (mod, _), (c, n, text, frames) in top:
                f = [x for x in frames if x[0] == mod]
                at = (' %s:%s' % (f[0][2], f[0][3])) if f else ''
                print('     x%-4d line %-6d [%s]%s  %s' % (c, n, mod, at, text[:160]))


def main():
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n\n')[0])
    ap.add_argument('logs', nargs='*')
    ap.add_argument('--repo', default=str(Path(__file__).resolve().parents[4]))
    ap.add_argument('--last', action='store_true', help='only the last load pass')
    ap.add_argument('--info', action='store_true', help='also list our non-error lines')
    ap.add_argument('--server', dest='force_server', action='store_true',
                    help='treat the log as a server log (automatic for coop-/server-console)')
    ap.add_argument('--others', type=int, default=0, metavar='N',
                    help='list the N most frequent other-mod Lua exceptions per pass')
    a = ap.parse_args()
    logs = a.logs or [str(Path(os.environ.get('USERPROFILE', Path.home())) / 'Zomboid' /
                          'console.txt')]
    repo = Path(a.repo)
    ours = ours_regex(repo)
    a.lua_known = repo_lua(repo) | repo_lua(repo.parent / 'RadArcheryMPTest')
    opts = repo / '42' / 'media' / 'sandbox-options.txt'
    a.sandbox_keys = set(re.findall(r'^option\s+(\S+)', opts.read_text(encoding='utf-8',
                         errors='replace'), re.M)) if opts.is_file() else set()
    for i, log in enumerate(logs):
        if not Path(log).is_file():
            print('%s: no such file' % log)
            continue
        if i:
            print('\n' + '=' * 70)
        a.server = a.force_server or bool(re.search(r'(coop|server)-console', Path(log).name))
        a.log_date = log_date(log)
        passes = scan(log, ours, a)
        report(log, passes, a)
    return 0


if __name__ == '__main__':
    sys.exit(main())
