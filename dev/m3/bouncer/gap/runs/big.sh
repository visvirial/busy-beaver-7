#!/bin/bash
# Run on host_b: L = time 1e9, space 1M, record 2048MB, 2 scopes x 3 threads (each MemoryMax=8G)
cd ~/m3gap
for p in A B; do
  nohup systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 ./bouncer7 --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --threads 3 --certs L_$p.certs part$p.txt L_$p.tsv > L_$p.err 2>&1 &
done
