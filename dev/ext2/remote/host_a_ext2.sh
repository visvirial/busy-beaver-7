#!/bin/bash
# host_a_ext2.sh: M2-ext2 (uniform sample U2) on host_a's RTX 3080. Input $K/in.txt (machines of U2 still to simulate).
# gpulin MAXSTEPS 2^34, LINBUDGET = LINEND 2^30, SPANMAX 2^19, K 4096, SLOTS/CHUNK 20480 (same as host_a_ext.sh).
# Output $K/chunks/chunk_NNNNNN.tsv; finished: $K/gpulin.rc. Stop: touch $K/STOP.
set -u
K=$SCRATCH/bb7m2/ext/host_a2; mkdir -p $K/chunks; cd $K || exit 1
exec 8> .lock; flock -n 8 || { echo "already running"; exit 1; }
echo $$ > host_a_ext2.pid
log() { echo "$(date '+%F %T') $*" >> $K/host_a_ext2.log; }
log "gpulin start, input $(wc -l < in.txt) machines, md5 $(md5sum < in.txt | cut -c1-32)"
( while [ ! -e STOP ] && [ ! -e gpulin.rc ]; do sleep 60; done; [ -e STOP ] && kill $(cat gpulin.pid 2>/dev/null) 2>/dev/null ) &
~/bb7m1/gpulin/gpulin -o $K/chunks -c 20480 -n 2 -E 1073741824 -M 6000 in.txt 17179869184 1073741824 524288 4096 0 20480 2>> gpulin.log &
echo $! > gpulin.pid; wait $!
rc=$?; echo $rc > gpulin.rc; log "gpulin exit $rc"
