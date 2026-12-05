#!/usr/bin/env bash
# compile.sh name  -> logs/name.log, logs/name.time
R=$WORK/tools_bb7/coqopt/vmspec_review; cd $R/run; mkdir -p ../logs
systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f '%e %M' -o ../logs/$1.time \
  $HOME/.opam/bb/bin/coqc -q -Q $R/lib BusyCoq -Q $R/run Rev $1.v > ../logs/$1.log 2>&1
echo "$1 rc=$?"
