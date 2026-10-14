---
paths:
  - "42/media/AnimSets/**/*.xml"
---

# The masking layers are a second, separate collision surface

> **Retired audits.** `graph-audit.py` was removed on 2026-09-01 when the audit set was cut to its mod-breaking tools (`CLAUDE.md`, and the vault's `retired-audits.md`). Where this page says an audit "owns", "pins", "fails on" or "enforces" something, read it as **what to verify by hand** — the rule still holds; nothing checks it for you.

**A mod can wreck the grip without touching a single bow node.** `maskingleft`/`maskingright` are
not locomotion states: a node there owns a few bones via `m_SubStateBoneWeights` and **composites
them over** whatever the base layer plays. So every bow animation plays correctly and only the bow
and arrow are held wrong — which is exactly how this presented and why it reads as an animation
bug when it is not.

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
  one — the two grip-guards added 2026-09-04 deliberately shadow none at all, which is the whole
  point of them; see the next section. Of the pair that do, the names are `FHholdingitemleft` /
  `FHholdinggunright` (vanilla ships nothing in those states our gates could reach).
  `graph-audit.py` knew them by its `THIRD_PARTY_SHADOW` table, which is also where a future
  per-mod sibling would have been registered.
- **They gate on `RadArcheryNocked`, not on `RadArcheryRangedType == bow` alone, and that is not
  redundancy.** A bow in the primary hand is *also* true when the player has deliberately put
  something else in the off-hand — Fancy Handwork's Ctrl+hotbar does exactly that, and
  `RadArcheryNockedArrow.lua`'s `claimable` test leaves the slot alone. Posing that item is the
  other mod's business. The two guard scenarios in the audit assert the shadows stay out of it.
  **The two grip-guard nodes below are scoped out of the same case by a different gate**, and need
  no `kind == "foreign"` test of their own: a genuinely foreign off-hand item fails
  `inv1 == inv2` at `WeaponType.java:105-109`, so `Weapon` resolves to `handgun`, not `firearm`,
  and their first condition never passes.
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
- **All five masking shadows sit in the mod's `m_ConditionPriority 500` band and deliberately
  take no `ltsproneposition` carve-out**, unlike the twenty-four standing full-body bow nodes.
  The same compositing argument that lets the two masked fire nodes win unconditionally applies here: a
  masking node owns only a few bones via `m_SubStateBoneWeights` and composites over whatever the
  base layer is playing, so winning outright — even while prone — never overrides posture, only
  the grip. See `animation-nodes.md` for how the 500 band and its carve-outs work generally.

## A second polarity: mods that trigger on the RESTING grip

**A masking defence gated on one polarity is blind to a mod that uses the other.** Everything above
this line defends the state where `primary ~= secondary` — our display arrow in the off-hand, or
the off-hand emptied by prone. That is the state Fancy Handwork keys on, so gating the shadows on
`RadArcheryNocked == "true"` countered it exactly. **It also made them structurally unable to reach
a mod that keys on the opposite identity**, and on 2026-09-04 one did.

**Tactical hold Complete** (workshop `3693258802`, id `TacHold`) posed the archer in its own rifle
grip the instant *any* bow was equipped, before an arrow was ever nocked. Its gate is
`if primary and primary == secondary then` (`TacHold.lua:119-122`) — an **identity** test, not a
value comparison — and `primary == secondary` is precisely vanilla's own two-hand resting grip:
`ISEquipWeaponAction.lua:224-229` sets *both* `setPrimaryHandItem(item)` and
`setSecondaryHandItem(item)` to the same object for any `TwoHandWeapon`, which every bow is. Its
node `maskingright/THholdinggun.xml` carries no `m_ConditionPriority` (int default `0`,
`AnimNode.java:32`) and a single condition, so it won by default: both existing shadows fail their
own `RadArcheryNocked == "true"` gate in that state and are never added to the candidate list
(`AnimState.java:52`), leaving nothing above `0` contesting it.

The tell that this is a polarity gap rather than a bug in the existing pair: **the symptom
disappears the moment an arrow is nocked**, purely from TacHold's own control flow — nocking breaks
`primary == secondary`, so `tacHold()` falls through to `clearTacMask(player)`. Nothing in this mod
had to be wrong for the grip to break.

**The fix is two blanket nodes, `maskingleft/gripguard_bow.xml` and
`maskingright/gripguard_bow.xml`**, and the design choice that matters is what they *do not* name:

- **They name no third party at all.** A per-mod sibling shadowing TacHold's own mask string would
  fix exactly one mod and reopen the identical hole the next time something poses hands on the
  resting identity. These gate only on this mod's own already-synced variables —
  `Weapon == "firearm"`, `RadArcheryRangedType == "bow"`, `RadArcheryNocked == "false"` — which
  requires nothing about who else is installed. `Weapon` is vanilla's own two-hand identity check
  computed for us (`WeaponType.java:107-109`, `inv1 == inv2 && inv1.isTwoHandWeapon()`), and
  `RadArcheryRangedType` is written only for one of `RadArchery.Bows`.
- **This is a different kind of sibling from the one `offhandmask_bow.xml`'s header warns about.**
  That warning — "add a sibling rather than widening this one" — is about Fancy Handwork changing
  *its own* string, and it still stands: **do not widen either FH shadow to cover the resting
  case.** The grip-guards are additive, not a replacement.
- **They cannot fight the existing pair**, by two independent mechanisms.
  `AnimNode.compareSelectionConditions` (`AnimNode.java:280-292`) ranks by `m_ConditionPriority`
  first, then by **condition count**: at the same band of 500, the FH shadows' 4 conditions sort
  above the grip-guards' 3, so `AnimState.getAnimNodes` (`AnimState.java:46-56`) tests an FH
  shadow first whenever its gate passes and **breaks** before the grip-guard is evaluated. The
  explicit `RadArcheryNocked == "false"` condition then makes the same thing true by construction.
  Both agree; the explicit gate is kept so a future reader need not re-derive the tie-break.
- **Blast radius is one state.** `RadArcheryRangedType == "bow"` needs one of `RadArchery.Bows` in
  the primary hand, and `Weapon == "firearm"` additionally fails while prone (the
  `RadArchery.ProneWeaponValue` sentinel has overwritten `Weapon`, so `pronehandmask_bow.xml` is
  untouched) and with a foreign off-hand item (`WeaponType.java:105-109` returns `HANDGUN`). They
  can only ever be active for *a RadArchery bow, resting two-handed, standing, un-nocked*.
- **`maskingleft` is not needed for TacHold specifically** — it writes only `RightHandMask`,
  confirmed across the whole file — and ships anyway as the safeguard the bug report asked for
  against mods nobody has seen yet.

**The general lesson, for the next masking bug from a mod nobody has heard of:** before writing a
shadow, ask which *identity* the other mod tests, not just which bones it claims. There are two
states worth defending and they are mutually exclusive; a node gated on one of them is not a
partial defence of the other, it is no defence at all.

## The prone variant, and why "no carve-out" was not enough

**Taking no `ltsproneposition` gate did not keep the shadows in the contest while prone.** The
prone feature knocked `maskingright/primaryhandmask_bow.xml` out through *both* of its other
gates at once, and the result shipped: reported 2026-08-25 as the bow "sitting a little off" while
lying down.

| gate | why it fails while prone |
|---|---|
| `Weapon == firearm` | `RadArcheryNockedArrow.lua` has overwritten `Weapon` with `RadArchery.ProneWeaponValue` |
| `RadArcheryNocked == true` | LS empties the off-hand and `RadArchery.offHandPlan` deliberately does not take it back while prone, so no display arrow holds the slot |

Fancy Handwork, meanwhile, still engages: `primary ~= secondary` (bow vs **nil**) misses its
two-hand early return at `aFancyHandwork.lua:227`, and `:271` writes
`RightHandMask = "holdinggunright"` for any ranged `HandWeapon`. With our shadow out of the
running its own `FHholdinggunright` wins and claims `Bip01_Prop1` at weight 1.0 from
`Bob_FH_Hgun` — **a pistol clip** — for as long as the archer is down.

`maskingright/pronehandmask_bow.xml` is the fix. **It claimed `Bip01_Prop1` at first and no longer
does**, and the history matters because the reasoning inverted rather than relaxed.

Claiming was right while the base layer was LS's `Bob_PronePosition`, a *weaponless* clip: handing
`Bip01_Prop1` back would only have traded a pistol grip for an empty-hand one, so the node bound
the bone at 1.00 from `Bob_RadIdle_Bow` at `m_SpeedScale 0.00` — the same technique LS itself uses
in `maskingright/LTS_proneHoldingBinocularsRight.xml`.

Since 2026-08-25 the base layer is `idle/prone_bow.xml` playing this mod's own
`Bob_RadIdleProne_Bow`, which poses `Bip01_Prop1` as part of a pose the archer was authored in. So
there is once again something correct to defer to, and the node reverts to what its two siblings
do: a single `Bip01 @ 0.00` binding, contributing nothing. **All five masking shadows now release
both prop bones**, and `graph-audit.py` enforced that uniformly until it was retired.

**Deleting the file is still not equivalent to that.** Its job is to *lose in our name*: with the
shadow gone, `FHholdinggunright` wins the `maskingright` contest uncontested and composites its
pistol grip over the new prone pose. A node that contributes nothing is still doing work.

**Its only gate is the sentinel, and that is sufficient rather than lax.** There is no
`RadArcheryNocked` gate — that is false while prone, which is the state the node exists for — and
no `ltsproneposition` gate either. `RadArcheryNockedArrow.lua` writes the sentinel only when
`isBow(primary) and claimable and RadArchery.isProne(player)`, so the `claimable` term supplies
exactly the guard `RadArcheryNocked` supplies to the standing shadow: with a foreign off-hand item
the sentinel is never written, our node cannot match, and the other mod keeps its own grip. No
third party could compute that value by accident either.

That makes the sentinel string load-bearing in a **third** place — the pose here, the LS node
carve-out, and the grip. `graph-audit.py` reads `RadArchery.ProneWeaponValue` out of
`lua/shared/RadArcheryProne.lua` and fails if the XML literal has drifted from it.

**Without Fancy Handwork the node is unreachable and costs nothing**: nothing in vanilla writes
`"holdinggunright"`, so `maskingright` is never entered for a bow — and with nobody claiming
`Bip01_Prop1` there is no pistol grip to correct either.

See `animation-nodes.md` for how selection ranking works, and `nocked-arrow-display.md` for why
the off-hand is occupied at all.
