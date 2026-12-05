#!/bin/bash
# abbench.sh A_BPF A_B7 B_BPF B_B7 [REPEATS] [--alt] [--icount] [--parts "b7s3 b7s4 bpfs3 bpfs4"]
#   A/B timing of two (bpf, bouncer7) pairs on the fixed bench subsets bench/*.in (production settings).
#   Default ("pair") mode: in every repeat each part runs A and B at the same time (1 thread each = 2 threads total),
#   so both see the same machine load; --alt runs them one after the other instead, alternating which goes first.
#   Metric: user+sys CPU seconds (/usr/bin/time).  Per part: the median over repeats of B/A, plus the min times.
#   Overall: ratios weighted by production core-s per shard (S3: bpf 594, bouncer7 10,511; S4: bpf 1,253, bouncer7 12,840).
#   --icount: also instruction counts (valgrind callgrind, deterministic) on the small bench/ic_*.in subsets (~10-20 min).
#   Pass '-' for a tool to skip its parts.  Also checks that A and B outputs agree (timing columns ignored).
#   Resources: nice 19, systemd scope MemoryMax=8G MemorySwapMax=0, 2 threads.  Output: runs/ab-<time>-<pid>/ (env OUT).
#   Cost: ~2 min wall per repeat (all parts).
set -uo pipefail
D=$(dirname "$(readlink -f "$0")")
ABPF=$1; AB7=$2; BBPF=$3; BB7=$4; shift 4
REP=3; ALT=0; IC=0; PARTS="b7s3 b7s4 bpfs3 bpfs4"
while [ $# -gt 0 ]; do case $1 in
  --alt) ALT=1 ;; --icount) IC=1 ;; --parts) PARTS=$2; shift ;; *) REP=$1 ;; esac; shift; done
for v in ABPF AB7 BBPF BB7; do [ "${!v}" = - ] || printf -v $v '%s' "$(readlink -f "${!v}")"; done
OUT=${OUT:-$D/runs/ab-$(date +%Y%m%d-%H%M%S)-$$}; mkdir -p "$OUT"
S3L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048"
cmdline() {  # cmdline TOOLBIN PART INPUT OUTPFX
  case $2 in
    b7s3|ic_b7s3) echo "$1 --threads 1 $S3L --certs $4.certs $3 $4.tsv" ;;
    b7s4|ic_b7s4) echo "$1 --threads 1 $S4L --max-candidates 100 --certs $4.certs $3 $4.tsv" ;;
    bpfs3|ic_bpfs3) echo "$1 --first --threads 1 $S3L $3 $4.tsv" ;;
    bpfs4|ic_bpfs4) echo "$1 --first --threads 1 $S4L $3 $4.tsv" ;;
  esac
}
bins() { case $1 in *b7*) echo "$AB7 $BB7" ;; *) echo "$ABPF $BBPF" ;; esac; }
scope() { systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 "$@"; }
echo "abbench: A=($ABPF, $AB7) B=($BBPF, $BB7) repeats=$REP mode=$([ $ALT = 1 ] && echo alt || echo pair) out=$OUT" | tee "$OUT/summary.txt"
: > "$OUT/times.tsv"
for r in $(seq 1 "$REP"); do
  for p in $PARTS; do
    read -r XA XB <<<"$(bins $p)"; [ "$XA" = - ] || [ "$XB" = - ] && continue
    ca=$(cmdline "$XA" $p "$D/bench/$p.in" "$OUT/A.$p.$r"); cb=$(cmdline "$XB" $p "$D/bench/$p.in" "$OUT/B.$p.$r")
    ta="/usr/bin/time -f %e,%U,%S -o $OUT/A.$p.$r.time"; tb="/usr/bin/time -f %e,%U,%S -o $OUT/B.$p.$r.time"
    if [ $ALT = 1 ]; then
      if [ $((r % 2)) = 1 ]; then scope $ta $ca 2>/dev/null; scope $tb $cb 2>/dev/null
      else scope $tb $cb 2>/dev/null; scope $ta $ca 2>/dev/null; fi
    else
      scope bash -c "$ta $ca 2>/dev/null & $tb $cb 2>/dev/null & wait"
    fi
    for s in A B; do printf '%s\t%s\t%s\t%s\n' $r $p $s "$(tr , "\t" < $OUT/$s.$p.$r.time)" >> "$OUT/times.tsv"; done
    if ! cmp -s <("$D/norm.sh" $OUT/A.$p.$r.tsv) <("$D/norm.sh" $OUT/B.$p.$r.tsv) || \
       { [ -e $OUT/A.$p.$r.certs ] && ! cmp -s $OUT/A.$p.$r.certs $OUT/B.$p.$r.certs; }; then
      echo "WARNING: A and B outputs differ on $p (rep $r)" | tee -a "$OUT/summary.txt"; fi
    [ $r = 1 ] || rm -f $OUT/[AB].$p.$r.tsv $OUT/[AB].$p.$r.certs
  done
done
python3 - "$OUT/times.tsv" <<'PY' | tee -a "$OUT/summary.txt"
import sys, statistics as st
W = {'b7s3': 10511, 'b7s4': 12840, 'bpfs3': 594, 'bpfs4': 1253}
t = {}
for l in open(sys.argv[1]):
    r, p, s, wall, u, sy = l.split('\t')
    t.setdefault(p, {}).setdefault(r, {})[s] = float(u) + float(sy)
num = den = 0
print('part     A_min_s   B_min_s   median(B/A)  ratios')
for p, d in t.items():
    rs = [v['B'] / v['A'] for v in d.values() if 'A' in v and 'B' in v and v['A'] > 0]
    m = st.median(rs)
    print(f'{p:7s} {min(v["A"] for v in d.values()):9.2f} {min(v["B"] for v in d.values()):9.2f}   {m:9.4f}   ' + ' '.join(f'{x:.3f}' for x in rs))
    num += W[p] * m; den += W[p]
if den: print(f'production-weighted B/A (over parts run) = {num/den:.4f}')
PY
if [ $IC = 1 ]; then
  VG=$D/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$D/tools/vg/usr/libexec/valgrind
  echo "instruction counts (callgrind Ir):" | tee -a "$OUT/summary.txt"
  for p in $PARTS; do
    q=ic_$p; read -r XA XB <<<"$(bins $p)"; [ "$XA" = - ] || [ "$XB" = - ] && continue
    ca=$(cmdline "$XA" $q "$D/bench/$q.in" "$OUT/icA.$q"); cb=$(cmdline "$XB" $q "$D/bench/$q.in" "$OUT/icB.$q")
    scope bash -c "$VG --tool=callgrind --callgrind-out-file=$OUT/icA.$q.cg $ca 2>/dev/null & $VG --tool=callgrind --callgrind-out-file=$OUT/icB.$q.cg $cb 2>/dev/null & wait"
    ia=$(awk '/^(summary|totals):/{print $2; exit}' $OUT/icA.$q.cg); ib=$(awk '/^(summary|totals):/{print $2; exit}' $OUT/icB.$q.cg)
    printf '%-9s A %14s  B %14s  B/A %.4f\n' $q "$ia" "$ib" "$(awk -v a=$ia -v b=$ib 'BEGIN{print b/a}')" | tee -a "$OUT/summary.txt"
  done
fi
