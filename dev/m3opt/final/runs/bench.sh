#!/bin/bash
B=$WORK/m3opt/base; F=$WORK/m3opt/final
OUT=$F/runs/ab-final $B/abbench.sh $B/bin/bpf $B/bin/bouncer7 $F/bin/bpf $F/bin/bouncer7 5 --icount > $F/runs/ab-final.log 2>&1
OUT=$F/runs/abcyc-final $WORK/m3opt/b7enum/abcyc.sh $B/bin/bouncer7 $F/bin/bouncer7 3 > $F/runs/abcyc-final.log 2>&1
echo BENCH_DONE >> $F/runs/ab-final.log
