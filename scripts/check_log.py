#!/usr/bin/env python3
"""check_log.py SOURCE.v LOG: check one compiled proof file and its coqc output.

Source checks
  - no Admitted / admit / Axiom / Parameter / Hypothesis / Variable / Conjecture / ... anywhere
  - every line is one of: the leading comment, the imports (NArith, List, BusyCoq's Individual72 / TC72 / BPTC),
    a claim  Lemma NAME: ~halts (TM_from_str "<7-state TM>") c0.  followed by exactly one proof line of the forms
    rendered by scripts/gen_bitpack.py (bp_TC2_spec, bp_CY2_spec, or busycoq's decide_TC_spec) ending in
    'Time Qed.' and by 'Print Assumptions NAME.', and the final  Definition ALL := (...). Print Assumptions ALL.
    (so a proof file cannot redefine halts, c0, TM_from_str or anything else)
Log checks (coqc stdout+stderr, last line 'EXIT <code>' appended by build.sh)
  - EXIT 0, no 'Error' line
  - one 'Finished transaction ... (successful)' per Time Qed
  - one assumptions block ('Axioms:' or 'Closed under the global context') per Print Assumptions command,
    every listed axiom in the allowlist: PrimInt63.* (the bitpack checker uses int, add, sub, mul, lsr, land, eqb,
    ltb), Uint63.eqb_refl, Uint63.eqb_correct
Bouncer proof files (rendered by scripts/gen_bouncers.py; recognized by the import of BouncersT72I) have their own
grammar: the leading comment, exactly the three import lines of gen_bouncers.py, then for i = 1, 2, ... the four lines
    Definition sp_<i> : list (N * N) := [(a, b); ...]%N.
    Definition sh_<i> : list (N * N) := [(a, b); ...]%N.
    Lemma nh_<i>: ~halts (TM_from_str "<7-state TM>") c0.
    Proof. apply (verify_bouncer_t72i_correct _ <L|R> <n0>%N <n1>%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.
(a list may be empty: []%N) and finally  Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.  Their log
must contain exactly one assumptions block, 'Closed under the global context' (no axiom at all is allowed for the bouncer checker).
Bouncer proof files with the chunked n0 prefix (recognized by the import of BouncersPF) have the same grammar with the
import  From BusyCoq Require Import BouncersPF.  instead of BouncersT72I and the proof line
    Proof. apply (verify_bouncer_pf72i_correct _ <L|R> <m>%N <k>%N <nl>%N <nr>%N <n1>%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.
and the same log requirement (exactly one block, 'Closed under the global context').
CTL proof files (rendered by scripts/gen_ctl.py; recognized by the import of CTL72) have the grammar: the leading
comment, exactly the import line of gen_ctl.py, then for i = 1, 2, ... the two lines
    Lemma nh_<i>: ~halts (TM_from_str "<7-state TM>") c0.
    Proof. rewrite halts_halts'. apply (decide_nonhalt_spec _ (<constructor> <n> ...)). vm_cast_no_check (eq_refl true). Time Qed.
(constructor and arity as in scripts/gen_ctl.py) and finally  Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.
A CTL file may have the second import line  From BusyCoq Require Import CTLIter72.  (gen_ctl.py: HDR_CPS); then a proof
line may also apply decide_nonhalt_cps_spec instead of decide_nonhalt_spec (same arguments, same allowlist).
Their log must contain exactly one assumptions block whose axioms are all in CTL_ALLOWED: the primitive integer and
array operations and the axioms that specify them in Coq's standard library (busycoq's CTL.v uses PArray hash tables
and Uint63 arithmetic): PrimInt63.*, PArray.{array, make, get, set, length, get_make, get_set_same, get_set_other,
length_make, length_set}, Uint63.{eqb_refl, eqb_correct, ltb_spec, add_spec, mod_spec, of_to_Z}.
RRBA proof files (rendered by tools/rrba/rbatch.py; recognized by the import of RRBA72) have the grammar: the leading
comment, exactly the three import lines of rbatch.py (RRBA72, then Individual72, then String/NArith), then for
i = 1, 2, ... the two lines
    Lemma nh_<i>: ~halts (TM_from_str "<7-state TM>") c0.
    Proof. apply (rrba72_loop<1|2>_correct _ (<b0>%nat, <b1>%nat) <n_skip> <k> <maxT>%N). vm_cast_no_check (eq_refl true). Time Qed.
(busycoq's RRBA.v deciders, coq/framework/RRBA72.v) and finally  Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.
A file that also imports RRBAFast72 (after RRBA72) may use rrba72_fast<1|2>_correct (RRBAFast72.v) in the same form.
Their log must contain exactly one assumptions block whose axioms are all in CTL_ALLOWED (RRBA.v uses the same
primitive integers and PArray hash tables as CTL.v).
Halt proof files (rendered by scripts/gen_halt.py; recognized by the import of BPHalt) are the only files with a
positive claim. Their grammar: the leading comment, exactly the two import lines of gen_halt.py (NArith, then
Individual72 TC72 BPHalt), then for i = 1, 2, ... the two lines
    Lemma h_<i>: halts (TM_from_str "<7-state TM>") c0.
    Proof. apply (bp_HALT_spec _ <p>%positive). vm_cast_no_check (eq_refl true). Time Qed.
(coq/framework/BPHalt.v) and finally  Definition ALL := (h_1, ..., h_k). Print Assumptions ALL.  Their log must contain
exactly one assumptions block, 'Closed under the global context' (no axiom at all is allowed for the halting checker).
Accelerated-checker proof files (rendered by scripts/gen_accel.py; recognized by the import of BlockSim72) claim either
halting or non-halting, never both in one file. Their grammar: the leading comment, exactly the two import lines of
gen_accel.py, then for i = 1, 2, ... the two lines
    Lemma h_<i>: halts (TM_from_str "<7-state TM>") c0.
    Proof. apply (accel_halts _ <p> (Pos.to_nat <K>) <N>). vm_cast_no_check (eq_refl (Some true)). Time Qed.
or, in a non-halting file, for every i
    Lemma nh_<i>: ~halts (TM_from_str "<7-state TM>") c0.
    Proof. apply (accel_nonhalts _ <p> (Pos.to_nat <K>) <N>). vm_cast_no_check (eq_refl (Some false)). Time Qed.
(coq/framework/BlockSim72.v) and finally  Definition ALL := (...). Print Assumptions ALL.  Their log must contain exactly
one assumptions block, 'Closed under the global context' (no axiom at all is allowed).
Claim files of the dedicated proofs in coq/special/ (rendered by scripts/gen_special.py; recognized by a line
From BusyCoq Require <module>.  without Import) consist of the leading comment, the three import lines, one lemma
    Lemma h_1: halts (TM_from_str "<7-state TM>") c0.        (or nh_1: ~halts ...)
    Proof. exact <module>.<theorem>. Time Qed.               (or apply <module>.<theorem>. vm_cast_no_check (eq_refl true).)
and the two final lines. The module is not imported, so it cannot change the meaning of the statement. Their log must
contain exactly one assumptions block, 'Closed under the global context', which covers the dedicated proof too.
A 'halts' claim (without '~') is accepted only in these three kinds of files, and only with the proof lines above.
Prints 'lemmas N' and exits 0 if everything passes; otherwise prints the problems and exits 1."""
import os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_bitpack import PROOF_RE  # noqa: E402
import gen_accel  # noqa: E402
import gen_ctl  # noqa: E402
import gen_halt  # noqa: E402
import gen_special  # noqa: E402

ALLOWED = re.compile(r'^(PrimInt63\.[A-Za-z0-9_]+|Uint63\.eqb_refl|Uint63\.eqb_correct)$')
FORBID = re.compile(r'\b(Admitted|admit|Axiom|Axioms|Parameter|Parameters|Hypothesis|Hypotheses|Variable|Variables|'
                    r'Conjecture|Context|Declare\s+ML|Unset\s+Guard|Unset\s+Positivity|Unset\s+Universe|Extract|'
                    r'Fail)\b')
TM = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
LEMMA = re.compile(r'^Lemma (\w+): ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')
IMPORTS = ('Require Import NArith.', 'Require Import List. Import ListNotations.')
FROM = re.compile(r'^From BusyCoq Require Import ((?:Individual72|TC72|BPTC)(?: (?:Individual72|TC72|BPTC))*)\.$')
ALL = re.compile(r'^Definition ALL := \((\w+(?:, \w+)*)\)\.$')
CTL_ALLOWED = re.compile(r'^(PrimInt63\.[A-Za-z0-9_]+|PArray\.(?:array|make|get|set|length|get_make|get_set_same|'
                         r'get_set_other|length_make|length_set)|Uint63\.(?:eqb_refl|eqb_correct|ltb_spec|add_spec|'
                         r'mod_spec|of_to_Z))$')
C_IMPORTS = ['From BusyCoq Require Import CTL72.']
C_IMPORT_CPS = 'From BusyCoq Require Import CTLIter72.'
C_LEMMA = re.compile(r'^Lemma nh_(\d+): ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')
C_PROOF_RE = (r"^Proof\. rewrite halts_halts'\. apply \(%s _ \((" + '|'.join(gen_ctl.ARITY) +
              r")((?: (?:0|[1-9]\d{0,17}))+(?: (?:true|false))?)\)\)\. vm_cast_no_check \(eq_refl true\)\. Time Qed\.$")
C_PROOF = re.compile(C_PROOF_RE % 'decide_nonhalt_spec')
C_PROOF_CPS = re.compile(C_PROOF_RE % '(?:decide_nonhalt_spec|decide_nonhalt_cps_spec)')
R_IMPORTS = ['From BusyCoq Require Import RRBA72.', 'From BusyCoq Require Import Individual72.',
             'Require Import String NArith. Open Scope string.']
RF_IMPORTS = R_IMPORTS[:1] + ['From BusyCoq Require Import RRBAFast72.'] + R_IMPORTS[1:]   # files with fast lemmas
R_LEMMA = C_LEMMA
R_PROOF = re.compile(r'^Proof\. apply \(rrba72_(loop|fast)[12]_correct _ \((?:0|[1-9]\d{0,2})%nat, (?:0|[1-9]\d{0,2})%nat\) '
                     r'(?:0|[1-9]\d?) (?:0|[1-9]\d?) [1-9]\d{0,8}%N\)\. vm_cast_no_check \(eq_refl true\)\. Time Qed\.$')
H_IMPORTS = gen_halt.IMPORTS          # Require Import NArith. / From BusyCoq Require Import Individual72 TC72 BPHalt.
H_LEMMA = gen_halt.LEMMA_RE           # Lemma h_<i>: halts (TM_from_str "<TM>") c0.
H_PROOF = gen_halt.PROOF_RE           # Proof. apply (bp_HALT_spec _ <p>%positive). vm_cast_no_check (eq_refl true). Time Qed.
A_IMPORTS = gen_accel.IMPORTS         # From BusyCoq Require Import Individual72 BlockSim72. / String PArith
B_IMPORTS = ['From BusyCoq Require Import BouncersT72I.', 'From BusyCoq Require Import Individual72.',
             'Require Import String NArith List. Import ListNotations. Open Scope string.']
PAIRS = r'\[(?:\(\d+, \d+\)(?:; \(\d+, \d+\))*)?\]'     # may be empty: []%N
B_DEF = re.compile(r'^Definition (sp|sh)_(\d+) : list \(N \* N\) := ' + PAIRS + r'%N\.$')
B_LEMMA = re.compile(r'^Lemma nh_(\d+): ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')
B_PROOF = re.compile(r'^Proof\. apply \(verify_bouncer_t72i_correct _ [LR] \d+%N \d+%N sp_(\d+) sh_(\d+)\)\. '
                     r'vm_cast_no_check \(eq_refl true\)\. Time Qed\.$')
B_PF_IMPORTS = ['From BusyCoq Require Import BouncersPF.'] + B_IMPORTS[1:]
B_PF_PROOF = re.compile(r'^Proof\. apply \(verify_bouncer_pf72i_correct _ [LR] (?:\d+%N ){5}sp_(\d+) sh_(\d+)\)\. '
                        r'vm_cast_no_check \(eq_refl true\)\. Time Qed\.$')


def leading_comment(lines, bad):
    """index of the first line after the leading comment block (0 if there is none)"""
    i = 0
    if lines and lines[0].startswith('(*'):
        while i < len(lines) and not lines[i].rstrip().endswith('*)'):
            i += 1
        i += 1
        head = '\n'.join(lines[:i])
        if head.count('(*') != 1 or head.count('*)') != 1:
            bad.append('the leading comment must be a single comment block')
    return i


def bouncer_source(lines, bad, pf=False):
    """grammar of a gen_bouncers.py file (pf: with the chunked-prefix checker BouncersPF); returns the lemma names"""
    imports, proof_re = (B_PF_IMPORTS, B_PF_PROOF) if pf else (B_IMPORTS, B_PROOF)
    i = leading_comment(lines, bad)
    if lines[i:i + 3] != imports:
        bad.append('line %d: the imports are not those of scripts/gen_bouncers.py' % (i + 1))
        return []
    i += 3
    names = []
    while i + 3 < len(lines) and lines[i].startswith('Definition sp_'):
        k = len(names) + 1
        d1, d2, lm, pf = (B_DEF.match(lines[i]), B_DEF.match(lines[i + 1]), B_LEMMA.match(lines[i + 2]),
                          proof_re.match(lines[i + 3]))
        if not (d1 and d2 and lm and pf) or (d1.group(1), d2.group(1)) != ('sp', 'sh') or \
                {d1.group(2), d2.group(2), lm.group(1), pf.group(1), pf.group(2)} != {str(k)}:
            bad.append('line %d: lemma %d is not of the generated four-line form' % (i + 1, k))
            return names
        names.append('nh_%d' % k)
        i += 4
    if not names:
        bad.append('no lemma')
    if lines[i:] != ['Definition ALL := (%s).' % ', '.join(names), 'Print Assumptions ALL.', '']:
        bad.append('line %d: the file does not end with Definition ALL := (nh_1, ...). Print Assumptions ALL.' % (i + 1))
    return names


def ctl_source(lines, bad):
    """grammar of a gen_ctl.py file; returns the lemma names"""
    i = leading_comment(lines, bad)
    if lines[i:i + len(C_IMPORTS)] != C_IMPORTS:
        bad.append('line %d: the imports are not those of scripts/gen_ctl.py' % (i + 1))
        return []
    i += len(C_IMPORTS)
    proof_re = C_PROOF
    if i < len(lines) and lines[i] == C_IMPORT_CPS:
        proof_re = C_PROOF_CPS
        i += 1
    names = []
    while i + 1 < len(lines) and lines[i].startswith('Lemma nh_'):
        k = len(names) + 1
        lm, pf = C_LEMMA.match(lines[i]), proof_re.match(lines[i + 1])
        if not (lm and pf) or lm.group(1) != str(k) or not gen_ctl.args_ok(pf.group(1), pf.group(2).split()):
            bad.append('line %d: lemma %d is not of the generated two-line form' % (i + 1, k))
            return names
        names.append('nh_%d' % k)
        i += 2
    if not names:
        bad.append('no lemma')
    if lines[i:] != ['Definition ALL := (%s).' % ', '.join(names), 'Print Assumptions ALL.', '']:
        bad.append('line %d: the file does not end with Definition ALL := (nh_1, ...). Print Assumptions ALL.' % (i + 1))
    return names


def rrba_source(lines, bad):
    """grammar of a tools/rrba/rbatch.py file; returns the lemma names"""
    i = leading_comment(lines, bad)
    fast = RF_IMPORTS[1] in lines
    imports = RF_IMPORTS if fast else R_IMPORTS
    if lines[i:i + len(imports)] != imports:
        bad.append('line %d: the imports are not those of tools/rrba/rbatch.py' % (i + 1))
        return []
    i += len(imports)
    names = []
    while i + 1 < len(lines) and lines[i].startswith('Lemma nh_'):
        k = len(names) + 1
        lm, pf = R_LEMMA.match(lines[i]), R_PROOF.match(lines[i + 1])
        if not (lm and pf) or lm.group(1) != str(k) or (pf.group(1) == 'fast' and not fast):
            bad.append('line %d: lemma %d is not of the generated two-line form' % (i + 1, k))
            return names
        names.append('nh_%d' % k)
        i += 2
    if not names:
        bad.append('no lemma')
    if lines[i:] != ['Definition ALL := (%s).' % ', '.join(names), 'Print Assumptions ALL.', '']:
        bad.append('line %d: the file does not end with Definition ALL := (nh_1, ...). Print Assumptions ALL.' % (i + 1))
    return names


def halt_source(lines, bad):
    """grammar of a scripts/gen_halt.py file; returns the lemma names"""
    i = leading_comment(lines, bad)
    if lines[i:i + len(H_IMPORTS)] != H_IMPORTS:
        bad.append('line %d: the imports are not those of scripts/gen_halt.py' % (i + 1))
        return []
    i += len(H_IMPORTS)
    names = []
    while i + 1 < len(lines) and lines[i].startswith('Lemma h_'):
        k = len(names) + 1
        lm, pf = H_LEMMA.match(lines[i]), H_PROOF.match(lines[i + 1])
        if not (lm and pf) or lm.group(1) != str(k):
            bad.append('line %d: lemma %d is not of the generated two-line form' % (i + 1, k))
            return names
        names.append('h_%d' % k)
        i += 2
    if not names:
        bad.append('no lemma')
    if lines[i:] != ['Definition ALL := (%s).' % ', '.join(names), 'Print Assumptions ALL.', '']:
        bad.append('line %d: the file does not end with Definition ALL := (h_1, ...). Print Assumptions ALL.' % (i + 1))
    return names


def accel_source(lines, bad):
    """grammar of a scripts/gen_accel.py file; returns the lemma names"""
    i = leading_comment(lines, bad)
    if lines[i:i + len(A_IMPORTS)] != A_IMPORTS:
        bad.append('line %d: the imports are not those of scripts/gen_accel.py' % (i + 1))
        return []
    i += len(A_IMPORTS)
    kind = 'H' if i < len(lines) and lines[i].startswith('Lemma h_') else 'N'     # the first lemma fixes the claim
    prefix = gen_accel.KINDS[kind][0]
    names = []
    while i + 1 < len(lines) and lines[i].startswith('Lemma '):
        k = len(names) + 1
        lm, pf = gen_accel.LEMMA_RE[kind].match(lines[i]), gen_accel.PROOF_RE[kind].match(lines[i + 1])
        if not (lm and pf) or lm.group(1) != str(k):
            bad.append('line %d: lemma %d is not of the generated two-line form' % (i + 1, k))
            return names
        names.append('%s_%d' % (prefix, k))
        i += 2
    if not names:
        bad.append('no lemma')
    if lines[i:] != ['Definition ALL := (%s).' % ', '.join(names), 'Print Assumptions ALL.', '']:
        bad.append('line %d: the file does not end with Definition ALL := (...). Print Assumptions ALL.' % (i + 1))
    return names


def special_source(lines, bad):
    """grammar of a scripts/gen_special.py file; returns the lemma names"""
    i = leading_comment(lines, bad)
    x = lines[i:]
    m = gen_special.REQUIRE_RE.match(x[1]) if len(x) == 8 else None
    if not m or x[0] != gen_special.IMPORT or x[2] != gen_special.SCOPE:
        bad.append('the file is not of the form of scripts/gen_special.py')
        return []
    pf = next((m2 for m2 in (p.match(x[4]) for p in gen_special.PROOF_RE.values()) if m2), None)
    name = 'h_1' if gen_special.LEMMA_RE['H'].match(x[3]) else 'nh_1' if gen_special.LEMMA_RE['N'].match(x[3]) else None
    if not name or not pf or pf.group(1) != m.group(1):
        bad.append('the lemma is not of the generated two-line form')
        return []
    if x[5:] != ['Definition ALL := (%s).' % name, 'Print Assumptions ALL.', '']:
        bad.append('the file does not end with Definition ALL := (%s). Print Assumptions ALL.' % name)
    return [name]


def main():
    src_path, log_path = sys.argv[1], sys.argv[2]
    src = open(src_path).read()
    log = open(log_path).read()
    bad = []

    if FORBID.search(src.replace('Print Assumptions', '')):
        bad.append('forbidden token in source: %r' % FORBID.search(src.replace('Print Assumptions', '')).group(0))
    lines = src.split('\n')
    bouncer_pf = 'From BusyCoq Require Import BouncersPF.' in lines
    bouncer = 'From BusyCoq Require Import BouncersT72I.' in lines or bouncer_pf
    ctl = C_IMPORTS[0] in lines
    rrba = R_IMPORTS[0] in lines
    halt = H_IMPORTS[1] in lines
    accel = A_IMPORTS[0] in lines
    special = any(gen_special.REQUIRE_RE.match(L) for L in lines)
    if sum((bouncer, ctl, rrba, halt, accel, special)) > 1:
        bad.append('imports of more than one proof family')
    names = []
    for i, L in enumerate([] if (bouncer or ctl or rrba or halt or accel or special) else lines):
        if L.startswith('Lemma') or L.startswith('Theorem') or L.startswith('Remark') or L.startswith('Fact') \
                or L.startswith('Corollary') or L.startswith('Proposition') or L.startswith('Example'):
            m = LEMMA.match(L)
            if not m:
                bad.append('line %d: statement not of the form Lemma X: ~halts (TM_from_str "...") c0.' % (i + 1))
                continue
            names.append(m.group(1))
            nxt = lines[i + 1] if i + 1 < len(lines) else ''
            pa = lines[i + 2] if i + 2 < len(lines) else ''
            if not PROOF_RE.match(nxt):
                bad.append('line %d: proof of %s is not one of the generated proof lines' % (i + 2, m.group(1)))
            if pa.strip() != 'Print Assumptions %s.' % m.group(1):
                bad.append('line %d: missing Print Assumptions %s.' % (i + 3, m.group(1)))
    if len(set(names)) != len(names):
        bad.append('duplicate lemma names')
    # line grammar: nothing but the leading comment, imports, lemma triples and the final ALL
    i = leading_comment(lines, bad)
    if bouncer:
        names = bouncer_source(lines, bad, bouncer_pf)
        i = len(lines)
    elif ctl:
        names = ctl_source(lines, bad)
        i = len(lines)
    elif rrba:
        names = rrba_source(lines, bad)
        i = len(lines)
    elif halt:
        names = halt_source(lines, bad)
        i = len(lines)
    elif accel:
        names = accel_source(lines, bad)
        i = len(lines)
    elif special:
        names = special_source(lines, bad)
        i = len(lines)
    expect_lemma_part = 0
    for j in range(i, len(lines)):
        L = lines[j]
        if expect_lemma_part:
            expect_lemma_part -= 1; continue
        if LEMMA.match(L):
            expect_lemma_part = 2; continue
        if L in IMPORTS or FROM.match(L) or L == 'Print Assumptions ALL.' or (L == '' and j == len(lines) - 1):
            continue
        m2 = ALL.match(L)
        if m2 and m2.group(1).split(', ') == names:
            continue
        bad.append('line %d: unexpected line %r' % (j + 1, L[:60]))
    n_pa = len(re.findall(r'^Print Assumptions \w+\.\s*$', src, re.M))
    n_qed = src.count('Time Qed.')

    m = re.search(r'^EXIT (\d+)\s*$', log, re.M)
    if not m or m.group(1) != '0':
        bad.append('coqc exit status %s' % (m.group(1) if m else 'missing'))
    if re.search(r'^Error', log, re.M):
        bad.append('Error in log')
    n_ok = len(re.findall(r'^Finished transaction in .*\(successful\)\s*$', log, re.M))
    if n_ok != n_qed:
        bad.append('%d successful Time Qed in log, %d in source' % (n_ok, n_qed))

    blocks = []
    ll = log.split('\n'); i = 0
    while i < len(ll):
        L = ll[i]
        if L.startswith('Closed under the global context'):
            blocks.append([]); i += 1; continue
        if L.startswith('Axioms:'):
            axs = []; i += 1
            while i < len(ll) and ll[i] and not ll[i].startswith(('Finished', 'File', 'Axioms', 'Closed', 'Error',
                                                                     'EXIT', 'Warning')):
                if not ll[i].startswith(' '):
                    axs.append(ll[i].split(' :')[0].strip())
                i += 1
            blocks.append(axs); continue
        i += 1
    if len(blocks) != n_pa:
        bad.append('%d assumption blocks in log, %d Print Assumptions in source' % (len(blocks), n_pa))
    for b in blocks:
        for a in b:
            if bouncer:
                bad.append('axiom in a bouncer file (none is allowed): %s' % a)
            elif halt:
                bad.append('axiom in a halt file (none is allowed): %s' % a)
            elif accel:
                bad.append('axiom in an accel file (none is allowed): %s' % a)
            elif special:
                bad.append('axiom in a dedicated proof (none is allowed): %s' % a)
            elif ctl or rrba:
                if not CTL_ALLOWED.match(a):
                    bad.append('axiom outside the CTL/RRBA allowlist: %s' % a)
            elif not ALLOWED.match(a):
                bad.append('axiom outside the allowlist: %s' % a)
    if (bouncer or ctl or rrba or halt or accel or special) and n_pa != 1:
        bad.append('%d Print Assumptions in a %s file, expected 1'
                   % (n_pa, 'bouncer' if bouncer else 'CTL' if ctl else 'RRBA' if rrba else 'accel' if accel else 'special' if special else 'halt'))
    if (halt or accel or special) and blocks != [[]]:
        bad.append('the file must print exactly one assumptions block, Closed under the global context')

    if bad:
        for b in sorted(set(bad)):
            print('PROBLEM', src_path, b)
        sys.exit(1)
    print('lemmas %d' % len(names))


if __name__ == '__main__':
    main()
