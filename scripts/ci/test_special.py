#!/usr/bin/env python3
"""test_special.py [ROOT]: the checks of the dedicated proofs (coq/special/) reject wrong claims and tricks.

Needs _build/lib (scripts/build.sh --framework-only) and coqc (or $COQC). Each case is a small dedicated file in a temporary
directory. The table says whether gen_special.py's rules for coq/special/ reject it, and what happens to its claim file (tested
even if the source rules already reject the dedicated file): accepted, rejected by coqc because the theorem is not the claimed
statement, or compiled and rejected by check_log.py because of an axiom. Any other outcome fails the test."""
import os, shutil, subprocess, sys, tempfile

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..', '..'))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import gen_special as g  # noqa: E402

LIB = os.environ.get('LIB', os.path.join(ROOT, '_build', 'lib')); COQC = os.environ.get('COQC', 'coqc')
T = '1RB---_1RC1RA_1RD1RA_1RE1RA_1RF1RA_1RG1RA_---1RA'          # halts after six steps
LOOP = '1RB1RB_1RA1RA_1RA1RA_1RA1RA_1RA1RA_1RA1RA_1RA1RA'       # never halts
HEAD = 'From BusyCoq Require Import Individual72.\nRequire Import String. Open Scope string.\n'
OK = HEAD + 'Theorem t : halts (TM_from_str "%s") c0.\nProof. apply (proj2 halts_halts\'). exists 6%%nat. eexists. split; [cbn; reflexivity|reflexivity]. Qed.\n' % T
FALSE = 'halts (TM_from_str "%s") c0' % LOOP
PREM = HEAD + 'Theorem t : Nat.eqb (2 + 2) %d = true -> halts (TM_from_str "%s") c0.\n' \
    'Proof. intros _. apply (proj2 halts_halts\'). exists 6%%nat. eexists. split; [cbn; reflexivity|reflexivity]. Qed.\n'
CASES = [  # name, dedicated file, machine of the index row, source rules reject, claim file
    ('correct proof', OK, T, False, 'accepted'),
    ('claim about another machine', OK, LOOP, False, 'coqc: type'),
    ('halts redefined', HEAD + 'Definition halts (_ : TM) (_ : Q * tape) := True.\nTheorem t : %s.\nProof. exact I. Qed.\n' % FALSE,
     LOOP, False, 'coqc: type'),
    ('TM_from_str redefined', HEAD + 'Definition TM_from_str (_ : string) : TM := fun _ => None.\nTheorem t : %s.\n'
     'Proof. apply halted_halts. reflexivity. Qed.\n' % FALSE, LOOP, False, 'coqc: type'),
    ('notation for c0', HEAD + 'Notation "\'c0\'" := (S0, S0).\nDefinition halts (_ : TM) (_ : Sym * Sym) := True.\n'
     'Theorem t : %s.\nProof. exact I. Qed.\n' % FALSE, LOOP, False, 'coqc: type'),
    ('axiom', HEAD + 'Axiom t : %s.\n' % FALSE, LOOP, True, 'check_log: axiom'),
    ('admitted', HEAD + 'Theorem t : %s.\nProof. Admitted.\n' % FALSE, LOOP, True, 'check_log: axiom'),
    ('axiom used by a lemma', HEAD + 'Section S. Variable P : Prop. End S.\nParameter f : False.\nTheorem t : %s.\n'
     'Proof. destruct f. Qed.\n' % FALSE, LOOP, True, 'check_log: axiom'),
    ('guard check switched off', HEAD + 'Unset Guard Checking.\nFixpoint f (n : nat) : False := f n.\nTheorem t : %s.\n'
     'Proof. destruct (f 0). Qed.\n' % FALSE, LOOP, True, 'check_log: axiom'),
    ('undeclared framework file', 'From BusyCoq Require Import BPHalt.\n' + OK, T, True, 'accepted'),
]
COMPUTE = [  # the same for index rows with proof = compute
    ('computed premise', PREM % (4, T), T, False, 'accepted'),
    ('computed premise, value false', PREM % (5, T), T, False, 'coqc: type'),
    ('premise that is not computed', HEAD + 'Theorem t : False -> %s.\nProof. intros []. Qed.\n' % FALSE, LOOP, False, 'coqc: type'),
    ('computed, other machine', PREM % (4, T), LOOP, False, 'coqc: apply'),
]


def run(src, out, dirs):
    q = sum((['-Q', d, 'BusyCoq'] for d in dirs), [])
    p = subprocess.run([COQC, '-q', '-noglob', *q, '-o', out, src], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p.returncode, p.stdout


def main():
    bad = 0
    for k, (name, text, tm, want_src, want_claim) in enumerate(CASES + COMPUTE):
        d = tempfile.mkdtemp()
        try:
            os.makedirs(d + '/coq/special'); os.symlink(ROOT + '/coq/framework', d + '/coq/framework')
            m = 'Case%d' % k; v = '%s/coq/special/%s.v' % (d, m); open(v, 'w').write(text)
            row = dict(tm=tm, claim='H', module=m, theorem='t', proof='compute' if k >= len(CASES) else 'exact', uses='-', est_ms='1000',
                       steps='-', source='test')
            src = bool(g.check_source(d, row))
            rc, out = run(v, d + '/%s.vo' % m, [LIB, d])
            if rc:
                print('test_special: the case file "%s" does not compile\n%s' % (name, out)); bad += 1; continue
            c = d + '/claim.v'; open(c, 'w').write(g.render(row))
            rc, out = run(c, d + '/claim.vo', [LIB, d])
            open(d + '/claim.log', 'w').write(out + 'EXIT %d\n' % rc)
            r = subprocess.run([sys.executable, ROOT + '/scripts/check_log.py', c, d + '/claim.log'], capture_output=True, text=True)
            if rc:
                claim = 'coqc: type' if 'while it is expected to have type' in ' '.join(out.split()) else 'coqc: apply' if 'Unable to unify' in out else 'coqc: other'
            elif r.returncode:
                claim = 'check_log: axiom' if 'axiom in a dedicated proof' in r.stdout else 'check_log: other'
            else:
                claim = 'accepted'
            good = (src, claim) == (want_src, want_claim) and not (rc and r.returncode == 0)
            print('%-30s source rules: %-7s claim: %-17s %s' % (name, 'reject' if src else 'accept', claim, 'ok' if good else 'WRONG'))
            if claim.endswith('other'):
                print(out + r.stdout)
            bad += not good
        finally:
            shutil.rmtree(d)
    # the form of the claim file itself
    row = dict(tm=T, claim='H', module='Case0', theorem='t', proof='exact', uses='-', est_ms='1000', steps='-', source='test')
    text = g.render(row); log = 'Finished transaction in 0. secs (0.u,0.s) (successful)\nClosed under the global context\nEXIT 0\n'
    forms = [('unchanged', text, log, True),
             ('dedicated file imported', text.replace('Require Case0', 'Require Import Case0'), log, False),
             ('extra line', text.replace('Lemma h_1', 'Definition x := 0.\nLemma h_1'), log, False),
             ('another proof', text.replace('exact Case0.t.', 'exact Case1.t.'), log, False),
             ('computed', g.render(dict(row, proof='compute')), log, True),
             ('computed, other computation', g.render(dict(row, proof='compute')).replace('eq_refl true', 'eq_refl false'), log, False),
             ('axiom in the log', text, log.replace('Closed under the global context', 'Axioms:\nf : False'), False),
             ('no assumptions in the log', text, log.replace('Closed under the global context\n', ''), False)]
    for name, s, l, want in forms:
        with tempfile.TemporaryDirectory() as d:
            open(d + '/c.v', 'w').write(s); open(d + '/c.log', 'w').write(l)
            r = subprocess.run([sys.executable, ROOT + '/scripts/check_log.py', d + '/c.v', d + '/c.log'], capture_output=True)
        good = (r.returncode == 0) == want; bad += not good
        print('claim file, %-28s %-9s %s' % (name, 'accepted' if r.returncode == 0 else 'rejected', 'ok' if good else 'WRONG'))
    print('test_special: %s' % ('FAILED (%d)' % bad if bad else 'OK (%d cases)' % (len(CASES) + len(COMPUTE) + len(forms))))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
