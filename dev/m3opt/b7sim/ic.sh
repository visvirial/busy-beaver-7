#!/bin/bash
# ic.sh BIN TAG : callgrind total Ir on bench/ic_b7s3 and ic_b7s4 (production settings)
B=$WORK/m3opt/base; VG=$B/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$B/tools/vg/usr/libexec/valgrind
D=$WORK/m3opt/b7sim/prof; BIN=$(readlink -f $1); T=$2
S3L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"; S4L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048"
systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 bash -c "$VG --tool=callgrind --callgrind-out-file=$D/$T.s3.cg $BIN --threads 1 $S3L $B/bench/ic_b7s3.in $D/$T.s3.tsv 2>/dev/null & $VG --tool=callgrind --callgrind-out-file=$D/$T.s4.cg $BIN --threads 1 $S4L --max-candidates 100 $B/bench/ic_b7s4.in $D/$T.s4.tsv 2>/dev/null & wait"
for s in s3 s4; do echo "$T $s $(grep -m1 '^summary:' $D/$T.$s.cg | awk '{print $2}')"; done
