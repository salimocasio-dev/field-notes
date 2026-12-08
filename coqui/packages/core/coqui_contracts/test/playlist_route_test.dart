import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

void main() {
  group('PlaylistRoute', () {
    test('compares by value, formats toString and belongs to AppRoute', () {
      const AppRoute route = PlaylistRoute('PLabc123');
      expect(route, const PlaylistRoute('PLabc123'));
      expect(route.hashCode, const PlaylistRoute('PLabc123').hashCode);
      expect('$route', 'PlaylistRoute(PLabc123)');
    });

    test('a runtime-built instance equals the const one', () {
      final runtime = PlaylistRoute(['PL', 'abc123'].join());
      expect(runtime, const PlaylistRoute('PLabc123'));
      expect(runtime.hashCode, const PlaylistRoute('PLabc123').hashCode);
    });

    test('differs from other playlists and from other video routes', () {
      const AppRoute route = PlaylistRoute('PLabc123');
      expect(route, isNot(const PlaylistRoute('PLother')));
      expect(route, isNot(const VideosRoute()));
      expect(
        route,
        isNot(const VideoRoute('dQw4w9WgXcQ', playlistId: 'PLabc123')),
      );
    });
  });
}
