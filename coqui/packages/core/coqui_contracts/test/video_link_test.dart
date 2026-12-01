import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

void main() {
  const id = 'dQw4w9WgXcQ';

  test('the links a learner pastes give the video id', () {
    for (final link in [
      'https://www.youtube.com/watch?v=$id',
      'https://youtube.com/watch?v=$id&t=30s',
      'http://m.youtube.com/watch?feature=share&v=$id',
      'youtube.com/watch?v=$id',
      '  https://youtu.be/$id?si=abc  ',
      'youtu.be/$id',
      'https://www.youtube.com/shorts/$id',
      'https://www.youtube.com/embed/$id',
      'https://www.youtube.com/live/$id?si=x',
      'https://music.youtube.com/watch?v=$id',
    ]) {
      expect(youTubeVideoId(link), id, reason: link);
    }
  });

  test('anything else gives null', () {
    for (final link in [
      '',
      'hola',
      id,
      'https://vimeo.com/123456',
      'https://www.youtube.com/',
      'https://www.youtube.com/watch',
      'https://www.youtube.com/watch?v=short',
      'https://www.youtube.com/@DreamingSpanish',
      'https://www.youtube.com/playlist?list=PL123',
      'https://youtu.be/',
      'https://notyoutube.com/watch?v=$id',
      'ftp://youtube.com/watch?v=$id',
      'https://youtu.be/%FF',
      'youtube.com/watch?v=%FF',
      'https://www.youtube.com/shorts/%E0%A4%A',
      'https://[::1',
    ]) {
      expect(youTubeVideoId(link), isNull, reason: link);
    }
  });

  test('isYouTubeVideoId', () {
    expect(isYouTubeVideoId(id), isTrue);
    expect(isYouTubeVideoId('a-b_c-d_e-f'), isTrue);
    expect(isYouTubeVideoId('dQw4w9WgXc'), isFalse);
    expect(isYouTubeVideoId('dQw4w9WgXcQ1'), isFalse);
    expect(isYouTubeVideoId('dQw4w9WgX/Q'), isFalse);
  });

  test('VideoRoute compares by value', () {
    expect(const VideoRoute(id), const VideoRoute(id));
    expect(const VideoRoute(id).hashCode, const VideoRoute(id).hashCode);
    expect(const VideoRoute(id) == const VideoRoute('a-b_c-d_e-f'), isFalse);
    expect(const VideoRoute(id).toString(), 'VideoRoute($id)');
  });

  group('isYouTubePlaylistId', () {
    test('accepts 13 to 64 id characters, any prefix', () {
      for (final id in [
        'PLtest_playlist_0001',
        'UUtest-uploads-0001',
        'RDtestmixid00',
        'a' * 13,
        'a' * 64,
      ]) {
        expect(isYouTubePlaylistId(id), isTrue, reason: id);
      }
    });
    test('rejects too short, too long and bad characters', () {
      for (final id in [
        '',
        'PLshort',
        'a' * 12,
        'a' * 65,
        'PLtest playlist01',
        'PLtest.playlist01',
        'PLtest/playlist01',
      ]) {
        expect(isYouTubePlaylistId(id), isFalse, reason: id);
      }
    });
  });

  group('youTubePlaylistId', () {
    const list = 'PLtest_playlist_0001';
    test('reads list= from the links a learner pastes', () {
      for (final link in [
        'https://www.youtube.com/playlist?list=$list',
        'https://youtube.com/playlist?list=$list&si=x',
        'https://www.youtube.com/watch?v=$id&list=$list',
        'https://www.youtube.com/watch?list=$list&v=$id&index=2',
        'https://youtu.be/$id?list=$list',
        'https://m.youtube.com/playlist?list=$list',
        'https://music.youtube.com/playlist?list=$list',
        'http://www.youtube.com/playlist?list=$list',
        'youtube.com/playlist?list=$list',
        '  youtu.be/$id?list=$list&t=3  ',
      ]) {
        expect(youTubePlaylistId(link), list, reason: link);
      }
    });
    test('anything else gives null', () {
      for (final link in [
        '',
        '   ',
        'hola',
        '%%%:::',
        'https://[bad',
        'https://vimeo.com/playlist?list=$list',
        'https://example.com/watch?v=$id&list=$list',
        'https://www.youtube.com/watch?v=$id',
        'https://www.youtube.com/playlist',
        'https://www.youtube.com/playlist?list=',
        'https://www.youtube.com/playlist?list=short',
        'https://www.youtube.com/playlist?list=PLbad%20chars%20here',
        'https://www.youtube.com/channel/x?list=$list',
        'ftp://www.youtube.com/playlist?list=$list',
      ]) {
        expect(youTubePlaylistId(link), isNull, reason: link);
      }
    });
  });

  group('VideoRoute with playlistId', () {
    const list = 'PLtest_playlist_0001';
    test('compares by video and playlist', () {
      expect(
        const VideoRoute(id, playlistId: list),
        const VideoRoute(id, playlistId: list),
      );
      expect(
        const VideoRoute(id, playlistId: list),
        isNot(const VideoRoute(id)),
      );
      expect(
        const VideoRoute(id, playlistId: list),
        isNot(const VideoRoute(id, playlistId: 'PLtest_playlist_0002')),
      );
      expect(
        const VideoRoute(id, playlistId: list),
        isNot(const VideoRoute('a-b_c-d_e-f', playlistId: list)),
      );
      expect(const VideoRoute('abc'), const VideoRoute('abc'));
      expect(const VideoRoute('abc').playlistId, isNull);
    });
    test('hashCode follows equality', () {
      expect(
        const VideoRoute(id, playlistId: list).hashCode,
        const VideoRoute(id, playlistId: list).hashCode,
      );
      expect(
        const VideoRoute('abc').hashCode,
        const VideoRoute('abc').hashCode,
      );
    });
    test('toString names the playlist only when there is one', () {
      expect(const VideoRoute(id).toString(), 'VideoRoute($id)');
      expect(
        const VideoRoute(id, playlistId: list).toString(),
        'VideoRoute($id, playlistId: $list)',
      );
    });
  });
}
