#!/bin/bash
# watcher: every 10 min report progress; exit when all hosts DONE, or on any non-OK row, or a dead run
W=$WORK/pubrepo-bouncers-work
st() { # host dir
  if [ "$1" = host_c ]; then bash -c "$2"; else ssh -n -o ConnectTimeout=20 "$1" "$2"; fi; }
while true; do
  line="$(date '+%F %T')"; alldone=1; bad=0
  for h in host_a host_b host_c; do
    case $h in host_a) D=$SCRATCH/bbverify;; host_b) D=$HOME/bbverify;; host_c) D=$W/host_c;; esac
    r=$(st $h "n=\$(wc -l < $D/repo/_build/summary.tsv 2>/dev/null || echo 0); f=\$(awk -F'\t' '\$2!=\"OK\"' $D/repo/_build/summary.tsv 2>/dev/null | wc -l); d=\$(cat $D/DONE 2>/dev/null || echo -); c=\$(pgrep -x coqc | wc -l); echo \$n \$f \$d \$c")
    set -- $r; line="$line | $h done=$1 fail=$2 rc=$3 coqc=$4"
    [ "$3" = - ] && alldone=0
    [ "${2:-0}" != 0 ] && bad=1
    [ "$3" = - ] && [ "${4:-0}" = 0 ] && bad=1
    [ "$3" != - ] && [ "$3" != 0 ] && bad=1
  done
  echo "$line" >> $W/watch.log
  [ $bad = 1 ] && { echo "PROBLEM: $line"; exit 1; }
  [ $alldone = 1 ] && { echo "ALL DONE: $line"; exit 0; }
  if [ ! -e $W/reserve.dispatched ] && echo "$line" | grep -q 'rc=0'; then echo "FIRST HOST DONE: $line"; exit 0; fi
  sleep 600
done
