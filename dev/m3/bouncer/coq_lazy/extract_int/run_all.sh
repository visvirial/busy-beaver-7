#!/bin/bash
# run all 988 jobs (S1/S2/S3 + NEG) sequentially through bverify_int, one 8G scope
cd "$(dirname "$0")"; ulimit -s unlimited
OCAMLRUNPARAM=l=4G,s=32M /usr/bin/time -f "%e %M %x" -o run_all.time systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 ./bverify_int alljobs.certs > results_int.tsv
