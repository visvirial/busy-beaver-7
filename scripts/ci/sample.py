#!/usr/bin/env python3
"""sample.py SEED OUT.v [--lemmas 3] [--max-cost 5]: write a proof file with a pseudo-random sample of lemmas.

The lemmas are drawn (random.Random(SEED)) from all certificate rows (certs/*.tsv) whose estimated Qed time on the
reference machine (scripts/gen_bitpack.py, est_bp) is at most --max-cost seconds, and rendered by
scripts/gen_bitpack.py exactly like the repository files, so scripts/check_log.py applies unchanged. Used by
.github/workflows/ci.yml as a quick smoke test of the toolchain; the full check of every file is
.github/workflows/verify.yml."""
import argparse, os, random, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import gen_bitpack  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument('seed'); ap.add_argument('out')
ap.add_argument('--lemmas', type=int, default=3); ap.add_argument('--max-cost', type=float, default=5.0)
a = ap.parse_args()
bad = []
shards, _ = gen_bitpack.read_certs(ROOT, bad)
if bad:
    sys.exit('sample.py: invalid certificates: %s' % bad[0])
cand = [(s, r) for s in sorted(shards) for r in shards[s] if gen_bitpack.est_row(r, False) <= a.max_cost]
if not cand:
    sys.exit('sample.py: no lemma below --max-cost')
pick = random.Random(a.seed).sample(cand, min(a.lemmas, len(cand)))
for s, r in pick:
    print('sample: %s %s %s T=%s p=%s d=%s n0=%s est=%.2fs'
          % (s, r.kind, r.tm, r.T, r.p, r.d, r.n0, gen_bitpack.est_row(r, False)))
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
open(a.out, 'w').write(gen_bitpack.render_bp('a sample of certs/ (scripts/ci/sample.py)', [r for _, r in pick]))
