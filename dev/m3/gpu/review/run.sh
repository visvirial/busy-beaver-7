#!/bin/bash
# review re-runs of bpf (host_c, 2 threads). Each line -> out/<name>.tsv
cd $WORK/tools_bb7/m3/gpu/review
B=./bpf_rebuilt; T=../../bouncer/port/tests; mkdir -p out
S3="--time-limit 1e8 --space-limit 262144 --max-record-mb 512"
S2="--time-limit 1e7 --space-limit 65536 --max-record-mb 256"
S1="--time-limit 250000 --space-limit 1024"
run() { n=$1; shift; /usr/bin/time -f "%e s %M KB" $B --threads 2 "$@" out/$n.tsv 2> out/$n.err; echo "$n $?" >> out/done.txt; }
run dec_S3 $S3 --check dec_S3.txt
run dec_S2 $S2 --check dec_S2.txt
run dec_S1 $S1 --check dec_S1.txt
run bb5known $S1 $T/bb5_known.txt
run r2000_S3 $S3 --check r2000.txt
run r2000_S3first $S3 --first r2000.txt
run rand5 $S1 $T/rand5.txt
run rand6 --time-limit 100000 --space-limit 4096 $T/rand6.txt
run big5 $S1 $T/big5.txt
echo ALLDONE >> out/done.txt
