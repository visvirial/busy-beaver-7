#!/bin/bash
# grid.sh NEW REF : differential option grid (NEW vs REF, all non-timing columns + certs + params line).
#   Env TH (threads per run, default 1), NEWENV (extra env for NEW, e.g. BOUNCER7_CHECKENUM=1), TAG (output subdir).
set -u
D=$TMPWORK/m3opt2/review_cycshift; NEW=$(readlink -f "$1"); REF=$(readlink -f "$2"); TH=${TH:-1}
OUT=$D/runs/grid${TAG:-}; mkdir -p $OUT
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
fail=0
run() { local name=$1 in=$D/sets/$2.in; shift 2
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 env ${NEWENV:-X=1} nice -n 19 "$NEW" --threads $TH "$@" \
    --certs $OUT/$name.NEW.certs $in $OUT/$name.NEW.tsv 2>$OUT/$name.NEW.err || echo "RC NEW $name"
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 "$REF" --threads $TH "$@" \
    --certs $OUT/$name.REF.certs $in $OUT/$name.REF.tsv 2>/dev/null || echo "RC REF $name"
  if cmp -s <(grep -v '^#' $OUT/$name.NEW.tsv | cut -f1-19) <(grep -v '^#' $OUT/$name.REF.tsv | cut -f1-19) && cmp -s $OUT/$name.NEW.certs $OUT/$name.REF.certs \
     && cmp -s <(grep '^#' $OUT/$name.NEW.tsv) <(grep '^#' $OUT/$name.REF.tsv); then
    echo "PASS $name rows=$(grep -vc '^#\|^tm' $OUT/$name.NEW.tsv) dec=$(wc -l < $OUT/$name.NEW.certs) $*"; rm -f $OUT/$name.*
  else echo "FAIL $name $*"; fail=1; fi; }
for c in 499 2001 30000 300000; do
  run cyu_c$c v3_cycu $S3 --cycle-limit $c; run v4_c$c v4_mix $S4 --cycle-limit $c; run dsh_c$c v3_dshift $S3 --cycle-limit $c; done
for f in 0.1 1; do run cyu_f$f v3_cycu $S3 --cycle-factor $f; run dsh_f$f v3_dshift $S3 --cycle-factor $f; run v4_f$f v4_mix $S4 --cycle-factor $f; done
run dsh_both_both v3_dshift $S3 --triples both --split both; run cyu_last_dp v3_cycu $S3 --triples last --split dp
run v4_mc3 v4_mix $S4 --max-candidates 3
run cyu_rm1 v3_cycu --time-limit 100000000 --space-limit 262144 --max-record-mb 1
echo; [ $fail = 0 ] && echo "GRID ALL PASS" || echo "GRID SOME FAILED"
