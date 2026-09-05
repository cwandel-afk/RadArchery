---
paths:
  - "42/media/scripts/literature/*.txt"
  - "42/media/lua/server/RadArcheryBooks.lua"
---

# Archery skill books — two halves joined by a string

> **Retired audits.** `skillbook-audit.py`, `icon-audit.py` were removed on 2026-09-01 when the audit set was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

Five tiers, mirroring vanilla's Aiming and Reloading books exactly
(`media/scripts/generated/items/literature.txt`). The item half is
`scripts/literature/RadArcheryBooks.txt`; the Lua half is `lua/server/RadArcheryBooks.lua`.

**Neither half validates the other, and the join is a free-form string.** `SkillTrained` is
stored verbatim (`Item.java:2970-2971`) and handed to `Literature.setSkillTrained` (`:2049`);
nothing in Java ever resolves it to a perk. The resolution is one Lua table lookup —
`SkillBook[item:getSkillTrained()]` (`ISReadABook.lua:105`). So `SkillTrained = Archery` with no
`SkillBook["Archery"]` entry is not an error: `ISReadABook` tests `if SkillBook[...] then` at
`:80` and skips the award. The book reads to completion, consumes the hours and trains nothing.
It also errors the inventory context menu on right-click — `ISInventoryPaneContextMenu.lua:1061`
indexes the missing entry with no nil check.

## Registration is conditional, and the failure case is LOUD

If `42/media/perks.txt` did not parse, `Perks.Archery` is nil and there is no safe entry to write.
**Both choices are bad and they break in different places**, so `registerSkillBook` picks
deliberately rather than by oversight:

- **Registering with `perk = nil`** keeps the inventory context menu safe — it guards with
  `SkillBook[...].perk and ...` (`ISInventoryPaneContextMenu.lua:1061`) and short-circuits — but
  `ISReadABook.lua:39` does **not** guard, and calls `getPerkLevel(nil)`, which throws the moment
  the book is read.
- **Not registering** throws in the context menu instead (`:1061` indexes the nil entry), on
  right-click, before anything is read.

The mod takes the second: a missing `perks.txt` is a hard-broken install that `RadArcheryXP.lua`
already reports twice, and a book that cannot be read at all beats one that appears readable and
errors mid-action. **What matters is that it prints.** Do not convert that branch into a silent
`if ... then return`.

## A table entry is the whole mechanic

Everything else — the reading action, the timed progress, the "already read" greying, the
multiplier and its expiry — is vanilla's and works on a **mod** perk unassisted, provided the perk
is in that table. `addXpMultiplier` lands inside `IsoGameCharacter$XP.AddXP` (`:18203-18206`),
written against `PerkFactory.Perk` generically with no vanilla-only branch:

```java
float multiplier = this.getMultiplier(type);
if (multiplier > 1.0F) { amount *= multiplier; }
```

So the bonus applies to this mod's own award in `RadArcheryXP.lua` without that file knowing books
exist. **Note the `> 1.0F` guard** — a tier of 1.0 would be silently inert. The multiplier is not
permanent: `AddXP` removes it once the perk passes the book's `maxLevel` (`:18229-18234`), which is
what makes a tier's two levels the extent of its help.

**Multiplayer crosses correctly in both directions.** `GameServer.addXp` passes
`doXPBoost = true` (`GameServer.java:1914`), so the server's `AddXP` applies the same multiplier;
the global `addXpMultiplier` routes through `GameServer.addXpMultiplier` when `isServer()`, which
applies it server-side and sends the `AddXPMultiplier` packet on to the client (`:1923-1926`). On
an MP client the global applies locally only (`LuaManager.java:9903-9909`) — vanilla's own
behaviour for every skill book in the game, not a gap here.

## The numbers, and why each is load-bearing

- **The ladder is 1.5 / 2.5 / 4 / 6 / 8, not 3 / 5 / 8 / 12 / 16.** Vanilla runs two: the high one
  for crafting skills, this halved one for the **combat** skills — Aiming and Reloading, and
  nothing else (`XPSystem_SkillBook.lua:164-179`). Archery is a combat skill and sits beside those
  two under `parent = Firearm` in `42/media/perks.txt`, so it takes their ladder. Copying the
  crafting numbers would make archery books twice as strong as the firearm books they model.
- **`LvlSkillTrained` must be exactly 1, 3, 5, 7 or 9.** `ISReadABook.lua:492-502` selects the
  multiplier by switching on those five values and prints `ERROR: book has unhandled skill level`
  for anything else — after which the book still reads, still consumes the hours, and multiplies
  nothing. `NumLevelsTrained` and `NumberOfPages` are vanilla's verbatim.
- **`ItemType = base:literature` is the only type field, and `Type =` cannot substitute.**
  `Item.java:2043` is what selects the LITERATURE branch and constructs a `Literature` at all;
  `Type = ...`, which the rest of this mod's items carry, has **no parse branch in `Item.java`**.
  Without `ItemType` you get a normal `InventoryItem` with every literature field inert and no way
  to read it. Adding a `Type` line here would be inert, not merely redundant.

## The art is vanilla's, and this mod ships none of its own

`Icon`, `StaticModel` and `WorldStaticModel` are `BookReloading`'s, verbatim — the Reloading manual
is the closest vanilla analogue, and reusing it means the books already look right on the ground,
in the hand and in the inventory with nothing to tune. **That is why there is no `model` block and
no mesh, texture or icon PNG for these items.** `model Book13` / `Book13_Ground` /
`BookClosed13_Ground` are declared in `media/scripts/generated/models_items.txt:4361-4385` and
resolve by name through the script manager's global registry; `Icon = Book13` resolves to the
texture `Item_Book13`, which lives in vanilla's `media/texturepacks/UI2.pack` rather than as a
loose file. Both audits know to look there — see `icon-audit.py`'s vanilla branch and
`skillbook-audit.py`'s model check — so **do not "fix" a passing audit by copying vanilla art into
this mod.**

**The ground model splits at tier 4, and that split is vanilla's.** `BookReloading1-3` use
`Book13_Ground` (mesh `WorldItems/BookOpen`); 4-5 use `BookClosed13_Ground` (mesh
`WorldItems/BookClosedNew`). An open book for the early tiers, a closed one for the advanced.

## Where they spawn

Camping, fishing and hunting stores, and libraries — `BOOK_LISTS` in `RadArcheryLoot.lua`. The
placement is authored, not inherited: the first cut mirrored vanilla's `BookAiming` lists and put
an archery manual on an army surplus shelf while every bow in the mod waited in the hunting lodge.
It is the one part of this feature that is a design decision rather than a copy of vanilla's, and
[[loot]] holds the reasoning and the room-by-room audit.

## Audit

`python tools/skillbook-audit.py` owns the join: the item's `SkillTrained` spelling against the
`SkillBook` table's key, `LvlSkillTrained` on the five legal rungs, `ItemType = base:literature`,
the model and icon names resolving against the installed game, and the multiplier ladder — which
it **re-derives from the installed game** rather than hardcoding, because a hardcoded copy of
someone else's balance number goes stale silently.

It also owns the placement's **wiring** — `BOOK_LISTS` exists and holds more than one list, all
five tiers are injected, and `BOOK_TIER_SCALE` still thins them — but not the placement itself,
which is `loot-audit-offline.lua`'s. Eight negative tests were run against those checks; each was
confirmed to fire.

Related: [[archery-skill-xp]], [[loot]].
