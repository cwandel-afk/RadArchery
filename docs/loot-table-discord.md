# RadArchery loot table - Discord copy/paste

Each block below is one Discord message, already under the 2000-character limit.
Copy everything between the separators (not the "MESSAGE n" line itself).

MESSAGE 1  (1934 chars)

# :bow_and_arrow: RadArchery - Loot Table

**BOW** = chance of *any* compound bow  ·  **STD** = standard tier  ·  **HVY** = heavy tier  ·  **ARROW** = loose Carbon Hunting Arrow  ·  **PACK** = pack of 12 arrows  ·  **CRATE** = crate of 5 packs (60 arrows)

Every number is the chance that **one container of that type** (or one zombie, or one vehicle part) yields the item at least once, at your server's default loot settings. Arrows are found loose one at a time, in packs of 12, or in crates of 5 packs.

**Camping stores, sports stores, outdoor supply and hunter vehicles now stock archery gear - previously they could not, at all.** The lists RadArchery was injecting into had the right names but were drawn by the wrong rooms, so a camping store had a mathematically zero chance of a bow no matter how long you searched. That is fixed, and there is now an audit that fails the build if any storefront the mod claims to serve stops being reachable.

Two other things to know about these figures. They are real per-container probabilities, folding in each list's roll count and your server's loot multiplier - not the raw per-roll weight the older table printed as if it were odds, so most numbers read *higher* than a copy you may have saved. And loose-arrow spawn rates in containers were cut on purpose, because packs and crates now carry the bulk of the supply: total arrows found per container is up roughly 2.7x even though the loose rate behind it dropped.

There are **8 colours** of each compound tier (Red, Blue, Green, Tan, White, Black, Yellow, Pink) and they are mechanically identical. A colour is equally likely everywhere: the STD or HVY number is roughly 8x one specific colour's chance (a touch more, since each colour rolls independently) - see the CSV for exact one-colour odds.

:warning: The three carved bows and five carved arrows **never spawn as loot** - they are craft-only. See the crafting post below.

======================================================================

MESSAGE 2  (721 chars)

**Hunting & Ranger**
Hunting stores, hunting storage, ranger stations and the hunter-themed stashes that turn up in ordinary homes.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Hunter's stash (homes)          35.2%  25.1%  13.4%  14.5%  2.14%  0.19%
Hunting store back rooms        35.2%  25.1%  13.4%  14.5%  2.14%  0.19%
Ranger station garage           25.1%  17.5%   9.2%   7.5%  1.08%  0.10%
Ranger station                  19.5%  13.4%   7.0%   7.5%  1.08%  0.10%
Ranger office                    5.3%   3.5%   1.8%   1.9%  0.26%      -
Ranger station trap store           -      -      -   7.5%  1.08%  0.10%
```

======================================================================

MESSAGE 3  (916 chars)

**Shops**
Gun stores, army surplus, outdoor supply and pawn shops - display cases, counters and stockrooms.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Pawn shop floor                 19.5%  13.4%   7.0%   7.5%  1.08%      -
Pawn shop back office           19.5%  13.4%   7.0%   5.6%  0.84%  0.07%
Pawn shop office storage        19.5%  13.4%   7.0%   3.8%  0.53%  0.05%
Gun store / army surplus / hun  19.5%  13.4%   7.0%   3.8%  0.53%  0.05%
Gun store shotgun case          16.5%  11.3%   5.8%   3.8%  0.53%      -
Gun store pistol case               -      -      -   3.8%  0.53%      -
Gun store ammo counter              -      -      -  11.0%  1.55%  0.12%
Gun & hunting store stockrooms      -      -      -   7.5%  1.08%  0.10%
Gun store / army surplus acces      -      -      -   7.5%  1.08%  0.10%
```

======================================================================

MESSAGE 4  (808 chars)

**Sports & Camping**
Camping and sports store floors, household sports closets, camp worker dorms, and camping crates in sheds and storage units.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Household sports closet         10.3%   7.0%   3.5%   2.9%  0.42%  0.04%
Camping & hunting store floor   16.5%  11.3%   5.8%   9.3%  1.34%  0.12%
Camping & outdoor store cases   13.4%   9.2%   4.7%   5.6%  0.81%  0.07%
Sports store counter            10.2%   7.0%   3.5%   5.6%  0.81%      -
Camp worker dorms               13.4%   9.2%   4.7%   5.6%  0.84%  0.07%
Camping crates                  13.4%   9.2%   4.7%   5.6%  0.84%  0.07%
Sports crates                   13.4%   9.2%   4.7%   3.8%  0.53%  0.05%
```

======================================================================

MESSAGE 5  (689 chars)

**Survivor & Criminal**
Survivor safehouses and caches, hidden plank stashes, drug labs and shacks.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Survivor safehouse (late-game)  10.2%   7.0%   3.5%   3.8%  0.53%      -
Survivalist stash (homes)        7.8%   5.3%   2.7%   5.6%  0.84%  0.07%
Boarded-up plank stash           7.8%   5.3%   2.7%   3.8%  0.53%      -
Survivor safehouse (mid-game)    5.9%   4.0%   2.0%   2.1%  0.31%      -
Survivor safehouse & cache (ea   3.4%   2.3%   1.1%   1.4%  0.20%      -
Drug lab / drug shack            3.9%   2.6%   1.3%   1.9%  0.26%      -
```

======================================================================

MESSAGE 6  (648 chars)

**Garages & Sheds**
Garage and shed workbenches, tool shelving and lockers. The rarest container placement in the mod - on purpose.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Garage gun locker                7.8%   5.3%   2.7%   2.9%  0.41%      -
Garage / shed carpentry          1.6%   1.1%   0.5%   1.0%  0.14%      -
Garage mechanics bench           1.6%   1.1%   0.5%   1.0%  0.14%      -
Garage / shed metalwork          1.6%   1.1%   0.5%   1.0%  0.14%      -
Garage / shed tool storage       1.6%   1.1%   0.5%   1.0%  0.14%      -
```

======================================================================

MESSAGE 7  (540 chars)

**Anywhere**
Ordinary shelves, lockers, junk boxes and crates in any building. A long-shot find.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Ordinary shelves                 0.8%   0.5%   0.3%   0.5%  0.07%      -
Ordinary misc storage            0.4%   0.3%   0.1%   0.2%  0.04%      -
Ordinary lockers                 1.6%   1.1%   0.5%   1.0%  0.14%      -
Junk boxes & crates              0.4%   0.3%   0.1%   0.2%  0.04%      -
```

======================================================================

MESSAGE 8  (677 chars)

**Vehicles**
Hunter, park ranger, camper and survivalist vehicles. A truck bed number covers the open bed and the trailer trunk too - they share one loot table.
```
LOCATION                       BOW    STD    HVY    ARROW  PACK   CRATE
-----------------------------------------------------------------------
Hunter's truck bed              19.5%  13.4%   7.0%  11.5%  1.67%  0.14%
Hunter's glove box               1.8%   1.2%   0.6%   1.8%  0.25%      -
Park ranger truck bed           13.4%   9.2%   4.7%   7.5%  1.08%  0.10%
Camper truck bed                10.2%   7.0%   3.5%   5.6%  0.81%      -
Survivalist truck bed           10.2%   7.0%   3.5%   5.6%  0.81%      -
```

======================================================================

MESSAGE 9  (828 chars)

**Zombie drops**
Some zombies carry gear that drops with the corpse - a bow you walk up to instead of one you open a cabinet for. These roll **once per zombie** of that outfit; no packaged arrows drop from a corpse, only loose ones.
```
ZOMBIE                         BOW    STD    HVY    ARROW
---------------------------------------------------------
Hunter zombie                    2.0%   1.3%   0.7%   6.2%
Ghillie-suit zombie              1.3%   0.9%   0.5%   3.9%
Park ranger zombie               1.0%   0.7%   0.3%   3.1%
Camper zombie                    0.7%   0.5%   0.2%   1.6%
Survivalist zombie (all 15 var   0.7%   0.5%   0.2%   1.6%
Backpacker zombie                0.5%   0.4%   0.2%   1.2%
Redneck zombie                   0.4%   0.3%   0.1%   0.8%
Farmer zombie                    0.4%   0.3%   0.1%   0.8%
```

======================================================================

MESSAGE 10  (1119 chars)

**Craft-only gear** - none of this spawns in the world
```
ITEM                   SKILL       MATERIALS
-------------------------------------------------------------
Crude Carved Bow       Carving 1   Tree Branch + Twine
Carved Bow             Carving 4   Large Branch + 2 Twine
Fine Carved Bow        Carving 9   Large Branch + 2 Twine
                                   + Leather Strip
Carved Arrow           none        Plank (x4) / Large Branch (x4)
                                   / Tree Branch (x3) / Scrap Wood (x1)
Fine Carved Arrow      Carving 1   Carved Arrow + feather or
                                   plastic card
Stone-Tipped Arrow     Carving 1   Fine Carved Arrow + Sharpened
                                   Stone + twine/floss/sinew/thread
Bone-Tipped Arrow      Carving 1   Fine Carved Arrow + Sharp Bone
                                   Fragment + twine/floss/sinew/thread
Tipped Carved Arrow    Carving 1   Fine Carved Arrow + scrap metal or
                                   empty can + twine/floss/sinew/thread
```
Every recipe needs a **sharp knife**, which is kept (it just dulls).

======================================================================

MESSAGE 11  (1319 chars)

**Reading the odds**

The percentages are the chance that **one container already of that type** (or one zombie, or one vehicle part) yields the item at least once - they already account for every roll that container gets, so there's no per-roll math left to do. What they don't cover is a container picking that theme in the first place: an attic crate picks one theme from a couple of dozen, so the *hunter's stash* numbers apply on the pulls where it lands on the hunter theme.

A store is many containers, and each one rolls separately. That's why the *camping & hunting store floor* row matters more than its 16.5% suggests - a camping store puts that list on the counter, every shelf and most of the loose containers, so the odds of leaving empty-handed are small.

In practice: **hunting stores, camping stores and ranger stations are the reliable stops**, hunter trucks and gun and pawn shops are the next best, and a bow on a garage shelf is a lucky day. Arrows are worth checking ammo counters and stockrooms for too, since PACK and CRATE odds stack on top of the loose ARROW chance in the same container.

Server **Loot Rarity** scales all of it directly. Bows and arrows also come with your server's own **loot multiplier settings**, so a Rare/Insanely Rare server will feel much thinner than these numbers.

======================================================================

