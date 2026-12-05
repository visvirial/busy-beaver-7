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
