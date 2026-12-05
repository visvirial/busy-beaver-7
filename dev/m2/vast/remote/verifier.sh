#!/bin/bash
# verifier.sh: daemon. For every finished chunk of every session (map.txt order) whose name is bNNN or vNNN, run
# verify_batch.sh exactly as m2_master.sh does (VPAR 10, MAXSTEPS 2^30, BATCHFILE = the input file, GPU_S = chunk mtime
# minus previous chunk mtime or session start), then ready/NAME = "session<TAB>md5 of chunk".
# Names starting with x (rerun parts) only get ready/NAME (no verification here).
set -u
M=/root/m2; export TZ=JST-9 VPAR=10 MAXSTEPS=1073741824
exec 9> $M/.verifier.lock; flock -n 9 || exit 0
echo $$ > $M/verifier.pid
while :; do
  for S in $M/sess/*/; do
    S=${S%/}; s=$(basename "$S")
    while IFS=$'\t' read -r i l; do
      { [ -e "$M/ready/$l" ] || [ -e "$M/ready/$l.FAIL" ]; } && continue
      f=$(printf '%s/chunks/chunk_%06d.tsv' "$S" "$i"); [ -f "$f" ] || continue
      if [ "${l:0:1}" = x ]; then printf '%s\t%s\n' "$s" "$(md5sum < "$f" | cut -d' ' -f1)" > "$M/ready/$l.tmp"; mv "$M/ready/$l.tmp" "$M/ready/$l"; continue; fi
      prev=$(cat "$S/gpustart"); if [ "$i" -gt 0 ]; then pf=$(printf '%s/chunks/chunk_%06d.tsv' "$S" $((i - 1))); [ -f "$pf" ] && [ "$(stat -c %Y "$pf")" -gt "$prev" ] && prev=$(stat -c %Y "$pf"); fi
      gs=$(( $(stat -c %Y "$f") - prev ))
      PROGRESS=$M/progress.tsv "$M/bin/verify_batch.sh" "$l" "$f" "$M/in/$l.txt" "$M/v" "$gs" >> $M/verify.log 2>&1
      rc=$?
      if [ $rc -eq 0 ]; then printf '%s\t%s\n' "$s" "$(md5sum < "$f" | cut -d' ' -f1)" > "$M/ready/$l.tmp"; mv "$M/ready/$l.tmp" "$M/ready/$l"
      else echo "$(date '+%F %T') $l verify rc $rc" >> $M/verify.log; echo "rc $rc" > "$M/ready/$l.FAIL"; fi
    done < "$S/map.txt"
  done
  sleep 20
done
