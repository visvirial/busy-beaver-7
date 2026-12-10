#!/usr/bin/env bash
# build.sh [OUTDIR]: build the RRBA runner rrba72 into OUTDIR (default tools/rrba/bin) and print its sha256.
#   1. coqc extract/RRBA72x.v against _build/lib (scripts/build.sh --framework-only must have run; about 20 min and
#      0.5 GB, the extraction of RRBA.v dominates): Coq extraction of
#      RRBA72.decide_loop2 o Individual72.TM_from_str (the boolean the proof files evaluate) -> rrba72.ml/.mli
#   2. ocamlfind ocamlopt -package coq-core.kernel (for Uint63 / Parray, the OCaml implementations of the
#      primitive integers and arrays that the extracted code uses, ExtrOCamlInt63 / ExtrOCamlPArray) with main.ml
# Environment: COQC (default coqc), LIB (default _build/lib), OCAMLFIND (default ocamlfind). Coq 8.20.1 + OCaml
# 4.14.2 (opam) were used for the run. The extracted .ml is printed with its sha256 too: it depends only on the
# Coq sources and the Coq version, so two builds with the same Coq give the same rrba72.ml.
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$H/../.." && pwd)
O=${1:-$H/bin}; COQC=${COQC:-coqc}; LIB=${LIB:-$ROOT/_build/lib}; OCAMLFIND=${OCAMLFIND:-ocamlfind}
[ -f "$LIB/RRBA72.vo" ] || { echo "build.sh: $LIB/RRBA72.vo missing (run scripts/build.sh --framework-only)" >&2; exit 1; }
mkdir -p "$O"; O=$(cd "$O" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cp "$H/extract/RRBA72x.v" "$H/main.ml" "$W/"
cd "$W"
ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -H -s)" 2>/dev/null || true
"$COQC" -q -noglob -Q "$LIB" BusyCoq RRBA72x.v
"$OCAMLFIND" ocamlopt -thread -package coq-core.kernel,unix -linkpkg -w -a -o rrba72 rrba72.mli rrba72.ml main.ml
cp rrba72 rrba72.ml "$O/"
(cd "$O" && sha256sum rrba72.ml rrba72)
