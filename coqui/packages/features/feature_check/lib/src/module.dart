import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// feature_check's module scaffold. Level check and stage exam screens are
/// wired in later stories.
class CheckModule implements FeatureModule {
  const CheckModule();

  @override
  String get id => 'check';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) => null;
}
