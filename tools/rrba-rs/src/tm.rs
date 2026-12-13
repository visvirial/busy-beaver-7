//! `TM_from_str` of Individual72.v (lenient parser, byte-exact with the extraction).
//! Symbols: 0 = S0, 1 = S1. States: 0..6 = A..G. Directions: 0 = L, 1 = R.

pub type Trans = Option<(u8, u8, u8)>; // (write, dir, next)

#[derive(Clone)]
pub struct Tm {
    pub t: [[Trans; 2]; 7],
}

fn sym_from_char(c: u8) -> Option<u8> {
    match c {
        b'0' => Some(0),
        b'1' => Some(1),
        _ => None,
    }
}
fn dir_from_char(c: u8) -> Option<u8> {
    match c {
        b'L' => Some(0),
        b'R' => Some(1),
        _ => None,
    }
}
fn q_from_char(c: u8) -> Option<u8> {
    if (b'A'..=b'G').contains(&c) {
        Some(c - b'A')
    } else {
        None
    }
}

/// trans_from_str: needs 3 chars, otherwise returns the input unchanged and None.
fn trans_from_str(x: &[u8]) -> (&[u8], Trans) {
    if x.len() < 3 {
        return (x, None);
    }
    let t = match (sym_from_char(x[0]), dir_from_char(x[1]), q_from_char(x[2])) {
        (Some(o), Some(d), Some(s)) => Some((o, d, s)),
        _ => None,
    };
    (&x[3..], t)
}

fn skip_sep(x: &[u8]) -> &[u8] {
    if !x.is_empty() && x[0] == b'_' {
        &x[1..]
    } else {
        x
    }
}

impl Tm {
    pub fn from_bytes(s: &[u8]) -> Tm {
        let mut x = s;
        let mut t = [[None; 2]; 7];
        for q in t.iter_mut() {
            let (x0, a0) = trans_from_str(x);
            let (x1, a1) = trans_from_str(x0);
            x = skip_sep(x1);
            *q = [a0, a1];
        }
        Tm { t }
    }
    #[inline]
    pub fn get(&self, q: u8, s: u8) -> Trans {
        self.t[q as usize][s as usize]
    }
}
