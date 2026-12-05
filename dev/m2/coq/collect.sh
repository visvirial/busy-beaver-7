#!/bin/bash
# collect.sh: copy the compact results (results/*.tsv, fail/, final_fail.tsv, plan/*.tcplan, logs/*.log.gz) from both hosts
# into ./results_<host>/ (rsync, small). The .v sources are kept compressed in done/ on the hosts (regenerable from plan/).
HERE=$(cd "$(dirname "$0")" && pwd)
rsync -a --include='results/***' --include='fail/***' --include='plan/***' --include='logs/***' --include='final_fail.tsv' --exclude='*' \
  host_a:$SCRATCH/bb7m2/coq/ "$HERE/results_host_a/"
rsync -a --include='results/***' --include='fail/***' --include='plan/***' --include='logs/***' --include='final_fail.tsv' --exclude='*' \
  host_b:bb7coq/base/ "$HERE/results_host_b/"
cat "$HERE"/results_*/results/*.tsv | awk -F'\t' '{c[$6]++} END{for(k in c) print k, c[k]}'
