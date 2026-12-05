#!/bin/bash
# host_c helper: process alljobs.tsv from the highest id downward (4 at once, 8G scope each).
# stops picking new ids once host_b's results contain an id >= the next id (meeting point).
cd "$(dirname "$0")"
one() {
  id=$1; line=$(sed -n "${id}p" alljobs.tsv); set=$(cut -f2 <<<"$line"); cert=$(cut -f3- <<<"$line")
  [ -e stop_host_c ] && [ "$id" -le "$(cat stop_host_c)" ] && exit 0
  out=$(echo "$cert" | OCAMLRUNPARAM=l=4G,s=32M timeout 7200 systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f "%M %x" -o t.$id ./bverify 2>&1)
  rc=$?; [ -z "$out" ] && out="-	-	-	FAIL_rc$rc	-"
  echo -e "$id\t$set\t$out\t$(tail -1 t.$id)"; rm -f t.$id
}
export -f one
seq $(wc -l < alljobs.tsv) -1 1 | xargs -P 4 -I{} bash -c 'one {}' >> results_host_c.tsv
