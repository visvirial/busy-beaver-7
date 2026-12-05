#!/bin/bash
# sequential GPU runs for MEASURE
G=../gpulin/gpulin
t() { echo "== $1 start $(date +%T)"; }
t ext;   $G ext758.txt 300000000 268435456 1048576 4096 32768 20480 > ext758_g28.tsv 2> ext758_g28.log; tail -2 ext758_g28.log
t b100k; $G s100k.txt 16777216 16777216 1048576 4096 32768 20480 > s100k_g24.tsv 2> s100k_g24.log; tail -2 s100k_g24.log
t r28;   $G rest.txt 268435456 268435456 1048576 4096 32768 20480 > rest_g28.tsv 2> rest_g28.log; tail -2 rest_g28.log
t r30;   $G rest.txt 1073741824 1073741824 1048576 4096 32768 20480 > rest_g30.tsv 2> rest_g30.log; tail -2 rest_g30.log
echo "== done $(date +%T)"
