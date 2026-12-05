#!/bin/bash
# finish the host_c timing rerun (after the interruption): ids not OK in results_host_c_full.tsv nor results_host_c_rest.tsv
cd "$(dirname "$0")"; ulimit -s unlimited
one() {
  id=$1; line=$(sed -n "${id}p" alljobs.tsv); set=$(cut -f2 <<<"$line"); cert=$(cut -f3- <<<"$line")
  out=$(echo "$cert" | OCAMLRUNPARAM=l=4G,s=32M timeout 7200 systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -f "%M %x" -o tf.$id ./bverify 2>&1)
  rc=$?; [ -z "$out" ] && out="-	-	-	FAIL_rc$rc	-"
  echo -e "$id\t$set\t$out\t$(tail -1 tf.$id)\thost_c"; rm -f tf.$id
}
export -f one
python3 - > rest2_ids.txt <<'P'
ok=set(l.split('\t')[0] for f in ('results_host_c_full.tsv','results_host_c_rest.tsv') for l in open(f) if '\ttrue\t' in l or '\tfalse\t' in l)
print('\n'.join(l.split('\t')[0] for l in open('alljobs.tsv') if l.split('\t')[0] not in ok))
P
xargs -P ${P:-2} -I{} bash -c 'one {}' < rest2_ids.txt > results_host_c_rest2.tsv
echo DONE >> results_host_c_rest2.tsv
