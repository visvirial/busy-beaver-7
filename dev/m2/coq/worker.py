#!/usr/bin/env python3
"""worker.py: compile queued BusyCoq proof files one at a time and keep only compact results.

usage: worker.py BASE WORKER_ID [--mem 3G] [--once]
BASE layout (created by prep_batch.sh / gen_coq.py):
  BASE/queue/*.v (+ .idx)          normal files, taken in name order
  BASE/queue/long/*.v (+ .idx)     long-period files, taken only when queue/ is empty
  BASE/run/<wid>/                  private work dir (the claimed .v is moved here; atomic rename = claim)
  BASE/results/<name>.tsv          per lemma: TM kind T P n0 status qed_s file host
  BASE/logs/<name>.log.gz          full coqc output (+ TIME/MAXRSS line)
  BASE/fail/<name>.tsv             failed lemmas (status FAIL/TIMEOUT/BADAX), input to the fallback queue
  BASE/done/<name>.v.gz, .idx      the compiled source (kept compressed; no .vo/.glob are kept)
status: PROVEN  = Qed accepted and its Print Assumptions lists only the allowed primitives
        FAIL    = coqc error at this lemma (rest of the file is re-queued as <name>_rN)
        TIMEOUT = wall limit hit inside this lemma (rest re-queued)
        BADAX   = Qed accepted but an assumption outside the allowed set (never expected)
Stops when the queue is empty (or after one file with --once). BASE/STOP makes it exit before the next file."""
import os, sys, re, subprocess, time, gzip, shutil, socket, argparse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_coq

ALLOWED = re.compile(r'^(PrimInt63\.[A-Za-z0-9_]+|Uint63\.eqb_refl|Uint63\.eqb_correct)$')
# every decide_TC_spec lemma depends on exactly this set (3854/3854 blocks of b000+b001); a smaller set means a truncated
# Print Assumptions output (e.g. coqc killed while printing), so it is not accepted either (review fix 2026-11-30)
EXPECTED_AX = {'PrimInt63.int', 'PrimInt63.add', 'PrimInt63.sub', 'PrimInt63.mul', 'PrimInt63.lsr', 'PrimInt63.land',
               'PrimInt63.eqb', 'Uint63.eqb_refl', 'Uint63.eqb_correct'}
FORBID = re.compile(r'\b(Admitted|admit|Axiom|Axioms|Parameter|Parameters|Hypothesis|Hypotheses|Variable|Conjecture)\b')
BUSYCOQ = os.path.expanduser(os.environ.get('BB7_BUSYCOQ', '~/busycoq/verify'))
COQBIN = os.path.expanduser(os.environ.get('BB7_COQBIN', '~/.opam/default/bin'))
HOST = os.environ.get('BB7_HOST') or socket.gethostname()
# 2026-12-01 (rented hosts without a user systemd, see VAST.md): BB7_NOSYSTEMD=1 replaces the systemd-run scope
# (MemoryMax/MemorySwapMax) by prlimit --as (address-space limit = --mem, stricter than an RSS limit). Unset = unchanged.
NOSYSTEMD = os.environ.get('BB7_NOSYSTEMD', '') not in ('', '0')

def memlim_bytes(m):
    u = {'K': 1 << 10, 'M': 1 << 20, 'G': 1 << 30}
    return int(float(m[:-1]) * u[m[-1].upper()]) if m[-1].upper() in u else int(m)

def claim(base, wid):
    rd = os.path.join(base, 'run', wid); os.makedirs(rd, exist_ok=True)
    for q in (os.path.join(base, 'queue'), os.path.join(base, 'queue', 'long')):
        try: names = sorted(f for f in os.listdir(q) if f.endswith('.v'))
        except FileNotFoundError: continue
        for f in names:
            try:
                os.rename(os.path.join(q, f), os.path.join(rd, f))
            except FileNotFoundError:
                continue
            n = f[:-2]
            shutil.move(os.path.join(q, n + '.idx'), os.path.join(rd, n + '.idx'))
            return rd, n
    return None, None

def read_idx(p):
    rows = []
    for line in open(p):
        i, tm, kind, T, P, n0 = line.rstrip('\n').split('\t')
        rows.append((kind, tm, int(T), int(P), int(n0)))
    return rows

def lemma_lines(rows):
    """line number (1-based) where lemma i (0-based) starts; each lemma is 3 lines."""
    h = gen_coq.HDR.count('\n')
    return [h + 1 + 3 * i for i in range(len(rows))]

def parse(log, nrows):
    """returns list of (qed_s, axioms_ok, axioms) for the lemmas that finished, the error line (or None)."""
    lines = log.split('\n'); done = []; err_line = None; i = 0; last_file_line = None
    while i < len(lines):
        L = lines[i]
        m = re.match(r'Finished transaction in ([0-9.]+) secs .*\(successful\)$', L)
        if m:
            done.append([float(m.group(1)), None, []]); i += 1; continue
        m = re.match(r'File "[^"]*", line (\d+), characters', L)
        if m: last_file_line = int(m.group(1))
        if L.startswith('Error:') and err_line is None:
            err_line = last_file_line if last_file_line is not None else -1
        if L.startswith('Axioms:') or L.startswith('Closed under the global context'):
            axs = []
            if L.startswith('Axioms:'):
                i += 1
                while i < len(lines) and lines[i] and not lines[i].startswith(('Finished', 'File', 'Axioms', 'Closed', 'Error', 'TIME')):
                    if not lines[i].startswith(' '):
                        axs.append(lines[i].split(' :')[0].strip())
                    i += 1
            else:
                i += 1
            ok = all(ALLOWED.match(a) for a in axs) and set(axs) == EXPECTED_AX and len(axs) == len(EXPECTED_AX)
            # attach to the first finished lemma without an assumptions record; extra (ALL) goes to 'file'
            for d in done:
                if d[1] is None: d[1] = ok; d[2] = axs; break
            else:
                done.append(['ALL', ok, axs])
            continue
        i += 1
    return done, err_line

def set_comm(name=b'bb7coqw'):
    """process name for pgrep -x bb7coqw (python3 would otherwise be the comm)."""
    try:
        import ctypes
        ctypes.CDLL(None).prctl(15, ctypes.c_char_p(name), 0, 0, 0)  # PR_SET_NAME
    except Exception:
        pass

def main():
    set_comm()
    ap = argparse.ArgumentParser()
    ap.add_argument('base'); ap.add_argument('wid')
    ap.add_argument('--mem', default='3G'); ap.add_argument('--once', action='store_true')
    ap.add_argument('--rate', type=float, default=float(os.environ.get('BB7_RATE', '2.0e6')))  # pessimistic iterations/s for the wall limit
    a = ap.parse_args()
    base = os.path.abspath(a.base)
    for d in ('results', 'logs', 'fail', 'done', 'queue'): os.makedirs(os.path.join(base, d), exist_ok=True)
    env = dict(os.environ); env['PATH'] = COQBIN + ':' + env['PATH']
    while not os.path.exists(os.path.join(base, 'STOP')):
        rd, name = claim(base, a.wid)
        if rd is None: break
        vf = os.path.join(rd, name + '.v'); rows = read_idx(os.path.join(rd, name + '.idx'))
        src = open(vf).read()
        body = src.replace(gen_coq.HDR, '')
        # review fix 2026-11-30: the .v must be exactly what gen_coq renders from the .idx (results are attributed to the
        # .idx TMs, so a .v proving other machines / other statements must never be compiled); otherwise BADSRC, kept in bad/
        try: srcok = (src == gen_coq.render(rows))
        except ValueError: srcok = False
        if not srcok or FORBID.search(body.replace('Print Assumptions', '')) or src != gen_coq.HDR + body:
            bd = os.path.join(base, 'bad'); os.makedirs(bd, exist_ok=True)
            with open(os.path.join(base, 'fail', name + '.tsv.tmp'), 'w') as f:
                f.write(''.join('%s\t%s\t%d\t%d\t%d\tBADSRC\n' % (r[1], r[0], r[2], r[3], r[4]) for r in rows))
            os.rename(os.path.join(base, 'fail', name + '.tsv.tmp'), os.path.join(base, 'fail', name + '.tsv'))
            shutil.move(vf, os.path.join(bd, name + '.v')); shutil.move(os.path.join(rd, name + '.idx'), os.path.join(bd, name + '.idx'))
            print('BADSRC %s (moved to bad/)' % name, file=sys.stderr, flush=True)
            if a.once: break
            continue
        est = sum(1.0 + gen_coq.cost(*[r[0], r[2], r[3], r[4]]) / a.rate for r in rows)
        wall = int(2 * est + 600)
        t0 = time.time()
        lim = (['prlimit', '--as=%d' % memlim_bytes(a.mem), '--'] if NOSYSTEMD else
               ['systemd-run', '--user', '--scope', '-q', '-p', 'MemoryMax=' + a.mem, '-p', 'MemorySwapMax=0'])
        cmd = lim + ['/usr/bin/time', '-f', 'TIME %e s MAXRSS %M KB', 'timeout', str(wall),
               'coqc', '-Q', BUSYCOQ, 'BusyCoq', '-noglob', name + '.v']
        p = subprocess.run(cmd, cwd=rd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        el = time.time() - t0
        log = p.stdout.decode('utf-8', 'replace') + '\nEXIT %d WALL %.1f HOST %s\n' % (p.returncode, el, HOST)
        if not re.search(r'^TIME ', log, re.M):
            # launch 2026-11-30: no TIME line = systemd-run / time / timeout never ran coqc (user manager gone, bus error, ...).
            # This is an infrastructure error, not a proof failure: put the file back unchanged, log it, exit (hostd restarts).
            qd = os.path.join(base, 'queue', 'long') if re.search(r'_L\d{5}$', name) else os.path.join(base, 'queue')
            shutil.move(os.path.join(rd, name + '.idx'), os.path.join(qd, name + '.idx')); shutil.move(vf, os.path.join(qd, name + '.v'))
            for f in os.listdir(rd): os.remove(os.path.join(rd, f))
            with open(os.path.join(base, 'infra.log'), 'a') as f:
                f.write('%s %s %s %s rc=%d %s\n' % (time.strftime('%F %T'), HOST, a.wid, name, p.returncode, log[:300].replace('\n', ' | ')))
            time.sleep(120); sys.exit(3)
        done, err_line = parse(log, len(rows))
        lem = [d for d in done if d[0] != 'ALL']; allrec = [d for d in done if d[0] == 'ALL']
        starts = lemma_lines(rows)
        res = []; fails = []
        nok = len(lem)
        for k, r in enumerate(rows):
            if k < nok:
                q, ok, axs = lem[k]
                st = 'PROVEN' if ok else ('BADAX' if ok is False else 'NOAX')
            elif k == nok and p.returncode != 0:
                q = -1; st = 'TIMEOUT' if p.returncode == 124 else 'FAIL'
            else:
                q = -1; st = 'NOTRUN'
            res.append((r, st, q))
            if st in ('FAIL', 'TIMEOUT', 'BADAX', 'NOAX'): fails.append((r, st))
        # whole-file assumption check (only when the file finished)
        if p.returncode == 0 and not (allrec and allrec[0][1]):
            res = [(r, 'BADAX' if st == 'PROVEN' else st, q) for (r, st, q) in res]
        if p.returncode != 0 and err_line is not None and err_line > 0 and nok < len(rows):
            # sanity: the error must lie inside lemma nok
            if not (starts[nok] <= err_line < starts[nok] + 3):
                log += 'WARN error line %d not in lemma %d (lines %d..%d)\n' % (err_line, nok + 1, starts[nok], starts[nok] + 2)
        rest = [r for (r, st, q) in res if st == 'NOTRUN']
        if rest:
            m = re.match(r'(.*)_r(\d+)$', name)
            nn = '%s_r%d' % (m.group(1), int(m.group(2)) + 1) if m else name + '_r1'
            tmp = os.path.join(rd, nn)
            gen_coq.write(tmp, rest)
            dst = os.path.join(base, 'queue', nn)
            shutil.move(tmp + '.idx', dst + '.idx'); shutil.move(tmp + '.v', dst + '.v')
        out = ''.join('%s\t%s\t%d\t%d\t%d\t%s\t%s\t%s\t%s\n' % (r[1], r[0], r[2], r[3], r[4], st, q, name, HOST)
                      for (r, st, q) in res if st != 'NOTRUN')
        with open(os.path.join(base, 'results', name + '.tsv.tmp'), 'w') as f: f.write(out)
        os.rename(os.path.join(base, 'results', name + '.tsv.tmp'), os.path.join(base, 'results', name + '.tsv'))
        if fails:
            with open(os.path.join(base, 'fail', name + '.tsv.tmp'), 'w') as f:   # atomic: fallback.sh globs fail/*.tsv
                f.write(''.join('%s\t%s\t%d\t%d\t%d\t%s\n' % (r[1], r[0], r[2], r[3], r[4], st) for (r, st) in fails))
            os.rename(os.path.join(base, 'fail', name + '.tsv.tmp'), os.path.join(base, 'fail', name + '.tsv'))
        with gzip.open(os.path.join(base, 'logs', name + '.log.gz'), 'wt') as f: f.write(log)
        with open(vf, 'rb') as fi, gzip.open(os.path.join(base, 'done', name + '.v.gz'), 'wb') as fo: shutil.copyfileobj(fi, fo)
        shutil.move(os.path.join(rd, name + '.idx'), os.path.join(base, 'done', name + '.idx'))
        for f in os.listdir(rd):
            os.remove(os.path.join(rd, f))   # .v .vo .vok .vos .glob .aux: nothing compiled is kept
        if a.once: break

if __name__ == '__main__':
    main()
