#!/bin/bash
# run_pilot.sh SHARD WORK [STAGE...]      (host_c: <=4 threads at a time, every heavy step in a MemoryMax=8G scope)
#   STAGE: s3 coq3 s4 coq4 xcheck sum   (default: all, in this order; each stage writes WORK/<stage>.done)
#   env: MC3   --max-candidates for S3 (0 = off = measured S3; set 100 only if P0 shows no loss)   default 0
#        TL3 / TL4  time limits (default 1e8 / 1e9; smaller values only for smoke tests)
#        T      threads for S3 (default 4)
#        COQC   default ~/.opam/bb/bin/coqc (host_b/host_a: ~/.opam/default/bin/coqc; lib must be built there)
set -euo pipefail
H=$(cd "$(dirname "$0")/.." && pwd)                       # .../m3/bouncer
B7=$H/port/bouncer7/target/release/bouncer7
BB=$H/coq_batch/gen/bbatch.py; LIB=$H/coq_batch/lib
CS=$H/measure/sim/certsim
COQC=${COQC:-$HOME/.opam/bb/bin/coqc}
MC3=${MC3:-0}; TL3=${TL3:-100000000}; TL4=${TL4:-1000000000}; T=${T:-4}
SH=$(readlink -f "$1"); W=$2; shift 2
STAGES=${*:-s3 coq3 s4 coq4 xcheck sum}
mkdir -p "$W"; W=$(readlink -f "$W"); cd "$W"
scope() { systemd-run --user --scope --quiet -p MemoryMax="$1" -p MemorySwapMax=0 "${@:2}"; }
log() { echo "$(date '+%F %T') $*" | tee -a "$W/pilot.log"; }
done_() { touch "$W/$1.done"; log "stage $1 done"; }

for st in $STAGES; do
  [ -e "$W/$st.done" ] && { log "skip $st (done)"; continue; }
  log "stage $st start"
  case $st in
  s3)  # S3 = measure setting (1e8 / 262144 / 512MB). ~0.93 s/machine on host_c -> 100k / 4 threads ~ 6.5 h
       mc=(); [ "$MC3" != 0 ] && mc=(--max-candidates "$MC3")
       scope 8G /usr/bin/time -v -o S3.time "$B7" --threads "$T" --time-limit "$TL3" --space-limit 262144 \
         --max-record-mb 512 "${mc[@]}" --certs S3.certs "$SH" S3.tsv 2> S3.err
       done_ s3 ;;
  coq3) # t72, 30 lemmas/file, one Print Assumptions per file; 4 coqc at a time, each in its own 3G scope
       rm -rf c3/v; python3 "$BB" gen S3.certs c3/v --n 30 --checker t72 --pa all --prefix p3_
       python3 "$BB" run c3/v c3/r --jobs 4 --mem 3G --timeout 3600 --coqc "$COQC" --lib "$LIB" --resume
       python3 "$BB" check c3/v c3/r S3.certs | tee c3/check.txt
       done_ coq3 ;;
  s4)  # S4 = 1e9 / 1M / 2GB / 100 candidates on S3 UNDECIDED with records >= 5000 and candidates <= 200.
       # record memory up to 2 GB per thread -> two scopes of 2 threads (4 threads total), 8G each.
       awk -F'\t' '$1!="tm" && $0!~/^#/ && $2=="UNDECIDED" && $16>=5000 && $18<=200 {print $1}' S3.tsv > S4.in
       log "S4 input $(wc -l < S4.in) machines"
       split -n r/2 -d -a 1 S4.in S4.in.
       for p in 0 1; do
         ( scope 8G /usr/bin/time -v -o S4.$p.time "$B7" --threads 2 --time-limit "$TL4" --space-limit 1048576 \
             --max-record-mb 2048 --max-candidates 100 --certs S4.$p.certs S4.in.$p S4.$p.tsv 2> S4.$p.err ) &
       done; wait
       cat S4.0.certs S4.1.certs > S4.certs
       done_ s4 ;;
  coq4) # S4 certs are heavier (n0 up to ~3e8: ~100 s and ~0.75 GB per lemma) -> 10 per file, 2 jobs, 4G
       rm -rf c4/v; python3 "$BB" gen S4.certs c4/v --n 10 --checker t72 --pa all --prefix p4_
       python3 "$BB" run c4/v c4/r --jobs 2 --mem 4G --timeout 7200 --coqc "$COQC" --lib "$LIB" --resume
       python3 "$BB" check c4/v c4/r S4.certs | tee c4/check.txt
       done_ coq4 ;;
  xcheck) # independent simulator (no shared code): 200 random S3 certs + up to 200 S4 certs, 4 processes
       { shuf -n 200 --random-source=<(yes 20261202) S3.certs; shuf -n 200 --random-source=<(yes 20261203) S4.certs; } > xc.in
       split -n r/4 -d -a 1 xc.in xc.in.
       scope 4G bash -c 'for p in 0 1 2 3; do "$0" 100000000 < xc.in.$p > xc.out.$p & done; wait' "$CS"
       { head -1 xc.out.0; tail -q -n +2 xc.out.?; } > xcheck.tsv
       done_ xcheck ;;
  sum) python3 "$H/pilot/pilot_summary.py" "$W" | tee summary.txt; done_ sum ;;
  *) echo "unknown stage $st" >&2; exit 2 ;;
  esac
done
