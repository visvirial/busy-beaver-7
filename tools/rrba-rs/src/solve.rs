//! Phase E: `solve_rule4` (RRBA.v 3294-3650).

use crate::check::*;
use crate::common::*;
use crate::rule2::*;
use crate::run0_lit::MAXT;

fn int_nth<T>(n: u64, ls: &[T]) -> Option<&T> {
    if n < ls.len() as u64 {
        Some(&ls[n as usize])
    } else {
        None
    }
}

#[derive(Clone, Copy)]
enum Ix {
    /// inl (a, b): b-th rule of fst of the a-th pair
    Fst(u64, u64),
    /// inr (a, b): b-th rule of snd
    Snd(u64, u64),
}

fn get_rule2_from(x: &Rule4, i: Ix) -> R<Rule2> {
    match i {
        Ix::Fst(a, b) => Ok(some(int_nth(b, &some(int_nth(a, x))?.0))?.clone()),
        Ix::Snd(a, b) => Ok(some(int_nth(b, &some(int_nth(a, x))?.1))?.clone()),
    }
}

impl<'a> Ctx<'a> {
    fn get_loop_cnt(&self, a: u64, b: u64) -> R<u64> {
        let g = some(int_nth(a, self.ctx))?;
        Ok(some(int_nth(b, g))?[3])
    }

    fn get_rule2_from_rule0(&self, p: u64) -> R<Rule2> {
        let w0 = some(self.st.get_key(p))?;
        let w = rule0to2(w0);
        if solve_rule2_o(self.st, &w)? {
            Ok(w)
        } else {
            Err(Stop::Fail)
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn get_rule2(&self, h: &Rule4, h2: &Rule4, hind: &Rule4, pp: &RelId, z: &RelId, dz: &RelId) -> R<Rule2> {
        // RelId_ab p'
        let (pa, pb, pcd) = match *pp {
            RelId::Pre1(a, b, _) => (a, b, None),
            RelId::In1(a, b, c, d) => (a, b, Some((c, d))),
            RelId::Pre2(_) => return Err(Stop::Fail),
        };
        let _ = pcd;
        let k = self.k;
        match (*z, *dz) {
            (RelId::Pre1(a, b, c), RelId::Pre1(da, _, _)) => {
                if a == pa {
                    let w = get_rule2_from(h2, Ix::Fst(b, c))?;
                    if da == 1 {
                        Ok(w)
                    } else {
                        Err(Stop::Fail)
                    }
                } else if ilts(a, pa) {
                    let w = get_rule2_from(h, Ix::Fst(b, c))?;
                    if da == 1 {
                        rule2_lt_to_eq(&w, isub(isub(pa, a), 1))
                    } else {
                        Err(Stop::Fail)
                    }
                } else {
                    Err(Stop::Fail)
                }
            }
            (RelId::In1(a, b, c, d), RelId::In1(da, _, dc, _)) => {
                if a == pa {
                    if b == pb {
                        match pcd {
                            Some((pc, _pd)) => {
                                if let Some(r) = alt(get_rule2_from(hind, Ix::Fst(isub(pc, c), d)))? {
                                    return Ok(r);
                                }
                                let w = get_rule2_from(h2, Ix::Snd(b, d))?;
                                if (da, dc) == (1, 0) {
                                    rule2_subst([1, 0, 0], [0, 0, c], &w)
                                } else if (da, dc) == (1, 1) {
                                    let bp = iadd(k, 1);
                                    let y = isub(isub(bp, c), 1);
                                    rule2_subst([0, 0, y], [1, 0, 0], &w)
                                } else {
                                    Err(Stop::Fail)
                                }
                            }
                            None => Err(Stop::Fail),
                        }
                    } else {
                        let w = get_rule2_from(h2, Ix::Snd(b, d))?;
                        if (da, dc) == (1, 0) {
                            rule2_subst([1, 0, 0], [0, 0, c], &w)
                        } else if (da, dc) == (1, 1) {
                            let bp = self.get_loop_cnt(a, b)?;
                            let y = isub(isub(bp, c), 1);
                            rule2_subst([0, 0, y], [1, 0, 0], &w)
                        } else {
                            Err(Stop::Fail)
                        }
                    }
                } else if ilts(a, pa) {
                    let w = get_rule2_from(h, Ix::Snd(b, d))?;
                    if (da, dc) == (1, 0) {
                        let x = isub(isub(pa, a), 1);
                        let w = rule2_lt_to_eq(&w, x)?;
                        rule2_subst([1, 0, 0], [0, 0, c], &w)
                    } else if (da, dc) == (1, 1) {
                        let bp = self.get_loop_cnt(a, b)?;
                        let x = isub(isub(pa, a), 1);
                        let y = isub(isub(bp, c), 1);
                        let w = rule2_lt_to_eq(&w, x)?;
                        rule2_subst([0, 0, y], [1, 0, 0], &w)
                    } else {
                        Err(Stop::Fail)
                    }
                } else {
                    Err(Stop::Fail)
                }
            }
            (RelId::Pre2(p), _) => self.get_rule2_from_rule0(p),
            _ => Err(Stop::Fail),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn get_rule2p(&self, h: &Rule4, h2: &Rule4, hind: &Rule4, pp: &RelId, z: &RelId, z0: &RelId, z1: &RelId) -> R<Rule2> {
        let RelId::In1(pa, pb, pc, _pd) = *pp else { return Err(Stop::Fail) };
        match (*z, *z0, *z1) {
            (RelId::Pre1(a, b, c), RelId::Pre1(a0, _, _), RelId::Pre1(a1, _, _)) => {
                let w = get_rule2_from(h, Ix::Fst(b, c))?;
                if (a0, a1) == (0, 1) {
                    let w = rule2_lt_to_eq2(&w)?;
                    rule2_subst([0, 1, a], [1, 0, isub(isub(pa, a), 1)], &w)
                } else if (a0, a1) == (1, NEG1) {
                    let w = rule2_lt_to_eq2(&w)?;
                    rule2_subst([1, 0, a], [0, 1, isub(isub(pa, a), 1)], &w)
                } else {
                    Err(Stop::Fail)
                }
            }
            (RelId::In1(a, b, c, d), RelId::In1(a0, _, c0, _), RelId::In1(a1, _, c1, _)) => {
                let pq = ((a0, c0), (a1, c1));
                if a == pa {
                    if b == pb {
                        if pq == ((1, 0), (0, 1)) {
                            get_rule2_from(hind, Ix::Fst(isub(pc, c), d))
                        } else {
                            Err(Stop::Fail)
                        }
                    } else if ilts(b, pb) {
                        let w = get_rule2_from(h2, Ix::Snd(b, d))?;
                        if pq == ((1, 0), (0, 1)) {
                            let bp = self.get_loop_cnt(a, b)?;
                            rule2_subst([1, 0, isub(isub(bp, c), 1)], [0, 1, c], &w)
                        } else if pq == ((1, 1), (0, NEG1)) {
                            let bp = self.get_loop_cnt(a, b)?;
                            rule2_subst([0, 1, isub(isub(bp, c), 1)], [1, 0, c], &w)
                        } else {
                            Err(Stop::Fail)
                        }
                    } else {
                        Err(Stop::Fail)
                    }
                } else if ilts(a, pa) {
                    let w = get_rule2_from(h, Ix::Snd(b, d))?;
                    if pq == ((1, 0), (0, 1)) {
                        let bp = self.get_loop_cnt(a, b)?;
                        let x = isub(isub(pa, a), 1);
                        let w = rule2_lt_to_eq(&w, x)?;
                        rule2_subst([1, 0, isub(isub(bp, c), 1)], [0, 1, c], &w)
                    } else if pq == ((1, 1), (0, NEG1)) {
                        let bp = self.get_loop_cnt(a, b)?;
                        let x = isub(isub(pa, a), 1);
                        let w = rule2_lt_to_eq(&w, x)?;
                        rule2_subst([0, 1, isub(isub(bp, c), 1)], [1, 0, c], &w)
                    } else {
                        Err(Stop::Fail)
                    }
                } else {
                    Err(Stop::Fail)
                }
            }
            (RelId::Pre2(p), _, _) => self.get_rule2_from_rule0(p),
            _ => Err(Stop::Fail),
        }
    }

    fn solve_pre_loop1_at(&self, h: &Rule4, h2: &Rule4, hind: &Rule4, hint: &PreHint, g: &Rule2) -> R<()> {
        tick(1)?;
        let [l1, r1, l2, r2] = &hint.y;
        let pp = self.get_relid(hint.p);
        let g12 = self.get_rule2(h, h2, hind, &pp, &hint.z.0, &hint.dz.0)?;
        let g23 = self.get_rule2(h, h2, hind, &pp, &hint.z.1, &hint.dz.1)?;
        verify_rule2(
            &rule2_eq_r_simpl(g)?,
            &rule2_subst2(&rule2_eq_r_simpl(&g12)?, l1, r1),
            &rule2_subst1(&rule2_eq_r_simpl(&g23)?, l2, r2),
        )
    }

    fn solve_in_loop1_at(&self, h: &Rule4, h2: &Rule4, hind: &Rule4, hint: &InHint, g: &Rule2) -> R<()> {
        tick(1)?;
        let [l1, r1, l2, r2] = &hint.y;
        let pp = self.get_relid(hint.p);
        let g12 = self.get_rule2p(h, h2, hind, &pp, &hint.z.0, &hint.dx.0, &hint.dy.0)?;
        let g23 = self.get_rule2p(h, h2, hind, &pp, &hint.z.1, &hint.dx.1, &hint.dy.1)?;
        verify_rule2(g, &rule2_subst2(&g12, l1, r1), &rule2_subst1(&g23, l2, r2))
    }

    /// solve_pre_loop1 H H' G h a -> (H', rest of h)
    fn solve_pre_loop1<'h>(&self, h: &Rule4, mut h2: Rule4, g: &[Rule2], mut hs: &'h [PreHint], a: u64) -> R<(Rule4, &'h [PreHint])> {
        let empty: Rule4 = Vec::new();
        for g0 in g {
            let h0 = some(hs.first())?;
            hs = &hs[1..];
            self.solve_pre_loop1_at(h, &h2, &empty, h0, g0)?;
            rule4_add(&mut h2, a, g0.clone());
        }
        Ok((h2, hs))
    }

    fn solve_in_loop1_pre_0<'h>(
        &self,
        h: &Rule4,
        h2: &Rule4,
        mut hind: Rule4,
        g: &[Rule2],
        mut hs: &'h [PreHint],
    ) -> R<(Rule4, &'h [PreHint])> {
        for g0 in g {
            let h0 = some(hs.first())?;
            hs = &hs[1..];
            self.solve_pre_loop1_at(h, h2, &hind, h0, g0)?;
            rule4_add(&mut hind, 0, g0.clone());
        }
        Ok((hind, hs))
    }

    fn solve_in_loop1_pre(&self, h: &Rule4, h2: &Rule4, mut hind: Rule4, g: &Rule4, mut hs: &[PreHint]) -> R<()> {
        for (g0, g1) in g {
            if !g1.is_empty() {
                return Err(Stop::Fail);
            }
            hind.insert(0, (Vec::new(), Vec::new()));
            let (hi, rest) = self.solve_in_loop1_pre_0(h, h2, hind, g0, hs)?;
            hind = hi;
            hs = rest;
        }
        Ok(())
    }

    fn solve_in_loop1(&self, h: &Rule4, h2: &Rule4, mut hind: Rule4, g: &[Rule2], mut hs: &[InHint]) -> R<()> {
        for g0 in g {
            let h0 = some(hs.first())?;
            hs = &hs[1..];
            self.solve_in_loop1_at(h, h2, &hind, h0, g0)?;
            rule4_add(&mut hind, 0, g0.clone());
        }
        Ok(())
    }

    fn solve_rule4_0(&self, h: &Rule4, mut h2: Rule4, g: &Rule4, hs: &[HintT]) -> R<()> {
        let mut a: u64 = 0;
        for (j, (g0, g1)) in g.iter().enumerate() {
            let ht = some(hs.get(j))?;
            let (h2n, h1rest) = self.solve_pre_loop1(h, h2, g0, &ht.h1, a)?;
            h2 = h2n;
            if g1.is_empty() {
                a = iadd(a, 1);
                continue;
            }
            let k0 = nsub(ht.k0, 1);
            let (ig0, (ih, ig), ig1, ix1) = list_rule2_ind(g1, k0, ht.k1)?;
            self.solve_in_loop1_pre(h, &h2, Vec::new(), &ig0, h1rest)?;
            let mut h2u = h2.clone();
            rule4_upd(&mut h2u, a, ix1);
            let mut ig1r = ig1;
            ig1r.reverse();
            self.solve_in_loop1_pre(h, &h2u, Vec::new(), &ig1r, &ht.h2)?;
            let mut ihr: Rule4 = ih.iter().rev().map(|r| (rule3_to_list_rule2(r), Vec::new())).collect();
            ihr.insert(0, (Vec::new(), Vec::new()));
            let igl = rule3_to_list_rule2(&ig);
            self.solve_in_loop1(h, &h2, ihr, &igl, &ht.h3)?;
            rule4_upd(&mut h2, a, g1.clone());
            a = iadd(a, 1);
        }
        Ok(())
    }

    /// solve_rule4 st ctx k G0 h
    pub fn solve_rule4(&self, g0: &Rule4, hs: &[HintT]) -> R<()> {
        // solve_rule4_O
        // (early exit at the first unallocated rule0: the result is false either way)
        let mut buf = Vec::new();
        for (a, b) in g0 {
            for r in a.iter().chain(b.iter()) {
                rule2_list_rule0_allocated(self.st, MAXT, r, &mut buf)?;
            }
        }
        // G' = rule4_lt_r_S G0 (subst_rule4_Sc G0)
        let mut gp: Rule4 = Vec::with_capacity(g0.len());
        for (a, b) in g0 {
            let f = |hl: &Rule2ls| -> R<Rule2ls> {
                let mut out = Vec::with_capacity(hl.len());
                for h0 in hl {
                    let gs = rule2_subst_sc(h0)?;
                    let (g_eq, g_lt) = rule2_lt_r_s(&gs)?;
                    if g_lt != *h0 {
                        return Err(Stop::Fail);
                    }
                    out.push(g_eq);
                }
                Ok(out)
            };
            gp.push((f(a)?, f(b)?));
        }
        let h2: Rule4 = vec![(Vec::new(), Vec::new()); gp.len()];
        self.solve_rule4_0(g0, h2, &gp, hs)
    }
}

fn verify_imp(h: (N3, C4), g: (N3, C4)) -> bool {
    h == g || g == (N3_0, C4::Inl(0, 1))
}

fn verify_rule2(g13: &Rule2, g12: &Rule2, g23: &Rule2) -> R<()> {
    if verify_imp((g13.c3, g13.c4), (g12.c3, g12.c4))
        && verify_imp((g13.c3, g13.c4), (g23.c3, g23.c4))
        && solve_config2_eq(&g13.c1, &g12.c1)?
        && solve_config2_eq(&g12.c2, &g23.c1)?
        && solve_config2_eq(&g23.c2, &g13.c2)?
    {
        Ok(())
    } else {
        Err(Stop::Fail)
    }
}

/// list_rule2_i0_O_S_n x n -> (x after n steps, groups)
fn list_rule2_i0_o_s_n(x: &[Rule2], n: usize) -> R<(Rule2ls, Rule4)> {
    let mut cur: Rule2ls = x.to_vec();
    let mut groups: Rule4 = Vec::with_capacity(n);
    for _ in 0..n {
        tick(cur.len() as u64)?;
        let mut xo = Vec::with_capacity(cur.len());
        let mut xs = Vec::with_capacity(cur.len());
        for r in &cur {
            // rule2_i0_O_S'
            let (x0, x1) = rule2_i0_o_s(r)?;
            xo.push(rule2_subst([0, 1, 0], [1, 0, 0], &x0)?);
            xs.push(x1);
        }
        groups.push((xo, Vec::new()));
        cur = xs;
    }
    Ok((cur, groups))
}

fn rule3_subst_batch(x: &Rule3, f0: impl Fn(u64, u64) -> R<N3>, f1: impl Fn(u64, u64) -> R<N3>, v2: u64) -> R<Vec<Rule3>> {
    let t = to_nat(v2)?;
    let mut out = Vec::with_capacity(t + 1);
    let (mut j0, mut j1) = (v2, 0u64);
    for _ in 0..=t {
        tick(1)?;
        out.push(rule3_subst(f0(j0, j1)?, f1(j0, j1)?, x)?);
        j0 = j0.saturating_sub(1);
        j1 = nadd(j1, 1)?;
    }
    Ok(out)
}

#[allow(clippy::type_complexity)]
fn rule3_ind(x: &Rule3, v2: u64) -> R<(Vec<Rule3>, Vec<Rule3>, Rule3)> {
    if x.c4 <= v2 {
        return Err(Stop::Fail);
    }
    if x.c3 != [1, 1, 0] {
        return Err(Stop::Fail);
    }
    let g0 = rule3_subst_batch(x, |_, _| Ok([1, 0, 0]), |_, j1| Ok([0, 0, j1]), v2)?;
    let h = rule3_subst_batch(x, |j0, _| Ok([1, 0, nadd(j0, 1)?]), |_, j1| Ok([0, 1, j1]), v2)?;
    let g = rule3_subst([1, 0, 0], [0, 1, nadd(v2, 1)?], x)?;
    Ok((g0, h, g))
}

#[allow(clippy::type_complexity)]
fn list_rule2_ind(x: &[Rule2], k0: u64, k1: u64) -> R<(Rule4, (Vec<Rule3>, Rule3), Rule4, Rule2ls)> {
    let (x1, g1) = list_rule2_i0_o_s_n(x, to_nat(k1)?)?;
    let x1p = rule3_from_list_rule2(&x1)?;
    let (g0, h, g) = rule3_ind(&x1p, k0)?;
    let g0: Rule4 = g0.iter().map(|r| (rule3_to_list_rule2(r), Vec::new())).collect();
    Ok((g0, (h, g), g1, x1))
}
