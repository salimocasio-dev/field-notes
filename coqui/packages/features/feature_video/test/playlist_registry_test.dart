import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:flutter_test/flutter_test.dart';

Playlist _p(
  String id, {
  bool enabled = true,
  LicenseStatus status = LicenseStatus.ccBy,
  List<PlaylistVideo> items = const [],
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
}
