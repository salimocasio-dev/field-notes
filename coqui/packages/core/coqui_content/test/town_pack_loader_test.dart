import 'dart:async';
import 'dart:convert';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> _validLanguageJson({
  String code = 'es-PR',
  String englishName = 'Spanish (Puerto Rico)',
  String nativeName = 'Español (PR)',
  String recognitionLocale = 'es-PR',
  String direction = 'ltr',
  String script = 'Latn',
  String partnerName = 'Danny',
  String callAgentId = 'agent_test_1',
}) => {
  'code': code,
  'englishName': englishName,
  'nativeName': nativeName,
  'recognitionLocale': recognitionLocale,
  'direction': direction,
  'script': script,
  'partnerName': partnerName,
  'callAgentId': callAgentId,
  'micWords': {
    'ready': 'Tap and speak',
    'listening': 'Listening',
    'thinking': 'Thinking',
    'theySpeak': 'Listen',
    'right': 'Great!',
    'notYet': 'Try again',
  },
  'tabNames': {
    'library': 'Library',
    'words': 'Words',
    'map': 'Map',
    'speak': 'Speak',
    'me': 'Me',
  },
  'a11yWords': {'close': 'Close'},
};

Map<String, Object?> _validItemJson({
  required String id,
  String? lemma,
  String kind = 'word',
  String level = 'a1',
  String? speakingTier,
  String? situationId,
  String? area,
  bool isCore = false,
  bool? isFalseFriend,
  Map<String, String> forms = const {
    'singular': 'pan',
    'plural': 'panes',
    'article': 'el',
    'gender': 'm',
  },
  List<String> tags = const ['food', 'countable'],
}) => {
  'id': id,
  'lemma': lemma ?? id,
  'kind': kind,
  'level': level,
  'speakingTier': ?speakingTier,
  'situationId': ?situationId,
  'area': ?area,
  'isCore': isCore,
  'isFalseFriend': ?isFalseFriend,
  'forms': forms,
  'synonyms': <String>[],
  'tags': tags,
};

Map<String, Object?> _validPlacesJson() => {
  'nodes': [
    {'id': 'n_home', 'x': 10, 'y': 20},
    {'id': 'n_bakery', 'x': 100, 'y': 20},
  ],
  'streets': [
    {
      'id': 'st_main',
      'fromNodeId': 'n_home',
      'toNodeId': 'n_bakery',
      'waypoints': [
        {'x': 55, 'y': 25},
      ],
    },
  ],
  'buildings': [
    {
      'id': 'b_home',
      'nodeId': 'n_home',
      'lockedUntilLevel': 'a1',
      'unlockWords': <String>[],
      'entryRoomId': 'home_living',
    },
    {
      'id': 'b_bakery',
      'nodeId': 'n_bakery',
      'lockedUntilLevel': 'a1',
      'unlockWords': <String>[],
      'entryRoomId': 'bakery_front',
      'primaryArea': 'hungry',
    },
  ],
};

Map<String, Object?> _validRoomJson({
  String id = 'home_living',
  String buildingId = 'b_home',
  String level = 'a1',
  int sizeW = 320,
  int sizeH = 180,
  List<Map<String, Object?>> touchAreas = const [
    {'id': 'ta_bread', 'itemId': 'pan', 'x': 20, 'y': 30, 'w': 40, 'h': 30},
  ],
  List<Map<String, Object?>> signAnchors = const [
    {
      'id': 'sa_welcome',
      'textKey': 'welcome_sign',
      'x': 10,
      'y': 10,
      'w': 50,
      'h': 20,
    },
  ],
}) => {
  'id': id,
  'buildingId': buildingId,
  'level': level,
  'sizeW': sizeW,
  'sizeH': sizeH,
  'spots': {
    'door': {'x': 16, 'y': 150},
    'counter': {'x': 160, 'y': 90},
  },
  'touchAreas': touchAreas,
  'signAnchors': signAnchors,
  'walkablePolygon': [
    {'x': 0, 'y': 60},
    {'x': 320, 'y': 60},
    {'x': 320, 'y': 180},
    {'x': 0, 'y': 180},
  ],
  'dynamicOverlays': [
    {
      'id': 'ov_lamp',
      'kind': 'lamp',
      'stateFlag': 'lamp_on',
      'x': 200,
      'y': 50,
    },
  ],
};

Map<String, Object?> _validNpcJson({
  String id = 'rosa',
  String name = 'Rosa',
  String role = 'baker',
  String? homeBuildingId = 'b_bakery',
}) => {
  'id': id,
  'name': name,
  'role': role,
  'level': 'a1',
  'homeBuildingId': ?homeBuildingId,
  'voiceId': 'voice_rosa',
  'tags': ['merchant'],
  'appearance': {
    'bodyId': 'body_1',
    'skinToneId': 'tone_2',
    'hairId': 'hair_3',
    'hairColorId': 'brown',
    'accentColorId': 'teal',
    'gearIds': ['apron'],
  },
};

Map<String, Object?> _doorwayJson(String id, {String? targetRoomId}) => {
  'id': id,
  'targetKind': targetRoomId == null ? 'townMap' : 'room',
  'targetRoomId': ?targetRoomId,
  'direction': targetRoomId == null ? 'exit' : 'east',
  'x': 304,
  'y': 155.5,
  'w': 16,
  'h': 24.5,
};

Map<String, Object?> _validNumbersJson({bool withGenderOne = true}) => {
  'countWords': {
    '1': withGenderOne ? {'m': 'un', 'f': 'una'} : {'default': 'uno'},
    '2': {'default': 'dos'},
    '3': {'default': 'tres'},
    '4': {'default': 'cuatro'},
    '5': {'default': 'cinco'},
  },
  'digitWords': {'0': 'cero', '1': 'uno', '2': 'dos'},
};

Map<String, String> _basePackFiles({
  String packCode = 'es-PR',
  String prefix = '',
  Map<String, Object?>? manifestOverride,
  List<Map<String, Object?>>? itemsOverride,
  Map<String, Object?>? placesOverride,
  List<Map<String, Object?>>? npcsOverride,
  List<Map<String, Object?>>? rulesOverride,
  Map<String, Object?>? numbersOverride,
  Map<String, Object?>? signsOverride,
  Object? audioOverride,
  String? houseTurnsJson,
  String? castVoicesJson,
  Map<String, Map<String, Object?>>? roomsOverride,
}) {
  String p(String rel) =>
      prefix.isEmpty ? '$packCode/$rel' : '$prefix/$packCode/$rel';

  final rooms =
      roomsOverride ??
      {
        'home_living': _validRoomJson(id: 'home_living', buildingId: 'b_home'),
        'bakery_front': _validRoomJson(
          id: 'bakery_front',
          buildingId: 'b_bakery',
          touchAreas: const [],
          signAnchors: const [],
        ),
      };

  final files = <String, String>{
    p('manifest.json'): jsonEncode(
      manifestOverride ??
          {
            'schemaVersion': 1,
            'packCode': packCode,
            'language': _validLanguageJson(code: packCode),
            'rooms': rooms.keys.toList(),
            'files': {
              'signs': 'signs.json',
              'audioManifest': 'audio_manifest.json',
              if (houseTurnsJson != null) 'houseTurns': 'house_v4_turns.json',
              if (castVoicesJson != null) 'castVoices': 'cast_voices.json',
            },
          },
    ),
    p('items.json'): jsonEncode(
      itemsOverride ??
          [
            _validItemJson(id: 'pan', isCore: true, area: 'hungry'),
            _validItemJson(
              id: 'abrir',
              lemma: 'abrir',
              kind: 'verbForm',
              level: 'a2',
              speakingTier: 'receptiveFirst',
              situationId: 's3',
              forms: const {
                'singular': 'abre',
                'plural': 'abren',
                'gender': 'm',
              },
              tags: const ['action'],
            ),
          ],
    ),
    p('places.json'): jsonEncode(placesOverride ?? _validPlacesJson()),
    p('npcs.json'): jsonEncode(npcsOverride ?? [_validNpcJson()]),
    p('dialogue_rules.json'): jsonEncode(
      rulesOverride ??
          [
            {
              'id': 'r_greet',
              'template': 'Hola {npc}, quiero {count} {item}',
              'cooldownTicks': 2,
              'dueWordSlot': 'item',
              'clipId': 'clip_greet',
              'criteria': {
                'itemTags': ['food', 'countable'],
              },
            },
            {
              'id': 'r_article',
              'template': 'Dame {item:article} {item:singular}',
              'dueWordSlot': 'item',
              'criteria': {'itemId': 'pan'},
            },
          ],
    ),
    p('numbers.json'): jsonEncode(numbersOverride ?? _validNumbersJson()),
    p('signs.json'): jsonEncode(
      signsOverride ?? {'welcome_sign': 'Bienvenidos'},
    ),
    p('audio_manifest.json'): jsonEncode(
      audioOverride ??
          {
            'clips': [
              {
                'clipId': 'clip_greet',
                'path': 'audio/clip_greet.mp3',
                'speakerId': 'rosa',
                'voiceId': 'voice_rosa',
                'text': 'Hola!',
                'style': 'warm',
                'metadata': {
                  'tags': ['a1'],
                  'nested': {'speed': 1.0},
                },
              },
            ],
          },
    ),
    p('house_v4_turns.json'): ?houseTurnsJson,
    p('cast_voices.json'): ?castVoicesJson,
  };

  for (final room in rooms.entries) {
    files[p('rooms/${room.key}.json')] = jsonEncode(room.value);
  }
  return files;
}

Future<TownPackValidationException> _expectValidationFailure(
  TownPackLoader loader,
  String packCode, {
  String? expectedCode,
}) async {
  try {
    await loader.load(packCode);
    fail('Expected TownPackValidationException for pack "$packCode"');
  } on TownPackValidationException catch (error) {
    if (expectedCode != null) {
      expect(
        error.issues.map((i) => i.code),
        contains(expectedCode),
        reason: 'Expected code "$expectedCode", got: ${error.issues}',
      );
    }
    return error;
  }
}

void main() {
  group('TownPackLoader parallel file loading', () {
    const baseManifest = 'es-PR/manifest.json';
    const overlayCode = 'es-test';
    const overlayManifest = '$overlayCode/manifest.json';
    const overlayItems = '$overlayCode/items.json';
    const homeRoom = 'es-PR/rooms/home_living.json';
    const bakeryRoom = 'es-PR/rooms/bakery_front.json';

    Map<String, String> layeredFiles() => {
      ..._basePackFiles(),
      overlayManifest: jsonEncode({'extends': 'es-PR'}),
      overlayItems: '[]',
    };

    test(
      'starts metadata and room requests across layers before they finish',
      () async {
        final files = Files(layeredFiles());
        final firstLayerRequest = Completer<void>();
        final releaseLayerRequests = Completer<void>();
        final started = <String>[];
        final loader = TownPackLoader((path) async {
          started.add(path);
          if (path != baseManifest && path != overlayManifest) {
            if (!firstLayerRequest.isCompleted) firstLayerRequest.complete();
            await releaseLayerRequests.future;
          }
          return files.call(path);
        });

        final loading = loader.load(overlayCode);
        late final LoadedTownPack loaded;
        try {
          await firstLayerRequest.future;
          await Future<void>.microtask(() {});
          expect(started.take(2), [overlayManifest, baseManifest]);
          expect(
            started,
            containsAll([
              'es-PR/items.json',
              overlayItems,
              homeRoom,
              bakeryRoom,
            ]),
          );
          expect(files.calls, [overlayManifest, baseManifest]);
        } finally {
          releaseLayerRequests.complete();
          loaded = await loading;
        }

        expect(loaded.inheritanceChain, ['es-PR', overlayCode]);
        expect(loaded.rooms.keys, ['home_living', 'bakery_front']);
      },
    );

    test('reports fetch failures in layer and manifest order', () async {
      const baseItems = 'es-PR/items.json';
      final expectedPaths = [baseItems, homeRoom, bakeryRoom, overlayItems];
      final responses = {
        for (final path in expectedPaths) path: Completer<String>(),
      };
      final completed = <String>[];
      final firstRequestStarted = Completer<void>();
      final started = <String>[];
      final files = Files(layeredFiles()..['es-PR/numbers.json'] = '[]');
      final loader = TownPackLoader((path) async {
        final response = responses[path];
        if (response == null) return files.call(path);

        started.add(path);
        if (!firstRequestStarted.isCompleted) firstRequestStarted.complete();
        final text = await response.future;
        completed.add(path);
        return text;
      });

      final failure = _expectValidationFailure(loader, overlayCode);
      late final TownPackValidationException error;
      try {
        await firstRequestStarted.future;
        await Future<void>.microtask(() {});
        expect(started, expectedPaths);
      } finally {
        for (final path in expectedPaths.reversed) {
          responses[path]!.complete('{');
        }
        error = await failure;
      }

      expect(completed, expectedPaths.reversed);
      expect(error.issues.map((issue) => (issue.code, issue.path)), [
        for (final path in expectedPaths) ('invalid_json', path),
      ]);
    });

    test(
      'keeps a file override required when it shares an optional path',
      () async {
        const sharedPath = '$overlayCode/house_v4_turns.json';
        final files = Files({
          ...layeredFiles(),
          overlayManifest: jsonEncode({
            'extends': 'es-PR',
            'files': {'signs': 'house_v4_turns.json'},
          }),
        });
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          overlayCode,
        );

        expect(files.count(sharedPath), 1);
        expect(error.issues.map((issue) => (issue.code, issue.path)), [
          ('missing_file', sharedPath),
        ]);
      },
    );
  });

  group('TownPackLoader optional layer files', () {
    const baseCode = 'es-PR';
    const overlayCode = 'leaf';
    const optionalFiles = {
      'signs': 'signs.json',
      'audioManifest': 'audio_manifest.json',
      'houseTurns': 'house_v4_turns.json',
      'castVoices': 'cast_voices.json',
    };

    test('skips undeclared files even when present in both layers', () async {
      final files = Files({
        ..._basePackFiles(
          manifestOverride: {
            'language': _validLanguageJson(),
            'rooms': ['home_living', 'bakery_front'],
            'signs': {'welcome_sign': 'Inline welcome'},
          },
        ),
        '$baseCode/house_v4_turns.json': '{',
        '$baseCode/cast_voices.json': '{',
        '$overlayCode/manifest.json': jsonEncode({'extends': baseCode}),
        for (final name in optionalFiles.values) '$overlayCode/$name': '{',
      });

      final pack = await TownPackLoader(files.call).load(overlayCode);

      expect(pack.signs, {'welcome_sign': 'Inline welcome'});
      expect(pack.audioManifest, isEmpty);
      expect(pack.houseTurns, isNull);
      expect(pack.castVoices, isNull);
      for (final code in [baseCode, overlayCode]) {
        for (final name in optionalFiles.values) {
          final path = '$code/$name';
          expect(files.files, contains(path));
          expect(files.count(path), 0, reason: path);
        }
      }
    });

    for (final issueCode in ['missing_file', 'invalid_json']) {
      test('reports $issueCode for declared files in both layers', () async {
        final paths = [
          for (final code in [baseCode, overlayCode])
            for (final name in optionalFiles.values) '$code/$name',
        ];
        final fixture = _basePackFiles(
          manifestOverride: {
            'language': _validLanguageJson(),
            'rooms': ['home_living', 'bakery_front'],
            'files': optionalFiles,
          },
        );
        fixture['$overlayCode/manifest.json'] = jsonEncode({
          'extends': baseCode,
          'files': optionalFiles,
        });
        for (final path in paths) {
          if (issueCode == 'missing_file') {
            fixture.remove(path);
          } else {
            fixture[path] = '{';
          }
        }
        final files = Files(fixture);

        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          overlayCode,
        );

        expect(error.issues.map((issue) => (issue.code, issue.path)), [
          for (final path in paths) (issueCode, path),
        ]);
        for (final path in paths) {
          expect(files.count(path), 1, reason: path);
        }
      });
    }
  });

  group('TownPackLoader cast voices', () {
    const baseCode = 'es-PR';
    const filePath = '$baseCode/cast_voices.json';
    const defaultPreset = {'multiplier': 1, 'styleGuidance': 'Speak clearly.'};
    const active = <String, Object?>{
      'slotId': 'rosa__es-PR',
      'characterId': 'rosa',
      'dialect': 'es-PR',
      'earTrainingDialect': null,
      'languageCode': 'es-PR',
      'fallbackLanguageCode': 'es-US',
      'voiceId': 'provider/voices/rosa',
      'voiceKind': 'stored_custom',
      'speed': 'clear',
      'speedMultiplier': 1,
      'status': 'active',
      'wave': 1,
      'overrideDialects': ['es-419'],
      'notes': 'Anchor voice.',
    };
    const pending = <String, Object?>{
      'slotId': 'rosa__es-DO',
      'characterId': 'rosa',
      'dialect': 'es-DO',
      'earTrainingDialect': 'es-DO',
      'languageCode': 'es-DO',
      'fallbackLanguageCode': null,
      'voiceId': null,
      'voiceKind': 'unassigned',
      'speed': 'brisk',
      'speedMultiplier': 1.15,
      'status': 'pending',
      'wave': 2,
      'overrideDialects': <String>[],
      'notes': null,
    };
    const briskPreset = {'multiplier': 1.15, 'styleGuidance': 'Speak briskly.'};
    const table = <String, Object?>{
      'schemaVersion': 1,
      'packCode': baseCode,
      'language': 'es',
      'defaultDialect': 'es-PR',
      'provider': 'test_provider',
      'model': 'test_model',
      'accountProfile': 'test_profile',
      'speedPresets': {'clear': defaultPreset, 'brisk': briskPreset},
      'voices': [active, pending],
    };

    Future<LoadedTownPack> load([Object? json = table]) => TownPackLoader(
      Files(
        _basePackFiles(castVoicesJson: json == null ? null : jsonEncode(json)),
      ).call,
    ).load(baseCode);

    test('exposes typed presets and active and pending voice fields', () async {
      final TownCastVoices cast = (await load()).castVoices!;
      expect(cast.schemaVersion, 1);
      expect(cast.packCode, baseCode);
      expect(cast.language, 'es');
      expect(cast.defaultDialect, 'es-PR');
      expect(cast.provider, 'test_provider');
      expect(cast.model, 'test_model');
      expect(cast.accountProfile, 'test_profile');
      expect(cast.speedPresets, {
        'clear': const TownCastSpeedPreset(
          multiplier: 1.0,
          styleGuidance: 'Speak clearly.',
        ),
        'brisk': const TownCastSpeedPreset(
          multiplier: 1.15,
          styleGuidance: 'Speak briskly.',
        ),
      });

      expect(
        cast.voices.map(
          (TownCastVoice voice) => <String, Object?>{
            'slotId': voice.slotId,
            'characterId': voice.characterId,
            'dialect': voice.dialect,
            'earTrainingDialect': voice.earTrainingDialect,
            'languageCode': voice.languageCode,
            'fallbackLanguageCode': voice.fallbackLanguageCode,
            'voiceId': voice.voiceId,
            'voiceKind': voice.voiceKind,
            'speed': voice.speed,
            'speedMultiplier': voice.speedMultiplier,
            'status': voice.status,
            'wave': voice.wave,
            'overrideDialects': voice.overrideDialects,
            'notes': voice.notes,
          },
        ),
        [active, pending],
      );
    });

    test(
      'inherits cast voices and replaces the entire table at a custom path',
      () async {
        const overlayPath = 'middle/metadata/voices.json';
        final files = Files({
          ..._basePackFiles(castVoicesJson: jsonEncode(table)),
          'sibling/manifest.json': jsonEncode({'extends': baseCode}),
          'middle/manifest.json': jsonEncode({
            'extends': baseCode,
            'files': {'castVoices': 'metadata/voices.json'},
          }),
          overlayPath: jsonEncode({
            ...table,
            'packCode': 'middle',
            'speedPresets': {'clear': defaultPreset},
            'voices': [
              {...active, 'voiceKind': 'prebuilt', 'voiceId': 'replacement'},
            ],
          }),
          'leaf/manifest.json': jsonEncode({'extends': 'middle'}),
        });
        final loader = TownPackLoader(files.call);

        final inherited = (await loader.load('sibling')).castVoices!;
        expect(inherited.packCode, baseCode);
        expect(inherited.voices, hasLength(2));

        final replaced = (await loader.load('leaf')).castVoices!;
        expect(replaced.packCode, 'middle');
        expect(replaced.speedPresets.keys, ['clear']);
        expect(replaced.voices.single.voiceKind, 'prebuilt');
        expect(replaced.voices.single.voiceId, 'replacement');
        expect(files.count(overlayPath), 1);
        expect(files.count('middle/cast_voices.json'), 0);
        expect(files.count('leaf/cast_voices.json'), 0);
      },
    );

    test(
      'validates every declaring layer even when a child replaces it',
      () async {
        final files = Files({
          ..._basePackFiles(
            castVoicesJson: jsonEncode({...table, 'packCode': 'leaf'}),
          ),
          'leaf/manifest.json': jsonEncode({
            'extends': baseCode,
            'files': {'castVoices': 'cast_voices.json'},
          }),
          'leaf/cast_voices.json': jsonEncode({...table, 'packCode': 'leaf'}),
        });
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'leaf',
        );
        expect(error.issues.single.path, '$filePath.packCode');
      },
    );

    test(
      'rejects an unsafe manifest path before fetching cast voices',
      () async {
        final files = Files({
          ..._basePackFiles(),
          'leaf/manifest.json': jsonEncode({
            'extends': baseCode,
            'files': {'castVoices': '../cast_voices.json'},
          }),
        });
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'leaf',
        );
        expect(error.issues.single.code, 'invalid_manifest');
        expect(error.issues.single.path, 'leaf/manifest.json.files.castVoices');
        expect(files.count('leaf/../cast_voices.json'), 0);
      },
    );

    test(
      'reports malformed cast voice schema fields at their JSON paths',
      () async {
        final missingNullableField = {...active}..remove('notes');
        final cases = <(String, Object)>[
          ('', []),
          ('.schemaVersion', {...table, 'schemaVersion': 2}),
          ('.schemaVersion', {...table, 'schemaVersion': '1'}),
          ('.provider', {...table, 'provider': '   '}),
          ('.speedPresets', {...table, 'speedPresets': {}}),
          (
            '.speedPresets.clear',
            {
              ...table,
              'speedPresets': {'clear': 1},
            },
          ),
          (
            '.speedPresets.clear.multiplier',
            {
              ...table,
              'speedPresets': {
                'clear': {...defaultPreset, 'multiplier': 0},
              },
            },
          ),
          (
            '.speedPresets.clear.styleGuidance',
            {
              ...table,
              'speedPresets': {
                'clear': {...defaultPreset, 'styleGuidance': ' '},
              },
            },
          ),
          ('.voices', {...table, 'voices': {}}),
          (
            '.voices[0]',
            {
              ...table,
              'voices': [false],
            },
          ),
          (
            '.voices[1].slotId',
            {
              ...table,
              'voices': [active, active],
            },
          ),
          (
            '.voices[0].notes',
            {
              ...table,
              'voices': [missingNullableField],
            },
          ),
          for (final (field, value) in <(String, Object?)>[
            ('slotId', 'wrong'),
            ('languageCode', ''),
            ('fallbackLanguageCode', 1),
            ('earTrainingDialect', true),
            ('speed', 'unknown'),
            ('speedMultiplier', 2),
            ('status', 'other'),
            ('voiceId', ' '),
            ('voiceKind', 'unassigned'),
            ('wave', 1.5),
            ('overrideDialects', null),
          ])
            (
              '.voices[0].$field',
              {
                ...table,
                'voices': [
                  {...active, field: value},
                ],
              },
            ),
          (
            '.voices[0].overrideDialects[1]',
            {
              ...table,
              'voices': [
                {
                  ...active,
                  'overrideDialects': ['es-419', false],
                },
              ],
            },
          ),
          (
            '.voices[0].voiceId',
            {
              ...table,
              'voices': [
                {...pending, 'voiceId': 'assigned'},
              ],
            },
          ),
          (
            '.voices[0].voiceKind',
            {
              ...table,
              'voices': [
                {...pending, 'voiceKind': 'prebuilt'},
              ],
            },
          ),
        ];
        for (final (suffix, json) in cases) {
          final files = Files(_basePackFiles(castVoicesJson: jsonEncode(json)));
          final error = await _expectValidationFailure(
            TownPackLoader(files.call),
            baseCode,
          );
          expect(
            error.issues.single.code,
            'invalid_cast_voices',
            reason: suffix,
          );
          expect(error.issues.single.path, '$filePath$suffix');
        }
      },
    );

    test(
      'uses deep value equality and exposes unmodifiable collections',
      () async {
        final pack = await load();
        final equal = await load({
          ...table,
          'speedPresets': {'brisk': briskPreset, 'clear': defaultPreset},
        });
        final different = await load({
          ...table,
          'voices': [
            {
              ...active,
              'overrideDialects': ['es-DO'],
            },
            pending,
          ],
        });
        final absent = await load(null);
        expect(pack, equal);
        expect(pack.hashCode, equal.hashCode);
        expect(pack, isNot(different));
        expect(pack, isNot(absent));

        final cast = pack.castVoices!;
        final equalCast = equal.castVoices!;
        expect(cast, isNot(same(equalCast)));
        expect(cast, equalCast);
        expect(cast.hashCode, equalCast.hashCode);
        expect(cast.voices.first.hashCode, equalCast.voices.first.hashCode);
        expect(
          cast.speedPresets['clear'].hashCode,
          equalCast.speedPresets['clear'].hashCode,
        );
        expect(cast.speedPresets.clear, throwsUnsupportedError);
        expect(cast.voices.clear, throwsUnsupportedError);
        expect(
          () => cast.voices.first.overrideDialects.add('fr'),
          throwsUnsupportedError,
        );
      },
    );
  });

  group('TownPackLoader house turns', () {
    const turnsPath = 'es-PR/house_v4_turns.json';
    const baseCode = 'es-PR';

    Map<String, Object?> rule(String beat, {String quest = 'house_v4'}) => {
      'id': 'rule_$beat',
      'template': 'Listen.',
      'criteria': {'quest': quest, 'beat': beat},
    };

    String turnsJson({
      String id = 'S01',
      String coreItemId = 'pan',
      List<String> bonusItemIds = const [],
      String modelLineKey = 'model',
      String replayLineKey = 'replay',
      List<String> passPhrases = const [],
    }) => jsonEncode({
      'schemaVersion': 1,
      'slots': [
        {
          'id': id,
          'stepName': 'step_$id',
          'shape': 'plain',
          'modelLineKeys': {'plain': modelLineKey},
          'options': [
            {
              'id': 'plain',
              'coreItemId': coreItemId,
              'bonusItemIds': bonusItemIds,
            },
          ],
          'redirects': [
            {'replayLineKey': replayLineKey},
          ],
          'passPhrases': passPhrases,
        },
      ],
    });

    test('allows the turns file to be absent throughout the chain', () async {
      final files = Files({
        ..._basePackFiles(),
        'leaf/manifest.json': jsonEncode({'extends': baseCode}),
      });
      final loader = TownPackLoader(files.call);
      for (final code in [baseCode, 'leaf']) {
        final TownPack pack = await loader.load(code);
        expect(pack.houseTurns, isNull);
      }
    });

    test(
      'reports syntax errors, null, and schema errors at the file',
      () async {
        final cases = [
          (json: '{', code: 'invalid_json', message: 'Malformed JSON'),
          (json: 'null', code: 'invalid_json', message: 'must not be null'),
          (
            json: '{"schemaVersion":1,"slots":[{"id":"S01","stepName":"ask","shape":"other"}]}',
            code: 'invalid_house_turns',
            message: 'Unknown house turn shape',
          ),
        ];
        for (final entry in cases) {
          final files = Files(_basePackFiles(houseTurnsJson: entry.json));
          final error = await _expectValidationFailure(
            TownPackLoader(files.call),
            baseCode,
          );
          final issue = error.issues.single;
          expect(issue.code, entry.code);
          expect(issue.path, turnsPath);
          expect(issue.message, contains(entry.message));
        }
      },
    );

    test(
      'validates explicitly named turns file paths and requires the file',
      () async {
        final cases = [
          (
            file: '../house_v4_turns.json',
            code: 'invalid_manifest',
            path: 'leaf/manifest.json.files.houseTurns',
          ),
          (
            file: 'extra/turns.json',
            code: 'missing_file',
            path: 'leaf/extra/turns.json',
          ),
        ];
        for (final entry in cases) {
          final files = Files({
            ..._basePackFiles(),
            'leaf/manifest.json': jsonEncode({
              'extends': baseCode,
              'files': {'houseTurns': entry.file},
            }),
          });
          final error = await _expectValidationFailure(
            TownPackLoader(files.call),
            'leaf',
          );
          expect(error.issues.single.code, entry.code);
          expect(error.issues.single.path, entry.path);
        }
      },
    );

    test(
      'reports each bad reference and requires house_v4 beat keys',
      () async {
        final files = Files({
          ..._basePackFiles(
            rulesOverride: [
              rule('elsewhere', quest: 'other_quest'),
              rule('model'),
            ],
            houseTurnsJson: turnsJson(
              coreItemId: 'missing_core',
              bonusItemIds: ['pan', 'missing_bonus', 'another_missing_bonus'],
              modelLineKey: 'elsewhere',
              replayLineKey: 'rule_model',
            ),
          ),
        });
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          baseCode,
        );
        const slot = '$turnsPath.slots[0]';
        final badReferences = {
          '$slot.options[0].coreItemId': 'missing_core',
          '$slot.options[0].bonusItemIds[1]': 'missing_bonus',
          '$slot.options[0].bonusItemIds[2]': 'another_missing_bonus',
          '$slot.modelLineKeys.plain': 'elsewhere',
          '$slot.redirects[0].replayLineKey': 'rule_model',
        };
        expect(
          error.issues.map((issue) => issue.path),
          unorderedEquals(badReferences.keys),
        );
        for (final issue in error.issues) {
          expect(issue.code, 'invalid_house_turns');
          expect(issue.message, contains(badReferences[issue.path]!));
        }
      },
    );

    test(
      'inherits turns and validates them against the final items and rules',
      () async {
        final files = Files({
          ..._basePackFiles(
            rulesOverride: [rule('model'), rule('replay')],
            houseTurnsJson: turnsJson(coreItemId: 'new_item'),
          ),
          'middle/manifest.json': jsonEncode({'extends': baseCode}),
          'middle/items.json': jsonEncode([_validItemJson(id: 'new_item')]),
          'leaf/manifest.json': jsonEncode({'extends': 'middle'}),
          'leaf/dialogue_rules.json': jsonEncode([
            rule('model', quest: 'other_quest'),
          ]),
        });
        final loader = TownPackLoader(files.call);
        final pack = await loader.load('middle');
        expect(
          pack.houseTurns!.slots.single.options.single.coreItemId,
          'new_item',
        );
        final error = await _expectValidationFailure(loader, 'leaf');
        expect(error.issues.single.code, 'invalid_house_turns');
        expect(
          error.issues.single.path,
          '$turnsPath.slots[0].modelLineKeys.plain',
        );
      },
    );

    test(
      'takes the nearest whole document from an explicitly named file',
      () async {
        final files = Files({
          ..._basePackFiles(
            rulesOverride: [rule('model'), rule('replay')],
            houseTurnsJson: turnsJson(coreItemId: 'absent_in_all_layers'),
          ),
          'middle/manifest.json': jsonEncode({
            'extends': baseCode,
            'files': {'houseTurns': 'extra/turns.json'},
          }),
          'middle/extra/turns.json': turnsJson(id: 'S02'),
          'leaf/manifest.json': jsonEncode({'extends': 'middle'}),
        });
        final pack = await TownPackLoader(files.call).load('leaf');
        expect(pack.houseTurns!.slots.map((slot) => slot.id), ['S02']);
        expect(files.count('middle/extra/turns.json'), 1);
        expect(files.count('middle/house_v4_turns.json'), 0);
      },
    );

    test('includes the typed turns in LoadedTownPack value equality', () async {
      Future<LoadedTownPack> load([String? turns]) {
        final files = Files(
          _basePackFiles(
            rulesOverride: [rule('model'), rule('replay')],
            houseTurnsJson: turns,
          ),
        );
        return TownPackLoader(files.call).load(baseCode);
      }

      final original = await load(turnsJson());
      final equal = await load(turnsJson());
      final different = await load(turnsJson(passPhrases: ['skip']));
      final absent = await load();
      expect(original.houseTurns, equals(equal.houseTurns));
      expect(original.houseTurns, isNot(same(equal.houseTurns)));
      expect(original, equal);
      expect(original.hashCode, equal.hashCode);
      expect(original, isNot(different));
      expect(original, isNot(absent));
    });
  });

  group('TownPackLoader touch-area propId', () {
    const rect = {'x': 20, 'y': 30, 'w': 40, 'h': 30};

    TownPackLoader loaderForTouchAreas(List<Map<String, Object?>> touchAreas) {
      final files = _basePackFiles();
      files['es-PR/rooms/home_living.json'] = jsonEncode(
        _validRoomJson(touchAreas: touchAreas),
      );
      return TownPackLoader(Files(files).call);
    }

    test('preserves authored IDs and accepts omitted or null IDs', () async {
      const authoredPropId = ' prop_custom ';
      final loader = loaderForTouchAreas(const [
        {...rect, 'id': 'ta_authored', 'propId': authoredPropId},
        {...rect, 'id': 'ta_omitted'},
        {...rect, 'id': 'ta_null', 'propId': null},
      ]);

      final pack = await loader.load('es-PR');
      final touchAreas = pack.rooms['home_living']!.touchAreas;
      expect(touchAreas.map((area) => (area.id, area.propId)), [
        ('ta_authored', authoredPropId),
        ('ta_omitted', null),
        ('ta_null', null),
      ]);
    });

    test('rejects the pack and reports each invalid ID at its index', () async {
      final loader = loaderForTouchAreas(const [
        {...rect, 'id': 'ta_empty', 'propId': ''},
        {...rect, 'id': 'ta_blank', 'propId': ' \t '},
        {...rect, 'id': 'ta_number', 'propId': 42},
      ]);

      final error = await _expectValidationFailure(loader, 'es-PR');
      expect(
        error.issues
            .where((issue) => issue.code == 'touch_area_bad_prop_id')
            .map((issue) => issue.path),
        [
          'rooms.home_living.touchAreas[0].propId',
          'rooms.home_living.touchAreas[1].propId',
          'rooms.home_living.touchAreas[2].propId',
        ],
      );
    });
  });

  group('TownPackLoader NPC room placement and doorways', () {
    const missingSchedules = <String, Map<String, Object?>>{
      'omitted': {},
      'null': {'roomSchedule': null},
      'empty': {'roomSchedule': <String, Object?>{}},
    };
    for (final entry in missingSchedules.entries) {
      test('rejects the es pack when roomSchedule is ${entry.key}', () async {
        final files = Files(
          _basePackFiles(
            packCode: 'es',
            npcsOverride: [
              {..._validNpcJson(), ...entry.value},
            ],
          ),
        );
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'es',
        );
        expect(error.issues.map((i) => (i.code, i.path)), [
          ('invalid_npc', 'npcs.rosa.roomSchedule'),
        ]);
        expect(error.issues.single.message, contains('non-empty'));
      });
    }

    test('accepts a null-valued schedule block in the es pack', () async {
      final files = Files(
        _basePackFiles(
          packCode: 'es',
          npcsOverride: [
            {
              ..._validNpcJson(),
              'roomSchedule': {'morning': null},
            },
          ],
        ),
      );
      final pack = await TownPackLoader(files.call).load('es');
      expect(pack.npcs['rosa']!.roomSchedule, {TownTimeBlock.morning: null});
    });

    for (final packCode in ['fr', 'ar']) {
      test('allows an omitted roomSchedule in the $packCode pack', () async {
        final files = Files(_basePackFiles(packCode: packCode));
        final pack = await TownPackLoader(files.call).load(packCode);
        expect(pack.npcs['rosa']!.roomSchedule, isEmpty);
      });
    }

    test('loads cross-building schedules and cyclic doorway links', () async {
      final unlockValue = {
        'levels': ['a1', 'a2'],
        'ready': true,
      };
      final files = Files(
        _basePackFiles(
          npcsOverride: [
            {
              ..._validNpcJson(),
              'homeRoomId': 'bakery_front',
              'roomSchedule': {'morning': 'home_living', 'evening': null},
              'minLifeStage': 'a2_adult',
              'spriteId': 'cat',
              'requiresFlag': {'key': 'unlock', 'equals': unlockValue},
            },
            {
              ..._validNpcJson(id: 'legacy'),
              'requiresFlag': {'key': 'closed', 'equals': false},
            },
            {
              ..._validNpcJson(id: 'at_home'),
              'homeRoomId': 'bakery_front',
              'roomSchedule': <String, Object?>{},
              'minLifeStage': 'a1_kid',
              'requiresFlag': {'key': 'awake', 'equals': null},
            },
            {
              ..._validNpcJson(id: 'nullable'),
              'homeRoomId': null,
              'roomSchedule': null,
              'minLifeStage': null,
              'spriteId': null,
              'requiresFlag': null,
            },
          ],
          roomsOverride: {
            'home_living': {
              ..._validRoomJson(),
              'doorways': [
                {
                  ..._doorwayJson('to_bakery', targetRoomId: 'bakery_front'),
                  'labelKey': 'welcome_sign',
                },
                _doorwayJson('out'),
              ],
            },
            'bakery_front': {
              ..._validRoomJson(id: 'bakery_front', buildingId: 'b_bakery'),
              'doorways': [
                _doorwayJson('to_home', targetRoomId: 'home_living'),
                {..._doorwayJson('out'), 'targetRoomId': null},
              ],
            },
          },
        ),
      );
      final pack = await TownPackLoader(files.call).load('es-PR');

      final rosa = pack.npcs['rosa']!;
      expect(rosa.homeRoomId, 'bakery_front');
      expect(rosa.roomSchedule, {
        TownTimeBlock.morning: 'home_living',
        TownTimeBlock.evening: null,
      });
      expect(rosa.roomForBlock(TownTimeBlock.morning), 'home_living');
      expect(rosa.roomForBlock(TownTimeBlock.evening), isNull);
      expect(rosa.roomForBlock(TownTimeBlock.night), isNull);
      expect(rosa.minLifeStage, TownLifeStage.a2Adult);
      expect(rosa.spriteId, 'cat');
      expect(rosa.requiresFlag!.key, 'unlock');
      expect(rosa.requiresFlag!.equals, unlockValue);
      expect(rosa.requiresFlag!.isMetBy({'unlock': unlockValue}), isTrue);

      final legacy = pack.npcs['legacy']!;
      expect(legacy.roomSchedule, isEmpty);
      expect(legacy.hasRoomPlacement, isFalse);
      expect(legacy.requiresFlag!.equals, isFalse);

      final atHome = pack.npcs['at_home']!;
      expect(atHome.roomSchedule, isEmpty);
      expect(atHome.roomForBlock(TownTimeBlock.midday), 'bakery_front');
      expect(atHome.minLifeStage, TownLifeStage.a1Kid);
      expect(atHome.requiresFlag!.isMetBy({'awake': true}), isTrue);
      expect(atHome.requiresFlag!.isMetBy({'awake': false}), isFalse);

      final nullable = pack.npcs['nullable']!;
      expect(nullable.homeRoomId, isNull);
      expect(nullable.roomSchedule, isEmpty);
      expect(nullable.minLifeStage, isNull);
      expect(nullable.spriteId, isNull);
      expect(nullable.requiresFlag, isNull);

      final home = pack.rooms['home_living']!;
      expect(home.doorways.map((doorway) => doorway.toJson()), [
        {
          ..._doorwayJson('to_bakery', targetRoomId: 'bakery_front'),
          'labelKey': 'welcome_sign',
        },
        _doorwayJson('out'),
      ]);
      final bakery = pack.rooms['bakery_front']!;
      expect(bakery.doorways.first.targetRoomId, 'home_living');
      expect(bakery.doorways.last.targetKind, TownDoorwayTargetKind.townMap);
      expect(bakery.doorways.last.targetRoomId, isNull);
    });

    test(
      'merges doorways by id and inherits NPC fields in an es overlay',
      () async {
        final base = _basePackFiles(
          packCode: 'base',
          npcsOverride: [
            {
              ..._validNpcJson(),
              'homeRoomId': 'bakery_front',
              'roomSchedule': {'morning': 'home_living'},
              'minLifeStage': 'a2_adult',
              'spriteId': 'cat',
              'requiresFlag': {'key': 'awake'},
            },
          ],
        );
        final toBakery = _doorwayJson(
          'to_bakery',
          targetRoomId: 'bakery_front',
        );
        final out = _doorwayJson('out');
        final files = Files({
          ...base,
          'base/rooms/home_living.json': jsonEncode({
            ..._validRoomJson(),
            'doorways': [toBakery, out],
          }),
          'es/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'es',
            'extends': 'base',
            'rooms': ['home_living'],
          }),
          'es/rooms/home_living.json': jsonEncode({
            'id': 'home_living',
            'doorways': [
              {'id': 'to_bakery', 'direction': 'north', 'x': 250},
              _doorwayJson('side_exit'),
            ],
          }),
          'es/npcs.json': jsonEncode([
            {'id': 'rosa', 'spriteId': 'dog'},
          ]),
        });
        final pack = await TownPackLoader(files.call).load('es');
        expect(pack.rooms['home_living']!.doorways.map((d) => d.toJson()), [
          {...toBakery, 'direction': 'north', 'x': 250},
          out,
          _doorwayJson('side_exit'),
        ]);
        final rosa = pack.npcs['rosa']!;
        expect(rosa.homeRoomId, 'bakery_front');
        expect(rosa.roomSchedule, {TownTimeBlock.morning: 'home_living'});
        expect(rosa.minLifeStage, TownLifeStage.a2Adult);
        expect(rosa.spriteId, 'dog');
        expect(rosa.requiresFlag!.isMetBy({'awake': true}), isTrue);
      },
    );

    const npcCases = <String, (Map<String, Object?>, String)>{
      'unknown home room': ({'homeRoomId': 'missing'}, 'homeRoomId'),
      'blank home room': ({'homeRoomId': ' '}, 'homeRoomId'),
      'wrong home room type': ({'homeRoomId': []}, 'homeRoomId'),
      'room in another home building': (
        {'homeRoomId': 'home_living'},
        'homeRoomId',
      ),
      'home room without home building': (
        {'homeBuildingId': null, 'homeRoomId': 'bakery_front'},
        'homeRoomId',
      ),
      'wrong schedule type': ({'roomSchedule': []}, 'roomSchedule'),
      'unknown block': (
        {
          'roomSchedule': {'sunrise': null},
        },
        'roomSchedule.sunrise',
      ),
      'unknown scheduled room': (
        {
          'roomSchedule': {'midday': 'missing'},
        },
        'roomSchedule.midday',
      ),
      'blank scheduled room': (
        {
          'roomSchedule': {'midday': ' '},
        },
        'roomSchedule.midday',
      ),
      'wrong scheduled room type': (
        {
          'roomSchedule': {'midday': true},
        },
        'roomSchedule.midday',
      ),
      'unknown serialized stage': ({'minLifeStage': 'a2Adult'}, 'minLifeStage'),
      'wrong stage type': ({'minLifeStage': 2}, 'minLifeStage'),
      'blank sprite id': ({'spriteId': ' '}, 'spriteId'),
      'wrong sprite id type': ({'spriteId': 2}, 'spriteId'),
      'wrong flag type': ({'requiresFlag': true}, 'requiresFlag'),
      'missing flag key': ({'requiresFlag': {}}, 'requiresFlag.key'),
      'blank flag key': (
        {
          'requiresFlag': {'key': ' '},
        },
        'requiresFlag.key',
      ),
      'wrong flag key type': (
        {
          'requiresFlag': {'key': []},
        },
        'requiresFlag.key',
      ),
    };
    for (final entry in npcCases.entries) {
      test('rejects ${entry.key}', () async {
        final (fields, path) = entry.value;
        final files = Files(
          _basePackFiles(
            npcsOverride: [
              {..._validNpcJson(), ...fields},
            ],
          ),
        );
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'es-PR',
        );
        expect(error.issues.map((i) => (i.code, i.path)), [
          ('invalid_npc', 'npcs.rosa.$path'),
        ]);
      });
    }

    const doorwayCases = <String, (Map<String, Object?>, String)>{
      'incorrect direction case': ({'direction': 'East'}, 'direction'),
      'wrong direction type': ({'direction': false}, 'direction'),
      'unknown target kind': ({'targetKind': 'town_map'}, 'targetKind'),
      'wrong target kind type': ({'targetKind': []}, 'targetKind'),
      'missing room target': ({'targetKind': 'room'}, 'targetRoomId'),
      'unknown room target': (
        {'targetKind': 'room', 'targetRoomId': 'missing'},
        'targetRoomId',
      ),
      'blank room target': (
        {'targetKind': 'room', 'targetRoomId': ' '},
        'targetRoomId',
      ),
      'wrong room target type': (
        {'targetKind': 'room', 'targetRoomId': 3},
        'targetRoomId',
      ),
      'room target on a map exit': (
        {'targetRoomId': 'bakery_front'},
        'targetRoomId',
      ),
      'wrong target type on a map exit': (
        {'targetRoomId': false},
        'targetRoomId',
      ),
      'unknown label': ({'labelKey': 'missing'}, 'labelKey'),
      'wrong label type': ({'labelKey': 3}, 'labelKey'),
    };
    const doorwayPath = 'rooms.home_living.doorways[0]';
    for (final entry in doorwayCases.entries) {
      test('rejects doorway with ${entry.key}', () async {
        final (fields, path) = entry.value;
        final files = Files({
          ..._basePackFiles(),
          'es-PR/rooms/home_living.json': jsonEncode({
            ..._validRoomJson(),
            'doorways': [
              {..._doorwayJson('out'), ...fields},
            ],
          }),
        });
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'es-PR',
        );
        expect(error.issues.map((i) => (i.code, i.path)), [
          ('invalid_room_layout', '$doorwayPath.$path'),
        ]);
      });
    }

    const badBounds = <String, Map<String, Object?>>{
      'negative origin': {'y': -1},
      'zero width': {'w': 0},
      'negative height': {'h': -1},
      'right edge outside the room': {'x': 305},
      'bottom edge outside the room': {'y': 156},
      'wrong coordinate type': {'x': '302'},
      'non-finite coordinate': {'x': 31337},
    };
    for (final entry in badBounds.entries) {
      test('rejects doorway with ${entry.key}', () async {
        final files = Files({
          ..._basePackFiles(),
          'es-PR/rooms/home_living.json': jsonEncode({
            ..._validRoomJson(),
            'doorways': [
              {..._doorwayJson('out'), ...entry.value},
            ],
          }).replaceFirst('"x":31337', '"x":1e309'),
        });
        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'es-PR',
        );
        expect(error.issues.map((i) => (i.code, i.path)), [
          ('doorway_out_of_bounds', doorwayPath),
        ]);
      });
    }

    test('reports malformed doorway lists, entries, and ids', () async {
      final files = Files({
        ..._basePackFiles(),
        'es-PR/rooms/home_living.json': jsonEncode({
          ..._validRoomJson(),
          'doorways': [
            true,
            {..._doorwayJson('out'), 'id': null},
            _doorwayJson(' '),
            {..._doorwayJson('out'), 'id': 3},
          ],
        }),
        'es-PR/rooms/bakery_front.json': jsonEncode({
          ..._validRoomJson(id: 'bakery_front', buildingId: 'b_bakery'),
          'doorways': <String, Object?>{},
        }),
      });
      final error = await _expectValidationFailure(
        TownPackLoader(files.call),
        'es-PR',
      );
      expect(
        error.issues.map((i) => (i.code, i.path)),
        unorderedEquals([
          ('invalid_room_layout', 'es-PR/rooms/home_living.json.doorways[0]'),
          (
            'invalid_room_layout',
            'es-PR/rooms/home_living.json.doorways[1].id',
          ),
          (
            'invalid_room_layout',
            'es-PR/rooms/home_living.json.doorways[2].id',
          ),
          (
            'invalid_room_layout',
            'es-PR/rooms/home_living.json.doorways[3].id',
          ),
          ('invalid_room_layout', 'es-PR/rooms/bakery_front.json.doorways'),
        ]),
      );
    });

    test('rejects duplicate doorway ids within an overlay layer', () async {
      final files = Files({
        ..._basePackFiles(),
        'leaf/manifest.json': jsonEncode({
          'schemaVersion': 1,
          'packCode': 'leaf',
          'extends': 'es-PR',
          'rooms': ['home_living'],
        }),
        'leaf/rooms/home_living.json': jsonEncode({
          'id': 'home_living',
          'doorways': [_doorwayJson('out'), _doorwayJson('out')],
        }),
      });
      final error = await _expectValidationFailure(
        TownPackLoader(files.call),
        'leaf',
      );
      expect(error.issues.map((i) => (i.code, i.path)), [
        ('duplicate_id', 'leaf/rooms/home_living.json.doorways[1].id'),
      ]);
    });
  });

  group('TownPackLoader valid packs', () {
    test(
      'loads valid base pack with all files and deeply immutable collections',
      () async {
        final files = Files(_basePackFiles(prefix: 'towns'));
        final loader = TownPackLoader(files.call, basePath: '/towns/');

        final pack = await loader.load('es-PR');
        expect(pack, isA<TownPack>());
        expect(pack.packCode, 'es-PR');
        expect(pack.extendsPackCode, isNull);
        expect(pack.inheritanceChain, ['es-PR']);
        expect(pack.language.code, 'es-PR');
        expect(pack.language.direction, LanguageDirection.ltr);
        expect(pack.items.keys, ['pan', 'abrir']);
        expect(pack.items['pan']!.isFalseFriend, isFalse);
        expect(pack.items['pan']!.speakingTier, SpeakingTier.active);
        expect(pack.items['abrir']!.kind, ItemKind.verbForm);
        expect(pack.items['abrir']!.level, CefrLevel.a2);
        expect(pack.items['abrir']!.speakingTier, SpeakingTier.receptiveFirst);
        expect(pack.items['abrir']!.situationId, 's3');
        expect(pack.layout.buildings, hasLength(2));
        expect(pack.rooms.keys, ['home_living', 'bakery_front']);
        expect(pack.npcs['rosa']!.name, 'Rosa');
        expect(pack.dialogueRules, hasLength(2));
        expect(pack.countWords[1], {'m': 'un', 'f': 'una'});
        expect(pack.digitWords['2'], 'dos');
        expect(pack.signs['welcome_sign'], 'Bienvenidos');
        expect(pack.audioManifest['clip_greet']!.path, 'audio/clip_greet.mp3');

        // Deep immutability checks
        expect(() => pack.inheritanceChain.add('x'), throwsUnsupportedError);
        expect(
          () => pack.items['x'] = pack.items['pan']!,
          throwsUnsupportedError,
        );
        expect(
          () => pack.items['pan']!.forms['x'] = 'y',
          throwsUnsupportedError,
        );
        expect(
          () => pack.items['pan']!.synonyms.add('x'),
          throwsUnsupportedError,
        );
        expect(() => pack.items['pan']!.tags.add('x'), throwsUnsupportedError);
        expect(() => pack.rooms.clear(), throwsUnsupportedError);
        expect(
          () => pack.rooms['home_living']!.spots.clear(),
          throwsUnsupportedError,
        );
        expect(
          () => pack.rooms['home_living']!.touchAreas.clear(),
          throwsUnsupportedError,
        );
        expect(
          () => pack.rooms['home_living']!.signAnchors.clear(),
          throwsUnsupportedError,
        );
        expect(
          () => pack.rooms['home_living']!.walkablePolygon.clear(),
          throwsUnsupportedError,
        );
        expect(
          () => pack.rooms['home_living']!.dynamicOverlays.clear(),
          throwsUnsupportedError,
        );
        expect(() => pack.npcs.clear(), throwsUnsupportedError);
        expect(() => pack.npcs['rosa']!.tags.add('x'), throwsUnsupportedError);
        expect(
          () => pack.npcs['rosa']!.appearance.gearIds.add('x'),
          throwsUnsupportedError,
        );
        expect(() => pack.dialogueRules.clear(), throwsUnsupportedError);
        expect(
          () =>
              (pack.dialogueRules.first.criteria['itemTags'] as List).add('x'),
          throwsUnsupportedError,
        );
        expect(() => pack.countWords[9] = const {}, throwsUnsupportedError);
        expect(() => pack.countWords[1]!['n'] = 'x', throwsUnsupportedError);
        expect(() => pack.digitWords['9'] = 'nueve', throwsUnsupportedError);
        expect(() => pack.signs['x'] = 'y', throwsUnsupportedError);
        expect(() => pack.audioManifest.clear(), throwsUnsupportedError);
        expect(
          () => pack.audioManifest['clip_greet']!.metadata['k'] = 'v',
          throwsUnsupportedError,
        );
        expect(
          () => (pack.audioManifest['clip_greet']!.metadata['tags'] as List)
              .add('b1'),
          throwsUnsupportedError,
        );
        expect(
          () =>
              (pack.audioManifest['clip_greet']!.metadata['nested']
                      as Map)['x'] =
                  2,
          throwsUnsupportedError,
        );

        // Value equality & toString checks
        final pack2 = await loader.load('es-PR');
        expect(pack2, pack);
        expect(pack2.hashCode, pack.hashCode);
        expect(pack.toString(), contains('es-PR'));
        expect(
          pack.audioManifest['clip_greet'].toString(),
          contains('clip_greet'),
        );
      },
    );

    test('loads valid RTL Arabic pack with dual morphological form', () async {
      final files = Files({
        'ar-EG/manifest.json': jsonEncode({
          'schemaVersion': 1,
          'packCode': 'ar-EG',
          'language': _validLanguageJson(
            code: 'ar-EG',
            englishName: 'Arabic (Egypt)',
            nativeName: 'العربية',
            recognitionLocale: 'ar-EG',
            direction: 'rtl',
            script: 'Arab',
            partnerName: 'Nadia',
          ),
          'rooms': ['rooms/home_living.json'],
          'files': {
            'items': 'data/vocab.json',
            'dialogueRules': 'data/rules.json',
            'audioManifest': 'audio_manifest.json',
          },
        }),
        'ar-EG/data/vocab.json': jsonEncode({
          'items': [
            {
              'id': 'kitab',
              'lemma': 'كتاب',
              'kind': 'word',
              'level': 'a1',
              'forms': {
                'singular': 'كتاب',
                'dual': 'كتابان',
                'plural': 'كتب',
                'gender': 'm',
              },
            },
          ],
        }),
        'ar-EG/places.json': jsonEncode({
          'nodes': [
            {'id': 'n_home', 'x': 0, 'y': 0},
          ],
          'streets': <Object?>[],
          'buildings': [
            {'id': 'b_home', 'nodeId': 'n_home', 'entryRoomId': 'home_living'},
          ],
        }),
        'ar-EG/npcs.json': jsonEncode({
          'npcs': [_validNpcJson(homeBuildingId: 'b_home')],
        }),
        'ar-EG/data/rules.json': jsonEncode({
          'dialogueRules': [
            {
              'id': 'r_dual',
              'template': 'عندي {item:dual}',
              'dueWordSlot': 'item',
            },
          ],
        }),
        'ar-EG/numbers.json': jsonEncode(_validNumbersJson()),
        'ar-EG/rooms/home_living.json': jsonEncode(
          _validRoomJson(
            touchAreas: const [
              {
                'id': 'ta_book',
                'itemId': 'kitab',
                'x': 0,
                'y': 0,
                'w': 20,
                'h': 20,
              },
            ],
            signAnchors: const [],
          ),
        ),
        'ar-EG/audio_manifest.json': jsonEncode({
          'clip_1': {'path': 'audio/clip_1.mp3', 'text': 'مرحبا'},
        }),
      });

      final pack = await TownPackLoader(files.call).load('ar-EG');
      expect(pack.language.direction, LanguageDirection.rtl);
      expect(pack.language.script, 'Arab');
      expect(pack.items['kitab']!.forms['dual'], 'كتابان');
      expect(pack.signs, isEmpty);
      expect(pack.audioManifest['clip_1']!.text, 'مرحبا');
    });

    test('supports various audio_manifest.json shapes', () async {
      for (final shape in [
        [
          {'id': 'c1', 'path': 'a/c1.mp3'},
        ],
        {
          'clips': {
            'c1': {'path': 'a/c1.mp3'},
          },
        },
        {
          'c1': {'path': 'a/c1.mp3'},
        },
      ]) {
        final files = Files(_basePackFiles(audioOverride: shape));
        final pack = await TownPackLoader(files.call).load('es-PR');
        expect(pack.audioManifest['c1']?.path, 'a/c1.mp3');
      }

      final pathClipFiles = Files(
        _basePackFiles(
          audioOverride: {
            'schemaVersion': 1,
            'clips': {
              'path': {'path': 'audio/es-PR/path.mp3'},
            },
          },
        ),
      );
      final pathClipPack = await TownPackLoader(pathClipFiles.call)
          .load('es-PR');
      expect(pathClipPack.audioManifest.keys, ['path']);
      expect(pathClipPack.audioManifest['path']?.clipId, 'path');
      expect(pathClipPack.audioManifest['path']?.path, 'audio/es-PR/path.mp3');
    });
  });

  group('TownPackLoader recorded audio metadata', () {
    TownPackLoader loaderForClip(Map<String, Object?> fields) {
      final files = Files(
        _basePackFiles(
          audioOverride: {
            'clip_greet': {'path': 'audio/clip_greet.mp3', ...fields},
          },
        ),
      );
      return TownPackLoader(files.call);
    }

    test('exposes only recorded clip ids as an immutable set', () async {
      final files = Files(
        _basePackFiles(
          audioOverride: {
            'recorded_voice': {
              'path': 'audio/recorded_voice.mp3',
              'recordedVoice': 'voice_rosa',
            },
            'legacy_recorded': {
              'path': 'audio/legacy_recorded.mp3',
              'metadata': {'recorded': true},
            },
            'explicitly_unrecorded': {
              'path': 'audio/explicitly_unrecorded.mp3',
              'recordedVoice': 'voice_rosa',
              'metadata': {'recorded': false},
            },
            'missing_flag': {'path': 'audio/missing_flag.mp3'},
            'string_flag': {
              'path': 'audio/string_flag.mp3',
              'metadata': {'recorded': 'true'},
            },
          },
        ),
      );
      final pack = await TownPackLoader(files.call).load('es-PR');

      const expected = {'recorded_voice', 'legacy_recorded'};
      expect(pack.recordedClipIds, expected);
      expect(TownPackRecordedClips(pack).recordedClipIds, expected);
      expect(
        () => pack.recordedClipIds.add('missing_flag'),
        throwsUnsupportedError,
      );
    });

    test('exposes a known empty set when no clips are recorded', () async {
      final pack = await loaderForClip({}).load('es-PR');

      expect(pack.recordedClipIds, isEmpty);
      expect(TownPackRecordedClips(pack).recordedClipIds, isEmpty);
    });

    test(
      'marks a nonblank recordedVoice and keeps its original value',
      () async {
        final pack = await loaderForClip({'recordedVoice': ' voice_rosa '})
            .load('es-PR');

        expect(pack.audioManifest['clip_greet']!.metadata, {
          'recordedVoice': ' voice_rosa ',
          'recorded': true,
        });
      },
    );

    test(
      'keeps other metadata and only treats boolean false as an override',
      () async {
        final pack = await loaderForClip({
          'recordedVoice': 'voice_rosa',
          'metadata': {'recorded': 'false', 'duration': 1.5},
        }).load('es-PR');

        expect(pack.audioManifest['clip_greet']!.metadata, {
          'recordedVoice': 'voice_rosa',
          'recorded': true,
          'duration': 1.5,
        });
      },
    );

    test('leaves audio unrecorded when recordedVoice is absent', () async {
      final pack = await loaderForClip({}).load('es-PR');

      expect(pack.audioManifest['clip_greet']!.metadata, isEmpty);
    });

    test('respects an explicit boolean false with recordedVoice', () async {
      final pack = await loaderForClip({
        'recordedVoice': 'voice_rosa',
        'metadata': {'recorded': false},
      }).load('es-PR');

      expect(pack.audioManifest['clip_greet']!.metadata, {
        'recordedVoice': 'voice_rosa',
        'recorded': false,
      });
    });

    test(
      'keeps legacy recorded metadata when recordedVoice is absent',
      () async {
        const metadata = {'recorded': true, 'recordedVoice': 'legacy_voice'};
        final pack = await loaderForClip({'metadata': metadata}).load('es-PR');

        expect(pack.audioManifest['clip_greet']!.metadata, metadata);
      },
    );

    test('ignores blank recordedVoice and preserves metadata', () async {
      const metadata = {'recordedVoice': 'legacy_voice', 'duration': 1.5};
      final pack = await loaderForClip({
        'recordedVoice': ' \t ',
        'metadata': metadata,
      }).load('es-PR');

      expect(pack.audioManifest['clip_greet']!.metadata, metadata);
    });

    test(
      'rejects a non-string recordedVoice at its audio entry path',
      () async {
        final error = await _expectValidationFailure(
          loaderForClip({'recordedVoice': 42}),
          'es-PR',
        );

        expect(
          error.issues.map((issue) => (issue.code, issue.path)),
          contains((
            'invalid_audio_manifest',
            'audioManifest.clip_greet.recordedVoice',
          )),
        );
      },
    );
  });

  group('TownPackLoader "extends" overlay merging', () {
    test('thin dialect overlay inherits untouched base files and overrides selectively', () async {
      final base = _basePackFiles(
        packCode: 'es-PR',
        itemsOverride: [
          _validItemJson(
            id: 'item_1',
            lemma: 'china',
            isCore: true,
            area: 'hungry',
          ),
          _validItemJson(id: 'item_2', lemma: 'guagua'),
          _validItemJson(id: 'item_3', lemma: 'zafacon'),
          _validItemJson(id: 'item_4', lemma: 'agua'),
        ],
        rulesOverride: [
          {
            'id': 'r1',
            'template': 'Hola {item:singular}',
            'dueWordSlot': 'item',
          },
          {
            'id': 'r2',
            'template': 'Adios {item:plural}',
            'dueWordSlot': 'item',
          },
          {'id': 'r3', 'template': 'Buenos dias {npc}'},
        ],
        roomsOverride: {
          'home_living': _validRoomJson(
            id: 'home_living',
            buildingId: 'b_home',
            touchAreas: const [
              {
                'id': 'ta_1',
                'itemId': 'item_1',
                'x': 10,
                'y': 10,
                'w': 20,
                'h': 20,
              },
            ],
          ),
          'bakery_front': _validRoomJson(
            id: 'bakery_front',
            buildingId: 'b_bakery',
            touchAreas: const [],
            signAnchors: const [],
          ),
        },
        audioOverride: [
          {'clipId': 'clip_1', 'path': 'pr/c1.mp3', 'speakerId': 'rosa'},
          {'clipId': 'clip_2', 'path': 'pr/c2.mp3', 'speakerId': 'rosa'},
        ],
      );

      final overlay = <String, String>{
        'es-419/manifest.json': jsonEncode({
          'schemaVersion': 1,
          'packCode': 'es-419',
          'extends': 'es-PR',
          'files': {'audioManifest': 'audio_manifest.json'},
          'language': {
            'code': 'es-419',
            'nativeName': 'Español (Latinoamérica)',
            'micWords': {'ready': 'Habla ahora'},
          },
        }),
        'es-419/items.json': jsonEncode([
          {'id': 'item_1', 'lemma': 'naranja'},
          {'id': 'item_2', 'lemma': 'autobus'},
          {'id': 'item_3', 'lemma': 'basurero'},
        ]),
        'es-419/dialogue_rules.json': jsonEncode([
          {'id': 'r1', 'template': 'Buenas {item:singular}'},
          {'id': 'r2', 'template': 'Hasta luego {item:plural}'},
        ]),
        'es-419/audio_manifest.json': jsonEncode([
          {'clipId': 'clip_1', 'path': 'latam/c1.mp3'},
        ]),
      };

      final files = Files({...base, ...overlay});
      final pack = await TownPackLoader(files.call).load('es-419');

      expect(pack.packCode, 'es-419');
      expect(pack.extendsPackCode, 'es-PR');
      expect(pack.inheritanceChain, ['es-PR', 'es-419']);
      expect(pack.language.code, 'es-419');
      expect(pack.language.englishName, 'Spanish (Puerto Rico)');
      expect(pack.language.micWords['ready'], 'Habla ahora');
      expect(pack.language.micWords['listening'], 'Listening');
      expect(pack.items.keys.toList(), [
        'item_1',
        'item_2',
        'item_3',
        'item_4',
      ]);
      expect(pack.items['item_1']!.lemma, 'naranja');
      expect(pack.items['item_1']!.isCore, isTrue);
      expect(pack.items['item_1']!.area, NeedArea.hungry);
      expect(pack.items['item_2']!.lemma, 'autobus');
      expect(pack.items['item_3']!.lemma, 'basurero');
      expect(pack.items['item_4']!.lemma, 'agua');
      expect(pack.dialogueRules.map((r) => r.id), ['r1', 'r2', 'r3']);
      expect(pack.dialogueRules[0].template, 'Buenas {item:singular}');
      expect(pack.dialogueRules[0].dueWordSlot, 'item');
      expect(pack.dialogueRules[2].template, 'Buenos dias {npc}');
      expect(pack.audioManifest['clip_1']!.path, 'latam/c1.mp3');
      expect(pack.audioManifest['clip_1']!.speakerId, 'rosa');
      expect(pack.audioManifest['clip_2']!.path, 'pr/c2.mp3');
      expect(pack.rooms.keys, ['home_living', 'bakery_front']);
      expect(pack.npcs['rosa']!.name, 'Rosa');
      expect(pack.signs['welcome_sign'], 'Bienvenidos');
    });

    test('multi-level extends merges places, npcs, numbers, rooms, signs, and audio', () async {
      final layer0 = _basePackFiles(
        packCode: 'base',
        manifestOverride: {
          'schemaVersion': 1,
          'packCode': 'base',
          'language': _validLanguageJson(code: 'base'),
          'rooms': ['home_living', 'bakery_front'],
          'files': {
            'signs': 'signs.json',
            'audioManifest': 'audio_manifest.json',
          },
          'signs': {
            'manifest_only': 'FromManifest',
            'shared_sign': 'ManifestVal',
          },
        },
        placesOverride: {
          ..._validPlacesJson(),
          'signs': {'shared_sign': 'PlacesVal', 'places_only': 'FromPlaces'},
        },
        signsOverride: {'welcome_sign': 'BaseWelcome', 'drop_me': 'OldSign'},
      );

      final layer1 = <String, String>{
        'mid/manifest.json': jsonEncode({
          'schemaVersion': 1,
          'packCode': 'mid',
          'extends': 'base',
          'files': {'signs': 'signs.json'},
          'rooms': ['home_living'],
        }),
        'mid/places.json': jsonEncode({
          'nodes': [
            {'id': 'n_park', 'x': 200, 'y': 50},
          ],
          'buildings': [
            {'id': 'b_bakery', 'nodeId': 'n_bakery', 'primaryArea': 'lonely'},
          ],
        }),
        'mid/npcs.json': jsonEncode([
          {
            'id': 'rosa',
            'name': 'Doña Rosa',
            'appearance': {'hairColorId': 'silver'},
          },
        ]),
        'mid/numbers.json': jsonEncode({
          'countWords': {
            '1': {'f': null, 'default': 'uno'},
          },
          'digitWords': {'0': null, '3': 'tres'},
        }),
        'mid/rooms/home_living.json': jsonEncode({
          'id': 'home_living',
          'spots': {
            'sofa': {'x': 80, 'y': 100},
          },
          'touchAreas': [
            {'id': 'ta_bread', 'w': 60},
          ],
          'walkablePolygon': [
            {'x': 10, 'y': 70},
            {'x': 300, 'y': 70},
            {'x': 300, 'y': 170},
          ],
        }),
        'mid/signs.json': jsonEncode({
          'drop_me': null,
          'welcome_sign': 'MidWelcome',
        }),
      };

      final layer2 = <String, String>{
        'leaf/manifest.json': jsonEncode({
          'schemaVersion': 1,
          'packCode': 'leaf',
          'extends': 'mid',
          'files': {'signs': 'signs.json'},
        }),
        'leaf/signs.json': jsonEncode({'welcome_sign': 'LeafWelcome'}),
      };

      final files = Files({...layer0, ...layer1, ...layer2});
      final pack = await TownPackLoader(files.call).load('leaf');

      expect(pack.inheritanceChain, ['base', 'mid', 'leaf']);
      expect(pack.extendsPackCode, 'mid');
      expect(pack.layout.nodeById('n_park')?.x, 200);
      expect(
        pack.layout.buildingById('b_bakery')?.primaryArea,
        NeedArea.lonely,
      );
      expect(pack.npcs['rosa']!.name, 'Doña Rosa');
      expect(pack.npcs['rosa']!.appearance.hairColorId, 'silver');
      expect(pack.npcs['rosa']!.appearance.bodyId, 'body_1');
      expect(pack.countWords[1], {'m': 'un', 'default': 'uno'});
      expect(pack.digitWords.containsKey('0'), isFalse);
      expect(pack.digitWords['3'], 'tres');
      expect(
        pack.rooms['home_living']!.spots.keys,
        containsAll(['door', 'counter', 'sofa']),
      );
      expect(pack.rooms['home_living']!.touchAreas.first.w, 60);
      expect(pack.rooms['home_living']!.walkablePolygon, hasLength(3));
      expect(pack.signs['shared_sign'], 'PlacesVal');
      expect(pack.signs['manifest_only'], 'FromManifest');
      expect(pack.signs['places_only'], 'FromPlaces');
      expect(pack.signs['welcome_sign'], 'LeafWelcome');
      expect(pack.signs.containsKey('drop_me'), isFalse);
    });

    test('reports invalid_json in an undeclared overlay items file', () async {
      final files = Files({
        ..._basePackFiles(packCode: 'es-PR'),
        'es-419/manifest.json': jsonEncode({
          'schemaVersion': 1,
          'packCode': 'es-419',
          'extends': 'es-PR',
        }),
        'es-419/items.json': '{not valid json',
      });

      await _expectValidationFailure(
        TownPackLoader(files.call),
        'es-419',
        expectedCode: 'invalid_json',
      );
    });

    test(
      'rejects overlay overrides that violate merged-pack validation',
      () async {
        final filesDropForm = Files({
          ..._basePackFiles(packCode: 'es-PR'),
          'es-419/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'es-419',
            'extends': 'es-PR',
          }),
          'es-419/items.json': jsonEncode([
            {
              'id': 'pan',
              'forms': {'plural': null},
            },
          ]),
        });
        await _expectValidationFailure(
          TownPackLoader(filesDropForm.call),
          'es-419',
          expectedCode: 'missing_morphological_form',
        );

        final filesDropArea = Files({
          ..._basePackFiles(packCode: 'es-PR'),
          'es-419/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'es-419',
            'extends': 'es-PR',
          }),
          'es-419/items.json': jsonEncode([
            {'id': 'pan', 'area': null},
          ]),
        });
        await _expectValidationFailure(
          TownPackLoader(filesDropArea.call),
          'es-419',
          expectedCode: 'core_item_missing_area',
        );

        final filesTwoDue = Files({
          ..._basePackFiles(packCode: 'es-PR'),
          'es-419/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'es-419',
            'extends': 'es-PR',
          }),
          'es-419/dialogue_rules.json': jsonEncode([
            {'id': 'r_greet', 'template': 'Quiero {item} y {extra}'},
          ]),
        });
        await _expectValidationFailure(
          TownPackLoader(filesTwoDue.call),
          'es-419',
          expectedCode: 'multiple_due_words',
        );
      },
    );
  });

  group('TownPackLoader cycle, manifest, and file failures', () {
    test('reports layer and merged validation issues in order', () async {
      final doorway = _doorwayJson('exit');
      final files = Files({
        ..._basePackFiles(),
        'leaf/manifest.json': jsonEncode({
          'extends': 'es-PR',
          'rooms': ['home_living'],
          'files': {'signs': 'signs.json'},
        }),
        'leaf/rooms/home_living.json': jsonEncode({
          'id': 'home_living',
          'level': 'unknown',
          'doorways': [doorway, doorway],
        }),
        'leaf/signs.json': jsonEncode({'bad_sign': 42}),
        'leaf/numbers.json': jsonEncode({
          'digitWords': {'0': 42},
        }),
      });

      final error = await _expectValidationFailure(
        TownPackLoader(files.call),
        'leaf',
      );
      expect(error.issues, const [
        TownPackValidationIssue(
          code: 'duplicate_id',
          path: 'leaf/rooms/home_living.json.doorways[1].id',
          message: 'Duplicate id "exit" in room "doorways".',
        ),
        TownPackValidationIssue(
          code: 'invalid_signs',
          path: 'signs.bad_sign',
          message: 'Sign "bad_sign" must have a non-empty key and non-empty string text.',
        ),
        TownPackValidationIssue(
          code: 'invalid_numbers',
          path: 'numbers.digitWords.0',
          message: 'digitWords["0"] must have a non-empty key and non-empty string value.',
        ),
        TownPackValidationIssue(
          code: 'invalid_room_layout',
          path: 'rooms.home_living.level',
          message: 'Room "home_living" has missing or invalid level "unknown".',
        ),
      ]);
    });

    test(
      'detects self-cycle, 2-node cycle, and excessive inheritance depth',
      () async {
        final selfFiles = Files({
          'a/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'a',
            'extends': 'a',
          }),
        });
        await _expectValidationFailure(
          TownPackLoader(selfFiles.call),
          'a',
          expectedCode: 'circular_extends',
        );

        final twoCycleFiles = Files({
          'a/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'a',
            'extends': 'b',
          }),
          'b/manifest.json': jsonEncode({
            'schemaVersion': 1,
            'packCode': 'b',
            'extends': 'a',
          }),
        });
        await _expectValidationFailure(
          TownPackLoader(twoCycleFiles.call),
          'a',
          expectedCode: 'circular_extends',
        );

        final deepMap = <String, String>{};
        for (var i = 0; i < 9; i++) {
          deepMap['p$i/manifest.json'] = jsonEncode({
            'schemaVersion': 1,
            'packCode': 'p$i',
            if (i < 8) 'extends': 'p${i + 1}' else 'rooms': ['r1'],
          });
        }
        await _expectValidationFailure(
          TownPackLoader(Files(deepMap).call),
          'p0',
          expectedCode: 'extends_too_deep',
        );
      },
    );

    test('rejects JSON literal null in manifest.json and required files with invalid_json', () async {
      final nullManifest = Files({
        ..._basePackFiles(),
        'es-PR/manifest.json': 'null',
      });
      final manifestError = await _expectValidationFailure(
        TownPackLoader(nullManifest.call),
        'es-PR',
        expectedCode: 'invalid_json',
      );
      expect(manifestError.issues, isNotEmpty);

      final nullItems = Files({
        ..._basePackFiles(),
        'es-PR/items.json': 'null',
      });
      await _expectValidationFailure(
        TownPackLoader(nullItems.call),
        'es-PR',
        expectedCode: 'invalid_json',
      );
    });

    test('rejects unsafe pack codes, bad schemaVersion, packCode mismatch, unsafe files, and missing base files', () async {
      final files = Files(_basePackFiles());
      final loader = TownPackLoader(files.call);

      await _expectValidationFailure(
        loader,
        '../secret',
        expectedCode: 'invalid_pack_code',
      );
      await _expectValidationFailure(
        loader,
        '',
        expectedCode: 'invalid_pack_code',
      );

      final badVer = Files({
        ..._basePackFiles(
          manifestOverride: {
            'schemaVersion': 2,
            'packCode': 'es-PR',
            'language': _validLanguageJson(),
            'rooms': ['home_living', 'bakery_front'],
          },
        ),
      });
      await _expectValidationFailure(
        TownPackLoader(badVer.call),
        'es-PR',
        expectedCode: 'unsupported_schema_version',
      );

      final mismatch = Files({
        ..._basePackFiles(
          manifestOverride: {
            'schemaVersion': 1,
            'packCode': 'other',
            'language': _validLanguageJson(),
            'rooms': ['home_living', 'bakery_front'],
          },
        ),
      });
      await _expectValidationFailure(
        TownPackLoader(mismatch.call),
        'es-PR',
        expectedCode: 'pack_code_mismatch',
      );

      final unsafeOverride = Files({
        ..._basePackFiles(
          manifestOverride: {
            'schemaVersion': 1,
            'packCode': 'es-PR',
            'language': _validLanguageJson(),
            'rooms': ['home_living', 'bakery_front'],
            'files': {'items': '../items.json'},
          },
        ),
      });
      await _expectValidationFailure(
        TownPackLoader(unsafeOverride.call),
        'es-PR',
        expectedCode: 'invalid_manifest',
      );

      final missingBase = _basePackFiles()..remove('es-PR/numbers.json');
      await _expectValidationFailure(
        TownPackLoader(Files(missingBase).call),
        'es-PR',
        expectedCode: 'missing_file',
      );
    });

    test('rejects duplicate IDs within a single layer', () async {
      final dupItems = Files(
        _basePackFiles(
          itemsOverride: [
            _validItemJson(id: 'pan'),
            _validItemJson(id: 'pan', lemma: 'pan2'),
          ],
        ),
      );
      await _expectValidationFailure(
        TownPackLoader(dupItems.call),
        'es-PR',
        expectedCode: 'duplicate_id',
      );

      final dupTouch = Files(
        _basePackFiles(
          roomsOverride: {
            'home_living': _validRoomJson(
              touchAreas: const [
                {
                  'id': 'ta_1',
                  'itemId': 'pan',
                  'x': 0,
                  'y': 0,
                  'w': 10,
                  'h': 10,
                },
                {
                  'id': 'ta_1',
                  'itemId': 'pan',
                  'x': 20,
                  'y': 0,
                  'w': 10,
                  'h': 10,
                },
              ],
            ),
            'bakery_front': _validRoomJson(
              id: 'bakery_front',
              buildingId: 'b_bakery',
              touchAreas: const [],
              signAnchors: const [],
            ),
          },
        ),
      );
      await _expectValidationFailure(
        TownPackLoader(dupTouch.call),
        'es-PR',
        expectedCode: 'duplicate_id',
      );
    });
  });

  group('TownPackLoader item meaning', () {
    test('preserves text and accepts omitted and null meanings', () async {
      const meaning = '  bread  ';
      final files = Files(
        _basePackFiles(
          itemsOverride: [
            {..._validItemJson(id: 'pan'), 'meaning': meaning},
            _validItemJson(id: 'omitted'),
            {..._validItemJson(id: 'explicit_null'), 'meaning': null},
          ],
          rulesOverride: const [],
        ),
      );

      final pack = await TownPackLoader(files.call).load('es-PR');

      expect(pack.items['pan']!.meaning, meaning);
      expect(pack.items['omitted']!.meaning, isNull);
      expect(pack.items['explicit_null']!.meaning, isNull);
    });

    for (final (description, value) in [
      ('non-string', 42),
      ('empty', ''),
      ('whitespace-only', ' \t\n'),
    ]) {
      test('reports an invalid item field for $description meaning', () async {
        final files = Files(
          _basePackFiles(
            itemsOverride: [
              _validItemJson(id: 'pan'),
              {..._validItemJson(id: 'invalid'), 'meaning': value},
            ],
            rulesOverride: const [],
          ),
        );

        final error = await _expectValidationFailure(
          TownPackLoader(files.call),
          'es-PR',
        );

        final issue = error.issues.single;
        expect(issue.code, 'invalid_item_field');
        expect(issue.path, 'items.invalid.meaning');
      });
    }
  });

  group('TownPackLoader strict schema validation', () {
    test('validates item level, kind, speakingTier, situationId, and core NeedArea', () async {
      Future<void> checkItem(
        Map<String, Object?> badItem,
        String expectedCode,
      ) async {
        final files = Files(
          _basePackFiles(itemsOverride: [badItem], rulesOverride: const []),
        );
        await _expectValidationFailure(
          TownPackLoader(files.call),
          'es-PR',
          expectedCode: expectedCode,
        );
      }

      await checkItem({
        'id': 'w1',
        'lemma': 'w1',
        'kind': 'word',
      }, 'missing_item_level');
      await checkItem({
        'id': 'w1',
        'lemma': 'w1',
        'kind': 'word',
        'level': 'c1',
      }, 'invalid_item_level');
      await checkItem({
        'id': 'w1',
        'lemma': 'w1',
        'level': 'a1',
      }, 'missing_item_kind');
      await checkItem({
        'id': 'w1',
        'lemma': 'w1',
        'kind': 'idiom',
        'level': 'a1',
      }, 'invalid_item_kind');
      await checkItem(
        _validItemJson(id: 'w1', level: 'a2', situationId: 's1'),
        'missing_speaking_tier',
      );
      await checkItem(
        _validItemJson(id: 'w1', level: 'a1', speakingTier: 'passive'),
        'invalid_speaking_tier',
      );
      await checkItem(
        _validItemJson(id: 'w1', level: 'a2', speakingTier: 'active'),
        'missing_situation_id',
      );
      for (final badSit in ['s0', 's11', 'S1']) {
        await checkItem(
          _validItemJson(
            id: 'w1',
            level: 'a2',
            speakingTier: 'active',
            situationId: badSit,
          ),
          'invalid_situation_id',
        );
      }
      await checkItem(
        _validItemJson(id: 'w1', isCore: true),
        'core_item_missing_area',
      );
      await checkItem(
        _validItemJson(id: 'w1', isCore: true, area: 'bored'),
        'invalid_item_area',
      );

      // Verify s1..s10 all pass on A2
      for (var i = 1; i <= 10; i++) {
        final files = Files(
          _basePackFiles(
            itemsOverride: [
              _validItemJson(
                id: 'pan',
                level: 'a2',
                speakingTier: 'active',
                situationId: 's$i',
              ),
            ],
            rulesOverride: const [],
          ),
        );
        final pack = await TownPackLoader(files.call).load('es-PR');
        expect(pack.items['pan']!.situationId, 's$i');
      }
    });

    test('validates morphological forms, countWords, scoped criteria, and unknown itemId', () async {
      // Missing explicit {item:plural}
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              itemsOverride: [
                _validItemJson(id: 'pan', forms: const {'singular': 'pan'}),
              ],
              rulesOverride: [
                {
                  'id': 'r1',
                  'template': 'Quiero {item:plural}',
                  'dueWordSlot': 'item',
                },
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // Missing implicit {article}
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              itemsOverride: [
                _validItemJson(id: 'pan', forms: const {'singular': 'pan'}),
              ],
              rulesOverride: [
                {
                  'id': 'r1',
                  'template': 'Quiero {article} {item:singular}',
                  'dueWordSlot': 'item',
                },
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // Missing {item:measureWord}
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              itemsOverride: [
                _validItemJson(id: 'pan', forms: const {'singular': 'pan'}),
              ],
              rulesOverride: [
                {
                  'id': 'r1',
                  'template': 'Dame {item:measureWord} {item:singular}',
                  'dueWordSlot': 'item',
                },
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // {count} {item} missing plural on matching item
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              itemsOverride: [
                _validItemJson(
                  id: 'pan',
                  forms: const {'singular': 'pan', 'gender': 'm'},
                ),
              ],
              rulesOverride: [
                {'id': 'r1', 'template': 'Quiero {count} {item}'},
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // {count} missing countWords 1..5
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              numbersOverride: {
                'countWords': {
                  '1': {'default': 'uno'},
                  '2': {'default': 'dos'},
                },
                'digitWords': {'1': 'uno'},
              },
              rulesOverride: [
                {'id': 'r1', 'template': 'Quiero {count} {item}'},
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // {count} missing matching gender key when countWords[1] has no default
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              itemsOverride: [
                _validItemJson(
                  id: 'pan',
                  forms: const {
                    'singular': 'pan',
                    'plural': 'panes',
                    'gender': 'n',
                  },
                ),
              ],
              rulesOverride: [
                {'id': 'r1', 'template': 'Quiero {count} {item}'},
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // Scoped itemTags skips items without those tags!
      final scopedPass = await TownPackLoader(
        Files(
          _basePackFiles(
            itemsOverride: [
              _validItemJson(
                id: 'pan',
                tags: const ['countable'],
                forms: const {
                  'singular': 'pan',
                  'plural': 'panes',
                  'gender': 'm',
                },
              ),
              _validItemJson(
                id: 'agua',
                tags: const ['uncountable'],
                forms: const {'singular': 'agua'},
              ),
            ],
            rulesOverride: [
              {
                'id': 'r_countable',
                'template': 'Quiero {count} {item}',
                'criteria': {
                  'itemTags': ['countable'],
                },
              },
            ],
          ),
        ).call,
      ).load('es-PR');
      expect(scopedPass.dialogueRules, hasLength(1));

      // Unscoped fails because 'agua' lacks plural/gender
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              itemsOverride: [
                _validItemJson(
                  id: 'pan',
                  tags: const ['countable'],
                  forms: const {
                    'singular': 'pan',
                    'plural': 'panes',
                    'gender': 'm',
                  },
                ),
                _validItemJson(
                  id: 'agua',
                  tags: const ['uncountable'],
                  forms: const {'singular': 'agua'},
                ),
              ],
              rulesOverride: [
                {'id': 'r_unscoped', 'template': 'Quiero {count} {item}'},
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'missing_morphological_form',
      );

      // Unknown itemId in criteria
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              rulesOverride: [
                {
                  'id': 'r_bad_ref',
                  'template': 'Hola',
                  'criteria': {'itemId': 'no_such_item'},
                },
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'invalid_dialogue_rule',
      );
    });

    test(
      'validates graded >1 due word rules and allows reusing same slot twice',
      () async {
        // Reusing same slot twice passes
        final reuseOk = await TownPackLoader(
          Files(
            _basePackFiles(
              rulesOverride: [
                {
                  'id': 'r_reuse_1',
                  'template': 'Dame {item:article} {item:singular}',
                  'dueWordSlot': 'item',
                  'criteria': {'itemKind': 'word'},
                },
                {
                  'id': 'r_reuse_2',
                  'template': 'Dame {article} {item:singular}',
                  'dueWordSlot': 'item',
                  'criteria': {'graded': true, 'itemKind': 'word'},
                },
              ],
            ),
          ).call,
        ).load('es-PR');
        expect(reuseOk.dialogueRules, hasLength(2));

        // All multiple due word failure patterns
        final badRules = <Map<String, Object?>>[
          {
            'id': 'r_slot_plus_second',
            'template': 'Quiero {item} y {other}',
            'dueWordSlot': 'item',
          },
          {
            'id': 'r_graded_two',
            'template': 'Quiero {word1} y {word2}',
            'criteria': {'graded': true},
          },
          {
            'id': 'r_speaking_two',
            'template': 'Di {word1} y {word2}',
            'criteria': {'promptKind': 'speaking'},
          },
          {
            'id': 'r_comma_slot',
            'template': 'Quiero {item}',
            'dueWordSlot': 'item1, item2',
          },
          {
            'id': 'r_slots_list',
            'template': 'Quiero {item}',
            'dueWordSlots': ['item1', 'item2'],
          },
          {
            'id': 'r_max_due',
            'template': 'Quiero {item}',
            'dueWordSlot': 'item',
            'criteria': {'maxDueWords': 2},
          },
        ];

        for (final badRule in badRules) {
          await _expectValidationFailure(
            TownPackLoader(
              Files(_basePackFiles(rulesOverride: [badRule])).call,
            ),
            'es-PR',
            expectedCode: 'multiple_due_words',
          );
        }

        // Malformed braces
        for (final badTpl in [
          'Hola {item',
          'Hola item}',
          'Hola {}',
          'Hola {123}',
        ]) {
          await _expectValidationFailure(
            TownPackLoader(
              Files(
                _basePackFiles(
                  rulesOverride: [
                    {'id': 'r_bad_tpl', 'template': badTpl},
                  ],
                ),
              ).call,
            ),
            'es-PR',
            expectedCode: 'invalid_dialogue_rule',
          );
        }
      },
    );

    test('validates room polygons, touchAreas, signAnchors, spots, dynamicOverlays, layout, NPCs, numbers, signs, and audio', () async {
      Future<void> checkRoom(
        Map<String, Object?> badRoom,
        String expectedCode,
      ) async {
        final files = Files(
          _basePackFiles(
            roomsOverride: {
              'home_living': badRoom,
              'bakery_front': _validRoomJson(
                id: 'bakery_front',
                buildingId: 'b_bakery',
                touchAreas: const [],
                signAnchors: const [],
              ),
            },
          ),
        );
        await _expectValidationFailure(
          TownPackLoader(files.call),
          'es-PR',
          expectedCode: expectedCode,
        );
      }

      // Empty / <3 / collinear / out-of-bounds walkablePolygon
      await checkRoom({
        ..._validRoomJson(),
        'walkablePolygon': <Object?>[],
      }, 'empty_walkable_polygon');
      await checkRoom({
        ..._validRoomJson(),
        'walkablePolygon': [
          {'x': 0, 'y': 0},
          {'x': 10, 'y': 10},
        ],
      }, 'empty_walkable_polygon');
      await checkRoom({
        ..._validRoomJson(),
        'walkablePolygon': [
          {'x': 0, 'y': 0},
          {'x': 100, 'y': 0},
          {'x': 200, 'y': 0},
        ],
      }, 'empty_walkable_polygon');
      await checkRoom({
        ..._validRoomJson(),
        'walkablePolygon': [
          {'x': 0, 'y': 0},
          {'x': 400, 'y': 0},
          {'x': 400, 'y': 100},
        ],
      }, 'empty_walkable_polygon');

      // Out-of-bounds / zero-size touchAreas
      await checkRoom(
        _validRoomJson(
          touchAreas: const [
            {
              'id': 'ta_1',
              'itemId': 'pan',
              'x': 300,
              'y': 10,
              'w': 40,
              'h': 20,
            },
          ],
        ),
        'touch_area_out_of_bounds',
      );
      await checkRoom(
        _validRoomJson(
          touchAreas: const [
            {'id': 'ta_1', 'itemId': 'pan', 'x': 10, 'y': 10, 'w': 0, 'h': 20},
          ],
        ),
        'touch_area_out_of_bounds',
      );

      // Out-of-bounds / zero-size signAnchors
      await checkRoom(
        _validRoomJson(
          signAnchors: const [
            {
              'id': 'sa_1',
              'textKey': 'welcome_sign',
              'x': -1,
              'y': 10,
              'w': 20,
              'h': 20,
            },
          ],
        ),
        'sign_anchor_out_of_bounds',
      );
      await checkRoom(
        _validRoomJson(
          signAnchors: const [
            {
              'id': 'sa_1',
              'textKey': 'welcome_sign',
              'x': 10,
              'y': 10,
              'w': 20,
              'h': 0,
            },
          ],
        ),
        'sign_anchor_out_of_bounds',
      );

      // Missing signAnchor.textKey, unknown touchArea.itemId, unknown room.buildingId, out-of-bounds spots/overlays
      await checkRoom(
        _validRoomJson(
          signAnchors: const [
            {
              'id': 'sa_1',
              'textKey': 'missing_key',
              'x': 10,
              'y': 10,
              'w': 20,
              'h': 20,
            },
          ],
        ),
        'invalid_room_layout',
      );
      await checkRoom(
        _validRoomJson(
          touchAreas: const [
            {
              'id': 'ta_1',
              'itemId': 'missing_item',
              'x': 10,
              'y': 10,
              'w': 20,
              'h': 20,
            },
          ],
        ),
        'invalid_room_layout',
      );
      await checkRoom(
        _validRoomJson(buildingId: 'no_such_building'),
        'invalid_room_layout',
      );
      await checkRoom({
        ..._validRoomJson(),
        'spots': {
          'bad': {'x': 999, 'y': 10},
        },
      }, 'invalid_room_layout');
      await checkRoom({
        ..._validRoomJson(),
        'dynamicOverlays': [
          {'id': 'ov1', 'kind': 'lamp', 'stateFlag': 'on', 'x': 10, 'y': 999},
        ],
      }, 'invalid_room_layout');

      // Unknown NPC homeBuildingId
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              npcsOverride: [_validNpcJson(homeBuildingId: 'unknown_b')],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'invalid_npc',
      );

      // Invalid numbers key (0)
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              numbersOverride: {
                'countWords': {
                  '0': {'default': 'cero'},
                },
                'digitWords': {'0': 'cero'},
              },
              rulesOverride: const [],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'invalid_numbers',
      );

      // Invalid sign (empty text)
      await _expectValidationFailure(
        TownPackLoader(
          Files(_basePackFiles(signsOverride: {'welcome_sign': '   '})).call,
        ),
        'es-PR',
        expectedCode: 'invalid_signs',
      );

      // Invalid audio manifest entry (missing path)
      await _expectValidationFailure(
        TownPackLoader(
          Files(
            _basePackFiles(
              audioOverride: [
                {'clipId': 'c1', 'path': ''},
              ],
            ),
          ).call,
        ),
        'es-PR',
        expectedCode: 'invalid_audio_manifest',
      );
    });
  });
}
