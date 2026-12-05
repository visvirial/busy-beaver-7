#!/bin/bash
cd "$(dirname "$0")"; M3=$WORK/tools_bb7/m3
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
sc() { systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 "$@"; }
sc $M3/bouncer/port/bouncer7/target/release/bouncer7 $S4 --threads 1 --certs s4eq.ub.certs s4eq60.txt s4eq.ub.tsv 2>s4eq.ub.err & 
sc $M3/gpu/mapping/clean/target/release/bouncer7 $S4 --threads 1 --certs s4eq.pb.certs s4eq60.txt s4eq.pb.tsv 2>s4eq.pb.err &
wait; echo s4eq_done >> done.txt
