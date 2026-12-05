#!/bin/bash
# post_ext.sh: post-process the M2-ext long halting search (2^34 steps).
#  1. gather finished chunks: Vast (out/<instance>/chunk_*.tsv) + host_a ($B/ext/host_a/chunks, copied to out/host_a/)
#  2. status counts over all finished machines, HALT rows -> in_ext.tsv (tm, claimed steps, source)
#  3. exact re-simulation + public-list / wiki check of the halters (../halters/rerun_halters.sh with IN_ONLY)
#  4. summary.txt: halter rate in the sample with Wilson 95% CI, by step range, extrapolated to the M2 UNKNOWN total
# usage (host_c): bash tools_bb7/m2/ext/post_ext.sh [OUTDIR]   (default ext/post_<date>)
set -euo pipefail; export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd); B=$SCRATCH/bb7m2
OUT=${1:-$HERE/post_$(date +%Y%m%d_%H%M)}; mkdir -p "$OUT" "$HERE/out/host_a"
ssh -n host_a "cd $B/ext/host_a/chunks 2>/dev/null && tar -cf - --exclude='*.tmp' . 2>/dev/null" | tar -C "$HERE/out/host_a" -xf - 2>/dev/null || true
: > "$OUT/rows.tsv"
for f in "$HERE"/out/*/chunk_*.tsv; do [ -e "$f" ] || continue; src=$(basename "$(dirname "$f")")
  awk -F'\t' -v s="ext:$src" '{print $1"\t"$2"\t"$3"\t"s}' "$f" >> "$OUT/rows.tsv"; done
cut -f2 "$OUT/rows.tsv" | sort | uniq -c > "$OUT/status_counts.txt"
awk -F'\t' '$2=="HALT"{print $1"\t"$3"\t"$4}' "$OUT/rows.tsv" | sort -u > "$OUT/in_ext.tsv"
N=$(wc -l < "$OUT/rows.tsv"); NH=$(wc -l < "$OUT/in_ext.tsv")
echo "machines finished $N, HALT rows $NH" | tee "$OUT/run.log"
[ "$NH" -gt 0 ] && IN_ONLY="$OUT/in_ext.tsv" NJ=${NJ:-8} bash "$HERE/../halters/rerun_halters.sh" "$OUT/check" 2>&1 | tee -a "$OUT/run.log"
UNK=$(ssh -n host_a "grep -oE 'UNKNOWN [0-9]+' $B/ALL_DONE 2>/dev/null | cut -d\" \" -f2" || true)
python3 -I - "$OUT" "$N" "${UNK:-}" > "$OUT/summary.txt" <<'PY'
import sys, math, os
out, n, unk = sys.argv[1], int(sys.argv[2]), sys.argv[3]
def wilson(k, n, z=1.96):
    if n == 0: return (0, 0)
    p = k / n; d = 1 + z*z/n; c = p + z*z/(2*n); h = z*math.sqrt(p*(1-p)/n + z*z/(4*n*n)); return ((c-h)/d, (c+h)/d)
rows = [l.rstrip('\n').split('\t') for l in open(os.path.join(out, 'in_ext.tsv')) if l.strip()]
chk = os.path.join(out, 'check', 'halters.tsv'); ok = None
if os.path.exists(chk):
    L = [l.rstrip('\n').split('\t') for l in open(chk)][1:]
    ok = sum(1 for r in L if r[10] == 'ok'); known = sum(1 for r in L if r[14] == 'yes')
print(f'M2-ext long halting search: {n} machines finished (random sample of M2 UNKNOWN, 2^30 < steps <= 2^34)')
k = len(rows); lo, hi = wilson(k, n)
print(f'halters: {k}  rate {k/max(n,1)*100:.4f}%  95% CI [{lo*100:.4f}, {hi*100:.4f}]%')
if ok is not None: print(f'exact re-simulation: step_check ok {ok}/{len(L)}; known in public lists/wiki: {known}')
if unk:
    U = int(unk); print(f'extrapolated to the {U:,} M2 UNKNOWN machines: {k/max(n,1)*U:,.0f}  [{lo*U:,.0f} - {hi*U:,.0f}]')
bins = [(2**30, 2e9), (2e9, 4e9), (4e9, 8e9), (8e9, 2**34)]
for a, b in bins:
    c = sum(1 for r in rows if a < int(r[1]) <= b); print(f'  steps ({a:.2e}, {b:.2e}]: {c}')
PY
cat "$OUT/summary.txt"
