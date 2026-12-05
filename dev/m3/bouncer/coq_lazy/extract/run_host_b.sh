#!/bin/bash
# run on host_b: each cert = own process in its own memory-capped scope, 6 at once, 2 h timeout per cert
cd /tmp/b7lazy/ext
one() {
  line=$(sed -n "${1}p" alljobs.tsv); id=$(cut -f1 <<<"$line"); set=$(cut -f2 <<<"$line"); cert=$(cut -f3- <<<"$line")
  out=$(echo "$cert" | OCAMLRUNPARAM=l=4G,s=32M timeout 7200 systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f "%M %x" -o t.$id ./bverify 2>&1)
  rc=$?; [ -z "$out" ] && out="-	-	-	FAIL_rc$rc	-"
  echo -e "$id\t$set\t$out\t$(tail -1 t.$id)"; rm -f t.$id
}
export -f one
seq 1 $(wc -l < alljobs.tsv) | xargs -P 6 -I{} bash -c 'one {}' >> results.tsv
echo DONE >> results.tsv
