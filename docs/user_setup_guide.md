# User setup guide (DRAFT, TODO before shipping)

Notes for the player-facing setup instructions. These are stubs to flesh out as we get close to
shipping. Each section says what we know and what still needs checking in-game.

## TODO: foundation blocks that aren't full blocks

TODO: Extract the test world Kenny pen block mapping into layers for users to easily see each layer

Some foundation blocks are not full, free-standing blocks. They have to be attached to a
neighbouring block, and they **break when the transvector dislocator teleports them** unless the
setup is built for it. Users need to be warned about this before they build the foundation array.

**Known case: Thaumcraft crystal clusters** (`Thaumcraft:blockCrystal`). Air, Fire, Water, Earth,
Order and Entropy are damage values 0-5, Mixed is 6. In the Plains target set they are the
foundations for:

| Cluster                 | Mutation(s)                                                                |
| ----------------------- | -------------------------------------------------------------------------- |
| Entropy                 | Chaotic (Ethereal + Supernatural), Essentia (MagicBees: Ordered + Chaotic) |
| Order                   | Ordered (Ethereal + Arcane)                                                |
| Air, Fire, Water, Earth | the elemental shard bees (currently skipped as targets)                    |
| Mixed                   | Essentia (GT: Shadow Metal + Wither), not in the Plains set                |

**Placement rule (from in-game experience):**

- A cluster **can't sit on top of a cable**, so it can't simply sit in the foundation slot with the
  cable below it.
- Mount it **on the side** of a neighbouring block instead. The dislocator then moves it into the
  foundation slot under the apiary, still attached to a side.
- That side must be **any side except the dislocator's**. If the cluster is attached to the
  dislocator, it breaks.
- The same applies in the storage array the blocks are dislocated from: each cluster must be
  side-mounted on a block that stays put.

**Watson's pen (working, tested in-game 2026-11-30, commits fed4c0c / bc88eb6):**

- Both clusters hang on their **east** side (Thaumcraft `TileCrystal` orientation 4).
- **Home cells:** the array's east column, Order at (-184,78,-1) and Entropy at (-184,78,0). Static stone
  at x = -183 holds them.
- **Foundation slot:** a stone support at (-184,77,5). The west side couldn't be used: a GT cable sits
  at (-186,77,5).
- **Swaps:** a crystal only ever sits in its home cell or in the foundation slot, and goes home before
  anything else is swapped in (`foundation/dislocator_core.lua` `plan`).
- **Check:** after every swap Watson looks at the slot from a view cell beside it, (-185,77,6). If
  the slot is wrong or empty, he sets a stop flag, and foundation loads stay blocked until the user
  fixes the slot and runs `dislocate clear`.
- **Mounting:** `tools/world/foundations.lua` places the supports first, then mounts the crystals.

**Lesson from the re-mount:** a cluster also drops when a **neighbouring** block changes. A flower at
(-186,78,-1) knocked the Order crystal off. Keep flowers, saplings and other non-solid or changing
blocks away from every cell a crystal can sit in, home cell and foundation alike.

**Still to do:**

- [ ] Draw the layout for users (Watson's pen above is the worked example): the foundation cell, the apiary above it, the dislocator, the cable, and
      which neighbour face each cluster attaches to (in the array and under the apiary).
- [ ] Check the other non-full or tile-entity foundations in the target set, and in the full list
      in [bee_requirements.md](bee_requirements.md), for the same problem. Candidates: Oak Leaves,
      Rubber Wood, Congealed Green Slime, fluids (Water, Lava), and tile entities (Infinity Chest,
      Advanced Solar Panel II, Basic Essence Altar, Aura Node, Laboratory Floor, the coil blocks).
- [x] Watson notices a broken swap: the foundation check plus the stop flag (above).
- [ ] Turn the stop flag into a user-facing message: what broke, where the dropped item is, how to
      re-mount and `dislocate clear`.
- [ ] The sim places foundations with the Debug Card and doesn't model attachment. Add an in-game
      test for each non-full block type before shipping.
