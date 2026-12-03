// Room-level floor-plan, stacking and collision rules (a port of the React Native planner).
// A room without `spaces` is the plain roomW × roomD rectangle, with the windows its
// studio type has always had. Editing the plan stores `spaces` and `openings` on the room;
// roomW / roomD always hold the overall size.
import 'dart:math' as math;
import '../core/app_cfg.dart';
import '../data/app_data.dart';
import 'geometry.dart';

class Layout {
  final List<SpaceData> spaces;
  final List<Poly> polys;
  final bool plain;
  final List<Opening> openings;
  final List<List<Edge>> edges;
  final List<List<List<double>>> rects;
  const Layout(this.spaces, this.polys, this.plain, this.openings, this.edges, this.rects);
}

class Piece { // a piece of wall to draw; `open` spans are not shared with another space
  final int s;
  final Edge e;
  final double lo, hi;
  final List<List<double>> open;
  final bool capLo, capHi; // the wall runs on past an outside corner at this end
  const Piece(this.s, this.e, this.lo, this.hi, this.open, {this.capLo = false, this.capHi = false});
}

class Face { // a wall surface seen in a wall view
  final int s;
  final Edge e;
  final double u0, u1, depth;
  const Face(this.s, this.e, this.u0, this.u1, this.depth);
}

class PlanEdit { // result of a floor-plan edit in the room's own (not yet normalised) frame
  final List<SpaceData>? spaces;
  final List<Opening>? openings;
  final int dropped;
  final String? error;
  final double d, dx, dy;
  final String? doorId;
  final String? id;
  const PlanEdit({this.spaces, this.openings, this.dropped = 0, this.error, this.d = 0, this.dx = 0, this.dy = 0, this.doorId, this.id});
  PlanEdit withMove({double? d, double? dx, double? dy}) =>
      PlanEdit(spaces: spaces, openings: openings, dropped: dropped, error: error, d: d ?? this.d, dx: dx ?? this.dx, dy: dy ?? this.dy, doorId: doorId, id: id);
}

class PlanPick { // what is selected in the Floor Plan Maker
  final String kind; // wall | space | opening
  final String? dir;
  final double coord, c0, c1;
  final String? id;
  const PlanPick.wall(this.dir, this.coord, this.c0, this.c1)
      : kind = 'wall',
        id = null;
  const PlanPick.space(this.id)
      : kind = 'space',
        dir = null,
        coord = 0,
        c0 = 0,
        c1 = 0;
  const PlanPick.opening(this.id)
      : kind = 'opening',
        dir = null,
        coord = 0,
        c0 = 0,
        c1 = 0;
}

class Placement {
  final bool ok;
  final double elev;
  final String? onId;
  final String? reason;
  const Placement.ok(this.elev, this.onId)
      : ok = true,
        reason = null;
  const Placement.no(this.reason)
      : ok = false,
        elev = 0,
        onId = null;
}

class MoveResult {
  final StickerData main;
  final List<StickerData> stickers;
  final bool slid;
  const MoveResult(this.main, this.stickers, this.slid);
}

const Map<String, String> kReasons = {
  'short': 'A wall would become too short.',
  'crossing': 'Walls cannot cross each other.',
  'narrow': 'That would leave a gap that is too narrow.',
  'small': 'A space cannot be smaller than 1 m.',
  'large': 'The plan cannot be wider or deeper than 20 m.',
  'overlap': 'Spaces cannot overlap.',
  'detached': 'Every space must share a wall with the rest of the plan.',
  'diagonal': 'Walls must stay straight.',
  'shape': 'That shape is not valid.',
  'empty': 'A plan needs at least one space.',
  'fit': 'There is no room on that wall.',
  'link': 'There is no free stretch of shared wall for a door.',
};
String reasonText(String? code) => kReasons[code] ?? kReasons['shape']!;

String wallLetter(WallFace w) => const ['N', 'E', 'S', 'W'][w.index];

int _serial = 0;
String uid(String prefix) => '${prefix}_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_${(++_serial).toRadixString(36)}';

class Planner {
  final Map<String, ItemData> items;
  final List<StudioRef> studios;
  Planner(List<ItemData> list, this.studios) : items = {for (final i in list) i.id: i};

  ItemData item(String id) => items[id]!;
  StudioRef studioOf(RoomData r) => studios.firstWhere((s) => s.id == r.studioId, orElse: () => studios.first);

  // ------------------------------------------------------------------ layout
  static List<Opening> defaultOpenings(RoomKind kind, double w, double d) {
    Opening at(double x, double width, double sill, double h) =>
        Opening(id: 'win_main', kind: 'window', dir: 'h', x: x.roundToDouble(), y: 0, w: width.roundToDouble(), h: h, sill: sill);
    switch (kind) {
      case RoomKind.living:
        return [at(w * 0.77, w * 0.23, 100, 120)];
      case RoomKind.dining:
        return [at(w * 0.5, w * 0.29, 100, 125)];
      case RoomKind.bedroom:
        return [at(w * 0.22, w * 0.21, 105, 115)];
      default:
        return [];
    }
  }

  final Expando<Layout> _layouts = Expando();
  final Expando<List<Piece>> _pieces = Expando();

  Layout layoutOf(RoomData room) {
    final hit = _layouts[room];
    if (hit != null) return hit;
    final spaces = (room.spaces != null && room.spaces!.isNotEmpty)
        ? room.spaces!
        : [SpaceData(id: 'main', name: 'Main Room', poly: rectPoly(0, 0, room.roomW, room.roomD))];
    final polys = [for (final s in spaces) s.poly];
    final lay = Layout(
      spaces,
      polys,
      polys.length == 1 && polys[0].length == 4,
      room.openings ?? defaultOpenings(studioOf(room).kind, room.roomW, room.roomD),
      [for (final p in polys) edgesOf(p)],
      [for (final p in polys) polyToRects(p)],
    );
    _layouts[room] = lay;
    return lay;
  }

  double floorArea(RoomData room) => layoutOf(room).polys.fold(0.0, (s, p) => s + polyArea(p));

  List<Piece> wallPieces(RoomData room) {
    final lay = layoutOf(room);
    final hit = _pieces[lay];
    if (hit != null) return hit;
    bool meets(Edge e, Edge f) => f.dir == e.dir && (f.coord - e.coord).abs() < kEps && f.nx == -e.nx && f.ny == -e.ny;
    List<List<double>> cut(List<List<double>> spans, Edge f) => [
          for (final sp in spans)
            ...() {
              final a = sp[0], b = sp[1];
              final lo = math.max(a, f.lo), hi = math.min(b, f.hi);
              if (hi - lo <= kEps) return [sp];
              return [
                if (lo - a > kEps) [a, lo],
                if (b - hi > kEps) [hi, b],
              ];
            }(),
        ];
    // A corner that sits on another space's wall (where an attached space meets the room)
    // is not an outside corner, so the wall stops there instead of poking into the room.
    bool onOther(int s, double x, double y) {
      for (int q = 0; q < lay.edges.length; q++) {
        if (q == s) continue;
        for (final f in lay.edges[q]) {
          final hit = f.dir == 'h'
              ? (y - f.coord).abs() < kEps && x >= f.lo - kEps && x <= f.hi + kEps
              : (x - f.coord).abs() < kEps && y >= f.lo - kEps && y <= f.hi + kEps;
          if (hit) return true;
        }
      }
      return false;
    }

    final out = <Piece>[];
    for (int s = 0; s < lay.edges.length; s++) {
      for (final e in lay.edges[s]) {
        var spans = [
          [e.lo, e.hi]
        ];
        for (int q = 0; q < s; q++) {
          for (final f in lay.edges[q]) {
            if (meets(e, f)) spans = cut(spans, f);
          }
        }
        var open = [
          [e.lo, e.hi]
        ];
        for (int q = 0; q < lay.edges.length; q++) {
          if (q == s) continue;
          for (final f in lay.edges[q]) {
            if (meets(e, f)) open = cut(open, f);
          }
        }
        final startAtLo = (e.dir == 'h' ? e.ux : e.uy) > 0;
        bool corner(double at) => e.dir == 'h' ? onOther(s, at, e.coord) : onOther(s, e.coord, at);
        final capLo = (startAtLo ? e.startConvex : e.endConvex) && !corner(e.lo),
            capHi = (startAtLo ? e.endConvex : e.startConvex) && !corner(e.hi);
        for (final sp in spans) {
          out.add(Piece(s, e, sp[0], sp[1], open, capLo: capLo && sp[0] <= e.lo + kEps, capHi: capHi && sp[1] >= e.hi - kEps));
        }
      }
    }
    _pieces[lay] = out;
    return out;
  }

  static bool wallIsFree(Piece p, double pos) => p.open.any((sp) => pos >= sp[0] - kEps && pos <= sp[1] + kEps);

  bool rectInFloor(RoomData room, List<double> r) {
    final lay = layoutOf(room);
    if (lay.plain) return r[0] >= -kEps && r[1] >= -kEps && r[2] <= room.roomW + kEps && r[3] <= room.roomD + kEps;
    return lay.edges.any((es) => rectInEdges(r, es));
  }

  String roomSize(RoomData r, UnitKind u) {
    final area = floorArea(r);
    if (u == UnitKind.metric) {
      return '${(r.roomW / 100).toStringAsFixed(1)} × ${(r.roomD / 100).toStringAsFixed(1)} m (${(area / 10000).toStringAsFixed(1)} m²)';
    }
    return '${UnitCfg.fmtGap(r.roomW, u)} × ${UnitCfg.fmtGap(r.roomD, u)} (${(area / 929.0304).round()} sq ft)';
  }

  String areaText(Poly poly, UnitKind u) {
    final a = polyArea(poly);
    return u == UnitKind.metric ? '${(a / 10000).toStringAsFixed(1)} m²' : '${(a / 929.0304).round()} sq ft';
  }

  // ------------------------------------------------------------------ pieces
  // Pieces turn to any whole degree. The floor sees the box around a turned piece.
  static int turnOf(StickerData s) => ((s.rotDeg % 360) + 360) % 360;
  static bool square(StickerData s) => turnOf(s) % 90 == 0;

  List<double> footprint(StickerData s) {
    final i = item(s.itemId), a = turnOf(s);
    if (a % 180 == 0) return [i.wCm, i.dCm];
    if (a % 90 == 0) return [i.dCm, i.wCm];
    final r = a * math.pi / 180, c = math.cos(r).abs(), n = math.sin(r).abs();
    return [i.wCm * c + i.dCm * n, i.wCm * n + i.dCm * c];
  }

  /// The four corners of a piece as it stands, turned about its centre.
  List<Pt> cornersOf(StickerData s) {
    final i = item(s.itemId), r = turnOf(s) * math.pi / 180, c = math.cos(r), n = math.sin(r);
    final hw = i.wCm / 2, hd = i.dCm / 2;
    return [
      for (final p in [
        [-hw, -hd],
        [hw, -hd],
        [hw, hd],
        [-hw, hd]
      ])
        Pt(s.xCm + p[0] * c - p[1] * n, s.yCm + p[0] * n + p[1] * c),
    ];
  }

  /// Do two turned rectangles overlap by more than a sliver? (separating axis test)
  static bool cornersOverlap(List<Pt> a, List<Pt> b) {
    for (final p in [a, b]) {
      for (int k = 0; k < 2; k++) {
        var ax = p[k + 1].x - p[k].x, ay = p[k + 1].y - p[k].y;
        final len = math.sqrt(ax * ax + ay * ay);
        if (len == 0) continue;
        ax /= len;
        ay /= len;
        final pa = [for (final q in a) q.x * ax + q.y * ay], pb = [for (final q in b) q.x * ax + q.y * ay];
        if (math.min(pa.reduce(math.max), pb.reduce(math.max)) - math.max(pa.reduce(math.min), pb.reduce(math.min)) <= 0.5) return false;
      }
    }
    return true;
  }

  /// Is a point well inside a convex corner loop?
  static bool _insideCorners(Pt q, List<Pt> p) {
    int sign = 0;
    for (int k = 0; k < p.length; k++) {
      final a = p[k], b = p[(k + 1) % p.length];
      final cross = (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x);
      if (cross.abs() < 1) return false;
      final sg = cross > 0 ? 1 : -1;
      if (sign != 0 && sg != sign) return false;
      sign = sg;
    }
    return true;
  }

  /// Does a piece, turned however it is, stand on the floor?
  bool pieceInFloor(RoomData room, StickerData s) {
    if (rectInFloor(room, rectOf(s))) return true;
    final lay = layoutOf(room);
    if (square(s) || lay.plain) return false;
    final pts = cornersOf(s);
    return lay.edges.any((es) =>
        pts.every((p) => pointInEdges(p, es)) &&
        !es.any((e) => (e.dir == 'h' ? [Pt(e.lo, e.coord), Pt(e.hi, e.coord)] : [Pt(e.coord, e.lo), Pt(e.coord, e.hi)]).any((v) => _insideCorners(v, pts))));
  }

  /// Floor area two pieces share (none when turned pieces only look close).
  double shared(StickerData s, StickerData o) {
    final a = overlapArea(rectOf(s), rectOf(o));
    if (a == 0) return 0;
    return square(s) && square(o) || cornersOverlap(cornersOf(s), cornersOf(o)) ? a : 0;
  }

  List<double> rectOf(StickerData s) {
    final f = footprint(s);
    return [s.xCm - f[0] / 2, s.yCm - f[1] / 2, s.xCm + f[0] / 2, s.yCm + f[1] / 2];
  }

  double topOf(StickerData s) => s.elevCm + item(s.itemId).hCm;
  bool upper(StickerData s) {
    final z = item(s.itemId).zone;
    return z == PlaceZone.wall || z == PlaceZone.ceiling || s.elevCm >= 90;
  }

  StickerData fitInFloor(RoomData room, StickerData s) {
    final f = footprint(s);
    bool ok(double x, double y) => rectInFloor(room, [x - f[0] / 2, y - f[1] / 2, x + f[0] / 2, y + f[1] / 2]);
    if (ok(s.xCm, s.yCm)) return s;
    const step = 5.0;
    final maxR = math.max(room.roomW, room.roomD);
    for (double r = step; r <= maxR; r += step) {
      ({double dist, double x, double y})? best;
      for (double k = -r; k <= r; k += step) {
        for (final dd in [
          [k, -r],
          [k, r],
          [-r, k],
          [r, k]
        ]) {
          if (!ok(s.xCm + dd[0], s.yCm + dd[1])) continue;
          final dist = dd[0] * dd[0] + dd[1] * dd[1];
          if (best == null || dist < best.dist) best = (dist: dist, x: s.xCm + dd[0], y: s.yCm + dd[1]);
        }
      }
      if (best != null) return s.copyWith(xCm: best.x, yCm: best.y);
    }
    return s;
  }

  /// Keep a piece inside the overall bounds of the plan.
  StickerData clampBox(StickerData s, RoomData room) {
    final i = item(s.itemId);
    final f = footprint(s);
    return s.copyWith(
      xCm: f[0] >= room.roomW ? room.roomW / 2 : clampD(s.xCm, f[0] / 2, room.roomW - f[0] / 2),
      yCm: f[1] >= room.roomD ? room.roomD / 2 : clampD(s.yCm, f[1] / 2, room.roomD - f[1] / 2),
      elevCm: clampD(s.elevCm, 0, math.max(0, room.ceilH - i.hCm)),
    );
  }

  /// ...and, in an irregular plan, on the floor.
  StickerData constrain(StickerData s, RoomData room) {
    final out = clampBox(s, room);
    return layoutOf(room).plain ? out : fitInFloor(room, out);
  }

  static const floorOnly = {'Sofas', 'Chairs', 'Beds'}; // never carried on something else
  static const flatTop = {'Tables', 'Storage', 'Kitchen'}; // can carry other pieces
  static const minSupport = 0.6; // share of a piece that must sit on what carries it
  bool hasTop(ItemData i) => i.zone == PlaceZone.floor && flatTop.contains(i.cat);
  bool _tucks(ItemData a, ItemData b) => (a.cat == 'Chairs' && b.cat == 'Tables') || (a.cat == 'Tables' && b.cat == 'Chairs');
  static double overlapArea(List<double> a, List<double> b) {
    final w = math.min(a[2], b[2]) - math.max(a[0], b[0]), h = math.min(a[3], b[3]) - math.max(a[1], b[1]);
    return w > 0.5 && h > 0.5 ? w * h : 0;
  }

  Placement placement(RoomData room, StickerData s, List<StickerData> others, {bool fixed = false}) {
    final i = item(s.itemId), r = rectOf(s);
    if (!pieceInFloor(room, s)) return const Placement.no('outside');
    if (i.zone == PlaceZone.rug) return Placement.ok(s.elevCm, null);
    final area = (r[2] - r[0]) * (r[3] - r[1]);
    final hits = [
      for (final o in others)
        if (item(o.itemId).zone != PlaceZone.rug && shared(s, o) > 0) (o: o, oi: item(o.itemId), a: shared(s, o)),
    ];
    double elev = s.elevCm;
    String? onId = fixed ? s.onId : null;
    if (!fixed && i.zone == PlaceZone.floor && !floorOnly.contains(i.cat)) {
      ({double t, String id})? best;
      for (final h in hits) {
        if (hasTop(h.oi) && h.a >= minSupport * area) {
          final t = topOf(h.o);
          if (best == null || t > best.t) best = (t: t, id: h.o.id);
        }
      }
      if (best != null) {
        elev = best.t;
        onId = best.id;
      }
    }
    bool free(double e) => hits.every((h) => h.o.id == onId || _tucks(i, h.oi) || math.min(e + i.hCm, topOf(h.o)) - math.max(e, h.o.elevCm) <= 0.5);
    if (!free(elev)) {
      if (i.zone == PlaceZone.floor) return const Placement.no('collision');
      // Wall and ceiling pieces slide up or down to sit above or below what they touch.
      final options = [elev, for (final h in hits) ...[topOf(h.o), h.o.elevCm - i.hCm]];
      final from = elev;
      options.sort((a, b) => (a - from).abs().compareTo((b - from).abs()));
      final found = options.where((e) => e >= 0 && e + i.hCm <= room.ceilH + kEps && free(e)).firstOrNull;
      if (found == null) return const Placement.no('collision');
      elev = found;
    }
    if (elev + i.hCm > room.ceilH + kEps) return const Placement.no('ceiling');
    return Placement.ok(elev, onId);
  }

  Set<String> descendants(RoomData room, String id) {
    final out = <String>{}, queue = [id];
    while (queue.isNotEmpty) {
      final head = queue.removeLast();
      for (final s in room.stickers) {
        if (s.onId == head && out.add(s.id)) queue.add(s.id);
      }
    }
    return out;
  }

  /// Re-attach or release stacked pieces after anything underneath changed.
  RoomData restack(RoomData room) {
    var stickers = room.stickers;
    for (int pass = 0; pass < 4; pass++) {
      final map = {for (final s in stickers) s.id: s};
      bool changed = false;
      stickers = [
        for (final s in stickers)
          () {
            if (s.onId == null) return s;
            final p = map[s.onId];
            final share = p == null ? 0.0 : shared(s, p);
            final f = footprint(s);
            if (p == null || share < minSupport * f[0] * f[1]) {
              changed = true;
              return s.copyWith(clearOn: true, elevCm: 0);
            }
            final e = topOf(p);
            if (e == s.elevCm) return s;
            changed = true;
            return s.copyWith(elevCm: e);
          }(),
      ];
      if (!changed) break;
    }
    return identical(stickers, room.stickers) ? room : room.copyWith(stickers: stickers);
  }

  /// Closest valid spot to where a piece was dropped: itself, then spiralling outwards.
  StickerData? placeNear(RoomData room, StickerData s, List<StickerData> others) {
    final first = placement(room, s, others);
    if (first.ok) return s.copyWith(elevCm: first.elev, onId: first.onId, clearOn: first.onId == null);
    const step = 10.0;
    final maxR = math.max(math.max(room.roomW, room.roomD), 400.0);
    for (double r = step; r <= maxR; r += step) {
      ({double dist, StickerData s})? best;
      for (double k = -r; k <= r; k += step) {
        for (final dd in [
          [k, -r],
          [k, r],
          [-r, k],
          [r, k]
        ]) {
          final cand = s.copyWith(xCm: s.xCm + dd[0], yCm: s.yCm + dd[1]);
          final p = placement(room, cand, others);
          if (!p.ok) continue;
          final dist = dd[0] * dd[0] + dd[1] * dd[1];
          if (best == null || dist < best.dist) best = (dist: dist, s: cand.copyWith(elevCm: p.elev, onId: p.onId, clearOn: p.onId == null));
        }
      }
      if (best != null) return best.s;
    }
    return null;
  }

  /// Move, turn or lift one piece (and everything stacked on it). Null when it would leave
  /// the floor, hit something or touch the ceiling.
  MoveResult? moveItem(RoomData room, String id, {double? xCm, double? yCm, double? elevCm, int? rotDeg}) {
    final s = room.stickers.where((x) => x.id == id).firstOrNull;
    if (s == null) return null;
    final i = item(s.itemId);
    final group = descendants(room, id);
    final others = [for (final x in room.stickers) if (x.id != id && !group.contains(x.id)) x];
    Map<String, StickerData>? attempt(double? cx, double? cy) {
      // Walls of an irregular plan stop a piece rather than throwing it across the room.
      var next = clampBox(s.copyWith(xCm: cx, yCm: cy, elevCm: elevCm, rotDeg: rotDeg), room);
      final lifted = elevCm != null && elevCm != s.elevCm;
      final moved = next.xCm != s.xCm || next.yCm != s.yCm || next.rotDeg != s.rotDeg;
      if (i.zone == PlaceZone.floor && (lifted || moved)) next = next.copyWith(clearOn: true);
      if (i.zone == PlaceZone.floor && moved && !lifted) next = next.copyWith(elevCm: 0);
      final p = placement(room, next, others);
      if (!p.ok) return null;
      next = next.copyWith(elevCm: p.elev, onId: p.onId, clearOn: p.onId == null);
      final updates = <String, StickerData>{id: next};
      final dx = next.xCm - s.xCm, dy = next.yCm - s.yCm;
      final queue = [id];
      while (queue.isNotEmpty) {
        final parent = updates[queue.removeAt(0)]!;
        for (final c in room.stickers) {
          if (c.onId != parent.id) continue;
          final moved2 = clampBox(c.copyWith(xCm: c.xCm + dx, yCm: c.yCm + dy, elevCm: topOf(parent)), room);
          final check = placement(room, moved2, [for (final o in others) if (o.id != c.id) o], fixed: true);
          if (!check.ok) return null;
          updates[c.id] = moved2.copyWith(elevCm: check.elev);
          queue.add(c.id);
        }
      }
      return updates;
    }

    MoveResult done(Map<String, StickerData> u, bool slid) => MoveResult(u[id]!, [for (final x in room.stickers) u[x.id] ?? x], slid);
    final full = attempt(xCm, yCm);
    if (full != null) return done(full, false);
    if (xCm == null || yCm == null) return null;
    // Blocked: go as far as possible toward where it was dragged, so it stops right against
    // the wall or the piece in the way, sliding along it when the drag is at an angle.
    Map<String, StickerData>? toward(double fx, double fy, double tx, double ty) {
      double lo = 0, hi = 1;
      Map<String, StickerData>? best;
      for (int n = 0; n < 12; n++) {
        final t = (lo + hi) / 2;
        final u = attempt(fx + (tx - fx) * t, fy + (ty - fy) * t);
        if (u != null) {
          lo = t;
          best = u;
        } else {
          hi = t;
        }
      }
      return best;
    }

    Map<String, StickerData>? then(Map<String, StickerData>? u, double tx, double ty) {
      if (u == null) return null;
      final m = u[id]!;
      return toward(m.xCm, m.yCm, tx, ty) ?? u;
    }

    final options = [
      toward(s.xCm, s.yCm, xCm, yCm),
      then(toward(s.xCm, s.yCm, xCm, s.yCm), xCm, yCm),
      then(toward(s.xCm, s.yCm, s.xCm, yCm), xCm, yCm),
    ].whereType<Map<String, StickerData>>().toList();
    if (options.isEmpty) return null;
    double miss(Map<String, StickerData> u) {
      final dx = u[id]!.xCm - xCm, dy = u[id]!.yCm - yCm;
      return dx * dx + dy * dy;
    }

    return done(options.reduce((a, b) => miss(b) < miss(a) ? b : a), true);
  }

  StickerData spawn(RoomData room, ItemData it, PrefData prefs) {
    final offset = ((room.stickers.length % 5) - 2) * 20.0;
    final band = room.stickers.where((s) => s.zIdx >= it.spawnZ && s.zIdx < it.spawnZ + 9);
    final base = constrain(
      StickerData(
        id: uid('stk'),
        itemId: it.id,
        xCm: UnitCfg.snapCm(room.roomW / 2 + offset, prefs.unit, on: prefs.snapOn),
        yCm: UnitCfg.snapCm(it.zone == PlaceZone.wall ? it.dCm / 2 + 2 : room.roomD / 2 + offset, prefs.unit, on: prefs.snapOn),
        elevCm: it.defElev,
        zIdx: band.isEmpty ? it.spawnZ : band.map((s) => s.zIdx).reduce(math.max) + 1,
      ),
      room,
    );
    return placeNear(room, base, room.stickers) ?? base;
  }

  StickerData duplicate(StickerData s, RoomData room) {
    final copy = constrain(
      s.copyWith(
        id: uid('stk'),
        isLocked: false,
        clearOn: true,
        elevCm: s.onId != null ? 0 : s.elevCm,
        xCm: s.xCm + (s.xCm > room.roomW * 0.75 ? -25 : 25),
        zIdx: room.stickers.map((x) => x.zIdx).reduce(math.max) + 1,
      ),
      room,
    );
    return placeNear(room, copy, room.stickers) ?? copy;
  }

  /// A copy set directly on top of the original (null when it cannot be carried or fit).
  StickerData? stackCopy(StickerData s, RoomData room) {
    final copy = s.copyWith(id: uid('stk'), isLocked: false, clearOn: true, zIdx: room.stickers.map((x) => x.zIdx).reduce(math.max) + 1);
    final p = placement(room, copy, room.stickers);
    return p.ok && p.onId == s.id ? copy.copyWith(elevCm: p.elev, onId: p.onId) : null;
  }

  /// Pieces left hanging when what carried them went away fall to the next surface.
  RoomData dropFallen(RoomData room, Set<String> ids) {
    var cur = room;
    final order = [...ids]..sort((a, b) => cur.stickers.firstWhere((s) => s.id == a).elevCm.compareTo(cur.stickers.firstWhere((s) => s.id == b).elevCm));
    for (final id in order) {
      final s = cur.stickers.firstWhere((x) => x.id == id);
      final others = [for (final x in cur.stickers) if (x.id != id) x];
      final dropped = s.copyWith(clearOn: true, elevCm: 0);
      final p = placement(cur, dropped, others);
      final next = p.ok ? dropped.copyWith(elevCm: p.elev, onId: p.onId, clearOn: p.onId == null) : dropped;
      cur = cur.copyWith(stickers: [for (final x in cur.stickers) x.id == id ? next : x]);
    }
    return cur;
  }

  RoomData refit(RoomData room) => restack(room.copyWith(stickers: [for (final s in room.stickers) constrain(s, room)]));

  List<Opening>? _clampOpenings(List<Opening>? list, double ceilH) => list == null
      ? null
      : [
          for (final o in list)
            () {
              final sill = math.min(o.sill, ceilH - 60);
              return o.copyWith(sill: sill, h: math.min(o.h, ceilH - sill));
            }(),
        ];

  /// Adopt new geometry: shift everything so the plan starts at 0,0, update the overall
  /// size, keep the doors and windows on their walls and move furniture back onto the floor.
  RoomData withLayout(RoomData room, List<SpaceData> spaces, List<Opening>? openings, {double? ceilH, List<double>? base}) {
    final b = bboxOf([for (final s in spaces) s.poly]);
    final dx = -b[0], dy = -b[1];
    Pt shift(Pt p) => Pt(r2(p.x + dx), r2(p.y + dy));
    final next = [for (final s in spaces) s.withPoly([for (final p in s.poly) shift(p)])];
    final w = r2(b[2] - b[0]), d = r2(b[3] - b[1]);
    // The original room moves with the plan when it is shifted back to 0,0.
    final o = base ?? baseOf(room);
    final origin = [r2(o[0] + dx), r2(o[1] + dy), o[2], o[3]];
    final whole = origin[0].abs() < 0.5 && origin[1].abs() < 0.5 && (origin[2] - w).abs() < 0.5 && (origin[3] - d).abs() < 0.5;
    final single = whole && next.length == 1 && next[0].poly.length == 4 && next[0].id == 'main' && next[0].name == 'Main Room';
    final keep = openings ?? ((single && dx == 0 && dy == 0) ? null : layoutOf(room).openings);
    final ch = ceilH ?? room.ceilH;
    var out = room.copyWith(
      ceilH: ch,
      roomW: w,
      roomD: d,
      base: single ? null : origin,
      clearBase: single,
      spaces: single ? null : next,
      clearSpaces: single,
      openings: keep == null ? null : [for (final o in keep) o.copyWith(x: r2(o.x + dx), y: r2(o.y + dy))],
      clearOpenings: keep == null,
      stickers: [for (final s in room.stickers) s.copyWith(xCm: s.xCm + dx, yCm: s.yCm + dy)],
    );
    if (out.openings != null) out = out.copyWith(openings: _clampOpenings(out.openings, ch));
    return refit(out);
  }

  RoomData resize(RoomData room, double width, double depth, double ceiling) {
    final w = clampD(width, 200, kMaxSpan), d = clampD(depth, 200, kMaxSpan), h = clampD(ceiling, 220, 400);
    final lay = layoutOf(room);
    final sx = w / room.roomW, sy = d / room.roomD;
    final polys = lay.plain ? [rectPoly(0, 0, w, d)] : [for (final p in lay.polys) scalePoly(p, sx, sy)];
    if (layoutProblem(polys) != null) {
      final c = room.copyWith(ceilH: h);
      return refit(c.openings == null ? c : c.copyWith(openings: _clampOpenings(c.openings, h)));
    }
    final openings = room.openings == null
        ? null
        : reconcileOpenings(polys, [for (final o in room.openings!) o.copyWith(x: (o.x * sx).roundToDouble(), y: (o.y * sy).roundToDouble())]).openings;
    final o = baseOf(room); // the original room scales with the plan
    final base = [(o[0] * sx).roundToDouble(), (o[1] * sy).roundToDouble(), (o[2] * sx).roundToDouble(), (o[3] * sy).roundToDouble()];
    return withLayout(room, [for (int n = 0; n < lay.spaces.length; n++) lay.spaces[n].withPoly(polys[n])], openings, ceilH: h, base: base);
  }

  /// The room as it was before walls were dragged or spaces added, as [x, y, w, d] in the
  /// plan's current coordinates. Reset Floor Plan goes back to it.
  List<double> baseOf(RoomData room) {
    if (room.base != null) return room.base!;
    if (room.spaces != null) return largestRect(layoutOf(room).polys.first) ?? [0, 0, room.roomW, room.roomD];
    return [0, 0, room.roomW, room.roomD];
  }

  /// Back to the original room: added spaces and dragged-out parts go, along with the
  /// furniture standing in them; furniture in the original room stays.
  ({RoomData room, int removed}) resetPlan(RoomData room) {
    final b = baseOf(room);
    bool inside(StickerData s) => s.xCm >= b[0] - 0.5 && s.xCm <= b[0] + b[2] + 0.5 && s.yCm >= b[1] - 0.5 && s.yCm <= b[1] + b[3] + 0.5;
    final kept = [for (final s in room.stickers) if (inside(s)) s];
    final main = SpaceData(id: 'main', name: 'Main Room', poly: rectPoly(b[0], b[1], b[2], b[3]));
    final next = withLayout(room.copyWith(stickers: kept, clearBase: true, clearOpenings: true), [main], const [], base: b);
    return (room: next.copyWith(clearOpenings: true), removed: room.stickers.length - kept.length);
  }

  // ------------------------------------------------------------------ wall views
  double depthAt(RoomData room, String wall, double x, double y) =>
      wall == 'N' ? y : wall == 'S' ? room.roomD - y : wall == 'E' ? room.roomW - x : x;

  int spaceAt(RoomData room, double x, double y) => layoutOf(room).edges.indexWhere((es) => pointInEdges(Pt(x, y), es));

  /// Which space a wall view looks from: that of the selected piece, else the chosen one.
  int viewerSpace(RoomData room, String? selected, String? viewId) {
    final sel = room.stickers.where((s) => s.id == selected).firstOrNull;
    if (sel != null) {
      final i = spaceAt(room, sel.xCm, sel.yCm);
      if (i >= 0) return i;
    }
    final v = layoutOf(room).spaces.indexWhere((sp) => sp.id == viewId);
    return v >= 0 ? v : 0;
  }

  List<Face> wallFaces(RoomData room, String wall, [int? active]) {
    final lay = layoutOf(room), w = room.roomW, d = room.roomD;
    var faces = <Face>[];
    for (int s = 0; s < lay.edges.length; s++) {
      for (final e in lay.edges[s]) {
        if (e.wall != wall) continue;
        switch (wall) {
          case 'N':
            faces.add(Face(s, e, e.lo, e.hi, e.coord));
          case 'S':
            faces.add(Face(s, e, w - e.hi, w - e.lo, d - e.coord));
          case 'E':
            faces.add(Face(s, e, e.lo, e.hi, w - e.coord));
          default:
            faces.add(Face(s, e, d - e.hi, d - e.lo, e.coord));
        }
      }
    }
    if (active != null && active < lay.polys.length) {
      final camera = lay.polys[active].map((p) => depthAt(room, wall, p.x, p.y)).reduce(math.max);
      faces = [for (final f in faces) if (f.s == active || f.depth < camera - 0.5) f];
    }
    faces.sort((a, b) => a.depth.compareTo(b.depth));
    return faces;
  }

  List<({Opening o, double u})> faceOpenings(RoomData room, Face face, String wall) => [
        for (final o in layoutOf(room).openings)
          if (onEdge(o, face.e, 1.5)) (o: o, u: wall == 'N' ? o.x : wall == 'S' ? room.roomW - o.x : wall == 'E' ? o.y : room.roomD - o.y),
      ];

  /// Plan sorting and wall-view culling.
  List<StickerData> visible(RoomData room, StageMode mode, WallFace wall, int level, bool full, [int? active]) {
    int layer(StickerData s) => item(s.itemId).zone == PlaceZone.rug ? 0 : (upper(s) ? 2 : 1);
    if (mode == StageMode.plan) {
      return [
        for (final s in room.stickers)
          if (level == 0 || (level == 2) == upper(s)) s
      ]..sort((a, b) {
          final c = layer(a).compareTo(layer(b));
          if (c != 0) return c;
          final e = a.elevCm.compareTo(b.elevCm);
          return e != 0 ? e : a.zIdx.compareTo(b.zIdx);
        });
    }
    final lay = layoutOf(room);
    final out = <StickerData>[];
    for (final s in room.stickers) {
      if (active != null && active < lay.edges.length && !pointInEdges(Pt(s.xCm, s.yCm), lay.edges[active])) continue;
      final p = WallProj.of(s, item(s.itemId), room, wall);
      final maxDepth = (wall == WallFace.north || wall == WallFace.south) ? room.roomD : room.roomW;
      if (full || p.depthCm <= maxDepth * 0.55) out.add(s);
    }
    out.sort((a, b) {
      final ra = item(a.itemId).zone == PlaceZone.rug, rb = item(b.itemId).zone == PlaceZone.rug;
      if (ra != rb) return ra ? -1 : 1;
      final c = WallProj.of(a, item(a.itemId), room, wall).depthCm.compareTo(WallProj.of(b, item(b.itemId), room, wall).depthCm);
      if (c != 0) return c;
      final e = a.elevCm.compareTo(b.elevCm);
      return e != 0 ? e : a.zIdx.compareTo(b.zIdx);
    });
    return out;
  }

  // ------------------------------------------------------------------ plan edits
  PlanEdit _settle(Layout lay, List<Poly> polys, List<Opening> openings) {
    final bad = layoutProblem(polys);
    if (bad != null) return PlanEdit(error: bad);
    final rec = reconcileOpenings(polys, openings);
    return PlanEdit(spaces: [for (int i = 0; i < polys.length; i++) lay.spaces[i].withPoly(polys[i])], openings: rec.openings, dropped: rec.dropped);
  }

  /// Openings that sit on the piece of wall being moved travel with it.
  List<Opening> _riding(List<Opening> openings, Edge e, double t0, double t1, double d) => [
        for (final o in openings)
          () {
            if (o.dir != e.dir || (o.line - e.coord).abs() > 1) return o;
            final t = tOf(e, o.along);
            if (t < t0 - kEps || t > t1 + kEps) return o;
            return e.dir == 'h' ? o.copyWith(y: o.y + e.ny * d) : o.copyWith(x: o.x + e.nx * d);
          }(),
      ];

  PlanEdit sectionEdit(RoomData room, int s, int e, double t0, double t1, double d) {
    final lay = layoutOf(room), edge = lay.edges[s][e];
    final poly = tidy(moveSection(lay.polys[s], e, t0, t1, d));
    return _settle(lay, [for (int i = 0; i < lay.polys.length; i++) i == s ? poly : lay.polys[i]], _riding(lay.openings, edge, t0, t1, d));
  }

  /// Pull a corner: both walls that meet there move, so the room grows or shrinks both ways.
  PlanEdit cornerEdit(RoomData room, int s, int v, double dx, double dy) {
    final lay = layoutOf(room), n = lay.polys[s].length;
    final into = lay.edges[s][(v + n - 1) % n], out = lay.edges[s][v];
    var poly = lay.polys[s];
    var openings = lay.openings;
    for (final e in [into, out]) {
      final d = e.dir == 'h' ? dy * e.ny : dx * e.nx;
      // the second wall is already longer after the first moved, so "the whole wall" is unbounded
      poly = moveSection(poly, e.i, 0, double.infinity, d);
      openings = _riding(openings, e, 0, e.len, d);
    }
    return _settle(lay, [for (int i = 0; i < lay.polys.length; i++) i == s ? tidy(poly) : lay.polys[i]], openings);
  }

  PlanEdit shapeEdit(RoomData room, int s, String kind) {
    final lay = layoutOf(room);
    final polys = [for (int i = 0; i < lay.polys.length; i++) i == s ? reshape(lay.polys[i], kind) : lay.polys[i]];
    final bad = layoutProblem(polys);
    if (bad != null) return PlanEdit(error: bad);
    final rec = reconcileOpenings(polys, lay.openings);
    return PlanEdit(spaces: [for (int i = 0; i < polys.length; i++) lay.spaces[i].withPoly(polys[i])], openings: rec.openings, dropped: lay.openings.length - rec.openings.length);
  }

  PlanEdit addSpaceEdit(RoomData room, int s, int e, String shape, double w, double d, double offset, {bool door = false}) {
    final lay = layoutOf(room);
    final poly = attachSpace(lay.polys[s], e, shape, w, d, offset);
    final polys = [...lay.polys, poly];
    if (sharedLength(lay.polys[s], poly) < kMinShared) return const PlanEdit(error: 'fit');
    final bad = layoutProblem(polys);
    if (bad != null) return PlanEdit(error: bad);
    int n = lay.spaces.length + 1;
    while (lay.spaces.any((sp) => sp.name == 'Space $n')) {
      n++;
    }
    // Optionally cut a door through the wall the two rooms share.
    final link = door ? doorBetween(polys, s, polys.length - 1, lay.openings) : null;
    return PlanEdit(
      spaces: [...lay.spaces, SpaceData(id: uid('sp'), name: 'Space $n', poly: poly)],
      openings: link == null ? lay.openings : [...lay.openings, link],
      doorId: link?.id,
    );
  }

  /// A door between space s and the first neighbour it shares enough wall with.
  PlanEdit linkEdit(RoomData room, int s) {
    final lay = layoutOf(room);
    for (int j = 0; j < lay.polys.length; j++) {
      if (j == s) continue;
      final link = doorBetween(lay.polys, s, j, lay.openings);
      if (link != null) return PlanEdit(openings: [...lay.openings, link], id: link.id);
    }
    return const PlanEdit(error: 'link');
  }

  PlanEdit removeSpaceEdit(RoomData room, int s) {
    final lay = layoutOf(room);
    if (lay.polys.length < 2) return const PlanEdit(error: 'empty');
    final keep = [for (int i = 0; i < lay.spaces.length; i++) if (i != s) lay.spaces[i]];
    final polys = [for (final k in keep) k.poly];
    final bad = layoutProblem(polys);
    if (bad != null) return PlanEdit(error: bad);
    final rec = reconcileOpenings(polys, lay.openings);
    return PlanEdit(spaces: keep, openings: rec.openings, dropped: rec.dropped);
  }

  /// Move a drag so its wall coordinate lands on the grid, or on another wall's line.
  ({double d, double? guide}) snapWall(RoomData room, Edge edge, double d, double step, double reach) {
    final lay = layoutOf(room);
    final axis = edge.dir == 'h' ? edge.ny : edge.nx;
    final target = edge.coord + d * axis;
    double value = (target / step).roundToDouble() * step;
    double? guide;
    double best = reach;
    for (final poly in lay.polys) {
      for (final p in poly) {
        final c = edge.dir == 'h' ? p.y : p.x;
        if ((c - edge.coord).abs() < kEps) continue;
        if ((c - target).abs() <= best) {
          best = (c - target).abs();
          value = c;
          guide = c;
        }
      }
    }
    return (d: (value - edge.coord) * axis, guide: guide);
  }

  /// Largest step towards the wanted change that still gives a legal plan.
  PlanEdit solveSection(RoomData room, int s, int e, double t0, double t1, double wanted, [double step = 5]) {
    final sign = wanted == 0 ? 1 : wanted.sign;
    for (double d = wanted; sign * d >= -kEps; d -= sign * step) {
      final r = sectionEdit(room, s, e, t0, t1, r2(d));
      if (r.error == null) return r.withMove(d: r2(d));
    }
    return PlanEdit(error: sectionEdit(room, s, e, t0, t1, wanted).error);
  }

  PlanEdit solveCorner(RoomData room, int s, int v, double wantDx, double wantDy, [double step = 5]) {
    final top = math.max(wantDx.abs(), wantDy.abs());
    final n = math.max(1, (top / step).ceil());
    for (int k = n; k >= 0; k--) {
      final f = k / n;
      final dx = (wantDx * f / step).roundToDouble() * step, dy = (wantDy * f / step).roundToDouble() * step;
      final r = cornerEdit(room, s, v, dx, dy);
      if (r.error == null) return r.withMove(dx: dx, dy: dy);
    }
    return const PlanEdit(error: 'short');
  }

  /// A drawable copy of the room for the in-progress edit (no normalising, no refit).
  RoomData previewRoom(RoomData room, PlanEdit edit) {
    final b = bboxOf([for (final s in edit.spaces!) s.poly]);
    return room.copyWith(spaces: edit.spaces, openings: edit.openings, roomW: r2(b[2] - b[0]), roomD: r2(b[3] - b[1]));
  }

  ({RoomData room, int moved, double dx, double dy}) commitEdit(RoomData room, PlanEdit edit) {
    final before = {for (final s in room.stickers) s.id: s};
    final next = withLayout(room, edit.spaces!, edit.openings);
    final b = bboxOf([for (final s in edit.spaces!) s.poly]);
    final moved = next.stickers.where((s) {
      final o = before[s.id]!;
      return (o.xCm - b[0] - s.xCm).abs() > 0.5 || (o.yCm - b[1] - s.yCm).abs() > 0.5;
    }).length;
    return (room: next, moved: moved, dx: -b[0], dy: -b[1]);
  }

  // ------------------------------------------------------------------ doors and windows
  static const openingLabel = {'window': 'Window', 'door': 'Door', 'opening': 'Opening'};

  ({int s, Edge e})? pickedWall(RoomData room, PlanPick? pick) {
    if (pick == null || pick.kind != 'wall') return null;
    final lay = layoutOf(room);
    for (int s = 0; s < lay.edges.length; s++) {
      for (final e in lay.edges[s]) {
        if (e.dir == pick.dir && (e.coord - pick.coord).abs() < 1.5 && pick.c0 >= e.lo - 1.5 && pick.c1 <= e.hi + 1.5) return (s: s, e: e);
      }
    }
    return null;
  }

  ({int s, Edge e})? findWall(RoomData room, PlanPick? pick) {
    final hit = pickedWall(room, pick);
    if (hit != null) return hit;
    final lay = layoutOf(room);
    ({int s, Edge e})? best;
    for (int s = 0; s < lay.edges.length; s++) {
      for (final e in lay.edges[s]) {
        if (best == null || e.len > best.e.len) best = (s: s, e: e);
      }
    }
    return best;
  }

  PlanEdit addOpening(RoomData room, String kind, PlanPick? pick) {
    final lay = layoutOf(room);
    final wall = findWall(room, pick);
    if (wall == null) return const PlanEdit(error: 'fit');
    final e = wall.e;
    final spec = kOpeningDefaults[kind]!;
    final usePick = pick != null && pick.kind == 'wall' && pick.dir == e.dir;
    final lo = usePick ? math.max(e.lo, pick.c0) : e.lo, hi = usePick ? math.min(e.hi, pick.c1) : e.hi;
    final w = math.min(spec.w, math.max(kMinOpening, e.len - 10));
    final sill = math.min(spec.sill, math.max(0.0, room.ceilH - 60));
    final seed = Opening(id: openingId(), kind: kind, dir: e.dir, x: 0, y: 0, w: w, h: math.min(spec.h, room.ceilH - sill), sill: sill).withAlong((lo + hi) / 2, e.coord);
    final placed = freeAlong(seed, e.lo, e.hi, e.coord, lay.openings);
    if (placed == null) return const PlanEdit(error: 'fit');
    return PlanEdit(openings: [...lay.openings, placed], id: placed.id);
  }

  PlanEdit setOpening(RoomData room, String id, Opening Function(Opening) change) {
    final lay = layoutOf(room);
    final o = lay.openings.where((x) => x.id == id).firstOrNull;
    if (o == null) return const PlanEdit(error: 'fit');
    final wall = wallOf(lay.polys, o);
    var next = change(o);
    final h = clampD(next.h, 30, room.ceilH);
    next = next.copyWith(h: h, sill: clampD(next.sill, 0, math.max(0, room.ceilH - h)));
    if (wall != null) {
      final e = wall.e;
      next = next.copyWith(w: clampD(next.w, kMinOpening, e.len - 4));
      final placed = freeAlong(next, e.lo, e.hi, e.coord, [for (final x in lay.openings) if (x.id != id) x]);
      if (placed == null) return const PlanEdit(error: 'fit');
      return PlanEdit(openings: [for (final x in lay.openings) x.id == id ? placed : x]);
    }
    return PlanEdit(openings: [for (final x in lay.openings) x.id == id ? next : x]);
  }

  static const wallSnap = 20.0; // a door dropped this close to a wall goes on that wall

  /// Where an opening dragged to (x, y) in the plan would land, or null. Dropped on a wall it
  /// slides along that wall; a door or gap dropped in an open part of the floor puts up a wall
  /// across the room there, with the door in it, and splits that floor into two spaces
  /// (then `spaces` is set).
  ({List<Opening> openings, List<SpaceData>? spaces})? dragOpening(RoomData room, String id, double x, double y) {
    final lay = layoutOf(room);
    final o = lay.openings.where((q) => q.id == id).firstOrNull;
    if (o == null) return null;
    final others = [for (final q in lay.openings) if (q.id != id) q];
    final near = nearestWall(lay.polys, x, y, o.w);
    ({List<Opening> openings, List<SpaceData>? spaces})? onWall() {
      if (near == null) return null;
      final moved = o.copyWith(dir: near.dir, w: near.w).withAlong(near.along, near.line);
      final placed = freeAlong(moved, near.e.lo, near.e.hi, near.e.coord, others);
      return placed == null ? null : (openings: [for (final q in lay.openings) q.id == id ? placed : q], spaces: null);
    }

    if (near != null && near.dist <= wallSnap) return onWall();
    return (o.kind != 'window' ? _wallAcross(room, o, x, y) : null) ?? onWall();
  }

  /// A new wall across the floor at (x, y) holding the opening: along the shorter line across,
  /// lined up with a nearby wall or corner when one is within 30 cm.
  ({List<Opening> openings, List<SpaceData>? spaces})? _wallAcross(RoomData room, Opening o, double x, double y) {
    final lay = layoutOf(room);
    final s = lay.polys.indexWhere((p) => pointInPoly(Pt(x, y), p));
    if (s < 0) return null;
    final poly = lay.polys[s];
    double nearLine(double v, Iterable<double> values) {
      double? best;
      for (final c in values) {
        if ((c - v).abs() <= 30 && (best == null || (c - v).abs() < (best - v).abs())) best = c;
      }
      return best ?? round5(v);
    }

    final cx = nearLine(x, poly.map((p) => p.x)), cy = nearLine(y, poly.map((p) => p.y));
    final lines = [
      chordThrough(poly, cx, y, 'v') ?? chordThrough(poly, round5(x), y, 'v'),
      chordThrough(poly, x, cy, 'h') ?? chordThrough(poly, x, round5(y), 'h'),
    ].whereType<({String dir, double line, double lo, double hi, double len, Pt a, Pt b})>().toList()
      ..sort((a, b) => a.len.compareTo(b.len));
    final others = [for (final q in lay.openings) if (q.id != o.id) q];
    for (final c in lines) {
      if (c.len < kMinOpening + 10) continue;
      final parts = splitPoly(poly, c.a, c.b);
      if (parts == null) continue;
      final big = polyArea(parts[0]) >= polyArea(parts[1]) ? parts[0] : parts[1];
      final small = identical(big, parts[0]) ? parts[1] : parts[0];
      final polys = [for (int i = 0; i < lay.polys.length; i++) i == s ? big : lay.polys[i], small];
      if (layoutProblem(polys) != null) continue;
      final w = math.min(o.w, c.len - 10);
      final along = clampD(c.dir == 'v' ? y : x, c.lo + w / 2, c.hi - w / 2);
      final door = o.copyWith(dir: c.dir, w: w).withAlong(along, c.line);
      final rest = reconcileOpenings(polys, others).openings;
      if (clash(door, rest)) continue;
      int n = lay.spaces.length + 1;
      while (lay.spaces.any((sp) => sp.name == 'Space $n')) {
        n++;
      }
      return (
        openings: [...rest, door],
        spaces: [for (int i = 0; i < lay.spaces.length; i++) i == s ? lay.spaces[i].withPoly(big) : lay.spaces[i], SpaceData(id: uid('sp'), name: 'Space $n', poly: small)],
      );
    }
    return null;
  }
}
