#!/usr/bin/env bash
# compile every s_*.v here (2 parallel jobs, each in its own memory-limited scope); results -> results.tsv
cd "$(dirname "$0")"
FLAGS="-Q $WORK/tools_bb7/coqopt/lib BusyCoq -Q $WORK/tools_bb7/coqopt/bitpack/final BitPack"
one() {
  id=$1
  systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f '%e %M' -o $id.time \
    $HOME/.opam/bb/bin/coqc -q -noglob $FLAGS $id.v > $id.log 2>&1
  rc=$?
  q=$(grep -o 'Finished transaction in [0-9.]* secs' $id.log | awk '{print $4}')
  printf '%s\t%s\t%s\t%s\n' "$id" "$rc" "${q:--}" "$(cat $id.time | tail -1)"
}
export FLAGS; export -f one
ls s*.v | sed 's/\.v$//' | xargs -P 2 -I{} bash -c 'one {}' | sort > results.tsv
