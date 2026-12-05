#!/bin/bash
# ab.sh A B REPEATS SET[:3|4]... : interleaved A/B timing, 1 thread, sequential, order alternating per repeat
#   (A first on odd repeats). user+sys CPU s; median over repeats of B/A per set. Also checks A/B outputs agree.
set -u
D=$TMPWORK/m3opt2/review_cycshift; A=$(readlink -f "$1"); B=$(readlink -f "$2"); REP=$3; shift 3
OUT=${OUT:-$D/runs/ab-$(date +%H%M%S)}; mkdir -p "$OUT"; : > "$OUT/times.tsv"
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
run() { # X set stage r
  local X=$1 s=$2 st=$3 r=$4 L; [ $st = 3 ] && L=$S3 || L=$S4
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%U %S" -o $OUT/$X.$s.$r.time \
    ${!X} --threads 1 $L --certs $OUT/$X.$s.$r.certs $D/sets/$s.in $OUT/$X.$s.$r.tsv 2>/dev/null
  echo -e "$r\t$s\t$X\t$(cat $OUT/$X.$s.$r.time)" >> $OUT/times.tsv
}
for r in $(seq 1 $REP); do for ss in "$@"; do s=${ss%:*}; st=${ss#*:}; [ "$st" = "$ss" ] && st=3
  if [ $((r % 2)) = 1 ]; then run A $s $st $r; run B $s $st $r; else run B $s $st $r; run A $s $st $r; fi
  cmp -s <(grep -v '^#' $OUT/A.$s.$r.tsv | cut -f1-19) <(grep -v '^#' $OUT/B.$s.$r.tsv | cut -f1-19) && cmp -s $OUT/A.$s.$r.certs $OUT/B.$s.$r.certs \
    || echo "WARNING A/B differ $s $r"
done; done
python3 - $OUT/times.tsv <<'PY'
import sys, statistics as st
t = {}
for l in open(sys.argv[1]):
    r, s, x, u, sy = l.split(); t.setdefault(s, {}).setdefault(r, {})[x] = float(u) + float(sy)
for s, d in t.items():
    rs = [v['B'] / v['A'] for v in d.values() if len(v) == 2]
    print(f'{s:8s} A_med {st.median(v["A"] for v in d.values()):8.2f}  B_med {st.median(v["B"] for v in d.values() if "B" in v):8.2f}  median(B/A) {st.median(rs):.4f}  ' + ' '.join(f'{x:.3f}' for x in rs))
PY
