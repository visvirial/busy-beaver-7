#!/bin/bash
# queue3.sh (host_a, 1 thread): build prof2, prof2 counters on cycS3/cycS4, callgrind profile of bouncer7.cur on icS3/icS4.
B=$TMPWORK/m3opt2/base; cd $B
echo "queue3 start $(date)"
tools/build.sh b7prof2 bin/bouncer7.prof2 1 > runs/build-prof2.log 2>&1; echo "prof2 built rc=$?"
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
S4="--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --max-candidates 100"
args() { case $1 in *S3) echo "$S3" ;; *S4) echo "$S4" ;; esac; }
sc() { systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 "$@"; }
mkdir -p prof
for p in cycS3 cycS4; do
  sc bin/bouncer7.prof2 --threads 1 $(args $p) bench2/$p.in prof/prof2.$p.tsv 2> prof/prof2.$p.err; echo "prof2 $p rc=$? $(date)"; done
VG=$B/tools/vg/usr/bin/valgrind; export VALGRIND_LIB=$B/tools/vg/usr/libexec/valgrind
for p in icS3 icS4; do
  sc $VG --tool=callgrind --dump-instr=yes --callgrind-out-file=prof/cg.$p.out bin/bouncer7.cur --threads 1 $(args $p) bench2/$p.in prof/cg.$p.tsv 2> prof/cg.$p.err
  echo "callgrind $p rc=$? $(date)"
  tools/vg/usr/bin/callgrind_annotate --inclusive=yes prof/cg.$p.out > prof/cg.$p.incl.txt 2>&1
  tools/vg/usr/bin/callgrind_annotate prof/cg.$p.out > prof/cg.$p.self.txt 2>&1
  tools/vg/usr/bin/callgrind_annotate --auto=yes --show-percs=yes prof/cg.$p.out > prof/cg.$p.lines.txt 2>&1
done
echo Q3DONE
