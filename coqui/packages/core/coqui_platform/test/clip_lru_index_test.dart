import 'package:coqui_platform/src/media/clip_lru_index.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixture_mp3.dart';

DynamicClipBytes _c(String id, int n) => DynamicClipBytes(id, fixtureBytes(n));

ClipLruIndex _filled(int max, Map<String, int> sizes) {
  final i = ClipLruIndex(max);
  sizes.forEach((id, n) => i.put(id, 'mp3', n));
  return i;
}

void main() {
  group('ClipLruIndex', () {
    test('plan evicts least recently used first', () {
      final i = _filled(100, {'a': 40, 'b': 40});
      expect(i.plan([_c('c', 40)]), ['a']);
      expect(i.plan([_c('c', 80)]), ['a', 'b']);
      expect(i.plan([_c('c', 20)]), isEmpty);
    });

    test('a touch protects a clip', () {
      final i = _filled(100, {'a': 40, 'b': 40})..touch('a');
      expect(i.plan([_c('c', 40)]), ['b']);
      expect(i.idsLruFirst, ['b', 'a']);
    });

    test('replacing an id frees its old size', () {
      final i = _filled(100, {'a': 60, 'b': 40});
      expect(i.plan([_c('a', 60)]), isEmpty);
      expect(i.plan([_c('a', 70)]), ['b']);
    });

    test('a batch larger than the budget gives null', () {
      final i = _filled(100, {'a': 10});
      expect(i.plan([_c('x', 60), _c('y', 41)]), isNull);
    });

    test('never evicts a member of the batch', () {
      final i = _filled(100, {'a': 30, 'b': 30, 'c': 30});
      final evict = i.plan([_c('a', 50), _c('d', 40)])!;
      expect(evict, isNot(contains('a')));
      expect(evict, ['b', 'c']);
    });

    test('the tick only goes up', () {
      final i = ClipLruIndex(10);
      final ticks = <int>[];
      i.put('a', 'mp3', 1);
      ticks.add(i.tick);
      i.touch('a');
      ticks.add(i.tick);
      i.put('b', 'mp3', 1);
      ticks.add(i.tick);
      i.remove('a');
      ticks.add(i.tick);
      expect(ticks, [1, 2, 3, 3]);
      expect(i.nextTick, 4);
    });

    test('copy is independent; trimToFit removes oldest', () {
      final i = _filled(100, {'a': 50, 'b': 50});
      final c = i.copy()..put('z', 'mp3', 1);
      expect(i.count, 2);
      expect(c.count, 3);
      final small = ClipLruIndex(60)
        ..put('a', 'mp3', 50)
        ..put('b', 'mp3', 50);
      expect([for (final e in small.trimToFit()) e.id], ['a']);
    });

    test('plan changes nothing', () {
      final i = _filled(100, {'a': 40, 'b': 40});
      i.plan([_c('c', 80)]);
      expect(i.idsLruFirst, ['a', 'b']);
      expect(i.usedBytes, 80);
    });
  });
}
