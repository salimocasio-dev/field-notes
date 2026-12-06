import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/video_shelf.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show Rig, TestCourse, settle;

const List<Size> _viewports = [Size(390, 844), Size(412, 915)];

const List<int> _transparentPng = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];

class _FakeYouTubeHttpClient implements HttpClient {
  _FakeYouTubeHttpClient(this.requestedUrls);

  final List<Uri> requestedUrls;

  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requestedUrls.add(url);
    return _FakeHttpClientRequest(url);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => getUrl(url);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this.uri);

  @override
  final Uri uri;

  final HttpHeaders _headers = _FakeHttpHeaders();

  @override
  HttpHeaders get headers => _headers;

  @override
  Future<HttpClientResponse> close() async {
    if (uri.host == 'i.ytimg.com') {
      return _FakeHttpClientResponse(200, _transparentPng);
    }
    return _FakeHttpClientResponse(404, const <int>[]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse(this.statusCode, this._bytes);

  @override
  final int statusCode;

  final List<int> _bytes;
  final HttpHeaders _headers = _FakeHttpHeaders();

  @override
  int get contentLength => _bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  HttpHeaders get headers => _headers;

  @override
  String get reasonPhrase => statusCode == 200 ? 'OK' : 'Not Found';

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _RtlCatalog extends TestCourse implements LanguageCatalog {
  _RtlCatalog({required this.language});

  @override
  final Language language;
}

Language _arabicLanguage() => Language(
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-SA',
  direction: LanguageDirection.rtl,
  script: 'Arab',
  partnerName: 'Karim',
  callAgentId: 'agent_test_ar',
  micWords: const {
    'ready': 'تحدث',
    'listening': 'أستمع',
    'thinking': 'لحظة',
    'theySpeak': 'استمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
  tabNames: const {
    'library': 'المكتبة',
    'words': 'الكلمات',
    'map': 'الخريطة',
    'speak': 'تحدث',
    'me': 'أنا',
  },
);

class _LevelOnlyProgress extends FakeProgressStore {
  _LevelOnlyProgress(this._customLevelResult);

  final Map<String, dynamic>? _customLevelResult;

  @override
  Map<String, dynamic>? get levelResult => _customLevelResult;
}

StoryGenerator _simpleGenerator() => StoryGenerator([
  (
    title: 'La casa',
    beats: [
      ['La casa es azul.'],
    ],
  ),
]);

Future<void> _pumpHome(
  WidgetTester tester, {
  required Services services,
  Size size = const Size(390, 844),
  LibraryVideoShelfData? videoShelf,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ReadingHome(
        services: services,
        generator: _simpleGenerator(),
        videoShelf: videoShelf,
      ),
    ),
  );
  await settle(tester);
}

void main() {
  setUp(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  group('video_shelf.dart unit tests', () {
    test('youTubeThumbnailUrl builds mqdefault URL for valid ids only', () {
      expect(
        youTubeThumbnailUrl('LtCorVH5ukU'),
        'https://i.ytimg.com/vi/LtCorVH5ukU/mqdefault.jpg',
      );
      expect(youTubeThumbnailUrl(null), isNull);
      expect(youTubeThumbnailUrl(''), isNull);
      expect(youTubeThumbnailUrl('too-short'), isNull);
      expect(youTubeThumbnailUrl('bad/id/12345'), isNull);
    });

    test('LibraryVideoCard computes minutes, progressFraction, and route', () {
      const watchedVideo = LibraryVideoCard(
        id: 'dQw4w9WgXcQ',
        kind: LibraryVideoKind.video,
        title: 'Arroz con habichuelas, paso a paso',
        thumbnailVideoId: 'dQw4w9WgXcQ',
        openVideoId: 'dQw4w9WgXcQ',
        durationSeconds: 552,
        watchedSeconds: 184,
      );
      expect(
        watchedVideo.thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
      );
      expect(watchedVideo.effectiveTotalMinutes, 9);
      expect(watchedVideo.effectiveWatchedMinutes, 3);
      expect(watchedVideo.progressFraction, closeTo(184 / 552, 0.0001));
      expect(watchedVideo.route, const VideoRoute('dQw4w9WgXcQ'));

      const playlistWithVideo = LibraryVideoCard(
        id: 'spanish-playground-buena-gente',
        kind: LibraryVideoKind.playlist,
        title: 'Buena Gente, season 1',
        thumbnailVideoId: 'LtCorVH5ukU',
        openVideoId: 'LtCorVH5ukU',
        playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        videoCount: 9,
        watchedCount: 3,
      );
      expect(playlistWithVideo.progressFraction, isNull);
      expect(
        playlistWithVideo.route,
        const VideoRoute(
          'LtCorVH5ukU',
          playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        ),
      );

      const playlistWithoutVideo = LibraryVideoCard(
        id: 'videoele-a1',
        kind: LibraryVideoKind.playlist,
        title: 'VideoEle A1',
        cefrLevel: 'A1',
        accent: 'Spain',
        suggested: true,
      );
      expect(playlistWithoutVideo.thumbnailUrl, isNull);
      expect(playlistWithoutVideo.route, const VideosRoute());
    });

    test('LibraryWording video formatters produce expected strings', () {
      expect(
        LibraryWording.videoMeta(watchedMinutes: 3, totalMinutes: 9),
        'YouTube · 3 of 9 min',
      );
      expect(LibraryWording.videoMeta(totalMinutes: 7), 'YouTube · 7 min');
      expect(LibraryWording.videoMeta(), 'YouTube');

      expect(
        LibraryWording.savedPlaylistMeta(watchedCount: 3, videoCount: 9),
        'Playlist · 3 of 9',
      );
      expect(
        LibraryWording.savedPlaylistMeta(videoCount: 1),
        'Playlist · 1 video',
      );
      expect(
        LibraryWording.savedPlaylistMeta(videoCount: 9),
        'Playlist · 9 videos',
      );
      expect(LibraryWording.savedPlaylistMeta(), 'Playlist');

      expect(
        LibraryWording.suggestedPlaylistMeta(cefrLevel: 'A1', accent: 'Mexico'),
        'Playlist · Level A1 · Mexico',
      );
      expect(LibraryWording.suggestedPlaylistMeta(), 'Playlist');

      expect(LibraryWording.videoDurationBadge(durationSeconds: 552), '9:12');
      expect(LibraryWording.videoDurationBadge(durationSeconds: 400), '6:40');
      expect(
        LibraryWording.videoDurationBadge(durationSeconds: 3665),
        '1:01:05',
      );
      expect(LibraryWording.videoDurationBadge(totalMinutes: 7), '7 min');
      expect(LibraryWording.videoDurationBadge(), '');
    });

    test('loadLibraryVideoShelf parses saved JSON, sorts newest-first stably, enriches catalog entries, and recovers on malformed JSON', () async {
      final rig = Rig();
      await rig.services
          .storage(libraryVideoStorageSpace)
          .write(
            libraryVideoSavedKey,
            jsonEncode([
              {'kind': 'video', 'id': 'LtCorVH5ukU', 'savedAt': 10},
              {
                'kind': 'playlist',
                'id': 'spanish-playground-buena-gente',
                'savedAt': 20,
              },
              {'kind': 'video', 'id': 'lTDFYd8OhS8', 'savedAt': 20},
              {'kind': 'video', 'id': 'invalid-short', 'savedAt': 30},
            ]),
          );

      final data = loadLibraryVideoShelf(rig.services);
      expect(data.hasSaved, isTrue);
      expect(data.cards.map((c) => c.id).toList(), [
        'invalid-short',
        'spanish-playground-buena-gente',
        'lTDFYd8OhS8',
        'LtCorVH5ukU',
      ]);

      // Fallback title for unknown video id.
      expect(data.cards[0].title, LibraryWording.savedVideoFallbackTitle);
      expect(data.cards[0].route, const VideosRoute());

      // Catalog enrichment for Buena Gente playlist and episodes.
      expect(data.cards[1].title, 'Buena Gente, season 1');
      expect(data.cards[1].videoCount, 9);
      expect(data.cards[1].thumbnailVideoId, 'LtCorVH5ukU');
      expect(
        data.cards[1].route,
        const VideoRoute(
          'LtCorVH5ukU',
          playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        ),
      );

      expect(
        data.cards[2].title,
        'Learn Spanish Video Series Buena Gente S1 E2',
      );
      expect(data.cards[2].effectiveTotalMinutes, 7);
      expect(data.cards[2].route, const VideoRoute('lTDFYd8OhS8'));

      // Malformed JSON falls back safely to suggestions.
      await rig.services
          .storage(libraryVideoStorageSpace)
          .write(libraryVideoSavedKey, '{not valid json');
      final recovered = loadLibraryVideoShelf(rig.services);
      expect(recovered.hasSaved, isFalse);
      expect(recovered.cards, isNotEmpty);
      expect(recovered.cards.first.id, 'spanish-playground-buena-gente');
    });

    test('loadLibraryVideoShelf returns A1, A2, B1-distance, and empty non-Spanish suggestions', () {
      // Default A1 learner.
      final a1Rig = Rig();
      final a1 = loadLibraryVideoShelf(a1Rig.services);
      expect(a1.hasSaved, isFalse);
      expect(a1.cards.every((c) => c.cefrLevel == 'A1'), isTrue);
      expect(a1.cards.map((c) => c.id).toList(), [
        'spanish-playground-buena-gente',
        'videoele-a1',
        'fabulaudit-spanish-course',
        'easy-spanish-a1',
      ]);

      // A2 learner via progress.levelResult['level'] fallback.
      final a2Rig = Rig(progress: _LevelOnlyProgress(const {'level': 'a2'}));
      final a2 = loadLibraryVideoShelf(a2Rig.services);
      expect(a2.hasSaved, isFalse);
      expect(a2.cards.every((c) => c.cefrLevel == 'A2'), isTrue);
      expect(a2.cards.map((c) => c.id).toList(), [
        'spanish-with-kerry-boricua',
        'easy-spanish-a2',
        'slow-dominican-spanish',
      ]);

      // B1 learner: no B1 playlists exist, so A2 (distance 1) precedes A1 (distance 2),
      // with playlists having videoCount > 0 ordered first within each level.
      final b1Rig = Rig(progress: _LevelOnlyProgress(const {'cefr': 'B1'}));
      final b1 = loadLibraryVideoShelf(b1Rig.services);
      expect(b1.hasSaved, isFalse);
      expect(b1.cards.first.id, 'spanish-with-kerry-boricua');
      expect(b1.cards.map((c) => c.cefrLevel).toList(), [
        'A2',
        'A2',
        'A2',
        'A1',
        'A1',
        'A1',
        'A1',
      ]);

      // Non-Spanish (Arabic) course gets no Spanish suggestions.
      final arRig = Rig(course: _RtlCatalog(language: _arabicLanguage()));
      final ar = loadLibraryVideoShelf(arRig.services);
      expect(ar.hasSaved, isFalse);
      expect(ar.cards, isEmpty);
    });
  });

  group('ReadingHome Videos shelf — saved videos and playlists', () {
    testWidgets(
      'renders horizontal thumbnails, duration badge, progress bar, playlist count, max 2 title lines, and routes on tap',
      (tester) async {
        final requestedUrls = <Uri>[];
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(requestedUrls);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final rig = Rig();
        const watchedId = 'LtCorVH5ukU';
        const unwatchedId = 'lTDFYd8OhS8';
        const playlistKey = 'spanish-playground-buena-gente';
        const playlistYtId = 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U';

        const shelf = LibraryVideoShelfData(
          hasSaved: true,
          cards: [
            LibraryVideoCard(
              id: watchedId,
              kind: LibraryVideoKind.video,
              title: 'Arroz con habichuelas, paso a paso, con un título muy largo que pasa de dos líneas',
              thumbnailVideoId: watchedId,
              openVideoId: watchedId,
              durationSeconds: 552,
              watchedSeconds: 184,
              totalMinutes: 9,
              watchedMinutes: 3,
            ),
            LibraryVideoCard(
              id: playlistKey,
              kind: LibraryVideoKind.playlist,
              title: 'Buena Gente, season 1',
              thumbnailVideoId: watchedId,
              openVideoId: watchedId,
              playlistId: playlistYtId,
              videoCount: 9,
              watchedCount: 3,
            ),
            LibraryVideoCard(
              id: unwatchedId,
              kind: LibraryVideoKind.video,
              title: 'Un día en el Viejo San Juan',
              thumbnailVideoId: unwatchedId,
              openVideoId: unwatchedId,
              durationSeconds: 400,
              totalMinutes: 7,
            ),
          ],
        );

        await _pumpHome(tester, services: rig.services, videoShelf: shelf);

        expect(tester.takeException(), isNull);
        expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
        expect(find.byKey(const Key('library-videos-scroll')), findsOneWidget);
        expect(find.byKey(const Key('library-videos-entry')), findsOneWidget);
        expect(find.text(LibraryWording.allVideos), findsOneWidget);

        // Exact YouTube mqdefault URLs requested and wired on Image.network.
        expect(
          requestedUrls.map((u) => u.toString()),
          containsAll([
            'https://i.ytimg.com/vi/$watchedId/mqdefault.jpg',
            'https://i.ytimg.com/vi/$unwatchedId/mqdefault.jpg',
          ]),
        );

        final watchedThumbFinder = find.byKey(
          const ValueKey('library-video-thumb:$watchedId'),
        );
        expect(watchedThumbFinder, findsOneWidget);
        expect(tester.getSize(watchedThumbFinder), const Size(213, 120));
        final watchedImage = tester.widget<Image>(watchedThumbFinder);
        expect(
          (watchedImage.image as NetworkImage).url,
          'https://i.ytimg.com/vi/$watchedId/mqdefault.jpg',
        );

        // No fallback dark cards shown when thumbnails loaded 200 OK.
        expect(
          find.byKey(const ValueKey('library-video-thumb-fallback:$watchedId')),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey('library-video-thumb-fallback:$playlistKey'),
          ),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey('library-video-thumb-fallback:$unwatchedId'),
          ),
          findsNothing,
        );

        // Duration badge '9:12', progress bar ~ 3/9, and meta 'YouTube · 3 of 9 min'.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('library-video-duration:$watchedId')),
            matching: find.text('9:12'),
          ),
          findsOneWidget,
        );
        final progressFinder = find.byKey(
          const ValueKey('library-video-progress:$watchedId'),
        );
        expect(progressFinder, findsOneWidget);
        final fractionBox = tester.widget<FractionallySizedBox>(
          find.descendant(
            of: progressFinder,
            matching: find.byType(FractionallySizedBox),
          ),
        );
        expect(fractionBox.widthFactor, closeTo(3 / 9, 0.01));
        expect(find.text('YouTube · 3 of 9 min'), findsOneWidget);

        // Unwatched video shows 'YouTube · 7 min' and no progress bar.
        expect(find.text('YouTube · 7 min'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('library-video-progress:$unwatchedId')),
          findsNothing,
        );

        // Saved playlist shows '9' count overlay and 'Playlist · 3 of 9'.
        expect(
          find.descendant(
            of: find.byKey(
              const ValueKey('library-video-playlist-count:$playlistKey'),
            ),
            matching: find.text('9'),
          ),
          findsOneWidget,
        );
        expect(find.text('Playlist · 3 of 9'), findsOneWidget);

        // Titles cap at 2 lines.
        final watchedTitle = tester.widget<Text>(
          find.text(shelf.cards.first.title),
        );
        expect(watchedTitle.maxLines, 2);

        // Tap video -> VideoRoute(id).
        final videoCard = find.byKey(
          const ValueKey('library-video:$watchedId'),
        );
        await tester.ensureVisible(videoCard);
        await tester.tap(videoCard);
        await settle(tester);
        expect(rig.nav.routes.last, const VideoRoute(watchedId));

        // Tap saved playlist -> VideoRoute(firstVideoId, playlistId: ...).
        final playlistCard = find.byKey(
          const ValueKey('library-video:$playlistKey'),
        );
        await tester.ensureVisible(playlistCard);
        await tester.tap(playlistCard);
        await settle(tester);
        expect(
          rig.nav.routes.last,
          const VideoRoute(watchedId, playlistId: playlistYtId),
        );

        // Tap 'All videos' -> VideosRoute().
        final allVideos = find.byKey(const Key('library-videos-entry'));
        await tester.ensureVisible(allVideos);
        await tester.tap(allVideos);
        await settle(tester);
        expect(rig.nav.routes.last, const VideosRoute());
      },
    );
  });

  group('ReadingHome Videos shelf — nothing saved suggestions', () {
    testWidgets('shows A1 suggested playlists with prompt and routes on tap', (
      tester,
    ) async {
      debugNetworkImageHttpClientProvider = () =>
          _FakeYouTubeHttpClient(<Uri>[]);
      addTearDown(() => debugNetworkImageHttpClientProvider = null);

      final rig = Rig();
      await _pumpHome(tester, services: rig.services);

      expect(tester.takeException(), isNull);
      expect(find.text(LibraryWording.videosEmptyPrompt), findsOneWidget);
      expect(find.text('Buena Gente, season 1'), findsOneWidget);
      expect(find.text('Playlist · Level A1 · Mexico'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(
            const ValueKey(
              'library-video-playlist-count:spanish-playground-buena-gente',
            ),
          ),
          matching: find.text('9'),
        ),
        findsOneWidget,
      );

      expect(find.text('VideoEle A1'), findsOneWidget);
      expect(find.text('Playlist · Level A1 · Spain'), findsOneWidget);

      final buenaGenteCard = find.byKey(
        const ValueKey('library-video:spanish-playground-buena-gente'),
      );
      await tester.ensureVisible(buenaGenteCard);
      await tester.tap(buenaGenteCard);
      await settle(tester);
      expect(
        rig.nav.routes.last,
        const VideoRoute(
          'LtCorVH5ukU',
          playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
        ),
      );

      final videoEleCard = find.byKey(
        const ValueKey('library-video:videoele-a1'),
      );
      await tester.ensureVisible(videoEleCard);
      await tester.tap(videoEleCard);
      await settle(tester);
      expect(rig.nav.routes.last, const VideosRoute());
    });

    testWidgets(
      'shows A2 suggested playlists for A2 learner and opens VideoRoute on tap',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final rig = Rig(progress: _LevelOnlyProgress(const {'cefr': 'A2'}));
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(find.text(LibraryWording.videosEmptyPrompt), findsOneWidget);
        expect(find.text('Learn Spanish a lo Boricua'), findsOneWidget);
        expect(find.text('Playlist · Level A2 · Puerto Rico'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(
              const ValueKey(
                'library-video-playlist-count:spanish-with-kerry-boricua',
              ),
            ),
            matching: find.text('61'),
          ),
          findsOneWidget,
        );

        final kerryCard = find.byKey(
          const ValueKey('library-video:spanish-with-kerry-boricua'),
        );
        await tester.ensureVisible(kerryCard);
        await tester.tap(kerryCard);
        await settle(tester);
        expect(
          rig.nav.routes.last,
          const VideoRoute(
            'vAqMBNWYvW0',
            playlistId: 'PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO',
          ),
        );
      },
    );
  });

  group('ReadingHome Videos shelf — failed thumbnail fallback', () {
    testWidgets(
      'renders NocheColors.panel fallback card with play mark for video and playlist when HTTP fails',
      (tester) async {
        final rig = Rig();
        const shelf = LibraryVideoShelfData(
          hasSaved: true,
          cards: [
            LibraryVideoCard(
              id: 'LtCorVH5ukU',
              kind: LibraryVideoKind.video,
              title: 'Failing video thumb',
              thumbnailVideoId: 'LtCorVH5ukU',
              openVideoId: 'LtCorVH5ukU',
              durationSeconds: 360,
              totalMinutes: 6,
            ),
            LibraryVideoCard(
              id: 'spanish-playground-buena-gente',
              kind: LibraryVideoKind.playlist,
              title: 'Failing playlist thumb',
              thumbnailVideoId: 'LtCorVH5ukU',
              openVideoId: 'LtCorVH5ukU',
              playlistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
              videoCount: 9,
              watchedCount: 2,
            ),
          ],
        );

        await _pumpHome(tester, services: rig.services, videoShelf: shelf);

        expect(tester.takeException(), isNull);

        for (final id in ['LtCorVH5ukU', 'spanish-playground-buena-gente']) {
          final fallbackFinder = find.byKey(
            ValueKey('library-video-thumb-fallback:$id'),
          );
          expect(fallbackFinder, findsOneWidget);
          expect(
            tester.widget<ColoredBox>(fallbackFinder).color,
            NocheColors.panel,
          );
          expect(
            find.byKey(ValueKey('library-video-play-mark:$id')),
            findsOneWidget,
          );
        }

        expect(find.text('Failing video thumb'), findsOneWidget);
        expect(find.text('YouTube · 6 min'), findsOneWidget);
        expect(find.text('Failing playlist thumb'), findsOneWidget);
        expect(find.text('Playlist · 2 of 9'), findsOneWidget);
      },
    );
  });

  group('ReadingHome Videos shelf — raw storage(video) integration', () {
    for (final size in _viewports) {
      testWidgets(
        'renders saved storage(video) JSON cleanly without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          debugNetworkImageHttpClientProvider = () =>
              _FakeYouTubeHttpClient(<Uri>[]);
          addTearDown(() => debugNetworkImageHttpClientProvider = null);

          final rig = Rig();
          await rig.services
              .storage(libraryVideoStorageSpace)
              .write(
                libraryVideoSavedKey,
                jsonEncode([
                  {'kind': 'video', 'id': 'LtCorVH5ukU', 'savedAt': 100},
                  {
                    'kind': 'playlist',
                    'id': 'spanish-playground-buena-gente',
                    'savedAt': 200,
                  },
                ]),
              );

          await _pumpHome(tester, services: rig.services, size: size);

          expect(tester.takeException(), isNull);
          expect(find.text('Buena Gente, season 1'), findsOneWidget);
          expect(
            find.text('Learn Spanish Video Series Buena Gente S1 E1'),
            findsOneWidget,
          );
          expect(find.text('Playlist · 9 videos'), findsOneWidget);
          expect(find.text('YouTube · 6 min'), findsOneWidget);
        },
      );
    }
  });

  group('ReadingHome Videos shelf — RTL Arabic', () {
    testWidgets(
      'hides Spanish suggestions when nothing saved and keeps All videos LTR',
      (tester) async {
        final rig = Rig(course: _RtlCatalog(language: _arabicLanguage()));
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );
        expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
        expect(find.text('Buena Gente, season 1'), findsNothing);
        expect(find.byKey(const Key('library-videos-scroll')), findsNothing);

        final allVideosText = find.text(LibraryWording.allVideos);
        expect(allVideosText, findsOneWidget);
        expect(
          Directionality.of(tester.element(allVideosText)),
          TextDirection.ltr,
        );

        final entry = find.byKey(const Key('library-videos-entry'));
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await settle(tester);
        expect(rig.nav.routes.last, const VideosRoute());
      },
    );

    testWidgets('renders saved video cleanly in RTL without overflow', (
      tester,
    ) async {
      debugNetworkImageHttpClientProvider = () =>
          _FakeYouTubeHttpClient(<Uri>[]);
      addTearDown(() => debugNetworkImageHttpClientProvider = null);

      final rig = Rig(course: _RtlCatalog(language: _arabicLanguage()));
      await rig.services
          .storage(libraryVideoStorageSpace)
          .write(
            libraryVideoSavedKey,
            jsonEncode([
              {
                'kind': 'video',
                'id': 'LtCorVH5ukU',
                'title': 'فيديو قصير باللغة العربية',
                'durationSeconds': 300,
                'watchedSeconds': 120,
                'savedAt': 100,
              },
            ]),
          );

      await _pumpHome(tester, services: rig.services);

      expect(tester.takeException(), isNull);
      expect(find.text('فيديو قصير باللغة العربية'), findsOneWidget);
      expect(find.text('YouTube · 2 of 5 min'), findsOneWidget);
    });
  });
}
