import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/scene_code.dart';
import 'package:coqui_scenes/src/scene_places.dart';
import 'package:coqui_scenes/src/sheet_cache.dart';
import 'package:flutter/services.dart';

/// Where a converted scene's sheet is, as an asset of this package (a copy of `docs/proyecto/pixel/<id>-sheet.json` made
/// by tool/make_sheets.dart).
String sheetAsset(String id) =>
    'packages/coqui_scenes/assets/sheets/$id-sheet.json';

/// The sheet of scene [id], read from this package's assets the first time (page 12, section 5: the data that goes
/// with a set reference). [bundle] is the asset bundle to read from (the root bundle when null).
///
/// It also makes the scene's code ready, every time it is called, even when the sheet was read before: on the web, the
/// scene's place library is downloaded (once, `loadPlaceScenes`); elsewhere the code is always there. So after
/// `await loadSheet(id)` a scene can be made from `sceneRegistry[id]`.
Future<Sheet> loadSheet(String id, {AssetBundle? bundle}) async {
  final place = scenePlaces[id];
  final had = sheetIfRead(id);
  if (had != null) {
    if (place != null) await loadPlaceScenes(place);
    return had;
  }
  final b = bundle ?? rootBundle;
  final results = await Future.wait<Object?>([
    if (place != null) loadPlaceScenes(place),
    _readSheet(id, b),
  ]);
  return useSheet(id, results.last! as String);
}

Future<String> _readSheet(String id, AssetBundle b) async {
  try {
    return await b.loadString(sheetAsset(id));
  } catch (_) {
    // this package run as the app itself (its dev entry): its own assets have no `packages/coqui_scenes/` in front
    return b.loadString('assets/sheets/$id-sheet.json');
  }
}
