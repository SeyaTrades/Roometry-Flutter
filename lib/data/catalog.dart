// The shared Roometry catalog: room types, 100 pieces of furniture with store links, and the
// lookbooks. It is the same file the React Native app ships (assets/catalog.json).
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'app_data.dart';

class Catalog {
  final List<StudioRef> studios;
  final List<ItemData> items;
  final List<RoomData> lookbooks;
  const Catalog(this.studios, this.items, this.lookbooks);

  factory Catalog.parse(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    List<Map<String, dynamic>> list(String key) => [for (final e in m[key] as List) Map<String, dynamic>.from(e as Map)];
    return Catalog(
      [for (final s in list('studios')) StudioRef.fromCatalog(s)],
      [for (final i in list('items')) ItemData.fromCatalog(i)],
      [for (final l in list('lookbooks')) RoomData.fromCatalog(l)],
    );
  }

  static Future<Catalog>? _loading;
  static Future<Catalog> load() => _loading ??= rootBundle.loadString('assets/catalog.json').then(Catalog.parse);
}
