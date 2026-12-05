#!/usr/bin/env bash
# run.sh VARIANT_DIR [--quick] [--neg] [--only m01,m05,...] [-j N]
#
# Compiles each benchmark proof VARIANT_DIR/mXX.v (ids from bench.tsv) and, with --neg, the controls
# VARIANT_DIR/neg_*.v (must FAIL) and VARIANT_DIR/info_*.v (reported only), each inside
#   systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0
# Writes VARIANT_DIR/results.tsv (and _build/, logs/).
#
# Variant layout:
#   mXX.v       one file per bench machine; must define  nh_1 : ~halts (TM_from_str "<tm>") c0
#   coqflags    (optional) one line of extra coqc load-path args replacing the default
#               "-Q $WORK/tools_bb7/coqopt/lib BusyCoq" (e.g. a variant lib "-Q $V/lib BusyCoq")
#               If the variant uses its own lib, it must still contain busycoq's unchanged TM.v / BB72.v /
#               Individual.v / Individual72.v; run.sh compares them byte for byte with the shared lib.
#   -quick: skip machines with size L (m12, m13);  -j N: parallel jobs (default 2, host_c limit)
# Statement check: after compiling mXX.v, run.sh compiles a separate file that imports the shared-style
#   headers and does  Definition chk : ~halts (TM_from_str "<tm from bench.tsv>") c0 := mXX.nh_1.
#   Print Assumptions chk.   -> only PrimInt63.*, Uint63.eqb_refl, Uint63.eqb_correct allowed.
#   Source mXX.v must not contain Admitted/admit/Axiom/Parameter/... (same list as pubrepo check_log.py).
# Columns: id kind T P n0 steps status qed_s wall_s maxrss_MB it_per_s axioms
#   it_per_s = steps/qed_s with steps = T+2P (TC) or T+n0 (cycler) from bench.tsv.
set -uo pipefail
B=$WORK/tools_bb7/coqopt/bench
LIB=$WORK/tools_bb7/coqopt/lib
COQC=${COQC:-$HOME/.opam/bb/bin/coqc}
V=""; QUICK=0; NEG=0; ONLY=""; J=2
while [ $# -gt 0 ]; do
  case "$1" in
    --quick) QUICK=1; shift ;; --neg) NEG=1; shift ;; --only) ONLY=$2; shift 2 ;; -j) J=$2; shift 2 ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) V=$(cd "$1" && pwd); shift ;;
  esac
done
[ -n "$V" ] || { echo "usage: run.sh VARIANT_DIR [--quick] [--neg] [--only ids] [-j N]"; exit 2; }
FLAGS="-Q $LIB BusyCoq"
[ -f "$V/coqflags" ] && FLAGS=$(sed "s#\$V#$V#g" "$V/coqflags" | head -1)
# own lib: core definitions must be identical to the shared lib
for d in $FLAGS; do
  if [ -d "$d" ] && [ "$d" != "$LIB" ]; then
    for f in TM.v BB72.v Individual.v Individual72.v; do
      [ -f "$d/$f" ] && ! cmp -s "$d/$f" "$LIB/$f" && { echo "run.sh: $d/$f differs from shared lib"; exit 1; }
    done
  fi
done
BUILD=$V/_build; LOGS=$V/logs; rm -rf "$BUILD"; mkdir -p "$BUILD" "$LOGS"
export V B LIB COQC FLAGS BUILD LOGS
ids=()
while IFS=$'\t' read -r id tm kind T P n0 d steps size src; do
  [ "$id" = id ] && continue
  [ "$QUICK" = 1 ] && [ "$size" = L ] && continue
  [ -n "$ONLY" ] && [[ ",$ONLY," != *",$id,"* ]] && continue
  ids+=("$id")
done < "$B/bench.tsv"
if [ "$NEG" = 1 ]; then for f in "$V"/neg_*.v "$V"/info_*.v; do [ -f "$f" ] && ids+=("$(basename "$f" .v)"); done; fi

one() {
  id=$1; src=$V/$id.v
  case "$id" in neg_*|info_*) row=$(cat "$B/neg.tsv" "$V/neg_extra.tsv" 2>/dev/null | awk -F"\t" -v i="$id" '$1==i{print $2"\t-\t-\t-\t-\t-"; exit}') ;;
    *) row=$(awk -F'\t' -v i="$id" '$1==i{print $2"\t"$3"\t"$4"\t"$5"\t"$6"\t"$8}' "$B/bench.tsv") ;; esac
  IFS=$'\t' read -r tm kind T P n0 steps <<< "$row"
  [ -f "$src" ] || { printf '%s\t%s\t%s\t%s\t%s\t%s\tMISSING\t-\t-\t-\t-\t-\n' "$id" "$kind" "$T" "$P" "$n0" "$steps"; return; }
  cp "$src" "$BUILD/$id.v"
  log=$LOGS/$id.log; tf=$LOGS/$id.time
  ( cd "$BUILD" && systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 \
      /usr/bin/time -f '%e %M' -o "$tf" "$COQC" -q -noglob $FLAGS -Q "$BUILD" Bench "$id.v" ) > "$log" 2>&1
  rc=$?
  wall=$(tail -1 "$tf" 2>/dev/null | cut -d' ' -f1); rss=$(tail -1 "$tf" 2>/dev/null | awk '{printf "%.0f", $2/1024}')
  qed=$(grep -o 'Finished transaction in [0-9.]* secs' "$log" | awk '{s+=$4} END{if(NR) printf "%.3f", s; else print "-"}')
  st=OK; ax=-
  if grep -qE '\b(Admitted|admit|Axiom|Axioms|Parameter|Parameters|Hypothesis|Hypotheses|Variable|Variables|Conjecture|Context|Declare[[:space:]]+ML|Unset[[:space:]]+Guard|Unset[[:space:]]+Positivity|Unset[[:space:]]+Universe|Extract|Fail)\b' \
       <(sed 's/Print Assumptions//g' "$src"); then st=FORBIDDEN; fi
  if [ $rc -ne 0 ]; then st=FAIL
  elif [ "$st" = OK ]; then
    # statement + assumptions check in a separate file
    cat > "$BUILD/chk_$id.v" <<CHK
Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
Require Bench.$id.
Definition chk : ~halts (TM_from_str "$tm") c0 := Bench.$id.nh_1.
Print Assumptions chk.
CHK
    ( cd "$BUILD" && systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 \
        "$COQC" -q -noglob $FLAGS -Q "$BUILD" Bench "chk_$id.v" ) > "$LOGS/chk_$id.log" 2>&1 || st=STMT_FAIL
    if [ "$st" = OK ]; then
      ax=$(awk '/^Axioms:/{a=1;next} a&&/^[^ ]/{split($0,x," :"); print x[1]}' "$LOGS/chk_$id.log" | sort -u | paste -sd, -)
      [ -z "$ax" ] && ax=none
      if grep -q 'Closed under the global context' "$LOGS/chk_$id.log"; then ax=none
      elif ! grep -q '^Axioms:' "$LOGS/chk_$id.log"; then st=NO_ASSUMPTIONS
      fi
      for a in ${ax//,/ }; do
        [[ "$a" =~ ^(PrimInt63\.[A-Za-z0-9_]+|Uint63\.eqb_refl|Uint63\.eqb_correct|none)$ ]] || st=BAD_AXIOM
      done
    fi
  fi
  case "$id" in
    neg_*) if [ "$st" = OK ]; then st=NEG_UNEXPECTED_OK; else st=NEG_FAILED_OK; fi ;;
    info_*) st=INFO_$st ;;
  esac
  ips=-; [ "$st" = OK ] && [ "$qed" != - ] && ips=$(awk -v s="$steps" -v q="$qed" 'BEGIN{printf "%.3g", s/q}')
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$kind" "$T" "$P" "$n0" "$steps" "$st" "$qed" "$wall" "$rss" "$ips" "$ax"
}
export -f one
{ printf 'id\tkind\tT\tP\tn0\tsteps\tstatus\tqed_s\twall_s\tmaxrss_MB\tit_per_s\taxioms\n'
  printf '%s\n' "${ids[@]}" | xargs -P "$J" -I{} bash -c 'one "$1"' _ {} | sort; } > "$V/results.tsv"
column -t -s$'\t' "$V/results.tsv"
bad=$(awk -F'\t' 'NR>1 && $7!="OK" && $7!="NEG_FAILED_OK" && $7!~/^INFO_/' "$V/results.tsv" | wc -l)
echo "run.sh: $(( $(wc -l < "$V/results.tsv") - 1 )) files, $bad not OK"
[ "$bad" -eq 0 ]
