#!/bin/bash
# resume the sequential int run in parallel (-P 3): one cert per bverify_int, each in its own 8G scope
# output: line_no(within rest.certs) \t bverify_int TSV \t maxrss_kb exit
cd "$(dirname "$0")"; ulimit -s unlimited
one() { k=$1; sed -n "${k}p" rest.certs > rc.$k
  out=$(OCAMLRUNPARAM=l=4G,s=32M systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f "%M %x" -o rt.$k ./bverify_int rc.$k 2>&1)
  echo -e "$k\t$out\t$(tail -1 rt.$k)"; rm -f rc.$k rt.$k; }
export -f one
seq 1 $(wc -l < rest.certs) | xargs -P 3 -I{} bash -c 'one {}' > results_int_rest.tsv
echo DONE >> results_int_rest.tsv
