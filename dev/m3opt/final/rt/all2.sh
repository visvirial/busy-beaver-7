#!/bin/bash
# resume after reboot (2026-12-04 ~22:26): rest of t5 (from --cycle-limit runs), t34, then abbench
cd $WORK/m3opt/final/rt
echo "start $(date)"
./t5b_rest.sh > t5b.log 2>&1; echo "t5b $(grep -c ^PASS t5b.log) pass, $(grep -c ^FAIL t5b.log) fail $(date)"
./t34_s3prod.sh > t34.log 2>&1; echo "t34 $(grep -c PASS t34.log) pass $(grep -c FAIL t34.log) fail $(date)"
echo ALL2_DONE
