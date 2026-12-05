#!/bin/bash
# drv_test.sh: run_m2.sh restart tests. ref = direct gpulin; T2 = SIGKILL gpulin only (driver retries);
# T3 = kill driver then gpulin, restart; T4 = second driver on a locked WORKDIR; T5 = stray / mismatched chunk files.
G=~/bb7m1/gpulin; D=$SCRATCH/bb7m2/review/drv; IN=$SCRATCH/bb7m2/review/in/sample20k.txt
mkdir -p $D; cd $D; rm -rf w2 w3 w5
P="33554432 33554432 65536 4096"
gpid() { ps -o pid=,args= -C gpulin | awk -v w="$1" 'index($0, w) {print $1}'; }
$G/gpulin -M 300 $IN $P 0 > ref.tsv 2> ref.log; echo "ref $(wc -l < ref.tsv) $(tail -1 ref.log | cut -c1-90)"
# T2
setsid $G/run_m2.sh $IN $D/w2 $P 500 300 > w2.log 2>&1 < /dev/null & DR=$!
sleep 12; p=$(gpid $D/w2); echo "T2 kill gpulin $p, chunks $(ls w2/chunks | wc -l)"; kill -9 $p
while kill -0 $DR 2>/dev/null; do sleep 5; done
cat w2/chunks/chunk_*.tsv | cmp - ref.tsv && echo "T2 same"; tail -3 w2/logs/driver.log
# T3 + T4
setsid $G/run_m2.sh $IN $D/w3 $P 500 300 > w3.log 2>&1 < /dev/null & DR=$!
sleep 10; $G/run_m2.sh $IN $D/w3 $P 500 300 > w3b.log 2>&1; echo "T4 second driver rc=$? $(cat w3b.log | tail -1)"
p=$(gpid $D/w3); kill $DR; sleep 1; echo "T3 kill driver $DR then gpulin $p, chunks $(ls w3/chunks | wc -l)"; kill -9 $p; sleep 2
ls w3/chunks | grep -c tmp
$G/run_m2.sh $IN $D/w3 $P 500 300 > w3c.log 2>&1; echo "T3 restart rc=$?"
cat w3/chunks/chunk_*.tsv | cmp - ref.tsv && echo "T3 same"; tail -2 w3/logs/driver.log
# T5: stray extra chunk + one missing chunk -> must fail verification
mkdir -p w5; cp -r w3/chunks w5/; cp w5/chunks/chunk_000003.tsv w5/chunks/chunk_000099.tsv
mv w5/chunks/chunk_000005.tsv w5/c5.save
$G/run_m2.sh $IN $D/w5 $P 500 300 > w5.log 2>&1; echo "T5 rc=$?"; tail -4 w5/logs/driver.log
echo DRV_DONE
