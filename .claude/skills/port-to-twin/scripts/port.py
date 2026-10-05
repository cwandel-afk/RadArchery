#!/usr/bin/env python3
"""Replay a committed range from one RadArchery twin onto the other.

    python port.py <source-repo> <rev-or-range> [--dry-run] [--force]

<source-repo> is RadArchery or RadArcheryMPTest (a path); the destination is the
other twin beside it. <rev-or-range> is one commit (a merge commit ports its whole
branch, against its first parent) or an A..B range.

Content comes from git (`git cat-file --filters`), never the source working tree,
so an uncommitted edit in the source can never ride along. Adds, modifications,
deletions and renames are all applied -- the deletions are what a hand port
forgets. Paths parity-audit.py ALLOWs to differ (mod.info, workshop.txt,
sync-workshop.ps1, rule pages, skills, ...) are skipped, read from the audit
itself so the two lists cannot disagree.

It refuses, and touches nothing, when any destination file it would write or
delete has uncommitted changes, or no longer matches the source's version at the
start of the range (the destination has its own edits that the port would wipe).
--force overrides only the second check. It never commits.
"""
import argparse
import importlib.util
import subprocess
import sys
from pathlib import Path

TWINS = ('RadArchery', 'RadArcheryMPTest')


def git(repo, *args, binary=False):
    r = subprocess.run(['git', '-C', str(repo), *args], capture_output=True)
    if r.returncode != 0:
        sys.exit('git %s failed in %s:\n%s' % (' '.join(args), repo,
                                              r.stderr.decode(errors='replace')))
    return r.stdout if binary else r.stdout.decode('utf-8', errors='replace')


def blob(repo, rev, path):
    """File content at rev as checkout would write it, or None if absent."""
    r = subprocess.run(['git', '-C', str(repo), 'cat-file', '--filters',
                        '%s:%s' % (rev, path)], capture_output=True)
    return r.stdout if r.returncode == 0 else None


def norm(data):
    """Line endings never count as a difference (parity-audit.py's rule)."""
    if data is None or b'\0' in data[:8192]:
        return data
    return data.replace(b'\r\n', b'\n')


def load_allow(src):
    spec = importlib.util.spec_from_file_location('parity', src / 'tools' / 'parity-audit.py')
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.ALLOW, mod.ALLOW_PREFIXES


def resolve_range(src, rng):
    if '..' in rng:
        base, head = rng.split('..', 1)
    else:
        base, head = rng + '^1', rng
    return git(src, 'rev-parse', base).strip(), git(src, 'rev-parse', head).strip()


def changes(src, base, head):
    """[(op, path)] with op 'write' or 'delete', renames split into both."""
    out = []
    raw = git(src, 'diff', '--name-status', '-M', base, head)
    for line in raw.splitlines():
        parts = line.split('\t')
        st = parts[0][0]
        if st == 'D':
            out.append(('delete', parts[1]))
        elif st == 'R':
            out.append(('delete', parts[1]))
            out.append(('write', parts[2]))
        elif st == 'C':
            out.append(('write', parts[2]))
        else:                                   # A, M, T
            out.append(('write', parts[1]))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('source')
    ap.add_argument('range')
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--force', action='store_true',
                    help='overwrite destination files that have their own edits')
    a = ap.parse_args()

    src = Path(a.source).resolve()
    if src.name not in TWINS:
        sys.exit('%s is not one of %s' % (src, TWINS))
    dst = src.parent / [t for t in TWINS if t != src.name][0]
    if not dst.is_dir():
        sys.exit('destination twin %s is not checked out' % dst)

    allow, prefixes = load_allow(src)
    base, head = resolve_range(src, a.range)
    plan = changes(src, base, head)

    dirty = {l[3:].strip('"').split(' -> ')[-1]
             for l in git(dst, 'status', '--porcelain').splitlines()}
    skipped, refused, ops, done = [], [], [], []
    for op, path in plan:
        if path in allow or any(path.startswith(p) for p in prefixes):
            skipped.append(path)
            continue
        target = dst / path
        current = norm(target.read_bytes()) if target.is_file() else None
        before = norm(blob(src, base, path))
        new = blob(src, head, path) if op == 'write' else None
        ported = current == norm(new)           # also true for a delete already applied
        if path in dirty:
            if ported:
                done.append((path, 'UNCOMMITTED in %s -- an unfinished port; commit it'
                             % dst.name))
            else:
                refused.append((path, 'uncommitted changes in %s' % dst.name))
            continue
        if ported:
            done.append((path, 'already ported'))
            continue
        if current != before and not a.force:
            if current == norm(blob(src, 'HEAD', path)):
                why = '%s already matches %s HEAD -- the range is stale' % (dst.name, src.name)
            else:
                why = '%s has its own edits (differs from %s at %s)' % (dst.name, src.name,
                                                                       base[:7])
            refused.append((path, why))
            continue
        ops.append((op, path, new))

    branch = git(dst, 'rev-parse', '--abbrev-ref', 'HEAD').strip()
    print('%s %s..%s  ->  %s (branch %s)' % (src.name, base[:7], head[:7], dst.name, branch))
    for op, path, _ in ops:
        print('  %-6s %s' % ('WRITE' if op == 'write' else 'DELETE', path))
    for path, why in done:
        print('  ok     %s  (%s)' % (path, why))
    for path in skipped:
        print('  skip   %s  (ALLOWed to differ)' % path)
    for path, why in refused:
        print('  REFUSE %s  -- %s' % (path, why))
    for op, path, new in ops:
        if path.endswith('RadArcheryRegistry.lua') and new and b'RadArchery.Debug = true' in new:
            print('  WARN   %s ports RadArchery.Debug = true' % path)

    if refused:
        print('\nNothing written: resolve the REFUSE lines (or --force the own-edits ones).')
        return 1
    if a.dry_run or not ops:
        print('\n%s.' % ('dry run, nothing written' if ops else 'nothing to port'))
        return 0
    for op, path, new in ops:
        target = dst / path
        if op == 'delete':
            target.unlink()
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(new)
    print('\n%d file(s) applied. Not committed -- run parity-audit.py, then commit.' % len(ops))
    return 0


if __name__ == '__main__':
    sys.exit(main())
