#!/bin/bash
# vssh.sh ID [cmd...]: ssh to an m2ext2 instance listed in hosts.tsv
H=$(dirname "$0")/hosts.tsv; I=$1; shift
read -r ip port <<< "$(awk -F'\t' -v i="$I" '$1==i{print $2, $3}' "$H")"
exec ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20 -o ServerAliveInterval=30 -p "$port" root@"$ip" "$@"
