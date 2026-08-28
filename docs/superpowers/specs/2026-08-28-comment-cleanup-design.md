# Comment cleanup and the release-time comment audit

Shipped source in this repo is roughly half comment. This design cuts that down without
losing the engine knowledge the comments carry, and adds a mechanical gate so it stays cut.

## The problem, measured

| | lines | in comments | share |
|---|---|---|---|
| `42/media/lua` (31 files) | 5,782 | ~2,700 | 47% |
| `42/media/scripts` (38 files) | 6,128 | 2,373 | 38% |
| **total shipped source** | **11,910** | **~5,073** | **43%** |

Individual headers reach 91 lines (`RadArcheryAiming.lua`), 87 (`RadArcheryShotAmmo.lua`)
and 63 (`RadArcheryMuzzleFlash.lua`).

The largest single defect is duplication: **16 compound-bow scripts carry an identical
five-block, 84-line comment** — about 1,300 lines of copy-paste.

### The comments are not a redundant copy of the rules

Deleting them wholesale would lose knowledge. Three measurements say so:

- **61 engine citations** (`File.java:line`) appear in shipped source and nowhere in
  `.claude/rules/` or `CLAUDE.md`. That is an upper bound — the match is exact, and the
  rules often cite a range (`:16987-17002`) where a comment cites a point inside it — but
  the gap is real.
- **`MaxHitCount` / `HandWeapon.java:62`** ("one zombie per arrow") is documented only in
  the duplicated bow block.
- **The quiver has no rule page at all**, and 231 comment lines across four files.

## Style rules

From `planning/cleanup-comments-update-config.md`:

1. Comments explain **why** a non-obvious decision was made. Code explains how.
2. No comment line over **100 characters**.
3. Body comments are **one-line summaries only**. No narration ("loop over users"), no
   restating types or signatures.
4. Documentation references use the **bare file name** — `loot.md`, never
   `.claude/rules/loot.md`.
5. Oversized comments are reduced or removed; content worth keeping moves to
   `.claude/rules/`, grouped by topic rather than one page per comment.

### File headers

Every file keeps a header of **1–3 lines**: one line of purpose, then the rule pages that
cover it, by bare name.

```lua
-- Charges the archer's arms for each bow shot.
-- See: muscle-strain.md, deployment-split.md
```

Without this the trail from code to rules is lost: nothing in `RadArcheryStrainShot.lua`
would tell a reader `muscle-strain.md` exists.

## The preservation contract

Tiered. Applied to every comment before it is removed.

| Content | Action |
|---|---|
| Engine facts, `File.java:line` citations, measured numbers, "why we did NOT do X" | **Migrate** to the matching rule page before deleting |
| Already present in a rule page | Delete, no migration |
| Narration, restatement of the code, prose rationale that adds nothing | Delete outright |

The first row is **mechanically audited** — see check 4 below. That is what makes this a
gate rather than a promise.

## Approach: mechanical first, judgment second

Three phases. Bulk-safe deletions land before the audit is built, because they need no
judgment; the audit lands before the per-file pass, because that pass needs it.

### Phase 1 — the bulk collapse

The five blocks duplicated across the 16 compound bows (the 3 carved bows carry a subset):

| Block | Lines | Home | Action |
|---|---|---|---|
| `MUSCLE STRAIN IS OURS` | 15 | `muscle-strain.md` | delete |
| `BOWS DO NOT JAM` | 18 | `arrow-nocking.md` | delete |
| `ONE ZOMBIE PER ARROW` (`MaxHitCount`) | 12 | **none** | **migrate to `mod-inventory.md` first** |
| `MUZZLE = HIT REGISTRATION` | 17 | `muzzle-attachment.md` | delete |
| Carry-on-back fit | 22 | `bow-back-attachment.md` | delete |

Each file is left with a header naming the bow and its rule pages.

**Hazard, preserved as a rule rather than a comment:** the in-game attachment editor's
`AttachmentEditorState.writeScript` rewrites the whole model block and deletes every
comment inside it. A comment there is destroyed by the game itself, which is a further
argument for the pointer-style header — it lives outside that block and survives.

**Net: ~1,300 lines removed, one migration, zero judgment calls.**

### Phase 2 — `tools/comment-audit.py`

| # | Check | Fails on |
|---|---|---|
| 1 | Line length | any comment line over 100 characters |
| 2 | Block length | file-header block over 3 lines; any other comment block over 1 line |
| 3 | Doc references | a `.md` filename preceded by a path segment — `rules/loot.md` fails, `loot.md` passes. Engine citations (`HandWeapon.java:824`) and asset paths that name a real shipped file are exempt |
| 4 | **Citation preservation** | any `File.java:line` in shipped source absent from `.claude/rules/` or `CLAUDE.md`. Range-aware: `:16996` is covered by a rule citing `:16987-17002` |
| 5 | Unterminated `/*` | all 34 `scripts/*.txt` |
| 6 | `//` comments | all `scripts/*.txt` |

Checks 5 and 6 reuse `archery-skill-audit.py`'s existing implementations against a wider
file set. **They close a real gap**: today those guards run only on `perks.txt` and
`sandbox-options.txt`, and an unterminated `/*` does not corrupt one comment — it drops
the whole file, which for a bow script means the item silently ceases to exist. Phase 1
and Phase 3 both edit block comments in all 34 of those files.

**Deliberately omitted: a comment-density cap.** It reads as the obvious metric and is
crude — it would fail a 20-line config file with 6 legitimate one-liners while passing a
700-line file with 170. Checks 1 and 2 bound the problem directly.

**Existing audits are not at risk.** Every audit that touches comments strips them first;
`bow-strain-audit.py`'s `lua_code()` docstring explains why, in both directions. No audit
requires a Lua comment to exist.

### Phase 3 — the per-file pass

**Batched by rule page, not by file**, so each page receives one coherent edit rather than
many appends.

| Batch | Source | Rule pages |
|---|---|---|
| 1 | 19 bows, 6 arrows, models, sounds | *(Phase 1)* + `mod-inventory.md` |
| 2 | Strain ×3 | `muscle-strain.md` |
| 3 | Prone ×3 | `lethal-stealth.md` |
| 4 | Nocking ×5 | `arrow-nocking.md` |
| 5 | Anim and display ×6 | `animation-*.md`, `nocked-arrow-display.md`, `muzzle-flash.md`, `archery-skill-aiming.md` |
| 6 | Loot, XP, Recovery, Books ×5 | `loot.md`, `archery-skill-xp.md`, `arrow-recovery.md` |
| 7 | Quiver ×4 | **`quiver.md` (new)** |
| 8 | Registry, OffHand, Unequip, ShotAmmo, Bow | `mod-inventory.md`, `item-tags.md` |
| 9 | Crafting and fixing `.txt` ×4 | `arrow-crafting.md`, `bow-repair.md` |

Per batch: migrate facts to the rule page, rewrite the source comments, run
`comment-audit.py` plus every audit covering the touched files, commit. One commit per
batch, so any batch reverts alone.

Batches 1–2 run first: largest volume, lowest risk.

#### Three new rule pages

Each justified by measured recurrence, not taste.

- **`deployment-split.md`** — the single-player / MP-client / MP-server table. Restated in
  **14 Lua files** and already duplicated across **7 rule pages**. Those 7 sections
  collapse to a `[[deployment-split]]` link.
- **`kahlua-lua-api.md`** — same-arity overload traps, `isClient()` versus
  `isLocalPlayer()`. Touches **16 Lua files, 8 rule pages and CLAUDE.md**.
- **`quiver.md`** — 231 comment lines with no home today.

The first two consolidations shrink the rules as well, offsetting growth from migration.

Each new page needs YAML frontmatter with a `paths:` list, matching the existing pages, or
it never loads.

## The slash command

`.claude/commands/cleanup-comments.md`, invoked as `/cleanup-comments`. It encodes the
procedure, not a second copy of the style rules.

1. Run `python tools/comment-audit.py`; take its output as the worklist.
2. Apply the tiered preservation contract to each violation.
3. Rewrite headers to purpose plus bare-name rule pointers.
4. Re-run `comment-audit.py` and the audits covering the touched files.
5. Report what moved where.

Step 1 is load-bearing. A command that re-derives its own worklist by eye can report
success having done nothing; anchoring it to the audit's exit code is what makes "clean"
mean something.

## The release gate

`tools/sync-workshop.ps1` runs `python tools/comment-audit.py` **at the top**, before the
junction and the copies, and exits non-zero on failure exactly as its MD5 verification
does. Failing before staging beats staging content that is about to be rewritten.

Putting the gate in the script rather than a `settings.json` hook means it fires however
the script is invoked — from a terminal directly, or through a tool.

**No bypass flag.** The MD5 check has none. This script exists because two
silent-staleness bugs shipped; a `-SkipCommentAudit` switch would be the third costume.

## Documentation

Landing last, per the convention in `CLAUDE.md`:

- a row in the `CLAUDE.md` audit table for `comment-audit.py`;
- a paragraph in `release-and-workshop.md`, whose frontmatter already lists
  `tools/sync-workshop.ps1`, so it loads whenever that script is touched;
- rows in the `CLAUDE.md` detailed-rules table for the three new pages.

## Out of scope

- `tools/` scripts. Their docstrings document the audits rather than narrate code, and
  several are cited from `CLAUDE.md`.
- `CLAUDE.md` as a cleanup *target* — its own prose is not rewritten. It still gains the
  table rows listed above.
- Any behavioural change. This work must not alter a single line of executing code —
  which is what makes the existing audit suite a sufficient regression check.
