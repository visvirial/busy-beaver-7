#!/bin/bash
# m3job.sh BASE SHARD MODE        (MODE = s3 | s4)   -- one shard of the M3 bouncer pipeline, single-threaded.
#   Started by m3hostd.sh inside `systemd-run --user --scope -p MemoryMax=<jobmem> -p OOMPolicy=continue nice -n 19`.
#   Input : BASE/in/SHARD.txt (s3: the shard list; s4: BASE/in/SHARD.s4.txt = S4 filter list made by the s3 run)
#   Work  : BASE/work/SHARD/MODE/   every stage writes <stage>.done; a re-run skips finished stages (resume).
#   Output: BASE/work/SHARD/MODE/out/   (collected by the host_c feeder), then BASE/done/SHARD.MODE.DONE
#           on error: BASE/done/SHARD.MODE.FAILED (reason). Exit code != 0.
#
#   s3: bpf --first (S3) -> patched bouncer7 S3 on bpf survivors -> Coq t72i (N=30, pa=all) -> check (C5: --input)
#       -> spot (bpf-dropped sample re-run by bouncer7: must stay UNDECIDED) -> certsim sample -> S4 filter list -> summary
#   s4: bpf --first (S4) -> patched bouncer7 S4 (--max-candidates 100) -> Coq t72i (N=10) -> check -> spot -> certsim (all)
set -uo pipefail
BASE=$1; SH=$2; MODE=$3
BIN=$BASE/bin; LIB=$BASE/lib
COQC=$(cat "$BASE/coqc.path")
B7=$BIN/bouncer7; BPF=$BIN/bpf; CS=$BIN/certsim; BB=$BIN/bbatch.py
case $MODE in
  s3) IN=$BASE/in/$SH.txt
      LIM=(--time-limit 100000000 --space-limit 262144 --max-record-mb 512); EXTRA=()
      NB=30; CTO=3600; XC=20; SPOT=5; XSTEPS=100000000 ;;
  s4) IN=$BASE/in/$SH.s4.txt
      LIM=(--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048); EXTRA=(--max-candidates 100)
      NB=10; CTO=7200; XC=1000000; SPOT=3; XSTEPS=1000000000 ;;
  *) echo "bad mode $MODE" >&2; exit 2 ;;
esac
W=$BASE/work/$SH/$MODE; O=$W/out
mkdir -p "$W" "$O"; cd "$W" || exit 2
log() { echo "$(date '+%F %T') [$SH.$MODE] $*" >> "$W/job.log"; }
fail() { log "FAILED: $*"; rm -f "$BASE/queue/$SH.$MODE"; echo "$(date '+%F %T') $*" > "$BASE/done/$SH.$MODE.FAILED.tmp"; mv "$BASE/done/$SH.$MODE.FAILED.tmp" "$BASE/done/$SH.$MODE.FAILED"; exit 1; }
stage() { [ -e "$W/$1.done" ]; }
mark() { date +%s > "$W/$1.done"; log "stage $1 done"; }
tsvrows() { grep -v -e '^#' -e '^tm	' "$1" | wc -l; }   # data rows of a bouncer7/bpf TSV
[ -e "$IN" ] || fail "missing input $IN"
# coqc (OCaml 4.14 on host_c) overflows the default 8 MB stack while elaborating very long shift-rule lists
# (seen in the S4 dry run: 'Error: Stack overflow.' on a 360 kB Definition). OCaml 5 (host_b/host_a) is not affected.
ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -H -s)" 2>/dev/null || true
rm -f "$BASE/done/$SH.$MODE.FAILED"
N=$(wc -l < "$IN")
log "start pid $$ host $(hostname) n=$N"

# --- 1. bpf --first: exact candidates>0 prefilter (bouncer7 can only decide machines with a candidate) ---
if ! stage bpf; then
  /usr/bin/time -f "%e %U %M" -o bpf.time "$BPF" --first --threads 1 "${LIM[@]}" "$IN" bpf.tsv 2> bpf.err || fail "bpf rc=$?"
  [ "$(tsvrows bpf.tsv)" = "$N" ] || fail "bpf rows $(tsvrows bpf.tsv) != $N"
  cmp -s <(grep -v -e '^#' -e '^tm	' bpf.tsv | cut -f1 | sort) <(sort "$IN") || fail "bpf tm set != input"
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5>0 {print $1}' bpf.tsv > pass.txt
  awk -F'\t' '$1!~/^#/ && $1!="tm" && $5==0 {print $1}' bpf.tsv > drop.txt
  mark bpf
fi
NP=$(wc -l < pass.txt)

# --- 2. patched bouncer7 on the survivors ---
if ! stage dec; then
  rm -f dec.tsv dec.certs
  /usr/bin/time -f "%e %U %M" -o dec.time "$B7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" --certs dec.certs pass.txt dec.tsv 2> dec.err \
    || fail "bouncer7 rc=$?"
  [ "$(tsvrows dec.tsv)" = "$NP" ] || fail "bouncer7 rows $(tsvrows dec.tsv) != $NP"
  nd=$(awk -F'\t' '$2=="DECIDED"' dec.tsv | wc -l); nc=$(wc -l < dec.certs)
  [ "$nd" = "$nc" ] || fail "DECIDED $nd != certs $nc"
  awk -F'\t' '$2=="HALT"' dec.tsv | grep -q . && log "WARNING: HALT rows in dec.tsv (see dec.tsv)"
  mark dec
fi

# --- 3. Coq (t72i, Individual72 statement, N lemmas/file, one Print Assumptions per file) ---
if ! stage coq; then
  rm -rf c/v; mkdir -p c/r
  python3 "$BB" gen dec.certs c/v --n $NB --checker t72i --pa all --prefix "${SH}_${MODE}_" 2>> job.log || fail "bbatch gen"
  touch c/r/files.tsv c/r/lemmas.tsv
  python3 "$BB" run c/v c/r --jobs 1 --noscope --timeout $CTO --coqc "$COQC" --lib "$LIB" --resume 2>> job.log \
    || fail "bbatch run rc=$? (infrastructure?)"
  mark coq
fi
if ! stage check; then
  python3 "$BB" check c/v c/r dec.certs --input "$IN" --decided decided.txt > c/check.txt 2>&1
  rc=$?; grep '^files OK' c/check.txt >> job.log
  [ $rc = 0 ] || fail "bbatch check rc=$rc: $(grep '^files OK' c/check.txt)"
  mark check
fi

# --- 4. spot check of the prefilter: a few bpf-dropped machines through bouncer7 (must not be DECIDED) ---
if ! stage spot; then
  if [ -s drop.txt ]; then
    shuf -n $SPOT --random-source=<(yes "$SH$MODE") drop.txt > spot.in
    "$B7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" spot.in spot.tsv 2> spot.err || fail "spot bouncer7 rc=$?"
  else : > spot.in; printf 'tm\tresult\n' > spot.tsv; fi
  mark spot
fi

# --- 5. independent simulator on a sample of the certificates (all certs in s4) ---
if ! stage xc; then
  shuf -n $XC --random-source=<(yes "$SH$MODE") dec.certs > xc.in
  "$CS" $XSTEPS < xc.in > xc.tsv 2> xc.err || fail "certsim rc=$?"
  mark xc
fi

# --- 6. s3 only: S4 filter list (S3 UNDECIDED with records >= 5000 and candidates <= 200).
#        bpf-dropped machines are S3 UNDECIDED with candidates = 0 and bpf's (exact) record count. ---
if [ "$MODE" = s3 ] && ! stage s4in; then
  { awk -F'\t' '$1!~/^#/ && $1!="tm" && $2=="UNDECIDED" && $16>=5000 && $18<=200 {print $1}' dec.tsv
    awk -F'\t' '$1!~/^#/ && $1!="tm" && $5==0 && $3>=5000 {print $1}' bpf.tsv; } | sort > s4in.txt
  mark s4in
fi

# --- 7. summary (one row) + pack out/ ---
python3 - "$SH" "$MODE" "$IN" "$W" > summary.tsv <<'PY' || fail "summary"
import sys, os
sh, mode, inp, w = sys.argv[1:5]
def rows(f):
    if not os.path.exists(f): return []
    return [l.rstrip('\n').split('\t') for l in open(f) if l.strip() and not l.startswith('#') and not l.startswith('tm\t')]
n = sum(1 for _ in open(inp))
bpf = rows(f'{w}/bpf.tsv'); dec = rows(f'{w}/dec.tsv')
bpf_s = sum(float(r[5]) + float(r[6]) for r in bpf)
dec_s = sum(float(r[-1]) for r in dec)
nd = sum(1 for r in dec if r[1] == 'DECIDED'); nhalt = sum(1 for r in dec if r[1] == 'HALT')
f = rows(f'{w}/c/r/files.tsv'); l = rows(f'{w}/c/r/lemmas.tsv')
coq_ok = len(set(r[0] for r in l if r[1] == 'OK'))
coq_failed = len(set(r[0] for r in l if r[1] != 'OK') - set(r[0] for r in l if r[1] == 'OK'))
coq_wall = sum(float(r[4]) for r in f); coq_rss = max([int(r[5]) for r in f] or [0])
qed = [float(r[3]) for r in l if r[1] == 'OK']
chk = ([x for x in open(f'{w}/c/check.txt').read().split('\n') if x.startswith('files OK')] or [''])[-1] \
    if os.path.exists(f'{w}/c/check.txt') else ''
errs = int(chk.split('errors ')[-1]) if 'errors ' in chk else -1
spot = rows(f'{w}/spot.tsv'); spot_dec = sum(1 for r in spot if len(r) > 1 and r[1] == 'DECIDED')
xc = rows(f'{w}/xc.tsv')
xc_ok = sum(1 for r in xc if r[3] == 'NOHALT' and r[4] == '1' and r[7] == '1' and int(r[6]) >= 2)
s4in = sum(1 for _ in open(f'{w}/s4in.txt')) if mode == 's3' else 0
ndec_txt = sum(1 for _ in open(f'{w}/decided.txt'))
hdr = ['shard', 'mode', 'n', 'bpf_pass', 'bpf_core_s', 'dec_core_s', 'decided', 'halt_rows', 'coq_files', 'coq_ok', 'coq_failed',
       'coq_wall_s', 'coq_peak_rss_kb', 'qed_sum_s', 'qed_max_s', 'check_errors', 'decided_txt', 'spot_n', 'spot_decided',
       'xc_n', 'xc_ok', 's4in']
val = [sh, mode, n, len([r for r in bpf if int(r[4]) > 0]), f'{bpf_s:.1f}', f'{dec_s:.1f}', nd, nhalt, len(f), coq_ok, coq_failed,
       f'{coq_wall:.1f}', coq_rss, f'{sum(qed):.1f}', f'{max(qed or [0]):.2f}', errs, ndec_txt, len(spot), spot_dec,
       len(xc), xc_ok, s4in]
print('\t'.join(hdr)); print('\t'.join(map(str, val)))
PY
gzip -c bpf.tsv > "$O/bpf.tsv.gz"; gzip -c dec.tsv > "$O/dec.tsv.gz"; cp dec.certs decided.txt summary.tsv job.log "$O/"
cp c/r/files.tsv c/r/lemmas.tsv c/check.txt "$O/"; cp spot.tsv xc.tsv "$O/"
[ "$MODE" = s3 ] && cp s4in.txt "$O/"
tar czf "$O/coq_v.tar.gz" -C c v; tar czf "$O/coq_logs.tar.gz" -C c/r --exclude=files.tsv --exclude=lemmas.tsv .
cat bpf.time dec.time > "$O/time.txt" 2>/dev/null
md5sum < "$IN" | cut -c1-32 > "$O/input.md5"
(cd "$O" && sha256sum * > ../out.sha256 && mv ../out.sha256 .)
log "done"
rm -f "$BASE/queue/$SH.$MODE"
echo "$(date '+%F %T')" > "$BASE/done/$SH.$MODE.DONE.tmp"; mv "$BASE/done/$SH.$MODE.DONE.tmp" "$BASE/done/$SH.$MODE.DONE"
