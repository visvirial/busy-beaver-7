#!/bin/bash
# M2 PREPARE: rebuild BB7 holdout list, deterministic shuffle (seed 20261130), split into 100k batches.
set -e; export LC_ALL=C
D=$SCRATCH/bb7m2/list; cd $D
EXP=6e1eb8b1729e4274a9e985a377261814
bash $D/rebuild_current_list.sh
M=$(md5sum cur.txt | cut -d' ' -f1); N=$(wc -l < cur.txt)
echo "cur.txt lines=$N md5=$M"
if [ "$M" != "$EXP" ]; then
  echo "MD5 MISMATCH"; for f in base inf halt novel rm; do echo "$f $(wc -l < $f.txt) $(md5sum < $f.txt)"; done
  ls -l *.zip; exit 3
fi
gzip -9 -c cur.txt > bb7_holdouts_12662080.txt.gz
python3 -I $D/shufkey.py 20261130 < cur.txt | sort -S2G -T $D -t$'\t' -k1,1 -k2,2 | cut -f2 > shuf.txt
[ "$(wc -l < shuf.txt)" = "$N" ]
[ "$(sort -S2G -T $D shuf.txt | md5sum | cut -d' ' -f1)" = "$EXP" ]
mkdir -p batches; split -l 100000 -d -a 3 --additional-suffix=.txt shuf.txt batches/b
( echo "# seed=20261130 key=md5('20261130:'+line)[:16] source_md5=$EXP total=$N shuf_md5=$(md5sum < shuf.txt | cut -d' ' -f1)"
  for f in batches/b*.txt; do echo "$(basename $f) $(wc -l < $f) $(md5sum < $f | cut -d' ' -f1)"; done ) > manifest.txt
rm -f *.zip base.txt inf.txt halt.txt novel.txt rm.txt cur.txt shuf.txt
echo DONE
