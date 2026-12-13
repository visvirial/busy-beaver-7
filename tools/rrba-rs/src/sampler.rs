//! Tiny in-process CPU sampler (profiling builds only, feature "sampler"): SIGPROF every 1 ms of CPU time
//! records the interrupted IP plus up to 15 frame-pointer return addresses. Needs
//! `-C force-frame-pointers=yes -C relocation-model=static`; resolve with tools/prof_resolve.py.

use std::sync::atomic::{AtomicUsize, Ordering};

const DEPTH: usize = 16;
const CAP: usize = 400_000;
static mut BUF: [u64; DEPTH * CAP] = [0; DEPTH * CAP];
static N: AtomicUsize = AtomicUsize::new(0);

#[repr(C)]
struct SigAction {
    handler: usize,
    mask: [u64; 16],
    flags: i32,
    restorer: usize,
}
#[repr(C)]
struct Tv {
    s: i64,
    us: i64,
}
#[repr(C)]
struct Itv {
    i: Tv,
    v: Tv,
}
extern "C" {
    fn sigaction(sig: i32, act: *const SigAction, old: *mut SigAction) -> i32;
    fn setitimer(w: i32, n: *const Itv, o: *mut Itv) -> i32;
}

extern "C" fn handler(_sig: i32, _info: *mut u8, ctx: *mut u8) {
    let k = N.fetch_add(1, Ordering::Relaxed);
    if k >= CAP {
        return;
    }
    unsafe {
        let gregs = ctx.add(40) as *const u64;
        let rip = *gregs.add(16);
        let mut rbp = *gregs.add(10);
        let base = k * DEPTH;
        let buf = std::ptr::addr_of_mut!(BUF) as *mut u64;
        *buf.add(base) = rip;
        let mut j = 1;
        while j < DEPTH {
            if rbp == 0 || rbp & 7 != 0 {
                break;
            }
            let ret = *((rbp + 8) as *const u64);
            let next = *(rbp as *const u64);
            *buf.add(base + j) = ret;
            j += 1;
            if next <= rbp || next - rbp > (1 << 24) {
                break;
            }
            rbp = next;
        }
    }
}

pub fn start() {
    unsafe {
        let a = SigAction { handler: handler as usize, mask: [0; 16], flags: 4 | 0x10000000, restorer: 0 };
        sigaction(27, &a, std::ptr::null_mut());
        let t = Itv { i: Tv { s: 0, us: 1000 }, v: Tv { s: 0, us: 1000 } };
        setitimer(2, &t, std::ptr::null_mut());
    }
}

pub fn stop(path: &str) {
    unsafe {
        let t = Itv { i: Tv { s: 0, us: 0 }, v: Tv { s: 0, us: 0 } };
        setitimer(2, &t, std::ptr::null_mut());
        let n = N.load(Ordering::Relaxed).min(CAP);
        let buf = std::ptr::addr_of!(BUF) as *const u64;
        let s = std::slice::from_raw_parts(buf as *const u8, n * DEPTH * 8);
        std::fs::write(path, s).expect("write samples");
    }
}
