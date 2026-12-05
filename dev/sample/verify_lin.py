#!/usr/bin/env python3
"""Independent re-check of bb7sim LIN results (Lin recurrence) with a dict-tape simulator.
usage: verify_lin.py results.tsv  -> prints OK/BAD per LIN line and a summary."""
import sys


def parse(tm):
    rows = tm.split('_')
    return [[rows[s][3 * b:3 * b + 3] for b in (0, 1)] for s in range(len(rows))]


def check(tm, pre, per, shift):
    tr = parse(tm)
    tape, h, q = {}, 0, 0

    def step():
        nonlocal h, q
        t = tr[q][tape.get(h, 0)]
        if t[2] in 'Z-' or t[0] == '-':
            return False
        tape[h] = int(t[0])
        h += 1 if t[1] == 'R' else -1
        q = ord(t[2]) - 65
        return True

    for _ in range(pre):
        if not step():
            return False
    s_tape, s_h, s_q = dict(tape), h, q
    lo = hi = h
    for _ in range(per):
        if not step():
            return False
        lo, hi = min(lo, h), max(hi, h)
    d = h - s_h
    if q != s_q or d != shift:
        return False
    keys = set(s_tape) | set(tape)
    if not keys:
        return True
    L, R = min(min(keys), lo), max(max(keys), hi)
    if d > 0:   # compare [lo, inf) of snapshot with [lo+d, inf) now
        return all(s_tape.get(x, 0) == tape.get(x + d, 0) for x in range(lo, R + 1))
    if d < 0:   # compare (-inf, hi] of snapshot with (-inf, hi+d] now
        return all(s_tape.get(x, 0) == tape.get(x + d, 0) for x in range(L + d - 1, hi + 1))
    return all(s_tape.get(x, 0) == tape.get(x, 0) for x in range(lo, hi + 1))


ok = bad = 0
for ln in open(sys.argv[1]):
    f = ln.rstrip('\n').split('\t')
    if len(f) < 7 or f[1] != 'LIN':
        continue
    r = check(f[0], int(f[4]), int(f[5]), int(f[6]))
    ok += r
    bad += not r
    if not r:
        print('BAD', f[0], f[3:7])
print('verified_ok', ok, 'bad', bad)
