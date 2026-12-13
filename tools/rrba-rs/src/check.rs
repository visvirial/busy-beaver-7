//! Phase D: RelIds and `check_loop2'` (RRBA.v 3041-3273).

use crate::common::*;
use crate::interp::*;
use crate::loops::L1;
use crate::rule0::Rule;
use crate::run0_fast::LazyStore as Store;
use crate::rule2::*;

/// RelId: pre_loop1(bid, Box id1, Box off) | in_loop1(bid, Box id1, it, Box off) | pre_loop2(Box x)
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum RelId {
    Pre1(u64, u64, u64),
    In1(u64, u64, u64, u64),
    Pre2(u64),
}
pub type RelId2 = (RelId, RelId);

/// Sub instance of RelId
pub fn rsub(a: &RelId, b: &RelId) -> Option<RelId> {
    match (a, b) {
        (RelId::Pre1(b1, i1, o1), RelId::Pre1(b2, i2, o2)) => {
            if i1 == i2 && o1 == o2 {
                Some(RelId::Pre1(isub(*b1, *b2), *i1, *o1))
            } else {
                None
            }
        }
        (RelId::In1(b1, i1, t1, o1), RelId::In1(b2, i2, t2, o2)) => {
            if i1 == i2 && o1 == o2 {
                Some(RelId::In1(isub(*b1, *b2), *i1, isub(*t1, *t2), *o1))
            } else {
                None
            }
        }
        (RelId::Pre2(x), RelId::Pre2(y)) => {
            if x == y {
                Some(RelId::Pre2(*x))
            } else {
                None
            }
        }
        _ => None,
    }
}

/// mul instance of RelId; `z` is already `of_Z z`
pub fn rmul(a: &RelId, z: u64) -> RelId {
    match *a {
        RelId::Pre1(b, i, o) => RelId::Pre1(imul(b, z), i, o),
        RelId::In1(b, i, t, o) => RelId::In1(imul(b, z), i, imul(t, z), o),
        RelId::Pre2(x) => RelId::Pre2(x),
    }
}

pub fn rsub2(a: &RelId2, b: &RelId2) -> Option<RelId2> {
    Some((rsub(&a.0, &b.0)?, rsub(&a.1, &b.1)?))
}

#[derive(Clone, Debug)]
pub struct PreHint {
    pub p: u64,
    pub y: Seg2x4,
    pub z: RelId2,
    pub dz: RelId2,
}

#[derive(Clone, Debug)]
pub struct InHint {
    pub p: u64,
    pub y: Seg2x4,
    pub z: RelId2,
    pub dx: RelId2,
    pub dy: RelId2,
}

/// (h1, h2, h3, k0, k1) of loop2r
#[derive(Clone, Debug)]
pub struct HintT {
    pub h1: Vec<PreHint>,
    pub h2: Vec<PreHint>,
    pub h3: Vec<InHint>,
    pub k0: u64,
    pub k1: u64,
}

pub struct Ctx<'a> {
    pub st: &'a Store,
    pub ctx: &'a [Vec<L1>],
    pub k: u64,
    /// len = Z.of_nat (length ctx - 1)
    len: i64,
    /// len' = N.of_nat (length ctx - 3)
    lenp: u64,
}

impl<'a> Ctx<'a> {
    pub fn new(st: &'a Store, ctx: &'a [Vec<L1>], k: u64) -> Ctx<'a> {
        Ctx { st, ctx, k, len: ctx.len().saturating_sub(1) as i64, lenp: ctx.len().saturating_sub(3) as u64 }
    }

    pub fn get_relid(&self, x: u64) -> RelId {
        for (bid, g) in self.ctx.iter().enumerate() {
            let bid = bid as u64;
            for (id1, &[p, a, d, b]) in g.iter().enumerate() {
                let id1 = id1 as u64;
                let p = iadd(p, 1);
                if ilts(x, p) {
                    return RelId::Pre2(x);
                }
                if ilts(x, iadd(p, a)) {
                    return RelId::Pre1(bid, id1, isub(x, p));
                }
                if ilts(x, iadd(iadd(p, a), imul(d, b))) {
                    let o = isub(x, iadd(p, a));
                    return RelId::In1(bid, id1, idiv(o, d), imod(o, d));
                }
            }
        }
        RelId::Pre2(x)
    }

    /// get_RelId' p: (rule, the 4 remainders, child RelIds)
    fn get_relid2(&self, p: u64) -> R<(&'a Rule, &'a [Vec<u8>; 4], RelId2)> {
        let e = some(self.st.info_get(p))?;
        let r = self.st.key(p);
        Ok((r, &e.w, (self.get_relid(e.z.0), self.get_relid(e.z.1))))
    }

    fn chk_fixed(&self, p: u64, v: RelId2, dx: RelId2, dy: RelId2) -> R<(RelId2, RelId2, RelId2)> {
        let e = some(self.st.info_get(p))?;
        let f = |q: u64, a: RelId, b: RelId, c: RelId| -> (RelId, RelId, RelId) {
            if b == rmul(&b, 0) && b == c {
                let w = RelId::Pre2(q);
                (w, w, w)
            } else {
                (a, b, c)
            }
        };
        let (v1, x1, y1) = f(e.z.0, v.0, dx.0, dy.0);
        let (v2, x2, y2) = f(e.z.1, v.1, dx.1, dy.1);
        Ok(((v1, v2), (x1, x2), (y1, y2)))
    }

    fn check_pre_loop1_at(&self, p0: u64, p1: u64, p2: u64) -> R<PreHint> {
        tick(1)?;
        let (_, y0, z0) = self.get_relid2(p0)?;
        let (_, y1, z1) = self.get_relid2(p1)?;
        let (_, y2, z2) = self.get_relid2(p2)?;
        let dz = some(rsub2(&z0, &z1))?;
        if Some(z2) != rsub2(&z1, &dz) {
            return Err(Stop::Fail);
        }
        let (z2, dz, _) = self.chk_fixed(p2, z2, dz, dz)?;
        let y = to_4seg2_3(0, 0, y2, y1, y0)?;
        Ok(PreHint { p: p2, y, z: z2, dz })
    }

    fn check_in_loop1_at(&self, p00: u64, p01: u64, p02: u64, p10: u64, p11: u64, p20: u64) -> R<InHint> {
        tick(1)?;
        let (_, y00, z00) = self.get_relid2(p00)?;
        let (_, y01, z01) = self.get_relid2(p01)?;
        let (_, y02, z02) = self.get_relid2(p02)?;
        let (_, y10, z10) = self.get_relid2(p10)?;
        let (_, y11, z11) = self.get_relid2(p11)?;
        let (_, y20, z20) = self.get_relid2(p20)?;
        let dy = some(rsub2(&z00, &z01))?;
        let dx = some(rsub2(&z00, &z10))?;
        let a = Some(z02) == rsub2(&z01, &dy);
        let b = Some(z11) == rsub2(&z01, &dx) && rsub2(&z01, &dx) == rsub2(&z10, &dy);
        let c = Some(z20) == rsub2(&z10, &dx);
        if !(a && b && c) {
            return Err(Stop::Fail);
        }
        let dy = (rmul(&dy.0, NEG1), rmul(&dy.1, NEG1));
        let (z20, dx, dy) = self.chk_fixed(p20, z20, dx, dy)?;
        let y = to_4seg2_6(0, 0, [y20, y11, y02, y10, y01, y00])?;
        Ok(InHint { p: p20, y, z: z20, dx, dy })
    }

    fn check_pre_loop1_at2(&self, p0: u64, p1: u64, p2: u64) -> R<Rule2> {
        tick(1)?;
        let v0 = some(self.st.infox(p0))?;
        let v1 = some(self.st.infox(p1))?;
        let v2 = some(self.st.infox(p2))?;
        to_rule2_3(self.lenp, 0, v2, v1, v0, [1, 0, 0], C4::Inl(0, self.lenp))
    }

    #[allow(clippy::too_many_arguments)]
    fn check_in_loop1_at2(&self, p00: u64, p01: u64, p02: u64, p10: u64, p11: u64, p20: u64, lc0: u64, k: u64) -> R<Rule2> {
        tick(1)?;
        let v00 = some(self.st.infox(p00))?;
        let v01 = some(self.st.infox(p01))?;
        let v02 = some(self.st.infox(p02))?;
        let v10 = some(self.st.infox(p10))?;
        let v11 = some(self.st.infox(p11))?;
        let v20 = some(self.st.infox(p20))?;
        let l1 = nsub(lc0, 1);
        let l1p = nadd(l1, self.lenp)?;
        to_rule2_6(nsub(l1p, k), k, [v20, v11, v02, v10, v01, v00], [1, 1, 0], C4::Inl(l1, l1p))
    }

    fn check_loop2_1(&self, x0: &L1, x1: &L1, x2: &L1) -> R<((Rule2ls, Rule2ls), HintT)> {
        let [p0, a0, d0, b0] = *x0;
        let p1 = x1[0];
        let [p2, _, _, b2] = *x2;
        let k = self.k;
        let n1 = iadd(a0, imul(d0, k));
        let lc0 = ((b0 as i128) - (self.len as i128)).max(0) as u64;
        if ilts(k, b2) {
            let q = |pp: u64, n: u64| iadd(iadd(pp, n1), n);
            let v3 = omap(
                |n| {
                    self.check_in_loop1_at(
                        q(p0, n),
                        iadd(iadd(iadd(p0, n1), d0), n),
                        iadd(iadd(iadd(iadd(p0, n1), d0), d0), n),
                        q(p1, n),
                        iadd(iadd(iadd(p1, n1), d0), n),
                        q(p2, n),
                    )
                },
                d0,
            )?;
            let v3p = omap(
                |n| {
                    self.check_in_loop1_at2(
                        q(p0, n),
                        iadd(iadd(iadd(p0, n1), d0), n),
                        iadd(iadd(iadd(iadd(p0, n1), d0), d0), n),
                        q(p1, n),
                        iadd(iadd(iadd(p1, n1), d0), n),
                        q(p2, n),
                        lc0,
                        k,
                    )
                },
                d0,
            )?;
            let v1 = omap(|n| self.check_pre_loop1_at(iadd(p0, n), iadd(p1, n), iadd(p2, n)), n1)?;
            let k1 = isub(isub(b2, 1), k);
            let v2 = omap(
                |n| {
                    self.check_pre_loop1_at(
                        iadd(iadd(iadd(p0, n1), imul(d0, 3)), n),
                        iadd(iadd(iadd(p1, n1), imul(d0, 2)), n),
                        iadd(iadd(iadd(p2, n1), imul(d0, 1)), n),
                    )
                },
                imul(d0, k1),
            )?;
            let v1p = omap(|n| self.check_pre_loop1_at2(iadd(p0, n), iadd(p1, n), iadd(p2, n)), a0)?;
            Ok(((v1p, v3p), HintT { h1: v1, h2: v2, h3: v3, k0: k, k1 }))
        } else if b2 == 0 {
            let v1 = omap(|n| self.check_pre_loop1_at(iadd(p0, n), iadd(p1, n), iadd(p2, n)), a0)?;
            let v1p = omap(|n| self.check_pre_loop1_at2(iadd(p0, n), iadd(p1, n), iadd(p2, n)), a0)?;
            Ok(((v1p, Vec::new()), HintT { h1: v1, h2: Vec::new(), h3: Vec::new(), k0: 0, k1: 0 }))
        } else {
            Err(Stop::Fail)
        }
    }

    /// check_loop2' st ctx k
    pub fn check_loop2(&self) -> R<Vec<((Rule2ls, Rule2ls), HintT)>> {
        let n = self.ctx.len();
        if n < 3 {
            return Err(Stop::Fail);
        }
        let (ls0, ls1, ls2) = (&self.ctx[n - 1], &self.ctx[n - 2], &self.ctx[n - 3]);
        let mut out = Vec::new();
        let mut j = 0;
        loop {
            match (ls0.get(j), ls1.get(j), ls2.get(j)) {
                (Some(h0), Some(h1), Some(h2)) => out.push(self.check_loop2_1(h0, h1, h2)?),
                (None, None, None) => return Ok(out),
                _ => return Err(Stop::Fail),
            }
            j += 1;
        }
    }
}

/// int_range_omap f n: evaluates f(n), f(n-1), ..., f(1) (stops at the first failure), returns [f(1)..f(n)]
pub fn omap<T>(mut f: impl FnMut(u64) -> R<T>, n: u64) -> R<Vec<T>> {
    let cnt = to_nat(n)?;
    let mut v = Vec::with_capacity(cnt.min(1 << 16));
    let mut i = n;
    for _ in 0..cnt {
        v.push(f(i)?);
        i = isub(i, 1);
    }
    v.reverse();
    Ok(v)
}
