//! Bouncers decider, ported from busycoq/beaver/src/decider/bouncers.rs
//! (meithecatte, upstream commit 608ee6cb, identical on meithecatte/master).
//!
//! Port changes (algorithm unchanged):
//!  - 7 states (see turing.rs);
//!  - `SPACE_LIMIT` / `TIME_LIMIT` are runtime parameters (`Params`), the
//!    record-detection tape buffer is heap-allocated;
//!  - the symbolic cycle simulation has its own step budget `cycle_limit`
//!    (upstream used `TIME_LIMIT` for both; set them equal to reproduce it);
//!  - counters are u64 / usize instead of u16 / u32 (no truncation);
//!  - certificate fields are public, plus search metadata (`Stats`);
//!  - binrw serialisation, the `Decider` impl and the `bouncers-dp` variant
//!    of `split_tapes` are dropped.
use crate::turing::{Command, Configuration, Dir, Sym, State, TM, NUM_STATES};
use itertools::Itertools;
use bumpalo::Bump;
use std::fmt;

#[derive(Clone, Copy, Debug)]
pub struct Params {
    /// Tape buffer size for the concrete record-detection run
    /// (upstream `SPACE_LIMIT` = 1024; the head starts in the middle).
    pub space_limit: usize,
    /// Base steps of the concrete run (upstream `TIME_LIMIT` = 250000).
    pub time_limit: u64,
    /// Base-step budget of one symbolic cycle check
    /// (upstream: also `TIME_LIMIT`).
    pub cycle_limit: u64,
    /// Maximum number of progression candidates to try (0 = unlimited,
    /// upstream behaviour).
    pub max_candidates: usize,
    /// [extension] which record triple of a progression to split:
    /// upstream uses only the first one.
    pub triples: Triples,
    /// [extension] tape-splitting algorithm (upstream default: greedy).
    pub split: SplitAlgo,
    /// [extension] if > 0, the symbolic cycle budget of a candidate is
    /// min(cycle_limit, cycle_factor * (t2 - t1) + 1000), where t1, t2 are the
    /// step counts of the 2nd and 3rd record of the triple (a genuine cycle
    /// takes exactly t2 - t1 base steps). 0 = upstream behaviour.
    pub cycle_factor: f64,
    /// [extension] cap on the total bytes of stored record tapes
    /// (records cost O(span^2) memory); 0 = no cap (upstream).
    /// Exceeding it ends the concrete run with `FailReason::RecordMemory`.
    pub max_record_bytes: usize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Triples {
    /// upstream: records i, i+k, i+2k (start of the progression)
    First,
    /// last three records of the progression
    Last,
    /// first, then last
    FirstLast,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SplitAlgo {
    /// upstream default (non-`bouncers-dp`) greedy split
    Greedy,
    /// upstream `bouncers-dp` dynamic programming split (iterative port)
    Dp,
    /// greedy, then DP if greedy fails or its cycle check fails
    Both,
}

impl Params {
    pub const UPSTREAM: Params = Params {
        space_limit: 1024,
        time_limit: 250_000,
        cycle_limit: 250_000,
        max_candidates: 0,
        triples: Triples::First,
        split: SplitAlgo::Greedy,
        cycle_factor: 0.0,
        max_record_bytes: 0,
    };
}

/// Certificate; the fields map 1:1 to the arguments of Coq's
/// `verify_bouncer tm d n0 n1 split shifts` (busycoq/verify/Bouncers.v):
///   d = dir, n0 = run_steps, n1 = cycle_steps,
///   split = tape_split : list (nat * nat), shifts = shift_rules : list (nat * nat)
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Cert {
    /// Direction in which the head is pointing at `C(n)`
    pub dir: Dir,
    /// Steps taken before reaching `C(1)`
    pub run_steps: u64,
    /// Number of macro-steps taken to complete the cycle
    pub cycle_steps: u64,
    /// Tuples of `(wall length, repeater length)`.
    /// Remainder gets turned into a wall.
    pub tape_split: Vec<(usize, usize)>,
    /// List of shift rules applied during the cycle, in order.
    pub shift_rules: Vec<ShiftRule>,
    /// Metadata (not part of the Coq certificate).
    pub meta: CertMeta,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ShiftRule {
    pub tail_len: usize,
    pub steps_taken: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Default)]
pub struct CertMeta {
    /// State at `C(1)`
    pub state: Option<State>,
    /// Record-index period of the progression
    pub period: usize,
    /// Index (within the progression) of the first record of the triple used
    pub triple_offset: usize,
    /// Split algorithm that produced the certificate ("greedy" / "dp")
    pub split_algo: &'static str,
    /// Base steps taken by the symbolic cycle
    pub cycle_base_steps: u64,
    /// Length of the record tape at `C(1)`
    pub tape_len: usize,
}

#[derive(Clone, Debug, Default)]
pub struct Stats {
    pub records: usize,
    pub sim_steps: u64,
    pub candidates: usize,
    pub split_ok: usize,
}

pub fn decide_bouncer(tm: &TM, params: &Params) -> (Result<Cert, FailReason>, Stats) {
    let mut stats = Stats::default();
    let mut detector = RecordDetect::new(tm, params.space_limit, params.time_limit);

    let mut records = vec![];
    let mut record_bytes = 0usize;
    let reason = loop {
        match detector.next_record() {
            Ok(record) => {
                record_bytes += record.len;
                records.push(record);
                if params.max_record_bytes != 0 && record_bytes > params.max_record_bytes {
                    break FailReason::RecordMemory;
                }
            }
            Err(reason) => break reason,
        }
    };
    stats.records = records.len();
    stats.sim_steps = detector.steps_taken;

    let mut shift_buf = vec![];
    let mut cyc_scratch = CycScratch::new();
    let mut lcp_index: Option<LcpIndex> = None;
    let mut greedy_calls = 0usize;

    if check_enum() {
        let a: Vec<_> = find_progressions(&records).collect();
        let b: Vec<_> = find_progressions_ref(&records).collect();
        assert_eq!(a, b, "find_progressions mismatch");
    }
    for (start, period, count) in find_progressions(&records) {
        if params.max_candidates != 0 && stats.candidates >= params.max_candidates {
            break;
        }
        stats.candidates += 1;
        let mut offsets = vec![];
        match params.triples {
            Triples::First => offsets.push(0),
            Triples::Last => offsets.push(count - 3),
            Triples::FirstLast => {
                offsets.push(0);
                if count > 3 {
                    offsets.push(count - 3);
                }
            }
        }
        for offset in offsets {
            let base = start + offset * period;
            let progression = [&records[base], &records[base + period], &records[base + 2 * period]];
            let algos: &[(&'static str, fn([&Record; 3]) -> Option<Vec<Segment<'_>>>)] = match params.split {
                SplitAlgo::Greedy => &[("greedy", split_tapes)],
                SplitAlgo::Dp => &[("dp", split_tapes_dp)],
                SplitAlgo::Both => &[("greedy", split_tapes), ("dp", split_tapes_dp)],
            };
            let mut prev: Option<Vec<Segment<'_>>> = None;
            for &(algo_name, algo) in algos {
                let sym = if algo_name == "greedy" {
                    greedy_calls += 1;
                    if lcp_index.is_none() && greedy_calls > LCP_INDEX_AFTER && !slow_split() {
                        lcp_index = Some(LcpIndex::new(&records));
                    }
                    let hint = lcp_index.as_ref().map_or((0, 0), |ix| ix.hint(base, period));
                    let r = split_tapes_hint(progression, hint);
                    if check_enum() {
                        assert_eq!(r, split_tapes(progression), "hinted split mismatch");
                    }
                    r
                } else {
                    algo(progression)
                };
                if debug() {
                    eprintln!("cand start={start} k={period} count={count} off={offset} state={} dir={} len0={} t1={} split={}",
                        progression[0].state, progression[0].dir, progression[0].len, progression[1].steps_taken,
                        match &sym { None => "FAIL".to_string(), Some(v) => v.iter().map(|x| x.to_string()).collect::<Vec<_>>().join(" ").chars().take(300).collect() });
                }
                let Some(symbolic) = sym else { continue };
                if prev.as_ref() == Some(&symbolic) {
                    continue;
                }
                stats.split_ok += 1;
                let limit = if params.cycle_factor > 0.0 {
                    let dt = progression[2].steps_taken - progression[1].steps_taken;
                    params.cycle_limit.min((params.cycle_factor * dt as f64) as u64 + 1000)
                } else {
                    params.cycle_limit
                };
                let res = check_cycle(tm, &symbolic, progression, limit, &mut shift_buf, &mut cyc_scratch, true);
                if check_enum() {
                    assert_eq!(res, check_cycle(tm, &symbolic, progression, limit, &mut shift_buf, &mut cyc_scratch, false), "cycle check mismatch");
                }
                if let Some(mut cert) = res {
                    cert.meta.period = period;
                    cert.meta.triple_offset = offset;
                    cert.meta.split_algo = algo_name;
                    return (Ok(cert), stats);
                }
                prev = Some(symbolic);
            }
        }
    }

    (Err(reason), stats)
}

fn check_enum() -> bool {
    use std::sync::OnceLock;
    static D: OnceLock<bool> = OnceLock::new();
    *D.get_or_init(|| std::env::var_os("BOUNCER7_CHECKENUM").is_some())
}

fn debug() -> bool {
    use std::sync::OnceLock;
    static D: OnceLock<bool> = OnceLock::new();
    *D.get_or_init(|| std::env::var_os("BOUNCER7_DEBUG").is_some())
}

/// Symbolically simulate one cycle from `C(1)` (upstream code, factored out).
fn check_cycle(
    tm: &TM,
    symbolic: &[Segment<'_>],
    progression: [&Record; 3],
    cycle_limit: u64,
    shift_buf: &mut Vec<Sym>,
    cyc_scratch: &mut CycScratch,
    fast: bool,
) -> Option<Cert> {
    if fast {
        if let Some(res) = check_cycle_bytes(tm, symbolic, progression, cycle_limit, cyc_scratch) {
            return res;
        }
    }
    let state = progression[1].state;
    let dir = progression[1].dir;
    SymbolicTM::with(tm, symbolic, state, dir, cycle_limit, |mut tm| {
        // `initial` is like `symbolic`, but aligned
        let initial = tm.tape.clone();
        let mut cycle_steps = 0;

        let found = loop {
            // [enum speed-up] run plain-symbol steps in a tight loop; it stops before any step
            // that needs the general code (Repeat segment, tape extension) and after any step
            // that ends in `state` on the `dir` edge, so the checks below happen at the same steps.
            if fast {
                match tm.sym_run(state, dir, &mut cycle_steps) {
                    SymRun::Err => break false,
                    SymRun::Check => {
                        if tm.is_special_case_of(initial.iter().copied()) {
                            break true;
                        }
                        continue;
                    }
                    SymRun::Slow => {}
                }
            }
            if tm.step(shift_buf).is_err() {
                break false;
            }
            cycle_steps += 1;

            if tm.state == state &&
                tm.is_on_edge(dir) &&
                tm.is_special_case_of(initial.iter().copied())
            {
                break true;
            }
        };
        if found {
                let tape_split = match dir {
                    Dir::L => describe_split(initial.iter().copied()),
                    Dir::R => describe_split(initial.iter().rev().copied()),
                };

                return Some(Cert {
                    run_steps: progression[1].steps_taken,
                    dir,
                    cycle_steps,
                    tape_split,
                    meta: CertMeta {
                        state: Some(state),
                        period: 0,
                        triple_offset: 0,
                        split_algo: "",
                        cycle_base_steps: tm.steps_taken,
                        tape_len: progression[1].len,
                    },
                    shift_rules: tm.shift_rules,
                });
        }

        None
    })
}

/// Generate the `tape_split` part of the certificate.
fn describe_split<'a>(
    tape: impl Iterator<Item = Segment<'a>>,
) -> Vec<(usize, usize)> {
    let mut split = vec![];
    let mut wall = 0;

    for segment in tape {
        match segment {
            Segment::Sym(_) => wall += 1,
            Segment::Repeat(seg) => {
                split.push((wall, seg.len()));
                wall = 0;
            }
        }
    }

    // anything leftover in wall is implicit

    split
}

/// Check whether `tape` is a special-case of `stencil`, assuming both
/// are left-aligned.
fn is_special_case_left<'a, 'b>(
    tape: impl Iterator<Item = Segment<'a>> + DoubleEndedIterator,
    stencil: impl Iterator<Item = Segment<'b>> + DoubleEndedIterator,
) -> bool {
    let mut tape = tape.rev().peekable();
    let mut stencil = stencil.rev().peekable();

    while let Some(seg) = tape.peek() {
        match seg {
            Segment::Repeat(_) => {
                if stencil.next() != tape.next() {
                    return false;
                }
            }
            Segment::Sym(_) => {
                match stencil.peek() {
                    None => return false,
                    Some(Segment::Sym(_)) => {
                        if tape.next() != stencil.next() {
                            return false;
                        }
                    }
                    Some(Segment::Repeat(seg)) => {
                        for s in seg.iter().copied().rev() {
                            if tape.next() != Some(Segment::Sym(s)) {
                                return false;
                            }
                        }
                    }
                }
            }
        }
    }

    stencil.next().is_none()
}

/// Check whether `tape` is a special-case of `stencil`, assuming both
/// are right-aligned.
fn is_special_case_right<'a, 'b>(
    tape: impl Iterator<Item = Segment<'a>>,
    stencil: impl Iterator<Item = Segment<'b>>,
) -> bool {
    let mut tape = tape.peekable();
    let mut stencil = stencil.peekable();

    while let Some(seg) = tape.peek() {
        match seg {
            Segment::Repeat(_) => {
                if stencil.next() != tape.next() {
                    return false;
                }
            }
            Segment::Sym(_) => {
                match stencil.peek() {
                    None => return false,
                    Some(Segment::Sym(_)) => {
                        if tape.next() != stencil.next() {
                            return false;
                        }
                    }
                    Some(Segment::Repeat(seg)) => {
                        for s in seg.iter().copied() {
                            if tape.next() != Some(Segment::Sym(s)) {
                                return false;
                            }
                        }
                    }
                }
            }
        }
    }

    stencil.next().is_none()
}

const TR_HALT: u8 = 0xff;
const TR_STATES: [State; 7] = [State::A, State::B, State::C, State::D, State::E, State::F, State::G];

/// flat transition table: index state << 2 | sym -> write | dir << 1 | next << 2, or TR_HALT
/// (256 entries so that any u8 index is in bounds)
fn flat_table(tm: &TM) -> [u8; 256] {
    let mut tr = [TR_HALT; 256];
    for (q, &qs) in TR_STATES.iter().enumerate() {
        for (y, ys) in [Sym::S0, Sym::S1].into_iter().enumerate() {
            if let Command::Step { write, dir, next } = tm.code[qs][ys] {
                tr[4 * q + y] = (write == Sym::S1) as u8 | ((dir == Dir::R) as u8) << 1 | (next as u8) << 2;
            }
        }
    }
    tr
}

enum SymRun {
    Slow,
    Err,
    Check,
}

/// [enum speed-up] Contiguous replacement for the `VecDeque` tape of `SymbolicTM`
/// (same element sequence and operations; free room is kept before the first element
/// so `push_front` is amortised O(1) and the tape is always one slice).
#[derive(Clone, Debug)]
struct Tape<T: Copy> {
    buf: Vec<T>,
    off: usize,
}

impl<T: Copy> Tape<T> {
    #[inline]
    fn len(&self) -> usize { self.buf.len() - self.off }
    #[inline]
    fn as_slice(&self) -> &[T] { &self.buf[self.off..] }
    #[inline]
    fn as_mut_slice(&mut self) -> &mut [T] { &mut self.buf[self.off..] }
    #[inline]
    fn iter(&self) -> std::slice::Iter<'_, T> { self.as_slice().iter() }
    fn range<R: std::ops::RangeBounds<usize>>(&self, r: R) -> std::slice::Iter<'_, T> {
        self.as_slice()[(r.start_bound().cloned(), r.end_bound().cloned())].iter()
    }
    fn range_mut<R: std::ops::RangeBounds<usize>>(&mut self, r: R) -> std::slice::IterMut<'_, T> {
        self.as_mut_slice()[(r.start_bound().cloned(), r.end_bound().cloned())].iter_mut()
    }
    fn push_back(&mut self, x: T) { self.buf.push(x); }
    fn push_front(&mut self, x: T) {
        if self.off == 0 {
            let len = self.len();
            let room = len.max(16);
            let mut nb = Vec::with_capacity(room + len + 16);
            nb.resize(room, x);
            nb.extend_from_slice(&self.buf);
            self.buf = nb;
            self.off = room;
        }
        self.off -= 1;
        self.buf[self.off] = x;
    }
}

impl<T: Copy> std::ops::Index<usize> for Tape<T> {
    type Output = T;
    #[inline]
    fn index(&self, i: usize) -> &T { &self.as_slice()[i] }
}

impl<T: Copy> std::ops::IndexMut<usize> for Tape<T> {
    #[inline]
    fn index_mut(&mut self, i: usize) -> &mut T { &mut self.as_mut_slice()[i] }
}

impl<T: Copy> FromIterator<T> for Tape<T> {
    fn from_iter<I: IntoIterator<Item = T>>(it: I) -> Self { Tape { buf: it.into_iter().collect(), off: 0 } }
}

#[derive(Debug)]
struct SymbolicTM<'a> {
    tm: &'a TM,
    bump: &'a Bump,
    tape: Tape<Segment<'a>>,
    state: State,
    dir: Dir,
    pos: usize,
    /// Number of base steps taken
    steps_taken: u64,
    /// Base-step budget
    cycle_limit: u64,
    /// Description of shift rules applied, in order
    shift_rules: Vec<ShiftRule>,
    /// [enum speed-up] `flat_table(tm)`
    tr: [u8; 256],
}

impl<'bump> SymbolicTM<'bump> {
    fn with<U>(
        tm: &TM,
        tape: &[Segment<'_>],
        state: State,
        dir: Dir,
        cycle_limit: u64,
        f: impl for<'a> FnOnce(SymbolicTM<'a>) -> U,
    ) -> U {
        let bump = Bump::new();
        let pos = match dir {
            Dir::L => 0,
            Dir::R => tape.len(),
        };

        let mut tm = SymbolicTM {
            tm,
            bump: &bump,
            tape: tape.iter().copied().collect(),
            state,
            dir,
            pos,
            steps_taken: 0,
            cycle_limit,
            shift_rules: vec![],
            tr: flat_table(tm),
        };

        tm.align();

        f(tm)
    }

    fn is_special_case_of<'a>(
        &self,
        stencil: impl Iterator<Item = Segment<'a>> + DoubleEndedIterator,
    ) -> bool {
        match self.dir {
            Dir::L => is_special_case_right(self.tape.iter().copied(), stencil),
            Dir::R => is_special_case_left(self.tape.iter().copied(), stencil),
        }
    }

    /// Returns `true` if we're currently pointing at a specific edge
    /// of the tape.
    fn is_on_edge(&self, dir: Dir) -> bool {
        if dir != self.dir {
            return false;
        }

        match dir {
            Dir::L => self.pos == 0,
            Dir::R => self.pos == self.tape.len(),
        }
    }

    /// Given a `Segment::Repeat` at index `i`, shift it left as far as possible.
    fn align_segment_left(&mut self, i: usize) {
        let Segment::Repeat(seg) = self.tape[i] else {
            panic!("align_segment_left: invalid index");
        };

        // [enum speed-up] direct slice scan (same count as the iterator chain below)
        let shift = if !seg.is_empty() {
            let t = self.tape.as_slice();
            let n = seg.len();
            let (mut j, mut c) = (n, 0);
            while c < i {
                if j == 0 { j = n; }
                j -= 1;
                if t[i - 1 - c] != Segment::Sym(seg[j]) { break; }
                c += 1;
            }
            c
        } else {
            self.tape.iter().copied()
                .take(i).rev()
                .zip(seg.iter().copied().rev().cycle())
                .take_while(|&(seg, s)| seg == Segment::Sym(s))
                .count()
        };

        if shift == 0 {
            return;
        }

        self.tape.as_mut_slice()[i - shift..=i].rotate_right(1);

        let seg = self.bump.alloc_slice_copy(seg);
        seg.rotate_right(shift % seg.len());

        self.tape[i - shift] = Segment::Repeat(seg);
    }

    /// Given a `Segment::Repeat` at index `i`, shift it right as far as possible.
    fn align_segment_right(&mut self, i: usize) {
        let Segment::Repeat(seg) = self.tape[i] else {
            panic!("align_segment_right: invalid index");
        };

        let shift = if !seg.is_empty() {
            let t = self.tape.as_slice();
            let n = seg.len();
            let (mut j, mut c) = (0, 0);
            while i + 1 + c < t.len() {
                if t[i + 1 + c] != Segment::Sym(seg[j]) { break; }
                j += 1;
                if j == n { j = 0; }
                c += 1;
            }
            c
        } else {
            self.tape.iter().copied()
                .skip(i + 1)
                .zip(seg.iter().copied().cycle())
                .take_while(|&(seg, s)| seg == Segment::Sym(s))
                .count()
        };

        if shift == 0 {
            return;
        }

        self.tape.as_mut_slice()[i..=i + shift].rotate_left(1);

        let seg = self.bump.alloc_slice_copy(seg);
        seg.rotate_left(shift % seg.len());

        self.tape[i + shift] = Segment::Repeat(seg);
    }

    fn align(&mut self) {
        for i in 0..self.pos {
            if let Segment::Repeat(_) = self.tape[i] {
                self.align_segment_left(i);
            }
        }

        for i in (self.pos..self.tape.len()).rev() {
            if let Segment::Repeat(_) = self.tape[i] {
                self.align_segment_right(i);
            }
        }
    }

    fn head_segment(&mut self) -> Segment<'_> {
        match self.dir {
            Dir::L => {
                if self.pos == 0 {
                    self.tape.push_front(Segment::Sym(Sym::S0));
                    self.pos = 1;
                }

                self.tape[self.pos - 1]
            }
            Dir::R => {
                if self.pos == self.tape.len() {
                    self.tape.push_back(Segment::Sym(Sym::S0));
                }

                self.tape[self.pos]
            }
        }
    }

    fn tape_pos(&self) -> usize {
        match self.dir {
            Dir::L => self.pos - 1,
            Dir::R => self.pos,
        }
    }

    fn write_head(&mut self, seg: Segment<'bump>) {
        let pos = self.tape_pos();
        self.tape[pos] = seg;
    }

    fn move_head(&mut self, dir: Dir) {
        if dir != self.dir {
            self.dir = dir;
        } else {
            match dir {
                Dir::L => self.pos -= 1,
                Dir::R => self.pos += 1,
            }
        }
    }

    /// [enum speed-up] Consecutive plain-symbol steps (exactly what `step` does for a
    /// `Segment::Sym` head segment), without tape extension.  Returns `Slow` before a step
    /// that `step` must do (Repeat segment or head at a tape end), `Err` where `step` fails,
    /// and `Check` after a step ending in state `st`, direction `d`, at the `d` edge.
    #[inline(never)]
    fn sym_run(&mut self, st: State, d: Dir, cycle_steps: &mut u64) -> SymRun {
        let tr = self.tr;
        let limit = self.cycle_limit;
        let a = self.tape.as_mut_slice();
        let len = a.len();
        // head cell index (wrapping: usize::MAX = left of cell 0); a step to direction R moves it
        // by +1 and to L by -1 whatever the facing direction (pos = idx + 1 when facing L, idx when facing R)
        let mut idx = match self.dir { Dir::L => self.pos.wrapping_sub(1), Dir::R => self.pos };
        let mut steps = self.steps_taken;
        let steps0 = steps;
        let mut e_last: u8 = (self.state as u8) << 2 | ((self.dir == Dir::R) as u8) << 1;
        let target = (st as u8) << 1 | (d == Dir::R) as u8;
        let edge = match d { Dir::L => usize::MAX, Dir::R => len };
        let res = loop {
            if idx >= len {
                break SymRun::Slow;
            }
            let cell = &mut a[idx];
            let Segment::Sym(sym) = *cell else { break SymRun::Slow };
            let e = tr[((e_last & 0xfc) | (sym == Sym::S1) as u8) as usize];
            if e == TR_HALT {
                steps += 1;
                break SymRun::Err;
            }
            steps += 1;
            if steps > limit {
                break SymRun::Err;
            }
            *cell = Segment::Sym(if e & 1 != 0 { Sym::S1 } else { Sym::S0 });
            idx = idx.wrapping_add(((e & 2) as usize).wrapping_sub(1));
            e_last = e;
            if (e >> 1) == target && idx == edge {
                break SymRun::Check;
            }
        };
        *cycle_steps += steps - steps0 - matches!(res, SymRun::Err) as u64;
        let dir = if e_last & 2 != 0 { Dir::R } else { Dir::L };
        self.dir = dir;
        self.pos = match dir { Dir::L => idx.wrapping_add(1), Dir::R => idx };
        self.state = TR_STATES[(e_last >> 2) as usize];
        self.steps_taken = steps;
        res
    }

    fn take_step(&mut self) -> Result<(), ()> {
        self.steps_taken += 1;

        if self.steps_taken > self.cycle_limit {
            return Err(());
        }

        Ok(())
    }

    fn step(&mut self, shift_buf: &mut Vec<Sym>) -> Result<(), ()> {
        let seg = self.head_segment();

        match seg {
            Segment::Sym(sym) => {
                self.take_step()?;
                match self.tm.code[self.state][sym] {
                    Command::Halt => return Err(()),
                    Command::Step { write, dir, next } => {
                        self.write_head(Segment::Sym(write));
                        self.move_head(dir);
                        self.state = next;
                    }
                }
            }
            Segment::Repeat(seg) => {
                let seg_len = seg.len();
                let (l, r) = self.shift_range();
                let mut config = self.slice_config(l, r, shift_buf);
                let initial_pos = config.pos;
                let mut leftmost = config.pos as isize;
                let mut rightmost = config.pos as isize;
                let mut steps_taken: u64 = 0;
                while let Ok(true) = config.step(self.tm) {
                    steps_taken += 1;
                    leftmost = leftmost.min(config.pos as isize);
                    rightmost = rightmost.max(config.pos as isize);
                    self.take_step()?;
                }

                if config.state != self.state {
                    return Err(());
                }

                let leftmost = leftmost as usize;
                let rightmost = rightmost as usize;

                let tail_len = match self.dir {
                    Dir::L => {
                        if config.pos != usize::MAX {
                            return Err(());
                        }

                        let tail_len = rightmost - initial_pos;
                        let tail = config.tape.iter().copied().take(tail_len)
                            .map(Segment::Sym);
                        if !self.tape.range(self.pos..self.pos + tail_len)
                                .copied()
                                .eq(tail.clone())
                        {
                            return Err(());
                        }

                        self.move_head(Dir::L);
                        self.tape.range_mut(self.pos..self.pos + tail_len)
                            .zip(tail).for_each(|(pos, sym)| *pos = sym);
                        let seg = &config.tape[tail_len..tail_len + seg_len];
                        let seg = self.bump.alloc_slice_copy(seg);
                        self.tape[self.pos + tail_len] = Segment::Repeat(seg);
                        self.align_segment_right(self.pos + tail_len);
                        tail_len
                    }
                    Dir::R => {
                        if config.pos != config.tape.len() {
                            return Err(());
                        }

                        let tail_len = initial_pos - leftmost;
                        let tail_pos = config.tape.len() - tail_len;
                        let tail = config.tape.iter().copied().skip(tail_pos)
                            .map(Segment::Sym);
                        if !self.tape.range(self.pos - tail_len..self.pos)
                            .copied()
                            .eq(tail.clone())
                        {
                            return Err(());
                        }

                        self.move_head(Dir::R);
                        self.tape.range_mut(self.pos - tail_len..self.pos)
                            .zip(tail).for_each(|(pos, sym)| *pos = sym);
                        let seg = &config.tape[tail_pos - seg_len..tail_pos];
                        let seg = self.bump.alloc_slice_copy(seg);
                        self.tape[self.pos - tail_len - 1] = Segment::Repeat(seg);
                        self.align_segment_left(self.pos - tail_len - 1);
                        tail_len
                    }
                };

                self.shift_rules.push(ShiftRule {
                    tail_len,
                    steps_taken,
                });
            }
        }

        Ok(())
    }

    /// Find the segment of the tape that can be used during a shift rule.
    fn shift_range(&self) -> (usize, usize) {
        match self.dir {
            Dir::L => {
                let pos = self.tape_pos();
                let tail = self.tape.range(pos + 1..)
                    .take_while(|seg| matches!(seg, Segment::Sym(_))).count();
                (pos, pos + tail + 1)
            }
            Dir::R => {
                let pos = self.tape_pos();
                let tail = self.tape.range(0..pos).rev()
                    .take_while(|seg| matches!(seg, Segment::Sym(_))).count();
                (pos - tail, pos + 1)
            }
        }
    }

    /// Return a `Configuration` matching `self.tape[l..r]`
    fn slice_config<'buf>(
        &mut self,
        l: usize,
        r: usize,
        buf: &'buf mut Vec<Sym>,
    ) -> Configuration<'buf> {
        buf.clear();
        assert!((l..=r).contains(&self.pos));

        let mut pos = None;

        for (i, seg) in (l..r).zip(self.tape.range(l..r)) {
            if i == self.pos {
                pos = Some(buf.len());
            }

            match *seg {
                Segment::Sym(sym) => {
                    buf.push(sym);
                }
                Segment::Repeat(seg) => {
                    buf.extend_from_slice(seg);
                }
            }
        }

        let pos = pos.unwrap_or(buf.len());
        let pos = match self.dir {
            Dir::L => pos - 1,
            Dir::R => pos,
        };

        Configuration {
            state: self.state,
            pos,
            tape: buf,
        }
    }
}

impl fmt::Display for SymbolicTM<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        for seg in self.tape.range(0..self.pos) {
            write!(f, "{seg} ")?;
        }

        let state = self.state.letter();

        match self.dir {
            Dir::L => write!(f, "<{state}")?,
            Dir::R => write!(f, "{state}>")?,
        }

        for seg in self.tape.range(self.pos..) {
            write!(f, " {seg}")?;
        }

        Ok(())
    }
}

// ---------------------------------------------------------------------------------------------
// [cycstep] Byte-tape symbolic cycle check (`check_cycle_bytes`).
//
// The same algorithm and the same sequence of tape operations as `SymbolicTM` + `check_cycle`
// (which stay as the reference: used with BOUNCER7_CHECKENUM, and for splits with more than
// BT_MAX_REPS repeaters or an empty repeater), with the tape stored as one byte per segment:
// 0 / 1 = `Segment::Sym(S0 / S1)`, k + 2 = `Segment::Repeat(reps[k])`.
// Repeaters never pass each other, and a shift rule or an alignment replaces a repeater by one
// with the same length elsewhere in the adjacent plain run, so the k-th repeater of the tape is
// always the k-th repeater of the split and its contents are updated in place in slot k (the
// reference allocates a fresh copy in the bump arena; the old contents are never used again,
// `initial` is a separate copy here).
// Plain steps (`sym_run`) use 8-cell macro steps (lazy table as in `RecordDetect`, per machine)
// in windows of 8 plain cells that lie inside the tape; a macro step is taken only while
// steps + MACRO_CAP <= cycle_limit, and its exit is the only step of it that can end on a tape
// edge, so limit errors, edge checks and step counts are those of the single-step loop.

/// Largest number of repeaters handled by the byte tape (codes 2..=255).
const BT_MAX_REPS: usize = 254;

/// Per-machine scratch of the byte-tape cycle check.
struct CycScratch {
    /// macro table, index state << 11 | window << 3 | head (see `cyc_macro_entry`); 1 << 14
    /// entries so that any index (e & E_IDX_MASK) | w << 3 is in bounds
    mt: Box<[u32; 1 << 14]>,
    /// shift-rule slice buffer
    buf: Vec<u8>,
}

impl CycScratch {
    fn new() -> Self {
        CycScratch { mt: vec![0u32; 1 << 14].into_boxed_slice().try_into().unwrap(), buf: vec![] }
    }
}

/// byte i of UNPACK8[w] = bit i of w
static UNPACK8: [u64; 256] = {
    let mut t = [0u64; 256];
    let mut w = 0;
    while w < 256 {
        let mut i = 0;
        while i < 8 {
            t[w] |= (((w >> i) & 1) as u64) << (8 * i);
            i += 1;
        }
        w += 1;
    }
    t
};

/// 8 plain cells (bytes 0/1) -> bit i = byte i
#[inline(always)]
fn pack8(x: u64) -> usize {
    (x.wrapping_mul(0x0102_0408_1020_4080) >> 56) as usize
}

/// Macro table entry for the byte tape (same scheme as `RecordDetect::macro_entry`):
/// 0 = not computed, 1 = invalid (halts in the window or stays more than MACRO_CAP steps),
/// otherwise h' (0-2) | min head (3-5) | max head (6-8) | st' << 11 | w' << 14 | exitR << 22
/// | n << 23, where min/max head are over the head positions inside the window (incl. the start).
#[cold]
#[inline(never)]
fn cyc_macro_entry(tr: &[u8; 256], st0: u32, w0: u32, h0: u32) -> u32 {
    let (mut st, mut w, mut h, mut n) = (st0, w0, h0 as i32, 0u32);
    let (mut lo, mut hi) = (h0, h0);
    loop {
        let c = tr[((st << 2) | ((w >> h) & 1)) as usize];
        if c == TR_HALT {
            return 1;
        }
        w = (w & !(1u32 << h)) | (((c & 1) as u32) << h);
        h += if c & 2 != 0 { 1 } else { -1 };
        st = (c >> 2) as u32;
        n += 1;
        if !(0..=7).contains(&h) {
            let exit_r = h > 7;
            let h_next = if exit_r { 0 } else { 7 };
            return h_next | (lo << 3) | (hi << 6) | (st << 11) | (w << 14) | ((exit_r as u32) << 22) | (n << 23);
        }
        lo = lo.min(h as u32);
        hi = hi.max(h as u32);
        if n >= MACRO_CAP {
            return 1;
        }
    }
}

/// `&[u8]` holding only 0 / 1 as `&[Sym]`
#[inline]
fn as_syms(v: &[u8]) -> &[Sym] {
    debug_assert!(v.iter().all(|&b| b < 2));
    // SAFETY: `Sym` is `repr(u8)` with S0 = 0, S1 = 1, and all bytes are 0 or 1.
    unsafe { &*(v as *const [u8] as *const [Sym]) }
}

/// the byte tape as `Segment`s
fn bt_segments<'s>(t: &'s [u8], reps: &'s [Vec<u8>]) -> impl DoubleEndedIterator<Item = Segment<'s>> + 's {
    t.iter().map(move |&b| match b {
        0 => Segment::Sym(Sym::S0),
        1 => Segment::Sym(Sym::S1),
        c => Segment::Repeat(as_syms(&reps[(c - 2) as usize])),
    })
}

const HI7: u64 = 0xfefe_fefe_fefe_fefe;

#[inline(always)]
fn ld8(v: &[u8], i: usize) -> u64 {
    u64::from_le_bytes(v[i..i + 8].try_into().unwrap())
}

/// number of plain cells (bytes < 2) in t[from..] before the first repeater
#[inline]
fn bt_plain_fwd(t: &[u8], from: usize) -> usize {
    let mut k = from;
    while k + 8 <= t.len() {
        let x = ld8(t, k) & HI7;
        if x != 0 {
            return k - from + (x.trailing_zeros() / 8) as usize;
        }
        k += 8;
    }
    while k < t.len() && t[k] < 2 {
        k += 1;
    }
    k - from
}

/// number of plain cells (bytes < 2) in t[..to] after the last repeater
#[inline]
fn bt_plain_bwd(t: &[u8], to: usize) -> usize {
    let mut k = to;
    while k >= 8 {
        let x = ld8(t, k - 8) & HI7;
        if x != 0 {
            return to - k + (x.leading_zeros() / 8) as usize;
        }
        k -= 8;
    }
    while k > 0 && t[k - 1] < 2 {
        k -= 1;
    }
    to - k
}

/// ext[k] = seg[k % n] for k < n + 8
#[inline]
fn bt_ext(seg: &[u8], ext: &mut Vec<u8>) {
    ext.clear();
    let n = seg.len();
    while ext.len() < n + 8 {
        let m = (n + 8 - ext.len()).min(n);
        ext.extend_from_slice(&seg[..m]);
    }
}

/// `SymbolicTM::align_segment_left` on the byte tape (repeater code at `i`)
fn bt_align_left(t: &mut [u8], reps: &mut [Vec<u8>], ext: &mut Vec<u8>, i: usize) {
    let c = t[i];
    let seg = &mut reps[(c - 2) as usize];
    let n = seg.len();
    // cnt = number of c < i with t[i - 1 - c] == seg[(n - 1 - c) mod n] (prefix), 8 cells at a time:
    // t[i - cnt - 8 .. i - cnt] against ext[s .. s + 8], s = (n - 8 - cnt) mod n
    let mut cnt = 0;
    let mut done = false;
    if i >= 8 {
        bt_ext(seg, ext);
        let step8 = 8 % n;
        let mut s = (n - step8) % n;
        while cnt + 8 <= i {
            let d = ld8(t, i - cnt - 8) ^ ld8(ext, s);
            if d != 0 {
                cnt += (d.leading_zeros() / 8) as usize;
                done = true;
                break;
            }
            cnt += 8;
            if s < step8 { s += n; }
            s -= step8;
        }
    }
    if !done {
        let mut j = n - cnt % n;
        while cnt < i {
            if j == 0 { j = n; }
            j -= 1;
            if t[i - 1 - cnt] != seg[j] { break; }
            cnt += 1;
        }
    }
    if cnt == 0 {
        return;
    }
    t.copy_within(i - cnt..i, i - cnt + 1);
    t[i - cnt] = c;
    seg.rotate_right(cnt % n);
}

/// `SymbolicTM::align_segment_right` on the byte tape (repeater code at `i`)
fn bt_align_right(t: &mut [u8], reps: &mut [Vec<u8>], ext: &mut Vec<u8>, i: usize) {
    let c = t[i];
    let seg = &mut reps[(c - 2) as usize];
    let n = seg.len();
    // cnt = number of c with t[i + 1 + c] == seg[c mod n] (prefix), 8 cells at a time
    let mut cnt = 0;
    let mut done = false;
    if i + 9 <= t.len() {
        bt_ext(seg, ext);
        let step8 = 8 % n;
        let mut ph = 0;
        while i + 1 + cnt + 8 <= t.len() {
            let d = ld8(t, i + 1 + cnt) ^ ld8(ext, ph);
            if d != 0 {
                cnt += (d.trailing_zeros() / 8) as usize;
                done = true;
                break;
            }
            cnt += 8;
            ph += step8;
            if ph >= n { ph -= n; }
        }
    }
    if !done {
        let mut j = cnt % n;
        while i + 1 + cnt < t.len() {
            if t[i + 1 + cnt] != seg[j] { break; }
            j += 1;
            if j == n { j = 0; }
            cnt += 1;
        }
    }
    if cnt == 0 {
        return;
    }
    t.copy_within(i + 1..i + 1 + cnt, i);
    t[i + cnt] = c;
    seg.rotate_left(cnt % n);
}

/// `is_special_case_right(tape, stencil)` (both read front to back) on byte tapes
fn bt_special_right(t: &[u8], reps: &[Vec<u8>], s: &[u8], sreps: &[Vec<u8>]) -> bool {
    let (mut ti, mut si) = (0, 0);
    while ti < t.len() {
        // equal plain cells, 8 at a time
        while ti + 8 <= t.len() && si + 8 <= s.len() {
            let (x, y) = (ld8(t, ti), ld8(s, si));
            let m = (x ^ y) | ((x | y) & HI7);
            if m != 0 {
                let k = (m.trailing_zeros() / 8) as usize;
                ti += k;
                si += k;
                break;
            }
            ti += 8;
            si += 8;
        }
        if ti >= t.len() {
            break;
        }
        let x = t[ti];
        let Some(&y) = s.get(si) else { return false };
        if x >= 2 {
            if y < 2 || reps[(x - 2) as usize] != sreps[(y - 2) as usize] {
                return false;
            }
            ti += 1;
            si += 1;
        } else if y < 2 {
            if x != y {
                return false;
            }
            ti += 1;
            si += 1;
        } else {
            // stencil repeater: the tape continues with a copy of it (stencil not advanced)
            for &v in &sreps[(y - 2) as usize] {
                if t.get(ti) != Some(&v) {
                    return false;
                }
                ti += 1;
            }
        }
    }
    si == s.len()
}

/// `is_special_case_left(tape, stencil)` (both read back to front) on byte tapes
fn bt_special_left(t: &[u8], reps: &[Vec<u8>], s: &[u8], sreps: &[Vec<u8>]) -> bool {
    let (mut ti, mut si) = (t.len(), s.len());
    while ti > 0 {
        while ti >= 8 && si >= 8 {
            let (x, y) = (ld8(t, ti - 8), ld8(s, si - 8));
            let m = (x ^ y) | ((x | y) & HI7);
            if m != 0 {
                let k = (m.leading_zeros() / 8) as usize;
                ti -= k;
                si -= k;
                break;
            }
            ti -= 8;
            si -= 8;
        }
        if ti == 0 {
            break;
        }
        let x = t[ti - 1];
        if si == 0 {
            return false;
        }
        let y = s[si - 1];
        if x >= 2 {
            if y < 2 || reps[(x - 2) as usize] != sreps[(y - 2) as usize] {
                return false;
            }
            ti -= 1;
            si -= 1;
        } else if y < 2 {
            if x != y {
                return false;
            }
            ti -= 1;
            si -= 1;
        } else {
            for &v in sreps[(y - 2) as usize].iter().rev() {
                if ti == 0 || t[ti - 1] != v {
                    return false;
                }
                ti -= 1;
            }
        }
    }
    si == 0
}

/// Run the TM on the plain slice `buf` from `start` (`Configuration::step` loop of the shift
/// rule) with at most `budget` steps. Returns Err if a step beyond the budget would be taken,
/// else (steps, state, final pos (wrapping), extreme in-range head position: the max if `HI`,
/// else the min; the start counts). Macro steps while steps + MACRO_CAP <= budget.
#[inline(never)]
fn bt_run_slice<const HI: bool>(tr: &[u8; 256], mt: &mut [u32; 1 << 14], buf: &mut [u8], st: u8, start: usize,
    budget: u64) -> Result<(u64, u8, usize, usize), ()>
{
    let len = buf.len();
    let (mut pos, mut st, mut m) = (start, st, 0u64);
    let mut ext = start;
    let fast_lim = budget.checked_sub(MACRO_CAP as u64).map_or(0, |x| x + 1);
    'run: loop {
        if m < fast_lim {
            let (ch, _) = buf.as_chunks_mut::<8>();
            let nwin = ch.len();
            let mut b = pos >> 3;
            if b < nwin {
                let mut xi = (st as u32) << 11 | (pos & 7) as u32;
                let m0 = m;
                loop {
                    let x = u64::from_le_bytes(ch[b]);
                    let i = ((xi & E_IDX_MASK) | (pack8(x) as u32) << 3) as usize;
                    let mut e = mt[i];
                    if e < E_VALID_MIN {
                        if e != 0 {
                            break;
                        }
                        e = cyc_macro_entry(tr, (xi >> 11) & 7, pack8(x) as u32, xi & 7);
                        mt[i] = e;
                        if e < E_VALID_MIN {
                            break;
                        }
                    }
                    ch[b] = UNPACK8[((e >> 14) & 0xff) as usize].to_le_bytes();
                    m += (e >> 23) as u64;
                    if HI {
                        ext = ext.max(8 * b + ((e >> 6) & 7) as usize);
                    } else {
                        ext = ext.min(8 * b + ((e >> 3) & 7) as usize);
                    }
                    xi = e;
                    b = if e & (1 << 22) != 0 { b + 1 } else { b.wrapping_sub(1) };
                    if m >= fast_lim || b >= nwin {
                        break;
                    }
                }
                if m != m0 {
                    pos = (b << 3).wrapping_add((xi & 7) as usize);
                    st = ((xi >> 11) & 7) as u8;
                    if pos < len {
                        ext = if HI { ext.max(pos) } else { ext.min(pos) };
                    }
                }
            }
        }
        let wb = pos | 7;
        loop {
            if pos >= len {
                break 'run;
            }
            let e = tr[((st << 2) | buf[pos]) as usize];
            if e == TR_HALT {
                break 'run;
            }
            if m == budget {
                return Err(());
            }
            m += 1;
            buf[pos] = e & 1;
            pos = pos.wrapping_add(((e & 2) as usize).wrapping_sub(1));
            st = e >> 2;
            if pos < len {
                ext = if HI { ext.max(pos) } else { ext.min(pos) };
            }
            if pos | 7 != wb {
                break;
            }
        }
    }
    Ok((m, st, pos, ext))
}

struct ByteSymTM {
    /// byte tape (0/1 plain symbol, k + 2 = repeater k)
    t: Tape<u8>,
    /// repeater contents (bytes 0/1), slot k = k-th repeater of the tape
    reps: Vec<Vec<u8>>,
    state: State,
    dir: Dir,
    pos: usize,
    steps_taken: u64,
    cycle_limit: u64,
    shift_rules: Vec<ShiftRule>,
    tr: [u8; 256],
    /// scratch for the alignment scans
    ext: Vec<u8>,
}

impl ByteSymTM {
    /// None if the split has more than BT_MAX_REPS repeaters or an empty one.
    #[inline(never)]
    fn new(tm: &TM, tape: &[Segment<'_>], state: State, dir: Dir, cycle_limit: u64) -> Option<Self> {
        let mut reps: Vec<Vec<u8>> = vec![];
        let mut t = Vec::with_capacity(tape.len());
        for seg in tape {
            match *seg {
                Segment::Sym(s) => t.push(s as u8),
                Segment::Repeat(r) => {
                    if r.is_empty() || reps.len() >= BT_MAX_REPS {
                        return None;
                    }
                    t.push(reps.len() as u8 + 2);
                    reps.push(r.iter().map(|&s| s as u8).collect());
                }
            }
        }
        let pos = match dir {
            Dir::L => 0,
            Dir::R => t.len(),
        };
        let mut b = ByteSymTM {
            t: Tape { buf: t, off: 0 },
            reps,
            state,
            dir,
            pos,
            steps_taken: 0,
            cycle_limit,
            shift_rules: vec![],
            tr: flat_table(tm),
            ext: vec![],
        };
        b.align();
        Some(b)
    }

    fn align(&mut self) {
        for i in 0..self.pos {
            if self.t[i] >= 2 {
                bt_align_left(self.t.as_mut_slice(), &mut self.reps, &mut self.ext, i);
            }
        }
        for i in (self.pos..self.t.len()).rev() {
            if self.t[i] >= 2 {
                bt_align_right(self.t.as_mut_slice(), &mut self.reps, &mut self.ext, i);
            }
        }
    }

    #[inline(never)]
    fn is_special_case_of(&self, init_t: &[u8], init_reps: &[Vec<u8>]) -> bool {
        let r = match self.dir {
            Dir::L => bt_special_right(self.t.as_slice(), &self.reps, init_t, init_reps),
            Dir::R => bt_special_left(self.t.as_slice(), &self.reps, init_t, init_reps),
        };
        if check_enum() {
            let tape = bt_segments(self.t.as_slice(), &self.reps);
            let stencil = bt_segments(init_t, init_reps);
            let r0 = match self.dir {
                Dir::L => is_special_case_right(tape, stencil),
                Dir::R => is_special_case_left(tape, stencil),
            };
            assert_eq!(r, r0, "bt_special mismatch");
        }
        r
    }

    fn is_on_edge(&self, dir: Dir) -> bool {
        if dir != self.dir {
            return false;
        }
        match dir {
            Dir::L => self.pos == 0,
            Dir::R => self.pos == self.t.len(),
        }
    }

    /// `SymbolicTM::sym_run` with 8-cell macro steps.
    fn sym_run(&mut self, st: State, d: Dir, cycle_steps: &mut u64, mt: &mut [u32; 1 << 14]) -> SymRun {
        let tr = &self.tr;
        let limit = self.cycle_limit;
        let a = self.t.as_mut_slice();
        let len = a.len();
        let mut idx = match self.dir { Dir::L => self.pos.wrapping_sub(1), Dir::R => self.pos };
        let mut steps = self.steps_taken;
        let steps0 = steps;
        let mut e_last: u8 = (self.state as u8) << 2 | ((self.dir == Dir::R) as u8) << 1;
        let target = (st as u8) << 1 | (d == Dir::R) as u8;
        let edge = match d { Dir::L => usize::MAX, Dir::R => len };
        // macro steps only while steps < fast_lim, i.e. steps + MACRO_CAP <= limit
        let fast_lim = limit.checked_sub(MACRO_CAP as u64).map_or(0, |x| x + 1);
        let res = 'run: loop {
            // macro steps over windows [8b, 8b + 8) inside the tape holding plain cells only; the
            // exit of a macro step is its only step that can end on a tape edge (outside the tape)
            if steps < fast_lim {
                let (ch, _) = a.as_chunks_mut::<8>();
                let nwin = ch.len();
                let mut b = idx >> 3;
                if b < nwin {
                    let mut xi = ((e_last >> 2) as u32) << 11 | (idx & 7) as u32;
                    let s0 = steps;
                    loop {
                        let x = u64::from_le_bytes(ch[b]);
                        if x & HI7 != 0 {
                            break;
                        }
                        let i = ((xi & E_IDX_MASK) | (pack8(x) as u32) << 3) as usize;
                        let mut e = mt[i];
                        if e < E_VALID_MIN {
                            if e != 0 {
                                break;
                            }
                            e = cyc_macro_entry(tr, (xi >> 11) & 7, pack8(x) as u32, xi & 7);
                            mt[i] = e;
                            if e < E_VALID_MIN {
                                break;
                            }
                        }
                        ch[b] = UNPACK8[((e >> 14) & 0xff) as usize].to_le_bytes();
                        steps += (e >> 23) as u64;
                        xi = e;
                        b = if e & (1 << 22) != 0 { b + 1 } else { b.wrapping_sub(1) };
                        if steps >= fast_lim || b >= nwin {
                            break;
                        }
                    }
                    if steps != s0 {
                        idx = (b << 3).wrapping_add((xi & 7) as usize);
                        e_last = (((xi >> 11) & 7) as u8) << 2 | (((xi >> 22) & 1) as u8) << 1;
                        if (e_last >> 1) == target && idx == edge {
                            break 'run SymRun::Check;
                        }
                    }
                }
            }
            // single steps (exactly `SymbolicTM::sym_run`) until the head leaves this window
            let wb = idx | 7;
            loop {
                if idx >= len {
                    break 'run SymRun::Slow;
                }
                let cell = &mut a[idx];
                if *cell >= 2 {
                    break 'run SymRun::Slow;
                }
                let e = tr[((e_last & 0xfc) | *cell) as usize];
                if e == TR_HALT {
                    steps += 1;
                    break 'run SymRun::Err;
                }
                steps += 1;
                if steps > limit {
                    break 'run SymRun::Err;
                }
                *cell = e & 1;
                idx = idx.wrapping_add(((e & 2) as usize).wrapping_sub(1));
                e_last = e;
                if (e >> 1) == target && idx == edge {
                    break 'run SymRun::Check;
                }
                if idx | 7 != wb {
                    break;
                }
            }
        };
        *cycle_steps += steps - steps0 - matches!(res, SymRun::Err) as u64;
        let dir = if e_last & 2 != 0 { Dir::R } else { Dir::L };
        self.dir = dir;
        self.pos = match dir { Dir::L => idx.wrapping_add(1), Dir::R => idx };
        self.state = TR_STATES[(e_last >> 2) as usize];
        self.steps_taken = steps;
        res
    }

    /// `SymbolicTM::step`
    #[inline(never)]
    fn step(&mut self, buf: &mut Vec<u8>, mt: &mut [u32; 1 << 14]) -> Result<(), ()> {
        // head_segment
        let p = match self.dir {
            Dir::L => {
                if self.pos == 0 {
                    self.t.push_front(0);
                    self.pos = 1;
                }
                self.pos - 1
            }
            Dir::R => {
                if self.pos == self.t.len() {
                    self.t.push_back(0);
                }
                self.pos
            }
        };
        let c = self.t[p];
        if c < 2 {
            // take_step
            self.steps_taken += 1;
            if self.steps_taken > self.cycle_limit {
                return Err(());
            }
            let e = self.tr[((self.state as u8) << 2 | c) as usize];
            if e == TR_HALT {
                return Err(());
            }
            self.t[p] = e & 1;
            let dir = if e & 2 != 0 { Dir::R } else { Dir::L };
            if dir != self.dir {
                self.dir = dir;
            } else {
                match dir {
                    Dir::L => self.pos -= 1,
                    Dir::R => self.pos += 1,
                }
            }
            self.state = TR_STATES[(e >> 2) as usize];
            return Ok(());
        }
        // shift rule
        let k = (c - 2) as usize;
        let n = self.reps[k].len();
        let budget = self.cycle_limit - self.steps_taken;
        let st0 = self.state as u8;
        let t = self.t.as_mut_slice();
        match self.dir {
            Dir::L => {
                let tail = bt_plain_fwd(t, p + 1);
                buf.clear();
                buf.extend_from_slice(&self.reps[k]);
                buf.extend_from_slice(&t[p + 1..p + 1 + tail]);
                let start = n - 1;
                let (m, st, cpos, hi) = bt_run_slice::<true>(&self.tr, mt, buf, st0, start, budget)?;
                if st != st0 || cpos != usize::MAX {
                    return Err(());
                }
                let tail_len = hi - start;
                if t[p + 1..p + 1 + tail_len] != buf[..tail_len] {
                    return Err(());
                }
                self.steps_taken += m;
                self.pos = p;
                t[p..p + tail_len].copy_from_slice(&buf[..tail_len]);
                self.reps[k].copy_from_slice(&buf[tail_len..tail_len + n]);
                t[p + tail_len] = c;
                bt_align_right(t, &mut self.reps, &mut self.ext, p + tail_len);
                self.shift_rules.push(ShiftRule { tail_len, steps_taken: m });
            }
            Dir::R => {
                let tail = bt_plain_bwd(t, p);
                buf.clear();
                buf.extend_from_slice(&t[p - tail..p]);
                buf.extend_from_slice(&self.reps[k]);
                let start = tail;
                let (m, st, cpos, lo) = bt_run_slice::<false>(&self.tr, mt, buf, st0, start, budget)?;
                if st != st0 || cpos != buf.len() {
                    return Err(());
                }
                let tail_len = start - lo;
                let tail_pos = buf.len() - tail_len;
                if t[p - tail_len..p] != buf[tail_pos..] {
                    return Err(());
                }
                self.steps_taken += m;
                self.pos = p + 1;
                t[p + 1 - tail_len..p + 1].copy_from_slice(&buf[tail_pos..]);
                self.reps[k].copy_from_slice(&buf[tail_pos - n..tail_pos]);
                t[p - tail_len] = c;
                bt_align_left(t, &mut self.reps, &mut self.ext, p - tail_len);
                self.shift_rules.push(ShiftRule { tail_len, steps_taken: m });
            }
        }
        Ok(())
    }
}

/// [cycstep] `check_cycle` on the byte tape; None if the split is not supported (see `ByteSymTM::new`).
fn check_cycle_bytes(
    tm: &TM,
    symbolic: &[Segment<'_>],
    progression: [&Record; 3],
    cycle_limit: u64,
    sc: &mut CycScratch,
) -> Option<Option<Cert>> {
    let state = progression[1].state;
    let dir = progression[1].dir;
    let mut b = ByteSymTM::new(tm, symbolic, state, dir, cycle_limit)?;
    let init_t = b.t.as_slice().to_vec();
    let init_reps = b.reps.clone();
    let mut cycle_steps = 0;
    let found = loop {
        match b.sym_run(state, dir, &mut cycle_steps, &mut sc.mt) {
            SymRun::Err => break false,
            SymRun::Check => {
                if b.is_special_case_of(&init_t, &init_reps) {
                    break true;
                }
                continue;
            }
            SymRun::Slow => {}
        }
        if b.step(&mut sc.buf, &mut sc.mt).is_err() {
            break false;
        }
        cycle_steps += 1;
        if b.state == state && b.is_on_edge(dir) && b.is_special_case_of(&init_t, &init_reps) {
            break true;
        }
    };
    if !found {
        return Some(None);
    }
    let initial = bt_segments(&init_t, &init_reps);
    let tape_split = match dir {
        Dir::L => describe_split(initial),
        Dir::R => describe_split(initial.rev()),
    };
    Some(Some(Cert {
        run_steps: progression[1].steps_taken,
        dir,
        cycle_steps,
        tape_split,
        meta: CertMeta {
            state: Some(state),
            period: 0,
            triple_offset: 0,
            split_algo: "",
            cycle_base_steps: b.steps_taken,
            tape_len: progression[1].len,
        },
        shift_rules: b.shift_rules,
    }))
}

/// Given a list of tape records achieved by the Turing machine, find sequences
/// that match the heuristic that:
///  - the tape lengths are in an arithmetic progression
///  - the step counts are in a quadratic progression
///  - the pattern extends until the end of the list of records
///
/// Port: yields `(start index, stride k, number of records in the progression)`
/// instead of the first three records.
fn find_progressions_ref(records: &[Record]) -> impl Iterator<Item=(usize, usize, usize)> + '_ {
    // The tape length grows by one with each entry in `records`, thus
    // we simply enumerate the sequences with constant distance in the record
    // array.
    (1..=records.len() / 3).flat_map(move |k| {
        (0..k).filter_map(move |mut i| {
            // Enumerate progressions starting at i mod k. Since we require that
            // it continues until the end of the data, at most one progression
            // will be returned for each (i, k) pair.

            // We need three data points to fit a quadratic progression
            // (which cannot fail), and then one more to confirm.
            while i + 3 * k < records.len() {
                let state = records[i].state;
                let dir = records[i].dir;

                let mut diffs = records.iter().skip(i)
                    .step_by(k)
                    .take_while(|record| {
                        record.state == state && record.dir == dir
                    })
                    .map(|record| record.steps_taken)
                    .tuple_windows()
                    .map(|(a, b)| b - a)
                    .tuple_windows()
                    .map(|(a, b)| b as i64 - a as i64);
                let Some(diff) = diffs.next() else {
                    // the (state, direction) pair changed too soon
                    i += k;
                    continue;
                };

                // Number of additional second-differences for which the pattern
                // continues.
                //
                // We consumed:
                // length + 1 second-differences in total
                // length + 2 first-differences
                // length + 3 records
                let length = diffs.take_while(|&d| d == diff).count();
                // The index that would be included if we wanted to extend
                // the progression.
                let next_index = i + (length + 3) * k;

                if length > 0 && next_index >= records.len() {
                    return Some((i, k, length + 3));
                } else {
                    // We allow for an overlap of two elements, since that is the
                    // maximum two different quadratic progressions can
                    // overlap by.
                    i += k * (length + 1);
                };
            }

            None
        })
    })
}

/// [enum speed-up] Same sequence as `find_progressions_ref` (same items, same
/// order: k ascending, then residue i mod k ascending), generated lazily.
///
/// (k, residue) yields iff the last four records of the residue class
/// (e-3k, e-2k, e-k, e; e = last index of the class) have the same
/// (state, dir) and equal second differences (necessary: a yielded
/// progression ends at e and has >= 4 records).  When it yields, its start is
/// the start s of the maximal progression ending at e (the forward scan's
/// visited points never jump over s: see gpu/proto/README.txt), so it is
/// found by extending backwards from e.  A 32-bit wrapping third-difference
/// prefilter (vectorised) selects the e's; each is then verified in u64.
/// BOUNCER7_CHECKENUM=1 asserts equality with the original scan.
struct Progressions {
    t: Vec<u64>,
    t32: Vec<u32>,
    key: Vec<u8>,
    k: usize,
    kmax: usize,
    es: Vec<usize>,
    hits: Vec<(usize, usize, usize)>,
    pos: usize,
}

fn find_progressions(records: &[Record]) -> Progressions {
    let t: Vec<u64> = records.iter().map(|r| r.steps_taken).collect();
    let t32: Vec<u32> = t.iter().map(|&x| x as u32).collect();
    let key: Vec<u8> = records.iter()
        .map(|r| (r.state as u8) << 1 | matches!(r.dir, Dir::R) as u8)
        .collect();
    Progressions { kmax: records.len() / 3, t, t32, key, k: 0, es: vec![], hits: vec![], pos: 0 }
}

#[inline(always)]
fn filter_body(t32: &[u32], key: &[u8], k: usize, a: usize, b: usize, out: &mut Vec<usize>) {
    if a >= b {
        return;
    }
    let n = b - a;
    let (x0, x1, x2, x3) = (&t32[a - 3 * k..b - 3 * k], &t32[a - 2 * k..b - 2 * k], &t32[a - k..b - k], &t32[a..b]);
    let (y0, y1, y2, y3) = (&key[a - 3 * k..b - 3 * k], &key[a - 2 * k..b - 2 * k], &key[a - k..b - k], &key[a..b]);
    const C: usize = 32;
    let mut c = 0;
    while c + C <= n {
        let mut acc = 0u32;
        for j in c..c + C {
            let d = x3[j].wrapping_sub(x2[j].wrapping_mul(3)).wrapping_add(x1[j].wrapping_mul(3)).wrapping_sub(x0[j]);
            let kd = ((y3[j] ^ y2[j]) | (y3[j] ^ y1[j]) | (y3[j] ^ y0[j])) as u32;
            acc |= ((d | kd) == 0) as u32;
        }
        if acc != 0 {
            for j in c..c + C {
                let d = x3[j].wrapping_sub(x2[j].wrapping_mul(3)).wrapping_add(x1[j].wrapping_mul(3)).wrapping_sub(x0[j]);
                let kd = ((y3[j] ^ y2[j]) | (y3[j] ^ y1[j]) | (y3[j] ^ y0[j])) as u32;
                if (d | kd) == 0 {
                    out.push(a + j);
                }
            }
        }
        c += C;
    }
    for j in c..n {
        let d = x3[j].wrapping_sub(x2[j].wrapping_mul(3)).wrapping_add(x1[j].wrapping_mul(3)).wrapping_sub(x0[j]);
        let kd = ((y3[j] ^ y2[j]) | (y3[j] ^ y1[j]) | (y3[j] ^ y0[j])) as u32;
        if (d | kd) == 0 {
            out.push(a + j);
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn filter_avx2(t32: &[u32], key: &[u8], k: usize, a: usize, b: usize, out: &mut Vec<usize>) {
    filter_body(t32, key, k, a, b, out)
}

fn filter_generic(t32: &[u32], key: &[u8], k: usize, a: usize, b: usize, out: &mut Vec<usize>) {
    filter_body(t32, key, k, a, b, out)
}

fn filter(t32: &[u32], key: &[u8], k: usize, a: usize, b: usize, out: &mut Vec<usize>) {
    #[cfg(target_arch = "x86_64")]
    {
        use std::sync::OnceLock;
        static AVX2: OnceLock<bool> = OnceLock::new();
        if *AVX2.get_or_init(|| std::arch::is_x86_feature_detected!("avx2")) {
            return unsafe { filter_avx2(t32, key, k, a, b, out) };
        }
    }
    filter_generic(t32, key, k, a, b, out)
}

impl Progressions {
    /// All items with stride k, in residue order, into `self.hits`.
    fn fill(&mut self, k: usize) {
        let n = self.t.len();
        let lo = (n - k).max(3 * k);
        // e0: the index in [n-k, n-1] with residue 0; residues increase from e0 to n-1, then from n-k to e0-1
        let e0 = (n - 1) - (n - 1) % k;
        self.es.clear();
        filter(&self.t32, &self.key, k, e0.max(lo), n, &mut self.es);
        filter(&self.t32, &self.key, k, lo, e0, &mut self.es);
        let (t, key) = (&self.t, &self.key);
        let sd = |x: usize| t[x + 2 * k].wrapping_sub(t[x + k]).wrapping_sub(t[x + k].wrapping_sub(t[x]));
        for &e in &self.es {
            let kk = key[e];
            if key[e - k] != kk || key[e - 2 * k] != kk || key[e - 3 * k] != kk {
                continue;
            }
            let d = sd(e - 2 * k);
            if sd(e - 3 * k) != d {
                continue;
            }
            let mut s = e - 3 * k;
            while s >= k && key[s - k] == kk && sd(s - k) == d {
                s -= k;
            }
            self.hits.push((s, k, (e - s) / k + 1));
        }
    }
}

impl Iterator for Progressions {
    type Item = (usize, usize, usize);
    fn next(&mut self) -> Option<Self::Item> {
        loop {
            if self.pos < self.hits.len() {
                self.pos += 1;
                return Some(self.hits[self.pos - 1]);
            }
            if self.k >= self.kmax {
                return None;
            }
            self.k += 1;
            self.hits.clear();
            self.pos = 0;
            self.fill(self.k);
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Segment<'a> {
    Repeat(&'a [Sym]),
    Sym(Sym),
}

impl fmt::Display for Segment<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match *self {
            Segment::Sym(sym) => write!(f, "{sym}"),
            Segment::Repeat(seg) => {
                f.write_str("(")?;
                for sym in seg {
                    write!(f, "{sym}")?;
                }
                f.write_str(")")
            }
        }
    }
}

/// Largest progression stride for which `split_tapes_dp` is attempted.
const DP_MAX_K: usize = 64;

/// Port of upstream's `bouncers-dp` `split_tapes`: same recurrence and the
/// same preference order (symbol first, then the longest repeater), but
/// evaluated bottom-up into a flat table instead of the recursive `Memo`.
fn split_tapes_dp(records: [&Record; 3]) -> Option<Vec<Segment<'_>>> {
    let s0 = records[0].tape();
    let s1 = records[1].tape();
    let s2 = records[2].tape();
    let n0 = s0.len();
    if s1.len() < n0 || s2.len() < s1.len() || s2.len() - s1.len() != s1.len() - n0 {
        return None;
    }
    let kmax = s1.len() - n0;
    // The table has (|s0|+1)*(k+1) cells with O(k^2) work each; skip large
    // strides (the greedy split still runs for them under `--split both`).
    if kmax > DP_MAX_K {
        return None;
    }
    // value encoding: 0 = no solution, 1 = symbol, 2 = end, 3 + k = repeater of length k
    const FAIL: u32 = 0;
    const SYM: u32 = 1;
    const END: u32 = 2;
    let w = kmax + 1;
    let mut dp = vec![FAIL; (n0 + 1) * w];
    for i0 in (0..=n0).rev() {
        for d in (0..=kmax).rev() {
            let i1 = i0 + d;
            let i2 = i0 + 2 * d;
            let v = if i0 == n0 && i1 == s1.len() {
                END
            } else if i0 < n0 && i1 < s1.len() && i2 < s2.len()
                && s0[i0] == s1[i1] && s1[i1] == s2[i2]
                && dp[(i0 + 1) * w + d] != FAIL
            {
                SYM
            } else {
                let remaining_s0 = n0 - i0;
                let remaining_s1 = s1.len() - i1;
                let longest_match = s1.iter().skip(i1)
                    .zip(s2.iter().skip(i2))
                    .take(remaining_s1 - remaining_s0)
                    .take_while(|&(a, b)| a == b).count();
                let mut v = FAIL;
                for k in (1..=longest_match).rev() {
                    if s2[i2..i2 + k] == s2[i2 + k..i2 + 2 * k] && dp[i0 * w + d + k] != FAIL {
                        v = 3 + k as u32;
                        break;
                    }
                }
                v
            };
            dp[i0 * w + d] = v;
        }
    }
    let mut result = vec![];
    let (mut i0, mut d) = (0usize, 0usize);
    loop {
        match dp[i0 * w + d] {
            FAIL => return None,
            SYM => {
                result.push(Segment::Sym(s0[i0]));
                i0 += 1;
            }
            END => break,
            v => {
                let k = (v - 3) as usize;
                result.push(Segment::Repeat(&s1[i0 + d..i0 + d + k]));
                d += k;
            }
        }
    }
    Some(result)
}

/// [enum speed-up] word-at-a-time packing: 8 cells (one 0/1 byte each) -> 8 bits by one multiply.
/// [merge] records are now bit-packed directly from the bit tape (b7sim); kept for the unit tests.
#[cfg(test)]
fn pack_bits(tape: &[Sym], bits: &mut [u64]) {
    let mut chunks = tape.chunks_exact(64);
    let mut w = 0;
    for c in &mut chunks {
        let mut v = 0u64;
        for j in 0..8 {
            let mut x = 0u64;
            for b in 0..8 {
                x |= (c[8 * j + b] as u64) << (8 * b);
            }
            // byte b (0/1) lands on bit 56 + b; all partial products are distinct bits (no carries)
            v |= (x.wrapping_mul(0x0102_0408_1020_4080) >> 56) << (8 * j);
        }
        bits[w] |= v;
        w += 1;
    }
    for (i, s) in chunks.remainder().iter().enumerate() {
        if let Sym::S1 = s { bits[w] |= 1u64 << i; }
    }
}

/// 64 bits starting at bit `pos`.  Callers only use pos < (number of cells), so word w+1 exists
/// (the arrays have len/64 + 2 words).
#[inline(always)]
fn get64(b: &[u64], pos: usize) -> u64 {
    let w = pos >> 6; let sh = (pos & 63) as u32;
    (b[w] >> sh) | ((b[w + 1] << 1) << (63 - sh))
}

#[inline(always)]
fn capped(p: usize, x: u64, cap: usize) -> usize {
    let q = p + x.trailing_zeros() as usize;
    if q < cap { q } else { cap }
}

/// length of the common prefix of a[i..] and c[j..], capped at `cap` (cap must not exceed either remaining length)
#[inline(never)]
fn lcp2(a: &[u64], i: usize, c: &[u64], j: usize, cap: usize) -> usize {
    if cap == 0 { return 0; }
    // first 64 bits unaligned, then a[] word-aligned (bit i+p is a multiple of 64)
    let x = get64(a, i) ^ get64(c, j);
    if x != 0 { return capped(0, x, cap); }
    let mut p = 64 - (i & 63);
    let mut wa = (i + p) >> 6;
    let jp = j + p;
    let mut wc = jp >> 6;
    let sh = (jp & 63) as u32;
    if sh == 0 {
        while p + 256 <= cap {
            let x0 = a[wa] ^ c[wc]; let x1 = a[wa + 1] ^ c[wc + 1];
            let x2 = a[wa + 2] ^ c[wc + 2]; let x3 = a[wa + 3] ^ c[wc + 3];
            if (x0 | x1 | x2 | x3) != 0 {
                if x0 != 0 { return capped(p, x0, cap); }
                if x1 != 0 { return capped(p + 64, x1, cap); }
                if x2 != 0 { return capped(p + 128, x2, cap); }
                return capped(p + 192, x3, cap);
            }
            p += 256; wa += 4; wc += 4;
        }
        while p < cap {
            let x = a[wa] ^ c[wc];
            if x != 0 { return capped(p, x, cap); }
            p += 64; wa += 1; wc += 1;
        }
    } else {
        let g = |w: usize| (c[w] >> sh) | ((c[w + 1] << 1) << (63 - sh));
        while p + 256 <= cap {
            let x0 = a[wa] ^ g(wc); let x1 = a[wa + 1] ^ g(wc + 1);
            let x2 = a[wa + 2] ^ g(wc + 2); let x3 = a[wa + 3] ^ g(wc + 3);
            if (x0 | x1 | x2 | x3) != 0 {
                if x0 != 0 { return capped(p, x0, cap); }
                if x1 != 0 { return capped(p + 64, x1, cap); }
                if x2 != 0 { return capped(p + 128, x2, cap); }
                return capped(p + 192, x3, cap);
            }
            p += 256; wa += 4; wc += 4;
        }
        while p < cap {
            let x = a[wa] ^ g(wc);
            if x != 0 { return capped(p, x, cap); }
            p += 64; wa += 1; wc += 1;
        }
    }
    cap
}

#[inline(never)]
fn lcp3(a: &[u64], i: usize, b: &[u64], j: usize, c: &[u64], k: usize, cap: usize) -> usize {
    if ((i ^ j) | (j ^ k)) & 63 == 0 {
        // common bit offset (the first call of every split is at 0, 0, 0)
        if cap == 0 { return 0; }
        let mut p = 0;
        if i & 63 != 0 {
            let y = get64(b, j);
            let x = (get64(a, i) ^ y) | (y ^ get64(c, k));
            if x != 0 { return capped(0, x, cap); }
            p = 64 - (i & 63);
        }
        let (mut wa, mut wb, mut wc) = ((i + p) >> 6, (j + p) >> 6, (k + p) >> 6);
        while p + 256 <= cap {
            let f = |t: usize| (a[wa + t] ^ b[wb + t]) | (b[wb + t] ^ c[wc + t]);
            let (x0, x1, x2, x3) = (f(0), f(1), f(2), f(3));
            if (x0 | x1 | x2 | x3) != 0 {
                if x0 != 0 { return capped(p, x0, cap); }
                if x1 != 0 { return capped(p + 64, x1, cap); }
                if x2 != 0 { return capped(p + 128, x2, cap); }
                return capped(p + 192, x3, cap);
            }
            p += 256; wa += 4; wb += 4; wc += 4;
        }
        while p < cap {
            let x = (a[wa] ^ b[wb]) | (b[wb] ^ c[wc]);
            if x != 0 { return capped(p, x, cap); }
            p += 64; wa += 1; wb += 1; wc += 1;
        }
        return cap;
    }
    let mut p = 0;
    while p < cap {
        let y = get64(b, j + p);
        let x = (get64(a, i + p) ^ y) | (y ^ get64(c, k + p));
        if x != 0 { return capped(p, x, cap); }
        p += 64;
    }
    cap
}

/// Exact bit-parallel re-implementation of the greedy `split_tapes` (same result, Some or None).
fn split_tapes_bits(records: [&Record; 3]) -> Option<Vec<Segment<'_>>> {
    split_tapes_bits_hint(records, (0, 0))
}

/// [enum speed-up] `hint = (h3, h12)`: the three tapes are known to agree on [0, h3), and
/// tapes 1 and 2 on [0, h12) (lower bounds from `LcpIndex`); those cells are not compared again.
fn split_tapes_bits_hint(records: [&Record; 3], hint: (usize, usize)) -> Option<Vec<Segment<'_>>> {
    let (b0, b1, b2) = (records[0].bits(), records[1].bits(), records[2].bits());
    let (l0, l1, l2) = (records[0].len, records[1].len, records[2].len);
    let mut ops: Vec<(bool, usize, usize)> = vec![];
    let (mut i0, mut i1, mut i2) = (0usize, 0usize, 0usize);
    loop {
        if i0 == l0 && i1 == l1 {
            let mut result = vec![];
            for &(rep, a, n) in &ops {
                if rep { let s1 = records[1].tape(); result.push(Segment::Repeat(&s1[a..a + n])); }
                else { for x in a..a + n { result.push(Segment::Sym(records[0].sym(x))); } }
            }
            return Some(result);
        }
        let cap = (l0 - i0).min(l1 - i1).min(l2 - i2);
        let m = if i0 == i1 && i1 == i2 {
            let kn = hint.0.saturating_sub(i0).min(cap);
            kn + lcp3(b0, i0 + kn, b1, i1 + kn, b2, i2 + kn, cap - kn)
        } else {
            lcp3(b0, i0, b1, i1, b2, i2, cap)
        };
        if m > 0 {
            ops.push((false, i0, m));
            i0 += m; i1 += m; i2 += m;
            continue;
        }
        let rem0 = l0 - i0; let rem1 = l1 - i1;
        let cap2 = rem1.wrapping_sub(rem0).min(l1 - i1).min(l2 - i2);
        let lm = if i1 == i2 {
            let kn = hint.1.saturating_sub(i1).min(cap2);
            kn + lcp2(b1, i1 + kn, b2, i2 + kn, cap2 - kn)
        } else {
            lcp2(b1, i1, b2, i2, cap2)
        };
        let mut found = 0;
        for k in (1..=lm).rev() {
            if i2 + 2 * k > l2 { let _ = &records[2].tape()[i2 + k..i2 + 2 * k]; }
            if lcp2(b2, i2, b2, i2 + k, k) >= k { found = k; break; }
        }
        if found == 0 { return None; }
        ops.push((true, i1, found));
        i1 += found; i2 += 2 * found;
    }
}

fn slow_split() -> bool {
    static SLOW: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *SLOW.get_or_init(|| std::env::var_os("BOUNCER7_SLOWSPLIT").is_some())
}

/// [enum speed-up] `split_tapes` with prefix hints (identical result).
fn split_tapes_hint(records: [&Record; 3], hint: (usize, usize)) -> Option<Vec<Segment<'_>>> {
    if slow_split() { split_tapes(records) } else { split_tapes_bits_hint(records, hint) }
}

/// [enum speed-up] Lower bounds on the common prefix (from cell 0) of any two records:
/// with L[x] = lcp(record x, record x+1) (capped at both lengths), records x < y agree on
/// [0, min L[x..y]) (chain of equalities, every cell inside every record of the chain).
/// Sparse table for O(1) range minima.  Built only once a machine has many candidates.
struct LcpIndex {
    lvl: Vec<Vec<u32>>,
}

impl LcpIndex {
    fn new(records: &[Record]) -> Self {
        let n = records.len();
        let mut l0 = Vec::with_capacity(n.saturating_sub(1));
        for x in 0..n.saturating_sub(1) {
            let (r, q) = (&records[x], &records[x + 1]);
            let cap = r.len.min(q.len);
            l0.push(lcp2(r.bits(), 0, q.bits(), 0, cap).min(u32::MAX as usize) as u32);
        }
        let mut lvl = vec![l0];
        let mut w = 1;
        while 2 * w <= lvl[0].len() {
            let prev = lvl.last().unwrap();
            let next: Vec<u32> = (0..prev.len() - w).map(|x| prev[x].min(prev[x + w])).collect();
            lvl.push(next);
            w *= 2;
        }
        LcpIndex { lvl }
    }

    /// min L[lo..hi), hi > lo
    fn min(&self, lo: usize, hi: usize) -> usize {
        let j = (usize::BITS - 1 - (hi - lo).leading_zeros()) as usize;
        self.lvl[j][lo].min(self.lvl[j][hi - (1 << j)]) as usize
    }

    /// hint for the triple (a, a+k, a+2k)
    fn hint(&self, a: usize, k: usize) -> (usize, usize) {
        let ab = self.min(a, a + k);
        let bc = self.min(a + k, a + 2 * k);
        (ab.min(bc), bc)
    }
}

/// Number of split attempts on one machine after which `LcpIndex` is built.
const LCP_INDEX_AFTER: usize = 256;

/// Find a symbolic tape matching a sequence of 3 records meeting the heuristic.
fn split_tapes(records: [&Record; 3]) -> Option<Vec<Segment<'_>>> {
    // [split speed-up] exact bit-parallel version; BOUNCER7_SLOWSPLIT=1 selects the original code below.
    if !slow_split() { return split_tapes_bits(records); }
    let s0 = records[0].tape();
    let s1 = records[1].tape();
    let s2 = records[2].tape();

    let mut result = vec![];
    let mut i0 = 0;
    let mut i1 = 0;
    let mut i2 = 0;

    'outer: loop {
        // If i0 and i1 point to the end, then i2 also does
        if i0 == s0.len() && i1 == s1.len() {
            return Some(result);
        }

        if i0 < s0.len() && i1 < s1.len() && i2 < s2.len() &&
            s0[i0] == s1[i1] && s1[i1] == s2[i2]
        {
            result.push(Segment::Sym(s0[i0]));
            i0 += 1; i1 += 1; i2 += 1;
            continue;
        }

        let remaining_s0 = s0.len() - i0;
        let remaining_s1 = s1.len() - i1;
        let longest_match = s1.iter().skip(i1)
            .zip(s2.iter().skip(i2))
            .take(remaining_s1 - remaining_s0)
            .take_while(|&(a, b)| a == b).count();
        for k in (1..=longest_match).rev() {
            if s2[i2..i2 + k] == s2[i2 + k..i2 + 2 * k] {
                result.push(Segment::Repeat(&s1[i1..i1 + k]));
                i1 += k; i2 += 2 * k;
                continue 'outer;
            }
        }

        return None;
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FailReason {
    OutOfSpace,
    OutOfTime,
    Halted,
    /// [extension] `max_record_bytes` exceeded
    RecordMemory,
}

/// [b7sim] Concrete record-detection run on a bit-packed tape (cell i = bit
/// i & 7 of byte i >> 3), with bpf-style macro steps: an aligned 8-cell window
/// is crossed with one table lookup when the window lies strictly inside the
/// visited interval (base > left and base + 8 <= right, so both exit cells are
/// inside [left, right] and no record can happen inside the macro step) and
/// the whole macro step fits in the time limit. Everything else (edges,
/// halting or long loops inside a window, the last steps before the time
/// limit) single-steps exactly like the upstream loop, including the
/// `wrapping_sub` move below cell 0 that yields a final R record before
/// `OutOfSpace`. Records store only the bit-packed tape; the `Sym` tape is
/// materialised lazily (only for records that a successful split uses).
struct RecordDetect {
    /// bit-packed tape: cell i is bit i & 7 of byte TOFF + (i >> 3); >= TOFF zero
    /// bytes before cell 0 and >= 16 after the last cell
    tape: Vec<u8>,
    space_limit: usize,
    pos: usize,
    state: u32,
    /// tr[state*2 + sym] = write | dir(R)<<1 | next<<2, or 0xff = halt
    tr: [u8; 14],
    /// lazy macro table, index state<<11 | window<<3 | head (see `macro_entry`)
    tbl: Vec<u32>,
    steps_taken: u64,
    time_limit: u64,
    // invariant: record_left <= record_right
    record_left: usize,
    record_right: usize,
    /// macro guard on the window's byte index b (base = 8b):
    /// base > record_left && base + 8 <= record_right  <=>  b - blo < bcnt (wrapping)
    blo: usize,
    bcnt: usize,
}

#[derive(Debug)]
struct Record {
    dir: Dir,
    steps_taken: u64,
    state: State,
    /// tape length (number of cells)
    len: usize,
    /// [split speed-up] the tape bit-packed (cell i = bit i; padded with zero words)
    bits: Box<[u64]>,
    /// [b7sim] the tape as `Sym`s, materialised on first use
    tape_cell: std::cell::OnceCell<Box<[Sym]>>,
}

impl Record {
    #[inline]
    fn sym(&self, i: usize) -> Sym {
        if (self.bits[i >> 6] >> (i & 63)) & 1 != 0 { Sym::S1 } else { Sym::S0 }
    }

    /// the bit-packed tape (cell i = bit i; len/64 + 2 words, zero past `len`)
    #[inline]
    fn bits(&self) -> &[u64] {
        &self.bits
    }

    fn tape(&self) -> &[Sym] {
        self.tape_cell.get_or_init(|| (0..self.len).map(|i| self.sym(i)).collect())
    }
}

/// Longest macro step (base steps) stored in the table; longer stays inside a
/// window are single-stepped. Must be < 512 (9-bit field).
const MACRO_CAP: u32 = 500;
/// Macro table entry: 0 = not computed yet, 1 = invalid (halts inside the
/// window or stays longer than MACRO_CAP), otherwise
///   h' (bits 0-2) | st' << 11 | w' << 14 | exitR << 22 | n << 23   (n >= 1)
/// so that the next index is (e & 0x3807) | window << 3.
const E_IDX_MASK: u32 = 0x3807;
const E_VALID_MIN: u32 = 1 << 23;
/// byte offset of cell 0 in `RecordDetect::tape`
const TOFF: usize = 8;

impl RecordDetect {
    fn new(tm: &TM, space_limit: usize, time_limit: u64) -> Self {
        let mut tr = [0xffu8; 14];
        for q in 0..NUM_STATES {
            for (s, sym) in [Sym::S0, Sym::S1].into_iter().enumerate() {
                if let Command::Step { write, dir, next } = tm.code[State::from_index(q).unwrap()][sym] {
                    tr[q * 2 + s] = (write == Sym::S1) as u8 | ((dir == Dir::R) as u8) << 1 | (next as u8) << 2;
                }
            }
        }
        let pos = space_limit / 2;
        Self {
            tape: vec![0u8; TOFF + space_limit / 8 + 24],
            space_limit,
            pos,
            state: 0,
            tr,
            tbl: vec![0u32; NUM_STATES << 11],
            steps_taken: 0,
            time_limit,
            record_left: pos,
            record_right: pos,
            blo: 0,
            bcnt: 0,
        }
    }

    #[cold]
    #[inline(never)]
    fn macro_entry(&self, st0: u32, w0: u32, h0: u32) -> u32 {
        let (mut st, mut w, mut h, mut n) = (st0, w0, h0 as i32, 0u32);
        loop {
            let c = self.tr[(st * 2 + ((w >> h) & 1)) as usize];
            if c == 0xff {
                return 1;
            }
            w = (w & !(1u32 << h)) | (((c & 1) as u32) << h);
            h += if c & 2 != 0 { 1 } else { -1 };
            st = (c >> 2) as u32;
            n += 1;
            if !(0..=7).contains(&h) {
                let exit_r = h > 7;
                let h_next = if exit_r { 0 } else { 7 };
                return h_next | (st << 11) | (w << 14) | ((exit_r as u32) << 22) | (n << 23);
            }
            if n >= MACRO_CAP {
                return 1;
            }
        }
    }

    #[inline]
    fn load64(&self, p: usize) -> u64 {
        let b = TOFF + (p >> 3);
        let sh = p & 7;
        let lo = u64::from_le_bytes(self.tape[b..b + 8].try_into().unwrap()) >> sh;
        if sh == 0 { lo } else { lo | (self.tape[b + 8] as u64) << (64 - sh) }
    }

    fn make_record(&self, dir: Dir) -> Record {
        let left = self.record_left;
        let len = self.record_right - left + 1;
        let mut bits = vec![0u64; len / 64 + 2];
        let nw = (len + 63) / 64;
        for (j, w) in bits[..nw].iter_mut().enumerate() {
            *w = self.load64(left + 64 * j);
        }
        if len % 64 != 0 {
            bits[nw - 1] &= (1u64 << (len % 64)) - 1;
        }
        Record {
            dir,
            bits: bits.into_boxed_slice(),
            len,
            steps_taken: self.steps_taken,
            state: State::from_index(self.state as usize).unwrap(),
            tape_cell: std::cell::OnceCell::new(),
        }
    }

    fn update_guard(&mut self) {
        let (l, r) = (self.record_left, self.record_right);
        self.blo = (l >> 3) + 1;
        self.bcnt = if r < self.space_limit && r >= 8 {
            ((r - 8) >> 3).wrapping_add(1).saturating_sub(self.blo)
        } else {
            0
        };
    }

    fn next_record(&mut self) -> Result<Record, FailReason> {
        let limit = self.time_limit;
        let (blo, bcnt) = (self.blo, self.bcnt);
        let mut pos = self.pos;
        let mut st = self.state;
        let mut steps = self.steps_taken;
        // steps + MACRO_CAP <= limit: every valid macro step fits in the time limit
        let fast_end = limit.checked_sub(MACRO_CAP as u64);
        let reason = loop {
            if let Some(fast_end) = fast_end {
                let b0 = pos >> 3;
                if steps <= fast_end && b0.wrapping_sub(blo) < bcnt {
                    let tbl = &self.tbl[..];
                    // SAFETY: inside the loop the window byte b satisfies record_left < 8b and
                    // 8b + 8 <= record_right < space_limit, so TOFF + b - 1 .. TOFF + b + 1 lie
                    // in the tape (also right after leaving the guard range by one byte); the
                    // table index is st << 11 | window << 3 | h with st < 7, so it is < 7 << 11.
                    let p = unsafe { self.tape.as_mut_ptr().add(TOFF) };
                    let mut b = b0;
                    let mut x = (st << 11) | (pos & 7) as u32;
                    // cur = tape byte b, l = byte b - 1, r = byte b + 1 (always up to date)
                    let (mut l, mut cur, mut r) =
                        unsafe { (*p.add(b).sub(1), *p.add(b), *p.add(b + 1)) };
                    loop {
                        let e = unsafe { *tbl.get_unchecked(((x & E_IDX_MASK) | (cur as u32) << 3) as usize) };
                        if e < E_VALID_MIN {
                            break;
                        }
                        let w2 = (e >> 14) as u8;
                        unsafe { *p.add(b) = w2 };
                        x = e;
                        steps += (e >> 23) as u64;
                        if e & (1 << 22) != 0 {
                            b += 1;
                            l = w2;
                            cur = r;
                            r = unsafe { *p.add(b + 1) };
                        } else {
                            b -= 1;
                            r = w2;
                            cur = l;
                            l = unsafe { *p.add(b).sub(1) };
                        }
                        if steps > fast_end || b.wrapping_sub(blo) >= bcnt {
                            break;
                        }
                    }
                    pos = (b << 3) | (x & 7) as usize;
                    st = (x >> 11) & 7;
                }
            }
            if steps >= limit {
                break FailReason::OutOfTime;
            }
            let b = pos >> 3;
            let tb = TOFF + b;
            if b.wrapping_sub(blo) < bcnt {
                // window [8b, 8b+8) and the exit cells 8b-1, 8b+8 lie in [left, right]
                let idx = ((st as usize) << 11) | ((self.tape[tb] as usize) << 3) | (pos & 7);
                let mut e = self.tbl[idx];
                if e == 0 {
                    e = self.macro_entry(st, self.tape[tb] as u32, (pos & 7) as u32);
                    self.tbl[idx] = e;
                }
                if e >= E_VALID_MIN {
                    let n = (e >> 23) as u64;
                    if steps + n <= limit {
                        self.tape[tb] = (e >> 14) as u8;
                        st = (e >> 11) & 7;
                        pos = if e & (1 << 22) != 0 { (b << 3) + 8 } else { (b << 3) - 1 };
                        steps += n;
                        continue;
                    }
                }
            }
            // single step (upstream semantics)
            steps += 1;
            if pos >= self.space_limit {
                break FailReason::OutOfSpace;
            }
            let o = pos & 7;
            let c = self.tr[(st * 2 + ((self.tape[tb] >> o) & 1) as u32) as usize];
            if c == 0xff {
                break FailReason::Halted;
            }
            self.tape[tb] = (self.tape[tb] & !(1u8 << o)) | ((c & 1) << o);
            pos = if c & 2 != 0 { pos + 1 } else { pos.wrapping_sub(1) };
            st = (c >> 2) as u32;
            if self.record_right < pos || pos < self.record_left {
                self.pos = pos;
                self.state = st;
                self.steps_taken = steps;
                return Ok(if self.record_right < pos {
                    let record = self.make_record(Dir::R);
                    self.record_right = pos;
                    self.update_guard();
                    record
                } else {
                    let record = self.make_record(Dir::L);
                    self.record_left = pos;
                    self.update_guard();
                    record
                });
            }
        };
        self.pos = pos;
        self.state = st;
        self.steps_taken = steps;
        Err(reason)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rng(state: &mut u64) -> u64 {
        *state ^= *state << 13; *state ^= *state >> 7; *state ^= *state << 17; *state
    }

    fn naive_lcp(t: &[&[Sym]], o: &[usize], cap: usize) -> usize {
        let mut p = 0;
        while p < cap && t.iter().zip(o).all(|(x, &i)| x[i + p] == t[0][o[0] + p]) { p += 1; }
        p
    }

    #[test]
    fn progressions_match_reference() {
        let mut st = 0x9e37_79b9_7f4a_7c15u64;
        for _ in 0..3000 {
            let n = (rng(&mut st) % 400) as usize;
            let nkeys = 1 + rng(&mut st) % 3;
            let mut recs: Vec<Record> = vec![];
            let mut t = 0u64;
            // piecewise-quadratic step sequences with a few (state, dir) values, so that many
            // (k, residue) classes have long tail progressions and partial matches
            let period = 1 + (rng(&mut st) % 6) as usize;
            let mut d1 = 1 + rng(&mut st) % 5;
            for i in 0..n {
                if rng(&mut st) % 50 == 0 { d1 = 1 + rng(&mut st) % 5; }
                let ph = i % period;
                t += d1 + (i / period) as u64 * (ph as u64 + 1) + if rng(&mut st) % 40 == 0 { 1 } else { 0 };
                let key = if rng(&mut st) % 30 == 0 { rng(&mut st) % nkeys } else { (ph as u64) % nkeys };
                recs.push(Record {
                    dir: if key & 1 == 1 { Dir::R } else { Dir::L },
                    steps_taken: t,
                    state: State::from_index((key >> 1) as usize).unwrap(),
                    len: 0,
                    bits: vec![0u64; 2].into_boxed_slice(),
                    tape_cell: std::cell::OnceCell::new(),
                });
            }
            let a: Vec<_> = find_progressions(&recs).collect();
            let b: Vec<_> = find_progressions_ref(&recs).collect();
            assert_eq!(a, b);
        }
    }

    #[test]
    fn bit_helpers_match_naive() {
        let mut st = 0x1234_5678_9abc_def1u64;
        for iter in 0..20000 {
            let mut tapes: Vec<Vec<Sym>> = vec![];
            // correlated tapes so that long common prefixes occur
            let base: Vec<Sym> = (0..(rng(&mut st) % 1500) as usize)
                .map(|_| if rng(&mut st) & 1 == 1 { Sym::S1 } else { Sym::S0 }).collect();
            for _ in 0..3 {
                let mut v = base.clone();
                let flips = rng(&mut st) % 3;
                for _ in 0..flips { if !v.is_empty() { let i = (rng(&mut st) as usize) % v.len(); v[i] = if v[i] == Sym::S1 { Sym::S0 } else { Sym::S1 }; } }
                let extra = (rng(&mut st) % 200) as usize;
                for _ in 0..extra { v.push(if rng(&mut st) & 1 == 1 { Sym::S1 } else { Sym::S0 }); }
                if rng(&mut st) % 4 == 0 { let cut = (rng(&mut st) as usize) % (v.len() + 1); v.drain(..cut); }
                tapes.push(v);
            }
            let bits: Vec<Vec<u64>> = tapes.iter().map(|t| {
                let mut b = vec![0u64; t.len() / 64 + 2]; pack_bits(t, &mut b);
                for (i, &s) in t.iter().enumerate() { assert_eq!((b[i >> 6] >> (i & 63)) & 1 == 1, s == Sym::S1); }
                for i in t.len()..b.len() * 64 { assert_eq!((b[i >> 6] >> (i & 63)) & 1, 0); }
                b }).collect();
            let off = |st: &mut u64, n: usize| if iter % 3 == 0 { 0 } else { (rng(st) as usize) % (n + 1) };
            let (i, j, k) = (off(&mut st, tapes[0].len()), off(&mut st, tapes[1].len()), off(&mut st, tapes[2].len()));
            let cap = (tapes[0].len() - i).min(tapes[1].len() - j).min(tapes[2].len() - k);
            let cap = if rng(&mut st) % 3 == 0 { (rng(&mut st) as usize) % (cap + 1) } else { cap };
            assert_eq!(lcp3(&bits[0], i, &bits[1], j, &bits[2], k, cap),
                naive_lcp(&[&tapes[0], &tapes[1], &tapes[2]], &[i, j, k], cap));
            let cap2 = (tapes[1].len() - j).min(tapes[2].len() - k);
            assert_eq!(lcp2(&bits[1], j, &bits[2], k, cap2), naive_lcp(&[&tapes[1], &tapes[2]], &[j, k], cap2));
            let cap3 = (tapes[0].len() - i).min(tapes[1].len() - j);
            assert_eq!(lcp2(&bits[0], i, &bits[1], j, cap3), naive_lcp(&[&tapes[0], &tapes[1]], &[i, j], cap3));
            // self-overlap as used by the repeater test: lcp2(b2, i2, b2, i2 + m, m)
            let n2 = tapes[2].len();
            if n2 > 0 {
                let m = 1 + (rng(&mut st) as usize) % ((n2 + 1) / 2);
                let i2 = (rng(&mut st) as usize) % (n2 + 1).saturating_sub(2 * m).max(1);
                if i2 + 2 * m <= n2 {
                    assert_eq!(lcp2(&bits[2], i2, &bits[2], i2 + m, m), naive_lcp(&[&tapes[2], &tapes[2]], &[i2, i2 + m], m));
                }
            }
        }
    }

    #[test]
    fn basic_bouncer() {
        let tm: TM = "1RB1LE_1RC0LC_1LD0RA_0LA1RA_---0LB".parse().unwrap();
        assert!(decide_bouncer(&tm, &Params::UPSTREAM).0.is_ok());
    }

    #[test]
    fn four_partitions_bouncer() {
        let tm: TM = "1RB0RD_1LC1LE_1RA1LB_---0RC_1LB0LE".parse().unwrap();
        assert!(decide_bouncer(&tm, &Params::UPSTREAM).0.is_ok());
    }

    #[test]
    fn moving_bouncer() {
        let tm: TM = "1RB0LC_0LA1RC_0LD0LE_1LA1RA_---1LC".parse().unwrap();
        assert!(decide_bouncer(&tm, &Params::UPSTREAM).0.is_ok());
    }

    #[test]
    fn asymmetric_bouncer() {
        let tm: TM = "1RB---_0RC0RA_0LD0RD_1LE0LE_0LA0LB".parse().unwrap();
        assert!(decide_bouncer(&tm, &Params::UPSTREAM).0.is_ok());
    }
}
