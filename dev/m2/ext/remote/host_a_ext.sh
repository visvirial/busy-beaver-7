#!/bin/bash
# host_a_ext.sh: M2-ext continued on host_a's RTX 3080 after M2 is completely done (ALL_DONE).
# New random sample (seed bb7extk) of M2 UNKNOWN machines, disjoint from the Vast sample (ext/sample.txt), 40 files x 20,480.
# gpulin MAXSTEPS 2^34, LINBUDGET = LINEND 2^30, SPANMAX 2^19, SLOTS 20480, CHUNK 20480 (same as sess_ext.sh, -M 6000).
# Output: $B/ext/host_a/chunks/chunk_NNNNNN.tsv (one per 20,480 input lines). Stop: touch $B/ext/host_a/STOP (in-progress chunk lost;
# restarting this script skips finished chunks). Finished: $B/ext/host_a/gpulin.rc.
set -u
B=$SCRATCH/bb7m2; K=$B/ext/host_a; mkdir -p $K/chunks; cd $K || exit 1
exec 8> .lock; flock -n 8 || { echo "already running"; exit 1; }
echo $$ > host_a_ext.pid
log() { echo "$(date '+%F %T') $*" >> $K/host_a_ext.log; }
log "start, waiting for $B/ALL_DONE"
while [ ! -e $B/ALL_DONE ]; do [ -e STOP ] && { log "STOP before start"; exit 0; }; sleep 300; done
while pgrep -x gpulin > /dev/null; do sleep 60; done
if [ ! -s sample.txt ]; then
  cat $B/out/main/chunks/chunk_*.tsv | awk -F'\t' '$2=="UNKNOWN"{print $1}' | sort > pool.txt
  sort $B/ext/sample.txt > vast_sample.sorted
  comm -23 pool.txt vast_sample.sorted | shuf --random-source=<(yes bb7extk) | head -n 819200 > sample.txt
  rm -f pool.txt vast_sample.sorted
  log "sample built: $(wc -l < sample.txt) machines, md5 $(md5sum < sample.txt | cut -c1-32)"
fi
log "gpulin start"
( while [ ! -e STOP ] && [ ! -e gpulin.rc ]; do sleep 60; done; [ -e STOP ] && pkill -x gpulin ) &
~/bb7m1/gpulin/gpulin -o $K/chunks -c 20480 -n 2 -E 1073741824 -M 6000 sample.txt 17179869184 1073741824 524288 4096 0 20480 2>> gpulin.log
rc=$?; echo $rc > gpulin.rc; log "gpulin exit $rc"
