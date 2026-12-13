//! Module SegInterpolation (RRBA.v 2482-2780). Segments are slices in list order.

use crate::common::*;
use crate::rule0::{Cfg, Rule};
use crate::rule2::*;
use std::rc::Rc;

#[derive(Clone, Copy)]
struct Seg6<'a> {
    v00: &'a [u8],
    v01: &'a [u8],
    v02: &'a [u8],
    v10: &'a [u8],
    v11: &'a [u8],
    v20: &'a [u8],
}

fn seg_match(a: &[u8], b: &[u8], n: usize) -> bool {
    n <= a.len() && n <= b.len() && a[..n] == b[..n]
}

fn seg6_tl<'a>(x: &Seg6<'a>) -> Option<Seg6<'a>> {
    let h = *x.v00.first()?;
    let (h01, h02, h10, h11, h20) = (*x.v01.first()?, *x.v02.first()?, *x.v10.first()?, *x.v11.first()?, *x.v20.first()?);
    if h01 == h && h02 == h && h10 == h && h11 == h && h20 == h {
        Some(Seg6 {
            v00: &x.v00[1..],
            v01: &x.v01[1..],
            v02: &x.v02[1..],
            v10: &x.v10[1..],
            v11: &x.v11[1..],
            v20: &x.v20[1..],
        })
    } else {
        None
    }
}

fn seg6_tl_n<'a>(mut x: Seg6<'a>, n: usize) -> (Seg6<'a>, usize) {
    let mut m = 0;
    for _ in 0..n {
        match seg6_tl(&x) {
            Some(y) => {
                x = y;
                m += 1;
            }
            None => break,
        }
    }
    (x, m)
}

fn seg6_tl_i<'a>(x: &Seg6<'a>) -> Option<Seg6<'a>> {
    let (h10, h11, h20) = (*x.v10.first()?, *x.v11.first()?, *x.v20.first()?);
    if h10 == h11 && h11 == h20 {
        Some(Seg6 { v10: &x.v10[1..], v11: &x.v11[1..], v20: &x.v20[1..], ..*x })
    } else {
        None
    }
}

fn seg6_tl_j<'a>(x: &Seg6<'a>) -> Option<Seg6<'a>> {
    let (h01, h02, h11) = (*x.v01.first()?, *x.v02.first()?, *x.v11.first()?);
    if h01 == h02 && h02 == h11 {
        Some(Seg6 { v01: &x.v01[1..], v02: &x.v02[1..], v11: &x.v11[1..], ..*x })
    } else {
        None
    }
}

/// seg_sub x y: Some(rest) if y is a prefix of x
fn seg_sub<'a>(x: &'a [u8], y: &[u8]) -> Option<&'a [u8]> {
    if y.len() <= x.len() && x[..y.len()] == *y {
        Some(&x[y.len()..])
    } else {
        None
    }
}

fn check_suffix(x: &[u8], y: &[u8]) -> bool {
    match seg_sub(x, y) {
        Some(z) => seg_sub(x, z).is_none(),
        None => true,
    }
}

fn is_prime(x: &[u8]) -> bool {
    if x.is_empty() {
        return false;
    }
    (1..x.len()).all(|j| check_suffix(x, &x[j..]))
}

/// seg6_tl_i_n x x n 0 []: candidates, largest m first
fn seg6_tl_i_n<'a>(x0: &Seg6<'a>, n: usize) -> Vec<(Seg6<'a>, usize)> {
    let mut res = Vec::new();
    let mut x = *x0;
    let mut m = 0;
    for _ in 0..n {
        match seg6_tl_i(&x) {
            Some(y) => {
                x = y;
                m += 1;
                if seg_match(x0.v20, x.v20, m) && is_prime(&x0.v20[..m.min(x0.v20.len())]) {
                    res.push((x, m));
                }
            }
            None => break,
        }
    }
    res.reverse();
    res
}

fn seg6_tl_j_n<'a>(x0: &Seg6<'a>, n: usize) -> Vec<(Seg6<'a>, usize)> {
    let mut res = Vec::new();
    let mut x = *x0;
    let mut m = 0;
    for _ in 0..n {
        match seg6_tl_j(&x) {
            Some(y) => {
                x = y;
                m += 1;
                if seg_match(x0.v02, x.v02, m) && is_prime(&x0.v02[..m.min(x0.v02.len())]) {
                    res.push((x, m));
                }
            }
            None => break,
        }
    }
    res.reverse();
    res
}

fn push_rep(w: &[u8], c: N3, mut v: Seg2) -> R<Seg2> {
    if let Some((a, b)) = v.first_mut() {
        if **a == *w {
            *b = n3add(&c, b)?;
            return Ok(v);
        }
    }
    v.insert(0, (Rc::from(w), c));
    Ok(v)
}

/// seg_divmod x y T on reversed lists: strip copies of y from the END of x (both given in list order)
fn seg_divmod_rev(x: &[u8], y: &[u8], t: usize) -> (u64, usize) {
    // returns (p, remaining length of x)
    let mut n = x.len();
    let mut p = 0u64;
    for _ in 0..t {
        // seg_sub (rev x[..n]) (rev y): y is a suffix of x[..n]
        if y.len() <= n && x[n - y.len()..n] == *y {
            n -= y.len();
            p += 1;
        } else {
            break;
        }
    }
    (p, n)
}

fn push_const2(x: &[u8], mut v: Seg2) -> Seg2 {
    if !x.is_empty() {
        v.insert(0, (Rc::from(x), N3_1));
    }
    v
}

fn push_const(x: &[u8], mut v: Seg2) -> R<Seg2> {
    if let Some((a, b)) = v.first_mut() {
        let (p, n) = seg_divmod_rev(x, a, x.len() + 1);
        *b = n3add(b, &[0, 0, p])?;
        Ok(push_const2(&x[..n], v))
    } else {
        Ok(push_const2(x, v))
    }
}

fn calc(x: Seg6, l: usize, l0: usize, l1: usize, t: usize) -> R<Seg2> {
    if l == 0 && l0 == 0 && l1 == 0 {
        return Ok(Vec::new());
    }
    if t == 0 {
        return Err(Stop::Fail);
    }
    tick(1)?;
    let t = t - 1;
    let (x2, m) = seg6_tl_n(x, l);
    if m == 0 {
        for (xc, m) in seg6_tl_i_n(&x, l0) {
            let y = Seg6 { v20: &xc.v20[m.min(xc.v20.len())..], ..xc };
            if let Some(v) = alt(calc(y, l, l0 - m, l1, t))? {
                return push_rep(&xc.v20[..m.min(xc.v20.len())], [1, 0, 0], v);
            }
        }
        for (xc, m) in seg6_tl_j_n(&x, l1) {
            let y = Seg6 { v02: &xc.v02[m.min(xc.v02.len())..], ..xc };
            if let Some(v) = alt(calc(y, l, l0, l1 - m, t))? {
                return push_rep(&xc.v02[..m.min(xc.v02.len())], [0, 1, 0], v);
            }
        }
        Err(Stop::Fail)
    } else {
        let v = calc(x2, l - m, l0, l1, t)?;
        push_const(&x.v00[..m], v)
    }
}

fn seg_subst_dec(i0d: u64, i1d: u64, ls: Seg2) -> R<Seg2> {
    let mut out = ls;
    for (_, y) in out.iter_mut() {
        let dy = nadd(nmul(y[0], i0d)?, nmul(y[1], i1d)?)?;
        if y[2] < dy {
            return Err(Stop::Fail);
        }
        y[2] -= dy;
    }
    Ok(out)
}

pub fn to_seg2_6(i0d: u64, i1d: u64, v00: &[u8], v01: &[u8], v02: &[u8], v10: &[u8], v11: &[u8], v20: &[u8]) -> R<Seg2> {
    let l = v00.len();
    if v10.len() < l || v01.len() < l {
        return Err(Stop::Fail);
    }
    let l0 = v10.len() - l;
    let l1 = v01.len() - l;
    if !(v02.len() == l1 + l1 + l && v11.len() == l0 + l1 + l && v20.len() == l0 + l0 + l) {
        return Err(Stop::Fail);
    }
    let s = calc(Seg6 { v00, v01, v02, v10, v11, v20 }, l, l0, l1, 1 + l0 + l1 + l)?;
    seg_subst_dec(i0d, i1d, s)
}

pub fn to_seg2_3(i0d: u64, i1d: u64, v0: &[u8], v1: &[u8], v2: &[u8]) -> R<Seg2> {
    to_seg2_6(i0d, i1d, v0, v0, v0, v1, v1, v2)
}

fn to_config2_6(i0d: u64, i1d: u64, v: [&Cfg; 6]) -> R<Cfg2> {
    let (s, d) = (v[0].s, v[0].d);
    if !v.iter().all(|c| c.s == s && c.d == d) {
        return Err(Stop::Fail);
    }
    let l = to_seg2_6(i0d, i1d, &v[0].l, &v[1].l, &v[2].l, &v[3].l, &v[4].l, &v[5].l)?;
    let r = to_seg2_6(i0d, i1d, &v[0].r, &v[1].r, &v[2].r, &v[3].r, &v[4].r, &v[5].r)?;
    Ok(Cfg2 { l, r, s, d })
}

fn to_config2_3(i0d: u64, i1d: u64, v0: &Cfg, v1: &Cfg, v2: &Cfg) -> R<Cfg2> {
    if !(v0.s == v1.s && v0.d == v1.d && v0.s == v2.s && v0.d == v2.d) {
        return Err(Stop::Fail);
    }
    let l = to_seg2_3(i0d, i1d, &v0.l, &v1.l, &v2.l)?;
    let r = to_seg2_3(i0d, i1d, &v0.r, &v1.r, &v2.r)?;
    Ok(Cfg2 { l, r, s: v0.s, d: v0.d })
}

pub type Seg2x4 = [Seg2; 4];

pub fn to_4seg2_6(i0d: u64, i1d: u64, v: [&[Vec<u8>; 4]; 6]) -> R<Seg2x4> {
    let f = |j: usize| to_seg2_6(i0d, i1d, &v[0][j], &v[1][j], &v[2][j], &v[3][j], &v[4][j], &v[5][j]);
    Ok([f(0)?, f(1)?, f(2)?, f(3)?])
}

pub fn to_4seg2_3(i0d: u64, i1d: u64, v0: &[Vec<u8>; 4], v1: &[Vec<u8>; 4], v2: &[Vec<u8>; 4]) -> R<Seg2x4> {
    let f = |j: usize| to_seg2_3(i0d, i1d, &v0[j], &v1[j], &v2[j]);
    Ok([f(0)?, f(1)?, f(2)?, f(3)?])
}

pub fn to_rule2_6(i0d: u64, i1d: u64, v: [&Rule; 6], c3: N3, c4: C4) -> R<Rule2> {
    let c1 = to_config2_6(i0d, i1d, [&v[0].a, &v[1].a, &v[2].a, &v[3].a, &v[4].a, &v[5].a])?;
    let c2 = to_config2_6(i0d, i1d, [&v[0].b, &v[1].b, &v[2].b, &v[3].b, &v[4].b, &v[5].b])?;
    Ok(Rule2 { c1, c2, c3, c4 })
}

pub fn to_rule2_3(i0d: u64, i1d: u64, v0: &Rule, v1: &Rule, v2: &Rule, c3: N3, c4: C4) -> R<Rule2> {
    let c1 = to_config2_3(i0d, i1d, &v0.a, &v1.a, &v2.a)?;
    let c2 = to_config2_3(i0d, i1d, &v0.b, &v1.b, &v2.b)?;
    Ok(Rule2 { c1, c2, c3, c4 })
}
