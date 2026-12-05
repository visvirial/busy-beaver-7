#!/bin/bash
# queue5.sh (host_a, 1 thread): after queue4: overflow-check build on the full corpora (round-1 b7 sets + corpus2).
B=$TMPWORK/m3opt2/base; cd $B
while ps -u USERNAME -o args | grep -q '[q]ueue4.sh'; do sleep 20; done
echo "queue5 start $(date)"
TH=1 OUT=$B/runs/check2-full-ovf ./check2.sh bin/bouncer7.ovf full > runs/check2-full-ovf.log 2>&1; echo "ovf c2 full rc=$? $(date)"
TH=1 OUT=$B/runs/check-full-ovf r1harness/check.sh - bin/bouncer7.ovf full > runs/check-full-ovf.log 2>&1; echo "ovf r1 full rc=$? $(date)"
echo Q5DONE
