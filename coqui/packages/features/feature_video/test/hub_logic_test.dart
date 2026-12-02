import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_video/src/learner.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/video_feed.dart';
import 'package:flutter_test/flutter_test.dart';

Playlist _p(
  String id, {
  String? listId,
  bool enabled = true,
  LicenseStatus status = LicenseStatus.ccBy,
  String level = 'A1',
  bool empty = false,
  List<VideoItem>? items,
}) => Playlist(
  id: id,
  title: id,
  creator: 'c',
  language: 'es',
  cefrLevel: level,
  accent: 'x',
  licenseStatus: status,
  creatorContact: 'c@example.test',
  attribution: 'a',
  enabled: enabled,
  youTubePlaylistId: listId,
  items: empty
      ? const []
      : items ??
            const [VideoItem(videoId: 'aaaaaaaaaaa', title: 'One', minutes: 1)],
);

void main() {
  group('playlistFor', () {
    final all = [
      _p('on', listId: 'PLfake_on'),
      _p('off', listId: 'PLfake_off', enabled: false),
      _p(
        'pend',
        listId: 'PLfake_pend',
        status: LicenseStatus.personalUsePendingPermission,
      ),
    ];

    test('matches the registry id', () {
      expect(playlistFor('on', all: all)?.id, 'on');
    });

    test('matches the YouTube list id', () {
      expect(playlistFor('PLfake_on', all: all)?.id, 'on');
    });

    test('a disabled playlist is null by either id', () {
      expect(playlistFor('off', all: all), isNull);
      expect(playlistFor('PLfake_off', all: all), isNull);
    });

    test('a pending playlist is null when pending is off, by either id', () {
      expect(playlistFor('pend', all: all, enablePending: false), isNull);
      expect(
        playlistFor('PLfake_pend', all: all, enablePending: false),
        isNull,
      );
      expect(playlistFor('pend', all: all)?.id, 'pend');
      expect(playlistFor('PLfake_pend', all: all)?.id, 'pend');
    });

    test('an unknown id is null', () {
      expect(playlistFor('nope', all: all), isNull);
    });
  });

  group('videoFor', () {
    final all = [
      _p(
        'on',
        items: const [
          VideoItem(videoId: 'vid_enabled1', title: 'Enabled One', minutes: 3),
        ],
      ),
      _p(
        'off',
        enabled: false,
        items: const [
          VideoItem(videoId: 'vid_disabled', title: 'Disabled One', minutes: 4),
        ],
      ),
      _p(
        'pend',
        status: LicenseStatus.personalUsePendingPermission,
        items: const [
          VideoItem(videoId: 'vid_pending1', title: 'Pending One', minutes: 5),
        ],
      ),
    ];

    test('finds a video in an enabled playlist', () {
      expect(videoFor('vid_enabled1', all: all)?.title, 'Enabled One');
    });

    test('returns null when its playlist has enabled: false', () {
      expect(videoFor('vid_disabled', all: all), isNull);
    });

    test('returns null for pending playlist when enablePending is false, finds when true', () {
      expect(videoFor('vid_pending1', all: all, enablePending: false), isNull);
      expect(
        videoFor('vid_pending1', all: all, enablePending: true)?.title,
        'Pending One',
      );
    });

    test('returns null for an unknown video id', () {
      expect(videoFor('vid_missing1', all: all), isNull);
    });
  });

  group('learnerCefrLevel', () {
    test('no recorded level is null, never an assumed A1', () {
      expect(learnerCefrLevel(null), isNull);
      expect(learnerCefrLevel({'cefr': 'Z9', 'level': 3}), isNull);
      expect(learnerCefrLevel({'t': 5}), isNull);
    });

    test('a finished level check (story count only) gives no CEFR level', () {
      // What the level check writes today: a time, a log, a story count.
      expect(
        learnerCefrLevel({'t': 1, 'log': <Object?>[], 'historias': 11}),
        isNull,
      );
    });

    test('reads cefr or level from the level-check result, upper-cased', () {
      expect(learnerCefrLevel({'cefr': 'b1'}), 'B1');
      expect(learnerCefrLevel({'level': 'A2'}), 'A2');
    });
  });

  group('knownWordsFrom', () {
    test('a word heard once but never answered right is not known', () {
      final p = FakeProgressStore(clock: FakeClock());
      p.heard('perro');
      p.answer('gato', Skill.mouth, ok: false);
      p.answer('casa', Skill.ear, ok: true);
      p.answer('sol', Skill.mouth, ok: true);
      final n = Language.spanish.normalize;
      expect(knownWordsFrom(p.words, n), {'casa', 'sol'});
      expect(seenWordsFrom(p.words, n), {'perro', 'gato', 'casa', 'sol'});
    });
  });

  group('rankFeed', () {
    test('no learner level: % known alone, levels play no part', () {
      final out = rankFeed([
        FeedEntry(playlist: _p('b2', level: 'B2')),
        FeedEntry(playlist: _p('empty', level: 'A1', empty: true)),
        FeedEntry(playlist: _p('a1', level: 'A1')),
        FeedEntry(playlist: _p('far', level: 'A1'), knownPercent: 40),
        FeedEntry(playlist: _p('near', level: 'C1'), knownPercent: 97),
      ], null);
      expect(out.map((e) => e.playlist.id), [
        'near',
        'far',
        'b2',
        'a1',
        'empty',
      ]);
    });

    test('scored come before unscored, best fit first', () {
      final out = rankFeed([
        FeedEntry(playlist: _p('plain', level: 'A1')),
        FeedEntry(playlist: _p('far'), knownPercent: 60),
        FeedEntry(playlist: _p('near'), knownPercent: 96),
      ], 'A1');
      expect(out.map((e) => e.playlist.id), ['near', 'far', 'plain']);
    });

    test('equal level distance: empty playlists go after ones with items', () {
      final out = rankFeed([
        FeedEntry(playlist: _p('empty', empty: true)),
        FeedEntry(playlist: _p('full')),
      ], 'A1');
      expect(out.map((e) => e.playlist.id), ['full', 'empty']);
    });

    test('closer level wins before emptiness', () {
      final out = rankFeed([
        FeedEntry(playlist: _p('b1', level: 'B1')),
        FeedEntry(playlist: _p('a1', level: 'A1', empty: true)),
      ], 'A1');
      expect(out.map((e) => e.playlist.id), ['a1', 'b1']);
    });
  });
}
