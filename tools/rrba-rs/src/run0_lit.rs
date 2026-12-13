//! Phase A, literal version: `run0` (RRBA.v 4559-4629) with an explicit frame stack.
//! Every rule and every real config is an owned list-order `Cfg`; `follow_rule` copies like the extraction.
//! Kept as the reference for the fast version (`run0_fast`), selectable with `--slow-run0`.

use crate::common::*;
use crate::rule0::*;
use crate::tm::Tm;

pub const MAXT: u64 = 1_000_000;

/// a rule value with its id if it is known to be allocated
#[derive(Clone)]
struct RV {
    r: Rule,
    id: Option<u64>,
}

enum SP {
    CheckStep1(Rule, RV),
    CheckRec(Rule, RV),
    Ret(Cfg, RV),
    Call(Cfg),
    /// a CheckRec frame waiting for its nested Call
    Wait(Rule, RV),
    Dummy,
}

struct Frame {
    st: SP,
    n: u64,
    top: bool,
}

/// `add_rule x1 x2 st` (allocation order x1, x2, x3)
fn add_rule(store: &mut Store, x1: RV, x2: &RV) -> Option<RV> {
    let (x3, w) = follow_rule(&x1.r, &x2.r)?;
    let id1 = match x1.id {
        Some(i) => i,
        None => store.get_or_alloc(&x1.r),
    };
    let id2 = match x2.id {
        Some(i) => i,
        None => store.get_or_alloc(&x2.r),
    };
    let id3 = store.get_or_alloc(&x3);
    if store.info_wants(id1, id2, id3) {
        store.info[id3 as usize] = Some(Info { w, z: (id1, id2) });
    }
    Some(RV { r: x3, id: Some(id3) })
}

/// Ok(Some(store)): run0 returned Some((Some _, st)); Ok(None): the decision is false (run0 None or fuel out).
pub fn run0(tm: &Tm, max_t: u64) -> R<Option<Store>> {
    set_fuel_out(false);
    let mut store = Store::new(max_t, max_t);
    let mut mem: FxMap<Cfg, RV> = FxMap::default();
    let mut stack = vec![Frame { st: SP::Call(Cfg::empty(0, 1)), n: MAXT, top: true }];
    let mut ret: Option<RV> = None;
    loop {
        tick(1)?;
        if let Some(dw) = ret.take() {
            let f = stack.last_mut().unwrap();
            let SP::Wait(w0, w1) = std::mem::replace(&mut f.st, SP::Dummy) else { unreachable!() };
            let Some((w2, _)) = follow_rule(&w0, &dw.r) else { return Ok(None) };
            let Some(w3) = add_rule(&mut store, w1, &dw) else { return Ok(None) };
            f.st = SP::CheckStep1(w2, w3);
            continue;
        }
        let f = stack.last_mut().unwrap();
        if f.n == 0 {
            set_fuel_out(true);
            return Ok(None); // fuel out -> empty state -> false
        }
        let n1 = f.n - 1;
        let st = std::mem::replace(&mut f.st, SP::Dummy);
        if iles(store.rest_t, store.p()) {
            let v = match st {
                SP::CheckStep1(_, w1) | SP::CheckRec(_, w1) | SP::Ret(_, w1) => w1,
                SP::Call(c) => RV { r: Rule { a: c.clone(), b: c }, id: None },
                _ => unreachable!(),
            };
            stack.pop();
            if stack.is_empty() {
                return Ok(Some(store));
            }
            ret = Some(v);
            continue;
        }
        match st {
            SP::CheckStep1(w0, w1) => {
                if w0.b.r.is_empty() && !f.top {
                    f.st = SP::Ret(w0.a, w1);
                    f.n = n1;
                    continue;
                }
                let m = w0.b.r.first().copied().unwrap_or(0);
                match tm.get(w0.b.s, m) {
                    None => {
                        f.st = SP::Ret(w0.a, w1);
                        f.n = n1;
                    }
                    Some((o, d, s1)) => {
                        let dw = RV {
                            r: Rule {
                                a: Cfg { l: vec![], r: vec![m], s: w0.b.s, d: w0.b.d },
                                b: Cfg { l: vec![o], r: vec![], s: s1, d },
                            },
                            id: None,
                        };
                        let Some((w2, _)) = follow_rule(&w0, &dw.r) else { return Ok(None) };
                        let Some(w3) = add_rule(&mut store, w1, &dw) else { return Ok(None) };
                        f.st = if w2.b.r.is_empty() { SP::CheckStep1(w2, w3) } else { SP::CheckRec(w2, w3) };
                        f.n = n1;
                    }
                }
            }
            SP::CheckRec(w0, w1) => {
                let c = w1.r.b.clone();
                f.st = SP::Wait(w0, w1);
                f.n = n1;
                stack.push(Frame { st: SP::Call(c), n: n1, top: false });
            }
            SP::Ret(c, w1) => {
                mem.insert(c, w1.clone());
                stack.pop();
                if stack.is_empty() {
                    return Ok(Some(store));
                }
                ret = Some(w1);
            }
            SP::Call(c) => {
                let hit = if f.top { None } else { mem.get(&c) };
                if let Some(v) = hit {
                    let id = match v.id {
                        Some(i) => Some(i),
                        None => store.get_id(&v.r),
                    };
                    match id {
                        Some(i) => {
                            let v = RV { r: v.r.clone(), id: Some(i) };
                            stack.pop();
                            if stack.is_empty() {
                                return Ok(Some(store));
                            }
                            ret = Some(v);
                        }
                        None => return Ok(None),
                    }
                } else {
                    let e = Cfg::empty(c.s, c.d);
                    f.st = SP::CheckStep1(Rule { a: c.clone(), b: c }, RV { r: Rule { a: e.clone(), b: e }, id: None });
                    f.n = n1;
                }
            }
            _ => unreachable!(),
        }
    }
}
