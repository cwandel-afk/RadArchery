# RadArchery Restrung

A standalone Project Zomboid (Build 42) archery mod. Adds bows with recoverable
arrows and a full set of custom animations. No dependency on any other mod.

**This mod is for new games.** It picks up where RadArchery
(https://steamcommunity.com/sharedfiles/filedetails/?id=3775407541) left off at its last update,
1.9.1, and will take changes an existing save cannot safely follow. If you have a save on
RadArchery, stay there - it is frozen at 1.9.1 and keeps working exactly as it does today. Never
enable the two together: they define the same items.

Arrows that survive a hit **lodge in the zombie** rather than falling on the floor, so you
recover them by looting the corpse — and a zombie that walks away from the shot is still
carrying yours. Recovery chance is per arrow type — 25% carved, 40% fine carved, 50% stone and
bone, 55% metal-tipped, 90% pinpoint carbon — and every one of them is a sandbox slider.

**Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3828438336
**Discord:** https://discord.gg/5eKgSQFfZa

Version 2.0. The Workshop listing's description is `workshop.txt` in this repo — Steam reads it
from the Workshop folder root, and `tools/sync-workshop.ps1` copies and verifies it there. Keep
it in sync with the Contents section below when items change; it went stale for a whole release
back when it existed only in the Workshop folder.

## Contents
- **Bows:** Crude Carved Bow, Carved Bow, Fine Carved Bow (carved with the Carving skill at
  levels 1 / 4 / 9), Compound Bow (loot, mid), Heavy Compound Bow (loot, high). Both compound
  bows are one item each, and every bow you find rolls one of eight colours — red, blue, green,
  tan, white, black, yellow or pink — and keeps it. The colours look different but shoot
  identically. The Manufactured Recurve Bow (loot) is a factory-made recurve, one item that
  rolls Camo, Carbon, Purple or Yellow when found; it hits as hard as the light compound but
  tires the arms faster.
- **Arrows:** five crafted, one looted. Arrow crafting is an upgrade chain:
  - **Carved Arrow** — the shaft, and the only recipe with no skill requirement. Carve it from
    a plank (4 arrows), a large branch (4), a tree branch (3) or scrap wood (1).
  - **Fine Carved Arrow** — a carved arrow fletched with a chicken or turkey feather, a
    credit card, any ID card, or an empty soda or water bottle — twelve materials. Flies
    straighter and comes back far more often. Carving 1.
  - **Stone-Tipped** / **Bone-Tipped** / **Metal-Tipped** — a fine carved arrow with a sharp
    flint flake, a sharp bone fragment, or scrap metal or an empty can, lashed on with twine,
    dental floss, sinew thread or thread. Stone and bone hit hardest; the metal head survives
    the shot most often. Carving 1.
  - **Pinpoint Carbon Arrow** — loot only, and among the strongest arrows in the mod. It also
    turns up bundled: a **Pack of Pinpoint Carbon Arrows** holds 12, and a **Crate of Pinpoint
    Carbon Arrows** holds 5 packs. Both unpack in the crafting menu.

  Cordage is priced by how much it actually holds, so no one of them is the obvious answer:
  twine and dental floss haft five arrowheads per roll, sinew thread ten, and a spool of thread
  ten. See `.claude/rules/arrow-crafting.md` for the `N:` ratio grammar that does it — it can
  only ever price an entry *down*, which is a silent trap.

  Arrows carry the item tag `radarchery:arrow`. Nothing in this mod reads it; it exists so a
  quiver or storage mod can match on a tag rather than hardcode six item IDs. See
  `.claude/rules/item-tags.md` — the tag they used to carry was `base:ammo`, copied off
  vanilla's loose bullets, which made every arrow an input to the Gather Gunpowder recipe.
- **Archery skill books:** all five volumes — *Archery I* through *V*, covering levels 1–2, 3–4,
  5–6, 7–8 and 9–10 the same way vanilla's skill books do. They are found in the places an
  archer would look: camping, hunting and sporting-goods stock, and libraries and bookstores.

Bows have their own animation set covering idle, walk, run, sprint, crouch and low-crouch
movement, eight-way strafing aimed and unaimed, raising and lowering the bow, the aim hold, the
release, the nock, and limping on an injured leg — 30 clips. The four diagonal strafe clips
carry `_DiagL`/`_DiagR` suffixes that are the **opposite** of vanilla's; see the warning in
`42/media/AnimSets/player/strafe/strafeRifle_bow.xml`, which shipped visibly mirrored once.

Every bow can be slung across your back from the hotbar, the same as a rifle or a shotgun, and
it stays visible there whether or not you are wearing a backpack.

**Choosing an arrow.** Every arrow you are carrying is offered by name in the reload radial, on
tap-`R` and in the bow's right-click menu, and the bow remembers the choice. Un-nocking returns
the arrow that was actually on the string.

**The Leather Quiver.** Sewn at Tailoring 2 from tanned leather, heavy thread and leather
strips, or looted from the same lists the compound bows use — in brown, gray or green, the last
two loot-only and otherwise identical. It wears in the `base:satchel`
slot, carries arrows and nothing else — enforced by `AcceptItemFunction.RadArchery_Quiver` on
the `radarchery:arrow` tag — and holds about 20 at a 70% weight reduction. That 20 is the
item script's `Capacity = 1` weight budget, not a count rule: a count rule shipped first and
was removed, because `ISInventoryTransferAction:isValid` returns early for any MP client, so
the cap bound un-nocking but never bound a drag. The full account is in
`42/media/lua/server/RadArcheryQuiver.lua`.

An un-nocked arrow goes to the worn quiver first and the main inventory only as a fallback,
through the single `RadArchery.stowArrow` entry point. The quiver renders on the character
with one of seven arrow-bundle props chosen by the count it holds — 1, 2, 3, 4, 5–6, 7–9 and
10 or more.

## Notes
- **Multiplayer is supported.** Nocking, un-nocking, arrow choice, Archery XP, arrow recovery,
  muscle strain, the fire sound and the bow animations *other players see* all work on a
  dedicated server as of 1.3.
- Translations: English, French, Italian, Brazilian Portuguese and Simplified Chinese. **`ItemName`
  keys are the item's full type** — `Base.CarvedArrow`, exactly as in the game's own file. Any
  other shape is never read and falls back to the script's English `DisplayName`, which is why
  item names went untranslated from the first release through 1.3 with nothing looking wrong in
  English.
- Plays alongside Lethal Stealth, Fancy Handwork, Brutal Hands and
  `[b42]Female Idle Stance Fix` without losing the bow poses. As of 1.3 every bow node sits at
  `m_ConditionPriority` 500, a band above every other mod's, so selection never reaches the
  condition-count tiebreak that used to lose poses. Lethal Stealth keeps the prone postures via
  explicit `ltsproneposition` gates, and the hand masks are left alone for Fancy Handwork and
  Brutal Hands. The fourteen `femaleIdle_*_bow.xml` compat twins were deleted in the same pass.
  See `.claude/rules/animation-nodes.md` and `animation-masking.md` for how that is held.
- **With Lethal Stealth installed, the bow gets its own prone and crawling poses** as of 1.6.
  You cannot aim or fire while prone or crawling — the bow is lowered instead, which is what
  makes the pose tractable at all. Without Lethal Stealth none of this code does anything. See
  `.claude/rules/lethal-stealth.md`.
- **Bows can be repaired.** Carved bows take wood glue, duct tape or cordage — twine, dental
  floss, sinew thread or plain thread — at Carving or Woodwork 1 and Maintenance 1. Compound
  bows are cannibalised: another compound bow of the same tier repairs one best, a bow of the
  other tier less well, at Archery 3 and Maintenance 1. Cordage is priced in *uses*, so a roll
  of twine is not destroyed to spend one. See `.claude/rules/bow-repair.md`.
- **A loot-only crossbow** (`Base.RadCrossbow`) fires 11 bolts with 10 Broken twins. R once
  cocks it (standing still, and it tires the left arm), R again loads a bolt, R on a loaded one
  takes the bolt back out. It is not a bow: vanilla rifle animations and MSR7T stats, Aiming
  rather than Archery. See `.claude/rules/crossbow.md`.
- Item IDs live in `module Base` (e.g. `Base.CarvedArrow`).
- Bows train **Archery**, a skill this mod adds, rather than Aiming. Archery has ten levels on
  the same XP curve as every other skill and improves bow hit chance, critical chance and
  range as it rises. Firearms are unaffected and still train Aiming as normal.
- **Nocking speed scales with Archery**, not with the Reloading skill. A heavy compound bow at
  Archery 0 takes about 1.55 seconds to draw; a crude bow at Archery 10 takes about 0.62. Skill
  is the big lever and the bow's draw weight the trim. See `.claude/rules/reload-speed.md`.
- **Bows tire your arms.** Each shot adds arm muscle strain, keyed to the bow's draw weight and
  eased by Archery rather than by Aiming — roughly 17 / 15 / 14 / 13 / 11 shots to the Pain
  moodle for crude carved / carved / fine carved / compound / heavy compound at Archery 0 and
  Strength 5, doubling at Archery 10 and again at Strength 10. The `RadArchery.BowStrainFactor`
  sandbox slider (0–1000%, default 100) scales it, and it multiplies with vanilla's own
  `MuscleStrainFactor`. Strain does not feed back into accuracy or damage. See
  `.claude/rules/muscle-strain.md`.
- **Bows throw no muzzle flash.** The engine lights a gunshot for anything flagged
  `IsAimedFirearm`; RadArchery puts that light out on the one frame it can be. See
  `.claude/rules/muzzle-flash.md`.
- The carved bows and arrows are **craft-only** — they spawn in no loot table. Each carved bow
  tier is tougher than the last; the Fine Carved Bow outlasts every other bow in the mod while
  giving up some damage, range and accuracy to the compound bows.
- **Where the loot is.** Compound bows and Pinpoint Carbon Arrows turn up in hunting
  cabins and ranger stations first, then gun stores, pawn shops, sporting-goods and camping
  stock, and survivalist and criminal stashes. There is a small chance of finding one in a
  garage, and a smaller one in ordinary household shelving. Hunter, ranger, ghillie, camper,
  backpacker, survivalist, redneck and farmer zombies can also be carrying archery gear, so
  some of it is found out in the world rather than in a container. Each compound bow's colour
  is rolled when it spawns, so all eight are equally likely; the heavy tier is half as common
  as the normal one. The Manufactured Recurve turns up in the same places, less often than the
  Compound Bow and more often than the Heavy Compound Bow.

## Upgrading a server from 1.2 or earlier

Still relevant in 1.4 for any server that has not been cleaned out since — Steam never deletes,
so the stale files sit there until someone removes them by hand.

Fourteen `femaleIdle_*_bow.xml` animation nodes were **deleted** in 1.3. Steam does not remove
deleted files when it updates a subscription, so a server that already had RadArchery keeps its
stale copies — and keeps throwing the fourteen startup parse errors they caused on Linux
(`x_extends` cannot be resolved from inside a mod on a case-sensitive filesystem; see
`.claude/rules/animation-nodes.md`).

The errors are **harmless**: nothing references those nodes any more, and the bases they used to
extend now win selection on their own. To clear them, delete every file matching
`femaleIdle_*_bow.xml` under `RadArchery/42/media/AnimSets/player/` in the server's copy of the
mod, or delete the cached mod folder and let Steam re-download it.
