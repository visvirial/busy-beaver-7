#!/bin/bash
# mkexpected.sh -- (re)generate corpus/expected/ with the baseline binaries bin/bpf (0a7f9767...) and bin/bouncer7 (c2ecaa87..., production copy)
set -uo pipefail
D=$(dirname "$(readlink -f "$0")")
E=$D/corpus/expected; mkdir -p "$E"
for s in $(awk -F'\t' '!/^#/ {print $4" "$1}' "$D/corpus/sets.tsv" | sort -k1,1r -s | cut -d' ' -f2); do
  [ -e "$E/$s.time" ] && continue
  echo "$(date '+%F %T') start $s"
  systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 "$D/runset.sh" "$D/bin/bpf" "$D/bin/bouncer7" "$s" "$E" 2 || echo "FAILED $s rc=$?"
  echo "$(date '+%F %T') done $s $(cat "$E/$s.time")"
done
echo ALLDONE
