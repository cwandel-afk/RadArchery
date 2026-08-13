# CLAUDE.md — RadArchery

Standalone Build 42 archery mod (id: `RadArchery`), extracted from RadGunMod on 2026-07-27.
No dependency on RadGunMod. Item IDs stay in `module Base`.

## Contents
**Nineteen bow items, but only five distinct bows** -- the two compound tiers each ship in eight
colors. Plus **six arrows** (three until the crafting rework of 2026-08-11).

Two arrow-only **quivers** (Hunting and Makeshift) were built and then cut before v1, untested and
unreleased. Their scripts, `lua/shared/RadArcheryQuiver.lua` (the `AcceptItemFunction` whitelist),
the `MakeMakeshiftQuiver` recipe, translations, loot entries and the `nocked-arrow-audit.py`
whitelist check were all removed on 2026-08-07 — see that commit to restore them. They wore
`base:fannypackback` so they coexisted with a backpack.

Three bows are the **carved line** -- Crude Carved Bow, Carved Bow, Fine Carved Bow -- crafted
with the vanilla **Carving** skill at levels 1 / 4 / 9 and craft-only, in no loot table. The other
two are the **compound line** -- Compound Bow and Heavy Compound Bow -- loot-only, and the only
lootable bows. Each compound tier exists in Red, Blue, Green, Tan, White, Black and Yellow
(`CompoundBow<Color>` and `CompoundBowHeavy<Color>`, added 2026-08-07), plus Pink (added
2026-08-11). **The colors are purely
cosmetic** -- every color within a tier is mechanically identical, sharing one mesh and differing
only by texture. When rebalancing a tier, change every one of its eight scripts and eight registry
rows together; the audit fails on any you miss.

**The compound line was rebuilt on 2026-08-06.** `DiamondEdge320` and `HoytCarbonRX7` were
removed entirely; they were stat blocks with no compound-bow mesh of their own. Their
replacements sit on real meshes and are structured for cosmetic **color
variants**: one mesh per tier, one texture per color. Existing saves holding either removed item
lose it -- accepted.

The carved line replaced the single `MakeshiftBow` on
2026-08-06, along with `WoodenArrow` -> `CarvedArrow` and the AmmoType rename
`radarchery:wooden_arrow` -> `radarchery:carved_arrow`. The carved curve trades power for
durability: Fine outlasts the mid compound bow (~400 shots vs ~360) while staying under it on
damage, range and accuracy. Data-driven by `RadArchery.Bows` /
`RadArchery.BowArrows` / `RadArchery.BowArrowPreference` / `RadArchery.BowReloadAnim` in
`lua/shared/RadArcheryRegistry.lua`. AmmoTypes registered in `42/media/registries.lua` under the
`radarchery:` namespace.

**The crossbow is fully gone as of 2026-08-07** and RadArchery ships no reference to one. The
items, `Load`/`UnloadCrossbow.xml`, `Bob_Reload_Crossbow.glb`, the three `RadArcheryCrossbow*.lua`
handlers, `RadArchery.Crossbows`, the `radarchery:crossbow_bolt` AmmoType, the bolt recipe, loot,
tooltips and the `CrossbowFire` sound event went on 2026-08-03; the leftover art followed on
2026-08-07. `Crossbow.fbx`/`.png`, `Item_Crossbow.png`, `MakeshiftBow.fbx`/`.png` and the
`model Crossbow` block were deleted outright — all were orphaned. The **bolt** art was not
deleted but **renamed**, because three arrows and a nocked-arrow display item render with it:

| was | is now | used by |
|---|---|---|
| `CrossbowBolt.fbx` / `.png`, `Item_CrossbowBolt.png` | `HuntingArrow.*` | `CarbonHuntingArrow`, `NockedArrowHunting`, and the `Icon` on all three arrows |
| `MakeshiftArrow.fbx` / `.png` | `CarvedArrow.*` | `CarvedArrow`, `TippedCarvedArrow`, `NockedArrowCarved` |

Restoring the crossbow means new art, not a revert. See that commit for the model block's
`attachment world` values.

## Key mechanics
- **Arrow crafting is an upgrade chain, rebuilt 2026-08-11** in response to near-unanimous v1.0
  feedback that twigs are not a plausible arrow shaft. **Twigs are no longer an arrow source at
  all — do not add them back.** Design: `planning/2026-08-11-arrow-crafting-design.md`.
  ```
  Plank/LargeBranch -> 4 \
  TreeBranch2       -> 3  >- CarvedArrow -+feather/card-> FineCarvedArrow -+head+cordage-> Stone/Bone/TippedCarved
  UnusableWood      -> 1 /
  ```
  The **yield table lives only in the four base recipes**; flattening the chain into a
  (wood × tier) matrix would restate it sixteen times with nothing to cross-check it. The
  upgrade recipes are **1:1**, which makes the extras scale with the wood automatically and
  never strands an odd shaft. Base recipes carry **no `SkillRequired` at all**; everything above
  is `Carving:1`, because what gates a stone-tipped arrow is finding flint, not grinding.
  Non-obvious item ids: `Base.TreeBranch2` is "Tree Branch", `Base.UnusableWood` is "Scrap
  Wood", `Base.SharpedStone` is "Sharp Flint Flake" (there is no "flint stake").
  - **`item N` on a DRAINABLE input consumes N USES, NOT N ITEMS.** `Base.Twine` and
    `Base.DentalFloss` are `base:drainable` with `UseDelta = 0.2`, so a roll holds five uses;
    `CraftRecipeManager.java:765-772` reads `input.getAmount()` straight into
    `setCurrentUses(getCurrentUses() - useAmount)`. Hence `item 1` of cordage = one fifth of a
    roll, and one roll hafts five heads. The carved bows' `item 2 [Base.Twine]` is likewise two
    fifths of a roll, not two rolls.
  - **An input row is either `tags[...]` or an item list `[Base.A;Base.B]`, never both** — no
    vanilla recipe mixes the forms. That is why fletching lists the two feathers and two credit
    cards explicitly instead of using `tags[base:feather]`, which the cards do not carry. Cost:
    other mods' feathers will not satisfy it.
  - **The head recipes take no knife on purpose.** `Base.SharpedStone` carries the tag
    `base:sharpknife`, so a `tags[base:sharpknife] mode:keep` row could plausibly be satisfied
    by the same flake the recipe destroys as the head.
- **`RadArchery.BowArrows[*].hitBonus` is applied in `RadArcheryAiming.lua`, never in
  `RadArcheryBow.lua`.** The two handlers tick every frame on the same bow and only coexist
  because they write disjoint fields (accuracy vs. damage/ammo); an accuracy term in the damage
  handler would have them fighting over `HitChance` on alternating ticks. `scaleBow` resolves
  the bound arrow through `RadArchery.loadedArrow(weapon)`, keyed on the arrow's item key —
  `weapon:getAmmoType()` returns an `AmmoType` object, not a string, so a table keyed on the item
  key can never match it directly; see the modData bullet below. Because the bonus is folded into
  the base, the 95 clamp applies to it — the compound bows absorb it at high Archery, which is
  expected.
- **`Recipes.json` is load-bearing for the crafting menu.** `CraftRecipe.Load` resolves a recipe's
  display name via `Translator.getRecipeName` at parse time (`CraftRecipe.java:363`), which
  returns the raw key on a miss (`Translator.java:560-571`). The mod shipped without the file
  until 2026-08-06, so every recipe read as its raw key in-game (`CarveCrudeBow` rather than
  "Carve Crude Bow"). Add a key for every new recipe.
- **No carve recipe uses `RecipeCodeOnCreate.minorCondition`.** Its `max(ConditionMax *
  (condPerc/100), ConditionMax/2)` floor (`RecipeCodeOnCreate.java:1061-1064`) dominates at low
  skill and silently capped a level-1 Crude Carved Bow at 2/3 condition and a level-4 Carved Bow
  at 3-4/5, both well under the shot counts this line is designed around. Do not add it back for
  "vanilla flavour" — durability is the carved line's whole identity.
- **The nocked arrow is chosen by the player and carried in modData — the live AmmoType is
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
  down to the client. Ask `RadArchery.loadedArrow(weapon)` for the arrow — never `getAmmoType()`.
  Callers: the unnock action, the selection UI (`RadArcheryArrowSelect.lua`),
  `RadArcheryBow.lua`'s damage sync, and the two Archery-skill handlers
  (`RadArcheryAiming.lua`'s hit-chance bonus, `RadArcheryNockedArrow.lua`'s off-hand display).
  `getAmmoType()` itself now has exactly one caller left in the whole mod: the last-resort
  fallback inside `RadArchery.loadedArrow` for a bow this version has never nocked.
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
    `python tools/arrow-selection-audit.py` checks both.
  - `RadArchery.BowArrowPreference` survives as the **fallback** for a player who has not chosen,
    not as the rule. Selection UI is `lua/client/RadArcheryArrowSelect.lua`: the reload radial,
    tap-`R`, and right-click → "Nock in *(bow)*".
  - `RadArcheryBowReload.lua` and `RadArcheryBowUnload.lua` are **gone**, absorbed into the two
    action classes' `start` methods, where the `bownock` redirect cannot reach a firearm.
- **Every custom AmmoType MUST be declared on an item script, or firing it crashes the game.**
  Each ranged shot runs `CombatManager.fireWeapon` → `addTracerEffect` →
  `IsoBulletTracerEffects.createEffect`, which looks the weapon's AmmoType up in
  `isoBulletTracerEffectsConfigOptionsHashMap` and **dereferences the result with no null check**
  (`IsoBulletTracerEffects.java:204`). A missing entry is an NPE raised on the
  `AttackCollisionCheck` anim event, thrown out through `IsoWorld.updateWorld` — the frame dies and
  the game goes down. That map has exactly **one** populator in the whole engine:
  `Item.resolveItemTypes()` (`scripting/objects/Item.java:3634-3641`), which `ScriptManager` runs
  over every parsed item script and which calls `IsoBulletTracerEffects.load()` for any item
  declaring an `AmmoType` **and not carrying the `FAKE_WEAPON` tag**. So a tracer config exists only
  if a *script* statically declares that type. **`AmmoType.register()` in `registries.lua` does not
  do it, and neither does a runtime `weapon:setAmmoType()`** — which was exactly the trap here,
  since `RadArcheryBow.lua` rebound the live AmmoType from Lua at the time (that rebinding is
  itself gone as of 2026-08-13; see the modData bullet above). All 19 bows declare
  `AmmoType = radarchery:carved_arrow`, so carved was the only registered type and
  `CarbonHuntingArrow`/`TippedCarvedArrow` crashed on the first shot while carved was flawless
  (fixed 2026-08-07). `scripts/ammo/RadArcheryTracerRegistrars.txt` now declares all three types on
  parser-only `Type = Normal` items — `Normal`, not `Weapon`, because a weapon with no
  `WeaponSprite` NPEs in `ModelManager` if it is ever equipped, and `DisplayCategory = Ammo` because
  `InventoryItem.getLootCategory` (`:4345`) and `ItemPickerJava` (`:1595`) both return early on that
  category before reaching their "a NORMAL item that has an AmmoType" branch. **Add one registrar
  per new ammo type, never tag them `fake_weapon`** (that tag is the exact skip condition), and run
  `python tools/tracer-config-audit.py`. Scripts parse at startup only, so this fix needs a full
  restart — `/reloadlua` cannot apply it.
- **Nocked arrow in the off-hand:** `lua/client/RadArcheryNockedArrow.lua` puts a display-only
  `Type = Weapon` arrow (`Base.NockedArrow{Wooden,Hunting}`, mapped by
  `RadArchery.BowArrows[*].nockedDisplay`) into the SECONDARY hand while a bow has ammo, because
  `ModelManager` draws `Bip01_Prop2` only when the secondary item is a different object from the
  primary (`ModelManager.java:707`) and renders a non-weapon there only under `overrideHandModels`
  (`:746`). `overrideSecondaryHandModel` cannot be reached from Lua — public field, no setter, and
  every reflection global is `Core.debug`-gated (`LuaManager.java:6588`). **Occupying the off-hand
  breaks `WeaponType`'s `inv1 == inv2` identity check and demotes the bow to `HANDGUN`
  (`WeaponType.java:105-109`), which fails the `Weapon == firearm` gate on all 16 bow nodes**, so
  the handler compares and, only when it has drifted, sets `Weapon` back to `firearm` (never an
  unconditional per-tick write); that holds because the variable is
  backed by the stored field `weaponT` and is recomputed only on hand-item changes, `BaseAction`
  start/stop, save load and teleport (`IsoPlayer.java:3812`). Accepted side effects: melee
  `calculateCombatSpeed()` ×0.77 and retained vehicle steering while aiming. The arrow hides on the
  `RadArcheryBowShot` release cue, not on ammo count, so it leaves the hand on the frame the
  projectile spawns. `Events.onItemFall` deletes the display item if `dropHandItems()` ever throws
  it on the ground. **`Type = Weapon` items need `WeaponSprite`, not just `StaticModel`:**
  `HandWeapon.getStaticModel()` is `staticModel != null ? staticModel : weaponSprite`, but
  `HandWeapon.staticModel` is never assigned anywhere in the class — `Item.java`'s weapon-creation
  block calls `setWeaponSprite(...)` but never `setStaticModel(...)`. Omitting `WeaponSprite` makes
  `getStaticModel()` return null, which NPEs every frame inside `ModelManager.addStatic` →
  `ScriptManager.getItemName(null)` and makes the game unusable — this crashed the game during
  testing before `WeaponSprite` was added. `tools/nocked-arrow-audit.py` now enforces `WeaponSprite`
  on both nocked-arrow items. **Alignment is done in the animation clips, not the attachment:** the
  arrow's `attachment Bip01_Prop2` block in `RadArcheryNockedArrows.txt` is intentionally all zeros
  — the 18 `Bob_Rad*_Bow` clips were re-exported so the hand meets the arrow at the bone origin
  instead. This is a deliberate exception to the workspace's usual "fix fit on the attachment,
  never by re-exporting" rule: a static offset can't fit idle, aim and run at once when the hand's
  position relative to the bone moves throughout the clip, so only re-exporting the clips could fix
  it. Do not "correct" those zeros back toward tuned values for these two arrows. (A future third
  arrow with a different mesh origin is the one case where a non-zero `Bip01_Prop2` is correct —
  tune it on that arrow's own model block, which cannot disturb these two.) Run `python tools/nocked-arrow-audit.py`
  after touching the registry — a bad `nockedDisplay` name fails silently. MULTIPLAYER UNVERIFIED.
- **Recovery lodges the arrow IN the zombie, not on the floor.** Arrows have a per-hit
  `recoverChance` and the recovered item is the same one fired; since 2026-08-07
  `RadArcheryBow.lua`'s `lodgeArrow` puts it inside the zombie so it is looted off the corpse,
  and a zombie that survives the shot carries it until something finally kills it. Confirmed
  working in game on 2026-08-09, after two earlier attempts that both failed silently — read
  the sub-bullets below before changing any of it.
  - **A LIVE ZOMBIE'S INVENTORY IS A SCRATCH BUFFER, NOT ITS LOOT — this is the single most
    important fact in this feature.** `IsoZombie.onKilled()` calls `DoZombieInventory()`
    (`IsoZombie.java:5467`), whose first act is `this.getInventory().removeAllItems()` (`:3831`);
    it then rebuilds the container from the zombie's worn items, its attached items, and
    `itemsToSpawnAtDeath` (`:3851-3863`). **Zombie loot is generated at the moment of death**,
    and anything a mod placed in that container while the zombie was alive is destroyed on the
    way to the corpse. So `getInventory():AddItem(...)` alone can never work, no matter how
    correctly the add itself is performed — it worked, and the arrow was then wiped.
  - Therefore `lodgeArrow` does **both**: `inv:AddItem(item)` (the zombie genuinely carries it
    while walking, and it is the only thing that survives the two cases `DoZombieInventory`
    skips outright — `isReanimatedPlayer` / `wasFakeDead`, guarded at `:3826`) **and**
    `zombie:addItemToSpawnAtDeath(item)` (`:4949`), the engine's own "this zombie must drop
    this item" hook that vanilla uses for story keys and planted weapons. It survives because
    it is replayed *after* the wipe.
  - **No duplication results.** `removeAllItems` only nulls `item.container` and clears the list
    (`ItemContainer.java:2948-2967`), and `ItemSpawner.spawnItem` re-adds that **same object**
    (`ItemSpawner.java:71-86`). Normal path: the AddItem copy is dropped and respawned. Skipped
    path: the wipe never runs and the AddItem copy stays. Either way, one arrow.
  - **Ordering:** `OnHitZombie` is triggered at `IsoZombie.java:1363`, one line *before* the
    `super.Hit(...)` at `:1366` that applies damage and can kill, so the `addItemToSpawnAtDeath`
    registration always lands before `onKilled` runs. Do not move this award onto a later event.
  - **No capacity check:** `ItemContainer.AddItem` (`ItemContainer.java:546-585`) appends
    unconditionally — a "full" zombie is not a failure mode. The ground drop
    (`square:AddWorldInventoryItem`) survives only as the no-container fallback. A zombie
    destroyed without leaving a corpse takes its arrows with it; accepted. MULTIPLAYER
    UNVERIFIED — this is a client-side handler, and `onKilled` guards the wipe with
    `if (!GameClient.client)`, so on a server the rebuild happens server-side.
  - **NEVER pass a type string to `ItemContainer:AddItem` from Lua. Build the item with
    `instanceItem(key)` and pass the object.** `AddItem` is overloaded on both `InventoryItem`
    and `String` at the same arity, and from Kahlua the string form silently added **nothing**
    while still returning non-nil — no exception, no `ERROR: ItemContainer.AddItem: can't find`,
    nothing in `console.txt` at all. Lodging shipped broken on 2026-08-07 for exactly this reason
    and cost a full debugging session, because the non-nil return also made the ground-drop
    fallback unreachable, so the arrow disappeared with no trace anywhere.
  - **Confirm the add by COUNTING `inv:getItems():size()` before and after, not by testing
    AddItem's return value.** That is what caught the bug above and it is why the fallback is
    now reachable. This rule generalises to any engine call whose success we cannot otherwise
    observe: a silent no-op that reports success is the worst failure mode in this codebase,
    since recovery on a plain carved arrow is rare enough (25%) that playing the game proves
    nothing. Test with carbon hunting arrows (90%) when you want a fast read.
  - **`zombie:getInventory()` reads `container=none cap=50` while the zombie is alive** — that
    is the plain default `ItemContainer`, and it is correct. `IsoDeadBody.setContainer`
    (`:1444-1449`) is what retypes it to `inventorymale`/`inventoryfemale` and drops capacity to
    12, at corpse-creation time. Do not "fix" the live container's type.
  - **Red herring, documented so it is not chased twice:** `ItemPickInfo -> cannot get ID for
    container: inventorymale` in `console.txt` is harmless vanilla noise, not this feature
    failing. `ItemPickerJava.fillContainer` calls `GetPickInfo` — which logs that line whenever a
    container's name is not a registered `ItemConfigurator` id (`ItemPickInfo.java:166`) — and
    only *then* does `fillContainerInternal` (`:565`) bail out for any `inventorymale` /
    `inventoryfemale` container. The corpse loot fill never runs and never touches the contents.
    It fires when the player walks near any unexplored corpse.
  - **A corpse not being lootable for a second or two after death is vanilla, not this mod.**
    Its loot does not exist until `onKilled` runs `DoZombieInventory`, and the `IsoDeadBody`
    itself only appears once the death animation resolves. Nothing in RadArchery can advance
    or delay that. Do not read it as a symptom of the recovery handler.
  - **The chance is player-configurable and the registry value is the FALLBACK, not the
    live value.** `RadArchery.getRecoverChance(entry)` in `RadArcheryRegistry.lua` reads
    `SandboxVars.RadArchery[entry.sandboxKey]` and falls back to `entry.recoverChance` when
    the option is absent or non-numeric — never to 0, because a silent degrade to 0%
    recovery is indistinguishable from the lodging bug above and unobservable by playing at
    a carved arrow's 25%. The option ids are
    `RadArchery.{Carved,FineCarved,StoneTipped,BoneTipped,TippedCarved,Hunting}ArrowRecovery` —
    one per arrow, all six —
    in `42/media/sandbox-options.txt` on their own `page = RadArchery` tab; `min`, `max`
    **and** `default` are all mandatory or `CustomIntegerSandboxOption.parse` drops the
    option with only a debug-log warning. `Sandbox.json` needs `Sandbox_RadArchery` for the
    tab itself plus a label and `_tooltip` per option. Adding an arrow means a registry
    `sandboxKey`, an option block, three translation keys — `tools/archery-skill-audit.py`
    fails on any of them missing, and on drift between an option default and its
    `recoverChance`. Unit tested offline: `luajit tools/recover-chance-test.lua`.
  - **The shipped defaults are 25 / 40 / 50 / 50 / 55 / 90** (carved, fine, stone, bone,
    tipped, hunting), set by the 2026-08-11 crafting rework. **Do not restate them anywhere
    a third time.** They live in exactly two places that are cross-checked against each other
    — the registry and `sandbox-options.txt` — and `archery-skill-audit.py` fails on drift.
    `recover-chance-test.lua` deliberately reads its expectations out of the registry rather
    than hardcoding them: it used to hardcode the pre-rework 15 and 35, was not updated with
    the rebalance, and failed unnoticed. A third copy of a balance number is not a third
    opinion.
- **Bows slot onto the back via `AttachmentType = Rifle`, and nothing else.** Every bow script
  carries it, right after `SwingAnim`. That one field is the whole feature: the `Back` hotbar
  slot (`ISHotbarAttachDefinition.lua`) maps `Rifle` -> `"Rifle On Back"`, `AttachedLocations.lua`
  maps that to the attachment name `rifle_back`, and the transform lives on the **character**
  model's `Bip01_BackPack` bone (`scripts/generated/models_characters.txt`), not on the item.
  Vanilla rifles declare no `rifle_back` block of their own and neither do the bows. The `Bag`
  replacement set swaps in `rifle_back_bag` automatically when a backpack is worn.
  **Correcting the fit** is done with an `attachment rifle_back` / `rifle_back_bag` block on
  **the bow's own** model. The engine composes
  `bone(Bip01_BackPack) x characterAttachment x itemAttachment` (`AnimatedModel.java:1461-1487`);
  the self transform is never inverted, because `invertAttachmentSelfTransform` is a static
  `boolean` that nothing ever assigns. So the item block is a plain post-multiply in the bow's
  own space. Every bow now carries both blocks, all zeros — identity, since `ModelAttachment`
  defaults `scale` to `1.0` (`ModelAttachment.java:16`) — so the tuning surface exists and is
  labelled. Do not re-export the FBX, and do not touch `world`, `muzzle` or `Bip01_Prop1`.
  - **The two blocks need separate tuning.** `rifle_back` (no backpack) is character-side
    `offset -0.022 -0.101 0.049, rotate -49 11 0`; `rifle_back_bag` is
    `offset -0.002 -0.076 0.104, rotate -170 -80 -73`. The poses are nothing alike, so a bow
    that sits right bare-backed can still be wrong with a pack on.
  - **Tune it in-game, don't compute it.** Debug menu -> Dev -> Attachment, select the bow, drag
    the gizmo, Save — `AttachmentEditorState.writeScript` rewrites the block straight back into
    the bow's own script file. Eight colours share one mesh, so there are only **five** distinct
    fits to solve (`CarvedBow_Crude`, `CarvedBow`, `CarvedBow_Fine`, `CompoundBow`,
    `CompoundBow_Heavy`); copy each result to that tier's other six colours.
  - **Fit is tuned and confirmed good in game** on all bows, both with and without a
    backpack, as of 2026-08-07 (the two Pink variants added 2026-08-11 carry their tier's
    numbers verbatim and share its mesh, so they inherit that result). Treat the current
    `rifle_back` / `rifle_back_bag` numbers in the
    bow scripts as correct — do not re-derive or "clean up" the ones that are still all zeros,
    which is identity and is the right answer for those bows.
- **Anim redirects:** bows keep `WeaponReloadType = handgun` on the item script; the reload/unload
  handlers force `WeaponReloadType = bownock`, which selects `AnimSets/player/actions/LoadBow.xml`
  and `UnloadBow.xml` (the unload plays the reload clip reversed via `m_AnimReverse`).
- **One shared arrow model block:** `model HuntingArrow` lives in
  `scripts/models/RadArcheryModels.txt` because two scripts reference it —
  `CarbonHuntingArrow` (as `WorldStaticModel`) and `RadArcheryNockedArrows.txt`. Everything
  else declares its model beside its item. `model CarvedArrow` stays in `ammo/CarvedArrow.txt`
  even though the nocked arrow shares its mesh, because the *block* has one consumer. The
  three carved bows are the
  exception: they carry their own meshes (`CarvedBow_Crude` / `CarvedBow` / `CarvedBow_Fine`) and,
  since 2026-08-06, their own icons. `Icon = X` resolves to `textures/Item_X.png`, so
  `Icon = CarvedBow_Crude` reads `Item_CarvedBow_Crude.png` — the `Item_` prefix belongs to the
  filename only and must never appear in the field. A missing icon file is silent: the item shows
  a blank slot, no error.
- **Inventory icons must be exactly 32×32, and the hotbar is why.** `ISHotbar:render()`
  draws an attached item's icon with the **unscaled** `drawTexture` overload and derives
  **both position terms from the texture's own dimensions** (`ISHotbar.lua:51-52`). With
  `slotWidth 60`, `slotPad 10`, `margins 10`, `height 82` (`:850-862`), a 32×32 icon lands at
  `y = (82-32)/2 = 25` — exactly the slot's vertical centre. The 256×256 icons this mod
  shipped in v1.0 landed at `x = slotX + 128` (about two slots right, the pitch is 70) and
  `y = -87`, drawn at 4.3× the slot: the "giant icon in the wrong slot" report. **Bigger is
  never better** — `ISInventoryPane.lua:2289` scales item icons to
  `math.min(itemHgt - 2, 32)`, hard-capped at 32px regardless of UI scale, so above 32×32 the
  extra pixels are never displayed anywhere in the game. Resize with
  `powershell -ExecutionPolicy Bypass -File tools\resize-icons.ps1`, check with
  `python tools/icon-audit.py`. **Do not "fix" this by overriding `ISHotbar:render()`** — a
  vanilla file-override, the same conflict class as RadBags vs CleanUI, and it would fight
  the UI mods that mask the bug. **Test hotbar changes with all UI mods disabled**; testing
  under one is what hid this for a whole release. RadGunMod still ships 64×64 icons and has a
  milder form of the same bug (half a slot right, 64px in a 60px slot) — unfixed, its own
  change. The workspace `CLAUDE.md`'s "typically 64×64" line is wrong and is where that came
  from.
- **Compound bow color variants are separate items, one script file each.** `ModelScript` holds a
  single `textureName` (`scripting/objects/ModelScript.java:27`) -- there is no texture-choice
  list -- so one color means one `model` block, and one `model` block means one `item`. Colors
  within a tier share a mesh and differ only by texture, and are mechanically identical;
  **`tools/archery-skill-audit.py` requires each bow's script file to be named `<ItemID>.txt`**
  (it globs `scripts/bows/*.txt` and fails on any stem missing from `RadArchery.Bows`, :380-387),
  so never put two bow items in one file. Naming: item `CompoundBow[Heavy]<Color>`, mesh
  `CompoundBow[_Heavy]`, texture `CompoundBow[_Heavy]_<Color>`, icon field the same as the
  texture, display name "`<Color>` \[Heavy\] Compound Bow". Eight colors ship per tier: Red,
  Blue, Green, Tan, White, Black, Yellow, Pink. **Adding a color:** drop the two PNGs, copy the
  tier's
  existing script file and change the item name, display name, icon and texture, add one row to
  each of `RadArchery.Bows` / `BowReloadAnim` / `BowArcheryScaling`, add ONE translation key
  (`ItemName_Base.<ItemID>`), and add the color to `COLORS` in `RadArcheryLoot.lua` and
  `BOW_COLORS` in `RadArcheryLootAudit.lua` (no loot weight changes — see below). Copy the tuned
  attachment offsets from the tier's existing variant; do not re-derive them.
  - **The two PNGs are not the same kind of image, and only one of them is bow art.** The
    world texture (`CompoundBow[_Heavy]_<Color>.png`, 1024×1024) is a **palette atlas**, not a
    picture of a bow: three colour chips down the left edge that the mesh UVs sample, plus a
    four-step grey ramp on the right. Chip 1 is the body colour; chips 2 and 3 are accents and
    are **not** a shading ramp of chip 1 — several colours share them outright (Blue and Pink
    have identical chips 2 and 3, and Black/Tan share Red's). The **icon**
    (`Item_CompoundBow[_Heavy]_<Color>.png`, 32×32) is a rendered image of the finished bow and
    cannot be derived from the atlas. Re-tinting another colour's icon is possible but is a
    lossy approximation — chip-1 pixels blended with the grey riser only fit the source colour
    approximately, and the leftovers read as visible fringing of the old colour at 32px. Render
    the icon; do not recolour one.
  - **Tooltips are shared per tier, not per item.** All eight normal colors set
    `Tooltip = Tooltip_CompoundBow` and all eight heavy colors `Tooltip = Tooltip_CompoundBowHeavy`.
    The engine only requires the field to match *some* key in `Tooltip.json` — the key need not be
    named after the item — and the colors are mechanically identical, so per-color tooltips would
    be sixteen copies of two sentences waiting to drift. Do not "fix" this to match the
    `Tooltip_<ItemName>` convention the other items use.
  - **Loot weights ARE fractional, and a tier's weight is split evenly across its colors.**
    `RadArcheryLoot.lua` declares one weight per list for the whole normal tier; `addBows`
    multiplies it by the tier scale (normal 1, heavy 0.5) and divides by `#COLORS`. Adding a
    color therefore changes **no number in the loot file** — add it to `COLORS` there and
    to `BOW_COLORS` in `RadArcheryLootAudit.lua`, and every color's share divides by one more
    (Pink, the eighth, took each from 1/7 to 1/8).
    An earlier version of this file claimed weights were integers with a floor of 1, citing
    `ItemPickerJava.java:437` and `:764`, and split the colors across `PawnShopGuns` and
    `GunStoreCases` to work around it. That was wrong on the engine and is fixed. Those two
    lines govern `weightChance` on a room's **`procList`** entry (`Distributions.lua`), which
    picks which *list* a container draws from. An item weight inside a list is parsed at
    `ItemPickerJava.java:398-418` as a `Double` into `ItemPickerItem.chance` (a float), and
    `getActualSpawnChance` (`:2118`) evaluates `chance * 100` against `Rand.Next(10000)` — an
    independent fractional percent per roll, no truncation, no clamp. Vanilla uses
    `Key1, 0.5`, `Katana, 0.1` and `ArmorMag6, 0.001` in these same lists.
- **Bow node names shadow vanilla:** every bow node under `AnimSets/player/` (idle, walk, run,
  sprint, the four sneak states, both strafe nodes, aim, aim-strafe and both fire nodes) sets
  `<m_Name>` to the **exact** vanilla node name it shadows — `IdleRifle`, `walkrifle`, `runRifle`,
  `strafeRifle`, `FirearmSingle` and so on — while keeping its own `*_bow.xml` **filename**. This is
  required, not cosmetic: `AnimNode.findTransitionTo` matches a transition's `m_Target` against the
  **destination node's `m_Name`** (`AnimNode.java:224`), not against a state or a folder. A bow node
  with a unique name would never be the target of any transition, so every state change into it
  would silently degrade to a raw crossfade at `m_BlendTime` and each transition's clip, blend times
  and speed scale would be discarded. Sharing the name is safe because node identity is
  `parentState` + `name` (vanilla itself reuses `aim_rifle` in both `aim/` and `aim-strafe/`), and
  the extra `RadArcheryRangedType == bow` condition is what makes the bow node outrank the vanilla
  node it shadows while the vanilla node stays the fallback for every other firearm — see the
  selection bullet below for why it is the *condition count*, not `m_Priority`, doing that.
  When adding a bow node, read the target `<m_Name>` out of the vanilla XML —
  several vanilla names differ in case from their filename. The `actions/` reload nodes are the
  exception: they are picked by a `WeaponReloadType` condition, never by a transition target, so
  their distinct names (`LoadBow`, `UnloadBow`, …) are load-bearing and must stay unique.
- **Node SELECTION ignores `m_Priority` entirely. It ranks by `m_ConditionPriority`, then condition
  count — nothing else.** This is decompiled fact, not inference (`javap -c` over
  `projectzomboid.jar`); an earlier version of this file claimed "selection is priority then
  condition count" and that claim cost a whole failed fix on 2026-08-13. `AnimNode
  .compareSelectionConditions(a,b)` is, in order: (1) if `isAbstract` differs the abstract node
  loses; (2) `a.conditionPriority` vs `b.conditionPriority`; (3) `a.conditions.length` vs
  `b.conditions.length`; (4) else 0. `AnimState.addNode` keeps `AnimState.nodes` sorted **descending**
  by that comparator, and `AnimState.getAnimNodes` walks the sorted list, skipping nodes whose
  conditions fail and **breaking** as soon as an already-passing node strictly outranks the
  candidate — so the winner is the highest-ranked node whose conditions pass, and a node that is
  outranked is never even evaluated. `m_Priority` is read exactly once engine-wide: `AnimLayer`
  copies `AnimNode.getPriority()` into `StartAnimTrackParameters.priority`, i.e. animation **track**
  blend priority. **Never try to fix a selection problem by raising `m_Priority` — it cannot work.**
  The bow nodes' uniform `m_Priority 10` is house style only; what actually makes them beat vanilla
  is carrying one more condition (`RadArcheryRangedType == bow`) than the node they shadow.
  - **This is the axis other animation mods collide on, and naming has nothing to do with it.**
    Vanilla's `m_ConditionPriority` tops out at 10; **Lethal Stealth** (workshop `3531611692`, id
    `RET_LethalStealth`) uses up to 100. Its `aim/LTS_SneakAimLongFireArm.xml` declares node
    `SneakingAimingLong` (`aim`+`sneaking`+`Weapon==firearm`, `m_ConditionPriority 100`) which beat
    our `aim/aim_bow.xml` at cp 0 outright, so crouch-aiming a bow posed it as a rifle. **Vanilla has
    no crouched-aim node at all** — not one node in vanilla's `aim/` carries a `sneaking` condition,
    because vanilla crouch-aiming reuses the standing `aim_rifle`. LS invented the node, so no new
    bow *clip* could ever have fixed it; only outranking it can.
  - **The fix is `aim/sneakAim_bow.xml`** — a crouch-only twin of `aim_bow.xml` at
    `m_ConditionPriority 150` gated on `sneaking == true`. **The number is not the safety; the
    `sneaking` gate is.** LS's `LTSProneKeyHandler.lua` calls `player:setSneaking(false)` when going
    prone, so prone and sneaking are mutually exclusive and this node provably cannot disturb LS's
    prone nodes. **Do not "simplify" it by putting a high `m_ConditionPriority` on `aim_bow.xml`
    instead** — that node has no `sneaking` gate, so it would also outrank the prone nodes and break
    lying-down aiming.
  - **The two fire nodes took the opposite approach on purpose.** `FirearmSingle_Bow.xml` and
    `FirearmEmptySingle_Bow.xml` just carry `m_ConditionPriority 150` directly, with no crouch twin,
    because both are masked by `m_SubStateBoneWeights` to the spine/neck/prop bones: they **compose**
    the release over whatever posture is playing rather than driving the body, so winning
    unconditionally is correct even while prone. **Masked node → raise cp in place; full-body node →
    add a narrowly-gated twin.** They needed it: LS's `LTS_SneakingFirearmSingle.xml` `x_extends`
    `LTS_SneakingFirearmDefault` and so carries **7 effective conditions** against our 5, and
    crouch-firing a bow played `Bob_SneakingAiming_LongFireArmShoot`.
  - **`x_extends` merges by the `x_name` GUID, not by position**, so a child's *effective* condition
    count is the parent's list with same-GUID entries overridden. Counting a child's literal
    `<m_Conditions>` elements badly under-counts its rank — `LTS_SneakingFirearmSingle` has 1
    literal and 7 effective.
  - **Run `python tools/node-selection-audit.py` after touching any bow node.** It replays the real
    comparator against vanilla + RadArchery + every installed workshop mod that ships AnimSets, and
    asserts a RadArchery node wins for ten bow scenarios (plus two guards that assert we do *not*
    win). Nothing else in the repo can see this
    defect class, because it only exists when two mods are installed together.
  - **The workshop glob is `*/mods/*/*/media/AnimSets/player`, and the third `*` is load-bearing.**
    It was the literal `42` until 2026-08-13, which silently skipped every mod pinning a point
    release — Lethal Stealth ships `42`, **Fancy Handwork ships `42.19`**. The audit cheerfully
    reported "third-party anim mods detected: LethalStealth" while Fancy Handwork sat installed and
    breaking the bow grip. A mod shipping several build folders is reduced to its highest.
- **THE MASKING LAYERS ARE A SECOND, SEPARATE COLLISION SURFACE, and a mod can wreck the grip
  without touching a single bow node.** `maskingleft`/`maskingright` are not locomotion states: a
  node there owns a few bones via `m_SubStateBoneWeights` and **composites them over** whatever the
  base layer plays. So every bow animation plays correctly and only the bow and arrow are held
  wrong — which is exactly how this presented and why it reads as an animation bug when it is not.
  - **The trigger is our own off-hand arrow.** Putting a display item in the secondary hand makes
    `primary ~= secondary`, and every mod that poses hands tests precisely that. **Fancy Handwork**
    (workshop `3771638611`, id `FancyHandwork`) returns early for `primary == secondary`
    (`aFancyHandwork.lua:227-258`, the branch that *clears* its masks), so a vanilla two-handed
    weapon never reaches the code below — ours does. It then sets `RightHandMask =
    "holdinggunright"` (`:270-272`, primary is a `HandWeapon` and `isRanged()`) and `LeftHandMask =
    "holdingitemleft"` (`:281-299`), whose nodes claim **`Bip01_Prop1`** (the bow) and
    **`Bip01_Prop2`** (the arrow) at weight 1.0 from a generic pistol/carry clip — discarding the
    alignment baked into the 18 re-exported `Bob_Rad*_Bow` clips.
  - **Fixed by two shadow nodes**, `maskingleft/offhandmask_bow.xml` and
    `maskingright/primaryhandmask_bow.xml`, each carrying **one `Bip01` binding at weight `0.00`**.
    `AnimationTrack.initBoneWeights` (`:569-606`) zeroes the array then applies each binding with
    `includeDescendants` defaulting **true**, merging by `Math.max` (`:614`) — so that single
    binding zeroes the whole skeleton and the node contributes nothing, handing both prop bones
    back to the base layer. **Never ship an empty `m_SubStateBoneWeights`:** `AnimNode.Parse`
    (`:167-173`) substitutes a default set that *claims* `Bip01_Prop1` and `Bip01_Prop2` at 1.0 —
    the exact opposite. `graph-audit.py` fails on both mistakes.
  - **These are the only nodes in the mod that shadow a THIRD-PARTY name** rather than a vanilla
    one (`FHholdingitemleft` / `FHholdinggunright`; vanilla ships nothing in those states our gates
    could reach). `graph-audit.py` knows them by its `THIRD_PARTY_SHADOW` table, which is also
    where a future sibling gets registered.
  - **They gate on `RadArcheryNocked`, not on `RadArcheryRangedType == bow` alone, and that is not
    redundancy.** A bow in the primary hand is *also* true when the player has deliberately put
    something else in the off-hand — Fancy Handwork's Ctrl+hotbar does exactly that, and
    `RadArcheryNockedArrow.lua`'s `claimable` test leaves the slot alone. Posing that item is the
    other mod's business. The two guard scenarios in the audit assert the shadows stay out of it.
  - **Do NOT "fix" this with `PrimaryAnimMask`/`SecondaryAnimMask`, however neat it looks.** Those
    script fields build an `ItemReplacement` (`Item.java:1938-1950`) that FH honours as a skip
    (`:270`, `:281`), and `ModelManager.addEquippedModelInstance` short-circuits for a `HandWeapon`
    at `:717-728` and never reads it, so rendering really would be untouched. But
    `IsoPlayer.canPerformHandToHandCombat()` (`:3775-3784`) returns **false** once *both* hand items
    carry a replacement, and `CombatManager.pressedAttack` (`:3176`) then calls
    `clearHandToHandAttack()` — **the player could no longer fire the bow.** On the arrow alone it
    is survivable but only ever fixes the off-hand.
  - Fancy Handwork's `FancyHands.nomask` table looks like an opt-out and is **dead** — defined at
    `aFancyHandwork.lua:15` and read nowhere. Injecting into it does nothing.
- **Anim state variables:** `RadArcheryRangedType` (set by `RadArcheryBowAnim.lua`, gates every bow
  node: idle, walk, run, sprint, the four sneak states, both strafe nodes, aim and fire),
  `RadArcheryFiring` and `RadArcheryBowShot` (fire bracket + release cue, both read by
  `RadArcheryBowFireSound.lua`), and `RadArcheryNocked` (set by `RadArcheryNockedArrow.lua`, gates
  only the two masking shadow nodes; see the masking bullet above for why it is distinct from
  `RadArcheryRangedType`). Each is set in the AnimSets XML and read in Lua — rename in both
  places together if ever changed. All four are **strings**, `RadArcheryNocked` deliberately so:
  `setVariable` is overloaded on `(String,String)`, `(String,boolean)` and `(String,float)` at the
  same arity, and this mod has already lost a release twice to Kahlua picking the wrong same-arity
  overload silently (`ItemContainer.AddItem`, `IsoPlayer.isLocalPlayer`).
- **Anim clips:** the `Bob_Rad*` set in `42/media/anims_X/Bob/`. The engine resolves a clip by its
  INTERNAL action name, not its filename, and merges every clip in a `.glb` into one global map — so
  internal name must equal filename on every export. `RadArcheryBowFireLock.lua` was deleted on
  2026-08-03 when the fire node moved to an upper-body mask. Run `python tools/anim-audit.py` to
  check every node reference resolves without launching the game; it also verifies each mod clip's
  internal name and duration.
- **Limping is a BLEND SLOT, not a node — there is no limp node to shadow.** Added 2026-08-12 with
  six clips (`Bob_RadWalk{Light,Heavy}Limp{L,R}_Bow`, `Bob_RadRunLightLimp{L,R}_Bow`). The whole
  feature is `m_AnimName` substitution inside the existing `movement/walk_bow.xml` (`walkrifle`, 6
  slots) and `run/run_bow.xml` (`runRifle`, 8 slots): both already declare `m_Scalar = WalkInjury` /
  `m_Scalar2 = WalkSpeed`, and their `XPos`/`YPos` are byte-for-byte vanilla `defaultWalk.xml` /
  `defaultRun.xml`, so slot *n* means exactly what it means in vanilla. X sign is which leg
  (+ right, − left), |X| is severity (0.5 light, 1.0 heavy), Y is WalkSpeed. **The two nodes'
  slot orders differ** — the per-slot table is in each file's header comment; read it before
  editing rather than assuming walk's order.
  - **The run node's Y=0 edge takes WALK limp clips**, because Y there spans walk→run, not
    slow-walk→walk. Vanilla ships **no run-heavy-limp clip at all** (a heavy limp caps WalkSpeed
    below the run node's Y=1 corner), which is why the bow set has run limps in LIGHT only — do
    not author a `Bob_RadRunHeavyLimp*_Bow`, there is no slot for it.
  - **Sneak and strafe need nothing.** Vanilla's sneak nodes fill their WalkInjury slots with
    `*_Slow` clips, not limps, and no strafe node references a limp clip — so the six
    `*Sneak*_bow` / `strafe*_bow` nodes are already correct and must not be "completed".
  - Slot 6 of walk (`0.00, 0.00`) is vanilla's `Bob_WalkSlow_Rifle` slot and stays on
    `Bob_RadWalk_Bow`: the mod ships no slow-walk bow clip. Same reasoning put the bow *walk* clip
    in run slot 1 (vanilla's `Bob_WalkRifle` slot), which is reached whenever a limp drags
    WalkSpeed toward 0 inside the run node.
  - A limp clip needs its `Bip01` root translation channel like any other locomotion clip; an
    in-place export limps on the spot. `anim-audit.py` does not check for root motion — it checks
    name, presence and non-zero duration only.
- **Never export a held pose as a single keyframe.** A zero-duration clip breaks any blend space it
  sits in: `AnimLayer.findSyncTrack` (`AnimLayer.java:1047`) picks the highest-weight track as the
  sync track without checking duration, `getCurrentTimeFraction()` then returns `0/0 = NaN`, and
  `AnimLayer.java:340` forces every other looping track in the layer to that NaN time — the skeleton
  collapses. Give a static pose two identical keyframes spanning the usual 0.667s. `Bob_RadBow_Aim`
  shipped with one keyframe and collapsed the character's upper body when strafing while aiming;
  `tools/anim-audit.py` now fails on any zero-duration clip.
- **Sound quirk:** custom `file=` clips must be played with `player:playSoundLocal()`, never the
  world-emitter `playSound()` path, which does not reliably resolve mod clips. That is why every bow
  sets `SwingSound = null` and routes its thwip through `RadArcheryBowFireSound.lua` instead — the
  engine would also fire `SwingSound` at the animation's start rather than a chosen frame. Sounds
  live in `scripts/sounds/radarchery_sounds.txt`: `BowRelease` → `media/sound/BowReleaseSound.ogg`.
- **Archery skill:** a custom ten-level perk declared in `42/media/perks.txt`, the only entry
  point the engine offers (`CustomPerks.init` reads `<mod>/<version>/media/perks.txt`,
  `CustomPerks.java:25-42`, then publishes it to the Lua `Perks` table, `:64-71`). `parent =
  Firearm` is what groups it beside Aiming and Reloading — `ISCharacterInfo.loadPerk` buckets
  by `getParent()`. XP persists by perk id with no save code (`IsoGameCharacter.java:18316`).
  **It fully replaces Aiming for bows**, in two halves. (1) `lua/server/RadArcheryXP.lua`
  removes vanilla's `xpUpdate.onWeaponHitXp` listener and registers a wrapper: bows award
  Archery, everything else is delegated to the original function untouched. Vanilla awards
  ranged XP from **Lua**, not Java — `XP.AddXP(HandWeapon, int)` is `@Deprecated` and empty
  (`IsoGameCharacter.java:18309`) — which is the only reason this is interceptable. Do not
  "simplify" it to subtracting the Aiming XP back: vanilla's award can cross a level
  threshold and fire `LevelPerk` plus the level-up sound (`:18239-18250`), so a compensating
  negative award produces a phantom Aiming level-up on every bow hit near a threshold.
  **The wrapper no longer awards anything** — it only suppresses vanilla's Aiming award for
  bows and keeps the favourite-weapon counter. **The award lives on `OnHitZombie`** (`installHitHook`), and the split from the
  `OnWeaponHitXp` wrapper is deliberate: `OnWeaponHitXp` does **not** fire for every arrow
  that damages a zombie. On a failed hit-chance roll, `FirearmUseDamageChance` at its default
  of 2 (`SandboxOptions.java:247`) makes `CombatManager` bypass the `continue` at `:728` and
  set `ignoreHitCountDamage`; it still calls `hitObject.Hit(...)` at `:1101` with damage
  intact (`bIgnoreDamage |= ignoreHitCountDamage` only lands at `:1177`, after the fact),
  while the XP trigger at `:1109` is gated on `!ignoreHitCountDamage` and skipped. So roughly
  half of all bow kills awarded nothing.
  `OnHitZombie` fires at the very top of `IsoZombie.Hit` (`IsoZombie.java:1363`), before the
  `super.Hit` that resolves damage and before `avoidDamage` / the `WeaponHitCharacter` hook
  can zero it — so it is the literal "an arrow connected" signal, which is what players asked
  for. **Zombies only, deliberately: bow hits on animals and NPCs no longer train Archery.**
  **The award sat on `OnWeaponHitCharacter` until 2026-08-11 and never fired once in the
  shipped v1.0**, because its guard called the STATIC `IsoPlayer.isLocalPlayer(wielder)` —
  overloaded at the same arity on `(IsoGameCharacter)` (`IsoPlayer.java:6552`) and `(Object)`
  (`:6556`). **That is the same Kahlua overload shape that made `ItemContainer.AddItem`
  silently add nothing here**, and it is now the second time it has cost this project a
  release. Use the arity-0 **instance** `isLocalPlayer()` (`:6538`), which is not declared on
  `IsoGameCharacter` at all, so a non-player wielder falls out on a nil check rather than a
  dispatch. `tools/archery-skill-audit.py` fails on the static form, on
  `Events.OnWeaponHitCharacter.Add`, and on a missing `Events.OnHitZombie.Add`.
  **The rate is `ARCHERY_XP_PER_HIT`, and it is the value that LANDS, not the value passed to
  `addXp`.** It is `0.8` per connecting hit below Archery 5, retuned from 1.35 on 2026-08-11
  after in-game testing. Change that one constant and nothing else. The distinction is
  load-bearing: `AddXP` sets `mod = 0.25` for any perk absent from the descriptor's XPBoostMap
  (`IsoGameCharacter.java:18169-18171`, exempting only Sprinting/Fitness/Strength), and
  **nothing in the game can ever put Archery in that map** — only professions populate it
  (`SurvivorDesc.java:151`). So the handler multiplies by **4** to cancel the quartering
  exactly, and hands `addXp` 3.2 to land 0.8. The ×4 is gated on `getPerkBoost(...) == 0` so it
  never stacks on a real boost. Above Archery 5 the award is **divided** by 2.7, mirroring
  vanilla's ranged shape where that bonus applies only below level 5 (`XpUpdate.lua:79-83`) —
  written as a division so the constant stays the literal landed value at the levels players
  actually occupy. **0.8 deliberately gives up vanilla parity:** the old ×0.5 existed because
  we award on every arrow that CONNECTS while vanilla awards only on arrows passing the
  hit-chance roll, so halving kept the rate per arrow *fired* equal to a firearm's. At 0.8 it
  is about 0.59× vanilla. That is a chosen balance decision. Player-facing rate tuning belongs
  in the `MultiplierConfig.Archery` sandbox slider.
  Removal is by stored reference (`RadArchery._xpWrapper` / `_xpDamageHook`), never a boolean
  guard, because
  reloading vanilla's `XpUpdate.lua` re-adds its listener — a guard that made us skip would
  leave both registered and double every gun's Aiming XP. (Reloading it takes
  `/reloadlua "XpUpdate.lua"`; a bare `/reloadlua` cannot do this — see Testing below.) (2)
  `lua/client/RadArcheryAiming.lua` zeroes the bow's four `AimingPerk*` fields and folds an
  Archery-scaled bonus into `HitChance` / `CriticalChance` / `MaxRange` instead. Only those
  three Aiming effects route through per-weapon fields (`CombatManager.java:2652`,
  `IsoPlayer.java:3854`, `HandWeapon.java:966`); recoil, sway, sight range and the wind
  penalty read Aiming off the **character** and cannot be reached from Lua, so a
  rifle-trained character still holds a bow marginally steadier — accepted, not a bug.
  **The `MaxRange` fold also leaks into target ACQUISITION, not just firing range — a
  deliberate, user-approved divergence from vanilla, not a bug to "fix" later.** Vanilla's
  `AimingPerkRangeModifier` only ever enters play through the owner-aware
  `HandWeapon.getMaxRange(owner)` overload used when actually firing
  (`CombatManager.java:3584`); the candidate-target list `CombatManager` rebuilds every tick
  instead multiplies the raw, no-arg `weapon.getMaxRange()` by `weapon.getRangeMod(owner)`
  (`CombatManager.java:1404`), and `getRangeMod` (`HandWeapon.java:516-529`) returns `1.0` for
  anything but a high-level Blunt/Axe/Spear melee weapon — always `1.0` for a bow. Because we
  fold the Archery bonus into the base `MaxRange` field itself instead of leaving it in
  `AimingPerkRangeModifier`, that raw `getMaxRange()` sees the scaled value too, so Archery
  extends how far a bow can *acquire* targets, not just how far it can fire once aiming. Do
  not route the range bonus back through `AimingPerkRangeModifier` to "match vanilla" — the
  buff is intentional and has been reviewed. Additional Aiming effects that still apply to
  bows, unreachable from Lua for the same reason as above: `muscleStrainMod` still reduces arm
  strain from bow use (`HandWeapon.java:820`, consumed at `IsoGameCharacter.java:16990` inside
  the `isAimedFirearm()` branch every bow sets true — there is no per-weapon lever, the perk
  comes from `weaponCategories`); `updateAimingDelay` reads Aiming twice, not once — the sway
  reduction already covered above plus a second, distinct term earlier in the same function
  (`IsoGameCharacter.java:11784`) that scales the recoil-delay threshold aiming has to clear
  before the delay starts counting down; animals shot with a bow bleed out faster
  (`IsoAnimal.java:1166`); and a PvP ranged critical-hit term (`CombatManager.java:3312`).
  `AimingPerkMinAngleModifier` is zeroed but is cosmetic either way: only
  `IsoGameCharacter.java:8643-8644` reads it, to draw the aim outline, while real target selection
  uses raw `getMinAngle()` (`CombatManager.java:1407`). **Hit chance caps at 95** —
  `CombatManager.java:2651` clamps `min(getHitChance(), 95)` *before* adding the perk
  modifier, so a base-folded bonus saturates where vanilla's would not; CompoundBowRed reaches
  it at Archery 9 and CompoundBowHeavyRed reaches it at Archery 8. `getHitChance()` still reads
  the raw `105` (`HandWeapon.java:1543`) for a maxed CompoundBowHeavyRed, which is expected, not
  a bug to fix. **`42/media/sandbox-options.txt` is load-bearing:** `AddXP`
  dereferences `getOptionByName("MultiplierConfig." + perk)` with no null check
  (`IsoGameCharacter.java:18212`), so without a `MultiplierConfig.Archery` option every
  Archery XP award NPEs on a game with the global XP multiplier toggle off. That option's
  **`page = Character` is separately load-bearing, for the UI rather than the crash**:
  `ServerSettingsScreen.lua:5135` adds a custom option to the settings screen only when
  `getPageName()` is non-nil, so a page-less option registers fine — NPE closed, nothing
  crashes — while rendering no slider at all. `Character` is the vanilla page holding the XP
  multipliers (`:4966-5036`), and custom options append, so Archery lands after Glassmaking.
  Its label resolves through `Translator.getText("Sandbox_" + shortName)`
  (`SandboxOptions.java:1367`) where `shortName` is the segment after the dot (`:1341-1342`),
  hence `Sandbox_Archery` in `Translate/EN/Sandbox.json`. Custom perks also
  always train at 0.25× — `AddXP` applies that to any perk absent from the character's
  XP-boost map (`:18169`), which only professions populate (`SurvivorDesc.java:151`) — the
  same rate Aiming trains at for a character with no firearm profession. **Interaction with the
  nocked arrow, checked:** when `RadArcheryNockedArrow.lua` puts the display arrow in the
  off-hand, that also fires `OnEquipSecondary`, so `RadArcheryAiming.lua`'s handler runs
  `scaleBow` on the arrow item too — but `RadArchery.BowArcheryScaling[item:getType()]` is nil
  for `NockedArrow{Wooden,Hunting}`, so it returns before touching any field, and
  `onPlayerUpdate` only ever reads `getPrimaryHandItem()`, never the off-hand. `RadArcheryAiming.lua`
  and `RadArcheryBow.lua` write disjoint weapon fields (accuracy vs. damage/ammo), which is why
  both can tick every frame on the same bow instance without interfering.

## Loot distribution

`lua/server/item/RadArcheryLoot.lua` injects into two roots on `OnInitWorld`:

- **`ProceduralDistributions.list[<name>].items`** — container loot. Bows and arrows
  reach hunting cabins (`Hunter`, `HuntingLockers`), ranger stations, gun/pawn retail, sporting
  and camping lists, survivalist and criminal stashes, all five `Garage*` lists at a deliberately
  tiny weight, and generic household shelving.
- **`Distributions[1].all.Outfit_<name>.items`** — the inventory a zombie in that outfit carries,
  which drops with the corpse. This is the only vanilla-supported way to get archery gear out in
  the world rather than inside a container: **there is no distribution hook for spawning an item
  loose on a floor tile or a table top.** Hunter, Ranger, Ghillie, Camper, Backpacker, the
  Survivalist family, Redneck and Farmer carry it.

Rules, all enforced by the audit:

- **Never verify loot by looting.** Container contents are random and the worst failure mode is
  silent — a misspelled list name makes `addItem` return without an error, so the item spawns
  nowhere with nothing to notice. Run `luajit tools/loot-audit-offline.lua` (no game launch), or
  call `RadArchery.auditLoot()` from the in-game Lua console. Set `RadArchery.Debug = true` in
  `lua/shared/RadArcheryRegistry.lua` to have it run automatically on world load.
- **Pick lists by contents, not by name.** `GunStoreCases` sounds like a weapon rack; its seven
  entries are all `Bag_RifleCase*` / `PistolCase1` / `Bag_ProtectiveCaseSmall_Pistol1` and it
  holds no weapon of any kind. Bows used to spawn there, which is why the audit fails on any bow
  in it. Nothing in the mod targets it now. Dump a list's items before adding to it.
- **Watch the sum, not the single weight.** A list receives sixteen bow colors at once. Keep
  each list at or under a quarter mod content; the audit flags anything above 25%.
- **RadGunMod shares twenty of these lists.** Neither mod's own audit can see the other's weight,
  so `tools/loot-audit-offline.lua` replays `../RadGunMod`'s loot script too and reports the
  combined share. `PawnShopGuns` is the tightest at ~23%; lower a weight in one of the mods
  before it crosses 25%.
- **Craft-only and render-only items must appear in no list**: the three carved bows, all five
  carved-line arrows (`CarvedArrow`, `FineCarvedArrow`, `StoneTippedArrow`, `BoneTippedArrow`,
  `TippedCarvedArrow`), the two `NockedArrow*` display items and the six tracer registrars.

## Translations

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

## When the crossbow comes back
**It needs new art** — `Crossbow.fbx`, `Crossbow.png` and `Item_Crossbow.png` were deleted on
2026-08-07, and the bolt art was renamed to `HuntingArrow` because the arrows render with it.
Do not expect to revert a commit and have a crossbow. It was iron-sighted by design; the firearm
scopes it once mounted stayed in RadGunMod, so do not add `ModelWeaponPart … Scope` lines unless
building an archery-native optic system. Give it its own fire sound rather than reusing
`BowRelease`, and re-register `radarchery:crossbow_bolt` in `42/media/registries.lua`.

## Testing
No build step. Symlink/copy into `ProjectZomboid/mods/`, enable, spawn via the debug spawner (`` ` ``),
check `%USERPROFILE%\Zomboid\console.txt` for parse/Lua errors.

**`/reloadlua` takes a filename and a bare `/reloadlua` is a silent no-op.** It is a server
command declared `@CommandArgs(required = "(\\S+)")` (`commands/serverCommands/ReloadLuaCommand.java`),
which matches one file by suffix against `LuaManager.loaded` and re-runs just that file — so use
`/reloadlua "RadArcheryBow.lua"`. `/reloadalllua` (alias `/reloadluaall`) re-runs everything.
Neither reloads scripts or translations; those load at startup only.

**Server-side Lua does not run at the main menu.** `lua/server/` files (e.g. `RadArcheryXP.lua`)
execute when a world loads, so their `print` output does not reach `console.txt` until you are
in-game — expect it deep in the file, among the `WorldGen` warnings, not near the mod-load lines.

`python tools/nocked-arrow-audit.py` cross-checks each `nockedDisplay` against its item and model
blocks, the `WeaponSprite`/`StaticModel` fields, the `attachment Bip01_Prop2` block, and the
mesh/texture files on disk.

`python tools/tracer-config-audit.py` checks that every AmmoType `registries.lua` registers is also
declared by an `AmmoType = ...` field on some item script, and that no such item carries the
`fake_weapon` tag. Without a static declaration the engine builds no bullet-tracer config and firing
that ammo NPEs — see **Key mechanics** above. Run it after adding an arrow or ammo type.

`python tools/arrow-selection-audit.py` checks the nock path offline. Three of the defects it
catches are silent **only in multiplayer** — a timed-action class outside `lua/shared/`, a
`new()` parameter renamed without its field, a `derive()` name that no longer matches — so no
amount of single-player testing can find them. It also fails on any reintroduced `setAmmoType`,
on a `~= getPlayer()` guard (which excludes split-screen player 2), on the ambiguous static
`IsoPlayer.isLocalPlayer(x)`, on an arrow with no item script, on bows declaring different
AmmoTypes, and on a `getText` key missing from EN. It carries its own negative tests.

`luajit tools/loaded-arrow-test.lua` unit tests `RadArchery.loadedArrow` against the real
registry: modData outranking the live AmmoType, both fallbacks, unknown and non-string keys, and
a weapon missing either accessor.

`python tools/translation-audit.py` checks every non-EN language folder against EN: folder name
valid, category filenames known, UTF-8 with no BOM, parses as a JSON object of strings, marker key
names the right language, and no key EN lacks. Untranslated and absent keys are reported as notes,
not failures — they fall back to English by design. Every defect it catches is either silent
in-game or takes down translation loading for the whole game at startup; see **Translations**
above. It carries its own negative tests. Run it after any translation edit, and note that
translation files load at **startup only** — `/reloadlua` does not re-read them.

`python tools/node-selection-audit.py` answers "when another animation mod is installed too, does
our node actually get **selected**?" — the only defect class here that does not exist with
RadArchery alone, and which `graph-audit.py` and `anim-audit.py` are both blind to. It ports
`AnimNode.compareSelectionConditions` / `AnimState.addNode` / `AnimState.getAnimNodes` verbatim
(decompiled with `javap -c` from `projectzomboid.jar`), resolves `x_extends` by `x_name`, auto-detects
every workshop mod shipping `AnimSets/player` **under any build folder name, not just `42`**, and
asserts a RadArchery node wins ten bow
scenarios (crouch/stand × idle/aim/fire, plus walk, run and the two masking layers) — and, in two
**guard** scenarios, that the masking shadows do *not* win when the off-hand is somebody else's.
Its "highest third-party contender"
listing is **informational only** — a node merely out-ranking ours is not a bug, since LS's prone
nodes outrank every bow node and should. Requires the game installed at the `VAN` path; skips
cleanly otherwise.

`python tools/icon-audit.py` checks that every `Icon = X` field resolves to a
`textures/Item_X.png` that exists and is exactly 32×32, reading the PNG IHDR directly so it
needs no PIL or ImageMagick (neither is installed; note `C:\Windows\system32\convert.exe` is
the Windows FAT utility, not ImageMagick). It carries its own negative tests. Both failures
it catches are silent in game — see the icon bullet in **Key mechanics**.

`luajit tools/recover-chance-test.lua` unit tests `RadArchery.getRecoverChance` against the
real registry file: fallback when `SandboxVars` is absent, a missing per-arrow key, both
extremes, clamping, non-numeric values and a nil entry. It is the only genuinely unit-testable
function in the mod — everything else needs the engine.

`luajit tools/loot-audit-offline.lua` replays the loot injection against the real vanilla
distribution tables without launching the game, then breaks those tables ten ways to confirm each
defect class is still detected. See **Loot distribution** above.

`powershell -ExecutionPolicy Bypass -File tools\sync-workshop.ps1` stages the Steam Workshop
upload. **Run it before every upload.** The Workshop item lives at `Zomboid/Workshop/RadArchery/`
(outside this repo; id `3775407541`), and the layout is deliberate:

- `Contents/mods/RadArchery/42` is a **junction** to this repo's `42/`, so all game content is
  always live and can never be stale.
- `mod.info`, `preview.png` and `README.md` are **copies**, because the folder can no
  longer be one junction to the repo root — that shipped `planning/` and `tools/` to subscribers.
- `preview.png` also exists at the **Workshop root**, and that is the copy Steam uses for the
  listing thumbnail.
- **`CLAUDE.md` is deliberately NOT shipped** (excluded 2026-08-13; it was a copy until then).
  It is the authoring guide for this repo — decompiled-engine notes, invariants and warnings to
  future maintainers — none of which means anything to a subscriber. `README.md` is the
  player-facing document.

Those copies are the whole reason the script exists: the root `preview.png` silently shipped a
stale 256x256 thumbnail **twice**, because nothing links it to the repo and `git status` cannot
see a Workshop folder that is not in the repo. The script re-creates the junction if missing,
re-copies every shipped file, then verifies each one by MD5 against its source and exits non-zero
on any mismatch. It also prints what it excluded, so a new top-level directory shows up as
excluded and you notice it. Editors leaving `preview.png~` behind are excluded automatically —
under the old whole-repo junction that backup shipped too.

**Un-shipping a file takes only its removal from `$rootFiles`, because the script prunes.** Before
2026-08-13 it copied in but never deleted, so dropping a name would have left the last copy sitting
in the upload folder shipping forever — the same silent-staleness bug as the stale thumbnail, in a
new costume. The prune step deletes any loose file in the destination that is no longer listed
(files only; it must never touch the `42` junction) and reports what it removed. Removing
`CLAUDE.md` is what surfaced this, and the prune is what actually got it out of the upload folder.

**This directory is a standalone git repo, and it is the working copy.** `origin` is
`github.com/cwandel-afk/RadArchery` (private, created 2026-08-10). Commit and push normally:

```bash
git push origin main
```

There is no longer any workspace repo. `Zomboid/mods` was a single repo holding all five mods
until 2026-08-12, when each was split out into its own; `Zomboid/mods` itself is now an ordinary
directory with no `.git` at all, and `RadArchery/`, `RadBags/`, `RadGunMod/`, `RadVehicleMod/` and
`RadVision/` are five independent repos. Sibling mods are therefore reachable on disk
(`../RadGunMod`, which `tools/loot-audit-offline.lua` still reads) but are **not** part of this
repo's history and never appear in its `git status`.

**Nothing here is a mirror, and `git subtree` plays no part.** Between 2026-08-10 and 2026-08-12
this repo was a push-only subtree split of the workspace repo, edited only via `Zomboid/mods` and
updated with `git push radarchery "$(git subtree split --prefix=RadArchery)":main`. That is dead:
the source repo it split from no longer exists, there is no `radarchery` remote, and running that
command today would fail. Edit files here and push here. The split is why the history reaches all
the way back to 2026-07-27 with files at the repo root rather than under `RadArchery/`.

`python tools/archery-skill-audit.py` checks the Archery data files offline: `perks.txt`
parses with all ten XP levels and `parent = Firearm`, `sandbox-options.txt` declares
`MultiplierConfig.Archery` with `page = Character`, `IG_UI.json` has both `IGUI_perks_Archery`
(the skill's name in the panel) and `IGUI_perks_Archery_Description` (its hover tooltip —
`ISSkillProgressBar.lua:78` appends it with `getText`, so a missing key prints the raw key;
the optional per-level `..._Description1`..`10` lines use `getTextOrNull` and may be absent),
and `Sandbox.json` has `Sandbox_Archery`. Every one of those failures is silent at runtime. Note
`perks.txt`, `sandbox-options.txt` and the translation JSONs load
at startup only — `/reloadlua` does not re-read them. It also fails on any drift between
RadArchery.BowArcheryScaling and the bow scripts' HitChance / CriticalChance / MaxRange /
AimingPerk* fields.

It also fails if `RadArcheryXP.lua` registers on `OnWeaponHitCharacter`, fails to register on
`OnHitZombie`, or calls the ambiguous static `IsoPlayer.isLocalPlayer(x)`; and it checks each
arrow's recovery sandbox option — presence, `type = integer`, all three of min/max/default,
`page = RadArchery`, both translation keys, and that the option default matches the registry's
`recoverChance`.
