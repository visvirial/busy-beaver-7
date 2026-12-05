#!/bin/bash
run() { f=$1; tag=$2; shift 2; split -n l/16 -d $f runs/${tag}_p_; for p in runs/${tag}_p_??; do ./linref3 "$@" < $p > $p.out & done; wait
  cat runs/${tag}_p_??.out > runs/${tag}.cpu; rm runs/${tag}_p_*
  if cmp -s runs/${tag}.cpu runs/${tag}.gpu; then echo "$tag IDENTICAL $(wc -l < runs/${tag}.gpu) lines"; else echo "$tag DIFF"; fi
  echo "$tag status: $(cut -f2 runs/${tag}.gpu | sort | uniq -c | tr -s " \n" " ")"; echo "$tag src: $(cut -f13 runs/${tag}.gpu | sort | uniq -c | tr -s " \n" " ")"; }
run syn20k.txt synC 16777216 16777216 4096 256 1024
run mut20k.txt mutB 67108864 67108864 65536 1024 4096
run sample20k.txt s20k 16777216 16777216 1048576 4096 32768
echo REFQ_DONE
