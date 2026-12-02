// Floor Plan Maker: room shapes, attached spaces, doors and windows, and what is selected.
import 'package:flutter/material.dart';
import '../core/app_cfg.dart';
import '../data/app_ctrl.dart';
import '../data/app_data.dart';
import '../plan/geometry.dart';
import '../plan/planner.dart';

const _names = {'N': 'North', 'E': 'East', 'S': 'South', 'W': 'West'};
const _shapes = [('rect', 'Rectangle'), ('l', 'L-Shape'), ('u', 'U-Shape'), ('t', 'T-Shape')];

class FloorPlanPanel extends StatelessWidget {
  final AppCtrl ctrl;
  const FloorPlanPanel({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    final room = ctrl.curRoom, P = ctrl.plan, unit = ctrl.prefs.unit, pick = ctrl.pick;
    final lay = P.layoutOf(room);
    final untouched = room.spaces == null && room.openings == null;
    final nudge = unit == UnitKind.metric ? 10.0 : 10.16;
    final wall = P.pickedWall(room, pick);
    final space = pick != null && pick.kind == 'space' ? lay.spaces.indexWhere((s) => s.id == pick.id) : -1;
    final opening = pick != null && pick.kind == 'opening' ? lay.openings.where((o) => o.id == pick.id).firstOrNull : null;
    final target = space >= 0 ? space : (wall?.s ?? 0);

    ({int s, int e, double t0, double t1}) pieceOf() {
      final e = wall!.e;
      final a = tOf(e, pick!.c0), b = tOf(e, pick.c1);
      return (s: wall.s, e: e.i, t0: a < b ? a : b, t1: a < b ? b : a);
    }

    Widget valueRow(String label, double cm, void Function(double cm) apply) => _Line(
          label: label,
          child: _chip(UnitCfg.fmtGap(cm, unit), () => _editValue(context, label, cm, apply)),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: Text('Floor Plan Maker', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: PalCfg.ink))),
          FilledButton(
            onPressed: () => ctrl.toggleMaker(false),
            style: FilledButton.styleFrom(backgroundColor: PalCfg.accent, visualDensity: VisualDensity.compact),
            child: const Text('Done'),
          ),
        ]),
        const SizedBox(height: 10),
        _Section(title: 'Room Shapes', children: [
          _hint('Applies to ${lay.spaces[target].name}. Pick a shape, then fine-tune it by dragging the walls.'),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final (kind, label) in _shapes) _chip(label, () => ctrl.planShape(target, kind))]),
        ]),
        _Section(title: 'Add Space', children: [
          FilledButton.tonalIcon(onPressed: () => AddSpaceSheet.show(context, ctrl), icon: const Icon(Icons.add_box_outlined, size: 18), label: const Text('Add Attached Space')),
          _hint('Attach another room to any outside wall to make L, T, U or stepped plans.'),
        ]),
        _Section(title: 'Windows & Openings', children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final kind in ['window', 'door', 'opening']) _chip('Add ${Planner.openingLabel[kind]}', () => ctrl.planAddOpening(kind)),
          ]),
          _hint(wall != null ? 'Added to the selected wall.' : 'Tap a wall first to choose where it goes, otherwise the longest wall is used.'),
        ]),
        if (wall != null)
          _Section(title: 'Selected Wall', children: [
            _hint('${_names[wall.e.wall]}-facing wall of ${lay.spaces[wall.s].name}'),
            _Line(label: 'Length (this segment)', child: _bold(UnitCfg.fmtGap(pick!.c1 - pick.c0, unit))),
            _Line(label: wall.e.dir == 'h' ? 'Distance from north edge' : 'Distance from west edge', child: _bold(UnitCfg.fmtGap(pick.coord, unit))),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _btn('Push Out', () {
                final p = pieceOf();
                ctrl.planSection(p.s, p.e, p.t0, p.t1, nudge);
              }),
              _btn('Pull In', () {
                final p = pieceOf();
                ctrl.planSection(p.s, p.e, p.t0, p.t1, -nudge);
              }),
              _chip('Whole Wall', () => ctrl.setPick(PlanPick.wall(pick.dir, pick.coord, wall.e.lo, wall.e.hi))),
            ]),
            _hint('Drag a dot on the wall to move just that section, or drag the wall itself to move all of it.'),
          ]),
        if (opening != null)
          _Section(title: 'Selected ${Planner.openingLabel[opening.kind]}', children: [
            valueRow('Width', opening.w, (cm) => ctrl.planSetOpening(opening.id, (o) => o.copyWith(w: cm))),
            if (opening.kind != 'opening') valueRow('Height', opening.h, (cm) => ctrl.planSetOpening(opening.id, (o) => o.copyWith(h: cm))),
            if (opening.kind == 'window') valueRow('Height Above Floor', opening.sill, (cm) => ctrl.planSetOpening(opening.id, (o) => o.copyWith(sill: cm))),
            valueRow(
              opening.dir == 'h' ? 'Distance from West' : 'Distance from North',
              opening.dir == 'h' ? opening.x : opening.y,
              (cm) => ctrl.planSetOpening(opening.id, (o) => o.dir == 'h' ? o.copyWith(x: cm) : o.copyWith(y: cm)),
            ),
            if (opening.kind == 'door')
              Wrap(spacing: 6, runSpacing: 6, children: [
                _btn(opening.swing == 'in' ? 'Swing Outward' : 'Swing Inward', () => ctrl.planSetOpening(opening.id, (o) => o.copyWith(swing: o.swing == 'in' ? 'out' : 'in'))),
                _btn('Flip Hinge', () => ctrl.planSetOpening(opening.id, (o) => o.copyWith(hinge: o.hinge == 'start' ? 'end' : 'start'))),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => ctrl.planRemoveOpening(opening.id),
                style: TextButton.styleFrom(foregroundColor: PalCfg.warn),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Remove'),
              ),
            ),
            _hint(opening.kind == 'window'
                ? 'Drag it along the wall, or onto another wall, to move it.'
                : 'Drag it along a wall or onto another wall, or drop it in an open part of the room to put up a wall there with the door in it.'),
          ]),
        if (space >= 0)
          _Section(title: 'Selected: ${lay.spaces[space].name}', children: [
            _Line(label: 'Floor area', child: _bold(P.areaText(lay.polys[space], unit))),
            if (lay.spaces.length > 1)
              Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _btn('Add Door Between Rooms', () => ctrl.planLink(space)),
                TextButton.icon(
                  onPressed: () => _confirm(
                    context,
                    title: 'Remove ${lay.spaces[space].name}?',
                    message: 'Furniture inside it moves onto the remaining floor.',
                    yes: 'Remove',
                    onYes: () => ctrl.planRemoveSpace(space),
                  ),
                  style: TextButton.styleFrom(foregroundColor: PalCfg.warn),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Remove Space'),
                ),
              ]),
          ]),
        _Section(title: 'Dimensions', children: [
          _Line(label: 'Overall', child: _bold(P.roomSize(ctrl.preview ?? room, unit))),
          for (int i = 0; i < lay.spaces.length; i++)
            _Line(label: lay.spaces[i].name, child: _chip(P.areaText(lay.spaces[i].poly, unit), () => ctrl.setPick(PlanPick.space(lay.spaces[i].id)), selected: space == i)),
          _Line(label: 'Doors and windows', child: _bold('${lay.openings.length}')),
        ]),
        _Section(title: 'Start Over', children: [
          OutlinedButton.icon(
            onPressed: untouched
                ? null
                : () => _confirm(
                      context,
                      title: 'Reset floor plan?',
                      message:
                          'Do you want to reset the floor plan? The room goes back to its original shape with its own doors and windows. Furniture in the parts that are removed is deleted; furniture in the original room stays.',
                      no: 'No',
                      yes: 'Yes',
                      onYes: ctrl.planReset,
                    ),
            style: OutlinedButton.styleFrom(foregroundColor: PalCfg.warn),
            icon: const Icon(Icons.close, size: 18),
            label: const Text('Reset Floor Plan'),
          ),
          _hint(untouched ? 'The floor plan is already the original layout.' : 'Puts the room back to its original shape. Furniture outside it is removed.'),
        ]),
      ],
    );
  }

  Future<void> _editValue(BuildContext context, String title, double cm, void Function(double cm) apply) async {
    final unit = ctrl.prefs.unit;
    String raw = UnitCfg.toInput(cm, unit).toStringAsFixed(unit == UnitKind.metric ? 0 : 1);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: raw,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Value (${UnitCfg.inputTag(unit)})'),
          onChanged: (v) => raw = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(raw.trim());
              Navigator.pop(ctx);
              if (v != null && v >= 0) apply(UnitCfg.fromInput(v, unit));
            },
            child: const Text('Set'),
          ),
        ],
      ),
    );
  }
}

Future<void> _confirm(BuildContext context, {required String title, required String message, String no = 'Cancel', required String yes, required VoidCallback onYes}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: PalCfg.warn), onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  if (ok == true) onYes();
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: PalCfg.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: PalCfg.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: PalCfg.ink)),
          for (final c in children) ...[const SizedBox(height: 8), c],
        ]),
      );
}

class _Line extends StatelessWidget {
  final String label;
  final Widget child;
  const _Line({required this.label, required this.child});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: PalCfg.muted))),
        child,
      ]);
}

Widget _hint(String text) => Text(text, style: const TextStyle(fontSize: 11, color: PalCfg.muted));
Widget _bold(String text) => Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: PalCfg.ink));
Widget _btn(String label, VoidCallback onTap) => OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12), textStyle: const TextStyle(fontSize: 12)),
      child: Text(label),
    );
Widget _chip(String label, VoidCallback onTap, {bool selected = false}) => ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, color: selected ? Colors.white : PalCfg.ink)),
      selected: selected,
      showCheckmark: false,
      selectedColor: PalCfg.accent,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );

/// The Add Space sheet: choose a wall, a shape and a size.
class AddSpaceSheet extends StatefulWidget {
  final AppCtrl ctrl;
  const AddSpaceSheet({super.key, required this.ctrl});

  static void show(BuildContext context, AppCtrl ctrl) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: PalCfg.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
        builder: (_) => AddSpaceSheet(ctrl: ctrl),
      );

  @override
  State<AddSpaceSheet> createState() => _AddSpaceSheetState();
}

class _AddSpaceSheetState extends State<AddSpaceSheet> {
  String? _choice;
  String _shape = 'rect';
  late final TextEditingController _w, _d;
  bool _door = true;

  AppCtrl get ctrl => widget.ctrl;

  List<({int s, Edge e, String id, double free})> _choices() {
    final room = ctrl.curRoom, P = ctrl.plan, lay = P.layoutOf(room), pieces = P.wallPieces(room);
    return [
      for (int s = 0; s < lay.edges.length; s++)
        for (final e in lay.edges[s])
          () {
            final p = pieces.where((q) => q.s == s && q.e.i == e.i).firstOrNull;
            final free = p == null ? 0.0 : p.open.fold(0.0, (sum, sp) => sum + sp[1] - sp[0]);
            return (s: s, e: e, id: '$s:${e.i}', free: free);
          }(),
    ].where((c) => c.free >= 40).toList();
  }

  ({int s, Edge e, String id, double free})? _first(List<({int s, Edge e, String id, double free})> choices) {
    final preferred = ctrl.plan.pickedWall(ctrl.curRoom, ctrl.pick);
    if (preferred != null) {
      final hit = choices.where((c) => c.s == preferred.s && c.e.i == preferred.e.i).firstOrNull;
      if (hit != null) return hit;
    }
    if (choices.isEmpty) return null;
    return ([...choices]..sort((a, b) => b.free.compareTo(a.free))).first;
  }

  @override
  void initState() {
    super.initState();
    final first = _first(_choices());
    _choice = first?.id;
    final unit = ctrl.prefs.unit;
    final len = first == null ? 300.0 : (first.e.len < 300 ? first.e.len : 300.0);
    _w = TextEditingController(text: UnitCfg.toInput(len, unit).round().toString());
    _d = TextEditingController(text: UnitCfg.toInput(200, unit).round().toString());
  }

  @override
  void dispose() {
    _w.dispose();
    _d.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = ctrl.prefs.unit, lay = ctrl.plan.layoutOf(ctrl.curRoom);
    final choices = _choices();
    final picked = choices.where((c) => c.id == _choice).firstOrNull ?? _first(choices);
    final tag = UnitCfg.inputTag(unit);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: picked == null
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('There is no free outside wall to attach to.'),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
              ])
            : SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: PalCfg.border, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 12),
                  const Text('Add Attached Space', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: PalCfg.ink)),
                  const SizedBox(height: 12),
                  _hint('Attach to'),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final c in choices)
                      _chip('${_names[c.e.wall]} wall of ${lay.spaces[c.s].name} (${UnitCfg.fmtGap(c.e.len, unit)})', () => setState(() => _choice = c.id), selected: c.id == picked.id),
                  ]),
                  const SizedBox(height: 12),
                  _hint('Shape'),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: [for (final (k, l) in _shapes) ButtonSegment(value: k, label: Text(l, style: const TextStyle(fontSize: 12)))],
                    selected: {_shape},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => setState(() => _shape = v.first),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: _w, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Width along the wall ($tag)')),
                  const SizedBox(height: 8),
                  TextField(controller: _d, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Depth away from the wall ($tag)')),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _door,
                    activeThumbColor: PalCfg.accent,
                    onChanged: (v) => setState(() => _door = v),
                    title: const Text('Add a door in the shared wall (drag it where you want it)', style: TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(height: 6),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: PalCfg.accent),
                      onPressed: () {
                        final w = double.tryParse(_w.text.trim()), d = double.tryParse(_d.text.trim());
                        final wc = w == null ? null : UnitCfg.fromInput(w, unit), dc = d == null ? null : UnitCfg.fromInput(d, unit);
                        if (wc == null || dc == null || wc < 100 || dc < 100) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A space must be at least 1 m each way.')));
                          return;
                        }
                        Navigator.pop(context);
                        ctrl.planAddSpace(picked.s, picked.e.i, _shape, wc, dc, (picked.e.len - wc) / 2, door: _door);
                      },
                      child: const Text('Add Space'),
                    ),
                  ]),
                ]),
              ),
      ),
    );
  }
}
