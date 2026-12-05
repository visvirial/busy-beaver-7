#!/usr/bin/env bash
# compile Prof0.v against the shared lib
cd "$(dirname "$0")"
systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 \
  ~/.opam/bb/bin/coqc -q -Q $WORK/tools_bb7/coqopt/lib BusyCoq -Q . Prof Prof0.v
