#!/bin/bash
# cg.sh BIN NAME [SET]: callgrind of BIN on base/bench2/SET.in (default icS3) with production S3/S4 settings -> prof/NAME.SET.cg
set -u
D=$TMPWORK/m3opt2/cycstep; B=$TMPWORK/m3opt2/base
BIN=$(readlink -f "$1"); N=$2; S=${3:-icS3}
case $S in *S3) L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512" ;;
           *S4) L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100" ;; esac
export VALGRIND_LIB=$B/tools/vg/usr/libexec/valgrind
cd $D; mkdir -p prof
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 $B/tools/vg/usr/bin/valgrind --tool=callgrind \
  --callgrind-out-file=prof/$N.$S.cg $BIN --threads 1 $L --certs prof/$N.$S.certs $B/bench2/$S.in prof/$N.$S.tsv > prof/$N.$S.err 2>&1
echo "$N $S $(awk '/^totals:/{print $2}' prof/$N.$S.cg)"
