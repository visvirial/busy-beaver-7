//! Config0 / Rule0 (RRBA.v 354-540) and the rule store (IdAlloc + rule0_info) that phase A produces.
//! Segments are in list order: element 0 is the cell next to the head.

use crate::common::*;
use std::collections::HashMap;
use std::hash::{Hash, Hasher};

#[derive(Clone, PartialEq, Eq, Hash, Debug, Default)]
pub struct Cfg {
    pub l: Vec<u8>,
    pub r: Vec<u8>,
    pub s: u8,
    pub d: u8,
}

#[derive(Clone, PartialEq, Eq, Hash, Debug)]
pub struct Rule {
    pub a: Cfg,
    pub b: Cfg,
}

impl Cfg {
    pub fn empty(s: u8, d: u8) -> Cfg {
        Cfg { l: Vec::new(), r: Vec::new(), s, d }
    }
}

/// `match_side a b`: length of the common prefix if one list is exhausted there, None on a mismatch.
#[inline]
pub fn match_side(a: &[u8], b: &[u8]) -> Option<usize> {
    let k = a.len().min(b.len());
    if a[..k] == b[..k] {
        Some(k)
    } else {
        None
    }
}

/// `Config0.match_ x y` -> prefix lengths (kl, kr); the remainders are
/// (l1, r1, l2, r2) = (y.l[kl..], y.r[kr..], x.l[kl..], x.r[kr..]).
#[inline]
pub fn match_cfg(x: &Cfg, y: &Cfg) -> Option<(usize, usize)> {
    if x.s != y.s || x.d != y.d {
        return None;
    }
    let kl = match_side(&x.l, &y.l)?;
    let kr = match_side(&x.r, &y.r)?;
    Some((kl, kr))
}

fn cat(a: &[u8], b: &[u8]) -> Vec<u8> {
    let mut v = Vec::with_capacity(a.len() + b.len());
    v.extend_from_slice(a);
    v.extend_from_slice(b);
    v
}

/// `Rule0.follow_rule x y` (literal): Some((fst x', snd y'), (l1, r1, l2, r2)).
pub fn follow_rule(x: &Rule, y: &Rule) -> Option<(Rule, [Vec<u8>; 4])> {
    let (kl, kr) = match_cfg(&x.b, &y.a)?;
    let l1 = &y.a.l[kl..];
    let r1 = &y.a.r[kr..];
    let l2 = &x.b.l[kl..];
    let r2 = &x.b.r[kr..];
    // subst2 x l1 r1 (first component)
    let xa = if x.a.d == x.b.d {
        Cfg { l: cat(&x.a.l, l1), r: cat(&x.a.r, r1), s: x.a.s, d: x.a.d }
    } else {
        Cfg { l: cat(&x.a.l, r1), r: cat(&x.a.r, l1), s: x.a.s, d: x.a.d }
    };
    // subst1 y l2 r2 (second component)
    let yb = if y.a.d == y.b.d {
        Cfg { l: cat(&y.b.l, l2), r: cat(&y.b.r, r2), s: y.b.s, d: y.b.d }
    } else {
        Cfg { l: cat(&y.b.l, r2), r: cat(&y.b.r, l2), s: y.b.s, d: y.b.d }
    };
    Some((Rule { a: xa, b: yb }, [l1.to_vec(), r1.to_vec(), l2.to_vec(), r2.to_vec()]))
}

pub struct Info {
    /// the four remainders (l1, r1, l2, r2) of the composition
    pub w: [Vec<u8>; 4],
    /// the child ids (id1, id2)
    pub z: (u64, u64),
}

/// Rule ids, rule0_info and the memo of phase A.
pub struct Store {
    /// id -> rule (Rule0IdAlloc.get_key); also the rule of info[id]
    pub keys: Vec<Rule>,
    idx: HashMap<u64, Vec<u32>, IdBuild>,
    /// rule0_info, length = min(maxT, 2^22-1) (0 after fuel exhaustion)
    pub info: Vec<Option<Info>>,
    pub rest_t: u64,
}

pub fn rule_hash(r: &Rule) -> u64 {
    let mut h = FxHasher::default();
    r.hash(&mut h);
    h.finish()
}

pub const PARRAY_MAX: u64 = (1 << 22) - 1;

impl Store {
    pub fn new(max_s: u64, max_t: u64) -> Store {
        let n = max_s.min(PARRAY_MAX) as usize;
        let mut info = Vec::with_capacity(n);
        info.resize_with(n, || None);
        Store { keys: Vec::new(), idx: HashMap::default(), info, rest_t: max_t }
    }
    /// number of allocated ids (`snd rule0_id`)
    #[inline]
    pub fn p(&self) -> u64 {
        self.keys.len() as u64
    }
    pub fn get_id_h(&self, r: &Rule, h: u64) -> Option<u64> {
        if let Some(v) = self.idx.get(&h) {
            for &id in v {
                if self.keys[id as usize] == *r {
                    return Some(id as u64);
                }
            }
        }
        None
    }
    pub fn get_id(&self, r: &Rule) -> Option<u64> {
        self.get_id_h(r, rule_hash(r))
    }
    pub fn get_or_alloc_h(&mut self, r: &Rule, h: u64) -> u64 {
        if let Some(id) = self.get_id_h(r, h) {
            return id;
        }
        let id = self.keys.len() as u32;
        self.keys.push(r.clone());
        self.idx.entry(h).or_default().push(id);
        id as u64
    }
    pub fn get_or_alloc(&mut self, r: &Rule) -> u64 {
        self.get_or_alloc_h(r, rule_hash(r))
    }
    /// the info write of add_rule: only if id1 <u id3, id2 <u id3 and info[id3] is None (in range)
    #[inline]
    pub fn info_wants(&self, id1: u64, id2: u64, id3: u64) -> bool {
        id1 < id3 && id2 < id3 && id3 < self.info.len() as u64 && self.info[id3 as usize].is_none()
    }
}
