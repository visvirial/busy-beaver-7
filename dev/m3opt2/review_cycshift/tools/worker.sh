#!/bin/bash
# worker.sh : take the next line of tools/queue.txt (flock'd counter runs/queue.next) and run it; repeat until empty.
#   Start more workers to use more threads (each job = 1 thread).
cd $TMPWORK/m3opt2/review_cycshift
N=$(wc -l < tools/queue.txt)
while :; do
  i=$(flock runs/queue.lock bash -c 'i=$(cat runs/queue.next 2>/dev/null || echo 0); echo $((i+1)) > runs/queue.next; echo $i')
  [ "$i" -ge "$N" ] && break
  cmd=$(sed -n "$((i+1))p" tools/queue.txt)
  echo "START $(date +%T) $i $cmd" >> runs/queue.done
  bash -c "$cmd"
  echo "DONE $(date +%T) $i rc=$? $cmd" >> runs/queue.done
done
