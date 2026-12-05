#!/bin/bash
# Combined watcher (every 20 min): exits with a message on the first event that needs attention.
R=$WORK/tools_bb7/m2
prpr=""; lastp=""; stale=0
exn0=$(grep -c EXCEPTION $R/ext/logs/ext.log 2>/dev/null); exn0=${exn0:-0}
fail0=${FAIL0:-0}
while true; do
  ts=$(date '+%m/%d %H:%M')
  # M2
  m=$(ssh -n -o ConnectTimeout=20 host_a 'cd $SCRATCH/bb7m2; [ -e ALL_DONE ] && echo ALL_DONE; [ -e FAILED ] && echo FAILED; awk -F"\t" "NR>1{b+=\$8;h+=\$9}END{print \"bad=\"b+0\" hm=\"h+0}" progress.tsv' 2>&1)
  case "$m" in *ALL_DONE*) [ -e $R/final/.seen_all_done ] || { mkdir -p $R/final; touch $R/final/.seen_all_done; echo "$ts M2 ALL_DONE"; exit 0; };; *FAILED*) echo "$ts M2 FAILED: $m"; exit 1;; esac
  echo "$m" | grep -qE 'bad=[1-9]|hm=[1-9]' && { echo "$ts M2 cert/halt errors: $m"; exit 1; }
  # GPU driver + watchdog (until the driver hands everything off)
  if ! grep -q 'no live instances, exit' $R/vast/logs/driver.log && [ ! -e $R/vast/MANUAL_HOLD ]; then
    kill -0 $(cat $R/vast/watchdog.pid 2>/dev/null) 2>/dev/null || { echo "$ts vast GPU watchdog dead"; exit 1; }
    age=$(( $(date +%s) - $(stat -c %Y $R/vast/logs/driver.log) ))
    [ $age -gt 2700 ] && { echo "$ts GPU driver log silent for $((age/60)) min (stuck?): $(tail -1 $R/vast/logs/driver.log | cut -c1-200)"; exit 1; }
  fi
  # M2-ext (long halting search)
  if [ -e $R/ext/ext.pid ] && [ ! -e $R/ext/EXT_DONE_SEEN ]; then
    [ -e $R/ext/EXT_DONE ] && { touch $R/ext/EXT_DONE_SEEN; echo "$ts M2-ext EXT_DONE"; exit 0; }
    kill -0 $(cat $R/ext/ext.pid) 2>/dev/null || { echo "$ts M2-ext controller dead"; exit 1; }
    exn=$(grep -c EXCEPTION $R/ext/logs/ext.log 2>/dev/null); exn=${exn:-0}
    [ "$exn" -gt "$exn0" ] && { echo "$ts M2-ext exception: $(grep EXCEPTION $R/ext/logs/ext.log | tail -1 | cut -c1-300)"; exit 1; }
  fi
  if [ ! -e $R/coq/OLD_RUN_STOPPED ]; then
  # Coq
  [ -e $R/coq/COQ_ALL_DONE ] && { echo "$ts COQ_ALL_DONE"; exit 0; }
  [ -e $R/coq/COQ_FAILED ] && { echo "$ts COQ_FAILED: $(head -c 300 $R/coq/COQ_FAILED)"; exit 1; }
  kill -0 $(cat $R/coq/feed.pid 2>/dev/null) 2>/dev/null || { echo "$ts coqfeed dead"; exit 1; }
  kill -0 $(cat $R/coq/vast_hosts/guard.pid 2>/dev/null) 2>/dev/null || ! vastai show instances --raw 2>/dev/null | grep -q '"m2coq"' || { echo "$ts vast_guard dead while m2coq instances exist"; exit 1; }
  p=$(timeout 300 bash $R/coq/coqstatus.sh 2>/dev/null | tail -1)
  f=$(echo "$p" | grep -oE 'failed [0-9]+' | grep -oE '[0-9]+'); [ "${f:-0}" -gt "$fail0" ] && { echo "$ts Coq failures increased ($fail0 -> $f): $p"; exit 1; }
  pv=$(echo "$p" | grep -oE 'proven [0-9]+'); if [ -n "$pv" ] && [ "$pv" = "$lastp" ]; then stale=$((stale+1)); else stale=0; lastp=$pv; fi
  [ $stale -ge 9 ] && { echo "$ts Coq stalled 3h: $p"; exit 1; }
  # pubsync
  [ -e $R/coq/pubsync.FAILED ] && { echo "$ts pubsync FAILED: $(head -c 300 $R/coq/pubsync.FAILED)"; exit 1; }
  kill -0 $(cat $R/coq/pubsync.pid 2>/dev/null) 2>/dev/null || [ -e $R/coq/COQ_ALL_DONE ] || { echo "$ts pubsync dead"; exit 1; }
  fi
  # Vast spend (this project's labels only)
  v=$(vastai show instances --raw 2>/dev/null | python3 -c "
import sys,json,time
d=[o for o in json.load(sys.stdin) if o.get('label') in ('m2gpu','m2coq')]
c=sum((o.get('dph_total') or 0)*(time.time()-(o.get('start_date') or time.time()))/3600 for o in d)
print(len(d), round(c,1))" 2>/dev/null)
  set -- $v; python3 -c "import sys; sys.exit(0 if int('${1:-0}')>6 or float('${2:-0}')>150 else 1)" && { echo "$ts VAST spend alert: n=$1 cost=\$$2"; exit 1; }
  # PR 126 (bb7-framework)
  s=$(for n in 126 127; do gh pr view $n -R ccz181078/busycoq --json state,comments,reviews -q "\"#$n \\(.state) c=\\(.comments|length) r=\\(.reviews|length)\"" 2>/dev/null; done | tr '\n' ' ')
  [ -z "$prpr" ] && prpr=$s; [ -n "$s" ] && [ "$s" != "$prpr" ] && { echo "$ts PR #126/#127 changed: $prpr -> $s"; exit 0; }
  # host_c memory
  a=$(awk '/MemAvailable/{print int($2/1048576)}' /proc/meminfo); [ "$a" -lt 12 ] && { echo "$ts host_c LOW MEMORY ${a}GB"; ps -eo pid,rss,args --sort=-rss | head -6 | cut -c1-150; exit 1; }
  sleep 1200
done
