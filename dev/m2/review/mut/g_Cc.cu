// gpulin (M2, v4): CUDA batch decider for cyclers / translated cyclers over a mixed batch of 2-symbol TMs (<= 7 states).
// Semantics = linref3.c (CPU reference) bit for bit; see the header there for the detector definition:
//   C  cycler slot: FULL-tape snapshot at steps 0,1,2,..,2^k < LINBUDGET, checked when state and head position
//      repeat (filters: head word + incremental position-aware tape hash, then an exact word compare of [L,R]),
//   R/L right/left time slots (full-tape snapshot at the first record after each 2^k, checked at later records),
//   r/l right/left count slots (K cells at the head at record number 2^j, checked at later records),
//   grace: existing snapshots stay checked until max(2^K, LINEND) (default LINEND = MAXSTEPS).
// Every check is the Lin-recurrence criterion of bb7sim.c / verify_lin.py.
// M2 changes vs M1 (gpulin_m1.cu): full-tape C slot (KC ignored), grace window, ring-buffered streaming of the input
// with per-chunk output files (atomic tmp+rename, finished chunks skipped on restart), memory cap on the slot count,
// <7-state inputs padded with halting transitions, malformed lines reported as BADTM (no abort).
// Layout: one thread = one slot; a slot runs machines from a global queue (atomicAdd) one after another.
// Tape bit-packed in 64-bit words (cell x at bit x+off); the head word and its two neighbours live in
// registers; the buffer is re-centred by whole words when the head reaches the margin; OUT when R-L+1 > SPANMAX.
// usage: gpulin [-o OUTDIR] [-c CHUNK] [-n NCHUNKS] [-E LINEND] [-M MEM_MB]
//               TMFILE MAXSTEPS LINBUDGET SPANMAX K KC [SLOTS=20480] [STEPS_PER_LAUNCH=2^24] [BLOCK=64] [HASH=1]
//   without -o: results on stdout in input order (tm status steps t0 p d q a b L R hash src), same as linref3.c.
//   with -o: OUTDIR/chunk_NNNNNN.tsv per CHUNK input machines (default 65536), written as .tmp then renamed;
//            chunks whose .tsv exists are skipped. NCHUNKS (default 4) chunks are resident on the GPU at once.
//   SLOTS is reduced so that the device memory stays <= MEM_MB (default 6000).
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <deque>
#include <chrono>
#include <unistd.h>
#include <fcntl.h>
typedef unsigned long long u64;
typedef long long i64;
#define CK(x) do{cudaError_t e_=(x); if(e_!=cudaSuccess){fprintf(stderr,"CUDA %s at %s:%d\n",cudaGetErrorString(e_),__FILE__,__LINE__); exit(1);} }while(0)
enum { ST_UNKNOWN = 0, ST_TC, ST_CYCLER, ST_HALT, ST_OUT };

struct Res { i64 steps, t0, p, d, a, b, L, R; u64 hash; int status, q, src, pad; };
struct Rec { i64 step; u64 edge; int ok, q, h, ext, lo, hi, soff, pad; };  // one snapshot slot
struct Slot {
  i64 step, c_next, nrR, nrL, r_next, l_next, c_step;
  u64 t0, t1, c_edge, hsh, pw, c_hsh;  // hsh = sum_k T[k]*HR^(k-off/64) mod 2^64 (word under the head excluded), pw = HR^(wi-off/64)
  Rec RT, RC, LT, LC;
  int mid, q, h, off, L, R, lin_on, snap_on, pendR, pendL;
  int c_q, c_h, mr, Ml, c_lo, c_hi, c_soff;  // mr/Ml: min/max head since the last right/left record
};

#define HR 0x9E3779B97F4A7C15ull
__constant__ u64 HRI;  // HR^-1 mod 2^64
__device__ __forceinline__ u64 get64(const u64* B, int nw, i64 bit) {
  i64 w0 = bit >> 6; int sh = (int)(bit & 63);
  u64 lo = (w0 >= 0 && w0 < nw) ? B[w0] : 0ull;
  if (sh == 0) return lo;
  u64 hi = (w0 + 1 >= 0 && w0 + 1 < nw) ? B[w0 + 1] : 0ull;
  return (lo >> sh) | (hi << (64 - sh));
}
__device__ __forceinline__ u64 mrange(i64 x, i64 lo, i64 hi) {  // bits i with lo <= x+i <= hi
  if (hi < x || lo > x + 63) return 0ull;
  int li = lo > x ? (int)(lo - x) : 0; int hi_ = hi < x + 63 ? (int)(hi - x) : 63;
  return (~0ull >> (63 - hi_)) & (~0ull << li);
}

__global__ void kern(Slot* S, Res* RS, const u64* TB, unsigned qlimit, unsigned RB, unsigned* qhead, u64* tapeAll, u64* rtAll,
                     u64* ltAll, u64* rcAll, u64* lcAll, u64* ctAll, int TW, int KW, i64 maxsteps, i64 linbudget, i64 linend,
                     int spanmax, i64 budget, int dohash, int nslots) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x; if (tid >= nslots) return;
  Slot s = S[tid];
  u64* T = tapeAll + (size_t)tid * TW;
  u64* RTB = rtAll + (size_t)tid * TW; u64* LTB = ltAll + (size_t)tid * TW; u64* CTB = ctAll + (size_t)tid * TW;
  u64* RCB = rcAll + (size_t)tid * KW; u64* LCB = lcAll + (size_t)tid * KW;
  const int K = KW * 64;
  i64 left = budget;
  while (true) {
    if (s.mid < 0) {  // fetch next machine (indices >= qlimit are discarded; the host clamps qhead after the launch)
      if (*(volatile unsigned*)qhead >= qlimit) break;
      unsigned m = atomicAdd(qhead, 1u);
      if (m >= qlimit) break;
      s.mid = (int)m; unsigned ri = m % RB; s.t0 = TB[2 * (size_t)ri]; s.t1 = TB[2 * (size_t)ri + 1];
      s.step = 0; s.q = 0; s.h = 0; s.off = TW * 32; s.L = 0; s.R = 0; s.lin_on = linbudget > 0; s.snap_on = s.lin_on;
      s.RT.ok = s.RC.ok = s.LT.ok = s.LC.ok = 0;
      s.RT.ext = s.RC.ext = s.LT.ext = s.LC.ext = 0;
      s.nrR = s.nrL = 0; s.r_next = s.l_next = 1; s.c_next = 1; s.pendR = s.pendL = 0;
      s.c_q = 0; s.c_h = 0; s.mr = 0; s.Ml = 0; s.c_lo = 0; s.c_hi = 0; s.c_soff = s.off; s.c_step = 0; s.c_edge = 0; s.hsh = 0; s.pw = 1; s.c_hsh = 0;
      if (s.lin_on) { CTB[s.off >> 6] = 0ull; s.pendR = s.pendL = 1; }  // C snapshot of the blank tape at step 0
    }
    int status = -1; Res res; res.t0 = -1; res.p = -1; res.d = 0; res.a = 0; res.b = 0; res.q = -1; res.src = '-';
    {
      int q = s.q, h = s.h, off = s.off, L = s.L, R = s.R; i64 step = s.step;
      const u64 t0 = s.t0, t1 = s.t1;
      int wi = (h + off) >> 6; u64 wl = T[wi - 1], w = T[wi], wr = T[wi + 1];
#define FLUSH() do { T[wi - 1] = wl; T[wi] = w; T[wi + 1] = wr; } while (0)
      i64 lim = step + left; if (lim > maxsteps) lim = maxsteps;
      const i64 start = step;
      // hot detector fields in registers (written back below)
      int lin_on = s.lin_on, c_q = s.c_q, c_h = s.c_h, mr = s.mr, Ml = s.Ml; u64 c_edge = s.c_edge, hsh = s.hsh, pw = s.pw, c_hsh = s.c_hsh;
      i64 c_next = s.c_next;
      int eRT = s.RT.ext, eRC = s.RC.ext, eLT = s.LT.ext, eLC = s.LC.ext;
      while (step < lim) {
        int bp = (h + off) & 63; int c = (int)((w >> bp) & 1);
        int idx = q * 2 + c; u64 tt = idx < 8 ? t0 : t1; unsigned e = (unsigned)(tt >> ((idx & 7) * 8)) & 0xffu;
        int ns = e & 7;
        if (ns == 7) { step++; status = ST_HALT; break; }
        w = (w & ~(1ull << bp)) | ((u64)((e >> 4) & 1) << bp);
        h += (e & 8) ? 1 : -1; q = ns; step++;
        int nwi = (h + off) >> 6;
        if (nwi > wi) { hsh += w * pw; pw *= HR; T[wi - 1] = wl; wl = w; w = wr; wi = nwi; wr = T[wi + 1]; hsh -= w * pw; }
        else if (nwi < wi) { hsh += w * pw; pw *= HRI; T[wi + 1] = wr; wr = w; w = wl; wi = nwi; wl = T[wi - 1]; hsh -= w * pw; }
        int recR = 0, recL = 0;
        if (h < L) { L = h; recL = 1; }
        if (h > R) { R = h; recR = 1; }
        if (R - L + 1 > spanmax) { status = ST_OUT; break; }
        if (recL | recR) {
          int bpos = h + off;
          if (bpos < 128 || bpos >= TW * 64 - 128) {  // re-centre by whole words
            FLUSH();
            int target = TW * 32 - (int)(((i64)L + R) / 2);
            int sw = (target - off) / 64;
            int wlo = (L + off) >> 6, whi = (R + off) >> 6;
            if (sw > 0) { for (int k = whi; k >= wlo; k--) T[k + sw] = T[k]; for (int k = wlo; k < wlo + sw && k <= whi; k++) T[k] = 0ull; }
            else if (sw < 0) { for (int k = wlo; k <= whi; k++) T[k + sw] = T[k]; for (int k = whi; k > whi + sw && k >= wlo; k--) T[k] = 0ull; }
            off += sw * 64; wi = (h + off) >> 6; wl = T[wi - 1]; w = T[wi]; wr = T[wi + 1];
          }
        }
        if (!lin_on) continue;
        if (h < mr) mr = h;
        if (h > Ml) Ml = h;
        // ---- cycler slot (full tape; equal tapes have equal head word and hash, so the filters lose nothing) ----
        if (q == c_q && h == c_h && w == c_edge && hsh == c_hsh) {
          FLUSH();
          bool ok = true;
          const int clo = s.c_lo, chi = s.c_hi, cso = s.c_soff;
          for (int k = (L + off) >> 6; k <= (R + off) >> 6; k++) {  // snapshot range lies inside [L,R]; outside it: blank
            i64 x0 = (i64)64 * k - off;
            u64 A = get64(CTB, TW, x0 + cso) & mrange(x0, clo, chi);
            u64 B = T[k] & mrange(x0, L, R);
            if (A != B && k == wi) { ok = false; break; }
          }
          if (ok) { status = ST_CYCLER; res.src = 'C'; res.t0 = s.c_step; res.p = step - s.c_step; res.d = 0; res.q = c_q;
                    res.a = L - c_h; res.b = R - c_h; break; }
        }
        if (step == c_next) {
          if (s.snap_on) {
            if (step < linbudget) {
              FLUSH();
              int wlo = (L + off) >> 6, whi = (R + off) >> 6;
              for (int k = wlo; k <= whi; k++) CTB[k] = T[k];
              s.c_step = step; c_q = q; c_h = h; c_edge = w; c_hsh = hsh; s.c_lo = L; s.c_hi = R; s.c_soff = off; c_next *= 2; s.pendR = s.pendL = 1;
            } else { s.snap_on = 0; c_next = (linend > step ? linend : step) + 1; }
          } else { lin_on = 0; continue; }
        }
        // ---- right record ----
        if (recR) {
          s.nrR++;
          if (mr < eRT) eRT = mr;
          if (mr < eRC) eRC = mr;
          mr = h;
          int o = (h + off) & 63;
          u64 top = o == 63 ? w : ((w << (63 - o)) | (wl >> (o + 1)));  // cells h-63..h (bit 63 = h)
          bool hit = false;
          for (int sl = 0; sl < 2 && !hit; sl++) {
            Rec& r = sl == 0 ? s.RT : s.RC; r.ext = sl == 0 ? eRT : eRC;
            if (!r.ok || q != r.q || r.ext < r.lo) continue;
            int d = h - r.h;
            i64 c0 = (i64)r.h - 63;
            u64 mk = r.ext <= c0 ? ~0ull : (~0ull << (int)(r.ext - c0));
            if ((r.edge ^ top) & mk) continue;  // register filter on the 64 cells at the head
            FLUSH();
            bool ok = true; int k = KW - 1;
            for (;;) {
              if (c0 <= r.ext) break;
              c0 -= 64; k--;
              u64 A = sl == 0 ? get64(RTB, TW, c0 + r.soff) : RCB[k];
              u64 B = get64(T, TW, c0 + d + off);
              u64 m2 = r.ext <= c0 ? ~0ull : (~0ull << (int)(r.ext - c0));
              if ((A ^ B) & m2) { ok = false; break; }
            }
            if (ok) { hit = true; status = ST_TC; res.src = sl == 0 ? 'R' : 'r'; res.t0 = r.step; res.p = step - r.step; res.d = d;
                      res.q = r.q; res.a = r.ext - r.h; res.b = d; }
          }
          if (hit) break;
          if (s.pendR) {
            FLUSH();
            int wlo = (L + off) >> 6, whi = (R + off) >> 6;
            for (int k = wlo; k <= whi; k++) RTB[k] = T[k];
            Rec& r = s.RT; r.ok = 1; r.q = q; r.step = step; r.h = h; r.ext = h; eRT = h; r.lo = L; r.hi = R; r.soff = off; r.edge = top;
            s.pendR = 0;
          }
          if (s.nrR == s.r_next) {
            FLUSH();
            for (int k = 0; k < KW; k++) RCB[k] = get64(T, TW, (i64)h - K + 1 + 64 * k + off);
            Rec& r = s.RC; r.ok = 1; r.q = q; r.step = step; r.h = h; r.ext = h; eRC = h; r.lo = h - K + 1; r.hi = h; r.soff = 0; r.edge = top;
            s.r_next *= 2;
          }
        }
        // ---- left record ----
        if (recL) {
          s.nrL++;
          if (Ml > eLT) eLT = Ml;
          if (Ml > eLC) eLC = Ml;
          Ml = h;
          int o = (h + off) & 63;
          u64 bot = o == 0 ? w : ((w >> o) | (wr << (64 - o)));  // cells h..h+63 (bit 0 = h)
          bool hit = false;
          for (int sl = 0; sl < 2 && !hit; sl++) {
            Rec& r = sl == 0 ? s.LT : s.LC; r.ext = sl == 0 ? eLT : eLC;
            if (!r.ok || q != r.q || r.ext > r.hi) continue;
            int d = h - r.h;
            i64 c0 = r.h;
            u64 mk = r.ext - c0 >= 63 ? ~0ull : (~0ull >> (63 - (int)(r.ext - c0)));
            if ((r.edge ^ bot) & mk) continue;
            FLUSH();
            bool ok = true; int k = 0;
            for (;;) {
              if (c0 + 63 >= r.ext) break;
              c0 += 64; k++;
              u64 A = sl == 0 ? get64(LTB, TW, c0 + r.soff) : LCB[k];
              u64 B = get64(T, TW, c0 + d + off);
              u64 m2 = r.ext - c0 >= 63 ? ~0ull : (~0ull >> (63 - (int)(r.ext - c0)));
              if ((A ^ B) & m2) { ok = false; break; }
            }
            if (ok) { hit = true; status = ST_TC; res.src = sl == 0 ? 'L' : 'l'; res.t0 = r.step; res.p = step - r.step; res.d = d;
                      res.q = r.q; res.a = d; res.b = r.ext - r.h; }
          }
          if (hit) break;
          if (s.pendL) {
            FLUSH();
            int wlo = (L + off) >> 6, whi = (R + off) >> 6;
            for (int k = wlo; k <= whi; k++) LTB[k] = T[k];
            Rec& r = s.LT; r.ok = 1; r.q = q; r.step = step; r.h = h; r.ext = h; eLT = h; r.lo = L; r.hi = R; r.soff = off; r.edge = bot;
            s.pendL = 0;
          }
          if (s.nrL == s.l_next) {
            FLUSH();
            for (int k = 0; k < KW; k++) LCB[k] = get64(T, TW, (i64)h + 64 * k + off);
            Rec& r = s.LC; r.ok = 1; r.q = q; r.step = step; r.h = h; r.ext = h; eLC = h; r.lo = h; r.hi = h + K - 1; r.soff = 0; r.edge = bot;
            s.l_next *= 2;
          }
        }
      }
      FLUSH();
#undef FLUSH
      left -= step - start;
      if (status < 0 && step >= maxsteps) status = ST_UNKNOWN;
      s.q = q; s.h = h; s.off = off; s.L = L; s.R = R; s.step = step;
      s.lin_on = lin_on; s.c_q = c_q; s.c_h = c_h; s.mr = mr; s.Ml = Ml; s.c_edge = c_edge; s.hsh = hsh; s.pw = pw; s.c_hsh = c_hsh; s.c_next = c_next;
      s.RT.ext = eRT; s.RC.ext = eRC; s.LT.ext = eLT; s.LC.ext = eLC;
    }
    if (status < 0) break;  // launch budget used up; the machine continues in the next launch
    res.status = status; res.steps = s.step; res.L = s.L; res.R = s.R;
    u64 hh = 0;
    if (dohash) {
      hh = 1469598103934665603ull;
      for (int x = s.L; x <= s.R; x++) { int bit = x + s.off; hh ^= (u64)('0' + ((T[bit >> 6] >> (bit & 63)) & 1)); hh *= 1099511628211ull; }
    }
    res.hash = hh;
    for (int k = (s.L + s.off) >> 6; k <= (s.R + s.off) >> 6; k++) T[k] = 0ull;
    RS[(unsigned)s.mid % RB] = res; s.mid = -1;
    if (left <= 0) break;
  }
  S[tid] = s;
}

// same rules as linref3.c parse(): <= 7 states, missing states/undefined transitions halt
static bool parse_tm(const char* p, u64& t0, u64& t1) {
  unsigned char e[16]; for (int i = 0; i < 16; i++) e[i] = 7 | 0x08 | 0x10;  // undefined -> halt
  int st = 0;
  while (*p && *p != ' ' && *p != '\t') {
    if (st >= 7) return false;
    for (int b = 0; b < 2; b++) {
      if (!p[0] || !p[1] || !p[2]) return false;
      unsigned char v;
      if (p[0] == '-' || p[2] == 'Z' || p[2] == 'H' || p[2] == '-') v = 7 | 0x08 | 0x10;
      else {
        int ns = p[2] - 'A'; if (ns < 0 || ns > 6 || (p[0] != '0' && p[0] != '1') || (p[1] != 'L' && p[1] != 'R')) return false;
        v = (unsigned char)(ns | ((p[1] == 'R') << 3) | ((p[0] - '0') << 4));
      }
      e[st * 2 + b] = v; p += 3;
    }
    st++; if (*p == '_') p++;
  }
  t0 = t1 = 0; for (int i = 0; i < 8; i++) { t0 |= (u64)e[i] << (8 * i); t1 |= (u64)e[8 + i] << (8 * i); }
  return st > 0;
}

struct Chunk { long id; unsigned v0; int n; std::vector<std::string> names; std::vector<char> bad; };

static void usage() {
  fprintf(stderr, "usage: gpulin [-o OUTDIR] [-c CHUNK] [-n NCHUNKS] [-E LINEND] [-M MEM_MB] TMFILE MAXSTEPS LINBUDGET SPANMAX K KC"
                  " [SLOTS] [STEPS_PER_LAUNCH] [BLOCK] [HASH]\n");
  exit(1);
}

int main(int argc, char** argv) {
  const char* outdir = nullptr; long chunk = 65536; int nres = 4; i64 linend = -1; double memmb = 6000;
  int opt;
  while ((opt = getopt(argc, argv, "o:c:n:E:M:")) != -1) {
    if (opt == 'o') outdir = optarg; else if (opt == 'c') chunk = atol(optarg); else if (opt == 'n') nres = atoi(optarg);
    else if (opt == 'E') linend = atoll(optarg); else if (opt == 'M') memmb = atof(optarg); else usage();
  }
  int na = argc - optind; char** a = argv + optind;
  if (na < 6 || chunk < 1 || nres < 2) usage();
  i64 maxsteps = atoll(a[1]), linbudget = atoll(a[2]); int spanmax = atoi(a[3]); int K = atoi(a[4]); (void)a[5];  // KC ignored (M2)
  int nslots = na > 6 ? atoi(a[6]) : 20480; i64 budget = na > 7 ? atoll(a[7]) : (1LL << 24);
  int block = na > 8 ? atoi(a[8]) : 64; int dohash = na > 9 ? atoi(a[9]) : 1;
  if (linend < 0) linend = maxsteps;
  if (spanmax <= 0 || spanmax % 64 || K <= 0 || K % 64) { fprintf(stderr, "SPANMAX, K: positive multiples of 64\n"); return 1; }
  int TW = spanmax / 64 + 8; TW += TW & 1;  // even, so off = TW*32 is a multiple of 64
  int KW = K / 64;
  FILE* f = fopen(a[0], "r"); if (!f) { perror("tmfile"); return 1; }
  if ((u64)chunk * nres >= (1ull << 31)) { fprintf(stderr, "CHUNK*NCHUNKS too large\n"); return 1; }
  const unsigned RB = (unsigned)(chunk * nres);
  // memory: per slot 4 tapes (T, RT, LT, C) + 2 count windows + Slot; ring RB*(16 TB + sizeof Res)
  double perslot = 4.0 * TW * 8 + 2.0 * KW * 8 + sizeof(Slot), ringB = (double)RB * (16 + sizeof(Res));
  int maxslots = (int)((memmb * 1e6 - ringB - 64e6) / perslot);
  if (maxslots < 1) { fprintf(stderr, "MEM_MB too small\n"); return 1; }
  if (nslots > maxslots) { fprintf(stderr, "slots reduced %d -> %d (MEM_MB %.0f)\n", nslots, maxslots, memmb); nslots = maxslots; }
  if (nslots < 1) nslots = 1;
  size_t tapeB = (size_t)nslots * TW * 8, kB = (size_t)nslots * KW * 8;
  fprintf(stderr, "slots %d TW %d words, chunk %ld x %d resident: %.1f MB device (tapes+snapshots %.1f MB)\n", nslots, TW, chunk, nres,
          (4.0 * tapeB + 2.0 * kB + ringB + nslots * sizeof(Slot)) / 1e6, (4.0 * tapeB + 2.0 * kB) / 1e6);
  u64 *dT, *dRT, *dLT, *dRC, *dLC, *dC, *dTB; Slot* dS; Res* dR; unsigned* dq;
  CK(cudaMalloc(&dT, tapeB)); CK(cudaMalloc(&dRT, tapeB)); CK(cudaMalloc(&dLT, tapeB)); CK(cudaMalloc(&dC, tapeB));
  CK(cudaMalloc(&dRC, kB)); CK(cudaMalloc(&dLC, kB));
  CK(cudaMalloc(&dTB, (size_t)RB * 16)); CK(cudaMalloc(&dS, nslots * sizeof(Slot))); CK(cudaMalloc(&dR, (size_t)RB * sizeof(Res))); CK(cudaMalloc(&dq, 4));
  CK(cudaMemset(dT, 0, tapeB)); CK(cudaMemset(dq, 0, 4));
  // snapshot buffers cleared once (words outside the copied range are only read under a mask)
  CK(cudaMemset(dRT, 0, tapeB)); CK(cudaMemset(dLT, 0, tapeB)); CK(cudaMemset(dC, 0, tapeB)); CK(cudaMemset(dRC, 0, kB)); CK(cudaMemset(dLC, 0, kB));
  CK(cudaMemset(dR, 0xff, (size_t)RB * sizeof(Res)));
  { u64 x = HR; for (int i = 0; i < 6; i++) x *= 2 - HR * x; if (x * HR != 1) { fprintf(stderr, "inverse\n"); return 1; } CK(cudaMemcpyToSymbol(HRI, &x, 8)); }
  std::vector<Slot> hs(nslots); memset(hs.data(), 0, nslots * sizeof(Slot)); for (auto& x : hs) x.mid = -1;
  CK(cudaMemcpy(dS, hs.data(), nslots * sizeof(Slot), cudaMemcpyHostToDevice));

  std::deque<Chunk> res_q; long next_id = 0; unsigned vnext = 0; bool eof = false; char line[512];
  long chunks_done = 0, chunks_skipped = 0, nbad = 0; double steps_done = 0; long cnt[6] = {0};
  auto chunk_path = [&](long id, bool tmp) { char b[4096]; snprintf(b, sizeof b, "%s/chunk_%06ld.tsv%s", outdir, id, tmp ? ".tmp" : ""); return std::string(b); };
  // read the next chunk of input machines (skipping finished chunks in -o mode); false at EOF
  auto load_next = [&]() -> bool {
    while (!eof) {
      Chunk c; c.id = next_id++;
      bool done = outdir && access(chunk_path(c.id, false).c_str(), F_OK) == 0;
      while ((long)c.names.size() < chunk) {
        if (!fgets(line, sizeof line, f)) { eof = true; break; }
        if ((line[0] < '0' || line[0] > '9') && line[0] != '-') continue;  // comments / blank lines (as linref3)
        line[strcspn(line, " \t\r\n")] = 0;
        if (!done) c.names.push_back(line); else c.names.push_back(std::string());
      }
      if (c.names.empty()) return false;
      if (done) { chunks_skipped++; continue; }
      c.n = (int)c.names.size(); c.v0 = vnext; c.bad.assign(c.n, 0);
      std::vector<u64> tb(2 * (size_t)c.n);
      for (int i = 0; i < c.n; i++) {
        u64 x, y; if (!parse_tm(c.names[i].c_str(), x, y)) { c.bad[i] = 1; x = y = ~0ull; nbad++; }  // all-halt placeholder
        tb[2 * i] = x; tb[2 * i + 1] = y;
      }
      unsigned r0 = c.v0 % RB;  // a chunk occupies one contiguous ring segment (v0 is a multiple of CHUNK)
      CK(cudaMemcpy(dTB + 2 * (size_t)r0, tb.data(), tb.size() * 8, cudaMemcpyHostToDevice));
      CK(cudaMemset(dR + r0, 0xff, (size_t)c.n * sizeof(Res)));
      vnext += (unsigned)chunk;  // only the last chunk can be short, so the index space stays contiguous
      res_q.push_back(std::move(c));
      return true;
    }
    return false;
  };
  const char* SNm[] = {"UNKNOWN", "TC", "CYCLER", "HALT", "OUT"};
  auto qlim = [&]() -> unsigned { return res_q.empty() ? 0u : res_q.back().v0 + (unsigned)res_q.back().n; };
  while ((int)res_q.size() < nres && load_next()) {}
  auto tA = std::chrono::steady_clock::now(); long launches = 0; double lastrep = 0;
  std::vector<Res> hr;
  while (!res_q.empty()) {
    unsigned ql = qlim();
    kern<<<(nslots + block - 1) / block, block>>>(dS, dR, dTB, ql, RB, dq, dT, dRT, dLT, dRC, dLC, dC, TW, KW, maxsteps, linbudget, linend,
                                                 spanmax, budget, dohash, nslots);
    CK(cudaGetLastError()); CK(cudaDeviceSynchronize()); launches++;
    unsigned qh; CK(cudaMemcpy(&qh, dq, 4, cudaMemcpyDeviceToHost));
    if (qh > ql) { qh = ql; CK(cudaMemcpy(dq, &qh, 4, cudaMemcpyHostToDevice)); }  // discarded fetches
    // write every finished chunk at the front, in input order
    while (!res_q.empty()) {
      Chunk& c = res_q.front();
      if (qh < c.v0 + (unsigned)c.n) break;  // not all of its machines started yet
      hr.resize(c.n); CK(cudaMemcpy(hr.data(), dR + c.v0 % RB, (size_t)c.n * sizeof(Res), cudaMemcpyDeviceToHost));
      bool fin = true; for (int i = 0; i < c.n && fin; i++) fin = hr[i].status >= 0;
      if (!fin) break;
      FILE* o = stdout; std::string tp;
      if (outdir) { tp = chunk_path(c.id, true); o = fopen(tp.c_str(), "w"); if (!o) { perror(tp.c_str()); return 1; } }
      for (int i = 0; i < c.n; i++) {
        Res& r = hr[i];
        if (c.bad[i]) { fprintf(o, "%s\tBADTM\t0\t-1\t-1\t0\t-1\t0\t0\t0\t0\t%016llx\t-\n", c.names[i].c_str(), 0ull); cnt[5]++; continue; }
        steps_done += (double)r.steps; cnt[r.status]++;
        fprintf(o, "%s\t%s\t%lld\t%lld\t%lld\t%lld\t%d\t%lld\t%lld\t%lld\t%lld\t%016llx\t%c\n", c.names[i].c_str(), SNm[r.status], r.steps, r.t0,
                r.p, r.d, r.q, r.a, r.b, r.L, r.R, r.hash, (char)r.src);
      }
      if (outdir) {
        if (fflush(o) != 0 || fsync(fileno(o)) != 0 || fclose(o) != 0) { perror("write chunk"); return 1; }
        if (rename(tp.c_str(), chunk_path(c.id, false).c_str()) != 0) { perror("rename"); return 1; }
      } else fflush(stdout);
      chunks_done++; res_q.pop_front();
      while ((int)res_q.size() < nres && load_next()) {}
    }
    double el = std::chrono::duration<double>(std::chrono::steady_clock::now() - tA).count();
    if (el - lastrep > 60) {
      lastrep = el;
      CK(cudaMemcpy(hs.data(), dS, nslots * sizeof(Slot), cudaMemcpyDeviceToHost));
      int busy = 0; for (auto& x : hs) busy += x.mid >= 0;
      fprintf(stderr, "[%.0f s] launches %ld chunks done %ld (skipped %ld) next chunk %ld queue %u/%u busy %d | %.3e steps/s (finished machines)\n",
              el, launches, chunks_done, chunks_skipped, next_id, qh, qlim(), busy, steps_done / el);
      fflush(stderr);
    }
  }
  fclose(f);
  double wall = std::chrono::duration<double>(std::chrono::steady_clock::now() - tA).count();
  fprintf(stderr, "done: %ld chunks written (%ld skipped), wall %.2f s, launches %ld, %.4e steps, %.3e steps/s | UNKNOWN %ld TC %ld CYCLER %ld HALT %ld OUT %ld BADTM %ld\n",
          chunks_done, chunks_skipped, wall, launches, steps_done, steps_done / wall, cnt[0], cnt[1], cnt[2], cnt[3], cnt[4], cnt[5]);
  return 0;
}
