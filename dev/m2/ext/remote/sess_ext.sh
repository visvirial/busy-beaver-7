#!/bin/bash
# sess_ext.sh: long halting search (M2-ext). gpulin with MAXSTEPS = 2^34, LINBUDGET = LINEND = 2^30 (no new TC detection
# beyond M2's budget), SPANMAX 2^19, K 4096, SLOTS 20480, CHUNK 20480. Input: /root/ext/in/e*.txt listed in /root/ext/list.txt.
set -u
E=/root/ext; mkdir -p $E/chunks; cd $E || exit 1
exec 8> .lock; flock -n 8 || { echo "already running"; exit 1; }
xargs cat < list.txt > all.txt
date +%s > gpustart
/root/m2/bin/gpulin -o $E/chunks -c 20480 -n 2 -E 1073741824 -M 20000 all.txt 17179869184 1073741824 524288 4096 0 20480 2> gpulin.log
echo $? > gpulin.rc
