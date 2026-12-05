#!/usr/bin/env python3
"""speed.py DIR [DIR...]: per-worker Coq speed = sum over finished files of iterations (TC T+2P, CYC T+n0 of PROVEN rows)
divided by the sum of coqc wall seconds (logs 'EXIT .. WALL s'). DIR = a BASE or a vast_hosts/<label> copy.
--since EPOCH: only files whose log is newer."""
import sys, glob, gzip, re, os
args = sys.argv[1:]; since = 0
if '--since' in args: i = args.index('--since'); since = float(args[i + 1]); del args[i:i + 2]
for d in args:
    it = 0; wall = 0; n = 0; qed = 0
    for lg in glob.glob(os.path.join(d, 'logs', '*.log.gz')):
        if os.path.getmtime(lg) < since: continue
        name = os.path.basename(lg)[:-7]; rf = os.path.join(d, 'results', name + '.tsv')
        if not os.path.exists(rf): continue
        m = re.search(r'^EXIT -?\d+ WALL ([0-9.]+)', gzip.open(lg, 'rt').read(), re.M)
        if not m: continue
        fi = 0
        for l in open(rf):
            x = l.rstrip('\n').split('\t')
            if len(x) > 6 and x[5] == 'PROVEN':
                T, P, n0 = int(x[2]), int(x[3]), int(x[4]); fi += T + 2 * P if x[1] == 'TC' else T + n0; qed += float(x[6])
        it += fi; wall += float(m.group(1)); n += 1
    print('%s files %d iterations %.3e wall_s %.0f per-worker %.3e it/s' % (d, n, it, wall, it / wall if wall else 0))
