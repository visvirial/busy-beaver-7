#!/usr/bin/env python3
"""Validate bpf against bouncer7 S2/S3 labels and estimate end-to-end saving.
usage: python3 validate.py  (paths fixed; run from anywhere)"""
import csv, sys, statistics as stt
P = '$WORK/tools_bb7/m3/gpu/proto/'
M = '$WORK/tools_bb7/m3/bouncer/measure/results/'
FULL = 12_389_845

def load_bpf(f):
    rows = {}
    with open(f) as fh:
        lines = [l for l in fh if not l.startswith('#')]
    for r in csv.DictReader(lines, delimiter='\t'):
        rows[r['tm']] = r
    return rows

def load_lab(f):
    return {r['tm']: r for r in csv.DictReader(open(f), delimiter='\t')}

def validate(setting, bpf_file, lab_file):
    B = load_bpf(bpf_file); L = load_lab(lab_file)
    assert set(B) == set(L), (len(B), len(L))
    n = len(L); mism = []; misses = []; closed_bad = 0
    dec = und = und_rej = dec_rej = 0
    cls_tab = {}
    for tm, l in L.items():
        b = B[tm]; c = int(b['candidates'])
        if 'cand_forward' in b and int(b['cand_forward']) != c: closed_bad += 1
        same = b['records'] == l['records'] and b['sim_steps'] == l['sim_steps']
        if l['result'] == 'DECIDED':
            dec += 1
            same = same and c >= int(l['candidates']) > 0
            if c == 0: misses.append(tm); dec_rej += 1
        else:
            und += 1
            same = same and c == int(l['candidates']) and b['reason'] == l['reason']
            if c == 0: und_rej += 1
        if not same: mism.append((tm, l['result'], l['reason'], l['records'], l['sim_steps'], l['candidates'], b['reason'], b['records'], b['sim_steps'], c))
        k = l['class']; t = cls_tab.setdefault(k, [0, 0, 0])
        t[0] += 1; t[1] += (c == 0); t[2] += l['result'] == 'DECIDED'
    print(f'## {setting}: {bpf_file.split("/")[-1]} vs {lab_file.split("/")[-1]}')
    print(f'machines {n}; field mismatches (records/sim_steps/reason/candidates) {len(mism)}; closed-form vs forward count mismatches {closed_bad}')
    for m in mism[:20]: print('  MISMATCH', m)
    print(f'DECIDED {dec}: kept (cand>0) {dec-dec_rej} -> recall {(dec-dec_rej)/dec*100:.2f}%  misses {misses}')
    print(f'UNDECIDED {und}: rejected (cand=0) {und_rej} = {und_rej/und*100:.2f}% of undecided, {und_rej/n*100:.2f}% of all')
    print('class n rejected% decided')
    for k in sorted(cls_tab): t = cls_tab[k]; print(f'  {k:8s} {t[0]:6d} {t[1]/t[0]*100:6.1f} {t[2]}')
    ts = [float(B[t]['t_sim']) for t in B]; te = [float(B[t]['t_enum']) for t in B]
    st = sum(int(B[t]['sim_steps']) for t in B)
    print(f'bpf time/machine: sim mean {stt.mean(ts)*1e3:.2f} ms, enum mean {stt.mean(te)*1e3:.2f} ms (max {max(te):.3f} s), '
          f'{sum(ts)/st*1e9:.3f} ns/step; full list {(sum(ts)+sum(te))/n*FULL/3600:.0f} core-h')
    if 't_forward' in B[next(iter(B))]:
        tf = [float(B[t]['t_forward']) for t in B]
        print(f'  (literal forward find_progressions port: mean {stt.mean(tf)*1e3:.2f} ms)')
    lt = [float(L[t]['time_s']) for t in L]
    rej_t = sum(float(L[t]['time_s']) for t in L if int(B[t]['candidates']) == 0)
    print(f'bouncer7 (orig) time share of rejected machines: {rej_t/sum(lt)*100:.1f}% ; bouncer7 mean {stt.mean(lt):.3f} s/machine')
    print()
    return B, L

B3, L3 = validate('S3 (1e8)', P + 'val/S3_check.tsv', M + 'S3_all.tsv')
B2, L2 = validate('S2 (1e7)', P + 'val/S2_check.tsv', M + 'S2_all.tsv')

# nomacro / --first consistency
import os
if os.path.exists(P + 'val/S2_nomacro.tsv'):
    N = load_bpf(P + 'val/S2_nomacro.tsv')
    bad = sum(1 for t in N if [N[t][k] for k in ('reason','records','sim_steps','candidates')] != [B2[t][k] for k in ('reason','records','sim_steps','candidates')])
    ts = sum(float(N[t]['t_sim']) for t in N); st = sum(int(N[t]['sim_steps']) for t in N)
    print(f'S2 --nomacro vs macro: {bad} differing rows; plain sim {ts/st*1e9:.3f} ns/step')
if os.path.exists(P + 'val/S3_first.tsv'):
    F = load_bpf(P + 'val/S3_first.tsv')
    bad = sum(1 for t in F if (int(F[t]['candidates']) > 0) != (int(B3[t]['candidates']) > 0))
    te = [float(F[t]['t_enum']) for t in F]; ts = [float(F[t]['t_sim']) for t in F]
    print(f'S3 --first: {bad} differing keep/reject decisions; time/machine sim {stt.mean(ts)*1e3:.2f} ms + enum {stt.mean(te)*1e3:.2f} ms '
          f'-> full list {(sum(ts)+sum(te))/len(F)*FULL/3600:.0f} core-h (host_c)')

# End-to-end saving with the split-patched bouncer7 (mapping/clean_S3.tsv, 400-machine sample, host_c)
print('\n## End-to-end (S3, full list 12.39M), CPU core-h on host_c-equivalent')
def load_tsv(f):
    lines = [l for l in open(f) if not l.startswith('#')]
    return list(csv.DictReader(lines, delimiter='\t'))
C = load_tsv('$WORK/tools_bb7/m3/gpu/mapping/clean_S3.tsv')
tot = sum(float(r['time_s']) for r in C)
keep = sum(float(r['time_s']) for r in C if int(B3[r['tm']]['candidates']) > 0)
nkeep = sum(1 for r in C if int(B3[r['tm']]['candidates']) > 0)
orig_all = sum(float(l['time_s']) for l in L3.values())
orig_keep = sum(float(L3[t]['time_s']) for t in L3 if int(B3[t]['candidates']) > 0)
pf = (sum(float(B3[t]['t_sim']) + float(B3[t]['t_enum']) for t in B3)) / len(B3) * FULL / 3600
if os.path.exists(P + 'val/S3_first.tsv'):
    pf = sum(float(F[t]['t_sim']) + float(F[t]['t_enum']) for t in F) / len(F) * FULL / 3600
base_orig = orig_all / len(L3) * FULL / 3600
base_patch = 1340.0
print(f'sample400: survivors {nkeep}/400, patched-time share of survivors {keep/tot*100:.1f}%')
print(f'A  orig bouncer7 all                 : {base_orig:7.0f}')
print(f'A+ bpf + orig bouncer7 on survivors  : {pf:7.0f} + {base_orig*orig_keep/orig_all:7.0f} = {pf+base_orig*orig_keep/orig_all:7.0f}')
print(f'B  patched bouncer7 all              : {base_patch:7.0f}')
print(f'B+ bpf + patched on survivors        : {pf:7.0f} + {base_patch*keep/tot:7.0f} = {pf+base_patch*keep/tot:7.0f}  (saving {base_patch-pf-base_patch*keep/tot:.0f} core-h = {(1-(pf+base_patch*keep/tot)/base_patch)*100:.1f}%)')
print(f'   survivor machines (full list)     : {sum(1 for t in B3 if int(B3[t]["candidates"])>0)/len(B3)*FULL/1e6:.2f} M')
