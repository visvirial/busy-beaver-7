#!/bin/bash
# join.sh NAME DSEQ SLOTS ... (triples): ssh setup, Coq install, deploy, add to hosts.conf + guard list, then ONE feeder restart.
set -u
R=$WORK/tools_bb7/m3/run; A=$WORK/akash; cd $R
names=()
while [ $# -ge 3 ]; do
  n=$1 d=$2 s=$3; shift 3
  for t in $(seq 1 30); do
    st=$(python3 $A/akash.py status $d | tail -1)
    P=$(echo "$st" | grep -o '"externalPort": [0-9]*' | grep -o '[0-9]*'); H=$(echo "$st" | grep -o '"host": "[^"]*"' | cut -d'"' -f4)
    [ -n "$P" ] && python3 m3.py sshadd $n $H $P --key $A/id_akash >/dev/null && ssh -n -F vast/ssh_config $n true 2>/dev/null && break
    sleep 20
  done
  cpu=$(ssh -n -F vast/ssh_config $n 'grep -m1 "model name" /proc/cpuinfo | cut -d: -f2- | sed "s/^ *//"')
  if python3 $A/akash.py rawlease $d | grep -o 'akash1[a-z0-9]\{38\}' | sort -u | while read pv; do
       awk -F'\t' -v pv="$pv" -v cpu="$cpu" '!/^#/ && $1==pv && $2==cpu {f=1} END{exit !f}' $A/akash_blacklist.tsv && echo hit; done | grep -q hit; then
    echo "$n BLACKLISTED (dseq $d, $cpu): close it with 'python3 $A/akash.py close $d' and lease again"; continue
  fi
  scp -q -F vast/ssh_config bin/coq_setup.sh $n:/root/coq_setup.sh && ssh -n -F vast/ssh_config $n 'nohup bash /root/coq_setup.sh >/dev/null 2>&1 &' && echo "$n setup started ($H:$P)"
  names+=("$n:$d:$s")
done
for x in "${names[@]}"; do
  IFS=: read n d s <<< "$x"
  for t in $(seq 1 90); do ssh -n -F vast/ssh_config $n 'grep -q SETUP_DONE /root/coq_setup.log' 2>/dev/null && break; sleep 20; done
  ssh -n -F vast/ssh_config $n 'grep -q SETUP_DONE /root/coq_setup.log' || { echo "$n SETUP FAILED"; continue; }
  ssh -n -F vast/ssh_config $n 'grep "model name" /proc/cpuinfo | head -1; cat /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max'
  printf '%s\t@%s\t/root/m3run\t%s\t%s\t3G\t4G\t/root/.opam/bb/bin/coqc\tnosystemd\n' $n $n $s $s >> hosts.conf
  python3 m3.py deploy $n 2>&1 | tail -1
  printf '%s\t%s\t%s\takash\n' $n $d $(date -d '2026-12-05 18:00' +%s) >> vast/instances.tsv
done
n0=$(grep -c 'FEED.STOP -> exit' state/feed.log)
touch state/FEED.STOP
until [ $(grep -c 'FEED.STOP -> exit' state/feed.log) -gt $n0 ]; do sleep 10; done
./start.sh --mode s4; echo "restarted $(date +%T)"
