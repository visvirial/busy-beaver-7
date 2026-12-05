#!/bin/bash
# Prefetch finished S4 job outputs from remote hosts in parallel (tar+gzip stream),
# verify sha256 in a staging dir, then copy into results/ without clobbering.
# The feeder's own rsync then only has to compare (size+mtime), so collection is fast.
R=$WORK/tools_bb7/m3/run
CFG=$R/vast/ssh_config
ST=$TMPWORK/s4prefetch/stage
LOG=$TMPWORK/s4prefetch/prefetch.log
mkdir -p $ST
one() {  # host job
  h=$1; sh=$2
  [ -e $R/results/$sh/s4.ok ] && return
  [ -e $ST/$sh.done ] && return
  d=$ST/$sh; rm -rf $d; mkdir -p $d
  if timeout 1500 ssh -n -F $CFG -o BatchMode=yes -o ConnectTimeout=30 $h \
       "cd /root/m3run/work/$sh/s4/out && tar cf - . | gzip -1" | tar xzf - -C $d \
     && (cd $d && sha256sum -c --quiet out.sha256 >/dev/null 2>&1); then
    mkdir -p $R/results/$sh/s4 && cp -p -n $d/* $R/results/$sh/s4/ && touch $ST/$sh.done
    echo "$(date '+%F %T') ok $h $sh" >> $LOG
  else
    echo "$(date '+%F %T') FAIL $h $sh" >> $LOG
  fi
  rm -rf $d
}
export -f one; export R CFG ST LOG
while true; do
  for h in v60 v75 v77 akash1 ak2 ak3 ak4 ak5 ak6 ak7 ak8 ak9; do
    timeout 120 ssh -n -F $CFG -o BatchMode=yes -o ConnectTimeout=30 $h \
      'ls /root/m3run/done/ 2>/dev/null | grep "s4.DONE$" | cut -d. -f1' 2>/dev/null | sed "s/^/$h /"
  done | while read h sh; do [ -e $R/results/$sh/s4.ok ] || [ -e $ST/$sh.done ] || echo "$h $sh"; done \
    | xargs -r -P 8 -n 2 bash -c 'one "$0" "$1"'
  [ -e $R/state/s4.ALL_DONE ] && { echo "$(date '+%F %T') ALL_DONE -> exit" >> $LOG; exit 0; }
  sleep 120
done
