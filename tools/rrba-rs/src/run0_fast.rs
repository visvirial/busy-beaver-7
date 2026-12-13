//! Phase A, fast version. Same control flow and the same allocation / info / memo / budget / fuel behaviour
//! as `run0_lit` (the transcription of RRBA.v 4559-4629); validated by diffing `--oracle dump` output.
//!
//! Representation: all rule contents live in one byte arena (no per-rule allocation). A rule is
//! `[a.l][a.r][b.l][b.r]`: the sides of the FIRST config in list order (element 0 next to the head; they only
//! grow at the far end) and the sides of the SECOND config reversed (head-near element last), so
//! `follow_rule` applied to a real config is a truncate + memcpy, O(|dw|). Step rules are stored in the arena
//! too (without ids); the identity rule `([],[],s,d) -> ([],[],s,d)` has no content at all.
//!
//! Exact shortcuts (none changes any observable result):
//! * a frame's real config: only its current config is kept as a reversed stack. In a non-top frame the
//!   start config never changes (the remainders l1, r1 of `follow_rule w0 dw` are empty; this is checked on
//!   every step and a violation aborts the attempt as "unknown"), so the memo key written at `Ret` is the call
//!   config, i.e. `snd` of the caller's w1, referenced by the caller's rule id. The top frame's start config is
//!   never needed (its `Ret` ends the run; `mem` is not used after run0);
//! * ids of w1, of step rules and of memo/callee results are cached (an id never changes once allocated);
//!   the identity rules have a per-(s,sgn) id cache filled when they are allocated;
//! * composition cache (id1, id2) -> id3: `follow_rule` depends only on the two rules; when the same pair
//!   was composed before, x3 is the same rule (id3), and the info write of add_rule is a no-op (its
//!   condition only depends on id1, id2, id3 and on info[id3], which can only have gone from None to Some);
//! * the `Call` of a `CheckRec` is evaluated inline: its fuel check and memo lookup are done at once (its
//!   budget check cannot fire, since no id is allocated between the two checks);
//! * rule id -> memo entry cache (exact: the entry's key equals `snd` of that rule; entries are never removed);
//! * all hash equality is confirmed by a full key comparison (hash tables only choose where to look).

use crate::common::*;
use crate::loops::Xy;
use crate::rule0::{Cfg, Info, Rule, Store};
use crate::run0_lit::MAXT;
use crate::tm::Tm;
use std::cell::OnceCell;

// ---------------------------------------------------------------------------------------------
// hashing
// ---------------------------------------------------------------------------------------------

const K: u64 = 0x9E37_79B9_7F4A_7C15;

#[inline]
fn fmix(mut h: u64) -> u64 {
    h ^= h >> 33;
    h = h.wrapping_mul(0xff51_afd7_ed55_8ccd);
    h ^= h >> 33;
    h
}

#[inline]
fn rd8(x: &[u8], i: usize) -> u64 {
    u64::from_le_bytes(x[i..i + 8].try_into().unwrap())
}

// Polynomial side hashes mod the Mersenne prime 2^61-1: H(x) = sum (x_i + 1) B^(n-1-i). They compose:
// H(u ++ v) = H(u) B^|v| + H(v), so the hash of a composed rule is computed from the hashes of its two
// children in O(|dw| + matched part) instead of O(|rule|). Hashes only choose where to look: every match is
// confirmed by a full comparison.

const MP: u64 = (1 << 61) - 1;
const HBASE: u64 = 0x0a3c_5e7f_9b1d_2f47 % MP;

#[inline]
fn mulm(a: u64, b: u64) -> u64 {
    let p = (a as u128) * (b as u128);
    let r = (p as u64 & MP) + ((p >> 61) as u64);
    let r = (r & MP) + (r >> 61);
    if r >= MP {
        r - MP
    } else {
        r
    }
}
#[inline]
fn addm(a: u64, b: u64) -> u64 {
    let s = a + b;
    if s >= MP {
        s - MP
    } else {
        s
    }
}
#[inline]
fn subm(a: u64, b: u64) -> u64 {
    if a >= b {
        a - b
    } else {
        a + MP - b
    }
}
fn powm(mut b: u64, mut e: u64) -> u64 {
    let mut r = 1;
    while e > 0 {
        if e & 1 == 1 {
            r = mulm(r, b);
        }
        b = mulm(b, b);
        e >>= 1;
    }
    r
}

/// (B^8, T) with T[p] = sum_{i<8} (bit i of p + 1) B^(7-i): the hash of 8 symbols whose values are the
/// bits of p (bit i = symbol i)
fn poly8_table() -> &'static (u64, [u64; 256]) {
    static T: std::sync::OnceLock<(u64, [u64; 256])> = std::sync::OnceLock::new();
    T.get_or_init(|| {
        let mut t = [0u64; 256];
        for (p, v) in t.iter_mut().enumerate() {
            let mut h = 0;
            for i in 0..8 {
                h = addm(mulm(h, HBASE), ((p >> i) & 1) as u64 + 1);
            }
            *v = h;
        }
        (powm(HBASE, 8), t)
    })
}

/// direct polynomial hash of a side (symbols are 0/1): 8 symbols per step via a table
#[inline]
fn poly(x: &[u8]) -> u64 {
    debug_assert!(x.iter().all(|&b| b <= 1));
    let mut h = 0;
    let mut c = x.chunks_exact(8);
    if x.len() >= 8 {
        let (b8, t) = poly8_table();
        for w in &mut c {
            // gather the low bits of the 8 bytes: bit i = byte i
            let v = u64::from_le_bytes(w.try_into().unwrap()) & 0x0101_0101_0101_0101;
            let p = (v.wrapping_mul(0x0102_0408_1020_4080) >> 56) as usize;
            h = addm(mulm(h, *b8), t[p]);
        }
    }
    for &b in c.remainder() {
        h = addm(mulm(h, HBASE), b as u64 + 1);
    }
    h
}

/// rule hash and second-config hash from the four side hashes
#[inline]
fn combine(l: Loc, s: [u64; 4]) -> (u64, u64) {
    let hb = fmix(fmix(s[2] ^ ((l.lb as u64) << 32) ^ ((l.sb as u64) * 2 + l.db as u64)) ^ s[3].wrapping_mul(K) ^ l.rb as u64);
    let h = fmix(
        fmix(s[0] ^ ((l.la as u64) << 32) ^ ((l.sa as u64) * 2 + l.da as u64)) ^ s[1].wrapping_mul(K) ^ l.ra as u64
            ^ hb.rotate_left(29),
    );
    (h, hb)
}

/// side hashes of a rule content `sc` laid out as `l` (with l.off = 0)
#[inline]
fn side_hashes(sc: &[u8], l: Loc) -> [u64; 4] {
    [poly(&sc[l.al()]), poly(&sc[l.ar()]), poly(&sc[l.bl()]), poly(&sc[l.br()])]
}

/// tables B^k and B^-k (k < len), grown on demand
#[derive(Default)]
struct Pow {
    pw: Vec<u64>,
    ipw: Vec<u64>,
}
impl Pow {
    #[inline]
    fn ensure(&mut self, n: usize) {
        if self.pw.len() <= n {
            self.grow(n);
        }
    }
    #[inline(never)]
    fn grow(&mut self, n: usize) {
        let m = (n + 1).max(2 * self.pw.len()).max(1024);
        let ib = powm(HBASE, MP - 2);
        if self.pw.is_empty() {
            self.pw.push(1);
            self.ipw.push(1);
        }
        while self.pw.len() < m {
            let (a, b) = (*self.pw.last().unwrap(), *self.ipw.last().unwrap());
            self.pw.push(mulm(a, HBASE));
            self.ipw.push(mulm(b, ib));
        }
    }
    /// H(u ++ v) from H(u), H(v), |v|
    #[inline]
    fn cat(&self, hu: u64, hv: u64, lv: usize) -> u64 {
        addm(mulm(hu, self.pw[lv]), hv)
    }
    /// H(x[k..]) given H(x)
    #[inline]
    fn suffix(&self, hx: u64, x: &[u8], k: usize) -> u64 {
        if x.len() - k <= k {
            poly(&x[k..])
        } else {
            subm(hx, mulm(poly(&x[..k]), self.pw[x.len() - k]))
        }
    }
    /// H(x[..n-k]) given H(x)
    #[inline]
    fn prefix(&self, hx: u64, x: &[u8], k: usize) -> u64 {
        let n = x.len();
        if n - k <= k {
            poly(&x[..n - k])
        } else {
            mulm(subm(hx, poly(&x[n - k..])), self.ipw[k])
        }
    }
}

/// c == u ++ v
#[inline]
fn eq_cat(c: &[u8], u: &[u8], v: &[u8]) -> bool {
    c.len() == u.len() + v.len() && c[..u.len()] == *u && c[u.len()..] == *v
}

// ---------------------------------------------------------------------------------------------
// open-addressing tables (values only; equality is decided by the caller with full comparisons)
// ---------------------------------------------------------------------------------------------

/// multimap hash -> u32, linear probing; slot = (hash, value + 1), value 0 = empty
struct HTab {
    slots: Vec<(u64, u32)>,
    mask: usize,
    n: usize,
}

impl HTab {
    fn new(bits: u32) -> HTab {
        HTab { slots: vec![(0, 0); 1 << bits], mask: (1 << bits) - 1, n: 0 }
    }
    /// first value with this hash for which `eq` holds
    #[inline]
    fn find(&self, h: u64, mut eq: impl FnMut(u32) -> bool) -> Option<u32> {
        let mut i = h as usize & self.mask;
        loop {
            let (sh, v) = self.slots[i];
            if v == 0 {
                return None;
            }
            if sh == h && eq(v - 1) {
                return Some(v - 1);
            }
            i = (i + 1) & self.mask;
        }
    }
    fn insert(&mut self, h: u64, v: u32) {
        if (self.n + 1) * 2 > self.slots.len() {
            let old = std::mem::take(&mut self.slots);
            let nb = old.len() * 2;
            self.slots = vec![(0, 0); nb];
            self.mask = nb - 1;
            for &(sh, sv) in &old {
                if sv != 0 {
                    self.put(sh, sv);
                }
            }
        }
        self.n += 1;
        self.put(h, v + 1);
    }
    #[inline]
    fn put(&mut self, h: u64, v1: u32) {
        let mut i = h as usize & self.mask;
        while self.slots[i].1 != 0 {
            i = (i + 1) & self.mask;
        }
        self.slots[i] = (h, v1);
    }
}

/// map (id1, id2) -> id3; key u64::MAX = empty
struct CompTab {
    slots: Vec<(u64, u32)>,
    mask: usize,
    n: usize,
}

impl CompTab {
    fn new(bits: u32) -> CompTab {
        CompTab { slots: vec![(u64::MAX, 0); 1 << bits], mask: (1 << bits) - 1, n: 0 }
    }
    #[inline]
    fn get(&self, k: u64) -> Option<u32> {
        let mut i = fmix(k) as usize & self.mask;
        loop {
            let (sk, v) = self.slots[i];
            if sk == k {
                return Some(v);
            }
            if sk == u64::MAX {
                return None;
            }
            i = (i + 1) & self.mask;
        }
    }
    fn insert(&mut self, k: u64, v: u32) {
        if (self.n + 1) * 2 > self.slots.len() {
            let old = std::mem::take(&mut self.slots);
            let nb = old.len() * 2;
            self.slots = vec![(u64::MAX, 0); nb];
            self.mask = nb - 1;
            self.n = 0;
            for &(sk, sv) in &old {
                if sk != u64::MAX {
                    self.ins(sk, sv);
                }
            }
        }
        self.ins(k, v);
    }
    #[inline]
    fn ins(&mut self, k: u64, v: u32) {
        let mut i = fmix(k) as usize & self.mask;
        loop {
            let sk = self.slots[i].0;
            if sk == k {
                self.slots[i].1 = v;
                return;
            }
            if sk == u64::MAX {
                self.slots[i] = (k, v);
                self.n += 1;
                return;
            }
            i = (i + 1) & self.mask;
        }
    }
}

// ---------------------------------------------------------------------------------------------
// rules
// ---------------------------------------------------------------------------------------------

/// location of a rule's content in the arena: `[a.l][a.r][b.l rev][b.r rev]` from `off`
#[derive(Clone, Copy, Default)]
struct Loc {
    off: u32,
    la: u32,
    ra: u32,
    lb: u32,
    rb: u32,
    sa: u8,
    da: u8,
    sb: u8,
    db: u8,
}

impl Loc {
    #[inline]
    fn al(self) -> std::ops::Range<usize> {
        let o = self.off as usize;
        o..o + self.la as usize
    }
    #[inline]
    fn ar(self) -> std::ops::Range<usize> {
        let o = (self.off + self.la) as usize;
        o..o + self.ra as usize
    }
    #[inline]
    fn bl(self) -> std::ops::Range<usize> {
        let o = (self.off + self.la + self.ra) as usize;
        o..o + self.lb as usize
    }
    #[inline]
    fn br(self) -> std::ops::Range<usize> {
        let o = (self.off + self.la + self.ra + self.lb) as usize;
        o..o + self.rb as usize
    }
    #[inline]
    fn total(self) -> usize {
        (self.la + self.ra + self.lb + self.rb) as usize
    }
    #[inline]
    fn ident(sd: u32) -> Loc {
        let (s, d) = ((sd >> 1) as u8, (sd & 1) as u8);
        Loc { off: 0, la: 0, ra: 0, lb: 0, rb: 0, sa: s, da: d, sb: s, db: d }
    }
}

/// a rule value: an allocated id, or (IDENT | s*2+sgn) for an identity rule not known to be allocated
type W = u32;
const IDENT: u32 = 1 << 31;
const NONE: u32 = u32::MAX;

/// match_side of a reversed side `x` against a list-order side `y`: common prefix length, None on mismatch
#[inline]
fn match_side_rl(x: &[u8], y: &[u8]) -> Option<usize> {
    let k = x.len().min(y.len());
    let n = x.len();
    let mut i = 0;
    // 8 symbols at a time: x[n-8-i .. n-i] reversed == y[i .. i+8]
    while i + 8 <= k {
        if rd8(x, n - 8 - i).swap_bytes() != rd8(y, i) {
            return None;
        }
        i += 8;
    }
    while i < k {
        if x[n - 1 - i] != y[i] {
            return None;
        }
        i += 1;
    }
    Some(k)
}

#[derive(Clone, Copy)]
struct IInfo {
    z: (u32, u32),
    w: [(u32, u32); 4],
}
const INONE: IInfo = IInfo { z: (NONE, NONE), w: [(0, 0); 4] };

/// The result of phase A: rule ids (arena), rule0_info, and the budget.
pub struct FStore {
    arena: Vec<u8>,
    locs: Vec<Loc>,
    /// hash of the second config of each rule (memo key hash)
    hbs: Vec<u64>,
    /// the four side hashes of each rule
    hs4: Vec<[u64; 4]>,
    pow: Pow,
    idx: HTab,
    /// rule0_info: child ids and the 4 remainders as (offset, length) in `iarena`; z.0 = NONE: None
    info: Vec<IInfo>,
    iarena: Vec<u8>,
    rest_t: u64,
    comp: CompTab,
    /// per id1: a 4-way cache (id2 << 32 | id3) in front of `comp`
    ways: Vec<[u64; 4]>,
    ident_id: [u32; 14],
}

impl FStore {
    #[inline]
    fn p(&self) -> u64 {
        self.locs.len() as u64
    }

    /// (rule hash, hash of the second config, side hashes) of a content `sc` laid out as `l` (l.off = 0)
    #[inline]
    fn hashes(sc: &[u8], l: Loc) -> (u64, u64, [u64; 4]) {
        let hs = side_hashes(sc, l);
        let (h, hb) = combine(l, hs);
        (h, hb, hs)
    }

    /// the id of the content `sc` laid out as `l` (with l.off = 0) and hash h, if allocated
    #[inline]
    fn find(&self, sc: &[u8], l: Loc, h: u64) -> Option<u32> {
        let (arena, locs) = (&self.arena, &self.locs);
        self.idx.find(h, |id| {
            let m = locs[id as usize];
            m.la == l.la
                && m.ra == l.ra
                && m.lb == l.lb
                && m.rb == l.rb
                && m.sa == l.sa
                && m.da == l.da
                && m.sb == l.sb
                && m.db == l.db
                && arena[m.off as usize..m.off as usize + m.total()] == *sc
        })
    }

    /// id of the rule content at the arena tail (`l.off` = start of the candidate, which ends the arena):
    /// an existing id (the candidate is removed) or a new id (the candidate is kept)
    fn alloc_tail(&mut self, l: Loc) -> u32 {
        let off = l.off as usize;
        debug_assert_eq!(off + l.total(), self.arena.len());
        let mut z = l;
        z.off = 0;
        let (h, hb, hs) = Self::hashes(&self.arena[off..], z);
        if let Some(id) = self.find(&self.arena[off..], z, h) {
            self.arena.truncate(off);
            return id;
        }
        self.push_new(l, h, hb, hs)
    }

    /// register a new rule whose content is at `l` in the arena
    fn push_new(&mut self, l: Loc, h: u64, hb: u64, hs: [u64; 4]) -> u32 {
        let id = self.locs.len() as u32;
        self.locs.push(l);
        self.hbs.push(hb);
        self.hs4.push(hs);
        self.ways.push([u64::MAX; 4]);
        self.idx.insert(h, id);
        if l.total() == 0 && l.sa == l.sb && l.da == l.db {
            self.ident_id[(l.sa * 2 + l.da) as usize] = id;
        }
        id
    }

    /// allocate the content of `l` (in the arena, or the identity)
    fn alloc_loc(&mut self, l: Loc) -> u32 {
        let t = l.total();
        let o = l.off as usize;
        let mut m = l;
        m.off = self.arena.len() as u32;
        self.arena.extend_from_within(o..o + t);
        self.alloc_tail(m)
    }

    #[inline]
    fn loc_of(&self, w: W) -> Loc {
        if w & IDENT != 0 {
            Loc::ident(w & !IDENT)
        } else {
            self.locs[w as usize]
        }
    }

    /// the id of a value if it is allocated
    #[inline]
    fn id_of(&self, w: W) -> Option<u32> {
        if w & IDENT != 0 {
            let i = self.ident_id[(w & !IDENT) as usize];
            if i == NONE {
                None
            } else {
                Some(i)
            }
        } else {
            Some(w)
        }
    }

    /// add_rule w1 dw: returns (id of x3 = the new w1, id of dw). None = the whole run is None.
    #[inline]
    fn add_rule(&mut self, w1: W, dw: Loc, dw_id: Option<u32>) -> Option<(u32, u32)> {
        let i1 = self.id_of(w1);
        if let (Some(i1), Some(i2)) = (i1, dw_id) {
            let w = &mut self.ways[i1 as usize];
            for j in 0..4 {
                if (w[j] >> 32) as u32 == i2 {
                    return Some((w[j] as u32, i2));
                }
            }
            if let Some(i3) = self.comp.get(((i1 as u64) << 32) | i2 as u64) {
                // fill the way cache (replace the last way)
                let w = &mut self.ways[i1 as usize];
                w.copy_within(0..3, 1);
                w[0] = ((i2 as u64) << 32) | i3 as u64;
                return Some((i3, i2));
            }
        }
        self.add_rule_slow(w1, i1, dw, dw_id)
    }

    #[inline(never)]
    fn add_rule_slow(&mut self, w1: W, i1: Option<u32>, dw: Loc, dw_id: Option<u32>) -> Option<(u32, u32)> {
        let x = self.loc_of(w1);
        if x.sb != dw.sa || x.db != dw.da {
            return None;
        }
        let (kl, kr) = {
            let a = &self.arena;
            (match_side_rl(&a[x.bl()], &a[dw.al()])?, match_side_rl(&a[x.br()], &a[dw.ar()])?)
        };
        // allocation order x1, x2, x3
        let id1 = match i1 {
            Some(i) => i,
            None => self.alloc_loc(x),
        };
        let id2 = match dw_id {
            Some(i) => i,
            None => self.alloc_loc(dw),
        };
        // x3: a = x.a extended at the far end by (l1, r1) (swapped if x changes direction);
        // b = dw.b with the remainders of x.b appended (swapped if dw changes direction).
        // Its hash is composed from the side hashes of x and dw; it is compared in place with the
        // candidates and written to the arena only if it is new.
        let (hx, hd) = (self.hs4[id1 as usize], self.hs4[id2 as usize]);
        let mut m = Loc { off: 0, sa: x.sa, da: x.da, sb: dw.sb, db: dw.db, ..Loc::default() };
        let (l1, r1) = (dw.al().start + kl..dw.al().end, dw.ar().start + kr..dw.ar().end);
        let (rl, rr) = (x.bl().start..x.bl().end - kl, x.br().start..x.br().end - kr);
        let (h, hb, hs) = {
            let a = &self.arena;
            let pw = &mut self.pow;
            pw.ensure(x.total().max(dw.total()));
            let h_l1 = pw.suffix(hd[0], &a[dw.al()], kl);
            let h_r1 = pw.suffix(hd[1], &a[dw.ar()], kr);
            let h_rl = pw.prefix(hx[2], &a[x.bl()], kl);
            let h_rr = pw.prefix(hx[3], &a[x.br()], kr);
            let ((h_e1, n_e1), (h_e2, n_e2)) =
                if x.da == x.db { ((h_l1, l1.len()), (h_r1, r1.len())) } else { ((h_r1, r1.len()), (h_l1, l1.len())) };
            let ((h_ql, n_ql), (h_qr, n_qr)) =
                if dw.da == dw.db { ((h_rl, rl.len()), (h_rr, rr.len())) } else { ((h_rr, rr.len()), (h_rl, rl.len())) };
            m.la = x.la + n_e1 as u32;
            m.ra = x.ra + n_e2 as u32;
            m.lb = (n_ql + dw.lb as usize) as u32;
            m.rb = (n_qr + dw.rb as usize) as u32;
            let hs = [
                pw.cat(hx[0], h_e1, n_e1),
                pw.cat(hx[1], h_e2, n_e2),
                pw.cat(h_ql, hd[2], dw.lb as usize),
                pw.cat(h_qr, hd[3], dw.rb as usize),
            ];
            let (h, hb) = combine(m, hs);
            (h, hb, hs)
        };
        let (e1, e2) = if x.da == x.db { (l1, r1) } else { (r1, l1) };
        let (ql, qr) = if dw.da == dw.db { (rl, rr) } else { (rr, rl) };
        let found = {
            let (a, locs) = (&self.arena, &self.locs);
            self.idx.find(h, |id| {
                let c = locs[id as usize];
                c.la == m.la
                    && c.ra == m.ra
                    && c.lb == m.lb
                    && c.rb == m.rb
                    && c.sa == m.sa
                    && c.da == m.da
                    && c.sb == m.sb
                    && c.db == m.db
                    && eq_cat(&a[c.al()], &a[x.al()], &a[e1.clone()])
                    && eq_cat(&a[c.ar()], &a[x.ar()], &a[e2.clone()])
                    && eq_cat(&a[c.bl()], &a[ql.clone()], &a[dw.bl()])
                    && eq_cat(&a[c.br()], &a[qr.clone()], &a[dw.br()])
            })
        };
        let id3 = match found {
            Some(id) => {
                debug_assert_eq!(self.hs4[id as usize], hs);
                id
            }
            None => {
                let a = &mut self.arena;
                m.off = a.len() as u32;
                a.extend_from_within(x.al());
                a.extend_from_within(e1);
                a.extend_from_within(x.ar());
                a.extend_from_within(e2);
                a.extend_from_within(ql);
                a.extend_from_within(dw.bl());
                a.extend_from_within(qr);
                a.extend_from_within(dw.br());
                debug_assert_eq!(side_hashes(&a[m.off as usize..], Loc { off: 0, ..m }), hs);
                self.push_new(m, h, hb, hs)
            }
        };
        self.comp.insert(((id1 as u64) << 32) | id2 as u64, id3);
        let w = &mut self.ways[id1 as usize];
        w.copy_within(0..3, 1);
        w[0] = ((id2 as u64) << 32) | id3 as u64;
        let (i1, i2, i3) = (id1 as u64, id2 as u64, id3 as u64);
        if i1 < i3 && i2 < i3 && i3 < self.info.len() as u64 && self.info[id3 as usize].z.0 == NONE {
            let a = &self.arena;
            let ia = &mut self.iarena;
            let mut put = |v: &[u8], rev: bool| -> (u32, u32) {
                let o = ia.len() as u32;
                if rev {
                    ia.extend(v.iter().rev());
                } else {
                    ia.extend_from_slice(v);
                }
                (o, v.len() as u32)
            };
            let l1 = put(&a[dw.al()][kl..], false);
            let r1 = put(&a[dw.ar()][kr..], false);
            let l2 = put(&a[x.bl()][..x.lb as usize - kl], true);
            let r2 = put(&a[x.br()][..x.rb as usize - kr], true);
            self.info[id3 as usize] = IInfo { z: (id1, id2), w: [l1, r1, l2, r2] };
        }
        Some((id3, id2))
    }

    /// the xyX table of phase B
    pub fn xyx_table(&self) -> Vec<Option<Xy>> {
        self.info
            .iter()
            .enumerate()
            .map(|(i, e)| {
                if e.z.0 == NONE {
                    return None;
                }
                let r = self.locs[i];
                Some(Xy::new(
                    [
                        r.la as i64,
                        r.ra as i64,
                        r.lb as i64,
                        r.rb as i64,
                        e.w[0].1 as i64,
                        e.w[1].1 as i64,
                        e.w[2].1 as i64,
                        e.w[3].1 as i64,
                    ],
                    (r.sa, r.da),
                    (r.sb, r.db),
                    (e.z.0 as u64, e.z.1 as u64),
                ))
            })
            .collect()
    }

    /// build from the result of the literal phase A (keys in id order, all distinct)
    pub fn from_lit(st: Store) -> FStore {
        let n = st.info.len();
        let mut f = FStore {
            arena: Vec::new(),
            locs: Vec::new(),
            hbs: Vec::new(),
            hs4: Vec::new(),
            pow: Pow::default(),
            idx: HTab::new(12),
            info: vec![INONE; n],
            iarena: Vec::new(),
            rest_t: st.rest_t,
            comp: CompTab::new(4),
            ways: Vec::new(),
            ident_id: [NONE; 14],
        };
        for (i, r) in st.keys.iter().enumerate() {
            let l = rule_to_buf(r, &mut f.arena);
            let id = f.alloc_tail(l);
            assert_eq!(id as usize, i);
        }
        for (i, e) in st.info.iter().enumerate() {
            if let Some(e) = e {
                let mut w = [(0u32, 0u32); 4];
                for j in 0..4 {
                    w[j] = (f.iarena.len() as u32, e.w[j].len() as u32);
                    f.iarena.extend_from_slice(&e.w[j]);
                }
                f.info[i] = IInfo { z: (e.z.0 as u32, e.z.1 as u32), w };
            }
        }
        f
    }

}

/// append a list-order Rule to `buf` in the arena layout
fn rule_to_buf(r: &Rule, buf: &mut Vec<u8>) -> Loc {
    let off = buf.len() as u32;
    buf.extend_from_slice(&r.a.l);
    buf.extend_from_slice(&r.a.r);
    buf.extend(r.b.l.iter().rev());
    buf.extend(r.b.r.iter().rev());
    Loc {
        off,
        la: r.a.l.len() as u32,
        ra: r.a.r.len() as u32,
        lb: r.b.l.len() as u32,
        rb: r.b.r.len() as u32,
        sa: r.a.s,
        da: r.a.d,
        sb: r.b.s,
        db: r.b.d,
    }
}

/// The rule store seen by phases D and E: the phase-A arena, with rules and info entries converted to
/// list-order `Rule` / `Info` values on first access.
pub struct LazyStore {
    fs: FStore,
    keys: Vec<OnceCell<Box<Rule>>>,
    infos: Vec<OnceCell<Option<Box<Info>>>>,
}

impl LazyStore {
    pub fn new(fs: FStore) -> LazyStore {
        let (nk, ni) = (fs.locs.len(), fs.info.len());
        LazyStore { fs, keys: (0..nk).map(|_| OnceCell::new()).collect(), infos: (0..ni).map(|_| OnceCell::new()).collect() }
    }
    /// number of allocated ids (`snd rule0_id`)
    #[inline]
    pub fn p(&self) -> u64 {
        self.fs.locs.len() as u64
    }
    /// length of rule0_info
    pub fn info_len(&self) -> usize {
        self.fs.info.len()
    }
    /// keys[p] for an allocated id p
    pub fn key(&self, p: u64) -> &Rule {
        self.keys[p as usize].get_or_init(|| {
            let a = &self.fs.arena;
            let m = self.fs.locs[p as usize];
            let rev = |v: &[u8]| -> Vec<u8> { v.iter().rev().copied().collect() };
            Box::new(Rule {
                a: Cfg { l: a[m.al()].to_vec(), r: a[m.ar()].to_vec(), s: m.sa, d: m.da },
                b: Cfg { l: rev(&a[m.bl()]), r: rev(&a[m.br()]), s: m.sb, d: m.db },
            })
        })
    }
    /// `get_key p` for an int p
    pub fn get_key(&self, p: u64) -> Option<&Rule> {
        if p < self.p() {
            Some(self.key(p))
        } else {
            None
        }
    }
    /// `info.[i]` for an int i (out of range -> None)
    pub fn info_get(&self, i: u64) -> Option<&Info> {
        if i >= self.fs.info.len() as u64 {
            return None;
        }
        self.infos[i as usize]
            .get_or_init(|| {
                let e = self.fs.info[i as usize];
                if e.z.0 == NONE {
                    return None;
                }
                let ia = &self.fs.iarena;
                let g = |(o, l): (u32, u32)| ia[o as usize..(o + l) as usize].to_vec();
                Some(Box::new(Info {
                    w: [g(e.w[0]), g(e.w[1]), g(e.w[2]), g(e.w[3])],
                    z: (e.z.0 as u64, e.z.1 as u64),
                }))
            })
            .as_deref()
    }
    /// `infox i`: the rule of info[i]
    pub fn infox(&self, i: u64) -> Option<&Rule> {
        self.info_get(i).map(|_| self.key(i))
    }
    /// an upper bound of the total length (4 sides) of every allocated rule: the phase-A arena size
    pub fn max_rule_len(&self) -> usize {
        self.fs.arena.len()
    }
    /// Rule0IdAlloc.get_id of the rule whose four sides (a.l, a.r, b.l, b.r, list order) are in `buf`
    /// with lengths `lens`, states/dirs `sd` = (a.s, a.sgn, b.s, b.sgn); `buf` is reordered in place
    pub fn get_id_buf(&self, buf: &mut [u8], lens: [usize; 4], sd: [u8; 4]) -> Option<u64> {
        let [la, ra, lb, rb] = lens;
        if la + ra + lb + rb > self.fs.arena.len() {
            return None; // longer than any allocated rule (also keeps the u32 lengths below exact)
        }
        buf[la + ra..la + ra + lb].reverse();
        buf[la + ra + lb..la + ra + lb + rb].reverse();
        let l = Loc {
            off: 0,
            la: la as u32,
            ra: ra as u32,
            lb: lb as u32,
            rb: rb as u32,
            sa: sd[0],
            da: sd[1],
            sb: sd[2],
            db: sd[3],
        };
        let sc = &buf[..la + ra + lb + rb];
        let (h, _, _) = FStore::hashes(sc, l);
        self.fs.find(sc, l, h).map(|x| x as u64)
    }

    /// Rule0IdAlloc.get_id
    #[allow(dead_code)]
    pub fn get_id(&self, r: &Rule) -> Option<u64> {
        let mut buf = Vec::new();
        let l = rule_to_buf(r, &mut buf);
        let (h, _, _) = FStore::hashes(&buf, l);
        self.fs.find(&buf, l, h).map(|x| x as u64)
    }
}

// ---------------------------------------------------------------------------------------------
// frames and memo
// ---------------------------------------------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Eq)]
enum SP {
    CheckStep1,
    CheckRec,
    Ret,
    /// a CheckRec frame waiting for its nested call
    Wait,
}

struct Frame {
    st: SP,
    n: u32,
    /// rule id whose `snd` is the call config (= start config); NONE for the top frame
    key: u32,
    /// current real config, sides reversed (head-near element last)
    cl: Vec<u8>,
    cr: Vec<u8>,
    cs: u8,
    cd: u8,
    /// abstract rule of the frame
    w1: W,
}

/// apply dw to the real config of a frame (follow_rule w0 dw). Err(()) = None;
/// Ok(false) = a non-top frame whose start config would change (impossible; reported as unknown)
#[inline]
fn follow_real(f: &mut Frame, a: &[u8], dw: Loc) -> Result<bool, ()> {
    if f.cs != dw.sa || f.cd != dw.da {
        return Err(());
    }
    let kl = match_side_rl(&f.cl, &a[dw.al()]).ok_or(())?;
    let kr = match_side_rl(&f.cr, &a[dw.ar()]).ok_or(())?;
    let ok = f.key == NONE || (kl == dw.la as usize && kr == dw.ra as usize);
    let nl = f.cl.len() - kl;
    f.cl.truncate(nl);
    let nr = f.cr.len() - kr;
    f.cr.truncate(nr);
    if dw.da != dw.db {
        std::mem::swap(&mut f.cl, &mut f.cr);
    }
    push_bytes(&mut f.cl, &a[dw.bl()]);
    push_bytes(&mut f.cr, &a[dw.br()]);
    f.cs = dw.sb;
    f.cd = dw.db;
    Ok(ok)
}

/// `follow_real` for the one-step rule `([], [m], s, sgn) -> ([o], [], s1, sgn1)` read from the frame's own
/// config (m = head symbol of cur.r, or the blank at an empty top-level front): always matches; the
/// remainders l1 = [] and r1 = [] (r1 = [m] only at an empty top-level front).
#[inline]
fn step_real(f: &mut Frame, o: u8, s1: u8, d1: u8) {
    f.cr.pop();
    if f.cd != d1 {
        std::mem::swap(&mut f.cl, &mut f.cr);
    }
    f.cl.push(o);
    f.cs = s1;
    f.cd = d1;
}

/// extend_from_slice, with an inline loop for the usual short slices
#[inline]
fn push_bytes(v: &mut Vec<u8>, x: &[u8]) {
    if x.len() <= 8 {
        v.reserve(8);
        for &b in x {
            v.push(b);
        }
    } else {
        v.extend_from_slice(x);
    }
}

#[allow(dead_code)]
fn clone_frame(f: &Frame) -> Frame {
    Frame { st: f.st, n: f.n, key: f.key, cl: f.cl.clone(), cr: f.cr.clone(), cs: f.cs, cd: f.cd, w1: f.w1 }
}

struct Memo<'a> {
    idx: HTab,
    /// (rule id whose snd is the key, value)
    ent: &'a mut Vec<(u32, W)>,
}

/// snd of rule x == snd of rule y
fn same_b(st: &FStore, x: u32, y: u32) -> bool {
    if x == y {
        return true;
    }
    let (p, q) = (st.locs[x as usize], st.locs[y as usize]);
    p.sb == q.sb
        && p.db == q.db
        && p.lb == q.lb
        && p.rb == q.rb
        && st.arena[p.bl().start..p.br().end] == st.arena[q.bl().start..q.br().end]
}

impl Memo<'_> {
    #[inline]
    fn find(&self, st: &FStore, key: u32) -> Option<u32> {
        let h = st.hbs[key as usize];
        self.idx.find(h, |e| same_b(st, self.ent[e as usize].0, key))
    }
}

fn push_frame(stack: &mut Vec<Frame>, depth: &mut usize, st: &FStore, key: u32, n: u32) {
    if *depth == stack.len() {
        stack.push(Frame { st: SP::CheckStep1, n: 0, key: 0, cl: Vec::new(), cr: Vec::new(), cs: 0, cd: 0, w1: 0 });
    }
    let f = &mut stack[*depth];
    *depth += 1;
    f.st = SP::CheckStep1;
    f.n = n;
    f.key = key;
    f.cl.clear();
    f.cr.clear();
    if key == NONE {
        f.cs = 0;
        f.cd = 1;
    } else {
        let m = st.locs[key as usize];
        f.cl.extend_from_slice(&st.arena[m.bl()]);
        f.cr.extend_from_slice(&st.arena[m.br()]);
        f.cs = m.sb;
        f.cd = m.db;
    }
    f.w1 = IDENT | (f.cs as u32 * 2 + f.cd as u32);
}

/// the continuation of a CheckRec frame `f` after its call returned `dw`:
/// follow_rule w0 dw; add_rule w1 dw; then CheckStep1. Err(result of run0) on None / unknown.
#[inline]
fn cont(f: &mut Frame, st: &mut FStore, dw: W) -> Result<(), R<Option<FStore>>> {
    let l = st.loc_of(dw);
    match follow_real(f, &st.arena, l) {
        Err(()) => return Err(Ok(None)),
        Ok(false) => return Err(Err(Stop::Overflow)),
        Ok(true) => {}
    }
    let did = st.id_of(dw);
    let Some((i3, _)) = st.add_rule(f.w1, l, did) else { return Err(Ok(None)) };
    f.w1 = i3;
    f.st = SP::CheckStep1;
    Ok(())
}

// ---------------------------------------------------------------------------------------------
// buffer pool: the large vectors are reused from one attempt to the next (no reallocation, no fresh
// pages); contents are always cleared before use
// ---------------------------------------------------------------------------------------------

/// FStore buffers (returned by FStore::drop)
#[derive(Default)]
struct Bufs {
    arena: Vec<u8>,
    locs: Vec<Loc>,
    hbs: Vec<u64>,
    hs4: Vec<[u64; 4]>,
    pow: Pow,
    iarena: Vec<u8>,
    ways: Vec<[u64; 4]>,
}

/// run0-local buffers
#[derive(Default)]
struct Locals {
    stack: Vec<Frame>,
    ment: Vec<(u32, W)>,
    byid: Vec<u32>,
}

/// do not keep buffers above this size (bytes) for the next attempt
const POOL_MAX: usize = 1 << 26;

thread_local! {
    static POOL: std::cell::RefCell<Bufs> = std::cell::RefCell::new(Bufs::default());
    static LOCALS: std::cell::RefCell<Locals> = std::cell::RefCell::new(Locals::default());
}

fn keep<T>(v: Vec<T>) -> Vec<T> {
    if v.capacity() * std::mem::size_of::<T>() > POOL_MAX {
        Vec::new()
    } else {
        v
    }
}

impl Drop for FStore {
    fn drop(&mut self) {
        let b = Bufs {
            arena: keep(std::mem::take(&mut self.arena)),
            locs: keep(std::mem::take(&mut self.locs)),
            hbs: keep(std::mem::take(&mut self.hbs)),
            hs4: keep(std::mem::take(&mut self.hs4)),
            pow: std::mem::take(&mut self.pow),
            iarena: keep(std::mem::take(&mut self.iarena)),
            ways: keep(std::mem::take(&mut self.ways)),
        };
        let _ = POOL.try_with(|p| *p.borrow_mut() = b);
    }
}

/// Ok(Some(store)): run0 returned Some((Some _, st)); Ok(None): the decision is false (run0 None or fuel out).
pub fn run0(tm: &Tm, max_t: u64) -> R<Option<FStore>> {
    set_fuel_out(false);
    let mut loc = LOCALS.with(|l| std::mem::take(&mut *l.borrow_mut()));
    let r = run0_inner(tm, max_t, &mut loc);
    if loc.stack.len() > 4096 {
        loc.stack = Vec::new();
    }
    loc.ment = keep(std::mem::take(&mut loc.ment));
    loc.byid = keep(std::mem::take(&mut loc.byid));
    LOCALS.with(|l| *l.borrow_mut() = loc);
    r
}

fn run0_inner(tm: &Tm, max_t: u64, loc: &mut Locals) -> R<Option<FStore>> {
    let n = max_t.min(crate::rule0::PARRAY_MAX) as usize;
    let info = vec![INONE; n];
    let b = POOL.with(|p| std::mem::take(&mut *p.borrow_mut()));
    let mut st = FStore {
        arena: b.arena,
        locs: b.locs,
        hbs: b.hbs,
        hs4: b.hs4,
        pow: b.pow,
        idx: HTab::new(12),
        info,
        iarena: b.iarena,
        rest_t: max_t,
        comp: CompTab::new(14),
        ways: b.ways,
        ident_id: [NONE; 14],
    };
    st.arena.clear();
    st.locs.clear();
    st.hbs.clear();
    st.hs4.clear();
    st.iarena.clear();
    st.ways.clear();
    // step rules per (state, read symbol, dir) in the arena prefix, with their cached ids
    let mut steps: [Option<Loc>; 28] = [None; 28];
    let mut step_id: [Option<u32>; 28] = [None; 28];
    for s in 0..7u8 {
        for m in 0..2u8 {
            for d in 0..2u8 {
                if let Some((o, d1, s1)) = tm.get(s, m) {
                    let off = st.arena.len() as u32;
                    st.arena.push(m);
                    st.arena.push(o);
                    steps[(s * 4 + m * 2 + d) as usize] =
                        Some(Loc { off, la: 0, ra: 1, lb: 1, rb: 0, sa: s, da: d, sb: s1, db: d1 });
                }
            }
        }
    }
    let Locals { stack, ment, byid } = loc;
    ment.clear();
    byid.clear();
    let mut memo = Memo { idx: HTab::new(12), ent: ment };
    // rule id -> memo entry whose key is snd of that rule

    // run (Call ([],[],A,R)) at top level with fuel MAXT: fuel check, budget check, then CheckStep1 (no memo)
    if iles(st.rest_t, st.p()) {
        return Ok(Some(st));
    }
    let mut depth: usize = 0;
    push_frame(stack, &mut depth, &st, NONE, (MAXT - 1) as u32);
    let mut ret: Option<W> = None;
    let mut ticks: u32 = 0;
    #[cfg(feature = "sampler")]
    let mut iters: u64 = 0;
    #[cfg(feature = "sampler")]
    let mut maxd: usize = 0;
    #[cfg(feature = "sampler")]
    let stats = std::env::var("RRBA_STATS").is_ok();
    loop {
        #[cfg(feature = "sampler")]
        {
            iters += 1;
            maxd = maxd.max(depth);
            if stats && (depth == 0 || iters % 1 == 0) {
                // printed at the end below
            }
        }
        ticks += 1;
        if ticks == 1024 {
            ticks = 0;
            tick(1024)?;
        }
        if st.arena.len() + st.iarena.len() > ARENA_CAP {
            return Err(Stop::Overflow);
        }
        if let Some(dw) = ret.take() {
            // continuation of CheckRec: follow_rule w0 dw; add_rule w1 dw; CheckStep1 (fuel already n')
            let f = &mut stack[depth - 1];
            debug_assert!(f.st == SP::Wait);
            match cont(f, &mut st, dw) {
                Ok(()) => continue,
                Err(e) => return e,
            }
        }
        let f = &mut stack[depth - 1];
        if f.n == 0 {
            set_fuel_out(true);
            return Ok(None); // fuel out: the state becomes empty and the decision is false
        }
        let n1 = f.n - 1;
        if iles(st.rest_t, st.p()) {
            // rule budget exhausted: the frame returns its w1 without touching mem
            debug_assert!(f.st != SP::Wait);
            let v = f.w1;
            depth -= 1;
            if depth == 0 {
                #[cfg(feature = "sampler")]
                if stats {
                    eprintln!("STATS iters {} ids {} arena {} comp {} memo {} maxdepth {}", iters, st.locs.len(), st.arena.len(), st.comp.n, memo.ent.len(), maxd);
                }
                return Ok(Some(st));
            }
            ret = Some(v);
            continue;
        }
        match f.st {
            SP::CheckStep1 => {
                if f.cr.is_empty() && f.key != NONE {
                    f.st = SP::Ret;
                    f.n = n1;
                    continue;
                }
                let m = f.cr.last().copied().unwrap_or(0);
                let si = (f.cs as usize) * 4 + (m as usize) * 2 + f.cd as usize;
                match steps[si] {
                    None => {
                        f.st = SP::Ret;
                        f.n = n1;
                    }
                    Some(dw) => {
                        debug_assert!(matches!(follow_real(&mut clone_frame(f), &st.arena, dw), Ok(true)));
                        step_real(f, st.arena[dw.bl().start], dw.sb, dw.db);
                        let Some((i3, i2)) = st.add_rule(f.w1, dw, step_id[si]) else { return Ok(None) };
                        f.w1 = i3;
                        step_id[si] = Some(i2);
                        f.st = if f.cr.is_empty() { SP::CheckStep1 } else { SP::CheckRec };
                        f.n = n1;
                    }
                }
            }
            SP::CheckRec => {
                // run (Call (snd w1)) with fuel n1, not top
                f.st = SP::Wait;
                f.n = n1;
                if n1 == 0 {
                    set_fuel_out(true);
                    return Ok(None); // fuel out in the callee
                }
                // w1 is always an allocated rule here (CheckStep1 did add_rule before)
                let wid = f.w1;
                debug_assert!(wid & IDENT == 0);
                let wi = wid as usize;
                if byid.len() <= wi {
                    byid.resize(st.locs.len().max(wi + 1), NONE);
                }
                let mut e = byid[wi];
                if e == NONE {
                    if let Some(x) = memo.find(&st, wid) {
                        e = x;
                        byid[wi] = x;
                    }
                }
                if e != NONE {
                    let v = memo.ent[e as usize].1;
                    if st.id_of(v).is_none() {
                        return Ok(None); // memo hit on an unallocated rule: run0 = None
                    }
                    // the Call returns v at once; the continuation (next loop pass, which does no
                    // fuel/budget check) is done here directly
                    if let Err(e) = cont(f, &mut st, v) {
                        return e;
                    }
                } else {
                    // the callee: Call -> CheckStep1 ((c,c), id(s,sgn)) with fuel n1 - 1
                    push_frame(stack, &mut depth, &st, wid, n1 - 1);
                }
            }
            SP::Ret => {
                let (key, v) = (f.key, f.w1);
                depth -= 1;
                if depth == 0 {
                    #[cfg(feature = "sampler")]
                    if stats {
                        eprintln!("STATS iters {} ids {} arena {} comp {} memo {} maxdepth {}", iters, st.locs.len(), st.arena.len(), st.comp.n, memo.ent.len(), maxd);
                    }
                    return Ok(Some(st));
                }
                // mem[c] := w1 (overwrite)
                match memo.find(&st, key) {
                    Some(e) => memo.ent[e as usize].1 = v,
                    None => {
                        let e = memo.ent.len() as u32;
                        memo.ent.push((key, v));
                        memo.idx.insert(st.hbs[key as usize], e);
                        let ki = key as usize;
                        if byid.len() <= ki {
                            byid.resize(st.locs.len().max(ki + 1), NONE);
                        }
                        byid[ki] = e;
                    }
                }
                ret = Some(v);
            }
            SP::Wait => unreachable!(),
        }
    }
}
