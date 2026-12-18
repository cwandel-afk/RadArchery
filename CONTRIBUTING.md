# Contributing to RadArchery Restrung

**RadArchery Restrung is no longer actively developed.** The code is MIT-licensed (see
`LICENSE`): fork it, change it, build on it, or publish your own version. Pull requests to this
repository are still welcome, and good ones may be merged into the Workshop mod. Reviews happen
when the maintainer has time, so there may be a wait, and there is no promise of a merge or a
Workshop update.

## Publishing your own version

You are free to. Please:

- **Give it a different mod `id`** in `mod.info` and a different Workshop item, so it never
  collides with RadArchery Restrung (`RadArcheryRestrung`, Workshop `3828438336`).
- **Never enable it alongside RadArchery Restrung.** Both define the same `Base.Rad*` item ids
  and Lua globals. Say so on your page.
- **Credit RadArchery Restrung** and link back to the Workshop page. The MIT license requires
  you to keep the copyright notice.

## Sending a pull request

1. Fork the repository and branch from `main` (`fix/<thing>` or `feat/<thing>`).
2. Keep a PR to one change. Small PRs get reviewed; giant ones sit.
3. Test it in game (see below), then fill in the PR template.
4. Open the PR against `main`. Nobody can push to `main` directly: every change goes through a
   reviewed PR.

## Running it locally

There is no build step. Put the repository folder directly under `%USERPROFILE%\Zomboid\mods\`
(one level deep, or the game will not see it), enable **RadArchery Restrung** in the Mods menu,
and start a **new** save. Spawn items with the debug menu (`-debug` launch option, then the
`` ` `` key). Errors land in `%USERPROFILE%\Zomboid\console.txt`.

- Scripts (`.txt`), `perks.txt`, `sandbox-options.txt` and translations parse **only at
  startup**. Restart the game to test them.
- `/reloadlua "FileName.lua"` reloads one Lua file. A bare `/reloadlua` silently does nothing.
- If you are subscribed to the Workshop copy, unsubscribe while testing. It wins over your
  local folder without telling you.

## Rules that will bite you

`CLAUDE.md` and the pages in `.claude/rules/` are the project's working notes, and they record
every trap found so far. Read the ones that cover the files you touch. The short list:

- **Never rename or remove a `Base.*` item id.** Saves break, and there is no alias.
- New item ids start with `Rad`. Recipe names do not.
- Lua is 5.1 (Kahlua). Watch out for Java overloads with the same number of arguments: Kahlua can
  silently pick the wrong one.
- Script files must not contain `//` comments or an unpaired `/*`. Either one silently drops the
  whole file at parse time. `python tools/comment-audit.py` catches both.
- Linux servers are case-sensitive. Match vanilla's folder casing, and never use `<x_extends>`
  or `<x_include>` in AnimSet XML.
- The offline audits in `tools/` (listed in `CLAUDE.md`) guard the core loop: equip, nock, fire,
  recover, craft and loot. Run the ones that cover your change. They need Python 3 and LuaJIT.

Some notes mention design docs in a private Obsidian vault. Those are not part of this
repository, and you do not need them.
