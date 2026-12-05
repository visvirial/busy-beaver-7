#!/bin/bash
cd $SYNC/tools_bb7/m3/coq/build
export PATH=~/.opam/bb/bin:$PATH
for c in chunk00 chunk01 chunk02 chunk03; do
  ( /usr/bin/time -v timeout 3600 coqc -Q . BusyCoq R_$c.v > R_$c.log 2>&1 ) &
done
wait
echo ALLDONE
