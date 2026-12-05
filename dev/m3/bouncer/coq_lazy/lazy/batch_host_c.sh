#!/bin/bash
# each coqc in its own 8G scope, at most 3 at once
cd "$(dirname "$0")"
printf "%s\n" "$@" | xargs -P 3 -I{} systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 ./run_one.sh ../../../coq/build {} >> results_host_c.tsv
