#!/usr/bin/env bash
# build BitPack library (Chunk.v generated for K cells, BP.v) against the shared coqopt lib
set -euo pipefail
cd "$(dirname "$0")"
K=${K:-10}
[ -f Chunk.v ] && grep -q "Kn : nat := $K\." Chunk.v || python3 gen_chunk.py "$K"
COQC=$HOME/.opam/bb/bin/coqc
LIB=$WORK/tools_bb7/coqopt/lib
for f in Chunk BP BPTC; do
  systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 \
    /usr/bin/time -f "$f %e s %M KB" $COQC -q -Q $LIB BusyCoq -Q . BitPack $f.v
done
