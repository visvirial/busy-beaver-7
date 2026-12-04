#!/usr/bin/env bash
# run_shard.sh MODE INPUT OUTDIR: one shard of the bouncer run (single-threaded), from a machine list to Coq-checked
# certificates. MODE = s3 (stage 1) or s4 (stage 2). This is the per-shard job of the run without its host
# management (remote queue, collection); the stages, limits and checks are the same.
#
#   1. bpf --first: exact prefilter; keeps the machines with at least one bouncer candidate (bouncer7 cannot decide
#      any other machine)
#   2. bouncer7 on the survivors -> dec.tsv, dec.certs (one certificate per DECIDED machine)
#   3. Coq: bbatch.py gen (files of NB lemmas, checker t72i, one Print Assumptions per file) -> run -> check
#      (lemma texts re-rendered from the certificates, Closed under the global context, every proven machine is a
#      line of INPUT byte for byte) -> lemmas.tsv, decided.txt
#   4. spot check of the prefilter: a few machines dropped by bpf through bouncer7 (none may be DECIDED)
#   5. certsim (independent simulator) on a sample of the certificates (s4: all of them)
#   6. s3 only: s4in.txt, the input of stage 2 (stage-1 UNDECIDED, at least 5,000 records, at most 200 candidates)
#
# OUTDIR is RESULTS/<shard>/<mode> for scripts/make_bouncer_certs.py RESULTS --mode MODE.
# Environment: BIN (default tools/bouncers/bin: bpf, bouncer7, certsim from build.sh), COQC (default coqc),
#   LIB (default _build/lib of the repository, built by `scripts/build.sh --framework-only`), CTO (Coq timeout per file).
# Memory: the decider needs up to about 1 GB (s3) / 2.7 GB (s4) per job and coqc up to about 1 GB per file; run the
# job in a memory-limited cgroup (e.g. systemd-run --user --scope -p MemoryMax=3G nice -n 19 ...). A stage that has
# finished writes <stage>.done in OUTDIR and is skipped when the job is started again.
set -uo pipefail
[ $# = 3 ] || { sed -n '2,23p' "$0"; exit 2; }
MODE=$1; IN=$(realpath "$2"); W=$3
H=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$H/../.." && pwd)
BIN=${BIN:-$H/bin}; COQC=${COQC:-coqc}; LIB=${LIB:-$ROOT/_build/lib}
B7=$BIN/bouncer7; BPF=$BIN/bpf; CS=$BIN/certsim; BB=$H/bbatch.py
case $MODE in
  s3) LIM=(--time-limit 100000000 --space-limit 262144 --max-record-mb 512); EXTRA=()
      NB=30; CTO=${CTO:-3600}; XC=20; SPOT=5; XSTEPS=100000000 ;;
  s4) LIM=(--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048); EXTRA=(--max-candidates 100)
      NB=10; CTO=${CTO:-7200}; XC=1000000; SPOT=3; XSTEPS=1000000000 ;;
  *) echo "run_shard.sh: bad mode $MODE" >&2; exit 2 ;;
esac
SH=$(basename "$IN" .txt); SH=${SH%.s4}
mkdir -p "$W"; W=$(cd "$W" && pwd); cd "$W" || exit 2
log() { echo "$(date '+%F %T') [$SH.$MODE] $*" | tee -a "$W/job.log" >&2; }
fail() { log "FAILED: $*"; exit 1; }
stage() { [ -e "$W/$1.done" ]; }
mark() { date +%s > "$W/$1.done"; log "stage $1 done"; }
tsvrows() { grep -v -e '^#' -e '^tm	' "$1" | wc -l; }
[ -e "$IN" ] || fail "missing input $IN"
for x in "$B7" "$BPF" "$CS"; do [ -x "$x" ] || fail "missing $x (run tools/bouncers/build.sh)"; done
# coqc on OCaml 4.x can overflow the default 8 MB stack on long shift-rule lists
ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -H -s)" 2>/dev/null || true
N=$(wc -l < "$IN")
log "start n=$N"

if ! stage bpf; then
  "$BPF" --first --threads 1 "${LIM[@]}" "$IN" bpf.tsv 2> bpf.err || fail "bpf rc=$?"
  [ "$(tsvrows bpf.tsv)" = "$N" ] || fail "bpf rows $(tsvrows bpf.tsv) != $N"
  cmp -s <(grep -v -e '^#' -e '^tm	' bpf.tsv | cut -f1 | LC_ALL=C sort) <(LC_ALL=C sort "$IN") || fail "bpf tm set != input"
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5>0 {print $1}' bpf.tsv > pass.txt
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5==0 {print $1}' bpf.tsv > drop.txt
  mark bpf
fi
NP=$(wc -l < pass.txt)

if ! stage dec; then
  rm -f dec.tsv dec.certs
  "$B7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" --certs dec.certs pass.txt dec.tsv 2> dec.err || fail "bouncer7 rc=$?"
  [ "$(tsvrows dec.tsv)" = "$NP" ] || fail "bouncer7 rows $(tsvrows dec.tsv) != $NP"
  nd=$(awk -F'\t' '$2=="DECIDED"' dec.tsv | wc -l); nc=$(wc -l < dec.certs)
  [ "$nd" = "$nc" ] || fail "DECIDED $nd != certs $nc"
  awk -F'\t' '$2=="HALT"' dec.tsv | grep -q . && log "WARNING: HALT rows in dec.tsv"
  mark dec
fi

if ! stage coq; then
  rm -rf c/v; mkdir -p c/r
  python3 "$BB" gen dec.certs c/v --n $NB --checker t72i --pa all --prefix "${SH}_${MODE}_" 2>> job.log || fail "bbatch gen"
  touch c/r/files.tsv c/r/lemmas.tsv
  python3 "$BB" run c/v c/r --jobs 1 --noscope --timeout $CTO --coqc "$COQC" --lib "$LIB" --resume 2>> job.log \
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
  "$CS" $XSTEPS < xc.in > xc.tsv 2> xc.err || fail "certsim rc=$?"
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
log "done: input $N, bpf survivors $NP, DECIDED $(wc -l < dec.certs), Coq OK $(wc -l < decided.txt)"
