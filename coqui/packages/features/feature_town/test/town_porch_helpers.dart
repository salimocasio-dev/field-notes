import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repo_root.dart';
import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

/// The real Spanish porch content.
FakeTownPack loadPorchEsPack() {
  final base = TownShotContent.load('es');
  final dir = '${repoRoot().path}/content/town/es';
  final rawSigns = jsonDecode(
    File('$dir/signs.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final signs = <String, String>{
    for (final e in rawSigns.entries)
      if (e.value is String) e.key: e.value as String,
  };
  final rawRules =
      (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
              as Map<String, dynamic>)['rules']
          as List<dynamic>;
  final rules = [
    for (final r in rawRules)
      if (!const {'house_v3', 'house_v4'}.contains(
        ((r as Map<String, dynamic>)['criteria']
            as Map<String, dynamic>?)?['quest'],
      ))
        TownDialogueRule.fromJson(r),
  ];
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: rules,
    signs: signs,
  );
}

/// A kid arriving at the porch in A1.
TownSnapshot porchSnapshot({String roomId = 'family_house_front'}) =>
    TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: roomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: CefrLevel.a1,
      money: 20,
      appearance: CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds: const {
        'family_house',
        'grocery_store',
        'town_square',
      },
    );

/// A porch host with no screen behind it, for painting and routing tests.
RoomScriptHost porchHost(TownPack pack) => RoomScriptHost(
  script: PorchRoomScript(),
  pack: pack,
  lineDeck: TownA1LineDeck(rng: FakeRng(42)),
  worldFlags: const {},
  onLines: (_) {},
  onPersist: (_) {},
  progress: FakeProgressStore(),
  clock: FakeClock(),
);

/// Fills the glass from the bottle, puts the bottle down and takes the glass.
void takeFullGlass(RoomScriptHost host) {
  host
    ..tapProp(PorchRoomScript.waterBottleId)
    ..tapProp(PorchRoomScript.waterGlassId)
    ..tapProp(PorchRoomScript.sideTableSurfaceId)
    ..tapProp(PorchRoomScript.waterGlassId);
}

/// Plays the porch's first two quests through [host]: Abuela comes out, all
/// three drink, and the kid sits down.
void playPorchThroughThirst(RoomScriptHost host) {
  host
    ..tapProp(PorchRoomScript.shuttersFixtureId)
    ..tapDoor(PorchRoomScript.livingDoorwayId);
  takeFullGlass(host);
  host
    ..drinkHeld()
    ..tapProp(PorchRoomScript.sideTableSurfaceId)
    ..tapProp(PorchRoomScript.mamaJuiceId)
    ..tapNpc(PorchRoomScript.companionMamaId);
  takeFullGlass(host);
  host
    ..tapNpc(PorchRoomScript.guestAbuelaId)
    ..tapChair(PorchRoomScript.kidChairFixtureId);
}

/// Taps the left shutter. Abuela's tap box fills the window opening while she
/// stands in it, so the middle of the window is hers.
Future<void> tapShutterFlank(WidgetTester tester) async {
  final state = tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  final bundle = state.currentVisualBundle!;
  final scene3d = bundle.scene3d;
  if (scene3d != null) {
    final bake = scene3d.bakeFor(TownTimeBlock.morning, state.activeRoomCorner);
    final propStates = state.roomHost?.script.propStates ?? const {};
    final resolved = scene3d.resolveHitTargets(bake, propStates: propStates);
    for (final t in resolved) {
      if (t.id == 'ta_fh_front_window_shutter_left') {
        final r = t.screenRect(bake.engine.W, bake.engine.H);
        await tapScenePixel(tester, r.x + r.w * 0.5, r.y + r.h * 0.5);
        return;
      }
    }
  }
  final rect = bundle.projectedRectForItemOrTouchArea(
    'ta_fh_front_window',
    corner: state.activeRoomCorner,
  )!;
  await tapScenePixel(tester, rect.x + 10, rect.y + rect.h * 0.3);
}

/// Short reads of a porch host's views.
extension PorchViews on RoomScriptHost {
  Set<String> get doneQuestIds => {
    for (final q in script.quests)
      if (q.isDone) q.id,
  };
  Set<String> get shownQuestIds => {for (final q in script.quests) q.id};
  String? get heldId => script.heldItem?.id;
  bool get livingDoorOpen =>
      !script.hiddenDoorwayIds.contains(PorchRoomScript.livingDoorwayId);
}
