#!/bin/bash
# autolease.sh CPU MEM DISK MAXPRICE TAG PROVIDER PRICE_LIMIT_UACT : create a deployment, wait up to 4 min for a bid
# from PROVIDER at <= PRICE_LIMIT, lease it at once; otherwise close the deployment. Prints "LEASED dseq TAG" or "NONE".
cd "$(dirname "$0")"
d=$(python3 akash.py create $1 $2 $3 $4 m3$5 | python3 -c 'import json,sys;print(json.load(sys.stdin)["dseq"])') || exit 1
for t in $(seq 1 24); do
  sleep 10
  p=$(python3 akash.py bids $d | awk -v pr="$6" '$1==pr{print $3}')
  if [ -n "$p" ] && awk -v p="$p" -v l="$7" 'BEGIN{exit !(p<=l)}'; then
    if python3 akash.py lease $d $6 >/dev/null; then echo "LEASED $d $5 $p"; echo "$(date '+%F %T') LEASED $d $5 $p" >> deploy.log; exit 0; fi
  fi
done
python3 akash.py close $d >/dev/null; echo "NONE $d $5"
