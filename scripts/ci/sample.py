#!/usr/bin/env python3
"""sample.py SEED OUT.v [--lemmas 3] [--max-cost 5] [--bouncer-out B.v] [--bouncer-lemmas 2]
                [--bouncer-s2-lemmas 0] [--s2-max-cost 20] [--ctl-out C.v] [--ctl-lemmas 2]
                [--bouncer-pf-out P.v] [--bouncer-pf-lemmas 2] [--pf-max-n0 3000000]
                [--bouncer-s3-lemmas 0] [--s3-max-cost 20] [--rrba-out R.v] [--rrba-lemmas 2]
                [--rrba-long-lemmas 0] [--rrba-max-cost 30]
                [--halt-out H.v] [--halt-lemmas 2] [--halt-long-lemmas 0] [--halt-max-cost 30]
                [--accel-out A.v] [--accel-nonhalt-out N.v] [--accel-lemmas 2]:
write proof files with a pseudo-random sample of lemmas.

The lemmas are drawn (random.Random(SEED)) from all certificate rows (certs/*.tsv) whose estimated Qed time on the
reference machine (scripts/gen_bitpack.py, est_bp) is at most --max-cost seconds, and rendered by
scripts/gen_bitpack.py exactly like the repository files, so scripts/check_log.py applies unchanged. With
--bouncer-out, a second file is written with --bouncer-lemmas machines drawn from certs/bouncers/ (estimate
scripts/gen_bouncers.py est at most --max-cost) and --bouncer-s2-lemmas more from the stage-2 files
certs/bouncers/*_s2.certs.gz (estimate at most --s2-max-cost; their lemmas take 10 s or more), rendered by
scripts/gen_bouncers.py. With --ctl-out, a third file is written with --ctl-lemmas machines drawn from certs/ctl/
(estimate scripts/gen_ctl.py est at most --max-cost), rendered by scripts/gen_ctl.py. With --bouncer-pf-out, a
fourth file checks --bouncer-pf-lemmas stage-1 bouncer certificates (n0 at most --pf-max-n0) with the chunked-prefix
checker (coq/framework/BouncersPF.v): their prefix parameters m k nl nr are computed here by gen_bouncers.pf_params
(an independent Python simulation) and the file is rendered by scripts/gen_bouncers.py; it also gets
--bouncer-s3-lemmas certificates drawn from the stage-3 (run C2) files certs/bouncers/c2_NN.certs.gz, which carry
their own prefix parameters (estimate at most --s3-max-cost; none if there is no stage-3 file). With --rrba-out, a
fifth file is written with --rrba-lemmas machines drawn from certs/rrba/ (estimate scripts/gen_rrba.py est at most
--max-cost) and --rrba-long-lemmas more with an estimate above --max-cost and at most --rrba-max-cost (the loop2
configurations RB and RC4 of the later stages, about 10 to 13 s each), rendered by scripts/gen_rrba.py (nothing is
written while certs/rrba/ does not exist). With
--halt-out, a sixth file is written with --halt-lemmas halting machines drawn from certs/halt/ (estimate
scripts/gen_halt.py est at most --max-cost, i.e. the shorter halters) and --halt-long-lemmas more from the halters
with an estimate above --max-cost and at most --halt-max-cost (halters_ext and halters_sweep), rendered by
scripts/gen_halt.py (nothing is written while certs/halt/ does not exist). --accel-out and --accel-nonhalt-out write
--accel-lemmas halting and non-halting lemmas drawn from certs/accel/ (estimate at most --max-cost). Used by
.github/workflows/ci.yml as a quick smoke test of the toolchain; the full check of every file is
.github/workflows/verify.yml."""
import argparse, os, random, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import gen_accel  # noqa: E402
import gen_bitpack  # noqa: E402
import gen_bouncers  # noqa: E402
import gen_ctl  # noqa: E402
import gen_halt  # noqa: E402
import gen_rrba  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument('seed'); ap.add_argument('out')
ap.add_argument('--lemmas', type=int, default=3); ap.add_argument('--max-cost', type=float, default=5.0)
ap.add_argument('--bouncer-out'); ap.add_argument('--bouncer-lemmas', type=int, default=2)
ap.add_argument('--bouncer-s2-lemmas', type=int, default=0); ap.add_argument('--s2-max-cost', type=float, default=20.0)
ap.add_argument('--ctl-out'); ap.add_argument('--ctl-lemmas', type=int, default=2)
ap.add_argument('--bouncer-pf-out'); ap.add_argument('--bouncer-pf-lemmas', type=int, default=2)
ap.add_argument('--pf-max-n0', type=int, default=3000000)
ap.add_argument('--bouncer-s3-lemmas', type=int, default=0); ap.add_argument('--s3-max-cost', type=float, default=20.0)
ap.add_argument('--rrba-out'); ap.add_argument('--rrba-lemmas', type=int, default=2)
ap.add_argument('--rrba-long-lemmas', type=int, default=0); ap.add_argument('--rrba-max-cost', type=float, default=30.0)
ap.add_argument('--halt-out'); ap.add_argument('--halt-lemmas', type=int, default=2)
ap.add_argument('--halt-long-lemmas', type=int, default=0); ap.add_argument('--halt-max-cost', type=float, default=30.0)
ap.add_argument('--accel-out'); ap.add_argument('--accel-nonhalt-out')
ap.add_argument('--accel-lemmas', type=int, default=2)
a = ap.parse_args()
bad = []
shards, _ = gen_bitpack.read_certs(ROOT, bad)
if bad:
    sys.exit('sample.py: invalid certificates: %s' % bad[0])
cand = [(s, r) for s in sorted(shards) for r in shards[s] if gen_bitpack.est_row(r, False) <= a.max_cost]
if not cand:
    sys.exit('sample.py: no lemma below --max-cost')
rnd = random.Random(a.seed)
pick = rnd.sample(cand, min(a.lemmas, len(cand)))
for s, r in pick:
    print('sample: %s %s %s T=%s p=%s d=%s n0=%s est=%.2fs'
          % (s, r.kind, r.tm, r.T, r.p, r.d, r.n0, gen_bitpack.est_row(r, False)))
os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
open(a.out, 'w').write(gen_bitpack.render_bp('a sample of certs/ (scripts/ci/sample.py)', [r for _, r in pick]))
if a.bouncer_out:
    allb = gen_bouncers.shards(ROOT)
    if not allb:
        sys.exit('sample.py: no certs/bouncers/')
    bpick = []
    for st, n, cap in ((1, a.bouncer_lemmas, a.max_cost), (2, a.bouncer_s2_lemmas, a.s2_max_cost)):
        bs = [s for s in allb if gen_bouncers.stage(s) == st]
        if n and not bs:
            print('sample: no stage-%d bouncer certificates, none drawn' % st)
            continue
        # two-stage draw (shard, then machine) so that only a few certificate files are read
        got = 0
        for _ in range(100 * n):
            if got >= n:
                break
            s = rnd.choice(bs)
            certs = gen_bouncers.read_shard(ROOT, s, bad)
            if bad:
                sys.exit('sample.py: invalid bouncer certificates: %s' % bad[0])
            c = rnd.choice(certs)
            if gen_bouncers.est(c) <= cap and c not in bpick:
                bpick.append(c); got += 1
                print('sample: %s BOUNCER %s dir=%s n0=%s n1=%s est=%.2fs'
                      % (s, c[0], c[1], c[2], c[3], gen_bouncers.est(c)))
    os.makedirs(os.path.dirname(os.path.abspath(a.bouncer_out)), exist_ok=True)
    open(a.bouncer_out, 'w').write(gen_bouncers.render('a sample of certs/bouncers/ (scripts/ci/sample.py)', bpick))
if a.ctl_out:
    allc = gen_ctl.shards(ROOT)
    if not allc:
        print('sample: no certs/ctl/, no CTL sample written')
    cpick = []
    for _ in range(100 * a.ctl_lemmas if allc else 0):       # two-stage draw (shard, then machine), as for the bouncers
        if len(cpick) >= a.ctl_lemmas:
            break
        s = rnd.choice(allc)
        certs = gen_ctl.read_shard(ROOT, s, bad)
        if bad:
            sys.exit('sample.py: invalid CTL certificates: %s' % bad[0])
        c = rnd.choice(certs)
        if gen_ctl.est(c) <= a.max_cost and c not in cpick:
            cpick.append(c)
            print('sample: %s CTL %s %s %s est=%.2fs' % (s, c[0], c[1], c[2], gen_ctl.est(c)))
    if cpick:
        os.makedirs(os.path.dirname(os.path.abspath(a.ctl_out)), exist_ok=True)
        open(a.ctl_out, 'w').write(gen_ctl.render('a sample of certs/ctl/ (scripts/ci/sample.py)', cpick))
if a.bouncer_pf_out:
    bs = [s for s in gen_bouncers.shards(ROOT) if gen_bouncers.stage(s) == 1]
    if not bs:
        sys.exit('sample.py: no stage-1 bouncer certificates')
    ppick = []
    for _ in range(100 * a.bouncer_pf_lemmas):        # two-stage draw (shard, then machine), as above
        if len(ppick) >= a.bouncer_pf_lemmas:
            break
        s = rnd.choice(bs)
        certs = gen_bouncers.read_shard(ROOT, s, bad)
        if bad:
            sys.exit('sample.py: invalid bouncer certificates: %s' % bad[0])
        c = rnd.choice(certs)
        if gen_bouncers.is_pf(c) or int(c[2]) > a.pf_max_n0 or any(p[0] == c[0] for p in ppick):
            continue
        prm = gen_bouncers.pf_params(c[0], c[1], int(c[2]))
        if prm is None:
            sys.exit('sample.py: %s halts within n0 steps' % c[0])
        cp = tuple(c[:4]) + tuple(str(x) for x in prm) + tuple(c[4:])
        ppick.append(cp)
        print('sample: %s BOUNCER-PF %s dir=%s n0=%s n1=%s m=%d k=%d nl=%d nr=%d est=%.2fs'
              % ((s, c[0], c[1], c[2], c[3]) + prm + (gen_bouncers.est(cp),)))
    s3 = [s for s in gen_bouncers.shards(ROOT) if gen_bouncers.stage(s) == 3]
    if a.bouncer_s3_lemmas and not s3:
        print('sample: no stage-3 bouncer certificates, none drawn')
    got = 0
    for _ in range(100 * a.bouncer_s3_lemmas if s3 else 0):   # stage 3 (run C2): the parameters are in the certificate
        if got >= a.bouncer_s3_lemmas:
            break
        s = rnd.choice(s3)
        certs = gen_bouncers.read_shard(ROOT, s, bad)
        if bad:
            sys.exit('sample.py: invalid bouncer certificates: %s' % bad[0])
        c = rnd.choice(certs)
        if gen_bouncers.est(c) > a.s3_max_cost or any(p[0] == c[0] for p in ppick):
            continue
        ppick.append(c); got += 1
        print('sample: %s BOUNCER-PF %s dir=%s n0=%s n1=%s m=%s k=%s nl=%s nr=%s est=%.2fs'
              % ((s,) + tuple(c[:8]) + (gen_bouncers.est(c),)))
    os.makedirs(os.path.dirname(os.path.abspath(a.bouncer_pf_out)), exist_ok=True)
    open(a.bouncer_pf_out, 'w').write(
        gen_bouncers.render('a sample of certs/bouncers/ with prefix parameters (scripts/ci/sample.py)', ppick))
if a.rrba_out:
    allr = gen_rrba.shards(ROOT)
    if not allr:
        print('sample: no certs/rrba/, no RRBA sample written')
    rpick = []
    for _ in range(100 * a.rrba_lemmas if allr else 0):      # two-stage draw (shard, then machine), as for the bouncers
        if len(rpick) >= a.rrba_lemmas:
            break
        s = rnd.choice(allr)
        certs = gen_rrba.read_shard(ROOT, s, bad, gen_rrba.read_configs(ROOT, gen_rrba.stage(s)) or {})
        if bad:
            sys.exit('sample.py: invalid RRBA certificates: %s' % bad[0])
        c = rnd.choice(certs)
        if gen_rrba.est(c) <= a.max_cost and c not in rpick:
            rpick.append(c)
            print('sample: %s RRBA %s %s est=%.2fs' % (s, c[0], ' '.join(x for x in c[1:] if x), gen_rrba.est(c)))
    nshort = len(rpick)
    for _ in range(100 * a.rrba_long_lemmas if allr else 0):   # the same draw among the longer lemmas
        if len(rpick) >= nshort + a.rrba_long_lemmas:
            break
        s = rnd.choice(allr)
        certs = gen_rrba.read_shard(ROOT, s, bad, gen_rrba.read_configs(ROOT, gen_rrba.stage(s)) or {})
        if bad:
            sys.exit('sample.py: invalid RRBA certificates: %s' % bad[0])
        c = rnd.choice(certs)
        if a.max_cost < gen_rrba.est(c) <= a.rrba_max_cost and c not in rpick:
            rpick.append(c)
            print('sample: %s RRBA %s %s est=%.2fs' % (s, c[0], ' '.join(x for x in c[1:] if x), gen_rrba.est(c)))
    if rpick:
        os.makedirs(os.path.dirname(os.path.abspath(a.rrba_out)), exist_ok=True)
        open(a.rrba_out, 'w').write(gen_rrba.render('a sample of certs/rrba/ (scripts/ci/sample.py)', rpick))
if a.halt_out:
    allh = gen_halt.tables(ROOT)
    if not allh:
        print('sample: no certs/halt/, no halt sample written')
    hcand, hlong = [], []
    for t in allh:
        certs = gen_halt.read_table(ROOT, t, bad)
        if bad:
            sys.exit('sample.py: invalid halt certificates: %s' % bad[0])
        hcand += [(t, c) for c in certs if gen_halt.est(c) <= a.max_cost]
        hlong += [(t, c) for c in certs if a.max_cost < gen_halt.est(c) <= a.halt_max_cost]
    hpick = rnd.sample(hcand, min(a.halt_lemmas, len(hcand))) + rnd.sample(hlong, min(a.halt_long_lemmas, len(hlong)))
    for t, c in hpick:
        print('sample: %s HALT %s steps=%s rounds=%s est=%.2fs' % (t, c[0], c[1], c[2], gen_halt.est(c)))
    if hpick:
        os.makedirs(os.path.dirname(os.path.abspath(a.halt_out)), exist_ok=True)
        open(a.halt_out, 'w').write(gen_halt.render('a sample of certs/halt/ (scripts/ci/sample.py)', [c for _, c in hpick]))
for kind, out in (('H', a.accel_out), ('N', a.accel_nonhalt_out)):
    alls = [s for s in gen_accel.shards(ROOT) if s[0] == kind.lower()]
    if not out or not alls:
        continue
    apick = []
    for _ in range(100 * a.accel_lemmas):                    # two-stage draw (shard, then machine), as for the bouncers
        if len(apick) >= a.accel_lemmas:
            break
        s = rnd.choice(alls)
        c = rnd.choice(gen_accel.read_shard(ROOT, s, bad))
        if bad:
            sys.exit('sample.py: invalid accel certificates: %s' % bad[0])
        if gen_accel.est(c) <= a.max_cost and c not in apick:
            apick.append(c)
            print('sample: %s ACCEL %s est=%.2fs' % (s, ' '.join(c), gen_accel.est(c)))
    if apick:
        os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
        open(out, 'w').write(gen_accel.render('a sample of certs/accel/ (scripts/ci/sample.py)', apick))
