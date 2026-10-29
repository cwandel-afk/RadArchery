---
paths:
  - "42/media/lua/server/RadArcheryXP.lua"
  - "42/media/lua/shared/TimedActions/RadArcheryNockAction.lua"
  - "42/media/perks.txt"
  - "42/media/sandbox-options.txt"
---

# Archery skill — the perk and its XP

> **Retired audits.** `archery-skill-audit.py`, `xp-award-test.lua` were removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

A custom ten-level perk declared in `42/media/perks.txt`, the only entry point the engine offers
(`CustomPerks.init` reads `<mod>/<version>/media/perks.txt`, `CustomPerks.java:25-42`, then
publishes it to the Lua `Perks` table, `:64-71`). `parent = Firearm` is what groups it beside
Aiming and Reloading — `ISCharacterInfo.loadPerk` buckets by `getParent()`. XP persists by perk id
with no save code (`IsoGameCharacter.java:18316`).

**It fully replaces Aiming for bows**, in two halves. This file is half (1); half (2) is
`archery-skill-aiming.md`. **The crossbow joins both halves only behind the boolean sandbox option
`RadArchery.CrossbowUsesArchery`, default off** (`crossbow.md`): every site below asks
`RadArchery.weaponUsesArchery(weapon)` -- a bow always, the crossbow only while the option is on --
never `RadArchery.Bows` directly.

**The slingshot counts unless `RadArchery.SlingshotUsesAiming` is on** (boolean, default off,
`slingshot.md`): `usesArchery` returns true for a `Slingshots` type unless its third flag is a
literal `true`. **Off**, its zombie hits and Archery Target hits train Archery at the bows' rates.
**On**, it trains Aiming at half vanilla's firearm rate and no Archery -- *A slingshot on Aiming*
below. **A marble load pays nothing in either mode** (*Nocking an arrow*, below). The callers of
`weaponUsesArchery` are this file's wrapper and award, the Archery Target and the slingshot's
branch of the aiming fold; the nock and the crossbow's fold do not call it (`crossbow.md`).

## (1) Intercepting vanilla's ranged XP

`lua/server/RadArcheryXP.lua` removes vanilla's `xpUpdate.onWeaponHitXp` listener and registers a
wrapper: a weapon that passes `weaponUsesArchery` (file-local `countsAsArchery`) has its Aiming
award suppressed, everything else is delegated to the original function untouched.
Vanilla awards ranged XP from **Lua**, not Java — `XP.AddXP(HandWeapon, int)` is `@Deprecated` and
empty (`IsoGameCharacter.java:18309`) — which is the only reason this is interceptable. The live
path is `CombatManager.java:1110` firing `OnWeaponHitXp`, listened to by `xpUpdate.onWeaponHitXp`
(vanilla `media/lua/server/XpSystem/XpUpdate.lua:50`), whose ranged branch (`:80-85`) keys off
`weapon:isRanged()` — true for every bow.

Do not "simplify" this to subtracting the Aiming XP back: vanilla's award can cross a level
threshold and fire `LevelPerk` plus the level-up sound (`:18239-18250`), so a compensating negative
award produces a phantom Aiming level-up on every bow hit near a threshold. It would also need a
special case at Aiming 10, where the `newXP > maxXP` clamp (`:18223-18226`) means vanilla awarded
nothing but the subtraction would still bite.

**Known limitation: if another mod performs the same Remove-and-wrap on `OnWeaponHitXp`, both
wrappers delegate to vanilla and non-bow weapons receive DOUBLED XP.** The Lua event API cannot
enumerate registered listeners, so this is undetectable in code — the install line printed at load
is what makes it diagnosable from `console.txt`. There is also a **degraded path**: if
`xpUpdate.onWeaponHitXp` is not found (a game patch renaming it), vanilla's Aiming award cannot be
removed and bows train **both** skills. That case prints its own loud line rather than failing
quietly.

**The wrapper no longer awards anything** — it only suppresses vanilla's Aiming award for bows (the
slingshot with its option off, the crossbow with its option on) and keeps the favourite-weapon
counter.

**With the option on, the crossbow is exactly a bow here.** Its zombie hits award
`ARCHERY_XP_PER_HIT` through the same `awardArchery`, with every guard unchanged, and its hits on
**animals and NPCs award neither Aiming nor Archery** -- as for a bow (zombies only, below);
accepted by the user 2026-10-21. **The Amateur Archer / Bowyer boosts apply with no code**: `AddXP`
keys the boost on the perk (`IsoGameCharacter.java:18125`), not the weapon, so the
`getPerkBoost == 0` ×4 gate behaves as for a bow (`archery-traits.md`). Verified 2026-10-21 in SP
(the Amateur Archer boost included) and on a dedicated server: crossbow hits trained Archery and no
Aiming, and with the option off they trained Aiming and no Archery. Cock and load keep vanilla
Reloading XP either way; there is no crossbow nock XP.

### A slingshot on Aiming: vanilla's own award, at a fraction of `hitCount`

Added 2026-10-23 behind `RadArchery.SlingshotUsesAiming` (default off), **verified in SP and on a
dedicated server** (`2026-10-23-slingshot-uses-aiming-plan.md`, its `## Verification` section).
A slingshot with the option on fails `countsAsArchery`, so the wrapper delegates it to vanilla --
but with `hitCount × RadArchery.weaponAimingXpScale(weapon)` (`SlingshotAimingXpScale = 0.5`, a
registry constant, not a slider) instead of `hitCount`. Every other non-Archery weapon gets
`weaponAimingXpScale == nil` and the untouched `hitCount`. **It takes over vanilla's mechanism
rather than adding a parallel one.**

- **Why it lands exactly half.** `hitCount` is read in two places only: the ranged branch
  (`XpUpdate.lua:80-85`, `xp = hitCount`, ×2.7 below Aiming 5, `addXp(owner, Perks.Aiming, xp)`)
  and the melee test at `:88` (`hitCount > 0 and not weapon:isRanged()`). `damage` feeds only the
  melee `exp`. And `AddXP` is linear in its amount -- boost `mod`, perk and sandbox multipliers,
  then the `maxXP` clamp (`IsoGameCharacter.java:18175-18196`) -- so half in is half landed, with
  vanilla's 2.7 rule, the favourite counter and every engine multiplier kept and none restated.
  Pre-engine amounts: 1.35 below Aiming 5, 0.5 from 5 (a firearm: 2.7 / 1).
- **The ×0.25 is NOT cancelled**, unlike the Archery awards' ×4: "half of vanilla" means half of
  what a firearm hit lands, and vanilla does not cancel it for Aiming either.
- **The favourite-weapon counter is not touched on this branch.** Vanilla's delegated call updates
  it (`XpUpdate.lua:63-70`); calling `updateFavouriteWeapon` as well would count the hit twice.
- **No Archery award.** `installHitHook` tests the same `countsAsArchery`, so `OnHitZombie` pays
  nothing for a slingshot on Aiming.
- **It rides vanilla's event, with vanilla's semantics** (user-accepted, 2026-10-23). In SP the
  trigger is gated on `!ignoreHitCountDamage` (`CombatManager.java:1133-1134`), so only **rolled**
  hits pay -- the reason the Archery award moved to `OnHitZombie`. On a server it fires from
  `WeaponHit.process` with no roll gate (`WeaponHit.java:99-101`). It also pays for **animals and
  NPCs**, where the Archery award is zombie-only. The SP-vs-server felt rate was not measured.
- **Degraded path:** with `xpUpdate.onWeaponHitXp` missing, vanilla's own surviving listener pays
  a slingshot on Aiming its **full** Aiming XP; the `DEGRADED` print says so.
- **Unconfirmed:** whether vanilla pays Aiming for a ranged-weapon shove while the slingshot is on
  Aiming (the wrapper hands vanilla 0.5 there like any non-Archery weapon) -- not traced, nothing
  seen in play.

### The favourite-weapon counter is stale-until-relog in MP, and that is vanilla's behaviour

Traced 2026-08-17. **Do not "fix" this and do not call `transmitModData()` from the XP path.**
`updateFavouriteWeapon` is byte-for-byte faithful to `XpUpdate.lua:63-70` — same key
(`"Fav:" .. displayName`), same table, same host — so a bow is exactly as able to become the
favourite weapon as a shotgun is, and no less. It is mirrored explicitly because the bow branch
returns before ever reaching vanilla's delegated call. Vanilla's `isShove` gate
(`XpUpdate.lua:54-57`, true only when a BareHands hit connects with something off the floor) is
**intentionally not reproduced rather than silently dropped** — a bow's `getType()` is never
`"BareHands"`, so that branch is structurally unreachable here. Note the counter rides the
`OnWeaponHitXp` wrapper — rolled hits only, vanilla's own basis — which is a *different* set of
events from the award, which fires on every arrow that connects. The whole chain:

- **Written on the server.** In MP `OnWeaponHitXp` fires only from `WeaponHit.process`
  (`WeaponHit.java:99-101`), so the write lands in the *server's* `IsoPlayer` modData.
- **Read on the client.** `ISCharacterScreen.loadFavouriteWeapon` (`:650-661`) scans
  `self.char:getModData()` for `^Fav:(.+)`.
- **Nothing syncs player modData live.** It moves only on an explicit `transmitModData()`
  (`IsoObject.java:5020-5030`), which no XP code calls; `syncXp` / `syncStats` / `syncHealth`
  (`NetworkPlayerManager:30-41`) carry none of it.
- **It does persist, and it does arrive — at the next login.** The server periodically saves its
  own copy (`NetworkPlayerManager:27-28` → `ServerPlayerDB.NetworkCharacterData` → `player.save`
  at `:354`), and `IsoMovingObject.save:698-700` writes the modData table — the field is named
  `table`, not `modData`, which is why grepping for the latter suggests it is never persisted.
  On login `LoadPlayerProfilePacket.processServer` hands the client those exact bytes
  (`rs.getBytes(5)` → `networkProfile.character[i]`) and the client builds its player from them.
- **A client-side `transmitModData()` destroys it.** `ObjectModDataPacket.parse` calls
  `getModData().load(...)`, which `wipe()`s before reading (`PZNetKahluaTableImpl:510-521`) — a
  whole-table replace, not a merge. Vanilla pushes from the client in `ISHotbar.lua:676`,
  `ISWidgetTitleHeader.lua:519` and `IsoPlayer.setUnwanted` (`:8826-8830`), so touching the hotbar
  replaces the server's table with the client's and takes every `Fav:` counter with it.

Calling `transmitModData()` from our hook would push the server's table down on **every arrow that
connects** — a packet per hit, and a `wipe()` of the client's player modData each time, taking
hotbar state, favourite recipes and unwanted-item flags with it. The counter is cosmetic; that
trade is not worth making, least of all for a key vanilla treats the same way.

**The award lives on `OnHitZombie`** (`installHitHook`), and the split from the `OnWeaponHitXp`
wrapper is deliberate: `OnWeaponHitXp` does **not** fire for every arrow that damages a zombie. On
a failed hit-chance roll, `FirearmUseDamageChance` at its default of 2
(`SandboxOptions.java:247`) makes `CombatManager` bypass the `continue` at `:728` and set
`ignoreHitCountDamage`; it still calls `hitObject.Hit(...)` at `:1101` with damage intact
(`bIgnoreDamage |= ignoreHitCountDamage` only lands at `:1177`, after the fact), while the XP
trigger at `:1109` is gated on `!ignoreHitCountDamage` and skipped. So roughly half of all bow
kills awarded nothing. `OnHitZombie` fires at the very top of `IsoZombie.Hit`
(`IsoZombie.java:1363`), before the `super.Hit` that resolves damage and before `avoidDamage` /
the `WeaponHitCharacter` hook can zero it — so it is the literal "an arrow connected" signal,
which is what players asked for. **Zombies only, deliberately: bow hits on animals and NPCs no
longer train Archery.**

**The award sat on `OnWeaponHitCharacter` until 2026-08-11 and never fired once in the shipped
v1.0**, because its guard called the STATIC `IsoPlayer.isLocalPlayer(wielder)` — overloaded at the
same arity on `(IsoGameCharacter)` (`IsoPlayer.java:6552`) and `(Object)` (`:6556`). **That is the
same Kahlua overload shape that made `ItemContainer.AddItem` silently add nothing here**, and it
is now the second time it has cost this project a release. Use the arity-0 **instance**
`isLocalPlayer()` (`:6538`), which is not declared on `IsoGameCharacter` at all, so a non-player
wielder falls out on a nil check rather than a dispatch.

## Multiplayer: the award runs on the SERVER, and `isLocalPlayer()` cannot gate it

**Fixed 2026-08-17. Before that, multiplayer awarded no Archery XP at all** — the award ran only
where it could do nothing, and was skipped where it would have worked. Two engine facts:

- **`addXp` is a silent no-op on an MP client.** Its whole body dispatches under
  `GameServer.server` or under `!GameClient.client`, and nothing else
  (`LuaManager.java:9893-9899`). With `GameClient.client` true it falls off the end. No
  exception, nothing in `console.txt`.
- **`IsoPlayer.isLocalPlayer()` opens with `if (GameServer.server) return false;`**
  (`:6538-6540`). On a dedicated server it is false for every player — there is no local player
  there to be.

So the guard must be `awardRunsHere()` (`not isClient()` — literally "`addXp` will dispatch",
since `isClient`/`isServer` return those exact two flags, `LuaManager.java:3921-3934`) plus
`awardableWielder()` (presence of the arity-0 method as the *is-an-IsoPlayer* test, then
`isServer() or wielder:isLocalPlayer()`). **Do not collapse these back to one
`isLocalPlayer()` call.** On the server every `IsoPlayer` passes, NPCs included, which is safe:
`GameServer.addXp` resolves `getConnectionFromPlayer` first and returns on null
(`GameServer.java:1909-1921`).

**MP XP is server-authoritative and vanilla works the same way.** `CombatManager`'s
`OnWeaponHitXp` trigger is gated `!GameClient.client && !GameServer.server` (`:1109`) — SP only —
and the MP trigger is a *different* one in `WeaponHit.process`, gated `GameServer.server`
(`WeaponHit.java:99-101`). That means the `OnWeaponHitXp` wrapper half of this file was always
correct in MP; only the `OnHitZombie` award was broken.

**`OnHitZombie` does reach the server.** A ranged hit sends `PlayerHitZombie` exactly as a melee
one does (`CombatManager.java:1139` → `GameClient.java:1278-1294`), and
`PlayerHitZombiePacket.process()` → `hit.process(...)` → `target.Hit(...)` (`WeaponHit.java:99`)
runs `IsoZombie.Hit` server-side with the real wielder. `isDoShove()` is trustworthy there too:
`PlayerHit.preProcess()` runs `wielder.process()` (`:84-86`), applying the packet's shove flag via
`setDoShove` (`network/fields/hit/Player.java:105`) before `process()`. The award reaches the
client's skill panel through the ordinary `PlayerXp` packet, which serialises the whole xp map
(`PlayerXpPacket.write` → `XP.save`) and so carries a custom perk with no help.

`lua/server/` is **not** the reason this broke — `GameLoadingState.java:150` calls
`LuaManager.LoadDirBase("server")` unconditionally, MP clients included, and `GameServer.java:1454`
loads it on the server. The file runs in all three deployments; only its guards were wrong.
`Perks.Archery` exists server-side too (`GameServer.java:1402-1403` runs `CustomPerks.init`).

Removal is by stored reference (`RadArchery._xpWrapper` / `_xpDamageHook`), never a boolean guard,
because reloading vanilla's `XpUpdate.lua` re-adds its listener — a guard that made us skip would
leave both registered and double every gun's Aiming XP. (Reloading it takes
`/reloadlua "XpUpdate.lua"`; a bare `/reloadlua` cannot do this.)

## Two traps in the `OnHitZombie` listener

**Argument order.** `OnHitZombie` passes `(zombie, wielder, bodyPart, weapon)` — the **zombie
first** — not `OnWeaponHitCharacter`'s `(wielder, victim, weapon, damage)`. Transcribing the old
order onto this event fails **silently**: `countsAsArchery(bodyPart)` simply returns false, the
award never fires, and nothing appears in `console.txt`. Do not "tidy" those parameter names.

**`isDoShove` is the fourth guard and is load-bearing.** Shoving with a bow in hand still routes
through `Hit()` with the bow as the weapon (`CombatManager.java:1179-1181`), and a shove is not
archery.

`RadArchery._xpDamageHook` is removed on every install as **dev-loop insurance only**: a
`/reloadlua` in a session that had already loaded the pre-2026-08-11 version of this file leaves
that version's `OnWeaponHitCharacter` listener registered, and both would fire. Harmless on a fresh
game.

**Watching the award live:** log `owner:getXp():getXP(Perks.Archery)` either side of the `addXp`
call *and* surface it with `HaloTextHelper.addText` — `console.txt` is buffered and may not flush
until the game exits, which is what made this hard to observe the first time. A landed value of
`ARCHERY_XP_PER_HIT` per connecting hit below Archery 5 is correct; the value *passed* to `addXp`
is four times that.

## The rate

**`ARCHERY_XP_PER_HIT` is the value that LANDS, not the value passed to `addXp`.** It is `0.8` per
connecting hit below Archery 5, retuned from 1.35 on 2026-08-11 after in-game testing. **Change
that one constant and nothing else.**

The distinction is load-bearing: `AddXP` sets `mod = 0.25` for any perk absent from the
descriptor's XPBoostMap (`IsoGameCharacter.java:18169-18171`, exempting only
Sprinting/Fitness/Strength). Professions populate that map (`SurvivorDesc.java:151`) and, since
2026-10-08, so do this mod's **Amateur Archer** (Archery 2) and **Bowyer** (Archery 1) traits via
`applyTraits` (`archery-traits.md`). So the handler multiplies by **4** to cancel the quartering
for an unboosted character, and hands `addXp` 3.2 to land 0.8. The ×4 is gated on
`getPerkBoost(...) == 0` so it never stacks on a real boost: boost 1 lands 0.8, boost 2 lands
1.33x, boost 3 (both traits) 1.66x — verified in game. **Fletching deliberately has no such gate**:
its awards are authored at 4x with no boost check, so a Bowyer lands 4x (`arrow-crafting.md`). Above Archery 5 the award is **divided** by 2.7, mirroring
vanilla's ranged shape where that bonus applies only below level 5 (`XpUpdate.lua:82-83`) —
written as a division so the constant stays the literal landed value at the levels players
actually occupy.

**0.8 deliberately gives up vanilla parity:** the old ×0.5 existed because we award on every arrow
that CONNECTS while vanilla awards only on arrows passing the hit-chance roll, so halving kept the
rate per arrow *fired* equal to a firearm's. At 0.8 it is about 0.59× vanilla. That is a chosen
balance decision. Player-facing rate tuning belongs in the `MultiplierConfig.Archery` sandbox
slider.

## Nocking an arrow awards Archery, not Reloading

Added and verified in game 2026-09-22. **The award is not in this file.**
`RadArcheryNockAction:animEvent` owns it, because what it displaces is vanilla's Reloading award
inside `ISReloadWeaponAction:animEvent`'s `loadFinished` branch (`:198-210`) — and that same
branch is the one that calls `loadAmmo`.

**The branch is COPIED rather than delegated-and-corrected**, the choice `RadArcheryUnnockAction`
already makes for its own: delegating would award Reloading first, and vanilla's award can cross a
level threshold and fire `LevelPerk` plus the level-up sound, so taking it back afterwards is the
phantom level-up banned two sections up.

- **`NOCK_ARCHERY_XP = 0.25` is the LANDED value**, routed through `RadArchery.archeryXpAmount`
  like every other award here, so the ×4 boost cancellation and the ÷2.7 above Archery 5 are
  shared rather than restated. Deliberately under a connecting hit's 0.8 and the target's 0.5:
  nocking risks nothing and happens once per shot, so hits stay the real training.
- **Vanilla's `ZombRand(chance)` roll is dropped, not overlooked.** It exists to make an integer
  1-XP award granular at Reloading 5+; ours is already fractional, so every nock pays.
- **No `awardRunsHere()` guard, because the branch already is one.** The award sits under
  vanilla's own `if not isClient()`, which is that function's condition exactly. In MP it is the
  server's copy of the action, replayed through `NetTimedAction`, that pays.
- **Un-nocking awards nothing**, as vanilla's `ISUnloadBulletsFromFirearm` awards nothing.
- **A marble load awards nothing, in either mode** (user, 2026-10-23, verified in SP and on a
  dedicated server): `animEvent` pays the token only when
  `RadArchery.Slingshots[self.gun:getType()] == nil`, so the slingshot earns XP from hits alone.
  **This is a table-key test, not `weaponUsesArchery`** -- the nock is not a caller of the
  predicate, and `SlingshotUsesAiming` does not change it. Vanilla's Reloading award is displaced
  by the copied branch for the slingshot too, so its load pays nothing at all. Bows keep the 0.25.

## `sandbox-options.txt` is load-bearing

`AddXP` dereferences `getOptionByName("MultiplierConfig." + perk)` with no null check
(`IsoGameCharacter.java:18185`), so without a `MultiplierConfig.Archery` option every Archery XP
award NPEs on a game with the global XP multiplier toggle off. That option's **`page = Character`
is separately load-bearing, for the UI rather than the crash**: `ServerSettingsScreen.lua:5136`
adds a custom option to the settings screen only when `getPageName()` is non-nil, so a page-less
option registers fine — NPE closed, nothing crashes — while rendering no slider at all.
`Character` is the vanilla page holding the XP multipliers (`:4966-5036`), and custom options
append, so Archery lands after Glassmaking. Its label resolves through
`Translator.getText("Sandbox_" + shortName)` (`SandboxOptions.java:1367`) where `shortName` is the
segment after the dot (`:1341-1342`), hence `Sandbox_Archery` in `Translate/EN/Sandbox.json`.

Custom perks also train at 0.25× unless a trait or profession lists the perk — the same rate
Aiming trains at for a character with no firearm profession.

**Audit:** `python tools/archery-skill-audit.py` fails on `Events.OnWeaponHitCharacter.Add`, on a
missing `Events.OnHitZombie.Add`, on the ambiguous static `IsoPlayer.isLocalPlayer(x)`, and on the
loss of either `isClient()` or `isServer()` from the award path. Full coverage is in
`archery-skill-aiming.md`.

`luajit tools/xp-award-test.lua` drives the real `OnHitZombie` listener with `isClient()` /
`isServer()` stubbed to each of the three deployments and asserts what lands: the rate, the
guards, and — the point of the file — that the server awards while the MP client defers. Every
assertion in its MP-server block failed before the 2026-08-17 fix and passes now. It also pins the
`OnWeaponHitXp` wrapper's delegation and the favourite-weapon counter.
