#!/usr/bin/env python3
"""readme_draft.py: draft of the updated 'Long halters' section of halters/README.md (pubrepo-bouncers) from the M2-ext2
results. Reads post/rows_U2.tsv, post/halters_ext2.tsv, the old ext rows (parts U, N). Writes post/README_halters_ext_draft.md.
The repo itself is not touched."""
import os, glob, math, collections, datetime
HERE = os.path.dirname(os.path.abspath(__file__)); os.chdir(HERE)
EXT = '$TMPWORK/tools_bb7/m2/ext'; NP = 12367591
def rows(dirs):
    R = {}
    for d in dirs:
        for f in sorted(glob.glob(os.path.join(d, 'chunk_*.tsv'))):
            for l in open(f):
                x = l.rstrip('\n').split('\t'); R[x[0]] = (x[1], int(x[2]))
    return R
U = rows([f'{EXT}/out/VAST_ID', f'{EXT}/out/VAST_ID']); N = rows([f'{EXT}/out/host_a', f'{EXT}/out/host_c'])
U2 = {}
for l in open('post/rows_U2.tsv'):
    t, st, n, how = l.rstrip('\n').split('\t'); U2[t] = (st, int(n), how)
how = collections.Counter(v[2] for v in U2.values())
T = [l.rstrip('\n').split('\t') for l in open('post/halters_ext2.tsv')][1:]
H = {x[0]: x for x in T}
allm = set(U) | set(U2) | set(N)
def st(t):
    for D in (U2, U, N):
        if t in D: return D[t][0]
c = collections.Counter('HALT' if t in H else ('OUT' if st(t) == 'OUT' else 'UNDEC') for t in allm)
hU = sum(1 for t, r in U.items() if r[0] == 'HALT'); hU2 = sum(1 for t, r in U2.items() if r[0] == 'HALT'); hN = sum(1 for t, r in N.items() if r[0] == 'HALT')
oU2 = sum(1 for r in U2.values() if r[0] == 'OUT')
new = [x for x in T if 'ext:U2' in x[6].split(',') and not ({'ext:U', 'ext:N'} & set(x[6].split(',')))]
n, k = len(U) + len(U2), hU + hU2
z = 1.96; p = k / n; d = 1 + z*z/n; cc = p + z*z/(2*n); h = z*math.sqrt(p*(1-p)/n + z*z/(4*n*n)); lo, hi = (cc-h)/d, (cc+h)/d
steps = [int(x[1]) for x in T]; stU = [r[1] for D in (U, U2) for r in D.values() if r[0] == 'HALT']
B = [(2**30, 2e9), (2e9, 4e9), (4e9, 8e9), (8e9, 2**34)]
cnt = lambda S: ', '.join(f'{sum(1 for s in S if a < s <= b):,}' for a, b in B)
ok = sum(1 for x in T if x[10] == 'ok'); known = sum(1 for x in T if x[14] == 'yes')
sig = max(int(x[2]) for x in T)
f = lambda v: f'{v:,}'
today = datetime.date.today().isoformat()
md = f"""## Long halters: `halters_ext.tsv` (2^30 < steps <= 2^34, sampled machines)

`halters_ext.tsv` lists {f(len(T))} more halting holdouts, found by a separate search that ran the same decider (`gpulin`)
up to 2^34 = 1.72e10 steps on samples of the machines the main scan left `UNKNOWN`
(table generated on {today}). Same columns as `halters.tsv`; `source` is `ext:U`, `ext:U2`, `ext:N` or several (see below).

- Searched: {f(len(allm))} distinct machines of the {f(NP)} `UNKNOWN` machines of the main scan, in three parts.
  Result: {f(c['HALT'])} halt, {f(c['UNDEC'])} stay undecided at 2^34 steps (or are proven non-halting, see part U2),
  {f(c['OUT'])} exceed the tape span limit (`OUT`).
  - Part U (`ext:U`): 163,840 machines drawn uniformly at random. {f(hU)} of them halt.
  - Part U2 (`ext:U2`, {today[:10]}): {f(len(U2))} machines drawn uniformly at random without replacement from the
    `UNKNOWN` machines not in part U (Python `random.Random('bb7-m2ext2-20261204').sample(sorted(UNKNOWN - U), 655360)`).
    Chi-square of the 10-character prefix counts: 198.7 on 187 degrees of freedom against `UNKNOWN - U`
    (p = 0.27), 197.7 on 187 for parts U and U2 together against `UNKNOWN` (p = 0.28).
    {f(how.get('sim', 0))} were run on the GPU; {f(how.get('reuseN', 0))} were already in part N and keep their part-N result;
    {f(how.get('S3', 0))} are proven non-halting by the bouncer stage S3 and count as non-halting without simulation.
    {f(hU2)} of them halt ({f(oU2)} `OUT`); {f(len(new))} of these halters are new (not in part N).
  - Part N (`ext:N`): {f(len(N))} machines that are **not** a uniform sample (921,600 in the table of 2026-12-04; the
    host_a part of N ran on until 2026-12-04 15:52 and added 61,440). Their shuffle used a degenerate random
    source, so they cluster in a few prefix ranges of the sorted list (chi-square of the prefix counts about 2.2e6 on
    187 degrees of freedom). {f(hN)} of them halt. These halters are valid, but part N is not used for the estimate below.
- Every halter was re-simulated by `tools/hcanon.c`: `step_check` is `ok` for {f(ok)} of {f(len(T))}.
  {f(known)} appear in the public halter lists or on the wiki (`known = yes`), checked as for `halters.tsv` below.
- They halt at {min(steps):.3g} to {max(steps):.3g} steps, with sigma up to {f(sig)}. By step range (1.07e9, 2e9], (2e9, 4e9],
  (4e9, 8e9], (8e9, 1.72e10]: {cnt(steps)}. In parts U and U2 alone: {cnt(stU)}.
- Halter rate in parts U and U2 together ({f(n)} machines, a uniform sample of `UNKNOWN`): {p*100:.3f}%
  (95% Wilson interval {lo*100:.3f}% to {hi*100:.3f}%). Extrapolated to all {f(NP)} `UNKNOWN` machines, about
  **{round(p*NP, -2):,.0f} ({round(lo*NP, -2):,.0f} to {round(hi*NP, -2):,.0f}) machines of the holdout list halt between 2^30 and 2^34 steps**.
  This is an estimate; only the {f(len(T))} machines in the table were actually found.
  (Part U was drawn from the main-scan `UNKNOWN` set before 20,715 re-run machines were added to it; a stratified
  estimate that accounts for this is in the summary and differs by far less than the interval width.)
- The counts grow with the step range, so many more halters probably remain beyond 2^34 steps.
- History: 2026-12-02: 831 halters, first 245,376 machines called uniform (wrong); 2026-12-04: 3,302 halters,
  estimate from part U only (about 43,300, 39,900 to 47,000); {today}: part U2 added, estimate from parts U and U2.
  Rows of the earlier tables are unchanged except `source`.
"""
open('post/README_halters_ext_draft.md', 'w').write(md); print(md)
