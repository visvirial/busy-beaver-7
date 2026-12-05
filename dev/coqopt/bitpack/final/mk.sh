#!/usr/bin/env bash
# compile one file of the BitPack library quietly; prints errors only
cd "$(dirname "$0")"
systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 \
  $HOME/.opam/bb/bin/coqc -q -Q $WORK/tools_bb7/coqopt/lib BusyCoq -Q . BitPack "$1" 2>&1 \
  | awk '/^File/{f=$0; next} /notation-overridden|^Warning: Notation/{next} {if(f){print f; f=""}; print}'
