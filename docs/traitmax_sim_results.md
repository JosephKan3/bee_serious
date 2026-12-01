# traitmax_sim.lua results (2026-11-30)

10,000 trials per row, cap 300 rounds, 2 apiaries, seed 777, RESCUE=2.
Command: RESCUE=2 lua tools/traitmax_sim.lua <scenario> 10000 "<names|...>" 300 777

```
== foreignX1: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  99.84%     18    27    76     390     36  lost species cross x12, no stack x4
  user/het +line                99.92%     16    20    25     345     32  lost species cross x8
  robot +line+rescue            99.90%     16    20    25     360     32  lost species cross x10
  speciesFirst +line+rescue     99.86%     16    20    25     345     32  lost species cross x14
  user/het +line+rescue         99.93%     16    20    25     345     32  lost species cross x7
  alleles +line+rescue          99.94%     16    20    24     360     32  lost species cross x6
== rockyFR: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  99.81%     19    28    90     495     38  lost species cross x12, no stack x7
  user/het +line                99.83%     16    21    26     435     32  lost species cross x17
  robot +line+rescue            99.92%     15    20    25     390     30  lost species cross x8
  speciesFirst +line+rescue     99.96%     15    20    25     375     30  lost species cross x4
  user/het +line+rescue         99.94%     15    20    25     375     30  lost species cross x6
  alleles +line+rescue          99.98%     15    20    25     390     30  lost species cross x2
== rockyP: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  89.19%     19    27    36     420     19  lost species cross x1081
  user/het +line                89.09%     16    23    31     375     16  lost species cross x1091
  robot +line+rescue            89.28%     16    23    31     375     16  lost species cross x1072
  speciesFirst +line+rescue     89.11%     16    23    32     375     16  lost species cross x1089
  user/het +line+rescue         89.18%     16    23    32     375     16  lost species cross x1082
  alleles +line+rescue          89.14%     16    23    32     375     16  lost species cross x1086
== rockyPR: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  99.95%     20    30   100     570     40  lost species cross x2, no stack x3
  user/het +line                99.98%     16    21    26     510     32  lost species cross x2
  robot +line+rescue            99.92%     16    21    25     435     32  lost species cross x4, slow x4
  speciesFirst +line+rescue     99.93%     15    19    24     390     30  lost species cross x7
  user/het +line+rescue         99.94%     14    19    24     375     28  lost species cross x6
  alleles +line+rescue          99.96%     14    19    24     390     28  lost species cross x4
== spreadX: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  99.99%     24    35    48     465     24  no stack x1
  user/het +line               100.00%     22    32    41     450     22  
  robot +line+rescue           100.00%     22    31    41     435     22  
  speciesFirst +line+rescue    100.00%     22    32    41     435     22  
  user/het +line+rescue        100.00%     22    32    42     435     22  
  alleles +line+rescue         100.00%     22    31    41     435     22  
== spreadX0M: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  99.44%     17    24    59     345     34  lost species cross x55, no stack x1
  user/het +line                99.47%     14    19    23     300     28  lost species cross x53
  robot +line+rescue            98.01%     16    20    25     345     32  lost species cross x40, slow x159
  speciesFirst +line+rescue     99.46%     15    19    23     315     30  lost species cross x54
  user/het +line+rescue         99.40%     14    18    23     300     28  lost species cross x60
  alleles +line+rescue          99.48%     14    19    23     315     28  lost species cross x52
== spreadXR: 10000 trials, cap 300 rounds
  strategy                         ok% rounds   p90   p99    time  cross  failures
  speciesFirst                  99.96%     19    30    95     420     38  no stack x4
  user/het +line               100.00%     16    21    27     360     32  
  robot +line+rescue           100.00%     16    20    25     345     32  
  speciesFirst +line+rescue    100.00%     15    19    24     315     30  
  user/het +line+rescue        100.00%     14    18    23     300     28  
  alleles +line+rescue         100.00%     14    19    23     315     28  

```

## Stress tests (10,000 trials, RESCUE=2)

apiaries=5 (Bobby's pen) and mut=0.02 (a Line x X mutation firing in 2% of offspring).

```
## a5_rockyFR.txt
  speciesFirst                  99.84%     19    28    88     480     38  lost species cross x10, no stack x6
  user/het +line+rescue         99.95%     15    20    25     375     30  lost species cross x5
## a5_rockyPR.txt
  speciesFirst                  99.99%     17    44    86     525     85  lost species cross x1
  user/het +line+rescue        100.00%     11    14    16     345     55  
## a5_spreadXR.txt
  speciesFirst                 100.00%     16    38    79     375     80  
  user/het +line+rescue        100.00%     11    14    16     285     55  
## mut_rockyFR.txt
  speciesFirst                  99.55%     20    33   135     525     40  lost species cross x22, no stack x23
  user/het +line+rescue         99.94%     16    22    28     405     32  lost species cross x6
## mut_rockyPR.txt
  speciesFirst                  99.71%     21    36   145     615     42  lost species cross x1, no stack x28
  user/het +line+rescue         99.96%     15    21    27     420     30  lost species cross x4
## mut_spreadXR.txt
  speciesFirst                  99.72%     21    36   134     465     42  no stack x28
  user/het +line+rescue        100.00%     15    21    27     330     30  

```

## The GTNH wiki method (2026-12-01, strategy `wiki`)

User: "Let's not re-invent the wheel" (the wiki's trait-transfer recipe). Modelled as
princess classes, best first: finish (X GG + rest GG) > het x het > STARTER (no X, rest
GG) x the X-carrier drone missing the fewest (no copy 10, one copy 1, newest on a tie) >
X-carrier princess x a starter drone > recycle x a starter drone. `starters=N` adds N
LINE princesses to the scenario (for BOTH strategies). 2000 trials, apiaries=5, seed 1:

```
scenario   starters  wiki: ok%  rounds p90 cross   user/het+line+rescue: ok% rounds p90 cross
foreignX1     0        100.00     18   21   35        99.95   16   20   32
foreignX1     4        100.00     11   13   53       100.00    8   11   40
foreignX1     8        100.00     10   11   48       100.00    7    8   35
spreadX0M     0         99.95     11   14   55        99.30   11   14   55
spreadX0M     4        100.00     10   12   50       100.00    7    9   35
spreadXR      4        100.00     11   14   55       100.00    8   11   40
spreadXR      8        100.00     10   13   50       100.00    7    8   35
rockyPR       0        100.00     11   14   55       100.00   11   14   55
rockyPR       4        100.00     10   12   50       100.00    7    9   35
rockyPR       8        100.00      9   11   45       100.00    6    7   30
```

The wiki method is as reliable (slightly more on spreadX0M with no starters) but ~3
rounds slower once starter princesses exist: it always spends a starter on the
fewest-missing carrier and repairs every used princess with starter drones, where the
sim-tuned breed crosses the best carrier princess with the best carrier drone directly.
In-game test: pen 5 (Timmy's stock, `traitmaxMethod = "wiki"`).

### Tightened (2026-12-01): starters = giga line princesses only (`wiki/line`)

User: "tighten". A starter must be the LINE genome on every gene (`lineStarter`), not any
princess with the targets GG. 1000 trials, apiaries=5, seed 1:

```
scenario  starters  wiki  rounds p90   wiki/line rounds p90   user/het+line+rescue rounds p90
foreignX1    0              18   21              19   24                   16   20
foreignX1    4              11   13              11   13                    8   10
rockyPR      0              11   14              12   14                   11   13
rockyPR      4              10   12              11   13                    7    9
```

Strict starters cost ~1 round (recycled princesses take longer to become one) and make the
final stack cleaner in-game (no stray alleles on the chromosomes the sim doesn't model). The
sim always filled every apiary, so the in-game parallel change (several apiaries on one wiki
target) is not what the ~3-round gap to the sim-tuned breed comes from: that gap is the
method itself (a starter per cross, repairs in between).
