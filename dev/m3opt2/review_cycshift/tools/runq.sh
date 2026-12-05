#!/bin/bash
# runq.sh P : run tools/queue.txt lines with P parallel slots (each job 1 thread)
cd $TMPWORK/m3opt2/review_cycshift
xargs -P "$1" -d '\n' -I{} bash -c '{}; echo "DONE $(date +%T) {}" >> runs/queue.done' < tools/queue.txt
echo ALLDONE >> runs/queue.done
