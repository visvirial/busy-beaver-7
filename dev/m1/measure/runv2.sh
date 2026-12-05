#!/bin/bash
cd ~/bb7m1/measure; grep ^V tasks.txt | cut -d" " -f2 | xargs -P 9 -I{} sh -c "python3 -I verify_lin.py {} > {}.res 2>&1"
echo VDONE
