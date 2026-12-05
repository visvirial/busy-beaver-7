#!/bin/bash
# queue2.sh (host_a, 1 thread at a time): after run_id.sh: expected outputs of corpus2 (production binary), check2 full of the
# a742cf7c build, prof2 + overflow-check builds, debug-build runs on the quick sets.
B=$TMPWORK/m3opt2/base; cd $B
while ps -u USERNAME -o args | grep -q '[r]un_id.sh'; do sleep 30; done
echo "queue2 start $(date)"
tools/mkexpected2.sh > runs/mkexpected2.log 2>&1; echo "mkexpected2 done $(date)"; cat runs/mkexpected2.log
TH=1 OUT=$B/runs/check2-full-cur ./check2.sh bin/bouncer7.cur full > runs/check2-full-cur.log 2>&1; echo "check2 full cur rc=$? $(date)"
tools/build.sh b7prof2 bin/bouncer7.prof2 1 > runs/build-prof2.log 2>&1; echo "prof2 built $(date)"
CARGO_PROFILE_RELEASE_OVERFLOW_CHECKS=true CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS=true tools/build.sh b7dbg bin/bouncer7.ovf 1 > runs/build-ovf.log 2>&1
echo "ovf built $(date)"; cat runs/build-ovf.log
TH=1 OUT=$B/runs/check-quick-ovf r1harness/check.sh - bin/bouncer7.ovf quick > runs/check-quick-ovf.log 2>&1; echo "ovf r1 quick rc=$? $(date)"
TH=1 OUT=$B/runs/check2-quick-ovf ./check2.sh bin/bouncer7.ovf quick > runs/check2-quick-ovf.log 2>&1; echo "ovf c2 quick rc=$? $(date)"
echo QDONE
