#!/usr/bin/env python3
"""Adversarial test TMs for the gpulin review. usage: gen_adv.py SEED OUTDIR
haltext : halting mutants (mut20k HALT, >= 100 steps) with every '---' replaced by a random transition
          (long pre-period, then cycler / TC / anything)
champ   : BB3/BB4/BB5 champions with the halt replaced by a jump into fresh random states (long pre-period,
          TC that starts late from a big messy tape; escapes left over the old tape etc.)
tcmut   : one-transition mutants of the 410 sample TCs (machines that almost repeat)
longpre : the two sample machines halting near 3.1e8 with the halt replaced by each of the 28 transitions"""
import random, sys, os
rnd = random.Random(int(sys.argv[1])); od = sys.argv[2]
S = 'ABCDEFG'
def rtr(n): return rnd.choice('01') + rnd.choice('LR') + S[rnd.randrange(n)]
def pad(rows): rows = rows + ['------'] * (7 - len(rows)); return '_'.join(rows)
G = '$SYNC/tools_bb7/m1/'
halt = [l.split('\t') for l in open(G + 'gpulin/results/mut20k_gpu.tsv')]
halt = [l[0] for l in halt if l[1] == 'HALT' and int(l[2]) >= 100]
rnd.shuffle(halt)
out = []
for tm in halt[:1500]:
    for v in range(8):
        rows = tm.split('_')
        rows = [''.join(rtr(7) if r[3*b:3*b+3] == '---' else r[3*b:3*b+3] for b in range(2)) for r in rows]
        out.append('_'.join(rows))
open(od + '/haltext.txt', 'w').write('\n'.join(out) + '\n')
champs = [('1RB1RZ_1LB0RC_1LC1LA', 3), ('1RB1LB_1LA0LC_1RZ1LD_1RD0RA', 4), ('1RB1LC_1RC1RB_1RD0LE_1LA1LD_1RZ0LA', 5)]
out = []
for tm, n in champs:
    for v in range(300 if n < 5 else 500):
        rows = tm.split('_')
        rows = [r.replace('1RZ', rnd.choice('01') + rnd.choice('LR') + S[rnd.randrange(n, 7)]) for r in rows]
        rows += [rtr(7) + rtr(7) for _ in range(7 - n)]
        out.append('_'.join(rows))
open(od + '/champ.txt', 'w').write('\n'.join(out) + '\n')
tcs = [l.split('\t')[0] for l in open(G + 'measure/tc_all.tsv') if not l.startswith('#')]
out = []
for tm in tcs:
    for v in range(20):
        rows = [list(r) for r in tm.split('_')]
        s, b = rnd.randrange(7), rnd.randrange(2)
        rows[s][3*b:3*b+3] = list(rtr(7))
        out.append('_'.join(''.join(r) for r in rows))
open(od + '/tcmut.txt', 'w').write('\n'.join(out) + '\n')
out = []
for tm in ['1RB1RD_0RC1RG_0RD0RE_1LE0RA_1LC1LF_0LE1RA_1LF---', '1RB0LB_1LC0LE_0LF1LD_1RA1LG_1RF0RD_1RD---_0LA1RE']:
    for w in '01':
        for d in 'LR':
            for s in S:
                out.append(tm.replace('---', w + d + s))
open(od + '/longpre.txt', 'w').write('\n'.join(out) + '\n')
