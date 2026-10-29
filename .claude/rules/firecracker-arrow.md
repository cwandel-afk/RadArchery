---
paths:
  - "42/media/lua/shared/RadArcheryFirecracker.lua"
  - "42/media/scripts/crafting/RadArcheryFletchingSpecialRecipes.txt"
  - "42/media/lua/server/RadArcheryRecovery.lua"
  - "42/media/lua/shared/RadArcheryMissedArrow.lua"
  - "42/media/lua/shared/RadArcheryTarget.lua"
  - "42/media/lua/shared/TimedActions/RadArcheryNockAction.lua"
---

# The Firecracker Arrow: a vanilla firecracker where the arrow stops

`Base.RadFirecrackerArrow` is a Fletched Arrow with a firecracker taped to the tip. It nocks only
with a lighter or matches carried, and wherever the shot stops — zombie, miss landing or Archery
Target — **the authoritative host builds the same `IsoTrap` the engine builds for a thrown
`Base.Firecracker`**: same `FireCrackerExplode` sound, same 80-tile noise, zombies pulled toward
it. The arrow always breaks and leaves a `Base.RadBrokenFletchedArrow` there. **Shipped
2026-10-06, verified in single player and on a dedicated server with a second player watching**
(`2026-10-06-firecracker-arrow-plan.md`, its `## Verification` section).

**There is nothing to invent.** `IsoMolotovCocktail.Explode()` builds
`new IsoTrap(character, weapon, cell, square)` from the firecracker `HandWeapon` and, because it
is an *instant* explosion, calls `trap.triggerExplosion()` (`IsoMolotovCocktail.java:118-138`).
`triggerExplosion()` plays `ExplosionSound` and raises `WorldSoundManager.addSound(..., NoiseRange,
...)` (`IsoTrap.java:418-457`). `NoiseRange = 80` and `ExplosionSound = FireCrackerExplode` come
from the vanilla item script (`weapon.txt:18968-18994`). "Popping for several seconds" is the
sound event itself — `HandWeapon.isInstantExplosion()` (`HandWeapon.java:2623`) is true for the
firecracker, so there is no countdown and no duration to model. The script's `FireRange` and
`ExplosionRange` are 0: **noise only**, no fire, no damage beyond the arrow's own hit.

## The lever differs per deployment — copy vanilla's two paths, never a third

The firecracker's half lives in `RadArchery.detonateFirecracker(player, square)` in
`RadArcheryFirecracker.lua`, and every firecracker hook calls it. Since 2026-10-25 the trap itself
is built by a file-local `placeAndTrigger(player, weapon, square)` in the same file, shared with
the shotgun primer's `RadArchery.bangPrimer` (`shotgun-primer.md`): the constructor and the
per-deployment branch below, unchanged, while the igniter lookup, `instanceItem` and the spend stay
in `detonateFirecracker`. Nothing outside `placeAndTrigger` builds a trap.

| Host | What runs | Why |
|---|---|---|
| **Dedicated server / co-op host** (`isServer()`) | `IsoTrap.new(player, weapon, cell, square)` then `trap:place()` | `place()` (`IsoTrap.java:401-408`) is vanilla's server shape: `AddTileObject`, then `AddExplosiveTrap` sent to every client, then `triggerExplosion()`. Each client's `processClient` builds, adds and triggers a local trap; the server's trigger relays the sound and raises the **server's** noise, which is what moves server-simulated zombies (`AddExplosiveTrapPacket.java:105-159`). Vanilla Lua does exactly this from a server-run action: `ISPlaceTrap.lua:47-48` |
| **Single player** | the same constructor, then `if trap:shouldPlaceInWorldAfterThrowing() then square:AddTileObject(trap) end`, then `if trap:isInstantExplosion() then trap:triggerExplosion() end` | Byte-for-byte `IsoMolotovCocktail.Explode()`'s non-client branch. A firecracker is never placed, so the sound plays from a free emitter, exactly as a vanilla throw does in SP |
| **MP client** | **never** — `detonateFirecracker` `error()`s | The server's packet already builds the trap on every client; a client-built one would double the sound. Same shape as `RadArchery.landMissedArrow` |

**The four-argument `IsoTrap.new` is the one constructor of that arity** — the other
four-parameter `IsoTrap(...)` in the jar is a private method. Call `triggerExplosion()` with no
argument: the `(boolean)` overload is `@Deprecated` and does nothing when passed true.

### A bare `triggerExplosion()` on a server is SILENT — and still raises the noise

`playExplosionSound` (`IsoTrap.java:472-502`) plays a trap that is not in a square
(`getObjectIndex() == -1`) **only when `!GameServer.server`**. So on a dedicated server, the SP
shape — or any "just trigger it" shortcut — runs, raises the server's noise so zombies converge,
and **no player hears anything**. That is a half-success nothing reports. **The trap must be added
to the square before it triggers**, which `place()` does. Do not "simplify" the server branch to
the SP one, and do not hand-roll `addSound` plus `PlayWorldSoundServer`: that re-implements the
packet, the relay and the client-side trigger that `place()` already sends.

### What verification taught

- **SP: the `Explode` shape plays the whole firecracker to the end.** The plan had held `place()`
  in reserve for SP in case the free-emitter sound cut off after the first pop; it did not, so
  **SP does not need `place()`**. `place()` adds the trap and removes it in the same call, and
  whether that emitter survives in SP was never tested — leave the SP branch alone.
- **Server: the watcher heard every bang** (zombie, wall, open ground, target), zombies near the
  impact converged, and **no double sound was reported** for the shooter, so vanilla's packet plus
  relay do not overlap audibly here.

## Gate at nock, spend at impact

- **What counts as an igniter:** any item tagged `base:lighter` (`ItemTag.LIGHTER` — `Lighter`,
  `LighterDisposable`, `LighterBBQ`, `Lighter_Battery`), or type `Base.Matches` /
  `Base.Matchbox` (`RadArchery.IgniterTypes`), with at least `RadArchery.IgnitionUses` (1) use left.
  **Not `base:startfire`** — that tag also covers `CandleLit` and `MagnesiumFirestarter`, which
  are not "a lighter or matches". The pure rule is `RadArchery.isIgniter(fullType, hasLighterTag,
  uses)` in the registry; the tag read lives in the glue file because `ItemTag` does not exist
  under luajit. Found with `inv:getFirstEvalRecurse(fn)`, so bags are searched.
- **The gate is in `RadArcheryNockAction:initVars`, and that is the whole mechanism.** `initVars`
  runs on the SP host and the MP client (`start`) and on the server (`serverStart`). A detonating
  arrow with no igniter returns **before `self.bullets` is assigned**, which is vanilla's own
  "no arrow found" path: `start()` ends in `forceStop()` (`ISReloadWeaponAction.lua:105-108`) and
  `serverStart()` in `forceComplete()` (`:166-170`). The server's inventory is the authority.
- **`RadArcheryArrowSelect.lua` is courtesy only:** `Select.carried` flags a `blocked` row (asking
  `hasIgniter` at most once per call), the radial and the context menu offer no option for it,
  `autoPick` skips it — sticky included, so a bare tap of R falls through to the best unblocked
  arrow instead of looping on a refusal — and `Select.nock` refuses with the
  `IGUI_RadArchery_NoIgniter` halo before the arrow is moved. It never runs on a dedicated server,
  so it must never be the only check.
- **The spend is ONE `igniter:UseAndSync()`, inside `detonateFirecracker`, and nowhere else.**
  `UseAndSync()` is `Use(false, false, GameServer.server)` (`InventoryItem.java:1276-1278`): it syncs
  on a server and is plain in SP — vanilla's `ISLightFromLiterature:complete` uses it the same way.
  `instanceItem(RadArchery.FirecrackerItem)` runs **before** the spend, so a failed instance costs
  nothing. `UseAndSync` returns nothing; the DEBUG line prints the use count before and after.
- **A shot reaches exactly one stop point, once**, because `RadArcheryTargetShot.lua`'s one-mark
  decide step makes zombie / target / miss mutually exclusive (`arrow-recovery.md`). That is what
  keeps the spend from doubling. Verified on the server: exactly one use per shot, after a relog.
- **Spending at nock was rejected:** an un-nocked arrow would then have cost a charge for nothing.

### The dud

If the igniter is gone by impact — dropped, or used up between nock and impact —
`detonateFirecracker` returns `"dud"`: **nothing goes off and nothing is spent, but the arrow still
breaks** (the Broken twin is lodged or placed before the detonation is attempted). Un-nocking,
dropping, carrying or quivering a Firecracker Arrow never sets it off.

## The three stop points always leave the Broken twin, with no roll

Every hook asks `RadArchery.arrowDetonates(entry)` (`detonates = true` on the row); **none compares
an item id**. A detonating arrow consumes **no `ZombRand`** at any of them:

- **Zombie** — `onHitZombie` (`RadArcheryRecovery.lua`) lodges `arrow.broken` through the same
  `lodgeArrow` call a lost roll uses, so it lodges at the part hit (`arrow-recovery.md`), then
  detonates at `zombie:getSquare()`. The guards above it
  (`recoveryRunsHere`, the shove check) are untouched, so an MP client and a shove never detonate.
- **Miss** — `landMissedArrow` (`RadArcheryMissedArrow.lua`) lands the Broken twin ignoring
  `MissedArrowBreakChance`, then detonates **on the square the twin was placed on**. No floor means
  no landing and no bang. Outcomes read `landed:broken+detonated` / `landed:broken+dud`.
- **Archery Target** — `resolveTargetHit` (`RadArcheryTarget.lua`) awards XP as before, skips the
  target recovery roll, lodges the Broken twin in the face or at the base, then detonates on the
  target's square (`face+detonated` and so on).

The row has `recoverChance = 0` and **no `sandboxKey`** — there is no recovery slider for it, and
`recover-chance-test.lua` asserts no detonating row can carry one.

## The shared Broken twin breaks the repair map unless detonating rows are skipped

`RadArchery.BrokenToArrowKey` is built by `pairs(RadArchery.BowArrows)` and **the last writer
wins**. The firecracker row shares `broken = "Base.RadBrokenFletchedArrow"` with `fletched`, and
`pairs` order is unspecified — so without the skip, a repaired Broken Fletched Arrow could come
back as a **Firecracker Arrow**: a free one, no firecracker spent, nondeterministically. The loop
therefore skips rows where `entry.detonates` is true, and repair always returns a plain Fletched
Arrow (verified in SP). **Any future special arrow that reuses a plain arrow's Broken twin needs
the same flag**, or the same race.

## The firecracker item id must never be spelled `item = "Base.Firecracker"` in the registry

`arrow-selection-audit.py` collects every `item = "Base.<Id>"` in `RadArcheryRegistry.lua` and fails
unless a **mod** script declares it. `Base.Firecracker` is vanilla, so that spelling would fail the
audit. The constant is `RadArchery.FirecrackerItem = "Base.Firecracker"` — capital `I`, no word
boundary before `item` — which the regex does not match. There is **one firecracker profile**: the
recipe accepts `Base.Firecracker_Crafted` too, but ammo is spent as a count and cannot remember
which went in, so every Firecracker Arrow goes off as `Base.Firecracker` (80 tiles,
`FireCrackerExplode`). A crafted firecracker therefore makes a louder arrow than it throws —
decided, not a bug.

## The recipe, the third magazine and the loot share

- **`RigFirecrackerArrow`** lives in its own file, `RadArcheryFletchingSpecialRecipes.txt` — the
  home for later special-arrow recipes. **One version, no Fast twin**, so
  `generate-bowyer-fast-recipes.py` never reads it and its counts are unchanged. The binder row
  `[Base.DuctTape;Base.Scotchtape;Base.Twine]` is priced at 1 and carries no `mode:destroy`
  (`arrow-crafting.md`).
- **Taught only by magazine 3**, `Base.RadMagazineBowyerSpecialArrows` ("The American Bowyer:
  Special Delivery", vanilla `HuntingMag3` art), whose `LearnedRecipes` also carries the synthetic
  marker `RadArcheryBowyerMag3Learned`. The fifth gate pair, `RadArcheryBowyerSpecialMenuGate` /
  `RadArcheryBowyerSpecialTestGate`, shows the recipe iff magazine 3 is known — **independent of
  magazines 1 and 2** (`bowyer-magazines.md`). Future special arrows go in this magazine.
- **`MAGAZINE_SHARE` dropped from 0.03 to 0.02 for all three magazines**: `CampingStoreBooks` sits
  at the 25% cap, and three at 0.02 add the same total weight as two at 0.03 (`loot.md`). The arrow
  itself has no loot entry and no pack; it is in `NEVER_LOOTABLE` with its registrar.

## Art, preference order and the handbook

- **The arrow reuses the Fletched icon, mesh and off-hand display** (`Icon = Arrow_Fletched`,
  `StaticModel`/`WorldStaticModel = RadFletchedArrow`, `nockedDisplay =
  Base.RadNockedArrowFletched`), with **no `model` block** of its own.
- **`firecracker` is the LAST entry of `RadArchery.BowArrowPreference`**, after `carved`: carved is
  the last *plain* arrow, and special arrows follow it so a bare tap of R never auto-picks a noise
  arrow over a plain one. Tap-R is still sticky: after firing one, it re-nocks another if one is
  carried and an igniter is held — decided.
- **Damage ties `fletched` on all four multipliers** (`bow-damage-model.md`). The handbook shows
  `Goes off where it stops: Yes` and an Ignition line in place of Recovery (`archery-handbook.md`).

## Accepted ceiling

A client holding a nocked bow can claim misses without shooting (`arrow-recovery.md`). For this
arrow each false claim costs the claimant one igniter use and makes one rate-limited noise. Not
fixed.

## Testing

`luajit tools/arrow-recovery-test.lua` stubs `IsoTrap` and pins the per-deployment shape: SP
constructs once, never calls `place()` or `AddTileObject`, triggers once; the server calls `place()`
and never triggers itself; an MP client errors with nothing built or spent; no igniter is a dud with
nothing spent; `instanceItem` runs before the spend; and at all three stop points the detonating
arrow consumes no `ZombRand` and leaves the Broken twin. The radial, the nock refusal and the sound
itself are not offline-testable — they were verified in game.

Related: [[shotgun-primer]] (a noise-only trap through the same builder, with no igniter).
