#!/usr/bin/env python3
"""ext2.py: driver + guard for the M2-ext2 search (uniform sample U2) on the Vast 4090s labelled m2ext2 and host_a2.

state.json: inst -> {file, st}. Every POLL s: copy new finished chunks (Vast: out/<id>/, host_a: out/host_a2/), check
gpulin.rc. When an instance's gpulin finished: collect, copy logs, destroy at once. Guard: destroy every m2ext2 instance
(after a last collect) when the estimated spend sum(dph_total * (now - start_date)) >= COST_CAP or at HARD_STOP, or on
touch STOP. Only instance ids in state.json are ever touched. Status: STATUS.md, log: logs/ext2.log. DONE when finished.
"""
import os, time, json, subprocess, glob

HERE = os.path.dirname(os.path.abspath(__file__)); os.chdir(HERE)
KB = '$SCRATCH/bb7m2/ext/host_a2'
HARD_STOP = time.mktime(time.strptime('2026-12-06 06:00:00', '%Y-%m-%d %H:%M:%S'))
COST_CAP = float(os.environ["COST_CAP"]); POLL = 120  # spending cap in USD, set by the operator
# vastai >= 1.11 reads ~/.config/vastai/vast_api_key; the key lives in ~/.config/vastai/api_key -> pass it by env (never printed)
_KF = os.path.expanduser('~/.config/vastai/api_key')
if 'VAST_API_KEY' not in os.environ and not os.path.exists(os.path.expanduser('~/.config/vastai/vast_api_key')) and os.path.exists(_KF):
    os.environ['VAST_API_KEY'] = open(_KF).read().strip()

def log(*a):
    open(os.path.join(HERE, 'logs', 'ext2.log'), 'a').write(time.strftime('%F %T ') + ' '.join(map(str, a)) + '\n')

def sh(cmd, timeout=600):
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 124, '', 'timeout'

def load(): return json.load(open('state.json'))
def save(s): json.dump(s, open('state.json.tmp', 'w'), indent=1); os.replace('state.json.tmp', 'state.json')

def vast():
    rc, o, e = sh('vastai show instances --raw', 120)
    try: return {str(x['id']): x for x in json.loads(o) if x.get('label') == 'm2ext2'}
    except Exception: return None

def collect(s, i):
    """copy new chunks; return gpulin rc string ('-' if still running) or None if unreachable"""
    I = s['inst'][i]; d = os.path.join(HERE, 'out', i); os.makedirs(d, exist_ok=True)
    if i == 'host_a2':
        q = lambda c: f"ssh -n host_a 'cd {KB} && {c}'"; base = KB
    else:
        q = lambda c: f"./vssh.sh {i} -n 'cd /root/ext && {c}'"; base = '/root/ext'
    rc, o, e = sh(q("ls chunks | grep -v tmp; echo RC $(cat gpulin.rc 2>/dev/null || echo -); grep launches gpulin.log | tail -1"), 120)
    if rc or 'RC ' not in o: I['unreach'] = I.get('unreach', 0) + 1; log(i, 'unreachable', I['unreach']); save(s); return None
    I['unreach'] = 0
    names = [l for l in o.split() if l.startswith('chunk_') and l.endswith('.tsv')]
    for n in names:
        if n in I['got']: continue
        dst = os.path.join(d, n)
        rc2, o2, e2 = sh(q(f"cat chunks/{n}") + f" > {dst}.part && mv {dst}.part {dst}", 600)
        if rc2 == 0:
            I['got'].append(n); L = [l.split('\t') for l in open(dst)]
            log(i, 'got', n, 'rows', len(L), 'HALT', sum(1 for x in L if x[1] == 'HALT'))
    after = o.split('RC ')[1].split('\n')
    I['rc'] = after[0].strip(); I['last'] = after[1].strip()[:160] if len(after) > 1 else ''; I['t_last'] = time.time()
    save(s); return I['rc']

def finish(s, i, why):
    I = s['inst'][i]
    collect(s, i)
    if i == 'host_a2':
        sh(f"ssh -n host_a 'cd {KB} && tar -cf - gpulin.log host_a_ext2.log' | tar -C out/{i} -xf -", 300)
        if why.startswith('stop') and I.get('rc') in (None, '-'): sh(f"ssh -n host_a 'touch {KB}/STOP'", 60)
        I['st'] = 'finished'; save(s); log(i, 'FINISH', why); return
    sh(f"./vssh.sh {i} -n 'cd /root/ext && tar -cf - gpulin.log gpustart' | tar -C out/{i} -xf -", 300)
    for t in range(5):
        rc, o, e = sh(f'vastai destroy instance {i} -y', 120)
        log(i, 'DESTROY', why, 'rc', rc, o.strip()[:120])
        if rc == 0: break
        time.sleep(15)
    I['st'] = 'destroyed'; I['t_end'] = time.time(); save(s)

def eta(I):
    """(rate machines/h, ETA epoch) from the last gpulin line '[T s] ... chunks done D ...'"""
    try:
        x = I.get('last', ''); T = float(x.split('[')[1].split(' s]')[0]); D = int(x.split('chunks done ')[1].split()[0])
        if D == 0: return None, None
        r = D * 20480 / T; rest = max(I['lines'] - D * 20480, 0)
        t0 = I.get('t_last', time.time())
        return r * 3600, t0 + rest / r * 1.1
    except Exception: return None, None

def status(s, cost, V):
    L = [f'# M2-ext2 (uniform sample U2, 2^30 < steps <= 2^34) — updated {time.strftime("%F %T")}', '',
         f'- Cost (Vast estimate for m2ext2): ${cost:.2f} / cap ${COST_CAP:.0f} (at the cap or at {time.strftime("%F %T", time.localtime(HARD_STOP))}, all workers collect→destroy)',
         f'- Sample: U2 = 655,360 machines (non-halting in S3 17,395, reused from Part N 52,482, newly simulated 585,483 = host_a 61,440 + Vast 4×~131,011)', '',
         '| worker | state | input | machines | chunks fetched | HALT lines | rc | speed (machines/h) | expected finish | gpulin last line |', '|---|---|---|---|---|---|---|---|---|---|']
    etas = []
    for i, I in s['inst'].items():
        nh = sum(1 for f in glob.glob(os.path.join(HERE, 'out', i, 'chunk_*.tsv')) for l in open(f) if l.split('\t')[1:2] == ['HALT'])
        r, e = eta(I) if I['st'] == 'run' else (None, None)
        if e: etas.append(e)
        L.append(f'| {i} | {I["st"]} | {I["file"]} | {I["lines"]} | {len(I["got"])} | {nh} | {I.get("rc", "-")} | '
                 f'{"%.0f" % r if r else "-"} | {time.strftime("%m-%d %H:%M", time.localtime(e)) if e else "-"} | {I.get("last", "")[:90]} |')
    if etas: L += ['', f'Overall expected finish (estimate; the tail of the last long-running machines can shift it by about +1h): {time.strftime("%F %H:%M", time.localtime(max(etas)))}']
    L += ['', '## Commands', '- Status: `cat $TMPWORK/ext2/STATUS.md` / log: `tail $TMPWORK/ext2/logs/ext2.log`',
          '- Check the driver is alive: `ps -p $(cat $TMPWORK/ext2/ext2.pid)`',
          '- Stop (collect all chunks, then destroy m2ext2 and also stop host_a): `touch $TMPWORK/ext2/STOP`',
          '- Restart (e.g. after host_c reboots): see RESTART.md', '- Post-processing: once DONE exists, post_ext2.sh runs automatically (output under post/, log logs/post_ext2.log)',
          '', 'Results: out/<worker>/chunk_*.tsv']
    open('STATUS.md.tmp', 'w').write('\n'.join(L) + '\n'); os.replace('STATUS.md.tmp', 'STATUS.md')

def main():
    import fcntl
    global _lk; _lk = open('.ext2.lock', 'w')
    try: fcntl.flock(_lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError: print('ext2.py already running'); return
    open('ext2.pid', 'w').write(str(os.getpid())); log('ext2 start pid', os.getpid())
    while True:
        try:
            s = load(); now = time.time(); V = vast()
            if V is not None:
                for i, I in s['inst'].items():
                    if i in V and I['st'] == 'run':
                        I['cost'] = V[i]['dph_total'] * (now - V[i]['start_date']) / 3600
                        I['dph'] = V[i]['dph_total']; I['start'] = V[i]['start_date']
                    elif I['st'] == 'run' and i != 'host_a2':
                        log(i, 'not in vast list'); I['unreach'] = I.get('unreach', 0) + 1
            else:
                log('vastai show instances failed; cost estimated from stored dph/start')
                for i, I in s['inst'].items():
                    if I['st'] == 'run' and 'start' in I: I['cost'] = I['dph'] * (now - I['start']) / 3600
            cost = sum(I.get('cost', 0.0) for I in s['inst'].values())
            # projected cost one poll ahead, so the cap is not overshot
            proj = cost + sum(I.get('dph', 0) for I in s['inst'].values() if I['st'] == 'run') * POLL / 3600 * 1.5
            stop = os.path.exists('STOP') or now >= HARD_STOP or proj >= COST_CAP
            for i, I in s['inst'].items():
                if I['st'] not in ('run',): continue
                if stop: finish(s, i, f'stop (STOP/time/cost ${cost:.2f})'); continue
                rcv = collect(s, i)
                if rcv is not None and rcv != '-':
                    log(i, 'gpulin ended rc', rcv); finish(s, i, f'gpulin ended rc {rcv}')
                elif I.get('unreach', 0) >= 30:
                    finish(s, i, 'unreachable 1 h')
            save(s); status(s, cost, V)
            if all(I['st'] != 'run' for I in s['inst'].values()):
                open('DONE', 'w').write(time.strftime('%F %T') + f' cost ${cost:.2f}\n'); log('DONE cost', round(cost, 2))
                if not os.path.exists('POST_DONE'):
                    subprocess.Popen('setsid nohup bash post_ext2.sh >> logs/post_ext2.out 2>&1 < /dev/null &', shell=True); log('post_ext2.sh launched')
                return
        except Exception:
            import traceback; log('EXCEPTION', traceback.format_exc().replace('\n', ' | '))
        time.sleep(POLL)

if __name__ == '__main__':
    main()
