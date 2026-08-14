---
paths:
  - "42/media/lua/**/*.lua"
  - "tools/arrow-selection-audit.py"
  - "tools/loaded-arrow-test.lua"
---

# Nocking: the arrow lives in modData, never in the live AmmoType

**The nocked arrow is chosen by the player and carried in modData — the live AmmoType is
never rebound.** Until 2026-08-13 `RadArcheryBow.lua` rebound `setAmmoType` from client Lua to
the best arrow in inventory. That works in single-player and **cannot** work on a server:
`ammoType` is in neither `SyncHandWeaponFieldsPacket` (`:29-70`) nor `HandWeapon.save`
(`:1612-1730`), so the server's copy of the bow keeps the script value and
`ISReloadWeaponAction:serverStart` → `initVars` (`:123-126`) finds no matching ammo and
`forceComplete`s (`:167-169`). Server players could only ever fire carved arrows, and
single-player never runs `serverStart`, which is why it did not reproduce locally.

Now: `RadArcheryNockAction` (`lua/shared/TimedActions/`) takes the arrow as a **constructor
parameter**, which `NetTimedAction.set` serialises by name (`:41-52`) and the server replays
through `.new` (`:150-168`); its `loadAmmo` writes `RadArchery_loadedArrow` into the bow's
modData before delegating, so vanilla's own `syncHandWeaponFields` (`:244`) carries it back
down to the client.

**Ask `RadArchery.loadedArrow(weapon)` for the arrow — never `getAmmoType()`.** Callers: the
unnock action, the selection UI (`RadArcheryArrowSelect.lua`), `RadArcheryBow.lua`'s damage
sync, and the two Archery-skill handlers (`RadArcheryAiming.lua`'s hit-chance bonus,
`RadArcheryNockedArrow.lua`'s off-hand display). `getAmmoType()` itself now has exactly one
caller left in the whole mod: the last-resort fallback inside `RadArchery.loadedArrow` for a bow
this version has never nocked.

- **`RadArchery_loadedArrow` is never cleared, and that is deliberate.** Read it while
  `getCurrentAmmoCount() > 0` and it names what is nocked; read it while the bow is empty and
  it names the sticky preference for the next nock. One key, two readings, and so no
  client-side write to lose — `SyncHandWeaponFieldsPacket.processClient` calls
  `getModData():wipe()` before copying the server's table in (`:219-227`), so anything the
  client writes on its own is destroyed on the next sync of that weapon.
- **Both timed-action classes MUST stay in `lua/shared/TimedActions/`.** `NetTimedAction.parse`
  resolves the class server-side with `LuaManager.get(type)` (`:150`); from `lua/client/` the
  server gets `action = null` and the reload silently never happens. And `new()`'s parameter
  name must equal the field name it assigns, because the serialiser pairs them by name.
- `RadArchery.BowArrowPreference` survives as the **fallback** for a player who has not chosen,
  not as the rule. Selection UI is `lua/client/RadArcheryArrowSelect.lua`: the reload radial,
  tap-`R`, and right-click → "Nock in *(bow)*".
- `RadArcheryBowReload.lua` and `RadArcheryBowUnload.lua` are **gone**, absorbed into the two
  action classes' `start` methods, where the `bownock` redirect cannot reach a firearm.

## Arrow hit bonus belongs to the aiming handler

**`RadArchery.BowArrows[*].hitBonus` is applied in `RadArcheryAiming.lua`, never in
`RadArcheryBow.lua`.** The two handlers tick every frame on the same bow and only coexist
because they write disjoint fields (accuracy vs. damage/ammo); an accuracy term in the damage
handler would have them fighting over `HitChance` on alternating ticks. `scaleBow` resolves
the bound arrow through `RadArchery.loadedArrow(weapon)`, keyed on the arrow's item key —
`weapon:getAmmoType()` returns an `AmmoType` object, not a string, so a table keyed on the item
key can never match it directly. Because the bonus is folded into the base, the 95 clamp applies
to it — the compound bows absorb it at high Archery, which is expected.

## Audits

`python tools/arrow-selection-audit.py` checks the nock path offline. Three of the defects it
catches are silent **only in multiplayer** — a timed-action class outside `lua/shared/`, a
`new()` parameter renamed without its field, a `derive()` name that no longer matches — so no
amount of single-player testing can find them. It also fails on any reintroduced `setAmmoType`,
on a `~= getPlayer()` guard (which excludes split-screen player 2), on the ambiguous static
`IsoPlayer.isLocalPlayer(x)`, on an arrow with no item script, on bows declaring different
AmmoTypes, and on a `getText` key missing from EN.

`luajit tools/loaded-arrow-test.lua` unit tests `RadArchery.loadedArrow` against the real
registry: modData outranking the live AmmoType, both fallbacks, unknown and non-string keys, and
a weapon missing either accessor.
