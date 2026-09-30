---
paths:
  - "42/media/lua/client/RadArcherySaveBreakNotice.lua"
---

# The save-breaking notice — pointing existing saves at RadArchery19

> **No audit covers this page.** The notice is not core functionality (`CLAUDE.md`), so all of
> this was verified by hand, in game, on 2026-09-30 (SP, MP host, dedicated server with a remote
> client, and a non-EN language).

On 2026-09-30 stable 1.9 was frozen as a separate mod, `RadArchery19` (Workshop `3810857130`),
so that main RadArchery (`3775407541`) can take save-breaking changes from 2.0 onward. This
notice tells players so. It **ships in 1.9.1, before 2.0**: a warning that arrives with the
breaking update arrives too late to act on. That is also why the copy tells players to switch
an existing save *before* updating, and why the frozen mod never carries the notice (it would
be telling players to switch to itself).

Everything lives in one file, `RadArcherySaveBreakNotice.lua`, plus the `SaveBreakNotice*`
block in `RadArcheryRegistry.lua` and three `IGUI_RadArchery_SaveBreakNotice*` keys per
language. **The notice is temporary.** Removing it means deleting that file, that registry
block, the three keys in all six `IG_UI.json` files and this page, then recording the removal
in `memory-project-history.md`.

## Trigger: `OnGameStart`

`OnGameStart` fires once per load, unconditionally, in SP and for both a joining and a hosting
MP player (`IngameState.java:763`). A dedicated server never runs it, and never loads
`lua/client` anyway. `shownThisSession` stops a second `OnGameStart` in the same process from
reopening the notice.

**Never gate the notice on `isClient()`.** It returns `false` in true single player, so a gate
would hide the notice from every SP session. It is used for exactly one thing: appending the
line about the MP host choosing the version.

## Subclassing `ISModalRichText`: two traps

1. **The OK button's click handler must be rebound.** `ISModalRichText:initialise()` builds
   `self.ok` with a *captured* function reference (`ISButton.lua:508`, fired at `:47`), and the
   button never looks the handler up through `self`. Overriding `:onClick` on the subclass does
   nothing until `self.ok.onclick = RadArcherySaveBreakNotice.onClick` runs after the base
   `initialise()`. Without the rebind the window still closes and nothing errors, but the
   tickbox is never persisted: a silent no-op.
2. **`:update()` must re-carve the tick row every frame.** The base `update()` resets
   `chatText`'s height unconditionally each frame (`ISModalRichText.lua:147`), so a layout done
   once in `initialise()` is undone on the next frame. `layoutExtraRow()` runs after every base
   `update()`.

**Position is fixed at (40, 40), not (0, 0).** `ISModalRichText.lua:168-183` centres on the
mouse when x or y is 0. That is where the anim-health-check modal spawns
(`bow-anim-health-check.md`), so a fixed position keeps the two from stacking exactly. They can
coexist regardless: each modal only swallows clicks inside its own rectangle.

## Persistence: one line, per install

The file is `%USERPROFILE%/Zomboid/Lua/RadArcherySaveBreakNotice.ini`, containing
`dismissed=true`. It is written **only** when the box is ticked and OK is clicked; a missing
file means "not dismissed". Two consequences:
- **Deleting the file** brings the notice back, which is how to retest it.
- **A future notice should use a new filename** rather than versioning this one.

- **Scope is per install.** The warning is about every save on the PC, so `ModData` (per save)
  and player modData (per character) are the wrong scope. `getModFileWriter` is wrong too: it
  writes into the mod folder, which a Workshop update overwrites.
- **Reading never creates the file.** `getFileReader(name, false)` returns `nil` for a missing
  file and does not create it (`LuaManager.java:5155-5184`).
- **Writing overwrites.** `getFileWriter(name, true, false)` creates the file if missing and
  overwrites rather than appends (`LuaManager.java:5829-5865`). This is the same shape as
  vanilla's `emote.ini`.
- `.ini` is on the whitelist `LuaManager.ALLOWED_FILE_EXTENSIONS` (`LuaManager.java:1035`).

## Rich-text markup: every tag is its own word

The first in-game look had missing words and the whole body in the heading font. **The markup
was the cause, not the window.** `ISRichTextPanel` splits the text at spaces
(`ISRichTextPanel.lua:459-466`), and a token containing `<` and `>` is treated as a tag. So:

- **`follow.<LINE>` drops the word `follow.`**, parsed as part of the tag. Every tag must have
  a space on both sides, including in Lua string joins (`" <LINE> <LINE> "`).
- **There is no closing tag.** `</H2>` is not a command. Start the body with `<TEXT>` instead,
  or everything after the heading stays in the H2 font (`ISRichTextPanel.lua:38-56`). Vanilla's
  shape is `<H2> Title <LINE> <TEXT> body` (`UI_modselector_help1`).
- **Chinese needs a space between every character**, as vanilla's CN text does, because
  wrapping only happens at spaces. Unspaced CN is one unbreakable token that runs off the
  window.

`translation-audit.py` is retired, so check these by hand when editing the keys, along with the
`%1`-`%4` placeholder set (`translations.md`).
