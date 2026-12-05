#!/usr/bin/env python3
"""Debug helper: print record tapes (beaver RecordDetect semantics) at given record indices.
usage: dump_records.py TM maxsteps idx1 idx2 ..."""
import sys
tm, T = sys.argv[1], int(float(sys.argv[2])); want = set(map(int, sys.argv[3:]))
g = tm.split('_'); tr = {}
for i, s in enumerate(g):
    for r in (0, 1):
        c = s[3*r:3*r+3]
        tr[(i, r)] = None if c[2] in '-ZH' else (int(c[0]), 1 if c[1]=='R' else -1, ord(c[2])-65)
N = 1 << 16; tape = bytearray(N); pos = N//2; q = 0; L = R = pos; n = 0
for t in range(1, T+1):
    a = tr[(q, tape[pos])]
    if a is None: print("halt"); break
    tape[pos] = a[0]; pos += a[1]; q = a[2]
    if pos > R or pos < L:
        if n in want:
            d = 'R' if pos > R else 'L'
            print(n, t, d, "ABCDEFG"[q], "".join(map(str,tape[L:R+1])))
        n += 1
        R = max(R, pos); L = min(L, pos)
        if n > max(want): break
