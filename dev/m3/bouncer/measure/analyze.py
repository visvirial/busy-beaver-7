#!/usr/bin/env python3
"""Aggregate bouncer7 runs over the residual sample.
usage: analyze.py OUTDIR SETTING...   (reads runs/{host_c,host_b}/S*.tsv, writes OUTDIR/S*_all.tsv, S*_decided.tsv, S*_decided.certs)
"""
import sys, os, math, collections, re

BASE = os.path.dirname(os.path.abspath(__file__))
CLASSES = os.path.join(BASE, '../../empirical/classes_residual.tsv')
FULL = 12_389_845  # residual estimate (empirical/summary.txt)
TMS = 19570


def wilson(k, n, z=1.96):
    if n == 0:
        return (0, 0, 0)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return p, max(0, c - h), min(1, c + h)


def pct(xs, ps=(50, 90, 99, 100)):
    xs = sorted(xs)
    if not xs:
        return ['-'] * len(ps)
    out = []
    for p in ps:
        i = min(len(xs) - 1, max(0, math.ceil(p / 100 * len(xs)) - 1))
        out.append(xs[i])
    return out


def load(setting):
    rows = {}
    header = None
    for host in ('host_c', 'host_b'):
        f = os.path.join(BASE, 'runs', host, setting + '.tsv')
        for line in open(f):
            if line.startswith('#'):
                continue
            parts = line.rstrip('\n').split('\t')
            if parts[0] == 'tm':
                header = parts
                continue
            r = dict(zip(header, parts))
            r['host'] = host
            rows[r['tm']] = r
    return rows


def main():
    outdir = sys.argv[1]
    settings = sys.argv[2:]
    cls = {}
    for line in open(CLASSES):
        if line.startswith('#'):
            continue
        p = line.split('\t')
        cls[p[0]] = p[1].split('_')[0]
    order = ['B1', 'B2', 'C2a', 'C2b', 'C1', 'D1', 'D2', 'E1', 'E2', 'F1', 'F2', 'G1', 'G2', 'A', 'Z']
    ncls = collections.Counter(cls.values())
    tapelen = {}
    tl = os.path.join(BASE, 'runs', 'tapelen.tsv')
    if os.path.exists(tl):
        for line in open(tl):
            p = line.rstrip('\n').split('\t')
            if p[0] != 'tm':
                tapelen[(p[0], int(p[2]))] = int(p[12])
    out = []
    W = out.append
    for s in settings:
        rows = load(s)
        assert len(rows) == TMS, (s, len(rows))
        dec = {tm: r for tm, r in rows.items() if r['result'] == 'DECIDED'}
        W(f'## {s}')
        reasons = collections.Counter(r['result'] + ':' + r['reason'] for r in rows.values())
        W('results: ' + ', '.join(f'{k}={v}' for k, v in reasons.most_common()))
        k = len(dec)
        p, lo, hi = wilson(k, TMS)
        W(f'total decided {k}/{TMS} = {100*p:.2f}% [{100*lo:.2f}, {100*hi:.2f}]  -> full residual {p*FULL:,.0f} [{lo*FULL:,.0f}-{hi*FULL:,.0f}]')
        W('| class | decided/n | rate | 95% CI | est. full |')
        W('|---|---:|---:|---:|---:|')
        dc = collections.Counter(cls[tm] for tm in dec)
        for c in order:
            n = ncls[c]
            kk = dc[c]
            p, lo, hi = wilson(kk, n)
            W(f'| {c} | {kk}/{n} | {100*p:.2f}% | [{100*lo:.2f}, {100*hi:.2f}]% | {kk/TMS*FULL:,.0f} |')
        # timing
        for host in ('host_c', 'host_b', 'all'):
            ts = [float(r['time_s']) for r in rows.values() if host == 'all' or r['host'] == host]
            p50, p90, p99, mx = pct(ts)
            mean = sum(ts) / len(ts)
            W(f'time/machine [{host}] n={len(ts)} mean={mean:.4f}s p50={p50:.4f} p90={p90:.4f} p99={p99:.4f} max={mx:.3f}'
              + (f'  -> full list {mean*FULL/3600:,.1f} core-h' if host == 'all' else ''))
        tsd = [float(r['time_s']) for r in dec.values()]
        p50, p90, p99, mx = pct(tsd)
        W(f'time/machine [decided only] p50={p50:.4f} p90={p90:.4f} max={mx:.3f}')
        # cert params
        def stat(name, xs):
            p50, p90, p99, mx = pct(xs)
            W(f'| {name} | {p50} | {p90} | {p99} | {mx} |')
        if dec:
            W('| cert param (decided) | p50 | p90 | p99 | max |')
            W('|---|---:|---:|---:|---:|')
            stat('n0', [int(r['n0']) for r in dec.values()])
            stat('n1', [int(r['n1']) for r in dec.values()])
            stat('n0+n1', [int(r['n0']) + int(r['n1']) for r in dec.values()])
            stat('split segments', [int(r['nsplit']) for r in dec.values()])
            sp = [[tuple(map(int, m)) for m in re.findall(r'(\d+),\s*(\d+)', r['split'])] for r in dec.values()]
            stat('sum wall len (w)', [sum(w for w, _ in x) for x in sp])
            stat('max repeater len (r)', [max([rr for _, rr in x] or [0]) for x in sp])
            stat('sum repeater len', [sum(rr for _, rr in x) for x in sp])
            stat('shift rules (#)', [int(r['nshift']) for r in dec.values()])
            sh = [[tuple(map(int, m)) for m in re.findall(r'(\d+),\s*(\d+)', r['shifts'])] for r in dec.values()]
            stat('max shift n (base steps/rule)', [max([n for _, n in x] or [0]) for x in sh])
            stat('max shift k (tail len)', [max([k for k, _ in x] or [0]) for x in sh])
            stat('sum shift n', [sum(n for _, n in x) for x in sh])
            stat('n0 + n1 + sum shift n', [int(r['n0']) + int(r['n1']) + sum(n for _, n in x) for r, x in zip(dec.values(), sh)])
            stat('period', [int(r['period']) for r in dec.values() if r['period'].isdigit()])
            tls = [tapelen[(tm, int(r['n0']))] for tm, r in dec.items() if (tm, int(r['n0'])) in tapelen]
            if tls:
                stat(f'tape len at n0 (n={len(tls)})', tls)
            W('n0 buckets: ' + ', '.join(f'<= {b:.0e}: {sum(1 for r in dec.values() if int(r["n0"]) <= b)}'
                                         for b in (1e4, 1e5, 1e6, 1e7, 1e8)))
        # write files
        with open(os.path.join(outdir, f'{s}_all.tsv'), 'w') as f:
            keys = ['tm', 'class', 'host'] + [h for h in next(iter(rows.values())).keys() if h not in ('tm', 'host')]
            f.write('\t'.join(keys) + '\n')
            for tm, r in rows.items():
                r['class'] = cls[tm]
                f.write('\t'.join(str(r.get(k, '')) for k in keys) + '\n')
        with open(os.path.join(outdir, f'{s}_decided.tsv'), 'w') as f:
            keys = ['tm', 'class', 'dir', 'n0', 'n1', 'nsplit', 'nshift', 'period', 'time_s', 'host', 'split', 'shifts']
            f.write('\t'.join(keys) + '\n')
            for tm, r in dec.items():
                f.write('\t'.join(str(r.get(k, '')) for k in keys) + '\n')
        W('')
    # cross-setting
    if len(settings) > 1:
        sets = {s: {tm for tm, r in load(s).items() if r['result'] == 'DECIDED'} for s in settings}
        for a, b in zip(settings, settings[1:]):
            W(f'{a} decided not in {b}: {len(sets[a]-sets[b])};  {b} new over {a}: {len(sets[b]-sets[a])}')
        u = set().union(*sets.values())
        W(f'union decided: {len(u)}')
    print('\n'.join(out))


if __name__ == '__main__':
    main()
