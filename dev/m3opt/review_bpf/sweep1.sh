#!/bin/bash
cd $WORK/m3opt/review_bpf
i=0
for cfg in \
 "--time-limit 1 --space-limit 1024" "--time-limit 2 --space-limit 1024" "--time-limit 9 --space-limit 16" \
 "--time-limit 1000 --space-limit 8" "--time-limit 1000 --space-limit 9" "--time-limit 5000 --space-limit 1" "--time-limit 5000 --space-limit 2" \
 "--time-limit 20000 --space-limit 15" "--time-limit 20000 --space-limit 17" "--time-limit 50000 --space-limit 63" "--time-limit 50000 --space-limit 65" \
 "--time-limit 100000 --space-limit 127" "--time-limit 100000 --space-limit 129" "--time-limit 200000 --space-limit 255" "--time-limit 200000 --space-limit 257" \
 "--time-limit 250000 --space-limit 1024" "--first --time-limit 250000 --space-limit 1024" "--time-limit 300001 --space-limit 513" \
 "--time-limit 1000003 --space-limit 4096 --max-record-mb 1" "--time-limit 1048576 --space-limit 2048" "--time-limit 1048577 --space-limit 2049" \
 "--time-limit 4000037 --space-limit 65536" "--check --time-limit 100000 --space-limit 1000" "--nomacro --time-limit 100000 --space-limit 1000" \
 "--first --check --time-limit 300000 --space-limit 777" \
 ; do
  i=$((i+1)); T=$(( (i % 2) + 1 ))
  ./cmp.sh sw1_${i}_rand "$cfg" in/rall.in $T
  ./cmp.sh sw1_${i}_real "$cfg" in/real1500.in $T
done
