#!/usr/bin/env bash
# run_test.sh [BIN]: regression test of bpf, bouncer7 and certsim (BIN, default tools/bouncers/bin, from build.sh)
# against the rows of the bouncer run, for a few machines of shard s0000 with the stage-1 (s3) and stage-2 (s4)
# settings: DECIDED machines (certificates byte for byte), UNDECIDED ones (OutOfTime, RecordMemory) and machines
# dropped by the prefilter. Compared: bpf columns 1-5, every bouncer7 column except time_s, the --certs lines; the
# s3 certificates must also be the lines of certs/bouncers/s0000.certs.gz. With --pf, bouncer7 must write the same
# certificates with the prefix parameters m k nl nr inserted after n1, and those must equal the output of pfparams (an
# independent simulation) on the plain certificates. About 1 minute, peak RSS about 2.5 GB.
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$H/../../.." && pwd)
BIN=${1:-$H/../bin}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail=0
rows() { awk -F'\t' '$1!~/^#/ && $1!="tm"' "$1"; }
for m in s3 s4; do
  case $m in
    s3) LIM=(--time-limit 100000000 --space-limit 262144 --max-record-mb 512); EXTRA=() ;;
    s4) LIM=(--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048); EXTRA=(--max-candidates 100) ;;
  esac
  "$BIN/bpf" --first --threads 1 "${LIM[@]}" "$H/${m}_in.txt" "$W/$m.bpf.tsv" 2> "$W/$m.bpf.err"
  rows "$W/$m.bpf.tsv" | cut -f1-5 > "$W/$m.bpf"
  awk -F'\t' '$5>0{print $1}' "$W/$m.bpf" > "$W/$m.pass"
  "$BIN/bouncer7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" --certs "$W/$m.certs" "$W/$m.pass" "$W/$m.dec.tsv" 2> "$W/$m.dec.err"
  rows "$W/$m.dec.tsv" | awk -F'\t' '{o=$1; for(i=2;i<NF;i++) o=o"\t"$i; print o}' > "$W/$m.dec"
  for x in bpf dec certs; do
    e=$H/${m}_$x.expected; [ $x = certs ] && e=$H/$m.certs.expected
    if cmp -s "$W/$m.$x" "$e"; then echo "$m $x: OK ($(wc -l < "$e") rows)"
    else echo "$m $x: MISMATCH"; diff "$e" "$W/$m.$x" | head -20; fail=1; fi
  done
  # --pf: the same certificates with m k nl nr after n1, equal to pfparams on the plain ones
  "$BIN/bouncer7" --threads 1 "${LIM[@]}" "${EXTRA[@]}" --certs "$W/$m.pf.certs" --pf "$W/$m.pass" "$W/$m.pf.tsv" 2> /dev/null
  "$BIN/pfparams" "$W/$m.certs" "$W/$m.pfp.certs" 2> "$W/$m.pfp.err" || true
  if cut -d' ' -f1-4,9- "$W/$m.pf.certs" | cmp -s - "$W/$m.certs" && cmp -s "$W/$m.pf.certs" "$W/$m.pfp.certs" \
     && [ ! -s "$W/$m.pfp.err" ]; then echo "$m certs --pf: OK (== certs + pfparams)"
  else echo "$m certs --pf: MISMATCH"; diff "$W/$m.pfp.certs" "$W/$m.pf.certs" | cut -c1-200 | head -6; fail=1; fi
  # certsim (independent simulator) on every certificate: NOHALT, edge condition at n0, >= 2 growing matches
  st=$([ $m = s3 ] && echo 100000000 || echo 1000000000)
  "$BIN/certsim" "$st" < "$W/$m.certs" > "$W/$m.xc.tsv"
  bad=$(rows "$W/$m.xc.tsv" | awk -F'\t' '!($4=="NOHALT" && $5=="1" && $8=="1" && $7>=2)' | wc -l)
  n=$(rows "$W/$m.xc.tsv" | wc -l)
  if [ "$bad" = 0 ] && [ "$n" = "$(wc -l < "$W/$m.certs")" ]; then echo "$m certsim: OK ($n certificates)"
  else echo "$m certsim: $bad of $n certificates not confirmed"; fail=1; fi
done
if [ -f "$ROOT/certs/bouncers/s0000.certs.gz" ]; then
  if gzip -dc "$ROOT/certs/bouncers/s0000.certs.gz" | grep -F -f <(cut -d' ' -f1 "$W/s3.certs") | cmp -s - "$W/s3.certs"
  then echo "s3 certs == lines of certs/bouncers/s0000.certs.gz: OK"
  else echo "s3 certs differ from certs/bouncers/s0000.certs.gz"; fail=1; fi
fi
[ $fail = 0 ] && echo "run_test: OK" || echo "run_test: FAILED"
exit $fail
