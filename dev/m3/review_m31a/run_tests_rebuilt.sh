#!/bin/bash
# Known-answer tests of bouncer7 (fast subset; every job inside a memory-capped scope).
# usage: ./run_tests.sh            (from anywhere; host_c, <= 4 threads)
set -euo pipefail
P=$WORK/tools_bb7/m3/bouncer/port
B=$WORK/tools_bb7/m3/review_m31a/b7/target_n/release/bouncer7
T=$P/tests
OUT=$WORK/tools_bb7/m3/review_m31a/tests_out; mkdir -p $OUT

scope() { systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 "$@"; }

echo "== (1) BB5 known bouncers: identical certificates to unmodified upstream (beaver bstr)"
scope "$B" --upstream "$T/bb5_known.txt" "$OUT/bb5.tsv" 2>/dev/null
python3 "$T/compare_upstream.py" "$T/bb5_known.up.tsv" "$OUT/bb5.tsv"
echo "== (1b) 200k random BB5 machines vs upstream"
scope "$B" --upstream --threads 4 "$T/rand5.txt" "$OUT/rand5.tsv" 2>/dev/null
python3 "$T/compare_upstream.py" "$T/rand5.up.tsv" "$OUT/rand5.tsv"

echo "== (3) halting machines never DECIDED"
scope "$B" --time-limit 1e7 --space-limit 65536 --max-record-mb 256 --triples both --split both --threads 4 \
  "$T/halt_bb7.txt" "$OUT/halt7.tsv" 2>/dev/null
scope "$B" --time-limit 1e7 --space-limit 32768 --max-record-mb 256 --triples both --split both --threads 4 \
  "$T/ch300.txt" "$OUT/ch300.tsv" 2>/dev/null
for f in halt7 ch300; do
  awk -F'\t' -v f=$f 'NR>2{c[$2]++} END{printf "  %s:", f; for(k in c) printf " %s=%d", k, c[k]; print ""; exit (("DECIDED" in c) ? 1 : 0)}' "$OUT/$f.tsv"
done

echo "== (4) 7-state B1 examples"
scope "$B" --time-limit 1e7 --space-limit 65536 --max-record-mb 256 --threads 4 \
  "$T/b1_100.txt" "$OUT/b1.tsv" 2>/dev/null
awk -F'\t' 'NR>2{c[$2]++} END{for(k in c) print "  " k, c[k]}' "$OUT/b1.tsv"
echo "all checks passed"
