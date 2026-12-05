#!/bin/bash
# join_s4host.sh NAME : wait until the S4 work dir on NAME is empty (all jobs collected), retire it from M3,
# build the verification tree there (GitHub + delta.tar), check the tree hash, start its list (56 jobs).
h=$1; W=$TMPWORK/s4verify; R=$WORK/tools_bb7/m3/run; C="-F $R/vast/ssh_config -o BatchMode=yes -o ConnectTimeout=30"
until [ "$(ssh -n $C $h 'ls /root/m3run/work 2>/dev/null | wc -l')" = 0 ]; do sleep 60; done
echo "$(date +%T) $h S4 work empty"
(cd $R && timeout 900 python3 m3.py --rundir . retire $h 2>&1 | tail -1)
scp -q $C $W/delta.tar $W/setup_remote.sh $h:/root/
t=$(ssh -n $C $h 'bash /root/setup_remote.sh >/dev/null && cd /root/bbverify && find repo -type f ! -path "*/.git/*" ! -name .git -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | grep -v __pycache__ | sha256sum | cut -d" " -f1')
[ "$t" = "$(cut -d' ' -f1 $W/tree_nopyc.sha256)" ] || { echo "$h TREE MISMATCH $t"; exit 1; }
scp -q $C $W/bal/list_$h.txt $h:/root/bbverify/
timeout 30 ssh -n -f $C $h "cd /root/bbverify && REAL_COQC=/root/.opam/bb/bin/coqc setsid nohup nice -n 19 ./run_host.sh list_$h.txt 56 > run.log 2>&1 < /dev/null &"
printf '%s\t/root/bbverify\n' $h >> $W/hosts.txt
sleep 5; echo "$(date +%T) $h started: $(ssh -n $C $h 'head -1 /root/bbverify/run.log | cut -c1-90')"
