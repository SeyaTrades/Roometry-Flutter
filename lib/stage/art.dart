import 'package:flutter/material.dart';
import '../data/app_data.dart';
import 'shape_draw.dart';

/// Furniture artwork, the same pictures the React Native app uses:
/// `assets/art/<shapeKey>_<front|side|back|card|plan|upper>.png`.
class Art extends StatelessWidget {
  final ItemData item;
  final String variant;
  final BoxFit fit;
  const Art({super.key, required this.item, this.variant = 'card', this.fit = BoxFit.fill});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/art/${item.shapeKey}_$variant.png',
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => switch (variant) {
          'plan' || 'upper' => FootDraw(shapeKey: item.shapeKey, zone: item.zone, isUpper: variant == 'upper'),
          'side' => ItemDraw(shapeKey: item.shapeKey, face: ViewFace.side),
          'back' => ItemDraw(shapeKey: item.shapeKey, face: ViewFace.back),
          _ => ItemDraw(shapeKey: item.shapeKey),
        },
      );
}
