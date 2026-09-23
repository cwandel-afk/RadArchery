---
paths:
  - "42/media/lua/shared/RadArcheryQuiverStow.lua"
  - "42/media/lua/shared/RadArcheryQuiverLocation.lua"
  - "42/media/lua/client/RadArcheryQuiverDisplay.lua"
  - "42/media/lua/server/RadArcheryQuiver.lua"
  - "42/media/scripts/quivers/*.txt"
---

# The Leather Quiver

> **No audit guards any of this.** `quiver-audit.py` was removed on 2026-09-01 when the audit set
> was cut to the 14 mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where
> this page says something is "pinned" or "enforced", read it as **what to verify by hand**.

The quiver added 2026-08-19 is a **rebuild**, not the pre-v1 quiver code revived
(`memory-project-history.md`). Four files: the accept function (`lua/server`), the stow decision
(`lua/shared`), the worn display bundle (`lua/client`), and the body-location registration
(`lua/shared`).

## The accept function must live in `lua/server`, and the reason is not the obvious one

Vanilla's `media/lua/server/Items/AcceptItemFunction.lua` opens with `AcceptItemFunction = {}` — a
plain assignment that **replaces** the global table, not a merge. `LuaManager.LoadDirBase` runs
`"shared"` at boot (`LuaManager.java:1232`) and `"server"` only at world load
(`GameLoadingState.java:150` for SP and the MP client, `GameServer.java:1454` for the dedicated
server), and inside each pass the vanilla files are concatenated ahead of the mod files
(`LuaManager.java:1180-1182`). A definition made from `lua/shared` is therefore **wiped before the
world exists**. That shipped: the quiver accepted everything and `console.txt` filled with
`no such function "AcceptItemFunction.RadArchery_Quiver"` once per attempted transfer.

This costs nothing in reach. `ItemContainer.isItemAllowed` resolves the name through
`LuaManager.getFunctionObject` on whichever host runs the check, and `lua/server` executes in all
three deployments. It is `lua/client` a dedicated server never runs, not `lua/server`.

**Accept functions return TRUE to ACCEPT** (vanilla `lua/server/Items/AcceptItemFunction.lua`).
Inverted, the quiver takes everything except arrows, which reads as a broken container rather than
an inverted test.

## The tag is an object, not a string

`InventoryItem.hasTag` has exactly two overloads — `hasTag(ItemTag...)` and `hasTag(ItemTag)`
(`InventoryItem.java:3180,3184`) — neither takes a `String`, and every vanilla call site passes the
constant. A mod tag has no constant; `RadArchery.ArrowTag`, set in `registries.lua` to the object
`ItemTag.register("radarchery:arrow")` returns, is the only handle. Passing the string
`"radarchery:arrow"` raises no error and matches nothing — the quiver silently refuses every arrow
with nothing in `console.txt`. Matching by tag rather than an item list is the interop seam
(`item-tags.md`); the off-hand display arrows must never carry it, and do not.

## There is no count limit, and that is deliberate

The accept function used to end in `container:getItems():size() < quiver.capacity`, a fifteen-arrow
cap read from `RadArchery.Quivers`. It came out on 2026-08-21 because **it could not be enforced in
multiplayer and its one-sided enforcement was itself the bug**:

- `ISInventoryTransferAction:isValid()` opens its multiplayer branch with `if isClient()` and
  **returns true at `:75`** — ahead of the `hasRoomFor` call at `:110` and the `isItemAllowed` call
  at `:117`. On an MP client a drag never consults the accept function at all, and the quiver
  quietly filled past its own cap (a real session reached 20 arrows).
- `RadArchery.stowArrow` runs under `if not isClient()` and does consult it. So the un-nock path
  honoured a cap the drag path ignored: once overfilled by dragging, every returned arrow was
  refused and went to the main inventory — exactly the symptom the quiver was built to remove.

Capacity is now the container's own `Capacity =` weight budget in `quivers/Quiver_Leather.txt`, which the
engine applies on every path that respects any limit at all. `RadArchery.Quivers` remains the
registry of **which** worn items are quivers; it no longer carries a count.

## Stowing: three doors, one decision

`RadArchery.stowArrow` in `lua/shared/RadArcheryQuiverStow.lua` owns where an arrow coming back out
of a bow goes — worn quiver first, main inventory as fallback. Before 2026-08-21 every path went to
the main inventory unconditionally, so un-nocking with a quiver on emptied it over time.

**There are exactly three doors and they must agree**: `RadArcheryUnnockAction:animEvent` (the
radial slice, the `x` key, the inventory context menu), `ISRackFirearm:removeBullet` (the rack
backstop under the doors that are *not* re-routed — `arrow-nocking.md`), and
`RadArcheryUnequip.lua` (taking a nocked bow out of the hand). The first two already carried the
same hand-copied `instanceItem` / `AddItem` / `sendAddItemToContainer` block, and this mod's failure
history is copies that drifted apart quietly. The unequip door is the one that plays no clip: the
bow is already out of the hand, so a timed action would fail its own `isValid` on the first frame.

**`lua/shared` is load-bearing.** All callers place the item inside `if not isClient()` — the SP
host and the MP server, the two hosts whose copy of the container is authoritative. A dedicated
server loads `lua/client` with `onlyChecksum = true` (`GameServer.java:1453`), so a `lua/client`
home would make this a no-op on every server with nothing in `console.txt`.

**Callers must not add the item themselves.** `stowArrow` owns the add *and* the multiplayer sync
for whichever container won — one decision. Splitting them is how an arrow ends up in the server's
quiver and the client's main inventory.

### Two tests, two different questions

- **`isItemAllowed`** — "is this the kind of thing that goes in here?" Runs the container's
  `AcceptItemFunction` (`ItemContainer.java:300-309`). It does **not** look at weight or count —
  there is no capacity branch anywhere in it — so on its own it would let un-nocking pile arrows in
  forever.
- **`hasRoomFor`** — "does it fit?" The engine's arithmetic against the script `Capacity =` budget.
  Since the count cap came out this is the quiver's **only** limit, so skipping it leaves the path
  unlimited.

### The three-argument `hasRoomFor` is chosen for its arity

`hasRoomFor` is overloaded on `(IsoGameCharacter, InventoryItem)` at `:210` and
`(IsoGameCharacter, float)` at `:233` — **same arity** — and Kahlua has picked the wrong same-arity
overload in this mod twice (`CLAUDE.md`). The `(chr, float, float)` form at `:237` is the only
three-argument one, so no resolution is required, and it is what the float overload itself delegates
to (`:233-235`). Do not "tidy" it into two arguments.

Passing the **weight** rather than the **item** also avoids the `InventoryItem` overload's branch at
`:216-224`, which decides a worn container's room from the *wearer's* total carry weight when the
item is not already in their inventory — and a freshly `instanceItem`'d arrow never is. That branch
would stop an over-encumbered archer from ever stowing to the quiver, which is routine rather than
an edge case. Both weight arguments are the same on purpose: the third is `weightAddedToFloor`,
which only reaches a branch requiring a world item on a square (`:249-258`), and a worn quiver has
none.

A nock followed by an un-nock **always fits by construction** — nocking took the arrow out of the
quiver first. The fallback is for a quiver overfilled by some other route (an MP drag bypasses every
check) and for the far more common case of no quiver worn at all.

### The add is confirmed by counting, never by `AddItem`'s return value

`ItemContainer.AddItem` is overloaded on `InventoryItem` and `String` at the same arity, and Kahlua
has once picked the string form in this mod, adding nothing while returning non-nil (`CLAUDE.md`).
Trusting the return would make the fallback unreachable and lose the arrow in a container that never
received it — the same discipline `lodgeArrow` uses (`arrow-recovery.md`).

Falling back after a quiver add that did not land is safe: `AddItem` opens with
`if (item.container != null) { item.container.Remove(item); }` (`:487-489`), so handing the same
arrow object to the main inventory removes it from the quiver first. No path leaves one arrow in two
containers.

### `sendAddItemToContainer` reaches a nested worn container

It is a no-op unless `GameServer.server` (`LuaManager.java:10265-10268`), so single player pays
nothing. On the server it routes through `GameServer.sendAddItemToContainer` (`:2526-2528`), whose
first branch is `container.getCharacter() instanceof IsoPlayer` — and a worn quiver's inner
container answers that, because `getCharacter()` walks `containingItem` to `getContainer()` to
`getCharacter()` (`ItemContainer.java:3298-3303`) and a worn item **is** in the wearer's inventory
(`setWornItem`'s drop branch calls `getInventory().Remove` on it,
`IsoGameCharacter.java:3791-3801`). The packet addresses the nested container as
`ContainerID.InventoryContainer`, keyed on the quiver item's id and resolved client-side with
`getItemWithIDRecursiv` (`ContainerID.java:150-157, :373-377`).

## `RadArchery.wornQuiver` has one definition

The slot (`base:satchel`, declared `BodyLocation = base:satchel` in `quivers/Quiver_Leather.txt`) is a fact
about the **item**, so a second copy is a second place to forget when a quiver ships on another
slot. `RadArcheryQuiverDisplay.lua` carried its own identical copy until 2026-08-22; the symptom of a
stale one is a quiver that is worn, visible, and simply never shows its arrows. Matching against
`RadArchery.Quivers` rather than a hardcoded id means a second quiver type is picked up for free.

## The worn arrow bundle

The quiver item itself is never touched. A separate display prop is worn in
`radarchery:quiverarrows` and swapped as the count crosses a bucket boundary
(`RadArchery.quiverProp`), so the container — which the player may have open — is never replaced and
its contents never move. Same engine-managed-prop pattern as the off-hand nocked arrow
(`nocked-arrow-display.md`).

**Local player only, and that is not a limitation to work around.** `OnPlayerUpdate` is triggered
inside the else-branch of `if (this.updateRemotePlayer())` in `IsoPlayer.update`; a remote player
returns early at `:2240` and never reaches the trigger (`IsoPlayer.java:2238-2287`), so the event
does not fire for other players' characters at all. Remote characters get the prop from the network
instead: `setWornItem` sends `SyncClothing` (`IsoGameCharacter.java:3823-3824`) and the server relays
it (`SyncClothingPacket.java:231`). Dropping the `isLocalPlayer` guard would just be a less obvious
no-op.

Use the **arity-0 instance method**, never the static `IsoPlayer.isLocalPlayer(x)` — that one is
overloaded at the same arity on `(IsoGameCharacter)` and `(Object)`, and Kahlua's dispatch across it
has cost this mod two releases. `getPlayer()` would be wrong for a different reason: it only ever
returns player 0.

**Compare before writing.** `setWornItem` calls `resetModelNextFrame`
(`IsoGameCharacter.java:3814`) and sends a packet, so an unconditional per-tick write would rebuild
the character model and hit the network every frame.

### `forceDropTooHeavy` must be false

The arity-2 `setWornItem` delegates to the arity-3 form with `forceDropTooHeavy = true`
(`IsoGameCharacter.java:3770-3771`), which at `:3791` fires

```
forceDropTooHeavy && itemCur != null && this instanceof IsoPlayer
    && !this.getInventory().hasRoomFor(this, itemCur)
```

and on a true reading **removes the outgoing prop from the slot and `AddWorldInventoryItems` it onto
the square**. The props are `Weight = 0.0`, which sounds safe, but `hasRoomFor` ends in
`floatingPointCorrection(capacityWeight) + weightVal <= effectiveCapacity`
(`ItemContainer.java:267`) — for an overweight player `capacityWeight` already exceeds
`effectiveCapacity`, so adding zero still fails. Being overweight is routine, so an unguarded call
would litter the ground with a stray icon-less "Quiver Arrows" item on every bucket crossing and
every clear. `forceDropTooHeavy` exists to rehome items the *player* owns; these props are never in
the player's inventory, so there is nothing legitimate for it to rehome.

### Counting by tag, not by container size

`container:getItems():size()` looks equivalent — the accept function already restricts the container
to arrows — but it is not: `ItemContainer.AddItem` (`:466`) and `AddItemBlind` (`:515`) do **not**
consult `isItemAllowed`, which is where the accept function actually runs (called from `hasRoomFor`,
`:210-213`). A debug spawner, admin tool or scripted transfer can place a non-arrow into a quiver
regardless, and counting by tag means such an item cannot inflate the displayed count.

`instanceItem()` returning nil leaves the slot as it is rather than clearing it: a stale bundle is a
cosmetic error, and clearing on a failed create would make a script typo look like a working empty
quiver.

## The arrow-count buckets

`RadArchery.QuiverArrowTiers` is descending by `min`, first match wins: 1 / 2 / 3 / 4 / 5-6 / 7-9 /
10+. **The top tier is deliberately open-ended**, so a later quiver with a larger capacity needs no
new mesh and no change here.

**The prop suffix is the arrow count its mesh draws**, so every closed bucket reads
`min = N, prop = ..._0N`. That identity is what makes the ladder checkable by eye, and it did
**not** hold before 2026-08-22: five meshes covered the whole range and `_05` was the 10+ bundle.
Only the two open-topped tiers, 7-9 and 10+, name a count they can exceed.

These are display buckets, not balance numbers — but a wrong boundary renders a perfectly plausible
bundle and cannot be told from a right one by playing, so verify them by eye against the meshes.
`RadArchery.quiverProp` is pure (a number in, a string or nil out) for exactly that reason.

`RadArchery.Quivers`' rows stay **tables** rather than `true`, so a future per-quiver property has
somewhere to go without touching every membership test.

## Registering the body location

`registries.lua` makes the location id resolvable; `RadArcheryQuiverLocation.lua` puts it in the
`Human` body-location group, which is what `WornItems` actually iterates. **These are two separate
steps** — without the second the location resolves fine and nothing can ever be worn there, a silent
no-op of exactly the kind this mod audits against.

`lua/shared`, not `lua/client`: a dedicated server builds body-location groups too.

Vanilla's `BodyLocations.lua` opens with "Locations must be declared in render-order", so appending
puts ours last and the bundle renders on top of the quiver — correct for arrows sitting in it. No
exclusivity or hide-model rules are declared: the location is ours alone and no vanilla clothing can
occupy it.
