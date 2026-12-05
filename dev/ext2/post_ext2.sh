#!/bin/bash
# post_ext2.sh: final post-processing of M2-ext2 (run after DONE; started automatically by ext2.py, or by hand).
#  1. post2.py newhalt   -> post/in_new.tsv (HALT rows of U2/N not in the previous checked table)
#  2. rerun_halters_host_c.sh post/check (IN_ONLY): exact re-simulation with hcanon on host_c (4 jobs, nice 19, cache
#     sim_cache.tsv filled during the run by presim_loop.sh), public halter/holdout lists on host_a (1 job nice 19),
#     wiki full-text search from host_c
#  3. post2.py final     -> post/rows_U2.tsv, post/summary.txt (rate: U+U2), post/halters_ext2.tsv (all halters, source ext:U/U2/N)
#  4. readme_draft.py    -> post/README_halters_ext_draft.md
set -euo pipefail; export LC_ALL=C
E=$(cd "$(dirname "$0")" && pwd); cd "$E"
exec 7> .post.lock; flock -n 7 || { echo "post_ext2 already running"; exit 1; }
log(){ echo "[$(date '+%F %T')] $*" | tee -a logs/post_ext2.log; }
log "start"
# wait for the last presim pass (presim_loop.sh exits after DONE)
while [ -e presim_loop.pid ] && ps -p "$(cat presim_loop.pid)" > /dev/null 2>&1; do sleep 60; done
nice -n 19 python3 post2.py newhalt | tee -a logs/post_ext2.log
rm -rf post/check
NJ=4 IN_ONLY=$E/post/in_new.tsv nice -n 19 bash rerun_halters_host_c.sh "$E/post/check" >> logs/post_ext2.log 2>&1
nice -n 19 python3 post2.py final | tee -a logs/post_ext2.log
nice -n 19 python3 readme_draft.py > /dev/null
log "done: post/summary.txt post/halters_ext2.tsv post/README_halters_ext_draft.md"
touch POST_DONE
