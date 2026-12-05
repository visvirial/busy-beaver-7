#!/bin/bash
# S4 verify watcher: every 10 min; exits on any non-OK row, a dead run (no DONE and no coqc twice in a row),
# a nonzero rc, the first host done (to hand out the reserve), or all hosts done. Hosts: hosts.txt (name<TAB>dir).
W=$TMPWORK/s4verify; CF=$WORK/tools_bb7/m3/run/vast/ssh_config
declare -A idle
while true; do
  line="$(date '+%F %T')"; alldone=1; bad=0; first=0
  while IFS=$'\t' read -r h D; do
    [ -z "$h" ] && continue
    case $h in host_b|host_a) S="ssh -n -o ConnectTimeout=20 $h";; *) S="ssh -n -F $CF -o ConnectTimeout=30 $h";; esac
    r=$($S "n=\$(wc -l < $D/repo/_build/summary.tsv 2>/dev/null || echo 0); f=\$(awk -F'\t' '\$2!=\"OK\"' $D/repo/_build/summary.tsv 2>/dev/null | wc -l); d=\$(cat $D/DONE 2>/dev/null || echo -); c=\$(pgrep -x coqc | wc -l); k=\$([ -e $D/CUT ] && echo cut || echo -); m=\$(wc -l < $D/\$(ls $D | grep -m1 '^list_.*txt$' ) 2>/dev/null); echo \$n \$f \$d \$c \$k" 2>/dev/null)
    [ -z "$r" ] && { line="$line | $h unreachable"; continue; }
    set -- $r; line="$line | $h done=$1 fail=$2 rc=$3 coqc=$4 $5"
    [ "$3" = - ] && alldone=0
    [ "${2:-0}" != 0 ] && bad=1
    [ "$3" != - ] && [ "$3" != 0 ] && [ "$5" != cut ] && bad=1
    if [ "$3" = - ] && [ "${4:-0}" = 0 ]; then idle[$h]=$(( ${idle[$h]:-0} + 1 )); [ ${idle[$h]} -ge 2 ] && bad=1; else idle[$h]=0; fi
    [ "$3" != - ] && ! grep -qx "$h" $W/handled.txt 2>/dev/null && first=1
  done < $W/hosts.txt
  echo "$line" >> $W/watch.log
  [ $bad = 1 ] && { echo "PROBLEM: $line"; exit 1; }
  [ $alldone = 1 ] && { echo "ALL DONE: $line"; exit 0; }
  [ $first = 1 ] && { echo "HOST DONE: $line"; exit 0; }
  sleep 600
done
