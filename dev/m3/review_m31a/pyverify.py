#!/usr/bin/env python3
"""Independent re-implementation of busycoq Bouncers.v `verify_bouncer`
(original nat semantics, written from the Coq source, no code shared with
bouncer7 / certsim / BouncersVM*).  usage: pyverify.py CERTLINE-FILE [i]
Prints: tm  OK|FAIL(reason)  elapsed."""
import sys, re, time

def parse_tm(s):
    groups = s.split('_')
    assert len(groups) == 7, s
    tm = {}
    for q, g in enumerate(groups):
        assert len(g) == 6, s
        for sym in (0, 1):
            t = g[3*sym:3*sym+3]
            if t[0] in '01' and t[1] in 'LR' and t[2] in 'ABCDEFG':
                tm[(q, sym)] = (int(t[0]), t[1], 'ABCDEFG'.index(t[2]))
            else:
                tm[(q, sym)] = None
    return tm

def flip(tm):
    return {k: (None if v is None else (v[0], 'R' if v[1] == 'L' else 'L', v[2]))
            for k, v in tm.items()}

def concrete(tm, n0):
    """cmultistep tm n0 starting; returns (q, leftlist_is_empty, s, r) or None if halts.
    ctape semantics: cells never dropped; left list = visited cells left of head."""
    size = 1 << 22
    tape = bytearray(size)
    lo = hi = pos = size // 2      # visited range [lo, hi]
    q = 0
    T = [None] * 14
    for (qq, ss), v in tm.items():
        if v is not None:
            T[qq*2+ss] = (v[0], -1 if v[1] == 'L' else 1, v[2])
    for _ in range(n0):
        t = T[q*2 + tape[pos]]
        if t is None:
            return None
        tape[pos] = t[0]
        pos += t[1]
        q = t[2]
        if pos < lo:
            lo = pos
            if lo == 0: raise RuntimeError('tape')
        elif pos > hi:
            hi = pos
            if hi == size - 1: raise RuntimeError('tape')
    return q, pos == lo, tape[pos], list(tape[pos+1:hi+1])

# segments: ('S', x) or ('R', tuple)
def split_tape(split, t):
    out = []
    i = 0
    for nt, nr in split:
        tail = t[i:i+nt]; i = min(len(t), i + nt)
        rep = t[i:i+nr]; i = min(len(t), i + nr)
        out += [('S', x) for x in tail]
        out.append(('R', tuple(rep)))
    out += [('S', x) for x in t[i:]]
    return out

def substep_run(tm, n, q, l, r):
    """submultistep tm n (q, (L, l, r)); l, r are front-first python lists.
    returns (q, d, l, r) or None."""
    d = 'L'
    l = list(reversed(l)); r = list(reversed(r))   # stacks: top = last
    for _ in range(n):
        if d == 'L':
            if not l: return None
            s = l.pop()
        else:
            if not r: return None
            s = r.pop()
        t = tm[(q, s)]
        if t is None: return None
        s2, dd, q2 = t
        if dd == 'L':
            r.append(s2); d = 'L'
        else:
            l.append(s2); d = 'R'
        q = q2
    return q, d, list(reversed(l)), list(reversed(r))

def align(xs, rest_front):
    """align xs s, s given as front-first list of segments; returns front-first list."""
    if not xs:
        return rest_front
    L = len(xs); k = 0
    out = []
    i = 0
    while i < len(rest_front) and rest_front[i][0] == 'S' and rest_front[i][1] == xs[k % L]:
        out.append(rest_front[i]); i += 1; k += 1
    kk = k % L
    out.append(('R', tuple(xs[kk:] + xs[:kk])))
    return out + rest_front[i:]

def try_shift_rule(tm, q, s, r_stack, k, n):
    """r_stack: stack (top=last) of segments. returns new r_stack or None."""
    if len(r_stack) < k:
        # grab_tail needs k Symbols
        return None
    tail = []
    for j in range(k):
        seg = r_stack[-1-j]
        if seg[0] != 'S': return None
        tail.append(seg[1])
    rest = r_stack[:len(r_stack)-k]
    if n == 0: return None
    res = substep_run(tm, n, q, list(s), tail)
    if res is None: return None
    q2, d2, l2, r2 = res
    if d2 != 'L' or l2 or q2 != q: return None
    if r2[:len(tail)] != tail: return None
    s2 = r2[len(tail):]
    # align s2 rest (rest front-first = reversed stack); we only need a prefix scan
    out = [('S', x) for x in tail]
    if not s2:
        new_front = []
        restpart = rest
    else:
        Lx = len(s2); kk = 0
        consumed = 0
        while consumed < len(rest) and rest[-1-consumed][0] == 'S' and rest[-1-consumed][1] == s2[kk % Lx]:
            out.append(rest[-1-consumed]); consumed += 1; kk += 1
        kk %= Lx
        out.append(('R', tuple(s2[kk:] + s2[:kk])))
        restpart = rest[:len(rest)-consumed]
    return restpart + list(reversed(out))

def subsumes(t, u):
    """t, u front-first lists."""
    i = j = 0
    while True:
        if i == len(t) and j == len(u): return True
        if i == len(t): return False
        a = t[i]
        if j == len(u): return False
        b = u[j]
        if a[0] == 'R' and b[0] == 'R':
            if a[1] != b[1]: return False
            i += 1; j += 1; continue
        if b[0] == 'R':
            s = b[1]
            if not s:
                j += 1; continue
            # strip_sym_prefix s t[i:]
            for x in s:
                if i < len(t) and t[i][0] == 'S' and t[i][1] == x:
                    i += 1
                else:
                    return False
            continue
        if a[0] == 'S' and b[0] == 'S':
            if a[1] != b[1]: return False
            i += 1; j += 1; continue
        return False

def verify_l(tm, n0, n1, split, shifts):
    c = concrete(tm, n0)
    if c is None: return 'halts_in_n0'
    q, lempty, s, r = c
    if not lempty: return 'left_not_empty'
    if s != 0: return 'head_not_0'
    t0 = split_tape(split, r)
    # symbolic: d, l_stack, r_stack (top = last)
    d = 'L'; l = []; rr = list(reversed(t0)); sh = list(shifts); shi = 0
    ftm = flip(tm)
    for _ in range(n1):
        if d == 'L':
            if l and l[-1][0] == 'R':
                if shi >= len(sh): return 'no_shift'
                k, n = sh[shi]; shi += 1
                s_ = l.pop()[1]
                nr = try_shift_rule(tm, q, s_, rr, k, n)
                if nr is None: return 'shift_fail'
                rr = nr
                continue
            sym = l.pop()[1] if l else 0
            t = tm[(q, sym)]
            if t is None: return 'sym_halt'
            s2, dd, q2 = t
            if dd == 'L': rr.append(('S', s2)); d = 'L'
            else: l.append(('S', s2)); d = 'R'
            q = q2
        else:
            if rr and rr[-1][0] == 'R':
                if shi >= len(sh): return 'no_shift'
                k, n = sh[shi]; shi += 1
                s_ = rr.pop()[1]
                nl = try_shift_rule(ftm, q, s_, l, k, n)
                if nl is None: return 'shift_fail'
                l = nl
                continue
            sym = rr.pop()[1] if rr else 0
            t = tm[(q, sym)]
            if t is None: return 'sym_halt'
            s2, dd, q2 = t
            if dd == 'L': rr.append(('S', s2)); d = 'L'
            else: l.append(('S', s2)); d = 'R'
            q = q2
    if d != 'L' or l: return 'end_shape'
    q0 = c[0]
    if q != q0: return 'end_state'
    t1 = list(reversed(rr))
    if not subsumes(t1, t0): return 'not_subsumed'
    if n1 == 0: return 'n1_zero'
    return 'OK'

def parse_cert(line):
    m = re.match(r'(\S+) ([LR]) (\d+) (\d+) \[(.*?)\] \[(.*?)\]\s*$', line.strip())
    tm, d, n0, n1, sp, sh = m.groups()
    pairs = lambda s: [tuple(int(x) for x in p.split(',')) for p in re.findall(r'\(([^)]*)\)', s)]
    return tm, d, int(n0), int(n1), pairs(sp), pairs(sh)

def main():
    lines = [l for l in open(sys.argv[1]) if l.strip()]
    if len(sys.argv) > 2:
        lines = [lines[int(sys.argv[2])]]
    for line in lines:
        tm_s, d, n0, n1, sp, sh = parse_cert(line)
        tm = parse_tm(tm_s)
        if d == 'R': tm = flip(tm)
        t = time.time()
        res = verify_l(tm, n0, n1, sp, sh)
        print(f'{tm_s}\t{d}\t{n0}\t{res}\t{time.time()-t:.1f}', flush=True)

if __name__ == '__main__':
    main()
