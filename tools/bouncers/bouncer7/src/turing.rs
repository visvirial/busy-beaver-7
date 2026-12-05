//! Turing machine representation, ported from busycoq/beaver/src/turing.rs.
//!
//! Changes w.r.t. upstream:
//!  - `State` has 7 variants (A..G) instead of 5. Machines with fewer states
//!    are parsed with the missing states fully undefined (`---`), which makes
//!    them unreachable, so the bouncer search behaves exactly as for the
//!    original machine.
//!  - The seed-database byte format and binrw/strum derives are dropped.
//!  - `FromStr` returns an error instead of panicking and accepts the usual
//!    standard-format halt spellings (`---`, `1RZ`, `1RH`, ...).

use enum_map::{Enum, EnumMap};
use std::fmt;
use std::str::FromStr;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct OutOfSpace;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Dir {
    L,
    R,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Enum)]
#[repr(u8)] // [cycstep] S0 = 0, S1 = 1 as bytes (bouncers.rs byte tape)
pub enum Sym {
    S0,
    S1,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Enum)]
pub enum State {
    A,
    B,
    C,
    D,
    E,
    F,
    G,
}

pub const NUM_STATES: usize = 7;
pub const STATE_CHARS: &[u8; NUM_STATES] = b"ABCDEFG";

impl State {
    pub fn from_index(i: usize) -> Option<State> {
        if i < NUM_STATES {
            Some(<State as Enum>::from_usize(i))
        } else {
            None
        }
    }

    pub fn letter(self) -> char {
        STATE_CHARS[self as usize] as char
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Command {
    Halt,
    Step { write: Sym, dir: Dir, next: State },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TM {
    pub code: EnumMap<State, EnumMap<Sym, Command>>,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Configuration<'a> {
    pub state: State,
    pub pos: usize,
    pub tape: &'a mut [Sym],
}

impl<'a> Configuration<'a> {
    pub fn new(buf: &'a mut [Sym]) -> Self {
        Self {
            state: State::A,
            pos: buf.len() / 2,
            tape: buf,
        }
    }

    pub fn head_symbol(&self) -> Result<Sym, OutOfSpace> {
        self.tape.get(self.pos).copied().ok_or(OutOfSpace)
    }

    pub fn write_at_head(&mut self, symbol: Sym) {
        self.tape[self.pos] = symbol;
    }

    pub fn move_head(&mut self, dir: Dir) {
        // If we're running out of buffer space, move out of bounds and let it
        // be detected at the next step (same as upstream).
        self.pos = match dir {
            Dir::L => self.pos.wrapping_sub(1),
            Dir::R => self.pos + 1,
        };
    }

    #[inline]
    pub fn step(&mut self, tm: &TM) -> Result<bool, OutOfSpace> {
        let cmd = tm.code[self.state][self.head_symbol()?];
        match cmd {
            Command::Halt => Ok(false),
            Command::Step { write, dir, next } => {
                self.write_at_head(write);
                self.move_head(dir);
                self.state = next;
                Ok(true)
            }
        }
    }
}

impl fmt::Display for Dir {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Dir::L => f.write_str("L"),
            Dir::R => f.write_str("R"),
        }
    }
}

impl fmt::Display for Sym {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Sym::S0 => f.write_str("0"),
            Sym::S1 => f.write_str("1"),
        }
    }
}

impl fmt::Display for State {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.letter())
    }
}

impl fmt::Display for Command {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match *self {
            Command::Halt => f.write_str("---"),
            Command::Step { write, dir, next } => write!(f, "{write}{dir}{next}"),
        }
    }
}

impl fmt::Display for TM {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let s = self
            .code
            .values()
            .map(|cmds| format!("{}{}", cmds[Sym::S0], cmds[Sym::S1]))
            .collect::<Vec<_>>()
            .join("_");
        f.write_str(&s)
    }
}

fn parse_cmd(cmd: &[u8]) -> Result<Command, String> {
    if cmd.len() != 3 {
        return Err(format!("bad transition length: {:?}", String::from_utf8_lossy(cmd)));
    }
    if cmd == b"---" {
        return Ok(Command::Halt);
    }
    let write = match cmd[0] {
        b'0' => Sym::S0,
        b'1' => Sym::S1,
        b'-' => return Ok(Command::Halt),
        c => return Err(format!("bad symbol {:?}", c as char)),
    };
    let dir = match cmd[1] {
        b'L' => Dir::L,
        b'R' => Dir::R,
        b'-' => return Ok(Command::Halt),
        c => return Err(format!("bad direction {:?}", c as char)),
    };
    let next = match cmd[2] {
        b'Z' | b'H' | b'-' => return Ok(Command::Halt),
        c @ b'A'..=b'G' => State::from_index((c - b'A') as usize).unwrap(),
        c => return Err(format!("bad state {:?}", c as char)),
    };
    Ok(Command::Step { write, dir, next })
}

impl FromStr for TM {
    type Err = String;

    /// Standard TM format: up to 7 underscore-separated groups of two 3-char
    /// transitions (0 and 1). Missing states are fully undefined.
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        let groups: Vec<&str> = s.trim().split('_').collect();
        if groups.is_empty() || groups.len() > NUM_STATES {
            return Err(format!("expected 1..={NUM_STATES} state groups, got {}", groups.len()));
        }
        let mut code: EnumMap<State, EnumMap<Sym, Command>> =
            EnumMap::from_fn(|_| EnumMap::from_fn(|_| Command::Halt));
        for (i, g) in groups.iter().enumerate() {
            let b = g.as_bytes();
            if b.len() != 6 {
                return Err(format!("state group {i} has length {} (expected 6)", b.len()));
            }
            let q = State::from_index(i).unwrap();
            code[q][Sym::S0] = parse_cmd(&b[0..3])?;
            code[q][Sym::S1] = parse_cmd(&b[3..6])?;
        }
        Ok(TM { code })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_roundtrip() {
        let s = "1RB1LC_1RC1RB_1RD0LE_1LA1LD_---0LA";
        let tm: TM = s.parse().unwrap();
        assert_eq!(tm.to_string(), format!("{s}_------_------"));
        let s7 = "1RB---_0RC1RE_1LD1RF_1LB0RE_0LA0LF_0LD1LG_1LD0LA";
        let tm: TM = s7.parse().unwrap();
        assert_eq!(tm.to_string(), s7);
        let z: TM = "1RB1RZ_1LA0LB".parse().unwrap();
        assert_eq!(z.code[State::A][Sym::S1], Command::Halt);
        assert!("1RB1LX".parse::<TM>().is_err());
        assert!("1RB1L".parse::<TM>().is_err());
    }

    #[test]
    fn bb5_record() {
        let tm: TM = "1RB1LC_1RC1RB_1RD0LE_1LA1LD_---0LA".parse().unwrap();
        let mut tape = vec![Sym::S0; 32768];
        let mut conf = Configuration::new(&mut tape);
        for _ in 0..47_176_869 {
            assert_eq!(conf.step(&tm), Ok(true));
        }
        assert_eq!(conf.step(&tm), Ok(false));
    }
}
