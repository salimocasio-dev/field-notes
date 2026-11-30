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
}
