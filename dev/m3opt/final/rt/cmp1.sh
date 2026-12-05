#!/bin/bash
# cmp1.sh IN OUTPREFIX args... : base and final bouncer7 concurrently (1 thread each), compare normalized tsv + certs.
# If SAVED=prefix is set, the baseline outputs SAVED.b.tsv/.b.certs (saved by a reviewer) are used instead of running base.
IN=$1; O=$2; shift 2
B=$WORK/m3opt/base/bin/bouncer7; C=$WORK/m3opt/final/bin/bouncer7; N=$WORK/m3opt/base/norm.sh
if [ -n "$SAVED" ]; then BT=$SAVED.b.tsv; BC=$SAVED.b.certs
else BT=$O.b.tsv; BC=$O.b.certs; $B --threads 1 "$@" --certs $BC $IN $BT 2>$O.b.err & fi
${CHK:+env BOUNCER7_CHECKENUM=1} $C --threads 1 "$@" --certs $O.c.certs $IN $O.c.tsv 2>$O.c.err &
wait
if cmp -s <($N $BT) <($N $O.c.tsv) && cmp -s $BC $O.c.certs && [ -s $BT ]; then
  echo "PASS $O $* rows=$(grep -vc '^#\|^tm' $BT) dec=$(grep -c . $BC)"; rm -f $O.*
else echo "FAIL $O $*"; fi
