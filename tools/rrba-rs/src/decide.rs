//! `decide_loop2` (RRBA.v 4913) with optional oracle-compatible tracing.

use crate::check::Ctx;
use crate::common::*;
use crate::loops::*;
use crate::rule0::Cfg;
use crate::run0_fast::{FStore, LazyStore as Store};
use crate::rule2::Rule4;
use crate::tm::Tm;
use std::fmt::Write;

#[derive(Clone, Debug)]
pub struct Params {
    pub name: String,
    pub b0: u64,
    pub b1: u64,
    pub n_skip: usize,
    pub loop1: bool,
    pub k: u64,
    pub max_t: u64,
    pub lim: f64,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum TraceMode {
    Plain,
    Trace,
    Dump,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Run0Impl {
    Literal,
    Fast,
}

/// Outcome of one attempt: Ok(true/false) or the unknown cases
pub struct Outcome {
    pub res: R<bool>,
    /// the phase that returned None (oracle naming) or "ok"
    pub stage: &'static str,
    pub times: Vec<f64>,
}

fn sg(l: &[u8]) -> String {
    l.iter().map(|&s| if s == 0 { '0' } else { '1' }).collect()
}
fn cf(c: &Cfg) -> String {
    format!("{}|{}|{}{}", sg(&c.l), sg(&c.r), (b'A' + c.s) as char, if c.d == 0 { 'L' } else { 'R' })
}
fn pl(x: &L1) -> String {
    format!("({},{},{},{})", x[0], x[1], x[2], x[3])
}

/// phase A (the literal implementation's store is converted to the arena form)
pub fn run0(tm: &Tm, max_t: u64, imp: Run0Impl) -> R<Option<FStore>> {
    Ok(match imp {
        Run0Impl::Literal => crate::run0_lit::run0(tm, max_t)?.map(FStore::from_lit),
        Run0Impl::Fast => crate::run0_fast::run0(tm, max_t)?,
    })
}

pub fn decide(tm: &Tm, p: &Params, imp: Run0Impl, mode: TraceMode, out: &mut String) -> Outcome {
    let mut times = Vec::new();
    let mut t = cpu();
    let mut lap = |times: &mut Vec<f64>| {
        let n = cpu();
        times.push(n - t);
        t = n;
    };
    let fin = |res: R<bool>, stage: &'static str, times: Vec<f64>| Outcome { res, stage, times };

    // phase A
    let mut pa = match run0(tm, p.max_t, imp) {
        Ok(Some(st)) => Some(st),
        Ok(None) if fuel_out() => {
            // Coq: run0 = Some (None, empty state); find_all_loop1 gives [] and find_loop2 fails
            lap(&mut times);
            lap(&mut times);
            if mode != TraceMode::Plain {
                let _ = writeln!(out, "#info\tentries=0 avg_rule_len=0.0 max_rule_len=0\n#rules\t0\n#loop1\t");
            }
            lap(&mut times);
            return fin(Ok(false), "find_loop2", times);
        }
        Ok(None) => {
            lap(&mut times);
            return fin(Ok(false), "run0", times);
        }
        Err(e) => return fin(Err(e), "run0", times),
    };
    lap(&mut times);
    // phase B
    let xy = pa.as_ref().unwrap().xyx_table();
    let ls = match find_all_loop1(&xy, (p.b0, p.b1)) {
        Ok(v) => v,
        Err(e) => return fin(Err(e), "find_all_loop1", times),
    };
    lap(&mut times);
    let mut stv: Option<Store> = None;
    if mode != TraceMode::Plain {
        stv = Some(Store::new(pa.take().unwrap()));
        let st = stv.as_ref().unwrap();
        let n = st.info_len();
        let (mut tot, mut mx, mut cnt) = (0usize, 0usize, 0usize);
        for j in 0..n {
            if let Some(e) = st.info_get(j as u64) {
                let r = st.key(j as u64);
                let len = r.a.l.len() + r.a.r.len() + r.b.l.len() + r.b.r.len();
                cnt += 1;
                tot += len;
                mx = mx.max(len);
                if mode == TraceMode::Dump {
                    let _ = writeln!(
                        out,
                        "#I\t{}\t{}\t{}\t{}\t{}\t{},{},{},{}",
                        j,
                        e.z.0,
                        e.z.1,
                        cf(&r.a),
                        cf(&r.b),
                        sg(&e.w[0]),
                        sg(&e.w[1]),
                        sg(&e.w[2]),
                        sg(&e.w[3])
                    );
                }
            }
        }
        let _ = writeln!(
            out,
            "#info\tentries={} avg_rule_len={:.1} max_rule_len={}",
            cnt,
            tot as f64 / (cnt.max(1)) as f64,
            mx
        );
        let mut chrono = ls.clone();
        chrono.reverse();
        let _ = writeln!(out, "#rules\t{}\n#loop1\t{}", st.p(), chrono.iter().map(pl).collect::<Vec<_>>().join(" "));
    }
    // phase C
    let ctx = match find_loop2(p.n_skip, p.loop1, &ls) {
        Ok(c) => c,
        Err(Stop::Fail) => {
            lap(&mut times);
            return fin(Ok(false), "find_loop2", times);
        }
        Err(e) => return fin(Err(e), "find_loop2", times),
    };
    lap(&mut times);
    if mode != TraceMode::Plain {
        for g in &ctx {
            let _ = writeln!(out, "#ctx\t{}", g.iter().map(pl).collect::<Vec<_>>().join(" "));
        }
    }
    // phase D
    if stv.is_none() {
        stv = Some(Store::new(pa.take().unwrap()));
    }
    let st = stv.as_ref().unwrap();
    let c = Ctx::new(st, &ctx, p.k);
    let lsv = match c.check_loop2() {
        Ok(v) => v,
        Err(Stop::Fail) => {
            lap(&mut times);
            return fin(Ok(false), "check_loop2", times);
        }
        Err(e) => return fin(Err(e), "check_loop2", times),
    };
    lap(&mut times);
    let (loop2, loop2r): (Rule4, Vec<_>) = lsv.into_iter().unzip();
    // phase E
    let s = c.solve_rule4(&loop2, &loop2r);
    lap(&mut times);
    match s {
        Ok(()) => {}
        Err(Stop::Fail) => return fin(Ok(false), "solve_rule4", times),
        Err(e) => return fin(Err(e), "solve_rule4", times),
    }
    // phase F
    match crate::rule2::rule4_check_sigma_score(&loop2) {
        Ok(true) => fin(Ok(true), "ok", times),
        Ok(false) => fin(Ok(false), "sigma", times),
        Err(e) => fin(Err(e), "sigma", times),
    }
}
