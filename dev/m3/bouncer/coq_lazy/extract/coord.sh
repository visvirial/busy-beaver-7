#!/bin/bash
# stop both runners when they meet; then wait for in-flight jobs
cd "$(dirname "$0")"
while true; do
  c=$(ssh -n -o ConnectTimeout=10 host_b "cut -f1 /tmp/b7lazy/ext/results.tsv | grep -v DONE | sort -n | tail -1")
  r=$(cut -f1 results_host_c.tsv 2>/dev/null | sort -n | head -1); r=${r:-99999}
  if [ -n "$c" ] && [ $((c + 8)) -ge $((r - 6)) ]; then
    echo $((c + 8)) > stop_host_c
    ssh -n host_b 'pkill -f "^xargs -P 6 -I\{\} bash -c one"'
    echo "met: host_b max=$c host_c min=$r $(date +%H:%M)"; break
  fi
  sleep 30
done
while pgrep -x bverify >/dev/null || ssh -n host_b 'pgrep -x bverify' >/dev/null; do sleep 20; done
echo "all finished $(date +%H:%M)"
