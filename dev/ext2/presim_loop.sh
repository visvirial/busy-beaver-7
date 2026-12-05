#!/bin/bash
# presim_loop.sh: every 20 min, exact-simulate the new halters found so far (host_c, 4 jobs nice 19); exits after DONE
cd "$(dirname "$0")"; echo $$ > presim_loop.pid
while true; do
  d=0; [ -e DONE ] && d=1
  nice -n 19 python3 post2.py newhalt && cut -f1 post/in_new.tsv > post/new_tms.txt && bash presim.sh post/new_tms.txt
  [ $d = 1 ] && { echo "loop end $(date '+%F %T')"; exit 0; }
  sleep 1200
done
