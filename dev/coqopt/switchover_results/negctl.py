#!/usr/bin/env python3
"""negative controls through the whole pipeline: mutate certs/ -> gen_bitpack.py -> build.sh (check_sources,
coqc, check_log). usage: negctl.py REPO OUT.tsv"""
import os, shutil, subprocess, sys
R, OUT = sys.argv[1], sys.argv[2]
C = os.path.join(R, 'certs'); P = os.path.join(R, 'certs.pristine')
if not os.path.exists(P):
    shutil.copytree(C, P)
HALTER = '1RB0LE_1LC1RF_0RB1RD_1LE1LD_0LB0LC_0RG1RA_---1RA'   # halters.tsv: halts after 184,913,142 steps

def rows(shard):
    return [l.rstrip('\n').split('\t') for l in open(os.path.join(P, shard + '.tsv')) if not l.startswith('tm\t')]

b126 = rows('b126')
tcA = min((r for r in b126 if r[1] == 'TC' and int(r[3]) > 4096), key=lambda r: int(r[7]))
tcB = min((r for r in b126 if r[1] == 'TC' and int(r[3]) <= 4096), key=lambda r: int(r[7]))
tcC = min((r for r in b126 if r[1] == 'TC' and int(r[3]) > 100000), key=lambda r: int(r[7]))
cy = [r for r in rows('b011') if r[1] == 'CYCLER' and int(r[3]) <= 4096][0]

def mut(r, **kw):
    x = list(r); idx = dict(tm=0, kind=1, p=3, d=4, T=7, n0=8)
    for k, v in kw.items():
        x[idx[k]] = str(v)
    return x

def tm_of(x): return x[0]
# (name, shard, original row, mutated row, expected stage)
CTL = [
 ('T_small', 'b126', tcA, mut(tcA, T=1000), 'coq'),
 ('P_plus1', 'b126', tcA, mut(tcA, p=int(tcA[3]) + 1), 'coq'),
 ('P_minus1_bigP', 'b126', tcC, mut(tcC, p=int(tcC[3]) - 1), 'coq'),
 ('d_signflip_smallP', 'b126', tcB, mut(tcB, d=-int(tcB[4])), 'coq'),
 ('d_plus1_smallP', 'b126', tcB, mut(tcB, d=int(tcB[4]) + (1 if int(tcB[4]) > 0 else -1)), 'coq'),
 ('halter_TC_hints', 'b126', tcA, mut(tcA, tm=HALTER), 'coq'),
 ('halter_past_halt', 'b126', tcA, mut(tcA, tm=HALTER, T=200000000, p=5000), 'coq'),
 ('cycler_n0_1', 'b011', cy, mut(cy, n0=1), 'coq'),
 ('cycler_T_small', 'b011', cy, mut(cy, T=1000), 'coq'),
 ('kind_cycler_with_d', 'b126', tcA, mut(tcA, kind='CYCLER', n0=int(tcA[3]) + 1), 'gen'),
 ('malformed_tm', 'b126', tcA, mut(tcA, tm=tcA[0][:-1] + 'H'), 'gen'),
]

def reset():
    shutil.rmtree(C); shutil.copytree(P, C)
    subprocess.run(['python3', 'scripts/gen_bitpack.py'], cwd=R, check=True, capture_output=True)

def run(cmd):
    p = subprocess.run(cmd, cwd=R, capture_output=True, text=True)
    return p.returncode, (p.stdout + p.stderr)

res = []
for name, shard, orig, new, stage in CTL:
    reset()
    f = os.path.join(C, shard + '.tsv')
    txt = open(f).read()
    line = '\t'.join(orig[:9]) + '\t'
    assert txt.count(line) == 1, name
    txt = txt.replace(line, '\t'.join(new[:9]) + '\t')
    open(f, 'w').write(txt)
    rc, out = run(['python3', 'scripts/gen_bitpack.py'])
    if rc != 0:
        res.append((name, stage, 'gen_bitpack REJECTED', out.strip().split('\n')[0][:150])); print(res[-1], flush=True); continue
    fl = [l.split('\t') for l in open(f) if l.startswith(new[0] + '\t')][0][9]
    rc, out = run(['scripts/build.sh', '-j', '1', '--reuse-lib', 'coq/proofs/%s.v' % fl])
    summ = [l for l in out.split('\n') if l.startswith(fl)]
    log = open(os.path.join(R, '_build/logs/%s.log' % fl)).read()
    shutil.copy(os.path.join(R, '_build/logs/%s.log' % fl), OUT + '.' + name + '.log')
    err = ' '.join(log[log.find('Error:'):].split()[:40]) if 'Error:' in log else 'no Error'
    hit = ('mutated lemma' if new[0] in err else 'OTHER lemma') if 'Error:' in log else '-'
    res.append((name, stage, 'build.sh exit %d' % rc, (summ[0] if summ else out.strip().split('\n')[-1])[:120], hit, err[:300]))
    print(res[-1], flush=True)
# source-level controls on the pristine rendering
reset()
v = os.path.join(R, 'coq/proofs/b126/b126_B0001.v'); s0 = open(v).read()
open(v, 'w').write(s0.replace('%N ', '1%N ', 1))
rc, out = run(['python3', 'scripts/check_sources.py', '.']); res.append(('edited_proof_hint', 'src', 'check_sources exit %d' % rc, out.split('\n')[-2][:150]))
open(v, 'w').write(s0.replace('Require Import NArith.\n', 'Require Import NArith.\nDefinition c0 := 0.\n'))
rc, out = run(['python3', 'scripts/check_sources.py', '.']); res.append(('injected_definition', 'src', 'check_sources exit %d' % rc, out.split('\n')[-2][:150]))
open(os.path.join(R, 'fake.log'), 'w').write('EXIT 0\n')
rc, out = run(['python3', 'scripts/check_log.py', v, 'fake.log']); res.append(('injected_definition', 'log', 'check_log exit %d' % rc, ' | '.join(out.split('\n')[:3])[:250]))
open(v, 'w').write(s0)
f = os.path.join(C, 'b126.tsv'); t = open(f).read(); open(f, 'w').write(t.replace('\tnh_1\n', '\tnh_2\n', 1))
rc, out = run(['python3', 'scripts/check_sources.py', '.']); res.append(('certs_lemma_column', 'src', 'check_sources exit %d' % rc, out.split('\n')[-2][:150]))
reset()
os.remove(os.path.join(R, 'fake.log'))
rc, out = run(['python3', 'scripts/check_sources.py', '.']); res.append(('pristine', 'src', 'check_sources exit %d' % rc, out.split('\n')[0][:150]))
with open(OUT, 'w') as g:
    for r in res:
        g.write('\t'.join(r) + '\n')
for r in res[-5:]:
    print(r)
