#!/bin/bash
cd $SYNC/tools_bb7/m3/coq/build
export PATH=~/.opam/bb/bin:$PATH
for i in 0 1 2 3; do
  ( /usr/bin/time -v timeout 5400 coqc -Q . BusyCoq EV72_$i.v > EV72_$i.log 2>&1 ) &
done
wait
echo ALLDONE
