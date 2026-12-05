#!/usr/bin/env bash
# Build the busycoq dependency closure of TC.v / Individual.v (+ Flip, HashTable) and the 7-state framework
# (BB72.v, Individual72.v, TC72.v) in this directory, logical prefix BusyCoq (-Q . BusyCoq).
# Usage: ./build.sh            (copy sources if missing, then compile with make -j2)
#        ./build.sh --refresh  (re-copy sources from busycoq/pubrepo first)
# Sources are copied read-only from:
#   busycoq   $SYNC/busycoq/verify  (pinned d7ff927 in pubrepo)
#   framework $WORK/tools_bb7/pubrepo/coq/framework
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
BUSYCOQ=${BUSYCOQ:-$SYNC/busycoq/verify}
FW=${FW:-$WORK/tools_bb7/pubrepo/coq/framework}
COQC=${COQC:-$HOME/.opam/bb/bin/coqc}
COQDEP=${COQDEP:-$HOME/.opam/bb/bin/coqdep}
J=${J:-2}
cd "$HERE"
if [ "${1:-}" = --refresh ] || [ ! -f TC72.v ]; then
  rm -f ./*.v ./*.vo ./*.vos ./*.vok ./*.glob ./.*.aux
  todo=(TC Individual Flip HashTable); declare -A seen=()
  while [ ${#todo[@]} -gt 0 ]; do
    f=${todo[0]}; todo=("${todo[@]:1}")
    [ -n "${seen[$f]:-}" ] && continue; seen[$f]=1
    cp "$BUSYCOQ/$f.v" .
    for d in $("$COQDEP" -Q "$BUSYCOQ" BusyCoq "$BUSYCOQ/$f.v" 2>/dev/null | head -1 | cut -d: -f2-); do
      case "$d" in *.vo) b=$(basename "$d" .vo); [ -z "${seen[$b]:-}" ] && todo+=("$b") ;; esac
    done
  done
  cp "$FW"/BB72.v "$FW"/Individual72.v "$FW"/TC72.v .
  chmod a-w ./*.v
fi
"$COQDEP" -Q . BusyCoq ./*.v > .deps 2>/dev/null
cat > Makefile <<MK
VS := \$(wildcard *.v)
all: \$(VS:.v=.vo)
%.vo: %.v
	$COQC -q -noglob -Q . BusyCoq \$< > \$@.log 2>&1 || { cat \$@.log; exit 1; }
include .deps
MK
exec systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 make -s -j"$J" all
