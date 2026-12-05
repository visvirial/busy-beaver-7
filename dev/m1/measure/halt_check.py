#!/usr/bin/env python3
"""halt_check.py TM STEPS: independent dict-free list-tape simulation; prints the step at which an undefined/halt transition is reached."""
import sys
tm, n = sys.argv[1], int(sys.argv[2])
rows = tm.split('_'); tr = []
for r in rows:
    e = []
    for b in (0, 1):
        t = r[3*b:3*b+3]
        e.append(None if t[0] == '-' or t[2] in 'Z-' else (int(t[0]), 1 if t[1] == 'R' else -1, ord(t[2]) - 65))
    tr.append(e)
W = 1 << 22; tape = bytearray(W); h = W // 2; q = 0
for i in range(n):
    t = tr[q][tape[h]]
    if t is None:
        print('HALT', tm, i + 1); sys.exit()   # i steps done, halting transition is step i+1
    tape[h] = t[0]; h += t[1]; q = t[2]
print('NOHALT', tm, n)
