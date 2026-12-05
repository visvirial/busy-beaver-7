#!/bin/bash
# mkexpected2.sh: expected outputs of corpus2 with the PRODUCTION binary (bin/bouncer7.prod), 1 thread, then compare every
# non-timing column with the production rows corpus2/*.prod (s3/s4 dec.tsv.gz). Certificates: from the run only.
B=$(dirname "$(dirname "$(readlink -f "$0")")"); cd $B
mkdir -p corpus2/expected
for s in c3_cyc c4_cyc q3_cyc q4_cyc; do
  args=$(awk -F'\t' -v s="$s" '$1==s{print $3}' corpus2/sets.tsv)
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%e %U %M" -o corpus2/expected/$s.time \
    bin/bouncer7.prod --threads 1 $args --certs corpus2/expected/$s.certs corpus2/$s.in corpus2/expected/$s.tsv 2> corpus2/expected/$s.err
  echo "$s rc=$? $(cat corpus2/expected/$s.time)"
done
for s in c3_cyc c4_cyc; do
  if cmp -s <(grep -v '^#' corpus2/expected/$s.tsv | grep -v '^tm' | cut -f1-19) <(cut -f2-20 corpus2/$s.prod); then echo "$s: rows == production rows"; else echo "$s: ROWS DIFFER from production"; fi
done
# certificates vs production dec.certs (copied to corpus2/prodcerts/ on host_c by tools/prodcerts.sh)
for s in c3_cyc c4_cyc; do
  if [ -e corpus2/prodcerts/$s.certs ]; then
    if cmp -s <(sort corpus2/expected/$s.certs) <(sort corpus2/prodcerts/$s.certs); then echo "$s: certs == production certs ($(wc -l < corpus2/expected/$s.certs))"; else echo "$s: CERTS DIFFER"; fi
  fi
done
