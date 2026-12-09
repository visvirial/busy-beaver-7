//! Parameters of the chunked n0 prefix of the Coq bouncer checker
//! (coq/framework/ChunkRun.v `prefix0`, BouncersPF.v `verify_bouncer_pf72`).
//!
//! The Coq checker reaches the configuration after n0 steps as m chunk macro steps (chunks of
//! `KN` = 10 cells, chunk 0 = cells 0..9, the head starts on cell 0), a conversion to a busycoq
//! ctape with exactly nl / nr cells left / right of the head, and k single steps. Given n0, this
//! is a plain simulation of n0 steps (the mirrored machine for dir R) that counts chunk exits:
//!   m  = number of chunk exits at cumulative step <= n0,
//!   k  = n0 - (step of the m-th exit),
//!   nl = head - leftmost visited cell, nr = rightmost visited cell - head (at that exit).
//! These are the list lengths of busycoq's `iter_N (cstep_o t) T starting`, so the checker
//! rebuilds exactly the ctape the original checker computes. The values are hints: wrong ones
//! can only make the Coq check fail. Independent of the decider (same rules as
//! tools/bouncers/pfparams.c).

const KN: i64 = 10;

/// (m, k, nl, nr) for `tm` (standard text format) in direction `dir` ('L' or 'R') after `n0`
/// steps; None if the machine halts before n0 steps or the text does not parse.
pub fn pf_params(tm: &str, dir: char, n0: u64) -> Option<(u64, u64, u64, u64)> {
    let groups: Vec<&[u8]> = tm.split('_').map(|g| g.as_bytes()).collect();
    if groups.is_empty() || groups.len() > 7 {
        return None;
    }
    // (write, move, next) per (state, symbol); next = 255 means halt
    let mut tr = [[(0u8, 0i64, 255u8); 2]; 7];
    for (q, g) in groups.iter().enumerate() {
        if g.len() != 6 {
            return None;
        }
        for b in 0..2 {
            let t = &g[3 * b..3 * b + 3];
            if t[0] == b'-' {
                continue;
            }
            let w = match t[0] {
                b'0' => 0,
                b'1' => 1,
                _ => return None,
            };
            let mut mv = match t[1] {
                b'L' => -1,
                b'R' => 1,
                _ => return None,
            };
            if dir == 'R' {
                mv = -mv;
            }
            if !(b'A'..=b'G').contains(&t[2]) {
                return None;
            }
            tr[q][b] = (w, mv, t[2] - b'A');
        }
    }
    let mut tape: Vec<u8> = vec![0; 1 << 16];
    let mut off: i64 = (tape.len() / 2) as i64; // tape index of cell 0
    let (mut pos, mut mn, mut mx, mut chunk) = (0i64, 0i64, 0i64, 0i64);
    let mut q = 0usize;
    let (mut t, mut tm_exit, mut m, mut nl, mut nr) = (0u64, 0u64, 0u64, 0i64, 0i64);
    while t < n0 {
        let i = (off + pos) as usize;
        let b = tape[i] as usize;
        let (w, mv, nx) = tr[q][b];
        if nx == 255 {
            return None;
        }
        tape[i] = w;
        pos += mv;
        q = nx as usize;
        t += 1;
        if pos < mn {
            mn = pos;
        }
        if pos > mx {
            mx = pos;
        }
        if off + pos < 0 || off + pos >= tape.len() as i64 {
            // grow by doubling, keeping the contents centered
            let n = tape.len();
            let mut nt = vec![0u8; 2 * n];
            nt[n / 2..n / 2 + n].copy_from_slice(&tape);
            tape = nt;
            off += (n / 2) as i64;
        }
        let ch = pos.div_euclid(KN);
        if ch != chunk {
            chunk = ch;
            m += 1;
            tm_exit = t;
            nl = pos - mn;
            nr = mx - pos;
        }
    }
    Some((m, n0 - tm_exit, nl as u64, nr as u64))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn l1_values() {
        // values computed independently by tools/bouncers/pfparams.c and checked by Coq
        assert_eq!(
            pf_params("1RB0RD_1RC1LD_1LD---_1RG0LE_1RD1LF_0LD1LA_1RA0RE", 'R', 448598891),
            Some((44859728, 4, 3, 7389))
        );
        assert_eq!(pf_params("1RB0LC_1LA1LE_0RD---_0LB0LF_1LF1RE_1RG1LD_1LB0RG", 'L', 0), Some((0, 0, 0, 0)));
    }
}
