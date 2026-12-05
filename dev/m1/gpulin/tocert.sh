#!/bin/bash
# tocert.sh GPULIN_OUTPUT.tsv > certs.txt : one "tm t0 p d" line per TC/CYCLER, input for certcheck
awk -F'\t' '$2=="TC"||$2=="CYCLER"{print $1, $4, $5, $6}' "$1"
