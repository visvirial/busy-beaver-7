/* haltsim.c -- exact halting simulator for BB(7) residual machines (2026-12-06).
 *
 * Runs each machine from the blank tape for at most LIMIT steps and reports
 * whether it halts within LIMIT steps, with the exact step count.
 * Step convention: every transition is one step, the halting transition
 * ('---') included (bbchallenge convention): a machine whose first transition
 * is the halt has steps = 1.
 *
 * Output (one line per machine, written when it finishes; order = completion
 * order when --threads > 1):
 *   tm <TAB> status <TAB> steps <TAB> seconds <TAB> reason
 *   status: HALT            -- halts; steps = exact step count (<= LIMIT)
 *           NOHALT_AT_LIMIT -- does not halt within LIMIT steps; steps = steps
 *                              simulated (LIMIT, or less when reason is a proof)
 *           ERROR           -- parse error / out of memory (steps simulated so far)
 *   reason: halt | limit | cycle (head trapped forever in an 8-cell window:
 *           never halts) | escape (head runs forever into blank tape: never
 *           halts) | oom (tape would exceed --max-tape-mb) | parse
 *
 * Macro mode (default) is the window/memo engine of bb7bouncer_wide/src/bpf.c
 * (m3opt, 2026-12-04) with the record logic removed and an unbounded tape:
 *   - bit-packed tape; aligned 8-cell windows are crossed with one lookup in a
 *     lazily filled per-machine table (state, entry cell, contents) ->
 *     (contents, state, exit side, steps); 16-cell windows likewise;
 *   - 64..256-cell windows are crossed with hash-memoised "crossings" built
 *     recursively from their two halves (direct-mapped caches; content-keyed,
 *     so a hit is a pure function of the window and exact);
 *   - a window is used only if it lies inside the allocated tape with a
 *     margin; otherwise the engine single-steps.  When the head comes within
 *     GROW_MARGIN cells of an end, the tape is doubled (re-centred);
 *   - every table/memo fill follows the actual trajectory, so a fill that
 *     proves the head can never leave an 8-cell window (more steps than the
 *     7*8*256 configurations) proves non-halting ("cycle").
 * Halting inside a window, or a crossing that would pass LIMIT, falls back to
 * single steps, so HALT steps are exact and never exceed LIMIT.
 * --naive: plain byte tape, one transition per iteration (reference).
 *
 * usage: haltsim [--limit N] [--naive] [--threads N] [--max-tape-mb M] [--init-bytes B] [INPUT|-] [OUTPUT]
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <pthread.h>
#include <time.h>

static uint64_t TIME_LIMIT = 10000000000ull;
static size_t MAX_TAPE_BYTES = (size_t)1 << 30;
static int NAIVE = 0;
static int STATS = 0;     /* --stats: 6th column memo/run/single step split and tape size (diagnostics only) */
static __thread uint64_t st_memo, st_run, st_single, st_tape;
static size_t INIT_BYTES = 4096;   /* initial macro tape (bytes); --init-bytes (testing the growth path) */

enum { R_HALT = 0, R_LIMIT, R_CYCLE, R_ESCAPE, R_OOM, R_PARSE };
static const char *RNAME[] = {"halt", "limit", "cycle", "escape", "oom", "parse"};
static const char *SNAME[] = {"HALT", "NOHALT_AT_LIMIT", "NOHALT_AT_LIMIT", "NOHALT_AT_LIMIT", "ERROR", "ERROR"};

/* transition: bit0 write, bit1 dir(1=R), bits2-4 next, 0xff = halt */
static int parse_tm(const char *s, uint8_t tr[14]) {
  for (int i = 0; i < 14; i++) tr[i] = 0xff;
  int g = 0, len = strlen(s), p = 0;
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
  if (g != 7) return -1;
  for (int i = 0; i < 14; i++) if (tr[i] != 0xff && (tr[i] >> 2) >= g) return -1;
  return 0;
}

/* ---------------------------------------------------------------- naive */
static int simulate_naive(const uint8_t tr[14], uint64_t *steps_out) {
  size_t n = 1 << 16;
  uint8_t *tape = calloc(n, 1);
  size_t pos = n / 2;
  unsigned st = 0;
  uint64_t steps = 0;
  int reason = R_LIMIT;
  while (steps < TIME_LIMIT) {
    steps++;
    uint8_t c = tr[st * 2 + tape[pos]];
    if (c == 0xff) { reason = R_HALT; break; }
    tape[pos] = c & 1;
    pos += (c & 2) ? 1 : (size_t)-1;
    st = c >> 2;
    if (__builtin_expect(pos == 0 || pos == n - 1, 0)) {
      if (2 * n > MAX_TAPE_BYTES * 8) { reason = R_OOM; break; }   /* same cell budget as macro mode */
      uint8_t *nt = calloc(2 * n, 1);
      if (!nt) { reason = R_OOM; break; }
      memcpy(nt + n / 2, tape, n); free(tape); tape = nt; pos += n / 2; n *= 2;
    }
  }
  free(tape);
  *steps_out = steps;
  return reason;
}

/* ---------------------------------------------------------------- macro */
/* 8-cell table entry, index TIDX(h, st, w) = h<<11 | st<<8 | w:
 *   bits 0-7 new window, 8-10 new state, 11-13 entry cell in the next window
 *   (0: exit right, 7: exit left), bits 14-31 steps n (1..14336);
 *   0 = not computed yet, 1 = invalid (halts inside, or loops inside: then
 *   loop_proven is set). */
#define TIDX(h, st, w) (((unsigned)(h) << 11) | ((unsigned)(st) << 8) | (unsigned)(w))
#define T_LBIT (1u << 11)
#define T_KEY 0x3f00u
#define T_N(e) ((e) >> 14)
#define TBL_SIZE (8 * 2048)
#define LOOP8 (7u * 8u * 256u)
static __thread const uint8_t *cur_tr;
static __thread int loop_proven;
static __attribute__((noinline)) uint32_t fill8(uint32_t *tbl, unsigned idx) {
  const uint8_t *tr = cur_tr;
  unsigned h0 = idx >> 11, st0 = (idx >> 8) & 7, w0 = idx & 255;
  unsigned st = st0, w = w0; int h = h0; unsigned n = 0; uint32_t e = 1;
  for (;;) {
    uint8_t c = tr[st * 2 + ((w >> h) & 1)];
    if (c == 0xff) break;              /* halts inside: invalid (single-stepped) */
    w = (w & ~(1u << h)) | ((unsigned)(c & 1) << h);
    h += (c & 2) ? 1 : -1;
    st = c >> 2;
    n++;
    if (h < 0 || h > 7) { e = w | (st << 8) | ((h > 7 ? 0u : 7u) << 11) | (n << 14); break; }
    if (n > LOOP8) { loop_proven = 1; break; }   /* a configuration repeated: trapped forever */
  }
  tbl[idx] = e;
  return e == 1 ? 0 : e;
}
static inline uint32_t T8(uint32_t *tbl, unsigned idx) {
  uint32_t e = tbl[idx];
  if (__builtin_expect(e < 2, 0)) e = e ? 0 : fill8(tbl, idx);
  return e;
}

#ifndef MEMO_BITS
#define MEMO_BITS 14
#endif
#define MEMO_CAP (1u << 20)
#ifndef MISS_STEPS
#define MISS_STEPS 64
#endif
#define EP_LOOK 1024
#define BACKOFF0 (1ull << 20)
#define BACKOFF_MAX (1ull << 26)
static __thread uint64_t memo_miss;
typedef struct { uint64_t kw, vw; uint32_t gen, n; uint8_t kt, vt; } memo_t;
static __thread memo_t *memo[7];  /* levels 4..6 */ static __thread uint32_t memo_gen;

static inline uint64_t ld64(const uint8_t *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static inline void st64(uint8_t *p, uint64_t v) { memcpy(p, &v, 8); }

/* returns slot with vt: bit0 valid, bits1-3 state, bit4 exit right; vw new contents; n steps */
static memo_t *memo_look(int L, uint32_t *tbl, uint64_t word, unsigned kt) {
  uint64_t hsh = word * 0xD6E8FEB86659FD93ull;
  memo_t *m = &memo[L][(hsh >> (64 - MEMO_BITS)) ^ kt];
  if (m->gen == memo_gen && m->kw == word && m->kt == kt) return m;
  memo_miss++;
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
  memo_miss++;                                                                                  \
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
  t16_used[t16_n++] = idx;
  t16[idx] = e16;
  return e16;
}

/* Macro run between memo lookups (bpf.c run() without records): 8-cell windows
 * are crossed while interior (blo <= b <= blo + bspan, i.e. the window and its
 * exit cell lie inside the allocated tape); on entering an interior 16-cell window
 * the run continues with 16-cell windows.  Returns 0 on entering an interior
 * 64-cell word once steps >= brk; returns 1 when the 8-cell window at the current
 * position cannot be crossed (halts / loops inside, not interior, or time limit):
 * single-step it. */
typedef struct { size_t b; unsigned h, st; uint64_t steps; } run_t;
static __attribute__((noinline)) int run(uint32_t *restrict tbl, uint8_t *restrict tape,
                                         size_t blo, size_t bspan,
                                         size_t Blo, size_t Bspan, size_t wlo, size_t wspan, uint64_t brk, run_t *r) {
  uint32_t *restrict t = t16;
  size_t b = r->b; uint64_t stp = r->steps; const uint64_t TL = TIME_LIMIT;
  unsigned key = TIDX(r->h, r->st, 0);
  int stop = 0;
  goto entry;
  for (;;) {
    {
      if (b - blo > bspan) { stop = 1; break; }
      uint32_t e = T8(tbl, key | tape[b]);
      uint64_t ns = T_N(e);
      if (!e || stp + ns > TL) { stop = 1; break; }
      tape[b] = (uint8_t)e; key = e & T_KEY; stp += ns;
      if (e & T_LBIT) { b--; __asm__("" : "+r"(b)); } else b++;
    }
    if ((key >> 11) != (b & 1) * 7) continue;            /* not entering a 16-cell window */
    if ((b & 7) == (key >> 11) && (b >> 3) - wlo <= wspan && stp >= brk) break;
  entry:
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

#define SLACK 64             /* bytes after the tape (ld64 / memcpy of windows) */
#define GROW_MARGIN 512      /* cells: grow when the single-stepping head is this close to an end */
#define MARGIN_L 255         /* windows must lie in cells (MARGIN_L, ncells - MARGIN_R] */
#define MARGIN_R 256

typedef struct { uint8_t *tape; size_t nbytes; } tape_t;

/* is every cell at or right of x (dir 1) / at or left of x (dir 0) blank? */
static int blank_side(const uint8_t *tape, size_t nbytes, size_t x, int right) {
  size_t B = x >> 3; unsigned o = x & 7;
  if (right) {
    if (tape[B] >> o) return 0;
    for (size_t i = B + 1; i < nbytes; i++) if (tape[i]) return 0;
  } else {
    if ((unsigned)(tape[B] << (7 - o)) & 0xff) return 0;
    for (size_t i = 0; i < B; i++) if (tape[i]) return 0;
  }
  return 1;
}
/* in state st facing blank tape toward dir: do the 0-transitions keep moving that way forever? */
static int escapes(const uint8_t tr[14], unsigned st, int right) {
  unsigned seen = 0;
  for (;;) {
    if (seen & (1u << st)) return 1;
    seen |= 1u << st;
    uint8_t c = tr[st * 2];
    if (c == 0xff || (((c & 2) != 0) != right)) return 0;
    st = c >> 2;
  }
}

static int simulate_macro(const uint8_t tr[14], uint32_t *tbl, tape_t *tp, uint64_t *steps_out) {
  for (int L = 4; L <= 6; L++) if (!memo[L]) memo[L] = calloc((size_t)1 << MEMO_BITS, sizeof(memo_t));
  for (int L = 7; L <= MEMO_TOP; L++) if (!memoN[L]) memoN[L] = calloc((size_t)(2 + 2 * (1u << (L - 6))) << MEMON_BITS, sizeof(uint64_t));
  if (!t16) t16 = calloc(T16_SIZE, sizeof(uint32_t));
  for (size_t i = 0; i < t16_n; i++) t16[t16_used[i]] = 0;
  t16_n = 0;
  if (++memo_gen == 0) {   /* never reuse a generation tag */
    for (int L = 4; L <= 6; L++) memset(memo[L], 0, sizeof(memo_t) << MEMO_BITS);
    for (int L = 7; L <= MEMO_TOP; L++) memset(memoN[L], 0, (sizeof(uint64_t) * (2 + 2 * (1u << (L - 6)))) << MEMON_BITS);
    memo_gen = 1;
  }
  memset(tbl, 0, TBL_SIZE * sizeof *tbl);
  cur_tr = tr; loop_proven = 0;
  size_t nbytes = INIT_BYTES;
  if (tp->nbytes != nbytes) { free(tp->tape); tp->tape = malloc(nbytes + SLACK); tp->nbytes = nbytes; }
  nbytes = tp->nbytes;
  uint8_t *tape = tp->tape;
  memset(tape, 0, nbytes + SLACK);
  size_t ncells = nbytes * 8;
  size_t pos = ncells / 2;
  unsigned st = 0;
  uint64_t steps = 0;
  int reason = R_LIMIT;
  size_t rlo[MEMO_TOP + 1], rspan[MEMO_TOP + 1], blo, bspan, Blo, Bspan, wlo, wspan;
  /* level-L window x is usable iff x * 2^L > MARGIN_L and (x + 1) * 2^L <= ncells - MARGIN_R */
#define SET_RANGE() do { \
    for (int L_ = 3; L_ <= MEMO_TOP; L_++) { \
      size_t lo_ = ((size_t)MARGIN_L >> L_) + 1, hi_ = (ncells - MARGIN_R) >> L_; \
      rlo[L_] = lo_; rspan[L_] = hi_ - 1 - lo_; \
    } \
    blo = rlo[3]; bspan = rspan[3]; Blo = rlo[4]; Bspan = rspan[4]; wlo = rlo[6]; wspan = rspan[6]; \
  } while (0)
  SET_RANGE();
  int memo_on = 1; uint64_t ep_look = 0, ep_steps = 0, ep_miss0 = memo_miss, off_until = 0, backoff = BACKOFF0;
  while (steps < TIME_LIMIT) {
    if (loop_proven) { reason = R_CYCLE; break; }
    {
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
          ep_look++; ep_steps += mn;
          if (ep_look >= EP_LOOK) {   /* adaptivity only picks the path, never the result */
            if ((memo_miss - ep_miss0) * MISS_STEPS > ep_steps) {
              memo_on = 0; off_until = steps + mn + backoff; if (backoff < BACKOFF_MAX) backoff <<= 1;
            } else backoff = BACKOFF0;
            ep_look = 0; ep_steps = 0; ep_miss0 = memo_miss;
          }
          if (mvt) { st = (mvt >> 1) & 7; steps += mn; st_memo += mn; continue; }
          if (loop_proven) { reason = R_CYCLE; break; }
        } else if (steps >= off_until) { memo_on = 1; ep_look = 0; ep_steps = 0; ep_miss0 = memo_miss; }
      }
      {
        run_t r = { pos >> 3, (unsigned)(pos & 7), st, steps };
        int stop = run(tbl, tape, blo, bspan, Blo, Bspan, wlo, wspan, memo_on ? 0 : off_until, &r);
        pos = (r.b << 3) | r.h; st = r.st; st_run += r.steps - steps; steps = r.steps;
        if (stop) goto single;
        continue;
      }
    }
  single:
    if (loop_proven) { reason = R_CYCLE; break; }
    if (steps >= TIME_LIMIT) break;
    if (pos < GROW_MARGIN || pos >= ncells - GROW_MARGIN) {
      int right = pos >= ncells - GROW_MARGIN;
      if (blank_side(tape, nbytes, pos, right) && escapes(tr, st, right)) { reason = R_ESCAPE; break; }
      size_t nb2 = 2 * nbytes;
      if (nb2 > MAX_TAPE_BYTES) { reason = R_OOM; break; }
      uint8_t *nt = malloc(nb2 + SLACK);
      if (!nt) { reason = R_OOM; break; }
      size_t off = (nb2 - nbytes) / 2 & ~(size_t)63;
      memset(nt, 0, nb2 + SLACK);
      memcpy(nt + off, tape, nbytes);
      free(tape); tape = tp->tape = nt; tp->nbytes = nbytes = nb2; ncells = nbytes * 8;
      pos += off * 8;
      SET_RANGE();
    }
    size_t b = pos >> 3;
    steps++; st_single++;
    unsigned o = pos & 7;
    uint8_t c = tr[st * 2 + ((tape[b] >> o) & 1)];
    if (c == 0xff) { reason = R_HALT; break; }
    tape[b] = (uint8_t)((tape[b] & ~(1u << o)) | ((c & 1u) << o));
    pos += (c & 2) ? 1 : (size_t)-1;
    st = c >> 2;
  }
  st_tape = nbytes;
  *steps_out = steps;
  return reason;
}

/* ---------------------------------------------------------------- driver */
static char **lines; static size_t nlines, next_job;
static FILE *outf;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;

static double now(void) { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return ts.tv_sec + ts.tv_nsec * 1e-9; }

static void *worker(void *arg) {
  (void)arg;
  uint32_t *tbl = calloc(TBL_SIZE, sizeof(uint32_t));
  tape_t tp = { NULL, 0 };
  for (;;) {
    pthread_mutex_lock(&mu); size_t j = next_job++; pthread_mutex_unlock(&mu);
    if (j >= nlines) break;
    uint8_t tr[14];
    uint64_t steps = 0;
    int reason;
    double t0 = now(); st_memo = st_run = st_single = st_tape = 0;
    if (parse_tm(lines[j], tr)) reason = R_PARSE;
    else if (NAIVE) reason = simulate_naive(tr, &steps);
    else reason = simulate_macro(tr, tbl, &tp, &steps);
    double t1 = now();
    if (tp.nbytes != INIT_BYTES) { free(tp.tape); tp.tape = NULL; tp.nbytes = 0; }  /* do not keep huge tapes */
    pthread_mutex_lock(&mu);
    if (STATS) fprintf(outf, "%s\t%s\t%llu\t%.6f\t%s\tmemo=%llu run=%llu single=%llu tape_bytes=%llu\n", lines[j], SNAME[reason], (unsigned long long)steps, t1 - t0, RNAME[reason],
                       (unsigned long long)st_memo, (unsigned long long)st_run, (unsigned long long)st_single, (unsigned long long)st_tape);
    else fprintf(outf, "%s\t%s\t%llu\t%.6f\t%s\n", lines[j], SNAME[reason], (unsigned long long)steps, t1 - t0, RNAME[reason]);
    fflush(outf);
    pthread_mutex_unlock(&mu);
  }
  free(tbl); free(tp.tape);
  return NULL;
}

static uint64_t parse_num(const char *s) {
  char *e; unsigned long long v = strtoull(s, &e, 10);
  if (*e) v = (unsigned long long)strtod(s, NULL);
  return v;
}

int main(int argc, char **argv) {
  int threads = 1; const char *in = NULL, *out = NULL;
  for (int a = 1; a < argc; a++) {
    if (!strcmp(argv[a], "--limit") && a + 1 < argc) TIME_LIMIT = parse_num(argv[++a]);
    else if (!strcmp(argv[a], "--threads") && a + 1 < argc) threads = atoi(argv[++a]);
    else if (!strcmp(argv[a], "--max-tape-mb") && a + 1 < argc) MAX_TAPE_BYTES = (size_t)parse_num(argv[++a]) << 20;
    else if (!strcmp(argv[a], "--init-bytes") && a + 1 < argc) { INIT_BYTES = (size_t)parse_num(argv[++a]); if (INIT_BYTES < 256) INIT_BYTES = 256; INIT_BYTES &= ~(size_t)63; }
    else if (!strcmp(argv[a], "--naive")) NAIVE = 1;
    else if (!strcmp(argv[a], "--stats")) STATS = 1;
    else if (argv[a][0] == '-' && argv[a][1] == '-') { fprintf(stderr, "haltsim: unknown option %s\n", argv[a]); return 2; }
    else if (!in) in = argv[a]; else out = argv[a];
  }
  if (threads < 1) threads = 1;
  FILE *f = (!in || !strcmp(in, "-")) ? stdin : fopen(in, "r");
  if (!f) { perror(in); return 1; }
  size_t cap = 1024; lines = malloc(cap * sizeof *lines);
  char *ln = NULL; size_t lc = 0;
  while (getline(&ln, &lc, f) > 0) {
    char tmbuf[256];
    if (sscanf(ln, "%255s", tmbuf) != 1 || tmbuf[0] == '#') continue;
    if (nlines == cap) { cap *= 2; lines = realloc(lines, cap * sizeof *lines); }
    lines[nlines++] = strdup(tmbuf);
  }
  if (f != stdin) fclose(f);
  outf = out ? fopen(out, "w") : stdout;
  if (!outf) { perror(out); return 1; }
  double t0 = now();
  pthread_t th[256]; if (threads > 256) threads = 256;
  for (int i = 0; i < threads; i++) pthread_create(&th[i], NULL, worker, NULL);
  for (int i = 0; i < threads; i++) pthread_join(th[i], NULL);
  if (out && fclose(outf)) { perror(out); return 1; }
  fprintf(stderr, "haltsim: %zu machines, limit %llu, %s, %.2f s wall, %d threads\n", nlines,
          (unsigned long long)TIME_LIMIT, NAIVE ? "naive" : "macro", now() - t0, threads);
  return 0;
}
