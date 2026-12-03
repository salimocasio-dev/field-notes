// What the Dart lessons look like at an instant, in the shape old_harness.mjs / runs.mjs writes for the old page.
import 'package:coqui_wiring/coqui_wiring.dart' show PictureRef;
import 'package:feature_review/src/logic/level_check.dart';
import 'package:feature_review/src/logic/review_options.dart';

List<String> _classes(OptionRing r, {bool check = false}) =>
    [if (check) 'chk', if (r != OptionRing.none) r.name]..sort();

Map<String, Object?> levelSnapshot(LevelCheckSession s) => {
  'scr': s.screen.name,
  'i': s.running ? s.index : null,
  'pan': s.panels == null
      ? null
      : [
          for (final p in s.panels!) {'right': p.right, 'cam': p.ref.cam},
        ],
  'ring': [for (var k = 0; k < 4; k++) _classes(s.rings[k])],
  'cap': s.caption,
  'bar': s.barLit,
  'dots': s.barSegments,
};

bool sameRef(PictureRef a, PictureRef b) =>
    a.scene == b.scene &&
    identical(a.set, b.set) &&
    a.cam.length == b.cam.length &&
    [for (var i = 0; i < a.cam.length; i++) a.cam[i] == b.cam[i]]
        .every((x) => x);
