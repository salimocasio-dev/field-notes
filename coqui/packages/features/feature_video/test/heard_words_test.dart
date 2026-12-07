import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/heard_words.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

class _TestCourseCatalog extends FakeCourseCatalog {
  _TestCourseCatalog({
    super.repaso,
    super.language,
    this.pairs = const [],
    this.levelItems = const [],
  });

  @override
  final List<ReviewPair> pairs;

  @override
  final List<LevelItem> levelItems;
}

class _FlushableFakeProgressStore extends FakeProgressStore
    implements FlushableProgressStore {
  _FlushableFakeProgressStore({super.clock});

  int flushes = 0;

  @override
  void flush() {
    flushes++;
  }
}

ReviewPair _pair(String word) => ReviewPair(
  word: word,
  say: word,
  scene: 'frente',
  yes: PictureSpec(cam: const [0, 0, 1]),
  no: PictureSpec(cam: const [0, 0, 1]),
);

LevelItem _levelItem(String word) =>
    LevelItem(word: word, step: 1, pictures: const []);

RepasoWord _repasoWord(String word, {String? meaning}) => RepasoWord(
  word: word,
  place: 'frente',
  scoring: RepasoScoring.none,
  meaning: meaning,
);

const _sampleSrt =
    '1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n\n'
    '2\n00:00:04,000 --> 00:00:06,000\nEl perro corre rapido\n\n'
    '3\n00:00:07,000 --> 00:00:09,000\nAdios amigo\n';

void main() {
  group('CourseWordResolver', () {
    test('resolves words from repaso, pairs, and levelItems', () {
      final course = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [
            _repasoWord('¿Quién?', meaning: 'who'),
            _repasoWord('casa', meaning: 'house'),
          ],
        ),
        pairs: [_pair('árbol'), _pair('perro')],
        levelItems: [_levelItem('grande'), _levelItem('camión')],
      );
      final resolver = CourseWordResolver(course);

      expect(resolver.resolve('quien'), '¿Quién?');
      expect(resolver.resolve('¿QUIÉN?'), '¿Quién?');
      expect(resolver.resolve('Casa'), 'casa');
      expect(resolver.resolve('arbol'), 'árbol');
      expect(resolver.resolve('PERRO'), 'perro');
      expect(resolver.resolve('grande'), 'grande');
      expect(resolver.resolve('camion'), 'camión');
      expect(resolver.resolve('desconocida'), isNull);

      expect(
        resolver.courseWordsIn('Casa, árbol, casa, desconocida, ¿quién?'),
        {'casa', 'árbol', '¿Quién?'},
      );
    });

    test('resolves Arabic tokens with tashkeel and alef folding', () {
      final course = _TestCourseCatalog(
        language: arabicTestLanguage,
        repaso: RepasoData(
          sentences: const [],
          words: [_repasoWord('بَيْت', meaning: 'house')],
        ),
        pairs: [_pair('أَيْنَ')],
        levelItems: [_levelItem('كبير')],
      );
      final resolver = CourseWordResolver(course);

      expect(resolver.courseWordsIn('بيت اين كبير وجميل!'), {
        'بَيْت',
        'أَيْنَ',
        'كبير',
      });
    });
  });

  group('SubtitleHeardTracker', () {
    late FakeClock clock;
    late _FlushableFakeProgressStore progress;
    late _TestCourseCatalog course;
    late SubtitleHeardTracker tracker;
    var seq = 0;

    setUp(() {
      clock = FakeClock();
      progress = _FlushableFakeProgressStore(clock: clock);
      course = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [
            _repasoWord('casa', meaning: 'house'),
            _repasoWord('grande', meaning: 'big'),
          ],
        ),
        pairs: [_pair('perro')],
        levelItems: [_levelItem('corre')],
      );
      tracker = SubtitleHeardTracker(course: course, progress: progress);
      seq = 0;
    });

    PlaybackSample sample(
      double seconds, {
      bool playing = true,
      double rate = 1.0,
      bool seek = false,
      bool closing = false,
    }) => PlaybackSample(
      seq: ++seq,
      seconds: seconds,
      playing: playing,
      rate: rate,
      nowMs: clock.nowMs(),
      seek: seek,
      closing: closing,
    );

    void step(
      double seconds, {
      int advanceMs = 500,
      bool playing = true,
      double rate = 1.0,
      bool seek = false,
      bool closing = false,
    }) {
      clock.advance(Duration(milliseconds: advanceMs));
      tracker.record(
        sample(
          seconds,
          playing: playing,
          rate: rate,
          seek: seek,
          closing: closing,
        ),
      );
    }

    test(
      'credits each distinct course word once per finished line and flushes',
      () {
        tracker.reset(const [
          Cue(
            start: Duration(seconds: 1),
            end: Duration(seconds: 3),
            text: 'La casa es casa grande desconocida',
          ),
          Cue(
            start: Duration(seconds: 4),
            end: Duration(seconds: 6),
            text: 'Solo palabras nuevas',
          ),
        ]);

        tracker.record(sample(0.5));
        step(1.0);
        step(1.5);
        step(2.0);
        step(2.5);
        expect(progress.words, isEmpty);
        expect(progress.flushes, 0);

        step(3.0);
        expect(progress.word('casa')?.oida, 1);
        expect(progress.word('casa')?.ear.etapa, greaterThanOrEqualTo(1));
        expect(progress.word('grande')?.oida, 1);
        expect(progress.word('grande')?.ear.etapa, greaterThanOrEqualTo(1));
        expect(progress.word('la'), isNull);
        expect(progress.word('es'), isNull);
        expect(progress.word('desconocida'), isNull);
        expect(progress.flushes, 1);

        // A finished cue with zero course words does not flush.
        step(3.5);
        step(4.0);
        step(4.5);
        step(5.0);
        step(5.5);
        step(6.0);
        expect(progress.flushes, 1);
      },
    );

    test('replaying the same line does not double-count; a second line with the same word does', () {
      tracker.reset(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 2),
          text: 'La casa',
        ),
        Cue(
          start: Duration(seconds: 3),
          end: Duration(seconds: 4),
          text: 'Otra casa y perro',
        ),
      ]);

      tracker.record(sample(0.8));
      step(1.3);
      step(1.8);
      step(2.3);
      expect(progress.word('casa')?.oida, 1);
      expect(progress.flushes, 1);

      // Seek back and replay cue 0: still counted once.
      tracker.record(sample(0.8, seek: true));
      step(1.3);
      step(1.8);
      step(2.3);
      expect(progress.word('casa')?.oida, 1);
      expect(progress.flushes, 1);

      // Play cue 1: 'casa' and 'perro' count for cue 1.
      step(2.8);
      step(3.3);
      step(3.8);
      step(4.3);
      expect(progress.word('casa')?.oida, 2);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 2);
    });

    test(
      'seeking past a line or jumping dtMedia > maxNatural counts nothing',
      () {
        tracker.reset(const [
          Cue(
            start: Duration(seconds: 1),
            end: Duration(seconds: 3),
            text: 'La casa',
          ),
          Cue(
            start: Duration(seconds: 4),
            end: Duration(seconds: 6),
            text: 'El perro',
          ),
        ]);

        tracker.record(sample(0.5));
        // Explicit seek past cue 0.
        tracker.record(sample(3.5, seek: true));
        expect(progress.words, isEmpty);

        // Large jump without seek flag (e.g. YouTube scrub bar jump).
        step(7.0, advanceMs: 500);
        expect(progress.words, isEmpty);
        expect(progress.flushes, 0);
      },
    );

    test('partial play then seek away does not count the aborted line', () {
      tracker.reset(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 3),
          text: 'La casa',
        ),
        Cue(
          start: Duration(seconds: 4),
          end: Duration(seconds: 6),
          text: 'El perro corre',
        ),
      ]);

      tracker.record(sample(1.0));
      step(1.5);
      step(2.0);
      // Seek away before cue 0 finishes.
      tracker.record(sample(4.0, seek: true));
      step(4.5);
      step(5.0);
      step(5.5);
      step(6.0);

      expect(progress.word('casa'), isNull);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.word('corre')?.oida, 1);
    });

    test(
      'seeking into the last <50% of a line and finishing counts nothing',
      () {
        tracker.reset(const [
          Cue(
            start: Duration(seconds: 1),
            end: Duration(seconds: 3),
            text: 'La casa grande',
          ),
        ]);

        // Seek to 2.2s (only 0.8s left out of 2.0s = 40% < 50%).
        tracker.record(sample(2.2, seek: true));
        step(2.7);
        step(3.2);
        expect(progress.words, isEmpty);
        expect(progress.flushes, 0);
      },
    );

    test('pausing mid-line and resuming to finish counts the line once', () {
      tracker.reset(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 3),
          text: 'La casa',
        ),
      ]);

      tracker.record(sample(1.0));
      step(1.5);
      step(2.0);
      // Pause for 10 seconds.
      step(2.0, advanceMs: 100, playing: false, closing: true);
      clock.advance(const Duration(seconds: 10));
      tracker.record(sample(2.0, playing: true));
      step(2.5);
      step(3.0);

      expect(progress.word('casa')?.oida, 1);
      expect(progress.flushes, 1);
    });

    test('overlapping cues each count once when they finish', () {
      tracker.reset(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 4),
          text: 'La casa',
        ),
        Cue(
          start: Duration(seconds: 2),
          end: Duration(seconds: 3),
          text: 'El perro',
        ),
      ]);

      tracker.record(sample(1.0));
      step(1.5);
      step(2.0);
      step(2.5);
      step(3.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.word('casa'), isNull);
      step(3.5);
      step(4.0);
      expect(progress.word('casa')?.oida, 1);
      expect(progress.flushes, 2);
    });

    test('short cues (<500ms) count and 0.75x / 1.25x playback rates work', () {
      tracker.reset(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(milliseconds: 1300),
          text: 'Casa',
        ),
        Cue(
          start: Duration(seconds: 2),
          end: Duration(seconds: 4),
          text: 'Perro',
        ),
        Cue(
          start: Duration(seconds: 5),
          end: Duration(seconds: 7),
          text: 'Corre',
        ),
      ]);

      // Short cue played within a single 500ms tick at 1.0x.
      tracker.record(sample(0.9));
      step(1.4);
      expect(progress.word('casa')?.oida, 1);

      // 0.75x playback rate: 375ms media per 500ms wall time.
      tracker.record(sample(2.0, seek: true, rate: 0.75));
      step(2.375, rate: 0.75);
      step(2.75, rate: 0.75);
      step(3.125, rate: 0.75);
      step(3.5, rate: 0.75);
      step(3.875, rate: 0.75);
      step(4.25, rate: 0.75);
      expect(progress.word('perro')?.oida, 1);

      // 1.25x playback rate: 625ms media per 500ms wall time (must not be rejected!).
      tracker.record(sample(5.0, seek: true, rate: 1.25));
      step(5.625, rate: 1.25);
      step(6.25, rate: 1.25);
      step(6.875, rate: 1.25);
      step(7.5, rate: 1.25);
      expect(progress.word('corre')?.oida, 1);
    });

    test('seeking within an unfinished cue discards prior coverage across all seek paths and keeps counted cues', () {
      const cues = [
        Cue(
          start: Duration(seconds: 0),
          end: Duration(milliseconds: 800),
          text: 'El perro',
        ),
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 11),
          text: 'La casa grande',
        ),
      ];

      // Path 1: explicit seek: true within unfinished cue (1..6, seek 10.9, play 10.9..11.0).
      tracker.reset(cues);
      tracker.record(sample(0.0));
      step(0.5);
      step(1.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      for (var sec = 1.5; sec <= 6.0; sec += 0.5) {
        step(sec);
      }
      tracker.record(sample(10.9, seek: true));
      step(11.0, advanceMs: 100);
      expect(progress.word('casa'), isNull);
      expect(progress.word('grande'), isNull);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      // Seeking back to replay cue 0 does not double-count.
      tracker.record(sample(0.0, seek: true));
      step(0.5);
      step(1.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      // Path 2: discontinuity jump while playing (6.0 -> 10.9 in 500ms).
      clock = FakeClock();
      progress = _FlushableFakeProgressStore(clock: clock);
      tracker = SubtitleHeardTracker(course: course, progress: progress);
      seq = 0;
      tracker.reset(cues);
      tracker.record(sample(0.0));
      step(0.5);
      step(1.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      for (var sec = 1.5; sec <= 6.0; sec += 0.5) {
        step(sec);
      }
      step(10.9, advanceMs: 500);
      step(11.0, advanceMs: 100);
      expect(progress.word('casa'), isNull);
      expect(progress.word('grande'), isNull);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      // Jumping back to cue 0 does not double-count.
      step(0.0, advanceMs: 500);
      step(0.5);
      step(1.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      // Path 3: pause at 6.0, seek while paused to 10.9, resume and play 10.9..11.0.
      clock = FakeClock();
      progress = _FlushableFakeProgressStore(clock: clock);
      tracker = SubtitleHeardTracker(course: course, progress: progress);
      seq = 0;
      tracker.reset(cues);
      tracker.record(sample(0.0));
      step(0.5);
      step(1.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      for (var sec = 1.5; sec <= 6.0; sec += 0.5) {
        step(sec);
      }
      step(6.0, advanceMs: 100, playing: false, closing: true);
      clock.advance(const Duration(seconds: 2));
      tracker.record(sample(10.9, playing: false));
      clock.advance(const Duration(milliseconds: 500));
      tracker.record(sample(10.9, playing: true));
      step(11.0, advanceMs: 100);
      expect(progress.word('casa'), isNull);
      expect(progress.word('grande'), isNull);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);

      // Pausing, seeking back to 0.0 while paused, and replaying cue 0 does not double-count.
      step(11.0, advanceMs: 100, playing: false, closing: true);
      clock.advance(const Duration(seconds: 1));
      tracker.record(sample(0.0, playing: true));
      step(0.5);
      step(1.0);
      expect(progress.word('perro')?.oida, 1);
      expect(progress.flushes, 1);
    });

    test(
      'ordinary pause/resume mid-long-cue preserves coverage and counts once',
      () {
        tracker.reset(const [
          Cue(
            start: Duration(seconds: 1),
            end: Duration(seconds: 11),
            text: 'La casa grande',
          ),
        ]);

        tracker.record(sample(1.0));
        for (var sec = 1.5; sec <= 6.0; sec += 0.5) {
          step(sec);
        }
        step(6.0, advanceMs: 100, playing: false, closing: true);
        clock.advance(const Duration(seconds: 10));
        tracker.record(sample(6.0, playing: true));
        for (var sec = 6.5; sec <= 11.0; sec += 0.5) {
          step(sec);
        }

        expect(progress.word('casa')?.oida, 1);
        expect(progress.word('grande')?.oida, 1);
        expect(progress.flushes, 1);
      },
    );

    test('setCues resets played spans when cues were already non-empty', () {
      tracker.reset(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 11),
          text: 'La casa',
        ),
      ]);

      tracker.record(sample(1.0));
      for (var sec = 1.5; sec <= 7.0; sec += 0.5) {
        step(sec);
      }

      // Replacing non-empty cues resets played spans, so playing only 7..11
      // (40% < 50%) cannot reuse the prior 1..7 coverage.
      tracker.setCues(const [
        Cue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 11),
          text: 'El perro',
        ),
      ]);
      for (var sec = 7.5; sec <= 11.0; sec += 0.5) {
        step(sec);
      }

      expect(progress.word('perro'), isNull);
      expect(progress.word('casa'), isNull);
      expect(progress.flushes, 0);
    });
  });

  group('VideoScreen heard words', () {
    late FakeClock clock;
    late _FlushableFakeProgressStore progress;
    late FakeKeyValueStore store;
    late _TestCourseCatalog course;
    late Services services;
    FakePlayer? player;

    setUp(() {
      clock = FakeClock();
      progress = _FlushableFakeProgressStore(clock: clock);
      store = FakeKeyValueStore();
      course = _TestCourseCatalog(
        repaso: RepasoData(
          sentences: const [],
          words: [
            _repasoWord('casa', meaning: 'house'),
            _repasoWord('grande', meaning: 'big'),
            _repasoWord('adios', meaning: 'bye'),
          ],
        ),
        pairs: [_pair('perro')],
        levelItems: [_levelItem('corre')],
      );
      services = fakeServices(
        clock: clock,
        progress: progress,
        course: course,
        storage: (space) =>
            space == videoStorageSpace ? store : FakeKeyValueStore(),
      );
      player = null;
    });

    Future<FakePlayer> open(
      WidgetTester t, {
      String videoId = 'aaaaaaaaaaa',
      String? srt = _sampleSrt,
      String? bundledAsset,
      Future<String?> Function(String)? loadAsset,
    }) async {
      if (srt != null) {
        await TranscriptStore(store).save(videoId, srt);
      }
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: VideoScreen(
            services: services,
            videoId: videoId,
            loadAsset: loadAsset,
            playlists: bundledAsset == null
                ? null
                : [
                    Playlist(
                      id: 'bundled-list',
                      title: 'Bundled',
                      creator: 'Creator',
                      language: 'es',
                      cefrLevel: 'A1',
                      accent: 'ES',
                      licenseStatus: LicenseStatus.ccBy,
                      creatorContact: 'creator@example.com',
                      attribution: 'CC BY',
                      enabled: true,
                      items: [
                        VideoItem(
                          videoId: videoId,
                          title: 'Video 1',
                          minutes: 1,
                          transcriptAsset: bundledAsset,
                        ),
                      ],
                    ),
                  ],
            playlistId: bundledAsset == null ? null : 'bundled-list',
            player: (id, {required captionLanguage, bool autoPlay = false}) =>
                player = FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                ),
          ),
        ),
      );
      await t.pump();
      return player!;
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
    }

    Future<void> playSteps(
      WidgetTester t,
      FakePlayer p,
      double start,
      double end, {
      int stepMs = 500,
    }) async {
      p.at = start;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      var current = start;
      while (current < end - 1e-9) {
        current = (current + stepMs / 1000.0).clamp(0.0, end);
        p.at = current;
        clock.advance(Duration(milliseconds: stepMs));
        await t.pump(Duration(milliseconds: stepMs));
      }
    }

    testWidgets(
      'playing a line counts course words, ignores non-course words, adds minutes, and shows no heard UI',
      (t) async {
        final p = await open(t);
        final beforeMinutes = progress.minutes;

        await playSteps(t, p, 0.5, 3.5);

        expect(progress.word('casa')?.oida, 1);
        expect(progress.word('grande')?.oida, 1);
        expect(progress.word('la'), isNull);
        expect(progress.word('es'), isNull);
        expect(progress.flushes, 1);

        p.report(const VideoPlayback(state: VideoPlayState.paused));
        await t.pump();
        expect(progress.minutes - beforeMinutes, closeTo(3.0 / 60.0, 1e-6));

        expect(find.textContaining('heard', findRichText: true), findsNothing);
        expect(find.textContaining('Counts as listening'), findsNothing);
        expect(find.byKey(const Key('video-minutes')), findsNothing);
        await close(t);
      },
    );

    testWidgets(
      'replaying via tap, -5s, or loop does not double-count; reopening counts again',
      (t) async {
        final p = await open(t);

        await playSteps(t, p, 0.5, 3.5);
        expect(progress.word('casa')?.oida, 1);

        // Tap line 0 to replay.
        await t.tap(find.byKey(const Key('transcript-time-0')));
        await t.pump();
        await playSteps(t, p, 1.0, 3.5);
        expect(progress.word('casa')?.oida, 1);

        // Tap -5s to replay.
        p.at = 3.5;
        await t.tap(find.byKey(const Key('video-back5')));
        await t.pump();
        await playSteps(t, p, 0.5, 3.5);
        expect(progress.word('casa')?.oida, 1);

        // Loop back to 0 and play again.
        await t.tap(find.byKey(const Key('video-loop')));
        await t.pump();
        p.at = 9.0;
        p.report(
          const VideoPlayback(
            state: VideoPlayState.ended,
            duration: Duration(seconds: 9),
          ),
        );
        await t.pump();
        await playSteps(t, p, 0.5, 3.5);
        expect(progress.word('casa')?.oida, 1);

        // Reopen VideoScreen (new viewing) and play line 0 again -> counts again.
        await close(t);
        final p2 = await open(t);
        await playSteps(t, p2, 0.5, 3.5);
        expect(progress.word('casa')?.oida, 2);
        await close(t);
      },
    );

    testWidgets(
      'seeking past lines via tap or player jump counts nothing for skipped lines',
      (t) async {
        final p = await open(t);

        p.at = 0.0;
        p.report(const VideoPlayback(state: VideoPlayState.playing));
        await t.pump();

        // Tap line 1 (4s..6s) skipping line 0 (1s..3s).
        await t.tap(find.byKey(const Key('transcript-time-1')));
        await t.pump();
        await playSteps(t, p, 4.0, 6.5);

        expect(progress.word('casa'), isNull);
        expect(progress.word('grande'), isNull);
        expect(progress.word('perro')?.oida, 1);
        expect(progress.word('corre')?.oida, 1);

        // Jump p.at straight to 8.5s in one 500ms tick (skipping most of line 2): counts nothing.
        p.at = 8.5;
        clock.advance(const Duration(milliseconds: 500));
        await t.pump(const Duration(milliseconds: 500));
        await playSteps(t, p, 8.5, 9.5);
        expect(progress.word('adios'), isNull);
        await close(t);
      },
    );

    testWidgets(
      'video ending finishes the active last cue and counts its words',
      (t) async {
        final p = await open(t);

        await playSteps(t, p, 7.0, 8.5);
        expect(progress.word('adios'), isNull);

        clock.advance(const Duration(milliseconds: 500));
        p.at = 9.0;
        p.report(
          const VideoPlayback(
            state: VideoPlayState.ended,
            duration: Duration(seconds: 9),
          ),
        );
        await t.pump();

        expect(progress.word('adios')?.oida, 1);
        expect(progress.flushes, 1);
        await close(t);
      },
    );

    testWidgets(
      'Learn this word still adds word to Repaso after subtitle lines play',
      (t) async {
        final p = await open(t);
        await playSteps(t, p, 0.5, 3.5);
        expect(progress.word('casa')?.oida, 1);

        p.report(const VideoPlayback(state: VideoPlayState.paused));
        await t.pump();

        // Tap 'grande' (word 3 in line 0).
        await t.tap(find.byKey(const Key('transcript-word-0-3')));
        await t.pumpAndSettle();
        final keep = find.byKey(const Key('transcript-card-keep'));
        await t.ensureVisible(keep);
        await t.tap(keep);
        await t.pumpAndSettle();

        final added = progress.addedWord('grande');
        expect(added, isNotNull);
        expect(added!.source, AddedWordSource.video);
        expect(added.sentence, 'La casa es grande');
        await close(t);
      },
    );

    testWidgets(
      'bundled transcript lines count course words when played to completion',
      (t) async {
        final completer = Completer<String?>();
        final p = await open(
          t,
          srt: null,
          bundledAsset: 'assets/transcripts/bundled.vtt',
          loadAsset: (_) => completer.future,
        );

        // Start playback while bundled transcript is still loading.
        p.at = 0.5;
        p.report(const VideoPlayback(state: VideoPlayState.playing));
        await t.pump();

        completer.complete(
          'WEBVTT\n\n00:01.000 --> 00:03.000\nLa casa es grande\n',
        );
        await t.pump();

        await playSteps(t, p, 0.5, 3.5);
        expect(progress.word('casa')?.oida, 1);
        expect(progress.word('grande')?.oida, 1);
        expect(progress.flushes, 1);
        await close(t);
      },
    );

    testWidgets(
      'buffering -> playing transition mid-cue preserves coverage and counts once',
      (t) async {
        const longCueSrt =
            '1\n00:00:01,000 --> 00:00:11,000\nLa casa es grande\n';
        final p = await open(t, srt: longCueSrt);

        await playSteps(t, p, 1.0, 6.0);
        expect(progress.words, isEmpty);

        // Player buffers mid-cue at 6.0s, then resumes playing at 6.0s.
        p.report(const VideoPlayback(state: VideoPlayState.buffering));
        await t.pump();
        clock.advance(const Duration(seconds: 3));
        await t.pump(const Duration(seconds: 3));

        await playSteps(t, p, 6.0, 11.0);
        expect(progress.word('casa')?.oida, 1);
        expect(progress.word('grande')?.oida, 1);
        expect(progress.flushes, 1);
        await close(t);
      },
    );

    testWidgets(
      'mid-cue rate change 1.0x -> 1.25x finishes and counts the cue cleanly',
      (t) async {
        const cueSrt = '1\n00:00:01,000 --> 00:00:04,000\nLa casa es grande\n';
        final p = await open(t, srt: cueSrt);

        await playSteps(t, p, 1.0, 2.0);
        expect(progress.words, isEmpty);

        // Step playback speed from 1x to 1.25x mid-cue.
        await t.tap(find.byKey(const Key('video-speed')));
        await t.pump();
        expect(p.commands, contains('rate 1.25'));
        p.report(
          const VideoPlayback(state: VideoPlayState.playing, rate: 1.25),
        );
        await t.pump();

        // Continue at 1.25x: 625ms media per 500ms wall tick.
        for (final at in [2.625, 3.25, 3.875, 4.5]) {
          p.at = at;
          clock.advance(const Duration(milliseconds: 500));
          await t.pump(const Duration(milliseconds: 500));
        }

        expect(progress.word('casa')?.oida, 1);
        expect(progress.word('grande')?.oida, 1);
        expect(progress.flushes, 1);
        await close(t);
      },
    );
  });
}
