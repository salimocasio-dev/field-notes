// One load of each Town pack per run: concurrent loads share it, a failed one is asked again.
import 'dart:async';

import 'package:app/src/town_pack_cache.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Future<LoadedTownPack> _real(String code) =>
    TownPackLoader((path) async => repoFile('content/town/$path')).load(code);

void main() {
  test('two loads at once make one underlying load, and a later one is the '
      'same pack', () async {
    final asked = <String>[];
    final gate = Completer<void>();
    final cache = TownPackCache((code) async {
      asked.add(code);
      await gate.future;
      return _real(code);
    });
    final a = cache.load('fr');
    final b = cache.load('fr-FR');
    expect(asked, ['fr'], reason: 'normalized, asked once');
    gate.complete();
    final packs = await Future.wait([a, b]);
    expect(identical(packs[0], packs[1]), isTrue);
    expect(identical(await cache.load('fr'), packs[0]), isTrue);
    expect(asked, ['fr']);
    final ar = await cache.load('ar');
    expect(ar.packCode, 'ar');
    expect(asked, ['fr', 'ar'], reason: 'each pack once');
  });

  test('a failed load is asked again on the next call', () async {
    var calls = 0;
    final cache = TownPackCache((code) async {
      calls++;
      if (calls == 1) throw StateError('offline');
      return _real(code);
    });
    await expectLater(cache.load('fr'), throwsStateError);
    expect(calls, 1);
    final pack = await cache.load('fr');
    expect(calls, 2);
    expect(pack.packCode, 'fr');
    expect(identical(await cache.load('fr'), pack), isTrue);
    expect(calls, 2);
  });

  test('two callers of a failing load both fail, then the next one tries '
      'again', () async {
    var calls = 0;
    final gate = Completer<void>();
    final cache = TownPackCache((code) async {
      calls++;
      await gate.future;
      throw StateError('offline $calls');
    });
    final a = cache.load('ar');
    final b = cache.load('ar');
    gate.complete();
    await expectLater(a, throwsStateError);
    await expectLater(b, throwsStateError);
    expect(calls, 1);
    await expectLater(cache.load('ar'), throwsStateError);
    expect(calls, 2);
  });
}
