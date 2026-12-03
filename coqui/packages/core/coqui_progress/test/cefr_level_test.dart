import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

const _t0 = 1772452800000; // 2026-03-02T12:00:00Z

Language _arabicLanguage() => Language(
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-EG',
  direction: LanguageDirection.rtl,
  script: 'Arab',
  partnerName: 'Nadia',
  callAgentId: 'agent_arabic_test',
  micWords: const {
    'ready': 'اضغط وتكلم',
    'listening': 'أسمعك',
    'thinking': 'لحظة',
    'theySpeak': 'اسمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
  tabNames: const {
    'library': 'المكتبة',
    'words': 'الكلمات',
    'map': 'الخريطة',
    'speak': 'تكلم',
    'me': 'أنا',
  },
);

Future<int> _countEvents(Stream<void> stream, void Function() act) async {
  var count = 0;
  final sub = stream.listen((_) => count++);
  act();
  await pumpEventQueue();
  await sub.cancel();
  return count;
}

void main() {
  final arabic = _arabicLanguage();

  group('new learner defaults', () {
    test('legacy mode starts at A1 with zero writes, hasProgress false, and persists on next save', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final s = PalabrasStore(kv, SettableClock(_t0));

      expect(s.cefrLevel, 'A1');
      expect(s.a1Done, isFalse);
      expect(s.levelResult, {'cefr': 'A1'});
      expect(s.levelResult?['historias'], isNull);
      expect(s.hasProgress, isFalse);
      expect(kv.writes, 0);
      expect(kv.data, isEmpty);

      // Any unrelated save persists the default nivel.cefr and survives restart.
      s.addMinutes(1);
      expect(kv.writes, 1);
      final reloaded = PalabrasStore(kv, SettableClock(_t0));
      expect(reloaded.cefrLevel, 'A1');
      expect(reloaded.a1Done, isFalse);
      expect(reloaded.levelResult, {'cefr': 'A1'});
    });

    test('multi-language ProgressStores starts each language at A1 with zero writes and hasProgress false', () {
      final kv = MemoryKeyValueStore();
      final clock = SettableClock(_t0);
      final stores = ProgressStores(kv, clock, languages: [arabic]);

      final es = stores.forLanguage(Language.spanish);
      final ar = stores.forLanguage(arabic);

      expect(kv.writes, 0);
      expect(kv.data, isEmpty);

      expect(es.cefrLevel, 'A1');
      expect(es.a1Done, isFalse);
      expect(es.levelResult, {'cefr': 'A1'});
      expect(es.hasProgress, isFalse);
      expect(stores.hasProgress('es'), isFalse);

      expect(ar.cefrLevel, 'A1');
      expect(ar.a1Done, isFalse);
      expect(ar.levelResult, {'cefr': 'A1'});
      expect(ar.hasProgress, isFalse);
      expect(stores.hasProgress('ar'), isFalse);

      es.setSetting('min', 20);
      expect(es.hasProgress, isFalse);

      final reloaded = ProgressStores(kv, clock, languages: [arabic]);
      expect(reloaded.forLanguage(Language.spanish).cefrLevel, 'A1');
      expect(reloaded.forLanguage(Language.spanish).levelResult, {
        'cefr': 'A1',
      });
      expect(reloaded.forLanguage(arabic).cefrLevel, 'A1');

      stores.dispose();
      reloaded.dispose();
    });
  });

  group('level check (presume)', () {
    test('records cefr A1 by default alongside t, log, and historias in both legacy and multi-language modes', () {
      final legacyKv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final legacy = PalabrasStore(legacyKv, SettableClock(_t0));
      legacy.presume(['tú'], ['la-lluvia'], [
        {'w': 'tú', 'ok': true},
      ]);
      expect(legacy.cefrLevel, 'A1');
      expect(legacy.a1Done, isFalse);
      expect(legacy.levelResult, {
        't': _t0,
        'log': [
          {'w': 'tú', 'ok': true},
        ],
        'historias': 1,
        'cefr': 'A1',
      });

      final multiKv = MemoryKeyValueStore();
      final stores = ProgressStores(
        multiKv,
        SettableClock(_t0),
        languages: [arabic],
      );
      final es = stores.forLanguage(Language.spanish);
      es.presume(['hola'], ['es-1', 'es-2'], const []);
      expect(es.cefrLevel, 'A1');
      expect(es.levelResult, {
        't': _t0,
        'log': const <Object?>[],
        'historias': 2,
        'cefr': 'A1',
      });
      stores.dispose();
    });

    test('normalizes explicit cefr, persists it, and falls back invalid cefr to A1', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final s1 = PalabrasStore(kv, SettableClock(_t0));
      s1.presume(['tú'], ['la-lluvia'], const [], cefr: 'A2');
      expect(s1.cefrLevel, 'A2');
      expect(s1.a1Done, isTrue);
      expect(s1.levelResult?['cefr'], 'A2');

      final s1Reloaded = PalabrasStore(kv, SettableClock(_t0));
      expect(s1Reloaded.cefrLevel, 'A2');
      expect(s1Reloaded.a1Done, isTrue);

      final kvLower = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final s2 = PalabrasStore(kvLower, SettableClock(_t0));
      s2.presume(['tú'], ['la-lluvia'], const [], cefr: ' b1 ');
      expect(s2.cefrLevel, 'B1');
      expect(s2.a1Done, isTrue);
      expect(s2.levelResult?['cefr'], 'B1');

      for (final bad in ['', '   ', 'Z9']) {
        final sBad = PalabrasStore(
          MemoryKeyValueStore(key: PalabrasStore.storageKey),
          SettableClock(_t0),
        );
        sBad.presume(['tú'], ['la-lluvia'], const [], cefr: bad);
        expect(sBad.cefrLevel, 'A1');
        expect(sBad.a1Done, isFalse);
        expect(sBad.levelResult?['cefr'], 'A1');
      }
    });
  });

  group('existing saved learners, import, and legacy migration', () {
    test('stored JSON without nivel loads as A1 with zero writes', () {
      final kv = MemoryKeyValueStore(
        stored: '{"palabras":{},"dias":{},"cuentos":{},"minutos":5,"v":1}',
        key: PalabrasStore.storageKey,
      );
      final s = PalabrasStore(kv, SettableClock(_t0));
      expect(kv.writes, 0);
      expect(s.cefrLevel, 'A1');
      expect(s.a1Done, isFalse);
      expect(s.levelResult, {'cefr': 'A1'});
      expect(s.minutes, 5);
    });

    test('stored JSON with legacy nivel {t, log, historias} without cefr loads as A1 and preserves fields', () {
      final kv = MemoryKeyValueStore(
        stored: '{"palabras":{},"nivel":{"t":1000,"log":[{"w":"casa","ok":true}],"historias":3},"v":1}',
        key: PalabrasStore.storageKey,
      );
      final s = PalabrasStore(kv, SettableClock(_t0));
      expect(kv.writes, 0);
      expect(s.cefrLevel, 'A1');
      expect(s.a1Done, isFalse);
      expect(s.levelResult, {
        't': 1000,
        'log': [
          {'w': 'casa', 'ok': true},
        ],
        'historias': 3,
        'cefr': 'A1',
      });
    });

    test(
      'stored JSON with A2, lowercase a2, or B1 preserves the normalized level',
      () {
        final sA2 = PalabrasStore(
          MemoryKeyValueStore(
            stored: '{"nivel":{"cefr":"A2"}}',
            key: PalabrasStore.storageKey,
          ),
          SettableClock(_t0),
        );
        expect(sA2.cefrLevel, 'A2');
        expect(sA2.a1Done, isTrue);

        final sLower = PalabrasStore(
          MemoryKeyValueStore(
            stored: '{"nivel":{"cefr":"a2"}}',
            key: PalabrasStore.storageKey,
          ),
          SettableClock(_t0),
        );
        expect(sLower.cefrLevel, 'A2');
        expect(sLower.a1Done, isTrue);
        expect(sLower.levelResult?['cefr'], 'A2');

        final sB1 = PalabrasStore(
          MemoryKeyValueStore(
            stored: '{"nivel":{"cefr":"B1"}}',
            key: PalabrasStore.storageKey,
          ),
          SettableClock(_t0),
        );
        expect(sB1.cefrLevel, 'B1');
        expect(sB1.a1Done, isTrue);
      },
    );

    test('stored JSON with cefr A1 and truthy a1Done heals cefr to A2 with zero writes', () {
      final kv = MemoryKeyValueStore(
        stored: '{"nivel":{"cefr":"A1","a1Done":123}}',
        key: PalabrasStore.storageKey,
      );
      final s = PalabrasStore(kv, SettableClock(_t0));
      expect(kv.writes, 0);
      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {'cefr': 'A2', 'a1Done': 123});
    });

    test('malformed stored nivel recovers cleanly to A1 while preserving valid fields', () {
      for (final rawNivel in ['null', '0', '"bad"', '[]']) {
        final kv = MemoryKeyValueStore(
          stored: '{"nivel":$rawNivel}',
          key: PalabrasStore.storageKey,
        );
        final s = PalabrasStore(kv, SettableClock(_t0));
        expect(kv.writes, 0);
        expect(s.cefrLevel, 'A1');
        expect(s.a1Done, isFalse);
        expect(s.levelResult, {'cefr': 'A1'});
      }

      final kvInvalidCefr = MemoryKeyValueStore(
        stored: '{"nivel":{"cefr":"invalid","historias":2}}',
        key: PalabrasStore.storageKey,
      );
      final sInvalid = PalabrasStore(kvInvalidCefr, SettableClock(_t0));
      expect(sInvalid.cefrLevel, 'A1');
      expect(sInvalid.levelResult, {'cefr': 'A1', 'historias': 2});
    });

    test('import normalizes stored nivel and cefr consistently', () {
      final s = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
      );
      s.import('{"palabras":{},"nivel":{"cefr":"A1","a1Done":456}}');
      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {'cefr': 'A2', 'a1Done': 456});

      s.import('{"palabras":{},"nivel":{"cefr":"b2","historias":4}}');
      expect(s.cefrLevel, 'B2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {'cefr': 'B2', 'historias': 4});

      s.import('{"palabras":{}}');
      expect(s.cefrLevel, 'A1');
      expect(s.a1Done, isFalse);
      expect(s.levelResult, {'cefr': 'A1'});
    });

    test('legacy coqui.palabras.v1 migration via ProgressStores keeps byte-for-byte copy while exposing A1', () {
      const legacyJson =
          '{"palabras":{"casa":{"w":"casa","primera":1772366400000,"oida":1}},'
          '"dias":{},"cuentos":{},"ajustes":{"min":30,"todo":0,"bienvenida":0,"habla":1},'
          '"minutos":4,"v":1}';
      final kv = MemoryKeyValueStore(
        stored: legacyJson,
        key: PalabrasStore.storageKey,
      );
      final stores = ProgressStores(kv, SettableClock(_t0));
      expect(kv.data['coqui.es.palabras.v1'], legacyJson);
      expect(kv.data[PalabrasStore.storageKey], legacyJson);

      final es = stores.forLanguage(Language.spanish);
      expect(es.cefrLevel, 'A1');
      expect(es.a1Done, isFalse);
      expect(es.levelResult, {'cefr': 'A1'});
      stores.dispose();
    });
  });

  group('A1 stage completion (markA1Done)', () {
    test('upgrades A1 to A2, sets a1Done timestamp, saves once, fires changes once, and survives restart and export/import', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = PalabrasStore(kv, clock);

      final events = await _countEvents(s.changes, s.markA1Done);
      expect(events, 1);
      expect(kv.writes, 1);
      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {'cefr': 'A2', 'a1Done': _t0});

      final restarted = PalabrasStore(kv, clock);
      expect(restarted.cefrLevel, 'A2');
      expect(restarted.a1Done, isTrue);
      expect(restarted.levelResult, {'cefr': 'A2', 'a1Done': _t0});

      final imported = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        clock,
      );
      imported.import(s.export());
      expect(imported.cefrLevel, 'A2');
      expect(imported.a1Done, isTrue);
      expect(imported.levelResult, {'cefr': 'A2', 'a1Done': _t0});
    });

    test(
      'records 1 when clock is 0 and is idempotent on repeated calls',
      () async {
        final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final clock = SettableClock(0);
        final s = PalabrasStore(kv, clock);

        expect(await _countEvents(s.changes, s.markA1Done), 1);
        expect(kv.writes, 1);
        expect(s.levelResult, {'cefr': 'A2', 'a1Done': 1});

        clock.now = _t0;
        expect(await _countEvents(s.changes, s.markA1Done), 0);
        expect(kv.writes, 1);
        expect(s.levelResult, {'cefr': 'A2', 'a1Done': 1});
      },
    );

    test('preserves existing t, log, and historias from earlier presume', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = PalabrasStore(kv, clock);

      s.presume(['hola'], ['la-lluvia', 'el-jugo'], [
        {'w': 'hola', 'ok': true},
      ]);
      clock.now = _t0 + 5000;
      s.markA1Done();

      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {
        't': _t0,
        'log': [
          {'w': 'hola', 'ok': true},
        ],
        'historias': 2,
        'cefr': 'A2',
        'a1Done': _t0 + 5000,
      });
    });

    test('does not lower a learner already at B1', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = PalabrasStore(kv, clock);

      s.presume(['hola'], ['s1'], const [], cefr: 'B1');
      expect(s.cefrLevel, 'B1');
      expect(s.a1Done, isTrue);

      clock.now = _t0 + 2000;
      s.markA1Done();
      expect(s.cefrLevel, 'B1');
      expect(s.a1Done, isTrue);
      expect(s.levelResult?['cefr'], 'B1');
      expect(s.levelResult?['a1Done'], _t0 + 2000);
      expect(kv.writes, 2);

      // Calling again is idempotent (no extra save).
      s.markA1Done();
      expect(kv.writes, 2);
    });

    test('isolated per language in ProgressStores and fires changes on acting store and collection only', () async {
      final kv = MemoryKeyValueStore();
      final clock = SettableClock(_t0);
      final stores = ProgressStores(kv, clock, languages: [arabic]);
      final es = stores.forLanguage(Language.spanish);
      final ar = stores.forLanguage(arabic);

      var esEvents = 0;
      var arEvents = 0;
      var storesEvents = 0;
      final subEs = es.changes.listen((_) => esEvents++);
      final subAr = ar.changes.listen((_) => arEvents++);
      final subStores = stores.changes.listen((_) => storesEvents++);

      es.markA1Done();
      await pumpEventQueue();

      expect(esEvents, 1);
      expect(storesEvents, 1);
      expect(arEvents, 0);
      expect(es.cefrLevel, 'A2');
      expect(es.a1Done, isTrue);
      expect(ar.cefrLevel, 'A1');
      expect(ar.a1Done, isFalse);

      await subEs.cancel();
      await subAr.cancel();
      await subStores.cancel();
      stores.dispose();
    });

    test('reset clears a1Done and resets cefr to A1', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = PalabrasStore(kv, clock);

      s.markA1Done();
      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);

      s.reset();
      expect(s.cefrLevel, 'A1');
      expect(s.a1Done, isFalse);
      expect(s.levelResult, {'cefr': 'A1'});

      final reloaded = PalabrasStore(kv, clock);
      expect(reloaded.cefrLevel, 'A1');
      expect(reloaded.a1Done, isFalse);
      expect(reloaded.levelResult, {'cefr': 'A1'});
    });
  });

  group('retaking the level check never lowers the stored level', () {
    test('after markA1Done, presume with no cefr or cefr A1 keeps A2 and a1Done while updating t, log, historias', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = PalabrasStore(kv, clock);

      s.markA1Done();
      expect(s.cefrLevel, 'A2');
      expect(s.levelResult?['a1Done'], _t0);

      clock.now = _t0 + 10000;
      s.presume(['agua'], ['s1'], [
        {'w': 'agua', 'ok': false},
      ]);
      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {
        't': _t0 + 10000,
        'log': [
          {'w': 'agua', 'ok': false},
        ],
        'historias': 1,
        'cefr': 'A2',
        'a1Done': _t0,
      });

      clock.now = _t0 + 20000;
      s.presume(['sol'], ['s1', 's2'], const [], cefr: 'A1');
      expect(s.cefrLevel, 'A2');
      expect(s.a1Done, isTrue);
      expect(s.levelResult, {
        't': _t0 + 20000,
        'log': const <Object?>[],
        'historias': 2,
        'cefr': 'A2',
        'a1Done': _t0,
      });

      final reloaded = PalabrasStore(kv, clock);
      expect(reloaded.cefrLevel, 'A2');
      expect(reloaded.a1Done, isTrue);
      expect(reloaded.levelResult, {
        't': _t0 + 20000,
        'log': const <Object?>[],
        'historias': 2,
        'cefr': 'A2',
        'a1Done': _t0,
      });
    });

    test('learner at B1 calling presume with A2 or A1 stays B1', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final s = PalabrasStore(kv, clock);

      s.presume(['hola'], ['s1'], const [], cefr: 'B1');
      expect(s.cefrLevel, 'B1');

      clock.now = _t0 + 5000;
      s.presume(['casa'], ['s1', 's2'], const [], cefr: 'A2');
      expect(s.cefrLevel, 'B1');
      expect(s.levelResult?['cefr'], 'B1');
      expect(s.levelResult?['historias'], 2);

      clock.now = _t0 + 10000;
      s.presume(['agua'], ['s1'], const [], cefr: 'A1');
      expect(s.cefrLevel, 'B1');
      expect(s.levelResult?['cefr'], 'B1');
      expect(s.levelResult?['historias'], 1);
    });
  });

  group('levelResult immutability and palabrasJsLevel compatibility', () {
    test('levelResult returns an unmodifiable map view', () {
      final s = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
      );
      final level = s.levelResult!;
      expect(() => level['cefr'] = 'C2', throwsUnsupportedError);
      expect(() => level['extra'] = 1, throwsUnsupportedError);

      s.presume(['tú'], ['la-lluvia'], [
        {'w': 'tú', 'ok': true},
      ]);
      expect(
        () => (s.levelResult!['log'] as List).add('x'),
        throwsUnsupportedError,
      );
    });

    test('palabrasJsLevel: true restores palabras.js behavior with no default nivel', () {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final s = PalabrasStore(kv, SettableClock(_t0), palabrasJsLevel: true);

      expect(s.raw.containsKey('nivel'), isFalse);
      expect(s.levelResult, isNull);
      expect(
        jsonEncode(s.raw),
        '{"palabras":{},"dias":{},"cuentos":{},'
        '"ajustes":{"min":30,"todo":0,"bienvenida":0,"habla":1},"minutos":0,"v":1}',
      );

      s.presume(['tú'], ['la-lluvia'], const []);
      expect(s.levelResult, {
        't': _t0,
        'log': const <Object?>[],
        'historias': 1,
      });
      expect(s.levelResult!.containsKey('cefr'), isFalse);
    });
  });

  group('LevelProgressStore contract delegation through ProgressStore', () {
    test('PalabrasStore implements LevelProgressStore in legacy and multi-language modes', () {
      final legacy = PalabrasStore(
        MemoryKeyValueStore(key: PalabrasStore.storageKey),
        SettableClock(_t0),
      );
      expect(legacy, isA<LevelProgressStore>());

      final stores = ProgressStores(
        MemoryKeyValueStore(),
        SettableClock(_t0),
        languages: [arabic],
      );
      expect(stores.forLanguage(Language.spanish), isA<LevelProgressStore>());
      expect(stores.forLanguage(arabic), isA<LevelProgressStore>());
      stores.dispose();
    });

    test('markA1Done through ProgressStore delegates, persists, notifies once, and is idempotent', () async {
      final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
      final clock = SettableClock(_t0);
      final ProgressStore store = PalabrasStore(kv, clock);

      expect(store.cefrLevel, 'A1');
      expect(store.a1Done, isFalse);

      final events = await _countEvents(store.changes, store.markA1Done);
      expect(events, 1);
      expect(kv.writes, 1);
      expect(store.cefrLevel, 'A2');
      expect(store.a1Done, isTrue);
      expect(store.levelResult, {'cefr': 'A2', 'a1Done': _t0});

      final ProgressStore restarted = PalabrasStore(kv, clock);
      expect(restarted.cefrLevel, 'A2');
      expect(restarted.a1Done, isTrue);
      expect(restarted.levelResult, {'cefr': 'A2', 'a1Done': _t0});

      clock.now = _t0 + 5000;
      final repeatEvents = await _countEvents(store.changes, store.markA1Done);
      expect(repeatEvents, 0);
      expect(kv.writes, 1);
      expect(store.cefrLevel, 'A2');
      expect(store.a1Done, isTrue);
      expect(store.levelResult, {'cefr': 'A2', 'a1Done': _t0});
    });

    test(
      'markA1Done through ProgressStore does not lower a learner already at B1',
      () {
        final kv = MemoryKeyValueStore(key: PalabrasStore.storageKey);
        final clock = SettableClock(_t0);
        final palabras = PalabrasStore(kv, clock)
          ..presume(['hola'], ['s1'], const [], cefr: 'B1');
        final ProgressStore store = palabras;
        expect(store.cefrLevel, 'B1');
        expect(store.a1Done, isTrue);

        clock.now = _t0 + 2000;
        store.markA1Done();
        expect(store.cefrLevel, 'B1');
        expect(store.a1Done, isTrue);
        expect(store.levelResult?['cefr'], 'B1');
        expect(store.levelResult?['a1Done'], _t0 + 2000);
        expect(kv.writes, 2);
      },
    );

    test('markA1Done through ProgressStore in ProgressStores updates only the acting language', () {
      final kv = MemoryKeyValueStore();
      final clock = SettableClock(_t0);
      final stores = ProgressStores(kv, clock, languages: [arabic]);
      final ProgressStore es = stores.forLanguage(Language.spanish);
      final ProgressStore ar = stores.forLanguage(arabic);

      es.markA1Done();

      expect(es.cefrLevel, 'A2');
      expect(es.a1Done, isTrue);
      expect(ar.cefrLevel, 'A1');
      expect(ar.a1Done, isFalse);

      stores.dispose();
    });
  });
}
