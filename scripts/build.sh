#!/usr/bin/env bash
# build.sh: compile the BusyCoq dependencies, the 7-state framework and every proof file, and check that
# every Print Assumptions block lists only the allowed axioms.
#
# usage: scripts/build.sh [-j N] [--framework-only] [--no-source-check] [PROOF.v ...]
#   -j N               parallel coqc processes (default 4; each proof file needs ~1-1.5 GB of RAM)
#   --framework-only   build busycoq deps + coq/framework only
#   --no-source-check  skip scripts/check_sources.py (render/index/coverage check)
#   PROOF.v ...        compile only these proof files (default: every coq/proofs/**/*.v)
# environment:
#   BUSYCOQ=DIR        busycoq checkout (default: ./busycoq, the git submodule)
#   ALLOW_UNPINNED=1   accept a busycoq checkout that is not at the pinned commit (NOT for claims)
#   COQC=coqc          the Coq compiler (Coq/Rocq 8.20.x expected)
# output: _build/lib (deps + framework .vo), _build/proofs (.vo), _build/logs/<proof>.log, _build/summary.tsv
# exit status 0 only if every file compiled and every check passed.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUSYCOQ=${BUSYCOQ:-$ROOT/busycoq}
COQC=${COQC:-coqc}
COQDEP=${COQDEP:-$(dirname "$(command -v "$COQC")")/coqdep}
PIN=d7ff927b8c5d89e46ddaf947b25c2d404c56eccb   # ccz181078/busycoq, branch BB6
J=4; FRAMEWORK_ONLY=0; SRC_CHECK=1; PROOFS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -j) J=$2; shift 2 ;;
    -j*) J=${1#-j}; shift ;;
    --framework-only) FRAMEWORK_ONLY=1; shift ;;
    --no-source-check) SRC_CHECK=0; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) PROOFS+=("$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"); shift ;;
  esac
done

die() { echo "build.sh: $*" >&2; exit 1; }
command -v "$COQC" >/dev/null || die "coqc not found (set COQC)"
[ -x "$COQDEP" ] || COQDEP=coqdep
VER=$("$COQC" --print-version | cut -d' ' -f1)
case "$VER" in 8.20.*) ;; *) echo "build.sh: WARNING: Coq $VER (proofs were checked with 8.20.1)" >&2 ;; esac
[ -f "$BUSYCOQ/verify/TC.v" ] || die "busycoq not found at $BUSYCOQ (run: git submodule update --init)"
if HEAD=$(git -C "$BUSYCOQ" rev-parse HEAD 2>/dev/null); then
  if [ "$HEAD" != "$PIN" ]; then
    [ "${ALLOW_UNPINNED:-0}" = 1 ] || die "busycoq is at $HEAD, expected $PIN (set ALLOW_UNPINNED=1 to override)"
    echo "build.sh: WARNING: busycoq at $HEAD, not the pinned $PIN" >&2
  fi
else
  echo "build.sh: WARNING: $BUSYCOQ is not a git checkout; cannot verify the pinned commit" >&2
fi

# 1. busycoq dependency closure of the framework, copied next to the framework (logical prefix BusyCoq)
LIB=$ROOT/_build/lib
rm -rf "$LIB"; mkdir -p "$LIB" "$ROOT/_build/proofs" "$ROOT/_build/logs"
todo=(TC Individual Flip HashTable); declare -A seen=()
while [ ${#todo[@]} -gt 0 ]; do
  f=${todo[0]}; todo=("${todo[@]:1}")
  [ -n "${seen[$f]:-}" ] && continue; seen[$f]=1
  [ -f "$BUSYCOQ/verify/$f.v" ] || die "missing busycoq dependency $f.v"
  cp "$BUSYCOQ/verify/$f.v" "$LIB/"
  for d in $("$COQDEP" -Q "$BUSYCOQ/verify" BusyCoq "$BUSYCOQ/verify/$f.v" 2>/dev/null | head -1 | cut -d: -f2-); do
    case "$d" in *.vo) b=$(basename "$d" .vo); [ -z "${seen[$b]:-}" ] && todo+=("$b") ;; esac
  done
done
for f in BB72 Individual72 TC72; do
  [ -e "$LIB/$f.v" ] && die "framework file $f.v clashes with a busycoq file"
  cp "$ROOT/coq/framework/$f.v" "$LIB/"
done
echo "build.sh: compiling $(ls "$LIB"/*.v | wc -l) library files (busycoq ${#seen[@]} + framework 3), -j $J"
( cd "$LIB"
  "$COQDEP" -Q . BusyCoq ./*.v > .deps 2>/dev/null
  cat > Makefile <<EOF
VS := \$(wildcard *.v)
all: \$(VS:.v=.vo)
%.vo: %.v
	$COQC -q -noglob -Q . BusyCoq \$< > \$@.log 2>&1 || { cat \$@.log; exit 1; }
include .deps
EOF
  make -s -j"$J" all ) || die "library build failed"
echo "build.sh: library OK"
[ "$FRAMEWORK_ONLY" = 1 ] && exit 0

# 2. source / index / coverage check
if [ "$SRC_CHECK" = 1 ]; then
  python3 "$ROOT/scripts/check_sources.py" "$ROOT" || die "source check failed"
fi

# 3. proofs
if [ ${#PROOFS[@]} -eq 0 ]; then
  mapfile -t PROOFS < <(find "$ROOT/coq/proofs" -name '*.v' | sort)
fi
[ ${#PROOFS[@]} -eq 0 ] && { echo "build.sh: no proof files"; exit 0; }
export ROOT LIB COQC
one() {
  src=$1; rel=${src#"$ROOT/coq/proofs/"}; rel=${rel%.v}
  out=$ROOT/_build/proofs/$rel.vo; log=$ROOT/_build/logs/$rel.log
  mkdir -p "$(dirname "$out")" "$(dirname "$log")"
  t0=$(date +%s); rc=0
  "$COQC" -q -noglob -Q "$LIB" BusyCoq -o "$out" "$src" > "$log" 2>&1 || rc=$?
  echo "EXIT $rc" >> "$log"
  st=FAIL; msg="coqc exit $rc"
  if [ $rc -eq 0 ]; then
    if msg=$(python3 "$ROOT/scripts/check_log.py" "$src" "$log" 2>&1); then st=OK; fi
  fi
  msg=${msg//$'\n'/; }; msg=${msg//$'\t'/ }
  printf '%s\t%s\t%s\t%s\n' "$rel" "$st" "$(( $(date +%s) - t0 ))" "$msg"
}
export -f one
printf '%s\n' "${PROOFS[@]}" | xargs -d '\n' -P "$J" -I{} bash -c 'one "$1"' _ {} | tee "$ROOT/_build/summary.tsv"
nf=$(awk -F'\t' '$2!="OK"' "$ROOT/_build/summary.tsv" | wc -l)
nl=$(awk -F'\t' '$2=="OK"{split($4,a," "); n+=a[2]} END{print n+0}' "$ROOT/_build/summary.tsv")
echo "build.sh: ${#PROOFS[@]} proof files, $nf failed, $nl lemmas checked"
[ "$nf" -eq 0 ]
