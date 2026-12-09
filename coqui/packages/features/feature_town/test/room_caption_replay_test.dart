import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_title_caption.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:flutter_test/flutter_test.dart';

import 'room_audio_channel_fakes.dart';

class _Host implements RoomScreenHost {
  late RoomTitleCaption caption;

  @override
  bool get mounted => true;

  @override
  TownActivePrompt? get effectiveActivePrompt => null;

  @override
  void update(void Function() change) => change();

  @override
  void showCaption({bool scheduleFadeNow = false}) => caption.showCaption();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
      onBeatStart: (beat, clipId, usingFallback) => caption.showCaption(),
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
}
