import 'dart:ui';
import 'package:flutter/material.dart';
import 'core/app_cfg.dart';
import 'data/app_ctrl.dart';
import 'data/app_repo.dart';
import 'data/cloud_repo.dart';
import 'scrns/auth_scrn.dart';
import 'scrns/nav_scrn.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized(); // the catalog is read from the asset bundle at start-up
  await CloudCfg.start(); // also brings back the account that was signed in last time
  final ctrl = AppCtrl(
    authRepo: AuthCloud(),
    itemRepo: ItemDisk(),
    roomRepo: RoomCloud(),
    prefRepo: PrefCloud(),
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
      // The sign-in page comes first; once signed in, the planner opens with that account's rooms.
      home: ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          if (ctrl.inLoad) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          if (ctrl.isGuest) return LoginScrn(ctrl: ctrl);
          return NavScrn(key: ValueKey(ctrl.curUser!.id), ctrl: ctrl);
        },
      ),
    );
  }
}