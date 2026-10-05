#!/usr/bin/env python3
"""Comment style and knowledge-preservation audit for shipped source.

Shipped source was ~43% comment before this existed, with the same 84-line block
copy-pasted across 16 bow scripts. The style checks bound that.

THREE SEVERITIES, AND ONLY ONE BLOCKS A RELEASE.

  script defects  -- BLOCKING. A malformed comment in a scripts/*.txt is not
                     untidiness: a stray `//` or an unpaired `/*` makes
                     ScriptParser drop the WHOLE file, so the items in it cease
                     to exist with nothing in console.txt.
  lua defects     -- advisory. A malformed Lua comment cannot break anything; it
                     is a cleanup worklist, and gating a release on it would
                     block every upload until the whole tree is done. Pass --all
                     to promote these to blocking once it is.
  citations       -- advisory. The rule pages routinely cite in bare shorthand
                     (`:16996` under a heading that named the class 26 lines
                     earlier), which this file cannot resolve without guessing --
                     and a wrong guess reports a fact as documented when it is
                     not, licensing the deletion of the only record of it.

`comment_blocks` -- and therefore every check built on it -- does not see a trailing inline
comment (`local x = 1 -- why`). Catching one needs a Lua string-literal scanner: '--' inside
a string literal is not a comment at all, and 42/media/lua/server/RadArcheryRecovery.lua:228
has one that such a scanner would misflag. Known limit, not an oversight.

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


def _java_last_index_of(buf, sub, from_index):
    """Python translation of java.lang.String.lastIndexOf(String, int).

    Java hard-codes a negative fromIndex to "not found" -- it is not a wrap-around
    slice bound the way a negative index is in Python. str.rfind's `end` argument
    instead means "the match must fit inside buf[:end]", which is the same
    restriction once `end` is set to `from_index + len(sub)`: the highest start
    index k with k <= from_index and buf[k:k+len(sub)] == sub is exactly the highest
    k with k + len(sub) <= from_index + len(sub). A from_index at or past the end of
    the string needs no special case: Python already clamps an out-of-range `end` to
    len(buf), which is Java's own clamp-to-length behaviour for lastIndexOf(str).
    """
    if from_index < 0:
        return -1
    return buf.rfind(sub, 0, from_index + len(sub))


def _blank_span(buf, lo, hi):
    """Blank a stripped span instead of deleting it, keeping every later character's
    line number equal to the original file's -- see _strip_block_comments."""
    return buf[:lo] + "".join(ch if ch == "\n" else " " for ch in buf[lo:hi]) + buf[hi:]


def _strip_block_comments(buf):
    """Faithful emulation of ScriptParser.stripComments (ScriptParser.java:52-86).

    The engine pairs comments from the LAST '*/' in the file backward to the nearest
    preceding '/*' -- the opposite direction from a naive left-to-right scan. That
    difference is not cosmetic: an opener with nothing after it to its right can
    still be the one left dangling once real pairs are resolved back-to-front, in
    shapes a forward scanner calls balanced (verified by hand against this function
    for both an opener stranded ahead of every real block and a closer deleted from
    a non-last block -- see the CASES below).

    Each resolved pair is blanked (chars -> ' ', '\\n' kept) rather than removed.
    Deleting would shift every later index the way Java's own StringBuilder.replace
    does, which this function would then have to track. Blanking needs no such
    bookkeeping: every lastIndexOf call below only ever searches at or before the
    `start` of the pair just resolved, which blanking never touches, so the two are
    behaviourally identical for this algorithm -- and blanking has the added benefit
    of leaving every surviving character's line number identical to the input's.
    """
    end = _java_last_index_of(buf, "*/", len(buf) - 1)
    while end != -1:
        start = _java_last_index_of(buf, "/*", end - 1)
        if start == -1:
            break
        inner_comment_end = _java_last_index_of(buf, "*/", end - 1)
        while inner_comment_end > start:
            inner_comment_start = start
            start = _java_last_index_of(buf, "/*", start - 2)
            if start == -1:
                break
            inner_comment_end = _java_last_index_of(buf, "*/", inner_comment_start - 2)
        if start == -1:
            break
        buf = _blank_span(buf, start, end + 2)
        end = _java_last_index_of(buf, "*/", start)
    return buf


def check_unterminated_block(path, stripped, defects):
    """A '/*' with no '*/' drops the WHOLE file at parse time, not just the comment.

    Consumes the output of _strip_block_comments and flags any '/*' that survives it
    -- that is exactly the opener stripComments could not pair, so the raw comment
    text reaches the parser and the item silently ceases to exist. Guarded on
    perks.txt and sandbox-options.txt before this tool; every scripts/*.txt is
    edited by the cleanup, so all of them need it.
    """
    i = stripped.find("/*")
    if i != -1:
        line = stripped.count("\n", 0, i) + 1
        defects.append(
            "{}:{}: unterminated '/*'. ScriptParser.stripComments (ScriptParser.java:"
            "52-86) could not pair it, so it drops the WHOLE file and every item in "
            "it.".format(label(path), line))


def check_no_line_comments(path, stripped, defects):
    """'//' is never a comment to ScriptParser -- it survives as literal text.

    Only '/* */' is stripped, so a '//' line corrupts the item it sits in. Consumes
    the already-masked text from _strip_block_comments -- the same back-to-front
    pairing ScriptParser itself uses -- so a '//' inside a well-formed block is
    harmless, stripped as part of that block rather than flagged here.
    """
    for n, line in enumerate(stripped.splitlines(), 1):
        if "//" in line:
            defects.append(
                "{}:{} uses a '//' comment. ScriptParser.stripComments strips only "
                "'/* */', so this survives as literal text and corrupts the item.".format(
                    label(path), n))


def comment_blocks(path, text):
    """Runs of consecutive comment lines, as (1-based start line, list of lines).

    Lua '--' and '--[[ ]]', PZ script '/* */'. A blank line between free-standing
    single-line comments ends a block; a line of code ends a block. A blank line INSIDE an
    open '--[[ ]]' or '/* */' span does NOT split it -- the span is tracked by depth, and a
    blank line only closes the current run when no span is open. Returned raw so both the
    length checks and the doc-reference check see the same segmentation.
    """
    lines = text.splitlines()
    flags = [False] * len(lines)

    if path.suffix == ".lua":
        depth, n = 0, 0
        while n < len(lines):
            stripped = lines[n].strip()
            if depth:
                flags[n] = True
                if "]]" in lines[n]:
                    depth = 0
            elif stripped.startswith("--[["):
                flags[n] = True
                if "]]" not in stripped[4:]:
                    depth = 1
            elif stripped.startswith("--"):
                flags[n] = True
            n += 1
    else:
        depth = 0
        for n, line in enumerate(lines):
            opens, closes = line.count("/*"), line.count("*/")
            if depth or opens:
                flags[n] = True
            depth = max(0, depth + opens - closes)

    blocks, cur, start = [], [], 0
    for n, line in enumerate(lines):
        if flags[n]:
            if not cur:
                start = n + 1
            cur.append(line)
        elif cur:
            blocks.append((start, cur))
            cur = []
    if cur:
        blocks.append((start, cur))
    return blocks


def check_line_length(path, blocks, defects):
    """Comments wrap at 100 columns. Anything longer belongs in a rule page."""
    for start, lines in blocks:
        for offset, line in enumerate(lines):
            if len(line) > MAX_COMMENT_LINE:
                defects.append(
                    "{}:{} comment line is {} chars (max {}).".format(
                        label(path), start + offset, len(line), MAX_COMMENT_LINE))


def check_block_length(path, blocks, defects):
    """One-line summaries only, except the file header.

    The header is the file's FIRST comment block, and only if it starts on line 1, 2 or 3 --
    every PZ script opens with 'module Base' then '{' before any content, so a .txt header
    comment legitimately begins on line 3. It gets 3 lines: purpose, then the rule pages
    covering it. Everything else gets one line, including a first block that starts later
    (a bow script with no leading comment) -- that block is not a header, it is just the
    first body block on offer, and is capped the same as any other. The escape valve for
    anything longer is a rule page.
    """
    for index, (start, lines) in enumerate(blocks):
        is_header = index == 0 and start <= 3
        cap = MAX_HEADER_BLOCK if is_header else MAX_BODY_BLOCK
        if len(lines) > cap:
            defects.append(
                "{}:{} {} comment block is {} lines (max {}). Migrate the content to a "
                "rule page and leave a one-line why.".format(
                    label(path), start, "header" if is_header else "body", len(lines), cap))


DOC_REF_WITH_PATH = re.compile(r"[\w./\\-]*[/\\]([\w-]+\.md)\b")


def check_doc_refs(path, blocks, defects):
    """Rule pages are cited by bare name -- 'loot.md', never '.claude/rules/loot.md'.

    Paths rot when a page moves and add nothing: the name is unique across the rules
    directory. Engine citations (HandWeapon.java:824) carry no separator and are unaffected.
    """
    for start, lines in blocks:
        for offset, line in enumerate(lines):
            for match in DOC_REF_WITH_PATH.finditer(line):
                defects.append(
                    "{}:{} references '{}' by path. Use the bare name '{}'.".format(
                        label(path), start + offset, match.group(0), match.group(1)))


CITE = re.compile(r"\b([A-Za-z][A-Za-z0-9_]*\.java):(\d+)(?:\s*-\s*(\d+))?")


def cited_ranges(paths):
    """Map 'File.java' -> list of (lo, hi) line ranges cited anywhere in `paths`."""
    ranges = {}
    for path in paths:
        text = path.read_text(encoding="utf-8", errors="replace")
        for match in CITE.finditer(text):
            lo = int(match.group(2))
            hi = int(match.group(3)) if match.group(3) else lo
            ranges.setdefault(match.group(1), []).append((lo, min(hi, lo + 400)))
    return ranges


def check_citations(lua_dir, scripts_dir, rules_dir, claude_md, warnings):
    """Engine citations in shipped source that no rule page appears to document.

    Comments shrink; rule pages persist and are what a later reader is handed. A citation
    that exists only in a comment is one shortening away from being lost, and the fact it
    anchors -- why a value is 0, why an overload is the wrong one -- is unrecoverable
    without re-deriving it from the decompile. Range-aware, so a comment citing :16996 is
    covered by a rule citing :16987-17002.

    ADVISORY, not a gate. A rule page that cites `:16996` in bare shorthand under a heading
    naming the class documents that fact perfectly well and is invisible here. Resolving the
    shorthand would mean guessing the class from the nearest preceding one, which is wrong on
    muscle-strain.md itself -- and a wrong guess reports a citation as COVERED, licensing the
    deletion of the only record of an engine fact. A false positive costs a minute; a false
    negative costs the fact.
    """
    documented = cited_ranges(sorted(rules_dir.glob("*.md")) + [claude_md])

    sources = sorted(lua_dir.rglob("*.lua")) + sorted(scripts_dir.rglob("*.txt"))
    for path in sources:
        text = path.read_text(encoding="utf-8", errors="replace")
        seen = set()
        for start, lines in comment_blocks(path, text):
            for offset, line in enumerate(lines):
                for match in CITE.finditer(line):
                    java, line_no = match.group(1), int(match.group(2))
                    if (java, line_no) in seen:
                        continue
                    seen.add((java, line_no))
                    covered = any(lo <= line_no <= hi
                                  for lo, hi in documented.get(java, ()))
                    if not covered:
                        warnings.append(
                            "{}:{} cites {}:{}, which no rule page documents. Migrate the "
                            "fact to a rule page before shortening this comment.".format(
                                label(path), start + offset, java, line_no))


def audit(lua_dir, scripts_dir, rules_dir, claude_md):
    """Returns (defects, warnings).

    A defect is a ("script" | "lua", message) pair. The scope is what the release
    gate reads: see the module docstring for why only "script" blocks.
    """
    defects, warnings = [], []
    paths = sorted(scripts_dir.rglob("*.txt")) + sorted(lua_dir.rglob("*.lua"))
    for path in paths:
        text = path.read_text(encoding="utf-8", errors="replace")
        found = []
        if path.suffix == ".txt":
            stripped = _strip_block_comments(text)
            check_unterminated_block(path, stripped, found)
            check_no_line_comments(path, stripped, found)
        blocks = comment_blocks(path, text)
        check_line_length(path, blocks, found)
        check_block_length(path, blocks, found)
        check_doc_refs(path, blocks, found)
        scope = "script" if path.suffix == ".txt" else "lua"
        defects.extend((scope, message) for message in found)
    check_citations(lua_dir, scripts_dir, rules_dir, claude_md, warnings)
    return defects, warnings


def _shape_b_non_last_closer_removed(root):
    """Shape B: a closer deleted from a comment block that is not the file's last.

    Two throwaway comments are injected here rather than reusing any of the file's
    own -- shipped comment content is exactly what Tasks 6-19 rewrite and delete, and
    an anchor built from it would start raising _sub's AssertionError partway through
    the plan (that already happened once to this file's first case). `module Base`
    and the back-attachment block are executing code no task in this plan touches.
    """
    path = root / "scripts" / "bows" / "Bow_Carved.txt"
    _sub(path, "module Base", "module Base\n/* synthetic-a */", count=1)
    _sub(path, "        attachment rifle_back_bag",
         "/* synthetic-b */\n        attachment rifle_back_bag", count=1)
    _sub(path, "/* synthetic-a */", "/* synthetic-a", count=1)


CASES = [
    ("an unterminated /* in a bow script",
     lambda root: _sub(root / "scripts" / "bows" / "Bow_Carved.txt",
                        "        attachment rifle_back_bag",
                        "/* no closer\n        attachment rifle_back_bag", count=1)),
    ("an unterminated /* before the first block",
     lambda root: _sub(root / "scripts" / "bows" / "Bow_Carved.txt",
                        "module Base", "/* no closer\nmodule Base", count=1)),
    ("a closer removed from a non-last block", _shape_b_non_last_closer_removed),
    ("a // comment in a bow script",
     lambda root: _sub(root / "scripts" / "bows" / "Bow_Carved.txt",
                        "item RadCarvedBow", "// a note\n    item RadCarvedBow", count=1)),
    ("a comment line over 100 characters",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\n    return amount\nend",
                       "\n-- " + "x" * 110 + "\n    return amount\nend", count=1)),
    ("a multi-line body comment",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\n    return amount\nend",
                       "\n-- one\n-- two\n    return amount\nend", count=1)),
    ("a doc reference written as a path",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\n    return amount\nend",
                       "\n-- see .claude/rules/muscle-strain.md\n    return amount\nend",
                       count=1)),
    ("an engine citation with no rule-page home",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\n    return amount\nend",
                       "\n-- see ZomboidNoSuch.java:4242\n    return amount\nend", count=1)),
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
    """Findings of EVERY severity, flattened -- a case must provoke one, gate or advisory."""
    defects, warnings = audit(root / "lua", root / "scripts", root / "rules", root / "CLAUDE.md")
    return [message for _, message in defects] + warnings


def negative_tests():
    """Every case must be DETECTED. A guard that cannot fail is not a guard.

    Detected means a defect string absent before the mutation is present after it --
    not merely that the total count rose. A raw-count comparison can be fooled: injecting
    an unmatched '/*' collapses comment_blocks' naive forward depth count into one giant
    block spanning everything up to the next real closer, so several pre-existing
    block-length defects merge into a single (longer) one and the total COUNT can drop
    even though the mutation is plainly caught (the unterminated '/*' defect, and the
    merged block's own now-worse length, both appear fresh). Set-difference sees both.

    Theoretical blind spot, never observed: if a mutation's defect string exactly
    matches one already in the baseline (e.g. an identically-shaped block elsewhere in
    the same file), set-difference reports MISSED even though the new defect is real.
    A case added in a file with many same-shaped blocks should check for this.
    """
    print("negative tests (each must be detected):")
    all_ok = True
    for case_label, break_it in CASES:
        root = _fixture()
        try:
            before = set(_audit_fixture(root))
            break_it(root)
            after = set(_audit_fixture(root))
            detected = bool(after - before)
            print("  {:<52} {}".format(case_label, "detected" if detected else "*** MISSED ***"))
            all_ok = all_ok and detected
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def scope_tests():
    """The scope split is what the release gate reads, so it is pinned like any check.

    Every other case asserts a defect is DETECTED. These two assert it lands in the right
    severity: a malformed scripts/*.txt must block a release, and a malformed .lua must not.
    Getting that backwards is silent in both directions -- a broken script ships, or every
    upload is blocked by untidiness.
    """
    print("scope tests (the release gate reads this split):")
    cases = [
        ("a // in a bow script blocks", "script",
         lambda root: _sub(root / "scripts" / "bows" / "Bow_Carved.txt",
                           "\titem RadCarvedBow", "// a note\n\titem RadCarvedBow", count=1)),
        ("a multi-line lua comment does not", "lua",
         lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                           "\n    return amount\nend",
                           "\n-- one\n-- two\n    return amount\nend", count=1)),
    ]
    all_ok = True
    for case_label, want, break_it in cases:
        root = _fixture()
        try:
            before = {(s, m) for s, m in audit(root / "lua", root / "scripts",
                                               root / "rules", root / "CLAUDE.md")[0]}
            break_it(root)
            after = {(s, m) for s, m in audit(root / "lua", root / "scripts",
                                              root / "rules", root / "CLAUDE.md")[0]}
            scopes = {s for s, _ in after - before}
            ok = scopes == {want}
            print("  {:<52} {}".format(
                case_label, "ok" if ok else "*** WRONG SCOPE {} ***".format(sorted(scopes))))
            all_ok = all_ok and ok
        finally:
            shutil.rmtree(root, ignore_errors=True)
    return all_ok


def main(argv=()):
    gate_all = "--all" in argv
    defects, warnings = audit(LUA_DIR, SCRIPTS_DIR, RULES_DIR, CLAUDE_MD)
    blocking = [m for scope, m in defects if gate_all or scope == "script"]
    advisory = [m for scope, m in defects if not gate_all and scope == "lua"]

    for message in blocking:
        print(message)
    if advisory:
        print("")
        print("--- advisory: {} lua comment defect(s), not blocking. Run /cleanup-comments, "
              "then --all to gate on them. ---".format(len(advisory)))
        for message in advisory:
            print(message)
    if warnings:
        print("")
        print("--- advisory: {} citation(s) with no rule-page home ---".format(len(warnings)))
        for warning in warnings:
            print(warning)

    negatives_ok = negative_tests()
    print("")
    scopes_ok = scope_tests()

    print("")
    if blocking:
        print("FAIL {} blocking defect(s)".format(len(blocking)))
        return 1
    if not negatives_ok:
        print("FAIL the audit failed to detect a defect it is supposed to catch")
        return 1
    if not scopes_ok:
        print("FAIL a defect landed in the wrong severity -- the release gate reads that split")
        return 1
    print("OK{}".format("" if not advisory else
                        " ({} advisory lua defect(s))".format(len(advisory))))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
