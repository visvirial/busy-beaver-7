#!/usr/bin/env python3
"""split_lists.py REPO OUTDIR HOST:CAPACITY ... [--every K] [--stage 2]

Write OUTDIR/list_<HOST>.txt (paths _build/bouncers/<file>.v, relative to the repo root, the form run_host.sh /
build.sh take) for the bouncer files of the given stage in REPO's manifest, split so that every host finishes at
about the same time. CAPACITY = host_c-equivalent cores of that host (slots x speed; e.g. host_b:26 host_a:9 host_c:6).
--every K keeps only every K-th file (sorted by file id; deterministic sample, e.g. K=100 for a 1% sample).
Prints the expected wall time per host (reference core-h / capacity; the estimate is ~1.0x on an idle host_c core).
"""
import argparse, os, sys
ap = argparse.ArgumentParser()
ap.add_argument('repo'); ap.add_argument('outdir'); ap.add_argument('hosts', nargs='+')
ap.add_argument('--every', type=int, default=1); ap.add_argument('--stage', type=int, default=2)
a = ap.parse_args()
sys.path.insert(0, os.path.join(os.path.abspath(a.repo), 'scripts'))
import gen_bouncers as g
man, _, _ = g.read_manifest(os.path.abspath(a.repo))
files = sorted(f for f in man if g.stage(f.split('/')[0]) == a.stage)[::a.every]
hosts = [(h.split(':')[0], float(h.split(':')[1])) for h in a.hosts]
load = {h: 0.0 for h, _ in hosts}; out = {h: [] for h, _ in hosts}; cap = dict(hosts)
for f in sorted(files, key=lambda f: -man[f][1]):          # LPT on (estimate / capacity)
    h = min(load, key=lambda h: (load[h] + man[f][1]) / cap[h])
    load[h] += man[f][1]; out[h].append(f)
os.makedirs(a.outdir, exist_ok=True)
tot = sum(man[f][1] for f in files) / 3.6e6
print('stage %d: %d files, %d lemmas, %.1f reference core-h' % (a.stage, len(files), sum(man[f][0] for f in files), tot))
for h, c in hosts:
    with open(os.path.join(a.outdir, 'list_%s.txt' % h), 'w') as fh:
        fh.write(''.join('_build/bouncers/%s.v\n' % f for f in sorted(out[h])))
    print('  %-8s %5d files  %7.1f core-h  ~%.1f h wall at capacity %g' % (h, len(out[h]), load[h] / 3.6e6, load[h] / 3.6e6 / c, c))
