import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/heard_words.dart';
import 'package:feature_video/src/transcripts/transcript_controller.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FailingProvider implements AutoTranscriptProvider {
  @override
  Future<String> generate(String videoId, {String? languageCode}) =>
      Future.error(StateError('network error'));
}

class _TestCourseCatalog extends FakeCourseCatalog {
  _TestCourseCatalog({super.repaso, this.pairs = const []});

  @override
  final List<ReviewPair> pairs;
}

ReviewPair _pair(String word) => ReviewPair(
  word: word,
  say: word,
  scene: 'frente',
  yes: PictureSpec(cam: const [0, 0, 1]),
  no: PictureSpec(cam: const [0, 0, 1]),
);

RepasoWord _repasoWord(String word, String meaning) => RepasoWord(
  word: word,
  place: 'frente',
  scoring: RepasoScoring.none,
  solo: word[0],
  meaning: meaning,
);

const _vttCasa = 'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nLa casa\n';
const _vttPerro = 'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nEl perro\n';

void main() {
  late FakeClock clock;
  late FakeKeyValueStore store;

  setUp(() {
    clock = FakeClock();
    store = FakeKeyValueStore();
  });

  Services buildServices({
    required FakeProgressStore progress,
    required CourseCatalog course,
  }) => fakeServices(
    clock: clock,
    progress: progress,
    course: course,
    storage: (space) =>
        space == videoStorageSpace ? store : FakeKeyValueStore(),
  );

  void emitSamples(
    ValueNotifier<PlaybackSample?> playback,
    double start,
    double end,
  ) {
    var seq = 1;
    var at = start;
    playback.value = PlaybackSample(
      seq: seq++,
      seconds: at,
      playing: true,
      rate: 1,
      nowMs: clock.nowMs(),
    );
    while (at < end - 1e-9) {
      at = (at + 0.5).clamp(0.0, end);
      clock.advance(const Duration(milliseconds: 500));
      playback.value = PlaybackSample(
        seq: seq++,
        seconds: at,
        playing: true,
        rate: 1,
        nowMs: clock.nowMs(),
      );
    }
    playback.value = PlaybackSample(
      seq: seq,
      seconds: end,
      playing: false,
      rate: 1,
      nowMs: clock.nowMs(),
      closing: true,
    );
  }

  group('TranscriptController.configure', () {
    test('changing videoId resets card, editor, auto state, cues, and heard tracker', () async {
      final progress = FakeProgressStore(clock: clock);
      final course = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [_repasoWord('casa', 'house'), _repasoWord('perro', 'dog')],
        ),
        pairs: [_pair('casa'), _pair('perro')],
      );
      final s = buildServices(progress: progress, course: course);
      final transcriptStore = TranscriptStore(store);
      await transcriptStore.save('video-1', _vttCasa);
      await transcriptStore.save('video-2', _vttPerro);

      final position = ValueNotifier<double>(1.5);
      final playback = ValueNotifier<PlaybackSample?>(null);
      final controller = TranscriptController(
        services: s,
        videoId: 'video-1',
        position: position,
        playback: playback,
        provider: _FailingProvider(),
        autoEnabled: true,
      );
      addTearDown(() {
        controller.dispose();
        position.dispose();
        playback.dispose();
      });

      expect(controller.cues.single.text, 'La casa');

      // Partially cover cue 0 of video-1 (not enough to credit casa yet).
      emitSamples(playback, 1.0, 1.5);
      expect(progress.word('casa')?.oida ?? 0, 0);

      // Open a word card and enter editing mode on video-1.
      controller.showCard((
        info: controller.lookup.infoFor('casa'),
        line: 'La casa',
        opensSentence: false,
        lineIndex: 0,
        wordIndex: 1,
      ));
      controller.startEditing();
      expect(controller.card, isNotNull);
      expect(controller.editing, isTrue);

      // Switch to a video without subtitles and fail auto-generation.
      controller.configure(
        services: s,
        videoId: 'video-empty',
        position: position,
        playback: playback,
        provider: _FailingProvider(),
        autoEnabled: true,
      );
      expect(controller.cues, isEmpty);
      expect(controller.card, isNull);
      expect(controller.editing, isFalse);
      expect(controller.autoState, TranscriptAutoState.idle);

      await controller.generate();
      expect(controller.autoState, TranscriptAutoState.failed);

      // Switching to video-2 resets autoState, reloads cues, and resets heard tracker.
      controller.configure(
        services: s,
        videoId: 'video-2',
        position: position,
        playback: playback,
        provider: _FailingProvider(),
        autoEnabled: true,
      );
      expect(controller.autoState, TranscriptAutoState.idle);
      expect(controller.cues.single.text, 'El perro');
      expect(controller.card, isNull);
      expect(controller.editing, isFalse);

      // Playing full cue on video-2 credits 'perro' cleanly.
      emitSamples(playback, 1.0, 3.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.word('casa')?.oida ?? 0, 0);
    });

    test('changing bundledAsset reloads cues and clears stale card and editor state', () async {
      final progress = FakeProgressStore(clock: clock);
      final course = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [_repasoWord('casa', 'house'), _repasoWord('perro', 'dog')],
        ),
      );
      final s = buildServices(progress: progress, course: course);
      final position = ValueNotifier<double>(1.5);

      Future<String?> loadAsset(String path) async {
        if (path == 'asset-a.vtt') return _vttCasa;
        if (path == 'asset-b.vtt') return _vttPerro;
        return null;
      }

      final controller = TranscriptController(
        services: s,
        videoId: 'video-bundled',
        position: position,
        bundledAsset: 'asset-a.vtt',
        loadAsset: loadAsset,
      );
      addTearDown(() {
        controller.dispose();
        position.dispose();
      });

      await Future<void>.delayed(Duration.zero);
      expect(controller.cues.single.text, 'La casa');

      controller.showCard((
        info: controller.lookup.infoFor('casa'),
        line: 'La casa',
        opensSentence: false,
        lineIndex: 0,
        wordIndex: 1,
      ));
      controller.startEditing();
      expect(controller.card, isNotNull);
      expect(controller.editing, isTrue);

      controller.configure(
        services: s,
        videoId: 'video-bundled',
        position: position,
        bundledAsset: 'asset-b.vtt',
        loadAsset: loadAsset,
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.cues.single.text, 'El perro');
      expect(controller.card, isNull);
      expect(controller.editing, isFalse);
    });

    test('swapping services rebuilds WordLookup, WordKeeper, and SubtitleHeardTracker', () async {
      final progress1 = FakeProgressStore(clock: clock);
      final course1 = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [_repasoWord('casa', 'house')],
        ),
        pairs: [_pair('casa')],
      );
      final s1 = buildServices(progress: progress1, course: course1);

      final progress2 = FakeProgressStore(clock: clock);
      final course2 = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [_repasoWord('perro', 'dog')],
        ),
        pairs: [_pair('perro')],
      );
      final s2 = buildServices(progress: progress2, course: course2);

      await TranscriptStore(store).save('video-swap', _vttPerro);
      final position = ValueNotifier<double>(1.5);
      final playback = ValueNotifier<PlaybackSample?>(null);
      final controller = TranscriptController(
        services: s1,
        videoId: 'video-swap',
        position: position,
        playback: playback,
      );
      addTearDown(() {
        controller.dispose();
        position.dispose();
        playback.dispose();
      });

      expect(controller.lookup.infoFor('perro').meaning, isNull);

      controller.configure(
        services: s2,
        videoId: 'video-swap',
        position: position,
        playback: playback,
      );

      // WordLookup rebuilt against course2.
      final perroInfo = controller.lookup.infoFor('perro');
      expect(perroInfo.meaning, 'dog');

      // WordKeeper rebuilt against progress2/course2.
      controller.showCard((
        info: perroInfo,
        line: 'El perro',
        opensSentence: false,
        lineIndex: 0,
        wordIndex: 1,
      ));
      controller.keepWord();
      expect(progress2.addedWords.map((w) => w.word), ['perro']);
      expect(progress1.addedWords, isEmpty);

      // SubtitleHeardTracker rebuilt against progress2/course2 and current cues.
      emitSamples(playback, 1.0, 3.0);
      expect(progress2.word('perro')?.oida, 1);
      expect(progress1.word('perro')?.oida ?? 0, 0);
    });
  });
}
