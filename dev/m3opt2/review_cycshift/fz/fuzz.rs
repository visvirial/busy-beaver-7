
// ===== [review_cycshift] mutation fuzz of shift_rule vs step_ref (CS_FUZZ=<trials per shift rule>) =====
fn cs_fuzz() -> u64 {
    use std::sync::OnceLock;
    static D: OnceLock<u64> = OnceLock::new();
    *D.get_or_init(|| std::env::var("CS_FUZZ").ok().and_then(|v| v.parse().ok()).unwrap_or(0))
}
static FZ_N: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static FZ_OK: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static FZ_SEED: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0x9E3779B97F4A7C15);

impl<'bump> SymbolicTM<'bump> {
    fn fz_clone(&self) -> SymbolicTM<'bump> {
        SymbolicTM {
            tm: self.tm, bump: self.bump, tape: self.tape.clone(), state: self.state, dir: self.dir, pos: self.pos,
            steps_taken: self.steps_taken, cycle_limit: self.cycle_limit, shift_rules: self.shift_rules.clone(),
            tr: self.tr, trm: self.trm,
        }
    }
    /// index of the plain cell at distance d behind the repeater (None if outside the tape)
    fn fz_behind(&self, d: usize) -> Option<usize> {
        match self.dir {
            Dir::L => { let i = self.pos + d; (i < self.tape.len()).then_some(i) }
            Dir::R => self.pos.checked_sub(1 + d),
        }
    }
    fn fz(&self, sb: &mut ShiftBuf) {
        use std::sync::atomic::Ordering::Relaxed;
        let mut x = FZ_SEED.fetch_add(0x9E3779B97F4A7C15, Relaxed) | 1;
        let mut rnd = move |n: u64| -> u64 { x ^= x << 13; x ^= x >> 7; x ^= x << 17; if n == 0 { 0 } else { x % n } };
        // unperturbed reference run: steps S of the shift rule (or steps used up to the failure)
        let mut base = self.fz_clone();
        let r0 = base.step_ref(&mut sb.syms);
        let s = match r0 { Ok(()) => base.shift_rules.last().unwrap().steps_taken, Err(()) => base.steps_taken - self.steps_taken };
        // plain run length behind
        let mut plain = 0usize;
        while let Some(i) = self.fz_behind(plain) { if matches!(self.tape[i], Segment::Sym(_)) { plain += 1 } else { break } }
        let tp = self.tape_pos();
        let Segment::Repeat(rep0) = self.tape[tp] else { unreachable!() };
        for _ in 0..cs_fuzz() {
            let mut a = self.fz_clone();
            let kind = rnd(8);
            if kind == 0 || kind == 3 || kind == 7 {
                let c = [0, 1, 2, s.saturating_sub(1), s, s + 1, s.saturating_sub(499), s.saturating_sub(500),
                    s.saturating_sub(501), s + 499, s.saturating_sub(MACRO_CAP as u64 * 2), rnd(s + 3), rnd(s + 3), rnd(600)];
                a.cycle_limit = a.steps_taken + c[rnd(c.len() as u64) as usize];
            }
            if (kind == 1 || kind == 7) && plain > 0 {
                let d = rnd(plain as u64 + 1).min(plain as u64 - 1) as usize;
                let i = a.fz_behind(d).unwrap();
                let len = 1 + rnd(4) as usize;
                let p: &'bump [Sym] = self.bump.alloc_slice_fill_iter((0..len).map(|_| if rnd(2) == 1 { Sym::S1 } else { Sym::S0 }));
                a.tape[i] = Segment::Repeat(p);
            }
            if (kind == 2 || kind == 3) && plain > 0 {
                let k = 1 + rnd(3);
                for _ in 0..k {
                    let d = if rnd(2) == 0 { rnd(plain as u64) } else { rnd((s / 2 + 2).min(plain as u64)) } as usize;
                    let i = a.fz_behind(d).unwrap();
                    if let Segment::Sym(v) = a.tape[i] { a.tape[i] = Segment::Sym(if v == Sym::S0 { Sym::S1 } else { Sym::S0 }); }
                }
            }
            if kind == 4 { a.state = State::from_index(rnd(7) as usize).unwrap(); }
            let mut rep = rep0;
            if kind == 5 || kind == 6 {
                let mut v: Vec<Sym> = rep0.to_vec();
                if kind == 5 || v.len() <= 1 { let j = rnd(v.len() as u64) as usize; v[j] = if v[j] == Sym::S0 { Sym::S1 } else { Sym::S0 }; }
                else { v.truncate(1 + rnd(v.len() as u64 - 1) as usize); }
                rep = self.bump.alloc_slice_copy(&v);
                a.tape[tp] = Segment::Repeat(rep);
            }
            let mut b = a.fz_clone();
            let ra = a.step_ref(&mut sb.syms);
            let rb = b.shift_rule(rep, sb);
            if ra != rb || (ra.is_ok() && !(a.tape.as_slice() == b.tape.as_slice() && a.pos == b.pos && a.dir == b.dir
                && a.state == b.state && a.steps_taken == b.steps_taken && a.shift_rules == b.shift_rules)) {
                panic!("CSFUZZ MISMATCH kind={kind} ref={ra:?} new={rb:?} dir={:?} n={} limit_left={} s={s} plain={plain}",
                    a.dir, rep.len(), a.cycle_limit - a.steps_taken);
            }
            let n = FZ_N.fetch_add(1, Relaxed) + 1;
            if ra.is_ok() { FZ_OK.fetch_add(1, Relaxed); }
            if n % 200000 == 0 { eprintln!("CSFUZZ trials={n} ok={}", FZ_OK.load(Relaxed)); }
        }
    }
}
pub fn cs_fuzz_report() { use std::sync::atomic::Ordering::Relaxed; if cs_fuzz() > 0 { eprintln!("CSFUZZ FINAL trials={} ok={}", FZ_N.load(Relaxed), FZ_OK.load(Relaxed)); } }
