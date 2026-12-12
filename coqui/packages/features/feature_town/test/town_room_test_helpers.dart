import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int kTown3dBakeCiCeilingMs = 1500;
const int kTown3dBakeStrictBudgetMs = 500;

/// Keys of the HUD pieces the minimal room HUD took away.
const List<String> removedHudKeyNames = [
  'town_room_camera_orbit_button',
  'town_room_camera_zoom_button',
  'town_room_active_quest_pill',
  'town_room_quest_done_toast',
  'town_room_quiet_toggle',
  'town_room_held_put_down_action',
];

/// Nothing of the removed HUD is on screen: no camera buttons, quest pill,
/// quest toast, HUD quiet toggle or put-down pill.
void expectNoRemovedHud() {
  for (final name in removedHudKeyNames) {
    expect(find.byKey(ValueKey<String>(name)), findsNothing, reason: name);
  }
}

bool isStrictTown3dBakeBudgetEnabled() =>
    const bool.fromEnvironment('COQUI_STRICT_BAKE_BUDGET') ||
    Platform.environment['COQUI_STRICT_BAKE_BUDGET'] == '1' ||
    Platform.environment['COQUI_STRICT_BAKE_BUDGET'] == 'true';

double medianDurationMs(List<int> durationsMs) {
  final sorted = List<int>.of(durationsMs)..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isEven
      ? (sorted[mid - 1] + sorted[mid]) / 2.0
      : sorted[mid].toDouble();
}

void expectTown3dCornerBakeBudget(
  String roomId,
  Map<TownRoomCorner, int> cornerMs,
) {
  final median = medianDurationMs(cornerMs.values.toList());
  // ignore: avoid_print
  print(
    '3d_bake $roomId: se=${cornerMs[TownRoomCorner.se]}ms '
    'sw=${cornerMs[TownRoomCorner.sw]}ms '
    'nw=${cornerMs[TownRoomCorner.nw]}ms '
    'ne=${cornerMs[TownRoomCorner.ne]}ms '
    '(median=${median.toStringAsFixed(1)}ms, '
    'ciCeiling=${kTown3dBakeCiCeilingMs}ms, '
    'strict=${isStrictTown3dBakeBudgetEnabled() ? '${kTown3dBakeStrictBudgetMs}ms' : 'off'})',
  );
  expect(
    median,
    lessThan(kTown3dBakeCiCeilingMs),
    reason:
        '$roomId 4-corner median bake (${median.toStringAsFixed(1)}ms) '
        'exceeded CI regression ceiling (${kTown3dBakeCiCeilingMs}ms): $cornerMs',
  );
  if (isStrictTown3dBakeBudgetEnabled()) {
    expect(
      median,
      lessThan(kTown3dBakeStrictBudgetMs),
      reason:
          '$roomId 4-corner median bake (${median.toStringAsFixed(1)}ms) '
          'exceeded strict ${kTown3dBakeStrictBudgetMs}ms budget: $cornerMs',
    );
  }
}

TownSnapshot copyTownSnapshot(
  TownSnapshot s, {
  String? currentBuildingId,
  String? currentRoomId,
  CefrLevel? learnerLevel,
  Map<NeedArea, NeedSeverity>? areaNeeds,
  SlumpTier? slumpTier,
  TownActivePrompt? activePrompt,
  bool clearPrompt = false,
  Map<String, bool>? homeItemStates,
  List<String>? ownedHomeItems,
  int? money,
  CharacterAppearance? appearance,
  Set<String>? unlockedBuildingIds,
  bool? quietMode,
}) => TownSnapshot(
  currentBuildingId: currentBuildingId ?? s.currentBuildingId,
  currentRoomId: currentRoomId ?? s.currentRoomId,
  timeBlock: s.timeBlock,
  townDay: s.townDay,
  learnerLevel: learnerLevel ?? s.learnerLevel,
  areaNeeds: areaNeeds ?? s.areaNeeds,
  buildingNeeds: s.buildingNeeds,
  slumpTier: slumpTier ?? s.slumpTier,
  activePrompt: clearPrompt ? null : (activePrompt ?? s.activePrompt),
  homeItemStates: homeItemStates ?? s.homeItemStates,
  ownedHomeItems: ownedHomeItems ?? s.ownedHomeItems,
  activePlans: s.activePlans,
  money: money ?? s.money,
  appearance: appearance ?? s.appearance,
  unlockedBuildingIds: unlockedBuildingIds ?? s.unlockedBuildingIds,
  quietMode: quietMode ?? s.quietMode,
);

Services makeRoomServices({
  required FakeTownEngine engine,
  TownPack? pack,
  FakeClipPlayer? clips,
  FakeSpeechListener? speech,
  FakeProgressStore? progress,
  ProgressStoreCollection? progressStores,
  FakeClock? clock,
  FakeKeyValueStore? townStore,
  bool reduceMotion = false,
  void Function(bool inRoom)? onTownRoomModeChanged,
}) {
  final base = fakeServices(
    clips: clips,
    speech: speech,
    progress: progress,
    clock: clock,
    reduceMotion: reduceMotion,
  );
  final store = townStore ?? FakeKeyValueStore();
  return Services(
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
    storage: (space) =>
        space == TownSaveStore.storageSpace ? store : base.storage(space),
    reduceMotion: base.reduceMotion,
    entitlements: base.entitlements,
    progressStores: progressStores ?? base.progressStores,
    availableCourses: base.availableCourses,
    townEngine: engine,
    townPack: pack ?? FakeTownPack(),
    onTownRoomModeChanged: onTownRoomModeChanged,
  );
}

FakeTownPack makeHomeItemsPack() {
  final basePack = FakeTownPack();
  final items = Map<String, TownItem>.of(basePack.items)
    ..['radio'] = TownItem(
      id: 'radio',
      lemma: 'radio',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      tags: const {'furniture', 'home', 'radio', 'music'},
    )
    ..['fan'] = TownItem(
      id: 'fan',
      lemma: 'fan',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      tags: const {'furniture', 'home', 'fan', 'cooling'},
    );
  return FakeTownPack(items: items);
}

Widget wrapRoom(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  Size surfaceSize = const Size(420, 900),
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: surfaceSize),
    child: Directionality(
      textDirection: textDirection,
      child: Scaffold(body: child),
    ),
  ),
);

bool buffersEqual(Uint32List a, Uint32List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<void> tapScenePixel(
  WidgetTester tester,
  double picX,
  double picY, {
  String? area,
  String? npc,
}) async {
  final finder = find.byKey(TownRoomKeys.stagePixelViewKey);
  await tester.ensureVisible(finder);
  await tester.pump();
  final state = tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  // [area] names a touch area and [npc] a person: the tap goes to the centre of where they are drawn now.
  final bundle = state.currentVisualBundle;
  if (area != null && bundle != null) {
    final projected = bundle.is3dRoom
        ? bundle.projectedRectForItemOrTouchArea(
            area,
            corner: state.activeRoomCorner,
          )
        : null;
    if (projected != null) {
      picX = projected.x + projected.w / 2;
      picY = projected.y + projected.h / 2;
      if (bundle.is3dRoom) {
        final block = state.snapshot?.timeBlock ?? TownTimeBlock.morning;
        final propStates =
            state.parts.session.activeScript?.propStates ??
            state.parts.session.houseProps.propStates;
        final centerHit = bundle.hitTest3d(
          picX,
          picY,
          corner: state.activeRoomCorner,
          block: block,
          includeDoorways: true,
          propStates: propStates,
        );
        final centerMatches =
            centerHit != null &&
            (centerHit.touchAreaId == area || centerHit.id == area);
        if (!centerMatches) {
          const steps = 12;
          outer:
          for (var iy = 1; iy < steps; iy++) {
            final ty = projected.y + projected.h * (iy / steps);
            for (var ix = 1; ix < steps; ix++) {
              final tx = projected.x + projected.w * (ix / steps);
              final hit = bundle.hitTest3d(
                tx,
                ty,
                corner: state.activeRoomCorner,
                block: block,
                includeDoorways: true,
                propStates: propStates,
              );
              if (hit != null && (hit.touchAreaId == area || hit.id == area)) {
                picX = tx;
                picY = ty;
                break outer;
              }
            }
          }
        }
      }
    } else {
      final a = bundle.layout.touchAreas.firstWhere((t) => t.id == area);
      picX = a.x + a.w / 2;
      picY = a.y + a.h / 2;
    }
  }
  if (npc != null) {
    final r = state.npcHitRects[npc]!;
    picX = r.x + r.w / 2;
    picY = r.y + r.h / 2;
  }
  final cam = state.currentCamera;
  final boxTopLeft = tester.getTopLeft(finder);
  final boxSize = tester.getSize(finder);
  final dx = (picX - cam[0]) * boxSize.width / cam[2];
  final dy = (picY - cam[1]) * boxSize.height / cam[3];
  await tester.tapAt(boxTopLeft + Offset(dx, dy));
  await tester.pump();
}

Future<void> tapWidget(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

void setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Taps the scene [area], then finishes the surface tray the tap may have
/// opened: [pick] taps that item's tile, [putDown] taps the put-down button,
/// and with neither the tray is dismissed so the next tap reaches the stage.
Future<void> tapSurfaceArea(
  WidgetTester tester,
  String area, {
  String? pick,
  bool putDown = false,
}) async {
  await tapScenePixel(tester, 0, 0, area: area);
  await tester.pump();
  await tester.pump();
  final state = tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  Future<void> arrive() async {
    for (
      var i = 0;
      i < 80 && (state.isWalking || state.companionTarget != null);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 75));
    }
    await tester.pump();
  }

  final barrier = find.byKey(TownSurfaceTray.barrierKey);
  if (barrier.evaluate().isEmpty) return arrive();
  if (pick != null &&
      find.byKey(TownSurfaceTray.tileKey(pick)).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(TownSurfaceTray.tileKey(pick)));
  } else if (putDown &&
      find.byKey(TownSurfaceTray.putDownKey).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(TownSurfaceTray.putDownKey));
  } else {
    await tester.tapAt(const Offset(2, 2));
  }
  await tester.pump();
  await arrive();
}
