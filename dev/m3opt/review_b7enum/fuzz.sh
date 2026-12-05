#!/bin/bash
cd $WORK/m3opt/review_b7enum
for f in msmall m7; do
 if [ $f = msmall ]; then TT="1 2 3 7 100 1000 1001 20000 250000 3000000"; SS="1 2 3 8 64 65 1024 4096 262144"; else TT="1 1000 250000 3000000"; SS="2 64 1024 65536"; fi
 for t in $TT; do
  for s in $SS; do
   ./cmp1.sh fz/$f.txt fz/g_${f}_${t}_$s --time-limit $t --space-limit $s
  done
 done
 for mc in 1 2 3 7 100; do ./cmp1.sh fz/$f.txt fz/mc_${f}_$mc --time-limit 3000000 --space-limit 65536 --max-candidates $mc; done
 for cl in 1 2 3 10 100 1000 5000 77777; do ./cmp1.sh fz/$f.txt fz/cl_${f}_$cl --time-limit 3000000 --space-limit 65536 --cycle-limit $cl; done
 for tr in first last both; do for sp in greedy dp both; do ./cmp1.sh fz/$f.txt fz/ts_${f}_${tr}_$sp --time-limit 3000000 --space-limit 65536 --triples $tr --split $sp; done; done
 for cf in 0.5 1 1.0001 2; do ./cmp1.sh fz/$f.txt fz/cf_${f}_$cf --time-limit 3000000 --space-limit 65536 --cycle-factor $cf; done
 for rm in 1 2 3; do ./cmp1.sh fz/$f.txt fz/rm_${f}_$rm --time-limit 20000000 --space-limit 262144 --max-record-mb $rm; done
 CHK=1 ./cmp1.sh fz/$f.txt fz/chk_${f} --time-limit 20000000 --space-limit 262144 --max-record-mb 64
 ./cmp1.sh fz/$f.txt fz/s3_${f} --time-limit 100000000 --space-limit 262144 --max-record-mb 512
done
echo FUZZ_DONE
