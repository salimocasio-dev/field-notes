import 'dart:io';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// family -> {weight: asset} for the `flutter:` -> `fonts:` section of
/// pubspec.yaml, plus every family name and asset path in file order (so a
/// repeat is seen, which a map would hide).
({
  Map<String, Map<int, String>> byFamily,
  List<String> families,
  List<String> assets,
})
_readFonts() {
  final byFamily = <String, Map<int, String>>{};
  final families = <String>[];
  final assets = <String>[];
  var inFlutter = false;
  var inFonts = false;
  String? family;
  String? asset;
  for (final line in File('pubspec.yaml').readAsLinesSync()) {
    if (line.isNotEmpty && !line.startsWith(' ') && !line.startsWith('#')) {
      inFlutter = line.trim() == 'flutter:';
      inFonts = false;
      continue;
    }
    if (!inFlutter) continue;
    final t = line.trim();
    if (t == 'fonts:') {
      inFonts = true;
      continue;
    }
    if (!inFonts || t.isEmpty || t.startsWith('#')) continue;
    if (t.startsWith('- family:')) {
      family = t.substring('- family:'.length).trim();
      families.add(family);
      byFamily.putIfAbsent(family, () => <int, String>{});
      asset = null;
    } else if (t.startsWith('- asset:')) {
      asset = t.substring('- asset:'.length).trim();
      assets.add(asset);
    } else if (t.startsWith('weight:') && family != null && asset != null) {
      byFamily[family]![int.parse(t.substring('weight:'.length).trim())] =
          asset;
      asset = null;
    }
  }
  return (byFamily: byFamily, families: families, assets: assets);
}

List<String> _repeats(List<String> items) {
  final seen = <String>{};
  final repeated = <String>{};
  for (final item in items) {
    if (!seen.add(item)) repeated.add(item);
  }
  return repeated.toList()..sort();
}

void main() {
  final fonts = _readFonts();

  test('no font asset path is declared more than once', () {
    expect(fonts.assets, isNotEmpty);
    final repeated = _repeats(fonts.assets);
    expect(
      repeated,
      isEmpty,
      reason:
          'declared more than once, so the web build fetches each twice: '
          '${repeated.join(', ')}',
    );
  });

  test('no family is declared more than once or starts with packages/', () {
    final repeated = _repeats(fonts.families);
    expect(repeated, isEmpty, reason: 'declared more than once: $repeated');
    final prefixed = fonts.families
        .where((f) => f.startsWith('packages/'))
        .toList();
    expect(
      prefixed,
      isEmpty,
      reason: 'Flutter adds packages/coqui_ui/ itself: $prefixed',
    );
  });

  test('declared families are exactly Roboto and the Noche families', () {
    expect(
      fonts.byFamily,
      equals({'Roboto': coquiFontFiles, ...nocheFontFiles}),
    );
  });

  test('every declared asset file exists on disk', () {
    final missing = fonts.assets.where((a) => !File(a).existsSync()).toList();
    expect(missing, isEmpty, reason: 'missing: $missing');
  });
}
