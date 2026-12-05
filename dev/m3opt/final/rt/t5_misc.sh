#!/bin/bash
# tS4 (40 S4 inputs, saved base outputs), b7enum fuzz subsets (msmall grid/mc/cl/ts/cf/rm, m7 mc/rm/CHECKENUM/s3), b7sim BB5-champion long runs
cd $WORK/m3opt/final/rt; mkdir -p o; R=$WORK/m3opt/review_b7sim; E=$WORK/m3opt/review_b7enum
SAVED=$R/tS4/x ./cmp1.sh $R/tS4/in.txt o/tS4 --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100
f=msmall
for t in 1 2 3 7 100 1000 1001 20000 250000 3000000; do for s in 1 2 3 8 64 65 1024 4096 262144; do
  ./cmp1.sh $E/fz/$f.txt o/g_${f}_${t}_$s --time-limit $t --space-limit $s --max-record-mb 64; done; done
for mc in 1 2 3 7 100; do ./cmp1.sh $E/fz/$f.txt o/mc_${f}_$mc --time-limit 3000000 --space-limit 65536 --max-candidates $mc --max-record-mb 64; done
for cl in 1 2 3 10 1000; do ./cmp1.sh $E/fz/$f.txt o/cl_${f}_$cl --time-limit 3000000 --space-limit 65536 --cycle-limit $cl --max-record-mb 64; done
for tr in first last both; do for sp in greedy dp both; do ./cmp1.sh $E/fz/$f.txt o/ts_${f}_${tr}_$sp --time-limit 3000000 --space-limit 65536 --triples $tr --split $sp --max-record-mb 64; done; done
for cf in 0.5 1 2; do ./cmp1.sh $E/fz/$f.txt o/cf_${f}_$cf --time-limit 3000000 --space-limit 65536 --cycle-factor $cf --max-record-mb 64; done
for rm in 1 2 3; do ./cmp1.sh $E/fz/$f.txt o/rm_${f}_$rm --time-limit 20000000 --space-limit 262144 --max-record-mb $rm; done
f=m7
for mc in 1 2 3 100; do ./cmp1.sh $E/fz/$f.txt o/mc_${f}_$mc --time-limit 3000000 --space-limit 65536 --max-candidates $mc --max-record-mb 64; done
for rm in 1 3; do ./cmp1.sh $E/fz/$f.txt o/rm_${f}_$rm --time-limit 20000000 --space-limit 262144 --max-record-mb $rm; done
for tr in last both; do ./cmp1.sh $E/fz/$f.txt o/ts_${f}_${tr}_dp --time-limit 3000000 --space-limit 65536 --triples $tr --split dp --max-record-mb 64; done
CHK=1 ./cmp1.sh $E/fz/$f.txt o/chk_$f --time-limit 20000000 --space-limit 262144 --max-record-mb 64
./cmp1.sh $E/fz/$f.txt o/s3_$f --time-limit 100000000 --space-limit 262144 --max-record-mb 512
# BB5 champion (+1 other) padded to 7 states: review_b7sim hb/ limits, base run live
H=$WORK/m3opt/review_b7sim/hb
for f in $H/*.b.tsv; do n=$(basename $f .b.tsv)
  read t s < <(head -1 $f | sed -E 's/.*time_limit=([0-9]+) space_limit=([0-9]+).*/\1 \2/')
  ./cmp1.sh $H/bb5.txt o/bb5_$n --time-limit $t --space-limit $s
done
echo T5_DONE
