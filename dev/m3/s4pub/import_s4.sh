#!/usr/bin/env bash
# import_s4.sh [--pilot DECIDED.txt] [--results DIR] [--run DIR] REPO
#
# Build the stage-2 (S4) bouncer certificates of the M3 run into the public repo working copy REPO and run the
# local (Coq-free) checks. Does not commit, does not push, does not compile Coq.
#
#   REPO               public repo working copy (a worktree of branch bouncers-s4-prep / its successor)
#   --run DIR          M3 run dir (default $WORK/tools_bb7/m3/run)
#   --results DIR      result tree to import (default RUN/results)
#   --pilot FILE       test mode: import whatever s4 dirs exist under --results, compare with FILE (sorted list)
#                      instead of RUN/results/decided_s4.txt, skip the completeness checks
#
# Steps: preconditions (final_s4.txt OK, every shard s4.ok, S3/S4 disjoint) -> make_bouncer_certs.py --mode s4
#        -> gen_bouncers.py manifest -> stage hashes == sha256(decided_s3.txt / decided_s4.txt) -> check_sources.py
#        -> check_private.sh + private-name grep -> CI plan simulation (stage-2 files pending, factor 2.0 and 1.81)
# Every heavy step runs at nice 19 with at most 4 processes.
set -euo pipefail
RUN=$WORK/tools_bb7/m3/run; RES=; PILOT=
while [ $# -gt 1 ]; do
  case "$1" in
    --run) RUN=$2; shift 2 ;;
    --results) RES=$2; shift 2 ;;
    --pilot) PILOT=$(realpath "$2"); shift 2 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[ $# -eq 1 ] || { sed -n '2,16p' "$0"; exit 2; }
REPO=$(realpath "$1"); RUN=$(realpath "$RUN"); RES=$(realpath "${RES:-$RUN/results}")
die() { echo "import_s4: $*" >&2; exit 1; }
say() { echo "== $(date '+%F %T') $*"; }
N19="nice -n 19"
cd "$REPO"
[ -f scripts/gen_bouncers.py ] && grep -q "_s2" scripts/gen_bouncers.py || die "$REPO has no stage-2 support (wrong branch?)"
[ -f "$RUN/results/decided_s3.txt" ] || die "missing $RUN/results/decided_s3.txt"

# ---- 1. preconditions ----
if [ -z "$PILOT" ]; then
  DEC=$RUN/results/decided_s4.txt
  [ -f "$DEC" ] && [ -f "$RUN/results/final_s4.txt" ] || die "run 'python3 m3.py final --mode s4 --require-all' first"
  cat "$RUN/results/final_s4.txt"
  grep -q 'FAILED lemmas 0, errors 0' "$RUN/results/final_s4.txt" || die "final_s4.txt reports FAILED lemmas or errors"
  [ "$DEC" -nt "$RUN/state/s4.ALL_DONE" ] 2>/dev/null || echo "import_s4: WARNING: decided_s4.txt is not newer than state/s4.ALL_DONE"
  miss=0
  for d in "$RES"/s[0-9][0-9][0-9][0-9]; do
    sh=$(basename "$d")
    [ -s "$d/s3/s4in.txt" ] || continue
    [ -e "$d/s4.ok" ] || { echo "MISSING $sh.s4"; miss=$((miss+1)); }
  done
  [ $miss -eq 0 ] || die "$miss shards without s4.ok"
  nok=$(ls -d "$RES"/s[0-9][0-9][0-9][0-9]/s4 | wc -l); say "$nok s4 result dirs, all complete"
else
  DEC=$PILOT; say "PILOT mode: decided list $DEC"
fi
LC_ALL=C sort -c "$DEC" 2>/dev/null || die "$DEC is not sorted (C locale)"
ov=$(LC_ALL=C comm -12 "$DEC" "$RUN/results/decided_s3.txt" | wc -l)
[ "$ov" -eq 0 ] || die "$ov machines are in both decided_s3.txt and $DEC"
N4=$(wc -l < "$DEC"); say "S4 decided: $N4 machines, 0 overlap with S3"

# ---- 2. certificates + manifest ----
say "make_bouncer_certs --mode s4"
$N19 python3 scripts/make_bouncer_certs.py "$RES" --mode s4 --decided "$DEC"
say "manifest"
$N19 python3 scripts/gen_bouncers.py manifest -j 4
h1=$(sha256sum < "$RUN/results/decided_s3.txt" | cut -d' ' -f1); h2=$(sha256sum < "$DEC" | cut -d' ' -f1)
grep -qx "# stage 1 machines 351200 sha256 $h1" certs/bouncers/files.tsv || die "stage-1 line != decided_s3.txt"
grep -qx "# stage 2 machines $N4 sha256 $h2" certs/bouncers/files.tsv || die "stage-2 line != $DEC"
head -3 certs/bouncers/files.tsv
say "stage hashes match decided_s3.txt / $(basename "$DEC")"

# ---- 3. repository checks (no Coq) ----
say "check_sources.py"
$N19 python3 scripts/check_sources.py . | tail -2
say "check_private.sh"
scripts/ci/check_private.sh .
# the maintainers' own names (not in the generic check); -I: the .gz files can match by chance (see PUBREPO_RESULT.md)
if git grep -nIE 'USERNAME|host_a|host_b\b|vast|akash|/home[/]|/mnt[/]|\bhost_c\b' -- . ':!busycoq' | head -5 | grep .; then
  die "private names in tracked text files"
fi
if git ls-files --others --exclude-standard | grep -v '^certs/bouncers/s[0-9]\{4\}_s2\.certs\.gz$' | grep .; then
  echo "import_s4: WARNING: untracked files other than the stage-2 certificates (see above)"
fi

# ---- 4. CI plan simulation: stage 1 already in the ledger, stage 2 pending ----
T=$(mktemp -d "${TMPDIR:-/tmp}/s4plan.XXXXXX"); trap 'rm -rf "$T"' EXIT
V="The Coq Proof Assistant, version 8.20.1"
python3 scripts/ci/ledger.py keys --coq-version "$V" > "$T/keys.tsv"
awk -F'\t' 'BEGIN{print "key\tfile\tlemmas\tseconds\tdate\trun"} $1 !~ /_s2\// {print $2"\t"$1"\t"$3"\t0\t2026-01-01\tsim"}' \
  "$T/keys.tsv" > "$T/ledger.tsv"
for f in 2.0 1.81; do
  python3 scripts/ci/ledger.py plan --ledger "$T/ledger.tsv" --coq-version "$V" --out "$T/plan.json" \
    --max-jobs 200 --factor $f --cores 4 --job-hours 5 --min-job-hours 2 > /dev/null 2> "$T/plan.err"
  python3 - "$T/plan.json" "$f" "$(cat "$T/plan.err")" <<'PY'
import json, sys
p = json.load(open(sys.argv[1])); jobs = p['jobs']
est = sorted(j['est_s'] for j in jobs)
wall = 0.0
slots = [0.0] * 10                       # max-parallel 10, jobs in matrix order
for j in jobs:
    i = slots.index(min(slots)); slots[i] += j['est_s']
print('factor %s: %s' % (sys.argv[2], sys.argv[3].strip()))
print('  jobs %d, job est %.1f..%.1f h, max file %.0f s, deferred %d, wall at max-parallel 10: %.1f h'
      % (len(jobs), est[0] / 3600 if est else 0, est[-1] / 3600 if est else 0,
         max((j['max_file_s'] for j in jobs), default=0), len(p['files_deferred']), max(slots) / 3600))
PY
done

# ---- 5. summary ----
say "summary"
python3 - <<'PY'
import os, sys
sys.path.insert(0, 'scripts')
import gen_bouncers as g
man, n, h = g.read_manifest('.')
st = g.read_stages('.')
s2 = {f: v for f, v in man.items() if f.split('/')[0].endswith('_s2')}
print('stage-2 shards %d, files %d, lemmas %d, est %.0f reference core-h; all bouncers %d (files %d)'
      % (len(set(f.split('/')[0] for f in s2)), len(s2), sum(v[0] for v in s2.values()),
         sum(v[1] for v in s2.values()) / 3.6e6, n, len(man)))
gz = sum(os.path.getsize(os.path.join('certs/bouncers', f)) for f in os.listdir('certs/bouncers') if f.endswith('_s2.certs.gz'))
print('stage-2 certificate files: %.1f MB (gzip)' % (gz / 1e6))
PY
git status --short | awk '{print $1}' | sort | uniq -c
say "done. Next: Coq sample check, fill_s4_docs.py, commit (see S4_PUBLISH.md)"
