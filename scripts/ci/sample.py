#!/usr/bin/env python3
"""sample.py SEED OUT.v [--lemmas 3] [--max-cost 6e7]: write a proof file with a pseudo-random sample of lemmas.

The lemmas are drawn (random.Random(SEED)) from all coq/proofs/**/*.idx rows whose cost (T+2P for TC, T+n0 for CYC)
is at most --max-cost iterations, and rendered by tools/gen_coq.render exactly like the repository files, so
scripts/check_log.py applies unchanged. Used by .github/workflows/ci.yml as a quick smoke test of the toolchain;
the full check of every file is .github/workflows/verify.yml."""
import argparse, glob, os, random, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import gen_coq  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument('seed'); ap.add_argument('out')
ap.add_argument('--lemmas', type=int, default=3); ap.add_argument('--max-cost', type=float, default=6e7)
a = ap.parse_args()
cand = []
for idx in sorted(glob.glob(os.path.join(ROOT, 'coq', 'proofs', '**', '*.idx'), recursive=True)):
    for l in open(idx):
        x = l.rstrip('\n').split('\t')
        row = (x[2], x[1], int(x[3]), int(x[4]), int(x[5]))
        if gen_coq.cost(row[0], row[2], row[3], row[4]) <= a.max_cost:
            cand.append((os.path.relpath(idx, ROOT)[:-4], x[0], row))
if not cand:
    sys.exit('sample.py: no lemma below --max-cost')
pick = random.Random(a.seed).sample(cand, min(a.lemmas, len(cand)))
for f, i, r in pick:
    print('sample: %s nh_%s %s %s T=%d cost=%d' % (f, i, r[0], r[1], r[2], gen_coq.cost(r[0], r[2], r[3], r[4])))
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
open(a.out, 'w').write(gen_coq.render([r for _, _, r in pick]))
