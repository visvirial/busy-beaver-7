# build per-row boundary tests from a baseline tsv: Halted/OutOfSpace rows at T -> limits T-1, T, T+1
import sys
tsv,space=sys.argv[1],sys.argv[2]
for l in open(tsv):
    if l.startswith('#') or l.startswith('tm\t'): continue
    f=l.rstrip('\n').split('\t')
    if f[7] in ('Halted','OutOfSpace') and f[16].isdigit():
        T=int(f[16])
        for t in (T-1,T,T+1):
            if t>0: print(f[0],t,space)
