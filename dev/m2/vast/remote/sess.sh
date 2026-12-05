#!/bin/bash
# sess.sh NAME CHUNK SPANMAX MEM_MB SLOTS
# One streaming gpulin session (same arguments as run_m2.sh: MAXSTEPS = LINBUDGET = 2^30, K 4096, -n 4, -c CHUNK, -M MEM_MB,
# plus the positional SLOTS cap). Input is a FIFO fed from sess/NAME/queue.txt: each line names /root/m2/in/LINE.txt
# (exactly CHUNK machines, except a final one), END closes the input. map.txt: "chunk_index<TAB>name".
set -u
M=/root/m2; S=$M/sess/$1; CH=$2; SP=$3; MEM=$4; SL=$5; MS=1073741824; K=4096
mkdir -p "$S/chunks"; cd "$S" || exit 1
exec 8> .lock; flock -n 8 || { echo "session $1 already running"; exit 1; }
[ -p in.fifo ] || mkfifo in.fifo
touch queue.txt map.txt
date +%s > gpustart
echo "$(date '+%F %T') start CH=$CH SPANMAX=$SP MEM=$MEM SLOTS=$SL" >> feeder.log
"$M/bin/gpulin" -o "$S/chunks" -c "$CH" -n 4 -M "$MEM" in.fifo $MS $MS "$SP" $K 0 "$SL" 2>> gpulin.log &
GP=$!; echo $GP > gpulin.pid
exec 3> in.fifo
i=0; waited=0
while :; do
  l=$(sed -n "$((i + 1))p" queue.txt)
  if [ -z "$l" ]; then
    waited=$((waited + 2)); [ $waited -gt 900 ] && { echo "$(date '+%F %T') queue starved 900 s, closing input" >> feeder.log; break; }
    sleep 2; continue
  fi
  waited=0
  [ "$l" = END ] && { echo "$(date '+%F %T') END" >> feeder.log; break; }
  f=$M/in/$l.txt
  [ -s "$f" ] || { echo "$(date '+%F %T') missing $f, closing input" >> feeder.log; break; }
  [ "${short:-0}" = 1 ] && { echo "$(date '+%F %T') previous input was short, closing input before $l" >> feeder.log; break; }
  n=$(grep -c '^[0-9-]' "$f"); [ "$n" -ne "$CH" ] && short=1
  cat "$f" >&3 || { echo "$(date '+%F %T') write failed" >> feeder.log; break; }
  printf '%d\t%s\n' $i "$l" >> map.txt; i=$((i + 1))
  echo "$(date '+%F %T') fed $l as chunk $i-1" >> feeder.log
done
exec 3>&-
wait $GP; rc=$?; echo $rc > gpulin.rc
echo "$(date '+%F %T') gpulin exit $rc" >> feeder.log
