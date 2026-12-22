#!/usr/bin/env python3
"""make_certs.py: build certs/<shard>.tsv from the gpulin result rows and the tools/tcplan.c budgets.

usage: scripts/make_certs.py --rows DIR --tcplan FILE [--tcplan FILE ...] [--tm1 FILE] [--expect FILE] [--add] [--root R]

  --rows DIR     DIR/<shard>.tsv for every shard (b000 ... b126 of the main scan, r000 ... of the rerun of the
                 OUT machines): the TC and CYCLER rows of that gpulin output chunk, unchanged (13 tab-separated
                 columns: tm status steps t0 p d q a b L R hash src)
  --tcplan FILE  tools/tcplan.c output for TC rows (input `tm t0 p d L R`; output columns
                 `tm t0 p d span T_m1 T_min n p status sim_s`); several files are concatenated, a TM may appear in
                 more than one file only with identical values
  --tm1 FILE     optional, one TM per line: TC machines that use the fallback budget T_m1 instead of T_min
  --expect FILE  optional gpulin result file (same 13 columns, e.g. the final result list of the whole scan):
                 its TC and CYCLER rows must be exactly the rows read from --rows (as a set, column by column)
  --add          add new shards only: write certs/<shard>.tsv for the shards of --rows, which must not exist yet,
                 and keep every other certs/*.tsv; a TM that already has a row in another certs/*.tsv is a problem
                 (used for the g* shards of the 2^34 pass over the remaining holdouts, whose input excludes the
                 machines of the existing shards)
  --root R       repository root (default: the parent of scripts/)

Without --add, every existing certs/<shard>.tsv is replaced (certs/legacy.txt and other files are left alone). The `file` and
`lemma` columns are written as `-`; run scripts/gen_bitpack.py afterwards, which renders coq/proofs/ and fills them.

Budget rule (the same as on the compute hosts of the earlier TC.v run):
  TC      T = T_min of tcplan (status OK: the first record event at which busycoq's check_TC succeeds in tcplan's
          exact emulation of TC.v), or T_m1 = t0 + 3p + span + 1000 if tcplan found none (status NF) or the TM is
          listed in --tm1; n0 = 0
  CYCLER  T = t0 + p + span + 1000, n0 = p + 1
with span = R - L + 1. tcplan must confirm the certificate: same t0, p, d and span, n = |d|, p_found = p, and
status OK or NF (HALT aborts). Output rows of a shard are in input order; gen_bitpack.py reorders them.
"""
import argparse, glob, os, re, sys

TMRE = re.compile(r'^(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}$')
SHARDRE = re.compile(r'^[bgkr]\d{3}$')
HEADER = 'tm\tkind\tt0\tp\td\tL\tR\tT\tn0\tfile\tlemma\n'


def gpulin_rows(path, bad):
    out = []
    for ln, l in enumerate(open(path), 1):
        x = l.rstrip('\n').split('\t')
        if not l.strip():
            continue
        if len(x) != 13:
            bad.append('%s:%d: %d columns' % (path, ln, len(x))); continue
        if x[1] in ('TC', 'CYCLER'):
            out.append(x)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--rows', required=True)
    ap.add_argument('--tcplan', action='append', required=True)
    ap.add_argument('--tm1')
    ap.add_argument('--expect')
    ap.add_argument('--add', action='store_true')
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    a = ap.parse_args()
    root = os.path.abspath(a.root)
    bad = []

    plan = {}
    for f in a.tcplan:
        for ln, l in enumerate(open(f), 1):
            x = l.rstrip('\n').split('\t')
            if len(x) != 11:
                bad.append('%s:%d: %d columns' % (f, ln, len(x))); continue
            if x[0] in plan and plan[x[0]][:10] != x[:10]:
                bad.append('tcplan rows differ for %s' % x[0])
            plan[x[0]] = x
    tm1 = set()
    if a.tm1:
        tm1 = set(l.strip() for l in open(a.tm1) if l.strip() and not l.startswith('#'))

    shards = {}
    for f in sorted(glob.glob(os.path.join(a.rows, '*.tsv'))):
        shard = os.path.basename(f)[:-4]
        if not SHARDRE.match(shard):
            bad.append('unexpected row file %s' % f); continue
        shards[shard] = gpulin_rows(f, bad)
    if not shards:
        sys.exit('make_certs.py: no row files in %s' % a.rows)

    seen = {}
    certs = {}
    cdir = os.path.join(root, 'certs')
    if a.add:
        for f in sorted(glob.glob(os.path.join(cdir, '*.tsv'))):
            old = os.path.basename(f)[:-4]
            if old in shards:
                bad.append('--add: certs/%s.tsv exists already' % old); continue
            for l in open(f):
                tm = l.split('\t', 1)[0]
                if tm != 'tm':
                    seen[tm] = 'certs/' + old
    n = {'TC': 0, 'CYCLER': 0, 'T_m1': 0, 'NF': 0}
    for shard, rows in shards.items():
        out = []
        for x in rows:
            tm, kind, t0, p, d, L, R = x[0], x[1], int(x[3]), int(x[4]), int(x[5]), int(x[9]), int(x[10])
            if not TMRE.match(tm):
                bad.append('malformed TM %r (%s)' % (tm, shard)); continue
            if tm in seen:
                bad.append('TM in two rows: %s (%s, %s)' % (tm, seen[tm], shard)); continue
            seen[tm] = shard
            span = R - L + 1
            if p <= 0 or t0 < 0 or span <= 0 or (kind == 'TC') != (d != 0):
                bad.append('inconsistent gpulin row %s (%s)' % (tm, shard)); continue
            if kind == 'CYCLER':
                T, n0 = t0 + p + span + 1000, p + 1
            else:
                q = plan.get(tm)
                if q is None:
                    bad.append('no tcplan row for %s (%s)' % (tm, shard)); continue
                Tm1 = t0 + 3 * p + span + 1000
                if [int(v) for v in q[1:6]] != [t0, p, d, span, Tm1] or q[9] not in ('OK', 'NF') or \
                        (q[9] == 'OK' and (int(q[7]) != abs(d) or int(q[8]) != p or not 0 < int(q[6]) <= Tm1)) or \
                        (q[9] == 'NF' and int(q[6]) != Tm1):
                    bad.append('tcplan row does not confirm the certificate of %s: %s' % (tm, '\t'.join(q[1:10])))
                    continue
                if tm in tm1:
                    T = Tm1; n['T_m1'] += 1
                else:
                    T = int(q[6])
                    if q[9] == 'NF':
                        n['NF'] += 1
                n0 = 0
            n[kind] += 1
            out.append('\t'.join((tm, kind, str(t0), str(p), str(d), str(L), str(R), str(T), str(n0), '-', '-')))
        certs[shard] = out
    if tm1 - set(seen):
        bad.append('--tm1 lists %d TMs without a TC row' % len(tm1 - set(seen)))

    if a.expect:
        exp = gpulin_rows(a.expect, bad)
        got = set('\t'.join(x) for rows in shards.values() for x in rows)
        expset = set('\t'.join(x) for x in exp)
        if len(expset) != len(exp):
            bad.append('--expect has duplicate rows')
        if got != expset:
            bad.append('rows differ from --expect: %d only in --rows, %d only in --expect'
                       % (len(got - expset), len(expset - got)))
        else:
            print('make_certs: rows equal the TC/CYCLER rows of %s (%d)' % (os.path.basename(a.expect), len(exp)))

    if bad:
        for b in bad[:100]:
            print('PROBLEM', b)
        sys.exit('make_certs.py: %d problems, nothing written' % len(bad))
    os.makedirs(cdir, exist_ok=True)
    if not a.add:
        for f in glob.glob(os.path.join(cdir, '*.tsv')):
            os.remove(f)
    for shard, out in sorted(certs.items()):
        with open(os.path.join(cdir, shard + '.tsv'), 'w') as f:
            f.write(HEADER + ''.join(r + '\n' for r in out))
    print('make_certs: %d shards, TC %d (T_min %d, T_m1 %d by --tm1, %d NF), CYCLER %d; now run scripts/gen_bitpack.py'
          % (len(certs), n['TC'], n['TC'] - n['T_m1'] - n['NF'], n['T_m1'], n['NF'], n['CYCLER']))


if __name__ == '__main__':
    main()
