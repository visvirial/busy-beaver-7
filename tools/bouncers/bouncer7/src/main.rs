//! bouncer7: batch CLI around the 7-state port of beaver's bouncers decider.
//!
//! Usage: bouncer7 [options] INPUT [OUTPUT.tsv]
//!   INPUT: one TM per line (standard format, first whitespace-separated
//!   field; blank lines and lines starting with '#' are skipped).
//!   OUTPUT: TSV (default stdout), one row per TM, in input order.
//!
//! Options:
//!   --time-limit N      base steps of the concrete run      (default 250000)
//!   --space-limit N     tape buffer cells, head starts mid  (default 1024)
//!   --cycle-limit N     base-step budget of one symbolic cycle check
//!                       (default: = time-limit, as upstream)
//!   --max-candidates N  cap on progression candidates tried (default 0 = no cap)
//!   --threads N         worker threads                      (default 1)
//!   --triples T         first (upstream) | last | both: which record triple of
//!                       each progression is split           (default first)
//!   --split A           greedy (upstream) | dp | both        (default greedy)
//!   --cycle-factor X    per-candidate symbolic budget = min(cycle-limit,
//!                       X*(t2-t1)+1000); 0 = upstream        (default 0)
//!   --max-record-mb N   cap on stored record tapes (MiB), 0 = none (default 0)
//!   --certs FILE        also write one certificate line per DECIDED machine:
//!                       `tm dir n0 n1 [(w,r);...] [(k,n);...]`, i.e. the
//!                       arguments of Coq `verify_bouncer tm dir n0 n1 split shifts`
//!   --pf                with --certs: insert the four parameters `m k nl nr` of the
//!                       chunked n0 prefix after n1 (`tm dir n0 n1 m k nl nr [..] [..]`),
//!                       the arguments of Coq `verify_bouncer_pf72` (coq/framework/
//!                       BouncersPF.v); computed by a separate simulation of n0 steps
//!                       of each DECIDED machine (src/pf.rs)
//!   --upstream          shorthand for the upstream limits (1024 / 250000)

mod bouncers;
mod pf;
mod turing;

use bouncers::{decide_bouncer, Cert, FailReason, Params, Stats};
use std::fs::File;
use std::io::{self, BufRead, BufReader, BufWriter, Write};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::Instant;
use turing::TM;

const HEADER: &str = "tm\tresult\tdir\tn0\tn1\tsplit\tshifts\treason\tstate\tperiod\ttriple_off\tsplit_algo\tnsplit\tnshift\tcycle_base_steps\trecords\tsim_steps\tcandidates\tsplit_ok\ttime_s";

fn fmt_pairs<A: std::fmt::Display, B: std::fmt::Display>(
    it: impl Iterator<Item = (A, B)>,
    sep: &str,
    pre: &str,
    post: &str,
    pair_sep: &str,
) -> String {
    let v: Vec<String> = it.map(|(a, b)| format!("{pre}{a}{pair_sep}{b}{post}")).collect();
    v.join(sep)
}

pub fn coq_split(cert: &Cert) -> String {
    format!(
        "[{}]",
        fmt_pairs(cert.tape_split.iter().copied(), "; ", "(", ")", ", ")
    )
}

pub fn coq_shifts(cert: &Cert) -> String {
    format!(
        "[{}]",
        fmt_pairs(
            cert.shift_rules.iter().map(|r| (r.tail_len, r.steps_taken)),
            "; ",
            "(",
            ")",
            ", "
        )
    )
}

fn tsv_pairs<A: std::fmt::Display, B: std::fmt::Display>(it: impl Iterator<Item = (A, B)>) -> String {
    let s = fmt_pairs(it, ";", "", "", ",");
    if s.is_empty() {
        "-".to_string()
    } else {
        s
    }
}

fn row(tm: &str, res: &Result<Cert, FailReason>, stats: &Stats, secs: f64, pfp: bool) -> (String, Option<String>) {
    let common = format!(
        "{}\t{}\t{}\t{}\t{:.6}",
        stats.records, stats.sim_steps, stats.candidates, stats.split_ok, secs
    );
    match res {
        Ok(c) => {
            let line = format!(
                "{tm}\tDECIDED\t{}\t{}\t{}\t{}\t{}\t-\t{}\t{}\t{}\t{}\t{}\t{}\t{}\t{common}",
                c.dir,
                c.run_steps,
                c.cycle_steps,
                tsv_pairs(c.tape_split.iter().copied()),
                tsv_pairs(c.shift_rules.iter().map(|r| (r.tail_len, r.steps_taken))),
                c.meta.state.map(|q| q.to_string()).unwrap_or("-".into()),
                c.meta.period,
                c.meta.triple_offset,
                c.meta.split_algo,
                c.tape_split.len(),
                c.shift_rules.len(),
                c.meta.cycle_base_steps,
            );
            let pfs = if pfp {
                let d = c.dir.to_string().chars().next().unwrap_or('L');
                match pf::pf_params(tm, d, c.run_steps) {
                    Some((m, k, nl, nr)) => format!(" {m} {k} {nl} {nr}"),
                    // cannot happen for a DECIDED machine (it runs n0 steps without halting);
                    // a malformed line makes the certificate parsers reject it loudly
                    None => " ? ? ? ?".to_string(),
                }
            } else {
                String::new()
            };
            let cert = format!(
                "{tm} {} {} {}{pfs} {} {}",
                c.dir,
                c.run_steps,
                c.cycle_steps,
                coq_split(c),
                coq_shifts(c)
            );
            (line, Some(cert))
        }
        Err(r) => {
            let result = if *r == FailReason::Halted { "HALT" } else { "UNDECIDED" };
            (
                format!("{tm}\t{result}\t-\t-\t-\t-\t-\t{r:?}\t-\t-\t-\t-\t-\t-\t-\t{common}"),
                None,
            )
        }
    }
}

fn process(line: &str, params: &Params, pfp: bool) -> (String, Option<String>) {
    let t0 = Instant::now();
    match line.parse::<TM>() {
        Ok(tm) => {
            let (res, stats) = decide_bouncer(&tm, params);
            let secs = t0.elapsed().as_secs_f64(); // decider time only (time_s column unchanged by --pf)
            row(line, &res, &stats, secs, pfp)
        }
        Err(e) => (
            format!("{line}\tERROR\t-\t-\t-\t-\t-\tParse({e})\t-\t-\t-\t-\t-\t-\t-\t0\t0\t0\t0\t0"),
            None,
        ),
    }
}

fn param_str(p: &Params) -> String {
    format!(
        "time_limit={} space_limit={} cycle_limit={} cycle_factor={} max_candidates={} triples={:?} split={:?} max_record_bytes={}",
        p.time_limit, p.space_limit, p.cycle_limit, p.cycle_factor, p.max_candidates, p.triples, p.split, p.max_record_bytes
    )
}

fn usage() -> ! {
    eprintln!(
        "usage: bouncer7 [--time-limit N] [--space-limit N] [--cycle-limit N] \
         [--max-candidates N] [--threads N] [--triples first|last|both] [--split greedy|dp|both] [--cycle-factor X] [--max-record-mb N] [--certs FILE] [--pf] [--upstream] INPUT [OUTPUT.tsv]"
    );
    std::process::exit(64)
}

fn main() -> io::Result<()> {
    let mut params = Params::UPSTREAM;
    let mut cycle_limit: Option<u64> = None;
    let mut threads = 1usize;
    let mut certs_path: Option<String> = None;
    let mut pfp = false;
    let mut pos: Vec<String> = vec![];

    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        let mut num = |name: &str| -> u64 {
            args.next()
                .and_then(|v| v.replace('_', "").parse::<f64>().ok())
                .map(|v| v as u64)
                .unwrap_or_else(|| {
                    eprintln!("{name} needs a number");
                    usage()
                })
        };
        match a.as_str() {
            "--time-limit" => params.time_limit = num("--time-limit"),
            "--space-limit" => params.space_limit = num("--space-limit") as usize,
            "--cycle-limit" => cycle_limit = Some(num("--cycle-limit")),
            "--max-candidates" => params.max_candidates = num("--max-candidates") as usize,
            "--cycle-factor" => {
                params.cycle_factor = args.next().and_then(|v| v.parse().ok()).unwrap_or_else(|| usage())
            }
            "--max-record-mb" => params.max_record_bytes = (num("--max-record-mb") as usize) << 20,
            "--threads" => threads = num("--threads").max(1) as usize,
            "--upstream" => {
                params = Params { max_candidates: params.max_candidates, ..Params::UPSTREAM };
            }
            "--triples" => {
                params.triples = match args.next().as_deref() {
                    Some("first") => bouncers::Triples::First,
                    Some("last") => bouncers::Triples::Last,
                    Some("both") => bouncers::Triples::FirstLast,
                    _ => usage(),
                }
            }
            "--split" => {
                params.split = match args.next().as_deref() {
                    Some("greedy") => bouncers::SplitAlgo::Greedy,
                    Some("dp") => bouncers::SplitAlgo::Dp,
                    Some("both") => bouncers::SplitAlgo::Both,
                    _ => usage(),
                }
            }
            "--certs" => certs_path = Some(args.next().unwrap_or_else(|| usage())),
            "--pf" => pfp = true,
            "-h" | "--help" => usage(),
            s if s.starts_with("--") => usage(),
            _ => pos.push(a),
        }
    }
    params.cycle_limit = cycle_limit.unwrap_or(params.time_limit);
    if pos.is_empty() || pos.len() > 2 {
        usage();
    }

    let input: Box<dyn BufRead> = if pos[0] == "-" {
        Box::new(BufReader::new(io::stdin()))
    } else {
        Box::new(BufReader::new(File::open(&pos[0])?))
    };
    let mut out: Box<dyn Write> = match pos.get(1) {
        Some(p) => Box::new(BufWriter::new(File::create(p)?)),
        None => Box::new(BufWriter::new(io::stdout())),
    };
    let mut certs: Option<BufWriter<File>> = match &certs_path {
        Some(p) => Some(BufWriter::new(File::create(p)?)),
        None => None,
    };

    eprintln!(
        "bouncer7: {} threads={}", param_str(&params), threads
    );
    writeln!(out, "# params {}", param_str(&params))?;
    writeln!(out, "{HEADER}")?;

    let t_start = Instant::now();
    let (mut n, mut n_dec, mut n_halt) = (0usize, 0usize, 0usize);
    let mut lines = input.lines();
    const CHUNK: usize = 8192;
    loop {
        let mut chunk: Vec<String> = Vec::with_capacity(CHUNK);
        for l in lines.by_ref() {
            let l = l?;
            let t = l.trim();
            if t.is_empty() || t.starts_with('#') {
                continue;
            }
            chunk.push(t.split_whitespace().next().unwrap().to_string());
            if chunk.len() == CHUNK {
                break;
            }
        }
        if chunk.is_empty() {
            break;
        }
        let results: Vec<Mutex<Option<(String, Option<String>)>>> =
            (0..chunk.len()).map(|_| Mutex::new(None)).collect();
        let next = AtomicUsize::new(0);
        std::thread::scope(|s| {
            for _ in 0..threads {
                s.spawn(|| loop {
                    let i = next.fetch_add(1, Ordering::Relaxed);
                    if i >= chunk.len() {
                        break;
                    }
                    let r = process(&chunk[i], &params, pfp);
                    *results[i].lock().unwrap() = Some(r);
                });
            }
        });
        for r in results {
            let (line, cert) = r.into_inner().unwrap().unwrap();
            n += 1;
            if line.split('\t').nth(1) == Some("HALT") {
                n_halt += 1;
            }
            if let Some(c) = cert {
                n_dec += 1;
                if let Some(w) = certs.as_mut() {
                    writeln!(w, "{c}")?;
                }
            }
            writeln!(out, "{line}")?;
        }
        out.flush()?;
    }
    let el = t_start.elapsed().as_secs_f64();
    eprintln!(
        "bouncer7: {n} machines, {n_dec} DECIDED, {n_halt} HALT, {} UNDECIDED/ERROR, {:.2} s wall, {:.2} machines/s",
        n - n_dec - n_halt,
        el,
        n as f64 / el
    );
    Ok(())
}
