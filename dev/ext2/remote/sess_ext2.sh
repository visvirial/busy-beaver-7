#!/bin/bash
# sess_ext2.sh: M2-ext2 on a Vast 4090: gpulin MAXSTEPS 2^34, LINBUDGET = LINEND 2^30, SPANMAX 2^19, K 4096, SLOTS/CHUNK 20480
# (same as ext/remote/sess_ext.sh). Input /root/ext/in.txt, output /root/ext/chunks, rc -> /root/ext/gpulin.rc
set -u
E=/root/ext; mkdir -p $E/chunks; cd $E || exit 1
exec 8> .lock; flock -n 8 || { echo "already running"; exit 1; }
date +%s > gpustart
/root/m2/bin/gpulin -o $E/chunks -c 20480 -n 2 -E 1073741824 -M 20000 in.txt 17179869184 1073741824 524288 4096 0 20480 2> gpulin.log
echo $? > gpulin.rc
