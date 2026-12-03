import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'fixtures/old_code.dart';

class _LegacyProgressStore implements ProgressStore {
  final List<(List<String>, List<String>, List<Object?>)> presumedCalls = [];

  @override
  void presume(List<String> words, List<String> stories, List<Object?> log) {
    presumedCalls.add((words, stories, log));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TownAwareProgressStore extends _LegacyProgressStore
    implements TownProgressStore {
  final Set<String> met = {};
  final Set<String> recheck = {};
  final Set<String> mouthMastered = {};
  final List<
    ({
      List<String> words,
      List<String> stories,
      List<Object?> log,
      Rng rng,
      int minDays,
      int maxDays,
    })
  >
  presumeSpreadCalls = [];

  @override
  bool isMet(String w) => met.contains(w);

  @override
  bool needsSessionRecheck(String w) => recheck.contains(w);

  @override
  void markMet(String w) {
    met.add(w);
    recheck.add(w);
  }

  @override
  bool isFullyLearned(String w) => mouthMastered.contains(w);

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {
    presumeSpreadCalls.add((
      words: words,
      stories: stories,
      log: log,
      rng: rng,
      minDays: minDays,
      maxDays: maxDays,
    ));
  }
}

class _SmokeTownPack implements TownPack {
  _SmokeTownPack({
    required this.layout,
    required this.items,
    required this.rooms,
    required this.npcs,
    required this.dialogueRules,
  });

  @override
  Language get language => Language.spanish;

  @override
  final TownLayout layout;

  @override
  final Map<String, TownItem> items;

  @override
  final Map<String, TownRoomLayout> rooms;

  @override
  final Map<String, TownNpc> npcs;

  @override
  final List<TownDialogueRule> dialogueRules;

  @override
  Map<int, Map<String, String>> get countWords => const {
    1: {'m': 'uno', 'f': 'una', 'default': 'uno'},
    2: {'default': 'dos'},
  };

  @override
  Map<String, String> get digitWords => const {'1': 'uno', '2': 'dos'};

  @override
  Map<String, String> get signs => const {'bakery_sign': 'Panadería'};
}

class _SmokeTownEngine implements TownEngine {
  _SmokeTownEngine(TownSnapshot initial) : _state = initial;

  TownSnapshot _state;
  final StreamController<TownSnapshot> _changes =
      StreamController<TownSnapshot>.broadcast();

  @override
  TownSnapshot get state => _state;

  @override
  Stream<TownSnapshot> get changes => _changes.stream;

  @override
  TownEvent dispatch(TownCommand cmd) => switch (cmd) {
    TravelTo(:final buildingId, :final roomId) => () {
      final from = _state.currentBuildingId;
      final nextRoom = roomId ?? 'entry';
      _state = TownSnapshot(
        currentBuildingId: buildingId,
        currentRoomId: nextRoom,
        timeBlock: _state.timeBlock,
        townDay: _state.townDay,
        money: _state.money,
        appearance: _state.appearance,
      );
      _changes.add(_state);
      return TownTravelledEvent(
        fromBuildingId: from,
        toBuildingId: buildingId,
        roomId: nextRoom,
      );
    }(),
    _ => const TownNoOpEvent(reason: 'smoke'),
  };

  @override
  TownSave exportSave() => TownSave(
    townDay: _state.townDay,
    timeBlock: _state.timeBlock,
    currentBuildingId: _state.currentBuildingId,
    currentRoomId: _state.currentRoomId,
    money: _state.money,
    slumpLevel: 0,
    appearance: _state.appearance,
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-12-01',
  );

  @override
  void loadSave(TownSave save) {
    _state = TownSnapshot(
      currentBuildingId: save.currentBuildingId,
      currentRoomId: save.currentRoomId,
      timeBlock: save.timeBlock,
      townDay: save.townDay,
      money: save.money,
      appearance: save.appearance,
      ownedHomeItems: save.ownedHomeItems,
      activePlans: save.activePlans,
    );
    _changes.add(_state);
  }

  Future<void> dispose() => _changes.close();
}

void main() {
  group('Skill.read & WordRecord backward compatibility', () {
    test('Skill.values preserves ear and mouth and appends read', () {
      expect(Skill.values, [Skill.ear, Skill.mouth, Skill.read]);
      expect(Skill.ear.index, 0);
      expect(Skill.mouth.index, 1);
      expect(Skill.read.index, 2);
      expect(Skill.values.byName('ear'), Skill.ear);
      expect(Skill.values.byName('mouth'), Skill.mouth);
      expect(Skill.values.byName('read'), Skill.read);
    });

    test('A1 WordRecord with read == null serializes byte-identical', () {
      for (final entry in wordRecordTexts.entries) {
        final decoded = jsonDecode(entry.value) as Map<String, dynamic>;
        final record = WordRecord.fromJson(decoded);
        expect(record.read, isNull);
        expect(jsonEncode(record.toJson()), entry.value, reason: entry.key);
      }
    });

    test('untouched lazy read record is omitted from toJson()', () {
      final raw =
          jsonDecode(wordRecordTexts.values.first) as Map<String, dynamic>;
      final record = WordRecord.fromJson(raw);
      final readRecord = record.of(Skill.read);
      expect(readRecord.isUntouched, isTrue);
      expect(record.read, isNotNull);
      expect(record.toJson().containsKey('read'), isFalse);
      expect(jsonEncode(record.toJson()), wordRecordTexts.values.first);
    });

    test('mutated read record serializes and round-trips cleanly', () {
      final record = WordRecord(w: 'pan', primera: 1000);
      final read = record.of(Skill.read);
      read
        ..n = 1
        ..bien = 1
        ..etapa = 2
        ..due = 12345;
      expect(read.isUntouched, isFalse);

      final encoded = jsonEncode(record.toJson());
      final decoded = WordRecord.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );
      expect(decoded.read, isNotNull);
      expect(decoded.read!.n, 1);
      expect(decoded.read!.bien, 1);
      expect(decoded.read!.etapa, 2);
      expect(decoded.read!.due, 12345);
      expect(decoded.of(Skill.read).isUntouched, isFalse);
    });
  });

  group('TownProgressStore & TownProgress extension', () {
    test(
      'legacy ProgressStore uses safe defaults and falls back on presume',
      () {
        final legacy = _LegacyProgressStore();
        final ProgressStore store = legacy;
        expect(store.isMet('pan'), isFalse);
        expect(store.needsSessionRecheck('pan'), isFalse);
        store.markMet('pan');
        expect(store.isMet('pan'), isFalse);
        expect(store.isFullyLearned('pan'), isFalse);

        final rng = Mulberry32(42);
        store.presumeSpread(['pan', 'agua'], ['s1'], ['log1'], rng: rng);
        expect(legacy.presumedCalls, hasLength(1));
        expect(legacy.presumedCalls.single.$1, ['pan', 'agua']);
        expect(legacy.presumedCalls.single.$2, ['s1']);
        expect(legacy.presumedCalls.single.$3, ['log1']);
      },
    );

    test('TownProgressStore delegates all 5 methods', () {
      final townStore = _TownAwareProgressStore();
      final ProgressStore store = townStore;

      expect(store.isMet('pan'), isFalse);
      expect(store.needsSessionRecheck('pan'), isFalse);
      store.markMet('pan');
      expect(store.isMet('pan'), isTrue);
      expect(store.needsSessionRecheck('pan'), isTrue);

      expect(store.isFullyLearned('pan'), isFalse);
      townStore.mouthMastered.add('pan');
      expect(store.isFullyLearned('pan'), isTrue);

      final rng = Mulberry32(7);
      store.presumeSpread(
        ['pan'],
        ['story-1'],
        [null],
        rng: rng,
        minDays: 10,
        maxDays: 18,
      );
      expect(townStore.presumeSpreadCalls, hasLength(1));
      final call = townStore.presumeSpreadCalls.single;
      expect(call.words, ['pan']);
      expect(call.stories, ['story-1']);
      expect(call.log, [null]);
      expect(call.rng, same(rng));
      expect(call.minDays, 10);
      expect(call.maxDays, 18);
    });
  });

  group('SpeechResult topGuess & confidence', () {
    test(
      'topGuess returns null when empty and first alternative when present',
      () {
        expect(SpeechResult().topGuess, isNull);
        expect(SpeechResult(alternatives: ['hola', 'ola']).topGuess, 'hola');
      },
    );

    test('confidence preserves null and [0.0, 1.0] values', () {
      expect(SpeechResult().confidence, isNull);
      expect(SpeechResult(confidence: 0.0).confidence, 0.0);
      expect(SpeechResult(confidence: 0.73).confidence, 0.73);
      expect(SpeechResult(confidence: 1.0).confidence, 1.0);
    });

    test('normalizeConfidence follows adapter rules', () {
      expect(SpeechResult.normalizeConfidence(0.9, hasRating: false), isNull);
      expect(SpeechResult.normalizeConfidence(null), isNull);
      expect(SpeechResult.normalizeConfidence(-1.0), isNull);
      expect(SpeechResult.normalizeConfidence(0.0), isNull);
      expect(SpeechResult.normalizeConfidence(double.nan), isNull);
      expect(SpeechResult.normalizeConfidence(double.infinity), isNull);
      expect(SpeechResult.normalizeConfidence(0.42), 0.42);
      expect(SpeechResult.normalizeConfidence(1.5), 1.0);
    });
  });

  group('Town contracts JSON round-trip & value equality', () {
    test('TownItem round-trips with full fields and applies defaults', () {
      final full = TownItem(
        id: 'verb_quiero',
        lemma: 'quiero',
        kind: ItemKind.verbForm,
        level: CefrLevel.a2,
        speakingTier: SpeakingTier.receptiveFirst,
        situationId: 's3',
        area: NeedArea.hungry,
        isFalseFriend: true,
        forms: {'singular': 'quiero', 'infinitive': 'querer'},
        synonyms: ['deseo'],
        tags: {'polite', 'cafe'},
        isCore: true,
      );
      final encoded =
          jsonDecode(jsonEncode(full.toJson())) as Map<String, dynamic>;
      final decoded = TownItem.fromJson(encoded);
      expect(decoded, full);
      expect(decoded.hashCode, full.hashCode);

      final minimal = TownItem.fromJson({
        'id': 'pan',
        'lemma': 'pan',
        'kind': 'word',
        'level': 'a1',
      });
      expect(minimal.speakingTier, SpeakingTier.active);
      expect(minimal.isFalseFriend, isFalse);
      expect(minimal.isCore, isFalse);
      expect(minimal.area, isNull);
      expect(minimal.situationId, isNull);
      expect(minimal.forms, isEmpty);
      expect(minimal.synonyms, isEmpty);
      expect(minimal.tags, isEmpty);
    });

    test(
      'TownDialogueRule round-trips with nested criteria and optional fields',
      () {
        final rule = TownDialogueRule(
          id: 'greet_bakery',
          criteria: {
            'building': 'bakery',
            'time': ['morning', 'midday'],
            'flags': {'firstVisit': true, 'count': 2},
          },
          template: 'Buenos días, ¿quieres {word}?',
          clipId: 'clip_greet_1',
          cooldownTicks: 3,
          dueWordSlot: 'word',
        );
        final decoded = TownDialogueRule.fromJson(
          jsonDecode(jsonEncode(rule.toJson())) as Map<String, dynamic>,
        );
        expect(decoded, rule);
        expect(decoded.hashCode, rule.hashCode);

        final minimal = TownDialogueRule.fromJson({
          'id': 'plain',
          'template': 'Hola',
        });
        expect(minimal.clipId, isNull);
        expect(minimal.dueWordSlot, isNull);
        expect(minimal.cooldownTicks, 0);
        expect(minimal.criteria, isEmpty);
      },
    );

    test('CharacterSex enum values', () {
      expect(CharacterSex.values, [CharacterSex.male, CharacterSex.female]);
    });

    test(
      'CharacterAppearance defaults, copyWith, toString, and JSON round-trip',
      () {
        expect(CharacterAppearance.defaultPrimaryColorId, 'shirt_teal');

        final base = CharacterAppearance(
          bodyId: 'body_a',
          skinToneId: 'tone_2',
          hairId: 'hair_curls',
          hairColorId: 'black',
          accentColorId: 'teal',
        );
        expect(base.sex, CharacterSex.male);
        expect(base.primaryColorId, 'shirt_teal');
        expect(base.gearIds, isEmpty);
        expect(
          base.toString(),
          'CharacterAppearance(male, body_a, tone_2, hair_curls, primary: shirt_teal, accent: teal, gear: 0)',
        );

        final femaleOnly = base.copyWith(sex: CharacterSex.female);
        expect(femaleOnly.sex, CharacterSex.female);
        expect(femaleOnly.primaryColorId, 'shirt_teal');
        expect(femaleOnly.bodyId, 'body_a');
        expect(femaleOnly.skinToneId, 'tone_2');
        expect(femaleOnly.hairId, 'hair_curls');
        expect(femaleOnly.hairColorId, 'black');
        expect(femaleOnly.accentColorId, 'teal');
        expect(femaleOnly.gearIds, isEmpty);
        expect(femaleOnly, isNot(base));
        expect(femaleOnly.hashCode, isNot(base.hashCode));

        final primaryOnly = base.copyWith(primaryColorId: 'shirt_coral');
        expect(primaryOnly.sex, CharacterSex.male);
        expect(primaryOnly.primaryColorId, 'shirt_coral');
        expect(primaryOnly.bodyId, 'body_a');
        expect(primaryOnly.accentColorId, 'teal');
        expect(primaryOnly, isNot(base));
        expect(primaryOnly.hashCode, isNot(base.hashCode));

        final geared = base.copyWith(
          sex: CharacterSex.female,
          primaryColorId: 'shirt_navy',
          gearIds: ['apron', 'hat'],
        );
        expect(geared.sex, CharacterSex.female);
        expect(geared.primaryColorId, 'shirt_navy');
        expect(geared.gearIds, ['apron', 'hat']);
        expect(geared, isNot(base));

        final maleJson = base.toJson();
        expect(maleJson['sex'], 'male');
        expect(maleJson['primaryColorId'], 'shirt_teal');
        final decodedMale = CharacterAppearance.fromJson(
          jsonDecode(jsonEncode(maleJson)) as Map<String, dynamic>,
        );
        expect(decodedMale, base);
        expect(decodedMale.hashCode, base.hashCode);

        final femaleJson = geared.toJson();
        expect(femaleJson['sex'], 'female');
        expect(femaleJson['primaryColorId'], 'shirt_navy');
        final decodedFemale = CharacterAppearance.fromJson(
          jsonDecode(jsonEncode(femaleJson)) as Map<String, dynamic>,
        );
        expect(decodedFemale, geared);
        expect(decodedFemale.hashCode, geared.hashCode);
      },
    );

    test('CharacterAppearance.fromJson handles legacy missing/null fields and invalid sex', () {
      final legacyMissing = CharacterAppearance.fromJson({
        'bodyId': 'body_a',
        'skinToneId': 'tone_2',
        'hairId': 'hair_curls',
        'hairColorId': 'black',
        'accentColorId': 'teal',
        'gearIds': ['apron'],
      });
      expect(legacyMissing.sex, CharacterSex.male);
      expect(legacyMissing.primaryColorId, 'shirt_teal');
      expect(legacyMissing.gearIds, ['apron']);

      final explicitNulls = CharacterAppearance.fromJson({
        'sex': null,
        'bodyId': 'body_a',
        'skinToneId': 'tone_2',
        'hairId': 'hair_curls',
        'hairColorId': 'black',
        'primaryColorId': null,
        'accentColorId': 'teal',
        'gearIds': <String>[],
      });
      expect(explicitNulls.sex, CharacterSex.male);
      expect(explicitNulls.primaryColorId, 'shirt_teal');

      expect(
        () => CharacterAppearance.fromJson({
          'sex': 'other',
          'bodyId': 'body_a',
          'skinToneId': 'tone_2',
          'hairId': 'hair_curls',
          'hairColorId': 'black',
          'accentColorId': 'teal',
        }),
        throwsArgumentError,
      );
    });

    test('TownNpc JSON round-trip and defaults', () {
      final appearance = CharacterAppearance(
        bodyId: 'body_b',
        skinToneId: 'tone_4',
        hairId: 'hair_bun',
        hairColorId: 'brown',
        accentColorId: 'amber',
        gearIds: ['apron'],
      );
      final npc = TownNpc(
        id: 'rosa',
        name: 'Rosa',
        role: 'baker',
        level: CefrLevel.a2,
        homeBuildingId: 'bakery',
        appearance: appearance,
        voiceId: 'voice_rosa',
        tags: {'shopkeeper', 'morning'},
      );
      final decoded = TownNpc.fromJson(
        jsonDecode(jsonEncode(npc.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, npc);
      expect(decoded.hashCode, npc.hashCode);

      final minimal = TownNpc.fromJson({
        'id': 'luis',
        'name': 'Luis',
        'role': 'neighbor',
        'appearance': appearance.toJson(),
      });
      expect(minimal.level, CefrLevel.a1);
      expect(minimal.homeBuildingId, isNull);
      expect(minimal.voiceId, isNull);
      expect(minimal.tags, isEmpty);
    });

    test('TownLayout JSON round-trip and lookup helpers', () {
      final layout = TownLayout(
        nodes: [
          const TownNode(id: 'n_home', x: 10, y: 20),
          const TownNode(id: 'n_bakery', x: 50, y: 25.5),
        ],
        streets: [
          TownStreet(
            id: 'st_main',
            fromNodeId: 'n_home',
            toNodeId: 'n_bakery',
            waypoints: [(x: 20.0, y: 22.0), (x: 35.5, y: 24.0)],
          ),
        ],
        buildings: [
          TownBuilding(
            id: 'home',
            nodeId: 'n_home',
            entryRoomId: 'home_living',
            primaryArea: NeedArea.tired,
          ),
          TownBuilding(
            id: 'bakery',
            nodeId: 'n_bakery',
            lockedUntilLevel: CefrLevel.a2,
            unlockWords: ['pan', 'cafe'],
            entryRoomId: 'bakery_front',
            primaryArea: NeedArea.hungry,
          ),
        ],
      );
      final decoded = TownLayout.fromJson(
        jsonDecode(jsonEncode(layout.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, layout);
      expect(decoded.hashCode, layout.hashCode);
      expect(
        decoded.nodeById('n_bakery'),
        const TownNode(id: 'n_bakery', x: 50, y: 25.5),
      );
      expect(decoded.nodeById('missing'), isNull);
      expect(decoded.buildingById('bakery')?.unlockWords, ['pan', 'cafe']);
      expect(decoded.buildingById('missing'), isNull);
    });

    test('TownRoomLayout JSON round-trip', () {
      final room = TownRoomLayout(
        id: 'bakery_front',
        buildingId: 'bakery',
        level: CefrLevel.a1,
        sizeW: 320,
        sizeH: 180,
        spots: {'counter': (x: 100.0, y: 80.5), 'door': (x: 16.0, y: 150.0)},
        touchAreas: [
          const TownTouchArea(
            id: 'bread_tray',
            itemId: 'pan',
            x: 90,
            y: 60,
            w: 32,
            h: 24,
          ),
        ],
        signAnchors: [
          const TownSignAnchor(
            id: 'sign_1',
            textKey: 'bakery_sign',
            x: 12,
            y: 10,
            w: 48,
            h: 16,
          ),
        ],
        walkablePolygon: [
          (x: 20.0, y: 90.0),
          (x: 300.0, y: 90.0),
          (x: 300.0, y: 170.0),
          (x: 20.0, y: 170.0),
        ],
        dynamicOverlays: [
          const TownOverlaySpec(
            id: 'open_lamp',
            kind: 'lamp',
            stateFlag: 'bakery_open',
            x: 140,
            y: 30,
          ),
        ],
      );
      final decoded = TownRoomLayout.fromJson(
        jsonDecode(jsonEncode(room.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, room);
      expect(decoded.hashCode, room.hashCode);
    });

    test(
      'TownPlan and TownSave JSON round-trip and schemaVersion validation',
      () {
        final appearance = CharacterAppearance(
          sex: CharacterSex.female,
          bodyId: 'body_1',
          skinToneId: 'tone_1',
          hairId: 'hair_1',
          hairColorId: 'black',
          primaryColorId: 'shirt_coral',
          accentColorId: 'blue',
          gearIds: ['scarf'],
        );
        final plan = const TownPlan(
          id: 'plan_1',
          wordId: 'pan',
          buildingId: 'bakery',
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
        );
        final saveWithRoom = TownSave(
          townDay: 3,
          timeBlock: TownTimeBlock.afternoon,
          currentBuildingId: 'home',
          currentRoomId: 'home_kitchen',
          money: 45,
          slumpLevel: 1,
          ownedHomeItems: ['kettle', 'lamp'],
          activePlans: [plan],
          appearance: appearance,
          dialogueCooldowns: {'greet_bakery': 2},
          worldFlags: {
            'metRosa': true,
            'nested': {'steps': 4},
          },
          normalDailyNeedTarget: 3,
          lastRealDayUtc: '2026-12-01',
        );
        final decodedWithRoom = TownSave.fromJson(
          jsonDecode(jsonEncode(saveWithRoom.toJson())) as Map<String, dynamic>,
        );
        expect(decodedWithRoom, saveWithRoom);
        expect(decodedWithRoom.hashCode, saveWithRoom.hashCode);
        expect(decodedWithRoom.schemaVersion, TownSave.currentSchemaVersion);
        expect(decodedWithRoom.appearance.sex, CharacterSex.female);
        expect(decodedWithRoom.appearance.primaryColorId, 'shirt_coral');

        final legacySaveJson = jsonDecode(
          jsonEncode(saveWithRoom.toJson()),
        ) as Map<String, dynamic>;
        (legacySaveJson['appearance'] as Map<String, dynamic>)
          ..remove('sex')
          ..remove('primaryColorId');
        final decodedLegacySave = TownSave.fromJson(legacySaveJson);
        expect(decodedLegacySave.appearance.sex, CharacterSex.male);
        expect(
          decodedLegacySave.appearance.primaryColorId,
          CharacterAppearance.defaultPrimaryColorId,
        );

        final saveWithoutRoom = TownSave(
          townDay: 1,
          timeBlock: TownTimeBlock.morning,
          currentBuildingId: 'plaza',
          money: 10,
          slumpLevel: 0,
          appearance: appearance,
          normalDailyNeedTarget: 2,
          lastRealDayUtc: '2026-12-01',
        );
        final rawNoRoom = saveWithoutRoom.toJson();
        expect(rawNoRoom.containsKey('currentRoomId'), isFalse);
        expect(
          TownSave.fromJson(
            jsonDecode(jsonEncode(rawNoRoom)) as Map<String, dynamic>,
          ),
          saveWithoutRoom,
        );

        for (final badVersion in [0, 2]) {
          final badJson = saveWithoutRoom.toJson()
            ..['schemaVersion'] = badVersion;
          expect(
            () => TownSave.fromJson(badJson),
            throwsFormatException,
            reason: 'schemaVersion $badVersion must be rejected',
          );
        }
      },
    );
  });

  group('TownCommand and TownEvent exhaustive switches & equality', () {
    test('exhaustive switch over all 13 TownCommand variants', () {
      final appearance = CharacterAppearance(
        bodyId: 'b',
        skinToneId: 's',
        hairId: 'h',
        hairColorId: 'hc',
        accentColorId: 'ac',
      );
      final commands = <TownCommand>[
        const TapObject('area_1', itemId: 'pan'),
        const TapPerson('rosa'),
        const SubmitListeningPick('pan'),
        SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: 0.9)),
        const SubmitQuietBubble('opt_1'),
        const RepeatPrompt(),
        const WalkAway(),
        const TravelTo('bakery', roomId: 'bakery_front'),
        const SleepAtHome(),
        const BuyItem('pan', count: 2),
        const PlaceHomeItem('lamp', spotId: 'desk'),
        UpdateAppearance(appearance),
        const SetQuietMode(true),
      ];

      String describe(TownCommand c) => switch (c) {
        TapObject(:final touchAreaId) => 'tap:$touchAreaId',
        TapPerson(:final npcId) => 'person:$npcId',
        SubmitListeningPick(:final itemId) => 'pick:$itemId',
        SubmitSpeech(:final result) => 'speech:${result.topGuess}',
        SubmitQuietBubble(:final optionId) => 'quiet:$optionId',
        RepeatPrompt() => 'repeat',
        WalkAway() => 'walk',
        TravelTo(:final buildingId) => 'travel:$buildingId',
        SleepAtHome() => 'sleep',
        BuyItem(:final itemId, :final count) => 'buy:$itemId:$count',
        PlaceHomeItem(:final itemId) => 'place:$itemId',
        UpdateAppearance() => 'appearance',
        SetQuietMode(:final enabled) => 'quietMode:$enabled',
      };

      expect(commands.map(describe).toList(), [
        'tap:area_1',
        'person:rosa',
        'pick:pan',
        'speech:pan',
        'quiet:opt_1',
        'repeat',
        'walk',
        'travel:bakery',
        'sleep',
        'buy:pan:2',
        'place:lamp',
        'appearance',
        'quietMode:true',
      ]);

      expect(
        SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: 0.8)),
        SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: 0.8)),
      );
      expect(
        SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: 0.8)),
        isNot(
          SubmitSpeech(SpeechResult(alternatives: ['pan'], confidence: 0.5)),
        ),
      );
    });

    test('SetQuietMode construction, equality, hashCode, and toString', () {
      bool makeBool(bool v) => v;

      expect(const SetQuietMode(true).enabled, isTrue);
      expect(const SetQuietMode(false).enabled, isFalse);

      final aTrue = SetQuietMode(makeBool(true));
      final bTrue = SetQuietMode(makeBool(true));
      final aFalse = SetQuietMode(makeBool(false));
      final bFalse = SetQuietMode(makeBool(false));

      expect(aTrue, equals(bTrue));
      expect(aTrue.hashCode, equals(bTrue.hashCode));
      expect(aFalse, equals(bFalse));
      expect(aFalse.hashCode, equals(bFalse.hashCode));
      expect(aTrue, isNot(equals(aFalse)));
      expect(aTrue.hashCode, isNot(equals(aFalse.hashCode)));

      expect(aTrue.toString(), 'SetQuietMode(true)');
      expect(aFalse.toString(), 'SetQuietMode(false)');
    });

    test('exhaustive switch over all 11 TownEvent variants', () {
      final appearance = CharacterAppearance(
        bodyId: 'b',
        skinToneId: 's',
        hairId: 'h',
        hairColorId: 'hc',
        accentColorId: 'ac',
      );
      const plan = TownPlan(
        id: 'p1',
        wordId: 'pan',
        buildingId: 'bakery',
        townDay: 1,
        timeBlock: TownTimeBlock.morning,
      );
      final events = <TownEvent>[
        const TownNoOpEvent(reason: 'idle'),
        const TownObjectReactedEvent(touchAreaId: 'a1', itemId: 'pan'),
        const TownDialogueEvent(speakerId: 'rosa', text: 'Hola'),
        const TownListeningOutcomeEvent(
          targetWordId: 'pan',
          pickedItemId: 'pan',
          correct: true,
        ),
        const TownSpeechOutcomeEvent(
          targetWordId: 'pan',
          kind: TownSpeechOutcomeKind.accepted,
          spokenText: 'pan',
        ),
        const TownQuietReplyEvent(optionId: 'o1', text: 'Gracias'),
        const TownTravelledEvent(
          fromBuildingId: 'home',
          toBuildingId: 'bakery',
          roomId: 'bakery_front',
          routeStreetIds: ['st_1'],
        ),
        const TownDayAdvancedEvent(
          townDay: 2,
          timeBlock: TownTimeBlock.morning,
        ),
        const TownInventoryChangedEvent(
          itemId: 'lamp',
          money: 20,
          placed: true,
          spotId: 'desk',
        ),
        TownAppearanceUpdatedEvent(appearance: appearance),
        const TownPlanResolvedEvent(
          plan: plan,
          remembered: true,
          gradedOnRealClock: false,
        ),
      ];

      String kindOf(TownEvent e) => switch (e) {
        TownNoOpEvent() => 'noop',
        TownObjectReactedEvent() => 'object',
        TownDialogueEvent() => 'dialogue',
        TownListeningOutcomeEvent() => 'listening',
        TownSpeechOutcomeEvent() => 'speech',
        TownQuietReplyEvent() => 'quiet',
        TownTravelledEvent() => 'travelled',
        TownDayAdvancedEvent() => 'day',
        TownInventoryChangedEvent() => 'inventory',
        TownAppearanceUpdatedEvent() => 'appearance',
        TownPlanResolvedEvent() => 'plan',
      };

      expect(events.map(kindOf).toList(), [
        'noop',
        'object',
        'dialogue',
        'listening',
        'speech',
        'quiet',
        'travelled',
        'day',
        'inventory',
        'appearance',
        'plan',
      ]);
      expect(
        const TownTravelledEvent(
          fromBuildingId: 'a',
          toBuildingId: 'b',
          roomId: 'r',
          routeStreetIds: ['s1'],
        ),
        const TownTravelledEvent(
          fromBuildingId: 'a',
          toBuildingId: 'b',
          roomId: 'r',
          routeStreetIds: ['s1'],
        ),
      );
    });
  });

  group('TownSnapshot immutability & TownPack/TownEngine smoke test', () {
    test('TownSnapshot collections are strictly unmodifiable', () {
      final appearance = CharacterAppearance(
        bodyId: 'b',
        skinToneId: 's',
        hairId: 'h',
        hairColorId: 'hc',
        accentColorId: 'ac',
      );
      final snapshot = TownSnapshot(
        currentBuildingId: 'home',
        currentRoomId: 'home_living',
        timeBlock: TownTimeBlock.morning,
        townDay: 1,
        areaNeeds: {NeedArea.hungry: NeedSeverity.low},
        buildingNeeds: {
          'bakery': {NeedArea.hungry},
        },
        activePrompt: TownActivePrompt(
          kind: TownPromptKind.listening,
          speakerId: 'rosa',
          text: 'Toca el pan',
          options: [
            const TownPromptOption(id: 'o1', label: 'pan', itemId: 'pan'),
          ],
        ),
        homeItemStates: {'lamp': true},
        ownedHomeItems: ['lamp'],
        activePlans: [
          const TownPlan(
            id: 'p1',
            wordId: 'pan',
            buildingId: 'bakery',
            townDay: 1,
            timeBlock: TownTimeBlock.morning,
          ),
        ],
        money: 25,
        appearance: appearance,
        unlockedBuildingIds: {'home', 'bakery'},
      );

      expect(
        () => snapshot.areaNeeds[NeedArea.tired] = NeedSeverity.high,
        throwsUnsupportedError,
      );
      expect(
        () => snapshot.buildingNeeds['home'] = {NeedArea.tired},
        throwsUnsupportedError,
      );
      expect(
        () => snapshot.buildingNeeds['bakery']!.add(NeedArea.lonely),
        throwsUnsupportedError,
      );
      expect(
        () => snapshot.homeItemStates['kettle'] = false,
        throwsUnsupportedError,
      );
      expect(
        () => snapshot.ownedHomeItems.add('kettle'),
        throwsUnsupportedError,
      );
      expect(() => snapshot.activePlans.clear(), throwsUnsupportedError);
      expect(
        () => snapshot.unlockedBuildingIds.add('cafe'),
        throwsUnsupportedError,
      );
      expect(
        () => snapshot.activePrompt!.options.clear(),
        throwsUnsupportedError,
      );
    });

    test('TownPack and TownEngine minimal smoke implementation', () async {
      final appearance = CharacterAppearance(
        bodyId: 'b',
        skinToneId: 's',
        hairId: 'h',
        hairColorId: 'hc',
        accentColorId: 'ac',
      );
      final pack = _SmokeTownPack(
        layout: TownLayout(
          nodes: [const TownNode(id: 'n1', x: 0, y: 0)],
          buildings: [
            TownBuilding(id: 'home', nodeId: 'n1', entryRoomId: 'home_living'),
          ],
        ),
        items: {
          'pan': TownItem(
            id: 'pan',
            lemma: 'pan',
            kind: ItemKind.word,
            level: CefrLevel.a1,
          ),
        },
        rooms: {
          'home_living': TownRoomLayout(
            id: 'home_living',
            buildingId: 'home',
            level: CefrLevel.a1,
            sizeW: 320,
            sizeH: 180,
          ),
        },
        npcs: {
          'rosa': TownNpc(
            id: 'rosa',
            name: 'Rosa',
            role: 'baker',
            appearance: appearance,
          ),
        },
        dialogueRules: [TownDialogueRule(id: 'r1', template: 'Hola')],
      );
      expect(pack.language, Language.spanish);
      expect(pack.countWords[1]?['m'], 'uno');
      expect(pack.digitWords['2'], 'dos');
      expect(pack.signs['bakery_sign'], 'Panadería');

      final engine = _SmokeTownEngine(
        TownSnapshot(
          currentBuildingId: 'home',
          currentRoomId: 'home_living',
          timeBlock: TownTimeBlock.morning,
          townDay: 1,
          money: 15,
          appearance: appearance,
        ),
      );
      final emitted = <TownSnapshot>[];
      final sub = engine.changes.listen(emitted.add);

      final ev = engine.dispatch(
        const TravelTo('bakery', roomId: 'bakery_front'),
      );
      expect(
        ev,
        const TownTravelledEvent(
          fromBuildingId: 'home',
          toBuildingId: 'bakery',
          roomId: 'bakery_front',
        ),
      );
      final save = engine.exportSave();
      expect(save.currentBuildingId, 'bakery');
      engine.loadSave(save);

      await pumpEventQueue();
      expect(emitted, hasLength(2));
      await sub.cancel();
      await engine.dispose();
    });
  });
}
