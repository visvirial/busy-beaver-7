#!/bin/bash
# grid.sh NEW REF : differential option grid (NEW vs REF, all non-timing columns + certs) on fresh sets.
#   Env TH (threads per run, default 1).
set -u
D=$TMPWORK/m3opt2/review_cycstep; NEW=$(readlink -f "$1"); REF=$(readlink -f "$2"); TH=${TH:-1}
OUT=$D/runs/grid; mkdir -p $OUT
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
fail=0
run() { local name=$1 in=$D/sets/$2.in; shift 2
  for x in NEW REF; do systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 "${!x}" --threads $TH "$@" \
    --certs $OUT/$name.$x.certs $in $OUT/$name.$x.tsv 2>/dev/null || echo "RC $x $name"; done
  if cmp -s <(grep -v '^#' $OUT/$name.NEW.tsv | cut -f1-19) <(grep -v '^#' $OUT/$name.REF.tsv | cut -f1-19) && cmp -s $OUT/$name.NEW.certs $OUT/$name.REF.certs \
     && cmp -s <(grep '^#' $OUT/$name.NEW.tsv) <(grep '^#' $OUT/$name.REF.tsv); then
    echo "PASS $name rows=$(grep -vc '^#\|^tm' $OUT/$name.NEW.tsv) dec=$(wc -l < $OUT/$name.NEW.certs) $*"; rm -f $OUT/$name.*
  else echo "FAIL $name $*"; fail=1; fi; }
for f in 0.1 0.5 1 2; do run nsp_f$f g3 $S3 --cycle-factor $f; run uni_f$f g3u $S3 --cycle-factor $f; run r4_f$f g4 $S4 --cycle-factor $f; done
for c in 300 1000 3000 30000 300000; do run nsp_c$c g3 $S3 --cycle-limit $c; run r4_c$c g4 $S4 --cycle-limit $c; done
for tr in last both; do for sp in dp both; do run nsp_${tr}_$sp g3 $S3 --triples $tr --split $sp; done; done
run r4_mc3 g4 $S4 --max-candidates 3
run r4_mc0 g4 $S4 --max-candidates 0
echo; [ $fail = 0 ] && echo "GRID ALL PASS" || echo "GRID SOME FAILED"
