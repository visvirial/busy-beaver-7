#!/usr/bin/env python3
"""gen_rrba.py: render the RRBA proof files from certs/rrba/ (busycoq's RRBA.v deciders, coq/framework/RRBA72.v).

Like the bouncer and CTL files (scripts/gen_bouncers.py, scripts/gen_ctl.py), the RRBA proof files are not
committed. They are a pure, deterministic function of the committed certificates certs/rrba/<shard>.certs.gz and are
rendered on demand into _build/rrba/. The manifest certs/rrba/files.tsv lists every file with its lemma count,
estimated compile time and the sha256 of its text; `render` refuses to write a file whose text differs from the
manifest, and `check` re-renders everything and compares.

usage: scripts/gen_rrba.py [--root R] render [--out DIR] [FILE ...]
         write the proof files (default: all) to DIR (default _build/rrba) as DIR/<shard>/<file>.v;
         FILE is a file id <shard>/<file>, rrba/<shard>/<file> or a path ending in <shard>/<file>.v
       scripts/gen_rrba.py [--root R] check [-j N]
         validate every certificate (also against the configuration list of its stage), re-render every file and
         compare with the manifest; check that no machine has two certificates, that the machine set (and that of
         every stage) matches the manifest's count and sha256, that the chunk table of every stage accounts for
         every certificate, that every stage follows its input rule (certs/rrba/stages.tsv, see below), and that no
         RRBA machine also has a TC/CYCLER certificate (certs/*.tsv), a bouncer
         certificate (certs/bouncers/), a CTL certificate (certs/ctl/) or a row in halters/*.tsv
       scripts/gen_rrba.py [--root R] manifest [-j N]
         rewrite certs/rrba/files.tsv from the certificates (maintainers only)
       scripts/gen_rrba.py [--root R] locate TM
         print the file id and lemma name of a machine

Certificate line (one machine per line, gzip-compressed per shard, sorted by machine): the line of dec.certs that
tools/rrba/run_shard.sh wrote for the machine, unchanged (scripts/make_rrba_certs.py copies it):
    <tm> <config> <minb0> <minb1> <n_skip> <loop1> <k> <maxT>
<config> is the name of the deciding row of the cascade (docs/rrba_stage<STAGE>_configs.tsv, a copy of the
tools/rrba/configs.tsv of the run) and the six numbers are that row's parameters. Every line becomes exactly one
lemma (i = position in the file, from 1), rendered by tools/rrba/rbatch.py's lemma_text (the same text the run
compiled):

    Lemma nh_<i>: ~halts (TM_from_str "<tm>") c0.
    Proof. apply (rrba72_loop<1|2>_correct _ (<minb0>%nat, <minb1>%nat) <n_skip> <k> <maxT>%N). vm_cast_no_check (eq_refl true). Time Qed.

(rrba72_loop1_correct if loop1 = 1, rrba72_loop2_correct if loop1 = 0). A certificate line may end with a ninth field
`fast`: its lemma uses rrba72_fast<1|2>_correct (coq/framework/RRBAFast72.v: the same decider with a faster loop
search) with the same arguments, and its maxT may be smaller than that of its configuration (scripts/make_rrba_certs.py
--maxt). A shard has only lines of one kind, and a file with fast lemmas also imports RRBAFast72. Every file ends with
Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.  The theorems hold for all arguments; the certificate
values are hints only: a wrong value makes Qed fail and can never produce a false lemma.

Shards and stages: the RRBA run applies the cascade to the machines of its input list in chunks (one
tools/rrba/run_shard.sh job per chunk, named <letters><digits>, e.g. c0123); shard <stage><NNN> holds the proven
machines of the chunks whose number is 10*NNN ... 10*NNN+9 (scripts/make_rrba_certs.py). A later stage with another
cascade would use another letter. The manifest states the count and set sha256 of every stage
(`# stage <letter> machines <n> sha256 <h>`) besides that of all RRBA machines; a machine may have only one RRBA
certificate in the whole directory. certs/rrba/chunks/<stage>.tsv records every chunk of the stage (input machines,
sha256 of the input, DECIDED by the runner, proven); `check` requires that the proven counts add up to the
certificates of every shard.

Stage table: certs/rrba/stages.tsv (header `stage input runner`, tab-separated, comment lines start with #) declares
the input rule of every stage: `C2` (each chunk is the chunk of the run-C2 list minus the machines run C2 decided in
it), `OPEN` (the chunks are consecutive pieces of a list of the holdouts that were open when the stage was run; no rule
to check besides the counts) or the letter p of an earlier stage (each chunk is the input of the same chunk in stage p minus the machines
stage p DECIDED there); `runner` names the decider binary (documentation). If the table exists, `check` requires that
every stage with certificates or a chunk table is declared, and, from the chunk tables alone: a stage with input p
has exactly the chunks of p whose input exceeds their DECIDED count, each with input = input(p) - DECIDED(p); no
chunk is in two stages with input C2 (a chunk of the C2 list enters the RRBA run once). The machine lists themselves
are checked against the run outputs before publication (the chunk tables keep their sha256).

Packing (deterministic, depends only on the certificate lines): per shard, the machines are sorted by estimated
Qed time and then by TM; files are filled in this order and closed when the estimate reaches TARGET_S seconds or
the file has MAX_PER_FILE lemmas. Files are <shard>/<shard>_R<nnnn>.v. The estimate (reference machine: one core,
Coq 8.20.1, the same unit as scripts/gen_ctl.py) is EST_FILE per file plus, per lemma, EST_KNOWN[parameters] for
the parameter sets of the cascade (measured Qed times of the postc2 sample and the 200-machine test run) and
EST_T * maxT for any other parameter set, and EST_FAST for a fast lemma; EST_TM overrides it for 11 machines with a much longer measured time,
and certs/rrba/slow.tsv (header `tm seconds`) lists the measured time of every fast lemma that is far slower than its formula.
"""
import argparse, gzip, hashlib, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'tools', 'rrba'))
import gen_bouncers  # noqa: E402
import gen_ctl  # noqa: E402
import rbatch  # noqa: E402  (lemma_text: the lemma lines exactly as the run compiled them)

TARGET_S = 120.0
TARGET_BY_STAGE = {'e': 300.0}
MAX_PER_FILE = 100
EST_FILE = 1.0                         # loading RRBA72 and Individual72 (200-machine test: about 1 s per file)
# Qed seconds per lemma on the reference machine (Coq 8.20.1), by (minb0, minb1, n_skip, loop1, k, maxT). postc2
# sample: RL/RA/RB 317 lemmas, 1.18 s on average (max 10.6 s); RC4 64 lemmas, 12.6 s on average (6.4 - 23.8 s);
# 200-machine test: RL 1.0 s, RA 0.4 s, RB 10.4 s, RC4 10.7 s on average.
EST_KNOWN = {('8', '16', '1', '1', '0', '1000'): 1.2,       # RL
             ('0', '16', '0', '0', '5', '1000'): 0.5,       # RA
             ('0', '16', '0', '0', '6', '3000'): 10.0,      # RB
             ('0', '16', '1', '0', '6', '10000'): 12.6}     # RC4
# measured Qed seconds of the 11 RC4 lemmas of stages B and D that need more than the 1,800 s per file of the first
# Coq check (proven later, one lemma per file, 8 coqc in parallel); the CI time limit follows this estimate
EST_TM = {
    '1RB---_1LC1LG_1RE0LD_0LC0LA_0RE0RF_1LB1RF_1RF0LB': 842.3,
    '1RB0LG_0RC0RA_0LD1LG_1LE1RG_1RD0RF_---1LC_1LA0RE': 301.2,
    '1RB0RA_1RC1RE_1LD1RF_1RB0LE_1RA1LF_0RC0RG_---0LC': 316.9,
    '1RB0RC_1LA1RE_---1LD_0LB1LE_1LF0RA_1RG0LE_0RD0RF': 300.0,
    '1RB1LB_1LA1LC_1RD0LC_0RE0RE_0RF1RB_1RF0LG_---1LA': 252.5,
    '1RB1LF_0RC0RE_1RD0RA_1LE1LA_1RA1LD_1RG0LA_---1RF': 365.5,
    '1RB1RA_0LC1RF_1LG1LD_1LE1RD_0RA0RF_1LC1RE_---1LB': 889.7,
    '1RB1RA_0LC1RF_1LG1LD_1LE1RE_0RA0RF_1LC1RE_---1LB': 1094.7,
    '1RB1RF_0RC0LA_1LD0RB_0LD0LE_1RA1LE_1RG0RA_1LE---': 262.5,
    '1RB1RF_1RC1RE_1LD0RB_0RC0LD_1LF---_1RA0LG_1LF0LB': 518.6,
    '1RB1RG_1RC0LE_1RD0LE_1LC0RA_0LF1LC_1RG0RF_1RA---': 430.8,
}
# fast lemmas: FAST_0 + EST_FAST[loop1] * maxT^2 (34 lemmas of stage E, 0.6 to 61 s)
FAST_0, EST_FAST = 0.3, {'1': 4e-7, '0': 7e-8}
EST_T = 1.3e-3                         # other parameter sets: seconds per unit of maxT


def read_slow(root):
    """{tm: measured seconds} of certs/rrba/slow.tsv ({} if missing); ValueError for a malformed row or a repeated tm"""
    p, res = os.path.join(root, 'certs', 'rrba', 'slow.tsv'), {}
    if os.path.exists(p):
        for l in open(p, encoding='ascii'):
            if l.startswith('#') or l == 'tm\tseconds\n':
                continue
            m = re.match(r'^(%s)\t([1-9]\d{0,6})\n$' % rbatch.TM, l)
            if not m or m.group(1) in res:
                raise ValueError('certs/rrba/slow.tsv: bad or repeated row: %s' % l.rstrip('\n'))
            res[m.group(1)] = float(m.group(2))
    return res


SLOW = read_slow(os.path.join(HERE, '..'))

SHARDRE = re.compile(r'^[a-z]\d{3,4}$')
CHUNKRE = re.compile(r'^[a-z]+(\d{4,5})$')
GROUP = 10                             # chunks per shard
TMRE = rbatch.TM
CERTRE = rbatch.CERT_RE                # tm cfg minb0 minb1 n_skip loop1 k maxT [fast] (no leading zeros)
DIRNAME = os.path.join('certs', 'rrba')
MANIFEST = os.path.join(DIRNAME, 'files.tsv')
MHEADER = 'file\tlemmas\test_ms\tsha256\n'
CHUNK_DIR = os.path.join(DIRNAME, 'chunks')
CHUNK_HEADER = 'chunk\tinput\tinput_sha256\tdecided\tproven'
STAGES = os.path.join(DIRNAME, 'stages.tsv')
STAGES_HEADER = 'stage\tinput\trunner'
CFGRE = re.compile(r'^([A-Za-z]\w*)\t(0|[1-9]\d{0,2})\t(0|[1-9]\d{0,2})\t(0|[1-9]\d?)\t([01])\t(0|[1-9]\d?)\t'
                   r'([1-9]\d{0,8})\t([0-9.]+)$')

HDR = """(* BB(7) holdouts: non-halting by busycoq's RRBA deciders (verify/RRBA.v: decide_loop1_spec' / decide_loop2_spec',
   7-state instance and Individual72 statements: coq/framework/RRBA72.v).
   Generated by scripts/gen_rrba.py from %s; do not edit. *)
""" + ''.join(l + '\n' for l in rbatch.HDR.split('\n')[1:] if l)
assert HDR.endswith('From BusyCoq Require Import RRBA72.\nFrom BusyCoq Require Import Individual72.\n'
                    'Require Import String NArith. Open Scope string.\n')


# the header of a file with fast lemmas
HDR_FAST = HDR.replace('coq/framework/RRBA72.v).', 'coq/framework/RRBA72.v, RRBAFast72.v).').replace(
    'From BusyCoq Require Import RRBA72.\n', 'From BusyCoq Require Import RRBA72.\nFrom BusyCoq Require Import RRBAFast72.\n')
assert HDR_FAST.count('RRBAFast72') == 2


def is_fast(c):
    return c[8] is not None


def stage(shard):
    """the stage letter of a shard (a for aNNN)"""
    return shard[0]


def shard_of_chunk(st, chunk):
    """the shard of input chunk <letters><digits> in stage st"""
    m = CHUNKRE.match(chunk)
    if not m:
        raise ValueError('not a chunk name: %s' % chunk)
    return '%s%03d' % (st, int(m.group(1)) // GROUP)


def est(c):
    """estimated Qed seconds of certificate c = (tm, cfg, minb0, minb1, n_skip, loop1, k, maxT, fast)"""
    if is_fast(c):
        if c[0] in SLOW:
            return SLOW[c[0]]
        return FAST_0 + EST_FAST[c[5]] * int(c[7]) ** 2
    if c[0] in EST_TM:
        return EST_TM[c[0]]
    e = EST_KNOWN.get(tuple(c[2:8]))
    return e if e is not None else EST_T * int(c[7])


def lemma(i, c):
    return rbatch.lemma_text(i, c)


def source(shard):
    return 'certs/rrba/%s.certs.gz' % shard


def render(src, certs):
    """the text of one proof file; src is named in its header comment"""
    return ((HDR_FAST if any(is_fast(c) for c in certs) else HDR) % src + ''.join(lemma(i, c) for i, c in enumerate(certs, 1)) +
            'Definition ALL := (%s).\nPrint Assumptions ALL.\n' % ', '.join('nh_%d' % i for i in range(1, len(certs) + 1)))


def shards(root):
    d = os.path.join(root, DIRNAME)
    if not os.path.isdir(d):
        return []
    return [f[:-len('.certs.gz')] for f in sorted(os.listdir(d)) if f.endswith('.certs.gz')]


def read_configs(root, st):
    """{name: (minb0, minb1, n_skip, loop1, k, maxT)} of docs/rrba_stage<ST>_configs.tsv (None if missing)"""
    p = os.path.join(root, 'docs', 'rrba_stage%s_configs.tsv' % st.upper())
    if not os.path.exists(p):
        return None
    res = {}
    for l in open(p):
        if l.startswith('#') or not l.strip():
            continue
        m = CFGRE.match(l.rstrip('\n'))
        if not m or m.group(1) in res:
            return None
        res[m.group(1)] = m.groups()[1:7]
    return res


def shard_is_fast(root, shard):
    """does the shard hold fast certificates? (all or none of its lines, read_shard checks it)"""
    with gzip.open(os.path.join(root, DIRNAME, shard + '.certs.gz'), 'rt', encoding='ascii') as f:
        return f.readline().endswith(' fast\n')


def params_ok(cfg, c):
    """are the parameters of certificate c those of its configuration cfg? A fast lemma may have a smaller maxT."""
    return cfg is not None and (tuple(c[2:8]) == cfg or
                                is_fast(c) and tuple(c[2:7]) == cfg[:5] and int(c[7]) <= int(cfg[5]))


def read_shard(root, shard, bad, cfgs=None):
    """[(tm, cfg, minb0, minb1, n_skip, loop1, k, maxT, fast or None)] in file order; problems are appended to bad.
    With cfgs ({name: params}), every line's parameters must be those of its configuration (params_ok)."""
    if not SHARDRE.match(shard):
        bad.append('unexpected certificate file %s/%s.certs.gz' % (DIRNAME, shard))
        return []
    p = os.path.join(root, DIRNAME, shard + '.certs.gz')
    out = []
    with gzip.open(p, 'rt', encoding='ascii', newline='') as f:
        text = f.read()
    if text and not text.endswith('\n'):
        bad.append('%s: no final newline' % p)
    prev = ''
    for ln, l in enumerate(text.split('\n')[:-1], 1):
        m = CERTRE.match(l)
        if not m:
            bad.append('%s/%s.certs.gz:%d: malformed certificate line' % (DIRNAME, shard, ln)); continue
        c = m.groups()
        if c[0] <= prev:
            bad.append('%s/%s.certs.gz:%d: lines not sorted by machine (or a duplicate)' % (DIRNAME, shard, ln))
        prev = c[0]
        if cfgs is not None and not params_ok(cfgs.get(c[1]), c):
            bad.append('%s/%s.certs.gz:%d: configuration %s with other parameters than in docs/rrba_stage%s_configs.tsv'
                       % (DIRNAME, shard, ln, c[1], stage(shard).upper()))
        out.append(c)
    if len(set(is_fast(c) for c in out)) > 1:
        bad.append('%s/%s.certs.gz: fast and other certificates in one shard' % (DIRNAME, shard))
    return out


def plan_shard(shard, certs):
    """[(file id, [certs])] for one shard."""
    part = sorted(certs, key=lambda c: (est(c), c[0]))
    groups, cur, e = [], [], EST_FILE
    target = TARGET_BY_STAGE.get(stage(shard), TARGET_S)
    for c in part:
        cur.append(c); e += est(c)
        if e >= target or len(cur) >= MAX_PER_FILE:
            groups.append(cur); cur, e = [], EST_FILE
    if cur:
        groups.append(cur)
    return [('%s/%s_R%04d' % (shard, shard, k), g) for k, g in enumerate(groups, 1)]


def file_est_ms(g):
    return int(round((EST_FILE + sum(est(c) for c in g)) * 1000))


def shard_files(args):
    """worker: (shard, [(file, lemmas, est_ms, sha256)], [tm], problems)"""
    root, shard = args
    bad = []
    cfgs = read_configs(root, stage(shard))
    if cfgs is None:
        bad.append('missing or malformed configuration list docs/rrba_stage%s_configs.tsv' % stage(shard).upper())
    certs = read_shard(root, shard, bad, cfgs or {})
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


def other_claims(root):
    """{tm: where} for the TC/CYCLER certificates, the halters tables and the bouncer and CTL certificates (machine
    strings only: the bouncer and CTL files are not rendered here, gen_bouncers.py / gen_ctl.py check does that)."""
    res = gen_bouncers.other_claims(root)
    for mod, d in ((gen_bouncers, 'certs/bouncers'), (gen_ctl, 'certs/ctl')):
        for sh in mod.shards(root):
            bad = []
            for c in mod.read_shard(root, sh, bad):
                res.setdefault(c[0], '%s/%s.certs.gz' % (d, sh))
            if bad:
                sys.exit('gen_rrba.py: %s' % bad[0])
    return res


def read_chunks(root, st, bad):
    """{chunk: (input, input_sha256, decided, proven)} of certs/rrba/chunks/<st>.tsv ({} if missing)"""
    p = os.path.join(root, CHUNK_DIR, st + '.tsv')
    if not os.path.exists(p):
        return {}
    lines = open(p, encoding='ascii').read().split('\n')
    if lines[0] != CHUNK_HEADER or lines[-1] != '':
        bad.append('%s/%s.tsv: bad header or no final newline' % (CHUNK_DIR, st)); return {}
    res, prev = {}, ''
    for ln, l in enumerate(lines[1:-1], 2):
        x = l.split('\t')
        ok = (len(x) == 5 and CHUNKRE.match(x[0]) and re.fullmatch(r'[0-9a-f]{64}', x[2])
              and all(re.fullmatch(r'0|[1-9]\d*', v) for v in (x[1], x[3], x[4])))
        if not ok or x[0] <= prev or not int(x[4]) <= int(x[3]) <= int(x[1]):
            bad.append('%s/%s.tsv:%d: malformed or unsorted row' % (CHUNK_DIR, st, ln)); continue
        prev = x[0]
        res[x[0]] = (int(x[1]), x[2], int(x[3]), int(x[4]))
    return res


def check_chunks(root, per, bad):
    """certs/rrba/chunks/<stage>.tsv: for every stage with certificates; the proven counts of the chunks of each
    shard add up to the lines of that shard (and a shard without certificates has no proven machine)."""
    want = {}
    for shard, tms in per.items():
        want.setdefault(stage(shard), {})[shard] = len(tms)
    d = os.path.join(root, CHUNK_DIR)
    have = sorted(f[:-len('.tsv')] for f in os.listdir(d) if f.endswith('.tsv')) if os.path.isdir(d) else []
    for st in sorted(set(want) | set(have)):
        if st not in have:
            bad.append('missing chunk table %s/%s.tsv' % (CHUNK_DIR, st)); continue
        rows = read_chunks(root, st, bad)
        got = {}
        for ch, r in rows.items():
            sh = shard_of_chunk(st, ch)
            got[sh] = got.get(sh, 0) + r[3]
        w = want.get(st, {})
        for sh in sorted(set(w) | set(got)):
            if w.get(sh, 0) != got.get(sh, 0):
                bad.append('shard %s: %d certificates, the chunk table of stage %s says %d proven'
                           % (sh, w.get(sh, 0), st, got.get(sh, 0)))


def read_stage_table(root, bad):
    """{stage: (input, runner)} of certs/rrba/stages.tsv in file order (None if the file does not exist)"""
    p = os.path.join(root, STAGES)
    if not os.path.exists(p):
        return None
    text = open(p, encoding='ascii').read()
    lines = [l for l in text.split('\n')[:-1] if not l.startswith('#')]
    if not text.endswith('\n') or not lines or lines[0] != STAGES_HEADER:
        bad.append('%s: bad header or no final newline' % STAGES); return {}
    res = {}
    for l in lines[1:]:
        x = l.split('\t')
        if (len(x) != 3 or not re.fullmatch(r'[a-z]', x[0]) or x[0] in res or not x[2]
                or not (x[1] in ('C2', 'OPEN') or (re.fullmatch(r'[a-z]', x[1]) and x[1] in res))):
            bad.append('%s: malformed row %r (input must be C2, OPEN or an earlier stage)' % (STAGES, l[:60])); continue
        res[x[0]] = (x[1], x[2])
    return res


def check_stage_rules(root, per, bad):
    """the input rule of every stage of certs/rrba/stages.tsv, checked on the chunk tables (see the docstring)"""
    tab = read_stage_table(root, bad)
    if tab is None:
        return
    d = os.path.join(root, CHUNK_DIR)
    have = set(f[:-len('.tsv')] for f in os.listdir(d) if f.endswith('.tsv')) if os.path.isdir(d) else set()
    used = have | set(stage(sh) for sh in per)
    for st in sorted(used - set(tab)):
        bad.append('stage %s has certificates or a chunk table but no row in %s' % (st, STAGES))
    rows = {st: read_chunks(root, st, []) for st in tab if st in have}
    owner = {}
    for st, (inp, _) in tab.items():
        if st not in rows:
            continue
        if inp == 'OPEN':
            continue
        if inp == 'C2':
            for ch in rows[st]:
                if ch in owner:
                    bad.append('chunk %s is in stages %s and %s, both with input C2' % (ch, owner[ch], st))
                owner[ch] = st
            continue
        if inp not in rows:
            bad.append('stage %s takes its input from stage %s, which has no chunk table' % (st, inp)); continue
        want = {ch: r[0] - r[2] for ch, r in rows[inp].items() if r[0] > r[2]}
        got = {ch: r[0] for ch, r in rows[st].items()}
        for ch in sorted(set(want) | set(got)):
            if want.get(ch) != got.get(ch):
                bad.append('stage %s chunk %s: input %s, stage %s leaves %s (input - DECIDED)'
                           % (st, ch, got.get(ch, 'none'), inp, want.get(ch, 'none')))


def norm_id(s):
    s = s.replace('\\', '/')
    if s.endswith('.v'):
        s = s[:-2]
    parts = s.split('/')
    if len(parts) < 2:
        raise ValueError('not an RRBA file id: %s' % s)
    return '/'.join(parts[-2:])


def cmd_render(a):
    man, _, _ = read_manifest(a.root)
    if not man:
        sys.exit('gen_rrba.py: no manifest %s' % MANIFEST)
    want = None
    if a.files:
        want = set(norm_id(f) for f in a.files)
        unknown = sorted(want - set(man))
        if unknown:
            sys.exit('gen_rrba.py: not in the manifest: %s' % ' '.join(unknown[:5]))
    sel = sorted(set(f.split('/')[0] for f in (want or man)))
    n = 0
    for shard in sel:
        bad = []
        certs = read_shard(a.root, shard, bad, read_configs(a.root, stage(shard)) or {})
        if bad:
            sys.exit('gen_rrba.py: %s' % bad[0])
        planned = plan_shard(shard, certs)
        if set(f for f, _ in planned) != set(f for f in man if f.split('/')[0] == shard):
            sys.exit('gen_rrba.py: the files of shard %s differ from the manifest (run check)' % shard)
        for fid, g in planned:
            if want is not None and fid not in want:
                continue
            text = render(source(shard), g)
            if hashlib.sha256(text.encode('ascii')).hexdigest() != man[fid][2] or len(g) != man[fid][0]:
                sys.exit('gen_rrba.py: rendering of %s differs from the manifest (run check)' % fid)
            p = os.path.join(a.out, fid + '.v')
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if not os.path.exists(p) or open(p, encoding='ascii').read() != text:
                with open(p + '.tmp', 'w', encoding='ascii') as f:
                    f.write(text)
                os.replace(p + '.tmp', p)
            n += 1
    print('gen_rrba: %d files rendered to %s' % (n, os.path.relpath(a.out, a.root)), file=sys.stderr)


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
        bad.append('%d machines have more than one RRBA certificate' % (len(tms) - len(set(tms))))
    extra = set(read_slow(root)) - set(tms)
    if extra:
        bad.append('%d machines of certs/rrba/slow.tsv have no RRBA certificate' % len(extra))
    h = gen_bouncers.set_hash(tms)
    if (len(tms), h) != (mn, mh):
        bad.append('machine set: %d machines, sha256 %s; the manifest says %d, %s' % (len(tms), h, mn, mh))
    st, mst = stage_sets(per), read_stages(root)
    if st != mst:
        bad.append('per-stage machine sets %s differ from the manifest %s'
                   % (' '.join('%s:%d' % (k, v[0]) for k, v in st.items()),
                      ' '.join('%s:%d' % (k, v[0]) for k, v in sorted(mst.items()))))
    check_chunks(root, per, bad)
    check_stage_rules(root, per, bad)
    oth = other_claims(root)
    ov = sorted(t for t in set(tms) if t in oth)
    for t in ov[:20]:
        bad.append('RRBA machine %s also in %s' % (t, oth[t]))
    if len(ov) > 20:
        bad.append('... %d RRBA machines in total also have another certificate or a halters row' % len(ov))
    return ('gen_rrba check: %d shards, %d files, %d lemmas, machine set sha256 %s%s, %d problems'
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
        sys.exit('gen_rrba.py: invalid certificates, nothing written')
    if len(set(tms)) != len(tms):
        sys.exit('gen_rrba.py: duplicate machines, nothing written')
    p = os.path.join(a.root, MANIFEST)
    with open(p + '.tmp', 'w') as f:
        f.write('# machines %d sha256 %s\n' % (len(tms), gen_bouncers.set_hash(tms)))
        for k, (n, h) in stage_sets(per).items():
            f.write('# stage %s machines %d sha256 %s\n' % (k, n, h))
        f.write(MHEADER)
        for r in rows:
            f.write('%s\t%d\t%d\t%s\n' % r)
    os.replace(p + '.tmp', p)
    print('gen_rrba: manifest with %d files, %d machines' % (len(rows), len(tms)), file=sys.stderr)


def cmd_locate(a):
    for shard in shards(a.root):
        bad = []
        certs = read_shard(a.root, shard, bad)
        if any(c[0] == a.tm for c in certs):
            for fid, g in plan_shard(shard, certs):
                for i, c in enumerate(g, 1):
                    if c[0] == a.tm:
                        print('rrba/%s\tnh_%d' % (fid, i)); return 0
    print('not found', file=sys.stderr)
    return 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(HERE, '..'))
    sp = ap.add_subparsers(dest='cmd', required=True)
    p = sp.add_parser('render'); p.add_argument('--out'); p.add_argument('files', nargs='*')
    p = sp.add_parser('check'); p.add_argument('-j', '--jobs', type=int, default=min(8, os.cpu_count() or 1))
    p = sp.add_parser('manifest'); p.add_argument('-j', '--jobs', type=int, default=min(8, os.cpu_count() or 1))
    p = sp.add_parser('locate'); p.add_argument('tm')
    a = ap.parse_args()
    a.root = os.path.abspath(a.root)
    if a.cmd == 'render':
        a.out = os.path.abspath(a.out or os.path.join(a.root, '_build', 'rrba'))
    sys.exit({'render': cmd_render, 'check': cmd_check, 'manifest': cmd_manifest, 'locate': cmd_locate}[a.cmd](a) or 0)


if __name__ == '__main__':
    main()
