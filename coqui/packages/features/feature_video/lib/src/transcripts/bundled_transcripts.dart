/// Loads bundled transcript assets shipped inside `feature_video`.
library;

import 'package:flutter/services.dart';

const String _packageAssetPrefix = 'packages/feature_video/';

/// Reads a bundled transcript asset from [bundle] (defaults to [rootBundle]);
/// returns `null` when missing or unreadable.
///
/// When `feature_video` runs standalone (widget tests or `tool/dev_main.dart`),
/// its own assets are registered without the `packages/feature_video/` prefix,
/// so a failed package-prefixed lookup falls back to the package-relative path.
Future<String?> loadBundledTranscript(
  String path, {
  AssetBundle? bundle,
}) async {
  final b = bundle ?? rootBundle;
  try {
    return await b.loadString(path);
  } on Object {
    if (!path.startsWith(_packageAssetPrefix)) return null;
    final fallback = path.substring(_packageAssetPrefix.length);
    try {
      return await b.loadString(fallback);
    } on Object {
      return null;
    }
  }
}
