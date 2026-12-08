import 'dart:async';

import 'package:app/src/app.dart';
import 'package:app/src/orientation.dart';
import 'package:app/src/real_platform.dart';
import 'package:app/src/switches.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Starts Coquí: the switches of the page's address, read once, and the real platform.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // A phone is upright until a video asks otherwise; the web build makes no call.
  if (!kIsWeb) unawaited(SystemChrome.setPreferredOrientations(uprightOnly));
  final switches = AppSwitches.fromQuery(Uri.base.queryParameters);
  runApp(CoquiApp(platform: realPlatform(switches), switches: switches));
}
