#!/usr/bin/env python3
"""gen_bouncers.py: render the bouncer proof files from certs/bouncers/ (coq/framework/BouncersT72I.v, or
coq/framework/BouncersPF.v for certificates with the chunked-prefix parameters).

The bouncer proof files are not committed (about 2.2 GB of text). They are a pure, deterministic function of the
committed certificates certs/bouncers/<shard>.certs.gz and are rendered on demand into _build/bouncers/. The
manifest certs/bouncers/files.tsv lists every file with its lemma count, estimated compile time and the sha256 of
its text; `render` refuses to write a file whose text differs from the manifest, and `check` re-renders everything
and compares, so a proof file that is compiled is always exactly the one the committed data determines.

usage: scripts/gen_bouncers.py [--root R] render [--out DIR] [FILE ...]
         write the proof files (default: all) to DIR (default _build/bouncers) as DIR/<shard>/<file>.v;
         FILE is a file id <shard>/<file>, bouncers/<shard>/<file> or a path ending in <shard>/<file>.v
       scripts/gen_bouncers.py [--root R] check [-j N]
         validate every certificate, re-render every file and compare with the manifest; check that no machine
         has two certificates, that the machine set matches the manifest's count and sha256, and that no bouncer
         machine also has a TC/CYCLER certificate (certs/*.tsv) or is listed as a halter (halters/*.tsv)
       scripts/gen_bouncers.py [--root R] manifest [-j N]
         rewrite certs/bouncers/files.tsv from the certificates (maintainers only)
       scripts/gen_bouncers.py [--root R] locate TM
         print the file id and lemma name of a machine

Certificate line (bouncer7 --certs, one machine per line, gzip-compressed per shard):
    <tm> <dir L|R> <n0> <n1> [(w, r); ...] [(k, n); ...]
(either list may be empty, `[]`; this happens for a few stage-2 shift lists)
or, written by bouncer7 --certs ... --pf (or tools/bouncers/pfparams.c), with the four parameters of the chunked n0
prefix of coq/framework/BouncersPF.v after n1:
    <tm> <dir L|R> <n0> <n1> <m> <k> <nl> <nr> [(w, r); ...] [(k, n); ...]
All lines of one shard must have the same form. Every line becomes exactly one lemma (i = position in the file,
from 1):

    Definition sp_<i> : list (N * N) := [(w, r); ...]%N.
    Definition sh_<i> : list (N * N) := [(k, n); ...]%N.
    Lemma nh_<i>: ~halts (TM_from_str "<tm>") c0.
    Proof. apply (verify_bouncer_t72i_correct _ <dir> <n0>%N <n1>%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.

resp., for a line with the prefix parameters (the file imports BouncersPF instead of BouncersT72I),

    Proof. apply (verify_bouncer_pf72i_correct _ <dir> <m>%N <k>%N <nl>%N <nr>%N <n1>%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.

(n0 is then not an argument of the checker: the prefix is m chunk macro steps, a conversion to a ctape with nl / nr
cells left / right of the head and k single steps, which is n0 steps when the parameters are right),
and every file ends with  Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.
The certificate values are hints only: a wrong value makes Qed fail and can never produce a false lemma.

Stages: the bouncer run had two stages, and run C2 adds a third. Stage 1 shards are s0000 ... s0999; stage 2 (the
machines of slice sNNNN that stage 1 left undecided, run again with larger decider limits) are s0000_s2 ...
s0999_s2. A stage-2 shard exists only if stage 2 decided at least one machine of that slice. Stage 3 is run C2
(tools/bouncers/run_shard.sh s5: the machines left after the CTL stages, with the larger "L1" decider limits); its
certificates always carry the prefix parameters (BouncersPF), and its shards are c2_00 ... c2_89, shard c2_NN
holding the certificates of the run shards cNN00 ... cNN99 in that order (scripts/make_bouncer_certs.py --mode s5).
The manifest states the count and set sha256 of every stage (`# stage <k> machines <n> sha256 <h>`) besides that of
all bouncer machines; a machine may have only one bouncer certificate in the whole directory.

Packing (deterministic, depends only on the certificate lines): per shard, the machines are sorted by estimated
Qed time and then by TM; files are filled in this order and closed when the estimate reaches TARGET_S[stage]
seconds or the file has MAX_PER_FILE lemmas. Files are <shard>/<shard>_X<nnnn>.v. The estimate (reference machine:
one core, Coq 8.20.1, the same unit as scripts/gen_bitpack.py) is
    EST_LEMMA + n0 * EST_N0 + n1 * EST_N1 per lemma, + FILE_S per file
(with the prefix parameters: EST_LEMMA_PF + n0 * EST_N0_PF + n1 * EST_N1; the chunked prefix runs about 2e8 steps/s
after building its tables in about 0.1 s).
(Stage-2 certificates take about 20 times as long to check, about 40 s per lemma on the reference machine, so their
files are larger: TARGET_S is 300 s for stage 2. Stage-3 lemmas take a few seconds to about 20 minutes, mostly in
the n1 part; TARGET_S is 600 s, so the heaviest lemmas end up in files of one or a few lemmas.)
"""
import argparse, gzip, hashlib, os, re, sys

TARGET_S = {1: 60.0, 2: 300.0, 3: 600.0}
MAX_PER_FILE = 100
FILE_S = 1.0
EST_LEMMA = 0.06
EST_N0 = 1.25e-7
EST_N1 = 2.8e-7
EST_LEMMA_PF = 0.16
EST_N0_PF = 5e-9

SHARDRE = re.compile(r'^(?:s\d{4}(?:_s2)?|c2_\d{2})$')
TMRE = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
PAIRS = r'\[(?:\(\d+, \d+\)(?:; \(\d+, \d+\))*)?\]'     # may be empty (stage 2 has a few `[]` shift lists)
CERTRE = re.compile(r'^(' + TMRE + r') ([LR]) (0|[1-9]\d*) (0|[1-9]\d*) (' + PAIRS + r') (' + PAIRS + r')$')
NUM = r'(0|[1-9]\d*)'
CERTRE_PF = re.compile(r'^(' + TMRE + r') ([LR]) ' + ' '.join([NUM] * 6) + r' (' + PAIRS + r') (' + PAIRS + r')$')
NUMRE = re.compile(r'\b0\d')
MANIFEST = os.path.join('certs', 'bouncers', 'files.tsv')
MHEADER = 'file\tlemmas\test_ms\tsha256\n'

HDR = """(* BB(7) holdouts: non-halting by the bouncer checker (coq/framework/BouncersT72I.v: verify_bouncer_t72i_correct).
   Generated by scripts/gen_bouncers.py from %s; do not edit. *)
From BusyCoq Require Import BouncersT72I.
From BusyCoq Require Import Individual72.
Require Import String NArith List. Import ListNotations. Open Scope string.
"""
PROOF = ('Proof. apply (verify_bouncer_t72i_correct _ %s %s%%N %s%%N sp_%d sh_%d). '
         'vm_cast_no_check (eq_refl true). Time Qed.')
HDR_PF = """(* BB(7) holdouts: non-halting by the bouncer checker with the chunked n0 prefix
   (coq/framework/BouncersPF.v: verify_bouncer_pf72i_correct).
   Generated by scripts/gen_bouncers.py from %s; do not edit. *)
From BusyCoq Require Import BouncersPF.
From BusyCoq Require Import Individual72.
Require Import String NArith List. Import ListNotations. Open Scope string.
"""
PROOF_PF = ('Proof. apply (verify_bouncer_pf72i_correct _ %s %s%%N %s%%N %s%%N %s%%N %s%%N sp_%d sh_%d). '
            'vm_cast_no_check (eq_refl true). Time Qed.')


def is_pf(c):
    """True for a certificate with the chunked-prefix parameters (10 fields)"""
    return len(c) == 10


def stage(shard):
    """1 for a stage-1 shard sNNNN, 2 for a stage-2 shard sNNNN_s2, 3 for a stage-3 (run C2) shard c2_NN"""
    if shard.startswith('c2_'):
        return 3
    return 2 if shard.endswith('_s2') else 1


def est(c):
    if is_pf(c):
        return EST_LEMMA_PF + int(c[2]) * EST_N0_PF + int(c[3]) * EST_N1
    return EST_LEMMA + int(c[2]) * EST_N0 + int(c[3]) * EST_N1


def lemma(i, c):
    if is_pf(c):
        tm, d, n0, n1, m, k, nl, nr, sp, sh = c
        proof = PROOF_PF % (d, m, k, nl, nr, n1, i, i)
    else:
        tm, d, n0, n1, sp, sh = c
        proof = PROOF % (d, n0, n1, i, i)
    return ('Definition sp_%d : list (N * N) := %s%%N.\n' % (i, sp) +
            'Definition sh_%d : list (N * N) := %s%%N.\n' % (i, sh) +
            'Lemma nh_%d: ~halts (TM_from_str "%s") c0.\n' % (i, tm) +
            proof + '\n')


def source(shard):
    return 'certs/bouncers/%s.certs.gz' % shard


def render(src, certs):
    """the text of one proof file; src is named in its header comment. All certificates must have the same form."""
    pf = [is_pf(c) for c in certs]
    if any(pf) and not all(pf):
        raise ValueError('a proof file cannot mix certificates with and without the prefix parameters')
    return ((HDR_PF if any(pf) else HDR) % src + ''.join(lemma(i, c) for i, c in enumerate(certs, 1)) +
            'Definition ALL := (%s).\nPrint Assumptions ALL.\n' % ', '.join('nh_%d' % i for i in range(1, len(certs) + 1)))


def shards(root):
    d = os.path.join(root, 'certs', 'bouncers')
    if not os.path.isdir(d):
        return []
    res = []
    for f in sorted(os.listdir(d)):
        if f.endswith('.certs.gz'):
            res.append(f[:-len('.certs.gz')])
    return res


def pf_params(tm, d, n0):
    """(m, k, nl, nr) of the chunked prefix after n0 steps (None if the machine halts first): a plain simulation that
    counts the exits from chunks of 10 cells (chunk 0 = cells 0..9, head on cell 0; dir R = mirrored machine), the
    same rules as tools/bouncers/pfparams.c and bouncer7 --pf. Slow (pure Python): for tests and small n0 only."""
    tr = {}
    for q, g in enumerate(tm.split('_')):
        for b in range(2):
            t = g[3 * b:3 * b + 3]
            if t[0] != '-':
                mv = 1 if t[1] == 'R' else -1
                tr[(q, b)] = (int(t[0]), -mv if d == 'R' else mv, ord(t[2]) - 65)
    tape, pos, mn, mx, q, chunk = {}, 0, 0, 0, 0, 0
    m = tm_exit = nl = nr = 0
    for t in range(1, n0 + 1):
        x = tr.get((q, tape.get(pos, 0)))
        if x is None:
            return None
        tape[pos] = x[0]; pos += x[1]; q = x[2]
        mn = min(mn, pos); mx = max(mx, pos)
        if pos // 10 != chunk:
            chunk = pos // 10; m += 1; tm_exit = t; nl = pos - mn; nr = mx - pos
    return m, n0 - tm_exit, nl, nr


def shard_is_pf(root, shard):
    """True if the certificates of the shard carry the chunked-prefix parameters (judged by the first line; read_shard
    rejects a shard with both forms)"""
    with gzip.open(os.path.join(root, 'certs', 'bouncers', shard + '.certs.gz'), 'rt', encoding='ascii') as f:
        return bool(CERTRE_PF.match(f.readline().rstrip('\n')))


def read_shard(root, shard, bad):
    """[(tm, dir, n0, n1, sp, sh)] or, for certificates with the prefix parameters,
    [(tm, dir, n0, n1, m, k, nl, nr, sp, sh)] in file order; problems are appended to bad."""
    if not SHARDRE.match(shard):
        bad.append('unexpected certificate file certs/bouncers/%s.certs.gz' % shard)
        return []
    p = os.path.join(root, 'certs', 'bouncers', shard + '.certs.gz')
    out = []
    with gzip.open(p, 'rt', encoding='ascii', newline='') as f:
        text = f.read()
    if text and not text.endswith('\n'):
        bad.append('%s: no final newline' % p)
    for ln, l in enumerate(text.split('\n')[:-1], 1):
        m = CERTRE.match(l) or CERTRE_PF.match(l)
        if not m:
            bad.append('certs/bouncers/%s.certs.gz:%d: malformed certificate line' % (shard, ln)); continue
        if NUMRE.search(m.group(len(m.groups()) - 1) + m.group(len(m.groups()))):
            bad.append('certs/bouncers/%s.certs.gz:%d: number with a leading zero' % (shard, ln)); continue
        if stage(shard) == 3 and not is_pf(m.groups()):
            bad.append('certs/bouncers/%s.certs.gz:%d: stage-3 certificate without the prefix parameters'
                       % (shard, ln)); continue
        if out and is_pf(out[0]) != is_pf(m.groups()):
            bad.append('certs/bouncers/%s.certs.gz:%d: lines with and without the prefix parameters in one shard'
                       % (shard, ln)); continue
        out.append(m.groups())
    return out


def plan_shard(shard, certs):
    """[(file id, [certs])] for one shard."""
    part = sorted(certs, key=lambda c: (est(c), c[0]))
    groups, cur, e = [], [], FILE_S
    for c in part:
        cur.append(c); e += est(c)
        if e >= TARGET_S[stage(shard)] or len(cur) >= MAX_PER_FILE:
            groups.append(cur); cur, e = [], FILE_S
    if cur:
        groups.append(cur)
    return [('%s/%s_X%04d' % (shard, shard, k), g) for k, g in enumerate(groups, 1)]


def file_est_ms(g):
    return int(round((FILE_S + sum(est(c) for c in g)) * 1000))


def shard_files(args):
    """worker: (shard, [(file, lemmas, est_ms, sha256)], [tm], problems)"""
    root, shard = args
    bad = []
    certs = read_shard(root, shard, bad)
    rows = []
    for fid, g in plan_shard(shard, certs):
        h = hashlib.sha256(render(source(shard), g).encode('ascii')).hexdigest()
        rows.append((fid, len(g), file_est_ms(g), h))
    return shard, rows, [c[0] for c in certs], bad


def read_manifest(root):
    """({file id: (lemmas, est_ms, sha256)}, machines, set sha256); ({}, 0, '') if there is no manifest."""
    p = os.path.join(root, MANIFEST)
    if not os.path.exists(p):
        return {}, 0, ''
    rows, n, h = {}, 0, ''
    for l in open(p):
        if l.startswith('#'):
            m = re.match(r'^# machines (\d+) sha256 ([0-9a-f]{64})$', l.rstrip('\n'))
            if m:
                n, h = int(m.group(1)), m.group(2)
            continue
        x = l.rstrip('\n').split('\t')
        if x[0] == 'file' or len(x) != 4:
            continue
        rows[x[0]] = (int(x[1]), int(x[2]), x[3])
    return rows, n, h


def read_stages(root):
    """{stage: (machines, set sha256)} from the '# stage' lines of the manifest ({} if there are none)"""
    p = os.path.join(root, MANIFEST)
    res = {}
    if os.path.exists(p):
        for l in open(p):
            m = re.match(r'^# stage (\d+) machines (\d+) sha256 ([0-9a-f]{64})$', l.rstrip('\n'))
            if m:
                res[int(m.group(1))] = (int(m.group(2)), m.group(3))
    return res


def stage_sets(tms_by_shard):
    """{stage: (machines, set sha256)} computed from {shard: [tm]}"""
    by = {}
    for sh, t in tms_by_shard.items():
        by.setdefault(stage(sh), []).extend(t)
    return {k: (len(v), set_hash(v)) for k, v in sorted(by.items())}


def all_files(root, jobs, per_shard=None):
    """run shard_files over every shard (in parallel); returns ([rows], [tms], [problems]).
    If per_shard is a dict, it receives {shard: [tm]}."""
    tasks = [(root, s) for s in shards(root)]
    if jobs > 1 and len(tasks) > 1:
        import multiprocessing
        with multiprocessing.Pool(jobs) as pool:
            res = pool.map(shard_files, tasks, chunksize=4)
    else:
        res = [shard_files(t) for t in tasks]
    rows, tms, bad = [], [], []
    for sh, r, t, b in sorted(res):
        rows += r; tms += t; bad += b
        if per_shard is not None:
            per_shard[sh] = t
    return rows, tms, bad


def set_hash(tms):
    return hashlib.sha256(''.join(t + '\n' for t in sorted(tms)).encode('ascii')).hexdigest()


def other_claims(root):
    """{tm: where} for the TC/CYCLER certificates and the halters tables."""
    res = {}
    import glob
    for f in sorted(glob.glob(os.path.join(root, 'certs', '*.tsv'))):
        for l in open(f):
            tm = l.split('\t', 1)[0]
            if tm != 'tm':
                res.setdefault(tm, os.path.relpath(f, root))
    for f in sorted(glob.glob(os.path.join(root, 'halters', '*.tsv'))):
        for l in open(f):
            tm = l.split('\t', 1)[0]
            if tm != 'tm':
                res.setdefault(tm, os.path.relpath(f, root))
    return res


def norm_id(s):
    s = s.replace('\\', '/')
    if s.endswith('.v'):
        s = s[:-2]
    parts = s.split('/')
    if len(parts) < 2:
        raise ValueError('not a bouncer file id: %s' % s)
    return '/'.join(parts[-2:])


def cmd_render(a):
    man, _, _ = read_manifest(a.root)
    if not man:
        sys.exit('gen_bouncers.py: no manifest %s' % MANIFEST)
    want = None
    if a.files:
        want = set(norm_id(f) for f in a.files)
        unknown = sorted(want - set(man))
        if unknown:
            sys.exit('gen_bouncers.py: not in the manifest: %s' % ' '.join(unknown[:5]))
    sel = sorted(set(f.split('/')[0] for f in (want or man)))
    n = 0
    for shard in sel:
        bad = []
        certs = read_shard(a.root, shard, bad)
        if bad:
            sys.exit('gen_bouncers.py: %s' % bad[0])
        planned = plan_shard(shard, certs)
        ids = set(f for f, _ in planned)
        mine = set(f for f in man if f.split('/')[0] == shard)
        if ids != mine:
            sys.exit('gen_bouncers.py: the files of shard %s differ from the manifest (run check)' % shard)
        for fid, g in planned:
            if want is not None and fid not in want:
                continue
            text = render(source(shard), g)
            if hashlib.sha256(text.encode('ascii')).hexdigest() != man[fid][2] or len(g) != man[fid][0]:
                sys.exit('gen_bouncers.py: rendering of %s differs from the manifest (run check)' % fid)
            p = os.path.join(a.out, fid + '.v')
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if not os.path.exists(p) or open(p, encoding='ascii').read() != text:
                with open(p + '.tmp', 'w', encoding='ascii') as f:
                    f.write(text)
                os.replace(p + '.tmp', p)
            n += 1
    print('gen_bouncers: %d files rendered to %s' % (n, os.path.relpath(a.out, a.root)), file=sys.stderr)


def check(root, jobs):
    """(one-line summary, [problems]) of the complete check (see the module docstring)"""
    man, mn, mh = read_manifest(root)
    per = {}
    rows, tms, bad = all_files(root, jobs, per)
    if not man:
        bad.append('missing manifest %s' % MANIFEST)
    seen = set()
    for r in rows:
        m = man.get(r[0])
        if m is None:
            bad.append('file %s is not in the manifest' % r[0])
        elif (r[1], r[2], r[3]) != m:
            bad.append('file %s: lemmas/estimate/sha256 differ from the manifest' % r[0])
        seen.add(r[0])
    for f in man:
        if f not in seen:
            bad.append('manifest file %s is not rendered from the certificates' % f)
    if len(set(tms)) != len(tms):
        bad.append('%d machines have more than one bouncer certificate' % (len(tms) - len(set(tms))))
    h = set_hash(tms)
    if (len(tms), h) != (mn, mh):
        bad.append('machine set: %d machines, sha256 %s; the manifest says %d, %s' % (len(tms), h, mn, mh))
    st, mst = stage_sets(per), read_stages(root)
    if mst or set(st) - {1}:            # a stage-1-only manifest may omit the stage lines
        if st != mst:
            bad.append('per-stage machine sets %s differ from the manifest %s'
                       % (' '.join('%d:%d' % (k, v[0]) for k, v in st.items()),
                          ' '.join('%d:%d' % (k, v[0]) for k, v in sorted(mst.items()))))
    oth = other_claims(root)
    ov = sorted(t for t in set(tms) if t in oth)
    for t in ov[:20]:
        bad.append('bouncer machine %s also in %s' % (t, oth[t]))
    if len(ov) > 20:
        bad.append('... %d machines in total also have a TC/CYCLER certificate or a halters row' % len(ov))
    return ('gen_bouncers check: %d shards, %d files, %d lemmas, machine set sha256 %s%s, %d problems'
            % (len(set(r[0].split('/')[0] for r in rows)), len(rows), len(tms), h,
               ''.join('; stage %d: %d lemmas, sha256 %s' % (k, v[0], v[1]) for k, v in st.items()), len(bad))), bad


def cmd_check(a):
    msg, bad = check(a.root, a.jobs)
    print(msg)
    for b in bad[:100]:
        print('PROBLEM', b)
    return 1 if bad else 0


def cmd_manifest(a):
    per = {}
    rows, tms, bad = all_files(a.root, a.jobs, per)
    if bad:
        for b in bad[:100]:
            print('PROBLEM', b)
        sys.exit('gen_bouncers.py: invalid certificates, nothing written')
    if len(set(tms)) != len(tms):
        sys.exit('gen_bouncers.py: duplicate machines, nothing written')
    p = os.path.join(a.root, MANIFEST)
    with open(p + '.tmp', 'w') as f:
        f.write('# machines %d sha256 %s\n' % (len(tms), set_hash(tms)))
        for k, (n, h) in stage_sets(per).items():
            f.write('# stage %d machines %d sha256 %s\n' % (k, n, h))
        f.write(MHEADER)
        for r in rows:
            f.write('%s\t%d\t%d\t%s\n' % r)
    os.replace(p + '.tmp', p)
    print('gen_bouncers: manifest with %d files, %d machines' % (len(rows), len(tms)), file=sys.stderr)


def cmd_locate(a):
    for shard in shards(a.root):
        bad = []
        certs = read_shard(a.root, shard, bad)
        if any(c[0] == a.tm for c in certs):
            for fid, g in plan_shard(shard, certs):
                for i, c in enumerate(g, 1):
                    if c[0] == a.tm:
                        print('bouncers/%s\tnh_%d' % (fid, i)); return 0
    print('not found', file=sys.stderr)
    return 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    sp = ap.add_subparsers(dest='cmd', required=True)
    p = sp.add_parser('render'); p.add_argument('--out'); p.add_argument('files', nargs='*')
    p = sp.add_parser('check'); p.add_argument('-j', '--jobs', type=int, default=min(8, os.cpu_count() or 1))
    p = sp.add_parser('manifest'); p.add_argument('-j', '--jobs', type=int, default=min(8, os.cpu_count() or 1))
    p = sp.add_parser('locate'); p.add_argument('tm')
    a = ap.parse_args()
    a.root = os.path.abspath(a.root)
    if a.cmd == 'render':
        a.out = os.path.abspath(a.out or os.path.join(a.root, '_build', 'bouncers'))
    sys.exit({'render': cmd_render, 'check': cmd_check, 'manifest': cmd_manifest, 'locate': cmd_locate}[a.cmd](a) or 0)


if __name__ == '__main__':
    main()
