#!/bin/bash
cd $WORK/m3opt/review_b7enum
./cmp1.sh in/s4x.in fz/s4x --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100
CHK=1 ./cmp1.sh fz/m7.txt fz/chk_m7 --time-limit 20000000 --space-limit 262144 --max-record-mb 64
./cmp1.sh fz/m7.txt fz/s3_m7 --time-limit 100000000 --space-limit 262144 --max-record-mb 512
for mc in 1 2 3 100; do ./cmp1.sh fz/m7.txt fz/mc_m7_$mc --time-limit 3000000 --space-limit 65536 --max-candidates $mc; done
for cl in 1 2 10 1000 77777; do ./cmp1.sh fz/m7.txt fz/cl_m7_$cl --time-limit 3000000 --space-limit 65536 --cycle-limit $cl; done
for tr in last both; do for sp in dp both; do ./cmp1.sh fz/m7.txt fz/ts_m7_${tr}_$sp --time-limit 3000000 --space-limit 65536 --triples $tr --split $sp; done; done
./cmp1.sh fz/m7.txt fz/cf_m7_1 --time-limit 3000000 --space-limit 65536 --cycle-factor 1
for t in 1 1000 250000; do ./cmp1.sh fz/m7.txt fz/g_m7_${t}_64 --time-limit $t --space-limit 64; done
echo RUN2_DONE
