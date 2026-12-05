#!/usr/bin/env python3
# gana.py SAMPLE.tsv GDIAG T OUT.tsv WORKDIR
# For each machine: run gdiag on the target side (B: the QUAD side with the highest full rate + its P / C2: the faster-growing side + automatic P search),
# and count the minimal edits between the tapes at the last 3 progressions (GNU diff --minimal, one character per line).
#   ins-only  : s_{i+1} is s_i with insertions only (= necessary condition for a beaver-style bouncer)
#   del>0     : has deletions/substitutions (marker moves = bell / mixed counter / translation)
import sys, subprocess, os
samp, gd, T, out, wd = sys.argv[1:6]
E = '$WORK/tools_bb7/m3/empirical/classes_residual.tsv'
emp = {}
for l in open(E):
    if l[0] == '#': continue
    r = l.rstrip('\n').split('\t'); emp[r[0]] = r
GR = {'frozen': 0, 'log': 1, 'subsqrt': 2, 'sqrt': 3, 'mid': 4, 'linear': 5, 'irregular': 4}
def side(x):
    k, P, C, g, fb, sh = x.split(','); f, b = map(int, fb.split('/'))
    return dict(kind=k, P=int(P), g=g, f=f, b=b)
def diffstat(a, b):
    fa, fb = wd + '/a', wd + '/b'
    open(fa, 'w').write('\n'.join(a) + '\n'); open(fb, 'w').write('\n'.join(b) + '\n')
    p = subprocess.run(['diff', '--minimal', fa, fb], capture_output=True, text=True)
    ins = dele = hunks = 0
    for l in p.stdout.splitlines():
        if l.startswith('>'): ins += 1
        elif l.startswith('<'): dele += 1
        elif l[:1].isdigit(): hunks += 1
    return ins, dele, hunks
os.makedirs(wd, exist_ok=True)
fo = open(out, 'w')
fo.write('tm\tstratum\tclass\tside\tP\tnrec\tphases\tfinal_start\tfinal_len\td2\thalted\tspan\tlen0\tlen1\tlen2\tins01\tdel01\thunk01\tins12\tdel12\thunk12\thead0\n')
for l in open(samp):
    tm, st, cl = l.split()
    e = emp[tm]; R = side(e[4]); L = side(e[5])
    if st.startswith('B'):
        q = [(n, s) for n, s in (('R', R), ('L', L)) if s['kind'] == 'QUAD']
        nm, s = max(q, key=lambda x: x[1]['f'] / max(x[1]['b'], 1)); P = s['P']
    else:
        nm, s = max((('R', R), ('L', L)), key=lambda x: GR.get(x[1]['g'], 0)); P = 0
    pre = wd + '/tp'
    for k in range(3):
        try: os.remove(f'{pre}.t{k}')
        except FileNotFoundError: pass
    r = subprocess.run([gd, tm, T, nm, str(P), pre], capture_output=True, text=True).stdout.split('\t')
    r = [x.strip() for x in r]
    tapes = []
    for k in range(3):
        try:
            h, t = open(f'{pre}.t{k}').read().split('\n')[:2]; tapes.append((h, t))
        except FileNotFoundError: pass
    if len(tapes) == 3:
        a, b, c = (t for h, t in tapes)
        d1 = diffstat(a, b); d2 = diffstat(b, c)
        ls = (len(a), len(b), len(c)); h0 = tapes[0][0]
    else:
        d1 = d2 = ('-',) * 3; ls = ('-',) * 3; h0 = '-'
    Pout = r[8] if len(r) > 8 else str(P)
    fo.write('\t'.join(map(str, [tm, st, cl, nm, Pout] + r[1:8] + list(ls) + list(d1) + list(d2) + [h0])) + '\n')
    fo.flush()
