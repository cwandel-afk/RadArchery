---
paths:
  - "42/media/lua/shared/Translate/**"
  - "tools/translation-audit.py"
---

# Translations

`42/media/lua/shared/Translate/<LANG>/<Category>.json`, five categories: `IG_UI`, `ItemName`,
`Recipes`, `Sandbox`, `Tooltip`. **EN is the reference and every other language is checked
against it** — 68 keys as of 2026-08-13. Shipping: **EN**, plus **PTBR** and **IT**, both
community-contributed (scaffolded 2026-08-13). Run `python tools/translation-audit.py` after
touching any of them.

The loader is `Translator.tryFillMapFromFile`, verified against the shipped jar
(`javap -c -cp projectzomboid.jar zombie.core.Translator`) — the decompiled tree in
`~/OneDrive/Documents/ZomboidModStuff/DecompiledZomboid` is older than the install and its
`tryFillMapFromFile` signature has since gained a parameter, so check the jar, not the decompile.

- **The folder name is `Language.toString()` interpolated straight into the path**
  (`"%s/media/lua/shared/Translate/%s/%s.json"`), so it must match the game's own folder name
  exactly: **`PTBR`, not `PT-BR`/`BR`; `IT`, not `ITA`.** A wrong name fails `file.exists()`
  and the language is skipped **with nothing in `console.txt`**. The authoritative list is the
  folder names under the game's own `Translate/` (29 of them; the audit reads it from
  `D:/SteamLibrary/...` and degrades to a note if the game is not installed).
- **Missing keys and empty-string values fall back to English, by design.**
  `forLanguageStack` walks the language's `base()` chain, appends the default language, then
  feeds them to the loader **in reverse** — so EN loads first and the selected language
  overwrites it key by key, under `if (!map.containsKey(k) || !isNullOrEmpty(v))`. **A partial
  translation is safe to ship**, which is why the PTBR/IT files were scaffolded with every key
  present and empty, and why the audit reports untranslated counts as notes rather than failing.
- **A key EN does not have is a silent typo and the audit FAILS on it.** The misspelt key lands
  in the map where nothing reads it while the correct key falls back to English — the string
  just stays English in-game with no error anywhere. Same for a category filename EN does not
  have (`Tooltips.json`): the engine only asks for the names it knows.
- **UTF-8, no BOM, or translation loading dies for the whole game.**
  `Files.readString(Path)` is the single-arg overload — fixed to UTF-8, `CodingErrorAction
  .REPORT` — so a file an editor saved as ANSI/Cp1252 throws `MalformedInputException` the
  moment it contains an accented character, rethrown as `RuntimeException("JSON Error in: ...")`.
  For Italian and Brazilian Portuguese that is immediate. `readString` does not strip a BOM
  either, so U+FEFF reaches the `JSONObject` constructor and throws "A JSONObject text must
  begin with '{'". Both are the first things `translation-audit.py` checks.
- **The marker key encodes the language**: `HEADER_<Category>_<LANG>_RadArchery`. Copying an EN
  file and forgetting to change it is caught by the audit.
- **Avoid `%<digit>` in any value.** Translator rewrites `%1` to `%1$s` for any string matching
  `.*%\d+.*`, so a translator writing "50%1" gets mangled output. No current string has one.
- **Nothing else needs changing to add a language** — no `mod.info` field, and no
  `language.txt` (that file registers a *new* language with `Languages`; PTBR and IT are already
  registered by vanilla). `tools/sync-workshop.ps1` needs no edit either: `42/` is a junction, so
  new folders under it ship automatically.
- **`Mod.json` is a sixth category this mod does not use.** `Translator.readModTranslation` reads
  keys `name` and `description` from it to localise the mod's entry in the mod list. Worth adding
  if a translator offers one.

Translation files load at **startup only** — `/reloadlua` does not re-read them.

## Audit

`python tools/translation-audit.py` checks every non-EN language folder against EN: folder name
valid, category filenames known, UTF-8 with no BOM, parses as a JSON object of strings, marker key
names the right language, and no key EN lacks. Untranslated and absent keys are reported as notes,
not failures — they fall back to English by design. Every defect it catches is either silent
in-game or takes down translation loading for the whole game at startup. It carries its own
negative tests.
