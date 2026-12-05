#!/bin/bash
# vssh.sh ID cmd... : ssh to a rented instance by Vast instance id (hosts.tsv)
H=$(dirname "$0")/hosts.tsv; read -r _ ip port _ < <(awk -v i="$1" '$1==i' "$H"); shift
exec ssh -n -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=30 -o ServerAliveCountMax=4 -p "$port" root@"$ip" "$@"
