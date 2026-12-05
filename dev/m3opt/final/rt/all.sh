#!/bin/bash
cd $WORK/m3opt/final/rt
echo "start $(date)"
./t1_grid.sh > t1.log 2>&1; echo "t1 $(grep -c ^PASS t1.log) pass, $(grep -c ^FAIL t1.log) fail $(date)"
./t2_edge.sh > t2.log 2>&1; echo "t2 $(tail -1 t2.log) $(date)"
OUT=$PWD/o/chk_quick ../../base/check.sh - ./b7_checkenum quick > t6_checkenum.log 2>&1; echo "t6 checkenum $(tail -1 t6_checkenum.log) $(date)"
OUT=$PWD/o/slow_quick ../../base/check.sh - ./b7_slowsplit quick > t6_slowsplit.log 2>&1; echo "t6 slowsplit $(tail -1 t6_slowsplit.log) $(date)"
./t5_misc.sh > t5.log 2>&1; echo "t5 $(grep -c ^PASS t5.log) pass, $(grep -c ^FAIL t5.log) fail $(date)"
./t34_s3prod.sh > t34.log 2>&1; echo "t34 $(grep -c PASS t34.log) pass $(grep -c FAIL t34.log) fail $(date)"
echo ALL_TESTS_DONE
