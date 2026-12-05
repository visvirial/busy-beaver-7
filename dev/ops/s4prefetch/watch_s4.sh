#!/bin/bash
# S4 watcher: exits (=> notification) on ALL_DONE, feeder death, failed jobs, or prefetch death.
R=$WORK/tools_bb7/m3/run; L=$WORK/watch/m3_watch.log
while true; do
  s=$(cd $R && timeout 300 python3 m3.py --rundir . status --brief --mode s4 2>&1 | tail -1)
  pf=$(systemctl --user is-active bb7-s4prefetch.scope 2>/dev/null)
  fa=$(kill -0 27552 2>/dev/null && echo alive || echo dead)
  echo "$(date '+%F %T') $s | feeder $fa | prefetch $pf" >> $L
  [ -e $R/state/s4.ALL_DONE ] && { echo "S4 ALL_DONE"; tail -2 $L; exit 0; }
  [ $fa = dead ] && { echo "FEEDER DEAD"; tail -3 $L; exit 1; }
  case "$s" in *"failed jobs"*[1-9]*|*FAILED*job*) echo "FAILED JOBS: $s"; exit 1;; esac
  [ "$pf" != active ] && { echo "PREFETCH STOPPED ($pf)"; tail -3 $TMPWORK/s4prefetch/prefetch.log; exit 1; }
  sleep 600
done
