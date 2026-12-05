#!/bin/bash
# tp.sh: throughput at 2^30 (MAXSTEPS = LINBUDGET = 2^30, K 4096) on sample20k (20k mixed), peak GPU memory sampled
G=~/bb7m1/gpulin; W=$SCRATCH/bb7m2/fix; cd $W; mkdir -p tp; S=$G/data/sample20k.txt; B=1073741824
run() { tag=$1; shift
  ( while true; do nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits; sleep 5; done ) > tp/$tag.mem & mp=$!
  "$@" > tp/$tag.tsv 2> tp/$tag.log; kill $mp
  echo "$tag peakMiB $(sort -n tp/$tag.mem | tail -1) | $(grep -h slots tp/$tag.log | tail -1 | cut -c1-60) | $(tail -1 tp/$tag.log)"; }
run m1_s20      $G/gpulin_m1 $S $B $B 1048576 4096 32768 20480
run m2_s20_6g   $G/gpulin $S $B $B 1048576 4096 0
run m2_s19_6g   $G/gpulin $S $B $B 524288 4096 0
run m2_s20_9g   $G/gpulin -M 9000 $S $B $B 1048576 4096 0
echo TP_ALLDONE
