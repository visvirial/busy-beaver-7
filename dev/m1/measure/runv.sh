#!/bin/bash
# one task per line: verify_lin.py on each certificate, halt_check.py on each halter; 16 parallel jobs
cd ~/bb7m1/measure; rm -f vq/*
i=0; cat ext758_g28.vl rest_g30.vl | sort -t$'\t' -k5,5nr | while IFS= read -r l; do i=$((i+1)); printf "%s\n" "$l" > vq/v$i.vl; echo "V vq/v$i.vl"; done > tasks.txt
for t in $(cat halt7.txt); do echo "H $t"; done >> tasks.txt
cat tasks.txt | (grep ^H; grep ^V) | xargs -P 16 -L 1 bash -c 'if [ "$0" = V ]; then python3 -I verify_lin.py $1 > $1.res 2>&1; else python3 -I halt_check.py $1 1100000000 > vq/h_$1.res 2>&1; fi'
echo ALLDONE
