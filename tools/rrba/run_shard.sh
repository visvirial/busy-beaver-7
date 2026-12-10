#!/usr/bin/env bash
# run_shard.sh INPUT OUTDIR: one shard of the RRBA run (single-threaded), from a machine list to Coq-checked lemmas.
#
#   1. dec:   bin/rrba72 configs.tsv < INPUT -> dec.tsv (one row per input machine: tm, DECIDED|UNDECIDED, config,
#             attempts, cpu s); the cascade RL -> RA -> RB -> RC4 with the per-machine CPU limits of configs.tsv.
#             Checks: one row per input line, same tm set. dec.certs = DECIDED rows with the parameters of their
#             config (tm cfg minb0 minb1 n_skip loop1 k maxT); undecided.txt = the rest (input of the next stage)
#   2. coq:   rbatch.py gen (NB lemmas per file, one Print Assumptions per file) -> run (a failing file is split down to
#             the failing lemma; CTO s per file)
#   3. check: rbatch.py check (every OK file re-rendered from dec.certs byte for byte, each tm proven once, the log
#             has one Qed per lemma and one assumptions block within the allowlist, every proven tm is a line of
#             INPUT byte for byte) -> decided.tsv (tm, config), lemmas.tsv, files.tsv
#
# Environment: BIN (default tools/rrba/bin, from tools/rrba/build.sh), CONFIGS (default tools/rrba/configs.tsv),
#   COQC (default coqc), LIB (default _build/lib of the repository, `scripts/build.sh --framework-only`), NB (lemmas
#   per file, default 100), CTO (Coq timeout per file in s, default 7200), STAGES (all = default; decide = stage 1
#   only; coq = stages 2-3 only, after a decide run in the same OUTDIR, e.g. on another host).
# Memory: rrba72 peaked at 0.8 GB on a 200-machine test (one machine at a time) and coqc stays below ~1 GB per file; run the job
# in a memory-limited cgroup (e.g. systemd-run --user --scope -p MemoryMax=3G nice -n 19 ...). A finished stage
# writes <stage>.done and is skipped when the job is started again (dec and coq resume where they stopped).
# If /usr/bin/time exists, <stage>.time holds wall, user, sys seconds and peak RSS (KB).
set -uo pipefail
[ $# = 2 ] || { sed -n '2,24p' "$0"; exit 2; }
IN=$(realpath "$1"); W=$2
H=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$H/../.." && pwd)
BIN=${BIN:-$H/bin}; CONFIGS=$(realpath "${CONFIGS:-$H/configs.tsv}"); COQC=${COQC:-coqc}; LIB=${LIB:-$ROOT/_build/lib}
NB=${NB:-100}; CTO=${CTO:-7200}; STAGES=${STAGES:-all}; RB=$H/rbatch.py; R72=$BIN/rrba72
case $STAGES in all|decide|coq) ;; *) echo "run_shard.sh: bad STAGES $STAGES" >&2; exit 2 ;; esac
SH=$(basename "$IN" .txt)
mkdir -p "$W"; W=$(cd "$W" && pwd); cd "$W" || exit 2
log() { echo "$(date '+%F %T') [$SH.rrba] $*" | tee -a "$W/job.log" >&2; }
fail() { log "FAILED: $*"; exit 1; }
stage() { [ -e "$W/$1.done" ]; }
mark() { date +%s > "$W/$1.done"; log "stage $1 done"; }
timed() { local t=$1; shift
  if [ -x /usr/bin/time ]; then /usr/bin/time -a -f '%e %U %S %M' -o "$W/$t.time" "$@"; else "$@"; fi; }
[ -e "$IN" ] || fail "missing input $IN"
[ -x "$R72" ] || fail "missing $R72 (run tools/rrba/build.sh)"
ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -H -s)" 2>/dev/null || true
N=$(wc -l < "$IN")
log "start n=$N stages=$STAGES"

if [ "$STAGES" != coq ] && ! stage dec; then
  cp "$CONFIGS" configs.tsv
  # resume: machines that already have a row are skipped (rrba72 is deterministic up to the CPU limits)
  touch dec.tsv
  # drop a last row that an interruption left without its newline
  if [ -s dec.tsv ] && [ "$(tail -c1 dec.tsv | od -An -c | tr -d ' ')" != '\n' ]; then
    head -n "$(wc -l < dec.tsv)" dec.tsv > dec.tsv.tmp && mv dec.tsv.tmp dec.tsv; fi
  done_n=$(wc -l < dec.tsv)
  [ "$done_n" -gt 0 ] && log "resume after $done_n rows"
  tail -n +$((done_n + 1)) "$IN" | timed dec "$R72" configs.tsv >> dec.tsv 2> dec.err || fail "rrba72 rc=$?"
  [ "$(wc -l < dec.tsv)" = "$N" ] || fail "rows $(wc -l < dec.tsv) != $N"
  cmp -s <(cut -f1 dec.tsv) "$IN" || fail "dec.tsv tm column != input"
  awk -F'\t' 'NR==FNR { if ($1 !~ /^#/) p[$1] = $2 " " $3 " " $4 " " $5 " " $6 " " $7; next }
              $2=="DECIDED" { if (!($3 in p)) { print "unknown config " $3 > "/dev/stderr"; exit 1 } print $1 " " $3 " " p[$3] }' \
      configs.tsv dec.tsv > dec.certs || fail "dec.certs"
  awk -F'\t' '$2!="DECIDED" {print $1}' dec.tsv > undecided.txt
  [ $(( $(wc -l < dec.certs) + $(wc -l < undecided.txt) )) = "$N" ] || fail "DECIDED + UNDECIDED != $N"
  mark dec
fi

if [ "$STAGES" != decide ]; then
  stage dec || fail "the Coq stages need a finished decide run in $W"
  if ! stage coq; then
    if [ -s dec.certs ]; then
      [ -f c/v/index.tsv ] || python3 "$RB" gen dec.certs c/v --n "$NB" --prefix "${SH}_rrba_" 2>> job.log || fail "rbatch gen"
      mkdir -p c/r
      timed coq python3 "$RB" run c/v c/r --jobs 1 --noscope --timeout "$CTO" --coqc "$COQC" --lib "$LIB" --resume \
        2>> job.log || fail "rbatch run rc=$?"
    fi
    mark coq
  fi
  if ! stage check; then
    if [ -s dec.certs ]; then
      python3 "$RB" check c/v c/r dec.certs --input "$IN" --decided decided.tsv > c/check.txt 2>&1
      rc=$?; grep '^files OK' c/check.txt | tee -a job.log >&2
      [ $rc = 0 ] || fail "rbatch check rc=$rc (see c/check.txt)"
      cp c/r/lemmas.tsv c/r/files.tsv .
    else
      : > decided.tsv; : > lemmas.tsv; : > files.tsv
    fi
    mark check
  fi
  log "done: input $N, DECIDED $(wc -l < dec.certs), Coq OK $(wc -l < decided.tsv)"
else
  log "done (decide): input $N, DECIDED $(wc -l < dec.certs)"
fi
