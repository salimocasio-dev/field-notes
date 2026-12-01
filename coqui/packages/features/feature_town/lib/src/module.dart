import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// feature_town's module scaffold. Screens and routes are wired in later Town
/// stories.
class TownModule implements FeatureModule {
  const TownModule();

  @override
  String get id => 'town';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) => null;
}
