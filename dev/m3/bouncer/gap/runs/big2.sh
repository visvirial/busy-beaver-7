#!/bin/bash
# host_b: L + --max-candidates 100 (X2)
cd ~/m3gap
for p in A B; do
  nohup systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 ./bouncer7 --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100 --threads 3 --certs X2_$p.certs part$p.txt X2_$p.tsv > X2_$p.err 2>&1 &
done
