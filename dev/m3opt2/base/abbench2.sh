#!/bin/bash
# abbench2.sh A_B7 B_B7 [REPEATS] [--alt] [--icount] [--parts "cycS3 cycS4 uniS3 uniS4"]
#   A/B timing of two bouncer7 binaries on bench2/*.in with production settings (S3 / S4 incl. --max-candidates 100).
#   pair mode (default): each repeat runs A and B of a part concurrently (2 threads, same load); --alt: sequentially,
#   alternating which goes first (1 thread). Metric user+sys CPU s; per part median over repeats of B/A.
#   Production-weighted ratio: weights = estimated core-h of the round-1 version in the full run (bench2/weights.tsv):
#   cycS3 231.8 (S3 strata dominated by the cycle check), uniS3 116.3, cycS4 18.1, uniS4 91.4.
#   --icount: callgrind instruction counts on bench2/icS3.in, icS4.in (deterministic; ~15 min per binary at 1 thread).
#   Checks that A and B outputs agree (timing column ignored). nice 19, scope MemoryMax=16G MemorySwapMax=0.
#   Output runs/ab2-<time>-<pid>/ (env OUT). Cost per repeat: ~260 s CPU per binary (cycS3 170 s dominates).
set -uo pipefail
D=$(dirname "$(readlink -f "$0")")
A=$(readlink -f "$1"); B=$(readlink -f "$2"); shift 2
REP=3; ALT=0; IC=0; PARTS="cycS3 cycS4 uniS3 uniS4"
while [ $# -gt 0 ]; do case $1 in --alt) ALT=1 ;; --icount) IC=1 ;; --parts) PARTS=$2; shift ;; *) REP=$1 ;; esac; shift; done
OUT=${OUT:-$D/runs/ab2-$(date +%Y%m%d-%H%M%S)-$$}; mkdir -p "$OUT"
S3L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
N=$D/r1harness/norm.sh
cmdline() { case $2 in *S3) echo "$1 --threads 1 $S3L --certs $4.certs $3 $4.tsv" ;; *S4) echo "$1 --threads 1 $S4L --certs $4.certs $3 $4.tsv" ;; esac; }
scope() { systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 "$@"; }
echo "abbench2: A=$A B=$B repeats=$REP mode=$([ $ALT = 1 ] && echo alt || echo pair) out=$OUT" | tee "$OUT/summary.txt"
sha256sum "$A" "$B" >> "$OUT/summary.txt"; : > "$OUT/times.tsv"
for r in $(seq 1 "$REP"); do
  for p in $PARTS; do
    ca=$(cmdline "$A" $p "$D/bench2/$p.in" "$OUT/A.$p.$r"); cb=$(cmdline "$B" $p "$D/bench2/$p.in" "$OUT/B.$p.$r")
    ta="/usr/bin/time -f %e,%U,%S -o $OUT/A.$p.$r.time"; tb="/usr/bin/time -f %e,%U,%S -o $OUT/B.$p.$r.time"
    if [ $ALT = 1 ]; then
      if [ $((r % 2)) = 1 ]; then scope $ta $ca 2>/dev/null; scope $tb $cb 2>/dev/null
      else scope $tb $cb 2>/dev/null; scope $ta $ca 2>/dev/null; fi
    else scope bash -c "$ta $ca 2>/dev/null & $tb $cb 2>/dev/null & wait"; fi
    for s in A B; do printf '%s\t%s\t%s\t%s\n' $r $p $s "$(tr , "\t" < $OUT/$s.$p.$r.time)" >> "$OUT/times.tsv"; done
    if ! cmp -s <($N $OUT/A.$p.$r.tsv) <($N $OUT/B.$p.$r.tsv) || ! cmp -s $OUT/A.$p.$r.certs $OUT/B.$p.$r.certs; then
      echo "WARNING: A and B outputs differ on $p (rep $r)" | tee -a "$OUT/summary.txt"; fi
    [ $r = 1 ] || rm -f $OUT/[AB].$p.$r.tsv $OUT/[AB].$p.$r.certs
  done
done
python3 - "$OUT/times.tsv" <<'PY' | tee -a "$OUT/summary.txt"
import sys, statistics as st
W = {'cycS3': 231.8, 'uniS3': 116.3, 'cycS4': 18.1, 'uniS4': 91.4}
t = {}
for l in open(sys.argv[1]):
    r, p, s, wall, u, sy = l.split('\t'); t.setdefault(p, {}).setdefault(r, {})[s] = float(u) + float(sy)
num = den = 0
print('part     A_min_s   B_min_s   median(B/A)  ratios')
for p, d in t.items():
    rs = [v['B'] / v['A'] for v in d.values() if 'A' in v and 'B' in v and v['A'] > 0]; m = st.median(rs)
    print(f'{p:7s} {min(v["A"] for v in d.values()):9.2f} {min(v["B"] for v in d.values()):9.2f}   {m:9.4f}   ' + ' '.join(f'{x:.3f}' for x in rs))
    num += W[p] * m; den += W[p]
if den: print(f'production-weighted B/A (over parts run) = {num/den:.4f}')
PY
if [ $IC = 1 ]; then
  VG=$D/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$D/tools/vg/usr/libexec/valgrind
  for q in icS3 icS4; do
    for s in A B; do X=${!s}; c=$(cmdline "$X" $q "$D/bench2/$q.in" "$OUT/ic$s.$q")
      scope $VG --tool=callgrind --callgrind-out-file=$OUT/ic$s.$q.cg $c 2>/dev/null; done
    ia=$(awk '/^(summary|totals):/{print $2; exit}' $OUT/icA.$q.cg); ib=$(awk '/^(summary|totals):/{print $2; exit}' $OUT/icB.$q.cg)
    printf '%-6s A %14s  B %14s  B/A %.4f\n' $q "$ia" "$ib" "$(awk -v a=$ia -v b=$ib 'BEGIN{print b/a}')" | tee -a "$OUT/summary.txt"
  done
fi
