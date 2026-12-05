#!/bin/bash
# status.sh: one-screen progress of the M2 run (host_a).  ssh host_a ~/bb7m1/gpulin/m2run/status.sh
B=$SCRATCH/bb7m2; O=$B/out; NB=127
for f in ALL_DONE FAILED; do [ -f "$B/$f" ] && echo "$f: $(cat "$B/$f")"; done
echo "procs: master $(pgrep -x m2_master.sh | tr '\n' ' ')| run_m2 $(pgrep -x run_m2.sh | tr '\n' ' ')| gpulin $(pgrep -x gpulin | tr '\n' ' ')| verify $(pgrep -x verify_batch.sh | tr '\n' ' ')"
nch=$(ls "$O/main/chunks" 2>/dev/null | grep -c '^chunk_[0-9]*\.tsv$')
nv=$(ls "$O/verify" 2>/dev/null | grep -c '^b[0-9]*\.DONE$')
echo "main: GPU chunks $nch/$NB, verified $nv/$NB"
[ -f "$B/progress.tsv" ] && awk -F'\t' -v NB=$NB -v nch=$nch 'NR>1 && $1 ~ /^b/{n+=$2; tc+=$3; cy+=$4; h+=$5; o+=$6; u+=$7; bad+=$8; mm+=$9; k++; if ($10 > 0 && k > 1) {g+=$10; kg++}}
  END{if (!n) exit; printf "verified rows %d: TC %d (%.3f%%) CYCLER %d HALT %d (%.3f%%) OUT %d (%.3f%%) UNKNOWN %d | cert BAD %d halt mismatch %d\n", n, tc, 100*tc/n, cy, h, 100*h/n, o, 100*o/n, u, bad, mm;
      if (kg) {s = g / kg; printf "mean GPU s/batch %.0f (batches 1..), remaining %d chunks -> %.1f h\n", s, NB - nch, (NB - nch) * s / 3600;
        cmd = "date -d \"+" int((NB - nch) * s) " sec\" \"+%F %H:%M %Z\""; cmd | getline eta; print "main-pass ETA " eta " (+ ~1.5 h OUT rerun at SPANMAX 2^20)"}}' "$B/progress.tsv"
tail -2 "$B/progress.tsv" 2>/dev/null
tail -1 "$O/main/logs/gpulin_try"*.log 2>/dev/null | tail -1 | cut -c1-200
