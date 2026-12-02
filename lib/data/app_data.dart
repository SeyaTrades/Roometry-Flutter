import 'dart:math' as math;

import '../plan/geometry.dart';

enum RoomKind { blank, living, bedroom, kitchen, dining } // studio preset archetypes
enum PlaceZone { rug, floor, wall, decor, ceiling } // governs default elevation & z-ordering
enum ViewFace { front, side, back } // available drawn elevation sprites
enum StageMode { plan, wall } // top-down CAD blueprint vs orthographic wall elevation
enum WallFace { north, east, south, west } // compass wall target for elevation camera
enum UnitKind { metric, imperial } // display & snap system (storage always stays cm)
enum SwitchRule { ask, loadLast, keepItems, blank } // behavior when changing studio type

class StudioRef { // room template preset & default condo shell size in cm
  final String id;
  final String name;
  final RoomKind kind;
  final int wallHex;
  final int floorHex;
  final double defW; // default width west->east
  final double defD; // default depth north->south
  final double defH; // default ceiling height

  const StudioRef({
    required this.id,
    required this.name,
    required this.kind,
    required this.wallHex,
    required this.floorHex,
    this.defW = 400,
    this.defD = 400,
    this.defH = 260,
  });

  static int _hex(String h) => int.parse('FF${h.replaceFirst('#', '')}', radix: 16);

  factory StudioRef.fromCatalog(Map<String, dynamic> m) => StudioRef(
        id: m['id'] as String,
        name: m['name'] as String,
        kind: RoomKind.values.firstWhere((k) => k.name == m['kind'] || (k == RoomKind.bedroom && m['kind'] == 'bedroom'), orElse: () => RoomKind.blank),
        wallHex: _hex(m['wall'] as String),
        floorHex: _hex(m['floor'] as String),
        defW: (m['roomW'] as num).toDouble(),
        defD: (m['roomD'] as num).toDouble(),
        defH: (m['ceilH'] as num).toDouble(),
      );
}

class StoreRef { // single merchant price entry & external link
  final String id;
  final String store;
  final double regPrice;
  final double? salePrice;
  final String? promoTag;
  final String url;

  const StoreRef({
    required this.id,
    required this.store,
    required this.regPrice,
    this.salePrice,
    this.promoTag,
    required this.url,
  });

  double get bestPrice => salePrice ?? regPrice;

  factory StoreRef.fromCatalog(Map<String, dynamic> m) => StoreRef(
        id: m['id'] as String,
        store: m['store'] as String,
        regPrice: (m['regPrice'] as num).toDouble(),
        salePrice: (m['salePrice'] as num?)?.toDouble(),
        promoTag: m['promoTag'] as String?,
        url: m['url'] as String,
      );
}

class ItemData { // catalog furniture spec driving both Top Plan & NESW Elevation
  final String id;
  final String name;
  final String cat;
  final List<RoomKind> rooms;
  final List<String> styles;
  final PlaceZone zone;
  final String shapeKey;
  final List<ViewFace> views;
  final double wCm; // width when facing south (rotDeg = 0)
  final double dCm; // front-to-back depth when facing south (rotDeg = 0)
  final double hCm; // vertical height
  final double defElev; // default bottom clearance off floor in cm
  final bool canFlip;
  final List<StoreRef> listings;

  const ItemData({
    required this.id,
    required this.name,
    required this.cat,
    required this.rooms,
    required this.styles,
    required this.zone,
    required this.shapeKey,
    required this.views,
    required this.wCm,
    required this.dCm,
    required this.hCm,
    this.defElev = 0,
    required this.canFlip,
    required this.listings,
  });

  double get minPrice {
    if (listings.isEmpty) return 0;
    return listings.map((e) => e.bestPrice).reduce((a, b) => a < b ? a : b);
  }

  factory ItemData.fromCatalog(Map<String, dynamic> m) => ItemData(
        id: m['id'] as String,
        name: m['name'] as String,
        cat: m['cat'] as String,
        rooms: [for (final r in m['rooms'] as List) RoomKind.values.firstWhere((k) => k.name == r, orElse: () => RoomKind.blank)],
        styles: [for (final s in m['styles'] as List) s as String],
        zone: PlaceZone.values.firstWhere((z) => z.name == m['zone']),
        shapeKey: m['shapeKey'] as String,
        views: [for (final v in m['views'] as List) ViewFace.values.firstWhere((f) => f.name == v)],
        wCm: (m['wCm'] as num).toDouble(),
        dCm: (m['dCm'] as num).toDouble(),
        hCm: (m['hCm'] as num).toDouble(),
        defElev: (m['defElev'] as num?)?.toDouble() ?? 0,
        canFlip: (m['canFlip'] as bool?) ?? false,
        listings: [for (final l in m['listings'] as List) StoreRef.fromCatalog(Map<String, dynamic>.from(l as Map))],
      );

  // The box a piece takes on the floor, at any angle.
  double planW(int rotDeg) => rotDeg % 180 == 0 ? wCm : (rotDeg % 90 == 0 ? dCm : wCm * math.cos(rotDeg * math.pi / 180).abs() + dCm * math.sin(rotDeg * math.pi / 180).abs());

  double planD(int rotDeg) => rotDeg % 180 == 0 ? dCm : (rotDeg % 90 == 0 ? wCm : wCm * math.sin(rotDeg * math.pi / 180).abs() + dCm * math.cos(rotDeg * math.pi / 180).abs());

  int get spawnZ { // tie-breaker layer within identical depth planes
    switch (zone) {
      case PlaceZone.rug:
        return 0;
      case PlaceZone.wall:
        return 5;
      case PlaceZone.floor:
        return 10;
      case PlaceZone.ceiling:
        return 18;
      case PlaceZone.decor:
        return 20;
    }
  }
}

class StickerData { // single placed item stored in canonical room-space cm
  final String id;
  final String itemId;
  final double xCm; // west->east center in cm
  final double yCm; // north->south center in cm
  final double elevCm; // bottom height above floor in cm
  final int rotDeg; // 0=south, 90=west, 180=north, 270=east
  final bool flipX;
  final bool isLocked; // locks drag/delete & passes pointer through to pan view
  final int zIdx;
  final String? onId; // the piece this one is stacked on, if any

  const StickerData({
    required this.id,
    required this.itemId,
    required this.xCm,
    required this.yCm,
    this.elevCm = 0,
    this.rotDeg = 0,
    this.flipX = false,
    this.isLocked = false,
    this.zIdx = 10,
    this.onId,
  });

  StickerData copyWith({
    String? id,
    String? itemId,
    double? xCm,
    double? yCm,
    double? elevCm,
    int? rotDeg,
    bool? flipX,
    bool? isLocked,
    int? zIdx,
    String? onId,
    bool clearOn = false,
  }) {
    return StickerData(
      id: id ?? this.id,
      itemId: itemId ?? this.itemId,
      xCm: xCm ?? this.xCm,
      yCm: yCm ?? this.yCm,
      elevCm: elevCm ?? this.elevCm,
      rotDeg: rotDeg ?? this.rotDeg,
      flipX: flipX ?? this.flipX,
      isLocked: isLocked ?? this.isLocked,
      zIdx: zIdx ?? this.zIdx,
      onId: clearOn ? null : (onId ?? this.onId),
    );
  }

  factory StickerData.fromCatalog(Map<String, dynamic> m) => StickerData(
        id: m['id'] as String,
        itemId: m['itemId'] as String,
        xCm: (m['xCm'] as num).toDouble(),
        yCm: (m['yCm'] as num).toDouble(),
        elevCm: (m['elevCm'] as num?)?.toDouble() ?? 0,
        rotDeg: (m['rotDeg'] as num?)?.toInt() ?? 0,
        flipX: (m['flipX'] as bool?) ?? false,
        isLocked: (m['isLocked'] as bool?) ?? false,
        zIdx: (m['zIdx'] as num?)?.toInt() ?? 10,
        onId: m['onId'] as String?,
      );

  Map<String, dynamic> toMap() { // snake_case keys match future table columns firebase/supabase idk not sure
    return {
      'id': id,
      'item_id': itemId,
      'x_cm': xCm,
      'y_cm': yCm,
      'elev_cm': elevCm,
      'rot_deg': rotDeg,
      'flip_x': flipX,
      'is_locked': isLocked,
      'z_index': zIdx,
      'on_id': onId,
    };
  }

  factory StickerData.fromMap(Map<String, dynamic> m) {
    return StickerData(
      id: m['id'] as String,
      itemId: m['item_id'] as String,
      xCm: (m['x_cm'] as num).toDouble(), // num cast avoids web js int/double mismatch
      yCm: (m['y_cm'] as num).toDouble(),
      elevCm: (m['elev_cm'] as num?)?.toDouble() ?? 0,
      rotDeg: (m['rot_deg'] as num?)?.toInt() ?? 0,
      flipX: (m['flip_x'] as bool?) ?? false,
      isLocked: (m['is_locked'] as bool?) ?? false,
      zIdx: (m['z_index'] as num?)?.toInt() ?? 10,
      onId: m['on_id'] as String?,
    );
  }
}

class SpaceData { // one room shape inside the floor plan (main room or an attached space)
  final String id;
  final String name;
  final Poly poly;

  const SpaceData({required this.id, required this.name, required this.poly});

  SpaceData withPoly(Poly p) => SpaceData(id: id, name: name, poly: p);

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'poly': [for (final p in poly) p.toList()],
      };

  factory SpaceData.fromMap(Map<String, dynamic> m) => SpaceData(
        id: m['id'] as String,
        name: m['name'] as String,
        poly: [for (final p in m['poly'] as List) Pt(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())],
      );
}

class WallProj { // projects 3D cm item coordinates onto N, E, S, or W wall plane
  final double spanCm; // total horizontal width of viewed wall
  final double uCm; // horizontal center position left->right on viewed wall
  final double visW; // apparent horizontal width along viewed wall
  final double visH; // vertical height
  final double elevCm; // bottom height above floor
  final double depthCm; // perpendicular distance from viewed wall (drives depth filter & sort)
  final ViewFace face;
  final bool flipX;

  const WallProj({
    required this.spanCm,
    required this.uCm,
    required this.visW,
    required this.visH,
    required this.elevCm,
    required this.depthCm,
    required this.face,
    required this.flipX,
  });

  static WallProj of(StickerData s, ItemData item, RoomData room, WallFace wall) {
    final wallDeg = wall.index * 90; // north=0, east=90, south=180, west=270
    final exact = ((s.rotDeg % 360) - wallDeg + 360) % 360; // item angle toward camera
    final rel = ((exact / 90).round() * 90) % 360; // ...the nearest side of the art to show
    final t = exact * math.pi / 180;

    late final double span;
    late final double u;
    late final double depth;
    switch (wall) {
      case WallFace.north:
        span = room.roomW;
        u = s.xCm;
        depth = s.yCm;
      case WallFace.east:
        span = room.roomD;
        u = s.yCm;
        depth = room.roomW - s.xCm;
      case WallFace.south:
        span = room.roomW;
        u = room.roomW - s.xCm;
        depth = room.roomD - s.yCm;
      case WallFace.west:
        span = room.roomD;
        u = room.roomD - s.yCm;
        depth = s.xCm;
    }

    ViewFace face = ViewFace.front;
    bool flip = s.flipX;
    double visW = item.wCm;

    if (rel == 90) {
      face = item.views.contains(ViewFace.side) ? ViewFace.side : ViewFace.front;
      flip = !s.flipX; // side art natively faces right; rel 90 faces left
      visW = item.dCm;
    } else if (rel == 180) {
      face = item.views.contains(ViewFace.back) ? ViewFace.back : ViewFace.front;
      visW = item.wCm;
    } else if (rel == 270) {
      face = item.views.contains(ViewFace.side) ? ViewFace.side : ViewFace.front;
      flip = s.flipX;
      visW = item.dCm;
    }

    visW = item.wCm * math.cos(t).abs() + item.dCm * math.sin(t).abs(); // width as seen from the wall
    return WallProj(
      spanCm: span,
      uCm: u,
      visW: visW,
      visH: item.hCm,
      elevCm: s.elevCm,
      depthCm: depth,
      face: face,
      flipX: flip,
    );
  }
}

class RoomData { // saved room layout or community lookbook
  final String id;
  final String userId;
  final String studioId;
  final String title;
  final double roomW;
  final double roomD;
  final double ceilH;
  final double? budgetCap;
  final bool isPublic;
  final String? cloneFrom;
  final List<StickerData> stickers;
  final DateTime savedAt;
  final List<SpaceData>? spaces; // null = the plain roomW × roomD rectangle
  final List<Opening>? openings; // null = the studio type's own windows
  final List<double>? base; // the original room [x, y, w, d] for Reset Floor Plan; null = the whole plan

  const RoomData({
    required this.id,
    required this.userId,
    required this.studioId,
    required this.title,
    this.roomW = 400,
    this.roomD = 400,
    this.ceilH = 260,
    this.budgetCap,
    this.isPublic = false,
    this.cloneFrom,
    this.stickers = const [],
    required this.savedAt,
    this.spaces,
    this.openings,
    this.base,
  });

  factory RoomData.fromCatalog(Map<String, dynamic> m) => RoomData(
        id: m['id'] as String,
        userId: (m['userId'] as String?) ?? 'veneer',
        studioId: m['studioId'] as String,
        title: m['title'] as String,
        roomW: (m['roomW'] as num).toDouble(),
        roomD: (m['roomD'] as num).toDouble(),
        ceilH: (m['ceilH'] as num).toDouble(),
        budgetCap: (m['budgetCap'] as num?)?.toDouble(),
        isPublic: true,
        stickers: [for (final s in m['stickers'] as List) StickerData.fromCatalog(Map<String, dynamic>.from(s as Map))],
        savedAt: DateTime.tryParse((m['savedAt'] as String?) ?? '') ?? DateTime(2026),
      );

  RoomData copyWith({
    String? id,
    String? userId,
    String? studioId,
    String? title,
    double? roomW,
    double? roomD,
    double? ceilH,
    double? budgetCap,
    bool clearCap = false,
    bool? isPublic,
    String? cloneFrom,
    List<StickerData>? stickers,
    DateTime? savedAt,
    List<SpaceData>? spaces,
    bool clearSpaces = false,
    List<Opening>? openings,
    bool clearOpenings = false,
    List<double>? base,
    bool clearBase = false,
  }) {
    return RoomData(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      studioId: studioId ?? this.studioId,
      title: title ?? this.title,
      roomW: roomW ?? this.roomW,
      roomD: roomD ?? this.roomD,
      ceilH: ceilH ?? this.ceilH,
      budgetCap: clearCap ? null : (budgetCap ?? this.budgetCap),
      isPublic: isPublic ?? this.isPublic,
      cloneFrom: cloneFrom ?? this.cloneFrom,
      stickers: stickers ?? this.stickers,
      savedAt: savedAt ?? this.savedAt,
      spaces: clearSpaces ? null : (spaces ?? this.spaces),
      openings: clearOpenings ? null : (openings ?? this.openings),
      base: clearBase ? null : (base ?? this.base),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'user_id': userId,
      'studio_id': studioId,
      'title': title,
      'room_w_cm': roomW,
      'room_d_cm': roomD,
      'ceil_h_cm': ceilH,
      'budget_limit': budgetCap,
      'is_public': isPublic,
      'cloned_from_room_id': cloneFrom,
      'placed_stickers': stickers.map((s) => s.toMap()).toList(),
      'updated_at': savedAt.toIso8601String(),
      if (spaces != null) 'spaces': spaces!.map((s) => s.toMap()).toList(),
      if (openings != null) 'openings': openings!.map((o) => o.toMap()).toList(),
      if (base != null) 'base': base,
    };
  }

  factory RoomData.fromMap(Map<String, dynamic> m) {
    final rawStickers = (m['placed_stickers'] as List?) ?? [];
    return RoomData(
      id: m['id'] as String,
      userId: m['user_id'] as String,
      studioId: m['studio_id'] as String,
      title: m['title'] as String,
      roomW: (m['room_w_cm'] as num?)?.toDouble() ?? 400,
      roomD: (m['room_d_cm'] as num?)?.toDouble() ?? 400,
      ceilH: (m['ceil_h_cm'] as num?)?.toDouble() ?? 260,
      budgetCap: (m['budget_limit'] as num?)?.toDouble(),
      isPublic: (m['is_public'] as bool?) ?? false,
      cloneFrom: m['cloned_from_room_id'] as String?,
      stickers: rawStickers.map((e) => StickerData.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
      savedAt: DateTime.tryParse((m['updated_at'] as String?) ?? '') ?? DateTime.now(),
      spaces: m['spaces'] == null ? null : [for (final s in m['spaces'] as List) SpaceData.fromMap(Map<String, dynamic>.from(s as Map))],
      openings: m['openings'] == null ? null : [for (final o in m['openings'] as List) Opening.fromMap(Map<String, dynamic>.from(o as Map))],
      base: m['base'] == null ? null : [for (final v in m['base'] as List) (v as num).toDouble()],
    );
  }
}

class PrefData { // persisted user planner settings
  final UnitKind unit;
  final bool snapOn;
  final bool showGrid;
  final SwitchRule switchRule;

  const PrefData({
    this.unit = UnitKind.metric,
    this.snapOn = true,
    this.showGrid = true,
    this.switchRule = SwitchRule.ask,
  });

  PrefData copyWith({
    UnitKind? unit,
    bool? snapOn,
    bool? showGrid,
    SwitchRule? switchRule,
  }) {
    return PrefData(
      unit: unit ?? this.unit,
      snapOn: snapOn ?? this.snapOn,
      showGrid: showGrid ?? this.showGrid,
      switchRule: switchRule ?? this.switchRule,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'unit': unit.name,
      'snap_on': snapOn,
      'show_grid': showGrid,
      'switch_rule': switchRule.name,
    };
  }

  factory PrefData.fromMap(Map<String, dynamic> m) {
    return PrefData(
      unit: UnitKind.values.firstWhere((e) => e.name == m['unit'], orElse: () => UnitKind.metric),
      snapOn: (m['snap_on'] as bool?) ?? true,
      showGrid: (m['show_grid'] as bool?) ?? true,
      switchRule: SwitchRule.values.firstWhere((e) => e.name == m['switch_rule'], orElse: () => SwitchRule.ask),
    );
  }
}

class UserData { // authenticated profile stub
  final String id;
  final String email;
  final String name;

  const UserData({
    required this.id,
    required this.email,
    required this.name,
  });

  Map<String, dynamic> toMap() => {'id': id, 'email': email, 'username': name};

  factory UserData.fromMap(Map<String, dynamic> m) {
    return UserData(
      id: m['id'] as String,
      email: m['email'] as String,
      name: m['username'] as String,
    );
  }
}