// El camino al fuerte's set: the 6 baked states (`tarde-0`, `tarde-1`, `ocaso-0`, `ocaso-1`, `noche-0`, `noche-1`)
// built by SubidaSet.buildSet (port of subida-set.html, on El fuerte's kit) + `frame(0)` (swaying leaves at t = 0)
// against the pictures the page made in headless Chrome (coqui/ref/pp/subida/). Every pixel, depth and kind must
// match 0 of 51,840.
import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/subida/subida_set.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures/subida_set_refs.dart';
import 'support/hash.dart';
import 'support/ref_files.dart';
import 'support/report.dart';

int _differ(List<num> a, List<num> b) {
  var n = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) n++;
  }
  return n;
}

void main() {
  final refs = (jsonDecode(subidaSetRefs) as List).cast<Map<String, dynamic>>();
  final e = subidaEngine(), b = PpBuild(e), set = SubidaSet(e, b);
  final rows = <String>[];

  test('there are 6: all (hora, fiesta) states of subida-set.html', () {
    expect(
      {for (final r in refs) r['id']},
      const {'tarde-0', 'tarde-1', 'ocaso-0', 'ocaso-1', 'noche-0', 'noche-1'},
    );
  });

  for (final r in refs) {
    test('${r['id']}: built by buildSet + frame(0), every pixel the reference\'s', () {
      final state = SubidaState.fromQuery(r['query'] as String);
      expect(
        '?${SubidaState.fromKey(state.key).query.replaceFirst('?', '')}',
        '?${r['query']}',
      );
      expect(state.key, r['id']);
      final sw = Stopwatch()..start();
      set.buildSet(state);
      final ms = sw.elapsedMicroseconds / 1000;
      set.frame(0);
      final hashes = {
        'pix': hashOf(e.pix),
        'zb': hashOf(e.zb),
        'kinds': hashOf(e.kinds),
      };
      final pix = refFile('pp/subida/${r['id']}/pix.bin');
      String line;
      if (pix != null) {
        final zb = refFile('pp/subida/${r['id']}/zb.bin')!;
        final kinds = refFile('pp/subida/${r['id']}/kinds.bin')!;
        for (final (k, f) in [('pix', pix), ('zb', zb), ('kinds', kinds)]) {
          expect(
            hashBytes(f),
            r[k],
            reason:
                'the fixture holds the hash of $k.bin: run tool/make_set_fixture.dart',
          );
        }
        final n = e.W * e.H;
        final dp = _differ(
          e.pix,
          Uint32List.view(Uint8List.fromList(pix).buffer),
        );
        final dz = _differ(
          e.zb,
          Float32List.view(Uint8List.fromList(zb).buffer),
        );
        final dk = _differ(e.kinds, kinds);
        line =
            '${r['id']}: pix $dp, zb $dz, kinds $dk of $n differ; bake ${ms.toStringAsFixed(1)} ms';
        expect([dp, dz, dk], [0, 0, 0], reason: line);
      } else {
        final same = [
          for (final k in const ['pix', 'zb', 'kinds'])
            '$k ${hashes[k] == r[k] ? 'equal (0 differ)' : 'NOT equal'}',
        ];
        line =
            '${r['id']}: ${same.join(', ')}; bake ${ms.toStringAsFixed(1)} ms';
        for (final k in const ['pix', 'zb', 'kinds']) {
          expect(hashes[k], r[k], reason: line);
        }
      }
      rows.add(line);
    });
  }

  tearDownAll(() => report('subida_set', rows));
}
