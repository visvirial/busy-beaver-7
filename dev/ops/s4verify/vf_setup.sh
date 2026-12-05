#!/bin/bash
# vf_setup.sh NAME DSEQ : ssh setup, blacklist check, Coq install, benchmark, verification tree (GitHub + delta.tar)
set -u
n=$1 d=$2; R=$WORK/tools_bb7/m3/run; A=$WORK/akash; W=$TMPWORK/s4verify; cd $R
C="-F vast/ssh_config -o BatchMode=yes -o ConnectTimeout=30"
for t in $(seq 1 40); do
  st=$(python3 $A/akash.py status $d | tail -1)
  P=$(echo "$st" | grep -o '"externalPort": [0-9]*' | grep -o '[0-9]*'); H=$(echo "$st" | grep -o '"host": "[^"]*"' | cut -d'"' -f4)
  [ -n "$P" ] && python3 m3.py sshadd $n $H $P --key $A/id_akash >/dev/null && ssh -n $C $n true 2>/dev/null && break
  sleep 20
done
ssh -n $C $n true || { echo "$n NO SSH"; exit 1; }
cpu=$(ssh -n $C $n 'grep -m1 "model name" /proc/cpuinfo | cut -d: -f2- | sed "s/^ *//"')
echo "$n $H:$P cpu=$cpu cgroup=$(ssh -n $C $n 'cat /sys/fs/cgroup/cpu.max')"
if python3 $A/akash.py rawlease $d | grep -o 'akash1[a-z0-9]\{38\}' | sort -u | while read pv; do
     awk -F'\t' -v pv="$pv" -v cpu="$cpu" '!/^#/ && $1==pv && $2==cpu {f=1} END{exit !f}' $A/akash_blacklist.tsv && echo hit; done | grep -q hit; then
  echo "$n BLACKLISTED"; exit 3
fi
scp -q $C bin/coq_setup.sh $n:/root/coq_setup.sh && ssh -n $C $n 'nohup bash /root/coq_setup.sh >/dev/null 2>&1 &'
scp -q $C $W/delta.tar $W/setup_remote.sh $n:/root/
for t in $(seq 1 90); do ssh -n $C $n 'grep -q SETUP_DONE /root/coq_setup.log' 2>/dev/null && break; sleep 20; done
ssh -n $C $n 'grep -q SETUP_DONE /root/coq_setup.log' || { echo "$n SETUP FAILED"; exit 1; }
# quick benchmark: 64 parallel sha256 loops vs expectation (cpu speed sanity), and download speed
ssh -n $C $n 'echo bench $( { time (seq 64 | xargs -P 64 -I{} sh -c "head -c 300000000 /dev/zero | sha256sum >/dev/null") ; } 2>&1 | grep real )'
ssh -n $C $n 'echo dl $(curl -s -o /dev/null -w "%{speed_download}" https://github.com/coq/coq/archive/refs/tags/V8.20.1.tar.gz) B/s'
h=$(ssh -n $C $n 'bash /root/setup_remote.sh >/dev/null && cd /root/bbverify && find repo -type f ! -path "*/.git/*" ! -name .git -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | grep -v __pycache__ | sha256sum | cut -d" " -f1')
echo "$n tree $h"
