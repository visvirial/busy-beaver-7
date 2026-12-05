// gpulin (v3): CUDA batch decider for cyclers / translated cyclers over a mixed batch of 2-symbol TMs (<= 7 states).
// Semantics = linref3.c (CPU reference) bit for bit; see the header there for the detector definition:
//   C  cycler slot (KC cells around the head at steps 2^k, checked when state and head position repeat and the
//      visited range lies inside the stored cells),
//   R/L right/left time slots (full-tape snapshot at the first record after each 2^k, checked at later records),
//   r/l right/left count slots (K cells at the head at record number 2^j, checked at later records).
// Every check is the Lin-recurrence criterion of bb7sim.c / verify_lin.py: same state and the part of the
// tape the machine can read (head range since the snapshot, plus the blank side beyond a record) is equal
// up to the shift d, so the behaviour repeats forever.
// Layout: one thread = one slot; a slot runs machines from a global queue (atomicAdd) one after another.
// Tape bit-packed in 64-bit words (cell x at bit x+off); the head word and its two neighbours live in
// registers; the buffer is re-centred by whole words when the head reaches the margin; OUT when R-L+1 > SPANMAX.
// usage: gpulin TMFILE MAXSTEPS LINBUDGET SPANMAX K KC [SLOTS=12288] [STEPS_PER_LAUNCH=2^24] [BLOCK=64] [HASH=1]
//   stdout (input order): tm status steps t0 p d q a b L R hash src      (same as linref3.c)
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <chrono>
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
  int mid, q, h, off, L, R, lin_on, pendR, pendL;
  int c_q, c_h, mr, Ml, c_lo;  // mr/Ml: min/max head since the last right/left record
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

__global__ void kern(Slot* S, Res* RS, const u64* TB, int N, unsigned* qhead, u64* tapeAll, u64* rtAll, u64* ltAll,
                     u64* rcAll, u64* lcAll, u64* cAll, int TW, int KW, int KCW, i64 maxsteps, i64 linbudget, int spanmax,
                     i64 budget, int dohash, int nslots) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x; if (tid >= nslots) return;
  Slot s = S[tid];
  u64* T = tapeAll + (size_t)tid * TW;
  u64* RTB = rtAll + (size_t)tid * TW; u64* LTB = ltAll + (size_t)tid * TW;
  u64* RCB = rcAll + (size_t)tid * KW; u64* LCB = lcAll + (size_t)tid * KW; u64* CB = cAll + (size_t)tid * KCW;
  const int K = KW * 64, KC = KCW * 64;
  i64 left = budget;
  while (true) {
    if (s.mid < 0) {  // fetch next machine
      unsigned m = atomicAdd(qhead, 1u);
      if (m >= (unsigned)N) { s.mid = -1; break; }
      s.mid = (int)m; s.t0 = TB[2 * (size_t)m]; s.t1 = TB[2 * (size_t)m + 1];
      s.step = 0; s.q = 0; s.h = 0; s.off = TW * 32; s.L = 0; s.R = 0; s.lin_on = linbudget > 0;
      s.RT.ok = s.RC.ok = s.LT.ok = s.LC.ok = 0;
      s.RT.ext = s.RC.ext = s.LT.ext = s.LC.ext = 0;
      s.nrR = s.nrL = 0; s.r_next = s.l_next = 1; s.c_next = 1; s.pendR = s.pendL = 0;
      s.c_q = 0; s.c_h = 0; s.mr = 0; s.Ml = 0; s.c_lo = -KC / 2; s.c_step = 0; s.c_edge = 0; s.hsh = 0; s.pw = 1; s.c_hsh = 0;
      if (s.lin_on) { for (int k = 0; k < KCW; k++) CB[k] = 0ull; s.pendR = s.pendL = 1; }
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
      int lin_on = s.lin_on, c_q = s.c_q, c_h = s.c_h, mr = s.mr, Ml = s.Ml, c_lo = s.c_lo; u64 c_edge = s.c_edge, hsh = s.hsh, pw = s.pw, c_hsh = s.c_hsh;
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
        // ---- cycler slot ----
        if (q == c_q && h == c_h && w == c_edge && hsh == c_hsh && L >= c_lo && R <= c_lo + KC - 1) {
          FLUSH();
          bool ok = true;
          for (int i = (L - c_lo) >> 6; i <= (R - c_lo) >> 6; i++)  // stored cells outside [L,R] are blank in both
            if (CB[i] != get64(T, TW, (i64)c_lo + 64 * i + off)) { ok = false; break; }
          if (ok) { status = ST_CYCLER; res.src = 'C'; res.t0 = s.c_step; res.p = step - s.c_step; res.d = 0; res.q = c_q;
                    res.a = L - c_h; res.b = R - c_h; break; }
        }
        if (step == c_next) {
          if (step >= linbudget) { lin_on = 0; continue; }
          FLUSH();
          for (int k = 0; k < KCW; k++) CB[k] = get64(T, TW, (i64)h - KC / 2 + 64 * k + off);
          s.c_step = step; c_q = q; c_h = h; c_edge = w; c_hsh = hsh; c_lo = h - KC / 2; c_next *= 2; s.pendR = s.pendL = 1;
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
      s.lin_on = lin_on; s.c_q = c_q; s.c_h = c_h; s.mr = mr; s.Ml = Ml; s.c_lo = c_lo; s.c_edge = c_edge; s.hsh = hsh; s.pw = pw; s.c_hsh = c_hsh; s.c_next = c_next;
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
    RS[s.mid] = res; s.mid = -1;
    if (left <= 0) break;
  }
  S[tid] = s;
}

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

int main(int argc, char** argv) {
  if (argc < 7) { fprintf(stderr, "usage: gpulin TMFILE MAXSTEPS LINBUDGET SPANMAX K KC [SLOTS] [STEPS_PER_LAUNCH] [BLOCK] [HASH]\n"); return 1; }
  i64 maxsteps = atoll(argv[2]), linbudget = atoll(argv[3]); int spanmax = atoi(argv[4]); int K = atoi(argv[5]); int KC = atoi(argv[6]);
  int nslots = argc > 7 ? atoi(argv[7]) : 12288; i64 budget = argc > 8 ? atoll(argv[8]) : (1LL << 24);
  int block = argc > 9 ? atoi(argv[9]) : 64; int dohash = argc > 10 ? atoi(argv[10]) : 1;
  if (spanmax <= 0 || spanmax % 64 || K <= 0 || K % 64 || KC <= 0 || KC % 128) { fprintf(stderr, "SPANMAX, K multiples of 64, KC of 128\n"); return 1; }
  int TW = spanmax / 64 + 8; TW += TW & 1;  // even, so off = TW*32 is a multiple of 64
  int KW = K / 64, KCW = KC / 64;
  FILE* f = fopen(argv[1], "r"); if (!f) { perror("tmfile"); return 1; }
  std::vector<std::string> names; std::vector<u64> tb; char line[512];
  while (fgets(line, sizeof line, f)) {
    if (line[0] < '0' || line[0] > '9') continue;
    line[strcspn(line, " \t\r\n")] = 0; u64 a, b;
    if (!parse_tm(line, a, b)) { fprintf(stderr, "bad TM: %s\n", line); return 1; }
    names.push_back(line); tb.push_back(a); tb.push_back(b);
  }
  fclose(f);
  int N = (int)names.size(); if (nslots > N) nslots = N; if (nslots < 1) nslots = 1;
  size_t tapeB = (size_t)nslots * TW * 8, kB = (size_t)nslots * KW * 8, kcB = (size_t)nslots * KCW * 8;
  fprintf(stderr, "machines %d slots %d TW %d words: %.1f MB tapes+snapshots\n", N, nslots, TW, (3 * tapeB + 2 * kB + kcB) / 1e6);
  u64 *dT, *dRT, *dLT, *dRC, *dLC, *dC, *dTB; Slot* dS; Res* dR; unsigned* dq;
  CK(cudaMalloc(&dT, tapeB)); CK(cudaMalloc(&dRT, tapeB)); CK(cudaMalloc(&dLT, tapeB));
  CK(cudaMalloc(&dRC, kB)); CK(cudaMalloc(&dLC, kB)); CK(cudaMalloc(&dC, kcB));
  CK(cudaMalloc(&dTB, tb.size() * 8)); CK(cudaMalloc(&dS, nslots * sizeof(Slot))); CK(cudaMalloc(&dR, (size_t)N * sizeof(Res))); CK(cudaMalloc(&dq, 4));
  CK(cudaMemset(dT, 0, tapeB)); CK(cudaMemset(dq, 0, 4));
  // review fix: also clear the snapshot buffers once (their words outside the copied range are read under a mask;
  // harmless, but this keeps the run independent of stale device memory and compute-sanitizer initcheck clean)
  CK(cudaMemset(dRT, 0, tapeB)); CK(cudaMemset(dLT, 0, tapeB)); CK(cudaMemset(dRC, 0, kB)); CK(cudaMemset(dLC, 0, kB)); CK(cudaMemset(dC, 0, kcB)); CK(cudaMemset(dR, 0xff, (size_t)N * sizeof(Res)));
  CK(cudaMemcpy(dTB, tb.data(), tb.size() * 8, cudaMemcpyHostToDevice));
  { u64 x = HR; for (int i = 0; i < 6; i++) x *= 2 - HR * x; if (x * HR != 1) { fprintf(stderr, "inverse\n"); return 1; } CK(cudaMemcpyToSymbol(HRI, &x, 8)); }
  std::vector<Slot> hs(nslots); memset(hs.data(), 0, nslots * sizeof(Slot)); for (auto& x : hs) x.mid = -1;
  CK(cudaMemcpy(dS, hs.data(), nslots * sizeof(Slot), cudaMemcpyHostToDevice));
  auto tA = std::chrono::steady_clock::now(); long launches = 0; double lastrep = 0;
  while (true) {
    kern<<<(nslots + block - 1) / block, block>>>(dS, dR, dTB, N, dq, dT, dRT, dLT, dRC, dLC, dC, TW, KW, KCW, maxsteps, linbudget, spanmax, budget, dohash, nslots);
    CK(cudaGetLastError()); CK(cudaDeviceSynchronize()); launches++;
    CK(cudaMemcpy(hs.data(), dS, nslots * sizeof(Slot), cudaMemcpyDeviceToHost));
    unsigned qh; CK(cudaMemcpy(&qh, dq, 4, cudaMemcpyDeviceToHost));
    int busy = 0; for (auto& x : hs) busy += x.mid >= 0;
    double el = std::chrono::duration<double>(std::chrono::steady_clock::now() - tA).count();
    if (el - lastrep > 30) { lastrep = el; fprintf(stderr, "[%.0f s] launches %ld queue %u/%d busy %d\n", el, launches, qh < (unsigned)N ? qh : N, N, busy); fflush(stderr); }
    if (busy == 0 && qh >= (unsigned)N) break;
  }
  double wall = std::chrono::duration<double>(std::chrono::steady_clock::now() - tA).count();
  std::vector<Res> hr(N); CK(cudaMemcpy(hr.data(), dR, (size_t)N * sizeof(Res), cudaMemcpyDeviceToHost));
  const char* SNm[] = {"UNKNOWN", "TC", "CYCLER", "HALT", "OUT"};
  double steps = 0; long cnt[5] = {0};
  for (int i = 0; i < N; i++) {
    Res& r = hr[i]; steps += (double)r.steps; cnt[r.status]++;
    printf("%s\t%s\t%lld\t%lld\t%lld\t%lld\t%d\t%lld\t%lld\t%lld\t%lld\t%016llx\t%c\n", names[i].c_str(), SNm[r.status], r.steps, r.t0, r.p, r.d,
           r.q, r.a, r.b, r.L, r.R, r.hash, (char)r.src);
  }
  fprintf(stderr, "done: %d machines, wall %.2f s, launches %ld, %.4e steps, %.3e steps/s | UNKNOWN %ld TC %ld CYCLER %ld HALT %ld OUT %ld\n",
          N, wall, launches, steps, steps / wall, cnt[0], cnt[1], cnt[2], cnt[3], cnt[4]);
  return 0;
}
