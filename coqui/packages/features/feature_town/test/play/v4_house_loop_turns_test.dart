import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_stage.dart';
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
          ..abuelaAt = 'at_window';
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
      expect(s04.store.word(keyOf('item_water'))?.oida ?? 0, 0);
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

  test(
    '9s repeating wait at 9/18/27/36s keeps plain & elige live turns alive',
    () {
      final store = _TownProgressFakeStore();
      for (final w in const {'adv_well', 'adv_yes', 'adv_no'}) {
        final k = pack.items[w]!.progressKey;
        store.markMet(k);
        store.put(
          WordRecord(
            w: k,
            primera: 1,
            ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
          ),
        );
      }

      void completeAll(RoomScriptHost h, List<RoomLine> q) {
        for (final line in List<RoomLine>.of(q)) {
          h.beatCompleted(
            line.lineKey ?? '',
            recordWrites: line.recordOnComplete,
          );
        }
        q.clear();
      }

      // Plain slot (S02)
      final plainPlayed = <RoomLine>[];
      final plainScript =
          FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
            ..restore(
              (FamilyHouseState()
                    ..firstHouseVisitDone = true
                    ..lap = 2
                    ..lapRunning = true
                    ..lapPlan.add('S02')
                    ..step = FamilyHouseStep.q2HowAreYou
                    ..quest = 2
                    ..porchShutters = 'open'
                    ..abuelaAt = 'at_window')
                  .toJson(),
            );
      final plainHost = RoomScriptHost(
        script: plainScript,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(21)),
        worldFlags: const {},
        clock: FakeClock(),
        progress: store,
        quietModeOf: () => false,
        speechAvailableOf: () => true,
        onLines: plainPlayed.addAll,
        onPersist: (_) {},
      );
      plainHost.enter();
      completeAll(plainHost, plainPlayed);
      expect(plainScript.debugState.turnActive, isTrue);
      expect(plainScript.checkTimeout, const Duration(seconds: 9));

      for (var tick = 0; tick < 4; tick++) {
        plainHost.checkTimeout();
        expect(plainScript.debugState.turnActive, isTrue);
        expect(plainScript.debugState.turnModelPlaying, isTrue);
        expect(
          plainPlayed.any((l) => l.lineKey == FamilyHouseBeats.ahoraTuBeatKey),
          isTrue,
        );
        expect(plainPlayed.every((l) => l.recordOnComplete == false), isTrue);
        completeAll(plainHost, plainPlayed);
        expect(plainScript.debugState.turnActive, isTrue);
        expect(plainScript.debugState.turnModelPlaying, isFalse);
        expect(plainScript.checkTimeout, const Duration(seconds: 9));
      }
      expect(store.word(pack.items['adv_well']!.progressKey)?.mouth.n ?? 0, 0);

      // Elige slot (S05)
      final eligePlayed = <RoomLine>[];
      final eligeScript =
          FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
            ..restore(
              (FamilyHouseState()
                    ..firstHouseVisitDone = true
                    ..lap = 2
                    ..lapRunning = true
                    ..lapPlan.add('S05')
                    ..step = FamilyHouseStep.q6JuiceOffer
                    ..quest = 6
                    ..abuelaAt = 'porch')
                  .toJson(),
            );
      final eligeHost = RoomScriptHost(
        script: eligeScript,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(22)),
        worldFlags: const {},
        progress: store,
        clock: FakeClock(),
        quietModeOf: () => false,
        speechAvailableOf: () => true,
        onLines: eligePlayed.addAll,
        onPersist: (_) {},
      );
      eligeHost.enter();
      completeAll(eligeHost, eligePlayed);
      expect(eligeScript.debugState.turnActive, isTrue);
      expect(eligeScript.hasChoiceDock, isTrue);
      expect(eligeScript.speechPrompt, isNotNull);
      expect(eligeScript.checkTimeout, const Duration(seconds: 9));

      for (var tick = 0; tick < 4; tick++) {
        eligeHost.checkTimeout();
        expect(eligeScript.debugState.turnActive, isTrue);
        expect(
          eligePlayed.any((l) => (l.lineKey ?? '').startsWith('q06_4_u1')),
          isTrue,
        );
        expect(eligePlayed.every((l) => l.recordOnComplete == false), isTrue);
        completeAll(eligeHost, eligePlayed);
        expect(eligeScript.debugState.turnActive, isTrue);
        expect(eligeScript.debugState.turnModelPlaying, isFalse);
      }
    },
  );

  test('reload recovery resets mid-playback and mid-model state cleanly at Q00.1/Q02.1/Q06.2/Q14.5', () {
    for (final step in [
      FamilyHouseStep.q0SayMami,
      FamilyHouseStep.q2HowAreYou,
      FamilyHouseStep.q6AskWater,
      FamilyHouseStep.q14HelloAbuela,
    ]) {
      // Mid-P0 playback
      final midPlayback = FamilyHouseState()
        ..step = step
        ..quest = step.questNumber
        ..introSpokenForStep = true
        ..q00MicTutorialStarted = step == FamilyHouseStep.q0SayMami
        ..q00Strikes = step == FamilyHouseStep.q0SayMami ? 1 : 0;
      final restoredP0 = FamilyHouseState()..restoreFrom(midPlayback.toJson());
      expect(restoredP0.introSpokenForStep, isFalse, reason: '$step P0');
      expect(restoredP0.turnActive, isFalse, reason: '$step P0');
      if (step == FamilyHouseStep.q0SayMami) {
        expect(restoredP0.q00MicTutorialStarted, isFalse);
        expect(restoredP0.q00Strikes, 0);
      }

      // Mid-live-model
      final midModel = FamilyHouseState()
        ..step = step
        ..quest = step.questNumber
        ..introSpokenForStep = true
        ..turnActive = true
        ..turnModelPlaying = true
        ..q00MicTutorialStarted = step == FamilyHouseStep.q0SayMami
        ..turnMissCount = 1;
      final restoredLive = FamilyHouseState()..restoreFrom(midModel.toJson());
      expect(restoredLive.introSpokenForStep, isFalse, reason: '$step live');
      expect(restoredLive.turnActive, isFalse, reason: '$step live');
      expect(restoredLive.turnModelPlaying, isFalse, reason: '$step live');
      expect(restoredLive.turnMissCount, 0, reason: '$step live');
    }

    // Re-entering Q02.1/Q06.2/Q14.5 cleanly replays the line/turn.
    for (final step in [
      FamilyHouseStep.q2HowAreYou,
      FamilyHouseStep.q6AskWater,
      FamilyHouseStep.q14HelloAbuela,
    ]) {
      final saved = FamilyHouseState()
        ..step = step
        ..quest = step.questNumber
        ..introSpokenForStep = true
        ..turnActive = true
        ..turnModelPlaying = true;
      final script = FamilyHouseScript(
        roomId: FamilyHouseBeats.frontRoomId,
        pack: pack,
      )..restore(saved.toJson());
      final lines = <RoomLine>[];
      RoomScriptHost(
        script: script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(23)),
        worldFlags: const {},
        clock: FakeClock(),
        progress: _TownProgressFakeStore(),
        onLines: lines.addAll,
        onPersist: (_) {},
      ).enter();
      expect(lines, isNotEmpty, reason: 'Replay lines on $step reload');
    }
  });

  test('S03 stays live after initial q05_5_u3 model completes and S01 P0/P1 write zero item_grandmother', () {
    final store = _TownProgressFakeStore();
    for (final w in const {'phrase_youre_welcome', 'phrase_hello'}) {
      final k = pack.items[w]!.progressKey;
      store.markMet(k);
      store.put(
        WordRecord(
          w: k,
          primera: 1,
          ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
        ),
      );
    }

    // S03 live turn stays active after q05_5_u3 finishes
    final s03Lines = <RoomLine>[];
    final s03Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S03')
                  ..step = FamilyHouseStep.q5WaterSmall
                  ..quest = 5
                  ..heldItemId = 'item_water')
                .toJson(),
          );
    final s03Host = RoomScriptHost(
      script: s03Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(24)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: s03Lines.addAll,
      onPersist: (_) {},
    );
    s03Host.enter();
    expect(s03Host.tapProp('plant_small_pot_2'), isTrue);
    expect(s03Host.tapProp('plant_small_pot_2'), isFalse); // double-tap guard
    for (final line in List<RoomLine>.of(s03Lines)) {
      s03Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(s03Script.debugState.step, FamilyHouseStep.q5WaterSmall);
    expect(s03Script.debugState.turnActive, isTrue);
    expect(s03Script.speechPrompt, isNotNull);

    // S01 P1 & P0 write ZERO item_grandmother
    for (final live in [true, false]) {
      final s01Store = _TownProgressFakeStore();
      if (live) {
        final k = pack.items['phrase_hello']!.progressKey;
        s01Store.markMet(k);
        s01Store.put(
          WordRecord(
            w: k,
            primera: 1,
            ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
          ),
        );
      }
      final s01Lines = <RoomLine>[];
      var rightTones = 0;
      final s01Script =
          FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
            ..restore(
              (FamilyHouseState()
                    ..firstHouseVisitDone = live
                    ..lap = live ? 2 : 1
                    ..lapRunning = true
                    ..lapPlan.addAll(live ? const ['S01'] : const [])
                    ..step = FamilyHouseStep.q1MeetAbuela
                    ..quest = 1
                    ..porchShutters = 'open'
                    ..abuelaAt = 'at_window')
                  .toJson(),
            );
      final s01Host = RoomScriptHost(
        script: s01Script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(25)),
        worldFlags: const {},
        clock: FakeClock(),
        progress: s01Store,
        quietModeOf: () => false,
        speechAvailableOf: () => true,
        onRightTone: () => rightTones++,
        onLines: s01Lines.addAll,
        onPersist: (_) {},
      );
      s01Host.enter();
      s01Host.tapNpc('abuela');
      for (final line in List<RoomLine>.of(s01Lines)) {
        s01Host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      s01Lines.clear();
      if (live) {
        s01Host.submitSpeechReply(transcript: 'hola', recognized: true);
        expect(rightTones, 1);
      }
      expect(
        s01Store.word(pack.items['item_grandmother']!.progressKey)?.oida ?? 0,
        0,
        reason: 'S01 live=$live must write zero item_grandmother',
      );
    }
  });

  test('unusable recognition counts zero misses, uses listener voice, plus mouth>=1 skip, plan markers, usedClipIds, S12 right tone, offered taps, abort', () {
    final store = _TownProgressFakeStore();
    for (final w in const {
      'adv_well',
      'verb_drink_take',
      'phrase_goodbye',
      'phrase_hello',
      'adv_yes',
      'adv_no',
    }) {
      final k = pack.items[w]!.progressKey;
      store.markMet(k);
      store.put(
        WordRecord(
          w: k,
          primera: 1,
          ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
          mouth: SkillRecord(n: w == 'adv_well' ? 1 : 0),
        ),
      );
    }

    // 1) mouth.n >= 1 skips model & ahora_tu and marks lapServed/roundServed even when quiet.
    final quietLines = <RoomLine>[];
    final quietScript =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S02')
                  ..step = FamilyHouseStep.q2HowAreYou
                  ..quest = 2)
                .toJson(),
          );
    RoomScriptHost(
      script: quietScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(26)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => true,
      speechAvailableOf: () => true,
      onLines: quietLines.addAll,
      onPersist: (_) {},
    ).enter();
    expect(quietScript.debugState.lapServed, contains('S02'));
    expect(quietScript.debugState.roundServed, contains('S02'));
    expect(quietScript.debugState.usedClipIds, isNotEmpty);

    // 2) Live S02 with mouth.n >= 1 skips model & ahora_tu (opens mic right after lead-in).
    final skipLines = <RoomLine>[];
    final skipScript =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S02')
                  ..step = FamilyHouseStep.q2HowAreYou
                  ..quest = 2)
                .toJson(),
          );
    final skipHost = RoomScriptHost(
      script: skipScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(27)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: skipLines.addAll,
      onPersist: (_) {},
    );
    skipHost.enter();
    expect(
      skipLines.any((l) => l.lineKey == FamilyHouseBeats.ahoraTuBeatKey),
      isFalse,
    );
    expect(skipLines.any((l) => l.lineKey == 'q02_1_u2'), isFalse);

    // 3) Unusable recognition uses listener voice ('papa' on S07, 'mama' on Q00) and counts 0 misses.
    final papaLines = <RoomLine>[];
    final papaScript =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S07')
                  ..step = FamilyHouseStep.q8GreetPapi
                  ..quest = 8
                  ..porchShutters = 'open'
                  ..papaAt = 'at_window')
                .toJson(),
          );
    final papaHost = RoomScriptHost(
      script: papaScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(28)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: papaLines.addAll,
      onPersist: (_) {},
    );
    papaHost.enter();
    papaHost.tapNpc('papa');
    for (final line in List<RoomLine>.of(papaLines)) {
      papaHost.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    papaLines.clear();
    expect(
      papaHost.submitSpeechReply(transcript: '...', recognized: true),
      isTrue,
    );
    expect(
      papaHost.submitSpeechReply(transcript: '123', recognized: false),
      isTrue,
    );
    expect(papaScript.debugState.turnMissCount, 0);
    expect(papaLines.where((l) => l.speakerId == 'papa').length, 2);

    // 4) S12 'nos vemos' fires right tone and aborts clean on non-target NPC tap.
    var s12RightTones = 0;
    final s12Lines = <RoomLine>[];
    final s12Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.patioRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S12')
                  ..step = FamilyHouseStep.q12Goodbye
                  ..quest = 12)
                .toJson(),
          );
    final s12Host = RoomScriptHost(
      script: s12Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(29)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onRightTone: () => s12RightTones++,
      onLines: s12Lines.addAll,
      onPersist: (_) {},
    );
    s12Host.enter();
    s12Host.tapNpc('hermana');
    for (final line in List<RoomLine>.of(s12Lines)) {
      s12Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(
      s12Host.submitSpeechReply(transcript: 'nos vemos', recognized: true),
      isTrue,
    );
    expect(s12RightTones, 1);

    // 5) Offered taps on Q06.4 (Abuela -> 'yes'), Q09.6 (Abuela & kitchen_guineo -> 'yes'), Q12.5 (balls -> 'yes').
    final q06Tap =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..step = FamilyHouseStep.q6JuiceOffer
                  ..quest = 6
                  ..abuelaAt = 'porch'
                  ..turnActive = true
                  ..turnModelPlaying = false)
                .toJson(),
          );
    final q06TapHost = RoomScriptHost(
      script: q06Tap,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(30)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      onLines: (_) {},
      onPersist: (_) {},
    );
    q06TapHost.enter();
    expect(q06Tap.hasChoiceDock, isFalse);
    q06TapHost.beatStarted('q06_4_u1');
    expect(q06TapHost.tapNpc('abuela'), isTrue);
    expect(q06Tap.debugState.step, FamilyHouseStep.q6DrinkJuice);

    for (final tapProp in [false, true]) {
      final q09Tap =
          FamilyHouseScript(roomId: FamilyHouseBeats.kitchenRoomId, pack: pack)
            ..restore(
              (FamilyHouseState()
                    ..step = FamilyHouseStep.q9AnotherGuineo
                    ..quest = 9
                    ..abuelaAt = 'kitchen'
                    ..kitchenGuineo = 'offered'
                    ..guineoBunch = 2
                    ..turnActive = true
                    ..turnModelPlaying = false)
                  .toJson(),
            );
      final q09TapHost = RoomScriptHost(
        script: q09Tap,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(31)),
        worldFlags: const {},
        clock: FakeClock(),
        progress: store,
        onLines: (_) {},
        onPersist: (_) {},
      );
      q09TapHost.enter();
      expect(q09Tap.hasChoiceDock, isFalse);
      q09TapHost.beatStarted('q09_6_u1');
      expect(
        tapProp
            ? q09TapHost.tapProp('kitchen_guineo')
            : q09TapHost.tapNpc('abuela'),
        isTrue,
      );
      expect(q09Tap.debugState.step, FamilyHouseStep.q9EatSecondGuineo);
    }

    final q12Tap =
        FamilyHouseScript(roomId: FamilyHouseBeats.patioRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..step = FamilyHouseStep.q12WantPlay
                  ..quest = 12
                  ..turnActive = true
                  ..turnModelPlaying = false)
                .toJson(),
          );
    final q12TapHost = RoomScriptHost(
      script: q12Tap,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(32)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      onLines: (_) {},
      onPersist: (_) {},
    );
    q12TapHost.enter();
    expect(q12Tap.hasChoiceDock, isFalse);
    q12TapHost.beatStarted('q12_5_u1');
    expect(q12TapHost.tapProp('patio_ball_big'), isTrue);
    expect(q12Tap.debugState.step, FamilyHouseStep.q12Ball1);

    // 6) Tapping wrong NPC during live turn aborts via P3c.
    final abortLines = <RoomLine>[];
    final abortScript =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S02')
                  ..step = FamilyHouseStep.q2HowAreYou
                  ..quest = 2)
                .toJson(),
          );
    final abortHost = RoomScriptHost(
      script: abortScript,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(33)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: abortLines.addAll,
      onPersist: (_) {},
    );
    abortHost.enter();
    for (final line in List<RoomLine>.of(abortLines)) {
      abortHost.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    abortLines.clear();
    expect(abortScript.debugState.turnActive, isTrue);
    expect(abortScript.debugState.turnModelPlaying, isFalse);
    expect(abortHost.tapNpc('mama'), isTrue);
    expect(abortScript.debugState.turnActive, isFalse);
    expect(abortLines.every((l) => l.recordOnComplete == false), isTrue);
  });

  test('R2 fixes: mouth.n>=1 tap/reload slots open mic without stale pendingMicOpenLineKey, 12s checkTimeout backstop, S05 touch decline writes metContext + @model, and listener NPC tap is no-op', () {
    void seedMouthSeen(_TownProgressFakeStore store, List<String> items) {
      for (final id in items) {
        final k = pack.items[id]!.progressKey;
        store.markMet(k);
        store.put(
          WordRecord(
            w: k,
            primera: 1,
            ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
            mouth: SkillRecord(n: 1),
          ),
        );
      }
    }

    // 1) Tap-started S01, S07, S10 with mouth.n >= 1 open mic immediately without stale pendingMicOpenLineKey.
    final tapStore = _TownProgressFakeStore();
    seedMouthSeen(tapStore, [
      'phrase_hello',
      'phrase_thank_you',
      'phrase_youre_welcome',
    ]);

    // S01 (tap abuela after q01_2_u2 was queued earlier)
    final s01Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S01')
                  ..step = FamilyHouseStep.q1TapWindow
                  ..quest = 1)
                .toJson(),
          );
    final s01Host = RoomScriptHost(
      script: s01Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(40)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: tapStore,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: (_) {},
      onPersist: (_) {},
    );
    s01Host.enter();
    expect(s01Host.tapProp(FamilyHouseBeats.shutterPropId), isTrue);
    expect(s01Script.debugState.step, FamilyHouseStep.q1MeetAbuela);
    s01Host.checkTimeout();
    expect(s01Script.debugState.lastPromptLineKey, 'q01_3_h1');
    expect(s01Host.tapNpc('abuela'), isTrue);
    expect(s01Script.debugState.turnActive, isTrue);
    expect(s01Script.debugState.turnModelPlaying, isFalse);
    expect(s01Script.debugState.pendingMicOpenLineKey, isNull);
    expect(s01Script.speechPrompt, isNotNull);
    // Tapping slot's own listener NPC ('abuela') during live mic is a no-op; tapping 'mama' aborts.
    expect(s01Host.tapNpc('abuela'), isFalse);
    expect(s01Script.debugState.turnActive, isTrue);
    expect(s01Script.speechPrompt, isNotNull);
    expect(s01Host.tapNpc('mama'), isTrue);
    expect(s01Script.debugState.turnActive, isFalse);

    // S07 (tap papa after q08_3_u1 was queued on door tap)
    final s07Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S07')
                  ..step = FamilyHouseStep.q8CheckPuerta
                  ..quest = 8)
                .toJson(),
          );
    final s07Host = RoomScriptHost(
      script: s07Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(41)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: tapStore,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: (_) {},
      onPersist: (_) {},
    );
    s07Host.enter();
    expect(s07Host.tapDoor('door_to_living'), isTrue);
    expect(s07Script.debugState.step, FamilyHouseStep.q8GreetPapi);
    expect(s07Script.debugState.lastPromptLineKey, 'q08_3_u1');
    expect(s07Host.tapNpc('papa'), isTrue);
    expect(s07Script.debugState.turnActive, isTrue);
    expect(s07Script.debugState.turnModelPlaying, isFalse);
    expect(s07Script.debugState.pendingMicOpenLineKey, isNull);
    expect(s07Script.speechPrompt, isNotNull);
    // Listener NPC ('papa') tap is a no-op; other NPC ('mama') aborts.
    expect(s07Host.tapNpc('papa'), isFalse);
    expect(s07Script.debugState.turnActive, isTrue);
    expect(s07Host.tapNpc('mama'), isTrue);
    expect(s07Script.debugState.turnActive, isFalse);

    // S10 (tap hermana after q12_3_u1 was queued on patio entry)
    final s10Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.patioRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S10')
                  ..step = FamilyHouseStep.q12GoPatio
                  ..quest = 12)
                .toJson(),
          );
    final s10Host = RoomScriptHost(
      script: s10Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(42)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: tapStore,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: (_) {},
      onPersist: (_) {},
    );
    s10Host.enter();
    expect(s10Script.debugState.step, FamilyHouseStep.q12MeetSofia);
    expect(s10Script.debugState.lastPromptLineKey, 'q12_3_u1');
    expect(s10Host.tapNpc('hermana'), isTrue);
    expect(s10Script.debugState.turnActive, isTrue);
    expect(s10Script.debugState.turnModelPlaying, isFalse);
    expect(s10Script.debugState.pendingMicOpenLineKey, isNull);
    expect(s10Script.speechPrompt, isNotNull);
    // Listener NPC ('hermana') tap is a no-op; other NPC ('mama') aborts.
    expect(s10Host.tapNpc('hermana'), isFalse);
    expect(s10Script.debugState.turnActive, isTrue);
    expect(s10Host.tapNpc('mama'), isTrue);
    expect(s10Script.debugState.turnActive, isFalse);

    // 2) Reload S03 and S09 with mouth.n >= 1 open mic immediately (playLeadIn: false, no queued line).
    final s03Reload =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S03')
                  ..step = FamilyHouseStep.q5WaterSmall
                  ..quest = 5
                  ..plantSmall2 = 'watered'
                  ..lastPromptLineKey = 'q05_5_u2')
                .toJson(),
          );
    RoomScriptHost(
      script: s03Reload,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(43)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: tapStore,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(s03Reload.debugState.turnActive, isTrue);
    expect(s03Reload.debugState.turnModelPlaying, isFalse);
    expect(s03Reload.debugState.pendingMicOpenLineKey, isNull);
    expect(s03Reload.speechPrompt, isNotNull);

    final s09Reload =
        FamilyHouseScript(roomId: FamilyHouseBeats.livingRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S09')
                  ..step = FamilyHouseStep.q10GivePapaGuineo
                  ..quest = 10
                  ..kitchenGuineo = 'given'
                  ..lastPromptLineKey = 'q10_2_u2')
                .toJson(),
          );
    RoomScriptHost(
      script: s09Reload,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(44)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: tapStore,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: (_) {},
      onPersist: (_) {},
    ).enter();
    expect(s09Reload.debugState.turnActive, isTrue);
    expect(s09Reload.debugState.turnModelPlaying, isFalse);
    expect(s09Reload.debugState.pendingMicOpenLineKey, isNull);
    expect(s09Reload.speechPrompt, isNotNull);

    // 3) Live S03 tap with mouth.n >= 1 waits ONLY for explicit afterLineKey 'q05_5_u2',
    //    and checkTimeout returns 12s backstop if pendingMicOpenLineKey beat is dropped.
    final s03Tap =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S03')
                  ..step = FamilyHouseStep.q5WaterSmall
                  ..quest = 5
                  ..heldItemId = 'item_water')
                .toJson(),
          );
    final s03TapHost = RoomScriptHost(
      script: s03Tap,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(45)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: tapStore,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: (_) {},
      onPersist: (_) {},
    );
    s03TapHost.enter();
    expect(s03TapHost.tapProp('plant_small_pot_2'), isTrue);
    expect(s03Tap.debugState.turnActive, isTrue);
    expect(s03Tap.debugState.turnModelPlaying, isTrue);
    expect(s03Tap.debugState.pendingMicOpenLineKey, 'q05_5_u2');
    expect(s03Tap.checkTimeout, const Duration(seconds: 12));
    s03TapHost.checkTimeout();
    expect(s03Tap.debugState.turnActive, isTrue);
    expect(s03Tap.debugState.turnModelPlaying, isFalse);
    expect(s03Tap.debugState.turnAwaitingAutoReply, isFalse);
    expect(s03Tap.debugState.pendingMicOpenLineKey, isNull);
    expect(s03Tap.speechPrompt, isNotNull);

    // 4) S05 touch decline (Visit 1 AND live Lap 2) writes metContext('adv_no') + heardInLine('phrase_thank_you')
    //    with zero Skill.mouth grade.
    for (final liveLap2 in [false, true]) {
      final s05Store = _TownProgressFakeStore();
      final noKey = pack.items['adv_no']!.progressKey;
      final tyKey = pack.items['phrase_thank_you']!.progressKey;
      if (liveLap2) {
        for (final w in const {'adv_yes', 'adv_no'}) {
          final k = pack.items[w]!.progressKey;
          s05Store.markMet(k);
          s05Store.put(
            WordRecord(
              w: k,
              primera: 1,
              ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
            ),
          );
        }
      }
      final beforeTyOida = s05Store.word(tyKey)?.oida ?? 0;
      final beforeNoOida = s05Store.word(noKey)?.oida ?? 0;
      final s05Lines = <RoomLine>[];
      final s05Script =
          FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
            ..restore(
              (FamilyHouseState()
                    ..firstHouseVisitDone = liveLap2
                    ..lap = liveLap2 ? 2 : 1
                    ..lapRunning = true
                    ..lapPlan.addAll(liveLap2 ? const ['S05'] : const [])
                    ..step = FamilyHouseStep.q6JuiceOffer
                    ..quest = 6
                    ..abuelaAt = 'porch')
                  .toJson(),
            );
      final s05Host = RoomScriptHost(
        script: s05Script,
        pack: pack,
        lineDeck: TownA1LineDeck(rng: FakeRng(46)),
        worldFlags: const {},
        clock: FakeClock(),
        progress: s05Store,
        quietModeOf: () => false,
        speechAvailableOf: () => true,
        onLines: s05Lines.addAll,
        onPersist: (_) {},
      );
      s05Host.enter();
      for (final line in List<RoomLine>.of(s05Lines)) {
        s05Host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      s05Lines.clear();
      expect(s05Host.pickChoice('no'), isTrue);
      final u4 = s05Lines.where((l) => l.lineKey == 'q06_4_u4').toList();
      expect(u4, hasLength(1));
      expect(u4.first.recordOnComplete, isTrue);
      for (final line in List<RoomLine>.of(s05Lines)) {
        s05Host.beatCompleted(
          line.lineKey ?? '',
          recordWrites: line.recordOnComplete,
        );
      }
      expect(s05Store.isMet(noKey), isTrue, reason: 'live=$liveLap2');
      expect(
        s05Store.word(noKey)?.oida ?? 0,
        beforeNoOida + 1,
        reason: 'live=$liveLap2',
      );
      expect(
        s05Store.word(tyKey)?.oida ?? 0,
        beforeTyOida + 1,
        reason: 'live=$liveLap2',
      );
      expect(s05Store.word(noKey)?.mouth.n ?? 0, 0, reason: 'live=$liveLap2');
    }
  });

  test('R3 fixes: q14AbuelaRests reload clears introSpokenForStep and S03/S02 P3b miss preserves outcome until fallback model completes', () {
    // 1) Codex R3 P1: Reloading at q14AbuelaRests with introSpokenForStep: true and
    //    q14DuskPausePending: false resets introSpokenForStep = false, restores Abuela at window,
    //    and lets tapping Abuela complete Q14 into Q15.
    final q14Saved = FamilyHouseState()
      ..step = FamilyHouseStep.q14AbuelaRests
      ..quest = 14
      ..porchDoor = 'closed'
      ..porchShutters = 'closed'
      ..abuelaAt = 'inside'
      ..introSpokenForStep = true
      ..q14DuskPausePending = false;
    final q14Restored = FamilyHouseState()
      ..restoreFrom(
        jsonDecode(jsonEncode(q14Saved.toJson())) as Map<String, Object?>,
      );
    expect(q14Restored.introSpokenForStep, isFalse);
    expect(q14Restored.abuelaAt, 'at_window');
    expect(q14Restored.porchShutters, 'open');

    final q14Lines = <RoomLine>[];
    final q14Script = FamilyHouseScript(
      roomId: FamilyHouseBeats.frontRoomId,
      pack: pack,
    )..restore(q14Restored.toJson());
    final q14Host = RoomScriptHost(
      script: q14Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(47)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: _TownProgressFakeStore(),
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: q14Lines.addAll,
      onPersist: (_) {},
    );
    q14Host.enter();
    expect(q14Host.tapNpc('abuela'), isTrue);
    expect(
      q14Lines.any(
        (l) => l.lineKey == FamilyHouseBeats.abuelaDuskGoodbyeBeatKey,
      ),
      isTrue,
    );
    for (final line in List<RoomLine>.of(q14Lines)) {
      q14Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(q14Script.debugState.q14DuskPausePending, isTrue);
    q14Host.checkTimeout();
    expect(q14Script.debugState.step, FamilyHouseStep.q15CheckAbre);
    expect(q14Script.debugState.completedQuests, contains('quest_house_14'));

    // 2) Codex R3 P2: Live S03 (q5WaterSmall, mouth.n >= 1) 2nd miss grades mouth wrong ONLY,
    //    preserves step/p3bFallbackPending until q05_5_u3 completes, writes zero metContext/oida,
    //    and advances cleanly to q6NeedThirst once q05_5_u3 finishes.
    final s03Store = _TownProgressFakeStore();
    final ywKey = pack.items['phrase_youre_welcome']!.progressKey;
    s03Store.markMet(ywKey);
    s03Store.put(
      WordRecord(
        w: ywKey,
        primera: 1,
        ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
        mouth: SkillRecord(n: 1),
      ),
    );
    final beforeOida = s03Store.word(ywKey)?.oida ?? 0;
    final s03Lines = <RoomLine>[];
    final s03Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add('S03')
                  ..step = FamilyHouseStep.q5WaterSmall
                  ..quest = 5
                  ..heldItemId = 'item_water')
                .toJson(),
          );
    final s03Host = RoomScriptHost(
      script: s03Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(48)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: s03Store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: s03Lines.addAll,
      onPersist: (_) {},
    );
    s03Host.enter();
    expect(s03Host.tapProp('plant_small_pot_2'), isTrue);
    for (final line in List<RoomLine>.of(s03Lines)) {
      s03Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(s03Script.debugState.turnActive, isTrue);
    expect(s03Script.debugState.turnModelPlaying, isFalse);

    // 1st miss -> stays in live turn for retry.
    s03Lines.clear();
    expect(
      s03Host.submitSpeechReply(transcript: 'hola', recognized: true),
      isTrue,
    );
    for (final line in List<RoomLine>.of(s03Lines)) {
      s03Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(s03Script.debugState.step, FamilyHouseStep.q5WaterSmall);
    expect(s03Script.debugState.turnActive, isTrue);

    // 2nd miss -> P3b fallback queues q05_5_u3 without advancing yet.
    s03Lines.clear();
    expect(
      s03Host.submitSpeechReply(transcript: 'hola', recognized: true),
      isTrue,
    );
    expect(s03Script.debugState.step, FamilyHouseStep.q5WaterSmall);
    expect(s03Script.debugState.turnActive, isFalse);
    expect(s03Script.debugState.turnModelPlaying, isFalse);
    expect(s03Script.debugState.turnMissCount, 2);
    expect(s03Script.debugState.p3bFallbackPending, isTrue);
    expect(s03Lines.map((l) => l.lineKey).toList(), ['q05_5_u3']);
    expect(s03Lines.single.recordOnComplete, isTrue);

    // Completing q05_5_u3 writes ZERO metContext/oida and advances cleanly to q6NeedThirst.
    s03Host.beatCompleted(
      'q05_5_u3',
      recordWrites: s03Lines.single.recordOnComplete,
    );
    expect(s03Store.word(ywKey)?.mouth.n, 2);
    expect(s03Store.word(ywKey)?.mouth.bien ?? 0, 0);
    expect(s03Store.word(ywKey)?.oida ?? 0, beforeOida);
    expect(s03Script.debugState.p3bFallbackPending, isFalse);
    expect(s03Script.debugState.step, FamilyHouseStep.q6NeedThirst);
  });

  test('R4 P1: Visit-1 S01 mid-narration stray taps queue zero lines and q01_3_u4 advances to q1TapWindowAgain', () {
    final s01Lines = <RoomLine>[];
    final s01Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.frontRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..step = FamilyHouseStep.q1MeetAbuela
                  ..quest = 1
                  ..porchShutters = 'open'
                  ..abuelaAt = 'at_window')
                .toJson(),
          );
    final s01Host = RoomScriptHost(
      script: s01Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(49)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: _TownProgressFakeStore(),
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: s01Lines.addAll,
      onPersist: (_) {},
    );
    s01Host.enter();

    // Before tapping Abuela, stray prop taps must be silent (no q01_3_h1).
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(s01Script.debugState),
      isFalse,
    );
    expect(s01Host.tapProp(FamilyHouseBeats.shutterPropId), isFalse);
    expect(s01Host.tapChair('porch_chair_kid'), isFalse);
    expect(s01Lines, isEmpty);

    // Tapping Abuela starts Visit-1 S01 narration (q01_3_u1..q01_3_u4).
    expect(s01Host.tapNpc(FamilyHouseBeats.guestAbuelaId), isTrue);
    expect(s01Script.debugState.introSpokenForStep, isTrue);
    expect(s01Script.debugState.turnActive, isFalse);
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(s01Script.debugState),
      isTrue,
    );
    expect(s01Lines.map((l) => l.lineKey).toList(), [
      'q01_3_u1',
      'q01_3_u2_boy',
      'q01_3_u3',
      'q01_3_u4',
    ]);
    final initialLines = List<RoomLine>.of(s01Lines);
    s01Lines.clear();

    // Stray taps mid-narration (window, chair, Mami, Abuela, doorway) queue ZERO lines.
    expect(s01Host.tapProp(FamilyHouseBeats.shutterPropId), isFalse);
    expect(s01Host.tapProp('porch_table_water'), isFalse);
    expect(s01Host.tapChair('porch_chair_kid'), isFalse);
    expect(s01Host.tapNpc(FamilyHouseBeats.companionMamaId), isFalse);
    expect(s01Host.tapNpc(FamilyHouseBeats.guestAbuelaId), isFalse);
    expect(s01Host.tapDoor('door_to_living'), isFalse);
    expect(s01Lines, isEmpty);
    expect(s01Script.debugState.step, FamilyHouseStep.q1MeetAbuela);

    // Completing q01_3_u1..u4 advances cleanly to q1TapWindowAgain and allows window tap.
    for (final line in initialLines) {
      s01Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(s01Script.debugState.step, FamilyHouseStep.q1TapWindowAgain);
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(s01Script.debugState),
      isFalse,
    );
    expect(s01Lines.map((l) => l.lineKey).toList(), [
      'q01_4_u1',
      'q01_4_u2',
      'q01_4_u3',
    ]);
    s01Lines.clear();
    expect(s01Host.tapProp(FamilyHouseBeats.shutterPropId), isTrue);
    expect(s01Lines.map((l) => l.lineKey).toList(), ['q01_4_u4']);

    // Waiting-for-action steps stay unlocked until the action triggers narration,
    // and live q13TakeEat mic-open clears q13PostEatLinesPending for abort taps.
    final q5Waiting = FamilyHouseState()
      ..step = FamilyHouseStep.q5WaterSmall
      ..quest = 5
      ..heldItemId = 'item_water';
    expect(FamilyHouseStage.isNarrationProgressionInFlight(q5Waiting), isFalse);

    final q10Waiting = FamilyHouseState()
      ..step = FamilyHouseStep.q10GivePapaGuineo
      ..quest = 10
      ..heldItemId = 'item_banana';
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(q10Waiting),
      isFalse,
    );

    final q13Slot = FamilyHouseTurns.slotForStep(
      pack,
      FamilyHouseStep.q13TakeEat,
    )!;
    final q13Store = _TownProgressFakeStore();
    for (final opt in q13Slot.options) {
      final k = pack.items[opt.coreItemId]!.progressKey;
      q13Store
        ..markMet(k)
        ..put(
          WordRecord(
            w: k,
            primera: 1,
            ear: SkillRecord(n: 4, bien: 4, etapa: 3, due: 0),
          ),
        );
    }
    final q13Script =
        FamilyHouseScript(roomId: FamilyHouseBeats.kitchenRoomId, pack: pack)
          ..restore(
            (FamilyHouseState()
                  ..firstHouseVisitDone = true
                  ..lap = 2
                  ..lapRunning = true
                  ..lapPlan.add(q13Slot.id)
                  ..step = FamilyHouseStep.q13TakeEat
                  ..quest = 13
                  ..kitchenGuineo = 'offered'
                  ..abuelaAt = 'kitchen'
                  ..abuelaHeldItemId = 'item_banana')
                .toJson(),
          );
    final q13Lines = <RoomLine>[];
    final q13Host = RoomScriptHost(
      script: q13Script,
      pack: pack,
      lineDeck: TownA1LineDeck(rng: FakeRng(50)),
      worldFlags: const {},
      clock: FakeClock(),
      progress: q13Store,
      quietModeOf: () => false,
      speechAvailableOf: () => true,
      onLines: q13Lines.addAll,
      onPersist: (_) {},
    );
    q13Host.enter();
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(q13Script.debugState),
      isFalse,
    );
    expect(q13Host.tapProp('kitchen_guineo'), isTrue);
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(q13Script.debugState),
      isFalse,
    );
    expect(q13Host.drinkHeld(), isTrue);
    expect(q13Script.debugState.turnActive, isTrue);
    expect(q13Script.debugState.turnModelPlaying, isTrue);
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(q13Script.debugState),
      isTrue,
    );
    for (final line in List<RoomLine>.of(q13Lines)) {
      q13Host.beatCompleted(
        line.lineKey ?? '',
        recordWrites: line.recordOnComplete,
      );
    }
    expect(q13Script.debugState.turnActive, isTrue);
    expect(q13Script.debugState.turnModelPlaying, isFalse);
    expect(
      FamilyHouseStage.isNarrationProgressionInFlight(q13Script.debugState),
      isFalse,
    );
  });
}
