import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/auth/app_state.dart';
import 'core/push/fallback.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  runApp(AgentConnectApp(state: state));
  await state.init();
}

/// Android's background check where server push can't be used, run by
/// `BackgroundPoll.kt` in an engine of its own while the app is not running
/// (see `lib/core/push/fallback.dart`). No UI.
@pragma('vm:entry-point')
Future<void> backgroundPoll() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await runHeadlessPoll();
}
