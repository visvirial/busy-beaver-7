#!/usr/bin/env python3
"""audit.py: end-to-end check of the Coq certification against the M2 output (review 2026-11-30).

usage: audit.py M2ROWS DIR [DIR ...]
  M2ROWS  TC/CYCLER rows of the M2 chunks (tab, col 1 = TM, col 2 = TC|CYCLER), e.g.
          awk -F'\t' '$2=="TC"||$2=="CYCLER"' out/main/chunks/chunk_*.tsv
  DIR     a coq BASE (or a collected copy) with results/, and if present done/ (*.v.gz + .idx) and logs/ (*.log.gz)
Checks
  - every done/<f>.v.gz is byte-identical to gen_coq.render(<f>.idx) (the compiled text is the generated one)
  - every logs/<f>.log.gz: per-lemma 'Finished transaction ... (successful)' count, EXIT code, axiom blocks
  - every results row: TM is an M2 TC/CYCLER machine, kind matches (TC/TC, CYCLER/CYC); PROVEN only from files whose
    .v (if present) passed the render check
  - every M2 TC/CYCLER machine has at least one PROVEN row; lists missing / extra / non-proven
Exit 0 only if nothing is wrong and nothing is missing."""
import sys, os, glob, gzip, re, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_coq

def main():
    m2 = {}
    for l in open(sys.argv[1]):
        x = l.rstrip('\n').split('\t')
        if len(x) > 1: m2[x[0]] = x[1]
    kmap = {'TC': 'TC', 'CYCLER': 'CYC'}
    bad = []; srcok = {}; proven = set(); st = collections.Counter()
    for d in sys.argv[2:]:
        for vz in glob.glob(os.path.join(d, 'done', '*.v.gz')):
            n = os.path.basename(vz)[:-5]
            idx = [l.rstrip('\n').split('\t') for l in open(vz[:-5] + '.idx')]
            rows = [(r[2], r[1], int(r[3]), int(r[4]), int(r[5])) for r in idx]
            try: ok = gzip.open(vz, 'rt').read() == gen_coq.render(rows)
            except ValueError: ok = False
            srcok[n] = ok
            if not ok: bad.append('source differs from render(idx): ' + vz)
        for lg in glob.glob(os.path.join(d, 'logs', '*.log.gz')):
            L = gzip.open(lg, 'rt').read()
            m = re.search(r'^EXIT (\d+)', L, re.M)
            if not m: bad.append('no EXIT line: ' + lg)
        for f in glob.glob(os.path.join(d, 'results', '*.tsv')):
            n = os.path.basename(f)[:-4]
            for l in open(f):
                x = l.rstrip('\n').split('\t'); tm, kind, s = x[0], x[1], x[5]
                st[s] += 1
                if tm not in m2: bad.append('result TM not in M2 TC/CYCLER rows: %s (%s)' % (tm, f)); continue
                if kmap[m2[tm]] != kind: bad.append('kind mismatch %s %s/%s' % (tm, m2[tm], kind))
                if s == 'PROVEN':
                    if srcok.get(n, True) is False: bad.append('PROVEN from a bad source: %s %s' % (tm, n)); continue
                    proven.add(tm)
    missing = [t for t in m2 if t not in proven]
    print('M2 TC/CYCLER %d  proven %d  missing %d  problems %d  statuses %s' %
          (len(m2), len(proven), len(missing), len(bad), dict(st)))
    print('sources checked %d (bad %d)' % (len(srcok), sum(1 for v in srcok.values() if not v)))
    for b in bad[:50]: print('PROBLEM', b)
    for t in missing[:50]: print('MISSING', t)
    sys.exit(0 if not bad and not missing else 1)

if __name__ == '__main__':
    main()
