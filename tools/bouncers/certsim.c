// certsim: independent check of bouncer7 certificates (no code shared with bouncer7 / busycoq).
// Input lines (stdin): tm dir n0 n1 [(w, r); ...] [(k, n); ...]
// For each cert:
//  1. simulate the TM from blank tape (head 0, state A) for STEPS = max(maxsteps, 3*n0) steps; report HALT if it halts.
//  2. after exactly n0 steps, check the Coq precondition of verify_bouncer_l (for dir R: mirrored):
//     head at the leftmost visited cell (dir L) / rightmost visited cell (dir R), head symbol 0.
//     r = cells beyond the head up to the farthest visited cell (Coq ctape list), read away from the edge.
//     The split [(w_i, r_i)] cuts r into  lit_1 rep_1 lit_2 rep_2 ... final  (|lit_i| = w_i, |rep_i| = r_i).
//  3. after n0, every time the machine is in the same state q at the same edge reading 0, try to match the
//     tape beyond the head against  lit_1 rep_1^{c_1} lit_2 rep_2^{c_2} ... final  (c_i >= 0, final compared
//     modulo trailing zeros). Report #edge events, #matches, and whether matched count vectors grow (sum c_i
//     strictly increasing along matches) and the counts of the last match.
// Usage: certsim [MAXSTEPS [n0only]] < certs   (n0only: stop at n0, only check precondition + report tape length)
// Output TSV: tm dir n0 status edge_ok events matches grow first_counts last_counts lastmatch_step steps tape_len_n0
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#define TAPE (1 << 25)
static uint8_t tape[TAPE];
static int wr[8][2], mv[8][2], nx[8][2]; // nx = -1 halt

static int parse_tm(const char *s) {
  int q = 0, i = 0;
  while (s[i] && q < 8) {
    for (int b = 0; b < 2; b++) {
      const char *t = s + i + 3 * b;
      if (t[0] == '-' || t[2] == 'Z' || t[2] == 'H' || t[2] == '-') { wr[q][b] = 1; mv[q][b] = 1; nx[q][b] = -1; }
      else { wr[q][b] = t[0] - '0'; mv[q][b] = (t[1] == 'R') ? 1 : -1; nx[q][b] = t[2] - 'A'; }
    }
    i += 6; q++;
    if (s[i] == '_') i++; else break;
  }
  return q;
}

typedef struct { int nseg; int *w, *r; } Split;
static uint8_t *ref; static long reflen; static long final_off, final_len;
static long cnt[64];
static long budget;

static int nseg_g; static long *litpos, *litlen, *reppos, *replen;
static int match2(const uint8_t *seq, long len, long p, int i) {
  if (--budget < 0) return 0;
  if (i == nseg_g) {
    long fl = final_len; while (fl > 0 && ref[final_off + fl - 1] == 0) fl--;
    long al = len - p; while (al > 0 && seq[p + al - 1] == 0) al--;
    if (fl != al) return 0;
    return memcmp(seq + p, ref + final_off, fl) == 0;
  }
  if (p + litlen[i] > len) return 0;
  if (memcmp(seq + p, ref + litpos[i], litlen[i])) return 0;
  p += litlen[i];
  long rl = replen[i];
  // count maximal number of repetitions, then try from max down to 0
  long c = 0;
  if (rl > 0) while (p + (c + 1) * rl <= len && !memcmp(seq + p + c * rl, ref + reppos[i], rl)) c++;
  for (long k = c; k >= 0; k--) {
    cnt[i] = k;
    if (match2(seq, len, p + k * rl, i + 1)) return 1;
    if (rl == 0) break;
  }
  return 0;
}

int main(int argc, char **argv) {
  long maxsteps = argc > 1 ? atol(argv[1]) : 100000000L;
  int n0only = argc > 2 && !strcmp(argv[2], "n0only");
  static char line[1 << 24];
  static uint8_t seq[TAPE];
  printf("tm\tdir\tn0\tstatus\tedge_ok\tevents\tmatches\tgrow\tfirst_counts\tlast_counts\tlastmatch_step\tsteps\ttape_len_n0\n");
  while (fgets(line, sizeof line, stdin)) {
    char tm[128], d; long n0, n1;
    if (sscanf(line, "%127s %c %ld %ld", tm, &d, &n0, &n1) != 4) continue;
    parse_tm(tm);
    // split list: first [...]
    char *sp = strchr(line, '[');
    int nseg = 0; static int W[64], R[64];
    char *e = strchr(sp, ']');
    for (char *c = sp; c < e;) {
      char *o = strchr(c, '('); if (!o || o > e) break;
      int a, b; sscanf(o, "(%d, %d)", &a, &b); W[nseg] = a; R[nseg] = b; nseg++; c = o + 1;
    }
    long steps = maxsteps; if (3 * n0 > steps) steps = 3 * n0;
    if (n0only) steps = n0;
    memset(tape, 0, TAPE);
    long head = TAPE / 2, lo = head, hi = head; int q = 0;
    int sgn = (d == 'L') ? 1 : -1; // direction away from the edge
    const char *status = "RUN"; int edge_ok = 0; int qref = -1;
    long events = 0, matches = 0, lastsum = -1, lastmatch = -1; int grow = 1;
    char first_counts[256] = "-", last_counts[256] = "-";
    static long LP[64], LL[64], RP[64], RL[64];
    litpos = LP; litlen = LL; reppos = RP; replen = RL; nseg_g = nseg;
    free(ref); ref = NULL;
    long t;
    for (t = 0; t <= steps; t++) {
      if (t == n0) {
        long edge = (d == 'L') ? lo : hi;
        if (head == edge && tape[head] == 0) {
          edge_ok = 1; qref = q;
          long far = (d == 'L') ? hi : lo;
          reflen = (far - head) * sgn;
          ref = malloc(reflen + 1);
          for (long j = 0; j < reflen; j++) ref[j] = tape[head + sgn * (j + 1)];
          long p = 0; int okc = 1;
          for (int i = 0; i < nseg; i++) {
            LP[i] = p; LL[i] = W[i]; p += W[i]; RP[i] = p; RL[i] = R[i]; p += R[i];
          }
          if (p > reflen) okc = 0;
          final_off = p; final_len = okc ? reflen - p : 0;
          if (!okc) edge_ok = 0;
        }
        if (!edge_ok) { status = "BADN0"; break; }
      }
      if (t > n0 && edge_ok && q == qref && tape[head] == 0 && head == ((d == 'L') ? lo : hi)) {
        events++;
        long far = (d == 'L') ? hi : lo;
        long len = (far - head) * sgn;
        for (long j = 0; j < len; j++) seq[j] = tape[head + sgn * (j + 1)];
        budget = 1000000;
        if (match2(seq, len, 0, 0)) {
          matches++;
          long s = 0; char buf[256]; int o = 0;
          for (int i = 0; i < nseg && o < 200; i++) { s += cnt[i]; o += snprintf(buf + o, 256 - o, "%s%ld", i ? "," : "", cnt[i]); }
          if (nseg == 0) strcpy(buf, "");
          if (lastsum >= 0 && s <= lastsum) grow = 0;
          lastsum = s; lastmatch = t;
          if (matches == 1) strcpy(first_counts, buf);
          strcpy(last_counts, buf);
        }
      }
      if (t == steps) break;
      int b = tape[head];
      if (nx[q][b] < 0) { status = "HALT"; break; }
      tape[head] = wr[q][b]; head += mv[q][b]; q = nx[q][b];
      if (head < lo) lo = head;
      if (head > hi) hi = head;
      if (head <= 1 || head >= TAPE - 2) { status = "TAPE"; break; }
    }
    if (!strcmp(status, "RUN")) status = "NOHALT";
    printf("%s\t%c\t%ld\t%s\t%d\t%ld\t%ld\t%d\t%s\t%s\t%ld\t%ld\t%ld\n", tm, d, n0, status, edge_ok, events, matches,
           matches >= 2 ? grow : 0, first_counts, last_counts, lastmatch, t, edge_ok ? reflen : -1L);
    fflush(stdout);
  }
  return 0;
}
