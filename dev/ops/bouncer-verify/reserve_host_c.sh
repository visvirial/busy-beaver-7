#!/bin/bash
cd $WORK/pubrepo-bouncers-work/host_c
until [ -e DONE ]; do sleep 30; done
[ "$(cat DONE)" = 0 ] || { echo "host_c main run rc=$(cat DONE)"; exit 1; }
mv DONE DONE.main; mv run.log run_main.log; cp repo/_build/summary.tsv summary_main_copy.tsv
touch ../reserve.dispatched
REAL_COQC=$HOME/.opam/bb/bin/coqc systemd-run --user --scope -q -p MemoryMax=11G -p MemorySwapMax=0 nice -n 19 ./run_host.sh list_reserve.txt 7 > run.log 2>&1 < /dev/null
echo "reserve rc=$(cat DONE)"
