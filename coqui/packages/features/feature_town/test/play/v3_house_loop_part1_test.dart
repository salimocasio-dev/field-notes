import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d_registry.dart';
import 'package:feature_town/src/town_3d_stage_painter.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_need_icons.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../room_audio_channel_fakes.dart';
import '../town_porch_helpers.dart';
import '../town_room_test_helpers.dart';

/// Faithful [TownProgressStore] fake mirroring `PalabrasScheduler` semantics
/// for same-session rechecks, 10-minute miss cooldowns, 3-miss parking, and
/// spoken mastery.
final class _SrsTownProgressStore extends FakeProgressStore
    implements TownProgressStore {
  _SrsTownProgressStore({required super.clock, this.enableRecheck = true});

  static const int _dayMs = 24 * 60 * 60 * 1000;
  static const int _tenMinMs = 10 * 60 * 1000;

  final bool enableRecheck;
  final Set<String> metWords = <String>{};
  final Set<String> recheckWords = <String>{};
  final List<({String word, Skill skill, bool ok, bool intro})> answerLog = [];

  @override
  bool isMet(String w) => metWords.contains(w);

  @override
  bool needsSessionRecheck(String w) => recheckWords.contains(w);

  @override
  void markMet(String w) {
    if (metWords.contains(w)) return;
    metWords.add(w);
    if (enableRecheck) recheckWords.add(w);
    if (word(w) == null) {
      put(WordRecord(w: w, primera: clock.nowMs()));
    }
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

  @override
  List<String> due(Skill skill, {int? at}) {
    final t = at ?? clock.nowMs();
    final out = <String>[];
    for (final rec in words) {
      final s = rec.of(skill);
      if (s.due > 0 && s.due <= t && !(s.aparcada > t)) {
        out.add(rec.w);
      }
    }
    return out;
  }

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    answerLog.add((word: w, skill: skill, ok: ok, intro: intro));
    final t = clock.nowMs();
    final rec = word(w) ?? WordRecord(w: w, primera: t);
    final sr = rec.of(skill);
    sr.n++;
    sr.ultima = t;

    if (skill == Skill.ear && recheckWords.contains(w) && ok) {
      recheckWords.remove(w);
      sr.bien++;
      sr.fallos = 0;
      if (sr.etapa < 2) sr.etapa = 2;
      if (sr.gap == 0) sr.gap = 1;
      sr.due = t + _dayMs;
      sr.aciertos.add(t);
    } else if (ok) {
      sr.bien++;
      sr.fallos = 0;
      sr.seguidas++;
      if (sr.etapa < 2) sr.etapa = 2;
      if (sr.aciertos.isNotEmpty && sr.etapa < 3) sr.etapa = 3;
      sr.gap = sr.gap > 0 ? sr.gap * 2.5 : 1.0;
      sr.due = (t + sr.gap * _dayMs).round();
      sr.aciertos.add(t);
    } else {
      sr.seguidas = 0;
      sr.fallos++;
      sr.due = t + _tenMinMs;
      if (sr.fallos >= 3) {
        sr.aparcada = t + 7 * _dayMs;
        sr.due = sr.aparcada;
        sr.marca = 1;
        sr.fallos = 0;
        if (sr.etapa > 2) sr.etapa = 2;
        sr.aciertos.clear();
      }
    }
    put(rec);
    return sr;
  }
}

final class _ProbeLoopScript extends RoomScript {
  _ProbeLoopScript({
    this.room = 'family_house_front',
    this.npcsValue = const {},
    this.propStatesValue = const {},
    this.needCue,
    this.timeout,
  });

  final String room;
  final Map<String, NpcStageView> npcsValue;
  final Map<String, String> propStatesValue;
  RoomNeedCue? needCue;
  Duration? timeout;
  int checkTimeoutsFired = 0;
  void Function(RoomCtx c)? onAct;

  @override
  String get roomId => room;
  @override
  String get companionId => 'mama';
  @override
  List<QuestCard> get quests => const [];
  @override
  Map<String, NpcStageView> get npcs => npcsValue;
  @override
  HeldItemView? get heldItem => null;
  @override
  Set<String> get playerCosmetics => const {};
  @override
  Map<String, String> get propStates => propStatesValue;
  @override
  Set<String> get hiddenDoorwayIds => const {};
  @override
  Map<String, RoomTarget> get targets => const {};
  @override
  String? get highlightTargetId => null;
  @override
  String? get guidedDoorwayId => null;
  @override
  RoomNeedCue? get activeNeedCue => needCue;
  @override
  Duration? get checkTimeout => timeout;
  @override
  void onCheckTimeout(RoomCtx c) {
    checkTimeoutsFired++;
    onAct?.call(c);
  }

  @override
  String? get playerSeatId => null;
  @override
  void onEnter(RoomCtx c) => onAct?.call(c);
  @override
  bool onTapProp(RoomCtx c, String propId) {
    onAct?.call(c);
    return false;
  }

  @override
  bool onTapChair(RoomCtx c, String chairId) => false;
  @override
  bool onTapNpc(RoomCtx c, String npcId) => false;
  @override
  bool onTapDoor(RoomCtx c, String doorwayId) => false;
  @override
  bool onTapSelf(RoomCtx c) {
    onAct?.call(c);
    return true;
  }

  @override
  bool onDrinkHeld(RoomCtx c) => false;
  @override
  bool onPutDownHeld(RoomCtx c) => false;
  @override
  void onIdle(RoomCtx c) {}
  @override
  Map<String, Object?> save() => const {};
  @override
  void restore(Map<String, Object?> data) {}
}

({int minX, int maxX, int minY, int maxY}) _opaqueBounds(Sprite s) {
  var minX = s.w, maxX = -1, minY = s.h, maxY = -1;
  for (var y = 0; y < s.h; y++) {
    final row = y * s.w;
    for (var x = 0; x < s.w; x++) {
      if ((s.px[row + x] >>> 24) == 0) continue;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  return (minX: minX, maxX: maxX, minY: minY, maxY: maxY);
}

int _pixelDiff(Uint32List a, Uint32List b) {
  var n = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) n++;
  }
  return n;
}

Future<void> _tearDownRoom(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTownPack esPack;
  late CreatorSpritePack creators;
  late CreatorSpritePack angledCreators;
  late TownWorldSpritePack world;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;

  setUpAll(() {
    esPack = loadPorchEsPack();
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    angledCreators = CreatorSpritePack.decode(
      File('assets/creator_angled_hd_manifest.json').readAsStringSync(),
      File('assets/creator_angled_hd_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
  });

  group('1. wordPhase & ProgressStore SRS integration', () {
    late FakeClock clock;
    late _SrsTownProgressStore progress;
    late _ProbeLoopScript script;
    late RoomScriptHost host;

    setUp(() {
      clock = FakeClock(1_000_000);
      progress = _SrsTownProgressStore(clock: clock);
      script = _ProbeLoopScript();
      host = RoomScriptHost(
        script: script,
        pack: esPack,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        worldFlags: const {},
        onLines: (_) {},
        onPersist: (_) {},
        progress: progress,
        clock: clock,
      );
    });

    tearDown(() => host.dispose());

    test('fresh -> taught -> check (via >=2 quests OR >=10 min) -> known', () {
      expect(host.wordPhase('item_water'), WordPhase.fresh);

      host.taught('item_water');
      expect(progress.isMet('agua'), isTrue);
      expect(progress.needsSessionRecheck('agua'), isTrue);
      expect(progress.word('agua')!.ear.etapa, 1);
      expect(
        host.houseSave.taughtLedger['agua'],
        const TaughtWordEntry(quest: 0, atMs: 1_000_000),
      );
      expect(host.wordPhase('item_water'), WordPhase.taught);

      // After 1 quest and < 10 min, still taught.
      host.houseSave.setQuestNumber(1);
      clock.advance(const Duration(minutes: 5));
      expect(host.wordPhase('item_water'), WordPhase.taught);

      // Path A: >= 2 quests.
      host.houseSave.setQuestNumber(2);
      expect(host.wordPhase('item_water'), WordPhase.check);

      // Path B: < 2 quests but >= 10 minutes.
      host.houseSave.setQuestNumber(0);
      clock.advance(const Duration(minutes: 6)); // 11 min total
      expect(host.wordPhase('item_water'), WordPhase.check);

      // Pass silently (spoken: false) -> Skill.ear only, transitions to known.
      host.checked('item_water', passed: true, spoken: false);
      expect(progress.answerLog, [
        (word: 'agua', skill: Skill.ear, ok: true, intro: false),
      ]);
      expect(progress.word('agua')!.ear.etapa, 2);
      expect(progress.needsSessionRecheck('agua'), isFalse);
      expect(progress.isFullyLearned('agua'), isFalse);
      expect(host.wordPhase('item_water'), WordPhase.known);
    });

    test('isMet with ear.etapa == 0 and needsSessionRecheck == false stays taught then checks without prematurely returning known', () {
      final noRecheckProgress = _SrsTownProgressStore(
        clock: clock,
        enableRecheck: false,
      );
      final noRecheckHost = RoomScriptHost(
        script: script,
        pack: esPack,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        worldFlags: const {},
        onLines: (_) {},
        onPersist: (_) {},
        progress: noRecheckProgress,
        clock: clock,
      );
      addTearDown(noRecheckHost.dispose);

      expect(noRecheckHost.wordPhase('item_water'), WordPhase.fresh);

      noRecheckHost.taught('item_water');
      expect(noRecheckProgress.isMet('agua'), isTrue);
      expect(noRecheckProgress.needsSessionRecheck('agua'), isFalse);
      expect(noRecheckProgress.word('agua')!.ear.etapa, 1);
      expect(noRecheckHost.wordPhase('item_water'), WordPhase.taught);

      // After 1 quest and < 10 min, still taught (never known).
      noRecheckHost.houseSave.setQuestNumber(1);
      clock.advance(const Duration(minutes: 5));
      expect(noRecheckHost.wordPhase('item_water'), WordPhase.taught);

      // After 2 quests -> check.
      noRecheckHost.houseSave.setQuestNumber(2);
      expect(noRecheckHost.wordPhase('item_water'), WordPhase.check);

      // Or after >= 10 min with < 2 quests -> check.
      noRecheckHost.houseSave.setQuestNumber(0);
      clock.advance(const Duration(minutes: 6));
      expect(noRecheckHost.wordPhase('item_water'), WordPhase.check);

      // Only becomes known once proven (ear.etapa >= 2).
      noRecheckHost.checked('item_water', passed: true);
      expect(noRecheckProgress.word('agua')!.ear.etapa, 2);
      expect(noRecheckHost.wordPhase('item_water'), WordPhase.known);
    });

    test(
      'spoken pass writes both Skill.ear and Skill.mouth (isFullyLearned)',
      () {
        host.taught('item_juice');
        host.houseSave.setQuestNumber(2);
        expect(host.wordPhase('item_juice'), WordPhase.check);

        host.checked('item_juice', passed: true, spoken: true);
        expect(progress.answerLog, [
          (word: 'jugo', skill: Skill.ear, ok: true, intro: false),
          (word: 'jugo', skill: Skill.mouth, ok: true, intro: false),
        ]);
        expect(progress.isFullyLearned('jugo'), isTrue);
        expect(host.wordPhase('item_juice'), WordPhase.known);
      },
    );

    test('miss writes Skill.ear only (never Skill.mouth), cools down 10 min, and 3 misses park word', () {
      host.taught('item_door');
      host.houseSave.setQuestNumber(2);
      expect(host.wordPhase('item_door'), WordPhase.check);

      // 1st miss with spoken: true -> ONLY Skill.ear miss, NEVER Skill.mouth!
      host.checked('item_door', passed: false, spoken: true);
      expect(progress.answerLog, [
        (word: 'puerta', skill: Skill.ear, ok: false, intro: false),
      ]);
      expect(host.wordPhase('item_door'), WordPhase.taught);

      // Even after 10 min, same quest still blocks re-grading; advancing quest
      // before 10 min still stays taught due to 10-min cooldown.
      host.houseSave.setQuestNumber(3);
      clock.advance(const Duration(minutes: 5));
      expect(host.wordPhase('item_door'), WordPhase.taught);

      // Once 10 min cooldown elapses in the new quest -> back to check.
      clock.advance(const Duration(minutes: 5));
      expect(host.wordPhase('item_door'), WordPhase.check);

      // 2nd miss in quest 3 -> still recheck cooldown.
      host.checked('item_door', passed: false);
      expect(host.wordPhase('item_door'), WordPhase.taught);

      host.houseSave.setQuestNumber(4);
      clock.advance(const Duration(minutes: 10));
      expect(host.wordPhase('item_door'), WordPhase.check);

      // 3rd consecutive miss -> parked for 7 days.
      host.checked('item_door', passed: false);
      expect(progress.word('puerta')!.ear.aparcada, greaterThan(clock.nowMs()));
      expect(host.wordPhase('item_door'), WordPhase.parked);

      // checked() is ignored while parked.
      final logLenBefore = progress.answerLog.length;
      host.houseSave.setQuestNumber(6);
      host.checked('item_door', passed: true, spoken: true);
      expect(progress.answerLog.length, logLenBefore);
    });

    test('honesty rules: first answer only, taught cancels check, cancelCheckForQuest skips opposite pair', () {
      host.taught('item_water');
      host.taught('item_juice');
      host.houseSave.setQuestNumber(2);
      expect(host.wordPhase('item_water'), WordPhase.check);
      expect(host.wordPhase('item_juice'), WordPhase.check);

      // First answer only per quest: second checked() in quest 2 is ignored.
      host.checked('item_water', passed: true);
      host.checked('item_water', passed: false);
      expect(progress.answerLog, hasLength(1));

      // Calling taught() in the same quest prevents checked() in that quest.
      host.taught('item_drinking_glass');
      host.houseSave.setQuestNumber(4);
      expect(host.wordPhase('item_drinking_glass'), WordPhase.check);
      host.taught('item_drinking_glass'); // help triggered in quest 4
      expect(host.wordPhase('item_drinking_glass'), WordPhase.taught);
      host.checked('item_drinking_glass', passed: true);
      expect(progress.answerLog, hasLength(1));

      // Pair cancellation: cancelCheckForQuest skips opposite word for this quest.
      host.cancelCheckForQuest('item_juice');
      host.checked('item_juice', passed: true);
      expect(progress.answerLog, hasLength(1));

      // Advancing to next quest clears per-quest cancellation/grading lock.
      host.houseSave.setQuestNumber(5);
      expect(host.wordPhase('item_juice'), WordPhase.check);
      host.checked('item_juice', passed: true);
      expect(progress.answerLog, hasLength(2));
    });

    test(
      'due word on later day -> check; missing ledger on recheck word -> check',
      () {
        // Seed a due word from an earlier day.
        progress.put(
          WordRecord(
            w: 'silla',
            primera: clock.nowMs() - 86_400_000,
            ear: SkillRecord(etapa: 2, due: clock.nowMs() - 1000, gap: 1),
          ),
        );
        expect(host.wordPhase('item_chair'), WordPhase.check);

        // Seed a recheck word with no ledger entry (old save / reinstall).
        progress.markMet('ventana');
        expect(host.houseSave.taughtLedger.containsKey('ventana'), isFalse);
        expect(host.wordPhase('item_window'), WordPhase.check);
      },
    );
  });

  group('2. HouseLoopSave round-trip & cross-room persistence', () {
    test('persists questNumber, taughtLedger, all 7 need flags, and heldItemId across rooms', () {
      final persisted = <Map<String, Object?>>[];
      final clock = FakeClock(5_000_000);
      final progress = _SrsTownProgressStore(clock: clock);
      final frontScript = _ProbeLoopScript(room: 'family_house_front');
      final frontHost = RoomScriptHost(
        script: frontScript,
        pack: esPack,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        worldFlags: const {},
        onLines: (_) {},
        onPersist: persisted.add,
        progress: progress,
        clock: clock,
      );

      frontScript.onAct = (c) {
        c.houseSave.setQuestNumber(7);
        c.houseSave.heldItemId = 'kitchen_mug';
        for (final flag in HouseNeedFlag.values) {
          c.houseSave.markNeedProven(flag);
        }
        c.taught('item_water');
      };
      frontHost.tapSelf();
      frontHost.dispose();

      expect(persisted, isNotEmpty);
      final wire =
          jsonDecode(jsonEncode(persisted.last)) as Map<String, dynamic>;
      final rawHouse = wire[HouseLoopSave.worldFlagKey] as Map<String, dynamic>;
      final parsed = HouseLoopSave.fromJson(
        Map<String, Object?>.from(rawHouse),
      );
      expect(parsed.questNumber, 7);
      expect(parsed.heldItemId, 'kitchen_mug');
      expect(
        parsed.taughtLedger['agua'],
        const TaughtWordEntry(quest: 7, atMs: 5_000_000),
      );
      for (final flag in HouseNeedFlag.values) {
        expect(parsed.isNeedProven(flag), isTrue, reason: flag.key);
      }

      // Open a different room's host with those persisted worldFlags.
      final livingScript = _ProbeLoopScript(room: 'family_house_living');
      final livingHost = RoomScriptHost(
        script: livingScript,
        pack: esPack,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        worldFlags: Map<String, Object?>.from(wire),
        onLines: (_) {},
        onPersist: (_) {},
        progress: progress,
        clock: clock,
      );
      expect(livingHost.houseSave.questNumber, 7);
      expect(livingHost.houseSave.heldItemId, 'kitchen_mug');
      for (final flag in HouseNeedFlag.values) {
        expect(livingHost.houseSave.isNeedProven(flag), isTrue);
      }
      livingHost.dispose();
    });
  });

  group('3. RoomAudioChannel caption word-tap queueing', () {
    test('sayWordGloss, sayWordGlossWithFallback, and sayWordWithPhoneVoice queue behind dialogue and stopWordGloss cancels queued gloss without interrupting dialogue', () async {
      final clips = ControlledClipPlayer();
      final voice = FakePhoneVoice(supportedLocales: const {'es-US'});
      final events = <String>[];
      final channel = RoomAudioChannel(
        clips: clips,
        phoneVoice: voice,
        unrecordedClipIds: <String>{},
        gap: const Duration(milliseconds: 1),
        onSequenceEnd: () => events.add('end'),
      );
      addTearDown(channel.dispose);

      // Multi-beat dialogue + queued clip gloss.
      unawaited(
        channel.say(const [
          RoomBeat(text: 'line1', clipId: 'd1'),
          RoomBeat(text: 'line2', clipId: 'd2'),
        ]),
      );
      await settle();
      unawaited(channel.sayWordGloss('w_clip'));
      await settle();
      expect(clips.played, ['d1']);
      expect(channel.current?.clipId, 'd1');

      clips.finish('d1');
      await settle();
      expect(clips.played, ['d1', 'd2']);

      clips.finish('d2');
      await settle();
      expect(clips.played, ['d1', 'd2', 'w_clip']);
      clips.finish('w_clip');
      await settle();
      expect(events, ['end']);

      // Fallback & phone voice queueing, plus stopWordGloss cancelling queued gloss only.
      clips.failing.add('missing_gloss');
      unawaited(channel.say(const [RoomBeat(clipId: 'd3')]));
      await settle();
      unawaited(
        channel.sayWordGlossWithFallback(
          'missing_gloss',
          fallbackText: 'agua',
          locale: 'es-US',
        ),
      );
      await settle();
      expect(clips.active, 1);
      channel.stopWordGloss();
      await settle();
      expect(clips.active, 1);
      clips.finish('d3');
      await settle();
      expect(voice.spoken, isEmpty);
      expect(events, ['end', 'end']);
    });

    testWidgets(
      'tapping caption word while dialogue plays shows meaning bubble immediately without interrupting dialogue',
      (tester) async {
        setPhoneViewport(tester);
        final clips = ControlledClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final base = fakeServices(clips: clips, reduceMotion: true);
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
          townEngine: engine,
          townPack: esPack,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(() => settle(4));
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final aguaClip = esPack.items['item_water']!.forms['clipId']!;
        unawaited(
          state.audio.say([
            RoomBeat(
              speakerId: 'mama',
              text: '¿Quieres agua?',
              clipId: 'line_clip',
              onStart: () => state.parts.session
                ..companionWarmActive = true
                ..companionPokeText = '¿Quieres agua?'
                ..dialogueText = null,
            ),
          ]),
        );
        await tester.runAsync(() => settle(4));
        await tester.pump();

        expect(clips.active, 1);
        expect(clips.played, contains('line_clip'));

        // Tap 'agua?' in the caption while line_clip is still active.
        state.parts.wordMeaning.handleTapSubtitleWord(
          'agua?',
          fullSubtitle: '¿Quieres agua?',
          wordIndex: 1,
        );
        await tester.pump();

        // Meaning bubble opens immediately; dialogue clip stays active and is NOT interrupted.
        expect(state.parts.wordMeaning.selectedWordMeaning, isNotNull);
        expect(clips.active, 1);
        expect(clips.played, isNot(contains(aguaClip)));

        // Finish dialogue clip -> after the channel gap, queued word gloss plays.
        clips.finish('line_clip');
        await tester.runAsync(() => settle(4));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.runAsync(() => settle(4));
        await tester.pump();
        expect(clips.played, contains(aguaClip));

        await _tearDownRoom(tester);
      },
    );

    testWidgets(
      'standalone sayWordGloss with no active dialogue fires zero onSequenceEnd and keeps caption intact',
      (tester) async {
        setPhoneViewport(tester);
        final clips = ControlledClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final base = fakeServices(clips: clips, reduceMotion: true);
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
          townEngine: engine,
          townPack: esPack,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(() => settle(4));
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          clips.finishAll();
          await tester.runAsync(() => settle(4));
          await tester.pump(const Duration(milliseconds: 400));
        }

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.audio.current, isNull);
        state.parts.idleNudge.cancel();
        state.parts.session
          ..companionWarmActive = true
          ..companionPokeText = '¿Quieres agua?'
          ..dialogueText = null;
        state.parts.titles.showCaption();
        // Cancel the initial fade so only an unexpected onSequenceEnd could re-arm it.
        state.parts.titles.cancelCaptionFade();
        await tester.pump();

        // Also verify standalone sayWordGloss fires zero onSequenceEnd callbacks directly.
        var standaloneSequenceEnds = 0;
        final standaloneChannel = RoomAudioChannel(
          clips: clips,
          unrecordedClipIds: <String>{},
          gap: const Duration(milliseconds: 1),
          onSequenceEnd: () => standaloneSequenceEnds++,
        );
        addTearDown(standaloneChannel.dispose);
        unawaited(standaloneChannel.sayWordGloss('standalone_gloss'));
        await tester.runAsync(() => settle(4));
        clips.finish('standalone_gloss');
        await tester.runAsync(() => settle(4));
        expect(standaloneSequenceEnds, 0);

        final aguaClip = esPack.items['item_water']!.forms['clipId']!;
        unawaited(state.audio.sayWordGloss(aguaClip));
        await tester.runAsync(() => settle(4));
        await tester.pump();
        expect(clips.played, contains(aguaClip));

        clips.finish(aguaClip);
        await tester.runAsync(() => settle(4));
        await tester.pump(TownMotion.captionHold(3) * 2);

        expect(state.parts.titles.captionVisible, isTrue);
        expect(state.parts.session.companionPokeText, '¿Quieres agua?');

        await _tearDownRoom(tester);
      },
    );
  });

  group('4. Zero bare-noun free taps & tactile feedback', () {
    test('PorchRoomScript.onPointAt produces zero spoken bare-noun lines', () {
      final rig = porchHost(esPack);
      final spoken = <List<RoomLine>>[];
      final host = RoomScriptHost(
        script: PorchRoomScript(),
        pack: esPack,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        worldFlags: const {},
        onLines: spoken.add,
        onPersist: (_) {},
        progress: FakeProgressStore(),
        clock: FakeClock(),
      );
      addTearDown(host.dispose);
      expect(host.pointAt('item_water'), isTrue);
      expect(spoken, isEmpty);
      expect(rig.script.npcs['mama']!.pose, isNotEmpty);
    });

    testWidgets(
      'non-step prop tap in scripted room gives ring, bounce pixels, soft tone, zero voice, and preserves caption',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          reduceMotion: false,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        state.parts.session.companionPokeText = '¿Abres la ventana?';
        state.parts.session.companionWarmActive = true;
        await tester.pump();

        final playedBefore = List<String>.of(clips.played);
        final tonesBefore = clips.tones.length;
        final beforePixels = Uint32List.fromList(state.currentPixels);

        // Tap a non-step touch area in the porch room.
        state.parts.propTaps.handleTouchAreaOrItemTap(
          touchAreaId: PorchRoomScript.sideTableSurfaceId,
          itemId: 'item_table',
        );
        await tester.pump();

        expect(clips.played, playedBefore);
        expect(clips.tones.length, greaterThan(tonesBefore));
        expect(state.parts.session.companionPokeText, '¿Abres la ventana?');
        expect(state.parts.session.tapRingTicks, greaterThan(0));
        expect(state.parts.session.tapBounceTicks, greaterThan(0));
        expect(buffersEqual(beforePixels, state.currentPixels), isFalse);

        await _tearDownRoom(tester);
      },
    );
  });

  group('5. Rigged pointing arm, 7 need icons, script-controlled glow, and 5s/8s check timer', () {
    test('pointing & kneelingPoint sprites differ from idle/kneeling and extend toward left vs right target', () {
      final npcs = ['mama', 'abuela', 'papa', 'sofia'];
      for (final id in npcs) {
        final npc = esPack.npcs[id];
        if (npc == null) continue;
        final idle = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: npc.appearance,
          frameIndex: 0,
        );
        final pointRight = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: npc.appearance,
          frameIndex: 0,
          pose: TownNpcPose.pointing,
          pointAngleRad: 0.1,
        );
        final pointLeft = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: npc.appearance,
          frameIndex: 0,
          pose: TownNpcPose.pointing,
          pointAngleRad: 3.04,
        );
        final kneel = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: npc.appearance,
          frameIndex: 0,
          pose: TownNpcPose.kneeling,
        );
        final kneelPoint = TownRoomArt.composeNpcSprite8(
          spritePack: angledCreators,
          appearance: npc.appearance,
          frameIndex: 0,
          pose: TownNpcPose.kneelingPoint,
          pointAngleRad: 0.1,
        );
        expect(_pixelDiff(idle.px, pointRight.px), greaterThan(20), reason: id);
        expect(
          _pixelDiff(kneel.px, kneelPoint.px),
          greaterThan(20),
          reason: id,
        );
        expect(
          _opaqueBounds(pointRight).maxX,
          greaterThan(_opaqueBounds(idle).maxX),
          reason: '$id right',
        );
        expect(
          _opaqueBounds(pointLeft).minX,
          lessThan(_opaqueBounds(idle).minX),
          reason: '$id left',
        );
      }

      // Window guest pointing also renders extended arm pixels.
      final scene3d = createTown3dRoomScene(
        'family_house_front',
        pointPack: pointPack,
        angledPropPack: angledProps,
      )!;
      final bake = scene3d.bakeFor(TownTimeBlock.morning, TownRoomCorner.se);
      final hitRectsIdle = <String, TownPicRect>{};
      final hitRectsPoint = <String, TownPicRect>{};
      final winIdle = Town3dStagePainter.composeWindowGuest(
        scene3d: scene3d,
        bake: bake,
        pack: esPack,
        roomScript: _ProbeLoopScript(
          propStatesValue: const {'porch_shutters': 'open'},
          npcsValue: const {
            'abuela': NpcStageView(npcId: 'abuela', location: 'at_window'),
          },
        ),
        activeFlags: const {},
        corner: TownRoomCorner.se,
        animTick: 0,
        light: bake.light,
        useAngled3d: true,
        spritePack: creators,
        angledSpritePack: angledCreators,
        npcHitRects: hitRectsIdle,
      )!;
      final winPoint = Town3dStagePainter.composeWindowGuest(
        scene3d: scene3d,
        bake: bake,
        pack: esPack,
        roomScript: _ProbeLoopScript(
          propStatesValue: const {'porch_shutters': 'open'},
          npcsValue: const {
            'abuela': NpcStageView(
              npcId: 'abuela',
              location: 'at_window',
              pose: 'pointing',
              pointTargetId: 'porch_water_glass',
            ),
          },
        ),
        activeFlags: const {},
        corner: TownRoomCorner.se,
        animTick: 0,
        light: bake.light,
        useAngled3d: true,
        spritePack: creators,
        angledSpritePack: angledCreators,
        npcHitRects: hitRectsPoint,
      )!;
      expect(_pixelDiff(winIdle.px, winPoint.px), greaterThan(10));
    });

    test('all 7 RoomNeedIcon sprites build distinct icons and paint over adult, player, plant, or thing', () {
      final sprites = [
        for (final icon in RoomNeedIcon.values)
          TownNeedIcons.buildNeedIconSprite(icon),
      ];
      for (var i = 0; i < sprites.length; i++) {
        expect(sprites[i].px.any((p) => (p >>> 24) > 0), isTrue);
        for (var j = i + 1; j < sprites.length; j++) {
          expect(_pixelDiff(sprites[i].px, sprites[j].px), greaterThan(0));
        }
      }
      // Grey thirst icon must have zero waterBlue / juiceOrange pixels.
      final grey = TownNeedIcons.buildNeedIconSprite(RoomNeedIcon.thirstGrey);
      expect(grey.px, isNot(contains(TownRoomArt.waterBlue)));
      expect(grey.px, isNot(contains(TownRoomArt.juiceOrange)));

      // Paint above an adult, kid, plant, and thing on 3D porch frame.
      final bundle = TownRoomVisualBundle.build(
        layout: esPack.rooms['family_house_front']!,
        pack: esPack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final snap = porchSnapshot();
      Uint32List renderWithCue(RoomNeedCue? cue) {
        final out = Uint32List(bundle.pictureW * bundle.pictureH);
        bundle.renderFrame(
          engine: PpEngine(w: bundle.pictureW, h: bundle.pictureH, s: 1.0),
          display: out,
          frame: StoryFrame(bundle.pictureW, bundle.pictureH, 1),
          cam: [0, 0, bundle.pictureW, bundle.pictureH],
          snapshot: snap,
          pack: esPack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: 120,
          playerY: 160,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          companionNpcId: 'mama',
          roomScript: _ProbeLoopScript(
            needCue: cue,
            npcsValue: const {
              'mama': NpcStageView(npcId: 'mama', spotId: 'mama_spot'),
              'abuela': NpcStageView(
                npcId: 'abuela',
                location: 'porch',
                spotId: 'guest_abuela_spot',
              ),
            },
          ),
        );
        return out;
      }

      final base = renderWithCue(null);
      for (final cue in const [
        RoomNeedCue(targetId: 'abuela', icon: RoomNeedIcon.talk),
        RoomNeedCue(targetId: 'player', icon: RoomNeedIcon.thirstGrey),
        RoomNeedCue(
          targetId: 'plant_big_planter',
          icon: RoomNeedIcon.thirstWater,
        ),
        RoomNeedCue(targetId: 'porch_water_glass', icon: RoomNeedIcon.messy),
      ]) {
        final rendered = renderWithCue(cue);
        expect(
          _pixelDiff(base, rendered),
          greaterThan(50),
          reason: cue.targetId,
        );
      }
    });

    test('script-controlled glow: quiet during check (null), doorway glow when guidedDoorwayId set, prop glow when highlightTargetId set', () {
      final bundle = TownRoomVisualBundle.build(
        layout: esPack.rooms['family_house_front']!,
        pack: esPack,
        isHomeBuilding: true,
        worldSprites: world,
        pointPack: pointPack,
        angledPropPack: angledProps,
        initialBlock: TownTimeBlock.morning,
      );
      final snap = porchSnapshot();
      Uint32List renderGlow({String? target, String? door}) {
        final out = Uint32List(bundle.pictureW * bundle.pictureH);
        bundle.renderFrame(
          engine: PpEngine(w: bundle.pictureW, h: bundle.pictureH, s: 1.0),
          display: out,
          frame: StoryFrame(bundle.pictureW, bundle.pictureH, 1),
          cam: [0, 0, bundle.pictureW, bundle.pictureH],
          snapshot: snap,
          pack: esPack,
          isHomeBuilding: true,
          activeFlags: const {},
          activeHomeItemToggles: const {},
          playerX: 120,
          playerY: 160,
          playerDirection: CreatorDirection.front,
          playerPose: CreatorPose.idle,
          animTick: 0,
          spritePack: creators,
          angledSpritePack: angledCreators,
          guidedTargetItemId: target,
          guidedDoorwayId: door,
        );
        return out;
      }

      final quiet = renderGlow();
      final doorGlow = renderGlow(door: 'door_to_living');
      final propGlow = renderGlow(target: 'porch_water_glass');
      expect(_pixelDiff(quiet, doorGlow), greaterThan(50));
      expect(_pixelDiff(quiet, propGlow), greaterThan(50));
      expect(_pixelDiff(doorGlow, propGlow), greaterThan(50));
    });

    testWidgets(
      'script-driven 5s / 8s checkTimeout fires without triggering idle beckon/wave',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final services = makeRoomServices(
          engine: engine,
          pack: esPack,
          clips: clips,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final probe = _ProbeLoopScript(timeout: TownMotion.inRoomCheckDelay);
        final probeHost = state.parts.bridge.createRoomHost(probe, esPack);
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = probeHost;
        state.parts.idleNudge.reset();

        // Just before 10s: timer has not fired and no idle escalation wave happened.
        await tester.pump(const Duration(seconds: 9, milliseconds: 900));
        expect(probe.checkTimeoutsFired, 0);
        expect(state.parts.session.idleEscalationStage, 0);
        expect(state.parts.session.companionIdleWaveActive, isFalse);

        // At 10s: checkTimeout fires once.
        await tester.pump(const Duration(milliseconds: 200));
        expect(probe.checkTimeoutsFired, 1);

        // Switch to 8s cross-room check delay.
        probe.timeout = TownMotion.crossRoomCheckDelay;
        state.parts.idleNudge.reset();
        await tester.pump(const Duration(seconds: 7, milliseconds: 900));
        expect(probe.checkTimeoutsFired, 1);
        await tester.pump(const Duration(milliseconds: 200));
        expect(probe.checkTimeoutsFired, 2);

        await _tearDownRoom(tester);
      },
    );

    testWidgets(
      '_handleScriptedCheckTimeout defers while audio or walking is active and fires onCheckTimeout upon onActivitySettled without idle stages',
      (tester) async {
        setPhoneViewport(tester);
        final clips = ControlledClipPlayer();
        final engine = FakeTownEngine(initialState: porchSnapshot());
        final base = fakeServices(clips: clips, reduceMotion: true);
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
          townEngine: engine,
          townPack: esPack,
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: creators,
              angledSpritePack: angledCreators,
              worldSprites: world,
              pointPack: pointPack,
              angledPropPack: angledProps,
              lifeStage: TownSaveStore.lifeStageKid,
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(() => settle(4));
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          clips.finishAll();
          await tester.runAsync(() => settle(4));
          await tester.pump(const Duration(milliseconds: 400));
        }

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.audio.current, isNull);
        final probe = _ProbeLoopScript(timeout: TownMotion.inRoomCheckDelay);
        final probeHost = state.parts.bridge.createRoomHost(probe, esPack);
        state.parts.session.roomHost?.dispose();
        state.parts.session.roomHost = probeHost;
        state.parts.idleNudge.reset();

        // Case 1: audio becomes active before checkTimeout fires.
        unawaited(state.audio.say(const [RoomBeat(clipId: 'hold_clip')]));
        await tester.runAsync(() => settle(4));
        await tester.pump();
        expect(state.audio.current, isNotNull);

        await tester.pump(TownMotion.inRoomCheckDelay);
        expect(probe.checkTimeoutsFired, 0);
        expect(state.parts.session.idleEscalationStage, 0);
        expect(state.parts.session.companionIdleWaveActive, isFalse);

        // Finishing audio triggers onActivitySettled() -> immediately fires checkTimeout.
        clips.finish('hold_clip');
        await tester.runAsync(() => settle(4));
        await tester.pump();
        expect(probe.checkTimeoutsFired, 1);
        expect(state.parts.session.idleEscalationStage, 0);
        expect(state.parts.session.companionIdleWaveActive, isFalse);

        // Case 2: companion walking is active when checkTimeout fires.
        state.parts.npc.target = (x: 100.0, y: 100.0);
        await tester.pump(TownMotion.inRoomCheckDelay);
        expect(probe.checkTimeoutsFired, 1);
        expect(state.parts.session.idleEscalationStage, 0);

        state.parts.npc.target = null;
        state.parts.idleNudge.onActivitySettled();
        expect(probe.checkTimeoutsFired, 2);
        expect(state.parts.session.idleEscalationStage, 0);
        expect(state.parts.session.companionIdleWaveActive, isFalse);

        await _tearDownRoom(tester);
      },
    );
  });
}
