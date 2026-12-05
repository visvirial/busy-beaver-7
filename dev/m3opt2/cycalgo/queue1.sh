#!/bin/bash
# queue1.sh BIN: equivalence checks + memo self-verification + A/B for one candidate (host_a, 1 thread, sequential)
set -uo pipefail
C=$TMPWORK/m3opt2/cycalgo; B=$TMPWORK/m3opt2/base
X=$(readlink -f "$1"); n=$(basename "$X")
cd $B
echo "== $(date +%T) check2 full"; OUT=$C/runs/check2-full-$n ./check2.sh "$X" full 2>&1 | tail -3
echo "== $(date +%T) r1 check full (b7 sets)"; TH=1 OUT=$C/runs/check-full-$n r1harness/check.sh - "$X" full 2>&1 | tail -7
echo "== $(date +%T) MEMOCHECK"
V=$C/runs/memocheck-$n; mkdir -p $V
run() { # set args input
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 env BOUNCER7_MEMOCHECK=1 $EXTRA "$X" --threads 1 $2 --certs $V/$1.certs "$3" $V/$1.tsv 2> $V/$1.err
  rc=$?; st=PASS
  [ $rc = 0 ] || st="FAIL rc=$rc"
  grep -q "mismatch\|panick" $V/$1.err && st="FAIL panic"
  printf '%s %s %s\n' "$1" "$st" "$(grep -c MEMOCHECK $V/$1.err) machines; shift hits verified $(awk -F'\t' '/^MEMOCHECK/{split($3,a," ");s+=a[1]} END{print s+0}' $V/$1.err), plain $(awk -F'\t' '/^MEMOCHECK/{split($5,a," ");s+=a[1]} END{print s+0}' $V/$1.err)"
}
EXTRA=""
for s in c3_cyc c4_cyc; do run $s "$(awk -F'\t' -v s=$s '$1==s{print $3}' corpus2/sets.tsv)" corpus2/$s.in; done
for s in s3_b7 s4_b7 e_up_b7 e_mid_b7 e_halt_b7; do run $s "$(awk -F'\t' -v s=$s '$1==s{print $3}' r1harness/corpus/sets.tsv)" r1harness/corpus/$s.in; done
for p in cycS3 cycS4 uniS3 uniS4; do case $p in *S3) a="--time-limit 100000000 --space-limit 262144 --max-record-mb 512";; *) a="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100";; esac; run $p "$a" bench2/$p.in; done
echo "== $(date +%T) CHECKENUM (memo vs no-memo/slow per candidate)"
EXTRA="BOUNCER7_CHECKENUM=1"; V=$C/runs/checkenum-$n; mkdir -p $V
for s in q3_cyc c4_cyc; do run $s "$(awk -F'\t' -v s=$s '$1==s{print $3}' corpus2/sets.tsv)" corpus2/$s.in; done
echo "== $(date +%T) done"
