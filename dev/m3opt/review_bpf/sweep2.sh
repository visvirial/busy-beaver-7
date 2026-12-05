#!/bin/bash
# dense time-limit sweep on 60 real machines (bouncers + counter-like)
cd $WORK/m3opt/review_bpf
for tl in $(seq 3000000 3000149) $(python3 -c "import random;r=random.Random(5);print(' '.join(str(r.randrange(10**5,6*10**7)) for _ in range(30)))") 1048576 1048577 2097152 33554432 33554433 67108864 67108865; do
  ./cmp.sh tl_$tl "--time-limit $tl --space-limit 262144 --max-record-mb 512" in/tl60.in 1 > /dev/null
done
grep -c "^tl_.*SAME" results.tsv; grep "^tl_.*DIFF" results.tsv
