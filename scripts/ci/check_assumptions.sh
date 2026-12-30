#!/usr/bin/env bash
# check_assumptions.sh [ROOT]: after `scripts/build.sh --framework-only`, print the assumptions of the bouncer
# checkers', the halting checker's and the accelerated checkers' main theorems and require "Closed under the global context" for each (no axiom
# is allowed for them; the proof files' own Print Assumptions are checked by scripts/check_log.py).
#   verify_bouncer_t72i_correct  (BouncersT72I.v)
#   verify_bouncer_pf72i_correct (BouncersPF.v, chunked n0 prefix) and its parts prefix0_spec (ChunkRun.v),
#   verify_bouncer_pf_correct, verify_bouncer_pf72_correct
#   bp_HALT_spec                 (BPHalt.v, halting proofs: bp_HALT tm p = true -> halts tm c0)
#   accel_spec, bounce_spec      (BlockSim72.v, BlockBouncer72.v: the accelerated checkers)
# Then the same for the RRBA theorems of coq/framework/RRBA72.v, whose assumptions must all be in the CTL/RRBA
# allowlist of scripts/check_log.py (CTL_ALLOWED: the primitive integers and arrays and their specification axioms;
# busycoq's RRBA.v keeps its hash tables in primitive arrays), exactly one assumptions block per theorem:
#   rrba72_loop1_correct, rrba72_loop2_correct (RRBA72.v)
#   rrba72_fast1_correct, rrba72_fast2_correct (RRBAFast72.v)
set -euo pipefail
ROOT=$(cd "${1:-$(dirname "$0")/../..}" && pwd)
COQC=${COQC:-coqc}
LIB=$ROOT/_build/lib
for f in BouncersPF BPHalt RRBA72 RRBAFast72 BlockSim72 BlockBouncer72; do
  [ -f "$LIB/$f.vo" ] || { echo "check_assumptions: $LIB/$f.vo missing (run scripts/build.sh --framework-only)"; exit 2; }
done
THMS=(BouncersT72I.verify_bouncer_t72i_correct ChunkRun.prefix0_spec BouncersPF.verify_bouncer_pf_correct
      BouncersPF.verify_bouncer_pf72_correct BouncersPF.verify_bouncer_pf72i_correct BPHalt.bp_HALT_spec
      BlockSim72.accel_spec BlockBouncer72.bounce_spec)
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
{ echo 'From BusyCoq Require BouncersT72I ChunkRun BouncersPF BPHalt BlockSim72 BlockBouncer72.'
  for t in "${THMS[@]}"; do echo "Print Assumptions $t."; done; } > "$D/assumptions.v"
(cd "$D" && "$COQC" -q -noglob -Q "$LIB" BusyCoq assumptions.v) > "$D/out.txt" 2>&1 || { cat "$D/out.txt"; exit 1; }
n=$(grep -c '^Closed under the global context$' "$D/out.txt" || true)
if [ "$n" = "${#THMS[@]}" ] && ! grep -q -e '^Axioms:' -e '^Error' "$D/out.txt"; then
  echo "check_assumptions: OK (${#THMS[@]} theorems closed under the global context)"
else
  echo "check_assumptions: FAILED ($n of ${#THMS[@]} closed)"; cat "$D/out.txt"; exit 1
fi

RTHMS=(RRBA72.rrba72_loop1_correct RRBA72.rrba72_loop2_correct
       RRBAFast72.rrba72_fast1_correct RRBAFast72.rrba72_fast2_correct)
{ echo 'From BusyCoq Require RRBA72 RRBAFast72.'
  for t in "${RTHMS[@]}"; do echo "Print Assumptions $t."; done; } > "$D/rrba.v"
(cd "$D" && "$COQC" -q -noglob -Q "$LIB" BusyCoq rrba.v) > "$D/rrba.txt" 2>&1 || { cat "$D/rrba.txt"; exit 1; }
python3 -c '
import re, sys
sys.path.insert(0, sys.argv[1])
from check_log import CTL_ALLOWED
text, want = open(sys.argv[2]).read(), int(sys.argv[3])
blocks, cur = [], None
for line in text.split("\n"):
    if line == "Closed under the global context":
        blocks.append([]); cur = None
    elif line == "Axioms:":
        cur = []; blocks.append(cur)
    elif cur is not None:
        m = re.match(r"^([A-Za-z_][\w.\x27]*) :", line)
        if m:
            cur.append(m.group(1))
        elif not line.startswith(" "):
            cur = None
axs = set(a for b in blocks for a in b)
bad = sorted(a for a in axs if not CTL_ALLOWED.match(a))
if len(blocks) != want or bad or re.search(r"(?m)^Error", text):
    print("check_assumptions: RRBA FAILED (%d of %d blocks; axioms outside the allowlist: %s)"
          % (len(blocks), want, " ".join(bad) or "none"))
    print(text); sys.exit(1)
print("check_assumptions: OK (%d RRBA theorems, %d distinct axioms, all in the CTL/RRBA allowlist)" % (want, len(axs)))
' "$ROOT/scripts" "$D/rrba.txt" "${#RTHMS[@]}"
