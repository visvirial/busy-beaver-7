#!/usr/bin/env python3
"""Synthetic test TMs for gpulin. usage: gensyn.py SEED N > tms.txt
Mix: (1) uniformly random tables with 2..7 states (halt entries with prob 1/(2n)), (2) one-transition
mutants of given holdouts (file in argv[3], optional), (3) known machines (BB2..BB5 champions, simple
cyclers / translated cyclers / blank escapes)."""
import random, sys
rnd = random.Random(int(sys.argv[1])); N = int(sys.argv[2])
hold = [l.split()[0] for l in open(sys.argv[3])] if len(sys.argv) > 3 else []
S = 'ABCDEFG'
known = ['1RB1LB_1LA1RZ', '1RB1RZ_1LB0RC_1LC1LA', '1RB1LC_1RC1RB_1RD0LE_1LA1LD_1RZ0LA',
         '1RB1LB_1LA0LC_1RZ1LD_1RD0RA', '1RA1RA', '1LA1LA', '0RA0RA', '1RB0LA_0LA1RB', '1RB1LB_0LA0RB',
         '1RB0RA_1LA0LB', '0RB1LA_1LA0RA', '1RB---_0LC0RC_1LA0RB', '1RB1LA_0LB1RA', '1RB0LB_1LA0RA']
def pad(tm):
    r = tm.split('_'); r += ['------'] * (7 - len(r)); return '_'.join(r)
out = [pad(k) for k in known]
def rtm(n):
    rows = []
    for s in range(n):
        row = ''
        for b in range(2):
            if rnd.random() < 1.0 / (2 * n): row += '---'
            else: row += rnd.choice('01') + rnd.choice('LR') + S[rnd.randrange(n)]
        rows.append(row)
    return pad('_'.join(rows))
while len(out) < N:
    if hold and rnd.random() < 0.5:
        rows = [list(hold[rnd.randrange(len(hold))].split('_')[s]) for s in range(7)]
        s, b = rnd.randrange(7), rnd.randrange(2)
        rows[s][3*b:3*b+3] = list(rnd.choice('01') + rnd.choice('LR') + S[rnd.randrange(7)]) if rnd.random() < 0.9 else list('---')
        out.append('_'.join(''.join(r) for r in rows))
    else:
        out.append(rtm(rnd.choice([2, 3, 4, 5, 6, 7, 7, 7])))
print('\n'.join(out))
