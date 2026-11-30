# User setup guide (DRAFT, TODO before shipping)

Notes for the player-facing setup instructions. These are stubs to flesh out as we get close to
shipping. Each section says what we know and what still needs checking in-game.

## TODO: foundation blocks that aren't full blocks

Some foundation blocks are not full, free-standing blocks. They have to be attached to a
neighbouring block, and they **break when the transvector dislocator teleports them** unless the
setup is built for it. Users need to be warned about this before they build the foundation array.

**Known case: Thaumcraft crystal clusters** (`Thaumcraft:blockCrystal`). Air, Fire, Water, Earth,
Order and Entropy are damage values 0-5, Mixed is 6. In the Plains target set they are the
foundations for:

| Cluster | Mutation(s) |
|---|---|
| Entropy | Chaotic (Ethereal + Supernatural), Essentia (MagicBees: Ordered + Chaotic) |
| Order | Ordered (Ethereal + Arcane) |
| Air, Fire, Water, Earth | the elemental shard bees (currently skipped as targets) |
| Mixed | Essentia (GT: Shadow Metal + Wither), not in the Plains set |

**Placement rule (from in-game experience):**

- A cluster **can't sit on top of a cable**, so it can't simply sit in the foundation slot with the
  cable below it.
- Mount it **on the side** of a neighbouring block instead. The dislocator then moves it into the
  foundation slot under the apiary, still attached to a side.
- That side must be **any side except the dislocator's**. If the cluster is attached to the
  dislocator, it breaks.
- The same applies in the storage array the blocks are dislocated from: each cluster must be
  side-mounted on a block that stays put.

**Still to do:**

- [ ] Draw the layout: the foundation cell, the apiary above it, the dislocator, the cable, and
      which neighbour face each cluster attaches to (in the array and under the apiary).
- [ ] Check the other non-full or tile-entity foundations in the target set, and in the full list
      in [bee_requirements.md](bee_requirements.md), for the same problem. Candidates: Oak Leaves,
      Rubber Wood, Congealed Green Slime, fluids (Water, Lava), and tile entities (Infinity Chest,
      Advanced Solar Panel II, Basic Essence Altar, Aura Node, Laboratory Floor, the coil blocks).
- [ ] Decide what Watson does when a swap breaks a cluster. The block drops as an item and the
      foundation slot is empty, so Watson should notice, stop, and tell the user rather than load the
      mutation pair with no foundation.
- [ ] The sim places foundations with the Debug Card and doesn't model attachment. Add an in-game
      test for each non-full block type before shipping.
