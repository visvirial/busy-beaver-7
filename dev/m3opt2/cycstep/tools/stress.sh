#!/bin/bash
# stress.sh NEW_B7 REF_B7 : differential test of the byte-tape cycle check against a reference build (a742cf7c) on an
#   option grid that moves the cycle-limit boundaries (macro/single-step switch at limit - 500, limit hits inside
#   shift rules and plain runs), cycle factors, triples x split, and small time/space limits.
#   Every column except time_s and every certificate line must agree. Threads: env TH (default 2).
set -u
D=$TMPWORK/m3opt2/cycstep; B=$TMPWORK/m3opt2/base
NEW=$(readlink -f "$1"); REF=$(readlink -f "$2"); TH=${TH:-2}
OUT=${OUT:-$D/runs/stress-$(date +%Y%m%d-%H%M%S)}; mkdir -p "$OUT"; N=$B/r1harness/norm.sh
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
fail=0; k=0
run() { # name input args...
  local name=$1 in=$2; shift 2; k=$((k+1))
  for x in NEW REF; do
    systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 "${!x}" --threads $TH "$@" \
      --certs "$OUT/$name.$x.certs" "$in" "$OUT/$name.$x.tsv" 2>/dev/null || echo "rc!=0 $x $name"
  done
  if cmp -s <($N "$OUT/$name.NEW.tsv") <($N "$OUT/$name.REF.tsv") && cmp -s "$OUT/$name.NEW.certs" "$OUT/$name.REF.certs"; then
    echo "PASS $name rows=$(grep -vc '^#\|^tm' "$OUT/$name.NEW.tsv") certs=$(wc -l < "$OUT/$name.NEW.certs") $*"
    rm -f "$OUT/$name".*.tsv "$OUT/$name".*.certs
  else echo "FAIL $name $*"; fail=1; fi
}
Q3=$B/corpus2/q3_cyc.in; Q4=$B/corpus2/q4_cyc.in; EM=$B/r1harness/corpus/e_mid_b7.in; Q3B=$B/r1harness/corpus/q3_b7.in
for c in 4 10 100 499 500 501 502 999 1000 1001 5003 20011 77777 250000 1000003 10000019; do
  run q3_c$c $Q3 $S3 --cycle-limit $c
  run q3b_c$c $Q3B $S3 --cycle-limit $c
done
for c in 1000 77777 1000003; do run q4_c$c $Q4 $S4 --cycle-limit $c; done
for f in 0.01 0.1 0.5 1 2; do run q3_f$f $Q3 $S3 --cycle-factor $f; run q4_f$f $Q4 $S4 --cycle-factor $f; done
for tr in first last both; do for sp in greedy dp both; do
  run q3_${tr}_$sp $Q3 $S3 --triples $tr --split $sp
done; done
run q3_mc5 $Q3 $S3 --max-candidates 5
for t in 499 500 1001 77777 250000 1000000; do for s in 64 513 4097; do run em_${t}_$s $EM --time-limit $t --space-limit $s; done; done
echo "runs=$k"; [ $fail = 0 ] && echo "STRESS ALL PASS" || echo "STRESS SOME FAILED"
