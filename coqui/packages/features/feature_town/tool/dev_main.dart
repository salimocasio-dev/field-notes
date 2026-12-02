// The dev entry: feature_town alone, on the fakes.
//   flutter run -d chrome -t tool/dev_main.dart        (in this package)
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/feature_town.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final base = fakeServices();
  final townEngine = FakeTownEngine(
    onDispatch: (cmd, engine) {
      if (cmd case UpdateAppearance(:final appearance)) {
        final s = engine.state;
        engine.emitSnapshot(
          TownSnapshot(
            currentBuildingId: s.currentBuildingId,
            currentRoomId: s.currentRoomId,
            timeBlock: s.timeBlock,
            townDay: s.townDay,
            learnerLevel: s.learnerLevel,
            areaNeeds: s.areaNeeds,
            buildingNeeds: s.buildingNeeds,
            slumpTier: s.slumpTier,
            activePrompt: s.activePrompt,
            homeItemStates: s.homeItemStates,
            ownedHomeItems: s.ownedHomeItems,
            activePlans: s.activePlans,
            money: s.money,
            appearance: appearance,
            unlockedBuildingIds: s.unlockedBuildingIds,
            quietMode: s.quietMode,
          ),
        );
        return TownAppearanceUpdatedEvent(appearance: appearance);
      }
      return const TownNoOpEvent(reason: 'fake');
    },
  );

  final services = Services(
    progress: base.progress,
    course: base.course,
    clips: base.clips,
    speech: base.speech,
    call: base.call,
    nav: base.nav,
    clock: base.clock,
    rng: base.rng,
    haptics: base.haptics,
    info: base.info,
    pictures: base.pictures,
    storage: base.storage,
    reduceMotion: base.reduceMotion,
    entitlements: base.entitlements,
    progressStores: base.progressStores,
    availableCourses: base.availableCourses,
    townEngine: townEngine,
    townPack: FakeTownPack(),
  );

  runApp(FeatureDevApp(module: const TownModule(), services: services));
}
