import 'package:feature_video/src/play_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int now;
  late PlayTimeCounter c;

  setUp(() {
    now = 1000;
    c = PlayTimeCounter(() => now);
  });

  test('counts nothing before it plays', () {
    now += 60000;
    expect(c.takeMinutes(), 0);
    expect(c.playedMs, 0);
  });

  test('counts only the time it plays', () {
    c.setPlaying(true);
    now += 30000;
    c.setPlaying(false); // paused
    now += 120000;
    c.setPlaying(true);
    now += 30000;
    c.setPlaying(false); // buffering
    now += 5000;
    expect(c.takeMinutes(), 1);
    expect(c.playedMs, 60000);
  });

  test('a second "playing" does not restart the clock', () {
    c.setPlaying(true);
    now += 20000;
    c.setPlaying(true);
    now += 10000;
    expect(c.takeMinutes(), 0.5);
  });

  test('taking the minutes empties them; the clock keeps running', () {
    c.setPlaying(true);
    now += 60000;
    expect(c.takeMinutes(), 1);
    expect(c.takeMinutes(), 0);
    now += 30000;
    expect(c.running, isTrue);
    expect(c.takeMinutes(), 0.5);
    expect(c.playedMs, 90000);
  });

  test('a clock going backwards counts nothing', () {
    c.setPlaying(true);
    now -= 5000;
    expect(c.takeMinutes(), 0);
  });
}
