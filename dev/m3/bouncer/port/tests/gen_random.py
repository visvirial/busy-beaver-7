#!/usr/bin/env python3
"""Random n-state 2-symbol TMs (A0 = 1RB, exactly `halts` undefined transitions) for
known-answer comparison between upstream beaver and the port. usage: gen_random.py n count seed [halts]"""
import random, sys
n, count, seed = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
halts = int(sys.argv[4]) if len(sys.argv) > 4 else 1
rng = random.Random(seed)
S = "ABCDEFG"[:n]
seen = set()
while len(seen) < count:
    t = ["1RB"] + [f"{rng.choice('01')}{rng.choice('LR')}{rng.choice(S)}" for _ in range(2*n-1)]
    for i in rng.sample(range(1, 2*n), halts):
        t[i] = "---"
    tm = "_".join(t[2*i]+t[2*i+1] for i in range(n))
    if tm not in seen:
        seen.add(tm); print(tm)
