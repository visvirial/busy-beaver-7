#!/usr/bin/env bash
# export_results.sh: export the certificates of the machines proven on the compute hosts into this repository
# (certs/<shard>.tsv, the STATUS section of README.md), regenerate coq/proofs/ from certs/ for the bitpack checker
# (scripts/gen_bitpack.py) and check the result.
# Maintainer tool: it needs ssh access to the compute hosts and is not needed to check the proofs.
# The compute hosts proved every machine with busycoq's TC.v (decide_TC_spec); a certificate row is exported only
# after that proof was accepted there. Their proof files are not copied: the repository's proofs are a pure function
# of certs/ and are checked again by scripts/build.sh / the verify workflow.
#
# usage: scripts/export_results.sh --cache DIR --src SSH_HOST:BASE --host SSH_HOST:BASE [--host ...]
#                                  [--forbid REGEX ...] [--final] [--no-fetch]
#   --cache DIR        local cache of the host files (outside the repository); only new files are fetched
#   --src H:BASE       host holding BASE/src/<label>.tsv: the gpulin rows (TC/CYCLER) of every label handed out
#   --host H:BASE      a Coq host: BASE/done/<file>.v.gz + <file>.idx, BASE/results/<file>.tsv
#                      (results columns: TM kind T P n0 status qed_s file host)
#   --forbid REGEX     extended regex that must not occur anywhere in the exported tree (e.g. private host names);
#                      the host column values of the result files are always forbidden as well
#   --final            the verification run has finished (STATUS no longer says "in progress")
#   --no-fetch         use the cache as it is
# Only ssh/scp-style reads are made on the hosts (ssh + tar to stdout); nothing there is modified.
# A host file counts only if its .idx exists on the host (the worker writes it last) and every lemma of the .idx has
# a PROVEN row in results/<file>.tsv with the same TM, kind, T, P and n0. Files with a failed lemma are skipped:
# their remaining and failed lemmas are proven again in other files (<file>_rN, <file>_FB<time>).
# certs/ is rebuilt from the cache on every run (deterministic), coq/proofs/ is rendered from it by
# scripts/gen_bitpack.py, then scripts/check_sources.py runs.
# Exit status: 0 = exported and checked, 1 = a check failed (the working tree may then contain the failed export;
# do not commit it), 3 = a host could not be read (nothing in the repository was changed; try again later).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CACHE=; SRC=; HOSTS=(); FORBID=(); FINAL=0; FETCH=1
while [ $# -gt 0 ]; do
  case "$1" in
    --cache) CACHE=$2; shift 2 ;;
    --src) SRC=$2; shift 2 ;;
    --host) HOSTS+=("$2"); shift 2 ;;
    --forbid) FORBID+=("$2"); shift 2 ;;
    --final) FINAL=1; shift ;;
    --no-fetch) FETCH=0; shift ;;
    -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
    *) echo "export_results.sh: unknown argument $1" >&2; exit 2 ;;
  esac
done
die() { echo "export_results.sh: FAIL: $*" >&2; exit 1; }
nofetch() { echo "export_results.sh: FETCH ERROR: $*" >&2; exit 3; }
[ -n "$CACHE" ] && [ -n "$SRC" ] && [ ${#HOSTS[@]} -gt 0 ] || die "need --cache, --src and at least one --host"
case "$(cd "$(dirname "$CACHE")" 2>/dev/null && pwd)/" in "$ROOT"/*) die "the cache must be outside the repository" ;; esac
mkdir -p "$CACHE"
SSH=(ssh -o ConnectTimeout=30 -o BatchMode=yes)

# 1. fetch (incremental)
if [ "$FETCH" = 1 ]; then
  h=${SRC%%:*}; b=${SRC#*:}; mkdir -p "$CACHE/src"
  "${SSH[@]}" -n "$h" "cd '$b/src' && md5sum *.tsv" > "$CACHE/src.md5.new" || nofetch "cannot list $SRC/src"
  need=$(cd "$CACHE/src" && while read -r m f; do
           [ -f "$f" ] && [ "$(md5sum < "$f" | cut -d' ' -f1)" = "$m" ] || echo "$f"; done < "../src.md5.new")
  if [ -n "$need" ]; then
    printf '%s\n' $need | "${SSH[@]}" "$h" "cd '$b/src' && tar cf - -T -" | tar xf - -C "$CACHE/src" || nofetch "fetch src"
  fi
  ( cd "$CACHE/src" && md5sum -c --quiet "../src.md5.new" ) || nofetch "src md5 mismatch after fetch"
  mv "$CACHE/src.md5.new" "$CACHE/src.md5"
  i=0
  for hb in "${HOSTS[@]}"; do
    h=${hb%%:*}; b=${hb#*:}; i=$((i + 1)); d=$CACHE/host$i; mkdir -p "$d/done" "$d/results"
    "${SSH[@]}" -n "$h" "cd '$b/done' && ls | grep '\.idx\$' | sed 's/\.idx\$//'" > "$d/list.new" || nofetch "cannot list $hb/done"
    : > "$d/need"
    while read -r f; do [ -f "$d/done/$f.idx" ] || echo "$f" >> "$d/need"; done < "$d/list.new"
    n=$(wc -l < "$d/need")
    if [ "$n" -gt 0 ]; then
      rm -rf "$d/tmp"; mkdir -p "$d/tmp"   # extract aside: a broken transfer leaves nothing half-written in the cache
      awk '{print "results/"$0".tsv"; print "done/"$0".v.gz"; print "done/"$0".idx"}' "$d/need" \
        | "${SSH[@]}" "$h" "cd '$b' && tar cf - -T -" | tar xf - -C "$d/tmp" || nofetch "fetch from $hb"
      while read -r f; do
        [ -s "$d/tmp/results/$f.tsv" ] && [ -s "$d/tmp/done/$f.idx" ] && gzip -t "$d/tmp/done/$f.v.gz" \
          || nofetch "incomplete transfer of $f"
      done < "$d/need"
      mv "$d"/tmp/results/* "$d/results/"; mv "$d"/tmp/done/*.v.gz "$d/done/"; mv "$d"/tmp/done/*.idx "$d/done/"
      rm -rf "$d/tmp"
    fi
    mv "$d/list.new" "$d/list"
    echo "export_results.sh: host$i: $(wc -l < "$d/list") finished files, $n fetched"
  done
fi

# 2. assemble (python), 3. checks
python3 - "$ROOT" "$CACHE" "${#HOSTS[@]}" "$FINAL" <<'PY' || die "assembly failed"
import glob, gzip, os, re, shutil, sys, collections, datetime
ROOT, CACHE, NH, FINAL = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4] == '1'
bad = []
src = {}; label_rows = collections.Counter()
for f in sorted(glob.glob(os.path.join(CACHE, 'src', '*.tsv'))):
    lab = os.path.basename(f)[:-4]
    for l in open(f):
        x = l.rstrip('\n').split('\t')
        if len(x) < 13 or x[1] not in ('TC', 'CYCLER'):
            bad.append('bad src row in %s: %r' % (lab, l[:80])); continue
        # gpulin row: tm status steps t0 p d q a b L R hash src
        if x[0] in src:
            bad.append('TM twice in src: %s' % x[0])
        src[x[0]] = (lab, x[1], x[3], x[4], x[5], x[9], x[10]); label_rows[lab] += 1
files = {}; hostnames = set(); skipped = 0
for i in range(1, NH + 1):
    d = os.path.join(CACHE, 'host%d' % i)
    lst = os.path.join(d, 'list')
    if not os.path.exists(lst):
        continue
    for name in open(lst).read().split():
        idx = open(os.path.join(d, 'done', name + '.idx')).read()
        rows = [l.split('\t') for l in idx.splitlines()]
        res = [l.rstrip('\n').split('\t') for l in open(os.path.join(d, 'results', name + '.tsv')) if l.strip()]
        for r in res:
            if len(r) >= 9: hostnames.add(r[8])
        ok = len(res) == len(rows) and all(len(r) >= 8 and r[5] == 'PROVEN' and r[7] == name for r in res)
        if ok:
            rr = {r[0]: r for r in res}
            ok = len(rr) == len(rows) and all(x[1] in rr and rr[x[1]][1:5] == x[2:6] for x in rows)
        if not ok:
            skipped += 1; continue
        if not re.match(r'^[br]\d{3}_', name):
            bad.append('unexpected file name %s' % name); continue
        v = gzip.open(os.path.join(d, 'done', name + '.v.gz')).read()   # read only to detect host disagreement
        if name in files:
            if files[name] != (idx, v):
                bad.append('file %s differs between hosts' % name)
            continue
        files[name] = (idx, v)
# rebuild certs/ (coq/proofs/ is rendered from it afterwards by scripts/gen_bitpack.py)
for p in glob.glob(os.path.join(ROOT, 'certs', '*.tsv')):
    os.remove(p)
certs = collections.defaultdict(list); claimed = {}; kinds = collections.Counter(); proven_lab = collections.Counter()
for name in sorted(files):
    idx, v = files[name]; shard = name[:4]
    for x in (l.split('\t') for l in idx.splitlines()):
        i, tm, k, T, P, n0 = x
        if tm in claimed:
            bad.append('TM proven twice: %s (%s, %s)' % (tm, claimed[tm], name)); continue
        claimed[tm] = name
        s = src.get(tm)
        if s is None:
            bad.append('TM without gpulin row: %s (%s)' % (tm, name)); continue
        lab, kind, t0, p, dd, L, R = s
        if lab != shard: bad.append('TM %s in file %s but label %s' % (tm, name, lab))
        if {'TC': 'TC', 'CYCLER': 'CYC'}[kind] != k: bad.append('kind mismatch %s' % tm)
        if (kind == 'CYCLER') != (dd == '0'): bad.append('d inconsistent with kind: %s' % tm)
        if P != p: bad.append('period mismatch %s: idx %s gpulin %s' % (tm, P, p))
        # file/lemma: the host file for now; scripts/gen_bitpack.py replaces them with the rendered file and lemma
        certs[shard].append('\t'.join((tm, kind, t0, p, dd, L, R, T, n0, shard + '/' + name, 'nh_' + i)))
        kinds[kind] += 1; proven_lab[lab] += 1
for shard, rows in certs.items():
    with open(os.path.join(ROOT, 'certs', shard + '.tsv'), 'w') as f:
        f.write('tm\tkind\tt0\tp\td\tL\tR\tT\tn0\tfile\tlemma\n' + ''.join(r + '\n' for r in rows))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import gen_bitpack
rendered, _, _ = gen_bitpack.plan(ROOT, bad)
complete = sorted(l for l in label_rows if proven_lab[l] == label_rows[l])
partial = sorted(l for l in label_rows if 0 < proven_lab[l] < label_rows[l])
waiting = sorted(l for l in label_rows if proven_lab[l] == 0)
nh = 0
hf = os.path.join(ROOT, 'halters', 'halters.tsv')
if os.path.exists(hf):
    nh = sum(1 for l in open(hf) if l.strip() and not l.startswith('tm\t') and not l.startswith('#'))
def rng(ls):
    return ', '.join(ls) if len(ls) <= 6 else '%s ... %s' % (', '.join(ls[:3]), ', '.join(ls[-2:]))
state = ('**finished**: every proof of the run is exported.' if FINAL else
         '**in progress**: the Coq verification run is still running; this section is updated automatically '
         'about every 6 hours (expected to finish around 2026-12-02, evening JST).')
body = [
    'Run state: ' + state,
    '',
    '| | count |',
    '|---|---|',
    '| translated cyclers proven (`TC`) | %d |' % kinds['TC'],
    '| cyclers proven (`CYCLER`) | %d |' % kinds['CYCLER'],
    '| lemmas in total | %d |' % (kinds['TC'] + kinds['CYCLER']),
    '| proof files (bitpack checker) | %d |' % len(rendered),
    '| shards handed to Coq so far | %d (%d TC/CYCLER machines) |' % (len(label_rows), sum(label_rows.values())),
    '| shards complete (every TC/CYCLER machine proven) | %d%s |' % (len(complete), (' (' + rng(complete) + ')') if complete else ''),
    '| shards partially exported | %d%s |' % (len(partial), (' (' + rng(partial) + ')') if partial else ''),
    '| shards with nothing exported yet | %d |' % len(waiting),
    '| halting holdouts listed in [halters/](halters/) (not Coq-checked) | %d |' % nh,
    '',
    'A machine is listed in `certs/` only after its lemma was accepted by Coq on the compute hosts (busycoq `TC.v`, '
    '`PROVEN`); the proof files in `coq/proofs/` are then rendered from `certs/` for the bitpack checker '
    '(`scripts/gen_bitpack.py`) and checked again (see Continuous verification). Machines whose first attempt failed '
    'on the hosts are proven again later, so a shard can stay partial for a while.',
]
readme = os.path.join(ROOT, 'README.md'); txt = open(readme).read()
B, E = '<!-- STATUS:BEGIN -->', '<!-- STATUS:END -->'
if B not in txt or E not in txt:
    bad.append('README.md has no STATUS markers')
else:
    old = txt[txt.index(B) + len(B):txt.index(E)]
    m = re.search(r'Last update: (\d{4}-\d{2}-\d{2}) UTC', old)
    oldbody = re.sub(r'\nLast update: .*\n', '\n', old).strip('\n')
    date = m.group(1) if (m and oldbody == '\n'.join(body)) else datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')
    new = '\n' + '\n'.join(body) + '\n\nLast update: %s UTC\n' % date
    open(readme, 'w').write(txt[:txt.index(B) + len(B)] + new + txt[txt.index(E):])
open(os.path.join(CACHE, 'hostnames'), 'w').write(''.join(h + '\n' for h in sorted(hostnames) if h))
print('export_results.sh: host files %d (skipped with a non-PROVEN lemma: %d), TC %d, CYCLER %d, shards complete %d '
      'partial %d, bitpack proof files %d' % (len(files), skipped, kinds['TC'], kinds['CYCLER'], len(complete),
                                              len(partial), len(rendered)))
print('EXPORT lemmas=%d files=%d' % (kinds['TC'] + kinds['CYCLER'], len(rendered)))
for b in bad[:50]:
    print('PROBLEM', b)
sys.exit(1 if bad else 0)
PY
python3 "$ROOT/scripts/gen_bitpack.py" || die "scripts/gen_bitpack.py failed"

# 3. no private host names or paths anywhere in the tree (outside .git, the submodule and _build)
pats=("${FORBID[@]}")
while read -r hn; do [ -n "$hn" ] && pats+=("$(printf '%s' "$hn" | sed 's/[.[\*^$()+?{|]/\\&/g')"); done < "$CACHE/hostnames"
for p in "${pats[@]}"; do
  if grep -rIlE --exclude-dir=.git --exclude-dir=busycoq --exclude-dir=_build -e "$p" "$ROOT" > "$CACHE/forbid.hits"; then
    die "forbidden pattern found in: $(head -5 "$CACHE/forbid.hits" | tr '\n' ' ')"
  fi
done
python3 "$ROOT/scripts/check_sources.py" "$ROOT" || die "check_sources.py failed"
echo "export_results.sh: OK"
