# RadArchery bow & arrow stats - Discord copy/paste

Each block below is one Discord message, already under the 2000-character limit.
Copy everything between the separators (not the "MESSAGE n" line itself).

Every figure is read from the shipped scripts and the registry - `42/media/scripts/bows/`,
`42/media/scripts/ammo/` and `RadArchery.BowArrows` / `BowNockMs` / `BowStrain` /
`BowArcheryScaling` in `42/media/lua/shared/RadArcheryRegistry.lua`. Re-derive them here after
any balance pass; nothing regenerates this file.

Two stats are left out on purpose. `MinAngle` does not move monotonically with bow quality
(0.90 / 0.88 / 0.86 / 0.93 / 0.95), so printing it would read as a ranking it is not. And crit
chance passes 100 at Archery 10 on the Fine and both Compound bows, so the post gives per-level
growth instead of a level-10 endpoint.

MESSAGE 1  (1037 chars)

# :bow_and_arrow: RadArchery - Bow Stats

Colour variants of a tier are **mechanically identical**, so only the 5 real bows are listed.

## Damage & accuracy
```
BOW              DAMAGE      RANGE  HIT%  CRIT%  CRIT MULT  KNOCKDOWN
Crude Carved     0.6 - 1.0    15     26    18      3.0x         2
Carved           0.8 - 1.3    18     34    24      3.0x         2
Fine Carved      1.0 - 1.4    19     40    28      3.0x         2
Compound         1.25 - 1.9   23     50    38      4.0x         3
Heavy Compound   1.45 - 2.2   26     55    42      4.0x         3
```
Those are the **Archery 0** figures. Bows scale off the **Archery** skill, not Aiming:
- **+4 hit%/level** (Crude, Carved) or **+5/level** (Fine, both Compounds) - caps at 95
- **+6 crit%/level** (Crude, Carved) or **+8/level** (Fine, both Compounds)
- **+0.5 range/level** - and unlike vanilla this also extends *target acquisition*, so a Heavy Compound reaches **31 tiles** at Archery 10.

Every bow is one arrow at a time, one zombie per arrow, and **bows never jam**.

======================================================================

MESSAGE 2  (1167 chars)

## Handling, noise & wear
```
BOW              WT   AIM   NOCK@Arch0  NOCK@Arch10  NOISE  ~SHOTS->PAIN  DURABILITY
Crude Carved     1.4   42     1.37s        0.62s       8         ~17       ~45 shots
Carved           1.6   36     1.42s        0.65s       8         ~15       ~150 shots
Fine Carved      1.8   32     1.44s        0.65s       8         ~14       ~400 shots
Compound         2.1   30     1.49s        0.68s       9         ~13       ~360 shots
Heavy Compound   2.5   32     1.55s        0.71s      10         ~11       ~378 shots
```
- **AIM** = time to steady the shot (lower is better).
- **NOCK** = draw time. Archery is the big lever: **level 10 is 2.2x faster**. A worn **Leather Quiver** is another **~13% faster**; panic costs 5% per moodle level.
- **SHOTS->PAIN** = roughly how many shots before the Pain moodle from arm strain, at Archery 0 / Strength 5. Archery (-5%/level) and Strength both reduce it. Heavier draw = more tiring.
- **DURABILITY** = rough average shots before the bow breaks (condition x break chance).

**Where they come from:** Crude / Carved / Fine are **craft-only** (Carving 1 / 4 / 9). Both Compounds are **loot-only**.

======================================================================

MESSAGE 3  (1269 chars)

# :dart: RadArchery - Arrow Stats

```
ARROW                  DAMAGE BONUS   HIT%  RECOVERY  SOURCE
Carved Arrow           -              -      25%     Carving 0 - plank/branch/scrap wood
Fine Carved Arrow      -              +3     40%     Carving 1 - fletch a Carved Arrow
Tipped Carved Arrow    +0.15 / +0.25  +3     55%     Carving 1 - scrap metal head
Stone-Tipped Arrow     +0.20 / +0.30  +3     50%     Carving 1 - knapped stone head
Bone-Tipped Arrow      +0.20 / +0.30  +3     50%     Carving 1 - bone head
Carbon Hunting Arrow   +0.30 / +0.50  +5     90%     Loot only - not craftable
```
- **Damage bonus** is flat min/max damage added on top of the bow's own damage, so a Heavy Compound with hunting arrows swings **1.75 - 2.70**.
- **Hit%** is added straight to the bow's hit chance - it matters most early and on the carved bows, since a maxed Compound is already at the 95 cap.
- **Recovery** is the chance to get the arrow back off a corpse. All six are **sandbox-configurable** under the RadArchery settings page; the numbers above are the defaults.

**The tipped heads are a genuine trade, not a ladder:** stone and bone hit harder, scrap metal survives the impact more often. Hunting arrows beat all of them on both counts - but you can't make more.

======================================================================
