import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turns.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_shots_support.dart';

final class _TownProgressFakeStore extends FakeProgressStore
    implements TownProgressStore {
  final Set<String> _met = <String>{};
  final Set<String> _recheck = <String>{};

  @override
  bool isMet(String w) => _met.contains(w);

  @override
  bool needsSessionRecheck(String w) => _recheck.contains(w);

  @override
  void markMet(String w) {
    _met.add(w);
    _recheck.add(w);
  }

  @override
  bool isFullyLearned(String w) => (word(w)?.mouth.bien ?? 0) > 0;

  @override
  void presumeSpread(
    List<String> words,
    List<String> stories,
    List<Object?> log, {
    required Rng rng,
    int minDays = 14,
    int maxDays = 21,
  }) {}
}

final class _EsV4Pack implements TownPack, HouseTurnsTownPack {
  _EsV4Pack._({
    required this.base,
    required this.dialogueRules,
    required this.signs,
    required this.houseTurns,
  });

  static _EsV4Pack load() {
    final base = TownShotContent.load('es');
    final dir = '${repoRoot().path}/content/town/es';
    Map<String, dynamic> readJson(String name) =>
        jsonDecode(File('$dir/$name').readAsStringSync())
            as Map<String, dynamic>;

    final rules = <TownDialogueRule>[
      for (final r in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ];
    final signsRaw = readJson('signs.json');
    final signs = <String, String>{
      for (final e in signsRaw.entries)
        if (e.value is String) e.key: e.value as String,
    };
    final turns = HouseTurns.fromJson(readJson('house_v4_turns.json'));
    return _EsV4Pack._(
      base: base.pack,
      dialogueRules: rules,
      signs: signs,
      houseTurns: turns,
    );
  }

  final FakeTownPack base;
  @override
  final List<TownDialogueRule> dialogueRules;
  @override
  final Map<String, String> signs;
  @override
  final HouseTurns houseTurns;

  @override
  Language get language => base.language;
  @override
  TownLayout get layout => base.layout;
  @override
  Map<String, TownItem> get items => base.items;
  @override
  Map<String, TownRoomLayout> get rooms => base.rooms;
  @override
  Map<String, TownNpc> get npcs => base.npcs;
  @override
  Map<int, Map<String, String>> get countWords => base.countWords;
  @override
  Map<String, String> get digitWords => base.digitWords;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final pack = _EsV4Pack.load();

  test('feature_town family_house_* Dart files contain zero Spanish text and zero clip IDs', () {
    final playDir = Directory(
      '${repoRoot().path}/coqui/packages/features/feature_town/lib/src/play',
    );
    final files = playDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('family_house_'))
        .toList();
    expect(files.length, 11);

    final manifest = jsonDecode(
      File('${repoRoot().path}/content/town/es/audio_manifest.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final clipIds = (manifest['clips'] as Map<String, dynamic>).keys.where(
      (k) => k.startsWith('a1_house_v'),
    );
    final diacritics = RegExp(r'[áéíóúñüÁÉÍÓÚÑÜ¡¿]');

    for (final file in files) {
      final nonCommentLines = file
          .readAsStringSync()
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(
        diacritics.hasMatch(nonCommentLines),
        isFalse,
        reason: '${file.path} must contain zero Spanish characters',
      );
      for (final clip in clipIds) {
        expect(
          nonCommentLines.contains(clip),
          isFalse,
          reason: '${file.path} must not contain clipId $clip',
        );
      }
    }
  });

  test(
    'elige & plain matchers match all V4.1 cases dynamically from pack data',
    () {
      final s05 = pack.houseTurns.slotById('S05')!;
      final s08 = pack.houseTurns.slotById('S08')!;
      final s11 = pack.houseTurns.slotById('S11')!;

      void expectElige(
        HouseTurnSlot slot,
        String input, {
        String? option,
        String? core,
      }) {
        final m = FamilyHouseTurns.matchElige(pack, slot, input);
        if (option == null) {
          expect(m, isA<EligeMiss>(), reason: '$slot "$input"');
        } else {
          expect(m, isA<EligePicked>(), reason: '$slot "$input"');
          final p = m as EligePicked;
          expect(p.optionId, option, reason: '$slot "$input" option');
          expect(p.gradedCoreId, core, reason: '$slot "$input" core');
        }
      }

      expectElige(s05, 'Sí', option: 'yes', core: 'adv_yes');
      expectElige(s05, 'No', option: 'no', core: 'adv_no');
      expectElige(s05, 'No quiero jugo.', option: 'no', core: 'adv_no');
      expectElige(s05, 'No, gracias.', option: 'no', core: 'adv_no');
      expectElige(s05, 'Sí, no.');
      expectElige(s05, 'No, sí.');
      expectElige(
        s05,
        'No quiero jugo, por favor.',
        option: 'no',
        core: 'adv_no',
      );
      expectElige(
        s05,
        'No quiero jugo, no quiero jugo.',
        option: 'no',
        core: 'adv_no',
      );
      expectElige(s05, 'Quiero jugo.', option: 'yes', core: null);
      expectElige(s05, 'Jugo, por favor.', option: 'yes', core: null);

      expectElige(s08, 'No tengo hambre.', option: 'no', core: 'adv_no');
      expectElige(s08, 'No quiero un guineo.', option: 'no', core: 'adv_no');
      expectElige(s08, 'No, sí.');
      expectElige(s08, 'Tengo hambre.', option: 'yes', core: null);
      expectElige(s08, 'Quiero un guineo.', option: 'yes', core: null);

      expectElige(s11, 'No quiero jugar.', option: 'no', core: 'adv_no');
      expectElige(s11, 'No, no quiero jugar.', option: 'no', core: 'adv_no');
      expectElige(s11, 'No, sí.');
      expectElige(s11, 'Quiero jugar.', option: 'yes', core: null);
      expectElige(s11, 'Vamos a jugar.', option: 'yes', core: null);

      final customSlot = HouseTurnSlot(
        id: 'S_CUSTOM',
        stepName: 'q6JuiceOffer',
        shape: HouseTurnShape.elige,
        options: [
          HouseTurnOption(
            id: 'yes',
            coreItemId: 'adv_yes',
            phrases: ['custom affirm'],
          ),
          HouseTurnOption(
            id: 'no',
            coreItemId: 'adv_no',
            phrases: ['custom decline'],
          ),
        ],
      );
      expectElige(customSlot, 'custom affirm', option: 'yes', core: null);
      expectElige(customSlot, 'no custom affirm', option: 'no', core: 'adv_no');
      expectElige(customSlot, 'Quiero jugo.');

      final s01 = pack.houseTurns.slotById('S01')!;
      final s04 = pack.houseTurns.slotById('S04')!;
      final s12 = pack.houseTurns.slotById('S12')!;
      final s14 = pack.houseTurns.slotById('S14')!;
      expect(
        FamilyHouseTurns.matchPlain(pack, s01, 'buenas'),
        isA<PlainCore>(),
      );
      expect(
        FamilyHouseTurns.matchPlain(pack, s14, 'como esta'),
        isA<PlainCore>(),
      );
      expect(
        FamilyHouseTurns.matchPlain(pack, s04, 'agua'),
        isA<PlainRedirect>(),
      );
      expect(
        FamilyHouseTurns.matchPlain(pack, s14, 'hola'),
        isA<PlainRedirect>(),
      );
      expect(
        FamilyHouseTurns.matchPlain(pack, s12, 'nos vemos'),
        isA<PlainPass>(),
      );

      expect(
        FamilyHouseTurns.isUsableTranscript('', recognized: true),
        isFalse,
      );
      expect(
        FamilyHouseTurns.isUsableTranscript('...', recognized: true),
        isFalse,
      );
      expect(
        FamilyHouseTurns.isUsableTranscript('hola', recognized: false),
        isFalse,
      );
      expect(
        FamilyHouseTurns.isUsableTranscript('hola', recognized: true),
        isTrue,
      );
    },
  );

  test('planLap handles all 255 open core sets with zero starvation and reload determinism', () {
    const groups = [
      ['phrase_hello'],
      ['adv_well'],
      ['phrase_youre_welcome'],
      ['phrase_please'],
      ['adv_yes', 'adv_no'],
      ['phrase_goodbye'],
      ['phrase_thank_you'],
      ['phrase_how_are_you'],
    ];

    for (var mask = 1; mask < (1 << groups.length); mask++) {
      final open = <String>{};
      for (var bit = 0; bit < groups.length; bit++) {
        if ((mask & (1 << bit)) != 0) open.addAll(groups[bit]);
      }
      final attempts = <String, int>{};
      final correct = <String, int>{};
      final roundServed = <String>{};
      final seenSlots = <String>{};

      final eligibleCount = pack.houseTurns.slots
          .where((s) => s.options.every((o) => open.contains(o.coreItemId)))
          .length;

      for (var lap = 0; lap < 20; lap++) {
        final plan = FamilyHouseTurns.planLap(
          pack: pack,
          openForSpeaking: open.contains,
          mouthAttempts: (id) => attempts[id] ?? 0,
          mouthCorrect: (id) => correct[id] ?? 0,
          roundServed: roundServed,
        );
        expect(plan.length, lessThanOrEqualTo(4));
        if (eligibleCount > 0) expect(plan, isNotEmpty);

        final state = FamilyHouseState()
          ..roundServed.addAll(roundServed)
          ..lapPlan.addAll(plan);
        final reloaded = FamilyHouseState()..restoreFrom(state.toJson());
        final planCopy = FamilyHouseTurns.planLap(
          pack: pack,
          openForSpeaking: open.contains,
          mouthAttempts: (id) => attempts[id] ?? 0,
          mouthCorrect: (id) => correct[id] ?? 0,
          roundServed: reloaded.roundServed,
        );
        expect(planCopy, plan);

        final quests = <int>{};
        for (final id in plan) {
          final slot = pack.houseTurns.slotById(id)!;
          final step = FamilyHouseStep.fromName(slot.stepName);
          expect(quests.add(step.questNumber), isTrue);
          seenSlots.add(id);
          roundServed.add(id);
          for (final opt in slot.options) {
            attempts[opt.coreItemId] = (attempts[opt.coreItemId] ?? 0) + 1;
            correct[opt.coreItemId] = (correct[opt.coreItemId] ?? 0) + 1;
          }
        }
      }

      for (final slot in pack.houseTurns.slots) {
        if (slot.options.every((o) => open.contains(o.coreItemId))) {
          expect(seenSlots.contains(slot.id), isTrue);
        }
      }
    }
  });

  test(
    'Write Matrix P0-P3c and S02 whole-step deltas with FakeProgressStore',
    () {
      ({
        _TownProgressFakeStore store,
        RoomScriptHost host,
        FamilyHouseScript script,
        List<RoomLine> played,
      })
      bootHost({
        required int stepLap,
        required FamilyHouseStep step,
        required List<String> lapPlan,
        String roomId = FamilyHouseBeats.frontRoomId,
        Set<String> openWords = const {},
        int bienAttempts = 0,
        bool quiet = false,
      }) {
        String keyOf(String itemId) => pack.items[itemId]!.progressKey;
        final store = _TownProgressFakeStore();
        for (final w in openWords) {
          final k = keyOf(w);
          store.markMet(k);
          store.put(
            WordRecord(
              w: k,
              primera: 1,
              ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
              mouth: SkillRecord(n: w == 'adv_well' ? bienAttempts : 0),
            ),
          );
        }

        final played = <RoomLine>[];
        final script = FamilyHouseScript(roomId: roomId, pack: pack);
        final s = FamilyHouseState()
          ..firstHouseVisitDone = stepLap > 1
          ..lap = stepLap
          ..lapRunning = true
          ..lapPlan.addAll(lapPlan)
          ..step = step
          ..quest = step.questNumber
          ..porchDoor = 'closed'
          ..porchShutters = 'open'
          ..abuelaAt = 'window';
        script.restore(s.toJson());

        final host = RoomScriptHost(
          script: script,
          pack: pack,
          lineDeck: TownA1LineDeck(rng: FakeRng(7)),
          worldFlags: const {},
          clock: FakeClock(),
          progress: store,
          quietModeOf: () => quiet,
          speechAvailableOf: () => true,
          onLines: played.addAll,
          onPersist: (_) {},
        );
        return (store: store, host: host, script: script, played: played);
      }

      String keyOf(String itemId) => pack.items[itemId]!.progressKey;

      // P3a on S05 touch elige (adv_yes + phrase_please @model, 0 mouth)
      final p3a = bootHost(
        stepLap: 2,
        step: FamilyHouseStep.q6JuiceOffer,
        lapPlan: const ['S05'],
      );
      p3a.host.enter();
      for (final line in List<RoomLine>.of(p3a.played)) {
        p3a.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      p3a.played.clear();
      expect(p3a.host.pickChoice('yes'), isTrue);
      for (final line in List<RoomLine>.of(p3a.played)) {
        p3a.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(p3a.store.isMet(keyOf('adv_yes')), isTrue);
      expect(
        p3a.store.word(keyOf('adv_yes'))?.oida ?? 0,
        greaterThanOrEqualTo(1),
      );
      expect(
        p3a.store.word(keyOf('phrase_please'))?.oida ?? 0,
        greaterThanOrEqualTo(1),
      );
      expect(p3a.store.word(keyOf('adv_yes'))?.mouth.n ?? 0, 0);

      // P0 on S02 non-live: met@live adv_well written as heard + @model phrase_thank_you
      final s02p0 = bootHost(
        stepLap: 1,
        step: FamilyHouseStep.q2HowAreYou,
        lapPlan: const [],
      );
      s02p0.host.enter();
      for (final line in List<RoomLine>.of(s02p0.played)) {
        s02p0.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(s02p0.store.isMet(keyOf('adv_well')), isFalse);
      expect(s02p0.store.word(keyOf('adv_well'))?.oida, 1);
      expect(s02p0.store.word(keyOf('phrase_thank_you'))?.oida, 1);
      expect(s02p0.store.word(keyOf('phrase_how_are_you'))?.oida, 1);
      expect(s02p0.script.debugState.step, FamilyHouseStep.q2OpenDoor);

      // P1 + P2a on S02 live (mouth.n == 0 -> model + ahora_tu, spoken 'bien' -> met + grade ok, zero @model rewrite)
      final s02p2a = bootHost(
        stepLap: 2,
        step: FamilyHouseStep.q2HowAreYou,
        lapPlan: const ['S02'],
        openWords: const {'adv_well'},
      );
      s02p2a.host.enter();
      for (final line in List<RoomLine>.of(s02p2a.played)) {
        s02p2a.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(s02p2a.script.speechPrompt, isNotNull);
      expect(s02p2a.store.word(keyOf('phrase_thank_you'))?.oida, 1);
      final preMouth = s02p2a.store.word(keyOf('adv_well'))?.mouth.n ?? 0;
      s02p2a.host.submitSpeechReply(transcript: 'bien', recognized: true);
      expect(s02p2a.store.isMet(keyOf('adv_well')), isTrue);
      expect(s02p2a.store.word(keyOf('adv_well'))?.mouth.n, preMouth + 1);
      expect(s02p2a.store.word(keyOf('adv_well'))?.mouth.bien, 1);

      // P3c on S02 live walkAway -> zero mouth writes and recordOnComplete: false model replay
      final s02p3c = bootHost(
        stepLap: 2,
        step: FamilyHouseStep.q2HowAreYou,
        lapPlan: const ['S02'],
        openWords: const {'adv_well'},
        bienAttempts: 2,
      );
      s02p3c.host.enter();
      s02p3c.played.clear();
      s02p3c.host.walkAway();
      expect(s02p3c.played.any((l) => l.recordOnComplete == false), isTrue);
      for (final line in List<RoomLine>.of(s02p3c.played)) {
        s02p3c.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(s02p3c.store.isMet(keyOf('adv_well')), isTrue);
      expect(s02p3c.store.word(keyOf('adv_well'))?.mouth.n, 2);
      expect(s02p3c.store.word(keyOf('adv_well'))?.mouth.bien ?? 0, 0);
      expect(s02p3c.store.word(keyOf('phrase_thank_you')), isNull);

      // P2b + redirect + P3b on S04 (redirect 'agua' keeps turn alive once; 2nd miss closes via model)
      final s04 = bootHost(
        stepLap: 2,
        step: FamilyHouseStep.q6AskWater,
        lapPlan: const ['S04'],
        openWords: const {'phrase_please'},
      );
      s04.store.put(
        WordRecord(
          w: keyOf('phrase_please'),
          primera: 1,
          ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
          mouth: SkillRecord(n: 1),
        ),
      );
      s04.host.enter();
      for (final line in List<RoomLine>.of(s04.played)) {
        s04.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      s04.played.clear();
      expect(
        s04.host.submitSpeechReply(transcript: 'agua', recognized: true),
        isTrue,
      );
      expect(s04.script.debugState.step, FamilyHouseStep.q6AskWater);
      expect(s04.played.any((l) => l.lineKey == 'q06_2_u2'), isTrue);
      for (final line in List<RoomLine>.of(s04.played)) {
        s04.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      // Miss 1 stays in live turn for retry; Miss 2 closes via P3b (grade ok:false + model + @bonus heard).
      s04.played.clear();
      expect(
        s04.host.submitSpeechReply(transcript: 'hola', recognized: true),
        isTrue,
      );
      for (final line in List<RoomLine>.of(s04.played)) {
        s04.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(s04.script.debugState.step, FamilyHouseStep.q6AskWater);

      s04.played.clear();
      expect(
        s04.host.submitSpeechReply(transcript: 'hola', recognized: true),
        isTrue,
      );
      for (final line in List<RoomLine>.of(s04.played)) {
        s04.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(s04.store.word(keyOf('phrase_please'))?.mouth.n, 2);
      expect(s04.store.word(keyOf('phrase_please'))?.mouth.bien ?? 0, 0);
      expect(
        s04.store.word(keyOf('item_water'))?.oida ?? 0,
        greaterThanOrEqualTo(1),
      );
      expect(s04.script.debugState.step, FamilyHouseStep.q6DrinkWater);

      // S12 passPhrase ('nos vemos') resolves clean pass without full 'adiós'
      final s12 = bootHost(
        stepLap: 2,
        step: FamilyHouseStep.q12Goodbye,
        lapPlan: const ['S12'],
        roomId: FamilyHouseBeats.patioRoomId,
        openWords: const {'phrase_goodbye'},
      );
      s12.host.enter();
      expect(s12.host.tapNpc('hermana'), isTrue);
      for (final line in List<RoomLine>.of(s12.played)) {
        s12.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(
        s12.host.submitSpeechReply(transcript: 'nos vemos', recognized: true),
        isTrue,
      );
      for (final line in List<RoomLine>.of(s12.played)) {
        s12.host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      // P2c on S12 passPhrase ('nos vemos'): zero grade, zero writes, advances cleanly.
      expect(s12.store.word(keyOf('phrase_goodbye'))?.mouth.n ?? 0, 0);
      expect(s12.store.word(keyOf('phrase_goodbye'))?.mouth.bien ?? 0, 0);
      expect(s12.script.debugState.step, FamilyHouseStep.q13GoBath);
    },
  );

  test('Quiet dock visibility on live plain vs elige', () {
    expect(
      RoomSubtitleLayer.showsQuietDock(
        quietMode: true,
        prompt: null,
        scriptSpeechPrompt: const RoomSpeechPromptView(
          id: 'q1MeetAbuela',
          targetWordId: 'phrase_hello',
          isCheck: false,
          bubbleChoices: [
            RoomSpeechBubbleOption(
              id: 'phrase_hello',
              itemId: 'phrase_hello',
              isCorrect: true,
            ),
          ],
        ),
      ),
      isFalse,
    );
    expect(
      RoomSubtitleLayer.showsQuietDock(
        quietMode: true,
        prompt: null,
        scriptSpeechPrompt: null,
      ),
      isTrue,
    );
  });

  testWidgets('360px control row width stays within viewport bounds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 360,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(width: 56, height: 48),
              const SizedBox(width: 8),
              SizedBox(width: NocheSize.mic * 0.75, height: 48),
              const SizedBox(width: 8),
              const SizedBox(width: 56, height: 48),
              const SizedBox(width: 8),
              SizedBox(width: NocheSize.touch, height: 48),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
