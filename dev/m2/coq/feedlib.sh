#!/bin/bash
# feedlib.sh: host list and host operations shared by coqfeed.sh and vast_retire.sh (2026-12-01, N hosts + rented
# vast hosts; see VAST.md). Sourced, not run. Needs HERE, ST, TMP and a log() function.
VCFG=$HERE/vast_hosts/ssh_config
VDIR=$HERE/vast_hosts
KB=$SCRATCH/bb7m2/coq

load_hosts() {   # hosts.tsv -> HL (labels in file order) + per-label maps
  HL=(); unset SSHD BASE BIN RATE STATE TYPE VID DRAIN_AT KILL_AT HARD_AT
  declare -gA SSHD BASE BIN RATE STATE TYPE VID DRAIN_AT KILL_AT HARD_AT
  local l s b bi r st ty id da ka ha
  while IFS=$'\t' read -r l s b bi r st ty id da ka ha; do
    [ -z "$l" ] && continue; [[ $l == \#* ]] && continue
    HL+=("$l"); SSHD[$l]=$s; BASE[$l]=$b; BIN[$l]=$bi; RATE[$l]=$r; STATE[$l]=$st; TYPE[$l]=$ty
    VID[$l]=${id:-}; DRAIN_AT[$l]=${da:-0}; KILL_AT[$l]=${ka:-0}; HARD_AT[$l]=${ha:-0}
  done < "$HERE/hosts.tsv"
}
set_state() {   # $1 label $2 new state (rewrites the state column of hosts.tsv atomically)
  awk -F'\t' -v OFS='\t' -v L="$1" -v S="$2" '!/^#/ && $1==L {$6=S} {print}' "$HERE/hosts.tsv" > "$HERE/hosts.tsv.tmp" \
    && mv "$HERE/hosts.tsv.tmp" "$HERE/hosts.tsv"; STATE[$1]=$2; log "host $1 state -> $2"
}
# ssh to a host: hsn = stdin from /dev/null, hs = stdin passed through. vast hosts get their environment (hostenv.sh).
hsn() { local h=$1; shift; if [ "${TYPE[$h]}" = vast ]; then ssh -F "$VCFG" -n -o BatchMode=yes "${SSHD[$h]}" "$@"
        else ssh -n -o ConnectTimeout=20 -o BatchMode=yes "${SSHD[$h]}" "$@"; fi; }
hs()  { local h=$1; shift; if [ "${TYPE[$h]}" = vast ]; then ssh -F "$VCFG" -o BatchMode=yes "${SSHD[$h]}" "$@"
        else ssh -o ConnectTimeout=20 -o BatchMode=yes "${SSHD[$h]}" "$@"; fi; }
pre() { [ "${TYPE[$1]}" = vast ] && echo ". ${BIN[$1]}/../hostenv.sh; " || true; }
effective_state() {   # active hosts past their drain time are draining
  local h=$1 now; now=$(date +%s)
  if [ "${STATE[$h]}" = active ] && [ "${DRAIN_AT[$h]:-0}" -gt 0 ] && [ "$now" -ge "${DRAIN_AT[$h]}" ]; then echo drain
  else echo "${STATE[$h]}"; fi
}

# vast host results -> host_c vast_hosts/<label>/ -> host_a BASE/vast_copy/<label>/ (incremental, nothing deleted)
vsync() {
  local h=$1 b=${BASE[$1]} d=$VDIR/$1
  mkdir -p "$d"
  rsync -a --timeout=300 -e "ssh -F $VCFG -o BatchMode=yes" \
    --include='results/***' --include='done/***' --include='logs/***' --include='final_fail.tsv' --include='fail/***' \
    --include='plan/' --include='plan/*.tcplan' --include='in/***' --include='partial/***' \
    --include='hostd.log' --include='infra.log' --include='progress.tsv' --exclude='*' \
    "${SSHD[$h]}:$b/" "$d/" 2>> "$HERE/feed.log" || { log "vsync $h: rsync from host failed"; return 1; }
  rsync -a --timeout=300 --include='results/***' --include='done/***' --include='logs/***' --include='final_fail.tsv' \
    --exclude='*' "$d/" "host_a:$KB/vast_copy/$h/" 2>> "$HERE/feed.log" || { log "vsync $h: rsync to host_a failed"; return 1; }
}
vverify() {   # every result/done/log file of the vast host is on host_c and on host_a with the same md5; prints counts
  local h=$1 b=${BASE[$1]} d=$VDIR/$1
  hsn "$h" "cd $b && find results done logs -type f | sort | xargs -r md5sum" > "$TMP/vv.r" || return 1
  ( cd "$d" && find results done logs -type f | sort | xargs -r md5sum ) > "$TMP/vv.l"
  ssh -n host_a "cd $KB/vast_copy/$h && find results done logs -type f | sort | xargs -r md5sum" > "$TMP/vv.k" || return 1
  # every remote file must be present locally with the same md5 (host_c/host_a may have more: partial/ is not compared)
  local miss_l miss_k
  miss_l=$(comm -23 <(sort "$TMP/vv.r") <(sort "$TMP/vv.l") | wc -l); miss_k=$(comm -23 <(sort "$TMP/vv.r") <(sort "$TMP/vv.k") | wc -l)
  local pr_r pr_l
  pr_r=$(hsn "$h" "cat $b/results/*.tsv 2>/dev/null | awk -F'\t' '\$6==\"PROVEN\"' | wc -l")
  pr_l=$(cat "$d"/results/*.tsv 2>/dev/null | awk -F'\t' '$6=="PROVEN"' | wc -l)
  echo "files remote $(wc -l < "$TMP/vv.r") host_c $(wc -l < "$TMP/vv.l") host_a $(wc -l < "$TMP/vv.k") missing_host_c $miss_l missing_host_a $miss_k proven remote $pr_r host_c $pr_l"
  [ "$miss_l" -eq 0 ] && [ "$miss_k" -eq 0 ] && [ "$pr_r" = "$pr_l" ]
}

# tcplan cache on host_c (fallback.sh needs plan/<label>.tcplan wherever a label's files run)
ensure_tcplan() {   # $1 src host, $2 dst host, $3 label
  local s=$1 d=$2 l=$3 c=$ST/tcplan/$3.tcplan
  mkdir -p "$ST/tcplan"
  hsn "$d" "test -s ${BASE[$d]}/plan/$l.tcplan" && return 0
  if [ ! -s "$c" ]; then
    local h
    for h in "$s" "${HL[@]}"; do
      [ "$(effective_state "$h")" = off ] && continue
      hsn "$h" "cat ${BASE[$h]}/plan/$l.tcplan 2>/dev/null" > "$c.tmp" && [ -s "$c.tmp" ] && mv "$c.tmp" "$c" && break
    done
    rm -f "$c.tmp"
  fi
  [ -s "$c" ] || { log "no tcplan for $l anywhere"; return 1; }
  hs "$d" "mkdir -p ${BASE[$d]}/plan && cat > ${BASE[$d]}/plan/$l.tcplan.tmp && mv ${BASE[$d]}/plan/$l.tcplan.tmp ${BASE[$d]}/plan/$l.tcplan" < "$c"
}

# move_files SRC DST LISTFILE: move unclaimed queue files (names in LISTFILE, one per line) from SRC to DST
# src: queue/<n>.v first (a worker claims by renaming the .v, so a claimed file is skipped), then .idx, into outbox/<id>/;
# host_c: tar copy + md5; dst: inbox/<id>/, md5, then .idx and .v into the same queue subdir; src: outbox removed.
# On any error before dst placement the files go back into the src queue. Returns the number moved in MOVED.
move_files() {
  local s=$1 d=$2 lf=$3 id sb=${BASE[$1]} db=${BASE[$2]} l
  id=mv$(date +%s)$RANDOM; MOVED=0
  mkdir -p "$ST/mv"; printf '%s\t%s\n' "$s" "$d" > "$ST/mv/$id.hosts"
  hs "$s" "mkdir -p $sb/outbox/$id && cd $sb && while read -r n; do for q in queue queue/long; do
      if [ -e \$q/\$n.v ] && mv \$q/\$n.v outbox/$id/ 2>/dev/null; then mv \$q/\$n.idx outbox/$id/ && echo \"\$q \$n\" >> outbox/$id/LOC; break; fi
    done; done; cd outbox/$id && touch LOC && md5sum *.v *.idx 2>/dev/null > MD5; cat LOC" < "$lf" > "$TMP/mv.loc" \
    || { log "move $id: take-out on $s failed"; restore_outbox "$s" "$id"; return 1; }
  MOVED=$(wc -l < "$TMP/mv.loc"); [ "$MOVED" -eq 0 ] && { hsn "$s" "rm -rf $sb/outbox/$id"; rm -f "$ST/mv/$id.hosts"; return 0; }
  for l in $(awk '{split($2,a,"_"); print a[1]}' "$TMP/mv.loc" | sort -u); do
    ensure_tcplan "$s" "$d" "$l" || { log "move $id: tcplan $l missing, abort"; restore_outbox "$s" "$id"; MOVED=0; return 1; }
  done
  rm -rf "$TMP/mvd"; mkdir -p "$TMP/mvd"
  hsn "$s" "tar -C $sb/outbox/$id -cf - ." | tar -C "$TMP/mvd" -xf - && ( cd "$TMP/mvd" && md5sum -c --quiet MD5 ) \
    || { log "move $id: copy from $s failed"; restore_outbox "$s" "$id"; MOVED=0; return 1; }
  tar -C "$TMP/mvd" -cf - . | hs "$d" "mkdir -p $db/inbox/$id $db/queue/long && tar -C $db/inbox/$id -xf - && cd $db/inbox/$id && md5sum -c --quiet MD5 && echo OK" > "$TMP/mv.ok" \
    && grep -q OK "$TMP/mv.ok" || { log "move $id: copy to $d failed"; hsn "$d" "rm -rf $db/inbox/$id"; restore_outbox "$s" "$id"; MOVED=0; return 1; }
  hsn "$d" "cd $db/inbox/$id && while read -r q n; do mv \$n.idx $db/\$q/ && mv \$n.v $db/\$q/; done < LOC && cd .. && rm -rf $id && echo PLACED" > "$TMP/mv.ok"
  if ! grep -q PLACED "$TMP/mv.ok"; then log "move $id: ALERT placement on $d unclear (src outbox kept, see recover_moves)"; return 1; fi
  printf '%s\t%s\t%s\t%s\n' "$(date '+%F %T')" "$s" "$d" "$(awk '{print $2}' "$TMP/mv.loc" | tr '\n' ' ')" >> "$ST/moves.log"
  hsn "$s" "rm -rf $sb/outbox/$id"; rm -f "$ST/mv/$id.hosts"
  log "moved $MOVED files $s -> $d ($id)"
}
restore_outbox() {   # $1 host $2 id: put the outbox files back into that host's queue (.idx first)
  hsn "$1" "cd ${BASE[$1]} && [ -d outbox/$2 ] && { [ -s outbox/$2/LOC ] && while read -r q n; do mv outbox/$2/\$n.idx \$q/ && mv outbox/$2/\$n.v \$q/; done < outbox/$2/LOC; rm -rf outbox/$2; }; true" \
    && log "restored outbox $2 on $1" || log "ALERT restore of outbox $2 on $1 failed"
  rm -f "$ST/mv/$2.hosts"
}
recover_moves() {   # outboxes left by an interrupted move: placed on dst -> remove at src; not on dst -> restore
  local f id s d n
  for f in "$ST"/mv/*.hosts; do
    [ -e "$f" ] || continue; id=$(basename "$f" .hosts); read -r s d < "$f"
    [ -n "${BASE[$s]:-}" ] && [ -n "${BASE[$d]:-}" ] || continue
    hsn "$s" "cat ${BASE[$s]}/outbox/$id/LOC 2>/dev/null" > "$TMP/rl" || continue
    if [ ! -s "$TMP/rl" ]; then hsn "$s" "rm -rf ${BASE[$s]}/outbox/$id"; rm -f "$f"; continue; fi
    n=$(awk '{print $2}' "$TMP/rl" | hs "$d" "cd ${BASE[$d]} && c=0; while read -r n; do { [ -e queue/\$n.idx ] || [ -e queue/long/\$n.idx ] || [ -e done/\$n.idx ] || ls run/*/\$n.idx > /dev/null 2>&1; } && c=\$((c+1)); done; echo \$c") || continue
    if [ "$n" -eq "$(wc -l < "$TMP/rl")" ]; then hsn "$s" "rm -rf ${BASE[$s]}/outbox/$id"; rm -f "$f"; log "recover $id: all on $d, src outbox removed"
    elif [ "$n" -eq 0 ]; then hsn "$d" "rm -rf ${BASE[$d]}/inbox/$id"; restore_outbox "$s" "$id"; log "recover $id: restored on $s"
    else log "ALERT recover $id: $n of $(wc -l < "$TMP/rl") files on $d; left for manual check"; fi
  done
}
# queue files of a host with their cost (iterations), in reverse processing order (long/ last-first, then queue/)
queue_costs() {   # $1 host -> lines: cost name
  hsn "$1" "cd ${BASE[$1]} && for q in queue/long queue; do ls \$q 2>/dev/null | grep '\.v\$' | sort -r | while read -r v; do n=\${v%.v}; [ -e \$q/\$n.idx ] && awk -F'\t' -v n=\$n '{c+=(\$3==\"TC\")?\$4+2*\$5:\$4+\$6} END{printf \"%.0f %s\n\", c, n}' \$q/\$n.idx; done; done"
}

# home host with the least pending seconds (from state/prog_<h>.tsv + ADDM[h] seconds moved this round)
least_home() {
  local h best= bv=999999999 v
  for h in "${HL[@]}"; do
    [ "${TYPE[$h]}" = home ] && [ "$(effective_state "$h")" = active ] || continue
    v=$(awk -F'\t' -v r="${RATE[$h]}" -v a="${ADDM[$h]:-0}" 'NR>1{s+=$11} END{printf "%d", s/r + a}' "$ST/prog_$h.tsv" 2>/dev/null)
    [ -n "$v" ] && [ "$v" -lt "$bv" ] && { bv=$v; best=$h; }
  done
  echo "${best:-host_a}"
}
# move every unclaimed queue file of host $1 to the home hosts (chunks of <= 200 files, least-loaded home first)
evacuate_queue() {
  local h=$1 d n=0
  declare -gA ADDM
  queue_costs "$h" > "$TMP/ev.q" || return 1
  [ -s "$TMP/ev.q" ] || return 0
  split -l 200 "$TMP/ev.q" "$TMP/ev.part."
  for f in "$TMP"/ev.part.*; do
    d=$(least_home); awk '{print $2}' "$f" > "$f.n"
    move_files "$h" "$d" "$f.n" || { rm -f "$TMP"/ev.part.*; return 1; }
    ADDM[$d]=$(( ${ADDM[$d]:-0} + $(awk -v r="${RATE[$d]}" '{s+=$1} END{printf "%d", s/r}' "$f") ))
    n=$((n + MOVED))
  done
  rm -f "$TMP"/ev.part.*
  log "evacuated $n queue files from $h"
}
# retire_host LABEL [force]: stop the vast host, put every unfinished file back on host_a/host_b, copy and verify the
# results on host_c and host_a, freeze its progress, mark it off and destroy the instance. Without force it gives up
# (returns 1) when a step fails; with force (hard stop) it destroys the instance anyway after a best-effort copy.
retire_host() {
  local h=$1 force=${2:-} b=${BASE[$1]} ok=1 i
  [ "${TYPE[$h]}" = vast ] || { log "retire $h: not a vast host"; return 1; }
  [ "${STATE[$h]}" = off ] && return 0
  log "retire $h start${force:+ (force)}"
  [ "${STATE[$h]}" = active ] && set_state "$h" drain
  if hsn "$h" "true"; then
    # 1. stop hostd and the workers (python first, then coqc), wait for them to exit
    hsn "$h" "touch $b/STOP; for i in \$(seq 90); do [ -s $b/prep.pid ] && kill -0 \$(cat $b/prep.pid) 2>/dev/null || break; sleep 10; done
      [ -s $b/hostd.pid ] && [ \"\$(cat /proc/\$(cat $b/hostd.pid)/comm 2>/dev/null)\" = hostd.sh ] && kill \$(cat $b/hostd.pid); sleep 2
      p=\$(pgrep -x bb7coqw); [ -n \"\$p\" ] && kill \$p; sleep 3; c=\$(pgrep -x coqc); [ -n \"\$c\" ] && kill \$c
      for i in \$(seq 60); do pgrep -x bb7coqw > /dev/null || pgrep -x coqc > /dev/null || break; sleep 2; done
      p=\$(pgrep -x bb7coqw); [ -n \"\$p\" ] && kill -9 \$p; c=\$(pgrep -x coqc); [ -n \"\$c\" ] && kill -9 \$c; sleep 1; echo workers \$(pgrep -x -c bb7coqw)" >> "$HERE/feed.log" 2>&1
    # 2. claimed files back to the queue; a file whose results/ exist was finished or half-written: its outputs go to
    #    partial/ (kept on host_c, not exported or audited) and the file is requeued whole
    hsn "$h" "cd $b && mkdir -p partial && for v in run/*/*.v; do [ -e \"\$v\" ] || continue; n=\$(basename \$v .v); w=\$(dirname \$v)
        [ -e \$w/\$n.idx ] || continue
        if [ -e done/\$n.idx ]; then rm -f \$v \$w/\$n.idx; continue; fi
        for x in results/\$n.tsv logs/\$n.log.gz done/\$n.v.gz fail/\$n.tsv; do [ -e \$x ] && mv \$x partial/; done
        q=queue; [[ \$n =~ _L[0-9]{5}\$ ]] && q=queue/long
        mv \$w/\$n.idx \$q/ && mv \$v \$q/ && echo requeued \$n; done; rm -rf run/*/*; ls fail/*.tsv > /dev/null 2>&1 && bin=${BIN[$h]} && \$bin/fallback.sh $b; true" >> "$HERE/feed.log" 2>&1 || ok=0
    # 3. inputs that are not queued yet go to a home host (planned there); their partial queue files are dropped
    hsn "$h" "cd $b && for f in in/*.tsv; do [ -e \"\$f\" ] || continue; l=\$(basename \$f .tsv); [ -e plan/\$l.queued ] || echo \$l; done" > "$TMP/unpl" || ok=0
    for l in $(cat "$TMP/unpl"); do
      local d; d=$(least_home)
      hsn "$h" "cat $b/in/$l.tsv" > "$TMP/$l.tsv" && hs "$d" "cat > ${BASE[$d]}/in/$l.tsv.tmp && mv ${BASE[$d]}/in/$l.tsv.tmp ${BASE[$d]}/in/$l.tsv" < "$TMP/$l.tsv" \
        && hsn "$h" "cd $b && rm -f queue/${l}_* queue/long/${l}_* plan/$l.plan plan/$l.tcplan && mv in/$l.tsv partial/in_$l.tsv" \
        && { printf '%s\t%s\t%s\t%s\n' "$l" "$d" "$(date '+%F %T')" "moved-from-$h" >> "$HERE/feed.moves"; log "retire $h: unplanned $l -> $d"; } || ok=0
    done
    # 4. queue -> home hosts
    evacuate_queue "$h" || ok=0
    [ "$(hsn "$h" "ls $b/queue/*.v $b/queue/long/*.v $b/run/*/*.v $b/fail/*.tsv 2>/dev/null | wc -l")" = 0 ] || { log "retire $h: files left on host"; ok=0; }
    # 5. progress (frozen), results copy + verification
    hsn "$h" "$(pre "$h")python3 ${BIN[$h]}/progress_host.py $b && cat $b/progress.tsv" > "$TMP/p.$h" && mv "$TMP/p.$h" "$ST/prog_$h.tsv"
    hsn "$h" "cat $b/final_fail.tsv 2>/dev/null; true" > "$TMP/f.$h" && mv "$TMP/f.$h" "$ST/ff_$h.tsv"
    for i in 1 2 3; do vsync "$h" && break; sleep 20; done
    local vr; vr=$(vverify "$h") && log "retire $h verify OK: $vr" || { log "retire $h verify FAILED: $vr"; ok=0; }
  else
    log "retire $h: host unreachable"; ok=0
  fi
  if [ $ok = 1 ] || [ -n "$force" ]; then
    set_state "$h" off
    if [ -n "${VID[$h]}" ]; then
      vastai destroy instance "${VID[$h]}" -y > "$TMP/destroy" 2>&1 || vastai destroy instance "${VID[$h]}" > "$TMP/destroy" 2>&1 < /dev/null
      log "retire $h: destroy instance ${VID[$h]}: $(grep -v -i key "$TMP/destroy" | tr '\n' ' ' | cut -c1-200)"
    fi
    [ $ok = 1 ] || log "ALERT retire $h was forced with errors (see above); check vast_hosts/$h and requeue by hand if needed"
    return 0
  fi
  log "retire $h incomplete; will retry"
  return 1
}
