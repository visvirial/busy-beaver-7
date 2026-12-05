/* gen2.c: (faster) certificate generator for the FastTC72 checker (vmspec track).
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
static int W_[7][2], Dm[7][2], Nx[7][2]; /* Nx = -1 : halt */

static int parse(const char *s) {
  for (int q = 0; q < 7; q++)
    for (int m = 0; m < 2; m++) {
      const char *t = s + q * 7 + m * 3;
      if (t[0] == '-') { Nx[q][m] = -1; W_[q][m] = 0; Dm[q][m] = 1; continue; }
      W_[q][m] = t[0] - '0'; Dm[q][m] = t[1] == 'R' ? 1 : -1; Nx[q][m] = t[2] - 'A';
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
  CELL(&m->t, m->pos) = W_[q][s];
  if (m->pos < m->minv) m->minv = m->pos;
  if (m->pos > m->maxv) m->maxv = m->pos;
  m->g = Dm[q][s]; m->pos += m->g; m->q = Nx[q][s]; m->time++;
  return 1;
}


typedef struct { ll *a; ll n, cap; } V;
static void vpush(V *v, ll x) { if (v->n == v->cap) { v->cap = v->cap ? v->cap * 2 : 1024; v->a = realloc(v->a, v->cap * sizeof(ll)); } v->a[v->n++] = x; }
typedef struct { V st, val; } Stair;
static ll stair_query(Stair *s, ll i) {
  ll lo = 0, hi = s->st.n - 1;
  while (lo < hi) { ll mid = (lo + hi + 1) / 2; if (s->st.a[mid] <= i) lo = mid; else hi = mid - 1; }
  return s->val.a[lo];
}
static void stair_upd(Stair *s, ll v) {
  ll s0 = -1;
  while (s->st.n && s->val.a[s->st.n - 1] > v) { s0 = s->st.a[s->st.n - 1]; s->st.n--; s->val.n--; }
  if (s0 >= 0 && !(s->st.n && s->val.a[s->st.n - 1] == v)) { vpush(&s->st, s0); vpush(&s->val, v); }
}

typedef struct { ll T1, k, d; } Cand;
#define MAXC 16
/* one simulation: up to N0 earliest candidates, plus up to N1 candidates whose start has busycoq
   iteration count >= Tit - 1 (i.e. at or after busycoq's real time, where the TC check is known to hold) */
static int find_cands(ll Tlim, ll Tit, ll P, Cand *c, int N0, int N1) {
  M m; minit(&m);
  V Rt = {0}, Rq = {0}, Ri = {0}, Lt = {0}, Lq = {0}, Li = {0};
  Stair sr = {{0}}, sl = {{0}};
  ll maxp = 0, minp = 0, ri = 0, li = 0; int n0 = 0, n1 = 0, nc = 0;
  vpush(&Rt, 0); vpush(&Rq, 0); vpush(&Ri, 1); vpush(&sr.st, 0); vpush(&sr.val, 0);
  while (m.time <= Tlim && n1 < N1) {
    stair_upd(&sr, m.pos); stair_upd(&sl, -m.pos);
    if (!mstep(&m)) break;
    int side = 0;
    if (m.pos > maxp) side = 1; else if (m.pos < minp) side = -1;
    if (!side) continue;
    ll it = m.time + (maxp - minp + 2);  /* distinct cells read incl. the current fresh one */
    V *Xt = side > 0 ? &Rt : &Lt, *Xq = side > 0 ? &Rq : &Lq, *Xi = side > 0 ? &Ri : &Li;
    Stair *S = side > 0 ? &sr : &sl; ll *xi = side > 0 ? &ri : &li;
    if (side > 0) maxp = m.pos; else minp = m.pos;
    ll j = Xt->n; vpush(Xt, m.time); vpush(Xq, m.q); vpush(Xi, it); vpush(&S->st, j); vpush(&S->val, side * m.pos);
    while (Xt->a[*xi] < m.time - P) (*xi)++;
    ll i = *xi;
    if (i < j && Xt->a[i] == m.time - P && Xq->a[i] == m.q) {
      ll mn = stair_query(S, i);            /* min of side*pos since record i */
      ll pi = side > 0 ? i : -(i + 1);      /* position of record i */
      Cand cd = { Xt->a[i], side * pi - mn, j - i };
      int late = Xi->a[i] >= Tit - 1;
      if (late && n1 < N1) { c[nc++] = cd; n1++; }
      else if (!late && n0 < N0) { c[nc++] = cd; n0++; }
    }
  }
  free(m.t.a); free(Rt.a); free(Rq.a); free(Ri.a); free(Lt.a); free(Lq.a); free(Li.a);
  free(sr.st.a); free(sr.val.a); free(sl.st.a); free(sl.val.a);
  return nc;
}

/* exact emulation of the Coq check for candidates sorted by T1, sharing one forward simulation.
   Returns index of the first passing candidate or -1.  kfull: |l| at the candidate (for cyclers). */
static int emulate_seq(Cand *c, int nc, ll P, int cycler) {
  M m; minit(&m); int res = -1;
  unsigned char *W = NULL, *W0 = NULL; ll cap = 0;
  for (int ci = 0; ci < nc && res < 0; ci++) {
    while (m.time < c[ci].T1) if (!mstep(&m)) goto done;
    int g = m.g; ll p = m.pos, rlen, llen;
    if (m.maxv < m.minv) { rlen = 0; llen = 0; }
    else if (g == 1) { rlen = m.maxv >= p ? m.maxv - p + 1 : 0; llen = p - m.minv; }
    else { rlen = m.minv <= p ? p - m.minv + 1 : 0; llen = m.maxv - p; }
    if (llen < 0) llen = 0;
    if (cycler) c[ci].k = llen;
    ll k = c[ci].k < llen ? c[ci].k : llen, d = c[ci].d, N = k + rlen + d;
    if (N + 1 > cap) { cap = N + 1; W = realloc(W, cap); W0 = realloc(W0, cap); }
    for (ll u = 0; u < N; u++) {
      ll x = p + g * (u - k);
      int expl = (u < k) || (u - k < rlen);
      if (expl) { tensure(&m.t, x); W[u] = CELL(&m.t, x); } else W[u] = 0;
    }
    memcpy(W0, W, N);
    ll u = k; int q = m.q, gg = g, ok = 1;
    for (ll t = 0; t < P; t++) {
      if (u < 0 || u >= N) { ok = 0; break; }
      int s = W[u];
      if (Nx[q][s] < 0) { ok = 0; break; }
      W[u] = (unsigned char)W_[q][s];
      gg = Dm[q][s]; u += g * gg; q = Nx[q][s];
    }
    if (ok) ok = q == m.q && gg == g && u == k + d;
    for (ll j = 0; ok && j < rlen; j++) ok = W[k + d + j] == W0[k + j];
    for (ll j = 0; ok && j < k; j++) ok = W[k + d - 1 - j] == W0[k - 1 - j];
    if (ok) res = ci;
  }
done:
  free(m.t.a); free(W); free(W0);
  return res;
}

static int cmpc(const void *a, const void *b) { ll x = ((const Cand *)a)->T1, y = ((const Cand *)b)->T1; return x < y ? -1 : x > y; }

int main(void) {
  char line[4096];
  while (fgets(line, sizeof line, stdin)) {
    char id[256], tm[256], kind[64]; ll T, P, n0;
    if (sscanf(line, "%255s %255s %63s %lld %lld %lld", id, tm, kind, &T, &P, &n0) != 6) continue;
    if (!parse(tm)) continue;
    Cand c[MAXC]; int nc, r; const char *st = "NOCAND";
    if (!strcmp(kind, "CYCLER")) { c[0].T1 = T; c[0].k = 0; c[0].d = 0; nc = 1; r = emulate_seq(c, 1, P, 1); }
    else {
      nc = find_cands(T + 4 * P + 1000, T, P, c, 8, 3);
      qsort(c, nc, sizeof(Cand), cmpc);
      r = nc ? emulate_seq(c, nc, P, 0) : -1;
    }
    if (r >= 0) st = "OK"; else if (nc) st = "EMUFAIL";
    Cand o = r >= 0 ? c[r] : (Cand){-1, 0, 0};
    printf("%s\t%s\t%s\t%lld\t%lld\t%lld\t%lld\t%s\n", id, tm, kind, o.T1, P, o.k, o.d, st);
    fprintf(stderr, "%s nc=%d pick=%d\n", id, nc, r);
    fflush(stdout);
  }
  return 0;
}
