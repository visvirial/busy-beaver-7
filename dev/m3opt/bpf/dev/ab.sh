#!/bin/bash
# dev/ab.sh A B PART REPS : pairwise concurrent runs, prints user times and ratio B/A
A=$1; B=$2; P=$3; N=${4:-3}
for r in $(seq $N); do
  ta=$(mktemp); tb=$(mktemp)
  $WORK/m3opt/bpf/dev/run.sh $A $P /dev/null > $ta & $WORK/m3opt/bpf/dev/run.sh $B $P /dev/null > $tb; wait
  read -r _ ua < $ta; read -r _ ub < $tb; echo "$P A $ua B $ub ratio $(awk -v a=$ua -v b=$ub 'BEGIN{printf "%.3f", b/a}')"; rm -f $ta $tb
done
