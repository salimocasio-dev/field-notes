// Tests for tool/ref/pp/states.json.
//
// Run at coqui/:  dart test tool/test

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../make_scenes.dart';

const _portedScenes = [
  'frente',
  'balcon',
  'sala',
  'patio',
  'camino',
  'campo',
  'lago',
  'banco',
  'mesa',
  'estufa',
  'nevera',
  'comer',
  'mostrador',
  'estantes',
  'frutas',
  'caja',
  'esquina',
  'parada',
  'tiendas',
  'cruce',
  'plaza',
  'reloj',
  'quiosco',
  'calendario',
  'orilla',
  'sombrilla',
  'ropa',
  'cielo',
  'entrada',
  'pedido',
  'comida',
  'cuenta',
  'cuarto',
  'bano',
  'sala_dia',
  'noche',
  'subida',
  'musica',
  'regalos',
  'muralla',
];

const _keys = {'id', 'kind', 'page', 'query'};

Directory _findRealRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (Directory('${dir.path}/coqui/packages/core/coqui_scenes')
        .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('could not locate repo root from ${Directory.current}');
    }
    dir = parent;
  }
}

String _prefix(String id) => id.split('/').first;

void main() {
  late Directory repoRoot;
  late List<Map<String, dynamic>> states;

  setUpAll(() {
    repoRoot = _findRealRepoRoot();
    final file = File('${repoRoot.path}/coqui/tool/ref/pp/states.json');
    states = (jsonDecode(file.readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
  });

  List<String> ids() => [for (final s in states) s['id'] as String];

  test('is a list of maps with exactly id, kind, page and query', () {
    final file = File('${repoRoot.path}/coqui/tool/ref/pp/states.json');
    final decoded = jsonDecode(file.readAsStringSync());
    expect(decoded, isA<List<dynamic>>());
    for (final item in decoded as List) {
      expect(item, isA<Map<String, dynamic>>());
      final map = item as Map<String, dynamic>;
      expect(map.keys.toSet(), _keys, reason: '$map');
      for (final key in _keys) {
        expect(map[key], isA<String>(), reason: '$key of $map');
      }
      for (final key in ['id', 'kind', 'page']) {
        expect(map[key] as String, isNotEmpty, reason: '$key of $map');
      }
    }
  });

  test('ids are unique', () {
    final seen = <String>{};
    final repeated = [
      for (final id in ids())
        if (!seen.add(id)) id,
    ];
    expect(repeated, isEmpty);
  });

  test('kind is mapa for map/ ids and set for every other id', () {
    for (final s in states) {
      final id = s['id'] as String;
      expect(s['kind'], id.startsWith('map/') ? 'mapa' : 'set', reason: id);
    }
  });

  test('every page exists', () {
    final missing = [
      for (final s in states)
        if (!File('${repoRoot.path}/${s['page']}').existsSync())
          '${s['id']}: ${s['page']}',
    ];
    expect(missing, isEmpty);
  });

  test('every id has a dumped folder under coqui/ref/pp', () {
    final missing = [
      for (final id in ids())
        if (!Directory('${repoRoot.path}/coqui/ref/pp/$id').existsSync()) id,
    ];
    expect(missing, isEmpty);
  });

  test('covers the 40 ported scenes and the map', () {
    expect(_portedScenes.toSet(), hasLength(40));
    final prefixes = ids().map(_prefix).toSet();
    final missing = [
      for (final scene in [..._portedScenes, 'map'])
        if (!prefixes.contains(scene)) scene,
    ];
    expect(missing, isEmpty);
  });

  // Not the other way round: a scene port may not edit coqui/tool/, so a newly
  // discovered scene without states must not turn its pull request red.
  test('names no scene that is not in coqui_scenes', () {
    final scenes = {for (final s in discoverScenes(repoRoot)) s.id};
    final stale = ids().map(_prefix).toSet().difference({...scenes, 'map'});
    expect(stale, isEmpty);
  });
}
