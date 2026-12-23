#!/usr/bin/env python3
"""render.py: Coq proof files for the accelerated checkers BlockSim72.v and BlockBouncer72.v.

usage: render.py bounce HINTS OUT.v    HINTS = output of bounce_hints (lines without hints are left out)
       render.py sim RESULTS OUT.v     RESULTS = output of tools/blocksim (HALT, TC and CYC rows)
       render.py reject HINTS OUT.v    for tests: states that the checker returns false on these (broken) hints

bounce and sim: one lemma per machine, `halts (TM_from_str "...") c0` or `~ halts (TM_from_str "...") c0`, then Print
Assumptions of all of them.  Compile with `coqc -Q _build/lib BusyCoq OUT.v` after `scripts/build.sh --framework-only`.
"""
import re, sys

TM = re.compile(r'[01][LR][A-G][01][LR][A-G]|---[01][LR][A-G]|[01][LR][A-G]---|------')
WINDOW = 200000      # cell-by-cell steps allowed per window (BlockSim72's K); a machine that needs more is not proven


def check_tm(tm):
    g = tm.split('_')
    if len(g) != 7 or not all(TM.fullmatch(x) for x in g):
        sys.exit('render.py: not a 7-state machine: %r' % tm)
    return tm


def pairs(words):
    n = [int(w) for w in words]
    return '[%s]' % '; '.join('(%d, %d)' % (n[i], n[i + 1]) for i in range(0, len(n), 2))


def hints(line):
    """(machine, arguments of `bounce` after the machine) or None"""
    head, sep, mb = line.partition(';')
    if not sep:
        return None
    w = head.split()
    p, K, N0, T, fl, N1, N2 = map(int, w[3:10])
    return check_tm(w[0]), ('%d (N.to_nat %d) %d %s%%N %s%%N %d%%N (N.to_nat %d) %d%%N %d'
                            % (p, K, N0, pairs(w[10:]), pairs(mb.split()), T, fl, N1, N2))


def bounce(line):
    h = hints(line)
    return h and ('~ halts (TM_from_str "%s") c0' % h[0], 'apply (bounce_spec _ %s). ' % h[1], 'true')


def reject(line):
    h = hints(line)
    return h and ('bounce (TM_from_str "%s") %s = false' % h, '', 'false')


def sim(line):
    f = line.rstrip('\n').split('\t')
    if len(f) < 5 or f[1] not in ('HALT', 'TC', 'CYC'):
        return None
    halt = f[1] == 'HALT'
    # a few operations more than the simulator counted: the checker stops at the verdict
    return ('%shalts (TM_from_str "%s") c0' % ('' if halt else '~ ', check_tm(f[0])),
            'apply (accel_%s _ %d (N.to_nat %d) %d). ' % ('halts' if halt else 'nonhalts', int(f[4].lstrip('p')), WINDOW,
                                               int(f[3]) + 16), 'Some %s' % str(halt).lower())


KINDS = {'bounce': (bounce, 'BlockBouncer72'), 'sim': (sim, 'BlockSim72'), 'reject': (reject, 'BlockBouncer72')}


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in KINDS:
        sys.exit(__doc__)
    kind, module = KINDS[sys.argv[1]]
    rows = [r for r in map(kind, open(sys.argv[2])) if r]
    if not rows:
        sys.exit('render.py: no machine to prove')
    with open(sys.argv[3], 'w') as o:
        o.write('From BusyCoq Require Import Individual72 %s.\n' % module)
        o.write('Require Import String PArith NArith List. Import ListNotations. Open Scope string.\n\n')
        for i, (stmt, proof, value) in enumerate(rows, 1):
            o.write('Lemma a_%d : %s.\nProof. %svm_cast_no_check (eq_refl (%s)). Time Qed.\n' % (i, stmt, proof, value))
        o.write('\nDefinition ALL := (%s).\nPrint Assumptions ALL.\n' % ', '.join('a_%d' % i for i in range(1, len(rows) + 1)))


main()
