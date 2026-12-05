#!/bin/bash
# abcyc.sh A_B7 B_B7 REPEATS [INPUT] -- pair-mode A/B (1 thread each, concurrently) of bouncer7 S3 on bench/b7s3cyc.in
set -uo pipefail
D=$(dirname "$(readlink -f "$0")"); A=$(readlink -f $1); B=$(readlink -f $2); R=${3:-2}; IN=$(readlink -f ${4:-$D/bench/b7s3cyc.in})
OUT=${OUT:-$D/runs/abcyc-$(date +%Y%m%d-%H%M%S)}; mkdir -p $OUT
S3L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
for r in $(seq 1 $R); do
  systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 bash -c \
   "/usr/bin/time -f %e,%U,%S -o $OUT/A.$r.time $A --threads 1 $S3L --certs $OUT/A.$r.certs $IN $OUT/A.$r.tsv 2>/dev/null & /usr/bin/time -f %e,%U,%S -o $OUT/B.$r.time $B --threads 1 $S3L --certs $OUT/B.$r.certs $IN $OUT/B.$r.tsv 2>/dev/null & wait"
  cmp -s <($D/../base/norm.sh $OUT/A.$r.tsv) <($D/../base/norm.sh $OUT/B.$r.tsv) && cmp -s $OUT/A.$r.certs $OUT/B.$r.certs || echo "WARNING outputs differ rep $r"
  a=$(awk -F, '{print $2+$3}' $OUT/A.$r.time); b=$(awk -F, '{print $2+$3}' $OUT/B.$r.time)
  echo "rep $r A ${a}s B ${b}s B/A $(awk -v a=$a -v b=$b 'BEGIN{printf "%.4f", b/a}')"
  paste <(awk -F'\t' 'NR>2{print $20}' $OUT/A.$r.tsv) <(awk -F'\t' 'NR>2{print $20}' $OUT/B.$r.tsv) | awk '{printf "   %s %s %.3f\n", $1, $2, $2/$1}'
done
