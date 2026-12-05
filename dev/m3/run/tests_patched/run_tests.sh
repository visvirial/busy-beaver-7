#!/bin/bash
# Task 1: remaining checks of the split-patched bouncer7 (gpu/mapping/clean) on host_c. 3 chains x 2 threads, nice 19, 8G scopes.
set -uo pipefail
cd "$(dirname "$0")"
M3=$WORK/tools_bb7/m3
PB=$M3/gpu/mapping/clean/target/release/bouncer7     # patched
UB=$M3/bouncer/port/bouncer7/target/release/bouncer7  # unpatched (sha e133c4e4...)
T=$M3/bouncer/port/tests
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
sc() { systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 "$@"; }
chainA() {  # BB5: full big5 under upstream settings (all columns vs unpatched), then BB5 halters at S3 and at 1e7/both/both
  sc $PB --upstream --threads 2 $T/big5.txt big5.pb.tsv 2>big5.pb.err; echo "big5 $?" >> done.txt
  sc $PB $S3 --threads 2 bb5_halt.txt bb5halt_S3.pb.tsv 2>bb5halt_S3.err; echo "bb5halt_S3 $?" >> done.txt
  sc $PB --time-limit 1e7 --space-limit 65536 --max-record-mb 256 --triples both --split both --threads 2 bb5_halt.txt bb5halt_1e7bb.pb.tsv 2>bb5halt_1e7bb.err; echo "bb5halt_1e7bb $?" >> done.txt
}
chainB() {  # champions ch300 + sligocki 3008 + M2 halters 107: run_tests settings (1e7 both/both) and S3
  for f in ch300 champions_sligocki halt_bb7; do
    sp=65536; [ $f = ch300 ] && sp=32768
    sc $PB --time-limit 1e7 --space-limit $sp --max-record-mb 256 --triples both --split both --threads 2 $T/$f.txt ${f}_1e7bb.pb.tsv 2>${f}_1e7bb.err; echo "${f}_1e7bb $?" >> done.txt
    sc $PB $S3 --threads 2 $T/$f.txt ${f}_S3.pb.tsv 2>${f}_S3.err; echo "${f}_S3 $?" >> done.txt
  done
}
chainC() {  # 2,000 random residual at S3: unpatched vs patched (certs too)
  sc $UB $S3 --threads 2 --certs r2000.ub.certs r2000.txt r2000.ub.tsv 2>r2000.ub.err; echo "r2000_ub $?" >> done.txt
  sc $PB $S3 --threads 2 --certs r2000.pb.certs r2000.txt r2000.pb.tsv 2>r2000.pb.err; echo "r2000_pb $?" >> done.txt
}
rm -f done.txt
chainA & chainB & chainC & wait
echo ALLDONE >> done.txt
