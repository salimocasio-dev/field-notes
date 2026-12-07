import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_landscape_layout.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

const _id = 'aaaaaaaaaaa';
const _srt =
    '1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n\n'
    '2\n00:00:36,000 --> 00:00:40,000\nComemos en casa con amigos\n';

class _Provider implements AutoTranscriptProvider {
  Completer<String>? pending;

  @override
  Future<String> generate(String videoId, {String? languageCode}) =>
      (pending = Completer<String>()).future;
}

void main() {
  late FakeClock clock;
  late FakeProgressStore progress;
  late FakeKeyValueStore store;
  late Services s;
  FakePlayer? player;
  int playerFactoryCalls = 0;

  RepasoData buildRepaso() => RepasoData(
    sentences: [],
    words: [
      RepasoWord(
        word: 'grande',
        place: 'frente',
        scoring: RepasoScoring.none,
        solo: 'g',
        meaning: 'big',
      ),
      RepasoWord(
        word: 'casa',
        place: 'frente',
        scoring: RepasoScoring.none,
        solo: 'c',
        meaning: 'house',
      ),
      RepasoWord(
        word: 'perro',
        place: 'frente',
        scoring: RepasoScoring.none,
        solo: 'p',
        meaning: 'dog',
      ),
      RepasoWord(
        word: 'sol',
        place: 'frente',
        scoring: RepasoScoring.none,
        solo: 's',
        meaning: 'sun',
      ),
    ],
  );

  Services buildServices({bool arabic = false}) => fakeServices(
    clock: clock,
    progress: progress,
    storage: (space) =>
        space == videoStorageSpace ? store : FakeKeyValueStore(),
    course: arabic
        ? FakeCourseCatalog.arabic(repaso: buildRepaso())
        : FakeCourseCatalog(repaso: buildRepaso()),
  );

  setUp(() {
    clock = FakeClock();
    progress = FakeProgressStore(clock: clock)
      ..answer('casa', Skill.ear, ok: true)
      ..heard('amigos');
    store = FakeKeyValueStore();
    s = buildServices();
    player = null;
    playerFactoryCalls = 0;
  });

  Future<FakePlayer> open(
    WidgetTester t, {
    Services? services,
    AutoTranscriptProvider? provider,
    bool auto = false,
    String? playlistId,
    List<Playlist>? playlists,
    Size size = const Size(844, 390),
    TextDirection textDirection = TextDirection.ltr,
    double? textScale,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    if (textScale != null) {
      t.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await t.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: textDirection,
          child: VideoScreen(
            services: services ?? s,
            videoId: _id,
            playlistId: playlistId,
            playlists: playlists,
            autoTranscriptProvider: provider,
            enableAutoTranscripts: auto,
            player: (id, {required captionLanguage, bool autoPlay = false}) {
              playerFactoryCalls++;
              return player = FakePlayer(
                id,
                captionLanguage: captionLanguage,
                autoPlay: autoPlay,
              );
            },
          ),
        ),
      ),
    );
    return player!;
  }

  Future<void> close(WidgetTester t) => t.pumpWidget(const SizedBox());

  Future<void> seed([String raw = _srt]) =>
      TranscriptStore(store).save(_id, raw);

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
    '844x390 geometry: exact 580x326 player, strip below, side panel right, active line and plain words',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      expect(find.byKey(const Key('video-landscape')), findsOneWidget);
      final playerFinder = find.byKey(const Key('video-player'));
      final stripFinder = find.byKey(const Key('video-landscape-strip'));
      final panelFinder = find.byKey(const Key('video-landscape-panel'));
      expect(playerFinder, findsOneWidget);
      expect(stripFinder, findsOneWidget);
      expect(panelFinder, findsOneWidget);

      expect(t.getSize(playerFinder), const Size(580, 326));
      final playerRect = t.getRect(playerFinder);
      final stripRect = t.getRect(stripFinder);
      final panelRect = t.getRect(panelFinder);

      expect(stripRect.top, greaterThanOrEqualTo(playerRect.bottom));
      expect(stripRect.height, 64);
      expect(panelRect.left, greaterThanOrEqualTo(playerRect.right));
      expect(panelRect.width, 264);
      expect(playerRect.overlaps(stripRect), isFalse);
      expect(playerRect.overlaps(panelRect), isFalse);
      expect(
        find.descendant(of: playerFinder, matching: find.byType(Text)),
        findsNothing,
      );

      expect(
        find.byKey(const Key('video-landscape-line-time')),
        findsOneWidget,
      );
      expect(find.text('0:01'), findsOneWidget);
      expect(find.byKey(const Key('transcript-word-0-3')), findsOneWidget);

      for (final label in const ['Known', 'Learning', 'New']) {
        expect(find.text(label), findsNothing);
      }
      expect(find.byKey(const Key('transcript-i1-0')), findsNothing);
      for (final key in ['transcript-word-0-1', 'transcript-word-0-3']) {
        final text = t.widget<Text>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(Text),
          ),
        );
        expect(text.style?.color, NocheColors.text);
        expect(text.style?.decoration, anyOf(isNull, TextDecoration.none));
      }

      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );

  testWidgets(
    'tapping a word pauses playback, opens card in side panel, keeps to Repaso, and resumes on Close',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();

      expect(p.commands, contains('pause'));
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();

      final cardFinder = find.byKey(const Key('transcript-card'));
      expect(cardFinder, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('video-landscape-panel')),
          matching: cardFinder,
        ),
        findsOneWidget,
      );
      expect(
        t
            .getRect(cardFinder)
            .overlaps(t.getRect(find.byKey(const Key('video-player')))),
        isFalse,
      );
      expect(
        t.widget<Text>(find.byKey(const Key('transcript-card-word'))).data,
        'grande',
      );
      expect(find.text('big'), findsOneWidget);
      expect(find.text(VideoWording.keepWord), findsOneWidget);
      for (final forbidden in const [
        'Ear',
        'Stage',
        'Known',
        'Learning',
        'New',
      ]) {
        expect(find.textContaining(forbidden), findsNothing);
      }

      await t.tap(find.byKey(const Key('transcript-card-keep')));
      await t.pump();
      expect(progress.addedWords, hasLength(1));
      expect(progress.addedWords.single.word, 'grande');
      expect(find.text(VideoWording.inRepasoToday), findsOneWidget);

      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(cardFinder, findsNothing);
      expect(p.commands, contains('play'));
      await close(t);
    },
  );

  testWidgets(
    'already-paused word tap does not auto-resume; switching words preserves resume; Play closes card and plays',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      p.commands.clear();

      // Already paused -> Close does NOT play.
      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsOneWidget);
      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsNothing);
      expect(p.commands, isNot(contains('play')));

      // Playing -> tap word 1 -> tap word 2 -> Close still resumes play.
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      p.commands.clear();
      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      expect(p.commands, contains('pause'));
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      await t.tap(find.byKey(const Key('transcript-word-0-1')));
      await t.pump();
      expect(
        t.widget<Text>(find.byKey(const Key('transcript-card-word'))).data,
        'casa',
      );
      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(p.commands.where((c) => c == 'play'), hasLength(1));

      // Playing -> tap word -> tap Play button directly closes card and plays.
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      p.commands.clear();
      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      await t.tap(find.byKey(const Key('video-play')));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsNothing);
      expect(p.commands, contains('play'));
      await close(t);
    },
  );

  testWidgets(
    'word without course meaning asks for meaning and keeps it in Repaso with keyboard inset at 844x390',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 37.5;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      // "Comemos" has no course meaning.
      await t.tap(find.byKey(const Key('transcript-word-1-0')));
      await t.pump();
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();

      await t.tap(find.byKey(const Key('transcript-card-keep')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const Key('transcript-card-meaning-field')),
        findsOneWidget,
      );

      // Simulate soft keyboard open at 844x390.
      t.view.viewInsets = const FakeViewPadding(bottom: 180);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      await t.enterText(
        find.byKey(const Key('transcript-card-meaning-field')),
        'we eat',
      );
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('transcript-card-keep')));
      await t.tap(find.byKey(const Key('transcript-card-keep')));
      await t.pumpAndSettle();

      expect(progress.addedWords, hasLength(1));
      expect(progress.addedWords.single.word, 'comemos');
      expect(progress.addedWords.single.meaning, 'we eat');
      expect(find.text(VideoWording.inRepasoToday), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    },
  );

  testWidgets(
    'tapping strip timestamp closes open word card, seeks to cue start, and plays',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 37.5;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      await t.tap(find.byKey(const Key('transcript-word-1-4')));
      await t.pump();
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsOneWidget);
      p.commands.clear();

      await t.tap(find.byKey(const Key('video-landscape-line-time')));
      await t.pump();

      expect(find.byKey(const Key('transcript-card')), findsNothing);
      expect(p.commands, ['seek 36.0', 'play']);
      await close(t);
    },
  );

  testWidgets(
    'no-subtitles -> Generate subtitles -> Making subtitles -> loaded strip at 844x390',
    (t) async {
      final provider = _Provider();
      await open(t, provider: provider, auto: true);

      expect(find.byKey(const Key('transcript-empty')), findsOneWidget);
      expect(find.byKey(const Key('transcript-generate')), findsOneWidget);

      await t.tap(find.byKey(const Key('transcript-generate')));
      await t.pump();
      expect(
        find.byKey(const Key('transcript-generate-loading')),
        findsOneWidget,
      );
      expect(find.text(VideoWording.generatingSubtitles), findsOneWidget);

      provider.pending!.complete(_srt);
      await t.pumpAndSettle();

      player!.at = 2.0;
      player!.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      expect(
        find.byKey(const Key('video-landscape-line-time')),
        findsOneWidget,
      );
      expect(find.text('0:01'), findsOneWidget);
      player!.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );

  testWidgets(
    'rotating upright -> sideways -> upright keeps one player instance, never closes or seeks, and keeps position 37.5',
    (t) async {
      await seed();
      final p = await open(t, size: const Size(390, 844));
      expect(playerFactoryCalls, 1);

      p.at = 37.5;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('video-scroll')), findsOneWidget);
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);

      // Rotate to sideways 844x390.
      t.view.physicalSize = const Size(844, 390);
      await t.pumpAndSettle();

      expect(playerFactoryCalls, 1);
      expect(p.closed, isFalse);
      expect(p.commands.where((c) => c.startsWith('seek')), isEmpty);
      expect(find.byKey(const Key('video-landscape')), findsOneWidget);
      expect(find.text('0:36'), findsOneWidget);
      expect(find.byKey(const Key('transcript-word-1-4')), findsOneWidget);
      expect(await p.currentSeconds(), 37.5);

      // Rotate back upright 390x844.
      t.view.physicalSize = const Size(390, 844);
      await t.pumpAndSettle();

      expect(playerFactoryCalls, 1);
      expect(p.closed, isFalse);
      expect(p.commands.where((c) => c.startsWith('seek')), isEmpty);
      expect(find.byKey(const Key('video-scroll')), findsOneWidget);
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);
      expect(find.byKey(const Key('video-player')), findsOneWidget);
      expect(await p.currentSeconds(), 37.5);

      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );

  testWidgets(
    'heard words credit in sideways mode and rotating mid-playback does not double-count',
    (t) async {
      await seed('1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n');
      final casaBefore = progress.word('casa')?.oida ?? 0;
      final grandeBefore = progress.word('grande')?.oida ?? 0;

      final p = await open(t, size: const Size(844, 390));
      await playSteps(t, p, 1.0, 2.0);

      // Rotate mid-cue to upright, finish cue, rotate back sideways.
      t.view.physicalSize = const Size(390, 844);
      await t.pump();
      await playSteps(t, p, 2.0, 3.0);

      t.view.physicalSize = const Size(844, 390);
      await t.pump();

      expect(progress.word('casa')?.oida, casaBefore + 1);
      expect(progress.word('grande')?.oida, grandeBefore + 1);

      // Playing the same span again does not double-count.
      await playSteps(t, p, 3.0, 3.5);
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      expect(progress.word('casa')?.oida, casaBefore + 1);
      expect(progress.word('grande')?.oida, grandeBefore + 1);
      await close(t);
    },
  );

  testWidgets(
    'zero overflow at 844x390 with 2x text, small landscape 667x375, and RTL Arabic',
    (t) async {
      await seed();
      final playlist = Playlist(
        id: 'pl',
        title: 'Buena Gente',
        creator: 'Spanish Playground',
        language: 'es',
        cefrLevel: 'A1',
        accent: 'Spain',
        licenseStatus: LicenseStatus.ccBy,
        creatorContact: 'test@example.com',
        attribution: 'CC BY',
        enabled: true,
        items: const [
          VideoItem(videoId: _id, title: 'Episode 1', minutes: 4),
          VideoItem(videoId: 'bbbbbbbbbbb', title: 'Episode 2', minutes: 5),
        ],
      );

      // 844x390 at 2x text scale with playlist buttons.
      final p1 = await open(
        t,
        size: const Size(844, 390),
        textScale: 2.0,
        playlistId: 'pl',
        playlists: [playlist],
      );
      p1.at = 2.0;
      p1.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('video-prev')), findsOneWidget);
      expect(find.byKey(const Key('video-next')), findsOneWidget);
      expect(t.takeException(), isNull);
      p1.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);

      // Small landscape 667x375.
      final mSmall = computeSidewaysMetrics(667, 375)!;
      expect(mSmall.playerWidth, 427);
      expect(mSmall.playerHeight, 240);
      final p2 = await open(t, size: const Size(667, 375));
      p2.at = 2.0;
      p2.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(
        t.getSize(find.byKey(const Key('video-player'))),
        const Size(427, 240),
      );
      expect(t.takeException(), isNull);
      p2.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);

      // RTL Arabic at 844x390: player on the right (start), panel on the left (end).
      final arabicServices = buildServices(arabic: true);
      final p3 = await open(
        t,
        services: arabicServices,
        size: const Size(844, 390),
        textDirection: TextDirection.rtl,
      );
      p3.at = 2.0;
      p3.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final rtlPlayer = t.getRect(find.byKey(const Key('video-player')));
      final rtlPanel = t.getRect(
        find.byKey(const Key('video-landscape-panel')),
      );
      expect(rtlPlayer.left, greaterThanOrEqualTo(rtlPanel.right));
      expect(t.takeException(), isNull);
      p3.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );

  testWidgets(
    'rotating upright with open word card preserves playback resumption',
    (t) async {
      await seed();
      final p = await open(t, size: const Size(844, 390));
      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      expect(p.commands, contains('pause'));
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      p.commands.clear();

      // Rotate to upright 390x844 with the card still open.
      t.view.physicalSize = const Size(390, 844);
      await t.pumpAndSettle();

      expect(find.byKey(const Key('video-scroll')), findsOneWidget);
      expect(find.byKey(const Key('transcript-card')), findsOneWidget);

      await t.ensureVisible(find.byKey(const Key('transcript-card-close')));
      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();

      expect(find.byKey(const Key('transcript-card')), findsNothing);
      expect(p.commands, contains('play'));
      await close(t);
    },
  );

  testWidgets(
    'trailing playing event before pause preserves word-card resume; manual resume clears it',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      expect(p.commands, contains('pause'));

      // Player emits one trailing playing event before pause takes effect.
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      p.commands.clear();

      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(p.commands, contains('play'));

      // Manual resume in YouTube's player after pause clears auto-resume.
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      p.commands.clear();

      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(p.commands, isNot(contains('play')));
      await close(t);
    },
  );

  testWidgets(
    'tapping a word while buffering pauses and closing word card resumes playback',
    (t) async {
      await seed();
      final p = await open(t);
      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.buffering));
      await t.pump();
      await t.pump();

      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      expect(p.commands, contains('pause'));
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await t.pump();
      p.commands.clear();

      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsNothing);
      expect(p.commands, contains('play'));
      await close(t);
    },
  );

  testWidgets(
    'sideways subtitle import, editor with keyboard inset, replace, and remove at 844x390',
    (t) async {
      final p = await open(t, size: const Size(844, 390), auto: false);
      await t.pump();

      final playerFinder = find.byKey(const Key('video-player'));
      final stripFinder = find.byKey(const Key('video-landscape-strip'));
      final panelFinder = find.byKey(const Key('video-landscape-panel'));

      expect(
        find.descendant(
          of: stripFinder,
          matching: find.text(VideoWording.noTranscript),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: stripFinder,
          matching: find.text(VideoWording.haveYourOwn),
        ),
        findsOneWidget,
      );
      final addFinder = find.byKey(const Key('transcript-add'));
      expect(
        find.descendant(of: stripFinder, matching: addFinder),
        findsOneWidget,
      );

      // Tap Add here -> TranscriptEditor opens in side panel, never over player.
      await t.tap(addFinder);
      await t.pumpAndSettle();

      final editorField = find.byKey(const Key('transcript-text'));
      expect(
        find.descendant(of: panelFinder, matching: editorField),
        findsOneWidget,
      );
      expect(t.getRect(editorField).overlaps(t.getRect(playerFinder)), isFalse);

      // Keyboard open at 844x390 has zero overflow.
      t.view.viewInsets = const FakeViewPadding(bottom: 180);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      t.view.viewInsets = FakeViewPadding.zero;
      await t.pumpAndSettle();

      await t.enterText(
        editorField,
        'WEBVTT\n\n00:00:01.000 --> 00:00:04.000\nHola mundo\n',
      );
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('transcript-save')));
      await t.tap(find.byKey(const Key('transcript-save')));
      await t.pumpAndSettle();

      p.at = 2.0;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));

      expect(
        find.descendant(of: stripFinder, matching: find.text('0:01')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stripFinder, matching: find.text('Hola ')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: panelFinder,
          matching: find.text(VideoWording.replaceSubtitles),
        ),
        findsOneWidget,
      );
      final removeFinder = find.byKey(const Key('transcript-remove'));
      expect(
        find.descendant(of: panelFinder, matching: removeFinder),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);

      // Tap Remove subtitles -> RemoveSubtitlesSheet opens in side panel.
      await t.tap(removeFinder);
      await t.pumpAndSettle();

      final sheetFinder = find.byKey(const Key('transcript-remove-sheet'));
      expect(
        find.descendant(of: panelFinder, matching: sheetFinder),
        findsOneWidget,
      );
      expect(t.getRect(sheetFinder).overlaps(t.getRect(playerFinder)), isFalse);
      expect(t.takeException(), isNull);

      // Confirm removal -> returns to empty strip with Add here.
      await t.ensureVisible(find.byKey(const Key('transcript-remove-confirm')));
      await t.tap(find.byKey(const Key('transcript-remove-confirm')));
      await t.pumpAndSettle();

      expect(sheetFinder, findsNothing);
      expect(
        find.descendant(
          of: stripFinder,
          matching: find.text(VideoWording.noTranscript),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: stripFinder,
          matching: find.byKey(const Key('transcript-add')),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);

      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );
}
