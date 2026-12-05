#!/bin/sh
cd "$(dirname "$0")"
for p in 00 01 02 03; do ../behav 100000000 < part$p > out$p.tsv & done
wait
