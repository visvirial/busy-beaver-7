#!/bin/bash
cd ~/bb7m1/measure
( for t in $(cat halts.txt); do echo "H $t"; done; ls vq2/*.vl | sed "s/^/V /" ) | xargs -P 16 -L 1 bash -c 'if [ "$0" = V ]; then python3 -I verify_lin.py $1 > $1.res 2>&1; else python3 -I halt_check.py $1 4300000000 > vq2/h_$1.res 2>&1; fi'
echo V3DONE
