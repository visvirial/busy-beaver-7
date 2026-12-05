#!/bin/bash
# m3hostd.sh BASE  -- per-host M3 job daemon (one per host). Keeps up to SLOTS shard jobs running from BASE/queue/.
#   Start (detached, idempotent: a lock prevents a second copy):
#     setsid nohup systemd-run --user --scope -q -p MemoryMax=1G -p MemorySwapMax=0 nice -n 19 BASE/bin/m3hostd.sh BASE \
#       >> BASE/hostd.out 2>&1 < /dev/null &
#   Config (re-read every loop, so it can be changed while running): BASE/slots.s3, BASE/slots.s4, BASE/jobmem.s3, BASE/jobmem.s4
#   Queue entry: BASE/queue/<shard>.<mode>  (written by the host_c feeder after the input is in BASE/in/)
#   A job ends with BASE/done/<shard>.<mode>.DONE or .FAILED. A job that dies without either (OOM of the whole scope,
#   kill, reboot) is restarted (it resumes from its .done stage markers) up to MAXTRY times, then marked FAILED.
#   Stop: touch BASE/STOP  -> no new jobs; hostd exits when no job of its own is running (running jobs finish).
#   Hard stop (jobs too): touch BASE/STOP; systemctl --user stop 'm3j-*'   (jobs resume from .done markers on restart)
#   Container hosts (2026-12-04): if BASE/NOSYSTEMD exists (written by m3.py deploy for hosts.conf flag nosystemd), a job is
#     started as  setsid nohup nice -n 19 prlimit --as=<jobmem> m3job.sh ...  (no systemd there; the address-space limit is
#     per process and is inherited by bpf/bouncer7/bbatch/coqc; an allocation over it fails (rc 134, no core: --core=0) -> the job FAILs, like an OOM
#     kill in the scope). hostd itself is then started with setsid nohup nice -n 19. Hard stop: BASE/bin/m3kill.sh BASE.
#     Without BASE/NOSYSTEMD nothing changes.
set -uo pipefail
BASE=$1; BIN=$BASE/bin; MAXTRY=${MAXTRY:-3}
mkdir -p "$BASE"/{queue,done,run,logs,in,work}
exec 9> "$BASE/hostd.lock"
flock -n 9 || { echo "$(date '+%F %T') hostd already running" >&2; exit 0; }
log() { echo "$(date '+%F %T') $*" >> "$BASE/hostd.log"; }
log "hostd start pid $$"
alive() {  # run/<job>.pid holds the pid of `systemd-run --scope ... m3job.sh` (it execs, so it is m3job.sh's pid)
  local p; p=$(cat "$BASE/run/$1.pid" 2>/dev/null) || return 1
  [ -n "$p" ] && kill -0 "$p" 2>/dev/null && tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q "m3job.sh $BASE ${1%.*} ${1##*.}"
}
while true; do
  date +%s > "$BASE/hostd.alive"
  nrun=0; declare -A running=()
  for pf in "$BASE"/run/*.pid; do
    [ -e "$pf" ] || continue
    j=$(basename "$pf" .pid)
    if alive "$j"; then running[$j]=1; nrun=$((nrun+1)); continue; fi
    rm -f "$pf"
    if [ -e "$BASE/done/$j.DONE" ] || [ -e "$BASE/done/$j.FAILED" ] || [ ! -e "$BASE/queue/$j" ]; then
      # finished (m3job.sh removes its queue entry before writing DONE/FAILED; the feeder may already have collected it)
      rm -f "$BASE/queue/$j" "$BASE/run/$j.try"; log "job $j finished: $(ls "$BASE/done/$j".* 2>/dev/null | sed 's/.*\.//' | tr '\n' ' ')"
    else
      t=$(cat "$BASE/run/$j.try" 2>/dev/null || echo 0)
      if [ "$t" -ge "$MAXTRY" ]; then
        echo "$(date '+%F %T') died $t times without DONE/FAILED (see logs/$j.log, work/)" > "$BASE/done/$j.FAILED"
        rm -f "$BASE/queue/$j"; log "job $j died $t times -> FAILED"
      else log "job $j died without marker (try $t) -> requeue"; fi
    fi
  done
  if [ -e "$BASE/STOP" ]; then
    [ $nrun = 0 ] && { log "STOP and no running job -> exit"; rm -f "$BASE/hostd.alive"; exit 0; }
    sleep 20; unset running; continue
  fi
  for mode in s3 s4; do
    slots=$(cat "$BASE/slots.$mode" 2>/dev/null || echo 1); mem=$(cat "$BASE/jobmem.$mode" 2>/dev/null || echo 3G)
    nmode=0; for j in "${!running[@]}"; do [ "${j##*.}" = $mode ] && nmode=$((nmode+1)); done
    for q in $(ls "$BASE/queue" 2>/dev/null | grep "\.$mode\$" | sort); do
      [ $nmode -ge "$slots" ] && break
      [ -n "${running[$q]:-}" ] && continue
      if [ -e "$BASE/done/$q.DONE" ]; then rm -f "$BASE/queue/$q"; continue; fi
      [ -e "$BASE/done/$q.FAILED" ] && { rm -f "$BASE/queue/$q"; continue; }
      sh=${q%.*}
      t=$(( $(cat "$BASE/run/$q.try" 2>/dev/null || echo 0) + 1 )); echo $t > "$BASE/run/$q.try"
      if [ -e "$BASE/NOSYSTEMD" ]; then
        asb=$(numfmt --from=iec "$mem" 2>/dev/null); [ -n "$asb" ] || { log "bad jobmem $mem -> 4G"; asb=4294967296; }
        setsid nohup nice -n 19 prlimit --as="$asb" --core=0 -- "$BIN/m3job.sh" "$BASE" "$sh" "$mode" >> "$BASE/logs/$q.log" 2>&1 < /dev/null &
      else
      setsid nohup systemd-run --user --scope -q --unit="m3j-$sh-$mode-$(date +%s)-$t" -p MemoryMax="$mem" -p MemorySwapMax=0 \
        -p OOMPolicy=continue nice -n 19 "$BIN/m3job.sh" "$BASE" "$sh" "$mode" >> "$BASE/logs/$q.log" 2>&1 < /dev/null &
      fi
      echo $! > "$BASE/run/$q.pid"; running[$q]=1; nmode=$((nmode+1)); nrun=$((nrun+1))
      log "launch $q try $t pid $! mem $mem"
      sleep 1
    done
  done
  unset running
  sleep 20
done
