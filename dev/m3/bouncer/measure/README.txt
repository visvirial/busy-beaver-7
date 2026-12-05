M3 bouncer7 measurement (2026-12-01): port/bouncer7 applied to all 19,570 residual machines with 3 settings.
  S1 = --upstream (time 2.5e5, space 1024)
  S2 = --time-limit 1e7 --space-limit 65536 --max-record-mb 256
  S3 = --time-limit 1e8 --space-limit 262144 --max-record-mb 512
Run: host_c 4 threads (part_host_c.txt 7,828 machines, MemoryMax=8G scope) + host_b 6 threads (part_host_b.txt 11,742 machines, 12G scope).
  shuf.txt = fixed-seed shuffle of the residual. run_settings.sh = run script. runs/{host_c,host_b}/S*.{tsv,certs,err} = raw output.
Aggregation: python3 analyze.py results S1 S2 S3 > results/summary_raw.txt (Wilson 95% CI, extrapolated to the full residual of 12,389,845)
  results/S*_all.tsv (all machines + class), S*_decided.tsv, S*_decided.certs (Coq verify_bouncer argument format)
Independent check: sim/certsim.c (no code shared with bouncer7/busycoq). Runs max(1e8, 3 n0) steps and checks: no halt, the edge condition at n0
  (head = outermost visited cell, symbol 0), and afterwards, each time the machine reaches the edge in the same state, matches lit_1 rep_1^c1 ... final and checks that c grows.
  results/xcheck218.tsv = 200 random machines from S3 + 18 separate certificates found only by S1/S2: 218/218 pass.
  results/negctl90.tsv = 30x3 altered certificates (n0+1 / dir flipped / first repeater length +1). dir flipped 30/30 and repeater+1 30/30 fail.
  n0+1: 19/30 pass (one step later the same shape still repeats at the edge, so that can itself be a valid certificate).
  runs/tapelen.tsv = tape length at time n0 for every certificate (certsim n0only).
