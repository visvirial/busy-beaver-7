#!/usr/bin/env python3
"""balance.py: cut the running hosts' lists and assign the tails + reserve to new hosts so all finish together.
Rates in reference(est) core-h per wall hour: running hosts from their own done files (J * est/actual),
new hosts from the mean est/actual of the Akash hosts. Writes bal/cut.tsv and bal/list_<new>.txt."""
import datetime as dt, sys, os
W = os.path.expanduser('$TMPWORK/s4verify')
J = dict(host_b=26, host_a=14, ak4=56, akash1=14, ak5=15, ak6=15, ak7=15)
NEW = [l.split() for l in sys.argv[1:]]          # name:slots:start_HHMM (JST, today)
est = {}
for l in open(f'{W}/est.tsv'):
    f, e = l.rstrip('\n').split('\t'); est[f] = int(e) / 3.6e6
def nm(p): return p.strip().replace('_build/bouncers/', '').replace('.v', '').replace('bouncers/', '')
JST = dt.timezone(dt.timedelta(hours=9))
now = dt.datetime.now(JST)
run = {}; ratios = []
for h in J:
    lst = [nm(l) for l in open(f'{W}/snap/list_{h}.txt')]
    done = {}; started = set()
    for l in open(f'{W}/bal/{h}.txt'):
        if l.startswith('S '):
            p = l[2:].split('\t'); done[nm(p[0])] = int(p[2])
        elif l.startswith('L '):
            started.add(nm(l[2:]))
    idx = max(lst.index(f) for f in started) + 1
    assert all(f in started for f in lst[:idx - 40]), h      # started is (almost) a prefix
    se = sum(est[f] for f in done); sa = sum(done.values()) / 3600
    ratio = sa / se; ratios.append((h, ratio))
    run[h] = dict(lst=lst, idx=idx, rate=J[h] / ratio)
ak = [r for h, r in ratios if h.startswith('ak')]
mratio = sum(ak) / len(ak)
new = []
for name, slots, hhmm in [x[0].split(':') for x in NEW]:
    st = now.replace(hour=int(hhmm[:2]), minute=int(hhmm[2:]), second=0)
    new.append(dict(name=name, rate=int(slots) / mratio, start=max(st, now)))
reserve = [nm(l) for l in open(f'{W}/snap/list_reserve.txt')]
total = sum(est[f] for h in run for f in run[h]['lst'][run[h]['idx']:]) + sum(est[f] for f in reserve)
def cap(T):
    c = sum(r['rate'] * max(0, (T - now).total_seconds() / 3600) for r in run.values())
    return c + sum(n['rate'] * max(0, (T - n['start']).total_seconds() / 3600) for n in new)
lo, hi = now, now + dt.timedelta(hours=48)
for _ in range(60):
    mid = lo + (hi - lo) / 2
    if cap(mid) >= total: hi = mid
    else: lo = mid
T = hi
pool = list(reserve); out = open(f'{W}/bal/cut.tsv', 'w')
print(f'now {now:%H:%M}  remaining {total:.1f} est-core-h  akash mean actual/est {mratio:.2f}  target finish {T:%H:%M} JST')
for h, r in run.items():
    budget = r['rate'] * (T - now).total_seconds() / 3600; k = r['idx']; acc = 0
    while k < len(r['lst']) and acc + est[r['lst'][k]] <= budget:
        acc += est[r['lst'][k]]; k += 1
    pool += r['lst'][k:]
    out.write(f'{h}\t{k}\t{len(r["lst"])}\n')
    print(f'  {h:7s} rate {r["rate"]:5.1f}/h  started {r["idx"]:5d}  cut at {k:5d}/{len(r["lst"])}  moves {len(r["lst"]) - k:5d} files')
out.close()
capn = {n['name']: n['rate'] * (T - n['start']).total_seconds() / 3600 for n in new}
load = {n: 0.0 for n in capn}; lists = {n: [] for n in capn}
for f in sorted(pool, key=lambda f: -est[f]):
    n = min(load, key=lambda n: (load[n] + est[f]) / capn[n]); load[n] += est[f]; lists[n].append(f)
for n in capn:
    with open(f'{W}/bal/list_{n}.txt', 'w') as fh:
        fh.write(''.join(f'_build/bouncers/{f}.v\n' for f in sorted(lists[n])))
    print(f'  {n:7s} rate {[x["rate"] for x in new if x["name"]==n][0]:5.1f}/h  start {[x["start"] for x in new if x["name"]==n][0]:%H:%M}  files {len(lists[n]):5d}  {load[n]:6.1f} est-core-h')
print('pool', len(pool), 'files')
