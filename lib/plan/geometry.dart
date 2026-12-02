// Pure rectilinear (axis-aligned) floor-plan geometry, in centimetres.
// A room is a list of "spaces"; each space is a simple polygon whose walls are
// horizontal or vertical. Polygons are kept clockwise on screen (y grows down),
// which makes "outward" the left-hand side of every wall.
import 'dart:math' as math;

const double kEps = 0.01;
const double kMinEdge = 40; // shortest wall piece
const double kMinSpan = 60; // narrowest notch or corridor
const double kMinSpace = 100; // smallest side of one space
const double kMaxSpan = 2000; // largest overall width or depth
const double kMinShared = 40; // wall two spaces must share to count as attached
const double kMinOpening = 40;

double r2(double n) => (n * 100).roundToDouble() / 100;
double clampD(double n, double lo, double hi) => math.min(hi, math.max(lo, n));

class Pt {
  final double x;
  final double y;
  const Pt(this.x, this.y);
  @override
  bool operator ==(Object other) => other is Pt && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => '[$x, $y]';
  List<double> toList() => [x, y];
}

typedef Poly = List<Pt>;

Poly rectPoly(double x, double y, double w, double d) => [Pt(x, y), Pt(x + w, y), Pt(x + w, y + d), Pt(x, y + d)];

double twiceArea(Poly p) {
  double sum = 0;
  for (int i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum;
}

double polyArea(Poly p) => twiceArea(p).abs() / 2;
Poly orient(Poly p) => twiceArea(p) < 0 ? p.reversed.toList() : p;

/// [x0, y0, x1, y1]
List<double> bboxOf(List<Poly> polys) {
  double x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
  for (final p in polys) {
    for (final q in p) {
      x0 = math.min(x0, q.x);
      y0 = math.min(y0, q.y);
      x1 = math.max(x1, q.x);
      y1 = math.max(y1, q.y);
    }
  }
  return [x0, y0, x1, y1];
}

/// Drop repeated points and points that sit on a straight run.
Poly clean(Poly poly) {
  final p = [for (final q in poly) Pt(r2(q.x), r2(q.y))];
  bool changed = true;
  while (changed && p.length >= 3) {
    changed = false;
    for (int i = 0; i < p.length; i++) {
      final a = p[(i + p.length - 1) % p.length], b = p[i], c = p[(i + 1) % p.length];
      final dup = (b.x - a.x).abs() < kEps && (b.y - a.y).abs() < kEps;
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (dup || cross.abs() < kEps) {
        p.removeAt(i);
        changed = true;
        break;
      }
    }
  }
  return p;
}

Poly tidy(Poly poly) => orient(clean(poly));

class Edge {
  final int i;
  final Pt a, b;
  final int ux, uy; // unit direction
  final int nx, ny; // outward normal
  final double len;
  final bool startConvex, endConvex;
  final String dir; // 'h' | 'v'
  final double coord, lo, hi;
  final String wall; // N E S W (outward)
  const Edge({
    required this.i,
    required this.a,
    required this.b,
    required this.ux,
    required this.uy,
    required this.nx,
    required this.ny,
    required this.len,
    required this.startConvex,
    required this.endConvex,
    required this.dir,
    required this.coord,
    required this.lo,
    required this.hi,
    required this.wall,
  });
}

int _sgn(double v) => v.abs() < kEps ? 0 : (v > 0 ? 1 : -1);

List<Edge> edgesOf(Poly poly) {
  final n = poly.length;
  double turn(Pt p, Pt q, Pt r) => (q.x - p.x) * (r.y - q.y) - (q.y - p.y) * (r.x - q.x);
  return [
    for (int i = 0; i < n; i++)
      () {
        final a = poly[i], b = poly[(i + 1) % n], before = poly[(i + n - 1) % n], after = poly[(i + 2) % n];
        final ux = _sgn(b.x - a.x), uy = _sgn(b.y - a.y);
        final h = uy == 0;
        final nx = uy, ny = -ux;
        final wall = nx == 0 ? (ny < 0 ? 'N' : 'S') : (nx > 0 ? 'E' : 'W');
        return Edge(
          i: i,
          a: a,
          b: b,
          ux: ux,
          uy: uy,
          nx: nx,
          ny: ny,
          len: (b.x - a.x).abs() + (b.y - a.y).abs(),
          startConvex: turn(before, a, b) > 0,
          endConvex: turn(a, b, after) > 0,
          dir: h ? 'h' : 'v',
          coord: h ? a.y : a.x,
          lo: h ? math.min(a.x, b.x) : math.min(a.y, b.y),
          hi: h ? math.max(a.x, b.x) : math.max(a.y, b.y),
          wall: wall,
        );
      }(),
  ];
}

/// Distance along an edge (from its start) of a coordinate measured on its axis.
double tOf(Edge e, double pos) => e.dir == 'h' ? (pos - e.a.x) * e.ux : (pos - e.a.y) * e.uy;
double posAt(Edge e, double t) => e.dir == 'h' ? e.a.x + e.ux * t : e.a.y + e.uy * t;

bool pointInEdges(Pt p, List<Edge> edges) {
  bool inside = false;
  for (final e in edges) {
    if (e.dir == 'h') {
      if ((p.y - e.coord).abs() < kEps && p.x >= e.lo - kEps && p.x <= e.hi + kEps) return true;
    } else {
      if ((p.x - e.coord).abs() < kEps && p.y >= e.lo - kEps && p.y <= e.hi + kEps) return true;
      if (e.coord > p.x && p.y >= e.lo && p.y < e.hi) inside = !inside;
    }
  }
  return inside;
}

bool pointInPoly(Pt p, Poly poly) => pointInEdges(p, edgesOf(poly));

/// True when the axis-aligned rectangle [x0,y0,x1,y1] lies fully inside the edges' polygon.
bool rectInEdges(List<double> r, List<Edge> edges) {
  final x0 = r[0], y0 = r[1], x1 = r[2], y1 = r[3];
  if (!pointInEdges(Pt((x0 + x1) / 2, (y0 + y1) / 2), edges)) return false;
  for (final e in edges) {
    if (e.dir == 'h') {
      if (e.coord > y0 + kEps && e.coord < y1 - kEps && math.min(e.hi, x1) - math.max(e.lo, x0) > kEps) return false;
    } else if (e.coord > x0 + kEps && e.coord < x1 - kEps && math.min(e.hi, y1) - math.max(e.lo, y0) > kEps) {
      return false;
    }
  }
  return true;
}

bool rectInPoly(List<double> r, Poly poly) => rectInEdges(r, edgesOf(poly));

/// Cut a rectilinear polygon into rectangles [x0,y0,x1,y1] (used to fill floors).
List<List<double>> polyToRects(Poly poly) {
  final es = edgesOf(poly).where((e) => e.dir == 'v').toList();
  final ys = {for (final p in poly) p.y}.toList()..sort();
  final rects = <List<double>>[];
  for (int k = 0; k + 1 < ys.length; k++) {
    final mid = (ys[k] + ys[k + 1]) / 2;
    final xs = [for (final e in es) if (e.lo <= mid && mid < e.hi) e.coord]..sort();
    for (int j = 0; j + 1 < xs.length; j += 2) {
      rects.add([xs[j], ys[k], xs[j + 1], ys[k + 1]]);
    }
  }
  final merged = <List<double>>[];
  for (final r in rects) {
    final same = merged.where((m) => m[0] == r[0] && m[2] == r[2] && (m[3] - r[1]).abs() < kEps).firstOrNull;
    if (same != null) {
      same[3] = r[3];
    } else {
      merged.add([...r]);
    }
  }
  return merged;
}

bool rectsOverlap(List<double> a, List<double> b) =>
    math.min(a[2], b[2]) - math.max(a[0], b[0]) > kEps && math.min(a[3], b[3]) - math.max(a[1], b[1]) > kEps;

bool polysOverlap(Poly p, Poly q) {
  final rq = polyToRects(q);
  return polyToRects(p).any((a) => rq.any((b) => rectsOverlap(a, b)));
}

/// Why a single polygon is not allowed, or null when it is fine.
String? polyProblem(Poly poly) {
  if (poly.length < 4) return 'shape';
  final es = edgesOf(poly), n = es.length;
  for (final e in es) {
    if (e.len < kMinEdge - kEps) return 'short';
    if (e.ux != 0 && e.uy != 0) return 'diagonal';
  }
  List<double> box(Edge e) => [math.min(e.a.x, e.b.x), math.min(e.a.y, e.b.y), math.max(e.a.x, e.b.x), math.max(e.a.y, e.b.y)];
  for (int i = 0; i < n; i++) {
    for (int j = i + 1; j < n; j++) {
      if (j == i + 1 || (i == 0 && j == n - 1)) continue;
      final A = es[i], B = es[j], a = box(A), b = box(B);
      if (a[0] <= b[2] + kEps && b[0] <= a[2] + kEps && a[1] <= b[3] + kEps && b[1] <= a[3] + kEps) return 'crossing';
      if (A.dir == B.dir && math.min(A.hi, B.hi) - math.max(A.lo, B.lo) > kEps && (A.coord - B.coord).abs() < kMinSpan - kEps) return 'narrow';
    }
  }
  return null;
}

/// Length of wall that two polygons share (they sit on opposite sides of it).
double sharedLength(Poly p, Poly q) {
  final eq = edgesOf(q);
  double total = 0;
  for (final a in edgesOf(p)) {
    for (final b in eq) {
      if (a.dir == b.dir && (a.coord - b.coord).abs() < kEps && a.nx == -b.nx && a.ny == -b.ny) {
        total += math.max(0, math.min(a.hi, b.hi) - math.max(a.lo, b.lo));
      }
    }
  }
  return total;
}

/// Why a set of spaces is not allowed, or null when it is a valid floor plan.
String? layoutProblem(List<Poly> polys) {
  if (polys.isEmpty) return 'empty';
  for (final p in polys) {
    final bad = polyProblem(p);
    if (bad != null) return bad;
    final b = bboxOf([p]);
    if (b[2] - b[0] < kMinSpace - kEps || b[3] - b[1] < kMinSpace - kEps) return 'small';
  }
  final b = bboxOf(polys);
  if (b[2] - b[0] > kMaxSpan + kEps || b[3] - b[1] > kMaxSpan + kEps) return 'large';
  for (int i = 0; i < polys.length; i++) {
    for (int j = i + 1; j < polys.length; j++) {
      if (polysOverlap(polys[i], polys[j])) return 'overlap';
    }
  }
  final seen = <int>{0}, queue = [0];
  while (queue.isNotEmpty) {
    final i = queue.removeLast();
    for (int j = 0; j < polys.length; j++) {
      if (!seen.contains(j) && sharedLength(polys[i], polys[j]) >= kMinShared - kEps) {
        seen.add(j);
        queue.add(j);
      }
    }
  }
  return seen.length == polys.length ? null : 'detached';
}

/// Move one section [t0,t1] of edge i by d (positive = outward), splitting the wall
/// where needed so only that section moves. The neighbours stretch, staying straight.
Poly moveSection(Poly poly, int i, double t0, double t1, double d) {
  final n = poly.length, a = poly[i], b = poly[(i + 1) % n];
  final len = (b.x - a.x).abs() + (b.y - a.y).abs();
  final ux = _sgn(b.x - a.x), uy = _sgn(b.y - a.y);
  Pt at(double t) => Pt(a.x + ux * t, a.y + uy * t);
  final out = <Pt>[], moves = <bool>[];
  void put(Pt p, bool m) {
    out.add(p);
    moves.add(m);
  }

  bool pendingB = false;
  for (int j = 0; j < n; j++) {
    put(poly[j], false);
    if (j == i) {
      // A stationary point stays on the old wall, a moved copy steps off it, so the
      // sides of the pushed section are perpendicular rather than diagonal.
      if (t0 > kEps) {
        put(at(t0), false);
        put(at(t0), true);
      } else {
        moves[moves.length - 1] = true;
      }
      if (t1 < len - kEps) {
        put(at(t1), true);
        put(at(t1), false);
      } else {
        pendingB = true;
      }
    } else if (j == (i + 1) % n && pendingB) {
      moves[moves.length - 1] = true;
      pendingB = false;
    }
  }
  if (pendingB) moves[0] = true;
  return [for (int j = 0; j < out.length; j++) moves[j] ? Pt(out[j].x + uy * d, out[j].y - ux * d) : out[j]];
}

// ---------------------------------------------------------------------------
// Openings: doors, windows and doorless gaps stored as a point on a wall.
class OpeningSpec {
  final double w, h, sill;
  const OpeningSpec(this.w, this.h, this.sill);
}

const Map<String, OpeningSpec> kOpeningDefaults = {
  'window': OpeningSpec(110, 120, 90),
  'door': OpeningSpec(90, 210, 0),
  'opening': OpeningSpec(120, 220, 0),
};

class Opening {
  final String id;
  final String kind; // window | door | opening
  final String dir; // h | v
  final double x, y, w, h, sill;
  final String hinge; // start | end
  final String swing; // in | out
  const Opening({
    required this.id,
    required this.kind,
    required this.dir,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.sill,
    this.hinge = 'start',
    this.swing = 'in',
  });

  double get line => dir == 'h' ? y : x;
  double get along => dir == 'h' ? x : y;

  Opening copyWith({String? dir, double? x, double? y, double? w, double? h, double? sill, String? hinge, String? swing}) => Opening(
        id: id,
        kind: kind,
        dir: dir ?? this.dir,
        x: x ?? this.x,
        y: y ?? this.y,
        w: w ?? this.w,
        h: h ?? this.h,
        sill: sill ?? this.sill,
        hinge: hinge ?? this.hinge,
        swing: swing ?? this.swing,
      );

  Opening withAlong(double along, double line) => dir == 'h' ? copyWith(x: r2(along), y: r2(line)) : copyWith(x: r2(line), y: r2(along));

  Map<String, dynamic> toMap() => {'id': id, 'kind': kind, 'dir': dir, 'x': x, 'y': y, 'w': w, 'h': h, 'sill': sill, 'hinge': hinge, 'swing': swing};

  factory Opening.fromMap(Map<String, dynamic> m) => Opening(
        id: m['id'] as String,
        kind: m['kind'] as String,
        dir: m['dir'] as String,
        x: (m['x'] as num).toDouble(),
        y: (m['y'] as num).toDouble(),
        w: (m['w'] as num).toDouble(),
        h: (m['h'] as num).toDouble(),
        sill: (m['sill'] as num).toDouble(),
        hinge: (m['hinge'] as String?) ?? 'start',
        swing: (m['swing'] as String?) ?? 'in',
      );
}

int _openSerial = 0;
String openingId() => 'op_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_${(++_openSerial).toRadixString(36)}';

bool onEdge(Opening o, Edge e, [double slack = 1]) {
  if (o.dir != e.dir || (o.line - e.coord).abs() > slack) return false;
  return o.along - o.w / 2 >= e.lo - slack && o.along + o.w / 2 <= e.hi + slack;
}

({int s, Edge e})? wallOf(List<Poly> polys, Opening o) {
  for (int s = 0; s < polys.length; s++) {
    for (final e in edgesOf(polys[s])) {
      if (onEdge(o, e)) return (s: s, e: e);
    }
  }
  return null;
}

bool clash(Opening o, List<Opening> others, [double margin = 2]) => others.any((q) =>
    q.id != o.id &&
    q.dir == o.dir &&
    (q.line - o.line).abs() <= 1 &&
    math.min(q.along + q.w / 2, o.along + o.w / 2) - math.max(q.along - q.w / 2, o.along - o.w / 2) > margin);

/// Slide an opening onto the closest wall that can hold it (shrinks it if needed).
Opening? fitOpening(List<Poly> polys, Opening o, [double maxDist = 150]) {
  ({double score, Edge e, double lo, double hi})? best;
  for (final poly in polys) {
    for (final e in edgesOf(poly)) {
      if (e.dir != o.dir) continue;
      final dist = (e.coord - o.line).abs();
      if (dist > maxDist) continue;
      final lo = math.max(e.lo, o.along - o.w / 2), hi = math.min(e.hi, o.along + o.w / 2);
      if (hi - lo < kMinOpening - kEps) continue;
      final score = dist * 1000 - (hi - lo);
      if (best == null || score < best.score) best = (score: score, e: e, lo: lo, hi: hi);
    }
  }
  if (best == null) return null;
  return o.withAlong((best.lo + best.hi) / 2, best.e.coord).copyWith(w: r2(best.hi - best.lo));
}

/// Keep every opening on a real wall after the geometry changed; returns what was lost.
({List<Opening> openings, int dropped}) reconcileOpenings(List<Poly> polys, List<Opening> openings) {
  final kept = <Opening>[];
  int dropped = 0;
  for (final o in openings) {
    final fitted = wallOf(polys, o) != null ? o : fitOpening(polys, o);
    if (fitted == null || clash(fitted, kept)) {
      dropped++;
    } else {
      kept.add(fitted);
    }
  }
  return (openings: kept, dropped: dropped);
}

/// Closest wall to a point, as the opening fields that would place it there.
({int s, Edge e, String dir, double along, double line, double w, double dist})? nearestWall(List<Poly> polys, double px, double py, double w) {
  ({double dist, int s, Edge e, double width, double along})? best;
  for (int s = 0; s < polys.length; s++) {
    for (final e in edgesOf(polys[s])) {
      final width = math.min(w, e.len - 10);
      if (width < kMinOpening) continue;
      final along = e.dir == 'h' ? px : py, line = e.dir == 'h' ? py : px;
      final dist = math.sqrt(math.pow(along - clampD(along, e.lo, e.hi), 2) + math.pow(line - e.coord, 2));
      if (best == null || dist < best.dist) best = (dist: dist, s: s, e: e, width: width, along: along);
    }
  }
  if (best == null) return null;
  final e = best.e;
  final c = clampD(best.along, e.lo + best.width / 2, e.hi - best.width / 2);
  return (s: best.s, e: e, dir: e.dir, along: c, line: e.coord, w: best.width, dist: best.dist);
}

/// The straight line across the floor through (px, py), wall to wall: dir 'v' runs north to
/// south at x = px, 'h' west to east at y = py. Null when it would run along an existing wall.
({String dir, double line, double lo, double hi, double len, Pt a, Pt b})? chordThrough(Poly poly, double px, double py, String dir) {
  final es = edgesOf(poly);
  final across = dir == 'v' ? 'h' : 'v';
  final pos = dir == 'v' ? px : py, at = dir == 'v' ? py : px;
  double lo = double.negativeInfinity, hi = double.infinity;
  for (final e in es) {
    if (e.dir != across || pos < e.lo - kEps || pos > e.hi + kEps) continue;
    if (e.coord <= at + kEps && e.coord > lo) lo = e.coord;
    if (e.coord >= at - kEps && e.coord < hi) hi = e.coord;
  }
  if (!lo.isFinite || !hi.isFinite || hi - lo < kEps) return null;
  if (es.any((e) => e.dir == dir && (e.coord - pos).abs() < kEps && math.min(e.hi, hi) - math.max(e.lo, lo) > kEps)) return null;
  final mid = dir == 'v' ? Pt(pos, (lo + hi) / 2) : Pt((lo + hi) / 2, pos);
  if (!pointInPoly(mid, poly)) return null;
  return (
    dir: dir,
    line: pos,
    lo: lo,
    hi: hi,
    len: hi - lo,
    a: dir == 'v' ? Pt(pos, lo) : Pt(lo, pos),
    b: dir == 'v' ? Pt(pos, hi) : Pt(hi, pos),
  );
}

/// Cut a polygon in two along a straight line between two points on its outline.
List<Poly>? splitPoly(Poly poly, Pt a, Pt b) {
  bool same(Pt p, Pt q) => (p.x - q.x).abs() < kEps && (p.y - q.y).abs() < kEps;
  List<Pt>? insert(List<Pt> pts, Pt p) {
    if (pts.any((q) => same(q, p))) return pts;
    for (int k = 0; k < pts.length; k++) {
      final q = pts[k], r = pts[(k + 1) % pts.length];
      final onH = (q.y - r.y).abs() < kEps && (p.y - q.y).abs() < kEps && p.x >= math.min(q.x, r.x) - kEps && p.x <= math.max(q.x, r.x) + kEps;
      final onV = (q.x - r.x).abs() < kEps && (p.x - q.x).abs() < kEps && p.y >= math.min(q.y, r.y) - kEps && p.y <= math.max(q.y, r.y) + kEps;
      if (onH || onV) return [...pts.sublist(0, k + 1), p, ...pts.sublist(k + 1)];
    }
    return null;
  }

  var pts = insert([...poly], a);
  if (pts == null) return null;
  pts = insert(pts, b);
  if (pts == null) return null;
  final all = pts;
  final n = all.length, ia = all.indexWhere((q) => same(q, a)), ib = all.indexWhere((q) => same(q, b));
  List<Pt> walk(int from, int to) {
    final out = <Pt>[];
    for (int k = from;; k = (k + 1) % n) {
      out.add(all[k]);
      if (k == to) break;
    }
    return out;
  }

  final one = tidy(walk(ia, ib)), two = tidy(walk(ib, ia));
  return one.length >= 4 && two.length >= 4 ? [one, two] : null;
}

/// Closest free position for an opening along a wall stretch [lo, hi] at [coord].
Opening? freeAlong(Opening o, double lo0, double hi0, double coord, List<Opening> others, [double step = 5]) {
  final lo = lo0 + o.w / 2, hi = hi0 - o.w / 2;
  if (hi < lo - kEps) return null;
  final base = clampD(o.along, lo, hi);
  final span = hi0 - lo0;
  for (int k = 0; k <= (span / step) * 2; k++) {
    for (final sign in k == 0 ? const [1] : const [1, -1]) {
      final c = base + sign * k * step;
      if (c < lo - kEps || c > hi + kEps) continue;
      final cand = o.withAlong(c, coord);
      if (!clash(cand, others)) return cand;
    }
  }
  return null;
}

/// A door on the wall that spaces i and j share, centred on the stretch they have in
/// common (slid clear of anything already there). Null when they share too little wall.
Opening? doorBetween(List<Poly> polys, int i, int j, List<Opening> openings, [double width = 90]) {
  ({String dir, double coord, double lo, double hi})? best;
  for (final a in edgesOf(polys[i])) {
    for (final b in edgesOf(polys[j])) {
      if (a.dir != b.dir || (a.coord - b.coord).abs() > kEps || a.nx != -b.nx || a.ny != -b.ny) continue;
      final lo = math.max(a.lo, b.lo), hi = math.min(a.hi, b.hi);
      if (hi - lo < kMinOpening + 20) continue;
      if (best == null || hi - lo > best.hi - best.lo) best = (dir: a.dir, coord: a.coord, lo: lo, hi: hi);
    }
  }
  if (best == null) return null;
  final w = math.min(width, best.hi - best.lo - 20);
  final seed = Opening(id: openingId(), kind: 'door', dir: best.dir, x: 0, y: 0, w: w, h: 210, sill: 0).withAlong((best.lo + best.hi) / 2, best.coord);
  return freeAlong(seed, best.lo, best.hi, best.coord, openings);
}

/// Which opening (if any) holds this point, with a bit of slack for fingers.
Opening? openingAt(List<Opening> openings, double x, double y, [double slack = 6]) {
  for (int i = openings.length - 1; i >= 0; i--) {
    final o = openings[i];
    final reach = o.kind == 'door' ? o.w : 0.0;
    final dx = o.dir == 'h' ? (x - o.x).abs() - o.w / 2 : (x - o.x).abs();
    final dy = o.dir == 'v' ? (y - o.y).abs() - o.w / 2 : (y - o.y).abs();
    if (dx <= slack + (o.dir == 'v' ? reach : 0) && dy <= slack + (o.dir == 'h' ? reach : 0)) return o;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Templates. Everything attaches along its straight top edge (y = 0).
double round5(double n) => (n / 5).roundToDouble() * 5;

Poly shapePoly(String kind, double w, double d) {
  final W = round5(w), D = round5(d);
  List<Pt> pts(List<List<double>> l) => [for (final q in l) Pt(q[0], q[1])];
  switch (kind) {
    case 'l':
      return pts([[0, 0], [W, 0], [W, round5(D * 0.45)], [round5(W * 0.55), round5(D * 0.45)], [round5(W * 0.55), D], [0, D]]);
    case 'u':
      return pts([[0, 0], [W, 0], [W, D], [round5(W * 0.7), D], [round5(W * 0.7), round5(D * 0.5)], [round5(W * 0.3), round5(D * 0.5)], [round5(W * 0.3), D], [0, D]]);
    case 't':
      return pts([[0, 0], [W, 0], [W, round5(D * 0.4)], [round5(W * 0.7), round5(D * 0.4)], [round5(W * 0.7), D], [round5(W * 0.3), D], [round5(W * 0.3), round5(D * 0.4)], [0, round5(D * 0.4)]]);
    default:
      return pts([[0, 0], [W, 0], [W, D], [0, D]]);
  }
}

/// Build a space that hangs off edge ei of polygon `poly`, starting `offset` along it.
Poly attachSpace(Poly poly, int ei, String kind, double w, double d, double offset) {
  final e = edgesOf(poly)[ei];
  final ox = e.a.x + e.ux * offset, oy = e.a.y + e.uy * offset;
  return tidy([for (final q in shapePoly(kind, w, d)) Pt(ox + e.ux * q.x + e.nx * q.y, oy + e.uy * q.x + e.ny * q.y)]);
}

/// Same overall shape at a new kind for one polygon, anchored at its top-left corner.
Poly reshape(Poly poly, String kind) {
  final b = bboxOf([poly]);
  return tidy([for (final q in shapePoly(kind, b[2] - b[0], b[3] - b[1])) Pt(q.x + b[0], q.y + b[1])]);
}

/// The biggest axis-aligned rectangle inside a rectilinear polygon, as [x, y, w, d].
List<double>? largestRect(Poly poly) {
  final xs = {for (final p in poly) p.x}.toList()..sort();
  final ys = {for (final p in poly) p.y}.toList()..sort();
  final edges = edgesOf(poly);
  List<double>? best;
  double bestArea = 0;
  for (int i = 0; i < xs.length; i++) {
    for (int j = i + 1; j < xs.length; j++) {
      for (int k = 0; k < ys.length; k++) {
        for (int l = k + 1; l < ys.length; l++) {
          final area = (xs[j] - xs[i]) * (ys[l] - ys[k]);
          if (best != null && area <= bestArea) continue;
          if (rectInEdges([xs[i], ys[k], xs[j], ys[l]], edges)) {
            best = [xs[i], ys[k], xs[j] - xs[i], ys[l] - ys[k]];
            bestArea = area;
          }
        }
      }
    }
  }
  return best;
}

Poly scalePoly(Poly poly, double sx, double sy) => tidy([for (final q in poly) Pt((q.x * sx).roundToDouble(), (q.y * sy).roundToDouble())]);

/// First wall hit when looking from (x, y) towards dir ('left'|'right'|'up'|'down').
({double gap, double at})? rayToWall(List<Poly> polys, double x, double y, String dir) {
  ({double gap, double at})? best;
  final horiz = dir == 'left' || dir == 'right';
  for (final poly in polys) {
    for (final e in edgesOf(poly)) {
      if (horiz != (e.dir == 'v')) continue;
      final cross = horiz ? y : x, pos = horiz ? x : y;
      if (cross < e.lo + kEps || cross > e.hi - kEps) continue;
      final gap = (dir == 'left' || dir == 'up') ? pos - e.coord : e.coord - pos;
      if (gap < -kEps) continue;
      if (best == null || gap < best.gap) best = (gap: gap, at: e.coord);
    }
  }
  return best;
}
