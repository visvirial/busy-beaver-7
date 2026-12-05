#!/usr/bin/env python3
"""M2-ext: long halting search on the Vast 4090s handed off by ../vast/driver.py (vast/KEEP + vast/handoff.txt).

Each handed-off instance gets 5 input files of 20,480 machines (random sample of M2 UNKNOWN rows, host_a:$B/ext/in/eNNN.txt)
and runs remote/sess_ext.sh (gpulin MAXSTEPS 2^34, LINBUDGET = LINEND 2^30, SPANMAX 2^19). Finished chunk files are copied
to out/<instance>/. At STOP_AT (or the total cost cap, or when every session ended) the last chunks are collected and the
instances are destroyed. Stop by hand: touch STOP. Status: STATUS.md, log: logs/ext.log. Writes EXT_DONE when finished.
"""
import os, sys, time, json, subprocess, glob

HERE = os.path.dirname(os.path.abspath(__file__)); os.chdir(HERE)
VAST = os.path.join(HERE, '..', 'vast')
B = '$SCRATCH/bb7m2'
STOP_AT = time.mktime(time.strptime('2026-12-02 06:20:00', '%Y-%m-%d %H:%M:%S'))
COST_CAP = float(os.environ["COST_CAP"])  # total Vast spend for M2 in USD (driver cost + ext), set by the operator
NFILES = 15; PER = 5; POLL = 120
SSHO = '-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20 -o ServerAliveInterval=30'

def log(*a):
    open(os.path.join(HERE, 'logs', 'ext.log'), 'a').write(time.strftime('%F %T ') + ' '.join(map(str, a)) + '\n')

def sh(cmd, timeout=600):
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 124, '', 'timeout'

def hosts():
    H = {}
    for l in open(os.path.join(VAST, 'hosts.tsv')):
        f = l.split()
        if len(f) >= 3: H[f[0]] = (f[1], f[2])
    return H

def ssh(i, H): ip, port = H[i]; return f'ssh -n {SSHO} -p {port} root@{ip}'
def sshi(i, H): ip, port = H[i]; return f'ssh {SSHO} -p {port} root@{ip}'

def load():
    p = os.path.join(HERE, 'state.json')
    return json.load(open(p)) if os.path.exists(p) else {'inst': {}, 'next_file': 0}

def save(s):
    p = os.path.join(HERE, 'state.json'); json.dump(s, open(p + '.tmp', 'w'), indent=1); os.replace(p + '.tmp', p)

def driver_cost():
    try: return json.load(open(os.path.join(VAST, 'state', 'state.json'))).get('cost', 0.0)
    except Exception: return 0.0

def vast_dph():
    rc, o, e = sh('vastai show instances --raw', 120)
    try: return {str(x['id']): (x.get('dph_total', 0.0), x.get('actual_status')) for x in json.loads(o)}
    except Exception: return {}

def setup(s, i, H):
    I = s['inst'][i]
    files = [f'e{n:03d}' for n in range(s['next_file'], min(NFILES, s['next_file'] + PER))]
    if not files: I['st'] = 'nowork'; save(s); log(i, 'no input files left'); return
    rc, o, e = sh(f"{ssh(i, H)} 'pkill -x gpulin; mkdir -p /root/ext/in && rm -rf /root/ext/chunks /root/ext/*.rc'", 120)
    rc, o, e = sh(f"cat remote/sess_ext.sh | {sshi(i, H)} 'cat > /root/ext/sess_ext.sh && chmod +x /root/ext/sess_ext.sh'", 120)
    if rc: log(i, 'upload script failed', e[-200:]); return
    for f in files:
        rc, o, e = sh(f"ssh -n host_a 'cat {B}/ext/in/{f}.txt' | {sshi(i, H)} 'cat > /root/ext/in/{f}.txt'", 600)
        if rc: log(i, 'upload', f, 'failed', e[-200:]); return
    lst = ''.join(f'/root/ext/in/{f}.txt\\n' for f in files)
    rc, o, e = sh(f"{ssh(i, H)} 'printf \"{lst}\" > /root/ext/list.txt && cd /root/ext && (setsid nohup ./sess_ext.sh > sess.out 2>&1 < /dev/null &) ; sleep 5; pgrep -x gpulin'", 120)
    if rc or not o.strip(): log(i, 'start failed', o[-200:], e[-200:]); return
    s['next_file'] += len(files); I.update(st='run', files=files, t_start=time.time(), got=[]); save(s)
    log(i, 'started on', ' '.join(files), 'gpulin pid', o.strip())

def collect(s, i, H):
    I = s['inst'][i]
    rc, o, e = sh(f"{ssh(i, H)} 'cd /root/ext && ls chunks 2>/dev/null | grep -v tmp; echo RC $(cat gpulin.rc 2>/dev/null || echo -); pgrep -x gpulin >/dev/null && echo GP'", 120)
    if rc or 'RC' not in o: I['unreach'] = I.get('unreach', 0) + 1; log(i, 'unreachable', I['unreach']); return None
    I['unreach'] = 0
    names = [l for l in o.split() if l.startswith('chunk_') and l.endswith('.tsv')]
    os.makedirs(os.path.join(HERE, 'out', i), exist_ok=True)
    for n in names:
        if n in I['got']: continue
        dst = os.path.join(HERE, 'out', i, n)
        rc2, o2, e2 = sh(f"{ssh(i, H)} 'cat /root/ext/chunks/{n}' > {dst}.part && mv {dst}.part {dst}", 600)
        if rc2 == 0:
            I['got'].append(n); nh = sum(1 for l in open(dst) if l.split('\t')[1:2] == ['HALT'])
            log(i, 'got', n, 'rows', sum(1 for _ in open(dst)), 'HALT', nh)
    rcv = o.split('RC ')[1].split()[0]
    I['rc'] = rcv; I['gp'] = 'GP' in o.split(); save(s)
    return rcv

def finish(s, i, H, why):
    I = s['inst'][i]
    collect(s, i, H)
    sh(f"{ssh(i, H)} 'cd /root/ext && tar -cf - gpulin.log sess.out gpustart 2>/dev/null' | tar -C out/{i} -xf - 2>/dev/null", 300)
    for t in range(3):
        rc, o, e = sh(f'vastai destroy instance {i} -y', 120)
        log(i, 'DESTROY', why, 'rc', rc, o.strip()[:120])
        if rc == 0: break
        time.sleep(10)
    I['st'] = 'destroyed'; I['t_end'] = time.time(); save(s)

def status(s, dph):
    L = [f'# M2-ext long halting search (2^34 steps) — updated {time.strftime("%F %T")}', '',
         f'stop at {time.strftime("%F %T", time.localtime(STOP_AT))}; files assigned {s["next_file"]}/{NFILES}', '',
         '| instance | state | files | chunks got | HALT rows | gpulin rc | ext cost |', '|---|---|---|---|---|---|---|']
    tot = 0.0
    for i, I in s['inst'].items():
        c = I.get('ext_cost', 0.0); tot += c
        nh = 0
        for f in glob.glob(os.path.join(HERE, 'out', i, 'chunk_*.tsv')):
            nh += sum(1 for l in open(f) if l.split('\t')[1:2] == ['HALT'])
        L.append(f'| {i} | {I.get("st")} | {" ".join(I.get("files", []))} | {len(I.get("got", []))} | {nh} | {I.get("rc", "-")} | ${c:.2f} |')
    L += ['', f'ext cost ${tot:.2f}; driver cost ${driver_cost():.2f}; total ${tot + driver_cost():.2f} (cap ${COST_CAP:.0f})',
          '', 'Stop: touch STOP (collects, then destroys). Results: out/<instance>/chunk_*.tsv']
    open('STATUS.md.tmp', 'w').write('\n'.join(L) + '\n'); os.replace('STATUS.md.tmp', 'STATUS.md')
    return tot

def main():
    s = load(); open('ext.pid', 'w').write(str(os.getpid())); log('ext start pid', os.getpid())
    while True:
        try:
            H = hosts(); now = time.time()
            ho = [l.strip() for l in open(os.path.join(VAST, 'handoff.txt'))] if os.path.exists(os.path.join(VAST, 'handoff.txt')) else []
            for i in ho:
                if i and i not in s['inst']: s['inst'][i] = {'st': 'new', 't_handoff': now}; save(s); log('handoff received', i)
            dph = vast_dph()
            for i, I in s['inst'].items():
                if I['st'] != 'destroyed' and i in dph:
                    I['ext_cost'] = dph[i][0] * (now - I['t_handoff']) / 3600
            tot = status(s, dph)
            stop = os.path.exists('STOP') or now > STOP_AT or tot + driver_cost() > COST_CAP
            for i, I in s['inst'].items():
                if I['st'] == 'destroyed': continue
                if stop: finish(s, i, H, 'stop (STOP file / time / cost)'); continue
                if I['st'] in ('new', 'nowork'):
                    if I['st'] == 'nowork' or s['next_file'] >= NFILES: finish(s, i, H, 'no input left'); continue
                    setup(s, i, H); continue
                rcv = collect(s, i, H)
                if rcv is not None and rcv != '-':
                    log(i, 'session ended rc', rcv); finish(s, i, H, f'session ended rc {rcv}')
                elif I.get('unreach', 0) >= 30:
                    finish(s, i, H, 'unreachable 1 h')
            status(s, dph)
            live = [i for i, I in s['inst'].items() if I['st'] != 'destroyed']
            if s['inst'] and not live and (stop or s['next_file'] >= NFILES):
                drv_done = not os.path.exists(os.path.join(VAST, 'driver.pid')) or 'no live instances, exit' in open(os.path.join(VAST, 'logs', 'driver.log')).read()
                if drv_done:
                    open('EXT_DONE', 'w').write(time.strftime('%F %T') + '\n'); log('EXT_DONE'); return
        except Exception:
            import traceback; log('EXCEPTION', traceback.format_exc().replace('\n', ' | '))
        time.sleep(POLL)

if __name__ == '__main__':
    main()
