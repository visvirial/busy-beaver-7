#!/bin/bash
# queue4.sh (host_a, 1 thread): after queue3: callgrind of the no-inline profiling build on icS3 (function-level split of
# check_cycle), then the A/B baseline: abbench2 r1final (A) vs a742cf7c host_a build (B), 3 repeats, --alt (1 thread).
B=$TMPWORK/m3opt2/base; cd $B
while ps -u USERNAME -o args | grep -q '[q]ueue3.sh'; do sleep 20; done
echo "queue4 start $(date)"
tools/build.sh b7noinl bin/bouncer7.noinl 1 > runs/build-noinl.log 2>&1; echo "noinl built rc=$?"
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
VG=$B/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$B/tools/vg/usr/libexec/valgrind
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 $VG --tool=callgrind --callgrind-out-file=prof/cgni.icS3.out bin/bouncer7.noinl --threads 1 $S3 bench2/icS3.in prof/cgni.icS3.tsv 2> prof/cgni.icS3.err
echo "callgrind noinl rc=$? $(date)"
tools/vg/usr/bin/callgrind_annotate --inclusive=yes prof/cgni.icS3.out > prof/cgni.icS3.incl.txt 2>&1
tools/vg/usr/bin/callgrind_annotate prof/cgni.icS3.out > prof/cgni.icS3.self.txt 2>&1
tools/vg/usr/bin/callgrind_annotate --tree=caller prof/cgni.icS3.out > prof/cgni.icS3.callers.txt 2>&1
OUT=$B/runs/ab2-base ./abbench2.sh bin/bouncer7.r1final bin/bouncer7.cur 3 --alt > runs/ab2-base.log 2>&1; echo "abbench2 base rc=$? $(date)"
echo Q4DONE
