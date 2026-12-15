// Tests for tool/make_town_audio.dart and tool/town_audio/. A small made-up
// pack in a temp folder; no network and no ffmpeg anywhere.
//
// Run at coqui/:  dart test tool/test

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../make_town_audio.dart';

const _key = 'KEY-secret-123';
const _baseline = 'Slow and clear baseline.';
const _slowGuidance = 'Slow down and pause naturally.';
const _fastGuidance = 'Use a clear, conversational tempo.';
final _day = DateTime.utc(2026, 12, 3);

Directory _findRealRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/coqui/pubspec.yaml').existsSync() &&
        File('${dir.path}/coqui/tool/check_boundaries.dart').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('no repo root');
    dir = parent;
  }
}

Map<String, Object?> _clip(
  String id,
  String text, {
  String voice = 'mama__es-PR',
  int wave = 1,
  double dur = 2.0,
  int tok = 30,
  String style = 'A1 Gentle Slow.',
  String? path,
}) => {
  'path': path ?? 'audio/es-PR/$id.mp3',
  'speakerId': voice.split('__').first,
  'voiceId': voice,
  'text': text,
  'style': style,
  'metadata': {'dur': dur, 'tok': tok, 'cat': 'x', 'wave': wave},
};

Map<String, Object?> _rule(
  String id,
  Map<String, Object?> criteria, {
  String? clipId,
}) => {'id': id, 'criteria': criteria, 'template': 'x', 'clipId': ?clipId};

/// A pack of made-up words. Day-1 selection should give, in order:
/// tap_a, tap_b (front room), tap_c (living room), then the lines
/// line_poke, line_greet; template rule_tpl has no clip.
Directory makePack({
  Map<String, Map<String, Object?>>? extraClips,
  String model = 'gemini-3.8-flash-tts',
  String? badPath,
}) {
  final dir = Directory.systemTemp.createTempSync('town_audio_pack_');
  void write(String name, Object? json) {
    final f = File('${dir.path}/$name')..parent.createSync(recursive: true);
    f.writeAsStringSync(jsonEncode(json));
  }

  write('audio_manifest.json', {
    'model': model,
    'dialect': 'es-PR',
    'costEstimate': {
      'retakeBufferMultiplier': 1.25,
      'waves': {
        'wave1_a1': {
          'pacingStandard': 'A1 Gentle Slow',
          'pacingBaselineStyle': _baseline,
          'batchUsd2026': 0.2,
          'batchWithRetakeBufferUsd2026': 0.25,
        },
      },
    },
    'clips': {
      'tap_a': _clip('tap_a', 'la zeta', dur: 1.0, tok: 20),
      'tap_b': _clip(
        'tap_b',
        'el kupo',
        voice: 'papa__es-PR',
        dur: 1.5,
        tok: 22,
        style: 'Clear single-item tap cue.',
      ),
      'tap_c': _clip('tap_c', 'la mopa', dur: 2.0, tok: 24),
      'tap_w2': _clip('tap_w2', 'wave dos', wave: 2),
      'line_poke': _clip('line_poke', '¡Hola zeta!', dur: 2.0, tok: 30),
      'line_greet': _clip('line_greet', 'Buenos zetas.', dur: 3.0, tok: 40),
      'line_other_building': _clip('line_other_building', 'otro'),
      'line_afternoon': _clip('line_afternoon', 'tarde'),
      'line_papa': _clip('line_papa', 'papa'),
      'line_event': _clip('line_event', 'scene'),
      'line_wave2': _clip('line_wave2', 'wave2', wave: 2),
      if (badPath != null) 'line_bad': _clip('line_bad', 'bad', path: badPath),
      ...?extraClips,
    },
  });
  write('items.json', {
    'items': [
      {
        'id': 'i_a',
        'forms': {'clipId': 'tap_a'},
      },
      {
        'id': 'i_b',
        'forms': {'clipId': 'tap_b'},
      },
      {'id': 'i_noforms'},
      {
        'id': 'i_c',
        'forms': {'clipId': 'tap_c'},
      },
      {
        'id': 'i_w2',
        'forms': {'clipId': 'tap_w2'},
      },
    ],
  });
  Map<String, Object?> area(String item) => {'id': 'ta_$item', 'itemId': item};
  write('rooms/family_house_front.json', {
    'touchAreas': [area('i_a'), area('i_noforms'), area('i_b'), area('i_w2')],
  });
  write('rooms/family_house_living.json', {
    'touchAreas': [area('i_c'), area('i_a')], // i_a again: deduplicated
  });
  const ok = {
    'speaker': 'mama',
    'level': 'a1',
    'building': 'family_house',
    'timeBlock': 'morning',
  };
  write('dialogue_rules.json', {
    'rules': [
      _rule('r_poke', {...ok, 'event': 'poke'}, clipId: 'line_poke'),
      _rule('r_tpl', {...ok, 'event': 'prompt'}),
      _rule('r_intro_tpl', {...ok, 'event': 'intro'}),
      _rule('r_other_building', {
        ...ok,
        'building': 'town_park',
        'event': 'greet',
      }, clipId: 'line_other_building'),
      _rule('r_afternoon', {
        ...ok,
        'timeBlock': 'afternoon',
        'event': 'greet',
      }, clipId: 'line_afternoon'),
      _rule('r_papa', {
        ...ok,
        'speaker': 'papa',
        'event': 'greet',
      }, clipId: 'line_papa'),
      _rule('r_event', {...ok, 'event': 'scene_beat'}, clipId: 'line_event'),
      _rule('r_a2', {
        ...ok,
        'level': 'a2',
        'event': 'greet',
      }, clipId: 'line_wave2'),
      _rule('r_wave2', {...ok, 'event': 'greet'}, clipId: 'line_wave2'),
      _rule('r_other_room', {
        ...ok,
        'room': 'family_house_kitchen',
        'event': 'greet',
      }, clipId: 'line_other_building'),
      if (badPath != null)
        _rule('r_bad', {...ok, 'event': 'wrong_item'}, clipId: 'line_bad'),
      _rule('r_greet', {...ok, 'event': 'greet'}, clipId: 'line_greet'),
    ],
  });
  write('npcs.json', {
    'npcs': [
      {'id': 'mama', 'name': 'Doña Zeta'},
    ],
  });
  return dir;
}

/// Everything a run produced.
class Run {
  Run(this.code, this.out, this.err, this.calls);
  final int code;
  final String out;
  final String err;
  final List<Call> calls;
  String get all => '$out$err';
}

class Call {
  Call(this.url, this.headers, this.body);
  final Uri url;
  final Map<String, String> headers;
  final String body;
}

/// A reply with audio and (optionally) usage tokens.
HttpReply audioReply({
  String mime = 'audio/L16;codec=pcm;rate=24000',
  int? prompt,
  int? candidates,
  int? thoughts,
  String? finishReason,
  String data = 'AQIDBA==', // base64 of [1, 2, 3, 4]
}) => HttpReply(
  200,
  jsonEncode({
    'candidates': [
      {
        'finishReason': ?finishReason,
        'content': {
          'parts': [
            {
              'inlineData': {'mimeType': mime, 'data': data},
            },
          ],
        },
      },
    ],
    if (prompt != null)
      'usageMetadata': {
        'promptTokenCount': prompt,
        'candidatesTokenCount': candidates,
        'thoughtsTokenCount': ?thoughts,
      },
  }),
);

Future<Run> drive(
  List<String> args, {
  Map<String, String> env = const {'GEMINI_API_KEY': _key},
  FutureOr<HttpReply> Function(int callNumber, Call call)? reply,
  Encoder? encoder,
  List<Duration>? sleeps,
  DateTime? now,
  bool ffmpeg = true,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final calls = <Call>[];
  final code = await runMakeTownAudio(
    args,
    out: out,
    err: err,
    environment: env,
    transport: (url, headers, body, timeout) async {
      final call = Call(url, headers, body);
      calls.add(call);
      return (reply ?? (n, c) => audioReply())(calls.length, call);
    },
    encoder:
        encoder ??
        (audio, input, path) async => File(path).writeAsBytesSync(audio),
    ffmpegCheck: () async => ffmpeg,
    sleep: (d) async => sleeps?.add(d),
    clock: () => now ?? _day,
  );
  return Run(code, '$out', '$err', calls);
}

void main() {
  late Directory pack;
  late File voices;
  late Directory voicesDir;

  setUp(() {
    pack = makePack();
    voicesDir = Directory.systemTemp.createTempSync('town_audio_voices_');
    voices = File('${voicesDir.path}/voices.json')
      ..writeAsStringSync(
        jsonEncode({
          'mama__es-PR': 'voice_mama1',
          'papa__es-PR': 'voice_papa1',
        }),
      );
  });
  tearDown(() {
    pack.deleteSync(recursive: true);
    voicesDir.deleteSync(recursive: true);
  });

  List<String> dry([List<String> more = const []]) => [
    '--slice',
    'day1',
    '--pack',
    pack.path,
    ...more,
  ];
  List<String> rec([List<String> more = const []]) => [
    ...dry(),
    '--record',
    '--voices',
    voices.path,
    ...more,
  ];
  File ledgerFile() => File('${pack.path}/audio/es-PR/recordings.json');
  Map<String, Object?> ledger() =>
      jsonDecode(ledgerFile().readAsStringSync()) as Map<String, Object?>;

  void writeCast({
    String? mama = 'voice_registry',
    String? papa = 'Puck',
    void Function(
      List<Map<String, Object?>> slots,
      Map<String, Map<String, Object?>> presets,
    )?
    edit,
  }) {
    Map<String, Object?> slot(
      String speaker,
      String? voice,
      String speed,
      num multiplier,
    ) => {
      'slotId': '${speaker}__es-PR',
      'characterId': speaker,
      'dialect': 'es-PR',
      'voiceId': voice,
      'voiceKind': voice == null
          ? 'unassigned'
          : voice.startsWith('voice_')
          ? 'stored_custom'
          : 'prebuilt',
      'status': voice == null ? 'pending' : 'active',
      'speed': speed,
      'speedMultiplier': multiplier,
    };
    final presets = <String, Map<String, Object?>>{
      'slow': {'multiplier': 1.0, 'styleGuidance': _slowGuidance},
      'faster': {'multiplier': 1.15, 'styleGuidance': _fastGuidance},
    };
    final slots = [
      slot('mama', mama, 'slow', 1.0),
      slot('papa', papa, 'faster', 1.15),
    ];
    edit?.call(slots, presets);
    File('${pack.path}/cast_voices.json').writeAsStringSync(
      jsonEncode({
        'schemaVersion': 1,
        'packCode': 'es',
        'provider': 'google_gemini_tts',
        'model': requiredModel,
        'speedPresets': presets,
        'voices': slots,
      }),
    );
  }

  /// The most one call of clip [id] can cost on the test's date.
  double worstOf(String id) {
    final clip = buildPlan(pack.path, day1).clips.firstWhere((c) => c.id == id);
    final voice = clip.voiceId.startsWith('mama')
        ? 'voice_mama1'
        : 'voice_papa1';
    return worstCaseUsd(jsonEncode(requestBody(clip, voice)), standard2026);
  }

  /// A ledger that already holds [usd] spent on an unrelated clip.
  void seed(double usd) {
    ledgerFile()
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'totalUsd': usd,
          'clips': {
            'old': {
              'voiceId': 'v',
              'storedVoice': 's',
              'text': 't',
              'style': 's',
              'seconds': 1,
              'usd': usd,
              'finished': true,
            },
          },
        }),
      );
  }

  List<String> ids(Plan p) => [for (final c in p.clips) c.id];

  test('the per-call output limit is 1024 tokens', () {
    expect(maxOutputTokens, 1024);
  });

  group('selection', () {
    test('order, dedupe and filters', () {
      final plan = buildPlan(pack.path, day1);
      // taps first (rooms in order, areas in order, deduplicated), then lines
      // in rule order; wave 2, no-forms, other building / time / speaker /
      // event / level / room are out.
      expect(ids(plan), ['tap_a', 'tap_b', 'tap_c', 'line_poke', 'line_greet']);
      expect(plan.clips.first.source, ClipSource.wordTap);
      expect(plan.clips.last.source, ClipSource.line);
      expect(plan.speakerName, 'Doña Zeta');
    });

    test('template lines without a clip are reported', () {
      expect(buildPlan(pack.path, day1).silentRuleIds, [
        'r_tpl',
        'r_intro_tpl',
      ]);
    });

    test('a selected clip missing from the manifest is a hard error', () {
      final items = File('${pack.path}/items.json');
      items.writeAsStringSync(
        jsonEncode({
          'items': [
            {
              'id': 'i_a',
              'forms': {'clipId': 'tap_ghost'},
            },
          ],
        }),
      );
      expect(
        () => buildPlan(pack.path, day1),
        throwsA(
          isA<PlanError>().having(
            (e) => e.message,
            'message',
            contains('tap_ghost'),
          ),
        ),
      );
    });

    test('the style label is replaced by the manifest baseline', () {
      final plan = buildPlan(pack.path, day1);
      expect(plan.clips.first.style, _baseline);
      expect(plan.clips[1].style, 'Clear single-item tap cue.');
    });

    test('a model other than gemini-3.8-flash-tts is refused', () async {
      pack.deleteSync(recursive: true);
      pack = makePack(model: 'other-model');
      final run = await drive(dry());
      expect(run.code, 1);
      expect(run.err, contains('gemini-3.8-flash-tts'));
    });

    test('an unsafe manifest path is refused before any call', () async {
      for (final bad in ['/etc/x.mp3', 'audio/../../x.mp3']) {
        pack.deleteSync(recursive: true);
        pack = makePack(badPath: bad);
        voices.writeAsStringSync(
          jsonEncode({
            'mama__es-PR': 'voice_mama1',
            'papa__es-PR': 'voice_papa1',
          }),
        );
        final run = await drive(rec());
        expect(run.code, 1, reason: bad);
        expect(run.err, contains('unsafe path'));
        expect(run.calls, isEmpty);
      }
    });
  });

  group('cost', () {
    test('matches hand-computed numbers for both years', () {
      final plan = buildPlan(pack.path, day1);
      // seconds 1+1.5+2+2+3 = 9.5 -> 237.5 audio tokens; input 20+22+24+30+40 = 136.
      expect(plan.seconds(), closeTo(9.5, 1e-9));
      // Standard 2026: 136*0.50/1e6 + 237.5*9.00/1e6 = 0.000068 + 0.0021375
      expect(plan.usd(standard2026), closeTo(0.0022055, 1e-9));
      // Batch 2026: 136*0.25/1e6 + 237.5*4.50/1e6 = 0.000034 + 0.00106875
      expect(plan.usd(batch2026), closeTo(0.00110275, 1e-9));
      // 2027 doubles everything.
      expect(plan.usd(standard2027), closeTo(0.004411, 1e-9));
      expect(plan.usd(batch2027), closeTo(0.0022055, 1e-9));
    });

    test('the price changes at 2027-01-01 UTC', () {
      expect(standardPriceOn(DateTime.utc(2026, 12, 31, 23, 59)), standard2026);
      expect(standardPriceOn(DateTime.utc(2027)), standard2027);
    });

    test('the dry run prints the numbers and the cap', () async {
      final run = await drive(dry());
      expect(run.out, contains('2026: \$0.0022  with retake buffer \$0.0028'));
      expect(run.out, contains('2027: \$0.0044  with retake buffer \$0.0055'));
      expect(run.out, contains('Cap: \$1.0000'));
      expect(run.out, contains('2026: \$0.0028 of \$1.0000, fits'));
      expect(run.out, contains('2027: \$0.0055 of \$1.0000, fits'));
      expect(
        run.out,
        contains('2 of Doña Zeta\'s matching lines have no clip yet'),
      );
      expect(run.out, contains('r_tpl, r_intro_tpl'));
      expect(run.out, contains('mama__es-PR: 4'));
      expect(run.out, contains('papa__es-PR: 1'));
    });
  });

  group('dry run', () {
    test(
      'is the default: no calls, no files, no key, identical twice',
      () async {
        final before = _listing(pack);
        final a = await drive(dry(), env: const {});
        final b = await drive([...dry(), '--dry-run'], env: const {});
        expect(a.code, 0);
        expect(b.code, 0);
        expect(a.calls, isEmpty);
        expect(b.calls, isEmpty);
        expect(_listing(pack), before);
        expect(a.out, b.out);
        expect(a.err, isEmpty);
      },
    );

    test('flag errors exit 2', () async {
      for (final args in [
        <String>[],
        ['--slice', 'day2'],
        ['--slice'],
        ['--slice', 'day1', '--bogus'],
        ['--slice', 'day1', '--out', 'somewhere'],
        ['--slice', 'day1', '--dry-run', '--record'],
      ]) {
        final run = await drive(args);
        expect(run.code, 2, reason: '$args');
        expect(run.calls, isEmpty);
      }
    });
  });

  group('cast registry', () {
    test('default voices and style guide reach the unchanged request shape', () async {
      writeCast();
      final path = File('${pack.path}/audio_manifest.json');
      final raw = jsonDecode(path.readAsStringSync()) as Map;
      final papa = raw['clips']['tap_b'] as Map;
      papa['style'] =
          'A1 Gentle Slow. $_baseline Clear single-item tap cue. $_fastGuidance';
      path.writeAsStringSync(jsonEncode(raw));
      final plan = buildPlan(pack.path, day1);
      expect(plan.clips.first.voice, 'voice_registry');
      final tap = plan.clips[1];
      expect(tap.voiceId, 'papa__es-PR');
      expect(tap.voice, 'Puck');
      expect(tap.castSpeed, (
        name: 'faster',
        multiplier: 1.15,
        guidance: _fastGuidance,
      ));
      expect(tap.seconds, 1.5);
      expect(tap.inputTokens, 22);
      expect(tap.style, '$_fastGuidance Clear single-item tap cue.');

      final preview = await drive(dry(), env: const {});
      expect(preview.code, 0);
      expect(preview.calls, isEmpty);
      expect(
        preview.out,
        contains('mama__es-PR: 4 | voice_registry | slow (1.0x)'),
      );
      expect(preview.out, contains('papa__es-PR: 1 | Puck | faster (1.15x)'));

      final run = await drive(dry(['--record']));
      expect(run.code, 0, reason: run.err);
      expect(run.calls, hasLength(5));
      expect(jsonDecode(run.calls[1].body), {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {
                'text': papa['text'],
                'speechMetadata': {'style': tap.style},
              },
            ],
          },
        ],
        'generationConfig': {
          'responseModalities': ['AUDIO'],
          'maxOutputTokens': maxOutputTokens,
          'speechConfig': {
            'voiceConfig': {
              'prebuiltVoiceConfig': {'voiceName': 'Puck'},
            },
          },
        },
      });
    });

    test(
      'registry and partial overrides swap voices with recorded ledger entries',
      () async {
        writeCast();
        final first = await drive(dry(['--record']));
        expect(first.code, 0, reason: first.err);
        expect(first.calls, hasLength(5));
        final spent = ledger()['totalUsd'] as num;
        final originalClips = ledger()['clips'] as Map;

        writeCast(mama: 'Kore', papa: 'voice_swapped');
        voices.writeAsStringSync(jsonEncode({'papa__es-PR': 'voice_override'}));
        final plan = buildPlan(pack.path, day1, voicesPath: voices.path);
        expect(plan.clips.first.voice, 'Kore');
        expect(plan.clips.first.style, _slowGuidance);
        expect(plan.clips[1].voice, 'voice_override');
        expect(
          plan.clips[1].style,
          '$_fastGuidance Clear single-item tap cue.',
        );
        final swapped = await drive(rec());
        expect(swapped.code, 0, reason: swapped.err);
        expect(swapped.calls, hasLength(5));
        final clips = ledger()['clips'] as Map;
        expect(clips['tap_a']['voiceId'], 'mama__es-PR');
        expect(clips['tap_a']['storedVoice'], 'Kore');
        expect(clips['tap_b']['storedVoice'], 'voice_override');
        expect(clips['tap_b']['style'], originalClips['tap_b']['style']);
        expect(ledger()['totalUsd'], greaterThan(spent));
        expect((await drive(rec())).calls, isEmpty);
      },
    );

    test(
      'pending slots stay out of requests and can be filled with --voices',
      () async {
        writeCast(papa: null);
        final preview = await drive(dry(), env: const {});
        expect(preview.code, 0);
        expect(
          preview.out,
          contains('papa__es-PR: 1 | unassigned | faster (1.15x)'),
        );
        final run = await drive(dry(['--record']));
        expect(run.code, 0, reason: run.err);
        expect(
          run.out,
          contains('Skipping unassigned cast slots: papa__es-PR'),
        );
        expect(run.calls, hasLength(4));
        expect((ledger()['clips'] as Map).containsKey('tap_b'), isFalse);
        voices.writeAsStringSync(jsonEncode({'papa__es-PR': 'Charon'}));
        final overridden = await drive(rec());
        expect(overridden.code, 0, reason: overridden.err);
        expect(overridden.calls, hasLength(1));
        expect((ledger()['clips'] as Map)['tap_b']['storedVoice'], 'Charon');

        writeCast(mama: null, papa: null);
        final unassigned = await drive(dry(['--record']));
        expect(unassigned.code, 1);
        expect(unassigned.err, contains('no assigned voices'));
        expect(unassigned.calls, isEmpty);
      },
    );

    test(
      'malformed registry and duplicate effective voices refuse without calls',
      () async {
        final cases = {
          'duplicate cast slotId': (
            List<Map<String, Object?>> slots,
            Map<String, Map<String, Object?>> presets,
          ) => slots.add(slots[0]),
          'unknown cast speed': (slots, presets) =>
              slots[1]['speed'] = 'missing',
          'speedMultiplier': (slots, presets) =>
              slots[1]['speedMultiplier'] = 1,
          'styleGuidance': (slots, presets) =>
              presets['slow']!['styleGuidance'] = ' ',
          'invalid multiplier': (slots, presets) =>
              presets['slow']!['multiplier'] = 0,
          'invalid active cast voice': (slots, presets) =>
              slots[1]['voiceId'] = 'voice_BAD',
          'invalid pending cast voice': (slots, presets) =>
              slots[1]['status'] = 'pending',
          'no matching cast slot': (slots, presets) => slots.removeLast(),
        };
        for (final MapEntry(key: message, value: edit) in cases.entries) {
          writeCast(edit: edit);
          for (final args in [
            dry(),
            dry(['--record']),
          ]) {
            final run = await drive(args);
            expect(run.code, 1);
            expect(run.err, contains(message));
            expect(run.calls, isEmpty);
          }
        }
        writeCast();
        for (final (override, message) in [
          ('puck', 'duplicate Gemini voice'),
          ('voice_BAD', 'invalid Gemini voice'),
        ]) {
          voices.writeAsStringSync(jsonEncode({'mama__es-PR': override}));
          final run = await drive(rec());
          expect(run.code, 1);
          expect(run.err, contains(message));
          expect(run.calls, isEmpty);
        }
        expect(ledgerFile().existsSync(), isFalse);
      },
    );
  });

  group('record refusals (zero calls)', () {
    test(
      'no key, no voices file, a missing voice, a bad voice, no ffmpeg',
      () async {
        var run = await drive(rec(), env: const {});
        expect(run.code, 1);
        expect(run.err, contains('GEMINI_API_KEY'));

        run = await drive([...dry(), '--record']);
        expect(run.code, 1);
        expect(run.err, contains('--voices'));

        voices.writeAsStringSync(jsonEncode({'other__es-PR': 'voice_x1'}));
        run = await drive(rec());
        expect(run.code, 1);
        expect(run.err, contains('mama__es-PR, papa__es-PR'));

        voices.writeAsStringSync(
          jsonEncode({'mama__es-PR': 'Voice_BAD', 'papa__es-PR': 'voice_p'}),
        );
        run = await drive(rec());
        expect(run.code, 1);
        expect(run.err, contains('mama__es-PR'));

        voices.writeAsStringSync('not json');
        run = await drive(rec());
        expect(run.code, 1);

        voices.writeAsStringSync(
          jsonEncode({'mama__es-PR': 'voice_m', 'papa__es-PR': 'voice_p'}),
        );
        run = await drive(rec(), ffmpeg: false);
        expect(run.code, 1);
        expect(run.err, contains('ffmpeg'));

        expect(run.calls, isEmpty);
        expect(ledgerFile().existsSync(), isFalse);
      },
    );

    test('a corrupt ledger is refused, never reset', () async {
      ledgerFile()
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('{broken');
      final run = await drive(rec());
      expect(run.code, 1);
      expect(run.err, contains('corrupt'));
      expect(run.calls, isEmpty);
      expect(ledgerFile().readAsStringSync(), '{broken');
    });

    test(
      'the cap refuses up front, counting what the ledger already spent',
      () async {
        ledgerFile()
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(
            jsonEncode({
              'totalUsd': 0.999,
              'clips': {
                'old': {
                  'voiceId': 'v',
                  'text': 't',
                  'style': 's',
                  'seconds': 1,
                  'usd': 0.999,
                  'finished': true,
                },
              },
            }),
          );
        final run = await drive(rec());
        expect(run.code, 1);
        expect(run.out, contains('Refused'));
        expect(run.out, contains(r'over the $1.0000 cap'));
        expect(run.calls, isEmpty);
      },
    );
  });

  group('record', () {
    test('sends exactly the page 31 request, key only in the header', () async {
      final run = await drive(rec());
      expect(run.code, 0, reason: run.all);
      expect(run.calls, hasLength(5));
      final first = run.calls.first;
      expect(
        first.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/'
        'gemini-3.8-flash-tts:generateContent',
      );
      expect(first.headers['x-goog-api-key'], _key);
      expect(first.url.toString(), isNot(contains(_key)));
      expect(jsonDecode(first.body), {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {
                'text': 'la zeta',
                'speechMetadata': {'style': _baseline},
              },
            ],
          },
        ],
        'generationConfig': {
          'maxOutputTokens': maxOutputTokens,
          'responseModalities': ['AUDIO'],
          'speechConfig': {
            'voiceConfig': {
              'prebuiltVoiceConfig': {'voiceName': 'voice_mama1'},
            },
          },
        },
      });
      expect(
        jsonDecode(
          run.calls[1].body,
        )['generationConfig']['speechConfig']['voiceConfig']['prebuiltVoiceConfig']['voiceName'],
        'voice_papa1',
      );
      expect(run.all, isNot(contains(_key)));
      expect(File('${pack.path}/audio/es-PR/tap_a.mp3').existsSync(), isTrue);
      expect(
        File('${pack.path}/audio/es-PR/tap_a.mp3.part').existsSync(),
        isFalse,
      );
    });

    test('writes the ledger after every call, sorted, no timestamps', () async {
      final run = await drive(
        rec(),
        reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
      );
      expect(run.code, 0);
      // 2026 Standard: 100*0.5/1e6 + 1000*9/1e6 = 0.00905 per clip.
      final data = ledger();
      expect(data['totalUsd'], closeTo(0.04525, 1e-9));
      final clips = data['clips'] as Map;
      expect(clips.keys, [
        'line_greet',
        'line_poke',
        'tap_a',
        'tap_b',
        'tap_c',
      ]);
      final a = clips['tap_a'] as Map;
      expect(a['finished'], isTrue);
      expect(a['usd'], closeTo(0.00905, 1e-9));
      expect(a['voiceId'], 'mama__es-PR');
      expect(a['style'], _baseline);
      expect(a.keys.toList(), [...a.keys]..sort());
      expect(ledgerFile().readAsStringSync(), isNot(contains('T0')));
    });

    test('skips finished clips; a retake keeps the earlier spend', () async {
      await drive(
        rec(),
        reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
      );
      var run = await drive(rec());
      expect(run.code, 0);
      expect(run.calls, isEmpty);
      expect(run.out, contains('0 of 5 clips to record'));

      File('${pack.path}/audio/es-PR/tap_b.mp3').deleteSync();
      run = await drive(
        rec(),
        reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
      );
      expect(run.calls, hasLength(1));
      expect(ledger()['totalUsd'], closeTo(0.04525 + 0.00905, 1e-9));
      expect(
        ((ledger()['clips'] as Map)['tap_b'] as Map)['usd'],
        closeTo(0.0181, 1e-9),
      );
    });

    test('a changed text is recorded again', () async {
      await drive(rec());
      final manifest = File('${pack.path}/audio_manifest.json');
      manifest.writeAsStringSync(
        manifest.readAsStringSync().replaceAll('el kupo', 'el kupo nuevo'),
      );
      final run = await drive(rec());
      expect(run.calls, hasLength(1));
    });

    test('429 is retried after 5 then 15 seconds, then it succeeds', () async {
      final sleeps = <Duration>[];
      final run = await drive(
        rec(),
        sleeps: sleeps,
        reply: (n, c) =>
            n <= 2 ? const HttpReply(429, 'slow down') : audioReply(),
      );
      expect(run.code, 0);
      expect(sleeps, [const Duration(seconds: 5), const Duration(seconds: 15)]);
      expect(run.calls, hasLength(7)); // 2 failed + 5 clips
    });

    test(
      'three 503s stop; a 500 stops at once with the ledger intact',
      () async {
        var run = await drive(
          rec(),
          reply: (n, c) => const HttpReply(503, 'busy'),
        );
        expect(run.code, 1);
        expect(run.calls, hasLength(3));

        run = await drive(
          rec(),
          reply: (n, c) => n == 3
              ? HttpReply(500, 'boom ${'x' * 500} $_key')
              : audioReply(prompt: 100, candidates: 1000),
        );
        expect(run.code, 1);
        expect(run.out, contains('HTTP 500'));
        expect(run.all, isNot(contains(_key)));
        expect(run.out, isNot(contains('x' * 301)));
        expect(((ledger()['clips'] as Map).keys), ['tap_a', 'tap_b']);
      },
    );

    test('a timeout stops with exit 1', () async {
      final run = await drive(
        rec(),
        reply: (n, c) => throw TimeoutException('t'),
      );
      expect(run.code, 1);
      expect(run.out, contains('60 seconds'));
      expect(run.out, contains('counted as spent in case it was billed'));
      expect(run.calls, hasLength(1));
      // The worst case of the call is in the ledger, not finished, and counts
      // toward the total.
      final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
      expect(entry['finished'], isFalse);
      expect(entry['usd'], closeTo(worstOf('tap_a'), 1e-9));
      expect(ledger()['totalUsd'], closeTo(worstOf('tap_a'), 1e-9));
    });

    test('a broken connection is counted as spent too', () async {
      final run = await drive(
        rec(),
        reply: (n, c) => throw const SocketException('reset'),
      );
      expect(run.code, 1);
      expect(run.out, contains('counted as spent in case it was billed'));
      expect(ledger()['totalUsd'], closeTo(worstOf('tap_a'), 1e-9));
    });

    test('an uncertain spend counts toward the cap on the next run', () async {
      await drive(rec(), reply: (n, c) => throw TimeoutException('t'));
      // Make the counted spend large: the next run must refuse up front.
      final data = ledger();
      ((data['clips'] as Map)['tap_a'] as Map)['usd'] = 0.9999;
      ledgerFile().writeAsStringSync(jsonEncode(data));
      final run = await drive(rec());
      expect(run.code, 1);
      expect(run.out, contains('Refused'));
      expect(run.calls, isEmpty);
    });

    test('thoughtsTokenCount is billed as output', () async {
      await drive(
        rec(),
        reply: (n, c) =>
            audioReply(prompt: 100, candidates: 500, thoughts: 400),
      );
      // 100*0.5/1e6 + (500+400)*9/1e6 = 0.00815 per clip.
      expect(
        ((ledger()['clips'] as Map)['tap_a'] as Map)['usd'],
        closeTo(0.00815, 1e-9),
      );
    });

    test(
      'a different stored voice is recorded again; old spend stays',
      () async {
        reply(int n, Call c) => audioReply(prompt: 100, candidates: 1000);
        await drive(rec(), reply: reply);
        voices.writeAsStringSync(
          jsonEncode({
            'mama__es-PR': 'voice_mama2',
            'papa__es-PR': 'voice_papa1',
          }),
        );
        final run = await drive(rec(), reply: reply);
        expect(run.code, 0);
        // The four clips of mama__es-PR, not the papa one.
        expect(run.calls, hasLength(4));
        expect(ledger()['totalUsd'], closeTo(9 * 0.00905, 1e-9));
        final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
        expect(entry['storedVoice'], 'voice_mama2');
        expect(entry['usd'], closeTo(2 * 0.00905, 1e-9));
      },
    );

    test(
      'bad base64 and a non-map candidate keep the spend and the body',
      () async {
        final bad = [
          audioReply(prompt: 100, candidates: 1000, data: '***not base64***'),
          HttpReply(
            200,
            jsonEncode({
              'candidates': ['nope'],
              'usageMetadata': {
                'promptTokenCount': 100,
                'candidatesTokenCount': 1000,
              },
            }),
          ),
        ];
        for (final r in bad) {
          final run = await drive(rec(), reply: (n, c) => r);
          expect(run.code, 1);
          expect(run.calls, hasLength(1));
          final raw = File('${pack.path}/audio/es-PR/tap_a.raw');
          expect(raw.readAsStringSync(), r.body);
          raw.deleteSync();
          final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
          expect(entry['finished'], isFalse);
          expect(entry['usd'], closeTo(0.00905, 1e-9));
          ledgerFile().deleteSync();
        }
      },
    );

    test('the paid call is in the ledger before the encode starts', () async {
      double? seen;
      await drive(
        rec(),
        reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
        encoder: (audio, input, path) async {
          seen ??= ledger()['totalUsd'] as double;
          File(path).writeAsBytesSync(audio);
        },
      );
      expect(seen, closeTo(0.00905, 1e-9));
    });

    test('a run can finish with cumulative spend above the old cap', () async {
      seed(0.599);
      final run = await drive(rec());
      expect(run.code, 0, reason: run.all);
      expect(run.calls, hasLength(5));
      expect(
        ledger()['totalUsd'],
        allOf(greaterThan(0.60), lessThanOrEqualTo(1)),
      );
    });

    test(
      'the ledger never passes the cap when every answer bills the limit',
      () async {
        seed(0.98);
        final run = await drive(
          rec(),
          reply: (n, c) => audioReply(prompt: 100, candidates: maxOutputTokens),
        );
        expect(run.code, 1);
        expect(run.out, contains('cap'));
        expect(run.calls, hasLength(2));
        expect(
          ledger()['totalUsd'] as double,
          lessThanOrEqualTo(approvedCapUsd),
        );
      },
    );

    test('a resumed Town run counts Python spend and held budget', () async {
      final originalPath = pack.path;
      final temp = Directory.systemTemp.createTempSync('town_audio_resume_');
      final town = Directory('${temp.path}/town')..createSync();
      pack = pack.renameSync('${town.path}/es');
      addTearDown(() {
        pack = pack.renameSync(originalPath);
        temp.deleteSync(recursive: true);
      });
      final manifest = File('${pack.path}/audio_manifest.json');
      final data = jsonDecode(manifest.readAsStringSync()) as Map;
      (data['costEstimate'] as Map)['amountSpentUsd'] = 0.2962;
      manifest.writeAsStringSync(jsonEncode(data));
      File('${town.path}/.town-audio/es.json')
        ..parent.createSync()
        ..writeAsStringSync(jsonEncode({'heldUsd': 0.006}));
      seed(0.6878);

      final run = await drive(
        rec(),
        reply: (n, c) => audioReply(prompt: 100, candidates: maxOutputTokens),
      );

      expect(run.code, 1);
      expect(run.out, contains(r'would pass the $1.0000 cap'));
      expect(run.calls, hasLength(1));
      expect(ledger()['totalUsd'], closeTo(0.6878 + 0.009266, 1e-9));
    });

    test(
      'the cap check is exact at the boundary, and applies to the first call',
      () async {
        final worst = worstOf('tap_a');
        seed(approvedCapUsd - worst + 1e-6); // just over: refused, no call
        var run = await drive(rec());
        expect(run.code, 1);
        expect(run.calls, isEmpty);
        expect(run.out, contains('would pass'));

        seed(approvedCapUsd - worst - 1e-9); // just under: the call is made
        run = await drive(
          rec(),
          reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
        );
        expect(run.calls, hasLength(1));
        expect(ledger()['totalUsd'], lessThanOrEqualTo(1.00));
      },
    );

    test('a retried call is checked again before each try', () async {
      final worst = worstOf('tap_a');
      seed(approvedCapUsd - worst - 1e-9);
      final run = await drive(
        rec(),
        reply: (n, c) =>
            n == 1 ? const HttpReply(429, 'slow') : throw TimeoutException('t'),
      );
      // Try 1: 429, nothing billed. Try 2 passes the check again, then
      // times out: its worst case is counted, so no third try can pass.
      expect(run.calls, hasLength(2));
      expect(run.code, 1);
    });

    test('MAX_TOKENS: the cut audio is saved raw, not finished', () async {
      final run = await drive(
        rec(),
        reply: (n, c) => audioReply(
          prompt: 100,
          candidates: 1000,
          finishReason: 'MAX_TOKENS',
        ),
      );
      expect(run.code, 1);
      expect(run.calls, hasLength(1));
      expect(run.out, contains('MAX_TOKENS'));
      expect(File('${pack.path}/audio/es-PR/tap_a.raw').readAsBytesSync(), [
        1,
        2,
        3,
        4,
      ]);
      expect(File('${pack.path}/audio/es-PR/tap_a.mp3').existsSync(), isFalse);
      final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
      expect(entry['finished'], isFalse);
      expect(entry['usd'], closeTo(0.00905, 1e-9));
    });

    test(
      'billing above the limit saves the ledger and the audio, then stops',
      () async {
        final run = await drive(
          rec(),
          reply: (n, c) => audioReply(prompt: 100, candidates: 5000),
        );
        expect(run.code, 1);
        expect(run.calls, hasLength(1));
        expect(run.out, contains('not honoured'));
        expect(File('${pack.path}/audio/es-PR/tap_a.raw').existsSync(), isTrue);
        final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
        expect(entry['finished'], isFalse);
        expect(entry['usd'], closeTo(100 * 0.5 / 1e6 + 5000 * 9 / 1e6, 1e-9));
      },
    );

    test('an answer without usage counts the worst case', () async {
      final run = await drive(rec());
      expect(run.code, 0);
      final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
      expect(entry['usd'], closeTo(worstOf('tap_a'), 1e-9));
    });

    test('an unknown mime type saves the raw bytes and the spend', () async {
      final run = await drive(
        rec(),
        reply: (n, c) =>
            audioReply(mime: 'audio/ogg', prompt: 100, candidates: 1000),
      );
      expect(run.code, 1);
      expect(run.calls, hasLength(1));
      final raw = File('${pack.path}/audio/es-PR/tap_a.raw');
      expect(raw.readAsBytesSync(), [1, 2, 3, 4]);
      expect(File('${pack.path}/audio/es-PR/tap_a.mp3').existsSync(), isFalse);
      final entry = (ledger()['clips'] as Map)['tap_a'] as Map;
      expect(entry['finished'], isFalse);
      expect(entry['usd'], closeTo(0.00905, 1e-9));
    });

    test('a failed encode saves the raw bytes and the spend', () async {
      final run = await drive(
        rec(),
        reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
        encoder: (audio, input, path) async => throw StateError('bad encode'),
      );
      expect(run.code, 1);
      expect(File('${pack.path}/audio/es-PR/tap_a.raw').existsSync(), isTrue);
      expect(
        File('${pack.path}/audio/es-PR/tap_a.mp3.part').existsSync(),
        isFalse,
      );
      expect(((ledger()['clips'] as Map)['tap_a'] as Map)['finished'], isFalse);
    });

    test('PCM with a rate and WAV both go to the encoder', () async {
      final seen = <String>[];
      await drive(
        rec(),
        reply: (n, c) => audioReply(
          mime: n == 1
              ? 'audio/L16;codec=pcm;rate=16000'
              : n == 2
              ? 'audio/wav'
              : 'audio/pcm',
        ),
        encoder: (audio, input, path) async {
          seen.add(input.wav ? 'wav' : 'pcm${input.rate}');
          File(path).writeAsBytesSync(audio);
        },
      );
      expect(seen.take(3), ['pcm16000', 'wav', 'pcm24000']);
    });

    test('the price on the clock date is used (2027 doubles)', () async {
      await drive(
        rec(),
        now: DateTime.utc(2027, 1, 2),
        reply: (n, c) => audioReply(prompt: 100, candidates: 1000),
      );
      expect(
        ((ledger()['clips'] as Map)['tap_a'] as Map)['usd'],
        closeTo(0.0181, 1e-9),
      );
    });
  });

  group('the real content/town/es pack', () {
    test('plans a sane day1 slice, with no call', () async {
      final packDir = '${_findRealRepoRoot().path}/content/town/es';
      final plan = buildPlan(packDir, day1);
      expect(plan.hasCastRegistry, isTrue);
      expect(plan.clips, isNotEmpty);
      final manifest =
          jsonDecode(
                File('$packDir/audio_manifest.json').readAsStringSync(),
              )['clips']
              as Map;
      for (final c in plan.clips) {
        expect((manifest[c.id] as Map)['metadata']['wave'], 1, reason: c.id);
        expect(c.voice, isNotNull, reason: c.voiceId);
        expect(c.castSpeed?.name, 'a1_gentle_slow', reason: c.voiceId);
      }
      expect(plan.clips.any((c) => c.source == ClipSource.wordTap), isTrue);
      expect(
        plan.clips.any(
          (c) =>
              c.source == ClipSource.line &&
              c.voiceId.startsWith('${day1.speakerId}__'),
        ),
        isTrue,
      );
      expect(plan.seconds(), greaterThan(0));
      expect(
        plan.usd(standard2026) * plan.retakeBuffer,
        lessThan(approvedCapUsd),
      );
      expect(
        plan.usd(standard2027) * plan.retakeBuffer,
        lessThan(approvedCapUsd),
      );

      final run = await drive([
        '--slice',
        'day1',
        '--pack',
        packDir,
      ], env: const {});
      expect(run.code, 0);
      expect(run.calls, isEmpty);
    });
  });
}

/// Every path under [dir] with its size, to see that nothing was written.
List<String> _listing(Directory dir) => [
  for (final e in dir.listSync(recursive: true))
    if (e is File) '${e.path}:${e.lengthSync()}',
]..sort();
