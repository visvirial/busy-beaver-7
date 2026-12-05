#!/bin/bash
D=$TMPWORK/m3opt2/review_cycstep; VG=$D/../base/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$D/../base/tools/vg/usr/libexec/valgrind
for x in cur cycstep; do
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 $VG --tool=callgrind --callgrind-out-file=$D/prof/$x.cg \
    $D/bin/bouncer7.$x --threads 1 --time-limit 100000000 --space-limit 262144 --max-record-mb 512 --certs $D/prof/$x.certs $D/sets/t3_ic.in $D/prof/$x.tsv 2>/dev/null
  echo "$x $(awk "/^(summary|totals):/{print \$2; exit}" $D/prof/$x.cg)"
done
