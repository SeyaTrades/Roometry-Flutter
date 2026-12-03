import 'dart:math' as math;
// Floor plans, doors and windows, stacking and collisions: the same checks as the
// React Native app's tests/floorplan.test.cjs, run against the Dart port.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:roometry_flutter/data/app_ctrl.dart';
import 'package:roometry_flutter/data/app_data.dart';
import 'package:roometry_flutter/data/app_repo.dart';
import 'package:roometry_flutter/data/catalog.dart';
import 'package:roometry_flutter/plan/geometry.dart';
import 'package:roometry_flutter/plan/planner.dart';

final cat = Catalog.parse(File('assets/catalog.json').readAsStringSync());
final P = Planner(cat.items, cat.studios);
final living = cat.studios.firstWhere((s) => s.id == 'std_living');

RoomData newRoom([StudioRef? st]) => RoomData(
      id: 'draft_t',
      userId: 'guest',
      studioId: st?.id ?? 'std_blank',
      title: 'Untitled Room',
      roomW: st?.defW ?? 400,
      roomD: st?.defD ?? 400,
      ceilH: st?.defH ?? 260,
      savedAt: DateTime(2026),
    );
RoomData blank() => newRoom();
int area(RoomData r) => P.floorArea(r).round();
List<List<double>> pl(Poly p) => [for (final q in p) [q.x, q.y]];
int edgeIdx(RoomData r, int s, String wall, [bool Function(Edge e)? extra]) =>
    P.layoutOf(r).edges[s].indexWhere((e) => e.wall == wall && (extra == null || extra(e)));

class _Auth implements AuthRepo {
  @override
  Future<UserData?> curUser() async => null;
  @override
  Future<UserData> signIn(String e, String p) async => UserData(id: 'u', email: e, name: 'u');
  @override
  Future<UserData> signUp(String e, String p, String n) async => UserData(id: 'u', email: e, name: n);
  @override
  Future<void> signOut() async {}
}

class _Items implements ItemRepo {
  @override
  Future<List<StudioRef>> pullStudios() async => cat.studios;
  @override
  Future<List<ItemData>> pullItems() async => cat.items;
}

class _Rooms implements RoomRepo {
  final rooms = <RoomData>[];
  @override
  Future<List<RoomData>> pullRooms(String userId) async => [for (final r in rooms) if (r.userId == userId) r];
  @override
  Future<List<RoomData>> pullPublic() async => cat.lookbooks;
  @override
  Future<RoomData> pushRoom(RoomData room) async {
    rooms
      ..removeWhere((r) => r.id == room.id)
      ..add(room);
    return room;
  }

  @override
  Future<void> dropRoom(String roomId) async => rooms.removeWhere((r) => r.id == roomId);
}

class _Prefs implements PrefRepo {
  @override
  Future<PrefData> pullPrefs() async => const PrefData();
  @override
  Future<void> pushPrefs(PrefData p) async {}
}

Future<AppCtrl> ctrlWith(RoomData room) async {
  final c = AppCtrl(authRepo: _Auth(), itemRepo: _Items(), roomRepo: _Rooms(), prefRepo: _Prefs());
  await c.initApp();
  c.loadRoom(room);
  return c;
}

ItemData byId(String id) => P.item(id);
StickerData only(AppCtrl c, String itemId) => c.curRoom.stickers.firstWhere((x) => x.itemId == itemId);

void main() {
  test('a middle section of a wall moves on its own and the neighbours stay straight', () {
    final room = blank();
    final out = P.sectionEdit(room, 0, 0, 150, 250, 60);
    expect(out.error, isNull);
    expect(pl(out.spaces![0].poly), [
      [0, 0], [150, 0], [150, -60], [250, -60], [250, 0], [400, 0], [400, 400], [0, 400]
    ]);
    final next = P.commitEdit(room, out).room;
    expect(next.roomW, 400);
    expect(next.roomD, 460);
    expect(area(next), 160000 + 100 * 60);
    expect(P.roomSize(next, UnitKind.metric), '4.0 × 4.6 m (16.6 m²)');
    final back = P.sectionEdit(room, 0, 0, 150, 250, 0);
    expect(pl(back.spaces![0].poly), [
      [0, 0], [400, 0], [400, 400], [0, 400]
    ]);
  });

  test('whole walls, corners and the minimum wall length behave', () {
    final room = blank();
    expect(P.commitEdit(room, P.sectionEdit(room, 0, 1, 0, 400, 100)).room.roomW, 500);
    final grown = P.commitEdit(room, P.cornerEdit(room, 0, 2, 50, 80)).room;
    expect([grown.roomW, grown.roomD], [450, 480]);
    expect(P.layoutOf(grown).plain, isTrue);
    expect(P.sectionEdit(room, 0, 0, 150, 250, 30).error, 'short');
    expect(P.sectionEdit(room, 0, 1, 0, 400, -380).error, isNotNull);
    expect(P.solveSection(room, 0, 1, 0, 400, -390, 5).d, -300);
    final shrunk = P.solveCorner(room, 0, 2, -390, -390, 5);
    expect(shrunk.error, isNull);
    expect(shrunk.dx >= -300 && shrunk.dy >= -300, isTrue);
  });

  test('L, T, U and stepped plans come from dragging sections', () {
    final room = blank();
    final l = P.commitEdit(room, P.sectionEdit(room, 0, 1, 0, 200, -150)).room;
    expect(area(l), 160000 - 150 * 200);
    final stepped = P.commitEdit(l, P.sectionEdit(l, 0, edgeIdx(l, 0, 'E', (e) => e.coord == 250), 0, 100, -100)).room;
    expect(stepped.spaces![0].poly.length, 8);
    final u = P.commitEdit(room, P.sectionEdit(room, 0, 0, 140, 260, -200)).room;
    expect(area(u), 160000 - 120 * 200);
    for (final kind in ['rect', 'l', 'u', 't']) {
      final out = P.shapeEdit(room, 0, kind);
      expect(out.error, isNull, reason: kind);
      expect(polyArea(out.spaces![0].poly).round(), polyArea(shapePoly(kind, 400, 400)).round());
    }
    expect(P.floorArea(P.commitEdit(room, P.shapeEdit(room, 0, 'l')).room) < 160000, isTrue);
  });

  test('attaching spaces to every side keeps the plan at the origin', () {
    var room = blank();
    var total = 160000;
    for (final wall in ['N', 'E', 'S', 'W']) {
      final lay = P.layoutOf(room);
      final idx = lay.edges[0].indexWhere((e) => e.wall == wall && e.len >= 300);
      final out = P.addSpaceEdit(room, 0, idx, 'rect', 200, 150, (lay.edges[0][idx].len - 200) / 2);
      expect(out.error, isNull, reason: wall);
      room = P.commitEdit(room, out).room;
      total += 200 * 150;
      expect(area(room), total);
      final b = bboxOf(P.layoutOf(room).polys);
      expect([b[0], b[1]], [0, 0]);
    }
    expect(P.layoutOf(room).spaces.length, 5);
    expect([room.roomW, room.roomD], [700, 700]);
    expect(layoutProblem(P.layoutOf(room).polys), isNull);
  });

  test('spaces cannot overlap, float free or be removed if that cuts the plan in two', () {
    final room = blank();
    final added = P.commitEdit(room, P.addSpaceEdit(room, 0, edgeIdx(room, 0, 'S'), 'rect', 200, 200, 100)).room;
    expect(P.addSpaceEdit(added, 0, edgeIdx(added, 1, 'E'), 'rect', 200, 400, 0).error, isNull);
    expect(P.addSpaceEdit(added, 0, edgeIdx(added, 0, 'N'), 'rect', 100, 100, -300).error, 'fit');
    final second = P.commitEdit(added, P.addSpaceEdit(added, 1, edgeIdx(added, 1, 'S'), 'rect', 200, 150, 0)).room;
    expect(P.layoutOf(second).spaces.length, 3);
    expect(P.removeSpaceEdit(second, 1).error, 'detached');
    expect(P.removeSpaceEdit(second, 2).error, isNull);
    expect(P.removeSpaceEdit(blank(), 0).error, 'empty');
  });

  test('an added space has its own walls and does not drag the main room along', () {
    final room = blank();
    final added = P.commitEdit(room, P.addSpaceEdit(room, 0, edgeIdx(room, 0, 'E'), 'rect', 200, 200, 100)).room;
    final before = pl(P.layoutOf(added).polys[0]);
    final out = P.sectionEdit(added, 1, edgeIdx(added, 1, 'E'), 0, 200, 100);
    expect(out.error, isNull);
    expect(pl(out.spaces![0].poly), before);
    expect(P.commitEdit(added, out).room.roomW, 700);
    final shared = edgeIdx(added, 1, 'W');
    expect(P.sectionEdit(added, 1, shared, 0, 200, 60).error, isNotNull);
    expect(P.solveSection(added, 1, shared, 0, 200, 60, 5).d, 0);
  });

  test('windows and doors live on walls and follow them', () async {
    final room = newRoom(living);
    final win = P.layoutOf(room).openings.single;
    expect(win.dir, 'h');
    expect((win.x - 450 * 0.77).abs() < 1, isTrue);
    final face = P.wallFaces(room, 'N').firstWhere((f) => f.e.coord == 0);
    expect(P.faceOpenings(room, face, 'N').first.o.id, win.id);
    expect(P.wallFaces(room, 'S').first.e.coord, 380);
    expect(P.faceOpenings(room, P.wallFaces(room, 'S').first, 'S'), isEmpty);
    final c = await ctrlWith(room);
    c.planAddOpening('door');
    final door = P.layoutOf(c.curRoom).openings.firstWhere((o) => o.kind == 'door');
    expect(P.layoutOf(c.curRoom).openings.length, 2);
    final wall = P.layoutOf(c.curRoom).edges[0].firstWhere((x) => x.dir == door.dir && (x.coord - door.line).abs() < 1);
    c.planSection(0, wall.i, 0, wall.len, 80);
    final moved = P.layoutOf(c.curRoom).openings.firstWhere((o) => o.id == door.id);
    expect(wallOf(P.layoutOf(c.curRoom).polys, moved), isNotNull);
    expect(P.layoutOf(c.curRoom).openings.length, 2);
    expect(c.curRoom.roomD, 380 + 80);
  });

  test('openings can be dragged to other walls, resized, kept apart and removed', () async {
    final c = await ctrlWith(blank());
    c.planAddOpening('window');
    final id = c.pick!.id!;
    expect(P.layoutOf(c.curRoom).openings.first.kind, 'window');
    c.planDragOpening(id, 5, 200);
    final onWest = P.layoutOf(c.curRoom).openings.firstWhere((o) => o.id == id);
    expect([onWest.dir, onWest.x], ['v', 0]);
    c.planAddOpening('door');
    final doorId = c.pick!.id!;
    c.planDragOpening(doorId, 0, onWest.y);
    final slid = P.layoutOf(c.curRoom).openings.firstWhere((o) => o.id == doorId);
    expect(clash(slid, [for (final o in P.layoutOf(c.curRoom).openings) if (o.id != doorId) o]), isFalse);
    c.planSetOpening(id, (o) => o.copyWith(w: 150, sill: 80));
    expect(P.layoutOf(c.curRoom).openings.firstWhere((o) => o.id == id).w, 150);
    c.planRemoveOpening(id);
    expect(P.layoutOf(c.curRoom).openings.length, 1);
  });

  test('openings that lose their wall are dropped and reported', () async {
    final c = await ctrlWith(newRoom(living));
    c.planSection(0, edgeIdx(c.curRoom, 0, 'N'), 0, 450, -100);
    expect(P.layoutOf(c.curRoom).openings.length, 1);
    expect(P.layoutOf(c.curRoom).openings.first.y, 0);
    c.planAddSpace(0, edgeIdx(c.curRoom, 0, 'E'), 'rect', 200, 200, 20);
    expect(c.pick!.id, P.layoutOf(c.curRoom).spaces[1].id);
    c.planAddOpening('door');
    final wall = P.layoutOf(c.curRoom).edges[1].firstWhere((x) => x.wall == 'E');
    c.planDragOpening(c.pick!.id!, wall.coord, wall.lo + 50);
    final before = P.layoutOf(c.curRoom).openings.length;
    c.planRemoveSpace(1);
    expect(P.layoutOf(c.curRoom).openings.length < before, isTrue);
    expect(c.notice, contains('no longer fit'));
  });

  test('furniture is pushed back onto the floor when the plan changes, in every view', () async {
    final c = await ctrlWith(blank());
    c.dropSticker(byId('itm_sofa'));
    final sofa = c.curRoom.stickers.first;
    expect([sofa.xCm, sofa.yCm], [160, 160]);
    c.planSection(0, edgeIdx(c.curRoom, 0, 'E'), 100, 300, -250);
    final now = c.curRoom.stickers.first;
    expect(P.rectInFloor(c.curRoom, P.rectOf(now)), isTrue);
    expect(c.notice, contains('moved onto the floor'));
    final faces = P.wallFaces(c.curRoom, 'E');
    expect(faces.length, 3);
    expect([for (final f in faces) f.depth], [0, 0, 250]);
    expect(P.visible(c.curRoom, StageMode.plan, WallFace.north, 0, false).length, 1);
    expect(P.visible(c.curRoom, StageMode.wall, WallFace.north, 0, true).length, 1);
    final toward = P.moveItem(c.curRoom, now.id, xCm: 395, yCm: 200);
    expect(toward == null || P.rectInFloor(c.curRoom, P.rectOf(toward.main)), isTrue);
    final slid = P.moveItem(c.curRoom, now.id, xCm: 100, yCm: 200);
    expect(slid != null && P.rectInFloor(c.curRoom, P.rectOf(slid.main)), isTrue);
    expect(P.placement(c.curRoom, now.copyWith(xCm: 350, yCm: 200), []).reason, 'outside');
  });

  test('resizing the whole plan scales every space and opening', () async {
    final c = await ctrlWith(newRoom(living));
    c.planAddSpace(0, edgeIdx(c.curRoom, 0, 'E'), 'l', 200, 300, 40);
    final spaces = P.layoutOf(c.curRoom).spaces.length;
    final w = c.curRoom.roomW, d = c.curRoom.roomD;
    c.setRoomDim(w * 1.5, d * 1.2, 280);
    expect(P.layoutOf(c.curRoom).spaces.length, spaces);
    expect(c.curRoom.roomW, (w * 1.5).round());
    expect(c.curRoom.ceilH, 280);
    expect(layoutProblem(P.layoutOf(c.curRoom).polys), isNull);
    expect(P.layoutOf(c.curRoom).openings.every((o) => wallOf(P.layoutOf(c.curRoom).polys, o) != null), isTrue);
    c.setRoomDim(200, 200, 260);
    expect(layoutProblem(P.layoutOf(c.curRoom).polys), isNull);
  });

  test('switching room type and saving keeps the plan in step', () async {
    final c = await ctrlWith(blank());
    c.planShape(0, 'l');
    expect(P.layoutOf(c.curRoom).polys.first.length, 6);
    final copy = RoomData.fromMap(c.curRoom.toMap());
    expect(pl(P.layoutOf(copy).polys.first), pl(P.layoutOf(c.curRoom).polys.first));
    expect(P.roomSize(copy, UnitKind.metric), P.roomSize(c.curRoom, UnitKind.metric));
    c.switchRoom('std_living', keepItems: true);
    expect(c.curRoom.spaces, isNull);
    expect(P.layoutOf(c.curRoom).openings.length, 1);
  });

  test('wall shelves stack above each other and the other views show the height', () async {
    final c = await ctrlWith(blank());
    for (int i = 0; i < 3; i++) {
      c.dropSticker(byId('itm_wshelf'));
    }
    final st = c.curRoom.stickers;
    expect(st[0].elevCm, 135);
    expect(st[1].elevCm == 153 || st[1].elevCm == 117, isTrue);
    expect({for (final s in st) s.elevCm}.length, 3);
    final ranges = [for (final s in st) [s.elevCm, s.elevCm + 18]]..sort((a, b) => a[0].compareTo(b[0]));
    for (int i = 1; i < ranges.length; i++) {
      expect(ranges[i][0] >= ranges[i - 1][1], isTrue);
    }
    expect(P.visible(c.curRoom, StageMode.wall, WallFace.north, 0, true).length, 3);
    expect(P.visible(c.curRoom, StageMode.plan, WallFace.north, 2, false).length, 3);
  });

  test('a piece dropped on a table rests on it, carries along, and falls when the table goes', () async {
    final c = await ctrlWith(blank());
    c.dropSticker(byId('itm_dtable'));
    final table = c.curRoom.stickers.first;
    c.setCoords(table.id, xCm: 150, yCm: 150);
    c.dropSticker(byId('itm_plant'));
    c.setCoords(only(c, 'itm_plant').id, xCm: 150, yCm: 150);
    expect(only(c, 'itm_plant').onId, table.id);
    expect(only(c, 'itm_plant').elevCm, byId('itm_dtable').hCm);
    c.setCoords(table.id, xCm: 250, yCm: 250);
    final carried = only(c, 'itm_plant');
    expect([carried.xCm, carried.yCm, carried.elevCm], [250, 250, 75]);
    expect(WallProj.of(carried, byId('itm_plant'), c.curRoom, WallFace.north).depthCm, 250);
    c.cutSticker(table.id);
    final fallen = only(c, 'itm_plant');
    expect([fallen.onId, fallen.elevCm], [null, 0]);
  });

  test('collisions are blocked, and so are stacks that reach the ceiling', () async {
    final c = await ctrlWith(blank());
    c.dropSticker(byId('itm_sofa'));
    c.dropSticker(byId('itm_armchair'));
    final sofa = only(c, 'itm_sofa'), chair = only(c, 'itm_armchair');
    final others = [for (final x in c.curRoom.stickers) if (x.id != chair.id) x];
    expect(P.placement(c.curRoom, chair, others).ok, isTrue);
    expect(P.placement(c.curRoom, chair.copyWith(xCm: sofa.xCm + 30, yCm: sofa.yCm), others).reason, 'collision');
    c.setCoords(chair.id, xCm: sofa.xCm, yCm: sofa.yCm);
    final after = only(c, 'itm_armchair');
    expect((after.xCm - sofa.xCm).abs() < 20 && (after.yCm - sofa.yCm).abs() < 20, isFalse);

    final t = await ctrlWith(blank());
    t.dropSticker(byId('itm_shelf'));
    final tall = t.curRoom.stickers.first;
    t.stackItem(tall.id);
    expect(t.curRoom.stickers.length, 1);
    expect(t.notice, contains('no room'));
    t.loadRoom(t.curRoom.copyWith(ceilH: 410));
    t.stackItem(tall.id);
    expect(t.curRoom.stickers.length, 2);
    expect(t.curRoom.stickers[1].elevCm, byId('itm_shelf').hCm);
    expect(t.curRoom.stickers[1].onId, tall.id);

    final u = await ctrlWith(blank());
    u.dropSticker(byId('itm_dtable'));
    u.dropSticker(byId('itm_dchair'));
    final tucked = P.moveItem(u.curRoom, only(u, 'itm_dchair').id, xCm: only(u, 'itm_dtable').xCm, yCm: only(u, 'itm_dtable').yCm);
    expect(tucked, isNotNull);
    expect(tucked!.main.elevCm, 0);
  });

  test('stacked pieces keep their links when a room is remixed or turned', () async {
    final c = await ctrlWith(blank());
    c.dropSticker(byId('itm_dtable'));
    final table = c.curRoom.stickers.first;
    c.dropSticker(byId('itm_nstand'));
    c.setCoords(only(c, 'itm_nstand').id, xCm: table.xCm, yCm: table.yCm);
    expect(only(c, 'itm_nstand').onId, table.id);
    final room = c.curRoom;
    c.cloneRoom(room);
    final rt = only(c, 'itm_dtable'), rs = only(c, 'itm_nstand');
    expect(rs.onId, rt.id);
    expect(rt.id, isNot(table.id));
    c.loadRoom(room);
    c.turnItem(table.id);
    expect(c.curRoom.stickers.firstWhere((x) => x.id == table.id).rotDeg, 90);
    expect(P.rectInFloor(c.curRoom, P.rectOf(c.curRoom.stickers.first)), isTrue);
  });

  test("wall views look from one space, so a neighbour's shared wall never hides the far wall", () async {
    final c = await ctrlWith(blank());
    c.planAddSpace(0, edgeIdx(c.curRoom, 0, 'E'), 'rect', 200, 200, 100);
    c.planAddOpening('door');
    final room = c.curRoom;
    expect(P.layoutOf(room).spaces.length, 2);
    expect([for (final f in P.wallFaces(room, 'W', 0)) [f.s, f.depth]], [[0, 0]]);
    expect([for (final f in P.wallFaces(room, 'W', 1)) [f.s, f.depth]], [[0, 0], [1, 400]]);
    expect([for (final f in P.wallFaces(room, 'E', 0)) f.s], [1, 0]);
    c.dropSticker(byId('itm_plant'));
    final s0 = c.curRoom.stickers.first;
    expect(P.spaceAt(c.curRoom, s0.xCm, s0.yCm), 0);
    expect(P.visible(c.curRoom, StageMode.wall, WallFace.north, 0, true, 0).length, 1);
    expect(P.visible(c.curRoom, StageMode.wall, WallFace.north, 0, true, 1).length, 0);
    expect(P.viewerSpace(c.curRoom, s0.id, null), 0);
    expect(P.viewerSpace(c.curRoom, null, P.layoutOf(c.curRoom).spaces[1].id), 1);
  });

  test('reset floor plan returns the original room and removes only furniture outside it', () async {
    final c = await ctrlWith(newRoom(living));
    c.dropSticker(byId('itm_sofa'));
    final sofa = c.curRoom.stickers.first;
    c.planAddSpace(0, edgeIdx(c.curRoom, 0, 'E'), 'l', 200, 300, 40);
    // a plant standing in the added space
    c.dropSticker(byId('itm_plant'));
    final a = bboxOf([P.layoutOf(c.curRoom).polys[1]]);
    c.setCoords(only(c, 'itm_plant').id, xCm: (a[0] + a[2]) / 2, yCm: a[1] + 40);
    expect(P.spaceAt(c.curRoom, only(c, 'itm_plant').xCm, only(c, 'itm_plant').yCm), 1);
    c.planAddOpening('door');
    c.planSection(0, edgeIdx(c.curRoom, 0, 'S'), 100, 200, -60);
    expect(c.curRoom.spaces != null && c.curRoom.openings != null, isTrue);
    c.planReset();
    expect(c.curRoom.spaces, isNull);
    expect(c.curRoom.base, isNull);
    expect(c.curRoom.openings, isNull);
    expect([c.curRoom.roomW, c.curRoom.roomD], [living.defW, living.defD]);
    expect(P.layoutOf(c.curRoom).openings.length, 1);
    expect([for (final s in c.curRoom.stickers) s.itemId], ['itm_sofa']); // the plant went with its space
    expect(c.curRoom.stickers.first.id, sofa.id);
    expect(P.rectInFloor(c.curRoom, P.rectOf(c.curRoom.stickers.first)), isTrue);
    expect(c.pick, isNull);
    expect(c.notice, contains('Floor plan reset · 1 item removed'));
    expect(c.hasDraft, isTrue);
  });

  test('reset floor plan removes a dragged-out corner and what stands in it, keeping the rest in place', () async {
    final c = await ctrlWith(blank());
    c.dropSticker(byId('itm_sofa'));
    final sofa = c.curRoom.stickers.first;
    c.setCoords(sofa.id, xCm: 120, yCm: 100);
    // pull the right part of the north wall out by 1.5 m: a strip sticks out at the top right
    c.planSection(0, 0, 250, 400, 150);
    expect([c.curRoom.roomW, c.curRoom.roomD], [400, 550]);
    expect(c.curRoom.base, [0, 150, 400, 400]); // the original room moved down with the plan
    c.dropSticker(byId('itm_nstand'));
    c.setCoords(only(c, 'itm_nstand').id, xCm: 325, yCm: 75);
    expect(only(c, 'itm_nstand').yCm < 150, isTrue);
    c.planReset();
    expect([c.curRoom.roomW, c.curRoom.roomD], [400, 400]);
    expect(c.curRoom.spaces, isNull);
    expect([for (final s in c.curRoom.stickers) [s.itemId, s.xCm, s.yCm]], [['itm_sofa', 120, 100]]);
    expect(c.notice, contains('1 item removed'));
  });

  test('a room grown by dragging a corner remembers its original size', () {
    final room = blank();
    final grown = P.commitEdit(room, P.cornerEdit(room, 0, 2, 50, 80)).room;
    expect([grown.roomW, grown.roomD], [450, 480]);
    expect(P.layoutOf(grown).plain, isTrue);
    expect(grown.base, [0, 0, 400, 400]);
    expect(P.resetPlan(grown).room.roomW, 400);
  });

  test('a door can be cut through the wall two rooms share, and moved along it', () async {
    final c = await ctrlWith(blank());
    final south = edgeIdx(c.curRoom, 0, 'S');
    final plain = P.addSpaceEdit(c.curRoom, 0, south, 'rect', 200, 200, 100);
    expect(plain.openings!.length, 0);
    c.planAddSpace(0, south, 'rect', 200, 200, 100, door: true);
    final door = P.layoutOf(c.curRoom).openings.first;
    expect(door.kind, 'door');
    expect([c.pick!.kind, c.pick!.id], ['opening', door.id]);
    expect(P.layoutOf(c.curRoom).polys.every((p) => wallOf([p], door) != null), isTrue);
    expect(door.y, 400);
    expect(door.x >= 100 && door.x <= 300, isTrue);
    final fromMain = P.wallFaces(c.curRoom, 'S', 0).firstWhere((f) => f.e.coord == 400);
    expect(P.faceOpenings(c.curRoom, fromMain, 'S').first.o.id, door.id);
    final fromAdded = P.wallFaces(c.curRoom, 'N', 1).firstWhere((f) => f.e.coord == 400);
    expect(P.faceOpenings(c.curRoom, fromAdded, 'N').first.o.id, door.id);
    c.planDragOpening(door.id, 130, 400);
    final moved = P.layoutOf(c.curRoom).openings.first;
    expect((moved.x - 130).abs() < 6 && moved.y == 400, isTrue);

    final t = await ctrlWith(blank());
    t.planAddSpace(0, south, 'rect', 300, 200, 50);
    t.planLink(1);
    expect(P.layoutOf(t.curRoom).openings.length, 1);
    t.planLink(1);
    expect(P.layoutOf(t.curRoom).openings.length, 2);
    expect(clash(P.layoutOf(t.curRoom).openings[1], [P.layoutOf(t.curRoom).openings[0]]), isFalse);
    final single = await ctrlWith(blank());
    single.planLink(0);
    expect(single.notice, contains('shared wall'));
  });

  test('every catalog item has its pictures and every lookbook fits its plan', () {
    expect(cat.items.length, 100);
    for (final i in cat.items) {
      for (final v in ['card', 'plan', 'front']) {
        expect(File('assets/art/${i.shapeKey}_$v.png').existsSync(), isTrue, reason: '${i.id} $v');
      }
    }
    for (final l in cat.lookbooks) {
      for (final s in l.stickers) {
        expect(P.rectInFloor(l, P.rectOf(s)), isTrue, reason: '${l.id} ${s.id}');
      }
    }
  });
  test("a door dropped in open floor puts up a wall there with the door in it", () async {
    // the plan from the screenshot: a main room, a strip along the top and a narrow second room
    final poly = [for (final p in [[0, 0], [615, 0], [615, 85], [545, 85], [545, 400], [478, 400], [478, 85], [410, 85], [410, 400], [0, 400]]) Pt(p[0].toDouble(), p[1].toDouble())];
    final c = await ctrlWith(blank().copyWith(roomW: 615, roomD: 400, spaces: [SpaceData(id: "main", name: "Main Room", poly: poly)]));
    expect(layoutProblem(P.layoutOf(c.curRoom).polys), isNull);
    c.dropSticker(byId("itm_sofa"));
    c.planAddOpening("door");
    final id = c.pick!.id!;
    // drop it in the strip just before the second room: it lines up with that room's wall at x = 478
    c.planDragOpening(id, 470, 40);
    final lay = P.layoutOf(c.curRoom);
    expect(lay.spaces.length, 2);
    final door = lay.openings.firstWhere((o) => o.id == id);
    expect([door.dir, door.x], ["v", 478]);
    expect(door.y > 0 && door.y < 85, isTrue);
    expect(door.w <= 75 && door.w >= kMinOpening, isTrue);
    expect(lay.polys.every((p) => wallOf([p], door) != null), isTrue);
    expect(layoutProblem(lay.polys), isNull);
    expect([c.curRoom.roomW, c.curRoom.roomD], [615, 400]);
    expect(c.curRoom.stickers.length, 1);
    expect(lay.spaces.first.name, "Main Room");
    // a door dropped right next to a wall still goes on that wall, without a new one
    c.planAddOpening("door");
    final second = c.pick!.id!;
    c.planDragOpening(second, 200, 392);
    final after = P.layoutOf(c.curRoom);
    expect(after.spaces.length, 2);
    final d2 = after.openings.firstWhere((o) => o.id == second);
    expect([d2.dir, d2.y], ["h", 400]);
    // windows never make walls: in open floor they go to the nearest wall
    c.planAddOpening("window");
    final win = c.pick!.id!;
    c.planDragOpening(win, 200, 200);
    expect(P.layoutOf(c.curRoom).spaces.length, 2);
    expect(wallOf(P.layoutOf(c.curRoom).polys, P.layoutOf(c.curRoom).openings.firstWhere((o) => o.id == win)), isNotNull);
    // Reset Floor Plan takes the new wall away again
    c.planReset();
    expect(c.curRoom.spaces, isNull);
  });

  test('an attached space: its walls stop at the room, and a dragged bed stops flush against the wall', () {
    final room = blank();
    final r = P.commitEdit(room, P.addSpaceEdit(room, 0, edgeIdx(room, 0, 'N'), 'rect', 300, 200, 50)).room;
    // each side wall of the new space has an outside corner at one end only;
    // the end on the room's wall does not poke into the room
    final sides = P.wallPieces(r).where((p) => p.s == 1 && p.e.dir == 'v').toList();
    expect(sides.length, 2);
    for (final p in sides) {
      expect([p.capLo, p.capHi].where((c) => c).length, 1);
    }
    // a bed dragged up past the room's north wall stops right against it
    final main = P.layoutOf(r).polys[0];
    final x0 = main.map((p) => p.x).reduce(math.min), top = main.map((p) => p.y).reduce(math.min);
    final bed = byId('itm_bed');
    final b = StickerData(id: 'b', itemId: bed.id, xCm: x0 + bed.wCm / 2, yCm: top + bed.dCm / 2 + 60);
    final moved = P.moveItem(r.copyWith(stickers: [b]), 'b', xCm: b.xCm, yCm: top - 100);
    expect(moved != null && moved.slid, isTrue);
    expect((P.rectOf(moved!.main)[1] - top).abs() < 0.5, isTrue, reason: 'flush against the wall');
    expect(P.rectInFloor(r, P.rectOf(moved.main)), isTrue);
  });

  test('pieces turn to any degree and collide by their real turned shape', () {
    final r = blank().copyWith(roomW: 400, roomD: 400);
    final a = P.spawn(r, byId('itm_sofa'), const PrefData()).copyWith(id: 'a', xCm: 200, yCm: 200, rotDeg: 0);
    // a 45 degree sofa needs a square box around it
    final f = P.footprint(a.copyWith(rotDeg: 45));
    expect((f[0] - (180 + 88) * math.sqrt1_2).abs() < 0.01 && (f[0] - f[1]).abs() < 0.01, isTrue);
    // turning in the middle of the room lands on any whole degree
    expect(P.moveItem(r.copyWith(stickers: [a]), 'a', rotDeg: 37)!.main.rotDeg, 37);
    // two turned pieces whose boxes overlap but whose shapes do not can stand side by side
    final t1 = a.copyWith(id: 't1', xCm: 120, yCm: 120, rotDeg: 135), t2 = a.copyWith(id: 't2', xCm: 245, yCm: 245, rotDeg: 135);
    expect(P.rectOf(t1)[2] > P.rectOf(t2)[0], isTrue);
    expect(P.moveItem(r.copyWith(stickers: [t1, t2]), 't2', xCm: 245, yCm: 245, rotDeg: 135), isNotNull);
    // ...but not when they really touch
    final hit = P.moveItem(r.copyWith(stickers: [t1, t2]), 't2', xCm: 160, yCm: 160);
    expect(hit == null || hit.slid, isTrue); // refused, or slid clear of it
    // a sofa turned against a wall is nudged off it, staying on the floor
    final off = P.moveItem(r.copyWith(stickers: [a.copyWith(id: 'w', yCm: 44)]), 'w', rotDeg: 30)!;
    expect(off.main.yCm > 44 && P.pieceInFloor(r, off.main), isTrue);
  });
}
