//! Primitive semantics shared by all phases: PrimInt63 (`int`), binary naturals (`N`, as checked u64),
//! the abort/failure type, the CPU-time limit and a small hasher.

use std::cell::Cell;

// ---------------------------------------------------------------------------------------------
// PrimInt63: values are u64 kept in [0, 2^63); all arithmetic wraps mod 2^63.
// ---------------------------------------------------------------------------------------------

pub const MASK: u64 = (1u64 << 63) - 1;
/// `neg1 = of_Z (-1)`
pub const NEG1: u64 = MASK;

#[inline]
pub fn iadd(a: u64, b: u64) -> u64 {
    a.wrapping_add(b) & MASK
}
#[inline]
pub fn isub(a: u64, b: u64) -> u64 {
    a.wrapping_sub(b) & MASK
}
#[inline]
pub fn imul(a: u64, b: u64) -> u64 {
    a.wrapping_mul(b) & MASK
}
/// unsigned division, `x / 0 = 0`
#[inline]
pub fn idiv(a: u64, b: u64) -> u64 {
    if b == 0 {
        0
    } else {
        a / b
    }
}
/// unsigned remainder, `x mod 0 = x`
#[inline]
pub fn imod(a: u64, b: u64) -> u64 {
    if b == 0 {
        a
    } else {
        a % b
    }
}
#[inline]
pub fn signed(a: u64) -> i64 {
    ((a << 1) as i64) >> 1
}
/// signed `<?` (ltsb)
#[inline]
pub fn ilts(a: u64, b: u64) -> bool {
    signed(a) < signed(b)
}
/// signed `<=?` (lesb)
#[inline]
pub fn iles(a: u64, b: u64) -> bool {
    signed(a) <= signed(b)
}
/// `Uint63.of_Z z` for a (small) i64
#[inline]
#[allow(dead_code)]
pub fn iofz(z: i64) -> u64 {
    (z as u64) & MASK
}

// ---------------------------------------------------------------------------------------------
// Stop: `Fail` is Coq's `None` of the option monad; Timeout/Overflow are "unknown" outcomes.
// ---------------------------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stop {
    /// the Coq computation returned None / false
    Fail,
    /// CPU limit reached
    Timeout,
    /// a number or a repetition count exceeded what we represent (never silently wrapped)
    Overflow,
}

pub type R<T> = Result<T, Stop>;

#[inline]
pub fn some<T>(o: Option<T>) -> R<T> {
    o.ok_or(Stop::Fail)
}

/// Catch only `Fail` (for `|||` and first-success searches); Timeout/Overflow propagate.
#[inline]
pub fn alt<T>(r: R<T>) -> R<Option<T>> {
    match r {
        Ok(v) => Ok(Some(v)),
        Err(Stop::Fail) => Ok(None),
        Err(e) => Err(e),
    }
}

// ---------------------------------------------------------------------------------------------
// N (binary naturals) as checked u64.
// ---------------------------------------------------------------------------------------------

#[inline]
pub fn nadd(a: u64, b: u64) -> R<u64> {
    a.checked_add(b).ok_or(Stop::Overflow)
}
#[inline]
pub fn nmul(a: u64, b: u64) -> R<u64> {
    a.checked_mul(b).ok_or(Stop::Overflow)
}
/// N.sub saturates at 0
#[inline]
pub fn nsub(a: u64, b: u64) -> u64 {
    a.saturating_sub(b)
}

/// Upper bound for any Peano-nat conversion of a count (`N.to_nat`, `Z.to_nat`) and for the total size of
/// lists built by repetition. Beyond this the OCaml extraction would run out of time/memory anyway.
pub const NAT_CAP: u64 = 1 << 26;

#[inline]
pub fn to_nat(n: u64) -> R<usize> {
    if n > NAT_CAP {
        Err(Stop::Overflow)
    } else {
        Ok(n as usize)
    }
}

// ---------------------------------------------------------------------------------------------
// CPU time and the per-attempt limit (user time, like ITIMER_VIRTUAL).
// ---------------------------------------------------------------------------------------------

#[repr(C)]
struct Timeval {
    tv_sec: i64,
    tv_usec: i64,
}
#[repr(C)]
struct Rusage {
    ru_utime: Timeval,
    ru_stime: Timeval,
    rest: [i64; 14],
}
extern "C" {
    fn getrusage(who: i32, usage: *mut Rusage) -> i32;
}

/// (user, system) CPU seconds of the process
pub fn cpu_times() -> (f64, f64) {
    let mut r = Rusage {
        ru_utime: Timeval { tv_sec: 0, tv_usec: 0 },
        ru_stime: Timeval { tv_sec: 0, tv_usec: 0 },
        rest: [0; 14],
    };
    unsafe {
        getrusage(0, &mut r);
    }
    (
        r.ru_utime.tv_sec as f64 + r.ru_utime.tv_usec as f64 * 1e-6,
        r.ru_stime.tv_sec as f64 + r.ru_stime.tv_usec as f64 * 1e-6,
    )
}

/// utime + stime, as `Unix.times` in main.ml
pub fn cpu() -> f64 {
    let (u, s) = cpu_times();
    u + s
}

thread_local! {
    static TICKS: Cell<u64> = const { Cell::new(0) };
    static DEADLINE: Cell<f64> = const { Cell::new(f64::INFINITY) };
    static FUEL_OUT: Cell<bool> = const { Cell::new(false) };
}

/// Phase A ran out of fuel (Coq: run0 = Some (None, empty state), so the decision fails in find_loop2).
/// Set by run0 (both implementations); only used for the oracle stage name.
pub fn set_fuel_out(b: bool) {
    FUEL_OUT.with(|c| c.set(b));
}
pub fn fuel_out() -> bool {
    FUEL_OUT.with(|c| c.get())
}

/// Phase-A arena cap (bytes in the rule arena + info arena), checked before each main-loop iteration of the
/// fast run0. Offsets and lengths there are u32: one iteration does at most one add_rule, which appends at most
/// 4x (arena) + 2x (info arena) of the current total, so the total stays below 7 * 2^29 < 2^32 and no u32
/// offset, length or rule id can wrap. It is also the memory budget of phase A: an attempt that reaches it
/// ends as Overflow (printed as TIMEOUT, with a `# Overflow` line on stderr).
pub const ARENA_CAP: usize = 1 << 29;

/// Set the user-time deadline (absolute user CPU seconds); `INFINITY` = no limit.
pub fn set_deadline(d: f64) {
    DEADLINE.with(|c| c.set(d));
    TICKS.with(|c| c.set(0));
}

/// Count `n` units of work; every ~2^14 units the user CPU time is compared with the deadline.
#[inline]
pub fn tick(n: u64) -> R<()> {
    TICKS.with(|c| {
        let t = c.get() + n;
        if t >= (1 << 14) {
            c.set(0);
            let d = DEADLINE.with(|d| d.get());
            if d.is_finite() && cpu_times().0 >= d {
                return Err(Stop::Timeout);
            }
        } else {
            c.set(t);
        }
        Ok(())
    })
}

// ---------------------------------------------------------------------------------------------
// Fast non-cryptographic hashing (only bucket choice; every map compares keys in full).
// ---------------------------------------------------------------------------------------------

#[derive(Default, Clone, Copy)]
pub struct FxHasher {
    h: u64,
}
const SEED: u64 = 0x51_7c_c1_b7_27_22_0a_95;
impl FxHasher {
    #[inline]
    fn add(&mut self, w: u64) {
        self.h = (self.h.rotate_left(5) ^ w).wrapping_mul(SEED);
    }
}
impl std::hash::Hasher for FxHasher {
    #[inline]
    fn write(&mut self, bytes: &[u8]) {
        let mut c = bytes.chunks_exact(8);
        for w in &mut c {
            self.add(u64::from_le_bytes(w.try_into().unwrap()));
        }
        let r = c.remainder();
        if !r.is_empty() {
            let mut b = [0u8; 8];
            b[..r.len()].copy_from_slice(r);
            self.add(u64::from_le_bytes(b) ^ ((r.len() as u64) << 59));
        }
    }
    #[inline]
    fn write_u8(&mut self, i: u8) {
        self.add(i as u64);
    }
    #[inline]
    fn write_u32(&mut self, i: u32) {
        self.add(i as u64);
    }
    #[inline]
    fn write_u64(&mut self, i: u64) {
        self.add(i);
    }
    #[inline]
    fn write_usize(&mut self, i: usize) {
        self.add(i as u64);
    }
    #[inline]
    fn finish(&self) -> u64 {
        self.h
    }
}
pub type FxBuild = std::hash::BuildHasherDefault<FxHasher>;
pub type FxMap<K, V> = std::collections::HashMap<K, V, FxBuild>;

/// Hasher for keys that already are 64-bit hashes.
#[derive(Default, Clone, Copy)]
pub struct IdHasher {
    h: u64,
}
impl std::hash::Hasher for IdHasher {
    fn write(&mut self, _bytes: &[u8]) {
        unreachable!()
    }
    #[inline]
    fn write_u64(&mut self, i: u64) {
        self.h = i;
    }
    #[inline]
    fn finish(&self) -> u64 {
        self.h
    }
}
pub type IdBuild = std::hash::BuildHasherDefault<IdHasher>;
