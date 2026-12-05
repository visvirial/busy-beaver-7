#!/bin/bash
# dev/run.sh BIN PART(bpfs3|bpfs4|ic_bpfs3|ic_bpfs4) OUTTSV [extra args]  -- 1 thread, nice 19, scope
B=$(readlink -f $1); P=$2; O=$3; shift 3
D=$WORK/m3opt/base
case $P in *s3) L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512";; *s4) L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048";; esac
systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%e %U" $B --first --threads 1 $L "$@" $D/bench/$P.in $O 2>&1 | tail -1
