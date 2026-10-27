---
name: ship-release
description: Use when cutting a RadArchery Restrung release — "ship it", "release 2.1", "bump the version", "write the release notes", "prep the Workshop upload", or a plan's release tail (version bump, release notes, sync-workshop.ps1). Covers the pre-flight gate, the version bump in every place it lives, the Workshop listing (workshop.txt), the vault release notes with their Discord and Steam halves, the staging run, and what is handed back. Not for the frozen 1.9.1 RadArchery mod, which never ships again.
---

# Ship a release

A release here is a **prep commit plus a staging run**. The upload itself is the user's step.
Everything below is the release tail that `pipeline-stages.md` gates on verification. **Never
start it unprompted, and never against a feature nobody has watched work in game.**

The prep commits so far (`1cc8dcc` 1.8, `18bfcf4` 1.9, `59d8a23` 1.9.1) touch the same four
files; `git show --stat` any of them to see it.

## 0. Ask first, in one round

- **Version number.** Patch (`2.0.1`) or minor (`2.1`) is the user's call. Never pick one
  yourself.
- **Is this the first public release?** Restrung (`3828438336`) was uploaded **unlisted** on
  2026-10-27 only to get its Workshop id, replacing the never-listed Reforged item (`3811905927`,
  deleted). 2.0 never got release notes, and its listing says
  "Nothing yet". Going public means flipping `visibility=unlisted` to `public` **and** the user
  approving the whole listing text. Both are deferred items on the 2.0 checklist. Ask
  explicitly; never flip it as a side effect. The first public notes must also tell server
  admins the id changed: both `Mods=RadArcheryRestrung` and `WorkshopItems=3828438336`.
- **What is in it.** Build the candidate list in step 2 and confirm it with the user. Any
  feature merged but deliberately held back stays out, and its commit is named in the prep
  commit's body (the 1.9.1 commit did this for the movable target).
- **Thanks line.** Who from the Discord, if anyone. Never invent names.
- **A listing notice?** A large update has carried an "unsubscribe and resubscribe before
  reporting" line, and a save break carries a warning. Restrung is new-games-only, so any change
  that breaks a 2.x save must say so loudly.

## 1. Pre-flight: stop on any failure

- [ ] Everything to ship is merged to `main`, and the working tree is clean apart from work that
      is plainly unrelated (name it). Note how far `main` is ahead of `origin/main`; that is what
      the eventual push carries.
- [ ] **Every shipped change has been verified in game.** Look for its `## Verification` section
      in the vault's `Planning/imp. plans/` **and** `Planning/archive/`; some records sit inside
      a larger plan. A fix that skipped the pipeline (allowed by `CLAUDE.md`) has no plan doc at
      all, so ask the user to confirm it was tested, and how. **Server-side changes (loot,
      timed actions, anything MP) want a server test, not just SP.** Say which changes were SP
      only. An unverified change is listed and stops the release.
- [ ] `RadArchery.Debug = false` in `42/media/lua/shared/RadArcheryRegistry.lua`.
- [ ] **The full core audit set in `CLAUDE.md`**, every row except `sync-workshop.ps1` (that is
      step 6). Run the comment audit as `python tools/comment-audit.py --all`, the way the
      staging gate does, so a failure surfaces now and not at step 6. Add
      `luajit tools/handbook-tier-test.lua` when the handbook or the roster changed. Report each
      result.
- [ ] `python tools/parity-audit.py` reports drift 0, and `git -C ../RadArcheryMPTest status
      --short` shows no unfinished port. Drift here means the server test stood for a
      different tree. Run the `port-to-twin` skill first. **Re-check after the last content
      merge**: a fix merged after pre-flight needs its own port.
- [ ] `grep -rn "<x_extends\|<x_include" 42/media/AnimSets/` prints nothing. Grep with the `<`:
      the bare words appear in comments that explain the ban. No audit checks it any more.
- [ ] Translation JSON parses, with no BOM, in all six languages (a BOM kills translation
      loading for the whole game, and nothing audits it).

## 2. What changed since the last release

**The baseline is the last release that was announced, not the last version bump.** The newest
`Releases/RELEASE-V*.md` in the vault names it. Find its prep commit:

```
git log --format='%h %ad %s' --date=short -G'^modversion=' -- mod.info 42/mod.info
git log --oneline --no-merges <that release's prep commit>..main
```

The two can differ. `77ff998` bumped to 2.0 during the Reforged rebrand without a release, so
the first 2.0 notes run from `59d8a23` (1.9.1). Starting at `77ff998` would miss the movable
target, which landed between the two. The notes cover **everything since the last announced
release**, unannounced uploads included.

Group by player-visible effect, not by commit. Tooling, `.claude/`, rule pages, audits and
refactors with no in-game effect stay out of the notes. Read each feature's plan doc for what it
actually does; commit subjects undersell features and oversell refactors.

## 3. Bump the version: four places

Branch first: `git checkout -b chore/release-<version> main`.

| File | Line | Note |
|---|---|---|
| `mod.info` | `modversion=` | |
| `42/mod.info` | `modversion=` | the copy the game actually reads for B42 |
| `README.md` | `Version <x>.` near the top | |
| `mod.info` and `42/mod.info` | `description=` | **the counts**: bows, bow items, arrows, languages. Refresh them when the roster changed |

**Keep both `mod.info` descriptions identical.** Only `42/mod.info`'s `pack=` / `tiledef=`
lines differ. The `IG_UI.json` `IGUI_RadArcheryHandbook_Body_*` text in all six languages
carries counts too; check it whenever an item was added (`add-archery-item`).

**Renamed or retired display names** outlive counts. For each item renamed since the baseline,
grep its **old display name** across `README.md`, `workshop.txt`, both `mod.info` and all six
`Translate/` folders (tooltips and sandbox text included). Example: "Tipped Carved" and "Carbon
Hunting" survived in the README and the English tooltips until 2026-10-05. Non-English item
names were never renamed, so their own tooltips match them; compare a tooltip with the item
name in the same language. A new feature the Handbook pages never mention is the same kind of
gap. List these hits for the user; fixing them is
a separate commit, made before the prep commit and only if the user wants it.

`README.md`'s Contents section is known stale (a 1.8-era roster). Say so in the commit body, as
1.9 did, unless the user asks for the rewrite. Don't silently half-fix it.

## 4. The Workshop listing: `workshop.txt`

Steam reads this file as the listing's title, description and tags. It is published text.

- **`NEW IN THIS RELEASE`**: replace the previous release's bullets with this one's, in plain
  sentences. Steam renders `description=` lines without markdown.
- `WHAT IT SHIPS WITH`: refresh the counts if the roster changed.
- **Keep `id=3828438336` and the `visibility=` line as they are** unless step 0 settled the
  first public release. Removing the line flips the item public on the next upload.
- **Never leave a `PASTE_*_HERE` placeholder**; the staging gate refuses one. The submitted
  description (the `description=` lines plus Steam's appended ids) must stay **under 8000
  characters** or the upload fails with result=8. Give the count in the commit body
  (`<n>/8000 chars`).
- `.gitattributes` pins this file to LF. Don't fight a "LF will be replaced" warning on it.

## 5. Release notes: the vault, not the repo

Write `Releases/RELEASE-V<version>.md` in
`C:/Users/cwand/OneDrive/Documents/Obsidian Vaults/RadArchery` (the `obsidian` MCP if it is up,
or the filesystem path when the MCP is down, which happens; the vault is not in git). There is no
2.x example yet, so **follow the template below**. `RELEASE-V1.9.md` (big) and
`RELEASE-V1.9.1.md` (patch) show the tone, but don't copy their hard wrapping, and 1.9.1 drops
the emoji and the Thanks section. It has **two halves for two places**:

**Top half: the Discord post** (Discord markdown):

```
# 🏹 RadArchery Restrung <version>

<one or two sentences: what kind of release this is>

## <Grouped by feature: New bows / New arrows / <Feature name> / Balance / Fixed / Also>
- **Bold the thing**, then what it does for the player
...
## Thanks
## Links
Bugs and suggestions -> https://discord.gg/5eKgSQFfZa
Support the mod -> https://ko-fi.com/wandlle

-# <optional small-print line, e.g. the resubscribe advice>
```

**Then `---` and `## Steam release notes`**: one flat list, one change per line, **no markdown at
all**. Lead with a past-tense verb (`Added`, `Fixed`, `Removed`, `Retuned`) wherever it reads
naturally. A save-break or new-games-only warning is a plain statement, and it goes first. The
user pastes it as the Steam change note.

Rules for both halves:
- **Never hard-wrap.** Each paragraph and each bullet is **one line**, however long. Discord and
  Steam both keep pasted line breaks, so a bullet wrapped at 100 columns (as `RELEASE-V1.9.md`'s
  Discord half is) pastes as a sentence broken mid-way, and the user has to re-join it by hand.
  This overrides any wrap habit from the repo's code or rule pages. Line breaks go only between
  bullets, between paragraphs and around headings. Don't copy the wrapping from an old notes
  file.
- Player language. Item display names ("Metal-Tipped Arrow"), never ids (`RadMetalTippedArrow`),
  file names or rule pages.
- Numbers players can check: skill levels, recovery percentages, timings.
- A save break or a "new games only" consequence goes **first**, not in "Also".
- Only what step 0 confirmed. Never list a held-back feature.

## 6. Commit, merge, stage

```
chore(radarchery): release <version> prep -- version, listing and notes

<What the bump covers, what is held back and why, the description char count,
known-stale items such as README Contents.>

The changelog is the vault's Releases/RELEASE-V<version>.md.
```

Merge `--no-ff` to `main` on the user's word. Then stage:

```
powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1
```

It gates on the comment audit, placeholders, the 8000-char limit and **`preview.png` being a
square 256 or 512 PNG under 1000KB**, then copies and MD5-verifies the upload folder at
`Zomboid/Workshop/RadArcheryRestrung/`. Report its summary lines. A gate failure means fixing
the source and re-running, never editing the staged copy. **It must never be pointed at
`Zomboid/Workshop/RadArchery/`**, the frozen 1.9.1 original (`release-and-workshop.md`).

Nothing to port: `mod.info`, `42/mod.info`, `README.md` and `workshop.txt` are all on the twin's
`ALLOW` list.

## 7. Hand back: the user's steps

- [ ] **Upload** from the game's Workshop menu (item `3828438336`), pasting the Steam release
      notes as the change note.
- [ ] **Push**: `git push origin main` when they ask. Never push the twin.
- [ ] **Discord**: post the top half of the release notes.
- [ ] **Check the listing** after upload. Hard-refresh if the thumbnail looks stale; the CDN
      caches it.
- [ ] **Close the release tails**: in each shipped feature's plan doc, tick the version bump /
      notes / sync tasks (for the first public release, the 2.0 checklist's deferred
      visibility task too). Offer to update the status memories that become stale
      (`grep -l "release tail\|ships in\|unlisted" ` the memory folder).

## Known inconsistencies, so you don't "fix" them unasked

- The Discord invite is `discord.gg/5eKgSQFfZa` (since 1.6). `EgNPzTQzH7` is the old one, in
  the 1.2-1.5.1 notes only.
- Git tags exist only for `v1.5` and `v1.9.1`. Tagging is not part of the established flow;
  offer it, don't do it.
