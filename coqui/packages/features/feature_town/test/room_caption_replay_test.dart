import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_home_actions.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_post_teacher_beat.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_prop_taps.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_teacher_answers.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/room/room_title_caption.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:flutter_test/flutter_test.dart';

import 'room_audio_channel_fakes.dart';
import 'town_porch_helpers.dart';
import 'town_room_test_helpers.dart';

class _Host implements RoomScreenHost {
  late RoomTitleCaption caption;
  Services? _services;
  RoomVoiceLines? _voice;
  RoomPromptController? _prompts;
  RoomSession? _session;

  @override
  bool get mounted => true;

  @override
  Services get services => _services!;

  @override
  TownSnapshot? get snapshot => _services?.townEngine?.state;

  @override
  TownActivePrompt? get effectiveActivePrompt => null;

  @override
  RoomPromptController get prompts => _prompts!;

  @override
  RoomAudioChannel get audio => _voice!.audio;

  @override
  bool get hasActiveScript => _session?.hasActiveScript ?? false;

  @override
  RoomScript? get activeScript => _session?.activeScript;

  @override
  RoomScriptHost? get roomHost => _session?.roomHost;

  @override
  String? get activeCompanionId => null;

  @override
  Duration get idleNudgeDelay => const Duration(seconds: 10);

  @override
  void update(void Function() change) => change();

  @override
  void showCaption({bool scheduleFadeNow = false}) => caption.showCaption();

  @override
  void scheduleCaptionAutoFade() => caption.scheduleCaptionAutoFade();

  @override
  void notifyActivitySettled() {}

  @override
  void sayClip(
    String? id, {
    String? fallbackClipId,
    String? fallbackText,
    bool replay = false,
  }) => _voice!.sayClip(
    id,
    fallbackClipId: fallbackClipId,
    fallbackText: fallbackText,
    replay: replay,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoOpScript implements RoomScript {
  @override
  String get roomId => 'family_house_front';

  @override
  String get companionId => 'mama';

  @override
  String? get dialogueRoomId => null;

  @override
  bool get yieldsToFreeRoam => false;

  @override
  bool get mayTriggerSleep => false;

  @override
  HeldItemView? get heldItem => null;

  @override
  Map<String, Object?> save() => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late _Host host;
  late RoomSession session;
  late RoomTitleCaption caption;
  late RoomVoiceLines voice;
  late ControlledClipPlayer clips;

  void arm() {
    host = _Host();
    session = RoomSession();
    caption = RoomTitleCaption(host, session);
    host.caption = caption;
    clips = ControlledClipPlayer();
    final words = RoomWordMeaning(host, session);
    voice = RoomVoiceLines(host, session, words);
    voice.audio = RoomAudioChannel(
      clips: clips,
      unrecordedClipIds: <String>{},
      gap: const Duration(milliseconds: 1),
      onBeatStart: (beat, clipId, usingFallback) {
        if (clipId != null) session.lastSpokenClipId = clipId;
        caption.showCaption();
      },
      onSequenceEnd: caption.scheduleCaptionAutoFade,
    );
    addTearDown(() {
      caption.cancelTimers();
      voice.audio.dispose();
      words.selectedWordMeaningNotifier.dispose();
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  testWidgets('replaying an action line keeps it open past the normal hold '
      'and keeps its target words', (tester) async {
    arm();
    session
      ..dialogueText = 'abre la puerta'
      ..captionAsksForAction = true
      ..captionTargetWordIds = {'puerta'};
    caption.showCaption();

    voice.sayClip('c_open', replay: true);
    await settle(tester);
    clips.finish('c_open');
    await settle(tester);

    expect(session.captionAsksForAction, isTrue);
    expect(session.captionTargetWordIds, {'puerta'});
    await tester.pump(TownMotion.captionHold(3) * 4);
    expect(caption.captionVisible, isTrue);

    caption.noteStageTap();
    expect(caption.captionVisible, isFalse);
  });

  testWidgets('a new line through sayClip still clears the action hold and '
      'the targets, then folds at the normal hold', (tester) async {
    arm();
    session
      ..dialogueText = 'abre la puerta'
      ..captionAsksForAction = true
      ..captionTargetWordIds = {'puerta'};
    caption.showCaption();

    voice.sayClip('c_other');
    await settle(tester);
    clips.finish('c_other');
    await settle(tester);

    expect(session.captionAsksForAction, isFalse);
    expect(session.captionTargetWordIds, isEmpty);
    await tester.pump(TownMotion.captionHold(3) * 4);
    expect(caption.captionVisible, isFalse);
  });

  testWidgets(
    'handleRepeat does not interrupt active scripted multi-beat sequence or drop onComplete, and replays after sequence ends',
    (tester) async {
      arm();
      final services = makeRoomServices(
        engine: FakeTownEngine(initialState: porchSnapshot()),
      );
      final prompts = RoomPromptController();
      host
        .._services = services
        .._voice = voice
        .._prompts = prompts
        .._session = session;
      session.roomHost = RoomScriptHost(
        script: _NoOpScript(),
        pack: services.townPack!,
        lineDeck: TownA1LineDeck(rng: FakeRng(1)),
        worldFlags: const {},
        clock: FakeClock(),
        progress: services.progress,
        onLines: (_) {},
        onPersist: (_) {},
      );
      final words = RoomWordMeaning(host, session);
      final speech = RoomSpeechTurn(
        host,
        session,
        onLocalA1Outcome: ({
          required pack,
          required targetId,
          required outcome,
        }) {},
      );
      final idleNudge = RoomIdleNudge(host, session);
      final teacher = RoomTeacherFlow(host, session, idleNudge);
      final answers = RoomTeacherAnswers(
        host,
        session,
        teacher,
        RoomPostTeacherBeat(host, session),
        idleNudge,
      );
      final bridge = RoomScriptBridge(
        host,
        session,
        voice: voice,
        wordMeaning: words,
        idleNudge: idleNudge,
        npc: RoomNpcRoutine(),
        actors: RoomActorsController(
          camera: RoomCameraController(),
          host: RoomActorsHost(
            reduceMotion: () => true,
            canOpenMap: () => false,
            timeBlock: () => TownTimeBlock.morning,
          ),
        ),
      );
      final actions = RoomHomeActions(
        host,
        session,
        voice: voice,
        wordMeaning: words,
        speech: speech,
        idleNudge: idleNudge,
        propTaps: RoomPropTaps(
          host,
          session,
          bridge: bridge,
          wordMeaning: words,
          answers: answers,
          teacher: teacher,
          idleNudge: idleNudge,
          onSleepAtHome: () {},
        ),
        onDispatchTapNpc: (_, {required canSetState}) {},
      );

      final completedBeats = <String>[];
      final routedVoice = RoomVoiceLines(
        host,
        session,
        words,
        onRoomLineComplete: (line) {
          if (line.lineKey != null) completedBeats.add(line.lineKey!);
        },
      );
      routedVoice.audio = voice.audio;

      routedVoice.sayRoomLines([
        const RoomLine(
          speakerId: 'mama',
          lineKey: 'q00_1_u1',
          clipId: 'c_beat1',
          text: 'Line 1',
          asksForAction: true,
        ),
        const RoomLine(
          speakerId: 'mama',
          lineKey: 'q00_1_u2',
          clipId: 'c_beat2',
          text: 'Line 2',
          asksForAction: true,
        ),
      ]);
      await settle(tester);
      expect(voice.audio.isBusy, isTrue);
      expect(clips.activeIds, ['c_beat1']);

      // Pressing replay while beat 1 of a scripted sequence is active must be a no-op.
      final stopCallsBefore = clips.stopCalls;
      actions.handleRepeat();
      await settle(tester);
      expect(clips.activeIds, ['c_beat1']);
      expect(clips.stopCalls, stopCallsBefore);

      // Beat 1 finishes -> beat 2 starts and completes with onComplete intact.
      clips.finish('c_beat1');
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 5));
      await settle(tester);
      expect(completedBeats, ['q00_1_u1']);
      expect(clips.activeIds, ['c_beat2']);

      // Pressing replay during beat 2 also leaves beat 2 undisturbed.
      actions.handleRepeat();
      await settle(tester);
      expect(clips.activeIds, ['c_beat2']);

      clips.finish('c_beat2');
      await settle(tester);
      expect(completedBeats, ['q00_1_u1', 'q00_1_u2']);
      expect(voice.audio.isBusy, isFalse);

      // Once sequence finishes (!audio.isBusy), handleRepeat replays lastSpokenClipId normally.
      actions.handleRepeat();
      await settle(tester);
      expect(clips.activeIds, ['c_beat2']);

      clips.finish('c_beat2');
      await settle(tester);
      idleNudge.cancel();
      words.selectedWordMeaningNotifier.dispose();
    },
  );
}
