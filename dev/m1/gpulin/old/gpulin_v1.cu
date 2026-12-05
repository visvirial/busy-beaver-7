// gpulin: CUDA batch decider for cyclers / translated cyclers over a mixed batch of 2-symbol TMs (<= 7 states).
// Semantics are those of linref.c (CPU reference), bit for bit:
//  * bb7sim.c time-Brent Lin check: snapshot of the whole configuration at steps 0,1,2,4,..,2^k < LINBUDGET,
//    compared at every later step in the same state (d>0: snap[x]==now[x+d] for x in [s_m, max(s_R,R-d)];
//    d<0 symmetric; d==0: x in [s_m,s_M]).
//  * right / left record slots (snapshot of K cells at the head at record number 1,2,4,..), compared at every
//    later record in the same direction and state over [m, h_then] (resp. [h_then, M]).
//  * OUT as soon as the visited span R-L+1 exceeds SPANMAX; HALT; UNKNOWN when MAXSTEPS is reached.
// Layout: one thread = one slot; a slot runs machines taken from a global queue (atomicAdd) one after another.
// Tape bit-packed in 64-bit words (cell x at bit x+off), current word cached in a register, re-centred by
// whole words when the head reaches the buffer margin. Time snapshot = word copy of the visited words.
// usage: gpulin TMFILE MAXSTEPS LINBUDGET SPANMAX K [SLOTS=16384] [STEPS_PER_LAUNCH=4194304] [BLOCK=64] [HASH=1]
//   output (stdout, input order): tm status steps t0 p d q a b L R hash src   (same as linref.c)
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
struct Slot {
  i64 step, s_step, s_next, r_step, l_step, nrR, nrL, r_next, l_next;
  u64 t0, t1, S_lo, S_hi;
  int mid, q, h, off, L, R, lin_on;
  int s_h, s_L, s_R, s_m, s_M, s_q, s_off;
  int r_ok, r_h, r_m, r_q, l_ok, l_h, l_M, l_q;
};

__device__ __forceinline__ u64 get64(const u64* B, int nw, i64 bit) {
  i64 w0 = bit >> 6; int sh = (int)(bit & 63);
  u64 lo = (w0 >= 0 && w0 < nw) ? B[w0] : 0ull;
  if (sh == 0) return lo;
  u64 hi = (w0 + 1 >= 0 && w0 + 1 < nw) ? B[w0 + 1] : 0ull;
  return (lo >> sh) | (hi << (64 - sh));
}
// bits i (0..63) with lo <= x+i <= hi
__device__ __forceinline__ u64 mrange(i64 x, i64 lo, i64 hi) {
  if (hi < x || lo > x + 63) return 0ull;
  int li = lo > x ? (int)(lo - x) : 0; int hi_ = hi < x + 63 ? (int)(hi - x) : 63;
  return (~0ull >> (63 - hi_)) & (~0ull << li);
}

__global__ void kern(Slot* S, Res* RS, const u64* TB, int N, unsigned* qhead, u64* tapeAll, u64* snapAll, u64* rsnAll, u64* lsnAll,
                     int TW, int KW, i64 maxsteps, i64 linbudget, int spanmax, i64 budget, int dohash, int nslots) {
  int tid = blockIdx.x * blockDim.x + threadIdx.x; if (tid >= nslots) return;
  Slot s = S[tid];
  u64* T = tapeAll + (size_t)tid * TW; u64* SN = snapAll + (size_t)tid * TW;
  u64* RN = rsnAll + (size_t)tid * KW; u64* LN = lsnAll + (size_t)tid * KW;
  const int K = KW * 64;
  i64 left = budget;
  while (true) {
    if (s.mid < 0) {  // fetch next machine
      unsigned m = atomicAdd(qhead, 1u);
      if (m >= (unsigned)N) { s.mid = -1; break; }
      s.mid = (int)m; s.t0 = TB[2 * (size_t)m]; s.t1 = TB[2 * (size_t)m + 1];
      s.step = 0; s.q = 0; s.h = 0; s.off = TW * 32; s.L = 0; s.R = 0; s.lin_on = linbudget > 0;
      s.s_step = 0; s.s_h = 0; s.s_L = 0; s.s_R = 0; s.s_m = 0; s.s_M = 0; s.s_q = 0; s.s_next = 1; s.s_off = s.off;
      SN[s.off >> 6] = 0ull; s.S_lo = 0; s.S_hi = 0;
      s.r_ok = 0; s.l_ok = 0; s.nrR = 0; s.nrL = 0; s.r_next = 1; s.l_next = 1;
      s.r_step = s.l_step = 0; s.r_h = s.r_m = s.r_q = s.l_h = s.l_M = s.l_q = 0;
    }
    // ---- run the current machine ----
    int status = -1; Res res; res.t0 = -1; res.p = -1; res.d = 0; res.a = 0; res.b = 0; res.q = -1; res.src = '-';
    {
      int q = s.q, h = s.h, off = s.off, L = s.L, R = s.R; i64 step = s.step;
      const u64 t0 = s.t0, t1 = s.t1;
      int wi = (h + off) >> 6; u64 w = T[wi];
      i64 lim = step + left; if (lim > maxsteps) lim = maxsteps;
      i64 start = step;
      while (step < lim) {
        int bp = (h + off) & 63; int c = (int)((w >> bp) & 1);
        int idx = q * 2 + c; u64 tt = idx < 8 ? t0 : t1; unsigned e = (unsigned)(tt >> ((idx & 7) * 8)) & 0xffu;
        int ns = e & 7;
        if (ns == 7) { step++; status = ST_HALT; break; }
        w = (w & ~(1ull << bp)) | ((u64)((e >> 4) & 1) << bp);
        h += (e & 8) ? 1 : -1; q = ns; step++;
        int nwi = (h + off) >> 6; if (nwi != wi) { T[wi] = w; wi = nwi; w = T[wi]; }
        int recR = 0, recL = 0;
        if (h < L) { L = h; recL = 1; }
        if (h > R) { R = h; recR = 1; }
        if (R - L + 1 > spanmax) { status = ST_OUT; break; }
        if (recL | recR) {
          int bpos = h + off;
          if (bpos < 64 || bpos >= TW * 64 - 64) {  // re-centre by whole words
            T[wi] = w;
            int target = TW * 32 - (int)(((i64)L + R) / 2);  // desired off
            int sw = (target - off) / 64;
            int wl = (L + off) >> 6, wr = (R + off) >> 6;
            if (sw > 0) { for (int k = wr; k >= wl; k--) T[k + sw] = T[k]; for (int k = wl; k < wl + sw && k <= wr; k++) T[k] = 0ull; }
            else if (sw < 0) { for (int k = wl; k <= wr; k++) T[k + sw] = T[k]; for (int k = wr; k > wr + sw && k >= wl; k--) T[k] = 0ull; }
            off += sw * 64; wi = (h + off) >> 6; w = T[wi];
          }
        }
        if (!s.lin_on) continue;
        if (h < s.s_m) s.s_m = h;
        if (h > s.s_M) s.s_M = h;
        if (h < s.r_m) s.r_m = h;
        if (h > s.l_M) s.l_M = h;
        if (q == s.s_q) {
          int d = h - s.s_h;
          // cheap necessary condition on the cached word
          int o = (h + off) & 63;
          u64 X = o == 0 ? s.S_hi : ((s.S_lo >> (64 - o)) | (s.S_hi << o));
          u64 mk = ~0ull;
          if (d >= 0) { int j = s.s_m - s.s_h + o; if (j > 0) mk &= (~0ull << j); }
          if (d <= 0) { int j = s.s_M - s.s_h + o; if (j < 63) mk &= (~0ull >> (63 - j)); }
          if (((X ^ w) & mk) == 0ull) {
            T[wi] = w;
            i64 x0, x1;
            if (d > 0) { x0 = s.s_m; x1 = s.s_R > R - d ? s.s_R : R - d; }
            else if (d < 0) { x0 = s.s_L < L - d ? s.s_L : L - d; x1 = s.s_M; }
            else { x0 = s.s_m; x1 = s.s_M; }
            bool ok = true;
            for (i64 x = x0; x <= x1; x += 64) {
              u64 A = get64(SN, TW, x + s.s_off) & mrange(x, s.s_L, s.s_R);
              u64 B = get64(T, TW, x + d + off);
              u64 m2 = x1 - x >= 63 ? ~0ull : (~0ull >> (63 - (int)(x1 - x)));
              if ((A ^ B) & m2) { ok = false; break; }
            }
            if (ok) { status = d == 0 ? ST_CYCLER : ST_TC; res.src = 'T'; res.t0 = s.s_step; res.p = step - s.s_step; res.d = d;
                      res.q = s.s_q; res.a = s.s_m - s.s_h; res.b = s.s_M - s.s_h; break; }
          }
        }
        if (step == s.s_next) {
          if (step >= linbudget) { s.lin_on = 0; continue; }
          T[wi] = w;
          int wl = (L + off) >> 6, wr = (R + off) >> 6;
          for (int k = wl; k <= wr; k++) SN[k] = T[k];
          s.S_lo = get64(T, TW, (i64)h + off - 64); s.S_hi = get64(T, TW, (i64)h + off);
          s.s_step = step; s.s_h = h; s.s_L = L; s.s_R = R; s.s_q = q; s.s_m = h; s.s_M = h; s.s_next = step * 2; s.s_off = off;
        }
        if (recR) {
          s.nrR++;
          if (s.r_ok && q == s.r_q && s.r_m >= s.r_h - K + 1) {
            T[wi] = w;
            int d = h - s.r_h; bool ok = true; int k = KW - 1;
            for (i64 c0 = (i64)s.r_h - 63; ; c0 -= 64, k--) {  // chunk cells c0..c0+63, need cells >= r_m
              u64 A = RN[k]; u64 B = get64(T, TW, c0 + d + off);
              u64 m2 = s.r_m <= c0 ? ~0ull : (~0ull << (int)(s.r_m - c0));
              if ((A ^ B) & m2) { ok = false; break; }
              if (c0 <= s.r_m) break;
            }
            if (ok) { status = ST_TC; res.src = 'R'; res.t0 = s.r_step; res.p = step - s.r_step; res.d = d;
                      res.q = s.r_q; res.a = s.r_m - s.r_h; res.b = d; break; }
          }
          if (s.nrR == s.r_next) {
            T[wi] = w;
            for (int k = 0; k < KW; k++) RN[k] = get64(T, TW, (i64)h - K + 1 + 64 * k + off);
            s.r_ok = 1; s.r_step = step; s.r_h = h; s.r_q = q; s.r_m = h; s.r_next *= 2;
          }
        }
        if (recL) {
          s.nrL++;
          if (s.l_ok && q == s.l_q && s.l_M <= s.l_h + K - 1) {
            T[wi] = w;
            int d = h - s.l_h; bool ok = true; int k = 0;
            for (i64 c0 = s.l_h; ; c0 += 64, k++) {  // cells c0..c0+63, need cells <= l_M
              u64 A = LN[k]; u64 B = get64(T, TW, c0 + d + off);
              u64 m2 = s.l_M - c0 >= 63 ? ~0ull : (~0ull >> (63 - (int)(s.l_M - c0)));
              if ((A ^ B) & m2) { ok = false; break; }
              if (c0 + 63 >= s.l_M) break;
            }
            if (ok) { status = ST_TC; res.src = 'L'; res.t0 = s.l_step; res.p = step - s.l_step; res.d = d;
                      res.q = s.l_q; res.a = d; res.b = s.l_M - s.l_h; break; }
          }
          if (s.nrL == s.l_next) {
            T[wi] = w;
            for (int k = 0; k < KW; k++) LN[k] = get64(T, TW, (i64)h + 64 * k + off);
            s.l_ok = 1; s.l_step = step; s.l_h = h; s.l_q = q; s.l_M = h; s.l_next *= 2;
          }
        }
      }
      T[wi] = w;
      left -= step - start;
      if (status < 0 && step >= maxsteps) status = ST_UNKNOWN;
      s.q = q; s.h = h; s.off = off; s.L = L; s.R = R; s.step = step;
    }
    if (status < 0) break;  // launch budget used up, machine continues next launch
    // ---- finish machine: result, hash, clear tape ----
    res.status = status; res.steps = s.step; res.L = s.L; res.R = s.R;
    u64 hh = 1469598103934665603ull;
    if (dohash) for (int x = s.L; x <= s.R; x++) { int bit = x + s.off; hh ^= (u64)('0' + ((T[bit >> 6] >> (bit & 63)) & 1)); hh *= 1099511628211ull; }
    else hh = 0;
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
      else { int ns = p[2] - 'A'; if (ns < 0 || ns > 6) return false; v = (unsigned char)(ns | ((p[1] == 'R') << 3) | ((p[0] - '0') << 4)); }
      e[st * 2 + b] = v; p += 3;
    }
    st++; if (*p == '_') p++;
  }
  t0 = t1 = 0; for (int i = 0; i < 8; i++) { t0 |= (u64)e[i] << (8 * i); t1 |= (u64)e[8 + i] << (8 * i); }
  return st > 0;
}

int main(int argc, char** argv) {
  if (argc < 6) { fprintf(stderr, "usage: gpulin TMFILE MAXSTEPS LINBUDGET SPANMAX K [SLOTS] [STEPS_PER_LAUNCH] [BLOCK] [HASH]\n"); return 1; }
  i64 maxsteps = atoll(argv[2]), linbudget = atoll(argv[3]); int spanmax = atoi(argv[4]); int K = atoi(argv[5]);
  int nslots = argc > 6 ? atoi(argv[6]) : 16384; i64 budget = argc > 7 ? atoll(argv[7]) : (1LL << 22);
  int block = argc > 8 ? atoi(argv[8]) : 64; int dohash = argc > 9 ? atoi(argv[9]) : 1;
  if (spanmax <= 0 || spanmax % 64 || K <= 0 || K % 64) { fprintf(stderr, "SPANMAX and K must be positive multiples of 64\n"); return 1; }
  int TW = spanmax / 64 + 8, KW = K / 64;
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
  size_t tapeB = (size_t)nslots * TW * 8, kB = (size_t)nslots * KW * 8;
  fprintf(stderr, "machines %d slots %d TW %d words (%.1f MB tape + %.1f MB snap + %.1f MB rec)\n", N, nslots, TW, tapeB / 1e6, tapeB / 1e6, 2 * kB / 1e6);
  u64 *dT, *dSN, *dRN, *dLN, *dTB; Slot* dS; Res* dR; unsigned* dq;
  CK(cudaMalloc(&dT, tapeB)); CK(cudaMalloc(&dSN, tapeB)); CK(cudaMalloc(&dRN, kB)); CK(cudaMalloc(&dLN, kB));
  CK(cudaMalloc(&dTB, tb.size() * 8)); CK(cudaMalloc(&dS, nslots * sizeof(Slot))); CK(cudaMalloc(&dR, (size_t)N * sizeof(Res))); CK(cudaMalloc(&dq, 4));
  CK(cudaMemset(dT, 0, tapeB)); CK(cudaMemset(dSN, 0, tapeB)); CK(cudaMemset(dRN, 0, kB)); CK(cudaMemset(dLN, 0, kB)); CK(cudaMemset(dq, 0, 4));
  CK(cudaMemset(dR, 0xff, (size_t)N * sizeof(Res)));
  CK(cudaMemcpy(dTB, tb.data(), tb.size() * 8, cudaMemcpyHostToDevice));
  std::vector<Slot> hs(nslots); memset(hs.data(), 0, nslots * sizeof(Slot)); for (auto& x : hs) x.mid = -1;
  CK(cudaMemcpy(dS, hs.data(), nslots * sizeof(Slot), cudaMemcpyHostToDevice));
  auto tA = std::chrono::steady_clock::now(); long launches = 0; double lastrep = 0;
  while (true) {
    kern<<<(nslots + block - 1) / block, block>>>(dS, dR, dTB, N, dq, dT, dSN, dRN, dLN, TW, KW, maxsteps, linbudget, spanmax, budget, dohash, nslots);
    CK(cudaGetLastError()); CK(cudaDeviceSynchronize()); launches++;
    CK(cudaMemcpy(hs.data(), dS, nslots * sizeof(Slot), cudaMemcpyDeviceToHost));
    unsigned qh; CK(cudaMemcpy(&qh, dq, 4, cudaMemcpyDeviceToHost));
    int busy = 0; for (auto& x : hs) busy += x.mid >= 0;
    double el = std::chrono::duration<double>(std::chrono::steady_clock::now() - tA).count();
    if (el - lastrep > 30) { lastrep = el; fprintf(stderr, "[%.0f s] launches %ld queue %u/%d busy %d\n", el, launches, qh < (unsigned)N ? qh : N, N, busy); }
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
