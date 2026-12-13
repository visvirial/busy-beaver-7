//! seg2 / config2 / rule2 / rule3 / rule4 algebra (RRBA.v 570-2270).

use crate::common::*;
use crate::rule0::{Cfg, Rule};
use crate::run0_fast::LazyStore as Store;
use crate::run0_lit::MAXT;
use std::rc::Rc;

pub type N3 = [u64; 3];
pub const N3_0: N3 = [0, 0, 0];
pub const N3_1: N3 = [0, 0, 1];

/// a word (shared, immutable)
pub type Word = Rc<[u8]>;
pub type Seg2 = Vec<(Word, N3)>;

thread_local! {
    static SYM_WORDS: [Word; 2] = [Rc::from(&[0u8][..]), Rc::from(&[1u8][..])];
}

/// the one-symbol word [s] (shared; equal by content to a freshly built one)
#[inline]
pub fn sym_word(s: u8) -> Word {
    SYM_WORDS.with(|w| w[s as usize].clone())
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Cfg2 {
    pub l: Seg2,
    pub r: Seg2,
    pub s: u8,
    pub d: u8,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum C4 {
    Inl(u64, u64),
    Inr(u64),
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Rule2 {
    pub c1: Cfg2,
    pub c2: Cfg2,
    pub c3: N3,
    pub c4: C4,
}

/// rule3 = (list (config2*config2), N3, N)
#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Rule3 {
    pub c12: Vec<(Cfg2, Cfg2)>,
    pub c3: N3,
    pub c4: u64,
}

pub type Rule2ls = Vec<Rule2>;
pub type Rule4 = Vec<(Rule2ls, Rule2ls)>;

// ---------------------------------------------------------------------------------------------
// substitution
// ---------------------------------------------------------------------------------------------

/// N3_subst i0 i1 (y0,y1,y) = i0*y0 + i1*y1 + (0,0,y)
#[inline]
pub fn n3_subst(i0: &N3, i1: &N3, y: &N3) -> R<N3> {
    Ok([
        nadd(nmul(i0[0], y[0])?, nmul(i1[0], y[1])?)?,
        nadd(nmul(i0[1], y[0])?, nmul(i1[1], y[1])?)?,
        nadd(nadd(nmul(i0[2], y[0])?, nmul(i1[2], y[1])?)?, y[2])?,
    ])
}

#[inline]
pub fn n3add(a: &N3, b: &N3) -> R<N3> {
    Ok([nadd(a[0], b[0])?, nadd(a[1], b[1])?, nadd(a[2], b[2])?])
}

pub fn seg2_subst(i0: &N3, i1: &N3, x: &Seg2) -> R<Seg2> {
    x.iter().map(|(w, y)| Ok((w.clone(), n3_subst(i0, i1, y)?))).collect()
}

pub fn config2_subst(i0: &N3, i1: &N3, x: &Cfg2) -> R<Cfg2> {
    Ok(Cfg2 { l: seg2_subst(i0, i1, &x.l)?, r: seg2_subst(i0, i1, &x.r)?, s: x.s, d: x.d })
}

pub fn rule2_subst(i0: N3, i1: N3, x: &Rule2) -> R<Rule2> {
    let c1 = config2_subst(&i0, &i1, &x.c1)?;
    let c2 = config2_subst(&i0, &i1, &x.c2)?;
    let mut c3 = n3_subst(&i0, &i1, &x.c3)?;
    // rule2_subst_simpl
    let c4 = match x.c4 {
        C4::Inl(l, r) => {
            let d = r.min(c3[2]);
            c3[2] -= d;
            C4::Inl(nsub(l, d), r - d)
        }
        C4::Inr(r) => {
            let d = r.min(c3[2]);
            c3[2] -= d;
            C4::Inr(r - d)
        }
    };
    Ok(Rule2 { c1, c2, c3, c4 })
}

pub fn rule3_subst(i0: N3, i1: N3, x: &Rule3) -> R<Rule3> {
    let c12 = x
        .c12
        .iter()
        .map(|(a, b)| Ok((config2_subst(&i0, &i1, a)?, config2_subst(&i0, &i1, b)?)))
        .collect::<R<Vec<_>>>()?;
    let mut c3 = n3_subst(&i0, &i1, &x.c3)?;
    let d = x.c4.min(c3[2]);
    c3[2] -= d;
    Ok(Rule3 { c12, c3, c4: x.c4 - d })
}

pub fn rule3_to_list_rule2(x: &Rule3) -> Rule2ls {
    x.c12.iter().map(|(a, b)| Rule2 { c1: a.clone(), c2: b.clone(), c3: x.c3, c4: C4::Inr(x.c4) }).collect()
}

pub fn rule3_from_list_rule2(x: &[Rule2]) -> R<Rule3> {
    let h = some(x.first())?;
    let C4::Inr(c4) = h.c4 else { return Err(Stop::Fail) };
    let v = Rule3 { c12: x.iter().map(|r| (r.c1.clone(), r.c2.clone())).collect(), c3: h.c3, c4 };
    // eqb (rule3_to_list_rule2 v) x  <=>  all share c3 and c4 = inr c4
    if x.iter().all(|r| r.c3 == h.c3 && r.c4 == C4::Inr(c4)) {
        Ok(v)
    } else {
        Err(Stop::Fail)
    }
}

pub fn rule2_i0_o_s(x: &Rule2) -> R<(Rule2, Rule2)> {
    Ok((rule2_subst([0, 0, 0], [0, 1, 0], x)?, rule2_subst([1, 0, 1], [0, 1, 0], x)?))
}

pub fn rule2_i1_o_s(x: &Rule2) -> R<(Rule2, Rule2)> {
    Ok((rule2_subst([1, 0, 0], [0, 0, 0], x)?, rule2_subst([1, 0, 0], [0, 1, 1], x)?))
}

pub fn rule2_lt_r_s(x: &Rule2) -> R<(Rule2, Rule2)> {
    match x.c4 {
        C4::Inl(l, r) => {
            let r1 = nsub(r, 1);
            let mut a = x.clone();
            a.c4 = C4::Inr(r1);
            let mut b = x.clone();
            b.c4 = C4::Inl(l, r1);
            Ok((a, b))
        }
        _ => Err(Stop::Fail),
    }
}

pub fn rule2_lt_to_eq(x: &Rule2, n: u64) -> R<Rule2> {
    match x.c4 {
        C4::Inl(l, r) => {
            let v = nsub(nsub(r, 1), n);
            if l <= v && v < r {
                let mut a = x.clone();
                a.c4 = C4::Inr(v);
                Ok(a)
            } else {
                Err(Stop::Fail)
            }
        }
        _ => Err(Stop::Fail),
    }
}

pub fn rule2_lt_to_eq2(x: &Rule2) -> R<Rule2> {
    match x.c4 {
        C4::Inl(l, r) if r > 0 => {
            if x.c3 == [1, 0, 0] && l == 0 {
                let mut a = x.clone();
                a.c3 = [1, 1, 0];
                a.c4 = C4::Inr(r - 1);
                Ok(a)
            } else {
                Err(Stop::Fail)
            }
        }
        _ => Err(Stop::Fail),
    }
}

pub fn rule2_eq_r_simpl(x: &Rule2) -> R<Rule2> {
    match x.c4 {
        C4::Inr(r) if x.c3 == [1, 0, 0] => rule2_subst([1, 0, r], [0, 1, 0], x),
        _ => Ok(x.clone()),
    }
}

pub fn rule2_subst_sc(x: &Rule2) -> R<Rule2> {
    let mut a = x.clone();
    a.c4 = match x.c4 {
        C4::Inl(l, r) => C4::Inl(l, nadd(r, 1)?),
        C4::Inr(r) => C4::Inr(nadd(r, 1)?),
    };
    Ok(a)
}

fn seg2_cat(a: &Seg2, b: &Seg2) -> Seg2 {
    let mut v = Vec::with_capacity(a.len() + b.len());
    v.extend_from_slice(a);
    v.extend_from_slice(b);
    v
}

/// rule2_subst1 x l r
pub fn rule2_subst1(x: &Rule2, l: &Seg2, r: &Seg2) -> Rule2 {
    let (l2, r2) = if x.c1.d == x.c2.d { (l, r) } else { (r, l) };
    Rule2 {
        c1: Cfg2 { l: seg2_cat(&x.c1.l, l), r: seg2_cat(&x.c1.r, r), s: x.c1.s, d: x.c1.d },
        c2: Cfg2 { l: seg2_cat(&x.c2.l, l2), r: seg2_cat(&x.c2.r, r2), s: x.c2.s, d: x.c2.d },
        c3: x.c3,
        c4: x.c4,
    }
}

/// rule2_subst2 x l r
pub fn rule2_subst2(x: &Rule2, l: &Seg2, r: &Seg2) -> Rule2 {
    let (l2, r2) = if x.c1.d == x.c2.d { (l, r) } else { (r, l) };
    Rule2 {
        c1: Cfg2 { l: seg2_cat(&x.c1.l, l2), r: seg2_cat(&x.c1.r, r2), s: x.c1.s, d: x.c1.d },
        c2: Cfg2 { l: seg2_cat(&x.c2.l, l), r: seg2_cat(&x.c2.r, r), s: x.c2.s, d: x.c2.d },
        c3: x.c3,
        c4: x.c4,
    }
}

// ---------------------------------------------------------------------------------------------
// rule2 -> rule0
// ---------------------------------------------------------------------------------------------

fn seg2_to_seg(x: &Seg2) -> R<Vec<u8>> {
    let mut out = Vec::new();
    for (w, y) in x {
        if y[0] != 0 || y[1] != 0 {
            return Err(Stop::Fail);
        }
        let n = to_nat(y[2])?;
        if (out.len() as u64) + (n as u64) * (w.len() as u64) > NAT_CAP {
            return Err(Stop::Overflow);
        }
        tick(n as u64)?;
        for _ in 0..n {
            out.extend_from_slice(w);
        }
    }
    Ok(out)
}

fn config2_to_config0(x: &Cfg2) -> R<Cfg> {
    Ok(Cfg { l: seg2_to_seg(&x.l)?, r: seg2_to_seg(&x.r)?, s: x.s, d: x.d })
}

pub fn rule2_to_rule0(x: &Rule2) -> R<Rule> {
    Ok(Rule { a: config2_to_config0(&x.c1)?, b: config2_to_config0(&x.c2)? })
}

/// append `seg2_to_seg x` to `out`; Err(Fail) as soon as `out` would exceed `max_total` symbols (used only
/// where such a result can only be an unallocated rule, i.e. the Coq boolean is false)
fn seg2_to_seg_buf(x: &Seg2, out: &mut Vec<u8>, max_total: usize) -> R<usize> {
    let s = out.len();
    for (w, y) in x {
        if y[0] != 0 || y[1] != 0 {
            return Err(Stop::Fail);
        }
        if out.len() as u128 + (y[2] as u128) * (w.len() as u128) > max_total as u128 {
            return Err(Stop::Fail);
        }
        let n = to_nat(y[2])?;
        if ((out.len() - s) as u64) + (n as u64) * (w.len() as u64) > NAT_CAP {
            return Err(Stop::Overflow);
        }
        tick(n as u64)?;
        if w.len() == 1 {
            out.resize(out.len() + n, w[0]);
        } else {
            out.reserve(n * w.len());
            for _ in 0..n {
                out.extend_from_slice(w);
            }
        }
    }
    Ok(out.len() - s)
}

/// `rule2_to_rule0 x` written to `buf` (cleared) as the four sides a.l, a.r, b.l, b.r in list order;
/// returns their lengths and the (s, sgn) of both configs. Err(Fail) if the rule would be longer than
/// `max_total` symbols in all (the caller guarantees that no allocated rule is that long).
pub fn rule2_to_rule0_buf(x: &Rule2, buf: &mut Vec<u8>, max_total: usize) -> R<([usize; 4], [u8; 4])> {
    buf.clear();
    let la = seg2_to_seg_buf(&x.c1.l, buf, max_total)?;
    let ra = seg2_to_seg_buf(&x.c1.r, buf, max_total)?;
    let lb = seg2_to_seg_buf(&x.c2.l, buf, max_total)?;
    let rb = seg2_to_seg_buf(&x.c2.r, buf, max_total)?;
    Ok(([la, ra, lb, rb], [x.c1.s, x.c1.d, x.c2.s, x.c2.d]))
}

/// `rule2_to_list_rule0 T x` followed by "every element is an allocated rule" (`forallb get_id`), with an
/// early exit at the first unallocated element: Ok(()) if the list is Some and all are allocated, Err(Fail)
/// if the list is None or one element is not allocated (the Coq boolean is false in both cases).
pub fn rule2_list_rule0_allocated(st: &Store, t: u64, x: &Rule2, buf: &mut Vec<u8>) -> R<()> {
    // every allocated rule's content lies in the phase-A arena, so a longer leaf is not allocated
    let max_total = st.max_rule_len();
    rule2_to_list_rule0_each(t, x, &mut |y: &Rule2| {
        let (lens, sd) = rule2_to_rule0_buf(y, buf, max_total)?;
        if st.get_id_buf(buf, lens, sd).is_some() {
            Ok(())
        } else {
            Err(Stop::Fail)
        }
    })
}

/// rule2_to_list_rule0 T x, calling `f` on each leaf (in list order) instead of building the list; the
/// leaf's `rule2_to_rule0` is left to `f`
fn rule2_to_list_rule0_each(t: u64, x: &Rule2, f: &mut dyn FnMut(&Rule2) -> R<()>) -> R<()> {
    if t == 0 {
        return Err(Stop::Fail);
    }
    tick(1)?;
    let t = t - 1;
    let [a0, a1, a2] = x.c3;
    match x.c4 {
        C4::Inl(l, r) => {
            if l < r {
                let (x0, x1) = rule2_lt_r_s(x)?;
                rule2_to_list_rule0_each(t, &x0, f)?;
                rule2_to_list_rule0_each(t, &x1, f)?;
            }
            Ok(())
        }
        C4::Inr(r) => {
            if r < a2 {
                return Ok(());
            }
            if a1 == 0 {
                if a0 == 1 && a2 == 0 {
                    rule2_to_list_rule0_each(t, &rule2_subst([0, 0, r], [0, 1, 0], x)?, f)
                } else if a0 == 0 {
                    f(x)
                } else {
                    Err(Stop::Fail)
                }
            } else {
                let (x0, x1) = rule2_i1_o_s(x)?;
                rule2_to_list_rule0_each(t, &x0, f)?;
                rule2_to_list_rule0_each(t, &x1, f)
            }
        }
    }
}

/// rule2_to_list_rule0 T x, appending to `out`
#[allow(dead_code)]
pub fn rule2_to_list_rule0(t: u64, x: &Rule2, out: &mut Vec<Rule>) -> R<()> {
    if t == 0 {
        return Err(Stop::Fail);
    }
    tick(1)?;
    let t = t - 1;
    let [a0, a1, a2] = x.c3;
    match x.c4 {
        C4::Inl(l, r) => {
            if l < r {
                let (x0, x1) = rule2_lt_r_s(x)?;
                rule2_to_list_rule0(t, &x0, out)?;
                rule2_to_list_rule0(t, &x1, out)?;
            }
            Ok(())
        }
        C4::Inr(r) => {
            if r < a2 {
                return Ok(());
            }
            if a1 == 0 {
                if a0 == 1 && a2 == 0 {
                    rule2_to_list_rule0(t, &rule2_subst([0, 0, r], [0, 1, 0], x)?, out)
                } else if a0 == 0 {
                    out.push(rule2_to_rule0(x)?);
                    Ok(())
                } else {
                    Err(Stop::Fail)
                }
            } else {
                let (x0, x1) = rule2_i1_o_s(x)?;
                rule2_to_list_rule0(t, &x0, out)?;
                rule2_to_list_rule0(t, &x1, out)
            }
        }
    }
}

fn seg0to2(x: &[u8]) -> Seg2 {
    x.iter().map(|&a| (sym_word(a), N3_1)).collect()
}

pub fn rule0to2(x: &Rule) -> Rule2 {
    Rule2 {
        c1: Cfg2 { l: seg0to2(&x.a.l), r: seg0to2(&x.a.r), s: x.a.s, d: x.a.d },
        c2: Cfg2 { l: seg0to2(&x.b.l), r: seg0to2(&x.b.r), s: x.b.s, d: x.b.d },
        c3: N3_0,
        c4: C4::Inl(0, 1),
    }
}

fn config2_no_var(x: &Cfg2) -> bool {
    x.l.iter().chain(x.r.iter()).all(|(_, y)| y[0] == 0 && y[1] == 0)
}

pub fn rule2_no_var(x: &Rule2) -> bool {
    x.c3 == N3_0 && x.c4 == C4::Inl(0, 1) && config2_no_var(&x.c1) && config2_no_var(&x.c2)
}

/// solve_rule2_O
pub fn solve_rule2_o(st: &Store, x: &Rule2) -> R<bool> {
    if !rule2_no_var(x) {
        return Ok(false);
    }
    let mut buf = Vec::new();
    Ok(alt(rule2_list_rule0_allocated(st, MAXT, x, &mut buf))?.is_some())
}

// ---------------------------------------------------------------------------------------------
// simpl_seg2 / solve_config2_eq
// ---------------------------------------------------------------------------------------------

fn simpl_seg2_unfold(a: &Seg2) -> R<Seg2> {
    let mut out: Seg2 = Vec::new();
    for (w, y) in a {
        let n = to_nat(y[2])?;
        if (out.len() as u64) + (n as u64) * (w.len() as u64) > NAT_CAP {
            return Err(Stop::Overflow);
        }
        tick(n as u64 * w.len() as u64)?;
        let (w0, w1) = (sym_word(0), sym_word(1));
        out.reserve(n * w.len());
        for _ in 0..n {
            for &s in w.iter() {
                out.push((if s == 0 { w0.clone() } else { w1.clone() }, N3_1));
            }
        }
        if !(y[0] == 0 && y[1] == 0) {
            out.push((w.clone(), [y[0], y[1], 0]));
        }
    }
    Ok(out)
}

/// simpl_seg2_rot (right fold) with simpl_seg2_rot_0
fn simpl_seg2_rot(a: Seg2) -> Seg2 {
    // process from the last entry to the first; `t` holds the result of the suffix (as a Vec in order)
    let mut t: Vec<(Word, N3)> = Vec::with_capacity(a.len()); // stored reversed: t_rev[len-1] is the head
    let mut heads: Vec<(Word, N3)> = Vec::new();
    for (x0, y0) in a.into_iter().rev() {
        if y0 == N3_1 {
            t.push((x0, y0));
        } else {
            // rot_0 x0 y0 t
            let mut x = x0.to_vec();
            heads.clear();
            loop {
                let ok = match (t.last(), x.first()) {
                    (Some((hw, hy)), Some(&xh)) => *hy == N3_1 && hw.len() == 1 && hw[0] == xh,
                    _ => false,
                };
                if !ok {
                    break;
                }
                let h = t.pop().unwrap();
                heads.push(h);
                x.rotate_left(1);
            }
            // the rotated word is a new Rc only if it changed (equal content either way)
            if heads.is_empty() {
                t.push((x0, y0));
            } else {
                t.push((Rc::from(&x[..]), y0));
            }
            while let Some(h) = heads.pop() {
                t.push(h);
            }
        }
    }
    t.reverse();
    t
}

/// simpl_seg2_merge (right fold)
fn simpl_seg2_merge(a: Seg2) -> R<Seg2> {
    let mut t: Vec<(Word, N3)> = Vec::with_capacity(a.len()); // reversed
    for (x0, y0) in a.into_iter().rev() {
        match t.last_mut() {
            Some((x1, y1)) if *x1 == x0 => {
                *y1 = n3add(&y0, y1)?;
                // keep x0 (equal to x1)
            }
            _ => t.push((x0, y0)),
        }
    }
    t.reverse();
    Ok(t)
}

pub fn simpl_seg2(a: &Seg2) -> R<Seg2> {
    let u = simpl_seg2_unfold(a)?;
    let r = simpl_seg2_rot(u);
    simpl_seg2_merge(r)
}

pub fn solve_config2_eq(a: &Cfg2, b: &Cfg2) -> R<bool> {
    if a.s != b.s || a.d != b.d {
        // simpl does not change s, sgn; the comparison of the sides is still evaluated in Coq, but the
        // result is false either way (pure)
        return Ok(false);
    }
    // simpl_seg2 is a pure function: equal inputs give equal outputs (skips the work)
    let eq = |x: &Seg2, y: &Seg2| -> R<bool> {
        if x == y {
            return Ok(true);
        }
        Ok(simpl_seg2(x)? == simpl_seg2(y)?)
    };
    Ok(eq(&a.l, &b.l)? && eq(&a.r, &b.r)?)
}

// ---------------------------------------------------------------------------------------------
// rule4 helpers
// ---------------------------------------------------------------------------------------------

pub fn rule4_add(x: &mut Rule4, i: u64, y: Rule2) {
    if i < x.len() as u64 {
        x[i as usize].0.push(y);
    }
}

pub fn rule4_upd(x: &mut Rule4, i: u64, y: Rule2ls) {
    if i < x.len() as u64 {
        x[i as usize].1 = y;
    }
}

// ---------------------------------------------------------------------------------------------
// sigma score (phase F)
// ---------------------------------------------------------------------------------------------

fn seg2_is_all0(x: &Seg2) -> bool {
    x.iter().all(|(w, _)| w.iter().all(|&s| s == 0))
}

/// config2_sigma_score != 0
fn config2_sigma_nonzero(x: &Cfg2) -> bool {
    x.l.iter().chain(x.r.iter()).any(|(w, y)| y[0] != 0 && w.iter().any(|&s| s != 0))
}

fn rule2_check_sigma_score_0(x: &Rule2) -> bool {
    match x.c4 {
        C4::Inr(_) => {
            x.c3 == [1, 0, 0]
                && x.c1.s == 0
                && seg2_is_all0(&x.c1.l)
                && seg2_is_all0(&x.c1.r)
                && config2_sigma_nonzero(&x.c2)
        }
        _ => false,
    }
}

fn rule2_check_sigma_score(x: &Rule2) -> R<bool> {
    match alt(rule2_lt_to_eq(x, 0))? {
        Some(w) => Ok(rule2_check_sigma_score_0(&rule2_subst([1, 0, 0], N3_0, &w)?)
            || rule2_check_sigma_score_0(&rule2_subst(N3_0, [1, 0, 0], &w)?)),
        None => Ok(false),
    }
}

pub fn rule4_check_sigma_score(x: &Rule4) -> R<bool> {
    for (a, b) in x {
        for r in a.iter().chain(b.iter()) {
            if rule2_check_sigma_score(r)? {
                return Ok(true);
            }
        }
    }
    Ok(false)
}
