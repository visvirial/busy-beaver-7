// bounce_hints: turn bouncer certificates into hints for the accelerated Coq checker coq/framework/BlockBouncer72.v.
//
//   bounce_hints [--max-n0 N] [--max-p P] [--log] < certificates > hints
//
// Input: lines of certs/bouncers/ (tm dir n0 n1 [m k nl nr] [split] [shifts]).  Output, one line per input line:
//   tm old new p K N0 T fl N1 N2 ma ; mb
// old = estimated seconds of the checker the certificate was made for, new = the same for BlockBouncer72 (-1 and "-"
// instead of the hints if none were found), then the arguments of `bounce`; ma and mb are lists of pairs.
//
// The search runs the very operations of the Coq checker (each function names its counterpart), so hints that are found
// here are accepted there; nothing here is trusted.  A line whose prefix is longer than N steps is skipped.
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>
using namespace std;
typedef long long ll;
typedef string Word;                 // cells '\0' / '\1', the one nearest to the head first
typedef vector<pair<ll, ll>> Pairs;

struct Machine { int write[7][2], right[7][2], next[7][2]; };   // next = -1: undefined (halt)
static Machine M;
static int P;                        // block size

// ---- blocks (interned words) and tapes ----
static unordered_map<Word, int> ids;
static vector<Word> words;           // words[0] = the blank block of P cells
static int intern(const Word &w) {
  auto it = ids.find(w);
  if (it != ids.end()) return it->second;
  int k = words.size();
  ids[w] = k; words.push_back(w);
  return k;
}
typedef vector<pair<int, ll>> Runs;  // (block, multiplicity)
struct Item { bool rep; int w; ll n; Runs s; };   // Run w n, or Rep s (s near end first)
typedef vector<Item> Side;           // back() is nearest to the head
static int blankId = 0;              // the block that `push` drops at the end of the tape

static ll rawSteps, ops, aux, maxWindow, maxFuel;   // cost counters; the last two become the hints K and fl
static const char *err;              // why the current attempt failed

// ---- windows (BlockSim72.mkent), memoized ----
enum { FAR, BACK, FAILED };
struct Entry { int kind, q, out, back; ll steps; };
static unordered_map<unsigned long long, Entry> memo;

static Entry window(int q, int d, int back, int front) {
  const Word &b = words[back], &f = words[front];
  int nb = b.size(), nf = f.size(), n = nb + nf, pos;
  Word t;                            // left to right
  if (d) { t = Word(b.rbegin(), b.rend()) + f; pos = nb; }
  else { t = Word(f.rbegin(), f.rend()) + b; pos = nf - 1; }
  ll k = 0;
  while (pos >= 0 && pos < n) {
    int s = t[pos];
    if (M.next[q][s] < 0 || k > 1000000) return {FAILED, 0, 0, 0, k};
    t[pos] = M.write[q][s];
    pos += M.right[q][s] ? 1 : -1;
    q = M.next[q][s];
    k++;
  }
  rawSteps += k; maxWindow = max(maxWindow, k);
  int e = pos >= n;                  // side on which the head leaves
  Word c = e ? Word(t.rbegin(), t.rend()) : t;
  return {e == d ? FAR : BACK, q, intern(c.substr(P)), intern(c.substr(0, P)), k};
}
static const Entry &entry(int q, int d, int back, int front) {
  unsigned long long key = ((unsigned long long)(q * 2 + d) << 58) | ((unsigned long long)back << 29) | front;
  auto it = memo.find(key);
  if (it == memo.end()) it = memo.emplace(key, window(q, d, back, front)).first;
  return it->second;
}

// ---- operations on sides ----
static void push(Side &v, int w, ll n) {              // ipush
  if (v.empty() && w == blankId) return;
  if (!v.empty() && !v.back().rep && v.back().w == w) v.back().n += n;
  else v.push_back({false, w, n, {}});
}
static void pushRuns(Side &v, const Runs &a) {        // ipushl
  for (int j = (int)a.size() - 1; j >= 0; j--) push(v, a[j].first, a[j].second);
}
static void addRun(Runs &v, int w, ll n) {            // lpush; back() is nearest here
  if (!v.empty() && v.back().first == w) v.back().second += n;
  else v.push_back({w, n});
}
// regrab: recut the near end of v so that it starts with block u, when its cells agree with u
static bool regrab(Side &v, int u) {
  const Word want = words[u];
  Word c;
  int i = (int)v.size() - 1;
  ll used = 0;
  while (c.size() < want.size()) {
    if (i < 0 || v[i].rep) return false;
    const Word &b = words[v[i].w];
    size_t h = min(b.size(), want.size() - c.size());
    if (b.compare(0, h, want, c.size(), h)) return false;
    c += b; aux++;
    if (++used == v[i].n) { i--; used = 0; }
  }
  v.resize(i + 1);
  if (used) v.back().n -= used;
  if (c.size() > want.size()) push(v, intern(c.substr(want.size())), 1);
  push(v, u, 1);
  return true;
}
// align: put Rep f on v, moved away from the head while v continues its period
static void align(Side &v, const Runs &f, bool recut) {
  Runs cur = f, moved, out;          // period = cur[i..] ++ moved
  size_t i = 0;
  ll fuel = 0;
  while (true) {
    fuel++; aux++;
    if (i == cur.size()) {
      if (moved.empty()) break;
      cur = moved; moved.clear(); i = 0;
      continue;
    }
    if (v.empty() || v.back().rep) break;
    int w = cur[i].first;
    if (v.back().w != w) {
      if (recut && regrab(v, w)) continue;
      break;
    }
    ll &q = v.back().n;
    if (i + 1 == cur.size() && moved.empty()) { out.push_back({w, q}); v.pop_back(); continue; }
    ll n = cur[i].second, h = min(n, q);
    out.push_back({w, h});
    addRun(moved, w, h);
    if (q == h) v.pop_back(); else q -= h;
    if (n == h) i++; else cur[i].second -= h;
  }
  maxFuel = max(maxFuel, fuel);
  Runs z(moved.rbegin(), moved.rend());
  for (int j = (int)cur.size() - 1; j >= (int)i; j--) addRun(z, cur[j].first, cur[j].second);
  if (z.size()) v.push_back({true, 0, 0, Runs(z.rbegin(), z.rend())});
  pushRuns(v, out);
}

// ---- symbolic configurations ----
struct Config { int q, d, back; Side side[2]; };      // side[0] = left; d = 1: moving right
static ll lastSteps;                                  // steps of the last operation (not for repeaters)

// the Rep case of istep: the head crosses a repeater, tail = blocks that must be found again behind it
static bool crossRepeater(Config &s, ll tail) {
  Side &F = s.side[s.d], &B = s.side[!s.d];
  Runs u = F.back().s, tl;
  ll need = tail;
  for (int i = (int)B.size() - 1; need; i--) {        // take
    if (i < 0 || B[i].rep) { err = "TAIL"; return false; }
    ll h = min(need, B[i].n);
    tl.push_back({B[i].w, h}); need -= h;
  }
  Runs z[2];                                          // lrun
  int q = s.q, d = s.d, back = s.back;
  z[d] = Runs(u.rbegin(), u.rend()); z[!d] = Runs(tl.rbegin(), tl.rend());
  ll fuel = 0;
  while (!z[d].empty()) {
    if (++fuel > 300000) { err = "FUEL"; return false; }
    const Entry &e = entry(q, d, back, z[d].back().first);
    ops++;
    if (e.kind == FAILED) { err = "WINDOW"; return false; }
    if (e.kind == FAR && e.q == q && e.back == back) {
      ll n = z[d].back().second;
      z[d].pop_back(); addRun(z[!d], e.out, n);
      continue;
    }
    if (--z[d].back().second == 0) z[d].pop_back();
    if (e.kind == FAR) addRun(z[!d], e.out, 1);
    else { addRun(z[d], e.out, 1); d = !d; }
    q = e.q; back = e.back;
  }
  maxFuel = max(maxFuel, fuel);
  if (q != s.q || d != s.d || back != s.back) { err = "RULE"; return false; }
  Runs &r = z[!d];
  for (auto &x : tl)                                  // lstrip
    for (ll n = x.second; n;) {
      if (r.empty() || r.back().first != x.first) { err = "RULE"; return false; }
      ll h = min(n, r.back().second);
      n -= h;
      if (!(r.back().second -= h)) r.pop_back();
    }
  F.pop_back();
  for (ll n = tail; n;) {
    ll h = min(n, B.back().n);
    n -= h;
    if (!(B.back().n -= h)) B.pop_back();
  }
  align(B, Runs(r.rbegin(), r.rend()), true);
  pushRuns(B, tl);
  return true;
}
static const Entry &nextEntry(const Config &s) {
  const Side &F = s.side[s.d];
  return entry(s.q, s.d, s.back, F.empty() ? 0 : F.back().w);
}
static bool isChain(const Config &s, const Entry &e) {   // a whole run is crossed at once
  return e.kind == FAR && e.q == s.q && e.back == s.back && !s.side[s.d].empty();
}
static bool step(Config &s, ll tail) {                // istep
  Side &F = s.side[s.d], &B = s.side[!s.d];
  if (!F.empty() && F.back().rep) return crossRepeater(s, tail);
  const Entry &e = nextEntry(s);
  ops++;
  lastSteps = e.steps;
  if (e.kind == FAILED) { err = "WINDOW"; return false; }
  if (isChain(s, e)) {
    ll n = F.back().n;
    lastSteps = e.steps * n;
    F.pop_back(); push(B, e.out, n);
    return true;
  }
  if (!F.empty() && --F.back().n == 0) F.pop_back();
  if (e.kind == FAR) push(B, e.out, 1);
  else { push(F, e.out, 1); s.d = !s.d; }
  s.q = e.q; s.back = e.back;
  return true;
}

// ---- cells: marking repeaters, comparing configurations ----
static Runs chunks(const Word &c, int p) {            // chunks: blocks of p cells, the farthest one may be shorter
  Runs r;
  for (ll i = ((ll)c.size() + p - 1) / p - 1; i >= 0; i--) addRun(r, intern(c.substr(i * p, p)), 1);
  return Runs(r.rbegin(), r.rend());
}
static Word cellsOf(const Runs &s) {
  Word o;
  for (auto &x : s) for (ll j = 0; j < x.second; j++) o += words[x.first];
  return o;
}
static Word cellsOf(const Side &v, size_t limit = (size_t)-1) {   // cells up to the first repeater
  Word o;
  for (int i = (int)v.size() - 1; i >= 0 && !v[i].rep && o.size() < limit; i--)
    for (ll j = 0; j < v[i].n && o.size() < limit; j++) o += words[v[i].w];
  return o;
}
static Side mark(const Word &c, const Pairs &ms) {    // markc
  vector<pair<Word, Word>> z;
  ll a = 0;
  for (auto &x : ms) {
    z.push_back({c.substr(a, x.first), c.substr(a + x.first, x.second)});
    a += x.first + x.second;
  }
  Side v;
  pushRuns(v, chunks(c.substr(a), P));
  for (int i = (int)z.size() - 1; i >= 0; i--) {
    align(v, chunks(z[i].second, P), true);
    pushRuns(v, chunks(z[i].first, P));
  }
  return v;
}
static Side norm1(const Side &v) {                    // norm1: blocks of one cell
  int saved = blankId;
  blankId = intern(Word(1, '\0'));
  Side o;
  for (auto &x : v) {
    if (x.rep) { align(o, chunks(cellsOf(x.s), 1), false); continue; }
    Runs r = chunks(words[x.w], 1);
    if (r.size() == 1) push(o, r[0].first, r[0].second * x.n);
    else for (ll j = 0; j < x.n; j++) pushRuns(o, r);
  }
  blankId = saved;
  return o;
}
static bool incl(const Side &v, const Side &u) {      // incl: every tape of v is a tape of u
  int i = (int)v.size() - 1;
  ll r = i >= 0 ? v[i].n : 0, fuel = 0;
  auto pop = [&](int &i, ll &r) { i--; r = i >= 0 ? v[i].n : 0; };
  auto strip = [&](int w, ll n, int &i, ll &r) {
    while (true) {
      if (i < 0 || v[i].rep || v[i].w != w) return false;
      ll h = min(n, r);
      n -= h; r -= h;
      if (!r) pop(i, r);
      if (!n) return true;
    }
  };
  for (int j = (int)u.size() - 1; j >= 0; j--) {
    if (!u[j].rep) {
      fuel++;
      if (!strip(u[j].w, u[j].n, i, r)) return false;
      continue;
    }
    bool got = false;                                 // a copy of the repeater has been seen
    while (true) {
      fuel++; aux++;
      if (i >= 0 && v[i].rep) {
        if (v[i].s != u[j].s) break;
        pop(i, r); got = true;
        continue;
      }
      int i1 = i; ll r1 = r;
      bool ok = true;
      for (auto &x : u[j].s) if (!strip(x.first, x.second, i1, r1)) { ok = false; break; }
      if (!ok) break;
      i = i1; r = r1; got = true;
    }
    if (!got) return false;
  }
  if (i >= 0) return false;
  maxFuel = max(maxFuel, fuel + 2);
  return true;
}

// a configuration that the run may come back to; the head is at an end of the tape, so one side is empty
struct Reference {
  bool on = false;
  Config s;
  Side normal;
  Word head;
  ll at = 0;
  void set(const Config &x, ll n) {
    on = true; s = x; at = n;
    normal = norm1(x.side[!x.d]);
    head = cellsOf(x.side[!x.d], 600);
  }
  bool matches(const Config &x) const {               // back
    if (!on || x.q != s.q || x.d != s.d || x.back != s.back) return false;
    Word h = cellsOf(x.side[!x.d], 600);              // cheap test first
    if (h.compare(0, min(h.size(), head.size()), head, 0, min(h.size(), head.size()))) return false;
    return incl(norm1(x.side[!x.d]), normal);
  }
};

// ---- the certificate and the plain run ----
struct Certificate { string tm; bool right; ll n0, n1; Pairs split, shifts; };

static Pairs parsePairs(const string &s) {
  Pairs v;
  for (size_t j = 0; (j = s.find('(', j)) != string::npos; j++) {
    ll a, b;
    if (sscanf(s.c_str() + j, "(%lld, %lld)", &a, &b) == 2) v.push_back({a, b});
  }
  return v;
}
static bool parse(const string &l, Certificate &c) {
  istringstream is(l);
  string dir;
  if (!(is >> c.tm >> dir >> c.n0 >> c.n1) || c.tm.size() != 48 || (dir != "L" && dir != "R")) return false;
  c.right = dir == "R";
  size_t a = l.find('['), b = l.find(']', a), a2 = l.find('[', b), b2 = l.find(']', a2);
  if (a == string::npos || b == string::npos || a2 == string::npos || b2 == string::npos) return false;
  c.split = parsePairs(l.substr(a, b - a)); c.shifts = parsePairs(l.substr(a2, b2 - a2));
  for (int s = 0; s < 7; s++)
    for (int x = 0; x < 2; x++) {
      const char *q = c.tm.c_str() + s * 7 + x * 3;
      M.next[s][x] = q[0] == '-' ? -1 : q[2] - 'A';
      if (M.next[s][x] > 6 || M.next[s][x] < -1) return false;
      M.write[s][x] = q[0] == '1'; M.right[s][x] = q[1] == 'R';
    }
  return true;
}

static const ll ORIGIN = 1 << 23;                     // start cell; the tape has 2 * ORIGIN cells
struct Plain {
  vector<char> t;
  ll pos;
  int q;
  void start() { t.assign(2 * ORIGIN, 0); pos = ORIGIN; q = 0; }
  bool run(ll n) {
    int s = q; ll i = pos;
    for (; n > 0; n--) {
      int x = t[i];
      if (M.next[s][x] < 0) return false;
      t[i] = M.write[s][x];
      i += M.right[s][x] ? 1 : -1;
      s = M.next[s][x];
      if (i < 1 || i >= 2 * ORIGIN - 1) return false;
    }
    q = s; pos = i;
    return true;
  }
};
static Plain plain;

// block sizes to try: periods that the tape between the head and the farthest repeater (nearly) has
static vector<int> blockSizes(const Pairs &reps, int maxp) {
  ll lo = plain.pos, hi = plain.pos;
  for (auto &x : reps) { lo = min(lo, x.first); hi = max(hi, x.second); }
  vector<pair<double, int>> score;
  for (int d = 1; d <= maxp; d++) {
    ll c = 0;
    for (ll a = lo; a + d < hi; a++) c += plain.t[a] != plain.t[a + d];
    score.push_back({(c + 20.) * (1.2 + d * .025), d});
  }
  sort(score.begin(), score.end());
  vector<int> r;
  for (size_t i = 0; i < 10 && i < score.size(); i++) r.push_back(score[i].second);
  return r;
}

struct Best { double cost = 1e18; string hints = "-"; };

// find the marks (cells to skip, cells of the repeater) on both sides of a concrete configuration.  A repeater is put at
// the near end of the part of the tape that has its period, and the copies behind it are cut like the repeater itself
// (marks with 0 cells), so that align can move it.
static bool findMarks(const Pairs &reps, const Word cells[2], const ll base[2], ll boundary, Pairs ms[2]) {
  for (auto &x : reps) {
    ll L = x.second - x.first;
    int sd = x.first + L / 2 >= boundary;
    const Word &c = cells[sd];
    ll size = c.size(), f = sd ? x.first - base[1] : base[0] - x.second, used = 0;
    for (auto &y : ms[sd]) used += y.first + y.second;
    if (f + L > size) { err = "SHORT"; return false; }
    if (f < used) {                                   // overlaps the carried block: move it if its period allows
      bool ok = f >= 0 && used + L <= size;
      for (ll i = max(f, 0ll); ok && i < used; i++) ok = c[i] == c[i + L];
      if (!ok) { err = "PHASE"; return false; }
      f = used;
    }
    ll a = f, e = f + L;
    while (a > used && c[a - 1] == c[a - 1 + L]) a--;
    while (e < size && c[e] == c[e - L]) e++;
    ms[sd].push_back({a - used, L});
    ll r = a + L;
    for (; r + L <= e; r += L) ms[sd].push_back({L, 0});
    if (r < e) ms[sd].push_back({e - r, 0});
  }
  return true;
}

static void tryBlockSize(int p, ll n0, ll maxTail, double old, const Pairs &reps, Best &best) {
  P = p; ids.clear(); words.clear(); memo.clear(); blankId = 0;
  rawSteps = ops = aux = maxWindow = maxFuel = 0; err = 0;
  intern(Word(p, '\0'));
  const double perOp = 1.2e-6 + p * 2.5e-8, cap = min({best.cost, old * .7, 16.0});
  // blank tape -> last operation boundary at a step <= n0; head = first cell to the right of the head's boundary
  Config s;
  s.q = 0; s.d = 1; s.back = 0;
  ll steps = 0, N0 = 0, head = ORIGIN;
  while (true) {
    const Entry &e = nextEntry(s);
    if (e.kind == FAILED) { err = "WINDOW0"; return; }
    ll n = isChain(s, e) ? s.side[s.d].back().n : 1;
    if ((__int128)e.steps * n + steps > n0) break;
    int d = s.d;
    if (!step(s, 0)) return;
    steps += lastSteps; N0++;
    if (s.d == d) head += (d ? p : -p) * n; else head += d ? -p : p;
    if (ops * perOp > cap) { err = "CAP0"; return; }
  }
  if (!N0) { err = "ZERO"; return; }
  Word cells[2] = {cellsOf(s.side[0]), cellsOf(s.side[1])};
  const ll base[2] = {s.d == 0 ? head : head - p, s.d == 1 ? head : head + p};   // the carried block is behind the head
  Pairs ms[2];
  if (!findMarks(reps, cells, base, head, ms)) return;
  for (int k = 0; k < 2; k++) s.side[k] = mark(cells[k], ms[k]);
  // symbolic run until a reference configuration comes back
  const ll ops0 = ops, aux0 = aux;
  for (ll tail = 0;; tail++) {
    Config x = s;
    Reference first, later;
    ll N = 0, crossed = 0, laterAt = 0, last = 0;
    const Reference *hit = 0;
    while (!hit) {
      const Side &F = x.side[x.d];
      if (!F.empty() && F.back().rep) crossed++;
      if (!step(x, tail)) break;
      N++;
      if ((ops + aux * .2) * perOp > cap) { err = "CAP"; break; }
      if (!x.side[x.d].empty() || crossed == last) continue;
      last = crossed;
      if (first.matches(x)) hit = &first;
      else if (later.matches(x)) hit = &later;
      else if (!first.on) first.set(x, N);
      else if (crossed >= 2 * laterAt + 8 && x.side[!x.d].size() < 20000) { later.set(x, N); laterAt = crossed; }
    }
    if (hit) {
      err = "ok";
      double cost = ops * perOp + rawSteps * 1e-7 + aux * 3e-7;
      if (cost >= best.cost) return;
      ostringstream o;
      o << p << " " << maxWindow + 2 << " " << N0 << " " << tail << " " << maxFuel + 8 << " " << hit->at << " " << N - hit->at;
      for (auto &y : ms[s.d]) o << " " << y.first << " " << y.second;
      o << " ;";
      for (auto &y : ms[!s.d]) o << " " << y.first << " " << y.second;
      best.cost = cost; best.hints = o.str();
      return;
    }
    if ((strcmp(err, "RULE") && strcmp(err, "WINDOW")) || tail >= min(maxTail / p + 2, 400ll)) return;
    err = 0; ops = ops0; aux = aux0;
    if (tail >= 8) tail += tail / 4;
  }
}

// one cycle later every repeater has more copies: run the certificate's cycle and find the repeaters again
static bool advanceCycle(const Certificate &c, ll &n0, Pairs &reps) {
  const int dir = c.right ? -1 : 1;
  ll n = c.n1 - (ll)c.shifts.size(), a = plain.pos + dir;
  for (auto &x : c.shifts) n += x.second;
  if (n > 4000000000ll) return false;
  auto read = [&](ll k) { Word w; for (; k > 0; k--, a += dir) w += plain.t[a]; return w; };
  vector<pair<Word, Word>> parts;
  for (auto &x : c.split) { Word w = read(x.first); parts.push_back({w, read(x.second)}); }
  int q = plain.q;
  if (!plain.run(n) || plain.q != q || plain.t[plain.pos]) return false;
  n0 += n;
  a = plain.pos + dir;
  auto at = [&](const Word &w) {
    for (size_t j = 0; j < w.size(); j++) {
      ll i = a + dir * (ll)j;
      if (i < 0 || i >= 2 * ORIGIN || plain.t[i] != w[j]) return false;
    }
    return true;
  };
  reps.clear();
  for (auto &x : parts) {
    if (!at(x.first)) return false;
    a += dir * (ll)x.first.size();
    ll L = x.second.size();
    if (!L || !at(x.second)) return false;
    reps.push_back(c.right ? make_pair(a - L + 1, a + 1) : make_pair(a, a + L));
    while (at(x.second)) a += dir * L;
  }
  return true;
}

int main(int argc, char **argv) {
  double maxN0 = 1e11;
  int maxp = 256;
  bool log = false;
  for (int i = 1; i < argc; i++) {
    string a = argv[i];
    if (a == "--log") log = true;
    else if (a == "--max-n0" && i + 1 < argc) maxN0 = atof(argv[++i]);
    else if (a == "--max-p" && i + 1 < argc) maxp = atoi(argv[++i]);
    else { fprintf(stderr, "usage: bounce_hints [--max-n0 N] [--max-p P] [--log] < certificates > hints\n"); return 2; }
  }
  string line;
  int bad = 0;
  while (getline(cin, line)) {
    if (line.empty() || line[0] == '#') continue;
    Certificate c;
    if (!parse(line, c)) { fprintf(stderr, "bad line: %.80s\n", line.c_str()); bad = 1; continue; }
    if (c.n0 > maxN0) continue;
    Best best;
    const double old = c.n1 * 2.8e-7 + c.n0 * 5e-9;
    string why;
    ll n0 = c.n0, maxTail = 0;
    for (auto &x : c.shifts) maxTail = max(maxTail, x.first);
    plain.start();
    if (plain.run(n0)) {
      Pairs reps;                                     // absolute cells [first, second)
      ll a = plain.pos + (c.right ? 0 : 1);
      for (auto &x : c.split)
        if (c.right) { a -= x.first; reps.push_back({a - x.second, a}); a -= x.second; }
        else { a += x.first; reps.push_back({a, a + x.second}); a += x.second; }
      for (int round = 0; round < 2; round++) {
        for (int p : blockSizes(reps, maxp)) {
          tryBlockSize(p, n0, maxTail, old, reps, best);
          if (log) why += " p" + to_string(p) + ":" + (err ? err : "?");
        }
        if (round || best.cost < 0.02 * old + 0.3 || !advanceCycle(c, n0, reps)) break;
        why += " | one cycle later:";
      }
    } else why = " prefix leaves the tape or halts";
    printf("%s %.2f %.3f %s\n", c.tm.c_str(), old, best.cost > 1e17 ? -1 : best.cost, best.hints.c_str());
    fflush(stdout);
    if (log) fprintf(stderr, "%s%s\n", c.tm.c_str(), why.c_str());
  }
  return bad;
}
