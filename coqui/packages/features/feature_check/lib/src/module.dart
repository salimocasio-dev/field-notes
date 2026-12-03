import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/ui/level_check_flow.dart';
import 'package:material_ui/material_ui.dart';

/// Feature module for the SIELE Global level check and DELE stage exams.
class CheckModule implements FeatureModule {
  const CheckModule({this.levelCheck, this.soundTestClipId});

  final CheckTest? levelCheck;
  final String? soundTestClipId;

  @override
  String get id => 'check';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    LevelCheckRoute() => LevelCheckFlow(
      services: s,
      test: levelCheck,
      soundTestClipId: soundTestClipId,
    ),
    _ => null,
  };
}
