#!/bin/bash
# on host_b: lazy proofs of larger certs, 2 at once, 28G cap each
cd /tmp/b7lazy/lazy
export COQBIN=$HOME/.opam/default/bin COQTIMEOUT=3600
printf "%s\n" "$@" | xargs -P 2 -I{} systemd-run --user --scope -q -p MemoryMax=28G -p MemorySwapMax=0 ./run_one.sh /tmp/b7lazy/build {} >> results_host_b.tsv
echo DONE >> results_host_b.tsv
