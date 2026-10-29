---
paths:
  - "42/media/lua/client/RadArcherySlingshotLook.lua"
  - "42/media/scripts/slingshots/**"
---

# The slingshot's held look: Rest, and Drawn while aiming

Two meshes on one item: `RadSlingshot_Rest` (`Slingshot_Standard_Rest.fbx`) and
`RadSlingshot_Drawn` (`Slingshot_Standard_Drawn.fbx`), one texture. **The slingshot is Drawn only
while aiming and not busy**, and Rest everywhere else: idle, walking, on the belt, on the ground,
and through a release or a reload even with aim held. Verified in SP and on a dedicated server
with a second player watching, 2026-10-23 (`2026-10-22-two-mesh-slingshot-plan.md`). The family
itself is `slingshot.md`.

## The mechanism is the crossbow's, with a different signal

- **The held mesh is the model index into `WeaponSpritesByIndex`** (`HandWeapon.java:2257-2261`).
  The **look index IS the model index**: `RadArchery.SlingshotLooks = { rest = 0, drawn = 1 }`,
  1:1, unlike the crossbow's 13 looks over 2 blocks. **That order is frozen once saves exist.**
  The three by-index lists must stay the same length (2); the get is unguarded.
- **The owner rebuilds on a change only**: `setModelIndex` then one `resetEquippedHandsModels()`.
  `setIsAiming` queues no rebuild of its own, and `resetModel()` skips the hand models. The rebuild
  re-adds the off-hand `RadNockedMarble` untouched and clears `RightHandMask`/`LeftHandMask`
  (`ModelManager.java:595, 604`); no hand pop was seen on aim start or release.
- **The muzzle is on BOTH blocks and identical.** `BallisticsController` reads the live hand
  model's `muzzle` each update, and every shot is fired with the Drawn mesh in hand, so a wrong
  Drawn muzzle would cull every hit silently (`muzzle-attachment.md`). `loaded-arrow-test.lua`
  asserts both blocks match.

## Who decides, and why it is a synced variable

**The engine carries no aim bit to other clients**: `isAiming` is a local field, the player packet
has no aim flag, and the `aim` anim variable is a lambda over the local `isAiming()`. So the owner
writes `RadArcherySlingshotLook` (`"0"` / `"1"`, `""` with no slingshot in hand), registered in
`RadArchery.SyncedAnimVars` from `lua/shared` (`animation-variable-sync.md`).

`RadArchery.slingshotLookIndex(aiming, busy)` is pure: Drawn only for a literal `true` aim while
not busy. **Busy is either flag:**

- `RadArcheryFiring == "true"`, which the `FirearmSingle_*.xml` fire nodes set at the release
  clip's start and clear at its end. Rest for the whole loose.
- `PerformingAction == "Reload"`, which `BaseAction.setActionAnim` writes for any action on the
  `Reload` anim and `stopTimedActionAnim` clears. Both the nock (`ISReloadWeaponAction`) and the
  un-nock (`ISUnloadBulletsFromFirearm`) set it, so a reload with aim held is Rest throughout.

`RadArchery.slingshotLookFromVar` maps the synced string back: only `"1"` is Drawn; nil, `""` and
anything unknown are Rest.

## The server's index is stale, so observers need two paths

The model index is per-client and in no sync packet. On every equip packet (each nock, un-nock and
display-hide at the shot) the server re-sends **its** copy of the item, whose index was rolled at
random at creation, and the observer builds a fresh object from it. So:

- **The owner** enforces its look every `OnPlayerUpdate` and on `OnEquipPrimary`.
- **Observers** apply on `OnEquipPrimary`, which fires for a remote player on an MP client
  **before** the queued rebuild, so the new copy draws right with no flicker, **and** poll every
  `RadArchery.SlingshotLookPollTicks` (5) from `OnTick`, because the aim edges fire no event and
  `OnPlayerUpdate` never fires for a remote player. An unset variable reads Rest, unlike the
  crossbow: a fresh copy can carry the server's random index 1.
- A slingshot leaving a hand is put back to Rest with no rebuild of its own.

## Belt, holster and ground are Rest by a tag

`Tags = Firearm;UseWorldStaticModel` makes an attached item draw `getStaticModelException()` =
the world model, and `WorldStaticModelsByIndex = RadSlingshot_Rest;RadSlingshot_Rest`, so a hung or
dropped slingshot is Rest for any index, including the half that spawn with index 1. Observed: 6 of
6 Rest on the belt and dropped. Without the tag about half would hang Drawn.

## Tuning, and what only a second player can see

`world`, `Bip01_Prop1` and the holster attachments were tuned in game in the attachment viewer
(both blocks ended on the same `Bip01_Prop1`). The Drawn block's `world` is never drawn. The viewer strips
the file's comments (`slingshot.md`).

**Offline**, `loaded-arrow-test.lua` pins the list lengths, the meshes on disk and the Drawn
muzzle; the registry functions are pure. **Only a second player** can see the observer half: the
swap on the aim edges, no flicker on equip, nock and shot, a late joiner seeing the current look.
The server pass on 2026-10-23 passed as a whole; the late joiner was not reported separately.

Related: [[slingshot]], [[crossbow]], [[animation-variable-sync]], [[muzzle-attachment]].
