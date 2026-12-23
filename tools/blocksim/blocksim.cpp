// Accelerated block simulator for 7-state 2-symbol machines, with exact step counts.
//
//   blocksim OPS [OPS1 OPS2] < machines   run every machine for up to OPS chain operations
//   blocksim --verify       < results     decide each HALT / TC / CYC row again on other block grids
//
// Build: g++ -O2 -march=native -o blocksim blocksim.cpp   (GCC or Clang on a 64-bit target, for __int128)
//
// The tape is a run-length list of p-cell blocks. The head always enters a window of two blocks (the block behind it
// and the block ahead) at their border; the window is simulated cell by cell until the head leaves it, and the outcome
// is memoized. When a window leaves state, direction and carried block unchanged, a whole run of equal blocks is
// crossed in one chain operation. Steps are accumulated exactly in 128 bits.
//
// Results are simulation results, not proofs. See README.md for the output columns and the meaning of each verdict.
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>
using namespace std;
typedef long long ll;
typedef unsigned long long u64;
typedef unsigned __int128 u128;

const int MAXP = 12;                  // largest block size
const ll RAWCAP = 3000000000LL;       // cell-by-cell steps spent inside windows, per run
const u128 MAXT = (u128)1 << 100;     // stop a run beyond this step count
enum { GOING = 0, HALTED = -1, CYCLED = -2, TRANSLATED = -3, OVER_CAP = -4 };

struct TM { int w[7][2], d[7][2], n[7][2]; };   // write, move (+1/-1), next state (-1: undefined)
struct Run { int s; ll n; };                    // n copies of block s
struct Exit { int ns, back, out, dir; ll steps; };  // dir: 0 / 1 = left on the left / right side, or a negative code

static int halt_state = -1, halt_symbol = -1;
static ll raw = 0, cycle_period = 0;

// Simulate the 2p-cell window from inside. off shifts the start cell (only used to shift the grid in --verify).
// Brent's algorithm on (state, position, tape) detects a cycle inside the window exactly; RAWCAP is the only cut-off.
static Exit window(const TM &m, int p, int st, int side, int back, int front, int off = 0) {
  int N = 2 * p, pos = side ? p - 1 : p + off;
  unsigned c = side ? ((unsigned)front << p | back) : ((unsigned)back << p | front);
  u64 saved = ~0ull; ll power = 1, lam = 0;
  for (ll k = 1;; k++) {
    int sh = N - 1 - pos, b = c >> sh & 1;
    if (m.n[st][b] < 0) { halt_state = st; halt_symbol = b; raw += k; return {0, 0, 0, HALTED, k}; }
    c = (c & ~(1u << sh)) | ((unsigned)m.w[st][b] << sh);
    pos += m.d[st][b]; st = m.n[st][b];
    if (pos < 0 || pos >= N) {
      raw += k; int l = c >> p, r = c & ((1u << p) - 1);
      return pos < 0 ? Exit{st, l, r, 0, k} : Exit{st, r, l, 1, k};
    }
    u64 cur = ((u64)c << 10) | (pos << 4) | st;
    if (cur == saved) { raw += k; cycle_period = lam + 1; return {0, 0, 0, CYCLED, k}; }
    if (++lam == power) { saved = cur; power *= 2; lam = 0; }
    if ((k & 0xfffff) == 0 && raw + k > RAWCAP) { raw += k; return {0, 0, 0, OVER_CAP, k}; }
  }
}

// side 0: moving right, the window is back|front; side 1 is mirrored. L and R hold the runs, nearest block last.
struct Sim {
  int p; TM m; vector<Run> L, R; int st = 0, side = 0, back = 0; u128 t = 0; ll ops = 0;
  unordered_map<u64, Exit> memo;
  Sim(const TM &m, int p) : p(p), m(m) { memo.reserve(1024); }
  static void push(vector<Run> &v, int s, ll n) {
    if (v.empty() && s == 0) return;
    if (!v.empty() && v.back().s == s) v.back().n += n; else v.push_back({s, n});
  }
  void enter(const Exit &x) {   // continue from the first window of a shifted grid
    t = x.steps; st = x.ns; back = x.back; side = x.dir ? 0 : 1; push(x.dir ? L : R, x.out, 1);
  }
  int go() {                    // one chain operation
    vector<Run> &F = side ? L : R, &B = side ? R : L;
    bool blank = F.empty(); int s = blank ? 0 : F.back().s;
    u64 id = ((((u64)(st * 2 + side) << p) | s) << p) | back;
    auto it = memo.find(id);
    if (it == memo.end()) it = memo.emplace(id, window(m, p, st, side, back, s)).first;
    Exit a = it->second; ops++;
    if (a.dir < 0) { if (a.dir == HALTED) t += a.steps; return a.dir; }
    if (a.dir == (side ? 0 : 1)) {              // crossed the front block
      if (a.ns == st && a.back == back) {       // same situation again: cross the whole run
        if (blank) return TRANSLATED;           // only blank tape ahead, so this repeats forever
        ll n = F.back().n; F.pop_back(); push(B, a.out, n); t += (u128)a.steps * n; return GOING;
      }
      if (!blank && --F.back().n == 0) F.pop_back();
      push(B, a.out, 1);
    } else {                                    // turned back
      if (!blank && --F.back().n == 0) F.pop_back();
      push(F, a.out, 1); side ^= 1;
    }
    st = a.ns; back = a.back; t += a.steps; return GOING;
  }
  int run(ll max_ops) { int rc = GOING; while (rc == GOING && ops < max_ops && t < MAXT) rc = go(); return rc; }
};

static string str(u128 x) {
  string r; do { r += char('0' + (int)(x % 10)); x /= 10; } while (x);
  reverse(r.begin(), r.end()); return r;
}
static const char *name(int rc) {
  return rc == HALTED ? "HALT" : rc == CYCLED ? "CYC" : rc == TRANSLATED ? "TC" : rc == OVER_CAP ? "HEAVY" : "RUN";
}
static bool parse(const string &s, TM &m) {   // 1RB0LC_..._1LD---
  if (s.size() != 48) return false;
  for (int q = 0; q < 7; q++) {
    if (q && s[q * 7 - 1] != '_') return false;
    for (int b = 0; b < 2; b++) {
      const char *c = s.c_str() + q * 7 + b * 3;
      if (c[0] == '-' && c[1] == '-' && c[2] == '-') { m.w[q][b] = m.d[q][b] = 0; m.n[q][b] = -1; continue; }
      if ((c[0] != '0' && c[0] != '1') || (c[1] != 'L' && c[1] != 'R') || c[2] < 'A' || c[2] > 'G') return false;
      m.w[q][b] = c[0] - '0'; m.d[q][b] = c[1] == 'R' ? 1 : -1; m.n[q][b] = c[2] - 'A';
    }
  }
  return true;
}

// Try every block size for ops1 operations, the three that covered most steps for ops2, and the best one for max_ops.
static void decide(const string &tm, const TM &m, ll max_ops, ll ops1, ll ops2) {
  int rc = GOING, best = 1; bool done = false, heavy = false; u128 t = 0; ll ops = 0; vector<pair<u128, int>> cand;
  auto run = [&](int p, ll n) { Sim s(m, p); raw = 0; rc = s.run(n); t = s.t; ops = s.ops; };
  for (int p = 1; p <= MAXP && !done; p++) {
    run(p, ops1);
    if (rc == OVER_CAP) heavy = true;
    else if (rc < 0) { best = p; done = true; }
    else cand.push_back({t, -p});
  }
  if (!done) {
    sort(cand.rbegin(), cand.rend()); u128 bt = 0;
    for (size_t i = 0; i < 3 && i < cand.size() && !done; i++) {
      int p = -cand[i].second; run(p, ops2);
      if (rc == OVER_CAP) heavy = true;
      else if (rc < 0) { best = p; done = true; }
      else if (t > bt) { bt = t; best = p; }
    }
  }
  if (!done) run(best, max_ops);
  printf("%s\t%s\t%s\t%lld\tp%d\t", tm.c_str(), name(rc), str(t).c_str(), ops, best);
  if (rc == HALTED) printf("%c%d", 'A' + halt_state, halt_symbol); else printf("-");
  printf("\t%lld\t%d\n", rc == CYCLED ? cycle_period : 0, (int)heavy);
}

// Shift the block grid by j = 1..p-1 cells, which changes every memoized window, until two runs agree with the row; if
// that is not enough (always so for p < 3), go on with the larger block sizes. A run agrees if it gives the same verdict
// and, for HALT, the same step count; undecided runs do not count.
static void verify(const string &line, const string &tm, const TM &m) {
  stringstream is(line); string a, v, t, q; ll ops = 0; is >> a >> v >> t >> ops >> q;
  if (v != "HALT" && v != "TC" && v != "CYC") return;
  int p = q.size() > 1 ? atoi(q.c_str() + 1) : 0, agree = 0, differ = 0;
  if (p < 1 || p > MAXP) { printf("%s\tBADROW\n", tm.c_str()); return; }
  printf("%s\t%s\t%s\tp%d", tm.c_str(), v.c_str(), t.c_str(), p);
  auto again = [&](int size, int shift) {
    raw = 0; Sim s(m, size); int rc = GOING;
    if (shift) {
      Exit x = window(m, size, 0, 0, 0, 0, shift);
      if (x.dir < 0) { rc = x.dir; s.t = x.steps; } else s.enter(x);
    }
    if (rc == GOING) rc = s.run(30 * ops + 1000000);
    if (rc == GOING || rc == OVER_CAP) return;
    bool same = v == name(rc) && (rc != HALTED || str(s.t) == t);
    printf("\t%c%d:%s", shift ? 'j' : 'p', shift ? shift : size, same ? "same" : (string(name(rc)) + "@" + str(s.t)).c_str());
    if (same) agree++; else differ++;
  };
  for (int j = 1; j < p && agree < 2; j++) again(p, j);
  for (int size = p + 1; size <= MAXP && agree < 2; size++) again(size, 0);
  printf("\tagree=%d\tdiffer=%d\n", agree, differ);
}

int main(int ac, char **av) {
  bool check = ac == 2 && string(av[1]) == "--verify"; ll max_ops = ac > 1 && !check ? (ll)atof(av[1]) : 0;
  if (!check && ((ac != 2 && ac != 4) || max_ops <= 0)) {
    fprintf(stderr, "usage: blocksim OPS [OPS1 OPS2] < machines\n       blocksim --verify < results\n"); return 2;
  }
  ll ops1 = ac == 4 ? (ll)atof(av[2]) : 200000, ops2 = ac == 4 ? (ll)atof(av[3]) : 2000000; string line;
  while (getline(cin, line)) {
    string tm = line.substr(0, line.find_first_of(" \t\r")); TM m;
    if (tm.empty()) continue;
    if (!parse(tm, m)) printf("%s\tBADTM\n", tm.c_str());
    else if (check) verify(line, tm, m); else decide(tm, m, max_ops, ops1, ops2);
    fflush(stdout);
  }
}
