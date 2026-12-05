total S3 CPU 22190 core-s on 19570 machines -> full list 3902 core-h; undecided 19007

saved share of total CPU time (%), rows = x (% of undecided dropped), cols = ordering / where the prefilter runs

### N = 1e+06 steps (CPU prefix cost c(N) = 0.003 s/machine; GPU 4090 prefilter on full list = 0.08 GPU-h)
| x % | cheap-first CPU | cheap-first GPU | random CPU | random GPU | dear-first CPU | dear-first GPU |
|---:|---:|---:|---:|---:|---:|---:|
| 10 | 2.1 | 2.1 | 9.9 | 9.9 | 61.1 | 61.1 |
| 25 | 5.5 | 5.6 | 24.6 | 24.7 | 74.7 | 74.8 |
| 34 | 7.8 | 7.9 | 33.5 | 33.6 | 79.6 | 79.7 |
| 50 | 12.3 | 12.4 | 49.3 | 49.4 | 86.2 | 86.4 |
| 57 | 14.9 | 15.0 | 56.2 | 56.3 | 88.4 | 88.5 |
| 75 | 23.8 | 24.0 | 73.9 | 74.1 | 93.0 | 93.2 |
| 90 | 37.4 | 37.7 | 88.7 | 88.9 | 96.4 | 96.7 |
| 100 | 98.5 | 98.8 | 98.5 | 98.8 | 98.5 | 98.8 |

### N = 1e+07 steps (CPU prefix cost c(N) = 0.034 s/machine; GPU 4090 prefilter on full list = 0.76 GPU-h)
| x % | cheap-first CPU | cheap-first GPU | random CPU | random GPU | dear-first CPU | dear-first GPU |
|---:|---:|---:|---:|---:|---:|---:|
| 10 | 1.8 | 2.1 | 9.6 | 9.9 | 60.8 | 61.1 |
| 25 | 4.9 | 5.6 | 24.0 | 24.7 | 74.1 | 74.8 |
| 34 | 6.9 | 7.9 | 32.6 | 33.6 | 78.7 | 79.7 |
| 50 | 11.0 | 12.4 | 47.9 | 49.4 | 84.9 | 86.4 |
| 57 | 13.4 | 15.0 | 54.7 | 56.3 | 86.9 | 88.5 |
| 75 | 21.8 | 24.0 | 71.9 | 74.1 | 91.0 | 93.2 |
| 90 | 35.1 | 37.7 | 86.3 | 88.9 | 94.1 | 96.7 |
| 100 | 95.9 | 98.8 | 95.9 | 98.8 | 95.9 | 98.8 |

### N = 3e+07 steps (CPU prefix cost c(N) = 0.102 s/machine; GPU 4090 prefilter on full list = 2.29 GPU-h)
| x % | cheap-first CPU | cheap-first GPU | random CPU | random GPU | dear-first CPU | dear-first GPU |
|---:|---:|---:|---:|---:|---:|---:|
| 10 | 1.3 | 2.1 | 9.0 | 9.9 | 60.2 | 61.1 |
| 25 | 3.4 | 5.6 | 22.5 | 24.7 | 72.6 | 74.8 |
| 34 | 4.9 | 7.9 | 30.6 | 33.6 | 76.8 | 79.7 |
| 50 | 8.1 | 12.4 | 45.0 | 49.4 | 82.0 | 86.4 |
| 57 | 10.1 | 15.0 | 51.3 | 56.3 | 83.5 | 88.5 |
| 75 | 17.5 | 24.0 | 67.6 | 74.1 | 86.7 | 93.2 |
| 90 | 29.8 | 37.7 | 81.1 | 88.9 | 88.8 | 96.7 |
| 100 | 90.1 | 98.8 | 90.1 | 98.8 | 90.1 | 98.8 |
