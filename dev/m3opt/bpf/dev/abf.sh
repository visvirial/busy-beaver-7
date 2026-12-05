#!/bin/bash
# dev/abf.sh A B INFILE REPS [s3|s4]: concurrent pair runs on an input file, ratio B/A of user time
A=$1; B=$2; F=$3; N=${4:-5}; M=${5:-s3}
case $M in s3) L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512";; s4) L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048";; esac
for r in $(seq $N); do
  ta=$(mktemp); tb=$(mktemp)
  systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 bash -c "/usr/bin/time -f %U -o $ta $A --first --threads 1 $L $F /dev/null 2>/dev/null & /usr/bin/time -f %U -o $tb $B --first --threads 1 $L $F /dev/null 2>/dev/null & wait"
  ua=$(cat $ta); ub=$(cat $tb); echo "$ua $ub $(awk -v a=$ua -v b=$ub 'BEGIN{printf "%.3f", b/a}')"; rm -f $ta $tb
done | awk '{print; r[NR]=$3} END{n=asort(r); print "median", r[int((n+1)/2)], "min", r[1], "max", r[n]}'
