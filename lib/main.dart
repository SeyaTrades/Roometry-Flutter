import 'dart:ui';
import 'package:flutter/material.dart';
import 'core/app_cfg.dart';
import 'data/app_ctrl.dart';
import 'data/app_repo.dart';
import 'scrns/nav_scrn.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized(); // the catalog is read from the asset bundle at start-up
  final ctrl = AppCtrl(
    authRepo: AuthDisk(),
    itemRepo: ItemDisk(),
    roomRepo: RoomDisk(),
    prefRepo: PrefDisk(),
  );
  ctrl.initApp();
  runApp(RoometryApp(ctrl: ctrl));
}

class RoometryApp extends StatelessWidget {
  final AppCtrl ctrl;

  const RoometryApp({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Roometry',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad}, // allows mouse drag on web lists
      ),
      theme: ThemeData(
        scaffoldBackgroundColor: PalCfg.bg,
        colorScheme: ColorScheme.fromSeed(seedColor: PalCfg.accent),
        useMaterial3: true,
      ),
      home: NavScrn(ctrl: ctrl),
    );
  }
}