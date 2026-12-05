#!/usr/bin/env python3
"""progress_host.py BASE: per-batch progress of the Coq certification on this host -> BASE/progress.tsv (atomic).

A batch label is the first '_' field of every queue/result/log file name (b000.., r000.. ; fallback files keep it too).
Columns: batch host machines TC CYC proven failed retry pend_files done_it pend_it core_s state
  machines/TC/CYC  rows of in/<batch>.tsv (0 when the batch input lives on the other host, e.g. part of b000 on host_b)
  proven           distinct TMs with a PROVEN row in results/<batch>_*.tsv
  failed           final failures (final_fail.tsv: no budget left), retry = failed once, not final, not yet proven
  pend_files       .v files of this batch still in queue/, queue/long/ or claimed in run/
  done_it, pend_it iterations (TC: T+2P, CYC: T+n0) of the proven rows / of the pending lemmas (+ estimate t0+3p+span
                   for an input that is not planned yet)
  core_s           sum of coqc wall seconds of this batch's files (logs/*.log.gz 'EXIT .. WALL s'), = core-seconds
  state            plan (input not yet queued) | run | done (proven + failed == machines, nothing pending) | prepfail
Also BASE/walls.tsv (cache of per-file wall times)."""
import os, sys, glob, gzip, re, socket, collections, time

def lab(name): return name.split('_')[0]

def main():
    B = os.path.abspath(sys.argv[1]); host = os.environ.get('BB7_HOST') or socket.gethostname().split('.')[0]
    st = collections.defaultdict(lambda: collections.Counter())
    tm2b = {}
    labels = set()
    for f in glob.glob(os.path.join(B, 'in', '*.tsv')):
        b = os.path.basename(f)[:-4]; labels.add(b)
        for l in open(f):
            x = l.rstrip('\n').split('\t')
            if len(x) < 11: continue
            tm2b[x[0]] = b; st[b]['machines'] += 1
            st[b]['TC' if x[1] == 'TC' else 'CYC'] += 1
            if not os.path.exists(os.path.join(B, 'plan', b + '.queued')):
                t0, p, L, R = int(x[3]), int(x[4]), int(x[9]), int(x[10])
                st[b]['pend_it'] += t0 + 3 * p + (R - L + 1) + 1000
    proven = collections.defaultdict(set); failany = collections.defaultdict(set)
    for f in glob.glob(os.path.join(B, 'results', '*.tsv')):
        b = lab(os.path.basename(f)); labels.add(b)
        for l in open(f):
            x = l.rstrip('\n').split('\t')
            if len(x) < 6: continue
            if x[5] == 'PROVEN':
                if x[0] not in proven[b]:
                    proven[b].add(x[0])
                    T, P, n0 = int(x[2]), int(x[3]), int(x[4])
                    st[b]['done_it'] += T + 2 * P if x[1] == 'TC' else T + n0
            else:
                failany[b].add(x[0])
    final = collections.defaultdict(set)
    ff = os.path.join(B, 'final_fail.tsv')
    if os.path.exists(ff):
        for l in open(ff):
            x = l.rstrip('\n').split('\t')
            if not x[0]: continue
            b = lab(x[6]) if len(x) > 6 else tm2b.get(x[0], '?')
            final[b].add(x[0]); labels.add(b)
    for f in glob.glob(os.path.join(B, 'fail', '*.tsv')):
        b = lab(os.path.basename(f)); labels.add(b)
        for l in open(f): failany[b].add(l.split('\t')[0])
    for pat in ('queue/*.idx', 'queue/long/*.idx', 'run/*/*.idx'):
        for f in glob.glob(os.path.join(B, pat)):
            if not os.path.exists(f[:-4] + '.v'): continue
            b = lab(os.path.basename(f)); labels.add(b); st[b]['pend_files'] += 1
            for l in open(f):
                x = l.rstrip('\n').split('\t')
                T, P, n0 = int(x[3]), int(x[4]), int(x[5])
                st[b]['pend_it'] += T + 2 * P if x[2] == 'TC' else T + n0
    wc = os.path.join(B, 'walls.tsv'); walls = {}
    if os.path.exists(wc):
        for l in open(wc):
            x = l.split('\t')
            if len(x) == 2: walls[x[0]] = float(x[1])
    new = []
    for f in glob.glob(os.path.join(B, 'logs', '*.log.gz')):
        n = os.path.basename(f)[:-7]
        if n in walls: continue
        try:
            m = re.search(r'^EXIT -?\d+ WALL ([0-9.]+)', gzip.open(f, 'rt').read(), re.M)
        except Exception:
            continue
        if m: walls[n] = float(m.group(1)); new.append(n)
    if new:
        with open(wc, 'a') as g:
            for n in new: g.write('%s\t%.1f\n' % (n, walls[n]))
    for n, w in walls.items():
        b = lab(n); labels.add(b); st[b]['core_s'] += w
    out = []
    for b in sorted(labels):
        s = st[b]; pr = len(proven[b]); fi = len(final[b]); re_ = len(failany[b] - proven[b] - final[b])
        if os.path.exists(os.path.join(B, 'plan', b + '.prepfail')): state = 'prepfail'
        elif os.path.exists(os.path.join(B, 'in', b + '.tsv')) and not os.path.exists(os.path.join(B, 'plan', b + '.queued')): state = 'plan'
        elif s['pend_files'] == 0 and re_ == 0 and (s['machines'] == 0 or pr + fi >= s['machines']): state = 'done'
        else: state = 'run'
        out.append('\t'.join(map(str, [b, host, s['machines'], s['TC'], s['CYC'], pr, fi, re_, s['pend_files'],
                                       s['done_it'], s['pend_it'], int(round(s['core_s'])), state])) + '\n')
    hdr = 'batch\thost\tmachines\tTC\tCYC\tproven\tfailed\tretry\tpend_files\tdone_it\tpend_it\tcore_s\tstate\n'
    with open(os.path.join(B, 'progress.tsv.tmp%d' % os.getpid()), 'w') as g: g.write(hdr + ''.join(out))
    os.rename(os.path.join(B, 'progress.tsv.tmp%d' % os.getpid()), os.path.join(B, 'progress.tsv'))

if __name__ == '__main__':
    main()
