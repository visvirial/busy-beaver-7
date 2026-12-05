#!/bin/bash
# run_id.sh: (host_a, 1 thread) check.sh quick for the a742cf7c build, then prof runs on sets/id3.in and sets/id4.in
B=$TMPWORK/m3opt2/base; cd $B; mkdir -p runs
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
echo "start $(date)"
TH=1 OUT=$B/runs/check-quick-cur r1harness/check.sh bin/bpf.cur bin/bouncer7.cur quick > runs/check-quick-cur.log 2>&1; echo "check rc=$? $(date)"
for st in 3 4; do
  eval A=\$S$st
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 /usr/bin/time -f "%e %U %M" -o runs/id$st.time \
    bin/bouncer7.prof --threads 1 $A --certs runs/id$st.certs sets/id$st.in runs/id$st.tsv 2> runs/id$st.prof
  echo "id$st rc=$? $(date)"
done
echo DONE
