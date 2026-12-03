import 'package:flutter/foundation.dart';
import '../core/app_cfg.dart';
import '../plan/geometry.dart';
import '../plan/planner.dart';
import 'app_data.dart';
import 'app_repo.dart';
import 'cloud_repo.dart' show plainError;

class AppCtrl extends ChangeNotifier { // reactive state store for active room, catalog, prefs & account
  final AuthRepo authRepo;
  final ItemRepo itemRepo;
  final RoomRepo roomRepo;
  final PrefRepo prefRepo;

  AppCtrl({
    required this.authRepo,
    required this.itemRepo,
    required this.roomRepo,
    required this.prefRepo,
  });

  List<StudioRef> studios = [];
  List<ItemData> items = [];
  List<RoomData> savedRooms = [];
  List<RoomData> lookbooks = [];
  Planner plan = Planner(const [], const [StudioRef(id: 'std_blank', name: 'Blank Studio', kind: RoomKind.blank, wallHex: 0xFFF2EFE9, floorHex: 0xFFD9CFC1)]);

  UserData? curUser;
  PrefData prefs = const PrefData();
  StageMode stageMode = StageMode.plan;
  WallFace wallFace = WallFace.north;
  bool panMode = false; // forces drags to pan viewport instead of moving furniture
  String? curId;
  bool inLoad = true;
  bool inSave = false;
  bool hasDraft = false;

  // Floor Plan Maker
  bool maker = false;
  PlanPick? pick; // the wall piece, space or opening chosen in the maker
  String? viewSpace; // the space the wall views look from
  RoomData? preview; // the plan as it is while a wall is being dragged

  // A short message for the screen to show; `noticeN` goes up each time.
  String? notice;
  int noticeN = 0;

  RoomData curRoom = RoomData(
    id: 'draft_init',
    userId: 'guest',
    studioId: 'std_blank',
    title: 'Untitled Room',
    savedAt: DateTime.now(),
  );

  bool get isGuest => curUser == null;
  bool get isSaved => savedRooms.any((r) => r.id == curRoom.id);

  StudioRef get curStudio {
    if (studios.isEmpty) {
      return const StudioRef(id: 'std_blank', name: 'Blank Studio', kind: RoomKind.blank, wallHex: 0xFFF2EFE9, floorHex: 0xFFD9CFC1);
    }
    return studios.firstWhere((s) => s.id == curRoom.studioId, orElse: () => studios.first);
  }

  StickerData? get pickedSticker {
    if (curId == null) return null;
    return curRoom.stickers.where((s) => s.id == curId).firstOrNull;
  }

  ItemData? itemById(String id) => plan.items[id];

  double get roomCost {
    double sum = 0;
    for (final s in curRoom.stickers) {
      sum += itemById(s.itemId)?.minPrice ?? 0;
    }
    return sum;
  }

  RoomData? latestRoom(String studioId) { // pulls user's most recent save for a studio type
    for (final r in savedRooms) {
      if (r.studioId == studioId) return r;
    }
    return null;
  }

  Future<void> initApp() async {
    inLoad = true;
    notifyListeners();

    studios = await itemRepo.pullStudios();
    items = await itemRepo.pullItems();
    plan = Planner(items, studios);
    final user = await authRepo.curUser();
    if (user != null) await _enter(user);
    lookbooks = await roomRepo.pullPublic();

    inLoad = false;
    notifyListeners();
  }

  // Opens the planner for this account: its own rooms and settings, and a fresh room to start on.
  Future<void> _enter(UserData user) async {
    try {
      savedRooms = await roomRepo.pullRooms(user.id);
      prefs = await prefRepo.pullPrefs();
    } catch (e) {
      savedRooms = [];
      say('Could not load your saved rooms. ${plainError(e)}');
    }
    curUser = user;
    _freshRoom();
  }

  void _freshRoom() {
    curId = null;
    pick = null;
    preview = null;
    viewSpace = null;
    maker = false;
    hasDraft = false;
    final st = curStudio;
    curRoom = RoomData(
      id: 'draft_${DateTime.now().millisecondsSinceEpoch}',
      userId: curUser?.id ?? 'guest',
      studioId: st.id,
      title: _uniqueTitle('Untitled Room'),
      roomW: st.defW,
      roomD: st.defD,
      ceilH: st.defH,
      savedAt: DateTime.now(),
    );
  }

  void say(String text) {
    notice = text;
    noticeN++;
    notifyListeners();
  }

  void _draft(RoomData next) {
    curRoom = next;
    hasDraft = true;
  }

  void setMode(StageMode mode) {
    if (stageMode == mode) return;
    stageMode = mode;
    if (mode == StageMode.wall) {
      maker = false;
      pick = null;
    }
    notifyListeners();
  }

  void setWall(WallFace wall) {
    if (wallFace == wall) return;
    wallFace = wall;
    notifyListeners();
  }

  void togglePan() {
    panMode = !panMode;
    notifyListeners();
  }

  Future<void> setPrefs(PrefData next) async {
    prefs = next;
    notifyListeners();
    try {
      await prefRepo.pushPrefs(next);
    } catch (e) {
      say('Could not save your settings. ${plainError(e)}');
    }
  }

  void pickSticker(String? id) {
    if (curId == id) return;
    curId = id;
    notifyListeners();
  }

  // ------------------------------------------------------------------ furniture
  StickerData? _sticker(String id) => curRoom.stickers.where((s) => s.id == id).firstOrNull;

  void setRoomDim(double wCm, double dCm, double hCm) {
    _draft(plan.resize(curRoom, wCm, dCm, hCm));
    pick = null;
    notifyListeners();
  }

  void dropSticker(ItemData item) {
    final s = plan.spawn(curRoom, item, prefs);
    _draft(curRoom.copyWith(stickers: [...curRoom.stickers, s]));
    curId = s.id;
    panMode = false; // auto-exits pan mode so user can immediately drag the dropped piece
    notifyListeners();
  }

  /// Move, lift or turn a piece with everything stacked on it. False when it does not fit.
  bool _move(String id, {double? xCm, double? yCm, double? elevCm, int? rotDeg, String? blocked}) {
    final s = _sticker(id);
    if (s == null || s.isLocked) return false;
    final r = plan.moveItem(curRoom, id, xCm: xCm, yCm: yCm, elevCm: elevCm, rotDeg: rotDeg);
    if (r == null) {
      say(blocked ?? 'Something is in the way there.');
      return false;
    }
    _draft(curRoom.copyWith(stickers: r.stickers));
    notifyListeners();
    return true;
  }

  void moveItem(String id, double xCm, double yCm, {bool doSnap = true}) => _move(
        id,
        xCm: doSnap ? UnitCfg.snapCm(xCm, prefs.unit, on: prefs.snapOn) : xCm,
        yCm: doSnap ? UnitCfg.snapCm(yCm, prefs.unit, on: prefs.snapOn) : yCm,
      );

  /// The stage hands back where a dragged piece ended up (already checked against the plan).
  void commitMove(StickerData next) => _move(next.id, xCm: next.xCm, yCm: next.yCm, elevCm: next.elevCm, rotDeg: next.rotDeg);

  void setCoords(String id, {double? xCm, double? yCm, double? elevCm}) => _move(id, xCm: xCm, yCm: yCm, elevCm: elevCm);

  void nudgeItem(String id, double dxCm, double dyCm, {double dElev = 0}) {
    final s = _sticker(id);
    if (s == null || s.isLocked) return;
    _move(id, xCm: s.xCm + dxCm, yCm: s.yCm + dyCm, elevCm: dElev == 0 ? null : s.elevCm + dElev);
  }

  void turnItem(String id) { // rotates 90 deg clockwise in Top Plan & updates NESW projection
    final s = _sticker(id);
    if (s == null) return;
    _move(id, rotDeg: ((s.rotDeg ~/ 90) + 1) * 90 % 360, blocked: 'There is no room to turn that here.');
  }

  void toggleLock(String id) {
    _draft(curRoom.copyWith(stickers: [for (final s in curRoom.stickers) s.id == id ? s.copyWith(isLocked: !s.isLocked) : s]));
    notifyListeners();
  }

  void copySticker(String id) {
    final src = _sticker(id);
    if (src == null) return;
    final dupe = plan.duplicate(src, curRoom);
    _draft(curRoom.copyWith(stickers: [...curRoom.stickers, dupe]));
    curId = dupe.id;
    notifyListeners();
  }

  /// Put another of the same piece on top of this one.
  void stackItem(String id) {
    final src = _sticker(id);
    if (src == null || src.isLocked) return;
    final c = plan.stackCopy(src, curRoom);
    if (c == null) return say('There is no room to stack another on top of that.');
    _draft(curRoom.copyWith(stickers: [...curRoom.stickers, c]));
    curId = c.id;
    notifyListeners();
  }

  void shiftZ(String id, int delta) {
    final sorted = [...curRoom.stickers]..sort((a, b) => a.zIdx.compareTo(b.zIdx));
    final idx = sorted.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final target = (idx + delta).clamp(0, sorted.length - 1);
    if (target == idx) return;

    final moved = sorted.removeAt(idx);
    sorted.insert(target, moved);
    final reindexed = [
      for (int i = 0; i < sorted.length; i++) sorted[i].copyWith(zIdx: i),
    ]; // re-indexing guarantees 1 step crosses 1 neighbor
    _draft(curRoom.copyWith(stickers: reindexed));
    notifyListeners();
  }

  void cutSticker(String id) {
    final target = _sticker(id);
    if (target == null || target.isLocked) return; // locked items ignore delete
    final fallen = plan.descendants(curRoom, id);
    var next = curRoom.copyWith(stickers: curRoom.stickers.where((s) => s.id != id).toList());
    if (fallen.isNotEmpty) next = plan.dropFallen(next, fallen);
    _draft(next);
    if (curId == id) curId = null;
    notifyListeners();
  }

  String? stackedOn(StickerData s) {
    if (s.onId == null) return null;
    final p = _sticker(s.onId!);
    return p == null ? null : itemById(p.itemId)?.name;
  }

  // ------------------------------------------------------------------ floor plan maker
  void toggleMaker([bool? on]) {
    maker = on ?? !maker;
    pick = null;
    preview = null;
    stageMode = StageMode.plan;
    curId = null;
    panMode = false;
    notifyListeners();
  }

  void setPick(PlanPick? p) {
    pick = p;
    notifyListeners();
  }

  void setViewSpace(String? id) {
    viewSpace = id;
    curId = null;
    notifyListeners();
  }

  void setPreview(RoomData? room) {
    if (identical(preview, room)) return;
    preview = room;
    notifyListeners();
  }

  void _commit(PlanEdit edit, [PlanPick? Function(double dx, double dy, RoomData next)? pickAfter]) {
    if (edit.error != null) return say(reasonText(edit.error));
    final r = plan.commitEdit(curRoom, edit);
    _draft(r.room);
    if (curId != null && !r.room.stickers.any((s) => s.id == curId)) curId = null;
    pick = pickAfter?.call(r.dx, r.dy, r.room);
    preview = null;
    final notes = <String>[
      if (edit.dropped > 0) '${edit.dropped} ${edit.dropped == 1 ? 'door or window' : 'doors and windows'} no longer fit',
      if (r.moved > 0) '${r.moved} ${r.moved == 1 ? 'item' : 'items'} moved onto the floor',
    ];
    if (notes.isNotEmpty) return say(notes.join(' · '));
    notifyListeners();
  }

  void _withOpenings(List<Opening> list, PlanPick? p) {
    _draft(curRoom.copyWith(openings: list));
    pick = p;
    notifyListeners();
  }

  void planSection(int s, int e, double t0, double t1, double d) {
    final edge = plan.layoutOf(curRoom).edges[s][e];
    _commit(plan.sectionEdit(curRoom, s, e, t0, t1, d), (dx, dy, _) {
      final axis = edge.dir == 'h' ? edge.ny : edge.nx;
      final p0 = posAt(edge, t0), p1 = posAt(edge, t1);
      final lo = p0 < p1 ? p0 : p1, hi = p0 < p1 ? p1 : p0;
      return edge.dir == 'h'
          ? PlanPick.wall('h', edge.coord + d * axis + dy, lo + dx, hi + dx)
          : PlanPick.wall('v', edge.coord + d * axis + dx, lo + dy, hi + dy);
    });
  }

  void planCorner(int s, int v, double dx, double dy) => _commit(plan.cornerEdit(curRoom, s, v, dx, dy));

  void planShape(int s, String kind) => _commit(plan.shapeEdit(curRoom, s, kind));

  void planAddSpace(int s, int e, String shape, double w, double d, double offset, {bool door = false}) {
    final edit = plan.addSpaceEdit(curRoom, s, e, shape, w, d, offset, door: door);
    // With a door, leave it selected so it can be dragged to where it should go.
    _commit(edit, (_, _, next) => edit.doorId != null ? PlanPick.opening(edit.doorId) : PlanPick.space(next.spaces!.last.id));
  }

  void planLink(int s) {
    final r = plan.linkEdit(curRoom, s);
    if (r.error != null) return say(reasonText(r.error));
    _withOpenings(r.openings!, PlanPick.opening(r.id));
  }

  void planRemoveSpace(int s) => _commit(plan.removeSpaceEdit(curRoom, s));

  void planAddOpening(String kind) {
    final r = plan.addOpening(curRoom, kind, pick);
    if (r.error != null) return say(reasonText(r.error));
    _withOpenings(r.openings!, PlanPick.opening(r.id));
  }

  void planSetOpening(String id, Opening Function(Opening) change) {
    final r = plan.setOpening(curRoom, id, change);
    if (r.error != null) return say('That does not fit on the wall.');
    _withOpenings(r.openings!, pick);
  }

  void planDragOpening(String id, double x, double y) {
    final r = plan.dragOpening(curRoom, id, x, y);
    if (r == null) return;
    // A door dropped in open floor brings a new wall with it.
    if (r.spaces != null) return _commit(PlanEdit(spaces: r.spaces, openings: r.openings), (_, _, _) => PlanPick.opening(id));
    _withOpenings(r.openings, PlanPick.opening(id));
  }

  void planRemoveOpening(String id) => _withOpenings([for (final o in plan.layoutOf(curRoom).openings) if (o.id != id) o], null);

  /// Back to the original room. Furniture standing in the parts that go is removed.
  void planReset() {
    final r = plan.resetPlan(curRoom);
    _draft(r.room);
    if (curId != null && !r.room.stickers.any((s) => s.id == curId)) curId = null;
    pick = null;
    preview = null;
    say(r.removed > 0 ? 'Floor plan reset · ${r.removed} ${r.removed == 1 ? 'item' : 'items'} removed' : 'Floor plan reset');
  }

  // ------------------------------------------------------------------ rooms
  void setTitle(String title) {
    _draft(curRoom.copyWith(title: title.trim().isEmpty ? 'Untitled Room' : title.trim()));
    notifyListeners();
  }

  void setBudget(double? cap) {
    _draft(curRoom.copyWith(budgetCap: cap, clearCap: cap == null));
    notifyListeners();
  }

  void setPublic(bool val) {
    _draft(curRoom.copyWith(isPublic: val));
    notifyListeners();
  }

  String _uniqueTitle(String base, {String? ignoreId}) { // increments (2), (3) when matching an existing saved title
    final clean = base.trim().isEmpty ? 'Untitled Room' : base.trim();
    final taken = savedRooms.where((r) => r.id != ignoreId).map((r) => r.title.toLowerCase()).toSet();
    if (!taken.contains(clean.toLowerCase())) return clean;
    final stem = clean.replaceFirst(RegExp(r'\s*\(\d+\)$'), '');
    int n = 2;
    while (taken.contains('$stem ($n)'.toLowerCase())) {
      n++;
    }
    return '$stem ($n)';
  }

  void switchRoom(String studioId, {bool keepItems = false, RoomData? loadSaved}) {
    if (loadSaved != null) {
      loadRoom(loadSaved);
      return;
    }
    final st = studios.firstWhere((s) => s.id == studioId, orElse: () => curStudio);
    curId = null;
    pick = null;
    preview = null;
    viewSpace = null;
    if (keepItems) {
      final base = curRoom.copyWith(studioId: studioId, clearSpaces: true, clearOpenings: true, clearBase: true);
      _draft(plan.resize(base, st.defW, st.defD, st.defH));
    } else {
      hasDraft = false;
      curRoom = RoomData(
        id: 'draft_${DateTime.now().millisecondsSinceEpoch}',
        userId: curUser?.id ?? 'guest',
        studioId: studioId,
        title: _uniqueTitle('Untitled Room'),
        roomW: st.defW,
        roomD: st.defD,
        ceilH: st.defH,
        savedAt: DateTime.now(),
      );
    }
    notifyListeners();
  }

  void newRoom({String studioId = 'std_blank'}) => switchRoom(studioId, keepItems: false);

  Future<bool> saveRoom({bool asNew = false}) async { // false bounces guest to auth; asNew forces a fresh copy
    if (isGuest) return false;
    inSave = true;
    notifyListeners();

    final makeNew = asNew || curRoom.id.startsWith('draft_') || !isSaved;
    final roomId = makeNew ? 'rm_${DateTime.now().millisecondsSinceEpoch}' : curRoom.id;
    final safeTitle = _uniqueTitle(curRoom.title, ignoreId: makeNew ? null : roomId);

    try {
      final saved = await roomRepo.pushRoom(curRoom.copyWith(id: roomId, userId: curUser!.id, title: safeTitle));
      curRoom = saved;
      hasDraft = false;
      savedRooms = await roomRepo.pullRooms(curUser!.id);
      lookbooks = await roomRepo.pullPublic();
    } catch (e) {
      say('Could not save to your account. ${plainError(e)}');
    }

    inSave = false;
    notifyListeners();
    return true;
  }

  void loadRoom(RoomData room) {
    curId = null;
    pick = null;
    preview = null;
    viewSpace = null;
    curRoom = room;
    hasDraft = false;
    notifyListeners();
  }

  void cloneRoom(RoomData room) {
    final ids = {for (final s in room.stickers) s.id: uid('stk')};
    curId = null;
    pick = null;
    preview = null;
    viewSpace = null;
    curRoom = room.copyWith(
      id: uid('draft'),
      userId: curUser?.id ?? 'guest',
      title: _uniqueTitle('${room.title} Remix'),
      isPublic: false,
      cloneFrom: room.id,
      stickers: [
        for (final s in room.stickers)
          s.copyWith(id: ids[s.id], isLocked: false, onId: s.onId == null ? null : ids[s.onId], clearOn: s.onId == null || ids[s.onId] == null),
      ],
      savedAt: DateTime.now(),
    );
    hasDraft = true;
    notifyListeners();
  }

  Future<void> dropSaved(String roomId) async {
    try {
      await roomRepo.dropRoom(roomId);
      if (curUser != null) savedRooms = await roomRepo.pullRooms(curUser!.id);
      lookbooks = await roomRepo.pullPublic();
    } catch (e) {
      say('Could not delete the room. ${plainError(e)}');
    }
    notifyListeners();
  }

  // Sign-in errors are thrown for the sign-in page to show.
  Future<void> doLogin(String email, String pass) async {
    await _enter(await authRepo.signIn(email, pass));
    lookbooks = await roomRepo.pullPublic();
    notifyListeners();
  }

  // False when the account still needs its email confirmed before signing in.
  Future<bool> doSignup(String email, String pass, String name) async {
    final user = await authRepo.signUp(email, pass, name);
    if (user == null) return false;
    await _enter(user);
    notifyListeners();
    return true;
  }

  // Back to the sign-in page; nothing of this account stays on screen.
  Future<void> doLogout() async {
    try {
      await authRepo.signOut();
    } catch (_) {} // signed out on this device even if the server can't be reached
    curUser = null;
    savedRooms = [];
    prefs = const PrefData();
    _freshRoom();
    notifyListeners();
  }
}
