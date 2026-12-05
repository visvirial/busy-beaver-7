/* bpf.c -- exact candidates prefilter for bouncer7 (M3 GPU proto, 2026-12-01).
 *
 * Reproduces exactly the concrete record-detection run of bouncer7
 * (port/bouncer7/src/bouncers.rs: RecordDetect + max_record_bytes cap) and
 * the enumeration find_progressions(), but keeps only (steps, state, dir)
 * per record (no tape copies, no split).  Output per machine:
 *   tm  reason  records  sim_steps  candidates  time_s
 * bouncer7 can only DECIDE a machine if candidates > 0, so rejecting
 * candidates == 0 loses nothing (recall 100% by construction; validated
 * against bouncer7 S2/S3 'candidates' column).
 *
 * usage: bpf [--time-limit N] [--space-limit N] [--max-record-mb N]
 *            [--first] [--nomacro] [--check] [--threads N] INPUT [OUTPUT]
 *   --first : stop the enumeration at the first candidate (filter mode;
 *             candidates column is then 0/1).
 *   --nomacro : plain one-step-per-iteration simulation (reference).
 *   --check : also run the literal forward port of find_progressions and
 *             print its count (cand_forward) next to the closed form.
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <pthread.h>
#include <time.h>
#include <x86intrin.h>

static uint64_t TIME_LIMIT = 250000;
static size_t SPACE_LIMIT = 1024;
static uint64_t MAX_REC_BYTES = 0;
static int FIRST = 0;

enum { R_OK = 0, R_OOT, R_OOS, R_HALT, R_RM, R_ERR };
static const char *RNAME[] = {"-", "OutOfTime", "OutOfSpace", "Halted", "RecordMemory", "ERROR"};

/* transition: bit0 write, bit1 dir(1=R), bits2-4 next, 0xff = halt */
static int parse_tm(const char *s, uint8_t tr[14]) {
  for (int i = 0; i < 14; i++) tr[i] = 0xff;
  int g = 0, len = strlen(s);
  int p = 0;
  while (p < len) {
    if (g >= 7) return -1;
    for (int b = 0; b < 2; b++) {
      if (p + 3 > len) return -1;
      const char *c = s + p;
      uint8_t t = 0xff;
      if (!(c[0] == '-' || c[1] == '-' || c[2] == '-' || c[2] == 'Z' || c[2] == 'H')) {
        if ((c[0] != '0' && c[0] != '1') || (c[1] != 'L' && c[1] != 'R') || c[2] < 'A' || c[2] > 'G') return -1;
        t = (c[0] - '0') | ((c[1] == 'R') << 1) | ((c[2] - 'A') << 2);
      }
      tr[g * 2 + b] = t;
      p += 3;
    }
    g++;
    if (p < len) { if (s[p] != '_') return -1; p++; }
  }
  return 0;
}

typedef struct { uint64_t *t; uint8_t *sd; size_t cap; uint8_t *tape; } work_t;

/* records: t[i] = steps_taken, sd[i] = state<<1 | dir(1=R) */
static int simulate(const uint8_t tr[14], work_t *w, size_t *nrec, uint64_t *steps_out) {
  uint8_t *tape = w->tape;
  memset(tape, 0, SPACE_LIMIT);
  size_t pos = SPACE_LIMIT / 2, left = pos, right = pos;
  unsigned st = 0;
  uint64_t steps = 0, recbytes = 0;
  size_t n = 0;
  int reason = R_OOT;
  while (steps < TIME_LIMIT) {
    steps++;
    if (pos >= SPACE_LIMIT) { reason = R_OOS; break; }
    uint8_t c = tr[st * 2 + tape[pos]];
    if (c == 0xff) { reason = R_HALT; break; }
    tape[pos] = c & 1;
    pos += (c & 2) ? 1 : (size_t)-1;
    st = c >> 2;
    if (pos > right || pos < left) {  /* pos < left also catches wraparound below 0 */
      int dirR = pos > right && pos != (size_t)-1;
      if (pos == (size_t)-1) dirR = 0;
      if (n == w->cap) {
        w->cap *= 2;
        w->t = realloc(w->t, w->cap * sizeof(uint64_t));
        w->sd = realloc(w->sd, w->cap);
      }
      w->t[n] = steps;
      w->sd[n] = (uint8_t)((st << 1) | dirR);
      recbytes += right - left + 1;
      n++;
      if (dirR) right = pos; else left = pos;
      if (MAX_REC_BYTES && recbytes > MAX_REC_BYTES) { reason = R_RM; break; }
    }
  }
  *nrec = n;
  *steps_out = steps;
  return reason;
}


/* Macro-step version: tape bit-packed, aligned 8-cell windows.  A window is
 * crossed with one table lookup only when it and both exit cells lie inside the
 * visited interval [left, right] (no record can happen inside it); near
 * the edges and at the time limit the run single-steps.  Result is
 * identical to simulate() (validated). */
static int USE_MACRO = 1;
/* Macro table entry for (h, st, w), index TIDX(h, st, w) = h<<11 | st<<8 | w (the
 * edge entries h = 0 and h = 7 used in sweeps are two contiguous 7 KB blocks):
 *   bits 0-7 new window, 8-10 new state, 11-13 entry cell h' in the next window
 *   (0: exit right, 7: exit left; so e & 0x3f00 is the next index without the
 *   window), 14-17 lowest visited cell + 1, 18-21 highest visited cell (exit cell
 *   included: -1 / 8 for the outside neighbours), 22-31 steps n (1..1000);
 *   e == 0: invalid (halts or loops inside). */
#define TIDX(h, st, w) (((unsigned)(h) << 11) | ((unsigned)(st) << 8) | (unsigned)(w))
#define T_LBIT (1u << 11)
#define T_KEY 0x3f00u
#define T_LO(e) (((e) >> 14) & 15)
#define T_HI(e) (((e) >> 18) & 15)
#define T_N(e) ((e) >> 22)
#define TBL_SIZE (8 * 2048)
/* The table is filled lazily: 0 = not computed yet, 1 = invalid (halts or loops
 * inside); T8() returns the entry, or 0 for invalid.  It is cleared per machine. */
static __thread const uint8_t *cur_tr;
static __attribute__((noinline)) uint32_t fill8(uint32_t *tbl, unsigned idx) {
  const uint8_t *tr = cur_tr;
  unsigned h0 = idx >> 11, st0 = (idx >> 8) & 7, w0 = idx & 255;
  unsigned st = st0, w = w0; int h = h0; unsigned n = 0; uint32_t e = 1; int mn = h0, mx = h0;
  for (;;) {
    uint8_t c = tr[st * 2 + ((w >> h) & 1)];
    if (c == 0xff) break;              /* halts inside: invalid */
    w = (w & ~(1u << h)) | ((unsigned)(c & 1) << h);
    h += (c & 2) ? 1 : -1;
    st = c >> 2;
    n++;
    if (h < mn) mn = h;
    if (h > mx) mx = h;
    if (h < 0 || h > 7) { e = w | (st << 8) | ((h > 7 ? 0u : 7u) << 11)
                              | ((uint32_t)(mn + 1) << 14) | ((uint32_t)mx << 18) | (n << 22); break; }
    if (n >= 1000) break;               /* long loop inside the window: invalid */
  }
  tbl[idx] = e;
  return e == 1 ? 0 : e;
}
static inline uint32_t T8(uint32_t *tbl, unsigned idx) {
  uint32_t e = tbl[idx];
  if (__builtin_expect(e < 2, 0)) e = e ? 0 : fill8(tbl, idx);
  return e;
}

/* Memo levels: windows of 2^L cells (MEMO_LO <= L <= 6) entered at an edge
 * (side 0: leftmost cell, side 1: rightmost cell), one direct-mapped cache per
 * level keyed by (contents, state, side).  A level-L entry is filled on demand
 * by running level L-1 windows (the 8-cell table for L = 4) on its two halves.
 * Slots are only a cache: their contents and evictions never change the result.
 * The main loop uses the top level (64 cells) only when the word and both exit
 * cells lie inside [left, right] and the crossing fits in the time limit;
 * otherwise the 8-cell / single-step path runs as before. */
#ifndef MEMO_BITS
#define MEMO_BITS 14
#endif
#ifndef MEMO_LO
#define MEMO_LO 4
#endif
#define MEMO_CAP (1u << 20)
/* Path choice (memo vs plain macro run) is adaptive and timing based (rdtsc): it only
 * decides which exact path runs, never the result. */
#define EP_LOOK 1024                 /* memo epoch: top-level lookups */
#define TRIAL_STEPS (1ull << 20)     /* run-mode trial when its rate is unknown / stale */
#define STALE_STEPS (1ull << 27)
#define BACKOFF0 (1ull << 20)
#define BACKOFF_MAX (1ull << 26)
static __thread uint64_t memo_miss;
#ifdef STATS
static __thread uint64_t S_look,S_miss,S_msteps,S_bsteps,S_bcnt,S_single,S_inval,S_esteps,S_ecnt,S_ml[8],S_l7,S_s7,S_f16,S_l16;
#define ST(x) x
#else
#define ST(x)
#endif
typedef struct { uint64_t kw, vw; uint32_t gen, n; uint8_t kt, vt; } memo_t;
static __thread memo_t *memo[7]; static __thread uint32_t memo_gen;

static inline uint64_t ld64(const uint8_t *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static inline void st64(uint8_t *p, uint64_t v) { memcpy(p, &v, 8); }

/* returns slot with vt: bit0 valid, bits1-3 state, bit4 exit right; vw new contents; n steps */
static memo_t *memo_look(int L, uint32_t *tbl, uint64_t word, unsigned kt) {
  uint64_t hsh = word * 0xD6E8FEB86659FD93ull;
  memo_t *m = &memo[L][(hsh >> (64 - MEMO_BITS)) ^ kt];
  if (m->gen == memo_gen && m->kw == word && m->kt == kt) return m;
  memo_miss++; ST(S_miss++;S_ml[L]++;)
  unsigned half = 1u << (L - 1);
  uint64_t hmask = (half == 64) ? ~0ull : ((1ull << half) - 1);
  uint64_t w = word; unsigned s = kt >> 1, hh = kt & 1, ls = kt & 1; uint32_t n = 0; unsigned vt = 0;
  for (;;) {
    unsigned sh = hh * half;
    uint64_t sub = (w >> sh) & hmask, nsub; unsigned ns, ok, er;
    if (L == 4) {
      uint32_t e = T8(tbl, TIDX(ls ? 7 : 0, s, sub));
      ok = e != 0; nsub = e & 255; s = (e >> 8) & 7; er = !(e & T_LBIT); ns = T_N(e);
    } else {
      memo_t *q = memo_look(L - 1, tbl, sub, (s << 1) | ls);
      ok = q->vt & 1; nsub = q->vw; s = (q->vt >> 1) & 7; er = (q->vt >> 4) & 1; ns = q->n;
    }
    if (!ok) break;
    w = (w & ~(hmask << sh)) | (nsub << sh);
    n += ns;
    if (n > MEMO_CAP) break;
    if (er) { if (hh) { vt = 1 | (s << 1) | 0x10; break; } hh = 1; ls = 0; }
    else { if (!hh) { vt = 1 | (s << 1); break; } hh = 0; ls = 1; }
  }
  m->kw = word; m->kt = (uint8_t)kt; m->gen = memo_gen; m->vt = (uint8_t)vt; m->vw = w; m->n = n;
  return m;
}

/* Levels 7..MEMO_TOP: windows of K = 2^(L-6) 64-bit words, same scheme, filled from
 * level L-1 (one specialised function per level).  Slot (uint64 units):
 * [0] gen | n << 32, [1] kt | vt << 8, [2, 2+K) key, [2+K, 2+2K) new contents. */
#ifndef MEMO_TOP
#define MEMO_TOP 8
#endif
#ifndef MEMON_BITS
#define MEMON_BITS 14
#endif
static __thread uint64_t *memoN[MEMO_TOP + 1];
static inline const uint64_t *memo_look6s(uint32_t *tbl, const uint64_t *k, unsigned kt, unsigned *qvt, uint32_t *qn) {
  memo_t *q = memo_look(6, tbl, k[0], kt);
  *qvt = q->vt; *qn = q->n; return &q->vw;
}
#define DEFINE_MEMO_LEVEL(L, PREV)                                                              \
static const uint64_t *memo_look##L##s(uint32_t *tbl, const uint64_t *k, unsigned kt, unsigned *qvt, uint32_t *qn) { \
  enum { K = 1 << (L - 6), H = K / 2 };                                                         \
  uint64_t hsh = 0;                                                                             \
  for (unsigned i = 0; i < K; i++) hsh = (hsh ^ k[i]) * 0xD6E8FEB86659FD93ull;                  \
  uint64_t *m = memoN[L] + (size_t)(2 + 2 * K) * ((hsh >> (64 - MEMON_BITS)) ^ kt);             \
  if ((uint32_t)m[0] == memo_gen && (uint8_t)m[1] == kt && !memcmp(m + 2, k, 8 * K)) {          \
    *qvt = (unsigned)(m[1] >> 8); *qn = (uint32_t)(m[0] >> 32); return m + 2 + K; }             \
  memo_miss++; ST(S_ml[L]++;)                                                                   \
  uint64_t w[K];                                                                                \
  memcpy(w, k, 8 * K);                                                                          \
  unsigned s = kt >> 1, hh = kt & 1, ls = kt & 1; uint32_t n = 0; unsigned vt = 0;              \
  for (;;) {                                                                                    \
    unsigned sv; uint32_t sn;                                                                   \
    const uint64_t *nv = memo_look##PREV##s(tbl, w + hh * H, (s << 1) | ls, &sv, &sn);          \
    if (!(sv & 1)) break;                                                                       \
    memcpy(w + hh * H, nv, 8 * H);                                                              \
    s = (sv >> 1) & 7; n += sn;                                                                 \
    if (n > MEMO_CAP) break;                                                                    \
    if (sv & 0x10) { if (hh) { vt = 1 | (s << 1) | 0x10; break; } hh = 1; ls = 0; }             \
    else { if (!hh) { vt = 1 | (s << 1); break; } hh = 0; ls = 1; }                             \
  }                                                                                             \
  m[0] = memo_gen | ((uint64_t)n << 32); m[1] = kt | (vt << 8);                                 \
  memcpy(m + 2, k, 8 * K); memcpy(m + 2 + K, w, 8 * K);                                         \
  *qvt = vt; *qn = n; return m + 2 + K;                                                         \
}
DEFINE_MEMO_LEVEL(7, 6)
#if MEMO_TOP >= 8
DEFINE_MEMO_LEVEL(8, 7)
#endif
#if MEMO_TOP >= 9
DEFINE_MEMO_LEVEL(9, 8)
#endif
#if MEMO_TOP >= 10
DEFINE_MEMO_LEVEL(10, 9)
#endif

/* 16-cell windows: direct table t16[side<<19 | st<<16 | w16] (side 1: entered at the
 * rightmost cell), filled lazily from the 8-cell table; 0 = not computed yet,
 * 1 = cannot be crossed (halts / loops inside / more than 4095 steps), else
 *   bits 0-15 new window, 16-18 new state, 19 side in the next window (1: exit left),
 *   20-31 steps.  Filled entries are listed and cleared before the next machine. */
#define T16_SIZE (1u << 20)
#define T16_LBIT (1u << 19)
static __thread uint32_t *t16; static __thread uint32_t *t16_used; static __thread size_t t16_n, t16_cap;
static inline uint16_t ld16(const uint8_t *p) { uint16_t v; memcpy(&v, p, 2); return v; }
static inline void st16(uint8_t *p, uint16_t v) { memcpy(p, &v, 2); }
static __attribute__((noinline)) uint32_t fill16(uint32_t *tbl, uint32_t idx) {
  unsigned w = idx & 0xffff, s = (idx >> 16) & 7, hh = (idx >> 19) & 1, ls = hh; uint32_t n = 0, e16 = 1;
  for (;;) {
    unsigned sh = hh * 8;
    uint32_t e = T8(tbl, TIDX(ls ? 7 : 0, s, (w >> sh) & 255));
    if (!e) break;
    w = (w & ~(255u << sh)) | ((e & 255) << sh);
    s = (e >> 8) & 7; n += T_N(e);
    if (n > 4095) break;
    if (!(e & T_LBIT)) { if (hh) { e16 = w | (s << 16) | (n << 20); break; } hh = 1; ls = 0; }
    else { if (!hh) { e16 = w | (s << 16) | T16_LBIT | (n << 20); break; } hh = 0; ls = 1; }
  }
  if (t16_n == t16_cap) { t16_cap = t16_cap ? 2 * t16_cap : 4096; t16_used = realloc(t16_used, t16_cap * sizeof *t16_used); }
  t16_used[t16_n++] = idx; ST(S_f16++;)
  t16[idx] = e16;
  return e16;
}
/* Macro run between memo lookups.  8-cell windows: an interior window
 * (blo <= b <= blo + bspan) is always crossed; a window touching an edge of
 * [left, right] only if every cell its run visits (exit cell included) lies inside
 * [left, right], so no record can happen.  On entering an interior 16-cell window
 * (Blo <= b/2 <= Blo + Bspan) the run continues with 16-cell windows while they are
 * interior and can be crossed.  Returns 0 on entering a 64-cell word that is interior
 * (wlo <= W <= wlo + wspan) once steps >= brk; returns 1 when the 8-cell window at
 * the current position cannot be crossed (halts / loops inside, a record may happen,
 * or time limit): single-step it.  Requires pos < SPACE_LIMIT. */
typedef struct { size_t b; unsigned h, st; uint64_t steps; } run_t;
static __attribute__((noinline)) int run(uint32_t *restrict tbl, uint8_t *restrict tape,
                                         size_t blo, size_t bspan, size_t left, size_t right,
                                         size_t Blo, size_t Bspan, size_t wlo, size_t wspan, uint64_t brk, run_t *r) {
  uint32_t *restrict t = t16;
  size_t b = r->b; uint64_t stp = r->steps; const uint64_t TL = TIME_LIMIT;
  unsigned key = TIDX(r->h, r->st, 0);
  int stop = 0;
  goto entry;
  for (;;) {
    {
      uint32_t e = T8(tbl, key | tape[b]);
      uint64_t ns = T_N(e);
      if (!e || stp + ns > TL) { stop = 1; break; }
      if (b - blo > bspan && !((b << 3) + T_LO(e) > left && (b << 3) + T_HI(e) <= right)) { stop = 1; break; }
      tape[b] = (uint8_t)e; key = e & T_KEY; stp += ns;
      /* a real branch (predictable in sweeps) instead of a cmov keeps the next tape
         load off the table-load dependency chain */
      if (e & T_LBIT) { b--; __asm__("" : "+r"(b)); } else b++;
    }
    if ((key >> 11) != (b & 1) * 7) continue;            /* not entering a 16-cell window */
    if ((b & 7) == (key >> 11) && (b >> 3) - wlo <= wspan && stp >= brk) break;
  entry:                                                  /* (no memo break before the first step) */
    if ((key >> 11) != (b & 1) * 7 || (b >> 1) - Blo > Bspan) continue;
    unsigned hh = key >> 11;
    size_t B = b >> 1; uint32_t k16 = ((hh & 1) << 19) | ((key & 0x700) << 8);
    int brk64 = 0;
    for (;;) {
      uint32_t idx = k16 | ld16(tape + 2 * B);
      uint32_t e = t[idx];
      if (__builtin_expect(e < 2, 0)) { if (!e) e = fill16(tbl, idx); if (e == 1) break; }
      uint64_t ns = e >> 20;
      if (stp + ns > TL) break;
      st16(tape + 2 * B, (uint16_t)e); k16 = e & 0xf0000; stp += ns;
      if (e & T16_LBIT) { B--; __asm__("" : "+r"(B)); } else B++;
      if (B - Blo > Bspan) break;
      if ((B & 3) == ((k16 >> 19) * 3) && stp >= brk && (B >> 2) - wlo <= wspan) { brk64 = 1; break; }
    }
    b = 2 * B + (k16 >> 19); key = TIDX((k16 >> 19) * 7, (k16 >> 16) & 7, 0);
    if (brk64) break;
  }
  r->b = b; r->h = key >> 11; r->st = (key >> 8) & 7; r->steps = stp;
  return stop;
}

static int simulate_macro(const uint8_t tr[14], uint32_t *tbl, work_t *w, size_t *nrec, uint64_t *steps_out) {
  uint8_t *tape = w->tape;
  size_t nbytes = (SPACE_LIMIT + 7) / 8 + 1;
  memset(tape, 0, nbytes + 8);
  for (int L = MEMO_LO; L <= 6; L++) if (!memo[L]) memo[L] = calloc((size_t)1 << MEMO_BITS, sizeof(memo_t));
  for (int L = 7; L <= MEMO_TOP; L++) if (!memoN[L]) memoN[L] = calloc((size_t)(2 + 2 * (1u << (L - 6))) << MEMON_BITS, sizeof(uint64_t));
  if (!t16) t16 = calloc(T16_SIZE, sizeof(uint32_t));
  for (size_t i = 0; i < t16_n; i++) t16[t16_used[i]] = 0;
  t16_n = 0;
  if (++memo_gen == 0) {   /* never reuse a generation tag */
    for (int L = MEMO_LO; L <= 6; L++) memset(memo[L], 0, sizeof(memo_t) << MEMO_BITS);
    for (int L = 7; L <= MEMO_TOP; L++) memset(memoN[L], 0, (sizeof(uint64_t) * (2 + 2 * (1u << (L - 6)))) << MEMON_BITS);
    memo_gen = 1;
  }
  size_t pos = SPACE_LIMIT / 2, left = pos, right = pos;
  unsigned st = 0;
  uint64_t steps = 0, recbytes = 0;
  size_t n = 0;
  int reason = R_OOT;
  /* 8-cell window b usable iff 8b > left && 8b + 8 <= right && pos < SPACE_LIMIT;
     64-cell word W usable iff 64W > left && 64W + 64 <= right. */
  /* level-L window (2^L cells) number x is interior iff x * 2^L > left and
     (x + 1) * 2^L <= right, i.e. rlo[L] <= x <= rlo[L] + rspan[L].  For L = 3 (bytes),
     4 (16-cell windows) and 6..MEMO_TOP (memo words). */
  size_t rlo[MEMO_TOP + 1], rspan[MEMO_TOP + 1], blo, bspan, Blo, Bspan, wlo, wspan;
#define SET_RANGE() do { \
    for (int L_ = 3; L_ <= MEMO_TOP; L_++) { \
      size_t lo_ = (left >> L_) + 1, hi_ = right >> L_; \
      if (left < SPACE_LIMIT && hi_ >= 1 && hi_ - 1 >= lo_) { rlo[L_] = lo_; rspan[L_] = hi_ - 1 - lo_; } \
      else { rlo[L_] = SIZE_MAX / 2; rspan[L_] = 0; } \
    } \
    blo = rlo[3]; bspan = rspan[3]; Blo = rlo[4]; Bspan = rspan[4]; wlo = rlo[6]; wspan = rspan[6]; \
  } while (0)
  SET_RANGE();
  int memo_on = 1; uint64_t ep_look = 0, ep_s0 = 0, ep_t0 = __rdtsc(), off_until = 0, backoff = BACKOFF0, rr_at = 0;
  double rr = -1;   /* cycles per step of the plain run mode, -1: unknown */
  while (steps < TIME_LIMIT) {
    if (pos >= SPACE_LIMIT) goto single;
      unsigned o6 = pos & 63;
      if ((o6 == 0 || o6 == 63) && (pos >> 6) - wlo <= wspan) {
        if (memo_on) {
          uint32_t mn = 0; unsigned mvt = 0;
#define TRY_LEVEL(L)                                                                      \
          if (!mvt) {                                                                         \
            const size_t mask = ((size_t)1 << L) - 1, o = pos & mask;                         \
            if ((o == 0 || o == mask) && (pos >> L) - rlo[L] <= rspan[L]) {                   \
              enum { K = 1 << (L - 6) };                                                      \
              uint8_t *p = tape + ((pos >> L) << (L - 3));                                    \
              uint64_t k[K]; memcpy(k, p, 8 * K);                                             \
              unsigned qvt; uint32_t qn;                                                      \
              const uint64_t *nv = memo_look##L##s(tbl, k, (st << 1) | (o == mask), &qvt, &qn); \
              if ((qvt & 1) && steps + qn <= TIME_LIMIT) {                                    \
                memcpy(p, nv, 8 * K);                                                         \
                mvt = qvt; mn = qn;                                                           \
                pos = (mvt & 0x10) ? (pos | mask) + 1 : (pos & ~mask) - 1;                    \
              }                                                                               \
            }                                                                                 \
          }
#if MEMO_TOP >= 10
          TRY_LEVEL(10)
#endif
#if MEMO_TOP >= 9
          TRY_LEVEL(9)
#endif
#if MEMO_TOP >= 8
          TRY_LEVEL(8)
#endif
          TRY_LEVEL(7)
          if (!mvt) {
            uint8_t *p = tape + ((pos >> 6) << 3);
            memo_t *m = memo_look(6, tbl, ld64(p), (st << 1) | (o6 == 63));
            if ((m->vt & 1) && steps + m->n <= TIME_LIMIT) {
              st64(p, m->vw);
              mvt = m->vt; mn = m->n;
              pos = (mvt & 0x10) ? (pos | 63) + 1 : (pos & ~(size_t)63) - 1;
            }
          }
          if (++ep_look >= EP_LOOK && steps + mn > ep_s0) {
            uint64_t t = __rdtsc();
            double rm = (double)(t - ep_t0) / (double)(steps + mn - ep_s0);
            if (rr < 0 || steps - rr_at > STALE_STEPS) { memo_on = 0; off_until = steps + mn + TRIAL_STEPS; }
            else if (rm > rr) { memo_on = 0; off_until = steps + mn + backoff; if (backoff < BACKOFF_MAX) backoff <<= 1; }
            else backoff = BACKOFF0;
            ep_look = 0; ep_s0 = steps + mn; ep_t0 = t;
          }
          if (mvt) { st = (mvt >> 1) & 7; steps += mn; ST(S_msteps += mn;) continue; }
        } else if (steps >= off_until) {
          uint64_t t = __rdtsc();
          if (steps > ep_s0) { rr = (double)(t - ep_t0) / (double)(steps - ep_s0); rr_at = steps; }
          memo_on = 1; ep_look = 0; ep_s0 = steps; ep_t0 = t;
        }
      }
      {
        run_t r = { pos >> 3, (unsigned)(pos & 7), st, steps };
        int stop = run(tbl, tape, blo, bspan, left, right, Blo, Bspan, wlo, wspan, memo_on ? 0 : off_until, &r);
        pos = (r.b << 3) | r.h; st = r.st; steps = r.steps;
        if (stop) goto single;
        continue;
      }
  single:
    if (steps >= TIME_LIMIT) break;
    size_t b = pos >> 3;
    steps++; ST(S_single++;)
    if (pos >= SPACE_LIMIT) { reason = R_OOS; break; }
    unsigned o = pos & 7;
    uint8_t c = tr[st * 2 + ((tape[b] >> o) & 1)];
    if (c == 0xff) { reason = R_HALT; break; }
    tape[b] = (uint8_t)((tape[b] & ~(1u << o)) | ((c & 1u) << o));
    pos += (c & 2) ? 1 : (size_t)-1;
    st = c >> 2;
    if (pos > right || pos < left) {
      int dirR = (c & 2) != 0;
      if (n == w->cap) {
        w->cap *= 2;
        w->t = realloc(w->t, w->cap * sizeof(uint64_t));
        w->sd = realloc(w->sd, w->cap);
      }
      w->t[n] = steps;
      w->sd[n] = (uint8_t)((st << 1) | dirR);
      recbytes += right - left + 1;
      n++;
      if (dirR) right = pos; else left = pos;
      SET_RANGE();
      if (MAX_REC_BYTES && recbytes > MAX_REC_BYTES) { reason = R_RM; break; }
    }
  }
  ST(fprintf(stderr, "M\t%.3f\t%llu\t%llu\t%llu\n", (double)S_msteps / steps, (unsigned long long)S_ml[6], (unsigned long long)S_l16, (unsigned long long)S_f16); S_msteps = 0; S_ml[6] = 0; S_l16 = 0; S_f16 = 0;)
  *nrec = n;
  *steps_out = steps;
  return reason;
}

/* exact port of find_progressions(); returns number of (i,k) progressions */
static uint64_t count_progressions(const uint64_t *t, const uint8_t *sd, size_t R, int first) {
  uint64_t cnt = 0;
  for (size_t k = 1; k <= R / 3; k++) {
    for (size_t i0 = 0; i0 < k; i0++) {
      size_t i = i0;
      while (i + 3 * k < R) {
        uint8_t key = sd[i];
        /* need records i, i+k, i+2k matching for the first 2nd difference */
        if (sd[i + k] != key || sd[i + 2 * k] != key) { i += k; continue; }
        int64_t diff = (int64_t)(t[i + 2 * k] - t[i + k]) - (int64_t)(t[i + k] - t[i]);
        size_t length = 0;
        size_t j = i + 3 * k; /* next record to test */
        while (j < R && sd[j] == key &&
               (int64_t)(t[j] - t[j - k]) - (int64_t)(t[j - k] - t[j - 2 * k]) == diff) {
          length++;
          j += k;
        }
        size_t next_index = i + (length + 3) * k;
        if (length > 0 && next_index >= R) {
          cnt++;
          if (first) return cnt;
          break;
        } else {
          i += k * (length + 1);
        }
      }
    }
  }
  return cnt;
}


/* Equivalent closed form: find_progressions yields a progression for
 * (k, residue) iff the LAST four records of that residue class
 * (e-3k, e-2k, e-k, e with e in [R-k, R-1]) have the same (state, dir) and
 * equal second differences of steps_taken.  (Proof in README.txt; checked
 * against the forward port on all inputs with --check.)  O(R^2/18). */
#define COUNT_FAST_BODY(T)                                                                     \
  uint64_t cnt = 0;                                                                            \
  for (size_t k = 1; k <= R / 3; k++) {                                                        \
    size_t e0 = R - k; if (e0 < 3 * k) e0 = 3 * k;                                             \
    size_t m = R - e0;                                                                         \
    const T *A = t + e0 - 3 * k, *B = t + e0 - 2 * k, *C = t + e0 - k, *D = t + e0;           \
    const uint8_t *sA = sd + e0 - 3 * k, *sB = sd + e0 - 2 * k, *sC = sd + e0 - k, *sD = sd + e0; \
    uint64_t c = 0;                                                                            \
    for (size_t i = 0; i < m; i++)                                                             \
      c += (uint64_t)((sA[i] == sD[i]) & (sB[i] == sD[i]) & (sC[i] == sD[i]) &                 \
                      ((T)(D[i] - 3 * C[i] + 3 * B[i] - A[i]) == 0));                          \
    cnt += c;                                                                                  \
    if (first && cnt) return 1;                                                                \
  }                                                                                            \
  return cnt;
/* Same test as the original loop, branch-free per k so it vectorizes:
 * (c-b)-(b-a) == (d-c)-(c-b)  <=>  v = d - 3c + 3b - a == 0.  The count does not depend on
 * the order, and --first only needs to know whether it is > 0.  With a < b < c < d <=
 * TIME_LIMIT, |v| < 2 * TIME_LIMIT, so for TIME_LIMIT < 2^31 the test can be done mod 2^32
 * on a 32-bit copy of t (twice the lanes per vector); otherwise mod 2^64. */
static uint64_t count_fast64(const uint64_t *t, const uint8_t *sd, size_t R, int first) { COUNT_FAST_BODY(uint64_t) }
static uint64_t count_fast32(const uint32_t *t, const uint8_t *sd, size_t R, int first) { COUNT_FAST_BODY(uint32_t) }
static __thread uint32_t *t32buf; static __thread size_t t32cap;
static uint64_t count_fast(const uint64_t *t, const uint8_t *sd, size_t R, int first) {
  if (TIME_LIMIT >= (1ull << 31)) return count_fast64(t, sd, R, first);
  if (R > t32cap) { t32cap = R; free(t32buf); t32buf = malloc(t32cap * sizeof *t32buf); }
  for (size_t i = 0; i < R; i++) t32buf[i] = (uint32_t)t[i];
  return count_fast32(t32buf, sd, R, first);
}
static int CHECK = 0;

static char **lines; static size_t nlines;
static char **outs;
static size_t next_job = 0;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;

static double now(void) { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return ts.tv_sec + ts.tv_nsec * 1e-9; }

static void *worker(void *arg) {
  (void)arg;
  work_t w; w.cap = 1 << 16; w.t = malloc(w.cap * 8); w.sd = malloc(w.cap); w.tape = malloc(SPACE_LIMIT + 32); uint32_t *tbl = calloc(TBL_SIZE, sizeof(uint32_t));
  for (;;) {
    pthread_mutex_lock(&mu); size_t j = next_job++; pthread_mutex_unlock(&mu);
    if (j >= nlines) break;
    uint8_t tr[14];
    char buf[256];
    double t0 = now();
    if (parse_tm(lines[j], tr)) { snprintf(buf, sizeof buf, "%s\tERROR\t0\t0\t0\t0\t0\n", lines[j]); outs[j] = strdup(buf); continue; }
    size_t R; uint64_t steps;
    int reason;
    if (USE_MACRO) { memset(tbl, 0, TBL_SIZE * sizeof *tbl); cur_tr = tr; reason = simulate_macro(tr, tbl, &w, &R, &steps); }
    else reason = simulate(tr, &w, &R, &steps);
    double t1 = now();
    uint64_t c = count_fast(w.t, w.sd, R, FIRST);
    double t2 = now();
    if (CHECK) {
      double t3 = now();
      uint64_t c2 = count_progressions(w.t, w.sd, R, FIRST);
      double t4 = now();
      snprintf(buf, sizeof buf, "%s\t%s\t%zu\t%llu\t%llu\t%.6f\t%.6f\t%llu\t%.6f\n", lines[j], RNAME[reason], R,
               (unsigned long long)steps, (unsigned long long)c, t1 - t0, t2 - t1, (unsigned long long)c2, t4 - t3);
    } else
    snprintf(buf, sizeof buf, "%s\t%s\t%zu\t%llu\t%llu\t%.6f\t%.6f\n", lines[j], RNAME[reason], R,
             (unsigned long long)steps, (unsigned long long)c, t1 - t0, t2 - t1);
    outs[j] = strdup(buf);
  }
#ifdef STATS
  fprintf(stderr,"look %llu miss %llu inval %llu msteps %llu bsteps %llu bcnt %llu single %llu esteps %llu ecnt %llu m4 %llu m5 %llu m6 %llu l7 %llu s7 %llu m7 %llu\n",(unsigned long long)S_look,(unsigned long long)S_miss,(unsigned long long)S_inval,(unsigned long long)S_msteps,(unsigned long long)S_bsteps,(unsigned long long)S_bcnt,(unsigned long long)S_single,(unsigned long long)S_esteps,(unsigned long long)S_ecnt,(unsigned long long)S_ml[4],(unsigned long long)S_ml[5],(unsigned long long)S_ml[6],(unsigned long long)S_l7,(unsigned long long)S_s7,(unsigned long long)S_ml[7]);
#endif
  free(w.t); free(w.sd); free(w.tape); free(tbl);
  return NULL;
}

int main(int argc, char **argv) {
  int threads = 1; const char *in = NULL, *out = NULL;
  for (int a = 1; a < argc; a++) {
    if (!strcmp(argv[a], "--time-limit")) TIME_LIMIT = (uint64_t)atof(argv[++a]);
    else if (!strcmp(argv[a], "--space-limit")) SPACE_LIMIT = (size_t)atof(argv[++a]);
    else if (!strcmp(argv[a], "--max-record-mb")) MAX_REC_BYTES = (uint64_t)atof(argv[++a]) << 20;
    else if (!strcmp(argv[a], "--threads")) threads = atoi(argv[++a]);
    else if (!strcmp(argv[a], "--first")) FIRST = 1;
    else if (!strcmp(argv[a], "--nomacro")) USE_MACRO = 0;
    else if (!strcmp(argv[a], "--check")) CHECK = 1;
    else if (!in) in = argv[a]; else out = argv[a];
  }
  if (!in) { fprintf(stderr, "usage: bpf [--time-limit N] [--space-limit N] [--max-record-mb N] [--first] [--threads N] INPUT [OUTPUT]\n"); return 2; }
  FILE *f = fopen(in, "r"); if (!f) { perror(in); return 1; }
  size_t cap = 1024; lines = malloc(cap * sizeof *lines);
  char *ln = NULL; size_t lc = 0;
  while (getline(&ln, &lc, f) > 0) {
    char tmbuf[256];
    if (sscanf(ln, "%255s", tmbuf) != 1 || tmbuf[0] == '#') continue;
    if (nlines == cap) { cap *= 2; lines = realloc(lines, cap * sizeof *lines); }
    lines[nlines++] = strdup(tmbuf);
  }
  fclose(f);
  outs = calloc(nlines, sizeof *outs);
  double t0 = now();
  pthread_t th[256]; if (threads > 256) threads = 256;
  for (int i = 0; i < threads; i++) pthread_create(&th[i], NULL, worker, NULL);
  for (int i = 0; i < threads; i++) pthread_join(th[i], NULL);
  FILE *o = out ? fopen(out, "w") : stdout;
  fprintf(o, "# bpf time_limit=%llu space_limit=%zu max_record_bytes=%llu first=%d macro=%d\n", (unsigned long long)TIME_LIMIT, SPACE_LIMIT, (unsigned long long)MAX_REC_BYTES, FIRST, USE_MACRO);
  fprintf(o, CHECK ? "tm\treason\trecords\tsim_steps\tcandidates\tt_sim\tt_enum\tcand_forward\tt_forward\n" : "tm\treason\trecords\tsim_steps\tcandidates\tt_sim\tt_enum\n");
  for (size_t j = 0; j < nlines; j++) fputs(outs[j], o);
  if (out) fclose(o);
  fprintf(stderr, "bpf: %zu machines, %.2f s wall, %d threads\n", nlines, now() - t0, threads);
  return 0;
}
