// One owner for the Town save: AppTownEngine is the record, the store only keeps it, and every key has one owner
// (engine-owned: the world's state, `world.*`, lifeStage, movedOut, a1Stage; feature-owned: every other world flag).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/src/shell.dart';
import 'package:app/src/platform.dart' show AppStorage;
import 'package:app/src/town_host_screen.dart';
import 'package:coqui_ui/coqui_ui.dart' show NocheTabs;
import 'package:coqui_wiring/coqui_wiring.dart' show Services;
import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

class _Store implements KeyValueStore {
  _Store([Map<String, String>? initial]) : values = {...?initial};
  final Map<String, String> values;
  bool throwOnWrite = false;
  Completer<void>? writeGate;
  // every payload written to the save key, in order, and the call number (1 based) that throws
  final List<String> payloads = [];
  int calls = 0;
  int? throwOnCall;

  @override
  String? read(String key) => values[key];

  @override
  Future<void> write(String key, String value) async {
    final gate = writeGate;
    if (gate != null) await gate.future;
    calls++;
    if (throwOnWrite || calls == throwOnCall) {
      throw StateError('simulated storage write failure');
    }
    if (key == AppTownEngine.saveKey) payloads.add(value);
    values[key] = value;
  }
}

TownSave _save({
  int money = 20,
  String building = 'family_house',
  String room = 'family_living',
  String tone = 'tone_2',
  Map<String, Object?> flags = const {},
}) => TownSave(
  townDay: 1,
  timeBlock: TownTimeBlock.morning,
  currentBuildingId: building,
  currentRoomId: room,
  money: money,
  slumpLevel: 0,
  appearance: CharacterAppearance(
    bodyId: 'kid_default',
    skinToneId: tone,
    hairId: 'hair_1',
    hairColorId: 'black',
    accentColorId: 'coral',
  ),
  worldFlags: {
    'characterCreated': true,
    'lifeStage': 'a1_kid',
    'movedOut': false,
    ...flags,
  },
  normalDailyNeedTarget: 3,
  lastRealDayUtc: '2026-11-19',
);

TownSave _stored(_Store store) => TownSave.fromJson(
  jsonDecode(store.read(AppTownEngine.saveKey)!) as Map<String, dynamic>,
);

String _enc(TownSave s) => jsonEncode(s.toJson());

// [exportSave] with [flags] set (a null value removes the key) and other fields replaced as given.
TownSave _with(
  TownSave s, {
  Map<String, Object?> flags = const {},
  int? money,
  String? room,
  String? building,
}) {
  final merged = {...s.worldFlags};
  flags.forEach((k, v) => v == null ? merged.remove(k) : merged[k] = v);
  return TownSave(
    townDay: s.townDay,
    timeBlock: s.timeBlock,
    currentBuildingId: building ?? s.currentBuildingId,
    currentRoomId: room ?? s.currentRoomId,
    money: money ?? s.money,
    slumpLevel: s.slumpLevel,
    ownedHomeItems: s.ownedHomeItems,
    activePlans: s.activePlans,
    appearance: s.appearance,
    dialogueCooldowns: s.dialogueCooldowns,
    worldFlags: merged,
    normalDailyNeedTarget: s.normalDailyNeedTarget,
    lastRealDayUtc: s.lastRealDayUtc,
  );
}

Map<String, String> _spanishStored() => {
  PalabrasStore.sharedStorageKey: jsonEncode({'v': 1, 'idioma': 'es'}),
  PalabrasStore.storageKeyFor('es'): jsonEncode({
    'palabras': <String, Object?>{},
    'dias': <String, Object?>{},
    'cuentos': <String, Object?>{},
    'ajustes': {'min': 30, 'todo': 0, 'bienvenida': 1, 'habla': 1},
    'minutos': 0,
    'v': 1,
  }),
  'coqui.${townPackStorageSpace('es')}.town_save': _enc(_save()),
};

class _GateSpace implements KeyValueStore {
  _GateSpace(this._inner);
  final KeyValueStore _inner;
  Completer<void>? gate;

  @override
  String? read(String key) => _inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    final held = gate;
    if (held != null) await held.future;
    await _inner.write(key, value);
  }
}

Future<LoadedTownPack> _realPack(String code) =>
    TownPackLoader((path) async => repoFile('content/town/$path')).load(code);

void main() {
  late LoadedTownPack esPack;

  setUpAll(() async {
    esPack = await TownPackLoader(
      (path) async => File('$repoRoot/content/town/$path').readAsStringSync(),
    ).load('es');
  });

  late ProgressStore lastProgress;

  AppTownEngine make(_Store store, {bool a1Done = false}) {
    final clock = FakeClock(seedNow);
    final progress = lastProgress = ProgressStores(
      FakeKeyValueStore(),
      clock,
    ).forLanguage(Language.spanish);
    if (a1Done) progress.markA1Done();
    return AppTownEngine(
      pack: esPack,
      progress: progress,
      clock: clock,
      rng: Mulberry32(1),
      townStore: store,
    );
  }

  AppTownEngine started({Map<String, Object?> flags = const {}}) {
    final store = _Store({AppTownEngine.saveKey: _enc(_save(flags: flags))});
    return make(store);
  }

  group('AppTownEngine save ownership', () {
    test(
      'feature flags and engine state round trip through the store',
      () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);

        await engine.writeExternalSave(
          _enc(
            _with(
              engine.exportSave(),
              flags: {'characterCreated': true, 'enteredLiving': true},
            ),
          ),
        );
        engine.dispatch(const SleepAtHome());
        await engine.flushWrites();

        final stored = _stored(store);
        expect(stored.worldFlags['enteredLiving'], isTrue);
        expect(stored.worldFlags['characterCreated'], isTrue);
        expect(stored.townDay, 2);

        final again = make(store);
        addTearDown(again.dispose);
        final restored = again.exportSave();
        expect(restored.worldFlags['enteredLiving'], isTrue);
        expect(restored.townDay, 2);
        expect(again.characterCreated, isTrue);
      },
    );

    test(
      'a stale external save does not roll back engine-owned values',
      () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        engine.dispatch(const SleepAtHome());
        await engine.flushWrites();
        final fresh = engine.exportSave();
        final worldKeys = fresh.worldFlags.keys
            .where((k) => k.startsWith('world.'))
            .toList();

        final stale = _with(
          fresh,
          money: fresh.money - 15,
          flags: {
            for (final k in worldKeys) k: 'stale',
            'world.staleOnly': true,
            'a1Stage': 'stale',
          },
        );
        // the writer may carry its own a1Stage; an unchanged one must not matter, a stale one is the writer's to change
        final before = engine.exportSave();
        await engine.writeExternalSave(
          _enc(
            TownSave(
              townDay: 0,
              timeBlock: stale.timeBlock,
              currentBuildingId: before.currentBuildingId,
              currentRoomId: before.currentRoomId,
              money: stale.money,
              slumpLevel: stale.slumpLevel,
              appearance: before.appearance,
              worldFlags: {
                for (final k in worldKeys) k: 'stale',
                'world.staleOnly': true,
                ...{
                  for (final e in before.worldFlags.entries)
                    if (e.key == 'a1Stage') e.key: e.value,
                },
                'lifeStage': before.worldFlags['lifeStage'],
                'movedOut': before.worldFlags['movedOut'],
                'characterCreated': true,
              },
              normalDailyNeedTarget: 1,
              lastRealDayUtc: '2000-01-01',
            ),
          ),
        );
        await engine.flushWrites();

        for (final saved in [engine.exportSave(), _stored(store)]) {
          expect(saved.money, fresh.money);
          expect(saved.townDay, fresh.townDay);
          expect(saved.lastRealDayUtc, fresh.lastRealDayUtc);
          expect(saved.worldFlags.containsKey('world.staleOnly'), isFalse);
          for (final k in worldKeys) {
            expect(saved.worldFlags[k], fresh.worldFlags[k]);
          }
          expect(saved.worldFlags['a1Stage'], fresh.worldFlags['a1Stage']);
        }
      },
    );

    test('two external writes built on exportSave both keep their keys; a removed key stays removed', () async {
      final store = _Store({AppTownEngine.saveKey: _enc(_save())});
      final engine = make(store);
      addTearDown(engine.dispose);

      await engine.writeExternalSave(
        _enc(_with(engine.exportSave(), flags: {'porchSeen': true})),
      );
      await engine.writeExternalSave(
        _enc(_with(engine.exportSave(), flags: {'roomScript': 'done'})),
      );
      expect(engine.exportSave().worldFlags['porchSeen'], isTrue);
      expect(engine.exportSave().worldFlags['roomScript'], 'done');

      await engine.writeExternalSave(
        _enc(_with(engine.exportSave(), flags: {'porchSeen': null})),
      );
      engine.dispatch(const TravelTo('grocery_store'));
      await engine.flushWrites();

      for (final saved in [engine.exportSave(), _stored(store)]) {
        expect(saved.worldFlags.containsKey('porchSeen'), isFalse);
        expect(saved.worldFlags['roomScript'], 'done');
      }
    });

    test(
      'a home swap keeps money, day, world flags, feature flags and appearance',
      () async {
        final engine = started(flags: {'roomScript': 'done'});
        addTearDown(engine.dispose);
        expect(engine.homeBuildingId, 'family_house');
        engine.dispatch(const SleepAtHome());
        final before = engine.exportSave();
        var emitted = 0;
        final sub = engine.changes.listen((_) => emitted++);
        addTearDown(sub.cancel);

        final moved = _with(
          before,
          flags: {'movedOut': true, 'lifeStage': 'a2_adult'},
        );
        await engine.writeExternalSave(_enc(moved));
        await engine.flushWrites();
        await Future<void>.delayed(Duration.zero);

        expect(engine.homeBuildingId, 'home');
        expect(emitted, greaterThan(0));
        final after = engine.exportSave();
        expect(after.money, before.money);
        expect(after.townDay, before.townDay);
        for (final e in before.worldFlags.entries.where(
          (e) => e.key.startsWith('world.'),
        )) {
          expect(after.worldFlags[e.key], e.value);
        }
        expect(after.worldFlags['roomScript'], 'done');
        expect(after.worldFlags['movedOut'], isTrue);
        expect(
          jsonEncode(after.appearance.toJson()),
          jsonEncode(before.appearance.toJson()),
        );
      },
    );

    test(
      'a home swap through dispatch keeps feature flags in the store',
      () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        await engine.writeExternalSave(
          _enc(_with(engine.exportSave(), flags: {'roomScript': 'done'})),
        );
        await engine.flushWrites();
        expect(engine.homeBuildingId, 'family_house');

        lastProgress.markA1Done();
        engine.dispatch(const TravelTo('grocery_store'));
        await engine.flushWrites();

        expect(engine.homeBuildingId, 'home');
        final stored = _stored(store);
        expect(stored.worldFlags['roomScript'], 'done');
        expect(stored.currentBuildingId, 'grocery_store');
        expect(engine.exportSave().worldFlags['roomScript'], 'done');
      },
    );

    test(
      'a late room save built on a kid snapshot cannot undo grow-up',
      () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        final stale = {...engine.exportSave().worldFlags};

        await engine.writeExternalSave(
          _enc(
            _with(
              engine.exportSave(),
              flags: {'lifeStage': 'a2_adult', 'movedOut': true},
            ),
          ),
        );
        engine.dispatch(const TravelTo('home'));
        await engine.flushWrites();
        expect(engine.homeBuildingId, 'home');

        final fresh = engine.exportSave();
        await engine.writeExternalSave(
          _enc(_with(fresh, flags: {...stale, 'roomScript': 'late'})),
        );
        await engine.flushWrites();

        expect(engine.homeBuildingId, 'home');
        for (final saved in [engine.exportSave(), _stored(store)]) {
          expect(saved.worldFlags['movedOut'], isTrue);
          expect(saved.worldFlags['lifeStage'], 'a2_adult');
          expect(saved.worldFlags['roomScript'], 'late');
        }
        final again = make(store);
        addTearDown(again.dispose);
        expect(again.homeBuildingId, 'home');
        expect(again.exportSave().worldFlags['lifeStage'], 'a2_adult');
      },
    );

    test('an outside a1Stage is ignored once the character exists', () async {
      final store = _Store({AppTownEngine.saveKey: _enc(_save())});
      final engine = make(store);
      addTearDown(engine.dispose);
      final engineStage = engine.exportSave().worldFlags['a1Stage'];
      var emitted = 0;
      final sub = engine.changes.listen((_) => emitted++);
      addTearDown(sub.cancel);

      await engine.writeExternalSave(
        _enc(
          _with(
            engine.exportSave(),
            flags: {'a1Stage': 'a1_stale_stage', 'roomScript': 'late'},
          ),
        ),
      );
      await engine.flushWrites();
      await Future<void>.delayed(Duration.zero);

      expect(emitted, 0);
      for (final saved in [engine.exportSave(), _stored(store)]) {
        expect(saved.worldFlags['a1Stage'], engineStage);
        expect(saved.worldFlags['roomScript'], 'late');
      }
    });

    TownSave restoredFrom(_Store store) {
      final again = make(store);
      addTearDown(again.dispose);
      return again.exportSave();
    }

    String growUp(AppTownEngine e) => _enc(
      _with(
        e.exportSave(),
        building: 'home',
        room: 'home_living',
        flags: {'lifeStage': 'a2_adult', 'movedOut': true},
      ),
    );

    group('a life-stage move is applied only once its save is written', () {
      test(
        'a throwing grow-up write leaves the kid in the family house',
        () async {
          final store = _Store({AppTownEngine.saveKey: _enc(_save())});
          final engine = make(store);
          addTearDown(engine.dispose);
          store.throwOnWrite = true;

          await expectLater(
            engine.writeExternalSave(growUp(engine)),
            throwsStateError,
          );
          expect(engine.homeBuildingId, 'family_house');
          expect(engine.exportSave().worldFlags['lifeStage'], 'a1_kid');
          expect(engine.exportSave().worldFlags['movedOut'], isFalse);
          expect(engine.exportSave().currentBuildingId, 'family_house');
          expect(engine.saveFailed.value, isTrue);

          store.throwOnWrite = false;
          engine.dispatch(const SleepAtHome());
          await engine.flushWrites();

          for (final saved in [_stored(store), restoredFrom(store)]) {
            expect(saved.worldFlags['lifeStage'], 'a1_kid');
            expect(saved.worldFlags['movedOut'], isFalse);
            expect(saved.worldFlags['characterCreated'], isTrue);
            expect(saved.currentBuildingId, 'family_house');
          }
        },
      );

      test('with A1 already done at start, a throwing grow-up write still keeps the kid', () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store, a1Done: true);
        addTearDown(engine.dispose);
        final startHome = engine.homeBuildingId;
        store.throwOnWrite = true;

        await expectLater(
          engine.writeExternalSave(growUp(engine)),
          throwsStateError,
        );
        expect(engine.homeBuildingId, startHome);
        expect(engine.exportSave().worldFlags['lifeStage'], 'a1_kid');
        expect(engine.exportSave().worldFlags['movedOut'], isFalse);

        store.throwOnWrite = false;
        engine.dispatch(const SleepAtHome());
        await engine.flushWrites();

        final saved = _stored(store);
        expect(saved.worldFlags['lifeStage'], 'a1_kid');
        expect(saved.worldFlags['movedOut'], isFalse);
      });

      test(
        'an earlier queued write never carries a move whose own write throws',
        () async {
          final store = _Store({AppTownEngine.saveKey: _enc(_save())});
          final engine = make(store);
          addTearDown(engine.dispose);
          final gate = Completer<void>();
          store
            ..writeGate = gate
            ..throwOnCall = 3;

          engine.dispatch(const TravelTo('grocery_store'));
          final room = engine.writeExternalSave(
            _enc(_with(engine.exportSave(), flags: {'roomScript': 'x'})),
          );
          final failed = expectLater(
            engine.writeExternalSave(growUp(engine)),
            throwsStateError,
          );
          gate.complete();
          await room;
          await failed;
          await engine.flushWrites();

          expect(store.payloads, isNotEmpty);
          for (final raw in store.payloads) {
            final saved = TownSave.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
            expect(saved.worldFlags['movedOut'], isNot(true));
          }
          for (final saved in [engine.exportSave(), _stored(store)]) {
            expect(saved.worldFlags['lifeStage'], 'a1_kid');
            expect(saved.worldFlags['movedOut'], isFalse);
            expect(saved.worldFlags['roomScript'], 'x');
          }
        },
      );

      test('the same grow-up write, retried, is kept', () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        store.throwOnWrite = true;
        await expectLater(
          engine.writeExternalSave(growUp(engine)),
          throwsStateError,
        );

        store.throwOnWrite = false;
        await engine.writeExternalSave(growUp(engine));
        await engine.flushWrites();

        expect(engine.saveFailed.value, isFalse);
        expect(engine.homeBuildingId, 'home');
        expect(engine.exportSave().worldFlags['lifeStage'], 'a2_adult');
        final stored = _stored(store);
        expect(stored.worldFlags['lifeStage'], 'a2_adult');
        expect(stored.worldFlags['movedOut'], isTrue);
        expect(stored.currentBuildingId, 'home');
      });

      test('a room flag written while the move is held survives it', () async {
        final store = _Store({
          AppTownEngine.saveKey: _enc(_save(flags: {'temp': true})),
        });
        final engine = make(store);
        addTearDown(engine.dispose);
        final gate = Completer<void>();
        store.writeGate = gate;

        final move = engine.writeExternalSave(growUp(engine));
        final room = engine.writeExternalSave(
          _enc(
            _with(
              engine.exportSave(),
              flags: {'roomScript': 'late', 'temp': null},
            ),
          ),
        );
        gate.complete();
        await move;
        await room;
        await engine.flushWrites();

        for (final saved in [
          engine.exportSave(),
          _stored(store),
          restoredFrom(store),
        ]) {
          expect(saved.worldFlags['lifeStage'], 'a2_adult');
          expect(saved.worldFlags['movedOut'], isTrue);
          expect(saved.worldFlags['roomScript'], 'late');
          expect(saved.worldFlags.containsKey('temp'), isFalse);
        }
      });

      test(
        'flushWrites waits for the follow-up write queued by a held move',
        () async {
          final store = _Store({AppTownEngine.saveKey: _enc(_save())});
          final engine = make(store);
          addTearDown(engine.dispose);
          final gate = Completer<void>();
          store.writeGate = gate;

          final move = engine.writeExternalSave(growUp(engine));
          var flushed = false;
          final flush = engine.flushWrites().then((_) => flushed = true);
          engine.dispatch(const SleepAtHome());
          await Future<void>.delayed(Duration.zero);
          expect(flushed, isFalse);

          gate.complete();
          await flush;
          await move;

          final saved = _stored(store);
          expect(saved.worldFlags['lifeStage'], 'a2_adult');
          expect(saved.townDay, 2);
          expect(store.payloads.length, greaterThanOrEqualTo(2));
          expect(store.payloads.last, store.values[AppTownEngine.saveKey]);
        },
      );

      test('a queued move keeps a room flag written and a flag removed while it waits', () async {
        final store = _Store({
          AppTownEngine.saveKey: _enc(_save(flags: {'temp': true})),
        });
        final engine = make(store);
        addTearDown(engine.dispose);
        final gate = Completer<void>();
        store.writeGate = gate;

        engine.dispatch(const SleepAtHome());
        final move = engine.writeExternalSave(growUp(engine));
        final room = engine.writeExternalSave(
          _enc(
            _with(
              engine.exportSave(),
              flags: {'roomScript': 'late', 'temp': null},
            ),
          ),
        );
        gate.complete();
        await move;
        await room;
        await engine.flushWrites();

        for (final saved in [
          engine.exportSave(),
          _stored(store),
          restoredFrom(store),
        ]) {
          expect(saved.worldFlags['lifeStage'], 'a2_adult');
          expect(saved.worldFlags['roomScript'], 'late');
          expect(saved.worldFlags.containsKey('temp'), isFalse);
          expect(saved.townDay, 2);
        }
      });

      test(
        'a nested flag changed or removed while a move waits stays so',
        () async {
          Map<String, Object?> quest(int n) => {
            'questNumber': n,
            'steps': [1, 2],
          };
          final store = _Store({
            AppTownEngine.saveKey: _enc(
              _save(
                flags: {
                  'quest.family_house': quest(7),
                  'quest.other': quest(1),
                },
              ),
            ),
          });
          final engine = make(store);
          addTearDown(engine.dispose);
          final gate = Completer<void>();
          store.writeGate = gate;

          engine.dispatch(const SleepAtHome());
          final move = engine.writeExternalSave(growUp(engine));
          final edit = engine.writeExternalSave(
            _enc(
              _with(
                engine.exportSave(),
                flags: {'quest.family_house': quest(8), 'quest.other': null},
              ),
            ),
          );
          gate.complete();
          await move;
          await edit;
          await engine.flushWrites();

          for (final saved in [
            engine.exportSave(),
            _stored(store),
            restoredFrom(store),
          ]) {
            expect(saved.worldFlags['lifeStage'], 'a2_adult');
            expect(
              (saved.worldFlags['quest.family_house']! as Map)['questNumber'],
              8,
            );
            expect(saved.worldFlags.containsKey('quest.other'), isFalse);
          }
        },
      );

      test('an equal nested map in a new instance is not a change', () async {
        final store = _Store({
          AppTownEngine.saveKey: _enc(
            _save(
              flags: {
                'quest.family_house': {
                  'questNumber': 7,
                  'steps': [1, 2],
                },
              },
            ),
          ),
        });
        final engine = make(store);
        addTearDown(engine.dispose);
        var emitted = 0;
        final sub = engine.changes.listen((_) => emitted++);
        addTearDown(sub.cancel);

        await engine.writeExternalSave(_enc(engine.exportSave()));
        await engine.flushWrites();
        await Future<void>.delayed(Duration.zero);

        expect(emitted, 0);
        expect(
          (engine.exportSave().worldFlags['quest.family_house']!
              as Map)['questNumber'],
          7,
        );
      });

      test('days passed while the move is held are kept', () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        final gate = Completer<void>();
        store.writeGate = gate;

        final move = engine.writeExternalSave(growUp(engine));
        engine.dispatch(const SleepAtHome());
        final day = engine.exportSave().townDay;
        expect(day, 2);
        gate.complete();
        await move;
        await engine.flushWrites();

        for (final saved in [
          engine.exportSave(),
          _stored(store),
          restoredFrom(store),
        ]) {
          expect(saved.worldFlags['lifeStage'], 'a2_adult');
          expect(saved.townDay, day);
        }
      });

      test('a trip made while the move is held is kept when the move leaves the place alone', () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        final gate = Completer<void>();
        store.writeGate = gate;

        final move = engine.writeExternalSave(
          _enc(
            _with(
              engine.exportSave(),
              flags: {'lifeStage': 'a2_adult', 'movedOut': true},
            ),
          ),
        );
        engine.dispatch(const SleepAtHome());
        engine.dispatch(const TravelTo('grocery_store'));
        gate.complete();
        await move;
        await engine.flushWrites();

        for (final saved in [
          engine.exportSave(),
          _stored(store),
          restoredFrom(store),
        ]) {
          expect(saved.worldFlags['movedOut'], isTrue);
          expect(saved.townDay, 2);
          expect(saved.currentBuildingId, 'grocery_store');
        }
      });

      test('the move is not in memory until its write is done', () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        var emitted = 0;
        final sub = engine.changes.listen((_) => emitted++);
        addTearDown(sub.cancel);

        final write = engine.writeExternalSave(growUp(engine));
        expect(engine.exportSave().worldFlags['lifeStage'], 'a1_kid');
        expect(engine.homeBuildingId, 'family_house');
        await write;
        await Future<void>.delayed(Duration.zero);

        expect(engine.exportSave().worldFlags['lifeStage'], 'a2_adult');
        expect(engine.homeBuildingId, 'home');
        expect(emitted, greaterThan(0));
      });
    });

    test(
      'before the character is made, any life stage may be chosen',
      () async {
        final store = _Store();
        final engine = make(store);
        addTearDown(engine.dispose);
        expect(engine.characterCreated, isFalse);
        final base = _save(flags: {'characterCreated': null});

        await engine.writeExternalSave(
          _enc(_with(base, flags: {'lifeStage': 'a2_adult', 'movedOut': true})),
        );
        expect(engine.exportSave().worldFlags['lifeStage'], 'a2_adult');
        expect(engine.characterCreated, isFalse);

        await engine.writeExternalSave(
          _enc(_with(base, flags: {'lifeStage': 'a1_kid', 'movedOut': false})),
        );
        await engine.flushWrites();
        expect(engine.exportSave().worldFlags['lifeStage'], 'a1_kid');
        expect(engine.exportSave().worldFlags['movedOut'], isFalse);
        expect(_stored(store).worldFlags['lifeStage'], 'a1_kid');
      },
    );

    test(
      'a room-flag-only external write does not reload the world engine',
      () async {
        final store = _Store({AppTownEngine.saveKey: _enc(_save())});
        final engine = make(store);
        addTearDown(engine.dispose);
        var emitted = 0;
        final sub = engine.changes.listen((_) => emitted++);
        addTearDown(sub.cancel);

        await engine.writeExternalSave(
          _enc(_with(engine.exportSave(), flags: {'roomScript': 'x'})),
        );
        await engine.flushWrites();
        await Future<void>.delayed(Duration.zero);

        expect(emitted, 0);
        expect(engine.exportSave().worldFlags['roomScript'], 'x');
        expect(_stored(store).worldFlags['roomScript'], 'x');
      },
    );
  });

  group('the Town phone voice', () {
    Future<(TestApp, FakePhoneVoice)> openTown(
      WidgetTester tester, {
      bool withVoice = true,
    }) async {
      final fake = FakePhoneVoice(supportedLocales: ['es-US']);
      final app = TestApp(tester);
      if (withVoice) app.phoneVoice = fake;
      await app.open(initialStorage: _spanishStored());
      await app.until(
        () => tester.widget<AppShell>(find.byType(AppShell)).services != null,
        what: 'the parts',
      );
      await app.openTab(NocheTabs.map);
      await app.until(
        () => find
            .byKey(TownHostKeys.screen, skipOffstage: false)
            .evaluate()
            .isNotEmpty,
        what: 'the Town',
      );
      await app.settle(rounds: 5);
      await app.leaveTownRoom();
      return (app, fake);
    }

    PhoneVoice? townVoice(WidgetTester tester) =>
        TownHostScreen.debugServicesOf(
          tester.element(find.byKey(TownHostKeys.screen, skipOffstage: false)),
        )!.phoneVoice;

    testWidgets('the Town gets its own voice that reaches the platform one', (
      tester,
    ) async {
      final (_, fake) = await openTown(tester);
      final voice = townVoice(tester)!;

      expect(voice, isNot(same(fake)));
      expect(voice.canSpeak('es-US'), isTrue);
      unawaited(voice.speak('hola', locale: 'es-US'));
      expect(fake.spoken, [(text: 'hola', locale: 'es-US')]);
    });

    testWidgets('with no platform voice the Town has none', (tester) async {
      await openTown(tester, withVoice: false);
      expect(townVoice(tester), isNull);
    });

    testWidgets(
      'leaving the Town stops a word in flight and then says nothing',
      (tester) async {
        final (app, fake) = await openTown(tester);
        final voice = townVoice(tester)!;
        final said = voice.speak('hola', locale: 'es-US');
        final stopsBefore = fake.stops;

        await app.openTab('words');
        expect(fake.stops, stopsBefore + 1);
        expect(await said, isFalse);

        final spokenBefore = fake.spoken.length;
        expect(await voice.speak('adios', locale: 'es-US'), isFalse);
        expect(fake.spoken.length, spokenBefore);
      },
    );

    testWidgets('leaving the Town while it is not speaking stops nothing', (
      tester,
    ) async {
      final (app, fake) = await openTown(tester);
      final voice = townVoice(tester)!;
      unawaited(voice.speak('hola', locale: 'es-US'));
      fake.finish();
      await tester.pump();
      final stopsBefore = fake.stops;

      await app.openTab('words');
      expect(fake.stops, stopsBefore);
    });

    testWidgets('the Town voice stops only its own speech', (tester) async {
      final (_, fake) = await openTown(tester);
      final voice = townVoice(tester)!;

      final before = fake.stops;
      await voice.stop();
      expect(fake.stops, before);

      unawaited(voice.speak('hola', locale: 'es-US'));
      await voice.stop();
      expect(fake.stops, before + 1);
    });

    testWidgets('coming back to the Town lets it speak again', (tester) async {
      final (app, fake) = await openTown(tester);
      final voice = townVoice(tester)!;
      await app.openTab('words');
      expect(await voice.speak('no', locale: 'es-US'), isFalse);

      await app.openTab(NocheTabs.map);
      final spokenBefore = fake.spoken.length;
      unawaited(voice.speak('si', locale: 'es-US'));
      expect(fake.spoken.length, spokenBefore + 1);
    });
  });

  group('a retiring Town engine finishes its saves first', () {
    testWidgets('a same-language reload starts from the held save', (
      tester,
    ) async {
      final app = TestApp(tester)..loadTownPack = _realPack;
      final spanish = <_GateSpace>[];
      app.openStorage = () async => AppStorage(
        progress: app.spaces.storage.progress,
        space: (name) {
          final inner = app.spaces.storage.space(name);
          if (name != townPackStorageSpace('es')) return inner;
          if (spanish.isEmpty) spanish.add(_GateSpace(inner));
          return spanish.single;
        },
      );
      await app.open(initialStorage: _spanishStored());
      await app.until(
        () => tester.widget<AppShell>(find.byType(AppShell)).services != null,
        what: 'the parts',
      );
      await app.openTab(NocheTabs.map);
      await app.until(
        () => find
            .byKey(TownHostKeys.screen, skipOffstage: false)
            .evaluate()
            .isNotEmpty,
        what: 'the Town',
      );
      await app.settle(rounds: 5);
      await app.leaveTownRoom();
      Services town() => TownHostScreen.debugServicesOf(
        tester.element(find.byKey(TownHostKeys.screen, skipOffstage: false)),
      )!;
      Services? townOrNull() {
        final f = find.byKey(TownHostKeys.screen, skipOffstage: false);
        if (f.evaluate().isEmpty) return null;
        return TownHostScreen.debugServicesOf(tester.element(f));
      }

      final oldEngine = town().townEngine! as AppTownEngine;

      final gate = Completer<void>();
      spanish.single.gate = gate;
      oldEngine.dispatch(const TravelTo('grocery_store'));

      await app.chooseLanguage('fr');
      await app.until(
        () => find.byKey(TownHostKeys.screen).evaluate().isNotEmpty,
        what: 'the French Town',
      );
      await app.settle(rounds: 5);
      // the app's one drain record holds the retiring Spanish engine's held save, which a backup's flush awaits
      final drains = tester
          .widget<TownHostScreen>(find.byType(TownHostScreen))
          .saveDrains!;
      var drained = false;
      unawaited(drains.all().then((_) => drained = true));
      await app.settle(rounds: 5);
      expect(drained, isFalse);
      await app.openTab(NocheTabs.map);
      await app.leaveTownRoom();
      await app.chooseLanguage('es');
      await app.settle(rounds: 20);

      // the held Spanish save has not landed, so no Spanish engine is built yet
      final during = townOrNull();
      expect(
        during?.townEngine is AppTownEngine &&
            (during!.townEngine! as AppTownEngine).pack.packCode == 'es',
        isFalse,
      );

      gate.complete();
      await app.until(() => drained, what: 'the held save to drain');
      expect(spanish.single._inner.read('town_save'), isNotNull);
      await app.until(() {
        final s = townOrNull();
        final e = s?.townEngine;
        return e is AppTownEngine &&
            e.pack.packCode == 'es' &&
            !identical(e, oldEngine);
      }, what: 'the new Spanish engine');
      final fresh = town().townEngine! as AppTownEngine;
      expect(fresh.exportSave().currentBuildingId, 'grocery_store');

      fresh.dispatch(const TravelTo('family_house'));
      await tester.runAsync(() => fresh.flushWrites());
      expect(fresh.exportSave().currentBuildingId, 'family_house');
    });
  });

  group('TownSaveDrains', () {
    test('chains drains per pack and completes when all are done', () async {
      final drains = TownSaveDrains();
      final a = Completer<void>();
      final b = Completer<void>();
      drains.track('es', a.future);
      drains.track('es', b.future);
      var esDone = false;
      var frDone = false;
      unawaited(drains.forPack('es').then((_) => esDone = true));
      unawaited(drains.forPack('fr').then((_) => frDone = true));
      await Future<void>.delayed(Duration.zero);
      expect(frDone, isTrue);
      expect(esDone, isFalse);

      a.complete();
      await Future<void>.delayed(Duration.zero);
      expect(esDone, isFalse);
      b.complete();
      await drains.forPack('es');
      expect(esDone, isTrue);
    });

    test(
      'all covers a drain added while waiting, and errors are swallowed',
      () async {
        final drains = TownSaveDrains();
        final first = Completer<void>();
        final second = Completer<void>();
        drains.track('es', first.future);
        var done = false;
        unawaited(drains.all().then((_) => done = true));
        await Future<void>.delayed(Duration.zero);
        drains.track('fr', second.future);
        first.completeError(StateError('boom'));
        await Future<void>.delayed(Duration.zero);
        expect(done, isFalse);
        second.complete();
        await drains.all();
        expect(done, isTrue);
      },
    );
  });
}
