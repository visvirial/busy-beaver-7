#!/usr/bin/env python3
"""classify.py sim20k.tsv ext758.tsv -> writes classes20k.tsv (tm class) and rest.txt (machines not in ext758)"""
import sys, math
sys.argv += []
def cls(r):
    sp=[int(x) for x in r[7:12]]; s4,s5,s6,s7,s8=sp
    if s8==s7==s6: return 'bounded'
    a67=math.log10(s7/s6); a78=math.log10(s8/s7); a68=(a67+a78)/2
    if abs(a67-a78)>0.25: return 'irregular'
    if a68<0.15: return 'log'
    if a68<0.4: return 'subsqrt'
    if a68<0.6: return 'sqrt'
    if a68<0.85: return 'mid'
    return 'linear'
ext={l.split('\t')[0] for l in open(sys.argv[2])}
with open('classes20k.tsv','w') as fc, open('rest.txt','w') as fr:
    for l in open(sys.argv[1]):
        r=l.rstrip('\n').split('\t'); c=cls(r)
        fc.write(f'{r[0]}\t{c}\t{int(r[0] in ext)}\n')
        if r[0] not in ext: fr.write(r[0]+'\n')
