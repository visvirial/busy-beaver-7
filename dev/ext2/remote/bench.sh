#!/bin/bash
# bench.sh: 240 s of gpulin on 20,480 machines (all slots busy), prints the launch rate
mkdir -p /root/bench/chunks; cd /root/bench
timeout 240 /root/m2/bin/gpulin -o /root/bench/chunks -c 20480 -n 2 -E 1073741824 -M 20000 bench.txt 17179869184 1073741824 524288 4096 0 20480 2> gpulin.log
grep launches gpulin.log | tail -1
