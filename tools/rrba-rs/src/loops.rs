//! Phase B (`find_all_loop1`, RRBA.v 2798-2907) and phase C (`find_loop2`, 2909-3039).

use crate::common::*;
use crate::run0_lit::MAXT;

/// loop1_t = (p, a, d, b)
pub type L1 = [u64; 4];

/// xyX of an info entry: 8 lengths, the two boxes (s, sgn), and the child ids
#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Xy {
    len: [i64; 8],
    b1: (u8, u8),
    b2: (u8, u8),
    z: (u64, u64),
}

impl Xy {
    pub fn new(len: [i64; 8], b1: (u8, u8), b2: (u8, u8), z: (u64, u64)) -> Xy {
        Xy { len, b1, b2, z }
    }
}


struct B<'a> {
    x: &'a [Option<Xy>],
    /// 0 = None, else 1 + the two boxes: a 1-byte prefilter for check_loop1_at
    code: Vec<u8>,
    /// prev[j]: the largest j' < j with code[j'] == code[j] (u32::MAX if none or code[j] == 0)
    prev: Vec<u32>,
}

impl<'a> B<'a> {
    fn new(x: &'a [Option<Xy>]) -> B<'a> {
        let code = x
            .iter()
            .map(|e| match e {
                None => 0,
                Some(y) => 1 + (y.b1.0 * 2 + y.b1.1) * 14 + (y.b2.0 * 2 + y.b2.1),
            })
            .collect::<Vec<u8>>();
        let mut last = [u32::MAX; 256];
        let mut prev = vec![u32::MAX; code.len()];
        for (j, &c) in code.iter().enumerate() {
            if c != 0 {
                prev[j] = last[c as usize];
                last[c as usize] = j as u32;
            }
        }
        B { x, code, prev }
    }
    #[inline]
    fn code(&self, i: u64) -> u8 {
        if i < self.code.len() as u64 {
            self.code[i as usize]
        } else {
            0
        }
    }
    #[inline]
    fn get(&self, i: u64) -> Option<&Xy> {
        if i < self.x.len() as u64 {
            self.x[i as usize].as_ref()
        } else {
            None
        }
    }

    /// check_loop1_at i d
    fn check_loop1_at(&self, i: u64, d: u64) -> bool {
        // prefilter (same conditions, cheaper order): all four Some with equal boxes
        let c0 = self.code(i);
        if c0 == 0
            || self.code(isub(i, d)) != c0
            || self.code(isub(i, imul(d, 2))) != c0
            || self.code(isub(i, imul(d, 3))) != c0
        {
            return false;
        }
        let (Some(y0), Some(y1), Some(y2), Some(y3)) = (
            self.get(i),
            self.get(isub(i, d)),
            self.get(isub(i, imul(d, 2))),
            self.get(isub(i, imul(d, 3))),
        ) else {
            return false;
        };
        // boxes all equal (Box sub) and the lengths an arithmetic progression
        if y0.b1 != y1.b1 || y0.b2 != y1.b2 || y2.b1 != y1.b1 || y2.b2 != y1.b2 || y3.b1 != y2.b1 || y3.b2 != y2.b2 {
            return false;
        }
        for j in 0..8 {
            let dy = y0.len[j] - y1.len[j];
            if y2.len[j] != y1.len[j] - dy || y3.len[j] != y2.len[j] - dy {
                return false;
            }
        }
        // ids: z23 == z12 - (z01 - z12) componentwise (wrapping ints)
        let f = |a: u64, b: u64, c: u64, d: u64| {
            let z01 = isub(a, b);
            let z12 = isub(b, c);
            let z23 = isub(c, d);
            z23 == isub(z12, isub(z01, z12))
        };
        f(y0.z.0, y1.z.0, y2.z.0, y3.z.0) && f(y0.z.1, y1.z.1, y2.z.1, y3.z.1)
    }

    /// check_loop1 i d n: AND_{j<n} check_loop1_at (i - j) d
    fn check_loop1(&self, mut i: u64, d: u64, n: u64) -> R<bool> {
        // CPU-limit polling once per call (at most maxT checks per call)
        tick(1)?;
        for _ in 0..n {
            if !self.check_loop1_at(i, d) {
                return Ok(false);
            }
            i = isub(i, 1);
        }
        Ok(true)
    }

    fn expand_loop1(&self, mut i: u64, d: u64, d2: u64, n: u64) -> R<u64> {
        for _ in 0..n {
            if self.check_loop1(iadd(i, d), d, d2)? {
                i = iadd(i, d);
            } else {
                break;
            }
        }
        Ok(i)
    }

    /// `find_loop1 i 1 p 1 n` (the only form used by find_all_loop1), skipping the periods d for which
    /// check_loop1_at i d is false already by the prefilter code(i) == code(i - d). The literal loop tries
    /// d = 1, 2, ... and returns None at the first d with `i - 4d <s p` (monotone in d here: i, p, d are
    /// small nonnegative ints) or with no fuel left (d > n); the first success is the same d.
    fn find_loop1_1(&self, i: u64, p: u64, n: u64) -> R<Option<(u64, u64)>> {
        let c0 = self.code(i);
        if c0 == 0 {
            return Ok(None);
        }
        let mut j = self.prev[i as usize];
        while j != u32::MAX {
            let d = i - j as u64;
            if ilts(isub(i, imul(d, 4)), p) || d > n {
                return Ok(None);
            }
            if self.code(isub(i, imul(d, 2))) == c0 && self.code(isub(i, imul(d, 3))) == c0 && self.check_loop1(i, d, d)? {
                return Ok(Some((d, d)));
            }
            j = self.prev[j as usize];
        }
        Ok(None)
    }

    #[allow(dead_code)]
    fn find_loop1(&self, i: u64, mut d: u64, p: u64, mut d2: u64, mut n: u64) -> R<Option<(u64, u64)>> {
        loop {
            if ilts(isub(i, imul(d, 4)), p) {
                return Ok(None);
            }
            if n == 0 {
                return Ok(None);
            }
            if self.check_loop1(i, d, d2)? {
                return Ok(Some((d, d2)));
            }
            d = iadd(d, 1);
            d2 += 1;
            n -= 1;
        }
    }
}

/// find_all_loop1 st min_b: result in Coq list order (the LAST found loop1 first)
pub fn find_all_loop1(x: &[Option<Xy>], min_b: (u64, u64)) -> R<Vec<L1>> {
    let b = B::new(x);
    let len = x.len() as u64;
    let (mut i, mut p, mut n) = (1u64, 0u64, MAXT);
    let mut chrono: Vec<L1> = Vec::new();
    loop {
        if iles(len, i) || n == 0 {
            break;
        }
        let n0 = n;
        n -= 1;
        let r = b.find_loop1_1(i, p, n0)?;
        debug_assert_eq!(r, b.find_loop1(i, 1, p, 1, n0)?);
        match r {
            Some((d, d2)) => {
                let i0 = isub(i, imul(d, 4));
                let i1 = b.expand_loop1(i, d, d2, n0)?;
                let bb = idiv(isub(i1, i0), d);
                if ilts(bb, min_b.0) && ilts(d, min_b.1) {
                    i = iadd(d, i1);
                } else {
                    chrono.push([p, isub(i0, p), d, bb]);
                    i = iadd(i1, 1);
                    p = i1;
                }
            }
            None => i = iadd(i, 1),
        }
    }
    chrono.reverse();
    Ok(chrono)
}

// ---------------------------------------------------------------------------------------------
// Phase C
// ---------------------------------------------------------------------------------------------

fn check_loop1_in_loop2(x0: &L1, x1: &L1, x2: &L1) -> bool {
    let (a0, d0, b0) = (x0[1], x0[2], x0[3]);
    let (a1, d1, b1) = (x1[1], x1[2], x1[3]);
    let (a2, d2, b2) = (x2[1], x2[2], x2[3]);
    a0 == a1 && a1 == a2 && d0 == d1 && d1 == d2 && isub(b0, b1) == isub(b1, b2) && iles(b1, b0)
}

fn check_loop2(ls0: &[L1], ls1: &[L1], ls2: &[L1], d: usize) -> bool {
    for j in 0..d {
        if j >= ls0.len() || j >= ls1.len() || j >= ls2.len() {
            return false;
        }
        if !check_loop1_in_loop2(&ls0[j], &ls1[j], &ls2[j]) {
            return false;
        }
    }
    true
}

fn skipn(n: usize, l: &[L1]) -> &[L1] {
    &l[n.min(l.len())..]
}

/// expand_loop2; `res` is a Coq list (head = index 0)
fn expand_loop2<'a>(
    mut ls0: &'a [L1],
    mut ls1: &'a [L1],
    mut ls2: &'a [L1],
    mut res: Vec<&'a [L1]>,
    d: usize,
    mut t: usize,
) -> Vec<&'a [L1]> {
    loop {
        if !check_loop2(ls0, ls1, ls2, d) {
            return res;
        }
        if t == 0 {
            return Vec::new();
        }
        t -= 1;
        res.insert(0, ls2);
        let n2 = skipn(d, ls2);
        ls0 = ls1;
        ls1 = ls2;
        ls2 = n2;
    }
}

/// find_loop2_0 ls 0
fn find_loop2_0(ls: &[L1]) -> Option<Vec<Vec<L1>>> {
    let mut ls0 = ls;
    let mut d = 0usize;
    loop {
        if ls0.is_empty() {
            return None;
        }
        let t0 = &ls0[1..];
        let d0 = d + 1;
        let t1 = skipn(d0, t0);
        let t2 = skipn(d0, t1);
        let res = expand_loop2(t0, t1, t2, vec![t1, t0], d0, t0.len());
        if res.len() >= 3 {
            return Some(
                res.iter()
                    .map(|g| {
                        let mut v: Vec<L1> = g[..d0.min(g.len())].to_vec();
                        v.reverse();
                        v
                    })
                    .collect(),
            );
        }
        ls0 = t0;
        d = d0;
    }
}

fn find_loop1_as_loop2(ls: &[L1]) -> R<Vec<Vec<L1>>> {
    let [p, a, d, b] = *some(ls.first())?;
    let b0 = to_nat(b)?;
    let mut res = Vec::with_capacity(b0);
    let mut y = iadd(p, a);
    for _ in 0..b0 {
        res.push(vec![[y, d, 0, 0]]);
        y = iadd(y, d);
    }
    Ok(res)
}

fn preprocess_loop2(ls: Vec<Vec<L1>>) -> R<Vec<Vec<L1>>> {
    let n = ls.len();
    if n < 2 {
        return Err(Stop::Fail);
    }
    let (g0, g1) = (&ls[n - 1], &ls[n - 2]);
    if g0.len() != g1.len() {
        return Err(Stop::Fail);
    }
    let dd: Vec<L1> = g0
        .iter()
        .zip(g1.iter())
        .map(|(x, y)| [isub(x[0], y[0]), isub(x[1], y[1]), isub(x[2], y[2]), isub(x[3], y[3])])
        .collect();
    Ok(ls
        .iter()
        .map(|g| {
            g.iter()
                .zip(dd.iter())
                .map(|(&[p, a, d, b], dv)| {
                    let db = dv[3];
                    if db == 1 {
                        [p, a, d, b]
                    } else if db == 0 {
                        [p, iadd(a, imul(d, b)), 0, 0]
                    } else if ilts(1, db) {
                        [p, iadd(a, imul(d, imod(b, db))), imul(d, db), idiv(b, db)]
                    } else {
                        [p, a, d, b]
                    }
                })
                .collect()
        })
        .collect())
}

/// preprocess'' x y
fn preprocess2(x: &[L1], mut y: u64) -> (Vec<L1>, u64) {
    let mut out = Vec::with_capacity(x.len());
    for &[p, a, d, b] in x {
        let p2 = isub(p, y);
        let a0 = iadd(a, y);
        if b == 0 {
            out.push([p2, a0, d, 0]);
            y = 0;
        } else {
            out.push([p2, a0, d, isub(b, 1)]);
            y = d;
        }
    }
    (out, y)
}

fn preprocess(x: Vec<Vec<L1>>) -> Vec<Vec<L1>> {
    if x.is_empty() {
        return Vec::new();
    }
    let (_, mut y) = preprocess2(&x[0], 0);
    let mut z = Vec::with_capacity(x.len());
    for g in &x[1..] {
        let (o, y2) = preprocess2(g, y);
        y = y2;
        z.push(o);
    }
    // preprocess_v2: drop the head, then (p,a,d,b) -> (p,a+d,d,b-1) when b != 0
    z.into_iter()
        .skip(1)
        .map(|g| g.into_iter().map(|[p, a, d, b]| if b == 0 { [p, a, d, b] } else { [p, iadd(a, d), d, isub(b, 1)] }).collect())
        .collect()
}

/// find_loop2 n_merge=1 n_skip loop1_as_loop2 ls
pub fn find_loop2(n_skip: usize, loop1_as_loop2: bool, ls: &[L1]) -> R<Vec<Vec<L1>>> {
    let v1 = if loop1_as_loop2 { find_loop1_as_loop2(ls)? } else { some(find_loop2_0(ls))? };
    // preprocess_merge with n_merge = 1 is the identity
    let mut v = preprocess_loop2(v1)?;
    for _ in 0..n_skip {
        v = preprocess(v);
    }
    Ok(v)
}
