#!/bin/bash
# cmp1.sh IN OUTPREFIX args... : run base and cand (1 thread each, concurrently), compare normalized tsv + certs
IN=$1; O=$2; shift 2
B=$WORK/m3opt/base/bin/bouncer7; C=$WORK/m3opt/review_b7sim/b7cand; N=$WORK/m3opt/base/norm.sh
$B --threads 1 "$@" --certs $O.b.certs $IN $O.b.tsv 2>$O.b.err & 
$C --threads 1 "$@" --certs $O.c.certs $IN $O.c.tsv 2>$O.c.err &
wait
if cmp -s <($N $O.b.tsv) <($N $O.c.tsv) && cmp -s $O.b.certs $O.c.certs && [ -s $O.b.tsv ]; then echo "PASS $O $* rows=$(grep -vc '^#\|^tm' $O.b.tsv)"; rm -f $O.*.err; else echo "FAIL $O $*"; fi
