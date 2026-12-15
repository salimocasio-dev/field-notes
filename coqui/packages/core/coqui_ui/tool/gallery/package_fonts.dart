/// Registers coqui_ui's fonts under the names an app sees them by.
///
/// The pubspec declares each family once. In an app that depends on coqui_ui
/// Flutter names it `packages/coqui_ui/<family>`, which is what
/// `TextStyle(package: 'coqui_ui')` asks for. In this package's own gallery
/// coqui_ui is the app, so the names carry no prefix; this loads the same
/// files under the prefixed names so the gallery finds them, without the
/// pubspec declaring (and the web build fetching) every file twice.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart' show AssetBundle, FontLoader, rootBundle;

Future<void> loadPackageFonts([AssetBundle? bundle]) async {
  final source = bundle ?? rootBundle;
  final families = <String, Map<int, String>>{
    'Roboto': coquiFontFiles,
    ...nocheFontFiles,
  };
  for (final entry in families.entries) {
    final loader = FontLoader('packages/coqui_ui/${entry.key}');
    for (final path in entry.value.values) {
      loader.addFont(source.load(path));
    }
    await loader.load();
  }
}
