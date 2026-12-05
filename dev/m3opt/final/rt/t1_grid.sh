#!/bin/bash
# review_b7sim fuzz.sh (229 runs) on its 400 machines, against the reviewer's saved baseline outputs
cd $WORK/m3opt/final/rt; mkdir -p o; R=$WORK/m3opt/review_b7sim; M=$R/fz/m1.txt
for t in 1 2 499 500 501 502 999 1000 1001 5003 77777 250000 1000000; do
 for s in 1 2 3 8 9 16 17 24 25 64 65 100 513 1024 4097; do
  SAVED=$R/fz/g_${t}_${s} ./cmp1.sh $M o/g_${t}_${s} --time-limit $t --space-limit $s
 done
done
grep -E '^\./cmp1.sh fz/m1.txt fz/r' $R/fuzz.sh | while read _ _ pre args; do
  n=${pre#fz/}; SAVED=$R/fz/$n ./cmp1.sh $M o/$n $args
done
echo T1_DONE
