import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/bundled_transcripts.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:flutter_test/flutter_test.dart';

Playlist _p(
  String id, {
  bool enabled = true,
  LicenseStatus status = LicenseStatus.ccBy,
  List<VideoItem> items = const [],
}) => Playlist(
  id: id,
  title: id,
  creator: 'c',
  language: 'es',
  cefrLevel: 'A1',
  accent: 'x',
  licenseStatus: status,
  creatorContact: 'c@example.test',
  attribution: 'a',
  enabled: enabled,
  items: items,
);

void main() {
  final all = [
    _p('cc'),
    _p('pending', status: LicenseStatus.personalUsePendingPermission),
    _p('licensed', status: LicenseStatus.licensed),
    _p('off', enabled: false),
    _p('empty', items: const []),
  ];

  test('enabled: false removes one playlist', () {
    final ids = enabledPlaylists(all: all).map((p) => p.id);
    expect(ids, ['cc', 'pending', 'licensed', 'empty']);
  });

  test('master switch drops pending, keeps ccBy and licensed', () {
    final ids = enabledPlaylists(
      all: all,
      enablePending: false,
    ).map((p) => p.id);
    expect(ids, ['cc', 'licensed', 'empty']);
  });

  test('playlistById: disabled or switched-off is null, others found', () {
    expect(playlistById('off', all: all), isNull);
    expect(playlistById('pending', all: all)?.id, 'pending');
    expect(playlistById('pending', all: all, enablePending: false), isNull);
    expect(playlistById('cc', all: all, enablePending: false)?.id, 'cc');
    expect(playlistById('nope', all: all), isNull);
  });

  test('a playlist with no items is fine', () {
    final p = playlistById('empty', all: all)!;
    expect(p.items, isEmpty);
    expect(p.indexOf('x'), -1);
  });

  test('the real kPlaylists with pending off: no pending survives', () {
    final left = enabledPlaylists(enablePending: false);
    expect(
      left.where(
        (p) => p.licenseStatus == LicenseStatus.personalUsePendingPermission,
      ),
      isEmpty,
    );
    for (final p in kPlaylists) {
      if (p.licenseStatus == LicenseStatus.personalUsePendingPermission) {
        expect(playlistById(p.id, enablePending: false), isNull);
      }
    }
    expect(
      enabledPlaylists().length,
      kPlaylists.where((p) => p.enabled).length,
    );
  });

  test('real playlists have unique ids', () {
    final ids = kPlaylists.map((p) => p.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('every seeded playlist has no items or only non-empty video ids', () {
    for (final p in kPlaylists) {
      for (final v in p.items) {
        expect(v.videoId, isNotEmpty, reason: p.id);
      }
    }
  });

  test('flipping one enabled to false hides it from list and lookup', () {
    final on = [_p('a'), _p('b')];
    final flipped = [_p('a'), _p('b', enabled: false)];
    expect(enabledPlaylists(all: on).map((p) => p.id), ['a', 'b']);
    expect(enabledPlaylists(all: flipped).map((p) => p.id), ['a']);
    expect(playlistById('b', all: on)?.id, 'b');
    expect(playlistById('b', all: flipped), isNull);
  });

  test('every seeded youTubePlaylistId is one of the two verified ids', () {
    const verified = {
      'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
      'PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO',
    };
    for (final p in kPlaylists) {
      final id = p.youTubePlaylistId;
      expect(id == null || verified.contains(id), isTrue, reason: p.id);
    }
  });

  test('the two verified playlists list their real videos', () {
    final valid = RegExp(r'^[A-Za-z0-9_-]{11}$');
    final sp = playlistFor('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U')!;
    final kerry = playlistFor('PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO')!;
    expect(sp.items, hasLength(9));
    expect(sp.items.first.videoId, 'LtCorVH5ukU');
    expect(kerry.items, hasLength(61));
    expect(kerry.items.first.videoId, 'vAqMBNWYvW0');
    for (final p in kPlaylists) {
      // Only a playlist with a verified list= id may have videos.
      if (p.youTubePlaylistId == null) expect(p.items, isEmpty, reason: p.id);
      final ids = <String>{};
      for (final v in p.items) {
        expect(valid.hasMatch(v.videoId), isTrue, reason: v.videoId);
        expect(ids.add(v.videoId), isTrue, reason: 'repeated ${v.videoId}');
        expect(v.title.trim(), isNotEmpty);
        expect(v.minutes, greaterThan(0));
      }
    }
  });

  test(
    'every bundled transcriptAsset loads cleanly and parses into cues',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final sp = playlistFor('PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U')!;
      final kerry = playlistFor('PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO')!;

      final spWithAssets = sp.items
          .where((v) => v.transcriptAsset != null)
          .toList();
      final kerryWithAssets = kerry.items
          .where((v) => v.transcriptAsset != null)
          .toList();
      expect(spWithAssets.length, greaterThanOrEqualTo(8));
      expect(kerryWithAssets.length, greaterThanOrEqualTo(4));

      for (final p in kPlaylists) {
        for (final v in p.items) {
          final asset = v.transcriptAsset;
          if (asset == null) continue;
          expect(
            asset,
            'packages/feature_video/assets/transcripts/${v.videoId}.vtt',
          );
          final raw = await loadBundledTranscript(asset);
          expect(raw, isNotNull, reason: 'missing asset $asset');
          expect(
            parseSubtitles(raw!),
            isNotEmpty,
            reason: 'no parsed cues in $asset',
          );
        }
      }
    },
  );
}
