import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// feature_town's module: exposes the Town tab with Character Creator & Home
/// mirror/closet entry.
class TownModule implements FeatureModule {
  const TownModule();

  @override
  String get id => 'town';

  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: 'town',
    label: TownWording.tabLabel,
    icon: Icons.location_city,
    builder: (_) => TownEntryScreen(services: s),
  );

  @override
  Widget? screenFor(AppRoute route, Services s) => null;
}
