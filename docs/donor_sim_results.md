# Donor phase at the Machinist intersection (tools/donor_sim.lua)

User question (2026-11-30): Machinist is the production-speed donor. Its
mutation has two priorities that compete: keep the **Machinist species** and
keep its **Fastest** speed allele. Does the robot favour one over the other
and lose the other? Would two apiaries (one per goal) do better?

## What the sim models

- **Genes:** species and speed only; fertility 2 everywhere, so a queen gives
  1 princess + 2 drones.
- **Dominance:** Industrious and Imperial (the parents) are **Slower**, which
  is *dominant*. Fastest is recessive, so a Machinist hybrid shows Slower and
  hides its Fastest copy.
- **The mutation:** it gives a *hybrid*. One chromosome set is the Machinist
  template (Machinist, Fastest); the other is Industrious (Slower).
- **Setup:** 2 apiaries. The 60 best drones are kept (the robot's discard),
  plus up to 6 princesses. Each run is capped at 200 rounds.
- **Done:** a Machinist donor bank that *carries its allele*: at least
  1 princess and 16 drones that are pure Machinist **and** Fastest/Fastest.
  That is what the trait-combining loop needs.
- **silent%:** of the runs where the robot's *current* test passed (1 pure
  Machinist princess + 16 pure Machinist drones, species only), the share where
  that bank held **no Fastest copy at all**. In those runs the robot believes
  the donor is banked, but the allele it was banked for is gone.

## Scenarios

| Scenario | What it starts with |
|---|---|
| `fresh` | The mutation just fired: 1 hybrid Machinist princess + 1 hybrid drone, plus pure Industrious and Imperial stock |
| `freshP` | The same, but only the princess carries Machinist |
| `timmy` | Like `fresh`, plus the Fastest carriers the combine loop has already spread into Industrious (2 Fastest/Fastest, 2 Fastest/Slower), as read from Timmy's chests |

## Strategies

| Strategy | Princess pick | Drone pick |
|---|---|---|
| current (species only) | Most Machinist copies | Most Machinist copies |
| current + keep Fastest | Same as current | Same as current, and Fastest carriers are never discarded (the robot's rare-carrier rule) |
| speed first | Fastest copies first | Speed weighted 3, species 1 |
| combined (Rocky breed) | The user's score: species GG +2, speed GG +1, +1 for each gene with one copy (at risk) | `scoreDrone` with species weighted 3, speed 1 |
| combined + keep Fastest | Combined | Combined, plus never discard Fastest carriers |
| split: species \| speed | Apiary 1 species only, apiary 2 speed only | Same split |
| split: combined \| speed | Apiary 1 combined, apiary 2 speed only | Same split |
| split + keep Fastest | Same as the line above | Same as the line above, plus never discard Fastest carriers |

## Results (5000 trials each, seed 7)

| Strategy | fresh ok% | rounds (p90) | silent% | freshP ok% | timmy ok% | rounds (p90) | silent% |
|---|---|---|---|---|---|---|---|
| current (species only) | 58.3 | 40 (106) | **35.5** | 22.0 | 58.9 | 39 (108) | **36.7** |
| current + keep Fastest | 58.7 | 41 (102) | **34.5** | 21.9 | 59.2 | 39 (95) | **36.0** |
| speed first | 90.4 | 17 (23) | 0 | 58.1 | 94.2 | 17 (23) | 0 |
| **combined (Rocky breed)** | **89.6** | **17 (23)** | **0** | **58.4** | **95.2** | **17 (23)** | **0** |
| combined + keep Fastest | 89.6 | 17 (23) | 0 | 58.8 | 95.1 | 17 (23) | 0 |
| split: species \| speed | 78.7 | 33 (100) | 26.6 | 41.2 | 84.7 | 40 (102) | 26.0 |
| split: combined \| speed | 90.0 | 21 (32) | 0 | 59.8 | 95.4 | 22 (32) | 0 |
| split + keep Fastest | 91.0 | 21 (32) | 0 | 58.9 | 94.6 | 22 (32) | 0 |

Rerun with:

    lua tools/donor_sim.lua fresh 5000 200 7
    lua tools/donor_sim.lua freshP 5000 200 7
    lua tools/donor_sim.lua timmy 5000 200 7

## What it says

1. **The current species-only logic does lose Fastest.** Only about 58% of
   runs reach a Machinist bank with Fastest. In about 36% of the runs where
   the robot's "banked" test passes, the bank holds no Fastest copy at all.
   Keeping Fastest carriers alive in the chests barely helps: the hybrids
   survive, but species-only picks never put Fastest back onto Machinist, so
   those runs just turn "slow".
2. **Breeding for both at once (the Rocky / X traitmax breed scoring) fixes it.**
   About 90% of `fresh` runs and 95% of `timmy` runs succeed, in about 17
   rounds, with no silent losses. "Speed first" does about as well: once both
   genes are scored, the order matters little.
3. **Two apiaries add nothing, and the naive split hurts.** An apiary that
   breeds for species alone still loses Fastest (79%, 27% silent). A combined
   apiary plus a speed-only feeder is as reliable as one combined rule, but
   slower (21 rounds against 17). One combined rule in every apiary is the
   better design.
4. **The remaining 5-10% of failures are early losses of Machinist.** When
   the only Machinist copies sit on one hybrid princess and one drone, the
   first few crosses can drop them (`freshP`: only about 59% succeed). That is
   the mutation's job to repeat: Industrious x Imperial at 1%. No breeding
   rule prevents it.

So the robot should give the donor's own grow the X traitmax breed's scoring,
with species and the donor's allele as the two targets. "Donor banked" should
also require the allele: pure Machinist *and* Fastest/Fastest. Neither change
is implemented yet.
