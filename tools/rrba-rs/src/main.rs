//! rrba-rs: drop-in replacement of tools/rrba/main.ml (rrba72) - the RRBA72 decider `decide_loop2`.
//!
//! usage: rrba-rs [--no-limit] [--only NAME] [--oracle plain|trace|dump] [--slow-run0] CONFIGS < machines
//!   default        : the rrba72 cascade, one row per machine (tm, DECIDED|UNDECIDED, config, attempts, cpu)
//!   --no-limit     : ignore the CPU limits of CONFIGS
//!   --only NAME    : use only the config NAME
//!   --oracle MODE  : like rrba-rs/oracle/oracle CONFIGS MODE (every config, no cascade, no limit), for diffing
//!   --slow-run0    : use the literal phase-A implementation

mod check;
mod common;
mod decide;
mod interp;
mod loops;
mod rule0;
mod rule2;
#[cfg(feature = "sampler")]
mod sampler;
mod run0_fast;
mod run0_lit;
mod solve;
mod tm;

use common::*;
use decide::*;
use std::io::{BufRead, Write};

/// fatal error (bad arguments or configuration file): message and exit status 2, like an uncaught OCaml
/// exception in rrba72
fn die(msg: &str) -> ! {
    eprintln!("rrba-rs: {}", msg);
    std::process::exit(2)
}

/// OCaml `int_of_string` (runtime/ints.c parse_intnat, nbits = 63): optional sign, optional 0x/0o/0b/0u
/// prefix, '_' allowed after the first digit, no whitespace. Returns the value mod 2^63 (= `Uint63.of_int`)
/// or None where OCaml raises Failure.
fn ocaml_int_of_string(s: &[u8]) -> Option<u64> {
    let mut p = 0;
    let mut neg = false;
    match s.first() {
        Some(b'-') => {
            neg = true;
            p += 1
        }
        Some(b'+') => p += 1,
        _ => {}
    }
    let (mut base, mut signed) = (10u64, true);
    if s.get(p) == Some(&b'0') {
        match s.get(p + 1) {
            Some(b'x' | b'X') => (base, signed, p) = (16, false, p + 2),
            Some(b'o' | b'O') => (base, signed, p) = (8, false, p + 2),
            Some(b'b' | b'B') => (base, signed, p) = (2, false, p + 2),
            Some(b'u' | b'U') => (base, signed, p) = (10, false, p + 2),
            _ => {}
        }
    }
    let digit = |c: u8| -> Option<u64> {
        let d = match c {
            b'0'..=b'9' => c - b'0',
            b'a'..=b'f' => c - b'a' + 10,
            b'A'..=b'F' => c - b'A' + 10,
            _ => return None,
        } as u64;
        (d < base).then_some(d)
    };
    let mut res = digit(*s.get(p)?)?;
    p += 1;
    while p < s.len() {
        let c = s[p];
        p += 1;
        if c == b'_' {
            continue;
        }
        let d = digit(c)?;
        res = res.checked_mul(base)?.checked_add(d)?;
    }
    let lim = 1u64 << 62;
    if signed {
        if (!neg && res >= lim) || (neg && res > lim) {
            return None;
        }
    } else if res >= 1u64 << 63 {
        return None;
    }
    Some(if neg { res.wrapping_neg() & MASK } else { res & MASK })
}

/// OCaml `float_of_string` for decimal input: '_' removed, leading C whitespace skipped (strtod), the rest
/// must be a whole number literal. Hexadecimal floats are not supported (rejected).
fn ocaml_float_of_string(s: &[u8]) -> Option<f64> {
    let t: Vec<u8> = s.iter().copied().filter(|&c| c != b'_').collect();
    let t = std::str::from_utf8(&t).ok()?;
    let t = t.trim_start_matches([' ', '\t', '\n', '\x0b', '\x0c', '\r']);
    if t.len() >= 2 && (t.contains("0x") || t.contains("0X")) {
        return None;
    }
    t.parse::<f64>().ok()
}

/// The CPU limit of rrba72: `Unix.setitimer ITIMER_VIRTUAL` with it_value = lim. The float is cut into
/// (sec, usec) = ((long) lim, (long) (1e6 * (lim - sec))); (0, 0) turns the timer off (no limit) and a negative
/// part (or a value that is not a finite long) makes setitimer fail. Some(INFINITY) = no limit; None = invalid.
fn ocaml_limit(lim: f64) -> Option<f64> {
    if !lim.is_finite() || lim <= -1.0 || lim >= 9.2e18 {
        return None;
    }
    let sec = lim.trunc();
    let usec = (1e6 * (lim - sec)).trunc();
    if sec < 0.0 || usec < 0.0 {
        return None;
    }
    if sec == 0.0 && usec == 0.0 {
        return Some(f64::INFINITY);
    }
    Some(lim)
}

/// The configuration file, read like main.ml: lines split at '\n' only (a '\r' stays in the line), empty
/// lines and lines starting with '#' skipped, exactly 8 tab-separated fields, integers as OCaml
/// `int_of_string`, the limit as `float_of_string`. Errors exit with status 2.
fn read_cfgs(path: &str) -> Vec<Params> {
    let text = std::fs::read(path).unwrap_or_else(|e| die(&format!("cannot read {}: {}", path, e)));
    let mut v = Vec::new();
    let mut lines: Vec<&[u8]> = text.split(|&c| c == b'\n').collect();
    if text.last() == Some(&b'\n') || text.is_empty() {
        lines.pop();
    }
    for l in lines {
        if l.is_empty() || l[0] == b'#' {
            continue;
        }
        let ls = String::from_utf8_lossy(l);
        let f: Vec<&[u8]> = l.split(|&c| c == b'\t').collect();
        if f.len() != 8 {
            die(&format!("bad config line: {}", ls));
        }
        let int = |x: &[u8]| ocaml_int_of_string(x).unwrap_or_else(|| die(&format!("bad integer in config line: {}", ls)));
        let (b0, b1, ns, k, max_t) = (int(f[1]), int(f[2]), int(f[3]), int(f[5]), int(f[6]));
        let loop1 = match f[4] {
            b"1" => true,
            b"0" => false,
            _ => die(&format!("bad loop1 in {}", ls)),
        };
        let lim = ocaml_float_of_string(f[7]).unwrap_or_else(|| die(&format!("bad limit in config line: {}", ls)));
        let lim = ocaml_limit(lim)
            .unwrap_or_else(|| die(&format!("limit not accepted by setitimer in config line: {}", ls)));
        let name = String::from_utf8(f[0].to_vec()).unwrap_or_else(|_| die(&format!("config name is not UTF-8: {}", ls)));
        // nat_of_int: n <= 0 -> O (the OCaml int is the 63-bit signed value)
        let nsi = signed(ns);
        v.push(Params {
            name,
            b0,
            b1,
            n_skip: if nsi <= 0 { 0 } else { usize::try_from(nsi).unwrap_or(usize::MAX) },
            loop1,
            k,
            max_t,
            lim,
        });
    }
    v
}

/// OCaml `String.trim`: strips only ' ', '\t', '\n', '\r' and '\x0c' at both ends
fn ocaml_trim(s: &[u8]) -> &[u8] {
    let ws = |c: &u8| matches!(*c, b' ' | b'\t' | b'\n' | b'\r' | 0x0c);
    let a = s.iter().position(|c| !ws(c)).unwrap_or(s.len());
    let b = s.iter().rposition(|c| !ws(c)).map_or(a, |i| i + 1);
    &s[a..b]
}

struct Opts {
    no_limit: bool,
    only: Option<String>,
    oracle: Option<TraceMode>,
    imp: Run0Impl,
    cfg_path: String,
}

fn usage() -> ! {
    eprintln!("usage: rrba-rs [--no-limit] [--only NAME] [--oracle plain|trace|dump] [--slow-run0] CONFIGS < machines");
    std::process::exit(2)
}

fn parse_args() -> Opts {
    let mut o = Opts { no_limit: false, only: None, oracle: None, imp: Run0Impl::Fast, cfg_path: String::new() };
    let a: Vec<String> = std::env::args_os().skip(1).map(|s| s.to_string_lossy().into_owned()).collect();
    let mut i = 0;
    let mut pos = Vec::new();
    while i < a.len() {
        match a[i].as_str() {
            "--no-limit" => o.no_limit = true,
            "--only" => {
                i += 1;
                o.only = Some(a.get(i).cloned().unwrap_or_else(|| usage()));
            }
            "--oracle" => {
                i += 1;
                o.oracle = Some(match a.get(i).map(|s| s.as_str()) {
                    Some("plain") => TraceMode::Plain,
                    Some("trace") => TraceMode::Trace,
                    Some("dump") => TraceMode::Dump,
                    _ => usage(),
                });
            }
            "--slow-run0" => o.imp = Run0Impl::Literal,
            s if s.starts_with("--") => usage(),
            s => pos.push(s.to_string()),
        }
        i += 1;
    }
    if pos.len() != 1 {
        usage();
    }
    o.cfg_path = pos.pop().unwrap();
    o
}

/// write errors: a closed pipe ends the program quietly; anything else (e.g. disk full) exits with status 1
fn ok_or_exit(r: std::io::Result<()>) {
    if let Err(e) = r {
        if e.kind() == std::io::ErrorKind::BrokenPipe {
            std::process::exit(0);
        }
        eprintln!("rrba-rs: write error: {}", e);
        std::process::exit(1);
    }
}

fn verdict(r: &R<bool>) -> &'static str {
    match r {
        Ok(true) => "NONHALT",
        Ok(false) => "fail",
        Err(_) => "TIMEOUT",
    }
}

fn work(o: Opts) {
    let mut cfgs = read_cfgs(&o.cfg_path);
    if cfgs.is_empty() {
        die("no configuration");
    }
    if let Some(n) = &o.only {
        cfgs.retain(|c| &c.name == n);
        if cfgs.is_empty() {
            die(&format!("unknown configuration {} (--only)", n));
        }
    }
    let stdin = std::io::stdin();
    let mut inp = stdin.lock();
    let stdout = std::io::stdout();
    let mut out = stdout.lock();
    let mut line: Vec<u8> = Vec::new();
    loop {
        // input_line + String.trim of main.ml, on bytes
        line.clear();
        match inp.read_until(b'\n', &mut line) {
            Ok(0) => break,
            Ok(_) => {}
            Err(e) => die(&format!("read error: {}", e)),
        }
        if line.last() == Some(&b'\n') {
            line.pop();
        }
        let m = ocaml_trim(&line);
        if m.is_empty() {
            continue;
        }
        let ms = String::from_utf8_lossy(m);
        let tm = tm::Tm::from_bytes(m);
        if let Some(mode) = o.oracle {
            for c in &cfgs {
                set_deadline(f64::INFINITY);
                let mut tr = String::new();
                let r = decide(&tm, c, o.imp, mode, &mut tr);
                if let Err(e) = r.res {
                    eprintln!("# {:?}\t{}\t{}", e, ms, c.name);
                }
                let ts: Vec<String> = r.times.iter().map(|t| format!("{:.6}", t)).collect();
                ok_or_exit(write!(out, "{}", tr));
                ok_or_exit(out.write_all(m));
                ok_or_exit(writeln!(out, "\t{}\t{}\t{}\t{}", c.name, verdict(&r.res), r.stage, ts.join(",")));
                ok_or_exit(out.flush());
            }
            continue;
        }
        let t0 = cpu();
        let mut att: Vec<String> = Vec::new();
        let mut decided: Option<&str> = None;
        for c in &cfgs {
            let s = cpu();
            if o.no_limit {
                set_deadline(f64::INFINITY);
            } else {
                set_deadline(cpu_times().0 + c.lim); // lim = INFINITY: no limit (setitimer 0)
            }
            let mut tr = String::new();
            let r = decide(&tm, c, o.imp, TraceMode::Plain, &mut tr);
            if let Err(Stop::Overflow) = r.res {
                eprintln!("# Overflow\t{}\t{}\t{}", ms, c.name, r.stage);
            }
            att.push(format!("{}={}/{:.3}", c.name, verdict(&r.res), cpu() - s));
            if r.res == Ok(true) {
                decided = Some(&c.name);
                break;
            }
        }
        let (st, cn) = match decided {
            Some(n) => ("DECIDED", n),
            None => ("UNDECIDED", "-"),
        };
        ok_or_exit(out.write_all(m));
        ok_or_exit(writeln!(out, "\t{}\t{}\t{}\t{:.3}", st, cn, att.join(","), cpu() - t0));
        ok_or_exit(out.flush());
    }
}

fn main() {
    let o = parse_args();
    #[cfg(feature = "sampler")]
    let sp = std::env::var("RRBA_SAMPLE").ok();
    #[cfg(feature = "sampler")]
    if sp.is_some() {
        sampler::start();
    }
    let h = std::thread::Builder::new().stack_size(1 << 30).spawn(move || work(o)).expect("spawn");
    let r = h.join();
    #[cfg(feature = "sampler")]
    if let Some(p) = sp {
        sampler::stop(&p);
    }
    if r.is_err() {
        std::process::exit(1);
    }
}
