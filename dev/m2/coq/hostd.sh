#!/bin/bash
# hostd.sh BASE [NW=15] [THREADS=16]: per-host supervisor of the BusyCoq certification (launch 2026-11-30).
# Start/resume (detached):  setsid nohup ~/bb7coq/bin/hostd.sh BASE 15 16 >> BASE/hostd.out 2>&1 < /dev/null &
# Every 60 s:
#  1. plans the next BASE/in/<label>.tsv that has no plan/<label>.queued (prep_batch.sh, in the background, one at a time;
#     tcplan threads = THREADS - live workers, at least 1)
#  2. fallback.sh when fail/*.tsv exist (TC lemmas requeued with T_m1; final failures -> final_fail.tsv)
#  3. keeps NW workers (w00..) alive while queue/ or queue/long/ has files; a dead worker's claimed file in run/wNN/ is
#     put back into the queue before the worker is restarted
#  4. progress_host.py -> BASE/progress.tsv
#  5. BASE/FINISH (written by the host_c feeder when M2 is ALL_DONE and every batch was handed out) and nothing left
#     (no unplanned input, no prep, no queue, no claimed file, no worker, no fail file) -> BASE/HOST_DONE, exit.
# Stop: touch BASE/STOP (workers finish their current file, hostd exits). Faster: see RUN.md.
set -u
BASE=$1; NW=${2:-15}; THREADS=${3:-16}
BIN=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$BASE"/{in,plan,queue/long,run,results,logs,fail,done,wlog}
exec 9> "$BASE/.hostd.lock"; flock -n 9 || { echo "$(date '+%F %T') hostd already running"; exit 1; }
log() { echo "$(date '+%F %T') $*" >> "$BASE/hostd.log"; }
echo $$ > "$BASE/hostd.pid"; rm -f "$BASE/HOST_DONE"
log "hostd start pid $$ NW $NW THREADS $THREADS"
alive() { local pf=$BASE/wlog/$1.pid p; [ -s "$pf" ] || return 1; p=$(cat "$pf"); [ "$(cat /proc/$p/comm 2>/dev/null)" = bb7coqw ]; }
prep_alive() { [ -s "$BASE/prep.pid" ] && kill -0 "$(cat "$BASE/prep.pid")" 2>/dev/null; }
nq() { ls "$BASE"/queue/*.v "$BASE"/queue/long/*.v 2>/dev/null | wc -l; }
nlive() { local n=0 i; for i in $(seq 0 $((NW - 1))); do alive $(printf 'w%02d' $i) && n=$((n + 1)); done; echo $n; }
last_prog=0
while [ ! -e "$BASE/STOP" ]; do
  # 1. planning
  if ! prep_alive; then
    for f in "$BASE"/in/*.tsv; do
      [ -e "$f" ] || continue
      b=$(basename "$f" .tsv)
      [ -e "$BASE/plan/$b.queued" ] || [ -e "$BASE/plan/$b.prepfail" ] && continue
      np=$((THREADS - $(nlive))); [ "$(nq)" -gt 0 ] && np=$((THREADS - NW)); [ $np -lt 1 ] && np=1   # workers (re)start below
      log "prep $b: $(wc -l < "$f") rows, $np tcplan threads"
      ( if "$BIN/prep_batch.sh" "$BASE" "$b" "$f" $np 600 >> "$BASE/prep.log" 2>&1; then log "prep $b ok: $(tail -1 "$BASE/prep.log")"
        else log "prep $b FAILED (see prep.log)"; touch "$BASE/plan/$b.prepfail"; fi ) 9>&- &
      echo $! > "$BASE/prep.pid"
      break
    done
  fi
  # 2. fallback for failed lemmas
  if ls "$BASE"/fail/*.tsv > /dev/null 2>&1; then log "fallback: $("$BIN/fallback.sh" "$BASE" 2>&1 | tail -1)"; fi
  # 3. workers
  if [ "$(nq)" -gt 0 ]; then
    for i in $(seq 0 $((NW - 1))); do
      w=$(printf 'w%02d' $i); alive $w && continue
      [ "$(nq)" -gt 0 ] || break
      for v in "$BASE"/run/$w/*.v; do   # file claimed by a dead worker: back to the queue (idx first, then v)
        [ -e "$v" ] || continue
        n=$(basename "$v" .v); qd=$BASE/queue; [[ $n =~ _L[0-9]{5}$ ]] && qd=$BASE/queue/long
        [ -e "$BASE/run/$w/$n.idx" ] && mv "$BASE/run/$w/$n.idx" "$qd/" && mv "$v" "$qd/" && log "requeued stranded $n from $w"
      done
      rm -f "$BASE"/run/$w/* 2>/dev/null
      setsid nohup python3 "$BIN/worker.py" "$BASE" $w --mem 3G >> "$BASE/wlog/$w.log" 2>&1 < /dev/null 9>&- &
      echo $! > "$BASE/wlog/$w.pid"
      log "started $w pid $!"
    done
  fi
  # 4. progress (every 5 min)
  now=$(date +%s)
  if [ $((now - last_prog)) -ge 300 ]; then
    python3 "$BIN/progress_host.py" "$BASE" >> "$BASE/hostd.log" 2>&1 || log "progress_host failed"; last_prog=$now
  fi
  # 5. finish
  if [ -e "$BASE/FINISH" ] && ! prep_alive && [ "$(nq)" -eq 0 ] && [ "$(nlive)" -eq 0 ] \
     && ! ls "$BASE"/fail/*.tsv > /dev/null 2>&1 && ! ls "$BASE"/run/*/*.v > /dev/null 2>&1; then
    left=0
    for f in "$BASE"/in/*.tsv; do [ -e "$f" ] || continue; b=$(basename "$f" .tsv)
      [ -e "$BASE/plan/$b.queued" ] || [ -e "$BASE/plan/$b.prepfail" ] || left=1; done
    if [ $left -eq 0 ]; then
      python3 "$BIN/progress_host.py" "$BASE" >> "$BASE/hostd.log" 2>&1
      date '+%F %T' > "$BASE/HOST_DONE"; log "HOST_DONE"; exit 0
    fi
  fi
  sleep 60 9>&-
done
log "STOP seen, hostd exits (workers finish their current file)"
