#!/bin/bash
# run_m2.sh: resumable chunked gpulin run (M2).
#   run_m2.sh INPUT WORKDIR MAXSTEPS LINBUDGET SPANMAX K [CHUNK=65536] [MEM_MB=6000] [extra gpulin options...]
# - gpulin streams INPUT through a ring of 4 resident chunks and writes WORKDIR/chunks/chunk_NNNNNN.tsv per CHUNK
#   input machines (tmp file + fsync + rename, so a chunk file is either complete or absent).
# - On restart (or after a crash) finished chunks are skipped; gpulin is restarted up to 5 times (60 s apart).
#   Keep CHUNK the same across restarts (chunk numbers depend on it). To stop: kill run_m2.sh first, then gpulin.
# - Device memory is capped by MEM_MB (slot count reduced to fit); the host process runs under a 16 GB MemoryMax scope.
# - When all chunks exist, every chunk is checked for its line count and input order (first column == input line).
#   WORKDIR/DONE is written at the end with the status summary.
# Start detached:  setsid nohup ./run_m2.sh ... > WORKDIR.log 2>&1 < /dev/null &
set -u
G=${GPULIN_DIR:-$HOME/bb7m1/gpulin}
[ $# -lt 6 ] && { sed -n 2,10p "$0"; exit 1; }
IN=$1; W=$2; MS=$3; LB=$4; SP=$5; K=$6; CH=${7:-65536}; MEM=${8:-6000}; EXTRA=("${@:9}")
mkdir -p "$W/chunks" "$W/logs"
# one driver per WORKDIR (a second one would collide on the chunk files and on GPU memory)
exec 9> "$W/.lock"; flock -n 9 || { echo "another run_m2.sh holds $W/.lock"; exit 1; }
echo "$(date '+%F %T') start: IN=$IN MAXSTEPS=$MS LINBUDGET=$LB SPANMAX=$SP K=$K CHUNK=$CH MEM_MB=$MEM extra=${EXTRA[*]:-}" | tee -a "$W/logs/driver.log"
# number of input machines (lines starting with a digit or '-', as gpulin/linref3)
NIN=$(grep -c '^[0-9-]' "$IN"); NCH=$(( (NIN + CH - 1) / CH ))
echo "machines $NIN chunks $NCH" | tee -a "$W/logs/driver.log"
# review fix: count / verify / concatenate only the expected chunk files 0..NCH-1 (stray files from another
# CHUNK or input used to satisfy the count, so a missing chunk was never recomputed and its line check was skipped)
chunk_list() { for ((c = 0; c < NCH; c++)); do printf '%s/chunks/chunk_%06d.tsv\n' "$W" $c; done; }
count_have() { local n=0 f; while read -r f; do [ -f "$f" ] && n=$((n + 1)); done < <(chunk_list); echo $n; }
stray=$(ls "$W/chunks" | grep '^chunk_[0-9]*\.tsv$' | sort | comm -23 - <(chunk_list | xargs -n1 basename | sort) | wc -l)
[ "$stray" -gt 0 ] && echo "WARNING: $stray chunk files outside 0..$((NCH - 1)) in $W/chunks (ignored)" | tee -a "$W/logs/driver.log"
rm -f "$W"/chunks/*.tmp
for try in 1 2 3 4 5 6; do
  have=$(count_have)
  [ "$have" -ge "$NCH" ] && break
  echo "$(date '+%F %T') try $try: $have/$NCH chunks present" | tee -a "$W/logs/driver.log"
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 \
    "$G/gpulin" -o "$W/chunks" -c "$CH" -n 4 -M "$MEM" "${EXTRA[@]}" "$IN" "$MS" "$LB" "$SP" "$K" 0 \
    2>> "$W/logs/gpulin_try$try.log"
  rc=$?; echo "$(date '+%F %T') gpulin exit $rc" | tee -a "$W/logs/driver.log"
  rm -f "$W"/chunks/*.tmp
  [ $rc -ne 0 ] && sleep 60  # e.g. GPU still busy / transient error
done
have=$(count_have)
[ "$have" -lt "$NCH" ] && { echo "INCOMPLETE $have/$NCH" | tee -a "$W/logs/driver.log"; exit 1; }
# verification (streaming, nothing held in memory): chunk line counts, then input order over all chunks
bad=0
for ((c = 0; c < NCH; c++)); do
  f=$(printf '%s/chunks/chunk_%06d.tsv' "$W" $c); want=$CH; [ $c -eq $((NCH - 1)) ] && want=$((NIN - c * CH))
  [ -f "$f" ] || { echo "BAD chunk $c: missing" | tee -a "$W/logs/driver.log"; bad=$((bad + 1)); continue; }
  n=$(wc -l < "$f"); [ "$n" -ne "$want" ] && { echo "BAD chunk $c: $n lines, want $want" | tee -a "$W/logs/driver.log"; bad=$((bad + 1)); }
done
if ! cmp -s <(grep '^[0-9-]' "$IN" | cut -f1 | cut -d' ' -f1 | tr -d '\r') <(chunk_list | xargs cat | cut -f1); then
  echo "BAD input order" | tee -a "$W/logs/driver.log"; bad=$((bad + 1)); fi
[ $bad -gt 0 ] && { echo "VERIFY FAILED ($bad)" | tee -a "$W/logs/driver.log"; exit 1; }
chunk_list | xargs cat | cut -f2 | sort | uniq -c > "$W/DONE"
echo "$(date '+%F %T') all $NCH chunks verified; status: $(tr -s ' \n' ' ' < "$W/DONE")" | tee -a "$W/logs/driver.log"
