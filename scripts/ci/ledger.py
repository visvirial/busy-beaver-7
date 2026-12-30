#!/usr/bin/env python3
"""ledger.py: verification keys, planning and ledger bookkeeping for the incremental CI verification
(.github/workflows/verify.yml). Needs only python3 and git; Coq is only asked for its version string.

Verification key of a proof file coq/proofs/<shard>/<file>.v: sha256 of the text
    bb7-verify-key v2
    proof <sha256 of the .v>
    BB72.v <sha256>
    Individual72.v <sha256>
    TC72.v <sha256>
    Chunk.v <sha256>
    BP.v <sha256>
    BPTC.v <sha256>
    busycoq <commit pinned by the busycoq submodule (git ls-tree HEAD busycoq)>
    coq <first line of `coqc --print-version`>
(one item per line, each line ending in a newline; the framework files are those of coq/framework/).
Bouncer proof files (file id bouncers/<shard>/<file>, rendered by scripts/gen_bouncers.py into
_build/bouncers/<shard>/<file>.v) have a key of their own format, over the files they depend on:
    bb7-verify-key v3-bouncer
    proof <sha256 of the rendered .v, as listed in certs/bouncers/files.tsv>
    BB72.v <sha256>
    Individual72.v <sha256>
    BouncersVM.v <sha256>
    BouncersVM72.v <sha256>
    BouncersVMT72.v <sha256>
    BouncersT72I.v <sha256>
    busycoq <commit>
    coq <first line of `coqc --print-version`>
Bouncer proof files of a shard whose certificates carry the chunked-prefix parameters (rendered with the checker of
coq/framework/BouncersPF.v) have
    bb7-verify-key v5-bouncer-pf
    proof <sha256 of the rendered .v, as listed in certs/bouncers/files.tsv>
    BB72.v, Individual72.v, BouncersVM.v, BouncersVM72.v, BouncersVMT72.v, BouncersT72I.v, Chunk.v, ChunkRun.v,
    BouncersPF.v <sha256> (one line each, in this order)
    busycoq <commit>
    coq <first line of `coqc --print-version`>
CTL proof files (file id ctl/<shard>/<file>, rendered by scripts/gen_ctl.py into _build/ctl/<shard>/<file>.v)
likewise have
    bb7-verify-key v4-ctl
    proof <sha256 of the rendered .v, as listed in certs/ctl/files.tsv>
    BB72.v <sha256>
    Individual72.v <sha256>
    CTL.v <sha256>
    CTL72.v <sha256>
    busycoq <commit>
    coq <first line of `coqc --print-version`>
except the CTL files that gen_ctl.py renders with coq/framework/CTLIter72.v (gen_ctl.file_is_cps: at least one heavy
FAR lemma), which have
    bb7-verify-key v6-ctl-cps
    proof <sha256 of the rendered .v, as listed in certs/ctl/files.tsv>
    BB72.v <sha256>
    Individual72.v <sha256>
    CTL.v <sha256>
    CTL72.v <sha256>
    CTLIter72.v <sha256>
    busycoq <commit>
    coq <first line of `coqc --print-version`>
(so adding CTLIter72.v changed the keys of exactly those files; every other CTL key is unchanged)
RRBA proof files (file id rrba/<shard>/<file>, rendered by scripts/gen_rrba.py into _build/rrba/<shard>/<file>.v) have
    bb7-verify-key v7-rrba
    proof <sha256 of the rendered .v, as listed in certs/rrba/files.tsv>
    BB72.v <sha256>
    Individual72.v <sha256>
    RRBA72.v <sha256>
    busycoq <commit>
    coq <first line of `coqc --print-version`>
RRBA files with fast lemmas (scripts/gen_rrba.py) have the tag v9-rrba-fast and, after RRBA72.v, a line for RRBAFast72.v.
(busycoq's RRBA.v and its dependencies are files of the pinned busycoq commit, so the commit line covers them)
Halt proof files (file id halt/<table>/<file>, rendered by scripts/gen_halt.py into _build/halt/<table>/<file>.v) have
    bb7-verify-key v8-halt
    proof <sha256 of the rendered .v, as listed in certs/halt/files.tsv>
    BB72.v, Individual72.v, TC72.v, Chunk.v, BP.v, BPHalt.v <sha256> (one line each, in this order)
    busycoq <commit>
    coq <first line of `coqc --print-version`>
Accelerated-checker proof files (file id accel/<shard>/<file>, rendered by scripts/gen_accel.py into
_build/accel/<shard>/<file>.v) have
    bb7-verify-key v10-accel
    proof <sha256 of the rendered .v, as listed in certs/accel/files.tsv>
    BB72.v, Individual72.v, BlockSim72.v <sha256> (one line each, in this order)
    busycoq <commit>
    coq <first line of `coqc --print-version`>
Claim files of the dedicated proofs (file id special/<h|n>/<module>, rendered by scripts/gen_special.py) have
    bb7-verify-key v11-special
    proof <sha256 of the claim file, as listed in certs/special/files.tsv>
    coq/special/<module>.v <sha256>
    BB72.v, Individual72.v and the framework files named in certs/special/index.tsv (uses) <sha256> (one line each)
    busycoq <commit>
    coq <first line of `coqc --print-version`>
(scripts/build.sh renders a bouncer, CTL, RRBA, halt, accel or claim file only if its sha256 equals the manifest, so the key covers
the compiled text; scripts/check_sources.py checks each manifest against the rendering of its certificates). A file whose
key is in the ledger was compiled by that exact Coq on exactly these sources and passed scripts/check_log.py; any
change of any input gives a new key. (v1 keys, used with busycoq's TC.v proofs until 2026-12, also hashed a .idx
file and only the first three framework files; no v2 key equals a v1 key.)

Cost of a file: its estimated compile time on the reference machine in milliseconds, from the certificate rows
(scripts/gen_bitpack.py: est_bp per lemma + 0.7 s per file; the other families: the est_ms column of
their manifest, scripts/gen_bouncers.py, gen_ctl.py, gen_rrba.py, gen_halt.py, gen_accel.py). The planner multiplies it by --factor
(runner seconds per reference second; the merge summary reports the measured ratio).

Ledger (verified/ledger.tsv on branch ci-verified): header line, then one row per verified key:
    key  file  lemmas  seconds  date  run
(file = <shard>/<file> under coq/proofs without .v, or bouncers/, ctl/, rrba/ or accel/<shard>/<file>, or halt/<table>/<file>;
seconds = coqc wall time of that file on one core).

usage:
  ledger.py keys --coq-version V [--root R]                     -> TSV: file key lemmas cost (reference ms)
  ledger.py union OUT IN...                                     -> merged ledger (missing inputs are ignored)
  ledger.py plan --ledger L --coq-version V --out PLAN.json [--max-jobs 200] [--job-hours 5] [--min-job-hours 1]
                 [--factor 2.0] [--cores 4]                     -> writes PLAN.json, prints GitHub outputs
  ledger.py job PLAN.json ID [--timeout]                        -> the proof file paths of matrix job ID
                                                                   (or its per-file time limit in seconds)
  ledger.py collect --keys KEYS --summary SUMMARY.tsv --run RUN --out DIR
                                                                -> DIR/verified.tsv (ledger rows), DIR/other.tsv,
                                                                   DIR/memory.tsv (file, peak memory in MB)
  ledger.py merge --ledger L --keys KEYS --plan PLAN.json --out-ledger L2 --out-summary S.md DIR...
                                                                -> exit 1 if any file FAILed
"""
import argparse, collections, datetime, glob, hashlib, json, os, subprocess, sys

ROOT_DEFAULT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
FRAMEWORK = ('BB72.v', 'Individual72.v', 'TC72.v', 'Chunk.v', 'BP.v', 'BPTC.v')
FRAMEWORK_BOUNCER = ('BB72.v', 'Individual72.v', 'BouncersVM.v', 'BouncersVM72.v', 'BouncersVMT72.v', 'BouncersT72I.v')
FRAMEWORK_BOUNCER_PF = FRAMEWORK_BOUNCER + ('Chunk.v', 'ChunkRun.v', 'BouncersPF.v')
FRAMEWORK_CTL = ('BB72.v', 'Individual72.v', 'CTL.v', 'CTL72.v')
FRAMEWORK_CTL_CPS = FRAMEWORK_CTL + ('CTLIter72.v',)
FRAMEWORK_RRBA = ('BB72.v', 'Individual72.v', 'RRBA72.v')
FRAMEWORK_RRBA_FAST = FRAMEWORK_RRBA + ('RRBAFast72.v',)
FRAMEWORK_HALT = ('BB72.v', 'Individual72.v', 'TC72.v', 'Chunk.v', 'BP.v', 'BPHalt.v')
FRAMEWORK_ACCEL = ('BB72.v', 'Individual72.v', 'BlockSim72.v')
HEADER = 'key\tfile\tlemmas\tseconds\tdate\trun\n'


def sha(path):
    return hashlib.sha256(open(path, 'rb').read()).hexdigest()


def busycoq_commit(root):
    out = subprocess.run(['git', '-C', root, 'ls-tree', 'HEAD', 'busycoq'], check=True,
                         capture_output=True, text=True).stdout.split()
    if len(out) < 3 or out[1] != 'commit':
        sys.exit('ledger.py: cannot read the busycoq gitlink')
    return out[2]


def keys(root, coq_version):
    """[(file, key, lemmas, cost)] for every proof file, sorted by file."""
    fw = ''.join('%s %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f))) for f in FRAMEWORK)
    tail = fw + 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0])
    sys.path.insert(0, os.path.join(root, 'scripts'))
    import gen_accel, gen_bitpack, gen_bouncers, gen_ctl, gen_halt, gen_rrba, gen_special
    bad = []
    _, _, ests = gen_bitpack.plan(root, bad)
    if bad:
        sys.exit('ledger.py: certs/ is inconsistent (run scripts/check_sources.py): %s' % bad[0])
    res = []
    base = os.path.join(root, 'coq', 'proofs')
    for v in sorted(glob.glob(os.path.join(base, '**', '*.v'), recursive=True)):
        rel = os.path.relpath(v, base)[:-2]
        if rel not in ests:
            sys.exit('ledger.py: %s is not rendered from certs/ (run scripts/check_sources.py)' % rel)
        text = 'bb7-verify-key v2\nproof %s\n' % sha(v) + tail
        n = open(v).read().count('\nLemma ')
        res.append((rel, hashlib.sha256(text.encode()).hexdigest(), n, int(round(ests[rel][1] * 1000))))
    man, _, _ = gen_bouncers.read_manifest(root)
    if man:
        tails = {}
        for pf, fws, tag in ((False, FRAMEWORK_BOUNCER, 'v3-bouncer'), (True, FRAMEWORK_BOUNCER_PF, 'v5-bouncer-pf')):
            fwb = ''.join('%s %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f))) for f in fws)
            tails[pf] = (tag, fwb + 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0]))
        pfshard = {}
        for fid, (n, est_ms, h) in sorted(man.items()):
            sh = fid.split('/')[0]
            if sh not in pfshard:
                pfshard[sh] = gen_bouncers.shard_is_pf(root, sh)
            tag, tailb = tails[pfshard[sh]]
            text = 'bb7-verify-key %s\nproof %s\n' % (tag, h) + tailb
            res.append(('bouncers/' + fid, hashlib.sha256(text.encode()).hexdigest(), n, est_ms))
    man, _, _ = gen_ctl.read_manifest(root)
    if man:
        tailsc = {}
        for cps, fws, tag in ((False, FRAMEWORK_CTL, 'v4-ctl'), (True, FRAMEWORK_CTL_CPS, 'v6-ctl-cps')):
            fwc = ''.join('%s %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f))) for f in fws)
            tailsc[cps] = (tag, fwc + 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0]))
        cps_files = gen_ctl.cps_files(root)
        for fid, (n, est_ms, h) in sorted(man.items()):
            tag, tailc = tailsc[fid in cps_files]
            text = 'bb7-verify-key %s\nproof %s\n' % (tag, h) + tailc
            res.append(('ctl/' + fid, hashlib.sha256(text.encode()).hexdigest(), n, est_ms))
    man, _, _ = gen_rrba.read_manifest(root)
    if man:
        tailsr = {}
        for fast, fws, tag in ((False, FRAMEWORK_RRBA, 'v7-rrba'), (True, FRAMEWORK_RRBA_FAST, 'v9-rrba-fast')):
            fwr = ''.join('%s %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f))) for f in fws)
            tailsr[fast] = (tag, fwr + 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0]))
        fshard = {}
        for fid, (n, est_ms, h) in sorted(man.items()):
            sh = fid.split('/')[0]
            if sh not in fshard:
                fshard[sh] = gen_rrba.shard_is_fast(root, sh)
            tag, tailr = tailsr[fshard[sh]]
            text = 'bb7-verify-key %s\nproof %s\n' % (tag, h) + tailr
            res.append(('rrba/' + fid, hashlib.sha256(text.encode()).hexdigest(), n, est_ms))
    man, _, _, _ = gen_halt.read_manifest(root)
    if man:
        fwh = ''.join('%s %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f))) for f in FRAMEWORK_HALT)
        tailh = fwh + 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0])
        for fid, (n, est_ms, h) in sorted(man.items()):
            text = 'bb7-verify-key v8-halt\nproof %s\n' % h + tailh
            res.append(('halt/' + fid, hashlib.sha256(text.encode()).hexdigest(), n, est_ms))
    man, _, _, _ = gen_accel.read_manifest(root)
    if man:
        fwa = ''.join('%s %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f))) for f in FRAMEWORK_ACCEL)
        taila = fwa + 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0])
        for fid, (n, est_ms, h) in sorted(man.items()):
            text = 'bb7-verify-key v10-accel\nproof %s\n' % h + taila
            res.append(('accel/' + fid, hashlib.sha256(text.encode()).hexdigest(), n, est_ms))
    man = gen_special.read_manifest(root)
    if man:
        rows, bad = gen_special.read_index(root)
        by = {gen_special.file_id(r): r for r in rows}
        if bad or set(by) != set(man):
            sys.exit('ledger.py: certs/special/ is inconsistent (run scripts/check_sources.py)')
        for fid, (n, est_ms, h) in sorted(man.items()):
            r = by[fid]
            text = 'bb7-verify-key v11-special\nproof %s\ncoq/special/%s.v %s\n' % (
                h, r['module'], sha(os.path.join(root, gen_special.SRC, r['module'] + '.v')))
            text += ''.join('%s.v %s\n' % (f, sha(os.path.join(root, 'coq', 'framework', f + '.v')))
                            for f in gen_special.FRAMEWORK + tuple(gen_special.uses(r)))
            text += 'busycoq %s\ncoq %s\n' % (busycoq_commit(root), coq_version.strip().split('\n')[0])
            res.append(('special/' + fid, hashlib.sha256(text.encode()).hexdigest(), n, est_ms))
    return res


def read_ledger(path):
    rows = collections.OrderedDict()
    if path and os.path.exists(path):
        for l in open(path):
            x = l.rstrip('\n').split('\t')
            if len(x) >= 6 and len(x[0]) == 64 and x[0] != 'key':
                rows.setdefault(x[0], x[:6])
    return rows


def write_ledger(path, rows):
    with open(path, 'w') as f:
        f.write(HEADER + ''.join('\t'.join(r) + '\n' for r in sorted(rows.values(), key=lambda r: (r[1], r[0]))))


def read_keys(path):
    return [(x[0], x[1], int(x[2]), int(x[3])) for x in (l.rstrip('\n').split('\t') for l in open(path)) if len(x) == 4]


def gh_output(**kv):
    out = os.environ.get('GITHUB_OUTPUT')
    lines = ''.join('%s=%s\n' % (k, v) for k, v in kv.items())
    if out:
        open(out, 'a').write(lines)
    sys.stdout.write(lines)


def pack(pending, est, target, cap, cores, max_jobs):
    """LPT: each file goes to the least loaded slot (of `cores` per job) that stays within `target`; a new job is
    opened when none fits; files that do not fit into max_jobs jobs (or exceed cap alone) are deferred."""
    jobs, deferred = [], []
    for r in pending:
        e = est(r[3]); best = None
        for j in jobs:
            s = min(range(cores), key=lambda i: j['slots'][i])
            if j['slots'][s] + e <= target and (best is None or j['slots'][s] < best[0]['slots'][best[1]]):
                best = (j, s)
        if best is None:
            if len(jobs) < max_jobs and e <= cap:
                jobs.append({'slots': [0.0] * cores, 'files': []}); best = (jobs[-1], 0)
            else:
                deferred.append(r); continue
        best[0]['slots'][best[1]] += e; best[0]['files'].append(r[0])
        best[0]['max_file_s'] = max(best[0].get('max_file_s', 0), e)
    return jobs, deferred


def cmd_keys(a):
    for f, k, n, c in keys(a.root, a.coq_version):
        print('%s\t%s\t%d\t%d' % (f, k, n, c))


def cmd_union(a):
    rows = collections.OrderedDict()
    for p in a.inputs:
        for k, r in read_ledger(p).items():
            rows.setdefault(k, r)
    write_ledger(a.out, rows)
    print('union: %d keys' % len(rows))


def cmd_plan(a):
    led = read_ledger(a.ledger)
    allk = keys(a.root, a.coq_version)
    pending = [r for r in allk if r[1] not in led]
    # budget per job: spread the work over up to max_jobs jobs, at least min_job_hours, at most job_hours each
    est = lambda c: c / 1000.0 * a.factor                         # seconds on one runner core
    total = sum(est(r[3]) for r in pending)
    cap = a.job_hours * 3600
    pending.sort(key=lambda r: -r[3])
    biggest = est(pending[0][3]) if pending else 0
    target = min(cap, max(a.min_job_hours * 3600, total / (a.cores * a.max_jobs), biggest))
    while True:
        jobs, deferred = pack(pending, est, target, cap, a.cores, a.max_jobs)
        if not deferred or target >= cap:
            break
        target = min(cap, target * 1.25)
    plan = {'coq_version': a.coq_version, 'factor': a.factor, 'cores': a.cores, 'target_s': target,
            'files_total': len(allk), 'lemmas_total': sum(r[2] for r in allk),
            'files_pending': len(pending), 'files_deferred': [r[0] for r in deferred],
            'jobs': [{'id': i, 'est_s': round(max(j['slots'])), 'max_file_s': round(j['max_file_s']),
                      'files': sorted(j['files'])} for i, j in enumerate(jobs)]}
    json.dump(plan, open(a.out, 'w'), indent=1)
    msg = ('plan: %d files (%d lemmas), %d in the ledger, %d pending (%.1f runner core-hours at factor %.2g), '
           '%d jobs (target %.0f min), %d deferred to a later run'
           % (len(allk), plan['lemmas_total'], len(allk) - len(pending), len(pending), total / 3600, a.factor,
              len(jobs), target / 60, len(deferred)))
    print(msg, file=sys.stderr)
    s = os.environ.get('GITHUB_STEP_SUMMARY')
    if s:
        open(s, 'a').write('### Plan\n\n%s\n' % msg)
    gh_output(pending=len(pending) - len(deferred), matrix=json.dumps([j['id'] for j in plan['jobs']]))


def cmd_job(a):
    plan = json.load(open(a.plan))
    j = plan['jobs'][a.id]
    if a.timeout:     # per-file time limit: 3x the largest estimate of the job, at least 30 min
        print(max(1800, 3 * j['max_file_s'])); return
    for f in j['files']:
        if f.startswith(('bouncers/', 'ctl/', 'rrba/', 'halt/', 'accel/', 'special/')):   # rendered by scripts/build.sh (gen_<family>.py) first
            print(os.path.join(a.root, '_build', f + '.v'))
        else:
            print(os.path.join(a.root, 'coq', 'proofs', f + '.v'))


def cmd_collect(a):
    km = {r[0]: r for r in read_keys(a.keys)}
    os.makedirs(a.out, exist_ok=True)
    date = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')
    ver, other, mem = [], [], []
    if os.path.exists(a.summary):
        for l in open(a.summary):
            x = l.rstrip('\n').split('\t')
            if len(x) < 4:
                continue
            rel, st, secs, msg = x[0], x[1], x[2], x[3]
            r = km.get(rel)
            if len(x) > 4 and x[4].isdigit():      # information only (scripts/ci/peakrss.py)
                mem.append('%s\t%s' % (rel, x[4]))
            if st == 'OK' and r is not None and msg == 'lemmas %d' % r[2]:
                ver.append('\t'.join((r[1], rel, str(r[2]), secs, date, a.run)))
            else:
                if st == 'OK':
                    st, msg = 'FAIL', 'checked lemma count differs from the index: %s' % msg
                other.append('\t'.join((rel, st, secs, msg, str(r[3]) if r else '0')))
    open(os.path.join(a.out, 'verified.tsv'), 'w').write(''.join(v + '\n' for v in ver))
    open(os.path.join(a.out, 'other.tsv'), 'w').write(''.join(o + '\n' for o in other))
    open(os.path.join(a.out, 'memory.tsv'), 'w').write(''.join(m + '\n' for m in mem))
    print('collect: %d verified, %d not verified' % (len(ver), len(other)))


def cmd_merge(a):
    led = read_ledger(a.ledger)
    km = {r[1]: r for r in read_keys(a.keys)}
    plan = json.load(open(a.plan)) if a.plan and os.path.exists(a.plan) else {'files_deferred': [], 'jobs': []}
    new = 0; other = []; cost = secs = nrate = 0
    for d in a.dirs:
        for p in glob.glob(os.path.join(d, '**', 'verified.tsv'), recursive=True):
            for l in open(p):
                x = l.rstrip('\n').split('\t')
                if len(x) != 6:
                    continue
                if x[0] not in led:
                    led[x[0]] = x; new += 1
                if x[0] in km and int(x[3]) > 0:
                    cost += km[x[0]][3]; secs += int(x[3]); nrate += 1
        for p in glob.glob(os.path.join(d, '**', 'other.tsv'), recursive=True):
            other += [l.rstrip('\n').split('\t') for l in open(p) if l.strip()]
    write_ledger(a.out_ledger, led)
    planned = set(f for j in plan['jobs'] for f in j['files'])
    reported = set()
    for d in a.dirs:
        for p in glob.glob(os.path.join(d, '**', '*.tsv'), recursive=True):
            for l in open(p):
                x = l.rstrip('\n').split('\t')
                if p.endswith('verified.tsv') and len(x) == 6: reported.add(x[1])
                elif p.endswith('other.tsv') and len(x) >= 2: reported.add(x[0])
    missing = sorted(planned - reported)          # job died before uploading
    allk = list(km.values())
    vf = [r for r in allk if r[1] in led]
    fails = [o for o in other if o[1] == 'FAIL']
    tmo = [o for o in other if o[1] in ('TIMEOUT', 'SKIP')]
    now = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d %H:%M UTC')
    md = ['# Continuous verification: ledger summary', '',
          'Updated %s by run %s.' % (now, a.run), '',
          '| | verified | total |', '|---|---|---|',
          '| proof files | %d | %d |' % (len(vf), len(allk)),
          '| lemmas | %d | %d |' % (sum(r[2] for r in vf), sum(r[2] for r in allk)), '',
          'This run: %d files newly verified, %d failed, %d timed out or not started, %d not reported, %d deferred.'
          % (new, len(fails), len(tmo), len(missing), len(plan['files_deferred']))]
    if secs and cost:
        md += ['', 'Measured speed this run: runner time / reference estimate = %.2f (the planner factor; '
               '%d files, %.1f core-hours).' % (secs / (cost / 1000.0), nrate, secs / 3600)]
    mem = []
    for d in a.dirs:
        for p in glob.glob(os.path.join(d, '**', 'memory.tsv'), recursive=True):
            mem += [(int(m), f) for f, m in (l.rstrip('\n').split('\t') for l in open(p))]
    if mem:
        fam = {}
        for m, f in mem:
            fam.setdefault(f.split('/')[0] if f.count('/') > 1 else 'bitpack', []).append(m)
        md += ['', '## Peak memory of coqc in this run (MB per file; a job compiles up to 4 files at a time)', '',
               '| family | files | median | max |', '|---|---|---|---|'] + \
              ['| %s | %d | %d | %d |' % (k, len(v), sorted(v)[len(v) // 2], max(v)) for k, v in sorted(fam.items())] + \
              ['', 'Largest: ' + ', '.join('`%s` %d' % (f, m) for m, f in sorted(mem, reverse=True)[:10])]
    if fails:
        md += ['', '## Failed (not added to the ledger)', ''] + ['- `%s`: %s' % (o[0], o[3]) for o in fails]
    if tmo:
        md += ['', '## Timed out or not started (retried in the next run)', ''] + \
              ['- `%s`: %s (%s s)' % (o[0], o[3], o[2]) for o in tmo[:200]]
    if missing:
        md += ['', '## Planned but not reported (job lost; retried in the next run)', ''] + \
              ['- `%s`' % f for f in missing[:200]]
    open(a.out_summary, 'w').write('\n'.join(md) + '\n')
    print('\n'.join(md))
    gh_output(new=new, failed=len(fails), verified_files=len(vf), total_files=len(allk))
    sys.exit(1 if fails else 0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=ROOT_DEFAULT)
    sp = ap.add_subparsers(dest='cmd', required=True)
    p = sp.add_parser('keys'); p.add_argument('--coq-version', required=True)
    p = sp.add_parser('union'); p.add_argument('out'); p.add_argument('inputs', nargs='*')
    p = sp.add_parser('plan'); p.add_argument('--ledger'); p.add_argument('--coq-version', required=True)
    p.add_argument('--out', required=True); p.add_argument('--max-jobs', type=int, default=200)
    p.add_argument('--job-hours', type=float, default=5.0); p.add_argument('--min-job-hours', type=float, default=1.0)
    p.add_argument('--factor', type=float, default=2.0); p.add_argument('--cores', type=int, default=4)
    p = sp.add_parser('job'); p.add_argument('plan'); p.add_argument('id', type=int)
    p.add_argument('--timeout', action='store_true', help='print the per-file time limit instead of the files')
    p = sp.add_parser('collect'); p.add_argument('--keys', required=True); p.add_argument('--summary', required=True)
    p.add_argument('--run', required=True); p.add_argument('--out', required=True)
    p = sp.add_parser('merge'); p.add_argument('--ledger'); p.add_argument('--keys', required=True)
    p.add_argument('--plan'); p.add_argument('--run', default='')
    p.add_argument('--out-ledger', required=True); p.add_argument('--out-summary', required=True)
    p.add_argument('dirs', nargs='*')
    a = ap.parse_args()
    a.root = os.path.abspath(a.root)
    {'keys': cmd_keys, 'union': cmd_union, 'plan': cmd_plan, 'job': cmd_job,
     'collect': cmd_collect, 'merge': cmd_merge}[a.cmd](a)


if __name__ == '__main__':
    main()
