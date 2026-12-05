#!/bin/bash
# run_one.sh COQC LIBDIR FILE.v OUTDIR MEM : compile one proof in a memory-capped scope; write OUTDIR/NAME.log and one TSV line OUTDIR/NAME.res
COQC=$1; LIB=$2; F=$3; OUT=$4; MEM=${5:-3G}
N=$(basename $F .v)
cd $(dirname $F)
/usr/bin/time -f "RSS_KB %M WALL_S %e" -o $OUT/$N.time systemd-run --user --scope -q -p MemoryMax=$MEM -p MemorySwapMax=0 \
  $COQC -Q $LIB BusyCoq -noglob $N.v > $OUT/$N.log 2>&1
rc=$?
ev=$(grep -o "Finished transaction in [0-9.]* secs" $OUT/$N.log | sed -n 1p | awk '{print $4}')
qed=$(grep -o "Finished transaction in [0-9.]* secs" $OUT/$N.log | sed -n 2p | awk '{print $4}')
closed=$(grep -q "Closed under the global context" $OUT/$N.log && echo closed || echo AXIOMS)
read _ rss _ wall < $OUT/$N.time
echo -e "$N\t$rc\t$ev\t$qed\t$wall\t$rss\t$closed" > $OUT/$N.res
rm -f $(dirname $F)/$N.vo $(dirname $F)/$N.vok $(dirname $F)/$N.vos
