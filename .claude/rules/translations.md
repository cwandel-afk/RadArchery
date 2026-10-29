---
paths:
  - "42/media/lua/shared/Translate/**"
---

# Translations

> **Retired audits.** `translation-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

`42/media/lua/shared/Translate/<LANG>/<Category>.json`, five categories: `IG_UI`, `ItemName`,
`Recipes`, `Sandbox`, `Tooltip`. **EN is the reference and every other language is checked
against it** — 66 keys plus one `HEADER_` marker per category, as of 2026-08-17. Shipping:
**EN**, plus **PTBR** and **IT** (scaffolded 2026-08-13, still empty in `IG_UI`) and **CN**
(community-contributed 2026-08-17, complete). Run `python tools/translation-audit.py` after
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
- **`ItemName` keys are the item's FULL TYPE and nothing else — `Base.RadCarvedArrow`.** This is the
  one category the mod does not get to name its own keys in.
  `Translator.getItemNameFromFullType(fullType)` demands a `.`, then does a bare
  `itemName.get(fullType)` (verified in the shipped jar). **On a miss it falls back to
  `ScriptManager.getItem(fullType).getDisplayName()`** — the item script's own `DisplayName`
  field — and caches *that* under the full type. So a key in the wrong shape is never read,
  **English renders perfectly because `DisplayName` is English**, and every other language shows
  English item names forever with nothing in `console.txt`. Ground the shape in the game's own
  `Translate/EN/ItemName.json` (`"Base.3030Box": "Box of .30-30 Rounds"`), not in this file's
  history: **this mod shipped two wrong shapes in a row** — `ItemName_Base.CarvedArrow` from the
  first translation commit through 1.3, then bare `CarvedArrow`, before the format was checked
  against vanilla and the bytecode and corrected in 1.4. Item names had never once been
  translated. The other four categories *are* free-form and match vanilla's conventions already
  (`IGUI_`, `Sandbox_`, `Tooltip_`, bare recipe names).
- **Character-trait labels are `IGUI_RadArchery_Trait*` in `IG_UI.json`, not `UI_`.**
  `Translator` sends `UI_` keys to a `UI.json` this mod does not ship; they resolve once at
  script parse, so a language switch needs a restart (`archery-traits.md`).
- **The Options -> Mods panel text is `IGUI_RadArchery_ModOptionsTitle` and `IGUI_RadArchery_OptCrossbowCockFailed[Tip]`**, plus `IGUI_RadArchery_CrossbowNotCocked`, in `IG_UI.json` in all six languages (`crossbow.md`).
- **A `LearnedRecipes` marker needs a `Recipes.json` key, or its tooltip line shows the raw id.**
  A literature item's tooltip prints "Teaches: %1" per entry through `Translator.getRecipeName`,
  which falls back to the raw name (`Literature.java:155-160`, `Translator.java:678-689`). The
  crossbow field guide's `RadArcheryUnidentifiedFlyingBoltsLearned` has one in all six languages
  (verified in game, 2026-10-21); the three Bowyer markers got theirs the same day, not yet seen
  in game (`bowyer-magazines.md`). The item's own text goes in `Tooltip.json` through a `Tooltip =` field,
  which renders on literature too (`crossbow.md`).
- **The Handbook block exists in CN, EN, ES and FR only.** IT and PTBR's `IG_UI.json` carry just
  five Handbook keys (the detonate/ignition fields and the Crossbow page), so the rest, the field
  guide's two keys and its Skill books paragraph included, fall back to English there by design
  (`archery-handbook.md`).
- **Every item a player can see needs an `ItemName` key**, or it renders its English
  `DisplayName` in all four languages — the same silence, arrived at by omission. The audit
  fails on a missing one; genuinely invisible items (the off-hand display props, the tracer
  registrars) are listed in `UNTRANSLATED_ITEMS` in the audit **with the reason**, and a stale
  entry there is itself a failure.
- **UTF-8, no BOM, or translation loading dies for the whole game.**
  `Files.readString(Path)` is the single-arg overload — fixed to UTF-8, `CodingErrorAction
  .REPORT` — so a file an editor saved as ANSI/Cp1252 throws `MalformedInputException` the
  moment it contains an accented character, rethrown as `RuntimeException("JSON Error in: ...")`.
  For Italian and Brazilian Portuguese that is immediate. `readString` does not strip a BOM
  either, so U+FEFF reaches the `JSONObject` constructor and throws "A JSONObject text must
  begin with '{'". Both are the first things `translation-audit.py` checks.
- **The marker key encodes the language**: `HEADER_<Category>_<LANG>_RadArchery`. Copying an EN
  file and forgetting to change it is caught by the audit.
- **A translation must carry exactly the `%<digit>` placeholders its EN string has — no more,
  no fewer.** Translator rewrites `%1` to `%1$s` for any value matching `.*%\d+.*` and then
  feeds it the `getText` arguments. Three EN keys use that deliberately —
  `IGUI_RadArchery_Nock`, `_Unnock`, `_NockInBow` take the arrow or bow name — so a translation
  that drops the `%1` silently loses that name, and one that invents a `%1` (a translator
  writing "50%1") gets mangled output. The audit compares the two sets per key and fails either
  way; an empty value is exempt, since it falls back to English whole.
- **Nothing else needs changing to add a language** — no `mod.info` field, and no
  `language.txt` (that file registers a *new* language with `Languages`; PTBR and IT are already
  registered by vanilla). `tools/sync-workshop.ps1` needs no edit either: `42/` is a junction, so
  new folders under it ship automatically.
- **`Mod.json` is a sixth category this mod does not use.** `Translator.readModTranslation` reads
  keys `name` and `description` from it to localise the mod's entry in the mod list. Worth adding
  if a translator offers one.

Translation files load at **startup only** — `/reloadlua` does not re-read them.

## Family wording: one helper

The slingshot says "Load / Unload / Load in %1" where a bow says "Nock": three keys
(`IGUI_RadArchery_Load`, `_Unload`, `_LoadInSlingshot`) in all six `IG_UI.json`, picked by
`RadArchery.verbKey(launcherType, verb)` over `RadArchery.LauncherVerbKeys` at the three call sites
in `RadArcheryArrowSelect.lua`. No handler spells a wording key (`slingshot.md`).

## Audit

`python tools/translation-audit.py` checks every non-EN language folder against EN: folder name
valid, category filenames known, UTF-8 with no BOM, parses as a JSON object of strings, marker key
names the right language, no key EN lacks, and the same `%<digit>` placeholders EN has on every
key it translates. Untranslated and absent keys are reported as notes,
not failures — they fall back to English by design. Every defect it catches is either silent
in-game or takes down translation loading for the whole game at startup. It carries its own
negative tests — seventeen as of 1.4, each confirmed to fire.

It also reads the item roster out of `42/media/scripts` and holds `ItemName` to it: every key
must be the full type of an item the mod ships, and every item must have a key unless it is
exempted with a reason. **EN alone is checked there, and that is sufficient** — a key EN does
not have is already a hard failure, so every other language's `ItemName` keys are a subset.
That check is the one that would have caught the two wrong key shapes; the rest of the audit
passed cleanly on both, because both were wrong in EN too and the audit's only reference *was*
EN. It degrades to a note when the scripts are absent, as the vanilla-language check does.
