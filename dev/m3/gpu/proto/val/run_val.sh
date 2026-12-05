#!/bin/bash
# full validation on residual 19,570 (host_c, 2 threads)
cd $WORK/tools_bb7/m3/gpu/proto
B=./bpf; IN=val/residual.txt
$B --check --threads 2 --time-limit 1e8 --space-limit 262144 --max-record-mb 512 $IN val/S3_check.tsv 2> val/S3_check.err; echo "S3 $?" >> val/done.txt
$B --check --threads 2 --time-limit 1e7 --space-limit 65536 --max-record-mb 256 $IN val/S2_check.tsv 2> val/S2_check.err; echo "S2 $?" >> val/done.txt
$B --nomacro --threads 2 --time-limit 1e7 --space-limit 65536 --max-record-mb 256 $IN val/S2_nomacro.tsv 2> val/S2_nomacro.err; echo "S2nm $?" >> val/done.txt
$B --first --threads 2 --time-limit 1e8 --space-limit 262144 --max-record-mb 512 $IN val/S3_first.tsv 2> val/S3_first.err; echo "S3first $?" >> val/done.txt
echo ALLDONE >> val/done.txt
