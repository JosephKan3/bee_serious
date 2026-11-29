# Recommended pen setup: how far the robot can climb on its own

Generated 2026-11-29 from `legacy/bee_mutations.dat` (538 mutations with their
special conditions), `legacy/bee_species.dat` (climate per species) and
`legacy/bee_templates.dat` (tolerances), by `tools/pen_conditions.py`. Rerun it
after changing the data or the pen's species list (`PEN` in the script):

    python -X utf8 -I tools/pen_conditions.py --apiaries 4

**Model.** A mutation counts only if every special condition is met by the pen
setup. Moon, day and night conditions recur on their own, so they count as met.
Calendar windows (Dec 21-27 and so on) and other dimensions count as not met.
The princess parent and the result must be able to *work* in the pen's climate:
a queen that can't work never breeds, and a result that can't work can't be
banked. Numbers are species reachable from what's in the pen today (13 species,
including the spawned Rocky donor).

## TL;DR, in order of payoff

| #   | Change                                                  | Reach (species) |
| --- | ------------------------------------------------------- | --------------- |
| 0   | Today: Cold Forest pen (Normal/Normal climate)          | 32              |
| 1   | Pen in a **Plains** biome (still Normal/Normal)         | 37              |
| 2   | + foundation blocks under spare apiaries (see below)    | 40              |
| 3   | + the **base (hive) species**, one-time, greedy order   | 51 → 84         |
| 4   | + every foundation block                                | 106             |
| 5   | + per-apiary climate control (Alveary / Industrial)     | 109 (lower bound) |

The pen's species are the bottleneck, not its conditions: 115 of the species
still out of reach are blocked only because a parent is unreachable.

## 1. Biome / climate

- **Stay Normal temperature + Normal humidity.** Most species (249 of 423 by
  temperature, 279 by humidity) are Normal, the traitmax line has no climate
  tolerance (tolerance is uncoverable), and every other single biome drops the
  pen to 13 species: nothing in it can work there.
- **Plains beats Forest by 5:** Agrarian, Farmed, Farmerly, Fermented and Rural
  ("Occurs within a plains biome"). Forest, River, Ocean and Magical Forest all
  give 32.
- **The Icy / Arid / Hellish / Nether branches need climate control, not a
  biome move.** They're the largest condition-locked groups: Icy 16 species,
  Arid 13, nether biome 9, Hellish 5. A single biome can't serve them and the
  Normal bank at once. Per-apiary climate (Alveary heater / fan /
  hygroregulator, or a GT Industrial Apiary with climate upgrades) is the way
  in. Whether the OC beekeeper upgrade can load those housings is **untested**.
  The model gains only +3 from climates because it lacks most species'
  tolerances, so read it as a lower bound.

## 2. Foundation blocks (one per apiary)

A foundation is the block directly under the apiary, so each apiary gets one.
**Keep a running GT machine under one apiary for Machinist** (the speed donor).
Foundations by species unlocked (once the base species below are in the pen):

| Foundation                                                | Unlocks                  |
| --------------------------------------------------------- | ------------------------ |
| **Bricks**                                                | Blossom, Earthen, Floral |
| Block of Iron                                             | Ferrous                  |
| Block of Aluminum                                         | Aluminum                 |
| Copper Block                                              | Cuprum                   |
| Tin Block                                                 | Stannum                  |
| Block of Silver                                           | Argentum                 |
| Lava                                                      | Firey                    |
| Water                                                     | Watery                   |
| Oak Leaves                                                | Windy                    |
| Livingwood                                                | Rooted                   |
| Entropy / Order Crystal Cluster                           | Chaotic / Ordered        |

From today's pen (no extra base species), only Aluminum, Iron, Copper and Tin
unlock anything (+1 each). With every foundation available the reach goes from
84 to 106, because foundation species feed further mutations.

**The robot can't use this yet.** A conditioned mutation stops at
`gateSpecialConditions` (it beeps and waits for the user). To run it hands-off,
each site needs a declared foundation (e.g. `sites[n].foundation = "Bricks"`),
and the scheduler has to send a mutation to the apiary whose foundation matches.
That fits the planned per-apiary parallel work.

## 3. Base (hive) species: the biggest lever

These are never the result of a mutation: hive bees, given to the pen once
(as with Rocky). In greedy order, each with cumulative reach (Plains,
foundations from step 2):

| Add          | Reach | Add          | Reach |
| ------------ | ----- | ------------ | ----- |
| **Unusual**  | 51    | Embittered   | 77    |
| **Valiant**  | 63    | Ender        | 78    |
| **Monastic** | 66    | Marshy       | 79    |
| **Attuned**  | 68    | Modest       | 80    |
| Infernal     | 73    | Oblivion     | 81    |
| Tropical     | 75    | Sorcerous    | 82    |
| Botanic      | 76    | Steadfast    | 83    |
|              |       | Wintry       | 84    |

The first four (Unusual, Valiant, Monastic, Attuned) give most of the gain.
Each one is a donor too: Valiant and Steadfast carry nocturnal + cave dwelling,
Wintry and Embittered carry climate tolerances.

## 4. Flowers

Every species needs its flower type within the apiary's territory, or the queen
won't work. The template data covers only a few species' flowers (most inherit
a branch default the data doesn't have), so this is the set to keep around the
apiaries. Check a species' "Flowers" line in NEI's bee info when one stalls.

| Flower type        | Block(s) to place                          | Pen / likely users (unverified) |
| ------------------ | ------------------------------------------ | ----------------- |
| Flowers (vanilla)  | dandelion, poppy and other small flowers   | present           |
| Rocks              | stone, cobblestone                         | **placed** (Rocky)|
| Jungle             | vines, ferns                               | Tropical line |
| Snow               | flowers + snow layer                       | Wintry line |
| Cacti              | cactus                                     | Modest line |
| Nether             | nether wart                                | Infernal / Embittered |
| End                | dragon egg / end stone                     | Ender line |
| Mushrooms          | red / brown mushroom                       | some Forestry |
| Gourd              | melon / pumpkin stem                       | Farmerly line |
| Wheat              | wheat crop                                 | Rural / Farmed |
| Sugar (ExtraBees)  | sugar cane                                 | Sugary / Sweetened |
| Water (ExtraBees)  | lily pad                                   | Watery |
| Books (MagicBees)  | bookshelf                                  | Arcane / Monastic line |

The territory is about 9x6x9 around the apiary by default, so one ring of
mixed flower blocks around both apiaries covers it. Keep the blocks at floor
level (y = 78); the robot flies at y = 79.

## 5. Out of reach for a hands-off pen

- **Other dimensions** (62 conditions: End, Moon, Mars, the GalactiCraft
  planets) and the **calendar** windows (Merry, Christmas-style species) need
  a separate setup or the user.
- **GT ore / planet foundations** (T Ceti E, Barnarda E, Vega B, Quantium,
  Ledox, Oriharukon, Nether Star ...): late-game blocks. Each unlocks 1-3
  species.
- Note: `bee_mutations.dat` holds 538 mutations; GTNH has more (some GT and
  Gendustry ones are missing from the export), so the GT metal branches are
  undercounted.
