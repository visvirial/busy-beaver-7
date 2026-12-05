#!/bin/bash
# m2_master.sh: full BB(7) M2 run (gpulin v4, MAXSTEPS = LINBUDGET = 2^30) over the 127 shuffled batches, resumable.
# Start / resume (host_a):
#   setsid nohup ~/bb7m1/gpulin/m2run/m2_master.sh > $SCRATCH/bb7m2/master.log 2>&1 < /dev/null &
# Phases
#  1. out/all.txt = b000..b126 concatenated (md5 must equal manifest shuf_md5); CHUNK = 100000 so chunk c == batch c.
#  2. GPU: run_m2.sh (one streaming gpulin over all.txt, chunk files, resume) at SPANMAX 2^19 (fast, 20480 slots < 6 GB).
#     CPU: as soon as chunk c exists, verify_batch.sh (certcheck all TC/CYCLER, hsim all HALT, 10 processes,
#     MemoryMax 16G scope) -> progress.tsv line + out/verify/bNNN.DONE.
#  3. OUT rows of the main pass rerun at SPANMAX 2^20 (= the M1 SPANMAX; a row that is not OUT at 2^19 is identical at
#     2^20) -> verified as r000.. -> merged summary out/final_summary.txt, out/final_detect.tsv(.gz).
#  4. ALL_DONE, or FAILED (reason) on a fatal error (GPU run failed, cert BAD, halt mismatch, checker crash).
# Stop: kill this script (pgrep -x m2_master.sh), then run_m2.sh (pgrep -x run_m2.sh), then gpulin (pgrep -x gpulin).
set -u
B=$SCRATCH/bb7m2; G=$HOME/bb7m1/gpulin; R=$G/m2run
MS=1073741824; K=4096; SP1=524288; SP2=1048576; CH=100000; MEM=6000; NB=127
O=$B/out; VD=$O/verify; mkdir -p "$O" "$VD"
export PROGRESS=$B/progress.tsv MAXSTEPS=$MS VPAR=10
log() { echo "$(date '+%F %T') $*"; }
exec 8> "$B/.master.lock"; flock -n 8 || { log "another m2_master.sh is running"; exit 1; }
RPID=
fail() {
  log "FAILED: $*"; echo "$(date '+%F %T') $*" > "$B/FAILED"
  if [ -n "$RPID" ] && kill -0 "$RPID" 2>/dev/null; then kill "$RPID"; sleep 2; fi
  for p in $(pgrep -x gpulin -u "$(id -u)"); do
    grep -q "$O/" /proc/$p/cmdline 2>/dev/null && kill "$p"; done
  exit 1
}
rm -f "$B/FAILED"
log "master start pid $$"
echo $$ > "$B/master.pid"

# phase 1: input
if [ ! -s "$O/all.txt" ]; then
  log "building all.txt"
  for i in $(seq 0 $((NB - 1))); do cat "$B/list/batches/b$(printf %03d $i).txt"; done > "$O/all.txt.tmp"
  want=$(head -1 "$B/list/manifest.txt" | sed 's/.*shuf_md5=//')
  got=$(md5sum < "$O/all.txt.tmp" | cut -d' ' -f1)
  [ "$got" = "$want" ] || fail "all.txt md5 $got != manifest $want"
  mv "$O/all.txt.tmp" "$O/all.txt"; log "all.txt ok md5 $got lines $(wc -l < "$O/all.txt")"
fi

gpu_s() { # seconds between this chunk file and the previous one (or the last GPU start), resumes count from the restart
  local f=$1 prev=$2 st; local m=$(stat -c %Y "$f"); st=$(cat "$3" 2>/dev/null || echo 0)
  local p=$st; [ -n "$prev" ] && [ -f "$prev" ] && [ "$(stat -c %Y "$prev")" -gt "$p" ] && p=$(stat -c %Y "$prev")
  echo $((m - p))
}
start_gpu() { # $1 input $2 workdir $3 spanmax $4 chunk
  date +%s > "$2.gpustart"
  "$G/run_m2.sh" "$1" "$2" "$MS" "$MS" "$3" "$K" "$4" "$MEM" > "$2.log" 2>&1 8>&- &
  RPID=$!; echo "$RPID" > "$B/run_m2.pid"; log "run_m2.sh pid $RPID ($2, SPANMAX $3)"
}
verify_chunks() { # $1 workdir $2 nchunks $3 label prefix $4 batch-file prefix or -
  local W=$1 N=$2 P=$3 BP=$4 c lab f prev bf rc
  for ((c = 0; c < N; c++)); do
    lab=$P$(printf %03d $c); [ -f "$VD/$lab.DONE" ] && continue
    f=$(printf '%s/chunks/chunk_%06d.tsv' "$W" $c); prev=
    [ $c -gt 0 ] && prev=$(printf '%s/chunks/chunk_%06d.tsv' "$W" $((c - 1)))
    while [ ! -f "$f" ]; do
      if [ -z "$RPID" ] || ! kill -0 "$RPID" 2>/dev/null; then fail "GPU run ended without $f (see $W.log, $W/logs)"; fi
      sleep 60
    done
    bf=-; [ "$BP" != - ] && bf=$BP$(printf %03d $c).txt
    systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 \
      "$R/verify_batch.sh" "$lab" "$f" "$bf" "$VD" "$(gpu_s "$f" "$prev" "$W.gpustart")" >> "$O/verify.log" 2>&1
    rc=$?
    [ $rc -ne 0 ] && fail "verify $lab exit $rc (3 = cert BAD / halt mismatch, see $VD/$lab and $O/verify.log)"
    log "verified $(cat "$VD/$lab.DONE")"
  done
}

# phase 2: main pass
if [ ! -f "$O/main/DONE" ]; then start_gpu "$O/all.txt" "$O/main" $SP1 $CH; fi
verify_chunks "$O/main" $NB b "$B/list/batches/b"
if [ -n "$RPID" ]; then wait "$RPID"; rc=$?; RPID=; [ $rc -eq 0 ] || fail "main run_m2.sh exit $rc"; fi
[ -f "$O/main/DONE" ] || fail "main pass has no DONE"
log "main pass done: $(tr -s ' \n' ' ' < "$O/main/DONE")"

# phase 3: rerun the OUT rows at SPANMAX 2^20
RW=$O/rerun
mkdir -p "$RW"
if [ ! -s "$RW/in.txt" ]; then
  for ((c = 0; c < NB; c++)); do awk -F'\t' '$2=="OUT"{print $1}' "$(printf '%s/main/chunks/chunk_%06d.tsv' "$O" $c)"; done > "$RW/in.txt.tmp"
  mv "$RW/in.txt.tmp" "$RW/in.txt"
fi
NR=$(wc -l < "$RW/in.txt"); RCH=65536; NRC=$(( (NR + RCH - 1) / RCH ))
log "rerun: $NR OUT machines, $NRC chunks"
if [ "$NR" -gt 0 ]; then
  [ -f "$RW/w/DONE" ] || start_gpu "$RW/in.txt" "$RW/w" $SP2 $RCH
  verify_chunks "$RW/w" $NRC r -
  if [ -n "$RPID" ]; then wait "$RPID"; rc=$?; RPID=; [ $rc -eq 0 ] || fail "rerun run_m2.sh exit $rc"; fi
  [ -f "$RW/w/DONE" ] || fail "rerun has no DONE"
fi

# phase 4: merged result (main rows, OUT rows replaced by the 2^20 rerun rows)
{ for ((c = 0; c < NB; c++)); do awk -F'\t' '$2!="OUT"' "$(printf '%s/main/chunks/chunk_%06d.tsv' "$O" $c)"; done
  [ "$NR" -gt 0 ] && for ((c = 0; c < NRC; c++)); do cat "$(printf '%s/w/chunks/chunk_%06d.tsv' "$RW" $c)"; done; } |
  awk -F'\t' -v S="$O/final_summary.txt.tmp" '{n[$2]++; t++} $2=="TC"||$2=="CYCLER"||$2=="HALT"{print}
     END{printf "total %d", t > S; for (k in n) printf " %s %d", k, n[k] > S; printf "\n" > S}' > "$O/final_detect.tsv.tmp"
mv "$O/final_detect.tsv.tmp" "$O/final_detect.tsv"; mv "$O/final_summary.txt.tmp" "$O/final_summary.txt"
grep -q "^total 12662080 " "$O/final_summary.txt" || fail "merged total wrong: $(cat "$O/final_summary.txt")"
awk -F'\t' 'NR>1{b+=$8; m+=$9} END{print "cert_bad", b, "halt_mismatch", m}' "$PROGRESS" >> "$O/final_summary.txt"
gzip -kf "$O/final_detect.tsv"
log "ALL DONE: $(cat "$O/final_summary.txt" | tr '\n' ' ')"
cp "$O/final_summary.txt" "$B/ALL_DONE"
