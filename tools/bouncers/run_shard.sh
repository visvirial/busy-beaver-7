#!/usr/bin/env bash
# run_shard.sh MODE INPUT OUTDIR: one shard of the bouncer run (single-threaded), from a machine list to Coq-checked
# certificates. MODE = s3 (stage 1), s4 (stage 2) or s5 (run C2: the machines left after the CTL stages, with the
# larger "L1" limits and the BouncersPF checker). This is the per-shard job of the run without its host management
# (remote queue, collection); the stages, limits and checks are the same.
#
#   1. bpf --first: exact prefilter; keeps the machines with at least one bouncer candidate (bouncer7 cannot decide
#      any other machine)
#   2. bouncer7 on the survivors -> dec.tsv, dec.certs (one certificate per DECIDED machine; s5: with --pf, so each
#      line carries the prefix parameters m k nl nr after n1)
#   3. spot check of the prefilter: a few machines dropped by bpf through bouncer7 (none may be DECIDED)
#   4. certsim (independent simulator) on a sample of the certificates (s4: all of them)
#   5. Coq: bbatch.py gen (files of NB lemmas, checker t72i, s5: pf; one Print Assumptions per file) -> run -> check
#      (lemma texts re-rendered from the certificates, Closed under the global context, every proven machine is a
#      line of INPUT byte for byte) -> lemmas.tsv, decided.txt
#   6. s3 only: s4in.txt, the input of stage 2 (stage-1 UNDECIDED, at least 5,000 records, at most 200 candidates)
#
# OUTDIR is RESULTS/<shard>/<mode> for scripts/make_bouncer_certs.py RESULTS --mode MODE.
# Environment: BIN (default tools/bouncers/bin: bpf, bouncer7, certsim from build.sh), COQC (default coqc),
#   LIB (default _build/lib of the repository, built by `scripts/build.sh --framework-only`), CTO (Coq timeout per file),
#   STAGES (all = default; decide = stages 1-4 and 6 only, no Coq needed; coq = stages 5 only, after a decide run in
#   the same OUTDIR, e.g. on another host).
# Memory: the decider needs up to about 1 GB (s3) / 2.7 GB (s4, old binary; 0.7 GB with the faster version) / 1.2 GB
# (s5) per job and coqc up to about 1 GB (s5: 1.3 GB) per file; run the job in a memory-limited cgroup (e.g.
# systemd-run --user --scope -p MemoryMax=3G nice -n 19 ...). A stage that has finished writes <stage>.done in OUTDIR
# and is skipped when the job is started again; a stage that was interrupted is redone from its start (the Coq stage
# resumes file by file). If /usr/bin/time exists, <stage>.time holds wall, user, sys seconds and peak RSS (KB) of the
# stage's main program.
set -uo pipefail
[ $# = 3 ] || { sed -n '2,31p' "$0"; exit 2; }
MODE=$1; IN=$(realpath "$2"); W=$3
H=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$H/../.." && pwd)
BIN=${BIN:-$H/bin}; COQC=${COQC:-coqc}; LIB=${LIB:-$ROOT/_build/lib}
B7=$BIN/bouncer7; BPF=$BIN/bpf; CS=$BIN/certsim; BB=$H/bbatch.py
STAGES=${STAGES:-all}; CHK=t72i; PF=()
case $MODE in
  s3) LIM=(--time-limit 100000000 --space-limit 262144 --max-record-mb 512); EXTRA=()
      NB=30; CTO=${CTO:-3600}; XC=20; SPOT=5; XSTEPS=100000000; XCMAX=${XCMAX:-0} ;;
  s4) LIM=(--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048); EXTRA=(--max-candidates 100)
      NB=10; CTO=${CTO:-7200}; XC=1000000; SPOT=3; XSTEPS=1000000000; XCMAX=${XCMAX:-0} ;;
  # s5 (run C2): Qed up to ~800 s per lemma on a rin core (~2.2x that on a rented vCPU); certsim runs at least XSTEPS
  # steps per certificate (~40 s at 1e10), so only a sample. Some certificates take days in certsim, so its wall clock
  # is capped at XCMAX seconds (s5: 12 h; 0 = no cap): see the xc stage below.
  s5) LIM=(--time-limit 10000000000 --space-limit 4194304 --max-record-mb 8192); EXTRA=(--max-candidates 1000)
      PF=(--pf); CHK=pf; NB=4; CTO=${CTO:-21600}; XC=2; SPOT=3; XSTEPS=10000000000; XCMAX=${XCMAX:-43200} ;;
  *) echo "run_shard.sh: bad mode $MODE" >&2; exit 2 ;;
esac
case $STAGES in all|decide|coq) ;; *) echo "run_shard.sh: bad STAGES $STAGES" >&2; exit 2 ;; esac
SH=$(basename "$IN" .txt); SH=${SH%.s4}
mkdir -p "$W"; W=$(cd "$W" && pwd); cd "$W" || exit 2
log() { echo "$(date '+%F %T') [$SH.$MODE] $*" | tee -a "$W/job.log" >&2; }
fail() { log "FAILED: $*"; exit 1; }
stage() { [ -e "$W/$1.done" ]; }
mark() { date +%s > "$W/$1.done"; log "stage $1 done"; }
tsvrows() { grep -v -e '^#' -e '^tm	' "$1" | wc -l; }
# timed STAGE CMD...: run CMD, recording wall/user/sys seconds and peak RSS in STAGE.time when /usr/bin/time exists
timed() { local t=$1; shift
  if [ -x /usr/bin/time ]; then /usr/bin/time -f '%e %U %S %M' -o "$W/$t.time" "$@"; else "$@"; fi; }
[ -e "$IN" ] || fail "missing input $IN"
for x in "$B7" "$BPF" "$CS"; do [ -x "$x" ] || fail "missing $x (run tools/bouncers/build.sh)"; done
if [ "$STAGES" = coq ]; then stage xc || fail "STAGES=coq needs a finished decide run in $W"; fi
# coqc on OCaml 4.x can overflow the default 8 MB stack on long shift-rule lists
ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -H -s)" 2>/dev/null || true
N=$(wc -l < "$IN")
log "start n=$N stages=$STAGES"

if [ "$STAGES" != coq ]; then
if ! stage bpf; then
  timed bpf "$BPF" --first --threads 1 "${LIM[@]}" "$IN" bpf.tsv 2> bpf.err || fail "bpf rc=$?"
  [ "$(tsvrows bpf.tsv)" = "$N" ] || fail "bpf rows $(tsvrows bpf.tsv) != $N"
  cmp -s <(grep -v -e '^#' -e '^tm	' bpf.tsv | cut -f1 | LC_ALL=C sort) <(LC_ALL=C sort "$IN") || fail "bpf tm set != input"
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5>0 {print $1}' bpf.tsv > pass.txt
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5==0 {print $1}' bpf.tsv > drop.txt
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $2=="Halted" {print $1}' bpf.tsv > halt.txt
  [ -s halt.txt ] && log "WARNING: $(wc -l < halt.txt) machines halt within the time limit (halt.txt)"
  mark bpf
fi
NP=$(wc -l < pass.txt)

if ! stage dec; then
  rm -f dec.tsv dec.certs
  timed dec "$B7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" --certs dec.certs "${PF[@]}" pass.txt dec.tsv 2> dec.err || fail "bouncer7 rc=$?"
  [ "$(tsvrows dec.tsv)" = "$NP" ] || fail "bouncer7 rows $(tsvrows dec.tsv) != $NP"
  nd=$(awk -F'\t' '$2=="DECIDED"' dec.tsv | wc -l); nc=$(wc -l < dec.certs)
  [ "$nd" = "$nc" ] || fail "DECIDED $nd != certs $nc"
  awk -F'\t' '$2=="HALT"' dec.tsv | grep -q . && log "WARNING: HALT rows in dec.tsv"
  mark dec
fi

if ! stage spot; then
  if [ -s drop.txt ]; then
    shuf -n $SPOT --random-source=<(yes "$SH$MODE") drop.txt > spot.in
    "$B7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" spot.in spot.tsv 2> spot.err || fail "spot bouncer7 rc=$?"
    awk -F'\t' '$2=="DECIDED"' spot.tsv | grep -q . && fail "a machine dropped by bpf is DECIDED by bouncer7"
  else : > spot.in; printf 'tm\tresult\n' > spot.tsv; fi
  mark spot
fi

if ! stage xc; then
  shuf -n $XC --random-source=<(yes "$SH$MODE") dec.certs > xc.in
  # certsim is a sanity check on a sample (Coq checks every certificate): when it reaches the XCMAX wall-clock cap
  # (timeout rc 124), the rows it finished are kept, xc.timeout says so and the stage still counts as done.
  timed xc timeout "$XCMAX" "$CS" $XSTEPS < xc.in > xc.tsv 2> xc.err; rc=$?
  if [ $rc = 124 ]; then
    echo "certsim wall-clock cap $XCMAX s reached; $(tsvrows xc.tsv) of $(wc -l < xc.in) sampled certificates finished" > xc.timeout
    sed -i '/^Command /d' xc.time 2> /dev/null   # GNU time prepends "Command exited with non-zero status 124"
    log "WARNING: certsim stopped at the $XCMAX s cap (xc.timeout)"
  elif [ $rc != 0 ]; then fail "certsim rc=$rc"; fi
  # every sampled certificate: NOHALT, edge condition at n0, at least 2 matches with growing counts
  bad=$(awk -F'\t' '$1!~/^#/ && $1!="tm" && !($4=="NOHALT" && $5=="1" && $8=="1" && $7>=2)' xc.tsv | wc -l)
  [ "$bad" = 0 ] || log "WARNING: certsim: $bad certificates without NOHALT/edge/growing matches (see xc.tsv)"
  mark xc
fi

if [ "$MODE" = s3 ] && ! stage s4in; then
  { awk -F'\t' '$1!~/^#/ && $1!="tm" && $2=="UNDECIDED" && $16>=5000 && $18<=200 {print $1}' dec.tsv
    awk -F'\t' '$1!~/^#/ && $1!="tm" && $5==0 && $3>=5000 {print $1}' bpf.tsv; } | LC_ALL=C sort > s4in.txt
  mark s4in
fi
fi
NP=$(wc -l < pass.txt)

if [ "$STAGES" != decide ]; then
if ! stage coq; then
  rm -rf c/v; mkdir -p c/r
  python3 "$BB" gen dec.certs c/v --n $NB --checker $CHK --pa all --prefix "${SH}_${MODE}_" 2>> job.log || fail "bbatch gen"
  touch c/r/files.tsv c/r/lemmas.tsv
  timed coq python3 "$BB" run c/v c/r --jobs 1 --noscope --timeout $CTO --coqc "$COQC" --lib "$LIB" --resume 2>> job.log \
    || fail "bbatch run rc=$?"
  mark coq
fi
if ! stage check; then
  python3 "$BB" check c/v c/r dec.certs --input "$IN" --decided decided.txt > c/check.txt 2>&1
  rc=$?; grep '^files OK' c/check.txt | tee -a job.log >&2
  [ $rc = 0 ] || fail "bbatch check rc=$rc"
  cp c/r/lemmas.tsv c/r/files.tsv .
  mark check
fi
fi
if [ "$STAGES" = decide ]; then log "done (decide): input $N, bpf survivors $NP, DECIDED $(wc -l < dec.certs)"
else log "done: input $N, bpf survivors $NP, DECIDED $(wc -l < dec.certs), Coq OK $(wc -l < decided.txt)"; fi
