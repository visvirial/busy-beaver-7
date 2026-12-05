# n=200 sample machines, result agreement with S3 run: 200/200
# sample raw time: instrumented 1198 s vs original S3 1243 s (ratio 0.96; different load/host)

## overall (weighted to the 19,570 residual)
| group | sample n | pop. N | time % of all | sim % | record copy % | progression search % | split % | symbolic cycle % | other (alloc/free) % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ALL | 200 | 19570 | 100.0 | 23.0 | 1.6 | 15.7 | 58.1 | 0.9 | 0.6 |

## by stage (weighted to the 19,570 residual)
| group | sample n | pop. N | time % of all | sim % | record copy % | progression search % | split % | symbolic cycle % | other (alloc/free) % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| splitfail | 146 | 8587 | 82.9 | 12.3 | 1.4 | 15.6 | 70.1 | 0.0 | 0.7 |
| noprog | 51 | 10619 | 15.5 | 79.8 | 2.3 | 17.4 | 0.0 | 0.0 | 0.5 |
| cyclefail | 1 | 8 | 0.8 | 1.1 | 0.2 | 1.7 | 0.9 | 96.2 | 0.0 |
| DECIDED | 2 | 356 | 0.7 | 59.9 | 13.3 | 17.2 | 0.0 | 7.7 | 1.9 |

## by class letter (weighted to the 19,570 residual)
| group | sample n | pop. N | time % of all | sim % | record copy % | progression search % | split % | symbolic cycle % | other (alloc/free) % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| B | 102 | 3785 | 65.4 | 6.9 | 0.8 | 10.0 | 81.7 | 0.0 | 0.6 |
| C | 54 | 6544 | 22.0 | 35.3 | 4.3 | 35.3 | 20.3 | 3.9 | 0.9 |
| F | 22 | 5157 | 6.0 | 100.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| E | 13 | 3047 | 3.6 | 97.7 | 0.2 | 2.1 | 0.0 | 0.0 | 0.1 |
| D | 6 | 955 | 2.3 | 50.1 | 5.2 | 43.7 | 0.0 | 0.0 | 1.0 |
| G | 2 | 55 | 0.4 | 4.8 | 11.5 | 82.6 | 0.1 | 0.0 | 1.0 |
| A | 1 | 27 | 0.4 | 9.4 | 1.8 | 13.9 | 74.3 | 0.0 | 0.6 |

## by S3 time stratum (s) (weighted to the 19,570 residual)
| group | sample n | pop. N | time % of all | sim % | record copy % | progression search % | split % | symbolic cycle % | other (alloc/free) % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10-1000000000.0 | 50 | 401 | 32.7 | 1.4 | 0.2 | 5.4 | 90.0 | 2.5 | 0.5 |
| 2-10 | 50 | 1369 | 29.1 | 5.5 | 0.8 | 10.5 | 82.5 | 0.0 | 0.7 |
| 0.5-2 | 50 | 6080 | 21.6 | 33.6 | 4.1 | 40.3 | 20.9 | 0.2 | 0.9 |
| 0-0.5 | 50 | 11720 | 16.5 | 82.8 | 2.8 | 13.4 | 0.4 | 0.0 | 0.5 |

## record memory (bytes of stored record tapes) by stratum: p50 / max
  0-0.5: p50 0.9 MB, max 186.7 MB
  0.5-2: p50 115.9 MB, max 312.1 MB
  2-10: p50 146.8 MB, max 536.9 MB
  10-1000000000.0: p50 193.6 MB, max 536.9 MB

## search detail: candidates / split calls / cycle calls (p50, max) by stage
  noprog candidates: p50 0, max 0
  noprog split calls: p50 0, max 0
  noprog cycle calls: p50 0, max 0
  splitfail candidates: p50 388374, max 2715227
  splitfail split calls: p50 388374, max 2715227
  splitfail cycle calls: p50 0, max 0
  DECIDED candidates: p50 10, max 10
  DECIDED split calls: p50 10, max 10
  DECIDED cycle calls: p50 1, max 1
  cyclefail candidates: p50 11336, max 11336
  cyclefail split calls: p50 11336, max 11336
  cyclefail cycle calls: p50 11336, max 11336
