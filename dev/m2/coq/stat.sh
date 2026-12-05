#!/bin/bash
# stat.sh BASE: one-line status of the Coq queue on this host
B=$1
w=$(pgrep -x -c bb7coqw || true)
q=$(ls $B/queue/*.v 2>/dev/null | wc -l); ql=$(ls $B/queue/long/*.v 2>/dev/null | wc -l)
r=$(cat $B/results/*.tsv 2>/dev/null | awk -F'\t' '{c[$6]++} END{for(k in c) printf "%s=%d ",k,c[k]}')
e=$(cat $B/wlog/*.log 2>/dev/null | wc -l)
echo "$(hostname -s) workers=$w queue=$q long=$ql results: $r wlog_lines=$e"
