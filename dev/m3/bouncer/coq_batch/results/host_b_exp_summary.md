| setting | files | coqc runs | total wall (6 parallel) | Σwall core-s | core-s/machine | ΣQed s | Qed/machine mean | load etc. overhead/machine | file wall max | peak RSS max MB | OK/FAILED | check |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| t72 N=100 pa=all | 6 | 6 | 484.36 s | 2573 | 4.57 | 2324 | 4.13 | 0.44 | 484 | 962 | 563/0 | files OK 6; lemmas OK 563; FAILED 0; missing 0; errors 0 |
| t72 N=100 pa=each | 6 | 6 | 537.32 s | 2855 | 5.07 | 2312 | 4.11 | 0.96 | 537 | 1070 | 563/0 | files OK 6; lemmas OK 563; FAILED 0; missing 0; errors 0 |
| t72 N=10 pa=each | 57 | 57 | 507.53 s | 2908 | 5.16 | 2288 | 4.06 | 1.10 | 87 | 646 | 563/0 | files OK 57; lemmas OK 563; FAILED 0; missing 0; errors 0 |
| t72 N=1 pa=each | 563 | 563 | 625.97 s | 3715 | 6.60 | 2314 | 4.11 | 2.49 | 29 | 490 | 563/0 | files OK 563; lemmas OK 563; FAILED 0; missing 0; errors 0 |
| t72 N=30 pa=all | 19 | 19 | 479.88 s | 2567 | 4.56 | 2308 | 4.10 | 0.46 | 180 | 721 | 563/0 | files OK 19; lemmas OK 563; FAILED 0; missing 0; errors 0 |
| t72 N=30 pa=each | 19 | 19 | 487.54 s | 2619 | 4.65 | 2107 | 3.74 | 0.91 | 179 | 757 | 563/0 | files OK 19; lemmas OK 563; FAILED 0; missing 0; errors 0 |
| vm N=30 pa=each | 19 | 19 | 562.64 s | 3042 | 5.40 | 2519 | 4.47 | 0.93 | 212 | 815 | 563/0 | files OK 19; lemmas OK 563; FAILED 0; missing 0; errors 0 |

## vm (flip closure) vs t72 (tabulated) per-lemma Qed, same N=30 batch layout
| dir | n | Σvm s | Σt72 s | Σ ratio t72/vm | per-machine ratio p50 | p10 | p90 |
|---|---:|---:|---:|---:|---:|---:|---:|
| L | 215 | 1220 | 1146 | 0.939 | 0.940 | 0.837 | 1.099 |
| R | 167 | 1268 | 933 | 0.736 | 0.732 | 0.610 | 0.853 |
| all | 382 | 2488 | 2079 | 0.836 | 0.856 | 0.653 | 1.049 |
(Only machines with Qed > 0.5 s.)

## L vs R: Qed / (n0 + n1 + Σshift n) [μs/step], Qed>0.5 s
| checker | L p50 | R p50 | R/L |
|---|---:|---:|---:|
| vm | 0.2241 | 0.2946 | 1.314 |
| t72 | 0.2120 | 0.2126 | 1.003 |
