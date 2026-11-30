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
