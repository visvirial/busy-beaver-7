#!/bin/bash
# timing rerun of every cert on host_c (4 at once, 8G scope each): results_host_c_full.tsv
cd "$(dirname "$0")"
one() {
  id=$1; line=$(sed -n "${id}p" alljobs.tsv); set=$(cut -f2 <<<"$line"); cert=$(cut -f3- <<<"$line")
  out=$(echo "$cert" | OCAMLRUNPARAM=l=4G,s=32M timeout 7200 systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f "%M %x" -o tf.$id ./bverify 2>&1)
  rc=$?; [ -z "$out" ] && out="-	-	-	FAIL_rc$rc	-"
  echo -e "$id\t$set\t$out\t$(tail -1 tf.$id)\thost_c"; rm -f tf.$id
}
export -f one
seq 1 $(wc -l < alljobs.tsv) | xargs -P 4 -I{} bash -c 'one {}' > results_host_c_full.tsv
echo DONE >> results_host_c_full.tsv
