#!/bin/bash
# check.sh CANDIDATE_BPF CANDIDATE_BOUNCER7 [quick|full] [SET...]
#   Exact-equivalence check of candidate binaries against the baseline outputs in corpus/expected/.
#   Every output column except the timing columns (bpf: t_sim, t_enum[, t_forward]; bouncer7: time_s), the
#   '# params' / header lines, and every certificate line must be byte-identical.  Exit 0 = all PASS.
#   quick: corpus sets with level 1 or 2 in corpus/sets.tsv (~5-10 min wall at 2 threads)
#   full : level 0 and 2 (~1 h wall at 2 threads; the quick sets are subsets of the full ones)
#   Explicit SET names override the level selection.  Pass '-' as a binary to skip that tool's sets.
#   Resources: 2 threads, nice 19, systemd scope MemoryMax=16G MemorySwapMax=0.  Outputs in runs/check-<time>-<pid>/
#   (env OUT=dir to override).  stderr of each run in OUT/SET.err.
set -uo pipefail
D=$(dirname "$(readlink -f "$0")")
CBPF=$1; CB7=$2; MODE=${3:-quick}; shift 3 2>/dev/null || shift $#
[ "$CBPF" = - ] || CBPF=$(readlink -f "$CBPF"); [ "$CB7" = - ] || CB7=$(readlink -f "$CB7")
OUT=${OUT:-$D/runs/check-$(date +%Y%m%d-%H%M%S)-$$}
mkdir -p "$OUT"
if [ $# -gt 0 ]; then SETS=("$@")
else
  case $MODE in
    quick) SETS=($(awk -F'\t' '!/^#/ && ($4==1||$4==2) {print $1}' "$D/corpus/sets.tsv")) ;;
    full)  SETS=($(awk -F'\t' '!/^#/ && ($4==0||$4==2) {print $1}' "$D/corpus/sets.tsv")) ;;
    *) echo "mode must be quick|full" >&2; exit 2 ;;
  esac
fi
echo "check: bpf=$CBPF b7=$CB7 mode=$MODE out=$OUT sets=${SETS[*]}"
[ "$CBPF" = - ] || sha256sum "$CBPF" > "$OUT/binaries.sha256"; [ "$CB7" = - ] || sha256sum "$CB7" >> "$OUT/binaries.sha256"
fail=0
for s in "${SETS[@]}"; do
  tool=$(awk -F'\t' -v s="$s" '$1==s{print $2}' "$D/corpus/sets.tsv")
  if [ "$tool" = bpf ] && [ "$CBPF" = - ]; then continue; fi
  if [ "$tool" = b7 ] && [ "$CB7" = - ]; then continue; fi
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 "$D/runset.sh" "$CBPF" "$CB7" "$s" "$OUT" "${TH:-2}"
  rc=$?
  E=$D/corpus/expected
  st=PASS; why=""
  if [ $rc != 0 ]; then st=FAIL; why="rc=$rc"
  elif ! cmp -s <("$D/norm.sh" "$OUT/$s.tsv") <("$D/norm.sh" "$E/$s.tsv"); then
    st=FAIL; why="tsv differs ($(diff <("$D/norm.sh" "$OUT/$s.tsv") <("$D/norm.sh" "$E/$s.tsv") | grep -c '^<') rows)"
  elif [ "$tool" = b7 ] && ! cmp -s "$OUT/$s.certs" "$E/$s.certs"; then st=FAIL; why="certs differ"
  fi
  read -r w u m < "$OUT/$s.time"; read -r ew eu em < "$E/$s.time"
  printf '%-14s %-4s %s  user %8.1fs (baseline %8.1fs, ratio %.3f) maxrss %d MB %s\n' "$s" "$tool" "$st" "$u" "$eu" \
    "$(awk -v a="$u" -v b="$eu" 'BEGIN{print (b>0)?a/b:0}')" $((m/1024)) "$why" | tee -a "$OUT/summary.txt"
  [ $st = PASS ] || fail=1
done
if [ $fail = 0 ]; then echo "ALL PASS" | tee -a "$OUT/summary.txt"; else echo "SOME FAILED (diff with: diff <($D/norm.sh $OUT/SET.tsv) <($D/norm.sh $D/corpus/expected/SET.tsv))" | tee -a "$OUT/summary.txt"; fi
exit $fail
