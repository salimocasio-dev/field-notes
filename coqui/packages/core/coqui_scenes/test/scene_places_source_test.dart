// The place libraries, read as files: each holds exactly its scenes, and passes the random source to the scenes that
// take one (as tool/make_scenes.dart decides from the scene's source).
@TestOn('vm')
library;

import 'dart:io';

import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_scenes/src/places/calle.dart' as calle;
import 'package:coqui_scenes/src/places/casa.dart' as casa;
import 'package:coqui_scenes/src/places/casa2.dart' as casa2;
import 'package:coqui_scenes/src/places/cocina.dart' as cocina;
import 'package:coqui_scenes/src/places/colmado.dart' as colmado;
import 'package:coqui_scenes/src/places/fonda.dart' as fonda;
import 'package:coqui_scenes/src/places/fuerte.dart' as fuerte;
import 'package:coqui_scenes/src/places/parque.dart' as parque;
import 'package:coqui_scenes/src/places/playa.dart' as playa;
import 'package:coqui_scenes/src/places/plaza.dart' as plaza;
import 'package:flutter_test/flutter_test.dart';

// the two patterns of coqui/tool/make_scenes.dart
final RegExp _sceneFactoryPattern = RegExp(
  r'^Scene\s+(create[A-Za-z0-9_]+)\s*\(([^)]*)\)',
  multiLine: true,
);
final RegExp _rngParamPattern = RegExp(r'^\s*\{\s*Rng\?\s+rng\s*,?\s*\}\s*$');

void main() {
  final libraries = {
    'calle': calle.placeScenes,
    'casa': casa.placeScenes,
    'casa2': casa2.placeScenes,
    'cocina': cocina.placeScenes,
    'colmado': colmado.placeScenes,
    'fonda': fonda.placeScenes,
    'fuerte': fuerte.placeScenes,
    'parque': parque.placeScenes,
    'playa': playa.placeScenes,
    'plaza': plaza.placeScenes,
  };

  test('each place file holds exactly the scenes scenePlaces gives its place, and no scene is in two', () {
    final seen = <String>{};
    for (final e in libraries.entries) {
      final expected = {
        for (final s in scenePlaces.entries)
          if (s.value == e.key) s.key,
      };
      expect(e.value.keys.toSet(), expected, reason: e.key);
      for (final id in e.value.keys) {
        expect(seen.add(id), isTrue, reason: '$id is in two places');
      }
    }
    expect(seen, scenePlaces.keys.toSet());
    expect(libraries.keys.toSet(), scenePlaces.values.toSet());
  });

  test('no place file is left without an entry in the list above', () {
    final files = Directory('lib/src/places')
        .listSync()
        .map((f) => f.uri.pathSegments.last.replaceAll('.dart', ''))
        .toSet();
    expect(files, libraries.keys.toSet());
  });

  test('a place file passes the random source to a scene exactly when its factory takes one', () {
    for (final e in scenePlaces.entries) {
      final id = e.key;
      final source = File('lib/src/$id/$id.dart').readAsStringSync();
      final match = _sceneFactoryPattern.firstMatch(source)!;
      final factory = match.group(1)!;
      final takesRng = _rngParamPattern.hasMatch(match.group(2)!);
      final place = File('lib/src/places/${e.value}.dart').readAsStringSync();
      final line = RegExp(
        "^\\s*'$id': \\(\\{Rng\\? rng\\}\\) => (\\w+)\\((.*)\\),\$",
        multiLine: true,
      ).firstMatch(place);
      expect(line, isNotNull, reason: '$id has no entry in ${e.value}.dart');
      expect(line!.group(1), factory, reason: id);
      expect(line.group(2), takesRng ? 'rng: rng' : '', reason: id);
    }
  });
}
