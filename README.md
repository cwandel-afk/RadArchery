# RadArchery

A standalone Project Zomboid (Build 42) archery mod. Adds bows with recoverable
arrows and a full set of custom animations. No dependency on any other mod.

Arrows that survive a hit **lodge in the zombie** rather than falling on the floor, so you
recover them by looting the corpse — and a zombie that walks away from the shot is still
carrying yours. Recovery chance is per arrow type: 15% carved, 35% tipped, 90% carbon hunting.

**Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3775407541

Version 1.0. The Workshop listing's description lives in
`Zomboid/Workshop/RadArchery/workshop.txt` (outside this repo); keep it in sync with the
Contents section below when items change.

## Contents
- **Bows:** Crude Carved Bow, Carved Bow, Fine Carved Bow (carved with the Carving skill at
  levels 1 / 4 / 9), Compound Bow (loot, mid), Heavy Compound Bow (loot, high). Both compound
  bows come in eight colours — red, blue, green, tan, white, black, yellow and pink — which
  look different but shoot identically.
- **Arrows:** Carved Arrow (carved, Carving 1, twigs only), Tipped Carved Arrow (carved, Carving 1,
  adds scrap metal for more damage), Carbon Hunting Arrow (loot, biggest damage bonus)

Bows have their own animation set covering idle, walk, run, sprint, crouch and low-crouch
movement, directional strafing aimed and unaimed, the aim hold, the release and the nock.

Every bow can be slung across your back from the hotbar, the same as a rifle or a shotgun, and
it stays visible there whether or not you are wearing a backpack.

## Notes
- A crossbow may follow as a separate update. It is not part of this release.
- Item IDs live in `module Base` (e.g. `Base.CarvedArrow`).
- Bows train **Archery**, a skill this mod adds, rather than Aiming. Archery has ten levels on
  the same XP curve as every other skill and improves bow hit chance, critical chance and
  range as it rises. Firearms are unaffected and still train Aiming as normal.
- The carved bows and arrows are **craft-only** — they spawn in no loot table. Each carved bow
  tier is tougher than the last; the Fine Carved Bow outlasts every other bow in the mod while
  giving up some damage, range and accuracy to the compound bows.
- **Where the loot is.** Compound bows and carbon hunting arrows turn up in hunting
  cabins and ranger stations first, then gun stores, pawn shops, sporting-goods and camping
  stock, and survivalist and criminal stashes. There is a small chance of finding one in a
  garage, and a smaller one in ordinary household shelving. Hunter, ranger, ghillie, camper,
  backpacker, survivalist, redneck and farmer zombies can also be carrying archery gear, so
  some of it is found out in the world rather than in a container. All eight colours of each
  compound tier are equally common everywhere; the heavy tier is half as common as the normal
  one.
