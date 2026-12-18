#!/usr/bin/env python3
"""make_g_rows.py: turn the plan A gpulin result into the inputs of the public repository's TC/CYCLER and halter routes.

usage: make_g_rows.py --gpu RUN/b/gpu.tsv --tccheck RUN/c/tc_check.tsv --haltcheck RUN/c/halt_check.tsv
                      --out DIR [--per-shard 1000] [--first 0] [--exclude FILE ...] [--sweep-limit 10000000000]
                      [--allow-unchecked]

Input: b/gpu.tsv of the pipeline (header, 14 columns: the 13 gpulin columns + pass, one row per machine in the order of
a/work.txt) and the stage-c tables (verdict OK required for every claim unless --allow-unchecked).

Output in DIR:
  rows/gNNN.tsv   the TC/CYCLER rows, 13 gpulin columns unchanged (pass column dropped), --per-shard rows per shard in
                  input order; shard numbers start at --first (scripts/make_certs.py --add --rows DIR/rows)
  tcplan_in.txt   `tm t0 p d L R` of every TC row (input of tools/tcplan.c, split it for parallel runs)
  halt_rows.tsv   tm steps of every HALT row (input of halt_table.py)
  excluded.tsv    claims dropped because the machine is in an --exclude list (tm, status, list)
  summary.txt
Checks (any failure: exit 1, nothing written):
  - 14 columns, pass column equal for all rows (plan A has the single pass p1), status TC <=> d != 0, CYCLER <=> d == 0
  - every TC/CYCLER/HALT claim has a stage-c row with verdict OK (and no stage-c row without a claim)
  - HALT steps > --sweep-limit: the 10^10 sweep (halters/halters_sweep.tsv) covered every machine of the C2 input to
    10^10 steps, so a plan A halter below that would contradict it (reported as a problem, not silently dropped)
  - no machine twice
--exclude FILE (one TM per first field, .gz allowed): machines already published elsewhere (e.g. the decided list of the
C2 bouncer run or RRBA when they land before plan A). The repository's check_sources.py requires the TC/CYCLER, bouncer,
CTL, RRBA certificates and the halter tables to be pairwise disjoint, so such machines must be left out here.
"""
import argparse, gzip, os, sys


def opn(p):
    return gzip.open(p, 'rt') if p.endswith('.gz') else open(p)


def table(p):
    with opn(p) as f:
        hdr = f.readline().rstrip('\n').split('\t')
        return [dict(zip(hdr, l.rstrip('\n').split('\t'))) for l in f if l.strip()]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--gpu', required=True)
    ap.add_argument('--tccheck')
    ap.add_argument('--haltcheck')
    ap.add_argument('--out', required=True)
    ap.add_argument('--per-shard', type=int, default=1000)
    ap.add_argument('--first', type=int, default=0)
    ap.add_argument('--exclude', action='append', default=[])
    ap.add_argument('--sweep-limit', type=int, default=10 ** 10)
    ap.add_argument('--allow-unchecked', action='store_true')
    a = ap.parse_args()
    bad = []
    excl = {}
    for p in a.exclude:
        with opn(p) as f:
            for l in f:
                if l.strip() and not l.startswith('#'):
                    excl.setdefault(l.split()[0], os.path.basename(p))
    tc, halt, dropped, seen, passes = [], [], [], set(), set()
    with opn(a.gpu) as f:
        hdr = f.readline()
        if not hdr.startswith('tm\tstatus\tsteps'):
            bad.append('gpu.tsv: no header')
        for ln, l in enumerate(f, 2):
            x = l.rstrip('\n').split('\t')
            if len(x) != 14:
                bad.append('gpu.tsv:%d: %d columns' % (ln, len(x))); continue
            if x[0] in seen:
                bad.append('gpu.tsv: %s twice' % x[0]); continue
            seen.add(x[0]); passes.add(x[13])
            st = x[1]
            if st not in ('TC', 'CYCLER', 'HALT'):
                continue
            if x[0] in excl:
                dropped.append((x[0], st, excl[x[0]])); continue
            if st == 'HALT':
                if int(x[2]) <= a.sweep_limit:
                    bad.append('HALT at %s <= sweep limit: %s (contradicts halters_sweep)' % (x[2], x[0]))
                halt.append((x[0], x[2]))
            else:
                if (st == 'TC') != (int(x[5]) != 0) or int(x[4]) <= 0:
                    bad.append('inconsistent row %s' % x[0])
                tc.append(x[:13])
    if len(passes) > 1:
        bad.append('several passes in gpu.tsv: %s (plan A has one pass)' % ' '.join(sorted(passes)))
    for name, path, claims, key in (('tc_check', a.tccheck, set(r[0] for r in tc), 'verdict'),
                                    ('halt_check', a.haltcheck, set(h[0] for h in halt), 'verdict')):
        if path is None:
            if not a.allow_unchecked:
                bad.append('--%s missing (stage c result required)' % name.replace('_', ''))
            continue
        ok = {}
        for r in table(path):
            ok[r['tm']] = r[key]
        for tm in claims:
            if ok.get(tm) != 'OK':
                bad.append('%s: %s is %s' % (name, tm, ok.get(tm, 'not checked')))
        extra = set(ok) - claims - set(t for t, _, _ in dropped)
        if extra:
            bad.append('%s: %d rows without a claim, e.g. %s' % (name, len(extra), min(extra)))
    if bad:
        for b in bad[:50]:
            print('PROBLEM', b)
        sys.exit('make_g_rows.py: %d problems, nothing written' % len(bad))
    os.makedirs(os.path.join(a.out, 'rows'), exist_ok=True)
    shards = []
    for i in range(0, len(tc), a.per_shard):
        name = 'g%03d' % (a.first + i // a.per_shard)
        if a.first + i // a.per_shard > 999:
            sys.exit('make_g_rows.py: more than 1000 shards; raise --per-shard')
        with open(os.path.join(a.out, 'rows', name + '.tsv'), 'w') as f:
            f.writelines('\t'.join(r) + '\n' for r in tc[i:i + a.per_shard])
        shards.append(name)
    with open(os.path.join(a.out, 'tcplan_in.txt'), 'w') as f:
        f.writelines('%s %s %s %s %s %s\n' % (r[0], r[3], r[4], r[5], r[9], r[10]) for r in tc if r[1] == 'TC')
    with open(os.path.join(a.out, 'halt_rows.tsv'), 'w') as f:
        f.write('tm\tsteps\n')
        f.writelines('%s\t%s\n' % h for h in halt)
    with open(os.path.join(a.out, 'excluded.tsv'), 'w') as f:
        f.write('tm\tstatus\tlist\n')
        f.writelines('\t'.join(d) + '\n' for d in dropped)
    msg = ('make_g_rows: %d machines, TC %d, CYCLER %d -> %d shards %s..%s; HALT %d; excluded %d'
           % (len(seen), sum(r[1] == 'TC' for r in tc), sum(r[1] == 'CYCLER' for r in tc), len(shards),
              shards[0] if shards else '-', shards[-1] if shards else '-', len(halt), len(dropped)))
    open(os.path.join(a.out, 'summary.txt'), 'w').write(msg + '\n')
    print(msg)


if __name__ == '__main__':
    main()
