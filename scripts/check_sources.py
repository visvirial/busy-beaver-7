#!/usr/bin/env python3
"""check_sources.py [ROOT]: offline consistency check of coq/proofs and certs (no Coq needed).

For every coq/proofs/<shard>/<file>.v:
  - <file>.idx must exist, and the .v must be byte-identical to tools/gen_coq.render(<file>.idx), i.e. every
    lemma states exactly ~halts (TM_from_str "<TM of the index row>") c0 with the budget of the index row;
  - no TM may be claimed twice (across all files).
If certs/*.tsv exist: every TC/CYCLER certificate row must have exactly one lemma, with the matching kind
(TC/TC, CYCLER/CYC), and every lemma must have a certificate row.
Exit 0 only if no problem is found."""
import glob, os, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..'))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import gen_coq  # noqa: E402


def main():
    bad = []; claimed = {}; nfiles = 0
    for v in sorted(glob.glob(os.path.join(ROOT, 'coq', 'proofs', '**', '*.v'), recursive=True)):
        nfiles += 1
        idx = v[:-2] + '.idx'
        if not os.path.exists(idx):
            bad.append('no index for %s' % v); continue
        rows = []
        for l in open(idx):
            x = l.rstrip('\n').split('\t')
            rows.append((x[2], x[1], int(x[3]), int(x[4]), int(x[5])))
        try:
            ok = open(v).read() == gen_coq.render(rows)
        except ValueError as e:
            ok = False; bad.append('%s: %s' % (v, e))
        if not ok:
            bad.append('source differs from gen_coq.render(index): %s' % v); continue
        for i, r in enumerate(rows, 1):
            if r[1] in claimed:
                bad.append('TM claimed twice: %s (%s, %s)' % (r[1], claimed[r[1]][0], v))
            claimed[r[1]] = (v, r[0])
    certs = sorted(glob.glob(os.path.join(ROOT, 'certs', '*.tsv')))
    ncert = 0
    if certs:
        kmap = {'TC': 'TC', 'CYCLER': 'CYC'}; seen = set()
        for f in certs:
            for l in open(f):
                if not l.strip() or l.startswith('#') or l.startswith('tm\t'):
                    continue
                x = l.rstrip('\n').split('\t'); tm, kind = x[0], x[1]; ncert += 1
                if tm in seen:
                    bad.append('duplicate certificate %s' % tm)
                seen.add(tm)
                if kind not in kmap:
                    bad.append('unknown kind %s for %s' % (kind, tm))
                elif tm not in claimed:
                    bad.append('certificate without lemma: %s' % tm)
                elif claimed[tm][1] != kmap[kind]:
                    bad.append('kind mismatch %s: cert %s, lemma %s' % (tm, kind, claimed[tm][1]))
        for tm in claimed:
            if tm not in seen:
                bad.append('lemma without certificate: %s' % tm)
    print('check_sources: %d proof files, %d lemmas, %d certificate rows, %d problems' %
          (nfiles, len(claimed), ncert, len(bad)))
    for b in bad[:100]:
        print('PROBLEM', b)
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
