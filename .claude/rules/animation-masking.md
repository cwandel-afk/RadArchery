---
paths:
  - "42/media/AnimSets/**/*.xml"
  - "tools/graph-audit.py"
---

# The masking layers are a second, separate collision surface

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
- **Both masking shadows sit in the mod's `m_ConditionPriority 500` band and deliberately take no
  `ltsproneposition` carve-out**, unlike the fourteen full-body bow nodes. The same compositing
  argument that lets the two masked fire nodes win unconditionally applies here: a masking node
  owns only a few bones via `m_SubStateBoneWeights` and composites over whatever the base layer is
  playing, so winning outright — even while prone — never overrides posture, only the grip. See
  `animation-nodes.md` for how the 500 band and its carve-outs work generally.

See `animation-nodes.md` for how selection ranking works, and `nocked-arrow-display.md` for why
the off-hand is occupied at all.
