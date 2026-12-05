#!/bin/bash
# fuzz.sh BIN TRIALS SETFILE STAGE(3|4) NAME : run a CS_FUZZ build (mutation fuzz of shift_rule vs step_ref at every
#   shift rule) on SETFILE; also compares the normal outputs with production rows if SETFILE.prod exists. Output runs/fz-NAME.*
set -u
D=$TMPWORK/m3opt2/review_cycshift; BIN=$(readlink -f "$1"); T=$2; IN=$(readlink -f "$3"); ST=$4; NAME=$5
if [ "$ST" = 3 ]; then A="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
else A="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"; fi
O=$D/runs/fz-$NAME
CS_FUZZ=$T systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 -E CS_FUZZ=$T nice -n 19 "$BIN" --threads 1 $A --certs $O.certs "$IN" $O.tsv 2> $O.err
rc=$?
P=${IN%.in}.prod; cmpres=noprod
if [ -f "$P" ]; then
  a=$(grep -v '^#\|^tm' $O.tsv | cut -f1-19 | sort | md5sum); b=$(cut -f1-19 "$P" | sort | md5sum)
  c=$(sort $O.certs | md5sum); d=$(sort ${IN%.in}.certs | md5sum)
  [ "$a" = "$b" ] && [ "$c" = "$d" ] && cmpres=prodEQ || cmpres=prodDIFF
fi
echo "$NAME rc=$rc $(grep -h 'CSFUZZ FINAL\|MISMATCH\|panicked' $O.err | head -3 | tr '\n' ' ') $cmpres"
