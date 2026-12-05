#!/bin/bash
# queue.sh W: worker W of the review queue (each worker = 1 thread)
R=$TMPWORK/m3opt2/review_cycalgo; cd "$R"
P=$R/../base/bin/bouncer7.prod; V=$R/bin/bouncer7.rv; C=$R/../cycalgo/bin/bouncer7.ca4
sc() { systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 "$@"; }
case $1 in
  2) tools/runset.sh $V cyc3 S3; tools/runset.sh $V dec3 S3; tools/runset.sh $C cyc3 S3 ;;
  3) sc tools/bnd.sh $P $V 0 1; LIST=bnd2 sc tools/bnd.sh $P $V 0 1 ;;
  4) sc tools/grid.sh $P $V ;;
  1b) tools/runset.sh $V cyc4 S4; tools/runset.sh $V uni4 S4 ;;
esac
echo "worker $1 finished $(date)"
