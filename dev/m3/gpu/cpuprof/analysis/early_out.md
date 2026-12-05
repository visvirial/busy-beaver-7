## decided (S3, n=563): steps actually needed vs simulated
| quantity | p10 | p50 | p90 | p99 | max |
|---|---:|---:|---:|---:|---:|
| n0 | 1.43e+05 | 4.29e+06 | 3.12e+07 | 8.57e+07 | 9.42e+07 |
| cycle base steps | 4.1e+04 | 1.49e+06 | 1.95e+07 | 3.05e+07 | 3.31e+07 |
| n0+cycle (3rd record) | 2.24e+05 | 6.58e+06 | 4.87e+07 | 8.99e+07 | 9.42e+07 |
| n0+2*cycle (~4th record, min. to find) | 3.11e+05 | 8.88e+06 | 6.76e+07 | 9.23e+07 | 9.83e+07 |
| sim steps run | 1e+08 | 1e+08 | 1e+08 | 1e+08 | 1e+08 |
| records stored | 8.69e+03 | 1.51e+04 | 2.84e+04 | 3.28e+04 | 3.28e+04 |

wasted sim on decided machines: mean fraction of 1e8 steps after n0+2*cycle = 77.7%

## cumulative: decided machines whose certificate needs <= N steps (n0+2*cycle)
| N | decided by N | % of S3 decided |
|---|---:|---:|
| 2.5e+05 | 45 | 8.0 |
| 1.0e+06 | 119 | 21.1 |
| 3.0e+06 | 191 | 33.9 |
| 1.0e+07 | 293 | 52.0 |
| 3.0e+07 | 396 | 70.3 |
| 5.0e+07 | 453 | 80.5 |
| 1.0e+08 | 563 | 100.0 |

## undecided (S3, n=19007): all run to the limit
sim_steps: p1=6.12e+07, p10=1e+08, p50=1e+08
records: p10=65, p50=8.54e+03, p90=1.95e+04, p99=3.28e+04
records (decided): p10=8.69e+03, p50=1.51e+04, p90=2.84e+04, p99=3.28e+04

## concrete prefilters using S2 (1e7-step) features; loss = S3-decided machines dropped
| prefilter (drop if ...) | dropped | x = % of S3-undecided | S3-decided lost | CPU saved core-s (S3 - S2 time) | % of S3 total | dropped by class |
|---|---:|---:|---:|---:|---:|---|
| S2 candidates == 0 (no quad. progression at 1e7) | 10843 | 57.0 | 165 | 3687 | 16.6 | {'F': 6234, 'E': 1978, 'C': 1644, 'D': 672, 'G': 152, 'B': 150} |
| span growth exponent (S1->S2) < 0.15 | 6144 | 32.3 | 0 | 1551 | 7.0 | {'F': 6071, 'E': 45, 'Z': 15, 'G': 13} |
| span growth exponent (S1->S2) < 0.25 | 6477 | 34.1 | 0 | 1636 | 7.4 | {'F': 6335, 'E': 94, 'G': 32, 'Z': 16} |
| span growth exponent (S1->S2) < 0.3 | 6514 | 34.3 | 0 | 1646 | 7.4 | {'F': 6336, 'E': 125, 'G': 37, 'Z': 16} |
| span growth exponent (S1->S2) < 0.35 | 8039 | 42.3 | 1 | 2039 | 9.2 | {'F': 6337, 'E': 1639, 'G': 37, 'Z': 16, 'B': 6, 'C': 4} |
| growth < 0.3 OR S2 noprog | 10958 | 57.7 | 165 | 3716 | 16.7 | {'F': 6338, 'E': 1978, 'C': 1644, 'D': 672, 'G': 157, 'B': 150} |
| S2 records < 2000 | 8524 | 44.8 | 8 | 2178 | 9.8 | {'F': 6337, 'E': 1976, 'C': 104, 'G': 45, 'B': 35, 'Z': 16} |
| S2 records > 30000 | 0 | 0.0 | 0 | 0 | 0.0 | {} |

growth exponent of S3-decided: min 0.200 p1 0.368 p50 0.500; S3-decided with S2 candidates==0: 165
growth exponent by class (p10/p50/p90):
  A: n=47 0.48/0.50/0.65
  B1: n=3100 0.47/0.50/0.54
  B2: n=629 0.46/0.50/0.55
  C1: n=2966 0.45/0.49/0.53
  C2a: n=1290 0.45/0.49/0.52
  C2b: n=1912 0.45/0.49/0.52
  D1: n=446 0.47/0.50/0.53
  D2: n=471 0.48/0.50/0.54
  E1: n=1885 0.32/0.34/0.36
  E2: n=154 0.06/0.20/0.37
  F1: n=3356 0.05/0.09/0.13
  F2: n=2982 0.06/0.09/0.11
  G1: n=186 0.47/0.61/0.74
  G2: n=130 0.13/0.58/0.78
  Z: n=16 0.00/0.00/0.09
