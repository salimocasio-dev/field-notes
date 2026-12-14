import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/videos_screen.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _hasPersonalDefine = bool.hasEnvironment('COQUI_PERSONAL_TRANSCRIPTS');
const _fakeVideo = 'aaaaaaaaaaa';
const _fakeList = 'PLfakefakefake';

Playlist _list(
  String id, {
  String level = 'A1',
  bool enabled = true,
  LicenseStatus status = LicenseStatus.ccBy,
  List<VideoItem>? items,
  String? listId,
}) => Playlist(
  id: id,
  title: 'Title $id',
  creator: 'Creator $id',
  language: 'es',
  cefrLevel: level,
  accent: 'Accent $id',
  licenseStatus: status,
  creatorContact: 'c@example.test',
  attribution: 'Attribution $id',
  enabled: enabled,
  youTubePlaylistId: listId,
  items:
      items ??
      [
        VideoItem(
          videoId: 'v${id.padRight(10, 'x')}'.substring(0, 11),
          title: 'T',
          minutes: 3,
        ),
      ],
);

/// Progress store stub whose [levelResult] is fixed to [levelResultOverride],
/// decoupling no-CEFR-level tests from [FakeProgressStore]'s default `nivel`.
class _NoLevelProgressStore extends FakeProgressStore {
  _NoLevelProgressStore({super.clock, this.levelResultOverride});

  final Map<String, dynamic>? levelResultOverride;

  @override
  Map<String, dynamic>? get levelResult => levelResultOverride;
}

void main() {
  late FakeNavigator nav;
  late FakeProgressStore progress;
  late FakeClock clock;
  late FakeKeyValueStore store;
  late Services s;

  setUp(() {
    clock = FakeClock();
    nav = FakeNavigator();
    progress = FakeProgressStore(clock: clock);
    store = FakeKeyValueStore();
    s = fakeServices(
      clock: clock,
      progress: progress,
      nav: nav,
      storage: (space) => space == 'video' ? store : FakeKeyValueStore(),
    );
  });

  Future<void> show(
    WidgetTester t, {
    Services? services,
    List<Playlist> playlists = const [],
    bool enablePending = true,
    bool personalUseTranscripts = kPersonalUseTranscripts,
    TranscriptLoader? load,
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: VideosScreen(
          services: services ?? s,
          playlists: playlists,
          enablePending: enablePending,
          personalUseTranscripts: personalUseTranscripts,
          loadTranscript: load,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> paste(WidgetTester t, String text, String button) async {
    await t.enterText(find.byKey(const Key('videos-link')), text);
    await t.pump();
    await t.tap(find.byKey(Key(button)));
    await t.pumpAndSettle();
  }

  testWidgets(
    'hub shows only Open button and helper hint under the link field',
    (t) async {
      await show(t);
      expect(find.byKey(const Key('videos-open')), findsOneWidget);
      expect(find.byKey(const Key('videos-save')), findsNothing);
      expect(find.byKey(const Key('videos-hint')), findsOneWidget);
      expect(find.text(VideoWording.hubHint), findsOneWidget);
    },
  );

  testWidgets('a video link opens that video', (t) async {
    await show(t);
    await paste(t, 'https://youtu.be/$_fakeVideo', 'videos-open');
    expect(nav.last, const VideoRoute(_fakeVideo));
  });

  testWidgets('a watch link with a list carries the playlist id', (t) async {
    await show(t);
    await paste(
      t,
      'https://www.youtube.com/watch?v=$_fakeVideo&list=$_fakeList',
      'videos-open',
    );
    expect(nav.last, const VideoRoute(_fakeVideo, playlistId: _fakeList));
  });

  testWidgets('a bad link shows a plain line and goes nowhere', (t) async {
    await show(t);
    await paste(t, 'not a link', 'videos-open');
    expect(nav.routes, isEmpty);
    final line = t.widget<Text>(find.byKey(const Key('videos-line')));
    expect(line.data, VideoWording.badLink);
    expect(line.style!.color, NocheColors.label);
  });

  testWidgets(
    'a playlist-only link navigates to PlaylistRoute and does not auto-save',
    (t) async {
      await show(t);
      await paste(
        t,
        'https://www.youtube.com/playlist?list=$_fakeList',
        'videos-open',
      );
      expect(nav.routes, [const PlaylistRoute(_fakeList)]);
      expect(find.byKey(const Key('playlist-list')), findsNothing);
      expect(store.values['saved'], isNull);
    },
  );

  testWidgets(
    'a playlist link the registry knows navigates to PlaylistRoute with its canonical id',
    (t) async {
      final p = _list('known', listId: _fakeList);
      await show(t, playlists: [p]);
      await paste(
        t,
        'https://www.youtube.com/playlist?list=$_fakeList',
        'videos-open',
      );
      expect(nav.routes, [const PlaylistRoute(_fakeList)]);
      expect(find.byKey(const Key('playlist-list')), findsNothing);
    },
  );

  testWidgets('no recorded level: no A1 is assumed, registry order kept', (
    t,
  ) async {
    final noLevel = _NoLevelProgressStore(
      clock: clock,
      levelResultOverride: const {'t': 1, 'log': <Object?>[], 'historias': 2},
    );
    final noLevelServices = fakeServices(
      clock: clock,
      progress: noLevel,
      nav: nav,
      storage: (space) => space == 'video' ? store : FakeKeyValueStore(),
    );
    expect(noLevel.levelResult?['cefr'], isNull);
    expect(noLevel.levelResult?['level'], isNull);
    await show(
      t,
      services: noLevelServices,
      playlists: [
        _list('bee', level: 'B1'),
        _list('aye', level: 'A1'),
      ],
    );
    final a = t.getTopLeft(find.byKey(const Key('videos-card-aye'))).dy;
    final b = t.getTopLeft(find.byKey(const Key('videos-card-bee'))).dy;
    expect(b, lessThan(a));
  });

  testWidgets('null levelResult: no A1 is assumed, registry order kept', (
    t,
  ) async {
    final noLevel = _NoLevelProgressStore(clock: clock);
    final noLevelServices = fakeServices(
      clock: clock,
      progress: noLevel,
      nav: nav,
      storage: (space) => space == 'video' ? store : FakeKeyValueStore(),
    );
    expect(noLevel.levelResult, isNull);
    await show(
      t,
      services: noLevelServices,
      playlists: [
        _list('bee', level: 'B1'),
        _list('aye', level: 'A1'),
      ],
    );
    final a = t.getTopLeft(find.byKey(const Key('videos-card-aye'))).dy;
    final b = t.getTopLeft(find.byKey(const Key('videos-card-bee'))).dy;
    expect(b, lessThan(a));
  });

  testWidgets('a recorded A1 level puts A1 before B1', (t) async {
    progress.import('{"nivel": {"cefr": "A1"}}');
    expect(progress.levelResult?['cefr'], 'A1');
    await show(
      t,
      playlists: [
        _list('bee', level: 'B1'),
        _list('aye', level: 'A1'),
      ],
    );
    final a = t.getTopLeft(find.byKey(const Key('videos-card-aye'))).dy;
    final b = t.getTopLeft(find.byKey(const Key('videos-card-bee'))).dy;
    expect(a, lessThan(b));
    expect(find.text('Title aye'), findsOneWidget);
    expect(find.text('Creator aye'), findsOneWidget);
    expect(find.text('Level A1 · Accent aye'), findsOneWidget);
    expect(find.text('Attribution aye'), findsOneWidget);
  });

  testWidgets('a card navigates to PlaylistRoute with the playlist id', (
    t,
  ) async {
    final p = _list('aye');
    await show(t, playlists: [p]);
    await t.tap(find.byKey(const Key('videos-card-aye')));
    await t.pumpAndSettle();
    expect(nav.routes, [const PlaylistRoute('aye')]);
    expect(find.byKey(const Key('playlist-list')), findsNothing);
  });

  testWidgets('A1 suggestions omit empty playlists', (t) async {
    progress.import('{"nivel": {"cefr": "A1"}}');
    final a1 = enabledPlaylists().where((p) => p.cefrLevel == 'A1').toList();
    await show(t, playlists: a1);
    for (final p in a1) {
      expect(
        find.byKey(Key('videos-card-${p.id}')),
        p.items.isEmpty ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('an empty playlist stays saved but is never suggested', (
    t,
  ) async {
    await VideoShelf(store).save(SavedKind.playlist, 'none', 1);
    await show(t, playlists: [_list('none', items: const [])]);
    expect(find.byKey(const Key('videos-card-none')), findsNothing);
    expect(find.text(VideoWording.noSuggestions), findsOneWidget);
    await t.tap(find.byKey(const Key('videos-saved-playlist-none')));
    expect(nav.routes, [const PlaylistRoute('none')]);
  });

  testWidgets('transcripts score, badge and sort best fit first', (t) async {
    for (final w in ['a', 'b']) {
      progress.answer(w, Skill.ear, ok: true);
    }
    final far = _list(
      'far',
      items: const [
        VideoItem(
          videoId: 'fffffffffff',
          title: 'F',
          minutes: 1,
          transcriptAsset: 'far.txt',
        ),
      ],
    );
    final near = _list(
      'near',
      level: 'B1',
      items: const [
        VideoItem(
          videoId: 'nnnnnnnnnnn',
          title: 'N',
          minutes: 1,
          transcriptAsset: 'near.txt',
        ),
      ],
    );
    final loads = {
      'far.txt': 'a b c d',
      // 40 tokens, 1 unknown: 97.5 per cent.
      'near.txt': '${'a ' * 39}c',
    };
    await show(t, playlists: [far, near], load: (a) async => loads[a]);
    expect(find.text('98% known'), findsOneWidget);
    expect(find.text('50% known'), findsOneWidget);
    expect(
      t.getTopLeft(find.byKey(const Key('videos-card-near'))).dy,
      lessThan(t.getTopLeft(find.byKey(const Key('videos-card-far'))).dy),
    );
  });

  testWidgets('a word only heard does not count toward % known', (t) async {
    progress.answer('a', Skill.ear, ok: true);
    progress.heard('b');
    final one = _list(
      'one',
      items: const [
        VideoItem(
          videoId: 'ooooooooooo',
          title: 'O',
          minutes: 1,
          transcriptAsset: 'one.txt',
        ),
      ],
    );
    await show(t, playlists: [one], load: (a) async => 'a b');
    expect(find.text('50% known'), findsOneWidget);
  });

  testWidgets('no loader means no badge', (t) async {
    await show(t, playlists: [_list('aye')]);
    expect(find.textContaining('% known'), findsNothing);
  });

  testWidgets(
    'cached WebVTT transcript in video storage scores and ranks even when loadTranscript is null',
    (t) async {
      progress.answer('casa', Skill.ear, ok: true);
      final far = _list(
        'far',
        items: const [
          VideoItem(videoId: 'fffffffffff', title: 'F', minutes: 1),
        ],
      );
      final near = _list(
        'near',
        level: 'B1',
        items: const [
          VideoItem(videoId: 'nnnnnnnnnnn', title: 'N', minutes: 1),
        ],
      );
      final transcripts = TranscriptStore(store);
      await transcripts.save(
        'fffffffffff',
        'WEBVTT\n\n00:00:00.000 --> 00:00:02.000\ncasa perro\n',
      );
      await transcripts.save(
        'nnnnnnnnnnn',
        'WEBVTT\n\n00:00:00.000 --> 00:00:05.000\n${'casa ' * 39}perro\n',
      );

      await show(t, playlists: [far, near]);

      expect(find.text('98% known'), findsOneWidget);
      expect(find.text('50% known'), findsOneWidget);
      expect(
        t.getTopLeft(find.byKey(const Key('videos-card-near'))).dy,
        lessThan(t.getTopLeft(find.byKey(const Key('videos-card-far'))).dy),
      );
    },
  );

  testWidgets('kill switches hide registry playlists, not saved videos', (
    t,
  ) async {
    await store.write(
      'saved',
      '[{"kind":"video","id":"$_fakeVideo","savedAt":1}]',
    );
    await show(
      t,
      enablePending: false,
      playlists: [
        _list('off', enabled: false),
        _list('pending', status: LicenseStatus.personalUsePendingPermission),
        _list('ok'),
      ],
    );
    expect(find.byKey(const Key('videos-card-off')), findsNothing);
    expect(find.byKey(const Key('videos-card-pending')), findsNothing);
    expect(find.byKey(const Key('videos-card-ok')), findsOneWidget);
    expect(
      find.byKey(const Key('videos-saved-video-$_fakeVideo')),
      findsOneWidget,
    );
    await t.tap(find.byKey(const Key('videos-saved-video-$_fakeVideo')));
    await t.pump();
    expect(nav.last, const VideoRoute(_fakeVideo));
  });

  testWidgets('seeded saved items can be removed from the shelf', (t) async {
    await VideoShelf(store).save(SavedKind.video, _fakeVideo, 1);
    await show(t);
    expect(
      find.byKey(const Key('videos-saved-video-$_fakeVideo')),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('videos-remove-video-$_fakeVideo')));
    await t.pumpAndSettle();
    expect(store.values['saved'], '[]');
    expect(
      find.byKey(const Key('videos-saved-video-$_fakeVideo')),
      findsNothing,
    );
  });

  testWidgets('saved known video shows its title and opens it', (t) async {
    const knownId = 'kkkkkkkkkkk';
    const knownTitle = 'Buena Gente Episode 1';
    final p = _list(
      'known',
      items: const [VideoItem(videoId: knownId, title: knownTitle, minutes: 5)],
    );
    await VideoShelf(store).save(SavedKind.video, knownId, 1);
    await show(t, playlists: [p]);

    final rowFinder = find.byKey(const Key('videos-saved-video-$knownId'));
    expect(rowFinder, findsOneWidget);
    expect(
      find.descendant(of: rowFinder, matching: find.text(knownTitle)),
      findsOneWidget,
    );
    expect(find.text('${VideoWording.savedVideo} · $knownId'), findsNothing);
    expect(find.text(knownId), findsNothing);

    await t.tap(rowFinder);
    await t.pump();
    expect(nav.last, const VideoRoute(knownId));
  });

  testWidgets(
    'kill switch hides title of saved video from hidden playlist, still opens',
    (t) async {
      const hiddenPendId = 'ppppppppppp';
      const hiddenPendTitle = 'Hidden Pending Title';
      const hiddenOffId = 'ooooooooooo';
      const hiddenOffTitle = 'Hidden Disabled Title';
      await store.write(
        'saved',
        '[{"kind":"video","id":"$hiddenPendId","savedAt":1},'
            '{"kind":"video","id":"$hiddenOffId","savedAt":2}]',
      );
      await show(
        t,
        enablePending: false,
        playlists: [
          _list(
            'pend',
            status: LicenseStatus.personalUsePendingPermission,
            items: const [
              VideoItem(
                videoId: hiddenPendId,
                title: hiddenPendTitle,
                minutes: 3,
              ),
            ],
          ),
          _list(
            'off',
            enabled: false,
            items: const [
              VideoItem(
                videoId: hiddenOffId,
                title: hiddenOffTitle,
                minutes: 3,
              ),
            ],
          ),
        ],
      );

      expect(find.text(hiddenPendTitle), findsNothing);
      expect(find.text(hiddenOffTitle), findsNothing);
      expect(
        find.text('${VideoWording.savedVideo} · $hiddenPendId'),
        findsOneWidget,
      );
      expect(
        find.text('${VideoWording.savedVideo} · $hiddenOffId'),
        findsOneWidget,
      );

      await t.tap(find.byKey(const Key('videos-saved-video-$hiddenPendId')));
      await t.pump();
      expect(nav.last, const VideoRoute(hiddenPendId));

      await t.tap(find.byKey(const Key('videos-saved-video-$hiddenOffId')));
      await t.pump();
      expect(nav.last, const VideoRoute(hiddenOffId));
    },
  );

  testWidgets(
    'saved known playlist shows its title and navigates to PlaylistRoute',
    (t) async {
      final p = _list('known', listId: _fakeList);
      await VideoShelf(store).save(SavedKind.playlist, _fakeList, 1);
      await show(t, playlists: [p]);

      final rowFinder = find.byKey(
        const Key('videos-saved-playlist-$_fakeList'),
      );
      expect(rowFinder, findsOneWidget);
      expect(
        find.descendant(of: rowFinder, matching: find.text('Title known')),
        findsOneWidget,
      );
      expect(
        find.text('${VideoWording.savedPlaylist} · $_fakeList'),
        findsNothing,
      );

      await t.tap(rowFinder);
      await t.pumpAndSettle();
      expect(nav.routes, [const PlaylistRoute(_fakeList)]);
      expect(find.byKey(const Key('playlist-list')), findsNothing);
    },
  );

  testWidgets(
    'saved unknown video and unknown playlist fall back to id label',
    (t) async {
      final shelf = VideoShelf(store);
      await shelf.save(SavedKind.video, _fakeVideo, 1);
      await shelf.save(SavedKind.playlist, _fakeList, 2);
      await show(t);
      expect(
        find.text('${VideoWording.savedVideo} · $_fakeVideo'),
        findsOneWidget,
      );
      expect(
        find.text('${VideoWording.savedPlaylist} · $_fakeList'),
        findsOneWidget,
      );
    },
  );

  testWidgets('opening a bad link shows badLink and keeps text in the box', (
    t,
  ) async {
    await show(t);
    await paste(t, 'not a link', 'videos-open');
    expect(find.text(VideoWording.badLink), findsOneWidget);
    expect(
      t
          .widget<TextField>(find.byKey(const Key('videos-link')))
          .controller!
          .text,
      'not a link',
    );
  });

  testWidgets('typing after bad link clears the error line', (t) async {
    await show(t);
    await paste(t, 'not a link', 'videos-open');
    expect(find.text(VideoWording.badLink), findsOneWidget);

    await t.enterText(find.byKey(const Key('videos-link')), 'a');
    await t.pump();
    expect(find.byKey(const Key('videos-line')), findsNothing);
    expect(find.text(VideoWording.badLink), findsNothing);
  });

  testWidgets(
    'saved shelf appears between link box and suggested section and hides when empty',
    (t) async {
      await VideoShelf(store).save(SavedKind.video, _fakeVideo, 1);
      await show(t, playlists: [_list('aye')]);
      final savedSection = find.byKey(const Key('videos-saved-section'));
      expect(savedSection, findsOneWidget);

      final linkBottom = t
          .getBottomLeft(find.byKey(const Key('videos-link')))
          .dy;
      final savedTop = t.getTopLeft(savedSection).dy;
      final suggestedTop = t
          .getTopLeft(find.byKey(const Key('videos-suggested-section')))
          .dy;
      expect(savedTop, greaterThan(linkBottom));
      expect(savedTop, lessThan(suggestedTop));

      await t.tap(find.byKey(const Key('videos-remove-video-$_fakeVideo')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('videos-saved-section')), findsNothing);
    },
  );

  testWidgets('the footer shows the YouTube and Google lines', (t) async {
    await show(t);
    await t.scrollUntilVisible(
      find.text(VideoWording.googlePrivacy),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(VideoWording.youTubeTerms), findsOneWidget);
    expect(find.text(VideoWording.googlePrivacy), findsOneWidget);
  });

  group('personalUseTranscripts scoring gate', () {
    testWidgets(
      'personalUseTranscripts: false skips pending bundled assets while ccBy, licensed, and learner-cached tracks still score',
      (t) async {
        progress.answer('a', Skill.ear, ok: true);
        final pendingBundled = _list(
          'pend-bundled',
          status: LicenseStatus.personalUsePendingPermission,
          items: const [
            VideoItem(
              videoId: 'pppppppppp1',
              title: 'Pending Bundled',
              minutes: 2,
              transcriptAsset: 'pending.vtt',
            ),
          ],
        );
        final pendingCached = _list(
          'pend-cached',
          status: LicenseStatus.personalUsePendingPermission,
          items: const [
            VideoItem(
              videoId: 'pppppppppp2',
              title: 'Pending Cached',
              minutes: 2,
              transcriptAsset: 'pending-cached.vtt',
            ),
          ],
        );
        final cc = _list(
          'cc',
          status: LicenseStatus.ccBy,
          items: const [
            VideoItem(
              videoId: 'ccccccccccc',
              title: 'CC',
              minutes: 2,
              transcriptAsset: 'cc.vtt',
            ),
          ],
        );
        final licensed = _list(
          'lic',
          status: LicenseStatus.licensed,
          items: const [
            VideoItem(
              videoId: 'lllllllllll',
              title: 'Licensed',
              minutes: 2,
              transcriptAsset: 'licensed.vtt',
            ),
          ],
        );

        await TranscriptStore(store).save(
          'pppppppppp2',
          'WEBVTT\n\n00:00:00.000 --> 00:00:02.000\na b c d\n',
        );

        final loaded = <String>[];
        await show(
          t,
          playlists: [pendingBundled, pendingCached, cc, licensed],
          personalUseTranscripts: false,
          load: (asset) async {
            loaded.add(asset);
            return switch (asset) {
              'cc.vtt' => 'a b',
              'licensed.vtt' => 'a a a b',
              _ => 'a b c',
            };
          },
        );

        expect(loaded, unorderedEquals(['cc.vtt', 'licensed.vtt']));
        expect(
          find.descendant(
            of: find.byKey(const Key('videos-card-pend-bundled')),
            matching: find.textContaining('% known'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('videos-card-pend-cached')),
            matching: find.text('25% known'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('videos-card-cc')),
            matching: find.text('50% known'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('videos-card-lic')),
            matching: find.text('75% known'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'personalUseTranscripts: true loads pending bundled assets and shows % known',
      (t) async {
        progress.answer('a', Skill.ear, ok: true);
        final pending = _list(
          'pend',
          status: LicenseStatus.personalUsePendingPermission,
          items: const [
            VideoItem(
              videoId: 'pppppppppp1',
              title: 'Pending',
              minutes: 2,
              transcriptAsset: 'pending.vtt',
            ),
          ],
        );

        final loaded = <String>[];
        await show(
          t,
          playlists: [pending],
          personalUseTranscripts: true,
          load: (asset) async {
            loaded.add(asset);
            return 'a b';
          },
        );

        expect(loaded, ['pending.vtt']);
        expect(
          find.descendant(
            of: find.byKey(const Key('videos-card-pend')),
            matching: find.text('50% known'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('default VideosScreen obeys kPersonalUseTranscripts', (
      t,
    ) async {
      if (!_hasPersonalDefine) {
        expect(kPersonalUseTranscripts, isFalse);
      }
      progress.answer('a', Skill.ear, ok: true);
      final pending = _list(
        'pend-default',
        status: LicenseStatus.personalUsePendingPermission,
        items: const [
          VideoItem(
            videoId: 'pppppppppp1',
            title: 'Pending',
            minutes: 2,
            transcriptAsset: 'pending.vtt',
          ),
        ],
      );

      final loaded = <String>[];
      await show(
        t,
        playlists: [pending],
        load: (asset) async {
          loaded.add(asset);
          return 'a b';
        },
      );

      expect(loaded, kPersonalUseTranscripts ? ['pending.vtt'] : isEmpty);
      expect(
        find.descendant(
          of: find.byKey(const Key('videos-card-pend-default')),
          matching: find.text('50% known'),
        ),
        kPersonalUseTranscripts ? findsOneWidget : findsNothing,
      );
    });
  });

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets(
      'regional subtitle wraps cleanly without truncation at ${size.width.toInt()}x${size.height.toInt()}',
      (t) async {
        const guanajuato = Playlist(
          id: 'bg',
          title: 'Buena Gente, season 1',
          creator: 'Spanish Playground',
          language: 'es',
          cefrLevel: 'A1',
          accent: 'Mexico (Guanajuato)',
          licenseStatus: LicenseStatus.ccBy,
          creatorContact: 'c@example.test',
          attribution: 'Spanish Playground, spanishplayground.net',
          enabled: true,
          items: [
            VideoItem(videoId: 'aaaaaaaaaaa', title: 'Episode 1', minutes: 6),
          ],
        );

        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        await t.pumpWidget(
          MaterialApp(
            home: VideosScreen(services: s, playlists: const [guanajuato]),
          ),
        );
        await t.pumpAndSettle();

        final subtitleFinder = find.byKey(
          const Key('videos-card-level-accent-bg'),
        );
        expect(subtitleFinder, findsOneWidget);
        final subtitle = t.widget<Text>(subtitleFinder);
        expect(subtitle.data, 'Level A1 · Mexico (Guanajuato)');
        expect(subtitle.maxLines, isNull);
        expect(subtitle.overflow, isNull);

        final rect = t.getRect(subtitleFinder);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(t.takeException(), isNull);
      },
    );
  }
}
