#!/usr/bin/env bash
# build.sh: compile the BusyCoq dependencies, the 7-state framework with the bitpack and bouncer checkers and every
# proof file (coq/proofs/, the bouncer files rendered from certs/bouncers/, the CTL files rendered from certs/ctl/,
# the RRBA files rendered from certs/rrba/, the halt files rendered from certs/halt/ and the accelerated-checker files
# rendered from certs/accel/), and check that every
# Print Assumptions block lists only the allowed axioms.
#
# usage: scripts/build.sh [-j N] [--framework-only] [--no-source-check] [--reuse-lib] [--timeout S]
#                        [--stop-after EPOCH] [--hard-end EPOCH] [PROOF.v ...]
#   -j N               parallel coqc processes (default 4; each proof file needs ~0.6 GB of RAM)
#   --framework-only   build busycoq deps + coq/framework only
#   --no-source-check  skip scripts/check_sources.py (proofs == scripts/gen_bitpack.py rendering of certs/,
#                      bouncer manifest == scripts/gen_bouncers.py rendering of certs/bouncers/,
#                      CTL manifest == scripts/gen_ctl.py rendering of certs/ctl/,
#                      RRBA manifest == scripts/gen_rrba.py rendering of certs/rrba/,
#                      halt manifest == scripts/gen_halt.py rendering of certs/halt/,
#                      accel manifest == scripts/gen_accel.py rendering of certs/accel/,
#                      claim files of the dedicated proofs == scripts/gen_special.py rendering of certs/special/)
#   --reuse-lib        keep an existing _build/lib if its stamp (sha256 of every library source + coqc version)
#                      matches; otherwise rebuild it (used by CI with a cached _build/lib)
#   --timeout S        per proof file time limit in seconds (status TIMEOUT; default: none)
#   --stop-after EPOCH do not start a proof file after this unix time (status SKIP)
#   --hard-end EPOCH   cap each file's time limit so that it ends by this unix time (status TIMEOUT)
#   PROOF.v ...        compile only these proof files (default: every coq/proofs/**/*.v, every bouncer, CTL, RRBA,
#                      halt and accel file).
#                      Bouncer files are _build/bouncers/<shard>/<file>.v; they are (re)rendered from certs/bouncers/
#                      by scripts/gen_bouncers.py before compiling (the rendering must match the manifest); likewise
#                      CTL files _build/ctl/<shard>/<file>.v from certs/ctl/ by scripts/gen_ctl.py and RRBA files
#                      _build/rrba/<shard>/<file>.v from certs/rrba/ by scripts/gen_rrba.py and halt files
#                      _build/halt/<table>/<file>.v from certs/halt/ by scripts/gen_halt.py and accel files
#                      _build/accel/<shard>/<file>.v from certs/accel/ by scripts/gen_accel.py and the claim files
#                      _build/special/<h|n>/<module>.v of the dedicated proofs by scripts/gen_special.py
# environment:
#   BUSYCOQ=DIR        busycoq checkout (default: ./busycoq, the git submodule)
#   ALLOW_UNPINNED=1   accept a busycoq checkout that is not at the pinned commit (NOT for claims)
#   COQC=coqc          the Coq compiler (Coq/Rocq 8.20.x expected)
# output: _build/lib (deps + framework .vo), _build/proofs (.vo), _build/logs/<proof>.log, _build/summary.tsv
#         (columns: file, status, seconds, message, peak memory of coqc in MB)
# exit status 0 only if every file compiled and every check passed.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUSYCOQ=${BUSYCOQ:-$ROOT/busycoq}
COQC=${COQC:-coqc}
COQDEP=${COQDEP:-$(dirname "$(command -v "$COQC")")/coqdep}
PIN=d7ff927b8c5d89e46ddaf947b25c2d404c56eccb   # ccz181078/busycoq, branch BB6
J=4; FRAMEWORK_ONLY=0; SRC_CHECK=1; REUSE=0; TLIM=0; STOP_AFTER=0; HARD_END=0; PROOFS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -j) J=$2; shift 2 ;;
    -j*) J=${1#-j}; shift ;;
    --framework-only) FRAMEWORK_ONLY=1; shift ;;
    --no-source-check) SRC_CHECK=0; shift ;;
    --reuse-lib) REUSE=1; shift ;;
    --timeout) TLIM=$2; shift 2 ;;
    --stop-after) STOP_AFTER=$2; shift 2 ;;
    --hard-end) HARD_END=$2; shift 2 ;;
    -h|--help) sed -n '2,36p' "$0"; exit 0 ;;
    *) if [ -d "$(dirname "$1")" ]; then PROOFS+=("$(cd "$(dirname "$1")" && pwd)/$(basename "$1")")
       else PROOFS+=("$(realpath -m -s "$1")"); fi; shift ;;   # a bouncer file that is not rendered yet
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
NEW=$ROOT/_build/lib.new
rm -rf "$NEW"; mkdir -p "$NEW" "$ROOT/_build/proofs" "$ROOT/_build/logs"
todo=(TC Individual Flip HashTable Bouncers DHTM RRBA); declare -A seen=()
while [ ${#todo[@]} -gt 0 ]; do
  f=${todo[0]}; todo=("${todo[@]:1}")
  [ -n "${seen[$f]:-}" ] && continue; seen[$f]=1
  [ -f "$BUSYCOQ/verify/$f.v" ] || die "missing busycoq dependency $f.v"
  cp "$BUSYCOQ/verify/$f.v" "$NEW/"
  for d in $("$COQDEP" -Q "$BUSYCOQ/verify" BusyCoq "$BUSYCOQ/verify/$f.v" 2>/dev/null | head -1 | cut -d: -f2-); do
    case "$d" in *.vo) b=$(basename "$d" .vo); [ -z "${seen[$b]:-}" ] && todo+=("$b") ;; esac
  done
done
# CTL.v is busycoq's verify/CTL.v of commit 4075252 (a descendant of the pin that removes the axiom inj_pair2 from
# CTL.v and changes nothing else); it is vendored as a framework file, so it must not be in the busycoq closure above
FRAMEWORK=(BB72 Individual72 TC72 Chunk BP BPTC BPHalt BouncersVM BouncersVM72 BouncersVMT72 BouncersT72I ChunkRun BouncersPF CTL CTL72 CTLIter72 RRBA72 RRBAFast72 BlockSim72 BlockBouncer72 SubstHalt72)
# Chunk.v is generated; the committed file must be exactly the generator's output
python3 "$ROOT/tools/gen_chunk.py" 10 "$NEW/Chunk.gen" || die "tools/gen_chunk.py failed"
cmp -s "$NEW/Chunk.gen" "$ROOT/coq/framework/Chunk.v" || die "coq/framework/Chunk.v differs from tools/gen_chunk.py 10"
rm -f "$NEW/Chunk.gen"
for f in "${FRAMEWORK[@]}"; do
  [ -e "$NEW/$f.v" ] && die "framework file $f.v clashes with a busycoq file"
  cp "$ROOT/coq/framework/$f.v" "$NEW/"
done
# the dedicated proofs (coq/special/) are compiled with the library; their claims are made by the files that
# scripts/gen_special.py renders
for p in "$ROOT"/coq/special/*.v; do
  [ -e "$p" ] || continue
  [ -e "$NEW/$(basename "$p")" ] && die "coq/special/$(basename "$p") clashes with a library file"
  cp "$p" "$NEW/"
done
STAMP=$( (cd "$NEW" && sha256sum ./*.v; "$COQC" --print-version) | sha256sum | cut -d' ' -f1)
if [ "$REUSE" = 1 ] && [ -f "$LIB/.stamp" ] && [ "$(cat "$LIB/.stamp")" = "$STAMP" ] \
   && [ "$(cd "$LIB" && ls ./*.vo 2>/dev/null | wc -l)" = "$(cd "$NEW" && ls ./*.v | wc -l)" ]; then
  rm -rf "$NEW"
  echo "build.sh: reusing _build/lib (stamp $STAMP)"
else
rm -rf "$LIB"; mv "$NEW" "$LIB"
echo "build.sh: compiling $(ls "$LIB"/*.v | wc -l) library files (busycoq ${#seen[@]} + framework ${#FRAMEWORK[@]}), -j $J"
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
echo "$STAMP" > "$LIB/.stamp"
echo "build.sh: library OK"
fi
[ "$FRAMEWORK_ONLY" = 1 ] && exit 0

# 2. source / index / coverage check
if [ "$SRC_CHECK" = 1 ]; then
  python3 "$ROOT/scripts/check_sources.py" "$ROOT" || die "source check failed"
fi

# 3. proofs (the bouncer, CTL, RRBA, halt and accel files are rendered from certs/bouncers/, certs/ctl/, certs/rrba/,
#    certs/halt/ and certs/accel/ first; the gen_*.py scripts check them against their manifests)
BDIR=$ROOT/_build/bouncers
CDIR=$ROOT/_build/ctl
RDIR=$ROOT/_build/rrba
HDIR=$ROOT/_build/halt
ADIR=$ROOT/_build/accel
SDIR=$ROOT/_build/special
if [ ${#PROOFS[@]} -eq 0 ]; then
  mapfile -t PROOFS < <(find "$ROOT/coq/proofs" -name '*.v' | sort)
  if [ -f "$ROOT/certs/bouncers/files.tsv" ]; then
    python3 "$ROOT/scripts/gen_bouncers.py" render --out "$BDIR" || die "rendering the bouncer files failed"
    mapfile -t -O ${#PROOFS[@]} PROOFS < <(awk -F'\t' -v d="$BDIR" '$1 !~ /^#/ && $1 != "file" {print d "/" $1 ".v"}' \
                                             "$ROOT/certs/bouncers/files.tsv")
  fi
  if [ -f "$ROOT/certs/ctl/files.tsv" ]; then
    python3 "$ROOT/scripts/gen_ctl.py" render --out "$CDIR" || die "rendering the CTL files failed"
    mapfile -t -O ${#PROOFS[@]} PROOFS < <(awk -F'\t' -v d="$CDIR" '$1 !~ /^#/ && $1 != "file" {print d "/" $1 ".v"}' \
                                             "$ROOT/certs/ctl/files.tsv")
  fi
  if [ -f "$ROOT/certs/rrba/files.tsv" ]; then
    python3 "$ROOT/scripts/gen_rrba.py" render --out "$RDIR" || die "rendering the RRBA files failed"
    mapfile -t -O ${#PROOFS[@]} PROOFS < <(awk -F'\t' -v d="$RDIR" '$1 !~ /^#/ && $1 != "file" {print d "/" $1 ".v"}' \
                                             "$ROOT/certs/rrba/files.tsv")
  fi
  if [ -f "$ROOT/certs/halt/files.tsv" ]; then
    python3 "$ROOT/scripts/gen_halt.py" render --out "$HDIR" || die "rendering the halt files failed"
    mapfile -t -O ${#PROOFS[@]} PROOFS < <(awk -F'\t' -v d="$HDIR" '$1 !~ /^#/ && $1 != "file" {print d "/" $1 ".v"}' \
                                             "$ROOT/certs/halt/files.tsv")
  fi
  if [ -f "$ROOT/certs/accel/files.tsv" ]; then
    python3 "$ROOT/scripts/gen_accel.py" render --out "$ADIR" || die "rendering the accel files failed"
    mapfile -t -O ${#PROOFS[@]} PROOFS < <(awk -F'\t' -v d="$ADIR" '$1 !~ /^#/ && $1 != "file" {print d "/" $1 ".v"}' \
                                             "$ROOT/certs/accel/files.tsv")
  fi
  if [ -f "$ROOT/certs/special/files.tsv" ]; then
    python3 "$ROOT/scripts/gen_special.py" render --out "$SDIR" || die "rendering the claim files of coq/special/ failed"
    mapfile -t -O ${#PROOFS[@]} PROOFS < <(awk -F'\t' -v d="$SDIR" '$1 != "file" {print d "/" $1 ".v"}' \
                                             "$ROOT/certs/special/files.tsv")
  fi
else
  BREQ=(); CREQ=(); RREQ=(); HREQ=(); AREQ=(); SREQ=()
  for p in "${PROOFS[@]}"; do case "$p" in "$BDIR/"*) BREQ+=("${p#"$BDIR/"}") ;; "$CDIR/"*) CREQ+=("${p#"$CDIR/"}") ;;
                                            "$RDIR/"*) RREQ+=("${p#"$RDIR/"}") ;; "$HDIR/"*) HREQ+=("${p#"$HDIR/"}") ;;
                                            "$ADIR/"*) AREQ+=("${p#"$ADIR/"}") ;; "$SDIR/"*) SREQ+=("${p#"$SDIR/"}") ;;
                                          esac; done
  if [ ${#SREQ[@]} -gt 0 ]; then
    python3 "$ROOT/scripts/gen_special.py" render --out "$SDIR" "${SREQ[@]}" || die "rendering the claim files of coq/special/ failed"
  fi
  if [ ${#AREQ[@]} -gt 0 ]; then
    printf '%s\n' "${AREQ[@]}" | xargs -d '\n' python3 "$ROOT/scripts/gen_accel.py" render --out "$ADIR" \
      || die "rendering the accel files failed"
  fi
  if [ ${#HREQ[@]} -gt 0 ]; then
    printf '%s\n' "${HREQ[@]}" | xargs -d '\n' python3 "$ROOT/scripts/gen_halt.py" render --out "$HDIR" \
      || die "rendering the halt files failed"
  fi
  if [ ${#RREQ[@]} -gt 0 ]; then
    printf '%s\n' "${RREQ[@]}" | xargs -d '\n' python3 "$ROOT/scripts/gen_rrba.py" render --out "$RDIR" \
      || die "rendering the RRBA files failed"
  fi
  if [ ${#CREQ[@]} -gt 0 ]; then
    printf '%s\n' "${CREQ[@]}" | xargs -d '\n' python3 "$ROOT/scripts/gen_ctl.py" render --out "$CDIR" \
      || die "rendering the CTL files failed"
  fi
  if [ ${#BREQ[@]} -gt 0 ]; then
    printf '%s\n' "${BREQ[@]}" | xargs -d '\n' python3 "$ROOT/scripts/gen_bouncers.py" render --out "$BDIR" \
      || die "rendering the bouncer files failed"
  fi
fi
[ ${#PROOFS[@]} -eq 0 ] && { echo "build.sh: no proof files"; exit 0; }
# the bouncer files have Definitions of up to ~300 kB on one line; coqc built with OCaml 4.x can overflow the default
# 8 MB stack while elaborating them, so raise the stack limit (as far as allowed)
ulimit -s unlimited 2>/dev/null || ulimit -s "$(ulimit -H -s)" 2>/dev/null || true
# CTL files: the FAR closure of a heavy lemma keeps millions of hash-table entries alive during vm_compute; with the
# OCaml GC's default space overhead the heap grows to about twice that, so CTL files are compiled with a lower one
# (OCAMLRUNPARAM o=60: no measurable slowdown, peak RSS of the heaviest files 25-45% lower; see
# coq/framework/README.md, CTLIter72.v). CTL_OCAMLRUNPARAM overrides it (empty: the default GC settings).
CTL_OCAMLRUNPARAM=${CTL_OCAMLRUNPARAM-o=60}
export ROOT LIB COQC TLIM STOP_AFTER HARD_END CTL_OCAMLRUNPARAM
one() {
  src=$1
  case "$src" in
    "$ROOT/coq/proofs/"*) rel=${src#"$ROOT/coq/proofs/"} ;;
    "$ROOT/_build/bouncers/"*) rel=bouncers/${src#"$ROOT/_build/bouncers/"} ;;
    "$ROOT/_build/ctl/"*) rel=ctl/${src#"$ROOT/_build/ctl/"} ;;
    "$ROOT/_build/rrba/"*) rel=rrba/${src#"$ROOT/_build/rrba/"} ;;
    "$ROOT/_build/halt/"*) rel=halt/${src#"$ROOT/_build/halt/"} ;;
    "$ROOT/_build/accel/"*) rel=accel/${src#"$ROOT/_build/accel/"} ;;
    "$ROOT/_build/special/"*) rel=special/${src#"$ROOT/_build/special/"} ;;
    *) rel=_other/$(basename "$src") ;;
  esac
  rel=${rel%.v}
  out=$ROOT/_build/proofs/$rel.vo; log=$ROOT/_build/logs/$rel.log
  mkdir -p "$(dirname "$out")" "$(dirname "$log")"
  t0=$(date +%s); rc=0
  if [ "$STOP_AFTER" -gt 0 ] && [ "$t0" -ge "$STOP_AFTER" ]; then
    printf '%s\t%s\t%s\t%s\n' "$rel" SKIP 0 "not started: --stop-after reached"; return 0
  fi
  lim=$TLIM
  if [ "$HARD_END" -gt 0 ]; then
    left=$((HARD_END - t0)); [ "$left" -lt 1 ] && left=1
    if [ "$lim" -eq 0 ] || [ "$left" -lt "$lim" ]; then lim=$left; fi
  fi
  envp=(); mem=$log.mem; rm -f "$mem"
  case "$rel" in ctl/*) [ -n "$CTL_OCAMLRUNPARAM" ] && envp=(env "OCAMLRUNPARAM=$CTL_OCAMLRUNPARAM") ;; esac
  if [ "$lim" -gt 0 ]; then
    python3 "$ROOT/scripts/ci/peakrss.py" "$mem" timeout -k 30 "$lim" "${envp[@]}" "$COQC" -q -noglob -Q "$LIB" BusyCoq -o "$out" "$src" > "$log" 2>&1 || rc=$?
  else
    python3 "$ROOT/scripts/ci/peakrss.py" "$mem" "${envp[@]}" "$COQC" -q -noglob -Q "$LIB" BusyCoq -o "$out" "$src" > "$log" 2>&1 || rc=$?
  fi
  echo "EXIT $rc" >> "$log"
  st=FAIL; msg="coqc exit $rc"
  if [ "$lim" -gt 0 ] && { [ $rc -eq 124 ] || [ $rc -eq 137 ]; }; then st=TIMEOUT; msg="time limit ${lim}s"; fi
  if [ $rc -eq 0 ]; then
    if msg=$(python3 "$ROOT/scripts/check_log.py" "$src" "$log" 2>&1); then st=OK; fi
  fi
  msg=${msg//$'\n'/; }; msg=${msg//$'\t'/ }
  mb=$(cat "$mem" 2>/dev/null || true); rm -f "$mem"
  printf '%s\t%s\t%s\t%s\t%s\n' "$rel" "$st" "$(( $(date +%s) - t0 ))" "$msg" "$mb"
}
export -f one
printf '%s\n' "${PROOFS[@]}" | xargs -d '\n' -P "$J" -I{} bash -c 'one "$1"' _ {} | tee "$ROOT/_build/summary.tsv"
nf=$(awk -F'\t' '$2!="OK"' "$ROOT/_build/summary.tsv" | wc -l)   # FAIL, TIMEOUT and SKIP all count
nl=$(awk -F'\t' '$2=="OK"{split($4,a," "); n+=a[2]} END{print n+0}' "$ROOT/_build/summary.tsv")
echo "build.sh: ${#PROOFS[@]} proof files, $nf failed, $nl lemmas checked"
[ "$nf" -eq 0 ]
