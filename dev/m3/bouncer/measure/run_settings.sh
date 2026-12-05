#!/bin/bash
# usage: run_settings.sh BIN INPUT OUTDIR THREADS MEMMAX
BIN=$1; IN=$2; OUT=$3; T=$4; MEM=$5
mkdir -p $OUT
run() { name=$1; shift
  /usr/bin/time -v systemd-run --user --scope -p MemoryMax=$MEM -p MemorySwapMax=0 \
    $BIN --threads $T "$@" --certs $OUT/$name.certs $IN $OUT/$name.tsv 2> $OUT/$name.err
  echo "$name exit=$?" >> $OUT/done.txt
}
run S1 --upstream
run S2 --time-limit 10000000 --space-limit 65536 --max-record-mb 256
run S3 --time-limit 100000000 --space-limit 262144 --max-record-mb 512
echo ALLDONE >> $OUT/done.txt
