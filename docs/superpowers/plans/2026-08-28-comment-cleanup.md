# Comment Cleanup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Cut shipped source from ~43% comment to a one-line-summary style, migrating every engine fact into `.claude/rules/` first, and gate the result at Workshop-upload time.

**Architecture:** Build `tools/comment-audit.py` first — its unterminated-`/*` check is the safety net for every later `.txt` edit, and its citation check produces the exact migration worklist. Then collapse the 16× duplicated bow comment, then work the remaining files in batches grouped by destination rule page. Wire the audit into `sync-workshop.ps1` last, once it is green.

**Tech Stack:** Python 3 (audits, stdlib only — no third-party imports anywhere in `tools/`), Lua 5.1 / Kahlua (shipped code), PowerShell (release staging), PZ script `.txt` format.

**Spec:** `docs/superpowers/specs/2026-08-28-comment-cleanup-design.md`

## Global Constraints

- **No behavioural change.** Not one line of executing code may change. Comments, `.claude/rules/*.md`, `CLAUDE.md`, `tools/comment-audit.py`, `.claude/commands/`, and `tools/sync-workshop.ps1`'s new gate are the only permitted edits. This is what makes the existing audit suite a sufficient regression check.
- **Comment line limit:** 100 characters, counted on the whole physical line including the `--` or leading `*`.
- **Block limits:** file-header comment block ≤ 3 lines; every other comment block ≤ 1 line.
- **Doc references use bare file names.** `loot.md`, never `.claude/rules/loot.md`.
- **Preservation contract, tiered.** Engine facts, `File.java:line` citations, measured numbers and "why we did NOT do X" notes must land in a rule page *before* the comment is deleted. Content already in a rule page is deleted with no migration. Narration and restatement are deleted outright.
- **Audit convention:** `audit(...) -> list[str]` of defect strings taking paths as arguments so it can run against a fixture; module-level `CASES` of `(label, mutation)`; `_sub()` that raises on a missing anchor; `negative_tests()`; `main()` returning 0/1. Copy the shape of `tools/bow-reload-audit.py`.
- **Every new check ships with a negative-test case in `CASES`.** A guard that cannot fail is not a guard.
- **`.claude/rules/*.md` pages need YAML frontmatter with a `paths:` list** or they never load.
- **Never reference or copy from the GaelGunStore mod.**
- Ground engine claims in the decompile at `~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid` or the jar via `javap`, and cite `File.java:line`.

## Expected red period

`check_citations` (Task 6) fails from the moment it is written until Task 19 completes — it reports the ~61-citation migration backlog, which *is* the worklist for Tasks 10–19. `python tools/comment-audit.py` is therefore expected to exit 1 through that stretch. Each batch task's exit criterion is that the gap count drops by the citations it migrated and no other check regresses. The release gate is wired only in Task 21, after it is green.

---

### Task 1: Audit skeleton, fixture harness, and the unterminated-`/*` check

The `.txt` safety net. It exists before anything edits a `.txt` file, because an unterminated `/*` does not corrupt one comment — `ScriptParser` drops the **whole file**, and for a bow script that means the item silently ceases to exist. Today this guard runs only on `perks.txt` and `sandbox-options.txt`.

**Files:**
- Create: `tools/comment-audit.py`

**Interfaces:**
- Consumes: nothing.
- Produces: `audit(lua_dir, scripts_dir, rules_dir, claude_md) -> list[str]`; `CASES: list[tuple[str, Callable[[Path], None]]]`; `_sub(path, old, new)`; `_fixture() -> Path`; `negative_tests() -> bool`; `main() -> int`; constants `MAX_COMMENT_LINE = 100`, `MAX_HEADER_BLOCK = 3`, `MAX_BODY_BLOCK = 1`.

- [ ] **Step 1: Write the audit skeleton with the first check and its negative case**

```python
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
            "pairs, so this drops the WHOLE file and every item in it.".format(path.name))


def audit(lua_dir, scripts_dir, rules_dir, claude_md):
    defects = []
    for path in sorted(scripts_dir.rglob("*.txt")):
        text = path.read_text(encoding="utf-8", errors="replace")
        check_unterminated_block(path, text, defects)
    return defects


CASES = [
    ("an unterminated /* in a bow script",
     lambda root: _sub(root / "scripts" / "bows" / "CarvedBow.txt", "*/", "", count=1)),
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
```

Note `negative_tests()` compares defect counts rather than requiring a clean fixture, because the real tree is legitimately dirty during Tasks 6–19.

- [ ] **Step 2: Run it and verify the negative case is detected**

Run: `python tools/comment-audit.py`
Expected: `an unterminated /* in a bow script    detected`, then `OK`.

If it prints `*** MISSED ***`, the check is wrong — fix it before continuing. If real defects print, a `.txt` file already has an unterminated `/*`; report that before changing anything.

- [ ] **Step 3: Commit**

```bash
git add tools/comment-audit.py
git commit -m "feat(radarchery): comment-audit.py with the unterminated-/* guard

Extends to all 34 scripts/*.txt the guard that ran only on perks.txt and
sandbox-options.txt. An unterminated /* drops the WHOLE file, so a bow
script would lose every item in it silently.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 2: Reject `//` comments in `scripts/*.txt`

**Files:**
- Modify: `tools/comment-audit.py`

**Interfaces:**
- Consumes: `audit`, `CASES`, `_sub` from Task 1.
- Produces: `check_no_line_comments(path, text, defects)`.

- [ ] **Step 1: Add the check and its negative case**

```python
def check_no_line_comments(path, text, defects):
    """'//' is never a comment to ScriptParser -- it survives as literal text.

    Only '/* */' is stripped, so a '//' line corrupts the item it sits in. Block-comment
    bodies are masked first: '//' inside one is harmless, stripped as part of the block.
    """
    masked = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
    for n, line in enumerate(masked.splitlines(), 1):
        if "//" in line:
            defects.append(
                "{}:{} uses a '//' comment. ScriptParser.stripComments strips only "
                "'/* */', so this survives as literal text and corrupts the item.".format(
                    path.name, n))
```

Call it from `audit()` in the `scripts_dir` loop, directly after `check_unterminated_block`. Add to `CASES`:

```python
    ("a // comment in a bow script",
     lambda root: _sub(root / "scripts" / "bows" / "CarvedBow.txt",
                       "item CarvedBow", "// a note\n    item CarvedBow", count=1)),
```

- [ ] **Step 2: Run and verify both cases detect**

Run: `python tools/comment-audit.py`
Expected: both cases `detected`, then `OK`.

- [ ] **Step 3: Commit**

```bash
git add tools/comment-audit.py
git commit -m "feat(radarchery): reject // comments in every scripts/*.txt

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 3: Comment block extraction and the 100-character line check

**Files:**
- Modify: `tools/comment-audit.py`

**Interfaces:**
- Consumes: `audit`, `CASES`, `_sub`.
- Produces: `comment_blocks(path, text) -> list[tuple[int, list[str]]]` returning `(start_line, lines)` for each run of consecutive comment lines, dispatching on suffix (`.lua` → `--` and `--[[ ]]`, `.txt` → `/* */`); `check_line_length(path, blocks, defects)`.

- [ ] **Step 1: Add block extraction, the check, and its negative case**

```python
def comment_blocks(path, text):
    """Runs of consecutive comment lines, as (1-based start line, list of lines).

    Lua '--' and '--[[ ]]', PZ script '/* */'. A blank line ends a block; a line of code
    ends a block. Returned raw so both the length checks and the doc-reference check see
    the same segmentation.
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
                        path.name, start + offset, len(line), MAX_COMMENT_LINE))
```

In `audit()`, build `blocks = comment_blocks(path, text)` once per file and pass it to every block-based check. Extend the loop to cover `lua_dir.rglob("*.lua")` as well as `scripts_dir.rglob("*.txt")`, with the `.txt`-only checks guarded on suffix. Add to `CASES`:

```python
    ("a comment line over 100 characters",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\nreturn", "\n-- " + "x" * 110 + "\nreturn", count=1)),
```

- [ ] **Step 2: Run and inspect the real backlog**

Run: `python tools/comment-audit.py`
Expected: all three cases `detected`. Roughly 13 real line-length defects print — that is the true backlog and it is fixed in Tasks 8–19, not here.

- [ ] **Step 3: Commit**

```bash
git add tools/comment-audit.py
git commit -m "feat(radarchery): comment block extraction and the 100-char line check

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 4: Block length check — header ≤ 3 lines, body ≤ 1

**Files:**
- Modify: `tools/comment-audit.py`

**Interfaces:**
- Consumes: `comment_blocks`, `MAX_HEADER_BLOCK`, `MAX_BODY_BLOCK`.
- Produces: `check_block_length(path, blocks, defects)`.

- [ ] **Step 1: Add the check and its negative case**

```python
def check_block_length(path, blocks, defects):
    """One-line summaries only, except the file header.

    The header is the block starting on line 1 (or line 2, after a shebang or a
    'module Base' opener) and gets 3 lines: purpose, then the rule pages covering it.
    Everything else gets one line. The escape valve for anything longer is a rule page.
    """
    for index, (start, lines) in enumerate(blocks):
        is_header = index == 0 and start <= 2
        cap = MAX_HEADER_BLOCK if is_header else MAX_BODY_BLOCK
        if len(lines) > cap:
            defects.append(
                "{}:{} {} comment block is {} lines (max {}). Migrate the content to a "
                "rule page and leave a one-line why.".format(
                    path.name, start, "header" if is_header else "body", len(lines), cap))
```

Call it alongside `check_line_length`. Add to `CASES`:

```python
    ("a multi-line body comment",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\nreturn", "\n-- one\n-- two\nreturn", count=1)),
```

- [ ] **Step 2: Run and confirm the backlog is the expected size**

Run: `python tools/comment-audit.py`
Expected: all four cases `detected`, and a large real backlog — this is the check that reports the 91-line, 87-line and 63-line headers.

- [ ] **Step 3: Commit**

```bash
git add tools/comment-audit.py
git commit -m "feat(radarchery): block length check -- header 3 lines, body 1

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 5: Doc references must be bare file names

**Files:**
- Modify: `tools/comment-audit.py`

**Interfaces:**
- Consumes: `comment_blocks`.
- Produces: `check_doc_refs(path, blocks, defects)`.

- [ ] **Step 1: Add the check and its negative case**

```python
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
                        path.name, start + offset, match.group(0), match.group(1)))
```

Add to `CASES`:

```python
    ("a doc reference written as a path",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\nreturn", "\n-- see .claude/rules/muscle-strain.md\nreturn", count=1)),
```

- [ ] **Step 2: Run and verify**

Run: `python tools/comment-audit.py`
Expected: all five cases `detected`.

- [ ] **Step 3: Commit**

```bash
git add tools/comment-audit.py
git commit -m "feat(radarchery): require bare file names for doc references

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 6: Citation preservation — the gate that holds the contract

This is the check the whole design rests on. It will **fail** from here until Task 19, reporting the migration backlog. That is intended; see "Expected red period".

**Files:**
- Modify: `tools/comment-audit.py`

**Interfaces:**
- Consumes: `comment_blocks`, `audit`.
- Produces: `CITE` regex; `cited_ranges(paths) -> dict[str, list[tuple[int, int]]]`; `check_citations(lua_dir, scripts_dir, rules_dir, claude_md, defects)`.

- [ ] **Step 1: Add the check and its negative case**

```python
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


def check_citations(lua_dir, scripts_dir, rules_dir, claude_md, defects):
    """Every engine citation in shipped source must also live in the rules.

    Comments shrink; rule pages persist and are what a later reader is handed. A citation
    that exists only in a comment is one shortening away from being lost, and the fact it
    anchors -- why a value is 0, why an overload is the wrong one -- is unrecoverable
    without re-deriving it from the decompile. Range-aware, so a comment citing :16996 is
    covered by a rule citing :16987-17002.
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
                        defects.append(
                            "{}:{} cites {}:{}, which no rule page documents. Migrate the "
                            "fact to a rule page before shortening this comment.".format(
                                path.name, start + offset, java, line_no))
```

Call `check_citations(...)` from `audit()` once, after the per-file loop. Add to `CASES`:

```python
    ("an engine citation with no rule-page home",
     lambda root: _sub(root / "lua" / "shared" / "RadArcheryStrain.lua",
                       "\nreturn", "\n-- see ZomboidNoSuch.java:4242\nreturn", count=1)),
```

- [ ] **Step 2: Run and capture the backlog**

Run: `python tools/comment-audit.py`
Expected: all six cases `detected`. Around 61 citation defects print. **Save that list** — it is the worklist for Tasks 10–19.

- [ ] **Step 3: Commit**

```bash
git add tools/comment-audit.py
git commit -m "feat(radarchery): citation preservation gate

Requires every File.java:line cited in shipped source to also appear in
.claude/rules/ or CLAUDE.md, range-aware. Turns the preservation contract
from a promise into a check. Fails until the migration completes.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 7: Migrate `MaxHitCount` into `mod-inventory.md`

The one fact in the duplicated bow block with no home. It must land before Task 8 deletes 16 copies of it.

**Files:**
- Modify: `.claude/rules/mod-inventory.md`

**Interfaces:**
- Consumes: `check_citations` from Task 6.
- Produces: rule-page coverage for `HandWeapon.java:62` and `CombatManager.java:2310`.

- [ ] **Step 1: Read the source block**

Run: `sed -n '/ONE ZOMBIE PER ARROW/,/\*\//p' 42/media/scripts/bows/CompoundBowBlack.txt`

- [ ] **Step 2: Add a section to `mod-inventory.md`**

Add under the existing cross-cutting invariants, preserving every citation and number from the block — `MaxHitCount = 1`, the engine default of 1000 at `HandWeapon.java:62` (confirmed in the shipped jar, not only the decompile), and `CombatManager.calculateHitInfoList` reading it into `maxHit` at `:2310`. State why one-zombie-per-arrow is deliberate: an arrow is recovered from the body it lodges in, so a shot passing through several would owe more arrows than it spent.

Do not paraphrase a citation you have not confirmed. If a line number in the comment does not match the decompile, verify against the jar with `javap -c -cp projectzomboid.jar zombie.characters.WeaponType` before writing it down.

- [ ] **Step 3: Verify those citations are now covered**

Run: `python tools/comment-audit.py 2>&1 | grep -c "HandWeapon.java:62"`
Expected: `0`.

- [ ] **Step 4: Commit**

```bash
git add .claude/rules/mod-inventory.md
git commit -m "docs(radarchery): document MaxHitCount before deleting its 16 copies

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 8: Collapse the 19 bow scripts

**Files:**
- Modify: all 19 of `42/media/scripts/bows/*.txt`

**Interfaces:**
- Consumes: `mod-inventory.md` coverage from Task 7.
- Produces: the header shape every later `.txt` task follows.

- [ ] **Step 1: Confirm all five blocks have a home**

Run: `python tools/comment-audit.py 2>&1 | grep "scripts.bows" | grep cites`
Expected: no output. If any line prints, migrate that citation before deleting anything.

- [ ] **Step 2: Replace the five blocks in each file with a header**

Delete all five blocks. Add one header block of at most 3 lines at the top of each file:

```
/* Compound bow, black. Stats and invariants: mod-inventory.md,
   muzzle-attachment.md, bow-back-attachment.md, muscle-strain.md */
```

Adjust the first line per bow (`Crude carved bow.`, `Compound bow, heavy pink.` and so on) and drop rule names a given bow does not use. Carved bows carry a subset of the blocks; give them the subset of pointers.

Keep any *one-line* comment that states a non-obvious why and is not covered by a rule page. Do not invent new ones.

- [ ] **Step 3: Verify nothing broke**

```bash
python tools/comment-audit.py 2>&1 | grep "scripts.bows"    # expect: no output
python tools/archery-skill-audit.py
python tools/muzzle-attachment-audit.py
python tools/bow-repair-audit.py
python tools/bow-reload-audit.py
python tools/bow-strain-audit.py
python tools/icon-audit.py
python tools/item-tag-audit.py
```

Expected: every audit prints `OK`. `bow-strain-audit.py` proves `StrainModifier = 0` survived on all 19; `muzzle-attachment-audit.py` proves the muzzle block is intact.

- [ ] **Step 4: Confirm no executing line changed**

Run: `git diff -U0 -- 42/media/scripts/bows/ | grep -E '^[+-]' | grep -vE '^[+-]{3}' | grep -vE '^\-\s*(/\*|\*|.*\*/)' | grep -vE '^\+\s*(/\*|\s)'`
Expected: no output. Any line printed is a code change and must be reverted.

- [ ] **Step 5: Commit**

```bash
git add 42/media/scripts/bows/
git commit -m "refactor(radarchery): collapse the 16x duplicated bow comment block

Five blocks, 84 lines, copy-pasted across 16 compound bows and a subset
across the 3 carved. All five facts live in rule pages; each file keeps a
2-line header pointing at them. ~1,300 lines removed, no script field
touched.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 9: The remaining 14 non-recipe `.txt` files

**Files:**
- Modify: `42/media/scripts/ammo/*.txt` (9), `models/RadArcheryModels.txt`, `sounds/radarchery_sounds.txt`, `literature/RadArcheryBooks.txt`, `quivers/LeatherQuiver.txt`, `quivers/RadArcheryQuiverArrows.txt`

**Interfaces:**
- Consumes: the header shape from Task 8.
- Produces: `.txt` cleanup complete except the 5 recipe/fixing files in Task 19.

- [ ] **Step 1: Migrate any homeless citation first**

Run: `python tools/comment-audit.py 2>&1 | grep -E "ammo/|models|sounds|literature|quivers" | grep cites`

For each line, add the fact to the rule page named in the table below, then re-run until the grep is empty.

| File group | Rule page |
|---|---|
| `ammo/*.txt` | `ammo-types.md`, `arrow-crafting.md` |
| `models/`, `sounds/` | `models-and-icons.md`, `animation-clips.md` |
| `literature/` | `archery-skill-xp.md` |
| `quivers/` | `quiver.md` — **created in Task 12**; if this task runs first, create the page here with frontmatter and the migration, and Task 12 extends it |

- [ ] **Step 2: Apply the tiered contract to each file**

Reduce each to a ≤3-line header plus one-line whys. `RadArcheryTracerRegistrars.txt` keeps a one-liner recording that a missing registrar is a **hard crash on fire**, pointing at `ammo-types.md` — that consequence is severe enough to belong at the point of edit.

- [ ] **Step 3: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep -E "ammo/|models|sounds|literature|quivers"   # expect: none
python tools/tracer-config-audit.py
python tools/nocked-arrow-audit.py
python tools/quiver-audit.py
python tools/skillbook-audit.py
python tools/icon-audit.py
python tools/anim-audit.py
```

Expected: all `OK`.

- [ ] **Step 4: Commit**

```bash
git add 42/media/scripts/ .claude/rules/
git commit -m "refactor(radarchery): shrink ammo, model, sound, book and quiver script comments

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 10: New rule page `deployment-split.md`

Restated in 14 Lua files and already duplicated across 7 rule pages. One page; the others link to it.

**Files:**
- Create: `.claude/rules/deployment-split.md`
- Modify: `archery-skill-xp.md`, `arrow-nocking.md`, `arrow-recovery.md`, `models-and-icons.md`, `muscle-strain.md`, `muzzle-attachment.md`, `muzzle-flash.md`

**Interfaces:**
- Consumes: nothing.
- Produces: `[[deployment-split]]`, linkable from every later batch.

- [ ] **Step 1: Write the page**

Frontmatter listing the paths that should load it:

```markdown
---
paths:
  - "42/media/lua/client/**"
  - "42/media/lua/server/**"
  - "42/media/lua/shared/**"
---

# Where code runs — single player, MP client, MP server
```

Cover, with citations carried from the source comments: the three-column table (applies locally / sends command / notes); that `lua/client` is loaded on a dedicated server with `onlyChecksum = true` and **never executes** (`GameServer.java:1453`); that `lua/server` runs in all three deployments (`GameLoadingState.java:150`, `GameServer.java:1454`), hence the `isServer()` guards; that `sendClientCommand` **loops back in single player** via `SinglePlayerClient` → `SinglePlayerServer` (`SinglePlayerServer.java:198`), which is why a client must not send in SP *and* why the server handler guards anyway; that `isClient()` returns `GameClient.client` verbatim (`LuaManager.java:3921-3934`) and means "there is a server to tell", which is the distinction `awardRunsHere()` and `recoveryRunsHere()` are built on; and that four arguments selects the player-aware `sendClientCommand` overload (`LuaManager.java:7592` vs `:7613`).

- [ ] **Step 2: Replace the 7 duplicated sections with links**

In each of the seven pages, cut the deployment table down to its feature-specific rows and add `See [[deployment-split]] for why each column is what it is.` Keep anything genuinely specific to that feature — `muscle-strain.md`'s note that the two `BodyDamage` copies are not summed stays there.

- [ ] **Step 3: Verify**

```bash
python tools/comment-audit.py 2>&1 | tail -3
grep -c "deployment-split" .claude/rules/*.md
```

Expected: the citation backlog is smaller than before; seven pages link the new one.

- [ ] **Step 4: Commit**

```bash
git add .claude/rules/
git commit -m "docs(radarchery): consolidate the deployment split into one rule page

Restated in 14 Lua files and duplicated across 7 rule pages.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 11: New rule page `kahlua-lua-api.md`

Touches 16 Lua files, 8 rule pages and CLAUDE.md.

**Files:**
- Create: `.claude/rules/kahlua-lua-api.md`
- Modify: `CLAUDE.md` (point its one-liner at the page)

**Interfaces:**
- Consumes: nothing.
- Produces: `[[kahlua-lua-api]]`.

- [ ] **Step 1: Write the page**

Frontmatter matching Task 10's paths. Cover: Lua is 5.1 (Kahlua); **same-arity Java overloads are picked silently and wrongly** — the mod has lost a release to this twice, so record both instances; the four-argument `sendClientCommand` overload (`LuaManager.java:7592` vs `:7613`); `isClient()` vs `isLocalPlayer()` vs `isServer()`; that `BodyPartType.FromString` returns the `MAX` sentinel rather than nil for an unknown name (`BodyPartType.java:254-256`), so a typo lands the effect nowhere instead of throwing; and the standing rule that **guarding an engine call with `if fn then`** converts a missing method into a silent no-op that reports success — the failure class this codebase is designed against.

- [ ] **Step 2: Point CLAUDE.md's existing one-liner at the page**

Keep the Kahlua bullet in the Conventions list; append `See kahlua-lua-api.md.` Add a row to the detailed-rules table.

- [ ] **Step 3: Verify**

Run: `python tools/comment-audit.py 2>&1 | tail -3`
Expected: backlog smaller again.

- [ ] **Step 4: Commit**

```bash
git add .claude/rules/kahlua-lua-api.md CLAUDE.md
git commit -m "docs(radarchery): consolidate Kahlua and engine-API traps into one rule page

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 12: New rule page `quiver.md`, and the quiver batch

231 comment lines with no rule page — the largest single body of undocumented knowledge in the mod.

**Files:**
- Create: `.claude/rules/quiver.md` (or extend it, if Task 9 created it)
- Modify: `42/media/lua/server/RadArcheryQuiver.lua`, `42/media/lua/shared/RadArcheryQuiverStow.lua`, `42/media/lua/client/RadArcheryQuiverDisplay.lua`, `42/media/lua/shared/RadArcheryQuiverLocation.lua`
- Modify: `CLAUDE.md` (detailed-rules table row)

**Interfaces:**
- Consumes: `[[deployment-split]]`, `[[kahlua-lua-api]]`.
- Produces: `[[quiver]]`.

- [ ] **Step 1: Read all four files' comments in full before writing anything**

```bash
for f in 42/media/lua/server/RadArcheryQuiver.lua \
         42/media/lua/shared/RadArcheryQuiverStow.lua \
         42/media/lua/client/RadArcheryQuiverDisplay.lua \
         42/media/lua/shared/RadArcheryQuiverLocation.lua; do echo "=== $f"; cat "$f"; done
```

- [ ] **Step 2: Write `quiver.md`**

Frontmatter listing the four Lua paths plus `42/media/scripts/quivers/**`. Structure it like the existing pages: what the feature is, the engine facts with citations, then a **Traps** section, then an **Audits** section naming `tools/quiver-audit.py` and `luajit tools/quiver-prop-test.lua`.

Carry across, at minimum: the seven arrow-bundle props and which count shows which; the attach-bone requirement that `quiver-audit.py` enforces (every clothing item names the same bone); that the audit checks each clothing item is **reachable**, not merely present; and the `SyncClothingPacket` citations (`:202`, `:231`) that currently appear only in these comments.

Record in a History note that quivers were cut before v1 and the Leather Quiver added 2026-08-19 is a **rebuild**, cross-linking `[[memory-project-history]]`.

- [ ] **Step 3: Reduce the four files**

Each gets a ≤3-line header pointing at `quiver.md` plus one-line whys.

- [ ] **Step 4: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep -i quiver     # expect: no output
python tools/quiver-audit.py
luajit tools/quiver-prop-test.lua
```

Expected: `OK` from both.

- [ ] **Step 5: Confirm no executing line changed**

Run: `git diff -U0 -- 42/media/lua/ | grep -E '^[+-]' | grep -vE '^[+-]{3}' | grep -vE "^[+-]\s*--"`
Expected: no output.

- [ ] **Step 6: Commit**

```bash
git add .claude/rules/quiver.md CLAUDE.md 42/media/lua/
git commit -m "docs(radarchery): quiver.md, and shrink the four quiver handlers

231 comment lines of quiver knowledge had no rule page.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 13: Strain batch

**Files:**
- Modify: `42/media/lua/client/RadArcheryStrainShot.lua`, `42/media/lua/server/RadArcheryStrainCommand.lua`, `42/media/lua/shared/RadArcheryStrain.lua`
- Modify: `.claude/rules/muscle-strain.md`

**Interfaces:**
- Consumes: `[[deployment-split]]`, `[[kahlua-lua-api]]`.
- Produces: nothing later tasks depend on.

- [ ] **Step 1: List this batch's homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep -E "RadArcheryStrain" | grep cites`

- [ ] **Step 2: Migrate each into `muscle-strain.md`**

`BodyDamage.java:2115` (the early return for non-local players on a client), `IsoGameCharacter.java:16996`/`:16998` (the `if (value != 0.0F)` guard) and any others the grep reports. Put them where the page already discusses that mechanism rather than appending a new section.

- [ ] **Step 3: Reduce the three files**

`RadArcheryStrainShot.lua`'s 23-line "WHERE THE STRAIN IS APPLIED" block is fully covered by `deployment-split.md` plus `muscle-strain.md`'s own table — delete it, leaving the header pointer. Keep a one-liner on the `isDoShove` absence, since three sibling handlers carry that guard and its absence here otherwise reads as an omission:

```lua
-- No isDoShove guard: a shove never plays the release clip, so the edge never arms.
```

- [ ] **Step 4: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep RadArcheryStrain    # expect: no output
python tools/bow-strain-audit.py
luajit tools/bow-strain-test.lua
```

Expected: `OK`. `bow-strain-audit.py` checks both handlers reference the shared command constants rather than literals — proof the constants survived.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/ .claude/rules/muscle-strain.md
git commit -m "refactor(radarchery): shrink the strain handlers to one-line whys

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 14: Prone batch

**Files:**
- Modify: `42/media/lua/client/RadArcheryProneBlock.lua`, `42/media/lua/server/RadArcheryProneCommand.lua`, `42/media/lua/shared/RadArcheryProne.lua`
- Modify: `.claude/rules/lethal-stealth.md`

**Interfaces:**
- Consumes: `[[deployment-split]]`.
- Produces: nothing later tasks depend on.

- [ ] **Step 1: List homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep -E "RadArcheryProne" | grep cites`

- [ ] **Step 2: Migrate into `lethal-stealth.md`**

Including any `IsoGameCharacter.java:3718`/`:3770`/`:3814`/`:3823` citations the grep reports.

- [ ] **Step 3: Reduce the three files, keeping two one-liners intact in meaning**

`prone-audit.py` pins the *shape* of the `proneResync` writes and of the call site. Do not touch the code. Keep one line on each write, because the audit's own rule page records that a reader who knows only the first reason will think a change-guard is safe:

```lua
-- Unconditional: setVariable has no resend, and the server's copy drifts independently.
```

```lua
-- Value-guarded repair: only ever adds writes, never suppresses the heartbeat above.
```

- [ ] **Step 4: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep RadArcheryProne    # expect: no output
python tools/prone-audit.py
luajit tools/prone-test.lua
python tools/anim-var-sync-audit.py
```

Expected: `OK` from all three. `prone-test.lua` proves the integration is still inert without Lethal Stealth.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/ .claude/rules/lethal-stealth.md
git commit -m "refactor(radarchery): shrink the prone handlers

Keeps a one-liner on each proneResync write -- they bound different things
and have opposite failure modes.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 15: Nocking batch

**Files:**
- Modify: `42/media/lua/shared/TimedActions/RadArcheryNockAction.lua`, `42/media/lua/shared/TimedActions/RadArcheryUnnockAction.lua`, `42/media/lua/shared/RadArcheryUnnock.lua`, `42/media/lua/shared/RadArcheryRack.lua`, `42/media/lua/client/RadArcheryArrowSelect.lua`
- Modify: `.claude/rules/arrow-nocking.md`, `.claude/rules/reload-speed.md`

**Interfaces:**
- Consumes: `[[deployment-split]]`, `[[kahlua-lua-api]]`.
- Produces: nothing later tasks depend on.

- [ ] **Step 1: List homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep -E "NockAction|Unnock|Rack|ArrowSelect" | grep cites`

- [ ] **Step 2: Migrate them**

Timing facts go to `reload-speed.md`; everything else to `arrow-nocking.md`.

- [ ] **Step 3: Reduce the five files, preserving two comments that are load-bearing**

`reload-timing-audit.py` **bans** `getReloadTime` in both action classes and strips Lua comments before matching, so the comment explaining the ban must still name the function. Keep, in both action classes:

```lua
-- Never getReloadTime: bowNockMs is already real time; that would divide by speed twice.
```

Keep the dormant jam-guard branch's one-liner in `RadArcheryRack.lua` — raising `JamGunChance` arms a trap and the branch must not be deleted:

```lua
-- Dormant jam guard: do not delete. Raising JamGunChance re-arms this path.
```

- [ ] **Step 4: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep -E "NockAction|Unnock|Rack|ArrowSelect"   # expect: none
python tools/reload-timing-audit.py
python tools/bow-reload-audit.py
luajit tools/bow-reload-test.lua
python tools/arrow-selection-audit.py
luajit tools/loaded-arrow-test.lua
```

Expected: all `OK`.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/ .claude/rules/
git commit -m "refactor(radarchery): shrink the nocking path

Keeps the getReloadTime ban comment -- reload-timing-audit.py strips
comments before matching and requires it to name what it bans.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 16: Animation and display batch

**Files:**
- Modify: `42/media/lua/client/RadArcheryNockedArrow.lua`, `42/media/lua/client/RadArcheryBowAnim.lua`, `42/media/lua/shared/RadArcheryAnimVars.lua`, `42/media/lua/client/RadArcheryBowFireSound.lua`, `42/media/lua/client/RadArcheryMuzzleFlash.lua`, `42/media/lua/client/RadArcheryAiming.lua`
- Modify: `.claude/rules/animation-variable-sync.md`, `animation-clips.md`, `nocked-arrow-display.md`, `muzzle-flash.md`, `archery-skill-aiming.md`

**Interfaces:**
- Consumes: `[[deployment-split]]`, `[[kahlua-lua-api]]`.
- Produces: nothing later tasks depend on.

- [ ] **Step 1: List homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep -E "NockedArrow|BowAnim|AnimVars|FireSound|MuzzleFlash|Aiming" | grep cites`

`RadArcheryAiming.lua` opens with a 91-line header and `RadArcheryMuzzleFlash.lua` with 63; expect the largest migration of any batch.

- [ ] **Step 2: Migrate, then reduce**

`RadArcheryAnimVars.lua` keeps a one-liner on why registration must be unguarded, because the rule page records this as the exact failure class the codebase designs against:

```lua
-- Never guard this call: a missing method would become a silent no-op reporting success.
```

- [ ] **Step 3: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep -E "NockedArrow|BowAnim|AnimVars|FireSound|MuzzleFlash|Aiming"
python tools/anim-var-sync-audit.py
python tools/anim-audit.py
python tools/graph-audit.py
python tools/node-selection-audit.py
python tools/nocked-arrow-audit.py
python tools/muzzle-attachment-audit.py
luajit tools/muzzle-flash-test.lua
luajit tools/offhand-test.lua
python tools/archery-skill-audit.py
```

Expected: no grep output; every audit `OK`.

`anim-var-sync-audit.py` is the critical one: it requires every synced name to reach handlers through `RadArchery.AnimVars` constants rather than literals, and its negative test N3 exists because a naive scan would pass vacuously. If it fails, a constant was disturbed.

- [ ] **Step 4: Confirm no executing line changed**

Run: `git diff -U0 -- 42/media/lua/ | grep -E '^[+-]' | grep -vE '^[+-]{3}' | grep -vE "^[+-]\s*--"`
Expected: no output.

- [ ] **Step 5: Commit**

```bash
git add 42/media/lua/ .claude/rules/
git commit -m "refactor(radarchery): shrink the animation and display handlers

Includes the 91-line Aiming header and the 63-line MuzzleFlash header.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 17: Loot, XP, recovery and books batch

**Files:**
- Modify: `42/media/lua/server/item/RadArcheryLoot.lua`, `42/media/lua/server/item/RadArcheryLootAudit.lua`, `42/media/lua/server/RadArcheryXP.lua`, `42/media/lua/server/RadArcheryRecovery.lua`, `42/media/lua/server/RadArcheryBooks.lua`
- Modify: `.claude/rules/loot.md`, `archery-skill-xp.md`, `arrow-recovery.md`

**Interfaces:**
- Consumes: `[[deployment-split]]`.
- Produces: nothing later tasks depend on.

- [ ] **Step 1: List homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep -E "RadArcheryLoot|RadArcheryXP|RadArcheryRecovery|RadArcheryBooks" | grep cites`

- [ ] **Step 2: Migrate, then reduce**

`RadArcheryLoot.lua` carries 316 comment lines across 13 blocks — the largest single file. Its `ItemPickerJava.java:2118` and `ClimbOverFenceState.java:359` citations go to `loot.md` and `arrow-recovery.md` respectively.

Keep one-liners on the `isDoShove` guards in the XP and recovery handlers — those two *do* need the guard, unlike the strain handler:

```lua
-- isDoShove guard: a shove reaches OnHitZombie and must not award or recover.
```

- [ ] **Step 3: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep -E "RadArcheryLoot|RadArcheryXP|RadArcheryRecovery|RadArcheryBooks"
luajit tools/loot-audit-offline.lua
luajit tools/xp-award-test.lua
luajit tools/recover-chance-test.lua
luajit tools/arrow-recovery-test.lua
python tools/skillbook-audit.py
python tools/archery-skill-audit.py
```

Expected: no grep output; all `OK`.

- [ ] **Step 4: Commit**

```bash
git add 42/media/lua/ .claude/rules/
git commit -m "refactor(radarchery): shrink the loot, XP, recovery and book handlers

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 18: Registry and remaining shared handlers

**Files:**
- Modify: `42/media/lua/shared/RadArcheryRegistry.lua`, `42/media/lua/shared/RadArcheryOffHand.lua`, `42/media/lua/shared/RadArcheryUnequip.lua`, `42/media/lua/client/RadArcheryShotAmmo.lua`, `42/media/lua/client/RadArcheryBow.lua`
- Modify: `.claude/rules/mod-inventory.md`, `item-tags.md`, `reload-speed.md`

**Interfaces:**
- Consumes: `[[deployment-split]]`, `[[kahlua-lua-api]]`.
- Produces: completes all 31 Lua files.

- [ ] **Step 1: List homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep -E "Registry|OffHand|Unequip|ShotAmmo|RadArcheryBow\.lua" | grep cites`

- [ ] **Step 2: Migrate, then reduce**

`RadArcheryRegistry.lua` is 738 lines with 418 comments — the mod's data file. Its per-table derivations (the `BowStrain` ladder, the `BowNockMs` curve) are already in `muscle-strain.md` and `reload-speed.md`; delete the restatements and keep one line per table saying what it keys on and which page derives it:

```lua
-- Base stiffness per shot, keyed to draw weight not RecoilDelay. Derived: muscle-strain.md
```

`RadArcheryShotAmmo.lua`'s 87-line header goes to `arrow-nocking.md`; keep one line on why the client spends its own arrow, since the failure it prevents is MP-only and invisible in SP:

```lua
-- Client spends its own arrow: else a condition loss makes the bow unreloadable (MP only).
```

- [ ] **Step 3: Verify**

```bash
python tools/comment-audit.py 2>&1 | grep -E "Registry|OffHand|Unequip|ShotAmmo|RadArcheryBow\.lua"
python tools/shot-ammo-sync-audit.py
luajit tools/shot-ammo-sync-test.lua
luajit tools/offhand-test.lua
python tools/item-tag-audit.py
python tools/bow-reload-audit.py
python tools/bow-strain-audit.py
python tools/archery-skill-audit.py
```

Expected: no grep output; all `OK`.

- [ ] **Step 4: Commit**

```bash
git add 42/media/lua/ .claude/rules/
git commit -m "refactor(radarchery): shrink the registry and remaining shared handlers

Completes all 31 Lua files.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 19: Recipe and fixing scripts — the last of the backlog

**Files:**
- Modify: `42/media/scripts/crafting/RadArcheryBowRecipes.txt`, `RadArcheryBulkArrowRecipes.txt`, `RadArcheryPackingRecipes.txt`, `RadArcheryQuiverRecipes.txt`, `42/media/scripts/fixing/RadArcheryFixing.txt`
- Modify: `.claude/rules/arrow-crafting.md`, `bow-repair.md`

**Interfaces:**
- Consumes: everything prior.
- Produces: **`comment-audit.py` green** — the precondition for Task 21.

- [ ] **Step 1: List homeless citations**

Run: `python tools/comment-audit.py 2>&1 | grep cites`

By now this should list only these five files. Migrate the `CraftRecipeData.java:541`/`:1045` and `ItemUser.java:68` citations into `arrow-crafting.md`.

- [ ] **Step 2: Reduce the five files**

`RadArcheryFixing.txt` is 417 lines with 139 comments. Keep one line at the top of the fixing file recording the invariant that a merged block silently drops 14 of 16 bows onto the engine's 10% rung:

```
/* Bow repair. ONE fixer per block -- a merged block drops 14 of 16 bows
   to the engine's 10% rung. Derivation: bow-repair.md */
```

- [ ] **Step 3: Verify the whole audit is green**

```bash
python tools/comment-audit.py
```

Expected: **`OK`** with every negative case `detected`. This is the first time the audit passes end to end.

Then the full suite:

```bash
python tools/bulk-recipe-audit.py
python tools/recipe-consumption-audit.py
python tools/bow-repair-audit.py
python tools/item-tag-audit.py
python tools/arrow-selection-audit.py
python tools/quiver-audit.py
```

Expected: all `OK`.

- [ ] **Step 4: Measure the result**

```bash
find 42/media/lua -name '*.lua' -exec cat {} + | grep -c '^\s*--'
find 42/media/lua -name '*.lua' -exec cat {} + | wc -l
```

Record both in the commit message. Baseline was ~2,700 of 5,782.

- [ ] **Step 5: Commit**

```bash
git add 42/media/scripts/ .claude/rules/
git commit -m "refactor(radarchery): shrink the recipe and fixing scripts

comment-audit.py is green for the first time: every engine citation in
shipped source now has a rule-page home.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 20: The `/cleanup-comments` slash command

**Files:**
- Create: `.claude/commands/cleanup-comments.md`

**Interfaces:**
- Consumes: `tools/comment-audit.py`.
- Produces: the `/cleanup-comments` command.

- [ ] **Step 1: Write the command**

```markdown
---
description: Clean up comments in shipped source to the project style, migrating engine facts to .claude/rules/ first.
---

# Clean up comments

Run before every Steam Workshop upload. `tools/comment-audit.py` gates the upload from
inside `tools/sync-workshop.ps1`, so a red audit blocks a release.

## Worklist

Run `python tools/comment-audit.py` and take its output as the worklist. Do not scan for
violations by eye — a command that re-derives its own worklist can report success having
done nothing, and that is the failure class this repo is built to design against.

## Style

- Comments explain **why** a non-obvious decision was made. Code explains how.
- No comment line over **100 characters**.
- File header: at most **3 lines** — one line of purpose, then the rule pages covering the
  file, by bare name. Every other comment block: **one line**.
- Reference docs by bare file name — `loot.md`, never `.claude/rules/loot.md`.
- No narration ("loop over the bows"), no restating a signature or a type.

## Preservation contract

Apply to every comment before removing it:

| Content | Action |
|---|---|
| Engine facts, `File.java:line`, measured numbers, "why we did NOT do X" | Migrate to the matching rule page **first**, then delete |
| Already covered by a rule page | Delete, no migration |
| Narration, restatement, prose that adds nothing | Delete outright |

Group migrated content by topic. One page per topic, not one page per comment — if several
files discuss the same thing, they share a page. Rule pages need YAML frontmatter with a
`paths:` list or they never load.

## Procedure

1. Run the audit; group its output by destination rule page.
2. Per group: migrate facts, then reduce the source, then verify.
3. Verify means `python tools/comment-audit.py` **plus every audit covering the touched
   files** (see the table in `CLAUDE.md`). Comment-only edits must leave all of them green.
4. Confirm no executing line changed:
   `git diff -U0 -- 42/media/lua/ | grep -E '^[+-]' | grep -vE '^[+-]{3}' | grep -vE "^[+-]\s*--"`
   must print nothing.
5. Commit per group, so any group reverts alone.
6. Report what moved where — which facts went to which page, and the before/after comment
   counts. An unreviewable migration is indistinguishable from a deletion.

## Do not

- Delete a comment whose fact has no rule-page home. Migrate it first; the audit's citation
  check enforces this for `File.java:line` but cannot see an uncited fact.
- Touch executing code, including whitespace inside a `model { }` block.
- Widen a limit in `comment-audit.py` to make a file pass.
```

- [ ] **Step 2: Verify it is discovered**

Run: `ls .claude/commands/cleanup-comments.md`
Expected: the file exists. In a fresh session `/cleanup-comments` appears in the command list.

- [ ] **Step 3: Commit**

```bash
git add .claude/commands/cleanup-comments.md
git commit -m "feat(radarchery): /cleanup-comments slash command

Anchors its worklist to comment-audit.py's output rather than scanning by
eye, so it cannot report success having done nothing.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 21: Gate the Workshop upload

**Files:**
- Modify: `tools/sync-workshop.ps1`

**Interfaces:**
- Consumes: `tools/comment-audit.py`, green as of Task 19.
- Produces: the release gate.

- [ ] **Step 1: Confirm the audit is green before wiring it**

Run: `python tools/comment-audit.py`
Expected: `OK`. **If it fails, stop** — wiring a red gate makes the next upload impossible and looks like a broken script rather than an unfinished cleanup.

- [ ] **Step 2: Add the gate immediately after `$ErrorActionPreference = "Stop"`**

```powershell
# Comment style gate. Runs BEFORE the junction and the copies: fail before staging content
# that is about to be rewritten, rather than discovering it afterwards. No bypass switch --
# the MD5 verification below has none either, and this script exists because two
# silent-staleness bugs shipped. Fix with /cleanup-comments.
Write-Host "Checking comment style..."
& python (Join-Path $PSScriptRoot "comment-audit.py")
if ($LASTEXITCODE -ne 0) {
    throw "comment-audit.py failed. Run /cleanup-comments before uploading."
}
```

`$LASTEXITCODE` is the correct test for a native executable; `$?` is unreliable after `python` in Windows PowerShell 5.1.

- [ ] **Step 3: Verify the gate passes on a clean tree**

Run: `powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1`
Expected: `Checking comment style...`, then `OK`, then the normal staging output, exit 0.

- [ ] **Step 4: Verify the gate actually blocks**

```bash
printf '\n-- %s\n' "$(python -c 'print("x"*110)')" >> 42/media/lua/shared/RadArcheryStrain.lua
powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1; echo "exit=$?"
git checkout -- 42/media/lua/shared/RadArcheryStrain.lua
```

Expected: the run fails with the `comment-audit.py failed` message and a non-zero exit, **before** any "Staging"/"Copied" output. A gate that has never been seen to block is not known to be a gate.

- [ ] **Step 5: Commit**

```bash
git add tools/sync-workshop.ps1
git commit -m "feat(radarchery): gate the Workshop upload on comment-audit.py

Runs before the junction and the copies. No bypass switch, for the same
reason the MD5 verification has none.

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

### Task 22: Documentation

Last, per the CLAUDE.md convention that documentation lands after the change is verified.

**Files:**
- Modify: `CLAUDE.md`, `.claude/rules/release-and-workshop.md`

**Interfaces:**
- Consumes: everything.
- Produces: nothing.

- [ ] **Step 1: Add the audit row to CLAUDE.md's command table**

```markdown
| `python tools/comment-audit.py` | comment style, and that every engine citation in shipped source has a rule-page home (a shortened comment must not discard a fact) |
```

- [ ] **Step 2: Add the three new rule pages to the detailed-rules table**

```markdown
| `deployment-split.md` | where code runs -- SP, MP client, MP server -- and why each guard is shaped as it is |
| `kahlua-lua-api.md` | Lua 5.1 / Kahlua traps -- above all same-arity Java overloads |
| `quiver.md` | the Leather Quiver end to end -- bundles, attach bone, clothing reachability |
```

- [ ] **Step 3: Add a paragraph to `release-and-workshop.md`**

Record that `sync-workshop.ps1` now runs `comment-audit.py` first and refuses to stage on failure; that there is deliberately no bypass switch; and that `/cleanup-comments` is the fix. Note the gate lives in the script rather than a `settings.json` hook so it fires however the script is invoked — from a terminal directly, or through a tool.

- [ ] **Step 4: Verify the docs match reality**

```bash
python tools/comment-audit.py
grep -c "comment-audit" CLAUDE.md .claude/rules/release-and-workshop.md
ls .claude/rules/deployment-split.md .claude/rules/kahlua-lua-api.md .claude/rules/quiver.md
```

Expected: `OK`; both files mention the audit; all three pages exist.

- [ ] **Step 5: Run the full suite one last time**

```bash
for a in tools/*-audit.py; do echo "== $a"; python "$a" || echo "FAILED"; done
for t in tools/*-test.lua tools/loot-audit-offline.lua; do echo "== $t"; luajit "$t" || echo "FAILED"; done
```

Expected: no `FAILED`. `parity-audit.py` will report drift against `RadArcheryMPTest` — that is expected and is resolved by the normal port-and-test workflow before release.

- [ ] **Step 6: Commit**

```bash
git add CLAUDE.md .claude/rules/release-and-workshop.md
git commit -m "docs(radarchery): record comment-audit.py and the three new rule pages

Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>"
```

---

## Verification summary

| What | How |
|---|---|
| No behavioural change | `git diff` filtered to non-comment lines prints nothing, per batch |
| No knowledge lost | `check_citations` green — every `File.java:line` in source has a rule-page home |
| Style holds | `comment-audit.py` checks 1–3 green |
| `.txt` files still parse | `check_unterminated_block` + `check_no_line_comments` across all 34 |
| Behaviour still correct | the full audit and test suite, per batch |
| Regressions stay out | the gate in `sync-workshop.ps1`, proven to block in Task 21 Step 4 |
