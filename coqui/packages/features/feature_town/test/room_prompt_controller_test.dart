import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:flutter_test/flutter_test.dart';

import 'repo_root.dart';
import 'town_shots_support.dart';

const _roomId = 'family_house_front';

FakeTownPack _loadEsPack() {
  final base = TownShotContent.load('es');
  final file = File('${repoRoot().path}/content/town/es/dialogue_rules.json');
  final rules =
      (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)['rules']
          as List<dynamic>;
  return FakeTownPack(
    language: Language.spanish,
    layout: base.pack.layout,
    items: base.pack.items,
    rooms: base.pack.rooms,
    npcs: base.npcs,
    dialogueRules: [
      for (final r in rules)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ],
  );
}

TownActivePrompt _prompt(TownPromptKind kind) =>
    TownActivePrompt(kind: kind, text: 'line', dueWordId: 'word');

void main() {
  test('clearLocalPrompt drops the prompt and its grading state', () {
    final controller = RoomPromptController()
      ..localPrompt = _prompt(TownPromptKind.listening)
      ..localSpeakingPrompt = _prompt(TownPromptKind.speaking)
      ..progressKey = 'word'
      ..isIntro = true
      ..fromTeacher = true
      ..firstPickGraded = true
      ..firstPickMissed = true;

    controller.clearLocalPrompt();

    expect(controller.localPrompt, isNull);
    expect(controller.localSpeakingPrompt, isNull);
    expect(controller.progressKey, isNull);
    expect(controller.isIntro, isFalse);
    expect(controller.fromTeacher, isFalse);
    expect(controller.firstPickGraded, isFalse);
    expect(controller.firstPickMissed, isFalse);
  });

  test('beginTeacherPrompt replaces the prompt and the guidance beat', () {
    final controller = RoomPromptController()
      ..localSpeakingPrompt = _prompt(TownPromptKind.speaking)
      ..firstPickGraded = true
      ..firstPickMissed = true
      ..guidanceBeat = const TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: 'beat',
      )
      ..comeCueIntroduced = true;
    final prompt = _prompt(TownPromptKind.listening);

    controller.beginTeacherPrompt(prompt, progressKey: 'word', isIntro: true);

    expect(controller.localPrompt, same(prompt));
    expect(controller.fromTeacher, isTrue);
    expect(controller.progressKey, 'word');
    expect(controller.isIntro, isTrue);
    expect(controller.localSpeakingPrompt, isNull);
    expect(controller.firstPickGraded, isFalse);
    expect(controller.firstPickMissed, isFalse);
    expect(controller.guidanceBeat, isNull);
    expect(controller.comeCueIntroduced, isFalse);
  });

  test('promptFallbackClipId gives a speaking prompt no item clip', () {
    final item = _loadEsPack().items.values.firstWhere(
      (i) => i.forms['clipId'] != null,
    );

    expect(
      RoomPromptController.promptFallbackClipId(
        _prompt(TownPromptKind.speaking),
        item,
      ),
      isNull,
    );
    expect(
      RoomPromptController.promptFallbackClipId(
        _prompt(TownPromptKind.listening),
        item,
      ),
      item.forms['clipId'],
    );
  });

  group('nextStep for a fresh A1 kid in a house room', () {
    late FakeTownPack pack;
    late TownRoomLayout layout;
    late RoomPromptController controller;
    final progress = FakeProgressStore();
    final clock = FakeClock();
    final snapshot = TownSnapshot(
      currentBuildingId: 'family_house',
      currentRoomId: _roomId,
      timeBlock: TownTimeBlock.morning,
      townDay: 1,
      learnerLevel: CefrLevel.a1,
      areaNeeds: const {},
      money: 20,
      appearance: CreatorCatalog.defaultKidAppearance,
      unlockedBuildingIds: const {'family_house', 'town_square'},
      quietMode: false,
    );

    setUp(() {
      pack = _loadEsPack();
      layout = pack.rooms[_roomId]!;
      controller = RoomPromptController()
        ..lineDeck = TownA1LineDeck(rng: FakeRng());
    });

    TeacherStep step({bool forceIntroduce = false}) => controller.nextStep(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      companion: pack.npcs['mama']!,
      progress: progress,
      nowMs: clock.nowMs,
      forceIntroduce: forceIntroduce,
    );

    test('introduces one word after another', () {
      final first = step() as TeacherIntroduce;
      final second = step() as TeacherIntroduce;

      expect(second.beat.targetItemId, isNot(first.beat.targetItemId));
      expect(controller.introducedItemIds, {
        first.beat.targetItemId,
        second.beat.targetItemId,
      });
    });

    test('asks to find the last word once it has been introduced', () {
      final target = TownA1Teacher.nextUnmetRoomItem(
        pack: pack,
        layout: layout,
        progress: progress,
        avoidDoorwayOverlap: true,
      )!;
      // Every other word of the room is already introduced.
      controller.introducedItemIds.addAll([
        for (final item in TownA1Teacher.askableRoomProps(
          pack: pack,
          layout: layout,
        ))
          if (item.id != target.id) item.id,
      ]);

      final first = step();
      expect(first, isA<TeacherIntroduce>());
      expect((first as TeacherIntroduce).beat.targetItemId, target.id);
      expect(controller.introducedItemIds, contains(target.id));

      final second = step();
      expect(second, isA<TeacherAskFind>());
      expect((second as TeacherAskFind).item.id, target.id);

      final forced = step(forceIntroduce: true);
      expect(forced, isA<TeacherIntroduce>());
      expect((forced as TeacherIntroduce).beat.targetItemId, target.id);
    });
  });

  test('the controller and the line helpers stay small', () {
    const caps = {
      'lib/src/room/room_prompt_controller.dart': 500,
      'lib/src/play/room_lines.dart': 350,
    };
    for (final MapEntry(key: path, value: cap) in caps.entries) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path: run from the package');
      final lines = file.readAsStringSync().split('\n').length - 1;
      expect(lines, lessThanOrEqualTo(cap), reason: '$path has $lines lines');
    }
  });
}
