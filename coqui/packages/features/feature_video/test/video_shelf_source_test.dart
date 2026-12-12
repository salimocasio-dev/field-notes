import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/feature_video.dart';
import 'package:feature_video/src/player.dart';
import 'package:feature_video/src/playlist_place.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_screen.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/video_shelf_source.dart'
    hide createVideoShelfSource;
import 'package:feature_video/src/video_watch_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_player.dart';

Playlist _playlist({
  required String id,
  String? title,
  String language = 'es',
  String cefrLevel = 'A1',
  String accent = 'Spain',
  LicenseStatus licenseStatus = LicenseStatus.ccBy,
  bool enabled = true,
  String? youTubePlaylistId,
  List<VideoItem> items = const [],
}) => Playlist(
  id: id,
  title: title ?? id,
  creator: 'Creator',
  language: language,
  cefrLevel: cefrLevel,
  accent: accent,
  licenseStatus: licenseStatus,
  creatorContact: 'creator@example.test',
  attribution: 'Attribution',
  enabled: enabled,
  youTubePlaylistId: youTubePlaylistId,
  items: items,
);

class _ThrowingReadStore implements KeyValueStore {
  @override
  String? read(String key) => throw StateError('storage read failed');

  @override
  Future<void> write(String key, String value) async {}
}

class _BrokenProgressStore extends FakeProgressStore {
  final _brokenChanges = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _brokenChanges.stream;

  @override
  Map<String, dynamic>? get levelResult =>
      throw StateError('levelResult failed');

  void emitError(Object error) => _brokenChanges.addError(error);

  Future<void> closeBroken() => _brokenChanges.close();
}

class _UnleveledProgressStore extends FakeProgressStore {
  final _controller = StreamController<void>.broadcast();
  Map<String, dynamic>? _level;

  @override
  Stream<void> get changes => _controller.stream;

  @override
  Map<String, dynamic>? get levelResult => _level;

  void setLevelResult(Map<String, dynamic>? next) {
    _level = next;
    _controller.add(null);
  }

  Future<void> closeController() => _controller.close();
}

void main() {
  group('RegistryVideoShelfSource suggested mode', () {
    test('empty storage returns level-matched suggested playlists respecting enabled and enablePending', () {
      final store = FakeKeyValueStore();
      final playlists = [
        _playlist(
          id: 'disabled-a1',
          enabled: false,
          cefrLevel: 'A1',
          items: const [
            VideoItem(videoId: 'aaaaaaaaaaa', title: 'Disabled', minutes: 5),
          ],
        ),
        _playlist(
          id: 'pending-a1',
          licenseStatus: LicenseStatus.personalUsePendingPermission,
          cefrLevel: 'A1',
          youTubePlaylistId: 'PLpendingA1List123',
          items: const [
            VideoItem(videoId: 'bbbbbbbbbbb', title: 'Pending', minutes: 4),
          ],
        ),
        _playlist(
          id: 'ccby-b2',
          cefrLevel: 'B2',
          accent: 'Mexico',
          youTubePlaylistId: 'PLccbyB2List1234',
          items: const [
            VideoItem(videoId: 'ccccccccccc', title: 'B2 One', minutes: 7),
            VideoItem(videoId: 'ddddddddddd', title: 'B2 Two', minutes: 3),
          ],
        ),
        _playlist(id: 'empty-a1', cefrLevel: 'A1', items: const []),
      ];

      final pendingOn = RegistryVideoShelfSource(
        store: store,
        progress: FakeProgressStore(json: '{"nivel":{"cefr":"A1"}}'),
        playlists: playlists,
        enablePending: true,
      );
      final dataOn = pendingOn.shelf;
      expect(dataOn.hasSaved, isFalse);
      expect(dataOn.cards.map((c) => c.id).toList(), ['pending-a1', 'ccby-b2']);
      expect(dataOn.cards.every((c) => c.suggested), isTrue);
      expect(dataOn.cards.first.kind, VideoShelfKind.playlist);
      expect(dataOn.cards.first.thumbnailVideoId, 'bbbbbbbbbbb');
      expect(dataOn.cards.first.openVideoId, 'bbbbbbbbbbb');
      expect(dataOn.cards.first.playlistId, 'PLpendingA1List123');
      expect(dataOn.cards.first.totalMinutes, 4);
      expect(dataOn.cards.first.videoCount, 1);
      expect(dataOn.cards.first.cefrLevel, 'A1');
      expect(dataOn.cards.first.accent, 'Spain');
      expect(
        () => dataOn.cards.add(dataOn.cards.first),
        throwsUnsupportedError,
      );

      final pendingOff = RegistryVideoShelfSource(
        store: store,
        progress: FakeProgressStore(json: '{"nivel":{"cefr":"A1"}}'),
        playlists: playlists,
        enablePending: false,
      );
      final dataOff = pendingOff.shelf;
      expect(dataOff.cards.map((c) => c.id).toList(), ['ccby-b2']);
      final b2Card = dataOff.cards.last;
      expect(b2Card.totalMinutes, 10);
      expect(b2Card.videoCount, 2);

      final allDisabled = RegistryVideoShelfSource(
        store: store,
        playlists: [
          _playlist(id: 'off', enabled: false),
          _playlist(
            id: 'pending-only',
            licenseStatus: LicenseStatus.personalUsePendingPermission,
          ),
        ],
        enablePending: false,
      );
      expect(allDisabled.shelf, VideoShelfData.empty);
    });

    test('only empty playlists yield the empty shelf', () {
      final source = RegistryVideoShelfSource(
        store: FakeKeyValueStore(),
        playlists: [_playlist(id: 'empty')],
      );
      expect(source.shelf, VideoShelfData.empty);
    });

    test('level matching never assumes A1 and re-ranks dynamically when ProgressStore updates', () async {
      final store = FakeKeyValueStore();
      final progress = _UnleveledProgressStore();
      addTearDown(progress.closeController);
      final playlists = [
        _playlist(id: 'empty-a1', cefrLevel: 'A1', items: const []),
        _playlist(
          id: 'b2-list',
          cefrLevel: 'B2',
          items: const [
            VideoItem(videoId: 'ccccccccccc', title: 'B2', minutes: 5),
          ],
        ),
        _playlist(
          id: 'a2-list',
          cefrLevel: 'A2',
          items: const [
            VideoItem(videoId: 'bbbbbbbbbbb', title: 'A2', minutes: 5),
          ],
        ),
        _playlist(
          id: 'a1-list',
          cefrLevel: 'A1',
          items: const [
            VideoItem(videoId: 'aaaaaaaaaaa', title: 'A1', minutes: 5),
          ],
        ),
      ];

      final source = RegistryVideoShelfSource(
        store: store,
        progress: progress,
        playlists: playlists,
      );

      // No CEFR level in progress -> never assumes A1: items with videos
      // keep registry order, empty playlists are omitted.
      expect(source.shelf.cards.map((c) => c.id).toList(), [
        'b2-list',
        'a2-list',
        'a1-list',
      ]);

      var changeCount = 0;
      final sub = source.changes.listen((_) => changeCount++);

      // Non-CEFR levelResult (stories count only) still does not assume A1.
      progress.setLevelResult(const {
        't': 1,
        'log': <Object>[],
        'historias': 2,
      });
      await Future<void>.delayed(Duration.zero);
      expect(changeCount, 1);
      expect(source.shelf.cards.map((c) => c.id).toList(), [
        'b2-list',
        'a2-list',
        'a1-list',
      ]);

      // Update to A1.
      progress.setLevelResult(const {'cefr': 'A1'});
      await Future<void>.delayed(Duration.zero);
      expect(changeCount, 2);
      expect(source.shelf.cards.map((c) => c.id).toList(), [
        'a1-list',
        'a2-list',
        'b2-list',
      ]);

      // Update to A2.
      progress.setLevelResult(const {'cefr': 'A2'});
      await Future<void>.delayed(Duration.zero);
      expect(changeCount, 3);
      expect(source.shelf.cards.map((c) => c.id).toList(), [
        'a2-list',
        'a1-list',
        'b2-list',
      ]);

      // Update to B2.
      progress.setLevelResult(const {'level': 'b2'});
      await Future<void>.delayed(Duration.zero);
      expect(changeCount, 4);
      expect(source.shelf.cards.map((c) => c.id).toList(), [
        'b2-list',
        'a2-list',
        'a1-list',
      ]);

      await sub.cancel();
    });

    test('filters suggested playlists by languageCode when provided', () {
      final store = FakeKeyValueStore();
      final playlists = [
        _playlist(
          id: 'es-1',
          language: 'es',
          items: const [
            VideoItem(videoId: 'aaaaaaaaaaa', title: 'ES', minutes: 5),
          ],
        ),
        _playlist(
          id: 'fr-1',
          language: 'fr',
          items: const [
            VideoItem(videoId: 'bbbbbbbbbbb', title: 'FR', minutes: 5),
          ],
        ),
      ];

      var lang = 'es';
      final source = RegistryVideoShelfSource(
        store: store,
        languageCode: () => lang,
        playlists: playlists,
      );
      expect(source.shelf.cards.map((c) => c.id).toList(), ['es-1']);

      lang = 'FR';
      expect(source.shelf.cards.map((c) => c.id).toList(), ['fr-1']);

      lang = 'de';
      expect(source.shelf, VideoShelfData.empty);
    });
  });

  group('RegistryVideoShelfSource saved mode', () {
    test(
      'maps known and unknown saved videos with watch progress metadata',
      () async {
        final store = FakeKeyValueStore();
        final shelf = VideoShelf(store);
        final watch = VideoWatchProgressStore(store);
        final playlists = [
          _playlist(
            id: 'pl-1',
            cefrLevel: 'A2',
            accent: 'Colombia',
            items: const [
              VideoItem(
                videoId: 'knownvid123',
                title: 'Known Video',
                minutes: 8,
                cefrLevel: 'B1',
              ),
            ],
          ),
        ];
        final source = RegistryVideoShelfSource(
          store: store,
          playlists: playlists,
        );

        await shelf.save(SavedKind.video, 'knownvid123', 100);
        await shelf.save(SavedKind.video, 'pastedvid12', 200);

        // Before any watch progress, unknown video has empty title & null durations.
        final initial = source.shelf;
        expect(initial.hasSaved, isTrue);
        expect(initial.cards, hasLength(2));

        final knownCard0 = initial.cards[0];
        expect(knownCard0.id, 'knownvid123');
        expect(knownCard0.kind, VideoShelfKind.video);
        expect(knownCard0.title, 'Known Video');
        expect(knownCard0.thumbnailVideoId, 'knownvid123');
        expect(knownCard0.openVideoId, 'knownvid123');
        expect(knownCard0.playlistId, isNull);
        expect(knownCard0.totalMinutes, 8);
        expect(knownCard0.watchedSeconds, isNull);
        expect(knownCard0.durationSeconds, isNull);
        expect(knownCard0.watchedMinutes, isNull);
        expect(knownCard0.cefrLevel, 'B1');
        expect(knownCard0.accent, 'Colombia');
        expect(knownCard0.suggested, isFalse);

        final unknownCard0 = initial.cards[1];
        expect(unknownCard0.id, 'pastedvid12');
        expect(unknownCard0.title, '');
        expect(unknownCard0.thumbnailVideoId, 'pastedvid12');
        expect(unknownCard0.openVideoId, 'pastedvid12');
        expect(unknownCard0.totalMinutes, isNull);
        expect(unknownCard0.suggested, isFalse);

        // Record watch progress for both.
        await watch.record(
          'knownvid123',
          watchedSeconds: 150,
          durationSeconds: 480,
        );
        await watch.record(
          'pastedvid12',
          watchedSeconds: 90,
          durationSeconds: 300,
          title: 'Pasted Title',
        );

        final updated = source.shelf;
        expect(updated.cards[0].watchedSeconds, 150);
        expect(updated.cards[0].durationSeconds, 480);
        expect(updated.cards[0].totalMinutes, 8);
        expect(updated.cards[0].watchedMinutes, 3);

        expect(updated.cards[1].title, 'Pasted Title');
        expect(updated.cards[1].watchedSeconds, 90);
        expect(updated.cards[1].durationSeconds, 300);
        expect(updated.cards[1].totalMinutes, 5);
        expect(updated.cards[1].watchedMinutes, 2);
      },
    );

    test(
      'maps known, disabled/unknown, and deduplicated saved playlists',
      () async {
        final store = FakeKeyValueStore();
        final shelf = VideoShelf(store);
        final places = PlaylistPlaceStore(store);
        final watch = VideoWatchProgressStore(store);
        final playlists = [
          _playlist(
            id: 'known-pl',
            title: 'Buena Gente',
            cefrLevel: 'A1',
            accent: 'Mexico',
            youTubePlaylistId: 'PLknownPlaylist123',
            items: const [
              VideoItem(videoId: 'vid00000001', title: 'Ep 1', minutes: 6),
              VideoItem(videoId: 'vid00000002', title: 'Ep 2', minutes: 7),
              VideoItem(videoId: 'vid00000003', title: 'Ep 3', minutes: 4),
            ],
          ),
          _playlist(
            id: 'disabled-pl',
            enabled: false,
            youTubePlaylistId: 'PLdisabledList123',
            items: const [
              VideoItem(videoId: 'vid00000009', title: 'Hidden', minutes: 5),
            ],
          ),
        ];

        final source = RegistryVideoShelfSource(
          store: store,
          playlists: playlists,
        );

        // Save both registry id and canonical YouTube list id -> deduplicated.
        await shelf.save(SavedKind.playlist, 'known-pl', 1);
        await shelf.save(SavedKind.playlist, 'PLknownPlaylist123', 2);
        // Saved disabled/unknown playlists still appear (kill switch ignored).
        await shelf.save(SavedKind.playlist, 'PLdisabledList123', 3);
        await shelf.save(SavedKind.playlist, 'PLunknownList1234', 4);

        var data = source.shelf;
        expect(data.hasSaved, isTrue);
        expect(data.cards, hasLength(3));

        final known = data.cards[0];
        expect(known.id, 'known-pl');
        expect(known.kind, VideoShelfKind.playlist);
        expect(known.title, 'Buena Gente');
        expect(known.playlistId, 'PLknownPlaylist123');
        expect(known.thumbnailVideoId, 'vid00000001');
        expect(known.openVideoId, 'vid00000001');
        expect(known.videoCount, 3);
        expect(known.totalMinutes, 17);
        expect(known.watchedCount, isNull);
        expect(known.watchedMinutes, isNull);
        expect(known.cefrLevel, 'A1');
        expect(known.accent, 'Mexico');
        expect(known.suggested, isFalse);

        final disabledSaved = data.cards[1];
        expect(disabledSaved.id, 'PLdisabledList123');
        expect(disabledSaved.title, '');
        expect(disabledSaved.thumbnailVideoId, isNull);
        expect(disabledSaved.openVideoId, isNull);
        expect(disabledSaved.playlistId, 'PLdisabledList123');
        expect(disabledSaved.suggested, isFalse);

        final unknownSaved = data.cards[2];
        expect(unknownSaved.id, 'PLunknownList1234');
        expect(unknownSaved.title, '');
        expect(unknownSaved.thumbnailVideoId, isNull);
        expect(unknownSaved.openVideoId, isNull);
        expect(unknownSaved.playlistId, 'PLunknownList1234');

        // Advance playlist place to item 3 (index 2) without any watch
        // records -> openVideoId updates, watchedCount stays null.
        await places.save('PLknownPlaylist123', 'vid00000003');
        data = source.shelf;
        final placedOnly = data.cards[0];
        expect(placedOnly.thumbnailVideoId, 'vid00000001');
        expect(placedOnly.openVideoId, 'vid00000003');
        expect(placedOnly.watchedCount, isNull);
        expect(placedOnly.watchedMinutes, isNull);

        // Recording watch progress sets watchedCount to the exact count of
        // videos with watch records in VideoWatchProgressStore.
        await watch.record(
          'vid00000001',
          watchedSeconds: 180,
          durationSeconds: 360,
        );

        data = source.shelf;
        var updatedKnown = data.cards[0];
        expect(updatedKnown.thumbnailVideoId, 'vid00000001');
        expect(updatedKnown.openVideoId, 'vid00000003');
        expect(updatedKnown.watchedCount, 1);
        expect(updatedKnown.watchedMinutes, 3);

        await watch.record(
          'vid00000002',
          watchedSeconds: 60,
          durationSeconds: 420,
        );

        data = source.shelf;
        updatedKnown = data.cards[0];
        expect(updatedKnown.openVideoId, 'vid00000003');
        expect(updatedKnown.watchedCount, 2);
        expect(updatedKnown.watchedMinutes, 4);
      },
    );

    test('saved playlist with 0-minute items and watch progress returns null totalMinutes without RangeError', () async {
      final store = FakeKeyValueStore();
      final shelf = VideoShelf(store);
      final watch = VideoWatchProgressStore(store);
      final playlists = [
        _playlist(
          id: 'zero-min-pl',
          title: 'Zero Minutes Playlist',
          youTubePlaylistId: 'PLzeroMinutes1234',
          items: const [
            VideoItem(videoId: 'vid00000001', title: 'Ep 1', minutes: 0),
            VideoItem(videoId: 'vid00000002', title: 'Ep 2', minutes: 0),
          ],
        ),
      ];
      final source = RegistryVideoShelfSource(
        store: store,
        playlists: playlists,
      );

      expect(source.shelf.hasSaved, isFalse);
      expect(source.shelf.cards.single.totalMinutes, isNull);

      await shelf.save(SavedKind.playlist, 'zero-min-pl', 1);
      await watch.record('vid00000001', watchedSeconds: 120);

      final data = source.shelf;
      expect(data, isNot(VideoShelfData.empty));
      expect(data.hasSaved, isTrue);
      expect(data.cards, hasLength(1));
      final card = data.cards.single;
      expect(card.id, 'zero-min-pl');
      expect(card.totalMinutes, isNull);
      expect(card.watchedMinutes, greaterThan(0));
      expect(card.watchedMinutes, 2);
    });
  });

  group('RegistryVideoShelfSource changes stream & resilience', () {
    test('broadcast changes stream notifies multiple listeners, handles cancel/relisten, ignores no-ops, and swallows progress errors', () async {
      final store = FakeKeyValueStore();
      final shelf = VideoShelf(store);
      final places = PlaylistPlaceStore(store);
      final watch = VideoWatchProgressStore(store);
      final brokenProgress = _BrokenProgressStore();
      addTearDown(brokenProgress.closeBroken);

      final source = RegistryVideoShelfSource(
        store: store,
        progress: brokenProgress,
      );

      var countA = 0;
      var countB = 0;
      final errors = <Object>[];
      final subA = source.changes.listen((_) => countA++, onError: errors.add);
      final subB = source.changes.listen((_) => countB++, onError: errors.add);

      // Save emits once.
      await shelf.save(SavedKind.video, 'aaaaaaaaaaa', 1);
      await Future<void>.delayed(Duration.zero);
      expect(countA, 1);
      expect(countB, 1);

      // Duplicate save is a no-op -> no emit.
      await shelf.save(SavedKind.video, 'aaaaaaaaaaa', 2);
      await Future<void>.delayed(Duration.zero);
      expect(countA, 1);

      // Playlist place save emits once; duplicate save is a no-op.
      await places.save('PLtestlist12345', 'aaaaaaaaaaa');
      await Future<void>.delayed(Duration.zero);
      expect(countA, 2);
      await places.save('PLtestlist12345', 'aaaaaaaaaaa');
      await Future<void>.delayed(Duration.zero);
      expect(countA, 2);

      // Watch progress record emits once; identical record is a no-op.
      await watch.record('aaaaaaaaaaa', watchedSeconds: 45);
      await Future<void>.delayed(Duration.zero);
      expect(countA, 3);
      await watch.record('aaaaaaaaaaa', watchedSeconds: 45);
      await Future<void>.delayed(Duration.zero);
      expect(countA, 3);

      // No-op remove does not emit; real remove emits.
      await shelf.remove(SavedKind.video, 'nonexistent');
      await Future<void>.delayed(Duration.zero);
      expect(countA, 3);
      await shelf.remove(SavedKind.video, 'aaaaaaaaaaa');
      await Future<void>.delayed(Duration.zero);
      expect(countA, 4);

      // Upstream progress error is swallowed, never forwarded.
      brokenProgress.emitError(StateError('boom'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, isEmpty);

      // Cancel all listeners, then re-listen.
      await subA.cancel();
      await subB.cancel();

      var countC = 0;
      final subC = source.changes.listen((_) => countC++);
      await shelf.save(SavedKind.video, 'bbbbbbbbbbb', 3);
      await Future<void>.delayed(Duration.zero);
      expect(countC, 1);
      await subC.cancel();
    });

    test('shelf never throws on throwing storage, corrupt JSON, throwing levelResult, or throwing languageCode', () {
      final throwingSource = RegistryVideoShelfSource(
        store: _ThrowingReadStore(),
      );
      expect(throwingSource.shelf, VideoShelfData.empty);

      final corruptStore = FakeKeyValueStore();
      corruptStore.write('saved', '{bad json');
      corruptStore.write('playlist_places', '[not a map]');
      corruptStore.write('watch_progress', '12345');

      final brokenProgress = _BrokenProgressStore();
      addTearDown(brokenProgress.closeBroken);

      final resilient = RegistryVideoShelfSource(
        store: corruptStore,
        progress: brokenProgress,
        languageCode: () => throw StateError('lang failed'),
        playlists: [
          _playlist(
            id: 'ok',
            items: const [
              VideoItem(videoId: 'aaaaaaaaaaa', title: 'Ok', minutes: 2),
            ],
          ),
        ],
      );

      final data = resilient.shelf;
      expect(data.hasSaved, isFalse);
      expect(data.cards.map((c) => c.id), ['ok']);
    });

    test('createVideoShelfSource factory supports storage:, videoStore:, and throws ArgumentError when both omitted', () async {
      expect(() => createVideoShelfSource(), throwsArgumentError);

      String? requestedSpace;
      final store = FakeKeyValueStore();
      final fromStorage = createVideoShelfSource(
        storage: (space) {
          requestedSpace = space;
          return store;
        },
      );
      expect(requestedSpace, videoStorageSpace);
      await VideoShelf(store).save(SavedKind.video, 'dQw4w9WgXcQ', 1);
      expect(fromStorage.shelf.hasSaved, isTrue);
      expect(fromStorage.shelf.cards.single.id, 'dQw4w9WgXcQ');

      final fromDirect = createVideoShelfSource(videoStore: store);
      expect(fromDirect.shelf.cards.single.id, 'dQw4w9WgXcQ');
    });
  });

  group('VideoScreen watch progress integration', () {
    testWidgets(
      'saving and playing/ending a video in VideoScreen updates VideoShelfSource and fires changes',
      (t) async {
        t.view.physicalSize = const Size(390, 1200);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final s = fakeServices();
        final shelfSource = createVideoShelfSource(
          storage: s.storage,
          progress: s.progress,
        );
        var changesFired = 0;
        final sub = shelfSource.changes.listen((_) => changesFired++);
        addTearDown(sub.cancel);

        late FakePlayer fakePlayer;
        await t.pumpWidget(
          MaterialApp(
            home: VideoScreen(
              services: s,
              videoId: 'dQw4w9WgXcQ',
              player: (id, {required captionLanguage, bool autoPlay = false}) =>
                  fakePlayer = FakePlayer(
                    id,
                    captionLanguage: captionLanguage,
                    autoPlay: autoPlay,
                  ),
            ),
          ),
        );
        await t.pumpAndSettle();

        // Save the video.
        await t.tap(find.byKey(const Key('video-save')));
        await t.pumpAndSettle();

        // Report playing metadata and advance position.
        fakePlayer.at = 62;
        fakePlayer.report(
          const VideoPlayback(
            state: VideoPlayState.playing,
            title: 'Spanish Listening Practice',
            duration: Duration(minutes: 3),
          ),
        );
        await t.pump(const Duration(milliseconds: 600));

        // End playback.
        fakePlayer.at = 180;
        fakePlayer.report(
          const VideoPlayback(
            state: VideoPlayState.ended,
            title: 'Spanish Listening Practice',
            duration: Duration(minutes: 3),
          ),
        );
        await t.pumpAndSettle();

        expect(changesFired, greaterThanOrEqualTo(2));
        final data = shelfSource.shelf;
        expect(data.hasSaved, isTrue);
        expect(data.cards, hasLength(1));
        final card = data.cards.single;
        expect(card.id, 'dQw4w9WgXcQ');
        expect(card.kind, VideoShelfKind.video);
        expect(card.title, 'Spanish Listening Practice');
        expect(card.durationSeconds, 180);
        expect(card.watchedSeconds, 180);
        expect(card.totalMinutes, 3);
        expect(card.watchedMinutes, 3);
      },
    );
  });
}
