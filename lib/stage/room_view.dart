// The planner stage: the Top Plan blueprint (with the Floor Plan Maker's control points)
// and the N/E/S/W wall views, all drawn from the same walls, doors and windows.
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../core/app_cfg.dart';
import '../data/app_data.dart';
import '../plan/geometry.dart';
import '../plan/planner.dart';
import 'art.dart';

const double kWall = 6; // wall thickness on the top plan, in pixels
const Color _ink = Color(0xFF2D312E);
const Color _blue = Color(0xFF1D4ED8);
const Color _stageBg = Color(0xFFE7E4DC);

Color shade(int hex, double amount) {
  int f(int c) => (c * (1 + amount)).round().clamp(0, 255);
  return Color.fromARGB(255, f((hex >> 16) & 255), f((hex >> 8) & 255), f(hex & 255));
}

class RoomView extends StatefulWidget {
  final RoomData room;
  final StudioRef studio;
  final Planner planner;
  final StageMode mode;
  final WallFace wall;
  final UnitKind unit;
  final bool showGrid;
  final bool snapOn;
  final bool panMode;
  final int topLevel; // 0 = all layers, 1 = floor only, 2 = upper wall/ceiling
  final bool fullDepth; // false = half depth cut, true = whole room depth
  final String? curId;
  final bool readOnly;
  final bool maker; // Floor Plan Maker open
  final PlanPick? pick;
  final String? viewSpace;
  final void Function(String? id)? onPick;
  final void Function(StickerData next)? onMove;
  final VoidCallback? onLayers;
  final void Function(PlanPick? pick)? onPlanPick;
  final void Function(int s, int e, double t0, double t1, double d)? onSection;
  final void Function(int s, int v, double dx, double dy)? onCorner;
  final void Function(String id, double x, double y)? onOpeningDrop;
  final void Function(RoomData? preview)? onPreview;

  const RoomView({
    super.key,
    required this.room,
    required this.studio,
    required this.planner,
    this.mode = StageMode.plan,
    this.wall = WallFace.north,
    this.unit = UnitKind.metric,
    this.showGrid = true,
    this.snapOn = true,
    this.panMode = false,
    this.topLevel = 0,
    this.fullDepth = false,
    this.curId,
    this.readOnly = false,
    this.maker = false,
    this.pick,
    this.viewSpace,
    this.onPick,
    this.onMove,
    this.onLayers,
    this.onPlanPick,
    this.onSection,
    this.onCorner,
    this.onOpeningDrop,
    this.onPreview,
  });

  @override
  State<RoomView> createState() => _RoomViewState();
}

// One piece of furniture where it is drawn, in pixels inside the stage box.
class _Box {
  final StickerData s;
  final ItemData i;
  final double x, y, w, h;
  final String variant;
  final int rotate;
  final bool flip, far;
  final double floor, depth;
  final double iw, ih; // the piece itself before it is turned (top plan)
  const _Box(this.s, this.i, this.x, this.y, this.w, this.h, this.variant, this.rotate, this.flip, {this.far = false, this.floor = 0, this.depth = 0, this.iw = 0, this.ih = 0});
  bool contains(double px, double py) => px >= x && px <= x + w && py >= y && py <= y + h;
}

// A control point: a dot in the middle of a wall section, or a square at a corner.
class _Handle {
  final String id, kind;
  final int s, v;
  final Edge e;
  final double t0, t1, x, y;
  const _Handle(this.id, this.kind, this.s, this.e, this.t0, this.t1, this.x, this.y, [this.v = 0]);
}

class _Edit {
  final RoomData room;
  final _Handle? handle;
  final double? guide;
  final double d, dx, dy;
  final String? blocked;
  final Offset? at;
  const _Edit(this.room, {this.handle, this.guide, this.d = 0, this.dx = 0, this.dy = 0, this.blocked, this.at});
  _Edit block(String why) => _Edit(room, handle: handle, guide: guide, d: d, dx: dx, dy: dy, blocked: why, at: at);
}

class _Drag {
  String kind; // item | rotate | camera | handle | wall | opening
  final Offset p; // pointer position when it started
  final double x, y; // ...inside the stage box
  bool moved = false;
  final RoomData room;
  final double k;
  ({double zoom, double x, double y}) camera;
  double pinch = 0;
  List<_Box> hits = const [];
  StickerData? start;
  StickerData? next;
  _Handle? handle;
  String? id;
  VoidCallback? commit;
  Offset? drop;
  double cx = 0, cy = 0, a0 = 0; // turning: centre of the piece and the starting pointer angle
  int rot0 = 0;
  _Drag(this.kind, this.p, this.x, this.y, this.room, this.k, this.camera);
}

class _RoomViewState extends State<RoomView> {
  static const _identity = (zoom: 1.0, x: 0.0, y: 0.0);
  ({double zoom, double x, double y}) _camera = _identity;
  List<StickerData>? _live; // stickers while a piece is being dragged
  _Edit? _edit; // geometry while a wall or opening is being dragged
  ({double k, double left, double top})? _frozen; // scale held still during maker drags
  _Handle? _hover;
  _Drag? _drag;
  final Map<int, Offset> _pointers = {};
  List<_Handle> _handles = const [];
  double _k = 1, _left = 0, _top = 0;
  List<_Box> _boxes = const [];
  ({Offset at, Offset centre, StickerData s})? _turnHandle; // on the selected piece's bottom-right corner
  ({int deg, bool blocked})? _turning;
  Size _size = Size.zero;

  Planner get P => widget.planner;
  bool get _isPlan => widget.mode == StageMode.plan;
  bool get _makerOn => widget.maker && _isPlan && !widget.readOnly;
  String get _wall => wallLetter(widget.wall);
  double get _stepCm => widget.snapOn ? (widget.unit == UnitKind.imperial ? 5.08 : 5) : 1;
  double _snap(double v) => UnitCfg.snapCm(v, widget.unit, on: widget.snapOn);

  @override
  void didUpdateWidget(covariant RoomView old) {
    super.didUpdateWidget(old);
    if (old.room.id != widget.room.id || old.mode != widget.mode || old.wall != widget.wall || old.room.studioId != widget.room.studioId) {
      _camera = _identity;
      _live = null;
      _edit = null;
      _frozen = null;
      _drag = null;
    }
  }

  void _zoomBy(double factor) => setState(() {
        final zoom = clampD(_camera.zoom * factor, StageCfg.minZoom, StageCfg.maxZoom);
        _camera = (zoom: zoom, x: _camera.x * zoom / _camera.zoom, y: _camera.y * zoom / _camera.zoom);
      });

  // ------------------------------------------------------------------ geometry for drawing
  _Box _objectBox(StickerData s, RoomData r, bool isPlan, double k, double h) {
    final i = P.item(s.itemId), f = P.footprint(s);
    if (isPlan) {
      final w = math.max(10.0, f[0] * k), height = math.max(10.0, f[1] * k);
      return _Box(s, i, s.xCm * k - w / 2, s.yCm * k - height / 2, w, height, P.upper(s) ? 'upper' : 'plan', Planner.turnOf(s), s.flipX,
          iw: math.max(10.0, i.wCm * k), ih: math.max(10.0, i.dCm * k));
    }
    final p = WallProj.of(s, i, r, widget.wall);
    final maxDepth = (widget.wall == WallFace.north || widget.wall == WallFace.south) ? r.roomD : r.roomW;
    final w = math.max(8.0, p.visW * k), rug = i.zone == PlaceZone.rug;
    final height = rug ? math.max(12.0, f[1] * k * 0.11) : math.max(8.0, i.hCm * k);
    final floor = h * (0.85 + 0.12 * clampD(p.depthCm / maxDepth, 0, 1));
    return _Box(s, i, p.uCm * k - w / 2, rug ? floor - height * 0.65 : floor - s.elevCm * k - height, w, height, p.face.name, 0, p.flipX,
        far: p.depthCm > maxDepth * 0.55, floor: floor, depth: p.depthCm);
  }

  List<_Handle> _makeHandles(RoomData room, double k) {
    final lay = P.layoutOf(room), pieces = P.wallPieces(room);
    final out = <_Handle>[];
    for (int s = 0; s < lay.edges.length; s++) {
      for (final e in lay.edges[s]) {
        final count = (e.len / 80).round().clamp(1, 6);
        for (int j = 0; j < count; j++) {
          final t0 = (e.len * j / count).roundToDouble(), t1 = (e.len * (j + 1) / count).roundToDouble();
          final mid = posAt(e, (t0 + t1) / 2);
          final piece = pieces.where((p) => p.s == s && p.e.i == e.i && mid >= p.lo - kEps && mid <= p.hi + kEps).firstOrNull;
          if (piece == null || !Planner.wallIsFree(piece, mid)) continue;
          // A door or window sitting on the dot is dragged instead of the wall.
          final covered = lay.openings.any((o) => o.dir == e.dir && (o.line - e.coord).abs() < 1.5 && (o.along - mid).abs() < o.w / 2 + 8 / k);
          if (covered) continue;
          final x = e.dir == 'h' ? mid : e.coord, y = e.dir == 'h' ? e.coord : mid;
          out.add(_Handle('s${s}_${e.i}_$j', 'section', s, e, t0, t1, x * k + e.nx * kWall / 2, y * k + e.ny * kWall / 2));
        }
        final shared = [for (int q = 0; q < lay.polys.length; q++) if (q != s) lay.polys[q]].any((q) => pointInPoly(e.a, q));
        if (!shared) out.add(_Handle('c${s}_${e.i}', 'corner', s, e, 0, e.len, e.a.x * k, e.a.y * k, e.i));
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ gestures
  void _down(PointerDownEvent ev) {
    _pointers[ev.pointer] = ev.localPosition;
    if (_pointers.length >= 2) {
      final g = _drag;
      if (g != null) {
        g.moved = true;
        g.pinch = _spread();
        g.camera = _camera;
      }
      return;
    }
    _start(ev.localPosition);
  }

  double _spread() {
    final pts = _pointers.values.take(2).toList();
    return pts.length < 2 ? 0 : (pts[0] - pts[1]).distance;
  }

  void _start(Offset at) {
    final x = at.dx - _left, y = at.dy - _top;
    if (_makerOn) return _startMaker(at, x, y);
    final th = _turnHandle;
    if (th != null && (th.at - Offset(x, y)).distance <= 22) {
      _drag = _Drag('rotate', at, x, y, widget.room, _k, _camera)
        ..start = th.s
        ..cx = th.centre.dx
        ..cy = th.centre.dy
        ..a0 = math.atan2(y - th.centre.dy, x - th.centre.dx)
        ..rot0 = Planner.turnOf(th.s);
      return;
    }
    final hits = _boxes.where((b) => b.contains(x, y)).toList().reversed.toList();
    final current = hits.where((b) => b.s.id == widget.curId).firstOrNull;
    _drag = _Drag('item', at, x, y, widget.room, _k, _camera)
      ..hits = hits
      ..start = (!widget.panMode && current != null && !current.s.isLocked) ? current.s : null;
  }

  void _startMaker(Offset at, double x, double y) {
    final lay = P.layoutOf(widget.room);
    final radius = (Theme.of(context).platform == TargetPlatform.android || Theme.of(context).platform == TargetPlatform.iOS) ? 20.0 : 11.0;
    _Handle? best;
    double bestDist = double.infinity;
    for (final hd in _handles) {
      final dist = (Offset(hd.x, hd.y) - Offset(x, y)).distance;
      if (dist <= radius && dist < bestDist) {
        best = hd;
        bestDist = dist;
      }
    }
    void freeze() => _frozen = (k: _k, left: _left, top: _top);
    if (best != null) {
      _drag = _Drag('handle', at, x, y, widget.room, _k, _camera)..handle = best;
      setState(freeze);
      return;
    }
    final op = openingAt(lay.openings, x / _k, y / _k, 8 / _k);
    if (op != null) {
      _drag = _Drag('opening', at, x, y, widget.room, _k, _camera)..id = op.id;
      setState(freeze);
      return;
    }
    Piece? near;
    double nearDist = double.infinity;
    for (final p in P.wallPieces(widget.room)) {
      final k = _k, e = p.e;
      final dist = e.dir == 'h'
          ? (Offset(math.max(math.max(p.lo * k - x, 0), x - p.hi * k), y - (e.coord * k + e.ny * kWall / 2))).distance
          : (Offset(x - (e.coord * k + e.nx * kWall / 2), math.max(math.max(p.lo * k - y, 0), y - p.hi * k))).distance;
      if (dist <= 9 && dist < nearDist) {
        near = p;
        nearDist = dist;
      }
    }
    if (near != null) {
      final e = near.e;
      _drag = _Drag('wall', at, x, y, widget.room, _k, _camera)..handle = _Handle('w', 'section', near.s, e, 0, e.len, x, y);
      setState(freeze);
      return;
    }
    _drag = _Drag('camera', at, x, y, widget.room, _k, _camera);
  }

  void _dragWall(_Drag g, double dx, double dy) {
    final base = g.room, lay = P.layoutOf(base), hd = g.handle!;
    PlanEdit result;
    double? guide;
    if (hd.kind == 'corner') {
      result = P.solveCorner(base, hd.s, hd.v, dx / g.k, dy / g.k, _stepCm);
      if (result.error == null) g.commit = () => widget.onCorner?.call(hd.s, hd.v, result.dx, result.dy);
      if (result.error == null && result.dx == 0 && result.dy == 0) g.commit = null;
    } else {
      final e = lay.edges[hd.s][hd.e.i];
      final want = (dx * e.nx + dy * e.ny) / g.k;
      final snapped = P.snapWall(base, e, want, _stepCm, 8 / g.k);
      result = P.solveSection(base, hd.s, e.i, hd.t0, hd.t1, snapped.d, _stepCm);
      if (result.error == null) {
        g.commit = result.d == 0 ? null : () => widget.onSection?.call(hd.s, e.i, hd.t0, hd.t1, result.d);
        guide = snapped.guide;
      }
    }
    if (result.error != null) {
      setState(() => _edit = _edit?.block(result.error!));
      return;
    }
    final pv = P.previewRoom(base, result);
    setState(() => _edit = _Edit(pv, handle: hd, guide: guide, d: result.d, dx: result.dx, dy: result.dy, at: Offset(g.x + dx, g.y + dy)));
    widget.onPreview?.call(pv);
  }

  void _move(PointerMoveEvent ev) {
    if (!_pointers.containsKey(ev.pointer)) return;
    _pointers[ev.pointer] = ev.localPosition;
    final g = _drag;
    if (g == null) return;
    if (_pointers.length >= 2) {
      final dist = _spread();
      if (g.pinch > 0 && dist > 0) setState(() => _camera = (zoom: clampD(g.camera.zoom * dist / g.pinch, StageCfg.minZoom, StageCfg.maxZoom), x: g.camera.x, y: g.camera.y));
      return;
    }
    if (g.pinch > 0) return;
    final dx = ev.localPosition.dx - g.p.dx, dy = ev.localPosition.dy - g.p.dy;
    if (!g.moved && math.sqrt(dx * dx + dy * dy) < 3) return;
    g.moved = true;
    if (g.kind == 'rotate') {
      // turn to any whole degree, settling on square angles when close to one
      final a = math.atan2(g.y + dy - g.cy, g.x + dx - g.cx);
      var deg = ((g.rot0 + (a - g.a0) * 180 / math.pi).round() % 360 + 360) % 360;
      final sq = (deg / 90).round() * 90;
      if ((deg - sq).abs() <= 3) deg = sq % 360;
      final result = P.moveItem(widget.room, g.start!.id, rotDeg: deg);
      setState(() {
        if (result != null) {
          g.next = result.main;
          _live = result.stickers;
        }
        _turning = (deg: deg, blocked: result == null);
      });
      return;
    }
    if (g.kind == 'handle' || g.kind == 'wall') return _dragWall(g, dx, dy);
    if (g.kind == 'opening') {
      final res = P.dragOpening(g.room, g.id!, (g.x + dx) / g.k, (g.y + dy) / g.k);
      if (res != null) {
        g.drop = Offset((g.x + dx) / g.k, (g.y + dy) / g.k);
        final lay = P.layoutOf(g.room);
        setState(() => _edit = _Edit(P.previewRoom(g.room, PlanEdit(spaces: res.spaces ?? lay.spaces, openings: res.openings))));
      }
      return;
    }
    final s = g.start;
    if (s == null) {
      setState(() => _camera = (
            zoom: g.camera.zoom,
            x: clampD(g.camera.x + dx, -_size.width, _size.width),
            y: clampD(g.camera.y + dy, -_size.height, _size.height),
          ));
      return;
    }
    final du = dx / g.k, dv = dy / g.k;
    double xCm = s.xCm, yCm = s.yCm, elevCm = s.elevCm;
    if (_isPlan) {
      xCm += du;
      yCm += dv;
    } else {
      switch (widget.wall) {
        case WallFace.north:
          xCm += du;
        case WallFace.south:
          xCm -= du;
        case WallFace.east:
          yCm += du;
        case WallFace.west:
          yCm -= du;
      }
      final z = P.item(s.itemId).zone;
      if (z == PlaceZone.ceiling || z == PlaceZone.wall || z == PlaceZone.decor) elevCm -= dv;
    }
    final result = P.moveItem(widget.room, s.id, xCm: _snap(xCm), yCm: _snap(yCm), elevCm: _isPlan ? elevCm : _snap(elevCm));
    if (result != null) {
      g.next = result.main;
      setState(() => _live = result.stickers);
    }
  }

  void _up(PointerEvent ev) {
    _pointers.remove(ev.pointer);
    if (_pointers.isNotEmpty) return;
    final g = _drag;
    if (g == null) return;
    _drag = null;
    if (g.kind == 'rotate') {
      if (g.moved && g.next != null) widget.onMove?.call(g.next!); // keeps the last angle that fitted
      setState(() {
        _live = null;
        _turning = null;
      });
      return;
    }
    if (g.kind != 'item') {
      if (g.moved && g.kind == 'opening' && g.drop != null) {
        widget.onOpeningDrop?.call(g.id!, g.drop!.dx, g.drop!.dy);
      } else if (g.moved && g.commit != null && g.pinch == 0) {
        g.commit!();
      } else if (!g.moved) {
        final lay = P.layoutOf(widget.room);
        if (g.kind == 'opening') {
          widget.onPlanPick?.call(PlanPick.opening(g.id));
        } else if (g.kind == 'handle' || g.kind == 'wall') {
          final e = lay.edges[g.handle!.s][g.handle!.e.i];
          final a = posAt(e, g.handle!.t0), b = posAt(e, g.handle!.t1);
          widget.onPlanPick?.call(PlanPick.wall(e.dir, e.coord, math.min(a, b), math.max(a, b)));
        } else {
          final at = Pt(g.x / g.k, g.y / g.k);
          final inside = lay.spaces.where((sp) => pointInPoly(at, sp.poly)).firstOrNull;
          widget.onPlanPick?.call(inside == null ? null : PlanPick.space(inside.id));
        }
      }
      setState(() {
        _edit = null;
        _frozen = null;
        _live = null;
      });
      widget.onPreview?.call(null);
      return;
    }
    if (g.next != null && g.pinch == 0) {
      widget.onMove?.call(g.next!);
    } else if (!g.moved) {
      final index = g.hits.indexWhere((b) => b.s.id == widget.curId);
      widget.onPick?.call(g.hits.isEmpty || (g.hits.length == 1 && index == 0) ? null : g.hits[(index + 1) % g.hits.length].s.id);
    }
    setState(() => _live = null);
  }

  void _hoverAt(Offset at) {
    if (_drag != null || !_makerOn) return;
    final x = at.dx - _left, y = at.dy - _top;
    final hit = _handles.where((hd) => (Offset(hd.x, hd.y) - Offset(x, y)).distance <= 11).firstOrNull;
    if (hit?.id != _hover?.id) setState(() => _hover = hit);
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: ColoredBox(
        color: _stageBg,
        child: LayoutBuilder(builder: (context, box) {
          _size = Size(box.maxWidth, box.maxHeight);
          if (_size.width <= 0 || _size.height <= 0) return const SizedBox.shrink();
          return _stage(context);
        }),
      ),
    );
  }

  Widget _stage(BuildContext context) {
    final room = widget.room;
    final isPlan = _isPlan;
    final span = isPlan || widget.wall == WallFace.north || widget.wall == WallFace.south ? room.roomW : room.roomD;
    final height = isPlan ? room.roomD : room.ceilH / 0.85;
    final padding = widget.readOnly ? 8.0 : (_makerOn ? 60.0 : 22.0);
    final padTop = widget.readOnly ? padding : math.max(padding, 46.0); // clear of the Items and zoom buttons
    final fit = math.max(0.001, math.min((_size.width - 2 * padding) / span, (_size.height - padTop - padding) / height) * _camera.zoom);
    final k = _frozen?.k ?? fit;
    final w = span * k, h = height * k;
    final left = _frozen?.left ?? (_size.width - w) / 2 + _camera.x;
    final top = _frozen?.top ?? padTop + (_size.height - padTop - padding - h) / 2 + _camera.y;
    _k = k;
    _left = left;
    _top = top;
    final shown = _edit?.room ?? room;
    final r = _live != null ? shown.copyWith(stickers: _live) : shown;
    final active = isPlan ? null : P.viewerSpace(r, widget.curId, widget.viewSpace);
    final boxes = [for (final s in P.visible(r, widget.mode, widget.wall, widget.topLevel, widget.fullDepth || widget.readOnly, active)) _objectBox(s, r, isPlan, k, h)];
    _boxes = boxes;
    final picked = boxes.where((b) => b.s.id == widget.curId).firstOrNull;
    final makerOn = _makerOn;
    _turnHandle = null;
    if (picked != null && isPlan && !widget.readOnly && !makerOn && !widget.panMode && !picked.s.isLocked) {
      final t = picked.rotate * math.pi / 180, cx = picked.x + picked.w / 2, cy = picked.y + picked.h / 2;
      final hx = picked.iw / 2, hy = picked.ih / 2;
      final c = Offset(cx + hx * math.cos(t) - hy * math.sin(t), cy + hx * math.sin(t) + hy * math.cos(t));
      final out = c - Offset(cx, cy), len = out.distance == 0 ? 1.0 : out.distance;
      _turnHandle = (at: c + out / len * 6, centre: Offset(cx, cy), s: picked.s);
    }
    final th = _turnHandle;
    _handles = makerOn ? _makeHandles(room, k) : const [];
    final hot = _edit?.handle ?? _hover;
    final hotSection = hot == null ? null : (e: hot.e, t0: hot.kind == 'corner' ? 0.0 : hot.t0, t1: hot.kind == 'corner' ? hot.e.len : hot.t1);

    final content = Stack(clipBehavior: Clip.none, children: [
      if (isPlan)
        Positioned.fill(
          child: CustomPaint(
            painter: _PlanPaint(
              planner: P,
              room: shown,
              studio: widget.studio,
              k: k,
              wall: _wall,
              grid: !widget.readOnly && widget.showGrid,
              unit: widget.unit,
              maker: makerOn,
              pick: widget.pick,
              hover: hotSection,
              guide: _edit?.guide,
              guideDir: _edit?.handle?.e.dir,
            ),
          ),
        )
      else ...[
        Positioned(left: -3, top: -3, width: w + 6, height: h + 6, child: const DecoratedBox(decoration: BoxDecoration(border: Border.fromBorderSide(BorderSide(color: _ink, width: 3))))),
        Positioned.fill(child: ClipRect(child: CustomPaint(painter: _ElevPaint(planner: P, room: shown, studio: widget.studio, wall: _wall, h: h, k: k, active: active)))),
      ],
      for (final b in boxes) ..._item(b, isPlan, makerOn),
      Positioned.fill(
        child: CustomPaint(
          painter: _OverPaint(
            view: this,
            picked: picked != null && !widget.readOnly && !makerOn ? picked : null,
            room: r,
            isPlan: isPlan,
            w: w,
            h: h,
            k: k,
            active: active,
            maker: makerOn,
            shown: shown,
            handles: makerOn ? (_edit?.handle != null ? _makeHandles(shown, k) : _handles) : const [],
            hot: hot,
            edit: _edit,
          ),
        ),
      ),
      if (th != null)
        Positioned(
          left: th.at.dx - 13,
          top: th.at.dy - 13,
          width: 26,
          height: 26,
          child: Container(
            decoration: BoxDecoration(
              color: _turning != null ? PalCfg.accent : Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: PalCfg.accent, width: 2),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))],
            ),
            child: Icon(Icons.rotate_right, size: 16, color: _turning != null ? Colors.white : PalCfg.accent),
          ),
        ),
      if (th != null && _turning != null)
        Positioned(
          left: th.at.dx + 16,
          top: th.at.dy - 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: _turning!.blocked ? PalCfg.warn : PalCfg.accent, borderRadius: BorderRadius.circular(8)),
            child: Text(_turning!.blocked ? 'No room · ${_turning!.deg}°' : '${_turning!.deg}°', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
    ]);

    final placed = Stack(children: [
      Positioned(left: left, top: top, width: w, height: h, child: IgnorePointer(child: content)),
    ]);
    if (widget.readOnly) return placed;

    return Stack(children: [
      Positioned.fill(
        child: MouseRegion(
          cursor: _hover != null ? SystemMouseCursors.grab : MouseCursor.defer,
          onHover: (e) => _hoverAt(e.localPosition),
          onExit: (_) {
            if (_hover != null) setState(() => _hover = null);
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver.register(e, (_) => _zoomBy(e.scrollDelta.dy > 0 ? 0.91 : 1.1));
              }
            },
            onPointerPanZoomUpdate: (e) {
              if (e.scale != 1) setState(() => _camera = (zoom: clampD(_camera.zoom * (1 + (e.scale - 1) * 0.08), StageCfg.minZoom, StageCfg.maxZoom), x: _camera.x, y: _camera.y));
            },
            child: placed,
          ),
        ),
      ),
      _hud(room.stickers.length, boxes.length),
    ]);
  }

  List<Widget> _item(_Box b, bool isPlan, bool makerOn) {
    final active = b.s.id == widget.curId && !makerOn;
    final iw = isPlan ? b.iw : b.w, ih = isPlan ? b.ih : b.h;
    final opacity = makerOn ? 0.55 : (!widget.readOnly && !active && b.far ? 0.58 : 1.0);
    Widget art = Transform.rotate(angle: b.rotate * math.pi / 180, child: Transform.flip(flipX: b.flip, child: Art(item: b.i, variant: b.variant)));
    final body = Stack(clipBehavior: Clip.none, children: [
      Positioned(left: (b.w - iw) / 2, top: (b.h - ih) / 2, width: iw, height: ih, child: art),
      if (active)
        Positioned(
          left: (b.w - iw) / 2,
          top: (b.h - ih) / 2,
          width: iw,
          height: ih,
          child: Transform.rotate(
            angle: b.rotate * math.pi / 180,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x142D6A4F),
                border: Border.all(color: b.s.isLocked ? PalCfg.locked : PalCfg.accent, width: 2),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      if (b.s.isLocked)
        Positioned(
          right: -3,
          top: -3,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(color: PalCfg.locked, shape: BoxShape.circle),
            child: const Icon(Icons.lock, size: 9, color: Colors.white),
          ),
        ),
      if (isPlan && !widget.readOnly && b.i.zone != PlaceZone.rug && b.s.elevCm > 0)
        Positioned(
          left: 2,
          bottom: 2,
          child: Container(
            color: const Color(0xDDFFFFFF),
            child: Text('↑${UnitCfg.fmtGap(b.s.elevCm, widget.unit)}', style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w700, color: _blue)),
          ),
        ),
    ]);
    return [
      if (!isPlan && b.i.zone == PlaceZone.ceiling)
        Positioned(
          left: b.x + b.w / 2,
          top: 0,
          width: 1.5,
          height: math.max(1, b.y + b.h * 0.1),
          child: Opacity(opacity: opacity, child: const ColoredBox(color: Color(0xFF444444))),
        ),
      Positioned(left: b.x, top: b.y, width: b.w, height: b.h, child: opacity == 1 ? body : Opacity(opacity: opacity, child: body)),
    ];
  }

  Widget _hud(int total, int shown) {
    final hidden = _isPlan ? 0 : total - shown;
    return Positioned(
      left: 8,
      right: 8,
      top: 8,
      child: Row(children: [
        if (widget.onLayers != null) _hudBtn('Items ($total)', widget.onLayers!),
        if (hidden > 0) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xDDFFFFFF), borderRadius: BorderRadius.circular(8)),
            child: Text('$hidden behind cut', style: const TextStyle(fontSize: 10, color: PalCfg.ink)),
          ),
        ],
        const Spacer(),
        _hudBtn('-', () => _zoomBy(0.85), tip: 'Zoom out'),
        const SizedBox(width: 3),
        _hudBtn('Fit', () => setState(() => _camera = _identity)),
        const SizedBox(width: 3),
        _hudBtn('+', () => _zoomBy(1.18), tip: 'Zoom in'),
      ]),
    );
  }

  Widget _hudBtn(String label, VoidCallback onTap, {String? tip}) {
    final btn = Material(
      color: const Color(0xE6FFFFFF),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: PalCfg.border)),
          child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PalCfg.ink)),
        ),
      ),
    );
    return tip == null ? btn : Tooltip(message: tip, child: btn);
  }
}

// ---------------------------------------------------------------------------
// Drawing helpers
void _text(Canvas c, String text, Offset center, {double size = 10, Color color = PalCfg.ink, Color? bg, Color? border, double radius = 3, double padX = 3, double padY = 0, FontWeight weight = FontWeight.w700}) {
  final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: size, fontWeight: weight, color: color)), textDirection: TextDirection.ltr)..layout();
  if (bg != null) {
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: center, width: tp.width + 2 * padX, height: tp.height + 2 * padY), Radius.circular(radius));
    c.drawRRect(r, Paint()..color = bg);
    if (border != null) {
      c.drawRRect(r, Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1);
    }
  }
  tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
}

Rect _bandRect(Edge e, double lo, double hi, double k, [double pad = 0, bool? capLo, bool? capHi]) {
  final startAtLo = (e.dir == 'h' ? e.ux : e.uy) > 0;
  final loConvex = startAtLo ? e.startConvex : e.endConvex, hiConvex = startAtLo ? e.endConvex : e.startConvex;
  // A whole wall piece says itself which ends turn an outside corner (see Planner.wallPieces).
  final extLo = (capLo ?? (lo <= e.lo + kEps && loConvex)) ? kWall : 0.0,
      extHi = (capHi ?? (hi >= e.hi - kEps && hiConvex)) ? kWall : 0.0;
  if (e.dir == 'h') {
    final y = e.ny < 0 ? e.coord * k - kWall : e.coord * k;
    return Rect.fromLTWH(lo * k - extLo - pad, y - pad, (hi - lo) * k + extLo + extHi + 2 * pad, kWall + 2 * pad);
  }
  final x = e.nx < 0 ? e.coord * k - kWall : e.coord * k;
  return Rect.fromLTWH(x - pad, lo * k - extLo - pad, kWall + 2 * pad, (hi - lo) * k + extLo + extHi + 2 * pad);
}

class _PlanPaint extends CustomPainter {
  final Planner planner;
  final RoomData room;
  final StudioRef studio;
  final double k;
  final String wall;
  final bool grid, maker;
  final UnitKind unit;
  final PlanPick? pick;
  final ({Edge e, double t0, double t1})? hover;
  final double? guide;
  final String? guideDir;
  _PlanPaint({
    required this.planner,
    required this.room,
    required this.studio,
    required this.k,
    required this.wall,
    required this.grid,
    required this.unit,
    required this.maker,
    required this.pick,
    required this.hover,
    required this.guide,
    required this.guideDir,
  });

  @override
  void paint(Canvas c, Size size) {
    final lay = planner.layoutOf(room), pieces = planner.wallPieces(room);
    int tint(int shift) => (((studio.floorHex >> shift) & 255) * 0.28 + 255 * 0.72).round();
    final floor = Color.fromARGB(255, tint(16), tint(8), tint(0));
    final fill = Paint()..color = floor;
    for (final rs in lay.rects) {
      for (final r in rs) {
        c.drawRect(Rect.fromLTWH(r[0] * k - 0.5, r[1] * k - 0.5, (r[2] - r[0]) * k + 1, (r[3] - r[1]) * k + 1), fill);
      }
    }
    if (grid) {
      final step = unit == UnitKind.metric ? 50.0 : 30.48, every = unit == UnitKind.metric ? 2 : 3;
      final major = Paint()..color = const Color(0x2A000000), minor = Paint()..color = const Color(0x14000000);
      for (final rs in lay.rects) {
        for (final r in rs) {
          for (int n = (r[0] / step).floor() + 1; n * step < r[2] - kEps; n++) {
            c.drawRect(Rect.fromLTWH(n * step * k, r[1] * k, 1, (r[3] - r[1]) * k), n % every == 0 ? major : minor);
          }
          for (int n = (r[1] / step).floor() + 1; n * step < r[3] - kEps; n++) {
            c.drawRect(Rect.fromLTWH(r[0] * k, n * step * k, (r[2] - r[0]) * k, 1), n % every == 0 ? major : minor);
          }
        }
      }
    }
    for (final p in pieces) {
      c.drawRect(_bandRect(p.e, p.lo, p.hi, k, 0, p.capLo, p.capHi), Paint()..color = p.e.wall == wall && !maker ? PalCfg.accent : _ink);
    }
    final pk = pick;
    if (maker && pk != null && pk.kind == 'wall') {
      for (final p in pieces) {
        final e = p.e;
        final same = e.dir == pk.dir && (e.coord - pk.coord).abs() < 1.5 && pk.c0 >= e.lo - 1.5 && pk.c1 <= e.hi + 1.5;
        if (same && p.lo - 1.5 <= pk.c1 && p.hi + 1.5 >= pk.c0) {
          c.drawRect(_bandRect(e, math.max(p.lo, pk.c0), math.min(p.hi, pk.c1), k, 1), Paint()..color = const Color(0xAA1D4ED8));
        }
      }
    }
    if (maker && pk != null && pk.kind == 'space') {
      for (int si = 0; si < lay.spaces.length; si++) {
        if (lay.spaces[si].id != pk.id) continue;
        for (final r in lay.rects[si]) {
          c.drawRect(Rect.fromLTWH(r[0] * k, r[1] * k, (r[2] - r[0]) * k, (r[3] - r[1]) * k), Paint()..color = const Color(0x1C2D6A4F));
        }
      }
    }
    final hv = hover;
    if (hv != null) {
      final a = posAt(hv.e, hv.t0), b = posAt(hv.e, hv.t1);
      c.drawRect(_bandRect(hv.e, math.min(a, b), math.max(a, b), k, 1), Paint()..color = _blue);
    }
    for (final o in lay.openings) {
      _opening(c, o, maker && pk != null && pk.kind == 'opening' && pk.id == o.id);
    }
    final b = bboxOf(lay.polys);
    if (maker) {
      final spanW = b[2] - b[0], spanD = b[3] - b[1];
      for (final p in pieces) {
        if ((p.hi - p.lo) * k < 46) continue;
        if ((p.hi - p.lo - (p.e.dir == 'h' ? spanW : spanD)).abs() <= 0.5) continue;
        final e = p.e, mid = (p.lo + p.hi) / 2;
        final x = e.dir == 'h' ? mid * k : e.coord * k + e.nx * (kWall + 12);
        final y = e.dir == 'h' ? e.coord * k + e.ny * (kWall + 12) : mid * k;
        _text(c, UnitCfg.fmtGap(p.hi - p.lo, unit), Offset(x, y), size: 9, color: PalCfg.muted, bg: const Color(0xF0FFFFFF));
      }
    }
    final g = guide;
    if (g != null) {
      final paint = Paint()..color = const Color(0x881D4ED8);
      if (guideDir == 'v') {
        c.drawRect(Rect.fromLTWH(g * k - 0.5, b[1] * k - 24, 1, (b[3] - b[1]) * k + 48), paint);
      } else {
        c.drawRect(Rect.fromLTWH(b[0] * k - 24, g * k - 0.5, (b[2] - b[0]) * k + 48, 1), paint);
      }
    }
    final labels = {
      'N': Offset((b[0] + b[2]) / 2 * k, b[1] * k - 13),
      'E': Offset(b[2] * k + 13, (b[1] + b[3]) / 2 * k),
      'S': Offset((b[0] + b[2]) / 2 * k, b[3] * k + 13),
      'W': Offset(b[0] * k - 13, (b[1] + b[3]) / 2 * k),
    };
    labels.forEach((l, at) => _text(c, l, at, size: 10, color: l == wall && !maker ? PalCfg.accent : PalCfg.muted));
  }

  void _opening(Canvas c, Opening o, bool selected) {
    final piece = planner.wallPieces(room).where((p) => p.e.dir == o.dir && (p.e.coord - o.line).abs() < 1.5 && o.along >= p.lo - 1.5 && o.along <= p.hi + 1.5).firstOrNull;
    final e = piece?.e ?? wallOf(planner.layoutOf(room).polys, o)?.e;
    if (e == null) return;
    final h = o.dir == 'h';
    final line = e.coord * k + (h ? e.ny : e.nx) * kWall / 2, along = o.along * k;
    final len = o.w * k;
    Rect at(double al, double ac, double w, double t) => h ? Rect.fromLTWH(al, ac, w, t) : Rect.fromLTWH(ac, al, t, w);
    final a0 = along - len / 2, c0 = line - kWall / 2 - 1;
    final tone = selected ? PalCfg.accent : _ink;
    if (o.kind == 'window') {
      final rim = selected ? PalCfg.accent : const Color(0xFF5B8DC9);
      final glass = at(a0, c0, len, kWall + 2);
      c.drawRect(glass, Paint()..color = const Color(0xFFD8E9F8));
      c.drawRect(glass.deflate(0.5), Paint()
        ..color = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1);
      c.drawRect(at(a0, c0 + (kWall + 2) / 2, len, 1), Paint()..color = rim);
    } else {
      c.drawRect(at(a0, c0, len, kWall + 2), Paint()..color = _stageBg);
      if (o.kind == 'opening') {
        c.drawRect(at(a0 - 1, c0, 2, kWall + 2), Paint()..color = tone);
        c.drawRect(at(a0 + len - 1, c0, 2, kWall + 2), Paint()..color = tone);
      } else {
        final side = (o.swing == 'out' ? 1.0 : -1.0) * (h ? e.ny : e.nx); // swing direction on the cross axis
        final lead = o.hinge == 'end' ? -1.0 : 1.0; // from the hinge towards the latch
        final hinge = o.hinge == 'end' ? a0 + len : a0;
        Offset pt(double al, double ac) => h ? Offset(al, ac) : Offset(ac, al);
        final centre = pt(hinge, line);
        final toLatch = pt(hinge + lead * len, line) - centre, toLeaf = pt(hinge, line + side * len) - centre;
        final a1 = math.atan2(toLatch.dy, toLatch.dx);
        var sweep = math.atan2(toLeaf.dy, toLeaf.dx) - a1;
        while (sweep > math.pi) {
          sweep -= 2 * math.pi;
        }
        while (sweep < -math.pi) {
          sweep += 2 * math.pi;
        }
        c.drawArc(Rect.fromCircle(center: centre, radius: len), a1, sweep, false, Paint()
          ..color = selected ? PalCfg.accent : const Color(0xFF6B7280)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
        c.drawLine(centre, centre + toLeaf, Paint()
          ..color = tone
          ..strokeWidth = 2);
      }
    }
    if (selected) {
      c.drawRRect(RRect.fromRectAndRadius(at(a0 - 3, c0 - 3, len + 6, kWall + 8), const Radius.circular(4)), Paint()
        ..color = PalCfg.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

// Wall views are drawn from the same walls, doors and windows as the plan.
class _ElevPaint extends CustomPainter {
  final Planner planner;
  final RoomData room;
  final StudioRef studio;
  final String wall;
  final double h, k;
  final int? active;
  _ElevPaint({required this.planner, required this.room, required this.studio, required this.wall, required this.h, required this.k, required this.active});

  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFDEDBD3));
    c.drawRect(Rect.fromLTWH(0, h * 0.85, w, h * 0.15 + 4), Paint()..color = shade(studio.floorHex, 0.04));
    for (final f in [0.88, 0.92, 0.96]) {
      c.drawRect(Rect.fromLTWH(0, h * f, w, 1), Paint()..color = const Color(0x18000000));
    }
    final faces = planner.wallFaces(room, wall, active);
    final maxDepth = wall == 'N' || wall == 'S' ? room.roomD : room.roomW;
    for (int i = 0; i < faces.length; i++) {
      final f = faces[i];
      final base = h * (0.85 + 0.12 * clampD(f.depth / maxDepth, 0, 1)), top = base - room.ceilH * k;
      final left = f.u0 * k, width = (f.u1 - f.u0) * k, tall = base - top;
      c.drawRect(Rect.fromLTWH(left, top, width, tall), Paint()..color = shade(studio.wallHex, -0.025 * math.min(i, 4)));
      c.drawRect(Rect.fromLTWH(left, top, width, math.max(6, tall * 0.05)), Paint()..color = const Color(0x08000000));
      c.drawRect(Rect.fromLTWH(left, top, 1, tall), Paint()..color = const Color(0x1C000000));
      c.drawRect(Rect.fromLTWH(left + width - 1, top, 1, tall), Paint()..color = const Color(0x1C000000));
      final skirt = math.max(5.0, room.ceilH * k * 0.03);
      c.drawRect(Rect.fromLTWH(left, base - skirt, width, skirt), Paint()..color = const Color(0xFFFDFBF7));
      for (final hit in planner.faceOpenings(room, f, wall)) {
        final o = hit.o;
        final ow = o.w * k, oh = o.h * k, ox = hit.u * k - ow / 2, oy = base - o.sill * k - oh;
        if (o.kind == 'window') {
          final pad = math.max(2.0, ow * 0.045);
          c.drawRect(Rect.fromLTWH(ox, oy, ow, oh), Paint()..color = Colors.white);
          final gw = ow - 2 * pad, gh = oh - 2 * pad;
          c.drawRect(Rect.fromLTWH(ox + pad, oy + pad, gw, gh), Paint()..color = const Color(0xFFD9EAF8));
          c.drawRect(Rect.fromLTWH(ox + pad + gw / 2 - pad / 2, oy + pad, pad, gh), Paint()..color = Colors.white);
          c.drawRect(Rect.fromLTWH(ox + pad, oy + pad + gh / 2 - pad / 2, gw, pad), Paint()..color = Colors.white);
        } else if (o.kind == 'door') {
          final bw = math.max(2.0, ow * 0.04);
          c.drawRect(Rect.fromLTWH(ox, oy, ow, oh), Paint()..color = const Color(0xFFFDFBF7));
          c.drawRect(Rect.fromLTWH(ox + bw, oy + bw, ow - 2 * bw, oh - 2 * bw), Paint()..color = const Color(0xFFA47A52));
          final knob = math.max(4.0, ow * 0.06);
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(ox + bw + ow * 0.7, oy + bw + oh * 0.5, knob, knob), const Radius.circular(4)), Paint()..color = const Color(0xFFD9C9A8));
        } else {
          c.drawRect(Rect.fromLTWH(ox, oy, ow, oh), Paint()..color = shade(studio.wallHex, -0.2));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

// Rulers for the selected piece, and the Floor Plan Maker's measurements and control points.
class _OverPaint extends CustomPainter {
  final _RoomViewState view;
  final _Box? picked;
  final RoomData room, shown;
  final bool isPlan, maker;
  final double w, h, k;
  final int? active;
  final List<_Handle> handles;
  final _Handle? hot;
  final _Edit? edit;
  _OverPaint({
    required this.view,
    required this.picked,
    required this.room,
    required this.isPlan,
    required this.w,
    required this.h,
    required this.k,
    required this.active,
    required this.maker,
    required this.shown,
    required this.handles,
    required this.hot,
    required this.edit,
  });

  UnitKind get unit => view.widget.unit;

  @override
  void paint(Canvas c, Size size) {
    final b = picked;
    if (b != null) _rulers(c, b);
    if (!maker) return;
    final bb = bboxOf(view.P.layoutOf(shown).polys);
    final dims = [
      // overall size, set out past the per-wall lengths so the two never overlap
      (x: bb[0] * k, y: bb[1] * k - 44, w: (bb[2] - bb[0]) * k, h: 1.0, cm: bb[2] - bb[0], flat: true),
      (x: bb[0] * k - 66, y: bb[1] * k, w: 1.0, h: (bb[3] - bb[1]) * k, cm: bb[3] - bb[1], flat: false),
    ];
    for (final d in dims) {
      c.drawRect(Rect.fromLTWH(d.x, d.y, d.w, d.h), Paint()..color = const Color(0xFF6B7280));
      _text(c, UnitCfg.fmtGap(d.cm, unit), d.flat ? Offset(d.x + d.w / 2, d.y) : Offset(d.x, d.y + d.h / 2),
          bg: Colors.white, border: PalCfg.border, radius: 8, padX: 6, padY: 1);
    }
    for (final hd in handles) {
      final eh = edit?.handle;
      final on = hot?.id == hd.id || (eh != null && eh.kind == hd.kind && eh.s == hd.s && eh.id == hd.id);
      final r = Rect.fromCenter(center: Offset(hd.x, hd.y), width: 14, height: 14);
      final rr = RRect.fromRectAndRadius(r, Radius.circular(hd.kind == 'corner' ? 3 : 7));
      c.drawRRect(rr, Paint()..color = on ? _blue : Colors.white);
      c.drawRRect(rr.deflate(1), Paint()
        ..color = on ? _blue : _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
    }
    final e = edit;
    if (e != null && e.at != null && e.handle != null) {
      final text = e.blocked != null
          ? 'Blocked'
          : e.handle!.kind == 'corner'
              ? '${UnitCfg.fmtGap(e.dx.abs(), unit)} × ${UnitCfg.fmtGap(e.dy.abs(), unit)}'
              : '${e.d >= 0 ? '+' : '−'}${UnitCfg.fmtGap(e.d.abs(), unit)}';
      final tp = TextPainter(text: TextSpan(text: text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      final box = Rect.fromLTWH(e.at!.dx + 14, e.at!.dy - 34, tp.width + 16, tp.height + 6);
      c.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(8)), Paint()..color = e.blocked != null ? PalCfg.warn : _blue);
      tp.paint(c, box.topLeft + const Offset(8, 3));
    }
  }

  void _rulers(Canvas c, _Box b) {
    final list = <({double x, double y, double endX, double endY, double cm, Color color})>[];
    void add(double x, double y, double endX, double endY, double cm, [bool near = false]) {
      if (cm <= (near ? 0.99 : 2)) return;
      list.add((x: x, y: y, endX: endX, endY: endY, cm: cm, color: near ? PalCfg.accent : _blue));
    }

    final P = view.P;
    final polys = P.layoutOf(room).polys;
    final cx = b.x + b.w / 2, cy = b.y + b.h / 2, right = b.x + b.w, bottom = b.y + b.h;
    if (isPlan) {
      ({double gap, double at})? side(String dir, double x, double y) => rayToWall(polys, x / k, y / k, dir);
      final left = side('left', b.x, cy), east = side('right', right, cy), north = side('up', cx, b.y), south = side('down', cx, bottom);
      if (left != null) add(left.at * k, cy, b.x, cy, left.gap);
      if (east != null) add(right, cy, east.at * k, cy, east.gap);
      if (north != null) add(cx, north.at * k, cx, b.y, north.gap);
      if (south != null) add(cx, bottom, cx, south.at * k, south.gap);
      if (b.i.zone != PlaceZone.rug) {
        final nearest = <String, ({double start, double end, double across, double dist})>{};
        void record(String side, double start, double end, double across) {
          final dist = end - start;
          final n = nearest[side];
          if (dist >= k && (n == null || dist < n.dist)) nearest[side] = (start: start, end: end, across: across, dist: dist);
        }

        for (final s in room.stickers) {
          if (s.id == b.s.id || P.item(s.itemId).zone == PlaceZone.rug) continue;
          final q = view._objectBox(s, room, true, k, h);
          if (q.y + q.h > b.y && q.y < bottom) {
            final at = (math.max(b.y, q.y) + math.min(bottom, q.y + q.h)) / 2;
            record('left', q.x + q.w, b.x, at);
            record('right', right, q.x, at);
          }
          if (q.x + q.w > b.x && q.x < right) {
            final at = (math.max(q.x, b.x) + math.min(right, q.x + q.w)) / 2;
            record('top', q.y + q.h, b.y, at);
            record('bottom', bottom, q.y, at);
          }
        }
        nearest.forEach((side, n) {
          if (side == 'left' || side == 'right') {
            final y = (n.across - cy).abs() < 12 ? cy + 11 : n.across;
            add(n.start, y, n.end, y, n.dist / k, true);
          } else {
            final x = (n.across - cx).abs() < 18 ? cx + 18 : n.across;
            add(x, n.start, x, n.end, n.dist / k, true);
          }
        });
      }
    } else {
      final behind = P.wallFaces(room, wallLetter(view.widget.wall), active).where((f) => f.u0 * k <= cx + 1 && f.u1 * k >= cx - 1 && f.depth <= b.depth + 1).lastOrNull;
      final lo = behind != null ? behind.u0 * k : 0.0, hi = behind != null ? behind.u1 * k : w;
      add(lo, cy, b.x, cy, (b.x - lo) / k);
      add(right, cy, hi, cy, (hi - right) / k);
      add(cx, bottom, cx, b.floor, b.s.elevCm);
    }
    for (final l in list) {
      c.drawRect(Rect.fromLTWH(l.x, l.y, math.max(1, l.endX - l.x), math.max(1, l.endY - l.y)), Paint()..color = l.color);
      _text(c, UnitCfg.fmtGap(l.cm, unit), Offset((l.x + l.endX) / 2, (l.y + l.endY) / 2), color: l.color, bg: const Color(0xF0FFFFFF), padX: 2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
