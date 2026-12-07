import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_room_play_test_fixture.dart';

void main() {
  group('deferSpeechWordMarks', () {
    test('a spoken line leaves its words to the audio channel', () {
      final progress = FakeProgressStore();
      final beats = <TownSpokenBeat>[];
      final ctrl = makeQuestController(
        progress: progress,
        onSpeak: beats.add,
        deferSpeechWordMarks: true,
      );
      ctrl.enterRoom();
      ctrl.takeThing('water_bottle');
      final pack = makeQuestTestPack();
      final beat = beats.lastWhere((b) => b.lineKey == 'pickup_bottle');
      expect(beat.provesWordIds, contains('agua'));
      expect(beat.marksWords, isTrue);
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'agua', pack),
        isFalse,
      );
    });

    test('by default the line marks its words when it is emitted', () {
      final progress = FakeProgressStore();
      final beats = <TownSpokenBeat>[];
      final ctrl = makeQuestController(progress: progress, onSpeak: beats.add);
      ctrl.enterRoom();
      ctrl.takeThing('water_bottle');
      final pack = makeQuestTestPack();
      expect(
        beats.lastWhere((b) => b.lineKey == 'pickup_bottle').marksWords,
        isTrue,
      );
      expect(
        TownA1Layer.isWordKeyKnownInProgress(progress, 'agua', pack),
        isTrue,
      );
    });
  });
}
