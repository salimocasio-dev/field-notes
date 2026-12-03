@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:test/test.dart';

import 'town_test_helpers.dart';

Directory _locateRealEsTownDir() {
  var current = Directory.current.absolute;
  for (var i = 0; i < 8; i++) {
    final candidate = Directory(
      '${current.path}${Platform.pathSeparator}content'
      '${Platform.pathSeparator}town${Platform.pathSeparator}es',
    );
    if (candidate.existsSync()) return candidate;
    final parent = current.parent;
    if (parent.path == current.path) break;
    current = parent;
  }
  throw StateError(
    'Could not locate content/town/es from ${Directory.current.path}',
  );
}

TestPack _loadRealEsPack() {
  final dir = _locateRealEsTownDir();
  Map<String, dynamic> readJson(String relativePath) {
    final file = File('${dir.path}${Platform.pathSeparator}$relativePath');
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }

  final manifest = readJson('manifest.json');
  final layout = TownLayout.fromJson(readJson('town_layout.json'));

  final items = <String, TownItem>{};
  for (final raw in readJson('items.json')['items'] as List<dynamic>) {
    final item = TownItem.fromJson(Map<String, dynamic>.from(raw as Map));
    items[item.id] = item;
  }

  final npcs = <String, TownNpc>{};
  for (final raw in readJson('npcs.json')['npcs'] as List<dynamic>) {
    final npc = TownNpc.fromJson(Map<String, dynamic>.from(raw as Map));
    npcs[npc.id] = npc;
  }

  final rooms = <String, TownRoomLayout>{};
  for (final roomPath in manifest['rooms'] as List<dynamic>) {
    final room = TownRoomLayout.fromJson(readJson(roomPath as String));
    rooms[room.id] = room;
  }

  final rules = <TownDialogueRule>[
    for (final raw in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
      TownDialogueRule.fromJson(Map<String, dynamic>.from(raw as Map)),
  ];

  final numbersJson = readJson('numbers.json');
  final rawCountWords =
      numbersJson['countWords'] as Map<String, dynamic>? ?? {};
  final countWords = <int, Map<String, String>>{
    for (final entry in rawCountWords.entries)
      int.parse(entry.key): {
        for (final form in (entry.value as Map<String, dynamic>).entries)
          form.key: form.value as String,
      },
  };
  final rawDigitWords =
      numbersJson['digitWords'] as Map<String, dynamic>? ?? {};
  final digitWords = <String, String>{
    for (final entry in rawDigitWords.entries) entry.key: entry.value as String,
  };

  final rawSigns = readJson('signs.json');
  final signs = <String, String>{
    for (final entry in rawSigns.entries) entry.key: entry.value as String,
  };

  return TestPack(
    language: Language.spanish,
    layout: layout,
    items: items,
    rooms: rooms,
    npcs: npcs,
    dialogueRules: rules,
    countWords: countWords,
    digitWords: digitWords,
    signs: signs,
  );
}

void main() {
  test('real ES pack: A1 Kid + Mamá mode, a1_1..a1_10 stages, bills suppression, and warm-poke end-to-end', () {
    final pack = _loadRealEsPack();
    final (:clock, :progress, :engine) = mkEnv(pack: pack);

    expect(engine.lifeStage, kTownLifeStageKid);
    expect(engine.movedOut, isFalse);
    expect(engine.isA1KidMode, isTrue);
    expect(engine.companionNpc?.id, 'mama');
    expect(engine.activeHomeBuildingId, 'family_house');
    expect(engine.state.currentBuildingId, 'family_house');
    expect(engine.state.currentRoomId, 'family_house_front');
    expect(engine.isBuildingUnlocked('home'), isFalse);

    expect(engine.a1Stages.map((s) => s.id).toList(), [
      for (var i = 1; i <= 10; i++) 'a1_$i',
    ]);
    expect(engine.unlockedA1Stages, {'a1_1'});
    expect(engine.a1Stage, 'a1_1');

    // Bills need stays suppressed at A1 even when a bills item is due.
    final billsCore = pack.items.values.firstWhere(
      (i) => i.isCore && i.area == NeedArea.bills,
    );
    dueWord(progress, clock, billsCore.id, skill: Skill.ear);
    engine.syncClock();
    expect(engine.state.areaNeeds[NeedArea.bills], NeedSeverity.none);
    expect(engine.inspectNeeds().areaNeeds[NeedArea.bills], NeedSeverity.none);

    // Warm-poke Mamá at family_house -> selects rule_a1_mama_poke_* with zero progress mutation.
    progress.clearLogs();
    final poke = engine.dispatch(const TapPerson('mama'));
    expect(poke, isA<TownDialogueEvent>());
    final dialogue = poke as TownDialogueEvent;
    expect(dialogue.speakerId, 'mama');
    expect(dialogue.ruleId, startsWith('rule_a1_mama_poke_'));
    expect(dialogue.dueWordId, isNull);
    expectNoProgress(progress);

    // Extra-intro prompt selects an unlocked a1_1 item from family_house_front.
    final introPrompt = engine.startA1ExtraIntroPrompt();
    expect(introPrompt, isNotNull);
    expect(introPrompt!.kind, TownPromptKind.listening);
    expect(introPrompt.speakerId, 'mama');
    expect(introPrompt.allowQuietBubbles, isFalse);
    expect(
      itemA1StageKeys(pack.items[introPrompt.dueWordId!]!),
      contains('a1_1'),
    );

    // Warm-poke during active prompt never spoils the target word.
    final pokeDuringPrompt = engine.dispatch(const TapPerson('mama'));
    expect(pokeDuringPrompt, isA<TownDialogueEvent>());
    final pokeDuring = pokeDuringPrompt as TownDialogueEvent;
    expect(pokeDuring.ruleId, startsWith('rule_a1_mama_poke_'));
    expect(
      lineSpoilsTargetWord(
        pokeDuring.text,
        pack.items[introPrompt.dueWordId!]!,
        language: pack.language,
      ),
      isFalse,
    );
  });
}
