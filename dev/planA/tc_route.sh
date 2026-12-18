#!/bin/bash
# tc_route.sh: plan A TC/CYCLER rows -> certs/gNNN.tsv + coq/proofs/gNNN/ in a scratch copy of the public repository,
# then compile the new proof files with scripts/build.sh.
#
# usage: tc_route.sh REPO ROWSDIR [P]
#   REPO     scratch copy of busy-beaver-7 (origin/main + post_planA/patches/0001-*.patch applied); never a worktree
#            that is pushed from without review
#   ROWSDIR  output of make_g_rows.py (rows/gNNN.tsv, tcplan_in.txt)
#   P        parallel processes for tcplan and coqc (default 2; at most 2 on a desktop host, nice 19)
# steps (each is skipped if its output exists, so the script can be re-run after an interruption):
#   1. tcplan on tcplan_in.txt in P parts            -> ROWSDIR/tcplan/part_*.tsv  (columns: see tools/tcplan.c)
#   2. scripts/make_certs.py --add --rows ROWSDIR/rows --tcplan ...   (writes certs/gNNN.tsv only)
#   3. scripts/gen_bitpack.py gNNN ...                (renders coq/proofs/gNNN/, fills file/lemma)
#   4. scripts/build.sh -j P coq/proofs/g*/*.v        (source check, coqc, check_log.py) -> REPO/_build/summary.tsv
# environment: BUSYCOQ (pinned busycoq checkout, default $WORK/busycoq_pin), COQBIN (default ~/.opam/bb/bin),
#              SKIP_BUILD=1 to stop after step 3, BUILD_ARGS (extra args for build.sh, e.g. --timeout 3600)
set -euo pipefail
REPO=$(cd "$1" && pwd); RD=$(cd "$2" && pwd); P=${3:-2}
HERE=$(cd "$(dirname "$0")" && pwd)
export BUSYCOQ=${BUSYCOQ:-$WORK/busycoq_pin}
COQBIN=${COQBIN:-$HOME/.opam/bb/bin}
export PATH=$COQBIN:$PATH
NICE=(nice -n 19 ionice -c3)
log() { echo "[$(date '+%F %T')] $*"; }

# 1. tcplan
mkdir -p "$RD/tcplan"
if [ ! -e "$RD/tcplan/done" ]; then
  [ -x "$HERE/bin/tcplan" ] || gcc -O2 -o "$HERE/bin/tcplan" "$REPO/tools/tcplan.c"
  n=$(wc -l < "$RD/tcplan_in.txt")
  log "tcplan: $n TC rows, $P parts"
  if [ "$n" -gt 0 ]; then
    split -n "l/$P" -d -a 3 "$RD/tcplan_in.txt" "$RD/tcplan/in_"
    for f in "$RD"/tcplan/in_*; do
      k=${f##*in_}
      [ -s "$RD/tcplan/part_$k.tsv" ] && [ "$(wc -l < "$RD/tcplan/part_$k.tsv")" = "$(wc -l < "$f")" ] && continue
      ( /usr/bin/time -f "%e s %M KB" -o "$RD/tcplan/part_$k.time" "${NICE[@]}" "$HERE/bin/tcplan" < "$f" \
          > "$RD/tcplan/part_$k.tsv" ) &
    done
    wait
  fi
  touch "$RD/tcplan/done"
fi
awk -F'\t' '{print $10}' "$RD"/tcplan/part_*.tsv 2>/dev/null | sort | uniq -c | sed 's/^/  tcplan status /'

# 2. certificates (only the new g shards)
shards=$(cd "$RD/rows" && ls g*.tsv | sed 's/\.tsv$//' | tr '\n' ' ')
if [ ! -e "$RD/certs.done" ]; then
  args=(); for f in "$RD"/tcplan/part_*.tsv; do [ -e "$f" ] && args+=(--tcplan "$f"); done
  [ ${#args[@]} -gt 0 ] || { : > "$RD/tcplan/empty.tsv"; args=(--tcplan "$RD/tcplan/empty.tsv"); }
  python3 "$REPO/scripts/make_certs.py" --add --rows "$RD/rows" "${args[@]}" --root "$REPO"
  touch "$RD/certs.done"
fi

# 3. proof files
# shellcheck disable=SC2086
python3 "$REPO/scripts/gen_bitpack.py" --root "$REPO" $shards
python3 "$REPO/scripts/gen_bitpack.py" --root "$REPO" --check | tail -1
[ "${SKIP_BUILD:-0}" = 1 ] && exit 0

# 4. compile (build.sh runs check_sources.py over the whole repository first)
mapfile -t files < <(for s in $shards; do ls "$REPO/coq/proofs/$s"/*.v; done)
log "build: ${#files[@]} proof files"
# shellcheck disable=SC2086
"${NICE[@]}" "$REPO/scripts/build.sh" -j "$P" --reuse-lib ${BUILD_ARGS:-} "${files[@]}"
