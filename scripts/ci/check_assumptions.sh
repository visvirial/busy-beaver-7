#!/usr/bin/env bash
# check_assumptions.sh [ROOT]: after `scripts/build.sh --framework-only`, print the assumptions of the bouncer
# checkers' main theorems and require "Closed under the global context" for each (no axiom is allowed for the bouncer
# checkers; the proof files' own Print Assumptions are checked by scripts/check_log.py).
#   verify_bouncer_t72i_correct  (BouncersT72I.v)
#   verify_bouncer_pf72i_correct (BouncersPF.v, chunked n0 prefix) and its parts prefix0_spec (ChunkRun.v),
#   verify_bouncer_pf_correct, verify_bouncer_pf72_correct
set -euo pipefail
ROOT=$(cd "${1:-$(dirname "$0")/../..}" && pwd)
COQC=${COQC:-coqc}
LIB=$ROOT/_build/lib
[ -f "$LIB/BouncersPF.vo" ] || { echo "check_assumptions: $LIB/BouncersPF.vo missing (run scripts/build.sh --framework-only)"; exit 2; }
THMS=(BouncersT72I.verify_bouncer_t72i_correct ChunkRun.prefix0_spec BouncersPF.verify_bouncer_pf_correct
      BouncersPF.verify_bouncer_pf72_correct BouncersPF.verify_bouncer_pf72i_correct)
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
{ echo 'From BusyCoq Require BouncersT72I ChunkRun BouncersPF.'
  for t in "${THMS[@]}"; do echo "Print Assumptions $t."; done; } > "$D/assumptions.v"
(cd "$D" && "$COQC" -q -noglob -Q "$LIB" BusyCoq assumptions.v) > "$D/out.txt" 2>&1 || { cat "$D/out.txt"; exit 1; }
n=$(grep -c '^Closed under the global context$' "$D/out.txt" || true)
if [ "$n" = "${#THMS[@]}" ] && ! grep -q -e '^Axioms:' -e '^Error' "$D/out.txt"; then
  echo "check_assumptions: OK (${#THMS[@]} theorems closed under the global context)"
else
  echo "check_assumptions: FAILED ($n of ${#THMS[@]} closed)"; cat "$D/out.txt"; exit 1
fi
