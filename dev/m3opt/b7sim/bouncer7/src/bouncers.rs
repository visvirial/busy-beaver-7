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
use std::collections::VecDeque;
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
                let sym = algo(progression);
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
                if let Some(mut cert) = check_cycle(tm, &symbolic, progression, limit, &mut shift_buf) {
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
) -> Option<Cert> {
    let state = progression[1].state;
    let dir = progression[1].dir;
    SymbolicTM::with(tm, symbolic, state, dir, cycle_limit, |mut tm| {
        // `initial` is like `symbolic`, but aligned
        let initial = tm.tape.clone();
        let mut cycle_steps = 0;

        while let Ok(()) = tm.step(shift_buf) {
            cycle_steps += 1;

            if tm.state == state &&
                tm.is_on_edge(dir) &&
                tm.is_special_case_of(initial.iter().copied())
            {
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

#[derive(Debug)]
struct SymbolicTM<'a> {
    tm: &'a TM,
    bump: &'a Bump,
    tape: VecDeque<Segment<'a>>,
    state: State,
    dir: Dir,
    pos: usize,
    /// Number of base steps taken
    steps_taken: u64,
    /// Base-step budget
    cycle_limit: u64,
    /// Description of shift rules applied, in order
    shift_rules: Vec<ShiftRule>,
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

        let shift = self.tape.iter().copied()
            .take(i).rev()
            .zip(seg.iter().copied().rev().cycle())
            .take_while(|&(seg, s)| seg == Segment::Sym(s))
            .count();

        if shift == 0 {
            return;
        }

        for k in (i - shift..i).rev() {
            self.tape[k + 1] = self.tape[k];
        }

        let seg = self.bump.alloc_slice_copy(seg);
        seg.rotate_right(shift % seg.len());

        self.tape[i - shift] = Segment::Repeat(seg);
    }

    /// Given a `Segment::Repeat` at index `i`, shift it right as far as possible.
    fn align_segment_right(&mut self, i: usize) {
        let Segment::Repeat(seg) = self.tape[i] else {
            panic!("align_segment_right: invalid index");
        };

        let shift = self.tape.iter().copied()
            .skip(i + 1)
            .zip(seg.iter().copied().cycle())
            .take_while(|&(seg, s)| seg == Segment::Sym(s))
            .count();

        if shift == 0 {
            return;
        }

        for k in i..i + shift {
            self.tape[k] = self.tape[k + 1];
        }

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

/// Given a list of tape records achieved by the Turing machine, find sequences
/// that match the heuristic that:
///  - the tape lengths are in an arithmetic progression
///  - the step counts are in a quadratic progression
///  - the pattern extends until the end of the list of records
///
/// Port: yields `(start index, stride k, number of records in the progression)`
/// instead of the first three records.
fn find_progressions(records: &[Record]) -> impl Iterator<Item=(usize, usize, usize)> + '_ {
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

#[inline(always)]
fn get64(b: &[u64], pos: usize) -> u64 {
    let w = pos >> 6; let sh = pos & 63;
    let lo = if w < b.len() { b[w] } else { 0 };
    if sh == 0 { return lo; }
    let hi = if w + 1 < b.len() { b[w + 1] } else { 0 };
    (lo >> sh) | (hi << (64 - sh))
}

/// length of the common prefix of a[i..] and c[j..], capped at `cap` (cap must not exceed either remaining length)
#[inline(never)]
fn lcp2(a: &[u64], i: usize, c: &[u64], j: usize, cap: usize) -> usize {
    let mut p = 0;
    while p < cap {
        let x = get64(a, i + p) ^ get64(c, j + p);
        if x != 0 { let q = p + x.trailing_zeros() as usize; return if q < cap { q } else { cap }; }
        p += 64;
    }
    cap
}

#[inline(never)]
fn lcp3(a: &[u64], i: usize, b: &[u64], j: usize, c: &[u64], k: usize, cap: usize) -> usize {
    let mut p = 0;
    while p < cap {
        let y = get64(b, j + p);
        let x = (get64(a, i + p) ^ y) | (y ^ get64(c, k + p));
        if x != 0 { let q = p + x.trailing_zeros() as usize; return if q < cap { q } else { cap }; }
        p += 64;
    }
    cap
}

/// Exact bit-parallel re-implementation of the greedy `split_tapes` (same result, Some or None).
fn split_tapes_bits(records: [&Record; 3]) -> Option<Vec<Segment<'_>>> {
    let (b0, b1, b2) = (&records[0].bits, &records[1].bits, &records[2].bits);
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
        let m = lcp3(b0, i0, b1, i1, b2, i2, cap);
        if m > 0 {
            ops.push((false, i0, m));
            i0 += m; i1 += m; i2 += m;
            continue;
        }
        let rem0 = l0 - i0; let rem1 = l1 - i1;
        let cap2 = rem1.wrapping_sub(rem0).min(l1 - i1).min(l2 - i2);
        let lm = lcp2(b1, i1, b2, i2, cap2);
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

/// Find a symbolic tape matching a sequence of 3 records meeting the heuristic.
fn split_tapes(records: [&Record; 3]) -> Option<Vec<Segment<'_>>> {
    // [split speed-up] exact bit-parallel version; BOUNCER7_SLOWSPLIT=1 selects the original code below.
    static SLOW: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    if !*SLOW.get_or_init(|| std::env::var_os("BOUNCER7_SLOWSPLIT").is_some()) { return split_tapes_bits(records); }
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
