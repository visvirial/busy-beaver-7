#!/usr/bin/env bash
# run_test.sh hints BOUNCE_HINTS   the hint finder reproduces hints.txt from certs.txt
# run_test.sh coq [ROOT]           Coq accepts hints.txt and sim.tsv (proofs without axioms) and rejects broken hints;
#                                  needs `scripts/build.sh --framework-only` (ROOT/_build/lib) and coqc
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); COQC=${COQC:-coqc}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
case "${1:-}" in
hints)
  "$(realpath "${2:?usage: run_test.sh hints BOUNCE_HINTS}")" < "$H/certs.txt" > "$W/out"
  # columns 2 and 3 are estimated seconds
  diff <(cut -d' ' -f1,4- "$H/hints.txt") <(cut -d' ' -f1,4- "$W/out") || { echo "hints: MISMATCH"; exit 1; }
  echo "hints: OK ($(wc -l < "$W/out") certificates)" ;;
coq)
  LIB=$(cd "${2:-$H/../../..}" && pwd)/_build/lib
  [ -f "$LIB/BlockBouncer72.vo" ] || { echo "no $LIB/BlockBouncer72.vo (run scripts/build.sh --framework-only)"; exit 2; }
  # broken hints: a longer or shorter cycle, another block size, and for the first repeater a longer or shorter word or
  # one more cell to skip (pairs "skip 0" are only block boundaries, so changing them need not break anything)
  awk '{ n = split($0, a, " "); r = 0
         for (i = 11; i < n && !r; i += 2) { if (a[i] == ";") i++; if (a[i + 1] > 0) r = i }
         if (!r) { print "no repeater: " $0 > "/dev/stderr"; exit 1 }
         split("10 10 4 " r + 1 " " r + 1 " " r, col, " "); split("1 -1 1 1 -1 1", by, " ")
         for (k = 1; k <= 6; k++) { s = a[1]; for (i = 2; i <= n; i++) s = s " " (i == col[k] ? a[i] + by[k] : a[i]); print s } }' \
    "$H/hints.txt" > "$W/broken"
  "$H/../render.py" bounce "$H/hints.txt" "$W/accept_bounce.v"
  "$H/../render.py" sim "$H/sim.tsv" "$W/accept_sim.v"
  "$H/../render.py" reject "$W/broken" "$W/reject.v"
  cd "$W"
  for f in accept_bounce accept_sim reject; do
    { "$COQC" -q -noglob -Q "$LIB" BusyCoq $f.v > $f.log 2>&1; echo "EXIT $?" >> $f.log; } &
  done
  wait
  for f in accept_bounce accept_sim reject; do
    n=$(grep -c '^Lemma' $f.v)
    if [ "$(tail -1 $f.log)" = "EXIT 0" ] && [ "$(grep -c 'Finished transaction.*(successful)' $f.log)" = "$n" ] \
       && [ "$(grep -c '^Closed under the global context$' $f.log)" = 1 ]; then echo "coq $f: OK ($n lemmas)"
    else echo "coq $f: FAILED"; tail -20 $f.log; exit 1; fi
  done ;;
*) sed -n '2,4p' "$0"; exit 2 ;;
esac
