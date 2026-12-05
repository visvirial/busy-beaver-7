#!/bin/bash
# start_workers.sh BASE N [MEM=3G]: start N detached worker.py processes (ids w00..) on this host.
# Each worker exits when BASE/queue (and queue/long) is empty or BASE/STOP exists.
# Watch: pgrep -x -c bb7coqw (worker.py sets its comm) ; per-file results in BASE/results, failures in BASE/fail.
set -eu
BASE=$1; N=$2; MEM=${3:-3G}
BIN=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$BASE/wlog"
for i in $(seq 0 $((N-1))); do
  w=$(printf 'w%02d' $i)
  setsid nohup python3 "$BIN/worker.py" "$BASE" "$w" --mem "$MEM" >> "$BASE/wlog/$w.log" 2>&1 < /dev/null &
  echo $! > "$BASE/wlog/$w.pid"
done
sleep 1; echo "workers: $(pgrep -x -c bb7coqw || true)"
