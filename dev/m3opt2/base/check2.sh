#!/bin/bash
# check2.sh CANDIDATE_BOUNCER7 [quick|full] [SET...]
#   Exact-equivalence check of a bouncer7 candidate on the cycle-heavy corpus corpus2/ (sets in corpus2/sets.tsv) against
#   the outputs of the PRODUCTION binary (corpus2/expected/, made by tools/mkexpected2.sh with bin/bouncer7.prod =
#   60f8fd4d build, sha256 c2ecaa87...). Every column except time_s (col 20), the '# params' / header lines, and every
#   certificate line must be byte-identical (r1harness/norm.sh). Exit 0 = all PASS.
#   quick: q3_cyc + q4_cyc (~1-2 min at 1 thread); full: c3_cyc + c4_cyc (~15 min at 1 thread). Env TH = threads (default 1).
#   Resources: nice 19, systemd scope MemoryMax=16G MemorySwapMax=0. Outputs: runs/check2-<time>-<pid>/ (env OUT).
#   The round-1 corpus is checked separately with r1harness/check.sh (bpf/bouncer7 pair; '-' skips bpf).
set -uo pipefail
D=$(dirname "$(readlink -f "$0")")
CB7=$(readlink -f "$1"); MODE=${2:-quick}; shift 2 2>/dev/null || shift $#
TH=${TH:-1}
OUT=${OUT:-$D/runs/check2-$(date +%Y%m%d-%H%M%S)-$$}; mkdir -p "$OUT"
if [ $# -gt 0 ]; then SETS=("$@")
else case $MODE in
  quick) SETS=($(awk -F'\t' '!/^#/ && $4==1 {print $1}' "$D/corpus2/sets.tsv")) ;;
  full)  SETS=($(awk -F'\t' '!/^#/ && $4==0 {print $1}' "$D/corpus2/sets.tsv")) ;;
  *) echo "mode must be quick|full" >&2; exit 2 ;; esac
fi
echo "check2: b7=$CB7 mode=$MODE out=$OUT sets=${SETS[*]}"
sha256sum "$CB7" > "$OUT/binaries.sha256"
E=$D/corpus2/expected; N=$D/r1harness/norm.sh; fail=0
for s in "${SETS[@]}"; do
  args=$(awk -F'\t' -v s="$s" '$1==s{print $3}' "$D/corpus2/sets.tsv")
  [ -n "$args" ] || { echo "unknown set $s"; fail=1; continue; }
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%e %U %M" -o "$OUT/$s.time" \
    "$CB7" --threads "$TH" $args --certs "$OUT/$s.certs" "$D/corpus2/$s.in" "$OUT/$s.tsv" 2> "$OUT/$s.err"
  rc=$?; st=PASS; why=""
  if [ $rc != 0 ]; then st=FAIL; why="rc=$rc"
  elif ! cmp -s <("$N" "$OUT/$s.tsv") <("$N" "$E/$s.tsv"); then st=FAIL; why="tsv differs ($(diff <("$N" "$OUT/$s.tsv") <("$N" "$E/$s.tsv") | grep -c '^<') rows)"
  elif ! cmp -s "$OUT/$s.certs" "$E/$s.certs"; then st=FAIL; why="certs differ"; fi
  read -r w u m < "$OUT/$s.time"; read -r ew eu em < "$E/$s.time"
  printf '%-8s %s  user %8.1fs (production binary %8.1fs, ratio %.3f) maxrss %d MB %s\n' "$s" "$st" "$u" "$eu" \
    "$(awk -v a="$u" -v b="$eu" 'BEGIN{print (b>0)?a/b:0}')" $((m/1024)) "$why" | tee -a "$OUT/summary.txt"
  [ $st = PASS ] || fail=1
done
[ $fail = 0 ] && echo "ALL PASS" | tee -a "$OUT/summary.txt" || echo "SOME FAILED" | tee -a "$OUT/summary.txt"
exit $fail
