#!/usr/bin/env python3
# analyze_id.py STAGE: join runs/idN.prof (prof build stderr) with sets/idN.meta (production rows); print per-stratum
# new/old time, cycle share, and the estimated production composition of the round-1 version.
import sys, collections, os, gzip, math
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
st = sys.argv[1]
meta = [l.rstrip('\n').split('\t') for l in open(f'{D}/sets/id{st}.meta')]
prof = [l.rstrip('\n').split('\t') for l in open(f'{D}/runs/id{st}.prof') if l.startswith('PROF')]
F = 'tm t_sim t_enum t_split t_cycle n_cycle cyc_steps fast_steps slow_sym n_shift shift_steps shift_cells cyc_err_limit max_tape t_tot'.split()
rows = []
for m, p in zip(meta, prof):
    assert m[2] == p[1], (m[2], p[1])
    d = dict(zip(F, p[1:]))
    for k in F[1:]: d[k] = float(d[k])
    d['kind'] = m[0]; d['old'] = float(m[21]); d['res'] = m[3][0]; d['split_ok'] = int(m[20])
    rows.append(d)
print(f'id{st}: {len(rows)} machines done')
def summ(name, rs):
    if not rs: return
    T = sum(r['t_tot'] for r in rs); O = sum(r['old'] for r in rs)
    c = sum(r['t_cycle'] for r in rs)
    ph = {k: sum(r[k] for r in rs) / T for k in ('t_sim', 't_enum', 't_split', 't_cycle')} if T else {}
    print(f'  {name:14s} n={len(rs):4d} old={O:9.1f}s new={T:8.1f}s new/old={T/O if O else 0:.3f}  ' +
          ' '.join(f'{k[2:]}={v*100:.0f}%' for k, v in ph.items()) +
          f'  cyc_steps={sum(r["cyc_steps"] for r in rs):.3g} fast={sum(r["fast_steps"] for r in rs):.3g} slowsym={sum(r["slow_sym"] for r in rs):.3g}'
          f' shifts={sum(r["n_shift"] for r in rs):.3g} shiftst={sum(r["shift_steps"] for r in rs):.3g} cells={sum(r["shift_cells"] for r in rs):.3g} lim={sum(r["cyc_err_limit"] for r in rs):.0f}')
summ('all', rows)
for k in sorted(set(r['kind'] for r in rs) if (rs := rows) else []):
    summ(k, [r for r in rows if r['kind'] == k])
cyc = [r for r in rows if r['t_tot'] > 0 and r['t_cycle'] / r['t_tot'] >= 0.5]
summ('cyc>=50%', cyc)
summ('cyc<50%', [r for r in rows if not (r['t_tot'] > 0 and r['t_cycle'] / r['t_tot'] >= 0.5)])
uni = [r for r in rows if r['kind'] == 'uniform']
if uni:
    T = sum(r['t_tot'] for r in uni)
    print(f'  uniform: cycle-dominated machines {sum(1 for r in uni if r in cyc)}/{len(uni)}, their share of new time {sum(r["t_tot"] for r in uni if r in cyc)/T*100:.1f}%, cycle share {sum(r["t_cycle"] for r in uni)/T*100:.1f}%')
# by split_ok bucket: relation new time vs old
b = collections.defaultdict(list)
for r in rows: b[(r['res'], 0 if r['split_ok'] == 0 else int(math.log10(r['split_ok'])) + 1)].append(r)
for k in sorted(b): summ(str(k), b[k])
