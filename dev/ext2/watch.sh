#!/bin/bash
# watch.sh: every 10 min, restart ext2.py if it died before DONE (lock prevents doubles); exits after DONE+POST_DONE or after 2026-12-06 08:00
cd "$(dirname "$0")"; echo $$ > watch.pid
end=$(date -d '2026-12-06 08:00' +%s)
while [ "$(date +%s)" -lt "$end" ]; do
  if [ ! -e DONE ] && ! ps -p "$(cat ext2.pid 2>/dev/null)" > /dev/null 2>&1; then
    echo "$(date '+%F %T') ext2.py not running -> restart" >> logs/watch.log
    setsid nohup systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 nice -n 19 python3 ext2.py >> logs/ext2.out 2>&1 < /dev/null &
  fi
  [ -e DONE ] && [ -e POST_DONE ] && exit 0
  sleep 600
done
