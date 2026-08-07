# RadArchery

A standalone Project Zomboid (Build 42) archery mod. Adds bows with recoverable
arrows and a full set of custom animations. No dependency on any other mod.

**Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3775407541
(private — work in progress)

## Contents
- **Bows:** Crude Carved Bow, Carved Bow, Fine Carved Bow (carved with the Carving skill at
  levels 1 / 4 / 9), Compound Bow (loot, mid), Heavy Compound Bow (loot, high). Both compound
  bows come in seven colours — red, blue, green, tan, white, black and yellow — which look
  different but shoot identically.
- **Arrows:** Carved Arrow (carved, Carving 1, twigs only), Tipped Carved Arrow (carved, Carving 1,
  adds scrap metal for more damage), Carbon Hunting Arrow (loot, biggest damage bonus)
- **Quivers:** Makeshift Quiver (craftable), Hunting Quiver (loot) — worn on the fannypack back slot

Bows have their own animation set covering idle, walk, run, sprint, crouch and low-crouch
movement, directional strafing aimed and unaimed, the aim hold, the release and the nock.

## Notes
- The crossbow and its bolts were removed and will return as a separate update.
- Item IDs live in `module Base` (e.g. `Base.CarvedArrow`).
- Bows train **Archery**, a skill this mod adds, rather than Aiming. Archery has ten levels on
  the same XP curve as every other skill and improves bow hit chance, critical chance and
  range as it rises. Firearms are unaffected and still train Aiming as normal.
- The carved bows and arrows are **craft-only** — they spawn in no loot table. Each carved bow
  tier is tougher than the last; the Fine Carved Bow outlasts every other bow in the mod while
  giving up some damage, range and accuracy to the compound bows.
