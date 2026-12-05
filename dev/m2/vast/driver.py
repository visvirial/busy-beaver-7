#!/usr/bin/env python3
"""driver.py: run part of the BB(7) M2 main pass (and the OUT rerun) on rented Vast RTX 4090s.

Runs on host_c, ssh/scp only (host_c -> host_a, host_c -> instances). Resumable: all state is in state/state.json plus the
files on the instances (sess/*/queue.txt, map.txt, ready/*). Start:  setsid nohup ./driver.py >> logs/driver.out 2>&1 &
Stop everything (destroy instances after copying logs): touch STOP   (or ./stop_all.sh)

Per instance (remote/sess.sh, remote/verifier.sh on the instance):
  val    : val19 (first 20000 machines of b000 at SPANMAX 2^19 through the FIFO, 4 x 5000 chunks) must be byte-identical
           to host_a chunk_000000.tsv lines 1..20000, verify_batch.sh of the 4 parts must pass, and val20 (the 115 OUT rows
           of FIX sample20k at SPANMAX 2^20) must be byte-identical to FIX m2_s20_6g.tsv. Fail -> destroy.
  prod   : streaming gpulin sessions p1, p2, ... (CHUNK 100000, SPANMAX 2^19, -M 20000, MAXSTEPS=LINBUDGET=2^30, K 4096)
           fed batch by batch; verifier runs verify_batch.sh (VPAR 10) on each finished chunk; the driver copies chunk +
           evidence + DONE to host_a (host_a_install.sh). Batches are taken from b126 downward; host_a's gpulin goes upward
           and skips any chunk file that exists when it loads that chunk (gpulin -o checks at load time).
  rerun  : the OUT rows of finished batches are rerun at SPANMAX 2^20 in groups (sessions xg1, xg2, ...); at the end the
           rows are assembled exactly as m2_master.sh phase 3 would (in.txt, CHUNK 65536 -> r000, r001, ...), verified
           with verify_batch.sh on an instance, and installed on host_a before the master reaches phase 3.
"""
import json, os, re, subprocess, sys, time, hashlib, shutil, signal

HERE = os.path.dirname(os.path.abspath(__file__))
ST = os.path.join(HERE, 'state'); LOGD = os.path.join(HERE, 'logs'); os.makedirs(ST, exist_ok=True); os.makedirs(LOGD, exist_ok=True)
RR = os.path.join(ST, 'rerun'); os.makedirs(RR, exist_ok=True)
B = '$SCRATCH/bb7m2'; NB = 127
SP1, SP2, CH, RCH, MEM, SLOTS = 524288, 1048576, 100000, 65536, 20000, 100000
HARD_STOP = None  # set from rent_time.txt + 30 h
COST_CAP = float(os.environ["COST_CAP"])  # spending cap in USD, set by the operator
POLL = 60

def log(*a):
    s = time.strftime('%F %T') + ' ' + ' '.join(str(x) for x in a)
    print(s, flush=True)
    with open(os.path.join(LOGD, 'driver.log'), 'a') as f: f.write(s + '\n')

def sh(cmd, timeout=600, inp=None):
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout, input=inp)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 124, '', 'timeout'

def hosts():
    h = {}
    for l in open(os.path.join(HERE, 'hosts.tsv')):
        f = l.split()
        if len(f) >= 4: h[f[0]] = (f[1], f[2], f[3])
    return h
HOSTS = hosts()
SSHO = '-o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=30 -o ServerAliveCountMax=4 -o LogLevel=ERROR'
def issh(i): ip, port, _ = HOSTS[i]; return f'ssh -n {SSHO} -p {port} root@{ip}'
def isshi(i): ip, port, _ = HOSTS[i]; return f'ssh {SSHO} -p {port} root@{ip}'   # with stdin
def iq(i, cmd, timeout=300):
    rc, o, e = sh(f"{issh(i)} {q(cmd)}", timeout)
    return rc, '\n'.join(l for l in o.splitlines() if not l.startswith(('Welcome to vast', 'Have fun'))) + ('\n' if o else '')
def kq(cmd, timeout=300):
    return sh(f"ssh -n {SSHO} host_a {q(cmd)}", timeout)[:2]
def q(s): return "'" + s.replace("'", "'\\''") + "'"

def load():
    p = os.path.join(ST, 'state.json')
    if os.path.exists(p): return json.load(open(p))
    return {'inst': {}, 'claims': {}, 'installed': {}, 'xgroups': {}, 'xn': 0, 'rerun_done': False, 'final': None}
def save(s):
    p = os.path.join(ST, 'state.json'); json.dump(s, open(p + '.tmp', 'w'), indent=1); os.replace(p + '.tmp', p)

MANI = {}
for l in open(os.path.join(HERE, '..', 'prepare', 'manifest.txt')):
    m = re.match(r'(b\d{3})\.txt (\d+) ([0-9a-f]{32})', l)
    if m: MANI[m.group(1)] = m.group(3)

SHORT = set()
for l in open(os.path.join(HERE, '..', 'prepare', 'manifest.txt')):
    m = re.match(r'(b\d{3})\.txt (\d+) ', l)
    if m and int(m.group(2)) != CH: SHORT.add(m.group(1))

# ---------------------------------------------------------------- vast
def vast_instances():
    rc, o, e = sh('vastai show instances --raw', 120)
    if rc != 0: return None
    try: return {str(d['id']): d for d in json.loads(o)}
    except Exception: return None

def destroy(s, i, why):
    if s['inst'].get(i, {}).get('destroyed'): return
    log(f'DESTROY {i}: {why}')
    copy_logs(i)
    for t in range(3):
        rc, o, e = sh(f'vastai destroy instance {i} -y', 120)
        log(f'destroy {i} rc {rc} {o.strip()[:200]} {e.strip()[:200]}')
        if rc == 0: break
        time.sleep(10)
    s['inst'].setdefault(i, {})['destroyed'] = time.time(); s['inst'][i]['phase'] = 'destroyed'; save(s)

def handoff(s, i, why):
    """if vast/KEEP exists, hand the instance over to the M2-ext job (../ext/ext.py) instead of destroying it"""
    if not os.path.exists(os.path.join(HERE, 'KEEP')): return destroy(s, i, why)
    if s['inst'].get(i, {}).get('destroyed'): return
    log(f'HANDOFF {i} to ext: {why}'); copy_logs(i)
    open(os.path.join(HERE, 'handoff.txt'), 'a').write(i + '\n')
    s['inst'].setdefault(i, {})['destroyed'] = time.time(); s['inst'][i]['phase'] = 'handoff'; save(s)

def copy_logs(i):
    d = os.path.join(LOGD, f'inst_{i}'); os.makedirs(d, exist_ok=True)
    sh(f"{issh(i)} 'cd /root/m2 && tar -czf - verify.log progress.tsv sess/*/feeder.log sess/*/gpulin.log sess/*/map.txt sess/*/queue.txt 2>/dev/null' > {d}/logs.tgz", 300)

# ---------------------------------------------------------------- host_a state
def host_a_state():
    cmd = (f"cd {B}/out || exit 1; echo CH; ls main/chunks | grep -E '^chunk_[0-9]{{6}}\\.tsv$' | sed 's/chunk_000//; s/.tsv//';"
           f" echo VD; ls verify | grep -E '^[br][0-9]{{3}}\\.DONE$';"
           f" echo LOG; l=$(ls -t main/logs/gpulin_try*.log | head -1); tail -n 1 $l;"
           f" echo FL; for f in main/DONE rerun/in.txt rerun/w.gpustart rerun/w/DONE {B}/FAILED {B}/ALL_DONE; do [ -e $f ] && echo $f; done;"
           f" echo PR; awk -F'\\t' 'NR>1' {B}/progress.tsv; echo GP; pgrep -x gpulin | tr '\\n' ' '; echo; echo END")
    rc, o = kq(cmd, 120)
    if rc != 0 or not o.rstrip().endswith('END'): return None
    sec = {}; cur = None
    for l in o.splitlines():
        if l in ('CH', 'VD', 'LOG', 'FL', 'PR', 'GP', 'END'): cur = l; sec[cur] = []; continue
        if cur: sec[cur].append(l)
    k = {'have': set(int(x) for x in sec['CH'] if x.isdigit()), 'done': set(x[:-5] for x in sec['VD']),
         'flags': set(sec['FL']), 'prog': [l.split('\t') for l in sec['PR'] if l.strip()], 'gpulin': sec['GP'][0].split() if sec['GP'] else []}
    m = re.search(r'chunks done (\d+) \(skipped (\d+)\) next chunk (\d+)', ' '.join(sec['LOG']))
    k['next'] = int(m.group(3)) if m else None
    return k

# ---------------------------------------------------------------- planning
def t_host_a(s, k):
    g = [float(r[9]) for r in k['prog'] if r[0].startswith('b') and r[0] not in s['installed'] and r[0] != 'b000']
    g = g[-5:]
    return sum(g) / len(g) if g else 3400.0

def t_remote(s, i):
    g = s['inst'][i].get('gpu_s', [])[-4:]
    return sum(g) / len(g) if g else s.get('t_remote_guess', 1500.0)

def host_a_eta(s, k, X, now, tk):
    """estimated time host_a writes chunk X itself (chunks are written in order, one per tk)"""
    have = k['have']; front = min([c for c in range(NB) if c not in have] or [NB])
    nxt = k['next'] if k['next'] is not None else front
    claimed = set(int(b[1:]) for b, c in s['claims'].items() if c['st'] in ('queued',))
    r = 0
    for y in range(front, X + 1):
        if y in have: continue
        if y < nxt or y not in claimed or y == X: r += 1
    # time of the last chunk host_a wrote itself
    last = s.get('host_a_last_write', now)
    return last + r * tk, nxt

def pick(s, k, now, est_finish, tk):
    """next batch for a remote: highest batch number with no chunk on host_a and no live claim, if it can be delivered
    before host_a loads it (not yet loaded) or before host_a writes it (already loaded, never the master's front)"""
    have = k['have']
    live = set(int(b[1:]) for b, c in s['claims'].items() if c['st'] in ('queued', 'installed'))
    front = min([c for c in range(NB) if c not in have and f'b{c:03d}' not in k['done']] or [NB])
    for X in range(NB - 1, -1, -1):
        if X in have or X in live or f'b{X:03d}' in k['done']: continue
        eta, nxt = host_a_eta(s, k, X, now, tk)
        if X >= nxt:
            if est_finish < eta - 4 * tk: return X
            if est_finish + 600 < eta and X > front: return X   # race with host_a, still a win
        else:
            if X > front and est_finish + 600 < eta: return X
        return None
    return None

# ---------------------------------------------------------------- per-instance operations
def upload_batch(i, b):
    rc, o, e = sh(f"ssh -n {SSHO} host_a gzip -c {B}/list/batches/{b}.txt | {isshi(i)} 'gunzip -c > /root/m2/in/{b}.txt.tmp && md5sum < /root/m2/in/{b}.txt.tmp'", 600)
    if rc != 0 or MANI[b] not in o: log(f'upload {b} to {i} failed rc {rc} {o[-100:]} {e[-200:]}'); return False
    rc, o = iq(i, f'mv /root/m2/in/{b}.txt.tmp /root/m2/in/{b}.txt')
    return rc == 0

def start_session(s, i, name, ch, sp, first):
    I = s['inst'][i]
    cmd = (f"cd /root/m2 && mkdir -p sess/{name} && printf '%s\\n' {' '.join(first)} > sess/{name}/queue.txt && "
           f"(setsid nohup bin/sess.sh {name} {ch} {sp} {MEM} {SLOTS} > /dev/null 2>&1 < /dev/null &) && "
           f"(pgrep -x verifier.sh > /dev/null || (setsid nohup bin/verifier.sh > /dev/null 2>&1 < /dev/null &)); echo STARTED")
    rc, o = iq(i, cmd, 120)
    ok = 'STARTED' in o
    log(f'{i}: start session {name} ({" ".join(first)}) -> {ok}')
    if ok: I['sess'] = name; I['sess_start'] = time.time(); save(s)
    return ok

def inst_state(i):
    cmd = ("cd /root/m2 || exit 1; for d in sess/*/; do n=$(basename $d); echo \"S $n $(grep -c . $d/queue.txt) $(grep -c . $d/map.txt)"
           " $(cat $d/gpulin.rc 2>/dev/null || echo -) $(grep -c '^END$' $d/queue.txt) $(pgrep -x gpulin | wc -l)\"; done;"
           " for f in ready/*; do [ -e \"$f\" ] && echo \"R $(basename $f) $(tr '\\t' ' ' < $f)\"; done;"
           " for d in sess/*/; do n=$(basename $d); while IFS=$'\\t' read -r i l; do [ -e $(printf '%s/chunks/chunk_%06d.tsv' $d $i) ] && echo \"C $n $l\"; done < $d/map.txt; done;"
           " pgrep -x verifier.sh > /dev/null && echo VER; echo END")
    rc, o = iq(i, cmd, 90)
    if rc != 0 or 'END' not in o: return None
    st = {'sess': {}, 'ready': {}, 'fail': set(), 'chunk': {}, 'ver': 'VER' in o.split()}
    for l in o.splitlines():
        f = l.split()
        if f[:1] == ['S'] and len(f) >= 7:
            st['sess'][f[1]] = {'q': int(f[2]), 'm': int(f[3]), 'rc': f[4], 'end': int(f[5]) > 0, 'ngp': int(f[6])}
        elif f[:1] == ['C'] and len(f) >= 3: st['chunk'].setdefault(f[1], set()).add(f[2])
        elif f[:1] == ['R'] and len(f) >= 2:
            if f[1].endswith('.FAIL'): st['fail'].add(f[1][:-5])
            elif not f[1].endswith('.tmp') and len(f) >= 4: st['ready'][f[1]] = (f[2], f[3])
    return st

def fetch_and_install(s, i, b, sess, md5, k):
    """copy chunk + evidence of batch b from instance i via host_c to host_a and install it"""
    tmp = os.path.join(ST, 'xfer', b); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    idx = None
    rc, o = iq(i, f"awk -F'\\t' '$2==\"{b}\"{{print $1}}' /root/m2/sess/{sess}/map.txt")
    if rc != 0 or not o.strip(): log(f'{i}: no map entry for {b}'); return False
    idx = int(o.split()[0])
    rc, o, e = sh(f"{issh(i)} 'cd /root/m2 && tar -cf - v/{b} v/{b}.DONE sess/{sess}/chunks/chunk_{idx:06d}.tsv' | tar -C {tmp} -xf -", 900)
    cf = os.path.join(tmp, 'sess', sess, 'chunks', f'chunk_{idx:06d}.tsv')
    if rc != 0 or not os.path.exists(cf): log(f'{i}: fetch {b} failed rc {rc} {e[-200:]}'); return False
    if hashlib.md5(open(cf, 'rb').read()).hexdigest() != md5: log(f'{i}: fetch {b} md5 mismatch'); return False
    os.rename(cf, os.path.join(tmp, 'chunk.tsv')); shutil.rmtree(os.path.join(tmp, 'sess'))
    rc, o, e = sh(f"tar -C {tmp} -cf - chunk.tsv v | ssh {SSHO} host_a 'rm -rf {B}/vast_stage/{b} && mkdir -p {B}/vast_stage/{b} && tar -m -C {B}/vast_stage/{b} -xf - && {B}/vast_stage/host_a_install.sh batch {b} {md5}'", 900)
    res = (o.strip().splitlines() or ['?'])[-1]
    log(f'{i}: install {b} (sess {sess} chunk {idx}) -> {res} rc {rc} {e.strip()[-200:]}')
    if rc != 0: return False
    s['installed'][b] = {'inst': i, 'md5': md5, 'res': res, 't': time.time()}
    s['claims'][b]['st'] = 'installed' if res in ('INSTALLED', 'FRONT_CHUNK_ONLY') else ('dupe' if res == 'DUPE_SAME' else res)
    if res == 'DUPE_DIFF': log(f'ALERT {b}: remote chunk differs from host_a chunk!'); s['alert'] = f'{b} DUPE_DIFF'
    # cache the OUT rows for the rerun
    save(s)
    shutil.rmtree(tmp, ignore_errors=True)
    return True

# ---------------------------------------------------------------- validation
REF19 = hashlib.md5(open(os.path.join(HERE, 'val', 'ref19_20k.tsv'), 'rb').read()).hexdigest()
REF20 = hashlib.md5(open(os.path.join(HERE, 'val', 'ref20.tsv'), 'rb').read()).hexdigest()
def check_val(s, i, st):
    need = ['v000', 'v001', 'v002', 'v003', 'xval20']
    if any(n in st['fail'] for n in need): return 'fail', 'verify_batch failed on validation part'
    if not all(n in st['ready'] for n in need): return None, None
    rc, o = iq(i, "cd /root/m2/sess && cat val19/chunks/chunk_00000[0-3].tsv | md5sum; md5sum < val20/chunks/chunk_000000.tsv; "
                  "cat ../v/v00?.DONE; grep -h '^done:' val19/gpulin.log val20/gpulin.log")
    lines = o.splitlines()
    if rc != 0 or len(lines) < 2: return None, None
    m19, m20 = lines[0].split()[0], lines[1].split()[0]
    ok = m19 == REF19 and m20 == REF20
    dn = [l.split('\t') for l in lines[2:6]]
    vok = len(dn) == 4 and all(d[7] == '0' and d[8] == '0' and d[13] == '0' for d in dn)
    msg = f'val19 md5 {m19} ({"==" if m19 == REF19 else "!="} host_a), val20 md5 {m20} ({"==" if m20 == REF20 else "!="} FIX), verify {"ok" if vok else "BAD"}; ' + ' | '.join(lines[6:])
    return ('ok' if ok and vok else 'fail'), msg

# ---------------------------------------------------------------- rerun of OUT rows
def out_rows(b):
    p = os.path.join(RR, f'in_{b}.txt')
    if os.path.exists(p): return p
    n = int(b[1:])
    rc, o = kq(f"awk -F'\\t' '$2==\"OUT\"{{print $1}}' {B}/out/main/chunks/chunk_{n:06d}.tsv", 300)
    if rc != 0: return None
    open(p + '.tmp', 'w').write(o); os.replace(p + '.tmp', p); return p

def start_xgroup(s, i, bl):
    s['xn'] += 1; g = f'xg{s["xn"]}'
    rows = []; counts = []
    for b in bl:
        p = out_rows(b)
        if p is None: s['xn'] -= 1; return False
        r = open(p).read().splitlines(); rows += r; counts.append((b, len(r)))
    if not rows:
        for b in bl: open(os.path.join(RR, f'out_{b}.tsv'), 'w').close()
        s['xn'] -= 1; return True
    data = '\n'.join(rows) + '\n'
    rc, o, e = sh(f"{isshi(i)} 'cat > /root/m2/in/{g}.txt'", 300, inp=data)
    if rc != 0: s['xn'] -= 1; return False
    s['xgroups'][g] = {'inst': i, 'batches': counts, 'st': 'run', 't0': time.time()}
    save(s)
    ok = start_session(s, i, g, len(rows), SP2, [g, 'END'])
    if not ok: s['xgroups'][g]['st'] = 'startfail'
    s['inst'][i]['xg'] = g; save(s)
    return ok

def collect_xgroup(s, g, st):
    G = s['xgroups'][g]; i = G['inst']
    if g not in st['ready']: return False
    tmp = os.path.join(RR, f'{g}.tsv')
    rc, o, e = sh(f"{issh(i)} 'cat /root/m2/sess/{g}/chunks/chunk_000000.tsv' > {tmp}.tmp", 600)
    if rc != 0 or hashlib.md5(open(tmp + '.tmp', 'rb').read()).hexdigest() != st['ready'][g][1]: log(f'{g}: fetch failed'); return False
    os.replace(tmp + '.tmp', tmp)
    lines = open(tmp).read().splitlines(); pos = 0
    for b, n in G['batches']:
        part = lines[pos:pos + n]; pos += n
        inn = open(os.path.join(RR, f'in_{b}.txt')).read().splitlines()
        if [l.split('\t')[0] for l in part] != inn: log(f'{g}: row order mismatch for {b}'); return False
        open(os.path.join(RR, f'out_{b}.tsv'), 'w').write(''.join(l + '\n' for l in part))
    rc, o = iq(i, f"grep -h '^done:' /root/m2/sess/{g}/gpulin.log")
    m = re.search(r'wall ([0-9.]+) s', o); G['wall'] = float(m.group(1)) if m else 0.0
    G['st'] = 'done'; s['inst'][i].pop('xg', None); save(s)
    log(f'{g} on {i}: {len(lines)} rows for {len(G["batches"])} batches, wall {G["wall"]:.0f} s')
    return True

def final_rerun(s, k, vi):
    """assemble in.txt and the rerun chunks exactly as m2_master.sh phase 3, verify them on instance vi, install on host_a"""
    F = s.get('final') or {}
    fin = os.path.join(RR, 'final'); os.makedirs(os.path.join(fin, 'w', 'chunks'), exist_ok=True)
    if F.get('st') is None:
        inn = ''.join(open(os.path.join(RR, f'in_b{c:03d}.txt')).read() for c in range(NB))
        out = ''.join(open(os.path.join(RR, f'out_b{c:03d}.tsv')).read() for c in range(NB))
        open(os.path.join(fin, 'in.txt'), 'w').write(inn)
        ol = out.splitlines(); il = inn.splitlines()
        assert [l.split('\t')[0] for l in ol] == il, 'assembled rerun rows / in.txt mismatch'
        nr = len(il); nrc = (nr + RCH - 1) // RCH
        wall = sum(G.get('wall', 0) for G in s['xgroups'].values() if G['st'] == 'done')
        for c in range(nrc):
            open(os.path.join(fin, 'w', 'chunks', f'chunk_{c:06d}.tsv'), 'w').write(''.join(l + '\n' for l in ol[c * RCH:(c + 1) * RCH]))
        rc, o, e = sh(f"cd {fin}/w && for c in $(seq 0 {nrc - 1}); do printf 'chunks/chunk_%06d.tsv\\n' $c; done | xargs cat | cut -f2 | sort | uniq -c > DONE", 120)
        open(os.path.join(fin, 'w', 'driver.log'), 'w').write(time.strftime('%F %T') + f' rerun rows computed on Vast RTX 4090 (driver.py, xgroups {len(s["xgroups"])}, gpulin SPANMAX {SP2}, MAXSTEPS=LINBUDGET=2^30, K 4096); machines {nr} chunks {nrc}; assembled in m2_master.sh order\n')
        F = {'st': 'assembled', 'nr': nr, 'nrc': nrc, 'wall': wall, 'md5in': hashlib.md5(inn.encode()).hexdigest()}
        s['final'] = F; save(s); log(f'rerun assembled: {nr} rows, {nrc} chunks, md5 in.txt {F["md5in"]}')
    if F['st'] == 'assembled':
        nrc = F['nrc']
        rc, o, e = sh(f"cd {fin}/w && tar -czf - chunks | {isshi(vi)} 'rm -rf /root/m2/rr && mkdir -p /root/m2/rr/v && tar -C /root/m2/rr -xzf -'", 3000)
        log(f'rerun upload to {vi}: rc {rc} {e.strip()[-200:]}')
        if rc != 0: return False
        cmds = []
        for c in range(nrc):
            nrows = min(RCH, F['nr'] - c * RCH); gs = round(F['wall'] * nrows / max(F['nr'], 1))
            cmds.append(f"PROGRESS=/root/m2/rr/progress.tsv VPAR=10 MAXSTEPS=1073741824 TZ=JST-9 /root/m2/bin/verify_batch.sh r{c:03d} /root/m2/rr/chunks/chunk_{c:06d}.tsv - /root/m2/rr/v {gs}; echo RC $?")
        rc, o = iq(vi, ' ; '.join(cmds), 3000)
        log(f'rerun verify on {vi}: {o.strip()[-600:]}')
        if o.count('RC 0') != nrc: s['alert'] = 'rerun verify failed'; F['st'] = 'verifyfail'; save(s); return False
        rc, o, e = sh(f"{issh(vi)} 'cd /root/m2/rr && tar -cf - v' | tar -C {fin} -xf -", 600)
        if rc != 0: return False
        F['st'] = 'verified'; save(s)
    if F['st'] == 'verified':
        rc, o, e = sh(f"tar -C {fin} -cf - in.txt w/chunks w/DONE w/driver.log v | ssh {SSHO} host_a 'rm -rf {B}/vast_stage/rerun && mkdir -p {B}/vast_stage/rerun && tar -m -C {B}/vast_stage/rerun -xf - && {B}/vast_stage/host_a_install.sh rerun {F['md5in']}'", 1200)
        log(f'rerun install: rc {rc} {o.strip()[-400:]} {e.strip()[-200:]}')
        if 'RERUN_INSTALLED' in o: F['st'] = 'installed'; s['rerun_done'] = True; save(s); return True
        if 'MASTER_PHASE3_ALREADY' in o: F['st'] = 'master_has_it'; s['rerun_done'] = True; save(s); return True
        return False
    return F['st'] in ('installed', 'master_has_it')

# ---------------------------------------------------------------- status
def write_status(s, k, vi, now, tk, eta_txt):
    L = ['# M2 on Vast RTX 4090 (driver.py)', '', f'updated {time.strftime("%F %T")} JST; rented {s["rent_time"]}; hard stop {time.strftime("%F %T", time.localtime(HARD_STOP))}', '']
    L.append('| instance | loc | $/h | start (JST) | phase | batches installed | mean gpu_s | cost so far |'); L.append('|---|---|---|---|---|---|---|---|')
    tot = 0.0; dph_live = 0.0
    for i in HOSTS:
        I = s['inst'].get(i, {}); d = (vi or {}).get(i)
        if d: I['dph'] = d.get('dph_total'); I['start'] = d.get('start_date')
        dph = I.get('dph') or 0; st0 = I.get('start') or now
        end = I.get('destroyed') or now; cost = dph * max(0, end - st0) / 3600; I['cost'] = cost; tot += cost
        if not I.get('destroyed'): dph_live += dph
        nb = sum(1 for b, c in s['installed'].items() if c['inst'] == i)
        g = I.get('gpu_s', [])
        L.append(f'| {i} | {HOSTS[i][2]} | {dph:.3f} | {time.strftime("%m-%d %H:%M", time.localtime(st0))} | {I.get("phase")} | {nb} | {sum(g)/len(g) if g else 0:.0f} | ${cost:.2f} |')
    s['cost'] = tot
    have = len(k['have']) if k else 0
    L += ['', f'host_a: main chunks {have}/127, DONE {len([x for x in (k["done"] if k else []) if x.startswith("b")])}/127, host_a gpu_s/batch {tk:.0f}, host_a next chunk {k["next"] if k else "?"}',
          f'remote installed: {sum(1 for c in s["installed"].values() if c["res"] in ("INSTALLED","FRONT_CHUNK_ONLY"))} (dupes {sum(1 for c in s["installed"].values() if c["res"].startswith("DUPE"))})',
          f'claims queued: {" ".join(sorted(b for b, c in s["claims"].items() if c["st"] == "queued"))}',
          f'rerun groups: {" ".join(f"{g}:{G["st"]}" for g, G in s["xgroups"].items())}; final: {(s.get("final") or {}).get("st")}',
          f'cost so far ${tot:.2f}, burn ${dph_live:.2f}/h, {eta_txt}', '',
          'Stop everything (copy logs, destroy all 4): `touch ' + os.path.join(HERE, 'STOP') + '` (driver acts within a minute) or `' + os.path.join(HERE, 'stop_all.sh') + '`']
    if s.get('alert'): L.append(f'\nALERT: {s["alert"]}')
    open(os.path.join(HERE, 'STATUS.md.tmp'), 'w').write('\n'.join(L) + '\n'); os.replace(os.path.join(HERE, 'STATUS.md.tmp'), os.path.join(HERE, 'STATUS.md'))

# ---------------------------------------------------------------- main loop
def main():
    global HARD_STOP
    s = load()
    s.setdefault('rent_time', open(os.path.join(HERE, 'rent_time.txt')).read().strip())
    HARD_STOP = time.mktime(time.strptime(s['rent_time'], '%Y-%m-%d %H:%M:%S')) + 30 * 3600
    for i in HOSTS: s['inst'].setdefault(i, {'phase': 'val'})
    open(os.path.join(HERE, 'driver.pid'), 'w').write(str(os.getpid()))
    save(s); log('driver start pid', os.getpid())
    while True:
        try:
            step(s)
        except Exception:
            import traceback; log('EXCEPTION ' + traceback.format_exc().replace('\n', ' | '))
        time.sleep(POLL)

def step(s):
    if True:
        now = time.time()
        live = [i for i in HOSTS if not s['inst'][i].get('destroyed')]
        if not live:
            log('no live instances, exit'); k = host_a_state()
            if k: write_status(s, k, None, now, t_host_a(s, k), 'all instances destroyed')
            sys.exit(0)
        vi = vast_instances()
        stop = os.path.exists(os.path.join(HERE, 'STOP'))
        if stop or now > HARD_STOP or s.get('cost', 0) > COST_CAP or s.get('proj_over'):
            why = 'STOP file' if stop else ('hard stop 30 h' if now > HARD_STOP else f'cost cap (cost {s.get("cost", 0):.2f}, projection {s.get("proj", 0):.2f})')
            for i in live: destroy(s, i, why)
            return
        k = host_a_state()
        if k is None: log('host_a unreachable'); return
        tk = t_host_a(s, k)
        # last chunk host_a wrote itself (for its ETA)
        own = [r for r in k['prog'] if r[0].startswith('b') and r[0] not in s['installed']]
        if own:
            try: s['host_a_last_write'] = time.mktime(time.strptime(own[-1][14], '%Y-%m-%d %H:%M:%S')) - float(own[-1][10])
            except Exception: pass
        for i in list(live):
            I = s['inst'][i]
            st = inst_state(i)
            if st is None: I['unreach'] = I.get('unreach', 0) + 1; log(f'{i} unreachable ({I["unreach"]})'); continue
            I['unreach'] = 0
            if st['sess'] and not st['ver']:
                iq(i, '(setsid nohup /root/m2/bin/verifier.sh > /dev/null 2>&1 < /dev/null &)'); log(f'{i}: verifier restarted')
            ph = I['phase']
            if ph == 'val':
                r, msg = check_val(s, i, st)
                if r: log(f'{i}: validation {r}: {msg}'); I['val'] = msg
                if r == 'ok':
                    I['phase'] = 'prod'; I['nsess'] = 0
                    m = re.search(r'wall ([0-9.]+) s', msg)
                    if m: s['t_remote_guess'] = max(s.get('t_remote_guess', 0), float(m.group(1)) * 1.32 * 1.3)
                    save(s)
                elif r == 'fail':
                    I['phase'] = 'failed'; save(s); destroy(s, i, 'validation failed'); continue
                else:
                    continue
            # install ready batches
            for b, (sess, md5) in sorted(st['ready'].items()):
                if not re.fullmatch(r'b\d{3}', b) or b in s['installed']: continue
                if b not in s['claims']: continue
                if fetch_and_install(s, i, b, sess, md5, k):
                    # gpu seconds of this batch on this instance
                    rc, o = iq(i, f'cat /root/m2/v/{b}.DONE')
                    try: I.setdefault('gpu_s', []).append(float(o.split('\t')[9]))
                    except Exception: pass
                    save(s)
            for b, c in list(s['claims'].items()):
                if c['inst'] != i or c['st'] != 'queued': continue
                ss = st['sess'].get(c['sess'])
                if ss and ss['rc'] != '-' and b not in st['ready'] and b not in st['fail'] and b not in st['chunk'].get(c['sess'], set()):
                    log(f'{i}: session {c["sess"]} ended (rc {ss["rc"]}) without a chunk for {b}: claim released'); del s['claims'][b]; save(s)
            for b in st['fail']:
                if re.fullmatch(r'b\d{3}', b) and s['claims'].get(b, {}).get('st') == 'queued':
                    log(f'ALERT {i}: verify of {b} failed on instance'); s['claims'][b]['st'] = 'verifyfail'; s['alert'] = f'{b} verify failed on {i}'; save(s)
            # rerun groups finished?
            g = I.get('xg')
            if g and g in st['ready']: collect_xgroup(s, g, st)
            # keep the production queue fed
            cur = I.get('sess'); cs = st['sess'].get(cur) if cur else None
            if I['phase'] == 'prod' and cs and cur.startswith('p') and not cs['end'] and cs['rc'] == '-':
                pend = cs['q'] - cs['m']
                while pend < 2:
                    est = now + (5 + pend) * t_remote(s, i) + 600
                    X = pick(s, k, now, est, tk)
                    if X is None:
                        iq(i, f"echo END >> /root/m2/sess/{cur}/queue.txt"); log(f'{i}: no candidate, END for {cur}'); break
                    b = f'b{X:03d}'
                    s['claims'][b] = {'inst': i, 'sess': cur, 'st': 'queued', 't': now}; save(s)
                    if not upload_batch(i, b): del s['claims'][b]; save(s); break
                    if b in SHORT:
                        iq(i, f"printf '{b}\\nEND\\n' >> /root/m2/sess/{cur}/queue.txt"); log(f'{i}: queued short {b} + END in {cur}'); break
                    iq(i, f"echo {b} >> /root/m2/sess/{cur}/queue.txt"); log(f'{i}: queued {b} in {cur}'); pend += 1
            # idle instance: no running gpulin
            busy = any(v['rc'] == '-' for v in st['sess'].values())
            pending_ver = [b for b, c in s['claims'].items() if c['inst'] == i and c['st'] == 'queued']
            if I['phase'] == 'prod' and not busy:
                est = now + 1.5 * t_remote(s, i) + 900
                X = pick(s, k, now, est, tk)
                if X is not None:
                    I['nsess'] = I.get('nsess', 0) + 1; name = f'p{I["nsess"]}'; names = []
                    for j in range(5):
                        if j > 0:
                            X = pick(s, k, now, now + (j + 1.5) * t_remote(s, i) + 900, tk)
                            if X is None: names.append('END'); break
                        b = f'b{X:03d}'
                        s['claims'][b] = {'inst': i, 'sess': name, 'st': 'queued', 't': now}; save(s)
                        if not upload_batch(i, b): del s['claims'][b]; save(s); break
                        names.append(b)
                        if b in SHORT: names.append('END'); break   # a short batch must be the last input of a session
                    if [n for n in names if n != 'END']:
                        if not start_session(s, i, name, CH, SP1, names):
                            for n in names: s['claims'].pop(n, None)
                    else: I['nsess'] -= 1
                    save(s)
                elif not I.get('xg') and not pending_ver:
                    # rerun OUT rows of verified batches that have no rerun output yet (groups of up to 40 batches)
                    todo = [f'b{c:03d}' for c in range(NB) if f'b{c:03d}' in k['done'] and c in k['have']
                            and not os.path.exists(os.path.join(RR, f'out_b{c:03d}.tsv'))
                            and not any(f'b{c:03d}' in [x[0] for x in G['batches']] and G['st'] == 'run' for G in s['xgroups'].values())]
                    allmain = len(k['have']) == NB and all(f'b{c:03d}' in k['done'] for c in range(NB))
                    # start a group when there is enough work, or at the end
                    keeper = sorted(x for x in live if s['inst'][x]['phase'] == 'prod')[:1]
                    if not todo or (len(todo) < 8 and not allmain):
                        if keeper and i not in keeper and not any(G['st'] == 'run' and G['inst'] == i for G in s['xgroups'].values()):
                            handoff(s, i, f'no more work (keeper {keeper[0]} stays for the last rerun group)'); live.remove(i); continue
                    if todo and (len(todo) >= 8 or allmain):
                        # split the remaining work over the idle instances: take a share
                        share = max(1, min(40, -(-len(todo) // max(1, len(live)))))
                        start_xgroup(s, i, todo[:share])
            save(s)
        # final assembly of the rerun
        allmain = len(k['have']) == NB and all(f'b{c:03d}' in k['done'] for c in range(NB))
        allout = all(os.path.exists(os.path.join(RR, f'out_b{c:03d}.tsv')) for c in range(NB))
        if allmain and allout and not s['rerun_done']:
            vi_ = next((i for i in live if s['inst'][i]['phase'] == 'prod'), None)
            if vi_: final_rerun(s, k, vi_)
        if s['rerun_done']:
            for i in live: handoff(s, i, 'all assigned work done')
        elif ('main/DONE' in k['flags'] or 'rerun/in.txt' in k['flags']) and not s['rerun_done'] and s.get('final', {}) is not None and (s.get('final') or {}).get('st') not in ('verified',):
            if 'rerun/w.gpustart' in k['flags']:
                log('master started its own rerun; remote rerun abandoned'); s['rerun_done'] = True; s['final'] = {'st': 'master_has_it'}; save(s)
        # ETA
        rem = sum(1 for c in range(NB) if c not in k['have'])
        rate = 1 / tk + sum(1 / t_remote(s, i) for i in live if s['inst'][i]['phase'] == 'prod')
        eta = now + rem / rate if rate > 0 else now
        eta_txt = f'main pass remaining {rem} chunks, ETA {time.strftime("%m-%d %H:%M", time.localtime(eta))} JST (+ rerun ~0.3 h)'
        write_status(s, k, vi, now, tk, eta_txt)
        burn = sum((s['inst'][i].get('dph') or 0) for i in live)
        s['proj'] = s.get('cost', 0) + burn * ((eta - now) / 3600 + 0.5)
        if s['proj'] > COST_CAP: log(f'ALERT projected cost {s["proj"]:.2f} > {COST_CAP}'); s['proj_over'] = True
        save(s)

if __name__ == '__main__':
    main()
