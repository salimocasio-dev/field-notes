import 'dart:async';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_library/src/library_shelf_widgets.dart';
import 'package:feature_library/src/reading_home.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/video_shelf.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/foundation.dart';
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

class _FakeVideoShelfSource implements VideoShelfSource {
  _FakeVideoShelfSource({
    VideoShelfData initial = VideoShelfData.empty,
    this.throwOnRead = false,
  }) : _shelf = initial {
    _controller = StreamController<void>.broadcast(
      onCancel: () {
        cancelCount++;
      },
    );
  }

  VideoShelfData _shelf;
  bool throwOnRead;
  int shelfReads = 0;
  int cancelCount = 0;
  late final StreamController<void> _controller;

  bool get hasListener => _controller.hasListener;

  @override
  VideoShelfData get shelf {
    shelfReads++;
    if (throwOnRead) {
      throw StateError('simulated video shelf failure');
    }
    return _shelf;
  }

  @override
  Stream<void> get changes => _controller.stream;

  void update(VideoShelfData next) {
    _shelf = next;
    if (!_controller.isClosed) {
      _controller.add(null);
    }
  }

  void emitError(Object error) {
    if (!_controller.isClosed) {
      _controller.addError(error);
    }
  }

  Future<void> dispose() => _controller.close();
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
  LibraryVideoShelfSource? videoShelfSource,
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
        videoShelfSource: videoShelfSource,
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

    test('LibraryVideoCard computes hasTitle, minutes, progressFraction, and route', () {
      const untitledVideo = LibraryVideoCard(
        id: 'dQw4w9WgXcQ',
        kind: LibraryVideoKind.video,
      );
      expect(untitledVideo.hasTitle, isFalse);

      const blankTitlePlaylist = LibraryVideoCard(
        id: 'playlist-1',
        kind: LibraryVideoKind.playlist,
        title: '   ',
      );
      expect(blankTitlePlaylist.hasTitle, isFalse);

      const watchedVideo = LibraryVideoCard(
        id: 'dQw4w9WgXcQ',
        kind: LibraryVideoKind.video,
        title: 'Arroz con habichuelas, paso a paso',
        thumbnailVideoId: 'dQw4w9WgXcQ',
        openVideoId: 'dQw4w9WgXcQ',
        durationSeconds: 552,
        watchedSeconds: 184,
      );
      expect(watchedVideo.hasTitle, isTrue);
      expect(
        watchedVideo.thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
      );
      expect(watchedVideo.effectiveTotalMinutes, 9);
      expect(watchedVideo.effectiveWatchedMinutes, 3);
      expect(watchedVideo.progressFraction, closeTo(184 / 552, 0.0001));
      expect(watchedVideo.route, const VideoRoute('dQw4w9WgXcQ'));

      const minutesOnlyVideo = LibraryVideoCard(
        id: 'lTDFYd8OhS8',
        kind: LibraryVideoKind.video,
        title: 'Minutes only',
        totalMinutes: 10,
        watchedMinutes: 4,
      );
      expect(minutesOnlyVideo.effectiveTotalMinutes, 10);
      expect(minutesOnlyVideo.effectiveWatchedMinutes, 4);
      expect(minutesOnlyVideo.progressFraction, closeTo(0.4, 0.0001));

      const unwatchedVideo = LibraryVideoCard(
        id: 'lTDFYd8OhS8',
        kind: LibraryVideoKind.video,
        title: 'Unwatched',
        durationSeconds: 400,
      );
      expect(unwatchedVideo.effectiveTotalMinutes, 7);
      expect(unwatchedVideo.effectiveWatchedMinutes, isNull);
      expect(unwatchedVideo.progressFraction, isNull);

      const playlistWithVideo = LibraryVideoCard(
        id: 'sample-playlist-a',
        kind: LibraryVideoKind.playlist,
        title: 'Sample playlist A',
        thumbnailVideoId: 'LtCorVH5ukU',
        openVideoId: 'LtCorVH5ukU',
        playlistId: 'PLsamplePlaylistId123456',
        videoCount: 9,
        watchedCount: 3,
      );
      expect(playlistWithVideo.progressFraction, isNull);
      expect(
        playlistWithVideo.route,
        const VideoRoute('LtCorVH5ukU', playlistId: 'PLsamplePlaylistId123456'),
      );

      const playlistWithoutVideo = LibraryVideoCard(
        id: 'sample-playlist-b',
        kind: LibraryVideoKind.playlist,
        title: 'Sample playlist B',
        cefrLevel: 'A1',
        accent: 'Spain',
        suggested: true,
      );
      expect(playlistWithoutVideo.thumbnailUrl, isNull);
      expect(playlistWithoutVideo.route, const VideosRoute());
      expect(playlistWithoutVideo.isEmptyPlaylist, isTrue);

      expect(LibraryVideoShelfData.empty.cards, isEmpty);
      expect(LibraryVideoShelfData.empty.hasSaved, isFalse);
      expect(LibraryVideoShelfData.empty.visibleCards, isEmpty);
    });

    test('LibraryVideoCard.isEmptyPlaylist detects 0-video and unpopulated playlists only', () {
      const zeroCount = LibraryVideoCard(
        id: 'pl-zero',
        kind: LibraryVideoKind.playlist,
        title: 'Zero count',
        videoCount: 0,
        openVideoId: 'LtCorVH5ukU',
      );
      expect(zeroCount.isEmptyPlaylist, isTrue);

      const nullCountNullOpen = LibraryVideoCard(
        id: 'pl-null-null',
        kind: LibraryVideoKind.playlist,
        title: 'Null count and openVideoId',
      );
      expect(nullCountNullOpen.isEmptyPlaylist, isTrue);

      const nullCountInvalidOpen = LibraryVideoCard(
        id: 'pl-null-invalid',
        kind: LibraryVideoKind.playlist,
        title: 'Null count and invalid openVideoId',
        openVideoId: 'too-short',
      );
      expect(nullCountInvalidOpen.isEmptyPlaylist, isTrue);

      const nullCountValidOpen = LibraryVideoCard(
        id: 'pl-null-valid',
        kind: LibraryVideoKind.playlist,
        title: 'Null count and valid openVideoId',
        openVideoId: 'LtCorVH5ukU',
      );
      expect(nullCountValidOpen.isEmptyPlaylist, isFalse);

      const positiveCountNullOpen = LibraryVideoCard(
        id: 'pl-count-4',
        kind: LibraryVideoKind.playlist,
        title: 'Count 4 no openVideoId',
        videoCount: 4,
      );
      expect(positiveCountNullOpen.isEmptyPlaylist, isFalse);

      const populatedWithOpen = LibraryVideoCard(
        id: 'pl-count-9',
        kind: LibraryVideoKind.playlist,
        title: 'Count 9 with openVideoId',
        videoCount: 9,
        openVideoId: 'LtCorVH5ukU',
      );
      expect(populatedWithOpen.isEmptyPlaylist, isFalse);

      const plainVideo = LibraryVideoCard(
        id: 'v-1',
        kind: LibraryVideoKind.video,
        title: 'Single video',
        videoCount: 0,
      );
      expect(plainVideo.isEmptyPlaylist, isFalse);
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
        const playlistKey = 'saved-playlist-1';
        const playlistYtId = 'PLsamplePlaylistId123456';
        const playlistNoVideoKey = 'saved-playlist-no-video';

        const shelf = LibraryVideoShelfData(
          hasSaved: true,
          cards: [
            LibraryVideoCard(
              id: watchedId,
              kind: LibraryVideoKind.video,
              title: 'Long sample title one two three four five six seven eight nine ten eleven twelve',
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
              title: 'Saved playlist one',
              thumbnailVideoId: watchedId,
              openVideoId: watchedId,
              playlistId: playlistYtId,
              videoCount: 9,
              watchedCount: 3,
            ),
            LibraryVideoCard(
              id: unwatchedId,
              kind: LibraryVideoKind.video,
              title: 'Unwatched video',
              thumbnailVideoId: unwatchedId,
              openVideoId: unwatchedId,
              durationSeconds: 400,
              totalMinutes: 7,
            ),
            LibraryVideoCard(
              id: playlistNoVideoKey,
              kind: LibraryVideoKind.playlist,
              title: 'Saved playlist without video',
            ),
          ],
        );

        await _pumpHome(tester, services: rig.services, videoShelf: shelf);

        expect(tester.takeException(), isNull);
        expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
        expect(find.byKey(const Key('library-videos-shelf')), findsOneWidget);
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

        // Tap saved playlist -> VideoRoute(openVideoId, playlistId: ...).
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

        // Unpopulated 0-video playlist is filtered out of Biblioteca home.
        expect(
          find.byKey(const ValueKey('library-video:$playlistNoVideoKey')),
          findsNothing,
        );
        expect(find.text('Saved playlist without video'), findsNothing);

        // Tap 'All videos' -> VideosRoute().
        final allVideos = find.byKey(const Key('library-videos-entry'));
        await tester.ensureVisible(allVideos);
        await tester.tap(allVideos);
        await settle(tester);
        expect(rig.nav.routes.last, const VideosRoute());
      },
    );
  });

  group(
    'ReadingHome Videos shelf — nothing saved suggestions & empty default',
    () {
      testWidgets(
        'renders suggested playlists with prompt and routes on tap when hasSaved is false',
        (tester) async {
          debugNetworkImageHttpClientProvider = () =>
              _FakeYouTubeHttpClient(<Uri>[]);
          addTearDown(() => debugNetworkImageHttpClientProvider = null);

          final rig = Rig();
          const shelf = LibraryVideoShelfData(
            hasSaved: false,
            cards: [
              LibraryVideoCard(
                id: 'suggested-mexico',
                kind: LibraryVideoKind.playlist,
                title: 'Suggested series one',
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                playlistId: 'PLsamplePlaylistId123456',
                videoCount: 9,
                cefrLevel: 'A1',
                accent: 'Mexico',
                suggested: true,
              ),
              LibraryVideoCard(
                id: 'suggested-spain',
                kind: LibraryVideoKind.playlist,
                title: 'Suggested series two',
                cefrLevel: 'A1',
                accent: 'Spain',
                suggested: true,
              ),
            ],
          );

          await _pumpHome(tester, services: rig.services, videoShelf: shelf);

          expect(tester.takeException(), isNull);
          expect(find.text(LibraryWording.videosEmptyPrompt), findsOneWidget);
          expect(find.text('Suggested series one'), findsOneWidget);
          expect(find.text('Playlist · Level A1 · Mexico'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(
                const ValueKey('library-video-playlist-count:suggested-mexico'),
              ),
              matching: find.text('9'),
            ),
            findsOneWidget,
          );

          expect(find.text('Suggested series two'), findsNothing);
          expect(find.text('Playlist · Level A1 · Spain'), findsNothing);
          expect(
            find.byKey(const ValueKey('library-video:suggested-spain')),
            findsNothing,
          );

          final mexicoCard = find.byKey(
            const ValueKey('library-video:suggested-mexico'),
          );
          await tester.ensureVisible(mexicoCard);
          await tester.tap(mexicoCard);
          await settle(tester);
          expect(
            rig.nav.routes.last,
            const VideoRoute(
              'LtCorVH5ukU',
              playlistId: 'PLsamplePlaylistId123456',
            ),
          );
        },
      );

      testWidgets(
        'default empty contract renders Nothing saved yet, zero Image widgets, and All videos opens VideosRoute',
        (tester) async {
          final rig = Rig();
          await _pumpHome(tester, services: rig.services);

          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('library-videos-shelf')), findsOneWidget);
          expect(
            find.text(LibraryWording.videosEmptyNoSuggestions),
            findsOneWidget,
          );
          expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
          expect(find.byKey(const Key('library-videos-scroll')), findsNothing);
          expect(find.byType(Image), findsNothing);

          final entry = find.byKey(const Key('library-videos-entry'));
          expect(entry, findsOneWidget);
          await tester.ensureVisible(entry);
          await tester.tap(entry);
          await settle(tester);
          expect(rig.nav.routes.last, const VideosRoute());
        },
      );
    },
  );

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
              id: 'playlist-fail',
              kind: LibraryVideoKind.playlist,
              title: 'Failing playlist thumb',
              thumbnailVideoId: 'LtCorVH5ukU',
              openVideoId: 'LtCorVH5ukU',
              playlistId: 'PLsamplePlaylistId123456',
              videoCount: 9,
              watchedCount: 2,
            ),
          ],
        );

        await _pumpHome(tester, services: rig.services, videoShelf: shelf);

        expect(tester.takeException(), isNull);

        for (final id in ['LtCorVH5ukU', 'playlist-fail']) {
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

  group('ReadingHome Videos shelf — state caching', () {
    testWidgets(
      'calls videoShelfSource once on mount, skips unrelated rebuilds, and refreshes on progress.changes or callback update',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final rig = Rig();
        final services = rig.services;
        var callsA = 0;
        var currentTitleA = 'Cached video v1';
        LibraryVideoShelfData sourceA(Services _) {
          callsA++;
          return LibraryVideoShelfData(
            hasSaved: true,
            cards: [
              LibraryVideoCard(
                id: 'LtCorVH5ukU',
                kind: LibraryVideoKind.video,
                title: currentTitleA,
                totalMinutes: 5,
              ),
            ],
          );
        }

        final generator = _simpleGenerator();
        var showAddYourOwn = true;
        var hostCounter = 0;
        var mediaBottomInset = 0.0;
        LibraryVideoShelfSource activeSource = sourceA;
        late StateSetter hostSetState;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              hostSetState = setState;
              return MaterialApp(
                debugShowCheckedModeBanner: false,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(390, 844),
                    padding: EdgeInsets.only(bottom: mediaBottomInset),
                  ),
                  child: Column(
                    children: [
                      Text('host-$hostCounter'),
                      Expanded(
                        child: ReadingHome(
                          services: services,
                          showAddYourOwn: showAddYourOwn,
                          generator: generator,
                          videoShelfSource: activeSource,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
        await settle(tester);

        expect(callsA, 1);
        expect(find.text('Cached video v1'), findsOneWidget);

        // Unrelated parent rebuilds, MediaQuery changes, and pumps must NOT re-invoke sourceA.
        hostSetState(() {
          hostCounter = 1;
          showAddYourOwn = false;
          mediaBottomInset = 12.0;
        });
        await tester.pump();
        await tester.pump();
        expect(find.text('host-1'), findsOneWidget);
        expect(callsA, 1);

        // progress.changes refreshes the cached shelf.
        currentTitleA = 'Cached video v2';
        rig.store.addMinutes(1);
        await tester.pump();
        await tester.pump();
        expect(callsA, 2);
        expect(find.text('Cached video v2'), findsOneWidget);

        // Updating videoShelfSource on ReadingHome refreshes via didUpdateWidget.
        var callsB = 0;
        LibraryVideoShelfData sourceB(Services _) {
          callsB++;
          return const LibraryVideoShelfData(
            hasSaved: true,
            cards: [
              LibraryVideoCard(
                id: 'lTDFYd8OhS8',
                kind: LibraryVideoKind.video,
                title: 'Updated source video',
                totalMinutes: 7,
              ),
            ],
          );
        }

        hostSetState(() {
          activeSource = sourceB;
        });
        await tester.pump();
        await settle(tester);

        expect(callsA, 2);
        expect(callsB, 1);
        expect(find.text('Updated source video'), findsOneWidget);
      },
    );
  });

  group('ReadingHome Videos shelf — RTL Arabic & English fallback title', () {
    testWidgets(
      'keeps All videos LTR and hides cards when empty in RTL Arabic',
      (tester) async {
        final rig = Rig(course: _RtlCatalog(language: _arabicLanguage()));
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );
        expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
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

    for (final size in _viewports) {
      testWidgets(
        'renders English fallback LTR without Arabic locale/script alongside Arabic-titled card at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          debugNetworkImageHttpClientProvider = () =>
              _FakeYouTubeHttpClient(<Uri>[]);
          addTearDown(() => debugNetworkImageHttpClientProvider = null);

          final rig = Rig(course: _RtlCatalog(language: _arabicLanguage()));
          const shelf = LibraryVideoShelfData(
            hasSaved: true,
            cards: [
              LibraryVideoCard(
                id: 'untitled-video',
                kind: LibraryVideoKind.video,
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                durationSeconds: 300,
                watchedSeconds: 120,
              ),
              LibraryVideoCard(
                id: 'arabic-video',
                kind: LibraryVideoKind.video,
                title: 'فيديو قصير باللغة العربية',
                thumbnailVideoId: 'lTDFYd8OhS8',
                openVideoId: 'lTDFYd8OhS8',
                durationSeconds: 420,
                watchedSeconds: 60,
              ),
              LibraryVideoCard(
                id: 'untitled-playlist',
                kind: LibraryVideoKind.playlist,
                title: '  ',
                videoCount: 4,
              ),
            ],
          );

          await _pumpHome(
            tester,
            services: rig.services,
            size: size,
            videoShelf: shelf,
          );

          expect(tester.takeException(), isNull);

          // English video fallback renders LTR without Arabic locale or Noto Sans Arabic.
          final fallbackVideoFinder = find.text(
            LibraryWording.savedVideoFallbackTitle,
          );
          expect(fallbackVideoFinder, findsOneWidget);
          expect(
            Directionality.of(tester.element(fallbackVideoFinder)),
            TextDirection.ltr,
          );
          final fallbackVideoWidget = tester.widget<Text>(fallbackVideoFinder);
          expect(fallbackVideoWidget.locale, isNull);
          expect(
            fallbackVideoWidget.style?.fontFamily,
            isNot(contains(nocheFontNotoSansArabic)),
          );

          // English playlist fallback renders LTR without Arabic locale or Noto Sans Arabic.
          final fallbackPlaylistFinder = find.text(
            LibraryWording.savedPlaylistFallbackTitle,
          );
          expect(fallbackPlaylistFinder, findsOneWidget);
          expect(
            Directionality.of(tester.element(fallbackPlaylistFinder)),
            TextDirection.ltr,
          );
          final fallbackPlaylistWidget = tester.widget<Text>(
            fallbackPlaylistFinder,
          );
          expect(fallbackPlaylistWidget.locale, isNull);
          expect(
            fallbackPlaylistWidget.style?.fontFamily,
            isNot(contains(nocheFontNotoSansArabic)),
          );

          // Arabic-titled card renders with Arabic locale and Noto Sans Arabic.
          final arabicFinder = find.text('فيديو قصير باللغة العربية');
          expect(arabicFinder, findsOneWidget);
          final arabicWidget = tester.widget<Text>(arabicFinder);
          expect(arabicWidget.locale, const Locale('ar'));
          expect(
            arabicWidget.style?.fontFamily,
            contains(nocheFontNotoSansArabic),
          );

          expect(find.text('YouTube · 2 of 5 min'), findsOneWidget);
          expect(find.text('YouTube · 1 of 7 min'), findsOneWidget);
          expect(find.text('Playlist · 4 videos'), findsOneWidget);
        },
      );
    }
  });

  group('Services.videoShelf contract mapping unit tests', () {
    test(
      'LibraryVideoKind.fromContract maps both video and playlist kinds',
      () {
        expect(
          LibraryVideoKind.fromContract(VideoShelfKind.video),
          LibraryVideoKind.video,
        );
        expect(
          LibraryVideoKind.fromContract(VideoShelfKind.playlist),
          LibraryVideoKind.playlist,
        );
      },
    );

    test('LibraryVideoCard.fromContract maps all 15 fields for video and playlist cards', () {
      const videoContract = VideoShelfCard(
        id: 'LtCorVH5ukU',
        kind: VideoShelfKind.video,
        title: 'Video title',
        thumbnailVideoId: 'LtCorVH5ukU',
        openVideoId: 'LtCorVH5ukU',
        playlistId: 'PLvideo123',
        durationSeconds: 552,
        watchedSeconds: 184,
        totalMinutes: 9,
        watchedMinutes: 3,
        videoCount: 1,
        watchedCount: 0,
        cefrLevel: 'A2',
        accent: 'Puerto Rico',
        suggested: false,
      );
      final videoCard = LibraryVideoCard.fromContract(videoContract);
      expect(videoCard.id, 'LtCorVH5ukU');
      expect(videoCard.kind, LibraryVideoKind.video);
      expect(videoCard.title, 'Video title');
      expect(videoCard.thumbnailVideoId, 'LtCorVH5ukU');
      expect(videoCard.openVideoId, 'LtCorVH5ukU');
      expect(videoCard.playlistId, 'PLvideo123');
      expect(videoCard.durationSeconds, 552);
      expect(videoCard.watchedSeconds, 184);
      expect(videoCard.totalMinutes, 9);
      expect(videoCard.watchedMinutes, 3);
      expect(videoCard.videoCount, 1);
      expect(videoCard.watchedCount, 0);
      expect(videoCard.cefrLevel, 'A2');
      expect(videoCard.accent, 'Puerto Rico');
      expect(videoCard.suggested, isFalse);

      const playlistContract = VideoShelfCard(
        id: 'pl-suggested-1',
        kind: VideoShelfKind.playlist,
        title: 'Playlist title',
        thumbnailVideoId: 'lTDFYd8OhS8',
        openVideoId: 'lTDFYd8OhS8',
        playlistId: 'PLplaylist456',
        durationSeconds: 1200,
        watchedSeconds: 600,
        totalMinutes: 20,
        watchedMinutes: 10,
        videoCount: 8,
        watchedCount: 4,
        cefrLevel: 'B1',
        accent: 'Mexico',
        suggested: true,
      );
      final playlistCard = LibraryVideoCard.fromContract(playlistContract);
      expect(playlistCard.id, 'pl-suggested-1');
      expect(playlistCard.kind, LibraryVideoKind.playlist);
      expect(playlistCard.title, 'Playlist title');
      expect(playlistCard.thumbnailVideoId, 'lTDFYd8OhS8');
      expect(playlistCard.openVideoId, 'lTDFYd8OhS8');
      expect(playlistCard.playlistId, 'PLplaylist456');
      expect(playlistCard.durationSeconds, 1200);
      expect(playlistCard.watchedSeconds, 600);
      expect(playlistCard.totalMinutes, 20);
      expect(playlistCard.watchedMinutes, 10);
      expect(playlistCard.videoCount, 8);
      expect(playlistCard.watchedCount, 4);
      expect(playlistCard.cefrLevel, 'B1');
      expect(playlistCard.accent, 'Mexico');
      expect(playlistCard.suggested, isTrue);
    });

    test('LibraryVideoShelfData.fromContract returns empty singleton and preserves saved/suggested order', () {
      expect(
        LibraryVideoShelfData.fromContract(VideoShelfData.empty),
        same(LibraryVideoShelfData.empty),
      );
      expect(
        LibraryVideoShelfData.fromContract(
          const VideoShelfData(cards: [], hasSaved: false),
        ),
        same(LibraryVideoShelfData.empty),
      );

      const saved = VideoShelfData(
        hasSaved: true,
        cards: [
          VideoShelfCard(id: 'v1', kind: VideoShelfKind.video, title: 'First'),
          VideoShelfCard(
            id: 'p1',
            kind: VideoShelfKind.playlist,
            title: 'Second',
            videoCount: 4,
          ),
        ],
      );
      final mappedSaved = LibraryVideoShelfData.fromContract(saved);
      expect(mappedSaved.hasSaved, isTrue);
      expect(mappedSaved.cards.map((c) => c.id).toList(), ['v1', 'p1']);
      expect(
        () => mappedSaved.cards.add(
          const LibraryVideoCard(id: 'x', kind: LibraryVideoKind.video),
        ),
        throwsUnsupportedError,
      );

      const suggested = VideoShelfData(
        hasSaved: false,
        cards: [
          VideoShelfCard(
            id: 's1',
            kind: VideoShelfKind.playlist,
            title: 'Suggested 1',
            openVideoId: 'LtCorVH5ukU',
            videoCount: 5,
            suggested: true,
          ),
          VideoShelfCard(
            id: 's2',
            kind: VideoShelfKind.playlist,
            title: 'Suggested 2',
            openVideoId: 'lTDFYd8OhS8',
            videoCount: 7,
            suggested: true,
          ),
        ],
      );
      final mappedSuggested = LibraryVideoShelfData.fromContract(suggested);
      expect(mappedSuggested.hasSaved, isFalse);
      expect(mappedSuggested.cards.map((c) => c.id).toList(), ['s1', 's2']);
      expect(mappedSuggested.cards.every((c) => c.suggested), isTrue);
    });
  });

  group('ReadingHome Videos shelf — Services.videoShelf integration', () {
    testWidgets(
      'null services.videoShelf renders empty state, makes zero i.ytimg.com requests, and navigates to VideosRoute via ReadingHome and LibraryModule.tab',
      (tester) async {
        final requestedUrls = <Uri>[];
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(requestedUrls);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final rig = Rig();
        expect(rig.services.videoShelf, isNull);
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );
        expect(requestedUrls, isEmpty);

        final entry = find.byKey(const Key('library-videos-entry'));
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await settle(tester);
        expect(rig.nav.routes.last, const VideosRoute());

        // Also verify via LibraryModule().tab(services).
        final tabRig = Rig();
        final tab = const LibraryModule().tab(tabRig.services);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Builder(builder: tab.builder),
          ),
        );
        await settle(tester);

        expect(tester.takeException(), isNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );
        expect(requestedUrls, isEmpty);

        final tabEntry = find.byKey(const Key('library-videos-entry'));
        await tester.ensureVisible(tabEntry);
        await tester.tap(tabEntry);
        await settle(tester);
        expect(tabRig.nav.routes.last, const VideosRoute());
      },
    );

    testWidgets(
      'saved cards via services.videoShelf render thumbnails, duration badge, progress bar, playlist count overlay, metadata, and route on tap',
      (tester) async {
        final requestedUrls = <Uri>[];
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(requestedUrls);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        const watchedId = 'LtCorVH5ukU';
        const playlistId = 'saved-playlist-contract';
        const playlistYtId = 'PLsamplePlaylistId123456';
        const playlistNoVideoId = 'saved-playlist-no-video';

        final source = _FakeVideoShelfSource(
          initial: const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: watchedId,
                kind: VideoShelfKind.video,
                title: 'Contract saved video',
                thumbnailVideoId: watchedId,
                openVideoId: watchedId,
                durationSeconds: 552,
                watchedSeconds: 184,
                totalMinutes: 9,
                watchedMinutes: 3,
              ),
              VideoShelfCard(
                id: playlistId,
                kind: VideoShelfKind.playlist,
                title: 'Contract saved playlist',
                thumbnailVideoId: watchedId,
                openVideoId: watchedId,
                playlistId: playlistYtId,
                videoCount: 9,
                watchedCount: 3,
              ),
              VideoShelfCard(
                id: playlistNoVideoId,
                kind: VideoShelfKind.playlist,
                title: 'Contract playlist without video',
              ),
            ],
          ),
        );
        addTearDown(source.dispose);

        final rig = Rig(videoShelf: source);
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(
          requestedUrls.map((u) => u.toString()),
          contains('https://i.ytimg.com/vi/$watchedId/mqdefault.jpg'),
        );
        expect(find.text('Contract saved video'), findsOneWidget);
        expect(find.text('Contract saved playlist'), findsOneWidget);
        expect(find.text('Contract playlist without video'), findsNothing);
        expect(
          find.byKey(const ValueKey('library-video:$playlistNoVideoId')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('library-video-duration:$watchedId')),
            matching: find.text('9:12'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('library-video-progress:$watchedId')),
          findsOneWidget,
        );
        expect(find.text('YouTube · 3 of 9 min'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(
              const ValueKey('library-video-playlist-count:$playlistId'),
            ),
            matching: find.text('9'),
          ),
          findsOneWidget,
        );
        expect(find.text('Playlist · 3 of 9'), findsOneWidget);

        final videoCard = find.byKey(
          const ValueKey('library-video:$watchedId'),
        );
        await tester.ensureVisible(videoCard);
        await tester.tap(videoCard);
        await settle(tester);
        expect(rig.nav.routes.last, const VideoRoute(watchedId));

        final playlistCard = find.byKey(
          const ValueKey('library-video:$playlistId'),
        );
        await tester.ensureVisible(playlistCard);
        await tester.tap(playlistCard);
        await settle(tester);
        expect(
          rig.nav.routes.last,
          const VideoRoute(watchedId, playlistId: playlistYtId),
        );
      },
    );

    testWidgets(
      'suggested cards via services.videoShelf render prompt, CEFR/accent metadata, and open expected routes',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final source = _FakeVideoShelfSource(
          initial: const VideoShelfData(
            hasSaved: false,
            cards: [
              VideoShelfCard(
                id: 'suggested-pr',
                kind: VideoShelfKind.playlist,
                title: 'Boricua starter',
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                playlistId: 'PLboricua123',
                videoCount: 6,
                cefrLevel: 'A1',
                accent: 'Puerto Rico',
                suggested: true,
              ),
              VideoShelfCard(
                id: 'suggested-no-video',
                kind: VideoShelfKind.playlist,
                title: 'Spain starter',
                cefrLevel: 'A2',
                accent: 'Spain',
                suggested: true,
              ),
            ],
          ),
        );
        addTearDown(source.dispose);

        final rig = Rig(videoShelf: source);
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(find.text(LibraryWording.videosEmptyPrompt), findsOneWidget);
        expect(find.text('Boricua starter'), findsOneWidget);
        expect(find.text('Playlist · Level A1 · Puerto Rico'), findsOneWidget);
        expect(find.text('Spain starter'), findsNothing);
        expect(find.text('Playlist · Level A2 · Spain'), findsNothing);
        expect(
          find.byKey(const ValueKey('library-video:suggested-no-video')),
          findsNothing,
        );

        final prCard = find.byKey(const ValueKey('library-video:suggested-pr'));
        await tester.ensureVisible(prCard);
        await tester.tap(prCard);
        await settle(tester);
        expect(
          rig.nav.routes.last,
          const VideoRoute('LtCorVH5ukU', playlistId: 'PLboricua123'),
        );
      },
    );

    testWidgets(
      'live updates on services.videoShelf.changes refresh ReadingHome immediately without progress.changes or unrelated parent rebuild reads',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final source = _FakeVideoShelfSource();
        addTearDown(source.dispose);

        final rig = Rig(videoShelf: source);
        final services = rig.services;
        final generator = _simpleGenerator();
        var hostCounter = 0;
        late StateSetter hostSetState;

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              hostSetState = setState;
              return MaterialApp(
                debugShowCheckedModeBanner: false,
                home: Column(
                  children: [
                    Text('host-$hostCounter'),
                    Expanded(
                      child: ReadingHome(
                        services: services,
                        generator: generator,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
        await settle(tester);

        expect(source.shelfReads, 1);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );

        // Unrelated parent rebuild must NOT re-read source.shelf.
        hostSetState(() => hostCounter = 1);
        await tester.pump();
        await tester.pump();
        expect(find.text('host-1'), findsOneWidget);
        expect(source.shelfReads, 1);

        // 1) empty -> suggested
        source.update(
          const VideoShelfData(
            hasSaved: false,
            cards: [
              VideoShelfCard(
                id: 'suggested-1',
                kind: VideoShelfKind.playlist,
                title: 'Live suggested playlist',
                openVideoId: 'LtCorVH5ukU',
                videoCount: 6,
                cefrLevel: 'A1',
                accent: 'Mexico',
                suggested: true,
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(source.shelfReads, 2);
        expect(find.text(LibraryWording.videosEmptyPrompt), findsOneWidget);
        expect(find.text('Live suggested playlist'), findsOneWidget);

        // 2) suggested -> saved
        source.update(
          const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'LtCorVH5ukU',
                kind: VideoShelfKind.video,
                title: 'Live saved video',
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                durationSeconds: 600,
                watchedSeconds: 120,
                totalMinutes: 10,
                watchedMinutes: 2,
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(source.shelfReads, 3);
        expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
        expect(find.text('Live saved video'), findsOneWidget);
        expect(find.text('YouTube · 2 of 10 min'), findsOneWidget);

        // 3) updated watch progress
        source.update(
          const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'LtCorVH5ukU',
                kind: VideoShelfKind.video,
                title: 'Live saved video',
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                durationSeconds: 600,
                watchedSeconds: 360,
                totalMinutes: 10,
                watchedMinutes: 6,
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(source.shelfReads, 4);
        expect(find.text('YouTube · 6 of 10 min'), findsOneWidget);

        // 4) cleared back to empty
        source.update(VideoShelfData.empty);
        await tester.pump();
        await tester.pump();
        expect(source.shelfReads, 5);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );
        expect(find.text('Live saved video'), findsNothing);
      },
    );

    testWidgets(
      'subscription disposes on unmount and swaps cleanly between sources and null',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final sourceA = _FakeVideoShelfSource(
          initial: const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'LtCorVH5ukU',
                kind: VideoShelfKind.video,
                title: 'Source A video',
                totalMinutes: 5,
              ),
            ],
          ),
        );
        final sourceB = _FakeVideoShelfSource(
          initial: const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'lTDFYd8OhS8',
                kind: VideoShelfKind.video,
                title: 'Source B video',
                totalMinutes: 8,
              ),
            ],
          ),
        );
        addTearDown(sourceA.dispose);
        addTearDown(sourceB.dispose);

        final generator = _simpleGenerator();
        var activeServices = Rig(videoShelf: sourceA).services;
        late StateSetter hostSetState;

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              hostSetState = setState;
              return MaterialApp(
                debugShowCheckedModeBanner: false,
                home: ReadingHome(
                  services: activeServices,
                  generator: generator,
                ),
              );
            },
          ),
        );
        await settle(tester);

        expect(sourceA.hasListener, isTrue);
        expect(sourceB.hasListener, isFalse);
        expect(find.text('Source A video'), findsOneWidget);

        // Swap to sourceB: cancels sourceA subscription and subscribes to sourceB.
        hostSetState(() {
          activeServices = Rig(videoShelf: sourceB).services;
        });
        await tester.pump();
        await settle(tester);

        expect(sourceA.hasListener, isFalse);
        expect(sourceA.cancelCount, 1);
        expect(sourceB.hasListener, isTrue);
        expect(find.text('Source B video'), findsOneWidget);

        // Live event on sourceB updates UI; event on sourceA does nothing.
        sourceA.update(
          const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'LtCorVH5ukU',
                kind: VideoShelfKind.video,
                title: 'Stale source A video',
              ),
            ],
          ),
        );
        sourceB.update(
          const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'lTDFYd8OhS8',
                kind: VideoShelfKind.video,
                title: 'Source B video updated',
                totalMinutes: 8,
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Stale source A video'), findsNothing);
        expect(find.text('Source B video updated'), findsOneWidget);

        // Swap to videoShelf: null -> cancels sourceB and shows empty state with zero new reads.
        final readsBeforeNull = sourceB.shelfReads;
        hostSetState(() {
          activeServices = Rig().services;
        });
        await tester.pump();
        await settle(tester);

        expect(sourceB.hasListener, isFalse);
        expect(sourceB.cancelCount, 1);
        expect(sourceB.shelfReads, readsBeforeNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );

        // Verify disposal cancels an active subscription on unmount.
        final sourceC = _FakeVideoShelfSource();
        addTearDown(sourceC.dispose);
        hostSetState(() {
          activeServices = Rig(videoShelf: sourceC).services;
        });
        await tester.pump();
        await settle(tester);
        expect(sourceC.hasListener, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(sourceC.hasListener, isFalse);
        expect(sourceC.cancelCount, 1);
      },
    );

    testWidgets(
      'defensive fallback when source.shelf throws or source.changes emits an error',
      (tester) async {
        final source = _FakeVideoShelfSource(throwOnRead: true);
        addTearDown(source.dispose);

        final rig = Rig(videoShelf: source);
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );

        // Stream errors must not crash or trigger unhandled exceptions.
        source.emitError(StateError('stream error'));
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.text(LibraryWording.videosEmptyNoSuggestions),
          findsOneWidget,
        );

        // Recover once source stops throwing and emits a change.
        source.throwOnRead = false;
        source.update(
          const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'LtCorVH5ukU',
                kind: VideoShelfKind.video,
                title: 'Recovered video',
                totalMinutes: 4,
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Recovered video'), findsOneWidget);
      },
    );

    testWidgets(
      'LibraryModule.tab connects ReadingHome to services.videoShelf and refreshes live on changes',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final source = _FakeVideoShelfSource(
          initial: const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'LtCorVH5ukU',
                kind: VideoShelfKind.video,
                title: 'Module initial video',
                totalMinutes: 5,
              ),
            ],
          ),
        );
        addTearDown(source.dispose);

        final rig = Rig(videoShelf: source);
        final tab = const LibraryModule().tab(rig.services);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Builder(builder: tab.builder),
          ),
        );
        await settle(tester);

        expect(tester.takeException(), isNull);
        expect(source.hasListener, isTrue);
        expect(find.text('Module initial video'), findsOneWidget);

        source.update(
          const VideoShelfData(
            hasSaved: true,
            cards: [
              VideoShelfCard(
                id: 'lTDFYd8OhS8',
                kind: VideoShelfKind.video,
                title: 'Module live updated video',
                totalMinutes: 7,
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('Module live updated video'), findsOneWidget);
        expect(find.text('Module initial video'), findsNothing);
      },
    );
  });

  group('ReadingHome Videos shelf — 0-video playlist filtering and scrollbar suppression', () {
    testWidgets(
      'filters out 0-video playlists from VideoShelfData and LibraryVideoShelfData while keeping populated playlists',
      (tester) async {
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        // 1) Via services.videoShelf contract (VideoShelfData).
        final source = _FakeVideoShelfSource(
          initial: const VideoShelfData(
            hasSaved: false,
            cards: [
              VideoShelfCard(
                id: 'videoele-a1',
                kind: VideoShelfKind.playlist,
                title: 'VideoEle A1',
                cefrLevel: 'A1',
                accent: 'Spain',
                suggested: true,
              ),
              VideoShelfCard(
                id: 'empty-zero-count',
                kind: VideoShelfKind.playlist,
                title: 'Zero Count Playlist',
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                videoCount: 0,
                cefrLevel: 'A1',
                suggested: true,
              ),
              VideoShelfCard(
                id: 'buena-gente',
                kind: VideoShelfKind.playlist,
                title: 'Buena Gente, season 1',
                thumbnailVideoId: 'LtCorVH5ukU',
                openVideoId: 'LtCorVH5ukU',
                playlistId: 'PLbuenaGente1',
                videoCount: 4,
                cefrLevel: 'A1',
                accent: 'Latin America',
                suggested: true,
              ),
              VideoShelfCard(
                id: 'boricua',
                kind: VideoShelfKind.playlist,
                title: 'Learn Spanish a lo Boricua',
                thumbnailVideoId: 'lTDFYd8OhS8',
                openVideoId: 'lTDFYd8OhS8',
                playlistId: 'PLboricua1',
                videoCount: 6,
                cefrLevel: 'A1',
                accent: 'Puerto Rico',
                suggested: true,
              ),
            ],
          ),
        );
        addTearDown(source.dispose);

        final rig = Rig(videoShelf: source);
        await _pumpHome(tester, services: rig.services);

        expect(tester.takeException(), isNull);
        expect(find.text('VideoEle A1'), findsNothing);
        expect(find.text('Zero Count Playlist'), findsNothing);
        expect(
          find.byKey(const ValueKey('library-video:videoele-a1')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('library-video:empty-zero-count')),
          findsNothing,
        );
        expect(find.text('Buena Gente, season 1'), findsOneWidget);
        expect(find.text('Learn Spanish a lo Boricua'), findsOneWidget);

        // 2) Direct LibraryVideoShelfData passed to ReadingHome filters via visibleCards.
        const directShelf = LibraryVideoShelfData(
          hasSaved: false,
          cards: [
            LibraryVideoCard(
              id: 'videoele-direct',
              kind: LibraryVideoKind.playlist,
              title: 'VideoEle A1',
              suggested: true,
            ),
            LibraryVideoCard(
              id: 'zero-direct',
              kind: LibraryVideoKind.playlist,
              title: 'Zero Count Direct',
              videoCount: 0,
              openVideoId: 'LtCorVH5ukU',
              suggested: true,
            ),
            LibraryVideoCard(
              id: 'buena-gente-direct',
              kind: LibraryVideoKind.playlist,
              title: 'Buena Gente, season 1',
              thumbnailVideoId: 'LtCorVH5ukU',
              openVideoId: 'LtCorVH5ukU',
              videoCount: 4,
              suggested: true,
            ),
            LibraryVideoCard(
              id: 'boricua-direct',
              kind: LibraryVideoKind.playlist,
              title: 'Learn Spanish a lo Boricua',
              thumbnailVideoId: 'lTDFYd8OhS8',
              openVideoId: 'lTDFYd8OhS8',
              videoCount: 6,
              suggested: true,
            ),
          ],
        );
        expect(directShelf.visibleCards.map((c) => c.id).toList(), [
          'buena-gente-direct',
          'boricua-direct',
        ]);

        await _pumpHome(
          tester,
          services: Rig().services,
          videoShelf: directShelf,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('VideoEle A1'), findsNothing);
        expect(find.text('Zero Count Direct'), findsNothing);
        expect(find.text('Buena Gente, season 1'), findsOneWidget);
        expect(find.text('Learn Spanish a lo Boricua'), findsOneWidget);
      },
    );

    testWidgets(
      'when all playlists are 0-video, renders videosEmptyNoSuggestions with zero cards, no scroll, no plank, and no Scrollbar',
      (tester) async {
        for (final hasSaved in [false, true]) {
          final source = _FakeVideoShelfSource(
            initial: VideoShelfData(
              hasSaved: hasSaved,
              cards: const [
                VideoShelfCard(
                  id: 'videoele-a1',
                  kind: VideoShelfKind.playlist,
                  title: 'VideoEle A1',
                ),
                VideoShelfCard(
                  id: 'zero-count',
                  kind: VideoShelfKind.playlist,
                  title: 'Empty Playlist',
                  videoCount: 0,
                  openVideoId: 'LtCorVH5ukU',
                ),
              ],
            ),
          );
          addTearDown(source.dispose);

          final rig = Rig(videoShelf: source);
          await _pumpHome(tester, services: rig.services);

          expect(tester.takeException(), isNull);
          final videosShelf = find.byKey(const Key('library-videos-shelf'));
          expect(videosShelf, findsOneWidget);
          expect(
            find.text(LibraryWording.videosEmptyNoSuggestions),
            findsOneWidget,
          );
          expect(find.text(LibraryWording.videosEmptyPrompt), findsNothing);
          expect(find.text('VideoEle A1'), findsNothing);
          expect(find.text('Empty Playlist'), findsNothing);
          expect(find.byKey(const Key('library-videos-scroll')), findsNothing);
          expect(
            find.descendant(
              of: videosShelf,
              matching: find.byType(LibraryShelfPlank),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: videosShelf, matching: find.byType(Scrollbar)),
            findsNothing,
          );
        }
      },
    );

    testWidgets(
      'horizontal Videos shelf paints no Scrollbar even on macOS desktop target platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        debugNetworkImageHttpClientProvider = () =>
            _FakeYouTubeHttpClient(<Uri>[]);
        addTearDown(() => debugNetworkImageHttpClientProvider = null);

        final rig = Rig();
        const shelf = LibraryVideoShelfData(
          hasSaved: true,
          cards: [
            LibraryVideoCard(
              id: 'LtCorVH5ukU',
              kind: LibraryVideoKind.video,
              title: 'Sample video one',
              thumbnailVideoId: 'LtCorVH5ukU',
              openVideoId: 'LtCorVH5ukU',
              totalMinutes: 5,
            ),
            LibraryVideoCard(
              id: 'buena-gente',
              kind: LibraryVideoKind.playlist,
              title: 'Buena Gente, season 1',
              thumbnailVideoId: 'lTDFYd8OhS8',
              openVideoId: 'lTDFYd8OhS8',
              videoCount: 4,
            ),
          ],
        );

        await _pumpHome(tester, services: rig.services, videoShelf: shelf);

        expect(tester.takeException(), isNull);
        final videosShelf = find.byKey(const Key('library-videos-shelf'));
        expect(find.byKey(const Key('library-videos-scroll')), findsOneWidget);
        expect(
          find.descendant(
            of: videosShelf,
            matching: find.byType(LibraryShelfPlank),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: videosShelf, matching: find.byType(Scrollbar)),
          findsNothing,
        );
      },
    );
  });
}
