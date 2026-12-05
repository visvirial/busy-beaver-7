#!/usr/bin/env python3
# Draw the uniform sample used here: python3 -I sample.py holdouts_A_main.txt > sample20k.txt
# (holdouts_A_main.txt = sorted reconstructed list from fetch/recon2.py, sha256 c898e9e1...9e34, 12,651,915 lines)
import random, sys
L = open(sys.argv[1]).read().split()
assert len(L) == len(set(L))
S = random.Random(20261129).sample(L, 20000)
sys.stdout.write("\n".join(S) + "\n")
