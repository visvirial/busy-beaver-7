#!/usr/bin/env python3
"""gen_ctl.py: render the CTL proof files from certs/ctl/ (busycoq's CTL.v deciders, coq/framework/CTL72.v).

Like the bouncer files (scripts/gen_bouncers.py), the CTL proof files are not committed. They are a pure,
deterministic function of the committed certificates certs/ctl/<shard>.certs.gz and are rendered on demand into
_build/ctl/. The manifest certs/ctl/files.tsv lists every file with its lemma count, estimated compile time and the
sha256 of its text; `render` refuses to write a file whose text differs from the manifest, and `check` re-renders
everything and compares.

usage: scripts/gen_ctl.py [--root R] render [--out DIR] [FILE ...]
         write the proof files (default: all) to DIR (default _build/ctl) as DIR/<shard>/<file>.v;
         FILE is a file id <shard>/<file>, ctl/<shard>/<file> or a path ending in <shard>/<file>.v
       scripts/gen_ctl.py [--root R] check [-j N]
         validate every certificate, re-render every file and compare with the manifest; check that no machine
         has two certificates, that the machine set (and that of every stage) matches the manifest's count and
         sha256, and that no CTL machine also has a TC/CYCLER certificate (certs/*.tsv), a bouncer certificate
         (certs/bouncers/) or a row in halters/*.tsv
       scripts/gen_ctl.py [--root R] manifest [-j N]
         rewrite certs/ctl/files.tsv from the certificates (maintainers only)
       scripts/gen_ctl.py [--root R] locate TM
         print the file id and lemma name of a machine

Certificate line (one machine per line, gzip-compressed per shard; the decider parameters exactly as
`main.cpp to_coq` of ccz181078/TM prints them inside `solve_cert (...)`, with the limits maxT/maxS possibly raised):
    <tm> <constructor> <n> <n> ...
where <constructor> is a constructor of busycoq's DeciderParameter (CTL.v) with only N arguments, or NG, whose last
argument is a bool:
    CPS_LRU_FAR maxT maxS bsz bmaxT len1 len2 len3 LRU_n
    RWL_mod_FAR maxT maxS bsz bmaxT mnc mod len1 len2
    CPS_LRU     simT maxT maxS bsz bmaxT len1 len2 len3 LRU_n
    RWL_mod     simT maxT maxS bsz bmaxT mnc mod len1 len2
    RNGS_mod_QSym_FAR  maxT maxS len1 len2 LRU_n mnc mod NG_n len_h bs_n
    NG          simT maxT maxS NG_n len1 len2 LRU_n asth       (n-gram CPS with history; asth = true or false)
Every line becomes exactly one lemma (i = position in the file, from 1):

    Lemma nh_<i>: ~halts (TM_from_str "<tm>") c0.
    Proof. rewrite halts_halts'. apply (decide_nonhalt_spec _ (<constructor> <n> ...)). vm_cast_no_check (eq_refl true). Time Qed.

and every file ends with  Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.
Heavy lemmas (a FAR constructor, CPS_LRU_FAR / RWL_mod_FAR / RNGS_mod_QSym_FAR, with maxT >= CPS_MIN_MAXT) are
rendered with coq/framework/CTLIter72.v instead:

    Proof. rewrite halts_halts'. apply (decide_nonhalt_cps_spec _ (<constructor> <n> ...)). vm_cast_no_check (eq_refl true). Time Qed.

decide_nonhalt_cps runs the same FAR closure with a continuation-passing fuel iterator in place of N_iter_until,
which keeps the vm_compute memory bounded (see CTLIter72.v); a file with at least one such lemma has the header
HDR_CPS (one more import line, From BusyCoq Require Import CTLIter72.). Every other file is rendered exactly as
before, byte for byte.
`decide_nonhalt_spec : decide_nonhalt tm arg = true -> ~halts' tm c0` and `halts_halts'` are busycoq's (CTL.v,
DHTM.v); the certificate values are hints only: a wrong value makes Qed fail and can never produce a false lemma.

Shards and stages: stage A of the CTL run applied a cascade of decider configurations to the BB(7) holdouts in
chunks of 5,000 machines (c0000 ... c2396); shard aNNN holds the machines decided in chunks c(10*NNN) ...
c(10*NNN+9). A later stage X would use shards xNNN. The manifest states the count and set sha256 of every stage
(`# stage <letter> machines <n> sha256 <h>`) besides that of all CTL machines; a machine may have only one CTL
certificate in the whole directory.

Packing (deterministic, depends only on the certificate lines): per shard, the machines are sorted by estimated
Qed time and then by TM; files are filled in this order and closed when the estimate reaches TARGET_S seconds or
the file has MAX_PER_FILE lemmas. Files are <shard>/<shard>_C<nnnn>.v. The estimate (reference machine: one core,
Coq 8.20.1, the same unit as scripts/gen_bouncers.py) is EST_FILE per file plus, per lemma,
    EST_BASE[constructor] + maxT * EST_T[constructor]
(fitted on the stage-A test compiles; see est()). Later stages may override EST_T (EST_T_STAGE, fitted on that
stage's Coq check); stage A keeps the constants above, so its packing does not change.
"""
import argparse, gzip, hashlib, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_bouncers  # noqa: E402

TARGET_S = 120.0
MAX_PER_FILE = 100
EST_FILE = 2.5                         # loading CTL72 and its dependencies
# per-lemma estimate: base seconds + seconds per unit of maxT (calibrated on stage A test compiles, Coq 8.20.1)
# (the Qed time is the work the decider actually does, which is usually far below the limit maxT. Stage-A test:
# FAR lemmas 1.3 s on average on the reference machine at maxT = 200000, about 2.7 s at maxT = 2000000 (retries);
# CTL lemmas (simT > 0) 0.01 - 0.5 s; loading CTL72 2.5 s per file)
# RNGS_mod_QSym_FAR (stage C): test compiles of 81 lemmas at maxT 2e6 took 17 s on average (0.2 - 263 s), so
# 1e-5 s per unit of maxT (~21 s per lemma, files of about 5 lemmas).
EST_BASE = {'CPS_LRU_FAR': 1.1, 'RWL_mod_FAR': 1.1, 'CPS_LRU': 0.05, 'RWL_mod': 0.1, 'RNGS_mod_QSym_FAR': 1.1, 'NG': 0.5}
EST_T = {'CPS_LRU_FAR': 1e-6, 'RWL_mod_FAR': 1e-6, 'CPS_LRU': 1e-6, 'RWL_mod': 1e-6, 'RNGS_mod_QSym_FAR': 1e-5, 'NG': 0.0}
# per-stage override of EST_T. Stage B (FAR, decider maxT 1e6, certificates maxT 2e6) needs far more Qed work per
# unit of maxT than stage A: its Coq check measured 24.8 s per lemma on average (86,366 lemmas, max 242 s; retries
# at maxT 2e7 119 s), and a file of 40 such lemmas needed 2.7 GB of RAM. 1.2e-5 s per unit of maxT gives ~25 s per
# lemma, i.e. files of about 4-5 lemmas (~1.1 GB).
# Stage C (RNGS_mod_QSym_FAR only, certificates maxT 2e6, retries 2e7 / 2e8): its Coq check measured 9.8 s per
# lemma on average at maxT 2e6 (169,498 lemmas, max 264 s), 134 s at 2e7 (max 676 s) and 690 s at 2e8 (max
# 1,440 s), so 4e-6 s per unit of maxT (~9 s per lemma): files of at most 13 lemmas, median about 110 s.
# Stage D (RNGS_mod_QSym_FAR only, same limits): 27.8 s per lemma on average at maxT 2e6 (76,635 lemmas, max 215 s),
# 97 s at 2e7 (max 621 s) and 811 s at 2e8 (max 1,293 s), so 1.3e-5 s per unit of maxT: files of at most 5 lemmas.
# Stage J: 98 RWL_mod_FAR lemmas at maxT 2e6 took 9 s on average (max 23 s), so 4e-6 s per unit of maxT.
# NG (stage I): 532 lemmas took 0.2 to 1.1 s, whatever the limits are.
EST_T_STAGE = {'b': {'CPS_LRU_FAR': 1.2e-5, 'RWL_mod_FAR': 1.2e-5}, 'c': {'RNGS_mod_QSym_FAR': 4e-6},
               'd': {'RNGS_mod_QSym_FAR': 1.3e-5}, 'j': {'RWL_mod_FAR': 4e-6}}
ARITY = {'CPS_LRU_FAR': 8, 'RWL_mod_FAR': 8, 'CPS_LRU': 9, 'RWL_mod': 9, 'RNGS_mod_QSym_FAR': 10, 'NG': 8}
MAXT_POS = {'CPS_LRU_FAR': 0, 'RWL_mod_FAR': 0, 'CPS_LRU': 1, 'RWL_mod': 1, 'RNGS_mod_QSym_FAR': 0, 'NG': 1}   # index of maxT among the numbers

SHARDRE = re.compile(r'^[a-z]\d{3}$')
TMRE = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
CERTRE = re.compile(r'^(' + TMRE + r') (' + '|'.join(ARITY) + r')((?: (?:0|[1-9]\d{0,17}))+(?: (?:true|false))?)$')
DIRNAME = os.path.join('certs', 'ctl')
MANIFEST = os.path.join(DIRNAME, 'files.tsv')
MHEADER = 'file\tlemmas\test_ms\tsha256\n'

HDR = """(* BB(7) holdouts: non-halting by busycoq's CTL/FAR deciders (CTL.v: decide_nonhalt_spec, 7-state instance coq/framework/CTL72.v).
   Generated by scripts/gen_ctl.py from %s; do not edit. *)
From BusyCoq Require Import CTL72.
"""
PROOF = ("Proof. rewrite halts_halts'. apply (decide_nonhalt_spec _ (%s)). "
         "vm_cast_no_check (eq_refl true). Time Qed.")
# Heavy FAR lemmas use decide_nonhalt_cps_spec (coq/framework/CTLIter72.v): busycoq's FAR_decide_nonhalt iterates with
# Eqb.N_iter_until, whose VM frames keep old FAR states alive; their persistent arrays then keep every later
# hash-table update as a diff, so vm_compute needs memory in proportion to the work, not to the final state
# (9.7 GB for a maxT 2e8 lemma). decide_nonhalt_cps runs the same steps with a continuation-passing iterator.
# The rule is a function of the certificate line only: constructor in CPS_CTORS and maxT >= CPS_MIN_MAXT, i.e. the
# certificates whose limits were raised 10x or 100x above the default 2e6 (stage B/C/D retries and rescues).
CPS_MIN_MAXT = 20000000
CPS_CTORS = ('CPS_LRU_FAR', 'RWL_mod_FAR', 'RNGS_mod_QSym_FAR')
HDR_CPS = """(* BB(7) holdouts: non-halting by busycoq's CTL/FAR deciders (CTL.v: decide_nonhalt_spec, 7-state instance coq/framework/CTL72.v;
   heavy lemmas: decide_nonhalt_cps_spec of coq/framework/CTLIter72.v, the same FAR closure with a memory-bounded iterator).
   Generated by scripts/gen_ctl.py from %s; do not edit. *)
From BusyCoq Require Import CTL72.
From BusyCoq Require Import CTLIter72.
"""
PROOF_CPS = ("Proof. rewrite halts_halts'. apply (decide_nonhalt_cps_spec _ (%s)). "
             "vm_cast_no_check (eq_refl true). Time Qed.")


def args_ok(ctor, args):
    """whether args (list of str) has the right length, and a bool exactly where ctor takes one (the last argument of NG)"""
    return len(args) == ARITY[ctor] and all((x in ('true', 'false')) == (ctor == 'NG' and i == ARITY['NG'] - 1)
                                            for i, x in enumerate(args))


def stage(shard):
    """the stage letter of a shard (a for aNNN)"""
    return shard[0]


def est(c, st='a'):
    tm, ctor, nums = c
    return EST_BASE[ctor] + int(nums.split()[MAXT_POS[ctor]]) * EST_T_STAGE.get(st, {}).get(ctor, EST_T[ctor])


def is_cps(c):
    """whether the lemma of certificate c is rendered with decide_nonhalt_cps_spec (CTLIter72.v)"""
    tm, ctor, nums = c
    return ctor in CPS_CTORS and int(nums.split()[MAXT_POS[ctor]]) >= CPS_MIN_MAXT


def file_is_cps(certs):
    return any(is_cps(c) for c in certs)


def lemma(i, c):
    tm, ctor, nums = c
    return ('Lemma nh_%d: ~halts (TM_from_str "%s") c0.\n' % (i, tm) +
            (PROOF_CPS if is_cps(c) else PROOF) % (ctor + ' ' + nums) + '\n')


def source(shard):
    return 'certs/ctl/%s.certs.gz' % shard


def render(src, certs):
    """the text of one proof file; src is named in its header comment"""
    return ((HDR_CPS if file_is_cps(certs) else HDR) % src + ''.join(lemma(i, c) for i, c in enumerate(certs, 1)) +
            'Definition ALL := (%s).\nPrint Assumptions ALL.\n' % ', '.join('nh_%d' % i for i in range(1, len(certs) + 1)))


def shards(root):
    d = os.path.join(root, DIRNAME)
    if not os.path.isdir(d):
        return []
    return [f[:-len('.certs.gz')] for f in sorted(os.listdir(d)) if f.endswith('.certs.gz')]


def read_shard(root, shard, bad):
    """[(tm, constructor, numbers)] in file order; problems are appended to bad."""
    if not SHARDRE.match(shard):
        bad.append('unexpected certificate file %s/%s.certs.gz' % (DIRNAME, shard))
        return []
    p = os.path.join(root, DIRNAME, shard + '.certs.gz')
    out = []
    with gzip.open(p, 'rt', encoding='ascii', newline='') as f:
        text = f.read()
    if text and not text.endswith('\n'):
        bad.append('%s: no final newline' % p)
    for ln, l in enumerate(text.split('\n')[:-1], 1):
        m = CERTRE.match(l)
        if not m:
            bad.append('%s/%s.certs.gz:%d: malformed certificate line' % (DIRNAME, shard, ln)); continue
        nums = m.group(3).strip()
        if not args_ok(m.group(2), nums.split()):
            bad.append('%s/%s.certs.gz:%d: %s takes %d arguments' % (DIRNAME, shard, ln, m.group(2), ARITY[m.group(2)]))
            continue
        out.append((m.group(1), m.group(2), nums))
    return out


def plan_shard(shard, certs):
    """[(file id, [certs])] for one shard."""
    st = stage(shard)
    part = sorted(certs, key=lambda c: (est(c, st), c[0]))
    groups, cur, e = [], [], EST_FILE
    for c in part:
        cur.append(c); e += est(c, st)
        if e >= TARGET_S or len(cur) >= MAX_PER_FILE:
            groups.append(cur); cur, e = [], EST_FILE
    if cur:
        groups.append(cur)
    return [('%s/%s_C%04d' % (shard, shard, k), g) for k, g in enumerate(groups, 1)]


def file_est_ms(g, st='a'):
    return int(round((EST_FILE + sum(est(c, st) for c in g)) * 1000))


def shard_files(args):
    """worker: (shard, [(file, lemmas, est_ms, sha256)], [tm], problems)"""
    root, shard = args
    bad = []
    certs = read_shard(root, shard, bad)
    rows = []
    for fid, g in plan_shard(shard, certs):
        h = hashlib.sha256(render(source(shard), g).encode('ascii')).hexdigest()
        rows.append((fid, len(g), file_est_ms(g, stage(shard)), h))
    return shard, rows, [c[0] for c in certs], bad


def cps_files(root):
    """set of the file ids rendered with CTLIter72.v (scripts/ci/ledger.py gives them their own key format)"""
    res = set()
    for shard in shards(root):
        bad = []
        certs = read_shard(root, shard, bad)
        if bad:
            sys.exit('gen_ctl.py: %s' % bad[0])
        res.update(fid for fid, g in plan_shard(shard, certs) if file_is_cps(g))
    return res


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
    p = os.path.join(root, MANIFEST)
    res = {}
    if os.path.exists(p):
        for l in open(p):
            m = re.match(r'^# stage ([a-z]) machines (\d+) sha256 ([0-9a-f]{64})$', l.rstrip('\n'))
            if m:
                res[m.group(1)] = (int(m.group(2)), m.group(3))
    return res


def stage_sets(tms_by_shard):
    by = {}
    for sh, t in tms_by_shard.items():
        by.setdefault(stage(sh), []).extend(t)
    return {k: (len(v), gen_bouncers.set_hash(v)) for k, v in sorted(by.items())}


def all_files(root, jobs, per_shard=None):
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


def other_claims(root, jobs):
    """{tm: where} for the TC/CYCLER certificates, the halters tables and the bouncer certificates."""
    res = gen_bouncers.other_claims(root)
    per = {}
    if gen_bouncers.shards(root):
        gen_bouncers.all_files(root, jobs, per)
        for sh, tms in per.items():
            for tm in tms:
                res.setdefault(tm, 'certs/bouncers/%s.certs.gz' % sh)
    return res


def norm_id(s):
    s = s.replace('\\', '/')
    if s.endswith('.v'):
        s = s[:-2]
    parts = s.split('/')
    if len(parts) < 2:
        raise ValueError('not a CTL file id: %s' % s)
    return '/'.join(parts[-2:])


def cmd_render(a):
    man, _, _ = read_manifest(a.root)
    if not man:
        sys.exit('gen_ctl.py: no manifest %s' % MANIFEST)
    want = None
    if a.files:
        want = set(norm_id(f) for f in a.files)
        unknown = sorted(want - set(man))
        if unknown:
            sys.exit('gen_ctl.py: not in the manifest: %s' % ' '.join(unknown[:5]))
    sel = sorted(set(f.split('/')[0] for f in (want or man)))
    n = 0
    for shard in sel:
        bad = []
        certs = read_shard(a.root, shard, bad)
        if bad:
            sys.exit('gen_ctl.py: %s' % bad[0])
        planned = plan_shard(shard, certs)
        if set(f for f, _ in planned) != set(f for f in man if f.split('/')[0] == shard):
            sys.exit('gen_ctl.py: the files of shard %s differ from the manifest (run check)' % shard)
        for fid, g in planned:
            if want is not None and fid not in want:
                continue
            text = render(source(shard), g)
            if hashlib.sha256(text.encode('ascii')).hexdigest() != man[fid][2] or len(g) != man[fid][0]:
                sys.exit('gen_ctl.py: rendering of %s differs from the manifest (run check)' % fid)
            p = os.path.join(a.out, fid + '.v')
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if not os.path.exists(p) or open(p, encoding='ascii').read() != text:
                with open(p + '.tmp', 'w', encoding='ascii') as f:
                    f.write(text)
                os.replace(p + '.tmp', p)
            n += 1
    print('gen_ctl: %d files rendered to %s' % (n, os.path.relpath(a.out, a.root)), file=sys.stderr)


PROV_DIR = os.path.join(DIRNAME, 'provenance')
PROV_HEADER = 'tm\tchunk\tconfig\tcoq_pass'


def check_provenance(root, per, bad):
    """certs/ctl/provenance/<stage>.tsv.gz: one row per certificate of that stage (and no other row), sorted by TM;
    the chunk belongs to the machine's shard, the configuration is a line of docs/ctl_stage<STAGE>_configs.txt."""
    want = {}
    for shard, tms in per.items():
        for t in tms:
            want.setdefault(stage(shard), {})[t] = shard
    d = os.path.join(root, PROV_DIR)
    have = sorted(f[:-len('.tsv.gz')] for f in os.listdir(d) if f.endswith('.tsv.gz')) if os.path.isdir(d) else []
    for st in sorted(set(want) | set(have)):
        p = os.path.join(d, st + '.tsv.gz')
        if st not in have:
            bad.append('missing provenance file %s/%s.tsv.gz' % (PROV_DIR, st)); continue
        if st not in want:
            bad.append('provenance file %s/%s.tsv.gz of a stage without certificates' % (PROV_DIR, st)); continue
        cp = os.path.join(root, 'docs', 'ctl_stage%s_configs.txt' % st.upper())
        ncfg = sum(1 for l in open(cp) if l.strip()) if os.path.exists(cp) else 0
        if not ncfg:
            bad.append('missing configuration list docs/ctl_stage%s_configs.txt' % st.upper())
        with gzip.open(p, 'rt', encoding='ascii', newline='') as f:
            lines = f.read().split('\n')
        if lines[0] != PROV_HEADER or lines[-1] != '':
            bad.append('%s/%s.tsv.gz: bad header or no final newline' % (PROV_DIR, st)); continue
        got, prev = set(), ''
        for ln, l in enumerate(lines[1:-1], 2):
            x = l.split('\t')
            ok = (len(x) == 4 and re.fullmatch(TMRE, x[0]) and re.fullmatch(r'c\d{4}', x[1])
                  and re.fullmatch(r'[1-9]\d*', x[2]) and re.fullmatch(r'[1-9]|r', x[3]))
            if not ok or int(x[2]) > ncfg or x[0] <= prev:
                bad.append('%s/%s.tsv.gz:%d: malformed, unsorted or unknown configuration' % (PROV_DIR, st, ln)); continue
            prev = x[0]; got.add(x[0])
            sh = want[st].get(x[0])
            if sh is None:
                bad.append('%s/%s.tsv.gz:%d: %s has no certificate of stage %s' % (PROV_DIR, st, ln, x[0], st))
            elif int(x[1][1:]) // 10 != int(sh[1:]):
                bad.append('%s/%s.tsv.gz:%d: chunk %s is not in shard %s' % (PROV_DIR, st, ln, x[1], sh))
        miss = len(set(want[st]) - got)
        if miss:
            bad.append('%d certificates of stage %s have no provenance row' % (miss, st))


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
        bad.append('%d machines have more than one CTL certificate' % (len(tms) - len(set(tms))))
    h = gen_bouncers.set_hash(tms)
    if (len(tms), h) != (mn, mh):
        bad.append('machine set: %d machines, sha256 %s; the manifest says %d, %s' % (len(tms), h, mn, mh))
    st, mst = stage_sets(per), read_stages(root)
    if st != mst:
        bad.append('per-stage machine sets %s differ from the manifest %s'
                   % (' '.join('%s:%d' % (k, v[0]) for k, v in st.items()),
                      ' '.join('%s:%d' % (k, v[0]) for k, v in sorted(mst.items()))))
    check_provenance(root, per, bad)
    oth = other_claims(root, jobs)
    ov = sorted(t for t in set(tms) if t in oth)
    for t in ov[:20]:
        bad.append('CTL machine %s also in %s' % (t, oth[t]))
    if len(ov) > 20:
        bad.append('... %d CTL machines in total also have another certificate or a halters row' % len(ov))
    return ('gen_ctl check: %d shards, %d files, %d lemmas, machine set sha256 %s%s, %d problems'
            % (len(per), len(rows), len(tms), h,
               ''.join('; stage %s: %d lemmas, sha256 %s' % (k, v[0], v[1]) for k, v in st.items()), len(bad))), bad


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
        sys.exit('gen_ctl.py: invalid certificates, nothing written')
    if len(set(tms)) != len(tms):
        sys.exit('gen_ctl.py: duplicate machines, nothing written')
    p = os.path.join(a.root, MANIFEST)
    with open(p + '.tmp', 'w') as f:
        f.write('# machines %d sha256 %s\n' % (len(tms), gen_bouncers.set_hash(tms)))
        for k, (n, h) in stage_sets(per).items():
            f.write('# stage %s machines %d sha256 %s\n' % (k, n, h))
        f.write(MHEADER)
        for r in rows:
            f.write('%s\t%d\t%d\t%s\n' % r)
    os.replace(p + '.tmp', p)
    print('gen_ctl: manifest with %d files, %d machines' % (len(rows), len(tms)), file=sys.stderr)


def cmd_locate(a):
    for shard in shards(a.root):
        bad = []
        certs = read_shard(a.root, shard, bad)
        if any(c[0] == a.tm for c in certs):
            for fid, g in plan_shard(shard, certs):
                for i, c in enumerate(g, 1):
                    if c[0] == a.tm:
                        print('ctl/%s\tnh_%d' % (fid, i)); return 0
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
        a.out = os.path.abspath(a.out or os.path.join(a.root, '_build', 'ctl'))
    sys.exit({'render': cmd_render, 'check': cmd_check, 'manifest': cmd_manifest, 'locate': cmd_locate}[a.cmd](a) or 0)


if __name__ == '__main__':
    main()
