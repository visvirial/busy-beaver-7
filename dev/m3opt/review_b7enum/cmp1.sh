#!/bin/bash
# cmp1.sh IN OUTPREFIX args... : base and candidate concurrently (1 thread each), compare normalized tsv + certs
IN=$1; O=$2; shift 2
grep -q "^PASS $O " fuzz.log 2>/dev/null && exit 0
case " $* " in *max-record-mb*) ;; *) set -- "$@" --max-record-mb 64 ;; esac
B=$WORK/m3opt/base/bin/bouncer7; C=$WORK/m3opt/review_b7enum/b7cand; N=$WORK/m3opt/base/norm.sh
$B --threads 1 "$@" --certs $O.b.certs $IN $O.b.tsv 2>$O.b.err &
${CHK:+env BOUNCER7_CHECKENUM=1} $C --threads 1 "$@" --certs $O.c.certs $IN $O.c.tsv 2>$O.c.err &
wait
if cmp -s <($N $O.b.tsv) <($N $O.c.tsv) && cmp -s $O.b.certs $O.c.certs && [ -s $O.b.tsv ]; then
  echo "PASS $O $* rows=$(grep -vc '^#\|^tm' $O.b.tsv) dec=$(grep -c . $O.b.certs) cand=$(awk -F'\t' '!/^#|^tm/{s+=$18}END{print s}' $O.b.tsv) splitok=$(awk -F'\t' '!/^#|^tm/{s+=$19}END{print s}' $O.b.tsv)"; rm -f $O.*.err $O.*.certs $O.*.tsv
else echo "FAIL $O $*"; fi
