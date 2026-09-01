---
description: Shrink shipped comments to one-line whys, migrating engine facts to .claude/rules first
---

Clean up comments in RadArchery's **shipped** source: `42/media/lua/**/*.lua` and
`42/media/scripts/**/*.txt`. Nothing else — `tools/` and the Obsidian vault are not shipped
and are out of scope.

Run this before every Steam Workshop upload. `tools/sync-workshop.ps1` refuses to stage while
`tools/comment-audit.py` reports a **script** defect — a stray `//` or an unpaired `/*` in a
`scripts/*.txt` drops the whole file at parse time. Lua defects are reported as **advisory** and do
not block a release; they are this command's worklist. Once `42/media/lua` is clean, add `--all` to
the audit call in `sync-workshop.ps1` so Lua gates too.

## The style

Code explains **how**. A comment explains only **why** a non-obvious decision was made — a
constraint, a workaround, an engine trap, a road not taken. Delete anything that narrates the
code, restates a signature, or repeats what the identifier already says.

- **Body comments: one line, max 100 characters.** No exceptions; the escape valve is a rule page.
- **File header: up to 3 lines**, and only as the file's first block starting at line 1–3
  (a `.txt` opens with `module Base` then `{`, so line 3 is its header). Purpose, then the rule
  pages that cover it.
- **Reference docs by bare file name** — `muscle-strain.md`, never `.claude/rules/muscle-strain.md`
  and never `Planning/archive/2026-08-11-arrow-crafting-design.md`. Paths rot — that one rotted
  twice, when the doc moved to `planning/` and again when it moved to the Obsidian vault. The
  name is unique either way.
- Prefer pointing at a rule page over restating it. One line plus a page name beats ten lines.

## Migrate before you delete — this is the part that matters

**A comment is the only copy of anything it is the only copy of.** Engine facts here were derived
from a decompile over months; deleting one is not recoverable by reading the code back. Before
shortening a block, check every one of these and move it to `.claude/rules/` if it is not there:

- a `File.java:line` citation, and the behaviour it anchors
- a measured number, a calibration, or where a value came from
- **why we did NOT do the obvious thing** — the most expensive kind to lose, and the kind a later
  reader is most likely to "fix"
- a trap: a silent no-op, an engine default, an overload that looks right and is not

Narration, restated field names and history with no live consequence are dropped, not migrated.

**Group by topic, not by file.** Several comments about the same subject become one section of one
rule page. Check whether an existing page already owns the topic before creating a new one — a new
page needs YAML frontmatter with a `paths:` list or it never loads, and a row in `CLAUDE.md`'s
rules table.

## How to work

1. `python tools/comment-audit.py` — the defect list is the worklist. Blocking defects print
   first; the two `--- advisory ---` sections below are the Lua backlog and the citations no rule
   page appears to document. Treat the citation list as a prompt to check, not a verdict — the
   pages often cite in bare shorthand the audit cannot resolve.
2. Take one file at a time. Read the whole comment block before touching it.
3. Migrate what survives into the right rule page, then rewrite the comment as one line.
4. **For `.txt` files only:** never leave a `/*` unpaired and never write `//`.
   `ScriptParser.stripComments` pairs backward from the last `*/`, and `//` is not a comment to it
   at all — either mistake drops the **whole file** at parse time and the items in it silently
   cease to exist.
5. Re-run the audit. Repeat until it prints `OK`.
6. Verify nothing executing moved: for each file touched, the comment-stripped text must be
   unchanged from `HEAD`. A cleanup that alters a stat, a recipe row or a Lua statement is a bug,
   not a cleanup.
7. Commit with a message naming what was migrated and where.

If a block's content is genuinely load-bearing and has no home, say so and ask rather than
inventing a page for one comment.
