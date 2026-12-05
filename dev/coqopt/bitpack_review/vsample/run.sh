#!/usr/bin/env bash
R=$WORK/tools_bb7/coqopt/bitpack_review
cd $R/vsample
one(){ systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f '%e %M' -o $1.time ~/.opam/bb/bin/coqc -q -Q $R/lib BusyCoq -Q $R/final BitPack $1.v > $1.log 2>&1; echo "$1 rc=$?"; }
export -f one; export R
printf '%s\n' big cyA cyB tcA tcB | xargs -P 2 -I{} bash -c 'one {}'
