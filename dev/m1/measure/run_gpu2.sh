#!/bin/bash
G=../gpulin/gpulin
echo "== e30 start $(date +%T)"; $G ext758.txt 1073741824 1073741824 1048576 4096 32768 20480 > ext758_g30.tsv 2> ext758_g30.log; tail -1 ext758_g30.log
echo "== r32 start $(date +%T)"; $G rest.txt 4294967296 4294967296 1048576 4096 32768 20480 > rest_g32.tsv 2> rest_g32.log; tail -1 rest_g32.log
echo "== done $(date +%T)"
