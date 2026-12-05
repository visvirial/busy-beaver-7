#!/bin/bash
# vast_guard.sh -- independent hard-stop / spend guard for rented M3 hosts (2026-12-04; modelled on m2/coq/vast_guard.sh).
#   RUNDIR = $M3RUN or this directory. Reads RUNDIR/vast/instances.tsv (re-read every minute):
#       name  instance_id  hard_at_epoch  [kind]     (name = hosts.conf name; e.g. vast1  VAST_ID  1765000000)
#     kind = vast (default) | akash (instance_id = deployment dseq; closed with $AKASH_PY close DSEQ, no spend tracking;
#     "live" until vast/closed_<name> exists, which the guard writes after a successful close)
#   Every 60 s: vastai show instances --raw, keep the instances with label $LABEL (default m3s4), spend estimate
#   = sum dph_total * hours since start_date. For each listed instance that still exists:
#     now >= hard_at - RETIRE_LEAD (default 1200 s)  -> m3.py retire NAME (kill jobs, collect, return the rest to the pool),
#                                                       then destroy it at once (nothing left to do there)
#     now >= hard_at  or  spend >= SPEND_CAP          -> retire (best effort, 15 min max) and destroy, no matter what;
#                                                       after a destroy: m3.py retire NAME --gone (returns anything left)
#   Instances with the label but not in instances.tsv: ALERT in the log every round; destroyed at the spend cap.
#   Exits when no labelled instance is left. Stop the guard: touch RUNDIR/vast/guard.STOP
#   Start (detached; see RUNBOOK 9):
#     SPEND_CAP=$CAP_USD setsid nohup systemd-run --user --scope -q -p MemoryMax=512M nice -n 10 ./vast_guard.sh \
#       >> vast/guard.out 2>&1 < /dev/null &
#   The API key is never printed (vastai reads it from ~/.config/vastai or ~/.vast_api_key; output lines with "key" dropped).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); RD=${M3RUN:-$HERE}; V=$RD/vast; mkdir -p "$V"
SPEND_CAP=${SPEND_CAP:?set SPEND_CAP (USD)}; LABEL=${LABEL:-m3s4}; AKASH_PY=${AKASH_PY:-$WORK/akash/akash.py}; RETIRE_LEAD=${RETIRE_LEAD:-1200}; INTERVAL=${INTERVAL:-60}
TMP=$(mktemp -d "$V/gtmp.XXXX"); trap 'rm -rf "$TMP"' EXIT
exec 7> "$V/.guard.lock"; flock -n 7 || { echo "guard already running"; exit 1; }
echo $$ > "$V/guard.pid"
log() { echo "$(date '+%F %T') $*" >> "$V/guard.log"; }
M3() { timeout "${2:-900}" python3 "$HERE/m3.py" --rundir "$RD" retire $1 >> "$V/guard.log" 2>&1; }
retired() { awk -F'\t' -v h="$1" '$1==h{s=$2} END{print s}' "$RD/state/retired.tsv" 2>/dev/null; }
destroy() {  # destroy ID: try twice, never print the key
  local id=$1
  { vastai destroy instance "$id" -y 2>&1 || vastai destroy instance "$id" 2>&1 < /dev/null; } | grep -v -i key | head -3 >> "$V/guard.log"
}
log "start pid $$ rundir $RD label $LABEL cap \$$SPEND_CAP retire_lead ${RETIRE_LEAD}s"
while [ ! -e "$V/guard.STOP" ]; do
  if ! vastai show instances --raw > "$TMP/inst.json" 2> "$TMP/err"; then
    log "vastai show instances failed: $(grep -v -i key "$TMP/err" | head -c 200)"; sleep "$INTERVAL"; continue
  fi
  python3 - "$TMP/inst.json" "$LABEL" > "$TMP/cost" 2>> "$V/guard.log" <<'PY' || { sleep "$INTERVAL"; continue; }
import json, sys, time
L = json.load(open(sys.argv[1])); now = time.time(); tot = 0.0
for i in (L if isinstance(L, list) else L.get("instances", [])):
    if i.get("label") == sys.argv[2]:
        c = (i.get("dph_total") or 0) * max(0, now - (i.get("start_date") or now)) / 3600; tot += c
        print(i["id"], "%.2f" % c, i.get("actual_status"))
print("TOTAL %.2f" % tot)
PY
  now=$(date +%s); tot=$(awk '/^TOTAL/{print $2}' "$TMP/cost")
  over=$(awk -v t="${tot:-0}" -v c="$SPEND_CAP" 'BEGIN{print (t>=c)?1:0}')
  live=$(grep -vc '^TOTAL' "$TMP/cost")
  known=" "; akl=0
  while IFS=$'\t' read -r name id hard kind rest; do
    case $name in ''|\#*) continue ;; esac
    if [ "${kind:-vast}" = akash ]; then   # Akash lease: retire before hard_at, close at hard_at (spend cap: also close)
      [ -e "$V/closed_$name" ] && continue
      akl=$((akl + 1))
      [ "${hard:-0}" -gt 1700000000 ] 2>/dev/null || { log "ALERT $name: no valid hard_at"; hard=$now; }
      if [ "$now" -ge "$hard" ] || [ "$over" = 1 ]; then
        log "HARD STOP akash $name (dseq $id)"
        [ "$(retired "$name")" = RETIRED ] || M3 "$name --force" 900 || log "retire $name failed (rc $?)"
        python3 "$AKASH_PY" close "$id" > "$TMP/close" 2>&1; crc=$?
        grep -v -i key "$TMP/close" | head -3 >> "$V/guard.log"
        if [ $crc = 0 ] && ! grep -qi '"error"\|Traceback' "$TMP/close"; then
          date > "$V/closed_$name"; log "closed akash $id ($name)"; else log "ALERT close akash $id failed; retry next round"; fi
        [ "$(retired "$name")" = RETIRED ] || M3 "$name --gone" 300
      elif [ "$now" -ge $(( hard - RETIRE_LEAD )) ] && [ "$(retired "$name")" != RETIRED ]; then
        log "retire akash $name before the hard stop"
        M3 "$name" 1200 || M3 "$name --force" 1200 || log "retire $name failed (rc $?); close at hard_at"
      fi
      continue
    fi
    known="$known$id "
    grep -q "^$id " "$TMP/cost" || continue            # already gone
    [ "${hard:-0}" -gt 1700000000 ] 2>/dev/null || { log "ALERT $name: no valid hard_at in instances.tsv"; hard=$now; }
    if [ "$now" -ge "$hard" ] || [ "$over" = 1 ]; then
      log "HARD STOP $name (instance $id, now>=hard_at: $([ "$now" -ge "$hard" ] && echo yes || echo no), spend \$$tot / cap \$$SPEND_CAP)"
      [ "$(retired "$name")" = RETIRED ] || M3 "$name --force" 900 || log "retire $name failed (rc $?)"
      destroy "$id"; log "destroyed $id ($name)"
      [ "$(retired "$name")" = RETIRED ] || M3 "$name --gone" 300
    elif [ "$now" -ge $(( hard - RETIRE_LEAD )) ]; then
      if [ "$(retired "$name")" != RETIRED ]; then
        log "retire $name before the hard stop"
        M3 "$name" 1200 || M3 "$name --force" 1200 || log "retire $name failed (rc $?); destroy at hard_at"
      fi
      if [ "$(retired "$name")" = RETIRED ]; then destroy "$id"; log "retired and destroyed $id ($name)"; fi
    fi
  done < <(cat "$V/instances.tsv" 2>/dev/null)
  while read -r id c stt; do   # labelled instances we do not know: alert; destroy at the cap
    [ "$id" = TOTAL ] && continue
    case $known in *" $id "*) continue ;; esac
    log "ALERT instance $id has label $LABEL but is not in vast/instances.tsv (cost \$$c, $stt)"
    [ "$over" = 1 ] && { destroy "$id"; log "destroyed unknown $id (spend cap)"; }
  done < "$TMP/cost"
  [ "$live" -eq 0 ] && [ "$akl" -eq 0 ] && { log "no $LABEL instance and no open Akash lease left -> exit"; exit 0; }
  sleep "$INTERVAL"
done
log "guard.STOP seen -> exit"
