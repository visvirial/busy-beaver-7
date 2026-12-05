#!/bin/bash
# host_a_install.sh MODE ARGS : install results computed on Vast instances into the M2 tree on host_a, exactly where
# m2_master.sh / run_m2.sh / verify_batch.sh would have put them. Uploaded to host_a:$B/vast_stage/ by driver.py.
#
#  batch LAB MD5      stage $S=vast_stage/LAB holds chunk.tsv, v/LAB/ (verify evidence), v/LAB.DONE (progress line).
#                     - chunk already on host_a: compare md5 (DUPE_SAME / DUPE_DIFF), install nothing.
#                     - LAB is the label m2_master.sh is waiting on (lowest bNNN without DONE): install the chunk only
#                       (hard link = atomic, no clobber) and let the master verify it itself (FRONT_CHUNK_ONLY).
#                     - else: verify dir, chunk (hard link), progress.tsv line (flock as verify_batch.sh), LAB.DONE
#                       (tmp + rename) -> INSTALLED.
#  rerun MD5IN        stage vast_stage/rerun holds in.txt, w/chunks/chunk_NNNNNN.tsv, w/DONE, v/rNNN/, v/rNNN.DONE.
#                     Only if the master has not started phase 3 itself (no out/rerun/in.txt, no out/rerun/w.gpustart,
#                     no out/main/DONE) and all 127 main chunks have DONE. Then kills the main-pass gpulin (only
#                     duplicate work is left in it); run_m2.sh then finds 127/127 chunks, verifies, writes main/DONE.
set -u
B=$SCRATCH/bb7m2; O=$B/out; VD=$O/verify; ST=$B/vast_stage; P=$B/progress.tsv
md5() { md5sum < "$1" | cut -d' ' -f1; }
front() { for i in $(seq 0 126); do l=b$(printf %03d $i); [ -e "$VD/$l.DONE" ] || { echo $l; return; }; done; echo none; }
case $1 in
batch)
  LAB=$2; M=$3; S=$ST/$LAB; n=${LAB:1}; c=$O/main/chunks/chunk_000$n.tsv
  [ -s "$S/chunk.tsv" ] && [ "$(md5 "$S/chunk.tsv")" = "$M" ] || { echo MD5BAD; exit 2; }
  [ "$(cut -f1 "$S/chunk.tsv" | md5sum | cut -d' ' -f1)" = "$(grep '^[0-9-]' "$B/list/batches/$LAB.txt" | cut -d' ' -f1 | tr -d '\r' | md5sum | cut -d' ' -f1)" ] || { echo ORDERBAD; exit 2; }
  if [ -e "$c" ]; then
    if [ "$(md5 "$c")" = "$M" ]; then echo DUPE_SAME; else echo DUPE_DIFF; fi
    rm -rf "$S"; exit 0
  fi
  [ -e "$VD/$LAB.DONE" ] && { echo HAVE_DONE_NO_CHUNK; exit 3; }
  if [ "$(front)" = "$LAB" ]; then
    ln "$S/chunk.tsv" "$c" || { echo LINKFAIL; exit 4; }
    rm -rf "$S"; echo FRONT_CHUNK_ONLY; exit 0
  fi
  [ -s "$S/v/$LAB.DONE" ] && [ -d "$S/v/$LAB" ] || { echo STAGEBAD; exit 2; }
  rm -rf "$VD/$LAB"; mv "$S/v/$LAB" "$VD/$LAB"
  ln "$S/chunk.tsv" "$c" || { echo LINKFAIL; exit 4; }
  ( flock 7; cat "$S/v/$LAB.DONE" >> "$P" ) 7> "$P.lock"
  cp "$S/v/$LAB.DONE" "$VD/$LAB.DONE.tmp" && mv "$VD/$LAB.DONE.tmp" "$VD/$LAB.DONE"
  rm -rf "$S"; echo INSTALLED ;;
rerun)
  M=$2; S=$ST/rerun; RW=$O/rerun
  [ "$(md5 "$S/in.txt")" = "$M" ] || { echo MD5BAD; exit 2; }
  for i in $(seq 0 126); do [ -e "$VD/b$(printf %03d $i).DONE" ] || { echo "MAIN_NOT_DONE b$i"; exit 3; }; done
  { [ -e "$RW/in.txt" ] || [ -e "$RW/w.gpustart" ] || [ -e "$O/main/DONE" ]; } && { echo MASTER_PHASE3_ALREADY; exit 5; }
  # same construction as m2_master.sh phase 3
  for ((c = 0; c < 127; c++)); do awk -F'\t' '$2=="OUT"{print $1}' "$(printf '%s/main/chunks/chunk_%06d.tsv' "$O" $c)"; done > "$S/in.host_a"
  cmp -s "$S/in.host_a" "$S/in.txt" || { echo IN_DIFF; exit 2; }
  mkdir -p "$RW/w/chunks" "$RW/w/logs"
  for f in "$S"/w/chunks/chunk_*.tsv; do ln "$f" "$RW/w/chunks/$(basename "$f")" || { echo LINKFAIL; exit 4; }; done
  for d in "$S"/v/r???; do l=$(basename "$d"); rm -rf "$VD/$l"; mv "$d" "$VD/$l"; done
  for f in "$S"/v/r???.DONE; do ( flock 7; cat "$f" >> "$P" ) 7> "$P.lock"; done
  for f in "$S"/v/r???.DONE; do l=$(basename "$f"); cp "$f" "$VD/$l.tmp" && mv "$VD/$l.tmp" "$VD/$l"; done
  cat "$S/w/driver.log" >> "$RW/w/logs/driver.log"
  cp "$S/w/DONE" "$RW/w/DONE"
  mv "$S/in.txt" "$RW/in.txt.tmp" && mv "$RW/in.txt.tmp" "$RW/in.txt"
  echo "RERUN_INSTALLED $(tr -s ' \n' ' ' < "$RW/w/DONE")"
  # stop the main-pass gpulin (all 127 chunks exist; what it still computes are duplicates)
  for p in $(pgrep -x gpulin -u "$(id -u)"); do
    grep -q "$O/main/chunks" /proc/$p/cmdline 2>/dev/null && { kill "$p"; echo "killed main gpulin $p"; }
  done ;;
*) echo "usage"; exit 1 ;;
esac
