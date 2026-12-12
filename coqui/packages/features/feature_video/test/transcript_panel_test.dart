import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/scribe_transcript.dart';
import 'package:feature_video/src/transcripts/transcript_panel.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

const _hasPersonalDefine = bool.hasEnvironment('COQUI_PERSONAL_TRANSCRIPTS');
const _id = 'aaaaaaaaaaa';
const _srt =
    '1\n00:00:01,000 --> 00:00:03,000\nLa casa es grande\n\n'
    '2\n00:00:04,000 --> 00:00:06,000\nEl perro corre\n\n'
    '3\n00:00:07,000 --> 00:00:09,000\nHola\n';

class _Provider implements AutoTranscriptProvider {
  final calls = <String>[];
  final languages = <String?>[];
  Completer<String>? pending;

  @override
  Future<String> generate(String videoId, {String? languageCode}) {
    calls.add(videoId);
    languages.add(languageCode);
    return (pending = Completer<String>()).future;
  }
}

class _FailingPicker implements ImportFilePicker {
  @override
  Future<PickedImportFile?> pick({required List<String> allowedExtensions}) =>
      Future.error(StateError('cannot read'));
}

class _ScriptedTransport implements ScribeTranscriptTransport {
  final List<ScribeTranscribeRequest> requests = [];
  final List<Object> outcomes = [];

  @override
  Future<ScribeTranscriptResponse> transcribe(
    ScribeTranscribeRequest request,
  ) async {
    requests.add(request);
    final next = outcomes.removeAt(0);
    if (next is Exception) throw next;
    return next as ScribeTranscriptResponse;
  }
}

Services _withPicker(Services s, ImportFilePicker picker) => Services(
  progress: s.progress,
  course: s.course,
  clips: s.clips,
  speech: s.speech,
  call: s.call,
  nav: s.nav,
  clock: s.clock,
  rng: s.rng,
  haptics: s.haptics,
  info: s.info,
  pictures: s.pictures,
  storage: s.storage,
  entitlements: s.entitlements,
  filePicker: picker,
);

void main() {
  late FakeClock clock;
  late FakeProgressStore progress;
  late FakeKeyValueStore store;
  late Services s;
  FakePlayer? player;

  Services build() => fakeServices(
    clock: clock,
    progress: progress,
    storage: (space) =>
        space == videoStorageSpace ? store : FakeKeyValueStore(),
    course: FakeCourseCatalog(
      repaso: RepasoData(
        sentences: [],
        words: [
          RepasoWord(
            word: 'grande',
            place: 'frente',
            scoring: RepasoScoring.none,
            meaning: 'big',
          ),
        ],
      ),
    ),
  );

  setUp(() {
    clock = FakeClock();
    progress = FakeProgressStore(clock: clock)
      ..answer('la', Skill.ear, ok: true)
      ..answer('casa', Skill.ear, ok: true)
      ..answer('es', Skill.ear, ok: true)
      ..heard('perro');
    store = FakeKeyValueStore();
    s = build();
    player = null;
  });

  Future<FakePlayer> open(
    WidgetTester t, {
    Services? services,
    AutoTranscriptProvider? provider,
    bool auto = false,
    bool autoFetch = false,
    String videoId = _id,
    String? playlistId,
    List<Playlist>? playlists,
    bool enablePending = true,
    bool personalUseTranscripts = kPersonalUseTranscripts,
    TranscriptAssetLoader? loadAsset,
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: VideoScreen(
          services: services ?? s,
          videoId: videoId,
          playlistId: playlistId,
          playlists: playlists,
          enablePending: enablePending,
          personalUseTranscripts: personalUseTranscripts,
          autoTranscriptProvider: provider,
          enableAutoTranscripts: auto,
          autoFetchTranscript: autoFetch,
          loadAsset: loadAsset,
          player: (id, {required captionLanguage, bool autoPlay = false}) =>
              player = FakePlayer(
                id,
                captionLanguage: captionLanguage,
                autoPlay: autoPlay,
              ),
        ),
      ),
    );
    return player!;
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t) => t.pumpWidget(const SizedBox());

  Future<void> seed() => TranscriptStore(store).save(_id, _srt);

  Future<void> pasteAndSave(WidgetTester t, String text) async {
    await reveal(t, find.byKey(const Key('transcript-add')));
    await t.tap(find.byKey(const Key('transcript-add')));
    await t.pump();
    await t.enterText(find.byKey(const Key('transcript-text')), text);
    await reveal(t, find.byKey(const Key('transcript-save')));
    await t.tap(find.byKey(const Key('transcript-save')));
    await t.pump();
  }

  Color? colorOf(WidgetTester t, String key) => t
      .widget<Text>(
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)),
      )
      .style
      ?.color;

  testWidgets(
    'no track: none state shows wording, Have your own? Add here, and Generate subtitles only with provider',
    (t) async {
      await open(t);
      expect(find.byKey(const Key('transcript-empty')), findsOneWidget);
      expect(find.text(VideoWording.noTranscript), findsOneWidget);
      expect(find.text(VideoWording.haveYourOwn), findsOneWidget);
      expect(find.text(VideoWording.addHere), findsOneWidget);
      expect(find.byKey(const Key('transcript-add')), findsOneWidget);
      expect(find.byKey(const Key('transcript-generate')), findsNothing);
      expect(find.text(VideoWording.addSubtitles), findsNothing);
      await close(t);

      await open(t, provider: _Provider(), auto: true);
      expect(find.text(VideoWording.noTranscript), findsOneWidget);
      expect(find.byKey(const Key('transcript-generate')), findsOneWidget);
      expect(find.text(VideoWording.generateSubtitles), findsOneWidget);
      expect(find.text(VideoWording.haveYourOwn), findsOneWidget);
      expect(find.text(VideoWording.addHere), findsOneWidget);
      expect(find.text(VideoWording.addSubtitles), findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'featured A1 episodes point to YouTube CC when personal tracks are off',
    (t) async {
      final playlist = playlistById('spanish-playground-buena-gente')!;
      for (final episode in playlist.items.take(6)) {
        final p = await open(
          t,
          videoId: episode.videoId,
          playlistId: playlist.youTubePlaylistId,
          personalUseTranscripts: false,
        );
        await t.pumpAndSettle();
        expect(p.captionLanguage, playlist.language);
        expect(find.text(VideoWording.noTranscript), findsOneWidget);
        expect(VideoWording.noTranscript, contains('CC'));
        expect(find.byKey(const Key('transcript-list')), findsNothing);
        await close(t);
      }
    },
  );

  testWidgets('the featured A1 episode shows its bundled cues when allowed', (
    t,
  ) async {
    final playlist = playlistById('spanish-playground-buena-gente')!;
    await open(
      t,
      videoId: playlist.items.first.videoId,
      playlistId: playlist.youTubePlaylistId,
      personalUseTranscripts: true,
    );
    await t.pumpAndSettle();
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    expect(find.byKey(const Key('transcript-empty')), findsNothing);
    await close(t);
  });

  testWidgets('the current line follows the playback position', (t) async {
    await seed();
    final p = await open(t);
    Color? bg(int i) =>
        (t.widget<Container>(find.byKey(Key('transcript-line-$i'))).color);
    // GestureDetector keys on lines that are not current, Container on the current one.
    expect(find.byKey(const Key('transcript-line-0')), findsOneWidget);
    p.at = 2;
    p.report(const VideoPlayback(state: VideoPlayState.playing));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(bg(0), NocheColors.litSentence);
    p.at = 5;
    await t.pump(const Duration(milliseconds: 600));
    expect(bg(1), NocheColors.litSentence);
    expect(find.byKey(const Key('transcript-line-0')), findsOneWidget);
    p.report(const VideoPlayback(state: VideoPlayState.paused));
    await close(t);
  });

  testWidgets('tapping a line seeks the player to the cue start', (t) async {
    await seed();
    final p = await open(t);
    await reveal(t, find.byKey(const Key('transcript-time-1')));
    await t.tap(find.byKey(const Key('transcript-time-1')));
    await t.pump();
    expect(p.commands, contains('seek 4.0'));
    await close(t);
  });

  testWidgets(
    'words are plain with no status colours, underlines, or i+1 dots',
    (t) async {
      await seed();
      final p = await open(t);
      for (final key in [
        'transcript-word-0-1', // casa (known in progress)
        'transcript-word-1-1', // perro (learning in progress)
        'transcript-word-0-3', // grande (new in progress)
      ]) {
        final text = t.widget<Text>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(Text),
          ),
        );
        expect(text.style?.color, NocheColors.dimLine, reason: key);
        expect(
          text.style?.decoration,
          anyOf(isNull, TextDecoration.none),
          reason: key,
        );
      }
      expect(find.byKey(const Key('transcript-i1-0')), findsNothing);
      expect(find.byKey(const Key('transcript-i1-1')), findsNothing);
      expect(find.byKey(const Key('transcript-i1-2')), findsNothing);
      for (final label in const ['Known', 'Learning', 'New']) {
        expect(find.text(label), findsNothing);
      }

      // Active line uses NocheColors.text for plain words.
      p.at = 2;
      p.report(const VideoPlayback(state: VideoPlayState.playing));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(colorOf(t, 'transcript-word-0-1'), NocheColors.text);
      expect(colorOf(t, 'transcript-word-0-3'), NocheColors.text);
      expect(colorOf(t, 'transcript-word-1-1'), NocheColors.dimLine);
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    },
  );

  testWidgets(
    'tapping a word highlights it and trims punctuation on the card',
    (t) async {
      progress
        ..answer('amigos', Skill.ear, ok: true)
        ..heard('que');
      await TranscriptStore(store).save(
        _id,
        '1\n00:00:01,000 --> 00:00:03,000\n¿Qué tal, amigos. ¡Hola!\n',
      );
      await open(t);
      Future<void> tapWord(String key) async {
        await reveal(t, find.byKey(Key(key)));
        await t.tap(find.byKey(Key(key)));
        await t.pump();
      }

      final expected = {
        'transcript-word-0-0': 'Qué',
        'transcript-word-0-1': 'tal',
        'transcript-word-0-2': 'amigos',
        'transcript-word-0-3': 'Hola',
      };
      for (final e in expected.entries) {
        await tapWord(e.key);
        expect(colorOf(t, e.key), NocheColors.lessonGround, reason: e.key);
        expect(
          find.byKey(const Key('transcript-card-status')),
          findsNothing,
          reason: e.key,
        );
        expect(
          t.widget<Text>(find.byKey(const Key('transcript-card-word'))).data,
          e.value,
        );
        for (final other in expected.keys) {
          if (other != e.key) {
            expect(colorOf(t, other), NocheColors.dimLine, reason: other);
          }
        }
      }
      await close(t);
    },
  );

  testWidgets('overlapping cues: the latest one started is highlighted', (
    t,
  ) async {
    await TranscriptStore(store).save(
      _id,
      'WEBVTT\n\n00:00:01.000 --> 00:00:06.000\nUna línea larga\n\n'
      '00:00:02.000 --> 00:00:03.000\nOtra corta\n',
    );
    final p = await open(t);
    Color? bg(int i) =>
        (t.widget<Container>(find.byKey(Key('transcript-line-$i'))).color);
    p.at = 2.5;
    p.report(const VideoPlayback(state: VideoPlayState.playing));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(bg(1), NocheColors.litSentence, reason: 'both show; 1 started last');
    p.at = 4;
    await t.pump(const Duration(milliseconds: 600));
    expect(bg(0), NocheColors.litSentence, reason: 'the long one still shows');
    p.at = 7;
    await t.pump(const Duration(milliseconds: 600));
    expect(
      find.byType(Container).evaluate().where((e) {
        final w = e.widget as Container;
        return w.color == NocheColors.litSentence;
      }),
      isEmpty,
    );
    p.report(const VideoPlayback(state: VideoPlayState.paused));
    await close(t);
  });

  testWidgets('a failing position check is caught; the panel keeps working', (
    t,
  ) async {
    await seed();
    final p = await open(t);
    p.positionError = StateError('player gone');
    p.report(const VideoPlayback(state: VideoPlayState.playing));
    await t.pump();
    await t.pump(const Duration(milliseconds: 1100));
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    p.positionError = null;
    p.at = 5;
    await t.pump(const Duration(milliseconds: 600));
    expect(
      t.widget<Container>(find.byKey(const Key('transcript-line-1'))).color,
      NocheColors.litSentence,
    );
    p.report(const VideoPlayback(state: VideoPlayState.paused));
    await close(t);
  });

  testWidgets('once subtitles are pasted, "no subtitles found" never returns', (
    t,
  ) async {
    await open(t);
    await pasteAndSave(t, 'nothing here');
    expect(find.text(VideoWording.noSubtitlesFound), findsOneWidget);
    await t.enterText(find.byKey(const Key('transcript-text')), _srt);
    await reveal(t, find.byKey(const Key('transcript-save')));
    await t.tap(find.byKey(const Key('transcript-save')));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    expect(find.text(VideoWording.noSubtitlesFound), findsNothing);
    await reveal(t, find.byKey(const Key('transcript-add')));
    await t.tap(find.byKey(const Key('transcript-add')));
    await t.pump();
    expect(find.byKey(const Key('transcript-text')), findsOneWidget);
    expect(find.text(VideoWording.noSubtitlesFound), findsNothing);
    await close(t);
  });

  testWidgets('generated text with no cues leaves no stale note for later', (
    t,
  ) async {
    final provider = _Provider();
    await open(t, provider: provider, auto: true);
    await reveal(t, find.byKey(const Key('transcript-generate')));
    await t.tap(find.byKey(const Key('transcript-generate')));
    await t.pump();
    provider.pending!.complete('nothing here');
    await t.pump();
    await t.pump();
    await reveal(t, find.byKey(const Key('transcript-add')));
    await t.tap(find.byKey(const Key('transcript-add')));
    await t.pump();
    expect(find.byKey(const Key('transcript-text')), findsOneWidget);
    expect(find.text(VideoWording.noSubtitlesFound), findsNothing);
    await close(t);
  });

  testWidgets(
    'Add here is hidden while generating, and stale generate completion keeps the user track',
    (t) async {
      final provider = _Provider();
      await open(t, provider: provider, auto: true);
      await reveal(t, find.byKey(const Key('transcript-generate')));
      await t.tap(find.byKey(const Key('transcript-generate')));
      await t.pump();
      expect(find.byKey(const Key('transcript-add')), findsNothing);

      // Switch to another video while the first generate is in flight, save a
      // user track for _id, switch back, and complete the stale future.
      await t.pumpWidget(
        MaterialApp(
          home: VideoScreen(
            services: s,
            videoId: 'bbbbbbbbbbb',
            autoTranscriptProvider: provider,
            enableAutoTranscripts: true,
            player: (id, {required captionLanguage, bool autoPlay = false}) =>
                FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                ),
          ),
        ),
      );
      await seed();
      await open(t, provider: provider, auto: true);
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);

      provider.pending!.complete('nothing here');
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);
      expect(find.text(VideoWording.noSubtitlesFound), findsNothing);
      expect(store.values['transcript.$_id'], _srt);
      await reveal(t, find.byKey(const Key('transcript-add')));
      await t.tap(find.byKey(const Key('transcript-add')));
      await t.pump();
      expect(find.text(VideoWording.noSubtitlesFound), findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'tapping a word opens a card with its meaning and no status or ear stage',
    (t) async {
      await seed();
      final p = await open(t);
      await reveal(t, find.byKey(const Key('transcript-word-0-3')));
      await t.tap(find.byKey(const Key('transcript-word-0-3')));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsOneWidget);
      expect(
        t.widget<Text>(find.byKey(const Key('transcript-card-word'))).data,
        'grande',
      );
      expect(find.text('big'), findsOneWidget);
      expect(find.byKey(const Key('transcript-card-status')), findsNothing);
      for (final forbidden in const [
        'Known',
        'Learning',
        'New',
        'Ear',
        'Stage',
      ]) {
        expect(find.textContaining(forbidden), findsNothing);
      }
      expect(find.text(VideoWording.keepWord), findsOneWidget);
      expect(p.commands.where((c) => c.startsWith('seek')), isEmpty);
      // A word the course has no meaning for says so.
      await reveal(t, find.byKey(const Key('transcript-word-1-1')));
      await t.tap(find.byKey(const Key('transcript-word-1-1')));
      await t.pump();
      expect(find.text(VideoWording.noMeaning), findsOneWidget);
      expect(find.byKey(const Key('transcript-card-status')), findsNothing);
      await reveal(t, find.byKey(const Key('transcript-card-close')));
      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      expect(find.byKey(const Key('transcript-card')), findsNothing);
      expect(colorOf(t, 'transcript-word-1-1'), NocheColors.dimLine);
      await close(t);
    },
  );

  testWidgets('pasted subtitles are saved and survive a rebuild', (t) async {
    await open(t);
    await pasteAndSave(t, _srt);
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    expect(store.values['transcript.$_id'], _srt);
    await close(t);
    await open(t);
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    expect(find.byKey(const Key('transcript-remove')), findsOneWidget);
    await close(t);
  });

  testWidgets('text with no cues shows a plain note and saves nothing', (
    t,
  ) async {
    await open(t);
    await pasteAndSave(t, 'not subtitles');
    expect(find.text(VideoWording.noSubtitlesFound), findsOneWidget);
    expect(store.values.containsKey('transcript.$_id'), isFalse);
    final note = t.widget<Text>(
      find.byKey(const Key('transcript-editor-note')),
    );
    expect(note.style?.color, NocheColors.label);
    await close(t);
  });

  testWidgets(
    'remove track opens confirmation sheet below player and forgets only on confirm',
    (t) async {
      await seed();
      await open(t);
      await reveal(t, find.byKey(const Key('transcript-remove')));
      await t.tap(find.byKey(const Key('transcript-remove')));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('transcript-remove-sheet')), findsOneWidget);
      expect(find.text(VideoWording.removeSubtitlesTitle), findsOneWidget);
      expect(find.text(VideoWording.removeSubtitlesBody), findsOneWidget);

      final playerRect = t.getRect(find.byKey(const Key('video-player')));
      final sheetRect = t.getRect(
        find.byKey(const Key('transcript-remove-sheet')),
      );
      final scrimRect = t.getRect(
        find.byKey(const Key('transcript-remove-scrim')),
      );
      expect(sheetRect.top, greaterThanOrEqualTo(playerRect.bottom));
      expect(scrimRect.top, greaterThanOrEqualTo(playerRect.bottom));

      // Cancel keeps subtitles.
      await t.tap(find.byKey(const Key('transcript-remove-cancel')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('transcript-remove-sheet')), findsNothing);
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);
      expect(TranscriptStore(store).read(_id), _srt);

      // Tapping scrim keeps subtitles.
      await reveal(t, find.byKey(const Key('transcript-remove')));
      await t.tap(find.byKey(const Key('transcript-remove')));
      await t.pumpAndSettle();
      await t.tapAt(scrimRect.topCenter + const Offset(0, 12));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('transcript-remove-sheet')), findsNothing);
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);
      expect(TranscriptStore(store).read(_id), _srt);

      // Confirm removes subtitles.
      await reveal(t, find.byKey(const Key('transcript-remove')));
      await t.tap(find.byKey(const Key('transcript-remove')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('transcript-remove-confirm')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('transcript-remove-sheet')), findsNothing);
      expect(find.byKey(const Key('transcript-list')), findsNothing);
      expect(find.byKey(const Key('transcript-empty')), findsOneWidget);
      expect(TranscriptStore(store).read(_id), isNull);
      await close(t);
    },
  );

  testWidgets('removing subtitles keeps words previously added to Repaso', (
    t,
  ) async {
    await seed();
    await open(t);
    await reveal(t, find.byKey(const Key('transcript-word-0-3')));
    await t.tap(find.byKey(const Key('transcript-word-0-3')));
    await t.pumpAndSettle();
    await reveal(t, find.byKey(const Key('transcript-card-keep')));
    await t.tap(find.byKey(const Key('transcript-card-keep')));
    await t.pumpAndSettle();
    expect(progress.addedWords, hasLength(1));
    expect(progress.addedWords.single.word, 'grande');

    await reveal(t, find.byKey(const Key('transcript-remove')));
    await t.tap(find.byKey(const Key('transcript-remove')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('transcript-remove-confirm')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('transcript-list')), findsNothing);
    expect(TranscriptStore(store).read(_id), isNull);
    expect(progress.addedWords, hasLength(1));
    expect(progress.addedWords.single.word, 'grande');
    await close(t);
  });

  testWidgets('replacing subtitles updates cues and clears open word card', (
    t,
  ) async {
    await seed();
    await open(t);
    await reveal(t, find.byKey(const Key('transcript-word-0-3')));
    await t.tap(find.byKey(const Key('transcript-word-0-3')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('transcript-card')), findsOneWidget);

    await pasteAndSave(t, '1\n00:00:01,000 --> 00:00:03,000\nBuenos días\n');
    expect(find.byKey(const Key('transcript-card')), findsNothing);
    expect(find.textContaining('Buenos'), findsOneWidget);
    expect(find.textContaining('grande'), findsNothing);
    await close(t);
  });

  testWidgets(
    'editor supports Cancel, unreadable file error, and stays below player',
    (t) async {
      final picker = FakeImportFilePicker([
        PickedImportFile(name: 'bad.srt', bytes: Uint8List.fromList([0])),
      ]);
      // Override picker to throw so fileUnreadable is exercised.
      final failingServices = _withPicker(build(), _FailingPicker());
      await open(t, services: failingServices);
      await reveal(t, find.byKey(const Key('transcript-add')));
      await t.tap(find.byKey(const Key('transcript-add')));
      await t.pump();

      final playerRect = t.getRect(find.byKey(const Key('video-player')));
      final editorRect = t.getRect(find.byKey(const Key('transcript-text')));
      expect(editorRect.top, greaterThanOrEqualTo(playerRect.bottom));
      expect(find.text(VideoWording.addSubtitles), findsOneWidget);
      expect(find.text(VideoWording.cancel), findsOneWidget);

      await reveal(t, find.byKey(const Key('transcript-file')));
      await t.tap(find.byKey(const Key('transcript-file')));
      await t.pump();
      expect(find.text(VideoWording.fileUnreadable), findsOneWidget);

      await t.enterText(find.byKey(const Key('transcript-text')), 'draft text');
      await reveal(t, find.byKey(const Key('transcript-cancel')));
      await t.tap(find.byKey(const Key('transcript-cancel')));
      await t.pump();
      expect(find.byKey(const Key('transcript-text')), findsNothing);
      expect(find.byKey(const Key('transcript-empty')), findsOneWidget);

      // Reopening editor has cleared draft and error note.
      await reveal(t, find.byKey(const Key('transcript-add')));
      await t.tap(find.byKey(const Key('transcript-add')));
      await t.pump();
      expect(
        t
            .widget<TextField>(find.byKey(const Key('transcript-text')))
            .controller!
            .text,
        isEmpty,
      );
      expect(find.byKey(const Key('transcript-editor-note')), findsNothing);
      expect(picker.asked, isEmpty);
      await close(t);
    },
  );

  testWidgets('generating state shows loading dots and obeys reduced motion', (
    t,
  ) async {
    final provider = _Provider();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: VideoScreen(
            services: s,
            videoId: _id,
            autoTranscriptProvider: provider,
            enableAutoTranscripts: true,
            player: (id, {required captionLanguage, bool autoPlay = false}) =>
                FakePlayer(
                  id,
                  captionLanguage: captionLanguage,
                  autoPlay: autoPlay,
                ),
          ),
        ),
      ),
    );

    await reveal(t, find.byKey(const Key('transcript-generate')));
    await t.tap(find.byKey(const Key('transcript-generate')));
    await t.pumpAndSettle();

    final loadingFinder = find.byKey(const Key('transcript-generate-loading'));
    expect(loadingFinder, findsOneWidget);
    expect(find.text(VideoWording.generatingSubtitles), findsOneWidget);
    final opacities = t
        .widgetList<Opacity>(
          find.descendant(of: loadingFinder, matching: find.byType(Opacity)),
        )
        .toList();
    expect(opacities, hasLength(3));
    for (final o in opacities) {
      expect(o.opacity, 1.0);
    }
    provider.pending!.complete(_srt);
    await t.pumpAndSettle();
    await close(t);
  });

  testWidgets(
    'standalone TranscriptPanel and short non-pinning VideoScreen render inline remove confirmation below player',
    (t) async {
      await seed();
      // Short narrow viewport (canPin == false when height < headerHeight + minPlayerSide + 80):
      // inline sheet in scrollableBody below player.
      await open(t, size: const Size(320, 330));
      await reveal(t, find.byKey(const Key('transcript-remove')));
      await t.tap(find.byKey(const Key('transcript-remove')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('transcript-remove-sheet')), findsOneWidget);
      expect(find.byKey(const Key('transcript-remove-scrim')), findsNothing);
      final playerRect = t.getRect(find.byKey(const Key('video-player')));
      final sheetRect = t.getRect(
        find.byKey(const Key('transcript-remove-sheet')),
      );
      expect(sheetRect.top, greaterThanOrEqualTo(playerRect.bottom));
      expect(t.takeException(), isNull);
      await close(t);

      // Standalone TranscriptPanel (confirmRemove == null) renders inline sheet.
      final pos = ValueNotifier<double>(0);
      addTearDown(pos.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(
              child: TranscriptPanel(
                services: s,
                videoId: _id,
                position: pos,
                onSeek: (_) {},
              ),
            ),
          ),
        ),
      );
      await reveal(t, find.byKey(const Key('transcript-remove')));
      await t.tap(find.byKey(const Key('transcript-remove')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('transcript-remove-sheet')), findsOneWidget);
      await reveal(t, find.byKey(const Key('transcript-remove-confirm')));
      await t.tap(find.byKey(const Key('transcript-remove-confirm')));
      await t.pumpAndSettle();
      expect(TranscriptStore(store).read(_id), isNull);
      expect(find.byKey(const Key('transcript-empty')), findsOneWidget);
      await close(t);
    },
  );

  testWidgets(
    'no overflow at 390x844 and 320x568 with 2x text across none, failed, add, loaded, and remove states',
    (t) async {
      for (final cfg in const [
        (size: Size(390, 844), scale: 1.0),
        (size: Size(320, 568), scale: 2.0),
      ]) {
        t.platformDispatcher.textScaleFactorTestValue = cfg.scale;
        final provider = _Provider();
        await open(t, provider: provider, auto: true, size: cfg.size);
        // none
        expect(find.byKey(const Key('transcript-empty')), findsOneWidget);
        expect(t.takeException(), isNull);

        // failed
        await reveal(t, find.byKey(const Key('transcript-generate')));
        await t.tap(find.byKey(const Key('transcript-generate')));
        await t.pump();
        provider.pending!.completeError(Exception('offline'));
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('transcript-generate-error')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('transcript-add')), findsOneWidget);
        expect(t.takeException(), isNull);

        // add
        await reveal(t, find.byKey(const Key('transcript-add')));
        await t.tap(find.byKey(const Key('transcript-add')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('transcript-text')), findsOneWidget);
        expect(t.takeException(), isNull);

        // loaded
        await t.enterText(find.byKey(const Key('transcript-text')), _srt);
        await reveal(t, find.byKey(const Key('transcript-save')));
        await t.tap(find.byKey(const Key('transcript-save')));
        await t.pumpAndSettle();
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(find.byKey(const Key('transcript-add')), findsOneWidget);
        expect(find.byKey(const Key('transcript-remove')), findsOneWidget);
        expect(t.takeException(), isNull);

        // remove
        await reveal(t, find.byKey(const Key('transcript-remove')));
        await t.tap(find.byKey(const Key('transcript-remove')));
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('transcript-remove-sheet')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);

        // confirm remove to reset store for next iteration
        await t.tap(find.byKey(const Key('transcript-remove-confirm')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await close(t);
      }
      t.platformDispatcher.clearTextScaleFactorTestValue();
    },
  );

  testWidgets('Load file only with a picker, and it saves the file text', (
    t,
  ) async {
    await open(t);
    await t.tap(find.byKey(const Key('transcript-add')));
    await t.pump();
    expect(find.byKey(const Key('transcript-file')), findsNothing);
    await close(t);

    final picker = FakeImportFilePicker([
      PickedImportFile(
        name: 'a.srt',
        bytes: Uint8List.fromList(utf8.encode(_srt)),
      ),
    ]);
    await open(t, services: _withPicker(build(), picker));
    await reveal(t, find.byKey(const Key('transcript-add')));
    await t.tap(find.byKey(const Key('transcript-add')));
    await t.pump();
    await t.pumpAndSettle();
    await reveal(t, find.byKey(const Key('transcript-file')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('transcript-file')));
    await t.pump();
    await t.pump();
    expect(picker.asked.single, ['srt', 'vtt']);
    expect(store.values['transcript.$_id'], _srt);
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    await close(t);
  });

  testWidgets('auto switch on but no provider: no button', (t) async {
    await open(t, auto: true);
    expect(find.byKey(const Key('transcript-generate')), findsNothing);
    await close(t);
  });

  testWidgets('provider given but switch off: no button', (t) async {
    await open(t, provider: _Provider());
    expect(find.byKey(const Key('transcript-generate')), findsNothing);
    await close(t);
  });

  testWidgets('generate: loading, then cues; saved for next time', (t) async {
    final provider = _Provider();
    await open(t, provider: provider, auto: true);
    await reveal(t, find.byKey(const Key('transcript-generate')));
    await t.tap(find.byKey(const Key('transcript-generate')));
    await t.pump();
    expect(
      find.byKey(const Key('transcript-generate-loading')),
      findsOneWidget,
    );
    expect(provider.calls, [_id]);
    provider.pending!.complete(_srt);
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    expect(find.byKey(const Key('transcript-generate')), findsNothing);
    expect(store.values['transcript.$_id'], _srt);
    await close(t);
  });

  testWidgets('generate: an error offers a retry that can succeed', (t) async {
    final provider = _Provider();
    await open(t, provider: provider, auto: true);
    await reveal(t, find.byKey(const Key('transcript-generate')));
    await t.tap(find.byKey(const Key('transcript-generate')));
    await t.pump();
    provider.pending!.completeError(Exception('offline'));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('transcript-generate-error')), findsOneWidget);
    await reveal(t, find.byKey(const Key('transcript-generate-retry')));
    await t.tap(find.byKey(const Key('transcript-generate-retry')));
    await t.pump();
    expect(provider.calls, hasLength(2));
    provider.pending!.complete(_srt);
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('transcript-list')), findsOneWidget);
    await close(t);
  });

  testWidgets('generate: text with no cues is an error too', (t) async {
    final provider = _Provider();
    await open(t, provider: provider, auto: true);
    await reveal(t, find.byKey(const Key('transcript-generate')));
    await t.tap(find.byKey(const Key('transcript-generate')));
    await t.pump();
    provider.pending!.complete('nothing here');
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('transcript-generate-retry')), findsOneWidget);
    expect(store.values.containsKey('transcript.$_id'), isFalse);
    await close(t);
  });

  testWidgets(
    'the panel is below the player and nothing overflows at 390x844',
    (t) async {
      await seed();
      await open(t);
      final player = t.getRect(find.byKey(const Key('video-player')));
      final panel = t.getRect(find.byKey(const Key('transcript-panel')));
      expect(player.bottom, lessThanOrEqualTo(panel.top));
      expect(player.width, greaterThanOrEqualTo(200));
      expect(player.height, greaterThanOrEqualTo(200));
      expect(
        find.descendant(
          of: find.byKey(const Key('video-player')),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      expect(t.takeException(), isNull);
      await close(t);
    },
  );

  group('keeping a word', () {
    const otherLines = ['La casa es grande', 'Hola'];
    final keep = find.byKey(const Key('transcript-card-keep'));
    final kept = find.byKey(const Key('transcript-card-kept'));
    const corre = 'transcript-word-1-2';

    Future<void> tapWord(WidgetTester t, String key) async {
      await reveal(t, find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await t.pumpAndSettle();
    }

    String? keptText(WidgetTester t) => t
        .widget<Text>(find.descendant(of: kept, matching: find.byType(Text)))
        .data;

    String? cardMeaning(WidgetTester t) =>
        t.widget<Text>(find.byKey(const Key('transcript-card-meaning'))).data;

    final field = find.byKey(const Key('transcript-card-meaning-field'));
    final note = find.byKey(const Key('transcript-card-need-meaning'));

    TextField fieldOf(WidgetTester t) => t.widget<TextField>(field);

    bool focused(WidgetTester t) => fieldOf(t).focusNode!.hasFocus;

    Future<void> tapKeep(WidgetTester t) async {
      await reveal(t, keep);
      await t.tap(keep);
      await t.pumpAndSettle();
    }

    /// Asks for the field, types [meaning] into it and keeps the word.
    Future<void> keepWithMeaning(WidgetTester t, String meaning) async {
      await tapKeep(t);
      await t.enterText(field, meaning);
      await t.pump();
      await tapKeep(t);
    }

    testWidgets('the card keeps the word with its one line', (t) async {
      await seed();
      await open(t);
      expect(colorOf(t, corre), NocheColors.dimLine);
      await tapWord(t, corre);
      expect(colorOf(t, corre), NocheColors.lessonGround);
      expect(find.byKey(const Key('transcript-card-status')), findsNothing);
      expect(
        find.descendant(of: keep, matching: find.text(VideoWording.keepWord)),
        findsOneWidget,
      );
      expect(kept, findsNothing);
      await keepWithMeaning(t, 'runs');
      expect(keep, findsNothing);
      expect(keptText(t), VideoWording.inRepasoToday);
      final added = progress.addedWords.single;
      expect(added.word, 'corre');
      expect(added.meaning, 'runs');
      expect(added.sentence, 'El perro corre');
      expect(added.source, AddedWordSource.video);
      final saved = jsonEncode(progress.raw);
      expect(saved, contains('El perro corre'));
      for (final line in otherLines) {
        expect(saved, isNot(contains(line)));
      }
      expect(colorOf(t, corre), NocheColors.lessonGround);
      expect(find.byKey(const Key('transcript-card-status')), findsNothing);
      expect(
        t.getSemantics(kept),
        matchesSemantics(label: VideoWording.inRepasoToday, isLiveRegion: true),
      );
      await close(t);
    });

    testWidgets('it stays kept when the card and the screen open again', (
      t,
    ) async {
      await seed();
      await open(t);
      await tapWord(t, corre);
      expect(cardMeaning(t), VideoWording.noMeaning);
      await keepWithMeaning(t, 'runs');
      expect(cardMeaning(t), 'runs');
      await reveal(t, find.byKey(const Key('transcript-card-close')));
      await t.tap(find.byKey(const Key('transcript-card-close')));
      await t.pump();
      await tapWord(t, corre);
      expect(keep, findsNothing);
      expect(field, findsNothing);
      expect(cardMeaning(t), 'runs');
      expect(keptText(t), VideoWording.inRepasoToday);
      await close(t);

      await open(t);
      await tapWord(t, corre);
      expect(keep, findsNothing);
      expect(cardMeaning(t), 'runs');
      expect(keptText(t), VideoWording.inRepasoToday);
      expect(progress.addedWords, hasLength(1));
      await close(t);
    });

    testWidgets('two quick taps keep it once', (t) async {
      await seed();
      await open(t);
      await tapWord(t, corre);
      await tapKeep(t);
      await t.enterText(field, 'runs');
      await t.pump();
      await reveal(t, keep);
      final saves = progress.saves;
      await t.tap(keep);
      await t.tap(keep);
      await t.pumpAndSettle();
      expect(progress.addedWords, hasLength(1));
      expect(progress.saves, saves + 1);
      expect(field, findsNothing);
      expect(note, findsNothing);
      await close(t);
    });

    testWidgets('the same word in another line is already in Repaso', (
      t,
    ) async {
      await TranscriptStore(store).save(
        _id,
        '1\n00:00:01,000 --> 00:00:03,000\nEl perro corre\n\n'
        '2\n00:00:04,000 --> 00:00:06,000\nCorre mucho\n',
      );
      await open(t);
      await tapWord(t, 'transcript-word-0-2');
      await keepWithMeaning(t, 'runs');
      await tapWord(t, 'transcript-word-1-0');
      expect(keep, findsNothing);
      expect(cardMeaning(t), 'runs');
      expect(keptText(t), VideoWording.inRepasoToday);
      expect(progress.addedWords.single.sentence, 'El perro corre');
      await close(t);
    });

    testWidgets('a word with a meaning is still kept in one tap', (t) async {
      await seed();
      await open(t);
      await tapWord(t, 'transcript-word-0-3');
      expect(cardMeaning(t), 'big');
      await tapKeep(t);
      expect(field, findsNothing);
      expect(progress.addedWords.single.meaning, 'big');
      await close(t);
    });

    testWidgets('the first tap opens the field and saves nothing', (t) async {
      await seed();
      await open(t);
      await tapWord(t, corre);
      expect(field, findsNothing);
      final saves = progress.saves;
      await tapKeep(t);
      expect(progress.saves, saves);
      expect(progress.addedWords, isEmpty);
      expect(note, findsNothing);
      expect(focused(t), isTrue);
      expect(t.testTextInput.isVisible, isTrue);
      final w = fieldOf(t);
      expect(w.decoration!.labelText, VideoWording.meaningLabel);
      expect(w.decoration!.hintText, VideoWording.meaningHint);
      expect(w.textInputAction, TextInputAction.done);
      expect(w.textCapitalization, TextCapitalization.none);
      expect(w.maxLines, 1);
      expect(cardMeaning(t), VideoWording.noMeaning);
      expect(t.getRect(field).bottom, lessThanOrEqualTo(t.getRect(keep).top));
      await close(t);
    });

    testWidgets('a blank meaning saves nothing and says one is needed', (
      t,
    ) async {
      await seed();
      await open(t);
      await tapWord(t, corre);
      await tapKeep(t);
      final saves = progress.saves;

      Future<void> refused() async {
        expect(progress.saves, saves);
        expect(progress.addedWords, isEmpty);
        expect(
          find.descendant(
            of: note,
            matching: find.text(VideoWording.needMeaning),
          ),
          findsOneWidget,
        );
        expect(
          t.getSemantics(note),
          matchesSemantics(label: VideoWording.needMeaning, isLiveRegion: true),
        );
        expect(focused(t), isTrue);
        expect(
          t.getRect(note).top,
          greaterThanOrEqualTo(t.getRect(field).bottom),
        );
      }

      await tapKeep(t);
      await refused();
      await t.enterText(field, '   ');
      await t.pump();
      expect(note, findsNothing, reason: 'typing clears the note');
      await tapKeep(t);
      await refused();
      await t.enterText(field, ' ');
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await refused();
      await close(t);
    });

    testWidgets('a typed meaning is saved trimmed with the one line', (
      t,
    ) async {
      await seed();
      await open(t);
      await tapWord(t, corre);
      await keepWithMeaning(t, '  to run  ');
      final added = progress.addedWords.single;
      expect(added.meaning, 'to run');
      expect(added.sentence, 'El perro corre');
      final saved = jsonEncode(progress.raw);
      for (final line in otherLines) {
        expect(saved, isNot(contains(line)));
      }
      expect(field, findsNothing);
      expect(t.testTextInput.isVisible, isFalse);
      expect(cardMeaning(t), 'to run');
      await close(t);
    });

    testWidgets('Done on the keyboard keeps the word', (t) async {
      await seed();
      await open(t);
      await tapWord(t, corre);
      await tapKeep(t);
      await t.enterText(field, 'runs');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(progress.addedWords.single.meaning, 'runs');
      expect(field, findsNothing);
      expect(t.testTextInput.isVisible, isFalse);
      expect(keptText(t), VideoWording.inRepasoToday);
      await close(t);
    });

    testWidgets('typing survives playback moving to another line', (t) async {
      await seed();
      final p = await open(t);
      await tapWord(t, corre);
      await tapKeep(t);
      await t.enterText(field, 'ru');
      for (final at in [2.0, 5.0, 8.0]) {
        p.at = at;
        p.report(const VideoPlayback(state: VideoPlayState.playing));
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        await t.pump(const Duration(milliseconds: 600));
        expect(fieldOf(t).controller!.text, 'ru', reason: 'at $at');
        expect(focused(t), isTrue, reason: 'at $at');
      }
      expect(
        t.widget<Container>(find.byKey(const Key('transcript-line-2'))).color,
        NocheColors.litSentence,
        reason: 'playback did move',
      );
      p.report(const VideoPlayback(state: VideoPlayState.paused));
      await close(t);
    });

    testWidgets(
      'another word, closing or removing the track clears the field',
      (t) async {
        await seed();
        await open(t);

        /// Opens the field for "corre", types in it and brings up the note.
        Future<void> typeAndBlank() async {
          await tapWord(t, corre);
          expect(field, findsNothing);
          await tapKeep(t);
          expect(fieldOf(t).controller!.text, isEmpty);
          expect(note, findsNothing);
          await tapKeep(t);
          expect(note, findsOneWidget);
          await t.enterText(field, '  ');
          await t.pump();
        }

        await typeAndBlank();
        await t.enterText(field, 'half typed');
        await tapWord(t, 'transcript-word-2-0');
        expect(field, findsNothing);
        expect(note, findsNothing);

        await typeAndBlank();
        await tapKeep(t);
        await reveal(t, find.byKey(const Key('transcript-card-close')));
        await t.tap(find.byKey(const Key('transcript-card-close')));
        await t.pumpAndSettle();
        expect(field, findsNothing);

        await typeAndBlank();
        await t.enterText(field, 'half typed');
        await reveal(t, find.byKey(const Key('transcript-remove')));
        await t.tap(find.byKey(const Key('transcript-remove')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('transcript-remove-confirm')));
        await t.pumpAndSettle();
        expect(field, findsNothing);
        expect(find.byKey(const Key('transcript-card')), findsNothing);
        await pasteAndSave(t, _srt);
        await t.pumpAndSettle();
        await typeAndBlank();
        expect(progress.addedWords, isEmpty);
        await close(t);
      },
    );

    // A real phone reports no bottom padding while the keyboard is up; the
    // other case checks that a bottom inset reported twice is counted once.
    for (final stillPadded in [true, false]) {
      testWidgets('the field and button stay above the keyboard'
          '${stillPadded ? ' with the bottom padding still reported' : ''}', (
        t,
      ) async {
        t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
        t.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
        await seed();
        await open(t);
        final page = find.byType(CustomScrollView);
        final player = find.byKey(const Key('video-player'));
        final playerSize = t.getSize(player);
        await tapWord(t, corre);
        await t.tap(keep);
        await t.pumpAndSettle();

        t.view.viewInsets = const FakeViewPadding(bottom: 336);
        if (!stillPadded) {
          t.view.padding = const FakeViewPadding(top: 47);
        }
        await t.pumpAndSettle();

        const keyboardTop = 844.0 - 336;
        expect(t.getRect(page).bottom, keyboardTop);
        expect(t.getSize(player), playerSize);
        for (final f in [field, keep]) {
          final r = t.getRect(f);
          expect(r.top, greaterThanOrEqualTo(t.getRect(page).top));
          expect(r.bottom, lessThanOrEqualTo(keyboardTop));
          expect(f.hitTestable(), findsOneWidget);
        }
        expect(focused(t), isTrue);

        // The note appears: the whole card is still above the keyboard.
        await t.tap(keep);
        await t.pumpAndSettle();
        final card = t.getRect(find.byKey(const Key('transcript-card')));
        expect(card.bottom, lessThanOrEqualTo(keyboardTop));
        expect(note.hitTestable(), findsOneWidget);
        expect(keep.hitTestable(), findsOneWidget);
        await close(t);
      });
    }

    testWidgets('large text: the taller button clears the keyboard too', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await seed();
      await open(t, size: const Size(320, 568));
      await tapWord(t, corre);
      await t.tap(keep);
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpAndSettle();
      const keyboardTop = 568.0 - 260;
      expect(t.getSize(keep).height, greaterThan(48));
      expect(t.getRect(field).top, greaterThanOrEqualTo(0));
      expect(t.getRect(keep).bottom, lessThanOrEqualTo(keyboardTop));
      expect(t.takeException(), isNull);
      await close(t);
    });

    for (final scenario in const [
      (size: Size(390, 844), inset: false, label: 'at 390x844'),
      (
        size: Size(390, 844),
        inset: true,
        label: 'at 390x844 with the phone\'s insets',
      ),
      (size: Size(390, 720), inset: false, label: 'below the fold at 390x720'),
    ]) {
      testWidgets('the whole button comes into view ${scenario.label}', (
        t,
      ) async {
        if (scenario.inset) {
          t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
          t.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
        }
        await seed();
        await open(t, size: scenario.size);
        final page = find.byType(CustomScrollView);
        double scrolled() => t
            .state<ScrollableState>(
              find
                  .descendant(of: page, matching: find.byType(Scrollable))
                  .first,
            )
            .position
            .pixels;
        expect(scrolled(), 0);
        await t.tap(find.byKey(const Key('transcript-word-0-3')));
        await t.pumpAndSettle();
        final viewport = t.getRect(page);
        expect(viewport.top, scenario.inset ? 47 : 0);
        expect(viewport.bottom, scenario.inset ? 810 : scenario.size.height);
        final button = t.getRect(keep);
        expect(button.top, greaterThanOrEqualTo(viewport.top));
        expect(button.bottom, lessThanOrEqualTo(viewport.bottom));
        expect(button.height, 48);
        expect(keep.hitTestable(), findsOneWidget);
        final card = t.getRect(find.byKey(const Key('transcript-card')));
        expect(card.top, greaterThanOrEqualTo(viewport.top));
        expect(card.bottom, lessThanOrEqualTo(viewport.bottom));
        if (scenario.size.height < 844) {
          expect(card.bottom, moreOrLessEquals(viewport.bottom));
          expect(
            scrolled(),
            greaterThan(0),
            reason: 'it opened below the fold',
          );
        }
        // 16 inside the card's 1 point border, on both sides.
        expect(button.left - card.left, 17);
        expect(card.right - button.right, 17);
        await close(t);
      });
    }

    testWidgets('nothing overflows at 320x568 with text twice as large', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await seed();
      await open(t, size: const Size(320, 568));
      await tapWord(t, corre);
      expect(t.takeException(), isNull);
      expect(t.getSize(keep).height, greaterThanOrEqualTo(48));
      await tapKeep(t);
      expect(field, findsOneWidget);
      expect(t.takeException(), isNull);
      await tapKeep(t);
      expect(note, findsOneWidget);
      expect(t.takeException(), isNull);
      await t.enterText(field, 'runs');
      await t.pump();
      await tapKeep(t);
      expect(t.takeException(), isNull);
      expect(t.getSize(kept).height, greaterThanOrEqualTo(48));
      await close(t);
    });
  });

  group('the playlist kill switch', () {
    Playlist list({bool enabled = true}) => Playlist(
      id: 'pl',
      title: 'Course',
      creator: 'c',
      language: 'es',
      cefrLevel: 'A1',
      accent: 'x',
      licenseStatus: LicenseStatus.ccBy,
      creatorContact: 'c@example.test',
      attribution: 'a',
      enabled: enabled,
      items: const [
        VideoItem(
          videoId: _id,
          title: 'One',
          minutes: 3,
          transcriptAsset: 'assets/fake.srt',
        ),
      ],
    );

    Future<String?> load(String path) async =>
        path == 'assets/fake.srt' ? _srt : null;

    testWidgets('an enabled playlist gives its transcript with no buttons', (
      t,
    ) async {
      await open(
        t,
        playlistId: 'pl',
        playlists: [list()],
        loadAsset: load,
        provider: _Provider(),
        auto: true,
      );
      await t.pump();
      expect(find.byKey(const Key('transcript-list')), findsOneWidget);
      expect(find.byKey(const Key('transcript-generate')), findsNothing);
      expect(find.byKey(const Key('transcript-add')), findsNothing);
      expect(find.byKey(const Key('transcript-remove')), findsNothing);
      expect(find.text(VideoWording.addSubtitles), findsNothing);
      await close(t);
    });

    testWidgets('a removed playlist gives none', (t) async {
      await open(
        t,
        playlistId: 'pl',
        playlists: [list(enabled: false)],
        loadAsset: load,
      );
      await t.pump();
      expect(find.byKey(const Key('transcript-list')), findsNothing);
      await close(t);
    });

    testWidgets(
      'the learner\'s own track shows even when the playlist is removed',
      (t) async {
        await seed();
        await open(
          t,
          playlistId: 'pl',
          playlists: [list(enabled: false)],
          loadAsset: load,
        );
        await t.pump();
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        await close(t);
      },
    );
    testWidgets(
      'a known playlist video opened without playlistId still loads its bundled transcript and obeys kill switches',
      (t) async {
        final pending = Playlist(
          id: 'pl',
          title: 'Course',
          creator: 'c',
          language: 'es',
          cefrLevel: 'A1',
          accent: 'x',
          licenseStatus: LicenseStatus.personalUsePendingPermission,
          creatorContact: 'c@example.test',
          attribution: 'a',
          enabled: true,
          items: const [
            VideoItem(
              videoId: _id,
              title: 'One',
              minutes: 3,
              transcriptAsset: 'assets/fake.srt',
            ),
          ],
        );

        await open(
          t,
          playlists: [pending],
          personalUseTranscripts: true,
          loadAsset: load,
        );
        await t.pump();
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        await close(t);

        await open(
          t,
          playlists: [pending],
          enablePending: false,
          personalUseTranscripts: true,
          loadAsset: load,
        );
        await t.pump();
        expect(find.byKey(const Key('transcript-list')), findsNothing);
        await close(t);
      },
    );

    testWidgets(
      'personalUsePendingPermission bundled transcript is gated by personalUseTranscripts while ccBy, licensed, and learner tracks stay active',
      (t) async {
        Playlist playlistWithStatus(LicenseStatus status) => Playlist(
          id: 'pl-${status.name}',
          title: 'Course',
          creator: 'c',
          language: 'es',
          cefrLevel: 'A1',
          accent: 'x',
          licenseStatus: status,
          creatorContact: 'c@example.test',
          attribution: 'a',
          enabled: true,
          items: const [
            VideoItem(
              videoId: _id,
              title: 'One',
              minutes: 3,
              transcriptAsset: 'assets/fake.srt',
            ),
          ],
        );

        final pending = playlistWithStatus(
          LicenseStatus.personalUsePendingPermission,
        );
        final ccBy = playlistWithStatus(LicenseStatus.ccBy);
        final licensed = playlistWithStatus(LicenseStatus.licensed);

        // personalUseTranscripts: false blocks both playlistId and direct open.
        for (final pid in [pending.id, null]) {
          final loadedPaths = <String>[];
          await open(
            t,
            playlistId: pid,
            playlists: [pending],
            personalUseTranscripts: false,
            loadAsset: (path) async {
              loadedPaths.add(path);
              return load(path);
            },
          );
          await t.pump();
          expect(loadedPaths, isEmpty);
          expect(find.byKey(const Key('transcript-list')), findsNothing);
          expect(find.byKey(const Key('transcript-empty')), findsOneWidget);
          await close(t);
        }

        // Learner-imported track still displays when personalUseTranscripts is false.
        await seed();
        final learnerLoaded = <String>[];
        await open(
          t,
          playlistId: pending.id,
          playlists: [pending],
          personalUseTranscripts: false,
          loadAsset: (path) async {
            learnerLoaded.add(path);
            return load(path);
          },
        );
        await t.pump();
        expect(learnerLoaded, isEmpty);
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        await close(t);
        await TranscriptStore(store).remove(_id);

        // personalUseTranscripts: true loads pending (with and without playlistId),
        // and enablePending: false still blocks it.
        for (final pid in [pending.id, null]) {
          final loadedPaths = <String>[];
          await open(
            t,
            playlistId: pid,
            playlists: [pending],
            personalUseTranscripts: true,
            loadAsset: (path) async {
              loadedPaths.add(path);
              return load(path);
            },
          );
          await t.pump();
          expect(loadedPaths, ['assets/fake.srt']);
          expect(find.byKey(const Key('transcript-list')), findsOneWidget);
          await close(t);
        }

        final blockedLoads = <String>[];
        await open(
          t,
          playlistId: pending.id,
          playlists: [pending],
          enablePending: false,
          personalUseTranscripts: true,
          loadAsset: (path) async {
            blockedLoads.add(path);
            return load(path);
          },
        );
        await t.pump();
        expect(blockedLoads, isEmpty);
        expect(find.byKey(const Key('transcript-list')), findsNothing);
        await close(t);

        // ccBy and licensed playlists still load when personalUseTranscripts is false.
        for (final allowed in [ccBy, licensed]) {
          final loadedPaths = <String>[];
          await open(
            t,
            playlistId: allowed.id,
            playlists: [allowed],
            personalUseTranscripts: false,
            loadAsset: (path) async {
              loadedPaths.add(path);
              return load(path);
            },
          );
          await t.pump();
          expect(loadedPaths, ['assets/fake.srt']);
          expect(find.byKey(const Key('transcript-list')), findsOneWidget);
          await close(t);
        }

        // Default VideoScreen (without overriding personalUseTranscripts) obeys
        // kPersonalUseTranscripts.
        if (!_hasPersonalDefine) {
          expect(kPersonalUseTranscripts, isFalse);
        }
        final defaultLoads = <String>[];
        await open(
          t,
          playlistId: pending.id,
          playlists: [pending],
          loadAsset: (path) async {
            defaultLoads.add(path);
            return load(path);
          },
        );
        await t.pump();
        expect(
          defaultLoads,
          kPersonalUseTranscripts ? ['assets/fake.srt'] : isEmpty,
        );
        expect(
          find.byKey(const Key('transcript-list')),
          kPersonalUseTranscripts ? findsOneWidget : findsNothing,
        );
        await close(t);
      },
    );

    testWidgets(
      'autoFetch calls provider automatically when no saved or bundled track exists, and skips when bundled cues load',
      (t) async {
        final skipped = _Provider();
        await open(
          t,
          playlistId: 'pl',
          playlists: [list()],
          loadAsset: load,
          provider: skipped,
          auto: true,
          autoFetch: true,
        );
        await t.pump();
        await t.pump();
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(skipped.calls, isEmpty);
        await close(t);

        final fetched = _Provider();
        await open(
          t,
          playlists: const [],
          provider: fetched,
          auto: true,
          autoFetch: true,
        );
        await t.pump();
        expect(fetched.calls, [_id]);
        expect(
          find.byKey(const Key('transcript-generate-loading')),
          findsOneWidget,
        );
        fetched.pending!.complete(_srt);
        await t.pump();
        await t.pump();
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(store.values['transcript.$_id'], _srt);
        await close(t);
      },
    );
  });

  group('ElevenLabsScribeAutoTranscriptProvider integration', () {
    testWidgets(
      'generates Arabic RTL subtitles, passes languageCode ar, and caches across rebuilds',
      (t) async {
        final arabicProgress = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        )..answer('بيت', Skill.ear, ok: true);
        final picker = FakeImportFilePicker([
          PickedImportFile(
            name: 'arabic.mp3',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ]);
        final arabicServices = _withPicker(
          fakeServices(
            clock: clock,
            progress: arabicProgress,
            storage: (space) =>
                space == videoStorageSpace ? store : FakeKeyValueStore(),
            course: FakeCourseCatalog.arabic(),
          ),
          picker,
        );
        final transport = _ScriptedTransport()
          ..outcomes.add(
            const ScribeTranscriptResponse(
              segments: [
                ScribeSegment(
                  text: 'هذا بيت كبير.',
                  startSeconds: 0.0,
                  endSeconds: 2.0,
                ),
              ],
            ),
          );
        final provider = ElevenLabsScribeAutoTranscriptProvider(
          transport: transport,
          store: TranscriptStore(store),
          audioSourceResolver: filePickerAudioSourceResolver(picker),
          wait: (_) async {},
        );

        await open(t, services: arabicServices, provider: provider, auto: true);
        await reveal(t, find.byKey(const Key('transcript-generate')));
        await t.tap(find.byKey(const Key('transcript-generate')));
        await t.pumpAndSettle();

        expect(transport.requests, hasLength(1));
        expect(transport.requests.single.languageCode, 'ar');
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(find.textContaining('بيت'), findsOneWidget);
        await close(t);

        // Rebuilding loads from video storage with 0 extra transport calls.
        await open(t, services: arabicServices, provider: provider, auto: true);
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(find.byKey(const Key('transcript-generate')), findsNothing);
        expect(transport.requests, hasLength(1));
        await close(t);
      },
    );

    testWidgets(
      'transient transport error auto-retries and succeeds in panel',
      (t) async {
        final transport = _ScriptedTransport()
          ..outcomes.addAll([
            const AutoTranscriptException(
              AutoTranscriptErrorKind.transient,
              '503',
            ),
            const ScribeTranscriptResponse(
              segments: [
                ScribeSegment(
                  text: 'Hola casa.',
                  startSeconds: 0,
                  endSeconds: 1,
                ),
              ],
            ),
          ]);
        final provider = ElevenLabsScribeAutoTranscriptProvider(
          transport: transport,
          store: TranscriptStore(store),
          audioSourceResolver: (_) async => LocalAudioFile(
            fileName: 'a.mp3',
            bytes: Uint8List.fromList([1]),
            mimeType: 'audio/mpeg',
          ),
          wait: (_) async {},
        );

        await open(t, provider: provider, auto: true);
        await reveal(t, find.byKey(const Key('transcript-generate')));
        await t.tap(find.byKey(const Key('transcript-generate')));
        await t.pumpAndSettle();

        expect(transport.requests, hasLength(2));
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(
          find.byKey(const Key('transcript-generate-error')),
          findsNothing,
        );
        await close(t);
      },
    );

    testWidgets(
      '\$5 capReached shows cap message and disables generate while paste still works',
      (t) async {
        final transport = _ScriptedTransport()
          ..outcomes.add(
            const AutoTranscriptException(
              AutoTranscriptErrorKind.capReached,
              'cap reached',
              spentUsd: 5.0,
              capUsd: 5.0,
            ),
          );
        final provider = ElevenLabsScribeAutoTranscriptProvider(
          transport: transport,
          store: TranscriptStore(store),
          audioSourceResolver: (_) async => LocalAudioFile(
            fileName: 'a.mp3',
            bytes: Uint8List.fromList([1]),
            mimeType: 'audio/mpeg',
          ),
          wait: (_) async {},
        );

        await open(t, provider: provider, auto: true);
        await reveal(t, find.byKey(const Key('transcript-generate')));
        await t.tap(find.byKey(const Key('transcript-generate')));
        await t.pumpAndSettle();

        expect(
          find.byKey(const Key('transcript-generate-cap')),
          findsOneWidget,
        );
        expect(find.text(VideoWording.generateCapReached), findsOneWidget);
        expect(
          find.byKey(const Key('transcript-generate-cap-button')),
          findsOneWidget,
        );
        // Tapping disabled button does not invoke transport again.
        await t.tap(find.byKey(const Key('transcript-generate-cap-button')));
        await t.pump();
        expect(transport.requests, hasLength(1));

        // Learner can still paste .srt/.vtt subtitles.
        await pasteAndSave(t, _srt);
        expect(find.byKey(const Key('transcript-list')), findsOneWidget);
        expect(find.byKey(const Key('transcript-generate-cap')), findsNothing);
        await close(t);
      },
    );

    testWidgets('cancelled audio picker returns panel cleanly to idle', (
      t,
    ) async {
      final picker = FakeImportFilePicker([null]);
      final provider = ElevenLabsScribeAutoTranscriptProvider(
        transport: _ScriptedTransport(),
        store: TranscriptStore(store),
        audioSourceResolver: filePickerAudioSourceResolver(picker),
      );

      await open(t, provider: provider, auto: true);
      await reveal(t, find.byKey(const Key('transcript-generate')));
      await t.tap(find.byKey(const Key('transcript-generate')));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('transcript-generate')), findsOneWidget);
      expect(find.byKey(const Key('transcript-generate-error')), findsNothing);
      expect(find.byKey(const Key('transcript-generate-cap')), findsNothing);
      await close(t);
    });

    testWidgets(
      'clean kill-switch disable hides button or returns cleanly to idle',
      (t) async {
        final transport = _ScriptedTransport();
        final disabledProvider = ElevenLabsScribeAutoTranscriptProvider(
          transport: transport,
          store: TranscriptStore(store),
          audioSourceResolver: (_) async => null,
          enabled: false,
        );

        await open(t, provider: disabledProvider, auto: false);
        expect(find.byKey(const Key('transcript-generate')), findsNothing);
        await close(t);

        await open(t, provider: disabledProvider, auto: true);
        await reveal(t, find.byKey(const Key('transcript-generate')));
        await t.tap(find.byKey(const Key('transcript-generate')));
        await t.pumpAndSettle();

        expect(find.byKey(const Key('transcript-generate')), findsOneWidget);
        expect(
          find.byKey(const Key('transcript-generate-error')),
          findsNothing,
        );
        expect(transport.requests, isEmpty);
        await close(t);
      },
    );
  });
}
