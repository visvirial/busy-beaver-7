#!/bin/bash
cd $WORK/m3opt/review_bpf
N=$1; A=$2; I=$3
./scope.sh bash -c "hash/base --threads 1 $A $I /dev/null 2> out/h_$N.base & hash/cand --threads 1 $A $I /dev/null 2> out/h_$N.cand & wait"
a=$(grep -c '^H' out/h_$N.base); if cmp -s <(grep '^H' out/h_$N.base) <(grep '^H' out/h_$N.cand); then r=SAME; else r=DIFF; fi
echo -e "hash_$N\t$r\tmachines=$a\t$A" | tee -a results.tsv
