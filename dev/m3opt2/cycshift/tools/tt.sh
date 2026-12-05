#!/bin/bash
# tt.sh INPUT S3|S4 REPS BIN...: sequential interleaved timing (1 thread, nice 19, scope); prints user+sys per run and medians
cd $TMPWORK/m3opt2/cycshift
IN=$1; M=$2; R=$3; shift 3
if [ $M = S3 ]; then L="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
else L="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"; fi
T=$(mktemp -d -p $TMPWORK/m3opt2/cycshift/runs tt.XXXX)
for r in $(seq $R); do for b in "$@"; do
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%U %S" -o $T/t $b --threads 1 $L $IN $T/o.tsv 2>/dev/null
  echo "$(basename $b) $(awk '{print $1+$2}' $T/t)"; done; done | tee $T/all | awk '{a[$1]=a[$1]" "$2} END{for(k in a) print k, a[k]}' | sort
python3 -c "
import sys,statistics as st,collections
d=collections.defaultdict(list)
for l in open('$T/all'): k,v=l.split(); d[k].append(float(v))
for k,v in sorted(d.items()): print('median',k,st.median(v))"
rm -rf $T
