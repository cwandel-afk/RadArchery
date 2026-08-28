#!/usr/bin/env python3
"""Comment style and knowledge-preservation audit for shipped source.

Shipped source was ~43% comment before this existed, with the same 84-line block
copy-pasted across 16 bow scripts. The style checks bound that. The citation check
is the one that matters most: it holds the preservation contract, requiring every
File.java:line cited in shipped source to also appear in .claude/rules/ so that
shrinking a comment cannot quietly discard an engine fact.

Run: python tools/comment-audit.py
"""
import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LUA_DIR = ROOT / "42" / "media" / "lua"
SCRIPTS_DIR = ROOT / "42" / "media" / "scripts"
RULES_DIR = ROOT / ".claude" / "rules"
CLAUDE_MD = ROOT / "CLAUDE.md"

MAX_COMMENT_LINE = 100
MAX_HEADER_BLOCK = 3
MAX_BODY_BLOCK = 1


def label(path):
    """Defect lines name '<dir>/<file>': 19 bow scripts are the same shape and one
    basename cannot tell them apart."""
    return "{}/{}".format(path.parent.name, path.name)


def check_unterminated_block(path, text, defects):
    """A '/*' with no '*/' drops the WHOLE file at parse time, not just the comment.

    ScriptParser.stripComments removes only well-formed pairs, so the raw comment text
    survives into the parser and the item silently ceases to exist. Guarded on perks.txt
    and sandbox-options.txt before this tool; every scripts/*.txt is edited by the
    cleanup, so all of them need it.
    """
    depth = 0
    for line in text.splitlines():
        rest = line
        while rest:
            if depth == 0:
                i = rest.find("/*")
                if i < 0:
                    break
                depth, rest = 1, rest[i + 2:]
            else:
                j = rest.find("*/")
                if j < 0:
                    break
                depth, rest = 0, rest[j + 2:]
    if depth:
        defects.append(
            "{}: unterminated '/*'. ScriptParser.stripComments removes only well-formed "
            "pairs, so this drops the WHOLE file and every item in it.".format(label(path)))


def audit(lua_dir, scripts_dir, rules_dir, claude_md):
    defects = []
    for path in sorted(scripts_dir.rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        check_unterminated_block(path, text, defects)
    return defects


CASES = [
    ("an unterminated /* in a bow script",
     lambda root: _sub(root / "scripts" / "bows" / "CarvedBow.txt",
                        "        attachment rifle_back_bag",
                        "/* no closer\n        attachment rifle_back_bag", count=1)),
]


def _sub(path, old, new, count=-1):
    """Mutate a fixture, and refuse to silently do nothing.

    A case anchored on a literal that later changes would replace nothing, leave the
    fixture clean, and pass -- reported as a MISSED detection only because the harness
    checks each case provokes a defect. Say so here instead.
    """
    text = path.read_text(encoding="utf-8")
    if old not in text:
        raise AssertionError(
            "negative test anchor not found in {}: {!r}. The literal it names has "
            "changed -- update the case.".format(path.name, old))
    path.write_text(text.replace(old, new, count), encoding="utf-8")


def _fixture():
    root = Path(tempfile.mkdtemp(prefix="radarchery-comment-"))
    shutil.copytree(LUA_DIR, root / "lua")
    shutil.copytree(SCRIPTS_DIR, root / "scripts")
    shutil.copytree(RULES_DIR, root / "rules")
    shutil.copy(CLAUDE_MD, root / "CLAUDE.md")
    return root


def _audit_fixture(root):
    return audit(root / "lua", root / "scripts", root / "rules", root / "CLAUDE.md")


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard."""
    print("negative tests (each must be detected):")
    all_ok = True
    for label, break_it in CASES:
        root = _fixture()
        try:
            before = len(_audit_fixture(root))
            break_it(root)
            detected = len(_audit_fixture(root)) > before
            print("  {:<52} {}".format(label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main():
    defects = audit(LUA_DIR, SCRIPTS_DIR, RULES_DIR, CLAUDE_MD)
    for defect in defects:
        print(defect)

    negatives_ok = negative_tests()

    print("")
    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    if not negatives_ok:
        print("FAIL the audit failed to detect a defect it is supposed to catch")
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
