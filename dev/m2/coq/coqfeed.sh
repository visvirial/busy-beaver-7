#!/bin/bash
# coqfeed.sh: host_c-side coordinator of the BB(7) M2 -> BusyCoq certification (launch 2026-11-30; replaces feed.sh).
# 2026-12-01: N hosts from ./hosts.tsv (host_a, host_b + rented vast hosts; see VAST.md); old version coqfeed.sh.bak-20261201.
# host_c can ssh to every host, the hosts cannot reach each other, so files go host -> host_c -> host (ssh/tar only,
# no computation here). The hosts run hostd.sh (planning, workers, fallback) on their own and keep going without host_c.
# Start/resume:  see RUN.md.   Stop: touch tools_bb7/m2/coq/feed.STOP (only the feeder; hosts keep working)
# Every 5 min:
#  - refreshes BASE/progress.tsv on every host that is not off and merges all hosts (off: frozen copy) into
#    ./progress.tsv (per batch), ./failed.tsv, ./hist.tsv; vast hosts: results/done/logs mirrored to
#    vast_hosts/<label>/ and host_a BASE/vast_copy/<label>/ (vsync)
#  - hands verified M2 labels (host_a bb7m2/out/verify/bNNN.DONE, then rNNN.DONE of the OUT rerun) that are not in
#    ./feed.done to the active host whose pending work is lowest, while that is below THRESH (3 h)
#  - rebalances: when an active vast host has less than STEAL_FRAC of the common finish time T* (= all pending / all
#    rates), unclaimed queue files (queue/long first, then the end of queue/) move from home hosts above their share
#  - vast hosts past DRAIN_AT: no new work, STOP, queue moved back to the home hosts; past KILL_AT: retire_host
#    (requeue, verified copy, destroy). vast_guard.sh enforces the hard stop independently.
#  - when M2 has ALL_DONE and every label is handed out: BASE/FINISH on the active hosts; when all of them have
#    HOST_DONE (and no host is draining): final audit (audit.py on host_a over host_a, host_b's copy and vast_copy/*)
#    -> ./COQ_ALL_DONE or ./COQ_FAILED (reason)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
M2=$SCRATCH/bb7m2
THRESH=10800; SLEEP=300; STEAL_FRAC=0.7; STEAL_MIN=1800; STEAL_MAXF=400
exec 9> "$HERE/.feed.lock"; flock -n 9 || { echo "$(date '+%F %T') coqfeed already running"; exit 1; }
echo $$ > "$HERE/feed.pid"
log() { echo "$(date '+%F %T') $*" >> "$HERE/feed.log"; }
FD=$HERE/feed.done; touch "$FD"; ST=$HERE/state; mkdir -p "$ST"
TMP=$(mktemp -d "$ST/tmp.XXXX"); trap 'rm -rf "$TMP"' EXIT
. "$HERE/feedlib.sh"
load_hosts
log "coqfeed start pid $$ (hosts: ${HL[*]})"

hostlock() { exec 8> "$ST/host_$1.lock"; flock -n 8; }   # shared with vast_guard.sh / vast_retire.sh
hostunlock() { exec 8>&-; }

refresh() {   # per-host progress -> $ST/prog_<h>.tsv, final failures -> $ST/ff_<h>.tsv, flags -> $ST/flags_<h>
  local h b
  for h in "${HL[@]}"; do
    [ "${STATE[$h]}" = off ] && continue
    b=${BASE[$h]}
    if [ "${TYPE[$h]}" = vast ]; then hostlock "$h" || { log "refresh $h: host lock busy"; continue; }; fi
    hsn "$h" "$(pre "$h")python3 ${BIN[$h]}/progress_host.py $b && cat $b/progress.tsv" > "$TMP/p.$h" 2>> "$HERE/feed.log" \
      && mv "$TMP/p.$h" "$ST/prog_$h.tsv"
    hsn "$h" "cat $b/final_fail.tsv 2>/dev/null; true" > "$TMP/f.$h" && mv "$TMP/f.$h" "$ST/ff_$h.tsv"
    hsn "$h" "echo workers \$(pgrep -x -c bb7coqw); [ -s $b/hostd.pid ] && [ \"\$(cat /proc/\$(cat $b/hostd.pid)/comm 2>/dev/null)\" = hostd.sh ] && echo hostd up || echo hostd down; [ -e $b/HOST_DONE ] && echo HOST_DONE; [ -e $b/FINISH ] && echo FINISH; [ -s $b/infra.log ] && echo infra \$(wc -l < $b/infra.log); true" \
      > "$TMP/g.$h" && mv "$TMP/g.$h" "$ST/flags_$h"
    if [ "${TYPE[$h]}" = vast ]; then
      vsync "$h"
      # an active vast host whose hostd died (container restart): start it again
      if [ "$(effective_state "$h")" = active ] && grep -q 'hostd down' "$ST/flags_$h" && ! grep -q HOST_DONE "$ST/flags_$h"; then
        hsn "$h" "cd ${BIN[$h]}/.. && . ./hostenv.sh && rm -f $b/STOP && (setsid nohup ${BIN[$h]}/hostd.sh $b \$BB7_NW \$BB7_THREADS >> $b/hostd.out 2>&1 < /dev/null &)" \
          && log "restarted hostd on $h"
      fi
      hostunlock
    fi
  done
}
pend_it() { [ -s "$ST/prog_$1.tsv" ] || { echo 1e15; return; }; awk -F'\t' 'NR>1{s+=$11} END{printf "%.0f", s}' "$ST/prog_$1.tsv"; }
pend_s() { [ -s "$ST/prog_$1.tsv" ] || { echo 999999; return; }; awk -F'\t' -v r="${RATE[$1]}" 'NR>1{s+=$11} END{printf "%d", s/r}' "$ST/prog_$1.tsv"; }
merge() {   # merged per-batch progress, failures, history
  local h progs=()
  for h in "${HL[@]}"; do [ -s "$ST/prog_$h.tsv" ] && progs+=("$ST/prog_$h.tsv"); done
  awk -F'\t' -v OFS='\t' 'FNR==1{next}
    { b=$1; if(!(b in H)){ord[++n]=b; H[b]=$2} else if(index("+"H[b]"+","+"$2"+")==0) H[b]=H[b]"+"$2
      if($3>M[b])M[b]=$3; if($4>TC[b])TC[b]=$4; if($5>CY[b])CY[b]=$5
      P[b]+=$6; F[b]+=$7; R[b]+=$8; PF[b]+=$9; DI[b]+=$10; PI[b]+=$11; CS[b]+=$12
      if($13=="prepfail")S[b]="prepfail"; else if($13=="plan" && S[b]!="prepfail")S[b]="plan" }
    END{ print "batch","host","machines","TC","CYC","proven","failed","retry","pend_files","done_it","pend_it","core_s","state"
      for(i=1;i<=n;i++){b=ord[i]; s=S[b]; if(s=="") s=(PF[b]==0 && R[b]==0 && P[b]+F[b]>=M[b] && M[b]>0)?"done":"run"
        print b,H[b],M[b],TC[b],CY[b],P[b],F[b],R[b],PF[b],DI[b],PI[b],CS[b],s} }' \
    "${progs[@]}" | { read -r hd; echo "$hd"; sort; } > "$TMP/m" && mv "$TMP/m" "$HERE/progress.tsv"
  { printf 'host\tTM\tkind\tT\tP\tn0\tstatus\tfile\n'
    for h in "${HL[@]}"; do awk -F'\t' -v OFS='\t' -v H=$h 'NF{print H,$0}' "$ST/ff_$h.tsv" 2>/dev/null; done; } > "$TMP/f" && mv "$TMP/f" "$HERE/failed.tsv"
  awk -F'\t' -v t="$(date +%s)" 'NR>1{d+=$10; p+=$11; c+=$12; m+=$3; pr+=$6; f+=$7}
    END{printf "%d\t%.0f\t%.0f\t%d\t%d\t%d\t%d\n", t, d, p, c, m, pr, f}' "$HERE/progress.tsv" >> "$HERE/hist.tsv"
  scp -q "$HERE/progress.tsv" host_a:$KB/progress_all.tsv 2>/dev/null
}
hand_out() {   # $1 label $2 host
  local l=$1 h=$2 ch n b=${BASE[$2]}
  n=${l:1}
  if [ "${l:0:1}" = b ]; then ch=$M2/out/main/chunks/chunk_000$n.tsv; else ch=$M2/out/rerun/w/chunks/chunk_000$n.tsv; fi
  ssh -n host_a "mkdir -p $KB/src && awk -F'\t' '\$2==\"TC\"||\$2==\"CYCLER\"' $ch > $KB/src/$l.tsv.tmp && mv $KB/src/$l.tsv.tmp $KB/src/$l.tsv && md5sum < $KB/src/$l.tsv" > "$TMP/md5" || return 1
  if [ "$h" = host_a ]; then
    ssh -n host_a "cp $KB/src/$l.tsv $KB/in/$l.tsv.tmp && mv $KB/in/$l.tsv.tmp $KB/in/$l.tsv" || return 1
  else
    ssh -n host_a "cat $KB/src/$l.tsv" > "$TMP/$l.tsv" && [ "$(md5sum < "$TMP/$l.tsv")" = "$(cat "$TMP/md5")" ] || { log "copy of $l from host_a failed"; return 1; }
    hs "$h" "mkdir -p $b/in && cat > $b/in/$l.tsv.tmp" < "$TMP/$l.tsv" || return 1
    [ "$(hsn "$h" "md5sum < $b/in/$l.tsv.tmp")" = "$(cat "$TMP/md5")" ] || { log "md5 mismatch $l to $h"; return 1; }
    hsn "$h" "mv $b/in/$l.tsv.tmp $b/in/$l.tsv" || return 1
    rm -f "$TMP/$l.tsv"
  fi
  local rows; rows=$(ssh -n host_a "wc -l < $KB/src/$l.tsv")
  printf '%s\t%s\t%s\t%s\n' "$l" "$h" "$(date '+%F %T')" "$rows" >> "$FD"
  log "handed $l ($rows TC/CYCLER rows) to $h"
  # rough pending estimate of the new input, so the next choice in this round sees it
  ADD[$h]=$(awk -v a="${ADD[$h]:-0}" -v n="$rows" -v r="${RATE[$h]}" 'BEGIN{printf "%d", a + n * 2.3e8 / r}')
}
rebalance() {   # unclaimed queue files from home hosts above their share to active vast hosts below STEAL_FRAC of T*
  local h tot=0 rt=0 ts v d need sur
  declare -A PI
  for h in "${HL[@]}"; do
    [ "$(effective_state "$h")" = active ] || continue
    PI[$h]=$(awk -v p="$(pend_it "$h")" -v a="${ADD[$h]:-0}" -v r="${RATE[$h]}" 'BEGIN{printf "%.0f", p + a * r}')
    tot=$(awk -v a=$tot -v b="${PI[$h]}" 'BEGIN{printf "%.0f", a+b}'); rt=$(awk -v a=$rt -v b="${RATE[$h]}" 'BEGIN{printf "%.0f", a+b}')
  done
  [ "$rt" -gt 0 ] || return 0
  ts=$(awk -v a=$tot -v r=$rt 'BEGIN{printf "%d", a/r}')
  [ "$ts" -ge "$STEAL_MIN" ] || return 0
  for v in "${HL[@]}"; do
    [ "${TYPE[$v]}" = vast ] && [ "$(effective_state "$v")" = active ] && [ -n "${PI[$v]:-}" ] || continue
    need=$(awk -v t=$ts -v r="${RATE[$v]}" -v p="${PI[$v]}" -v f=$STEAL_FRAC 'BEGIN{x=t*r-p; if(p < f*t*r) printf "%.0f", x; else print 0}')
    [ "$need" -gt 0 ] || continue
    for d in "${HL[@]}"; do
      [ "${TYPE[$d]}" = home ] && [ "$(effective_state "$d")" = active ] || continue
      [ "$need" -gt 0 ] || break
      sur=$(awk -v t=$ts -v r="${RATE[$d]}" -v p="${PI[$d]}" 'BEGIN{x=p-t*r; printf "%.0f", (x>0)?x:0}')
      [ "$sur" -gt 0 ] || continue
      # take whole files from the end of the donor's processing order up to min(need, surplus)
      queue_costs "$d" > "$TMP/qc.$d" || continue
      awk -v lim="$(awk -v a=$need -v b=$sur 'BEGIN{printf "%.0f", (a<b)?a:b}')" -v mx=$STEAL_MAXF '{if(s>=lim || n>=mx) exit; s+=$1; n++; print $2}' "$TMP/qc.$d" > "$TMP/st.$d"
      [ -s "$TMP/st.$d" ] || continue
      if move_files "$d" "$v" "$TMP/st.$d"; then
        local mv_it; mv_it=$(awk 'NR==FNR{w[$1]=1; next} ($2 in w){s+=$1} END{printf "%.0f", s}' "$TMP/st.$d" "$TMP/qc.$d")
        need=$(awk -v a=$need -v b=$mv_it 'BEGIN{printf "%.0f", a-b}'); PI[$d]=$(awk -v a="${PI[$d]}" -v b=$mv_it 'BEGIN{printf "%.0f", a-b}')
        log "rebalance: $MOVED files ($mv_it it) $d -> $v (T* $ts s)"
      fi
    done
  done
}
drain_step() {   # vast hosts past DRAIN_AT (or state drain): STOP + queue back home; past KILL_AT: retire
  local h now; now=$(date +%s)
  for h in "${HL[@]}"; do
    [ "${TYPE[$h]}" = vast ] && [ "${STATE[$h]}" != off ] || continue
    if [ "${KILL_AT[$h]:-0}" -gt 0 ] && [ "$now" -ge "${KILL_AT[$h]}" ]; then
      hostlock "$h" || { log "retire $h: host lock busy (guard?)"; continue; }
      retire_host "$h"; hostunlock; continue
    fi
    [ "$(effective_state "$h")" = drain ] || continue
    hostlock "$h" || continue
    hsn "$h" "test -e ${BASE[$h]}/STOP || { touch ${BASE[$h]}/STOP; echo new; }" | grep -q new && log "drain $h: STOP placed (workers finish their current file)"
    evacuate_queue "$h"
    hostunlock
  done
}
final() {
  log "final audit start"
  local m2rows=$KB/final_m2_tc_rows.tsv h dirs="$KB $KB/host_b_copy"
  ssh -n host_a "cd $M2/out && { awk -F'\t' '\$2==\"TC\"||\$2==\"CYCLER\"' main/chunks/chunk_*.tsv; [ -d rerun/w/chunks ] && awk -F'\t' '\$2==\"TC\"||\$2==\"CYCLER\"' rerun/w/chunks/chunk_*.tsv; true; } > $m2rows.tmp && mv $m2rows.tmp $m2rows
     a=\$(cut -f1,2 $m2rows | sort | md5sum); b=\$(cat $KB/src/*.tsv | cut -f1,2 | sort | md5sum); [ \"\$a\" = \"\$b\" ] && echo SRC_OK \$(wc -l < $m2rows) || echo SRC_DIFF" > "$TMP/src" 2>&1
  ssh host_b "tar -C ${BASE[host_b]} -cf - results done logs \$(cd ${BASE[host_b]} && ls final_fail.tsv 2>/dev/null)" | ssh host_a "rm -rf $KB/host_b_copy && mkdir -p $KB/host_b_copy && tar -C $KB/host_b_copy -xf -"
  for h in "${HL[@]}"; do [ "${TYPE[$h]}" = vast ] && dirs="$dirs $KB/vast_copy/$h"; done
  ssh -n host_a "cd ~/bb7coq/bin && systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 python3 audit.py $m2rows $dirs > $KB/audit.txt 2>&1; echo rc \$?" > "$TMP/aud" 2>&1
  scp -q host_a:$KB/audit.txt "$HERE/audit.txt"
  # audit lists MISSING for every machine without PROVEN: allowed only for the final failures
  local miss probs nf
  miss=$(grep '^MISSING' "$HERE/audit.txt" | wc -l); probs=$(grep -c '^PROBLEM' "$HERE/audit.txt")
  nf=$(awk 'NR>1' "$HERE/failed.tsv" | cut -f2 | sort -u | wc -l)
  bash "$HERE/collect.sh" > "$ST/collect.out" 2>&1
  local summ="$(head -2 "$HERE/audit.txt" | tr '\n' ' ') | $(cat "$TMP/src") | failed(final) $nf"
  if ! grep -q SRC_OK "$TMP/src"; then echo "$(date '+%F %T') source rows differ from M2 TC/CYCLER rows: $summ" > "$HERE/COQ_FAILED"
  elif [ "$probs" -gt 0 ]; then echo "$(date '+%F %T') audit problems $probs: $summ" > "$HERE/COQ_FAILED"
  elif ! head -1 "$HERE/audit.txt" | grep -q "missing $nf "; then echo "$(date '+%F %T') missing != final failures: $summ" > "$HERE/COQ_FAILED"
  elif [ -n "$(ls "$ST"/prepfail_* 2>/dev/null)" ] || grep -q prepfail "$HERE/progress.tsv"; then echo "$(date '+%F %T') prep failures: $summ" > "$HERE/COQ_FAILED"
  else echo "$(date '+%F %T') $summ" > "$HERE/COQ_ALL_DONE"; fi
  cp "$HERE"/COQ_* "$TMP/" 2>/dev/null; scp -q "$HERE"/COQ_* host_a:$KB/ 2>/dev/null
  log "final: $(cat "$HERE"/COQ_* 2>/dev/null)"
}

while [ ! -e "$HERE/feed.STOP" ]; do
  if [ -e "$HERE/COQ_ALL_DONE" ] || [ -e "$HERE/COQ_FAILED" ]; then log "result exists, exit"; exit 0; fi
  load_hosts
  recover_moves
  refresh; merge
  ssh -n host_a "cd $M2/out/verify && ls 2>/dev/null | grep -E '^b[0-9]{3}\.DONE$' | sed 's/.DONE//' | sort; ls 2>/dev/null | grep -E '^r[0-9]{3}\.DONE$' | sed 's/.DONE//' | sort; echo M2 \$([ -e $M2/ALL_DONE ] && echo ALL_DONE) \$([ -e $M2/FAILED ] && echo FAILED)" > "$TMP/labels" 2>/dev/null || { log "host_a unreachable"; sleep $SLEEP 9>&-; continue; }
  cp "$TMP/labels" "$ST/labels"
  grep -q '^M2 .*FAILED' "$TMP/labels" && log "note: M2 has FAILED (waiting for a restart)"
  unset ADD; declare -A ADD=(); declare -A PS=()
  ACT=(); for h in "${HL[@]}"; do [ "$(effective_state "$h")" = active ] && { ACT+=("$h"); ADD[$h]=0; PS[$h]=$(pend_s "$h"); }; done
  for l in $(grep -E '^[br][0-9]{3}$' "$TMP/labels"); do
    cut -f1 "$FD" | grep -qx "$l" && continue
    best=; bv=999999999
    for h in "${ACT[@]}"; do e=$(( ${PS[$h]} + ${ADD[$h]} )); [ $e -lt $bv ] && { bv=$e; best=$h; }; done
    [ -n "$best" ] && [ $bv -lt $THRESH ] || break
    hand_out "$l" "$best" || { log "hand_out $l to $best failed"; break; }
  done
  rebalance
  drain_step
  if grep -q '^M2 ALL_DONE' "$TMP/labels"; then
    nl=$(grep -cE '^[br][0-9]{3}$' "$TMP/labels"); nd=0
    for l in $(grep -E '^[br][0-9]{3}$' "$TMP/labels"); do cut -f1 "$FD" | grep -qx "$l" && nd=$((nd + 1)); done
    if [ $nd -eq $nl ]; then
      for h in "${ACT[@]}"; do grep -q FINISH "$ST/flags_$h" || { hsn "$h" "touch ${BASE[$h]}/FINISH" && log "FINISH sent to $h"; }; done
    fi
    alldone=1; for h in "${HL[@]}"; do
      case "$(effective_state "$h")" in off) ;; active) grep -q HOST_DONE "$ST/flags_$h" || alldone=0 ;; *) alldone=0 ;; esac; done
    if [ $alldone = 1 ] && [ $nd -eq $nl ]; then refresh; merge; final; exit 0; fi
  fi
  sleep $SLEEP 9>&-
done
log "feed.STOP seen, exit"
