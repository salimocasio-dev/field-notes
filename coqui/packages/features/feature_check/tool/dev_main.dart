// The dev entry: feature_check alone, on the fakes.
//   flutter run -d chrome -t tool/dev_main.dart        (in this package)
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/feature_check.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_level_check.dart';

void main() {
  runApp(
    FeatureDevApp(
      module: CheckModule(levelCheck: buildFakeLevelCheckTest()),
      services: fakeServices(),
      route: const LevelCheckRoute(),
    ),
  );
}
