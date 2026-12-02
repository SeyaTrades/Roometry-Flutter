import 'package:flutter/material.dart';
import '../core/app_cfg.dart';
import '../data/app_ctrl.dart';
import '../data/app_data.dart';
import '../stage/art.dart';
import '../stage/info_sht.dart';
import '../stage/room_view.dart';

const double _page = 1240; // widest the Discover page grows before it centres

class ExploreScrn extends StatefulWidget { // searchable catalog + community lookbook feed
  final AppCtrl ctrl;
  final VoidCallback onStudio;

  const ExploreScrn({super.key, required this.ctrl, required this.onStudio});

  @override
  State<ExploreScrn> createState() => _ExploreScrnState();
}

class _ExploreScrnState extends State<ExploreScrn> {
  int _tabMode = 0; // 0 = catalog, 1 = lookbooks
  StageMode _bookView = StageMode.wall;
  String _curStyle = 'All';
  String _query = '';

  List<ItemData> _shownItems() {
    final q = _query.trim().toLowerCase();
    return widget.ctrl.items.where((item) {
      final styleOk = _curStyle == 'All' || item.styles.contains(_curStyle);
      final qOk = '${item.name} ${item.cat}'.toLowerCase().contains(q);
      return styleOk && qOk;
    }).toList();
  }

  // A centred strip that lines up with the grid below it.
  Widget _bar(UiCfg ui, Widget child, {double top = 8, double bottom = 4}) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _page),
          child: SizedBox(width: double.infinity, child: Padding(padding: EdgeInsets.fromLTRB(ui.pad, top, ui.pad, bottom), child: child)),
        ),
      );

  // Equal-width cards that wrap, centred up to the page width.
  Widget _grid<T>(UiCfg ui, List<T> data, int Function(double w) columns, double gap, String empty, Widget Function(T entry) render) {
    if (data.isEmpty) return Center(child: Text(empty, style: const TextStyle(color: PalCfg.muted)));
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth.clamp(0.0, _page);
      final cols = columns(width);
      final cell = ((width - 2 * ui.pad - (cols - 1) * gap - 0.5) / cols).clamp(1.0, double.infinity);
      return SingleChildScrollView(
        child: Center(
          child: SizedBox(
            width: width,
            child: Padding(
              padding: EdgeInsets.all(ui.pad),
              child: Wrap(spacing: gap, runSpacing: gap, children: [for (final e in data) SizedBox(width: cell, child: render(e))]),
            ),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = UiCfg.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: widget.ctrl,
        builder: (context, _) {
          if (widget.ctrl.inLoad) return const Center(child: CircularProgressIndicator());
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(
                ui,
                top: ui.pad,
                bottom: 6,
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Discover', style: TextStyle(fontSize: ui.isSlim ? 22 : 26, fontWeight: FontWeight.w700, color: PalCfg.ink)),
                        const SizedBox(height: 2),
                        Text(
                          _tabMode == 0 ? 'Browse every piece, compare store prices, and place it in your room.' : 'Ready-made rooms. Remix one to start from it.',
                          style: const TextStyle(fontSize: 13, color: PalCfg.muted),
                        ),
                      ],
                    ),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Catalog', style: TextStyle(fontSize: 13))),
                        ButtonSegment(value: 1, label: Text('Lookbooks', style: TextStyle(fontSize: 13))),
                      ],
                      selected: {_tabMode},
                      onSelectionChanged: (v) => setState(() => _tabMode = v.first),
                    ),
                  ],
                ),
              ),
              Expanded(child: _tabMode == 0 ? _buildCat(context, ui) : _buildBooks(context, ui)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCat(BuildContext context, UiCfg ui) {
    final styles = ['All', ...{for (final i in widget.ctrl.items) ...i.styles}];
    final shown = _shownItems();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bar(
          ui,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search furniture or category...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                        filled: true,
                        fillColor: PalCfg.surface,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: PalCfg.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: PalCfg.border)),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text('${shown.length} ${shown.length == 1 ? 'item' : 'items'}', style: const TextStyle(fontSize: 12, color: PalCfg.muted)),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final st in styles)
                ChoiceChip(
                  label: Text(st, style: TextStyle(fontSize: 11, color: _curStyle == st ? Colors.white : PalCfg.ink)),
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  selectedColor: PalCfg.accent,
                  selected: _curStyle == st,
                  onSelected: (_) => setState(() => _curStyle = st),
                ),
            ]),
          ]),
        ),
        Expanded(
          child: _grid<ItemData>(ui, shown, (w) => w < 560 ? 2 : (w / 240).floor().clamp(2, 5), ui.isSlim ? 10 : 16, 'No matching furniture found',
              (i) => _ItemCard(item: i, ctrl: widget.ctrl, slim: ui.isSlim, onStudio: widget.onStudio)),
        ),
      ],
    );
  }

  Widget _buildBooks(BuildContext context, UiCfg ui) {
    final books = widget.ctrl.lookbooks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bar(
          ui,
          Row(children: [
            const Text('Preview:', style: TextStyle(fontSize: 12, color: PalCfg.muted)),
            const SizedBox(width: 8),
            for (final (v, label) in [(StageMode.wall, 'North Wall'), (StageMode.plan, 'Top Plan')]) ...[
              ChoiceChip(
                label: Text(label, style: TextStyle(fontSize: 11, color: _bookView == v ? Colors.white : PalCfg.ink)),
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                selectedColor: PalCfg.accent,
                selected: _bookView == v,
                onSelected: (_) => setState(() => _bookView = v),
              ),
              const SizedBox(width: 6),
            ],
            const Spacer(),
            Text('${books.length} rooms', style: const TextStyle(fontSize: 12, color: PalCfg.muted)),
          ]),
        ),
        Expanded(child: _grid<RoomData>(ui, books, (w) => w >= 1000 ? 3 : (w >= 640 ? 2 : 1), 16, 'No community lookbooks yet', (r) => _bookCard(context, r))),
      ],
    );
  }

  Widget _bookCard(BuildContext context, RoomData room) {
    final studio = widget.ctrl.studios.firstWhere((s) => s.id == room.studioId, orElse: () => widget.ctrl.curStudio);
    final unit = widget.ctrl.prefs.unit;
    double est = 0;
    for (final s in room.stickers) {
      est += widget.ctrl.itemById(s.itemId)?.minPrice ?? 0;
    }

    return Container(
      decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: PalCfg.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1.5,
            child: RoomView(room: room, studio: studio, planner: widget.ctrl.plan, mode: _bookView, unit: unit, readOnly: true),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(room.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text('${studio.name} • ${widget.ctrl.plan.roomSize(room, unit)}', style: const TextStyle(fontSize: 11, color: PalCfg.muted)),
                Text('${room.stickers.length} items • Est. ${UiCfg.fmtPeso(est)}', style: const TextStyle(fontSize: 12, color: PalCfg.accent, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        widget.ctrl.cloneRoom(room);
                        widget.onStudio();
                      },
                      style: FilledButton.styleFrom(backgroundColor: PalCfg.accent),
                      icon: const Icon(Icons.copy_all_outlined, size: 16),
                      label: const Text('Remix'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => ShopSht.show(context, room, widget.ctrl),
                      icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                      label: const Text('Shop Look'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemCard extends StatefulWidget {
  final ItemData item;
  final AppCtrl ctrl;
  final bool slim;
  final VoidCallback onStudio;
  const _ItemCard({required this.item, required this.ctrl, required this.slim, required this.onStudio});

  @override
  State<_ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<_ItemCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final i = widget.item, slim = widget.slim, unit = widget.ctrl.prefs.unit;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: PalCfg.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: _hover ? PalCfg.accent : PalCfg.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => InfoSht.show(context, i, unit: unit, onDrop: () {
            widget.ctrl.dropSticker(i);
            widget.onStudio();
          }),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(aspectRatio: 300 / 222, child: ColoredBox(color: const Color(0xFFF1EEE7), child: Art(item: i))),
            Padding(
              padding: EdgeInsets.all(slim ? 10 : 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: slim ? 13 : 15, fontWeight: FontWeight.w700, color: PalCfg.ink)),
                const SizedBox(height: 3),
                Text('${i.cat} • ${UnitCfg.fmtItem(i.wCm, i.dCm, i.hCm, unit)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: PalCfg.muted)),
                const SizedBox(height: 6),
                Row(children: [
                  Text(UiCfg.fmtPeso(i.minPrice), style: TextStyle(fontSize: slim ? 13 : 15, fontWeight: FontWeight.w700, color: PalCfg.accent)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(i.styles.take(2).join(' · '), textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: PalCfg.muted)),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
