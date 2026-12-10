#!/usr/bin/env bash
# run_test.sh [BIN]: regression test of the RRBA runner (BIN, default tools/rrba/bin, from tools/rrba/build.sh) and of
# the publication path, on 11 machines of the 200-machine test run of the RRBA cascade (3 decided by RL, 1 by RA, 1 by
# RB, 2 by RC4, 4 undecided; every attempt far below its CPU limit, so the verdicts do not depend on the host speed).
#   0. the extracted rrba72.ml has the sha256 of the run's binary (rrba72.ml.sha256: same Coq sources, same Coq)
#   1. tools/rrba/run_shard.sh on in.txt (as chunk c0000): rrba72 cascade, rbatch.py gen / run (coqc) / check.
#      Compared: dec.tsv without the CPU times (dec.expected), dec.certs (certs.expected) and decided.tsv
#      (decided.expected), byte for byte
#   2. scripts/make_rrba_certs.py (stage a) on that run directory, in an empty repository root, and
#      scripts/gen_rrba.py manifest: certs/rrba/a000.certs.gz (uncompressed: a000.certs.expected),
#      certs/rrba/chunks/a.tsv (chunks.expected), certs/rrba/files.tsv (files.tsv.expected, which fixes the sha256 of
#      the rendered proof file) and docs/rrba_stageA_configs.tsv (== tools/rrba/configs.tsv) byte for byte; then
#      gen_rrba.py check, gen_rrba.py render and scripts/build.sh on the rendered file (coqc + scripts/check_log.py)
# Needs _build/lib (scripts/build.sh --framework-only), coqc, python3 and /usr/bin/time. About 3 minutes (Coq).
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$H/../../.." && pwd)
BIN=$(cd "${1:-$H/../bin}" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail=0
same() {  # same NAME EXPECTED GOT
  if cmp -s "$2" "$3"; then echo "$1: OK ($(wc -l < "$2") lines)"
  else echo "$1: MISMATCH"; diff "$2" "$3" | cut -c1-200 | head -20; fail=1; fi
}

# 0. the extracted code
echo "$(cut -d' ' -f1 "$H/rrba72.ml.sha256")  rrba72.ml" > "$W/ml.expected"
(cd "$BIN" && sha256sum rrba72.ml) > "$W/ml.got"
same "rrba72.ml sha256" "$W/ml.expected" "$W/ml.got"

# 1. one shard of the run
cp "$H/in.txt" "$W/c0000.txt"
BIN=$BIN NB=100 CTO=1800 "$ROOT/tools/rrba/run_shard.sh" "$W/c0000.txt" "$W/c0000" 2> "$W/run_shard.err" \
  || { echo "run_shard.sh failed"; cat "$W/run_shard.err"; exit 1; }
awk -F'\t' -v OFS='\t' '{a=$4; gsub(/\/[0-9.]+/, "", a); print $1, $2, $3, a}' "$W/c0000/dec.tsv" > "$W/dec"
same "rrba72 verdicts (dec.tsv)" "$H/dec.expected" "$W/dec"
same "certificates (dec.certs)" "$H/certs.expected" "$W/c0000/dec.certs"
same "Coq-checked machines (decided.tsv)" "$H/decided.expected" "$W/c0000/decided.tsv"

# 2. publication
R=$W/root; mkdir -p "$R/docs"
python3 "$ROOT/scripts/make_rrba_certs.py" --root "$R" --stage a --input "$H/in.txt" "$W/c0000"
python3 "$ROOT/scripts/gen_rrba.py" --root "$R" manifest -j 1
gzip -dc "$R/certs/rrba/a000.certs.gz" > "$W/a000.certs"
same "certs/rrba/a000.certs.gz" "$H/a000.certs.expected" "$W/a000.certs"
same "certs/rrba/chunks/a.tsv" "$H/chunks.expected" "$R/certs/rrba/chunks/a.tsv"
same "certs/rrba/files.tsv" "$H/files.tsv.expected" "$R/certs/rrba/files.tsv"
same "docs/rrba_stageA_configs.tsv" "$ROOT/tools/rrba/configs.tsv" "$R/docs/rrba_stageA_configs.tsv"
if python3 "$ROOT/scripts/gen_rrba.py" --root "$R" check -j 1 > "$W/check.txt"; then echo "gen_rrba.py check: OK"
else echo "gen_rrba.py check: FAILED"; cat "$W/check.txt"; fail=1; fi
python3 "$ROOT/scripts/gen_rrba.py" --root "$R" render --out "$W/rr"
mapfile -t files < <(find "$W/rr" -name '*.v' | sort)
if "$ROOT/scripts/build.sh" -j 1 --reuse-lib --no-source-check "${files[@]}" > "$W/build.txt" 2>&1; then
  echo "rendered proof files compiled and checked: OK ($(awk -F'\t' '$2=="OK"' "$ROOT/_build/summary.tsv" | wc -l) files,"\
       "$(awk -F'\t' '{split($4, a, " "); n += a[2]} END {print n + 0}' "$ROOT/_build/summary.tsv") lemmas)"
else echo "rendered proof files: FAILED"; cat "$W/build.txt"; fail=1; fi

[ $fail = 0 ] && echo "run_test: OK" || echo "run_test: FAILED"
exit $fail
