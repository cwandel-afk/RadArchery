#!/usr/bin/env python3
"""Has RadArchery drifted from its MP test twin?

Bow, model-attachment and animation fixes are developed in the sibling mod
RadArcheryMPTest, tested on a real MP server, and only then ported here. That
workflow has exactly one failure mode, and it is silent: the two trees drift, and
the NEXT bug fix gets developed against a stale baseline. It has already
happened. The muzzle-attachment fix was ported here for all 19 bows while
RadArcheryMPTest kept the broken offsets on 18 of them, so any bow other than
RadCompoundBowBlack would have been "tested" in MP with hits still being culled.

This walks both trees and fails on any file that differs, is missing from one
side, or is new on one side -- unless it is in ALLOW below, which is the explicit
list of files that are SUPPOSED to diverge and why.

Runs identically from either repo: it works out which twin it is sitting in and
compares against the other. If the sibling is not checked out, it skips cleanly
rather than failing, so a fresh clone of one mod alone is not a broken build.

Usage:  python tools/parity-audit.py
Exit 1 if the two trees have drifted outside the allowlist.
"""
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent

# The pair. Either may be the one we are running from.
TWINS = ('RadArchery', 'RadArcheryMPTest')

# Files that are MEANT to differ, with the reason. Anything not listed here is
# drift and fails the audit. Keep the reasons: the whole point of this table is
# that a future reader can tell "deliberately divergent" from "someone forgot to
# port it", which is not recoverable from the diff itself.
ALLOW = {
    'mod.info':
        "mod identity. The test build is name/id RadArcheryMPTest with its own "
        "modversion and a PRIVATE TEST BUILD description warning not to run it "
        "alongside RadArchery -- both define the same Base.* item IDs.",
    '42/mod.info':
        "same identity block for the build 42 folder.",
    'workshop.txt':
        "the Steam listing body. sync-workshop.ps1 copies it byte for byte to "
        "the Workshop folder root, so the two mods must describe themselves "
        "differently or the test build would advertise itself as the real one.",
    'tools/sync-workshop.ps1':
        "uploads to a DIFFERENT workshop item id. Porting this file between the "
        "twins would publish one mod over the other.",
    'preview.png':
        "the Steam listing thumbnail. sync-workshop.ps1 uploads it to a DIFFERENT "
        "workshop item id in each twin, so the two must look different or the test "
        "build would advertise itself with the real mod's art -- the same reason "
        "workshop.txt and sync-workshop.ps1 are already allowed.",
    '42/preview.png':
        "same thumbnail for the build 42 folder.",
    '.claude/settings.local.json':
        "per-machine Claude Code permissions, not mod content.",
    'CLAUDE.md':
        "the project guide Claude Code loads, not shipped mod content. It names this "
        "mod, its layout and its rule-page table, so the twin's copy describes the "
        "twin; mirroring it would make a disposable MP test harness claim to be the "
        "real mod. Deliberate since 2026-09-04.",
    '.claude/commands/verify-lua-standards.md':
        "re-verifies the radarchery-lua-standards skill against the installed jar -- "
        "Claude Code tooling, never loaded by the game. Added 2026-10-05 with the "
        "skill; it versions with this repo, where Lua is written, not with the MP "
        "test harness. An exact path, so a real difference in the shared pipeline "
        "commands still surfaces as drift.",
    'README.md':
        "mod identity. RadArchery became RadArchery Reforged on 2026-10-01 -- its own "
        "name, Workshop id 3811905927, version 2.0 and a new-games-only notice -- while "
        "the twin's README still names the original mod. Same reason as mod.info and "
        "workshop.txt: mirroring it would make the test harness describe the real mod.",
    '42/media/lua/client/RadArcheryAimProbe.lua':
        "TWIN ONLY, switched off. A throwaway diagnostic once shipped in the twin's "
        "Workshop item 3783042290, and Steam never deletes a removed file from "
        "subscribers, so every copy kept throwing. Shipping it again disabled "
        "overwrites the stale copy on every subscriber's next update (2026-10-05). "
        "RadArchery's Workshop item never carried it, so it does not belong here.",
}

# Whole subtrees that are meant to differ, matched by path prefix. Same contract as
# ALLOW -- keep the reason -- but for whole subtrees whose contents are not
# enumerable in advance. Matched with str.startswith, so a prefix need not end at a
# directory boundary: 'RELEASE-V' covers the root release notes. Use sparingly: a
# prefix hides every file beneath it forever, so it is only appropriate where
# NOTHING under the path can ever be mod content.
ALLOW_PREFIXES = {
    '.superpowers/':
        "gitignored local working state -- .superpowers/sdd/.gitignore is `*`, so NEITHER "
        "repo tracks a byte of it. These are per-session implementation ledgers belonging to "
        "whichever twin did the work (the twin still holds its own arrow-selection ledger), "
        "and they were burying real drift 37 lines deep. Never parity-check untracked "
        "scratch.",
    'docs/':
        "documentation of decisions, not shipped mod content. RadArchery's moved to "
        "the Obsidian vault on 2026-09-01 (see parity-allow-table.md), so this side "
        "is empty and the twin still carries its stale copies -- a disposable MP "
        "test harness needs no design history. Replaced the two narrower "
        "docs/superpowers/{specs,plans}/ prefixes, which no longer described either "
        "side. Note this hides the whole subtree: never put anything the game loads "
        "under docs/.",
    'planning/':
        "per-feature design and plan docs. Same move, same contract as docs/ above. "
        "New plans are written to the vault's `Planning/imp. plans/`, which is "
        "outside both repos, so neither twin will grow this directory back. The same "
        "warning applies: never put anything the game loads under here.",
    'omcp/':
        "a vendored copy of the Obsidian MCP server (tarball plus its unpacked dist), "
        "added alongside the 2026-09-01 doc move. Third-party tooling for authoring "
        "this repo's documentation, never loaded by the game and never ported: it was "
        "adding ~150 lines of drift and burying the per-file entries this audit exists "
        "to surface. Note the MCP is actually launched with `npx -y obsidian-mcp-server`, "
        "so nothing reads this directory.",
    '.claude/rules/':
        "topic rule pages -- Claude Code context injected when a matching file is "
        "touched, never loaded by the game. They document how the ENGINE behaves and "
        "what traps a change must avoid, which is authoring knowledge rather than mod "
        "content, and they version with whichever twin the work was done in. Added "
        "2026-09-04, when documenting the bow animation health check made the twin "
        "diverge by three doc files that carry nothing the game reads. Narrow on "
        "purpose: `.claude/` as a whole is NOT allowed, so a real settings or agent "
        "difference still surfaces as drift.",
    '.claude/skills/':
        "project skills -- Claude Code context loaded by description, never loaded by "
        "the game. Same contract as .claude/rules/: authoring knowledge (the first, "
        "radarchery-lua-standards, cites engine bytecode and ships its own probe "
        "script) that versions with the twin the work was done in. Added 2026-10-05. "
        "Narrow on purpose, like .claude/rules/: agents, commands and settings still "
        "surface as drift.",
    'RELEASE-V':
        "release notes -- a FILENAME prefix, not a directory, matching RELEASE-V1.md "
        "and friends at the repo root. They record what shipped, which is history "
        "rather than mod content, and they moved to the vault's `Releases/` in the "
        "same commit. The twin keeps its stale copies and neither side is loaded by "
        "the game.",
}


def allowed_reason(rel):
    """Why `rel` is permitted to differ, or None if it is drift."""
    if rel in ALLOW:
        return ALLOW[rel]
    for prefix, why in ALLOW_PREFIXES.items():
        if rel.startswith(prefix):
            return why
    return None

# Never compared: version control internals and build noise.
SKIP_DIRS = {'.git', '__pycache__', '.vscode', 'node_modules'}
SKIP_SUFFIX = {'.pyc', '.pyo'}


def sibling():
    """The other twin's path, or None if it is not checked out beside us."""
    for name in TWINS:
        if name != MOD.name:
            p = MOD.parent / name
            if p.is_dir():
                return p
    # MOD.name may be neither (a renamed clone); fall back to whichever exists.
    for name in TWINS:
        p = MOD.parent / name
        if p.is_dir() and p != MOD:
            return p
    return None


def walk(root):
    """Relative posix paths of every comparable file under root."""
    out = set()
    for p in root.rglob('*'):
        if not p.is_file():
            continue
        rel = p.relative_to(root)
        if any(part in SKIP_DIRS for part in rel.parts):
            continue
        if p.suffix.lower() in SKIP_SUFFIX:
            continue
        out.add(rel.as_posix())
    return out


def same(a, b):
    """True if the two files match.

    Text is compared with carriage returns stripped. Both repos are CRLF working
    trees with core.autocrlf on, but a file written by a tool that emits LF would
    otherwise read as drift on every single line while being byte-identical to
    git. Binary is compared exactly -- CR stripping a model or a texture would
    make genuinely different assets look equal.
    """
    da, db = a.read_bytes(), b.read_bytes()
    if da == db:
        return True
    if b'\0' in da[:8192] or b'\0' in db[:8192]:
        return False                      # binary: exact match or nothing
    return da.replace(b'\r\n', b'\n') == db.replace(b'\r\n', b'\n')


def main():
    other = sibling()
    if other is None:
        print("SKIP: no sibling twin checked out beside %s" % MOD)
        return 0

    print("comparing %s  <->  %s" % (MOD.name, other.name))

    mine, theirs = walk(MOD), walk(other)
    problems, allowed = [], []
    allowed_by_prefix = 0

    for rel in sorted(mine | theirs):
        in_a, in_b = rel in mine, rel in theirs
        if rel in ALLOW:
            allowed.append(rel)
            continue
        if allowed_reason(rel) is not None:
            allowed_by_prefix += 1
            continue
        if in_a and not in_b:
            problems.append(("ONLY IN %s" % MOD.name, rel,
                             "never ported to %s" % other.name))
        elif in_b and not in_a:
            problems.append(("ONLY IN %s" % other.name, rel,
                             "never ported to %s" % MOD.name))
        elif not same(MOD / rel, other / rel):
            problems.append(("DIFFERS", rel, "content drift"))

    print("\n=== intentionally divergent (%d) ===" % (len(allowed) + allowed_by_prefix))
    for rel in allowed:
        print("  %-32s %s" % (rel, ALLOW[rel]))
    # Prefixes collapse to one line each. Listing every file under them would bury the
    # per-file entries above, which are the ones a reader actually has to weigh.
    for prefix, why in ALLOW_PREFIXES.items():
        n = sum(1 for r in (mine | theirs) if r.startswith(prefix))
        print("  %-32s %s" % ("%s (%d files)" % (prefix, n), why))

    every = mine | theirs
    missing_allow = [r for r in ALLOW if r not in every]
    # A prefix earns its place only while something is actually under it; an empty
    # one is a standing exemption for files nobody has written, which is exactly the
    # kind of silent hole this audit exists to close.
    missing_allow += ["%s (prefix)" % p for p in ALLOW_PREFIXES
                      if not any(r.startswith(p) for r in every)]
    if missing_allow:
        print("\n=== stale allowlist entries (%d) ===" % len(missing_allow))
        for rel in missing_allow:
            print("  %s no longer exists in either twin -- drop it from ALLOW" % rel)

    print("\n=== DRIFT (%d) ===" % len(problems))
    for kind, rel, why in problems:
        print("  %-22s %-52s %s" % (kind, rel, why))
    if not problems:
        print("  (none -- the twins are aligned)")
    else:
        print("\nPort the file, or add it to ALLOW in this script with the reason "
              "it is supposed to differ.")
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
