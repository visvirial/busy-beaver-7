#!/usr/bin/env python3
"""halt_table.py: build the halters table of the plan A gpulin pass (2^34 steps over the C2 input) for the public
repository, in the format of halters/halters_sweep.tsv (tm steps canon claimed_steps step_check).

usage: halt_table.py --halt DIR/halt_rows.tsv --check RUN/c/halt_check.tsv --root REPO
                     [--hcanon BIN] [--out halters/halters_gpulin34.tsv] [--min-steps 10000000000] [-j 2]

This is the route of the earlier halters (halters/README.md): halting is NOT proven in Coq; the evidence is that
independent simulators agree on the exact step count. A row is written only if
  - gpulin claims HALT at `claimed_steps` (make_g_rows.py halt_rows.tsv);
  - the stage-c re-run (pipeline/lib/c_one.sh: plainsim, a plain byte-tape simulator with no code shared with
    gpulin, or `tnfsim --naive` if plainsim's 2^28-cell tape is too small) halts at exactly that step (verdict OK);
  - tools/hcanon.c in EARLY mode (a third simulator, run until every state has been entered) gives canon == tm,
    and if the machine halts before that, at the same step;
  - steps > --min-steps (the 10^10 sweep already covers every machine of the C2 input below that);
  - the machine is in no other halters/*.tsv and has no certificate in certs/ (TC/CYCLER), certs/bouncers/,
    certs/ctl/ or certs/rrba/ (scripts/check_sources.py requires the families to be disjoint).
Every rejected row is printed; exit status 1 if any row is rejected (nothing is written then).
"""
import argparse, glob, gzip, os, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

COLS = ['tm', 'steps', 'canon', 'claimed_steps', 'step_check']


def table(p):
    with open(p) as f:
        hdr = f.readline().rstrip('\n').split('\t')
        return [dict(zip(hdr, l.rstrip('\n').split('\t'))) for l in f if l.strip()]


def published(root):
    """{tm: where} for every machine with a halters row or a certificate in the repository."""
    res = {}
    for f in sorted(glob.glob(os.path.join(root, 'halters', '*.tsv'))):
        for l in open(f):
            t = l.split('\t', 1)[0]
            if t != 'tm':
                res[t] = 'halters/' + os.path.basename(f)
    for f in sorted(glob.glob(os.path.join(root, 'certs', '*.tsv'))):
        for l in open(f):
            t = l.split('\t', 1)[0]
            if t != 'tm':
                res[t] = 'certs/' + os.path.basename(f)
    for sub in ('bouncers', 'ctl', 'rrba'):
        for f in sorted(glob.glob(os.path.join(root, 'certs', sub, '*.certs.gz'))):
            with gzip.open(f, 'rt') as g:
                for l in g:
                    if l.strip():
                        res[l.split()[0]] = 'certs/%s/%s' % (sub, os.path.basename(f))
    return res


def hcanon(binp, tms):
    """hcanon MAXSTEPS EARLY on a batch -> {tm: (canon, halted_steps or None)}; MAXSTEPS 2^34+1 (EARLY stops at the
    first entry of the last state, long before the halt for all but a few machines)."""
    r = subprocess.run([binp, str(2 ** 34 + 1), '1'], input=''.join(t + '\n' for t in tms), capture_output=True,
                       text=True, check=True)
    out = {}
    for l in r.stdout.splitlines():
        if not l or l.startswith('#'):
            continue
        x = l.split('\t')
        out[x[0]] = x
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--halt', required=True)
    ap.add_argument('--check', required=True)
    ap.add_argument('--root', required=True)
    ap.add_argument('--hcanon')
    ap.add_argument('--out')
    ap.add_argument('--min-steps', type=int, default=10 ** 10)
    ap.add_argument('-j', type=int, default=2)
    a = ap.parse_args()
    root = os.path.abspath(a.root)
    out = a.out or os.path.join(root, 'halters', 'halters_gpulin34.tsv')
    hb = a.hcanon
    if hb is None:
        d = tempfile.mkdtemp()
        hb = os.path.join(d, 'hcanon')
        subprocess.run(['gcc', '-O2', '-o', hb, os.path.join(root, 'tools', 'hcanon.c')], check=True)
    claims = [(r['tm'], int(r['steps'])) for r in table(a.halt)]
    chk = {r['tm']: r for r in table(a.check)}
    pub = published(root)
    if os.path.abspath(out) in [os.path.abspath(f) for f in glob.glob(os.path.join(root, 'halters', '*.tsv'))]:
        own = set(l.split('\t', 1)[0] for l in open(out))
        pub = {t: w for t, w in pub.items() if not (t in own and w == 'halters/' + os.path.basename(out))}
    tms = [t for t, _ in claims]
    batches = [tms[i:i + 500] for i in range(0, len(tms), 500)]
    hc = {}
    with ThreadPoolExecutor(a.j) as ex:
        for part in ex.map(lambda b: hcanon(hb, b), batches):
            hc.update(part)
    bad, rows = [], []
    for tm, n in claims:
        c = chk.get(tm)
        why = None
        if c is None or c.get('verdict') != 'OK' or c.get('status') != 'HALT' or int(c.get('steps', -1)) != n:
            why = 'stage c: %s' % (c and '%s %s %s' % (c.get('status'), c.get('steps'), c.get('verdict')))
        elif n <= a.min_steps:
            why = 'steps %d <= %d' % (n, a.min_steps)
        elif tm in pub:
            why = 'already published in %s' % pub[tm]
        else:
            h = hc.get(tm)
            # hcanon columns (tools/hcanon.c header): tm status steps sigma sigma_1RZ span halt_tr canon usedkey
            if h is None:
                why = 'no hcanon row'
            elif h[7] != tm:
                why = 'hcanon canon %s != tm' % h[7]
            elif h[1] == 'HALT' and int(h[2]) != n:
                why = 'hcanon halts at %s' % h[2]
        if why:
            bad.append((tm, n, why))
        else:
            rows.append((tm, n))
    for tm, n, why in bad[:100]:
        print('REJECT\t%s\t%d\t%s' % (tm, n, why))
    if bad:
        sys.exit('halt_table.py: %d of %d rows rejected, nothing written' % (len(bad), len(claims)))
    rows.sort(key=lambda r: (r[1], r[0]))
    with open(out, 'w') as f:
        f.write('\t'.join(COLS) + '\n')
        f.writelines('%s\t%d\t%s\t%d\tok\n' % (tm, n, tm, n) for tm, n in rows)
    print('halt_table: %d rows -> %s (steps %d .. %d)' % (len(rows), out, rows[0][1] if rows else 0,
                                                          rows[-1][1] if rows else 0))


if __name__ == '__main__':
    main()
