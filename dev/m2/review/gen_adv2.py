#!/usr/bin/env python3
"""Adversarial inputs for the M2 gpulin review. usage: gen_adv2.py SEED OUTDIR
rnd    : uniformly random TMs with 2..7 states (some '---'), many fast cyclers/TCs/halts, short lines (padding)
counter: binary/ternary-counter-like machines (state+head repeat with tapes that differ far away -> C false-positive bait)
cycw   : cyclers whose loop sweeps a wide block (span crossing 64-bit word boundaries), plus one-transition mutants
weird  : malformed / edge lines (BADTM, comments, '-'-leading, 1-state, long junk)"""
import random, sys
rnd = random.Random(int(sys.argv[1])); od = sys.argv[2]
S = 'ABCDEFG'
def rtr(n, ph=0.0):
    if rnd.random() < ph: return '---'
    return rnd.choice('01') + rnd.choice('LR') + S[rnd.randrange(n)]
out = []
for i in range(60000):
    n = rnd.choice([2, 2, 3, 3, 4, 4, 5, 6, 7])
    ph = rnd.choice([0.0, 0.0, 0.05, 0.15])
    out.append('_'.join(rtr(n, ph) + rtr(n, ph) for _ in range(n)))
open(od + '/rnd.txt', 'w').write('\n'.join(out) + '\n')
# counters: known binary counter 1RB1LA_0LA0RB style + random extra states; and mutants of small counters
base = ['1RB1LA_1LA0RB', '1LA0RB_1RB1LA', '1RB0RA_1LC1RB_0RA1LC', '1RB1RA_0LC1RC_1LA0LB',
        '1RB0LB_1LA0RC_1RC1LA', '0RB1LA_1RA0LB']
out = []
for b in base:
    rows = b.split('_')
    for v in range(1500):
        r = [list(x) for x in rows]
        if v % 3:
            s, c = rnd.randrange(len(r)), rnd.randrange(2); r[s][3*c:3*c+3] = list(rtr(len(r)))
        extra = rnd.randrange(0, 8 - len(r))
        tm = ['' .join(x) for x in r] + [rtr(len(r) + extra) + rtr(len(r) + extra) for _ in range(extra)]
        out.append('_'.join(tm))
open(od + '/counter.txt', 'w').write('\n'.join(out) + '\n')
# wide-sweep cyclers: A sweeps right over 1s for w cells via a chain of states, bounces, sweeps back
out = []
for v in range(20000):
    n = 7
    # random machine biased to 'bouncer'-ish sweeps: state A,B move right over 1, C,D left
    rows = []
    for s in range(n):
        d = 'R' if s % 2 == 0 else 'L'
        a = rnd.choice('01') + (d if rnd.random() < 0.8 else rnd.choice('LR')) + S[rnd.randrange(n)]
        b = rnd.choice('01') + (d if rnd.random() < 0.8 else rnd.choice('LR')) + S[s if rnd.random() < 0.5 else rnd.randrange(n)]
        rows.append(a + b)
    out.append('_'.join(rows))
open(od + '/cycw.txt', 'w').write('\n'.join(out) + '\n')
w = ['# comment', '', '-', '---', '------', '1RB', '1RB1LA', '1RB1LA_', '1RB1LA__1LA1RB', '1RB1LA_1LA1RB_extra garbage',
     '1RB1LA\t1 2 3', '1RB1LA 1 2 3', '1RB1LA_1LA1RB\r', '1RA1RA', '0RA0LA', '1LA---', '---1RA', '1RH1RH', '1RZ---',
     '1RB1LB_1LA0LC_1RZ1LD_1RD0RA_1RA1RA_1RA1RA_1RA1RA_1RA1RA', '1RB1LB_1LA0LC_1RZ1LD_1RD0RA_------_------_------',
     '1Rb1LA', '1QB1LA', '2RA1LA', '1RA1L', '1RB1LA_1LA1R', '9RA0RA', '1RI0RA', '1R@0RA', '1RB1LA_1LA1RB' + 'x' * 600,
     '0' * 520, '1RB1LA_1LA1RB']
open(od + '/weird.txt', 'w').write('\n'.join(w) + '\n')
