#!/bin/bash
# fuzz.sh: small-limit grid on fz/m1.txt (400 machines), then record-memory combos
cd $WORK/m3opt/review_b7sim
for t in 1 2 499 500 501 502 999 1000 1001 5003 77777 250000 1000000; do
 for s in 1 2 3 8 9 16 17 24 25 64 65 100 513 1024 4097; do
  ./cmp1.sh fz/m1.txt fz/g_${t}_${s} --time-limit $t --space-limit $s
 done
done
./cmp1.sh fz/m1.txt fz/rm1 --time-limit 3000000 --space-limit 65536 --max-record-mb 1
./cmp1.sh fz/m1.txt fz/rm2 --time-limit 20000000 --space-limit 262144 --max-record-mb 1
./cmp1.sh fz/m1.txt fz/rm3 --time-limit 20000000 --space-limit 262143 --max-record-mb 3
./cmp1.sh fz/m1.txt fz/rm4 --time-limit 10000001 --space-limit 4095 --max-record-mb 1 --max-candidates 100
echo FUZZ_DONE
./cmp1.sh fz/m1.txt fz/r0 --time-limit 2816506 --space-limit 262144 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r1 --time-limit 4595304 --space-limit 262144 --max-record-mb 8
./cmp1.sh fz/m1.txt fz/r2 --time-limit 1901018 --space-limit 4448 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r3 --time-limit 685989 --space-limit 4467 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r4 --time-limit 4843369 --space-limit 262143 --max-record-mb 8
./cmp1.sh fz/m1.txt fz/r5 --time-limit 4990532 --space-limit 6456 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r6 --time-limit 1954568 --space-limit 262143 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r7 --time-limit 3615993 --space-limit 262144 --max-record-mb 8
./cmp1.sh fz/m1.txt fz/r8 --time-limit 2687733 --space-limit 262143 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r9 --time-limit 917306 --space-limit 262144 --max-record-mb 8
./cmp1.sh fz/m1.txt fz/r10 --time-limit 1827706 --space-limit 6887 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r11 --time-limit 4005751 --space-limit 1048576 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r12 --time-limit 1607992 --space-limit 1048576 --max-record-mb 8
./cmp1.sh fz/m1.txt fz/r13 --time-limit 4253337 --space-limit 7085 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r14 --time-limit 714053 --space-limit 6193 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r15 --time-limit 2969372 --space-limit 7914 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r16 --time-limit 428894 --space-limit 1048576 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r17 --time-limit 3037509 --space-limit 6471 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r18 --time-limit 885140 --space-limit 262144 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r19 --time-limit 2697174 --space-limit 5263 --max-record-mb 8
./cmp1.sh fz/m1.txt fz/r20 --time-limit 3010891 --space-limit 7944 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r21 --time-limit 1509691 --space-limit 262144 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r22 --time-limit 2511153 --space-limit 262143 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r23 --time-limit 3379523 --space-limit 262143 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r24 --time-limit 3469236 --space-limit 262143 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r25 --time-limit 4715576 --space-limit 6988 --max-record-mb 2
./cmp1.sh fz/m1.txt fz/r26 --time-limit 3291372 --space-limit 262144 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r27 --time-limit 1369182 --space-limit 262143 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r28 --time-limit 4168162 --space-limit 1048576 --max-record-mb 512
./cmp1.sh fz/m1.txt fz/r29 --time-limit 1322022 --space-limit 1048576 --max-record-mb 8
echo FUZZ2_DONE
