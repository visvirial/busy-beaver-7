#!/bin/bash
# pubsync.sh: every 6 h, export finished BusyCoq proofs into the public repository (tools_bb7/pubrepo,
# github.com/visvirial/busy-beaver-7), commit if something changed, push to origin main.
# Read-only on host_a/host_b (export_results.sh: ssh + tar to stdout). 2026-12-01: + the rented hosts' results, read from
# their verified mirror on host_a (BASE/vast_copy/vast1, vast2; written by coqfeed.sh vsync, see VAST.md). host_c: 1-2 threads, no heavy work.
# Start:  see RUN.md ("Automatic update of the public repository"). Stop: touch tools_bb7/m2/coq/pubsync.STOP (checked every minute).
# Ends by itself after one final sync once COQ_ALL_DONE exists.
# On any check failure: no commit, no push; writes pubsync.FAILED (reason) and exits.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../pubrepo" && pwd)
LOG=$HERE/pubsync.log; STOPF=$HERE/pubsync.STOP; FAILF=$HERE/pubsync.FAILED; DONEF=$HERE/COQ_ALL_DONE
CACHE=$HERE/pubcache
INTERVAL=${PUBSYNC_INTERVAL:-21600}
EXPORT_ARGS=(--cache "$CACHE" --src host_a:$SCRATCH/bb7m2/coq
             --host host_a:$SCRATCH/bb7m2/coq --host host_b:$HOME/bb7coq/base
             --host host_a:$SCRATCH/bb7m2/coq/vast_copy/vast1 --host host_a:$SCRATCH/bb7m2/coq/vast_copy/vast2
             --forbid USERNAME --forbid 'home\.' --forbid '/mnt[/]nvme' --forbid '/home[/][a-z]')
exec 9> "$HERE/.pubsync.lock"; flock -n 9 || { echo "$(date '+%F %T') pubsync already running"; exit 1; }
echo $$ > "$HERE/pubsync.pid"
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }
fail() { log "FAILED: $*"; printf '%s %s\n' "$(date '+%F %T')" "$*" > "$FAILF"; exit 1; }
[ -e "$FAILF" ] && { log "pubsync.FAILED exists, not starting (remove it after fixing the cause)"; exit 1; }
export OMP_NUM_THREADS=1
log "pubsync start pid $$ (interval ${INTERVAL}s)"

count_lemmas() { cat "$REPO"/certs/*.tsv 2>/dev/null | grep -vc '^tm	' || true; }

sync_once() {   # $1 = 1 for the final sync
  local final=$1 before after n msg out
  cd "$REPO" || fail "no repo $REPO"
  [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || fail "repo not on branch main"
  if [ -n "$(git status --porcelain)" ]; then fail "repo has uncommitted changes before export: $(git status --porcelain | head -3 | tr '\n' ' ')"; fi
  # origin/main may have commits made elsewhere (e.g. CI workflow files): fast-forward before exporting
  if ! git fetch -q origin main >> "$LOG" 2>&1; then log "git fetch failed, retry at the next run"; return 0; fi
  git merge -q --ff-only origin/main >> "$LOG" 2>&1 || fail "local main cannot be fast-forwarded to origin/main"
  before=$(count_lemmas)
  local fa=(); [ "$final" = 1 ] && fa=(--final)
  out=$(nice -n 10 taskset -c 0,1 "$REPO/scripts/export_results.sh" "${EXPORT_ARGS[@]}" "${fa[@]}" 2>&1)
  local rc=$?
  echo "$out" | sed 's/^/  /' >> "$LOG"
  if [ $rc -eq 3 ]; then log "hosts not reachable (export exit 3), retry at the next run"; return 0; fi
  if [ $rc -ne 0 ]; then
    git checkout -q -- . && git clean -fdq -- coq/proofs certs   # drop the failed export (nothing was committed)
    fail "export_results.sh exit $rc: $(echo "$out" | grep -E 'FAIL|PROBLEM' | head -3 | tr '\n' ' ')"
  fi
  # second, independent guard before anything leaves this machine
  if git grep -nIE -e USERNAME -e 'home\.' -- . ':!busycoq' > /dev/null 2>&1 || \
     grep -rIlE --exclude-dir=.git --exclude-dir=busycoq --exclude-dir=_build -e USERNAME -e 'home\.' . > /dev/null; then
    git checkout -q -- . && git clean -fdq -- coq/proofs certs
    fail "private string found in the repository tree"
  fi
  git add -A coq/proofs certs README.md halters
  if git diff --cached --quiet; then log "no change"; return 0; fi
  after=$(count_lemmas); n=$((after - before))
  if [ "$n" -gt 0 ]; then msg="Add proofs: $n new lemmas ($(date -u +%F))"
  else msg="Update status ($(date -u +%F))"; fi
  [ "$final" = 1 ] && msg="$msg [final]"
  git diff --cached --name-only | grep -vE '^(coq/proofs/[br][0-9]{3}/|certs/[br][0-9]{3}\.tsv$|README\.md$|halters/)' \
    && fail "unexpected paths staged"
  git commit -q -m "$msg" || fail "git commit failed"
  local tries=0
  until git push -q origin main >> "$LOG" 2>&1; do
    tries=$((tries + 1)); [ $tries -ge 5 ] && fail "git push failed 5 times (commit $(git rev-parse --short HEAD) is local only)"
    sleep 120
    # a push rejected as non-fast-forward: rebase the export commit onto the new origin/main (it touches only
    # coq/proofs, certs, halters and the STATUS section of README.md); on a conflict give up without pushing
    if git fetch -q origin main >> "$LOG" 2>&1 && ! git merge-base --is-ancestor origin/main HEAD; then
      if ! git rebase -q origin/main >> "$LOG" 2>&1; then
        git rebase --abort >> "$LOG" 2>&1
        fail "rebase onto origin/main failed (commit $(git rev-parse --short HEAD) is local only)"
      fi
      log "rebased onto origin/main $(git rev-parse --short origin/main)"
    fi
  done
  log "pushed $(git rev-parse --short HEAD): $msg (total $after lemmas)"
}

while :; do
  [ -e "$STOPF" ] && { log "pubsync.STOP found, exiting"; exit 0; }
  if [ -e "$DONEF" ]; then
    log "COQ_ALL_DONE found: final sync"
    sync_once 1
    log "final sync done, exiting"; exit 0
  fi
  sync_once 0
  log "next run at $(date -d "+$INTERVAL sec" '+%F %T')"
  for ((s = 0; s < INTERVAL; s += 60)); do
    [ -e "$STOPF" ] && { log "pubsync.STOP found, exiting"; exit 0; }
    [ -e "$DONEF" ] && break
    sleep 60
  done
done
