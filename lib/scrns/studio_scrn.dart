import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../core/app_cfg.dart';
import '../data/app_ctrl.dart';
import '../data/app_data.dart';
import '../stage/art.dart';
import '../stage/floor_plan.dart';
import '../stage/info_sht.dart';
import '../stage/room_view.dart';

class StudioScrn extends StatefulWidget { // 3-breakpoint dual-view planner + 5-button beginner strip
  final AppCtrl ctrl;
  final VoidCallback? onAuth;

  const StudioScrn({super.key, required this.ctrl, this.onAuth});

  @override
  State<StudioScrn> createState() => _StudioScrnState();
}

class _StudioScrnState extends State<StudioScrn> {
  String _curCat = 'All';
  bool _roomOnly = false;
  String _sheet = 'mid'; // phones: the catalog sheet sits 'down' (a bar), in the 'mid'dle, or 'up'
  bool _wasMaker = false;
  double _pull = 0; // how far the list has been pulled down past its top
  double _grab = 0; // how far the sheet's handle has been dragged
  int _sideTab = 0; // desktop right sidebar: 0 = catalog, 1 = coordinates
  int _topLevel = 0; // top plan filter: 0 = all, 1 = floor only, 2 = upper only
  bool _fullDepth = false; // wall cut: false = half depth, true = full room
  int _seenNotice = 0;

  @override
  void initState() {
    super.initState();
    _seenNotice = widget.ctrl.noticeN;
    widget.ctrl.addListener(_onCtrl);
  }

  @override
  void dispose() {
    widget.ctrl.removeListener(_onCtrl);
    super.dispose();
  }

  void _onCtrl() { // short messages from the planner (blocked moves, floor plan changes)
    final c = widget.ctrl;
    if (c.maker != _wasMaker) {
      _wasMaker = c.maker;
      if (c.maker && _sheet == 'down' && mounted) setState(() => _sheet = 'mid');
    }
    if (c.noticeN == _seenNotice || !mounted) return;
    _seenNotice = c.noticeN;
    final text = c.notice;
    if (text == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
  }

  void _raise() => setState(() => _sheet = _sheet == 'down' ? 'mid' : 'up');
  void _lower() => setState(() => _sheet = _sheet == 'up' ? 'mid' : 'down');

  /// Place a piece; on phones the catalog then gets out of the way so it can be positioned.
  void _place(ItemData item) {
    widget.ctrl.dropSticker(item);
    if (!UiCfg.of(context).isWide && mounted) setState(() => _sheet = 'down');
  }

  /// Height of the catalog sheet inside the area below the toolbar.
  double _sheetHeight(double region, bool strip) {
    if (_sheet == 'down') return 52;
    if (_sheet == 'up') return math.max(200.0, region - (strip ? 220 : 120));
    return math.max(200.0, (region * 0.5).roundToDouble());
  }

  /// Scrolling down the list slides the sheet up; pulling down at the top slides it down.
  bool _onListScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification) {
      final d = n.scrollDelta ?? 0;
      if (d > 4 && n.metrics.pixels > 30 && _sheet == 'mid') _raise();
      if (n.metrics.pixels < -40 && _pull == 0) {
        _pull = 1;
        _lower();
      }
    } else if (n is OverscrollNotification && n.overscroll < 0 && n.dragDetails != null) {
      _pull += -n.overscroll;
      if (_pull > 40 && _pull < 1000) {
        _pull = 1000; // once per pull
        _lower();
      }
    } else if (n is ScrollEndNotification) {
      _pull = 0;
    }
    return false;
  }

  Widget _phoneSheet(UiCfg ui) {
    final down = _sheet == 'down';
    return Container(
      decoration: const BoxDecoration(
        color: PalCfg.bg,
        border: Border(top: BorderSide(color: PalCfg.border)),
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Semantics(
          button: true,
          label: down ? 'Show the catalog' : 'Hide the catalog',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _sheet = down ? 'mid' : 'down'),
            onVerticalDragStart: (_) => _grab = 0,
            onVerticalDragUpdate: (d) => _grab += d.delta.dy,
            onVerticalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (_grab < -30 || v < -300) {
                _raise();
              } else if (_grab > 30 || v > 300) {
                _lower();
              }
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Padding(
                padding: EdgeInsets.only(top: 8, bottom: down ? 0 : 8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0xFFC9C6BD), borderRadius: BorderRadius.circular(3))),
                  if (down)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.keyboard_arrow_up, size: 18, color: PalCfg.accent),
                        Text(
                          widget.ctrl.maker ? 'Floor Plan Maker' : 'Furniture Catalog · ${widget.ctrl.items.length} items',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: PalCfg.accent),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
          ),
        ),
        if (!down) Expanded(child: widget.ctrl.maker ? _makerPanel(ui) : _buildTray(context, ui)),
      ]),
    );
  }

  Widget _makerPanel(UiCfg ui) => SingleChildScrollView(
        padding: EdgeInsets.all(ui.pad),
        child: FloorPlanPanel(ctrl: widget.ctrl),
      );

  List<ItemData> _shownItems() {
    final kind = widget.ctrl.curStudio.kind;
    return widget.ctrl.items.where((item) {
      final catOk = _curCat == 'All' || item.cat == _curCat;
      final roomOk = !_roomOnly || kind == RoomKind.blank || item.rooms.contains(kind);
      return catOk && roomOk;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final ui = UiCfg.of(context);
    return ListenableBuilder(
      listenable: widget.ctrl,
      builder: (context, _) {
        if (widget.ctrl.inLoad) return const Center(child: CircularProgressIndicator());
        if (ui.isDesk) return _buildDesk(context, ui);

        if (ui.isWide) { // landscape phones use 2-column split without shrinking vertically
          return SafeArea(
            child: Row(
              children: [
                Expanded(flex: 3, child: _buildStage(context, ui)),
                Container(width: 1, color: PalCfg.border),
                Expanded(flex: 2, child: _buildSide(context, ui)),
              ],
            ),
          );
        }

        final picked = widget.ctrl.maker ? null : widget.ctrl.pickedSticker;
        return SafeArea( // phone & portrait tablet stay stacked vertically
          child: Column(
            children: [
              _buildHead(context, ui),
              _buildTool(context, ui),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Column(children: [
                    Expanded(child: _buildBox(context, ui)),
                    if (picked != null) _buildBar(context, picked, ui),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      height: _sheetHeight(box.maxHeight, picked != null),
                      child: _phoneSheet(ui),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDesk(BuildContext context, UiCfg ui) {
    final picked = widget.ctrl.maker ? null : widget.ctrl.pickedSticker;
    return SafeArea(
      child: Column(
        children: [
          _buildHead(context, ui),
          _buildTool(context, ui),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: _buildBox(context, ui)),
                      if (picked != null)
                        Padding(
                          padding: EdgeInsets.fromLTRB(ui.pad, 0, ui.pad, 8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 540),
                            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: _buildBar(context, picked, ui)),
                          ),
                        ),
                    ],
                  ),
                ),
                Container(width: 1, color: PalCfg.border),
                SizedBox(width: 320, child: _buildSide(context, ui)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSide(BuildContext context, UiCfg ui) {
    final picked = widget.ctrl.pickedSticker;
    if (widget.ctrl.maker) return _makerPanel(ui);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.all(ui.pad),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Catalog', style: TextStyle(fontSize: 12))),
                ButtonSegment(value: 1, label: Text('Properties', style: TextStyle(fontSize: 12))),
              ],
              selected: {_sideTab},
              onSelectionChanged: (v) => setState(() => _sideTab = v.first),
            ),
          ),
        ),
        Expanded(
          child: _sideTab == 1
              ? (picked == null
                  ? const Center(child: Text('Tap a piece of furniture to see its position.', textAlign: TextAlign.center, style: TextStyle(color: PalCfg.muted)))
                  : SingleChildScrollView(
                      padding: EdgeInsets.symmetric(horizontal: ui.pad),
                      child: PropSht(ctrl: widget.ctrl, stickerId: picked.id, asCard: true),
                    ))
              : _buildTray(context, ui),
        ),
      ],
    );
  }

  Widget _buildStage(BuildContext context, UiCfg ui) {
    return Column(
      children: [
        _buildHead(context, ui),
        _buildTool(context, ui),
        Expanded(child: _buildBox(context, ui)),
      ],
    );
  }

  Widget _buildBox(BuildContext context, UiCfg ui) {
    final c = widget.ctrl;
    return Padding(
      padding: EdgeInsets.fromLTRB(ui.pad, 4, ui.pad, 6),
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: PalCfg.border)),
        clipBehavior: Clip.antiAlias,
        child: RoomView(
          room: c.curRoom,
          studio: c.curStudio,
          planner: c.plan,
          mode: c.stageMode,
          wall: c.wallFace,
          unit: c.prefs.unit,
          showGrid: c.prefs.showGrid,
          snapOn: c.prefs.snapOn,
          panMode: c.panMode,
          topLevel: _topLevel,
          fullDepth: _fullDepth,
          curId: c.curId,
          maker: c.maker,
          pick: c.pick,
          viewSpace: c.viewSpace,
          onPick: c.pickSticker,
          onMove: c.commitMove,
          onLayers: () => _openList(context),
          onPlanPick: c.setPick,
          onSection: c.planSection,
          onCorner: c.planCorner,
          onOpeningDrop: c.planDragOpening,
          onPreview: c.setPreview,
        ),
      ),
    );
  }

  Widget _buildHead(BuildContext context, UiCfg ui) {
    final room = widget.ctrl.curRoom;
    final cost = widget.ctrl.roomCost;
    final cap = room.budgetCap;
    final over = cap != null && cost > cap;

    return Padding(
      padding: EdgeInsets.fromLTRB(ui.pad, 6, ui.pad, 2),
      child: Row(
        children: [
          Expanded(
            child: Column( // sibling tap targets keep title save & budget cap clicks cleanly separated
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => _trySave(context),
                  borderRadius: BorderRadius.circular(4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(room.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: PalCfg.ink)),
                      ),
                      if (widget.ctrl.hasDraft) const Text(' •', style: TextStyle(fontSize: 16, color: PalCfg.accent)),
                    ],
                  ),
                ),
                InkWell(
                  onTap: () => _openCap(context),
                  borderRadius: BorderRadius.circular(4),
                  child: Text(
                    cap == null ? 'Est. ${UiCfg.fmtPeso(cost)} • Set Budget' : 'Est. ${UiCfg.fmtPeso(cost)} / ${UiCfg.fmtPeso(cap)}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: over ? PalCfg.warn : PalCfg.accent),
                  ),
                ),
              ],
            ),
          ),
          IconButton(tooltip: 'Quick Settings', visualDensity: VisualDensity.compact, onPressed: () => _openPrefs(context), icon: const Icon(Icons.tune, size: 19)),
          OutlinedButton.icon(
            onPressed: () => _askNew(context),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: ui.isSlim ? 8 : 10, vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.note_add_outlined, size: 15),
            label: Text(ui.isSlim ? '' : 'New', style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: widget.ctrl.inSave ? null : () => _trySave(context),
            style: FilledButton.styleFrom(
              backgroundColor: PalCfg.accent,
              padding: EdgeInsets.symmetric(horizontal: ui.isSlim ? 10 : 12, vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.bookmark_outline, size: 15),
            label: Text(widget.ctrl.inSave ? '...' : 'Save', style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildTool(BuildContext context, UiCfg ui) {
    final room = widget.ctrl.curRoom;
    final unit = widget.ctrl.prefs.unit;
    final isPlan = widget.ctrl.stageMode == StageMode.plan;
    final spaces = widget.ctrl.plan.layoutOf(room).spaces;
    final viewer = widget.ctrl.plan.viewerSpace(room, widget.ctrl.curId, widget.ctrl.viewSpace);

    final roomPills = <Widget>[
            PopupMenuButton<String>(
              tooltip: 'Change Room Type',
              onSelected: (id) => _pickRoom(context, id),
              itemBuilder: (_) => [
                for (final st in widget.ctrl.studios)
                  PopupMenuItem(
                    value: st.id,
                    child: Row(
                      children: [
                        Icon(st.id == room.studioId ? Icons.check_circle : Icons.meeting_room_outlined, size: 16, color: st.id == room.studioId ? PalCfg.accent : PalCfg.muted),
                        const SizedBox(width: 8),
                        Text(st.name),
                      ],
                    ),
                  ),
              ],
              child: _pillBox(Icons.meeting_room_outlined, widget.ctrl.curStudio.name, hasArrow: true),
            ),
            InkWell(
              onTap: () => _openDim(context),
              borderRadius: BorderRadius.circular(16),
              child: _pillBox(Icons.square_foot, widget.ctrl.plan.roomSize(widget.ctrl.preview ?? room, unit)),
            ),
    ];
    final viewTools = <Widget>[
            SegmentedButton<StageMode>(
              style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              segments: const [
                ButtonSegment(value: StageMode.plan, label: Text('Top Plan', style: TextStyle(fontSize: 11))),
                ButtonSegment(value: StageMode.wall, label: Text('Wall', style: TextStyle(fontSize: 11))),
              ],
              selected: {widget.ctrl.stageMode},
              onSelectionChanged: (v) => widget.ctrl.setMode(v.first),
            ),
            if (isPlan)
              SegmentedButton<int>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                segments: const [
                  ButtonSegment(value: 0, label: Text('All', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: 1, label: Text('Floor', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: 2, label: Text('Upper', style: TextStyle(fontSize: 11))),
                ],
                selected: {_topLevel},
                onSelectionChanged: (v) => setState(() => _topLevel = v.first),
              )
            else ...[
              SegmentedButton<WallFace>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                segments: const [
                  ButtonSegment(value: WallFace.north, label: Text('N', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: WallFace.east, label: Text('E', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: WallFace.south, label: Text('S', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: WallFace.west, label: Text('W', style: TextStyle(fontSize: 11))),
                ],
                selected: {widget.ctrl.wallFace},
                onSelectionChanged: (v) => widget.ctrl.setWall(v.first),
              ),
              SegmentedButton<bool>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                segments: const [
                  ButtonSegment(value: false, label: Text('Half Depth', style: TextStyle(fontSize: 11))),
                  ButtonSegment(value: true, label: Text('Full', style: TextStyle(fontSize: 11))),
                ],
                selected: {_fullDepth},
                onSelectionChanged: (v) => setState(() => _fullDepth = v.first),
              ),
            ],
            FilterChip(
              label: const Text('Floor Plan', style: TextStyle(fontSize: 11)),
              avatar: const Icon(Icons.square_foot, size: 14),
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              selected: widget.ctrl.maker,
              onSelected: (_) => widget.ctrl.toggleMaker(),
            ),
            if (!isPlan && spaces.length > 1)
              PopupMenuButton<String>(
                tooltip: 'Choose Space To View From',
                onSelected: widget.ctrl.setViewSpace,
                itemBuilder: (_) => [
                  for (final sp in spaces)
                    PopupMenuItem(
                      value: sp.id,
                      child: Row(children: [
                        Icon(sp.id == spaces[viewer].id ? Icons.check_circle : Icons.meeting_room_outlined, size: 16, color: sp.id == spaces[viewer].id ? PalCfg.accent : PalCfg.muted),
                        const SizedBox(width: 8),
                        Text(sp.name),
                      ]),
                    ),
                ],
                child: _pillBox(Icons.meeting_room_outlined, 'View from ${spaces[viewer].name}', hasArrow: true),
              ),
            if (!widget.ctrl.maker)
              FilterChip(
                label: Text(widget.ctrl.panMode ? 'Pan View' : 'Move Items', style: const TextStyle(fontSize: 11)),
                avatar: Icon(widget.ctrl.panMode ? Icons.pan_tool_outlined : Icons.touch_app_outlined, size: 14),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                selected: widget.ctrl.panMode,
                onSelected: (_) => widget.ctrl.togglePan(),
              ),
            if (!ui.isDesk && !ui.isWide)
              OutlinedButton.icon(
                onPressed: () => setState(() => _sheet = _sheet == 'down' ? 'mid' : 'down'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(_sheet != 'down' ? Icons.keyboard_arrow_down : Icons.add_box_outlined, size: 15),
                label: Text(_sheet != 'down' ? 'Expand' : 'Catalog', style: const TextStyle(fontSize: 11)),
              ),
    ];

    if (ui.isWide) {
      return Padding(
        padding: EdgeInsets.fromLTRB(ui.pad, 4, ui.pad, 4),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [...roomPills, ...viewTools]),
        ),
      );
    }
    // Phones get two lines that scroll sideways instead of three wrapped rows, so the stage
    // and catalog keep their space.
    Widget line(List<Widget> children) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: ui.pad, vertical: 3),
          child: Row(children: [
            for (int i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 6), children[i]],
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [line(roomPills), line(viewTools)]),
    );
  }

  Widget _pillBox(IconData icon, String text, {bool hasArrow = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: PalCfg.border)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: PalCfg.accent),
          const SizedBox(width: 5),
          Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PalCfg.ink)),
          if (hasArrow) const Icon(Icons.arrow_drop_down, size: 16, color: PalCfg.muted),
        ],
      ),
    );
  }

  Widget _buildBar(BuildContext context, StickerData s, UiCfg ui) { // 5 uniform plain-word actions for non-natives
    final item = widget.ctrl.itemById(s.itemId);
    if (item == null) return const SizedBox.shrink();
    final unit = widget.ctrl.prefs.unit;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(ui.pad, 6, ui.pad, 6),
      decoration: const BoxDecoration(
        color: PalCfg.surface,
        border: Border(top: BorderSide(color: PalCfg.border), bottom: BorderSide(color: PalCfg.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${item.name} • ${UnitCfg.fmtItem(item.wCm, item.dCm, item.hCm, unit)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: PalCfg.ink),
                ),
              ),
              if (!ui.isDesk)
                TextButton.icon(
                  onPressed: () => PropSht.show(context, widget.ctrl, s.id),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
                  icon: const Icon(Icons.straighten, size: 15),
                  label: const Text('Position', style: TextStyle(fontSize: 11)),
                ),
              IconButton(visualDensity: VisualDensity.compact, tooltip: 'Deselect', onPressed: () => widget.ctrl.pickSticker(null), icon: const Icon(Icons.close, size: 17, color: PalCfg.muted)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _actBtn(Icons.rotate_right, 'Turn', s.isLocked ? null : () => widget.ctrl.turnItem(s.id)),
              _actBtn(s.isLocked ? Icons.lock : Icons.lock_open, s.isLocked ? 'Unlock' : 'Lock', () => widget.ctrl.toggleLock(s.id), amber: s.isLocked),
              _actBtn(Icons.copy_outlined, 'Copy', () => widget.ctrl.copySticker(s.id)),
              _actBtn(Icons.shopping_bag_outlined, 'Shop', () => InfoSht.show(context, item, unit: unit), accent: true),
              _actBtn(Icons.delete_outline, 'Delete', s.isLocked ? null : () => widget.ctrl.cutSticker(s.id), warn: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actBtn(IconData icon, String label, VoidCallback? onTap, {bool accent = false, bool warn = false, bool amber = false}) {
    final disabled = onTap == null;
    final fg = disabled
        ? PalCfg.border
        : accent
            ? Colors.white
            : warn
                ? PalCfg.warn
                : amber
                    ? PalCfg.locked
                    : PalCfg.ink;
    final bg = accent ? PalCfg.accent : (amber ? const Color(0x14D97706) : PalCfg.bg);

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: accent ? PalCfg.accent : (amber ? PalCfg.locked : PalCfg.border)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(height: 2),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTray(BuildContext context, UiCfg ui) {
    final cats = ['All', ...{for (final i in widget.ctrl.items) i.cat}];
    final shown = _shownItems();

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(ui.pad, 6, ui.pad, 2),
          child: Row(
            children: [
              PopupMenuButton<String>(
                tooltip: 'Filter Category',
                onSelected: (c) => setState(() => _curCat = c),
                itemBuilder: (_) => [for (final c in cats) PopupMenuItem(value: c, child: Text(c))],
                child: _pillBox(Icons.category_outlined, _curCat, hasArrow: true),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Room Fit', style: TextStyle(fontSize: 11)),
                visualDensity: VisualDensity.compact,
                selected: _roomOnly,
                onSelected: (v) => setState(() => _roomOnly = v),
              ),
              const Spacer(),
              Text('${shown.length} items', style: const TextStyle(fontSize: 11, color: PalCfg.muted)),
            ],
          ),
        ),
        Expanded(
          child: RepaintBoundary( // isolates 20-card grid from stage rebuilds
            child: LayoutBuilder(
              builder: (context, box) {
                if (shown.isEmpty) return const Center(child: Text('No items match this filter', style: TextStyle(color: PalCfg.muted)));
                final grid = GridView.builder(
                  padding: EdgeInsets.all(ui.pad),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: ui.gridCols(box.maxWidth),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.86,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => _buildCard(context, shown[i]),
                );
                return ui.isWide ? grid : NotificationListener<ScrollNotification>(onNotification: _onListScroll, child: grid);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCard(BuildContext context, ItemData item) {
    return InkWell(
      onTap: () => _place(item),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: PalCfg.border)),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                InkWell(
                  onTap: () => InfoSht.show(context, item, unit: widget.ctrl.prefs.unit, onDrop: () => _place(item)),
                  child: const Icon(Icons.info_outline, size: 15, color: PalCfg.muted),
                ),
              ],
            ),
            Expanded(child: Art(item: item)),
            const SizedBox(height: 4),
            Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
            Text(UiCfg.fmtPeso(item.minPrice), style: const TextStyle(fontSize: 10, color: PalCfg.accent, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Future<void> _pickRoom(BuildContext context, String nextId) async {
    if (nextId == widget.ctrl.curRoom.studioId) return;
    final rule = widget.ctrl.prefs.switchRule;
    final latest = widget.ctrl.latestRoom(nextId);

    if (rule == SwitchRule.keepItems) {
      widget.ctrl.switchRoom(nextId, keepItems: true);
      return;
    }
    if (rule == SwitchRule.blank) {
      widget.ctrl.switchRoom(nextId, keepItems: false);
      return;
    }
    if (rule == SwitchRule.loadLast) {
      widget.ctrl.switchRoom(nextId, loadSaved: latest);
      return;
    }

    final hasItems = widget.ctrl.curRoom.stickers.isNotEmpty;
    if (!hasItems && latest == null) {
      widget.ctrl.switchRoom(nextId);
      return;
    }

    final target = widget.ctrl.studios.firstWhere((s) => s.id == nextId, orElse: () => widget.ctrl.curStudio);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Switch to ${target.name}?'),
        content: Text(
          hasItems
              ? 'What would you like to do with the furniture in this room?'
              : 'You have a saved ${target.name} ("${latest!.title}"). Load it?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          if (hasItems) ...[
            OutlinedButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.ctrl.switchRoom(nextId, keepItems: true);
              },
              child: const Text('Keep Furniture'),
            ),
            if (!widget.ctrl.isGuest)
              OutlinedButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await widget.ctrl.saveRoom();
                  widget.ctrl.switchRoom(nextId, loadSaved: latest);
                },
                child: const Text('Save & Switch'),
              ),
          ],
          if (latest != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.ctrl.switchRoom(nextId, loadSaved: latest);
              },
              child: Text('Load "${latest.title}"'),
            ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              widget.ctrl.switchRoom(nextId, keepItems: false);
            },
            child: const Text('Start Empty'),
          ),
        ],
      ),
    );
  }

  Future<void> _askNew(BuildContext context) async {
    final empty = widget.ctrl.curRoom.stickers.isEmpty && !widget.ctrl.hasDraft;
    if (empty) {
      widget.ctrl.newRoom(studioId: widget.ctrl.curRoom.studioId);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start Blank Room?'),
        content: const Text('Any changes you have not saved will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: PalCfg.warn), onPressed: () => Navigator.pop(ctx, true), child: const Text('Start empty')),
        ],
      ),
    );
    if (ok == true) widget.ctrl.newRoom(studioId: widget.ctrl.curRoom.studioId);
  }

  Future<void> _trySave(BuildContext context) async {
    if (widget.ctrl.isGuest) {
      if (widget.onAuth != null) {
        widget.onAuth!();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sign in required to save rooms')));
      }
      return;
    }
    await _openSave(context);
  }

  Future<void> _openSave(BuildContext context) async {
    String title = widget.ctrl.curRoom.title;
    bool pub = widget.ctrl.curRoom.isPublic;
    final canUpdate = widget.ctrl.isSaved;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(canUpdate ? 'Save Changes' : 'Save Room'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(initialValue: title, decoration: const InputDecoration(labelText: 'Room Name'), onChanged: (v) => title = v),
              const SizedBox(height: 12),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Share to Lookbooks', style: TextStyle(fontSize: 14)), value: pub, onChanged: (v) => setDlg(() => pub = v)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            if (canUpdate)
              OutlinedButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  widget.ctrl.setTitle(title);
                  widget.ctrl.setPublic(pub);
                  final ok = await widget.ctrl.saveRoom(asNew: true);
                  if (context.mounted && ok) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved copy "${widget.ctrl.curRoom.title}"')));
                  }
                },
                child: const Text('Save as Copy'),
              ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                widget.ctrl.setTitle(title);
                widget.ctrl.setPublic(pub);
                final ok = await widget.ctrl.saveRoom(asNew: !canUpdate);
                if (context.mounted && ok) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "${widget.ctrl.curRoom.title}"')));
                }
              },
              child: Text(canUpdate ? 'Update' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openDim(BuildContext context) async {
    final unit = widget.ctrl.prefs.unit;
    final r = widget.ctrl.curRoom;
    String rawW = UnitCfg.toInput(r.roomW, unit).toStringAsFixed(0);
    String rawD = UnitCfg.toInput(r.roomD, unit).toStringAsFixed(0);
    String rawH = UnitCfg.toInput(r.ceilH, unit).toStringAsFixed(0);
    final uTag = UnitCfg.inputTag(unit);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Room Dimensions'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(initialValue: rawW, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Width ($uTag)'), onChanged: (v) => rawW = v),
            const SizedBox(height: 8),
            TextFormField(initialValue: rawD, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Depth ($uTag)'), onChanged: (v) => rawD = v),
            const SizedBox(height: 8),
            TextFormField(initialValue: rawH, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Ceiling Height ($uTag)'), onChanged: (v) => rawH = v),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final w = double.tryParse(rawW.trim());
              final d = double.tryParse(rawD.trim());
              final h = double.tryParse(rawH.trim());
              if (w != null && d != null && h != null) {
                widget.ctrl.setRoomDim(UnitCfg.fromInput(w, unit), UnitCfg.fromInput(d, unit), UnitCfg.fromInput(h, unit));
              }
              Navigator.pop(ctx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  Future<void> _openPrefs(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: widget.ctrl,
        builder: (context, _) {
          final p = widget.ctrl.prefs;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Planner Settings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Measurement Units'),
                    trailing: SegmentedButton<UnitKind>(
                      segments: const [
                        ButtonSegment(value: UnitKind.metric, label: Text('Metric')),
                        ButtonSegment(value: UnitKind.imperial, label: Text('Imperial')),
                      ],
                      selected: {p.unit},
                      onSelectionChanged: (v) => widget.ctrl.setPrefs(p.copyWith(unit: v.first)),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Snap to Grid (${p.unit == UnitKind.metric ? "5 cm" : "2 in"})'),
                    value: p.snapOn,
                    onChanged: (v) => widget.ctrl.setPrefs(p.copyWith(snapOn: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Blueprint Grid'),
                    value: p.showGrid,
                    onChanged: (v) => widget.ctrl.setPrefs(p.copyWith(showGrid: v)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openCap(BuildContext context) async {
    String rawCap = widget.ctrl.curRoom.budgetCap?.toStringAsFixed(0) ?? '';
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Room Budget Cap'),
        content: TextFormField(
          initialValue: rawCap,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Max Budget (₱)', hintText: 'e.g. 25000'),
          onChanged: (v) => rawCap = v,
        ),
        actions: [
          TextButton(
            onPressed: () {
              widget.ctrl.setBudget(null);
              Navigator.pop(ctx);
            },
            child: const Text('Clear'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(rawCap.trim());
              widget.ctrl.setBudget(parsed != null && parsed > 0 ? parsed : null);
              Navigator.pop(ctx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  void _openList(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: widget.ctrl,
        builder: (context, _) {
          final topDown = [...widget.ctrl.curRoom.stickers]..sort((a, b) => b.zIdx.compareTo(a.zIdx));
          if (topDown.isEmpty) return const SizedBox(height: 140, child: Center(child: Text('No items placed yet')));
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: topDown.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final s = topDown[i];
              final item = widget.ctrl.itemById(s.itemId);
              return ListTile(
                selected: s.id == widget.ctrl.curId,
                leading: SizedBox(width: 40, height: 40, child: item == null ? null : Art(item: item)),
                title: Text(item?.name ?? s.itemId),
                subtitle: Text('${s.rotDeg}°${s.isLocked ? " • Locked" : ""}'),
                trailing: IconButton(
                  icon: Icon(s.isLocked ? Icons.lock : Icons.lock_open, size: 18, color: s.isLocked ? PalCfg.locked : PalCfg.muted),
                  onPressed: () => widget.ctrl.toggleLock(s.id),
                ),
                onTap: () {
                  widget.ctrl.pickSticker(s.id);
                  Navigator.pop(context);
                },
              );
            },
          );
        },
      ),
    );
  }
}