#!/bin/bash
# cg1.sh BIN TAG [INPUT] [S3|S4]: callgrind of one bench input (default prof/one.in, S3 settings); writes prof/cg.TAG, prof/ann.TAG.txt
set -euo pipefail
cd $TMPWORK/m3opt2/cycshift
B=../base; VG=$B/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$B/tools/vg/usr/libexec/valgrind
IN=${3:-prof/one.in}; M=${4:-S3}
if [ $M = S3 ]; then L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
else L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"; fi
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 $VG --tool=callgrind --callgrind-out-file=prof/cg.$2 \
  $1 --threads 1 $L $IN prof/out.$2.tsv 2>/dev/null
$B/tools/vg/usr/bin/callgrind_annotate --auto=yes --context=0 prof/cg.$2 > prof/ann.$2.txt 2>/dev/null
grep -m1 "PROGRAM TOTALS" prof/ann.$2.txt
