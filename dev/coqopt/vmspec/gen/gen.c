/* gen.c: certificate generator for the FastTC72 checker (vmspec track).
 *
 * Input (stdin, TSV, header optional): id tm kind T P n0 ...   (bench.tsv / certs layout; kind TC|CYCLER)
 * Output (stdout, TSV): id tm kind T1 P1 k d status
 *   T1  real TM steps from c0 to the start configuration X (head on a fresh cell for TC)
 *   P1  period in real steps (P column of the input; for CYCLER the P column too)
 *   k   number of cells kept behind the head (sgn-relative "l" side) in the bounded run
 *   d   number of fresh zero cells appended in front (= shift; 0 for cyclers)
 *   status OK | NOCAND | EMUFAIL
 * The certificate is only a hint: the Coq checker re-verifies everything (soundness never depends on it).
 *
 * TC: let R_0 < R_1 < ... be the times at which the head stands on a never-visited cell beyond the
 * current right (resp. left) end of the visited region (time 0 counts as a right record).  A candidate
 * is a pair of records i < j on the same side with R_j - R_i = P and equal states; d = j - i,
 * k = pos(R_i) - min{pos(t) : R_i <= t <= R_j} (mirrored for the left side).  Each candidate is
 * re-checked by an exact emulation of the Coq check before being emitted; on failure the next is tried.
 * CYCLER: T1 = T (input iteration budget, which is >= busycoq's real step count, so the configuration
 * is inside the cycle and the cycle's region is already explicit), k = |l|, d = 0.  Emulated as well.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#ifndef SKIPMAX
#define SKIPMAX 8
#endif

typedef long long ll;
static int W[7][2], Dm[7][2], Nx[7][2]; /* Nx = -1 : halt */

static int parse(const char *s) {
  for (int q = 0; q < 7; q++)
    for (int m = 0; m < 2; m++) {
      const char *t = s + q * 7 + m * 3;
      if (t[0] == '-') { Nx[q][m] = -1; W[q][m] = 0; Dm[q][m] = 1; continue; }
      W[q][m] = t[0] - '0'; Dm[q][m] = t[1] == 'R' ? 1 : -1; Nx[q][m] = t[2] - 'A';
      if (Nx[q][m] < 0 || Nx[q][m] > 6) return 0;
    }
  return 1;
}

/* growable tape */
typedef struct { unsigned char *a; ll off, n; } Tape;
static void tinit(Tape *t) { t->n = 1 << 20; t->a = calloc(t->n, 1); t->off = t->n / 2; }
static inline void tensure(Tape *t, ll p) {
  ll i = p + t->off;
  if (i >= 0 && i < t->n) return;
  ll nn = t->n * 2; unsigned char *b = calloc(nn, 1); ll sh = (nn - t->n) / 2;
  memcpy(b + sh, t->a, t->n); free(t->a); t->a = b; t->off += sh; t->n = nn; tensure(t, p);
}
#define CELL(t, p) ((t)->a[(p) + (t)->off])

/* simple machine state */
typedef struct { Tape t; ll pos, minv, maxv; int q, g; ll time; int halted; } M;
static void minit(M *m) { tinit(&m->t); m->pos = 0; m->minv = 0; m->maxv = -1; m->q = 0; m->g = 1; m->time = 0; m->halted = 0; }
/* visited region [minv,maxv]; head cell becomes visited when it is written */
static inline int mstep(M *m) {
  tensure(&m->t, m->pos);
  int s = CELL(&m->t, m->pos), q = m->q;
  if (Nx[q][s] < 0) { m->halted = 1; return 0; }
  CELL(&m->t, m->pos) = W[q][s];
  if (m->pos < m->minv) m->minv = m->pos;
  if (m->pos > m->maxv) m->maxv = m->pos;
  m->g = Dm[q][s]; m->pos += m->g; m->q = Nx[q][s]; m->time++;
  return 1;
}

/* Emulate the Coq check: phase 1 to T1, then bounded phase 2.  g=+1 (R) / -1 (L) is the facing dir.
 * sgn-relative: front list r = cells pos, pos+g, ... up to the visited end (empty if pos is outside),
 * back list l = cells pos-g, pos-2g, ... down to the other visited end. */
static int emulate(ll T1, ll P1, ll k, ll d, ll *kfull) {
  M m; minit(&m);
  for (ll i = 0; i < T1; i++) if (!mstep(&m)) { free(m.t.a); return 0; }
  int g = m.g; ll p = m.pos;
  ll rlen, llen;
  if (g == 1) { rlen = (m.maxv >= p) ? m.maxv - p + 1 : 0; llen = p - m.minv; if (m.maxv < p) llen = p - m.minv; }
  else { rlen = (m.minv <= p) ? p - m.minv + 1 : 0; llen = m.maxv - p; }
  if (llen < 0) llen = 0;
  if (kfull) *kfull = llen;
  if (k > llen) k = llen;
  /* window: back end b = p - g*k (inclusive), front end f = p + g*(rlen+d-1) (inclusive) */
  ll lo = g == 1 ? p - k : p - (rlen + d - 1), hi = g == 1 ? p + rlen + d - 1 : p + k;
  ll wn = hi - lo + 1;
  unsigned char *snap = malloc(wn > 0 ? wn : 1);
  for (ll x = lo; x <= hi; x++) {
    tensure(&m.t, x);
    int inr = g == 1 ? (x >= p && x < p + rlen) : (x <= p && x > p - rlen);
    int inl = g == 1 ? (x < p) : (x > p);
    snap[x - lo] = (inr || inl) ? CELL(&m.t, x) : 0;
    CELL(&m.t, x) = snap[x - lo];
  }
  int q0 = m.q;
  if (P1 <= 0) { free(snap); free(m.t.a); return 0; }
  for (ll i = 0; i < P1; i++) {
    if (m.pos < lo || m.pos > hi) { free(snap); free(m.t.a); return 0; }
    if (!mstep(&m)) { free(snap); free(m.t.a); return 0; }
  }
  int ok = (m.q == q0) && (m.g == g) && (m.pos == p + g * d);
  if (ok) {
    /* r2 = r (shifted by d): cells p+g*d+g*j == snapshot p+g*j, j < rlen; and front length equal */
    for (ll j = 0; j < rlen && ok; j++) ok = CELL(&m.t, p + g * d + g * j) == snap[p + g * j - lo];
    /* l1 prefix of l2: cells p+g*d-g*(j+1) == snapshot p-g*(j+1), j < k */
    for (ll j = 0; j < k && ok; j++) ok = CELL(&m.t, p + g * d - g * (j + 1)) == snap[p - g * (j + 1) - lo];
  }
  free(snap); free(m.t.a);
  return ok;
}

typedef struct { ll *a; ll n, cap; } V;
static void vpush(V *v, ll x) { if (v->n == v->cap) { v->cap = v->cap ? v->cap * 2 : 1024; v->a = realloc(v->a, v->cap * sizeof(ll)); } v->a[v->n++] = x; }

/* staircase: blocks (start index, value), for "min since record i" (right side) */
typedef struct { V st, val; } Stair;
static ll stair_query(Stair *s, ll i) {
  ll lo = 0, hi = s->st.n - 1;
  while (lo < hi) { ll mid = (lo + hi + 1) / 2; if (s->st.a[mid] <= i) lo = mid; else hi = mid - 1; }
  return s->val.a[lo];
}

static int find_tc(ll Tlim, ll P, ll *oT, ll *ok_, ll *od, int skip, ll tmin) {
  M m; minit(&m);
  /* right records */
  V Rt = {0}, Rq = {0}, Lt = {0}, Lq = {0};
  Stair sr = {{0}}, sl = {{0}}; /* sr: min since right record i (values increasing), sl: -max since left record */
  ll maxp = 0, minp = 0; ll ri = 0, li = 0; int found = 0; int nskip = 0;
  vpush(&Rt, 0); vpush(&Rq, 0); vpush(&sr.st, 0); vpush(&sr.val, 0);
  while (m.time <= Tlim) {
    /* update staircases with current position */
    ll x = m.pos;
    { ll s0 = -1; while (sr.st.n && sr.val.a[sr.st.n - 1] > x) { s0 = sr.st.a[sr.st.n - 1]; sr.st.n--; sr.val.n--; }
      if (s0 >= 0) { if (sr.st.n && sr.val.a[sr.st.n - 1] == x) {} else { vpush(&sr.st, s0); vpush(&sr.val, x); } } }
    { ll s0 = -1; while (sl.st.n && sl.val.a[sl.st.n - 1] > -x) { s0 = sl.st.a[sl.st.n - 1]; sl.st.n--; sl.val.n--; }
      if (s0 >= 0) { if (sl.st.n && sl.val.a[sl.st.n - 1] == -x) {} else { vpush(&sl.st, s0); vpush(&sl.val, -x); } } }
    if (!mstep(&m)) break;
    if (m.pos > maxp) {
      maxp = m.pos; ll j = Rt.n; vpush(&Rt, m.time); vpush(&Rq, m.q); vpush(&sr.st, j); vpush(&sr.val, m.pos);
      while (Rt.a[ri] < m.time - P) ri++;
      if (Rt.a[ri] == m.time - P && Rq.a[ri] == m.q && ri < j) {
        ll k = Rt.a[ri] == 0 ? 0 : 0; (void)k;
        ll mn = stair_query(&sr, ri); ll pi = 0 + ri; /* pos of right record ri = ri (records step by 1 from 0) */
        ll kk = pi - mn; ll dd = j - ri;
        if (Rt.a[ri] >= tmin && nskip++ >= skip) { *oT = Rt.a[ri]; *ok_ = kk; *od = dd; found = 1; break; }
      }
    }
    if (m.pos < minp) {
      minp = m.pos; ll j = Lt.n; vpush(&Lt, m.time); vpush(&Lq, m.q); vpush(&sl.st, j); vpush(&sl.val, -m.pos);
      while (Lt.a[li] < m.time - P) li++;
      if (Lt.a[li] == m.time - P && Lq.a[li] == m.q && li < j) {
        ll mxneg = stair_query(&sl, li); ll pi = -(li + 1);
        ll kk = (-mxneg) - pi; ll dd = j - li;
        if (Lt.a[li] >= tmin && nskip++ >= skip) { *oT = Lt.a[li]; *ok_ = kk; *od = dd; found = 1; break; }
      }
    }
  }
  free(m.t.a); free(Rt.a); free(Rq.a); free(Lt.a); free(Lq.a); free(sr.st.a); free(sr.val.a); free(sl.st.a); free(sl.val.a);
  return found;
}

/* busycoq TC_state.upds semantics: iteration count after t steps = t + (number of distinct cells read,
   including the current head cell).  Return the largest t whose iteration count is <= Tit. */
static ll busy_time(ll Tit) {
  M m; minit(&m); ll t = 0;
  for (;;) {
    ll lo = m.minv < m.pos ? m.minv : m.pos, hi = m.maxv > m.pos ? m.maxv : m.pos;
    if (m.maxv < m.minv) { lo = hi = m.pos; }
    ll it = m.time + (hi - lo + 1);
    if (it > Tit) break;
    t = m.time;
    if (!mstep(&m)) break;
  }
  free(m.t.a); return t;
}

int main(void) {
  char line[4096];
  while (fgets(line, sizeof line, stdin)) {
    char id[256], tm[256], kind[64]; ll T, P, n0;
    if (sscanf(line, "%255s %255s %63s %lld %lld %lld", id, tm, kind, &T, &P, &n0) != 6) continue;
    if (!parse(tm)) continue;
    ll T1 = -1, k = 0, d = 0; const char *st = "NOCAND";
    if (!strcmp(kind, "CYCLER")) {
      ll kf = 0; emulate(T, P, 0, 0, &kf);
      if (emulate(T, P, kf, 0, NULL)) { T1 = T; k = kf; d = 0; st = "OK"; } else st = "EMUFAIL";
    } else {
      /* pass 1: earliest candidates; pass 2: candidates at or after busycoq's real time t_b */
      ll tb = busy_time(T);
      for (int pass = 0; pass < 2 && strcmp(st, "OK"); pass++)
        for (int s = 0; s < SKIPMAX; s++) {
          if (!find_tc(T + 4 * P + 1000, P, &T1, &k, &d, s, pass ? tb : 0)) { st = s ? "EMUFAIL" : "NOCAND"; break; }
          if (emulate(T1, P, k, d, NULL)) { st = "OK"; fprintf(stderr, "%s pass=%d skip=%d\n", id, pass, s); break; }
          fprintf(stderr, "%s cand T=%lld k=%lld d=%lld fail\n", id, T1, k, d);
          st = "EMUFAIL";
        }
    }
    printf("%s\t%s\t%s\t%lld\t%lld\t%lld\t%lld\t%s\n", id, tm, kind, T1, P, k, d, st);
    fflush(stdout);
  }
  return 0;
}
