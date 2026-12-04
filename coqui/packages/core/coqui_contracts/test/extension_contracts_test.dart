import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

final Language _arabic = Language(
  code: 'ar',
  englishName: 'Arabic',
  nativeName: 'العربية',
  recognitionLocale: 'ar-SA',
  direction: LanguageDirection.rtl,
  script: 'Arab',
  partnerName: 'Nadia',
  callAgentId: 'agent_ar_test',
  micWords: const {
    'ready': 'تحدث',
    'listening': 'أستمع',
    'thinking': 'لحظة',
    'theySpeak': 'اسمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
  tabNames: const {
    'library': 'المكتبة',
    'words': 'الكلمات',
    'map': 'الخريطة',
    'speak': 'تحدث',
    'me': 'أنا',
  },
);

class _LegacyProgressStore implements ProgressStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LanguageAwareProgressStore extends _LegacyProgressStore
    implements LanguageProgressStore {
  _LanguageAwareProgressStore({
    required this.language,
    required this.byDay,
    required this.stageMax,
    this.streakFreezes,
  });

  @override
  final Language language;

  final Map<String, double> byDay;

  @override
  final int stageMax;

  @override
  final int? streakFreezes;

  @override
  double minutesOn(DateTime day) {
    final key = '${day.year}-${day.month}-${day.day}';
    return byDay[key] ?? 0;
  }
}

class _FakeCollection implements ProgressStoreCollection {
  final Map<String, ProgressStore> _stores = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();
  String _current = 'es';

  @override
  ProgressStore forLanguage(Language language) =>
      _stores.putIfAbsent(language.code, () => _LegacyProgressStore());

  @override
  List<String> get languagesWithProgress => _stores.keys.toList();

  @override
  bool hasProgress(String languageCode) => _stores.containsKey(languageCode);

  @override
  String get currentLanguageCode => _current;

  @override
  set currentLanguageCode(String code) {
    _current = code;
    _changes.add(null);
  }

  @override
  int get streak => 7;

  @override
  double get minutes => 42.5;

  @override
  double minutesOn(DateTime day) =>
      day.year == 2026 && day.month == 11 && day.day == 25 ? 12.5 : 0;

  @override
  Stream<void> get changes => _changes.stream;

  void close() => _changes.close();
}

class _LegacyClipPlayer implements ClipPlayer {
  final List<(String, Duration?)> plays = [];
  bool nextResult = true;

  @override
  Future<bool> play(String clipId, {Duration? limit}) async {
    plays.add((clipId, limit));
    return nextResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _VariableSpeedPlayer extends _LegacyClipPlayer
    implements VariableSpeedClipPlayer {
  final List<(String, double, Duration?)> ratePlays = [];

  @override
  Future<bool> playAtRate(
    String clipId, {
    double rate = 1.0,
    Duration? limit,
  }) async {
    ratePlays.add((clipId, rate, limit));
    return nextResult;
  }
}

class _LegacyKeyValueStore implements KeyValueStore {
  final Map<String, String> data = {};

  @override
  String? read(String key) => data[key];

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }
}

class _DeletableStore extends _LegacyKeyValueStore
    implements DeletableKeyValueStore {
  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

class _FlushableStore extends _LegacyProgressStore
    implements FlushableProgressStore {
  int flushes = 0;

  @override
  void flush() => flushes++;
}

class _StreakDayStore extends _LegacyProgressStore
    implements StreakDayProgressStore {
  final List<double> learning = [];
  int streakDays = 0;
  int addMinutesCalls = 0;

  @override
  void addLearningMinutes(double m) => learning.add(m);

  @override
  void recordStreakDay() => streakDays++;

  @override
  void addMinutes(double m) => addMinutesCalls++;
}

class _MinutesRecordingStore extends _LegacyProgressStore {
  final List<double> calls = [];

  @override
  void addMinutes(double m) => calls.add(m);
}

class _PlainLevelResultStore extends _LegacyProgressStore {
  _PlainLevelResultStore(this.levelResult);

  @override
  final Map<String, dynamic>? levelResult;
}

class _LevelAwareProgressStore extends _LegacyProgressStore
    implements LevelProgressStore {
  _LevelAwareProgressStore({
    this._cefrLevel = 'A1',
    this._a1Done = false,
    this.levelResult,
  });

  String _cefrLevel;
  bool _a1Done;
  int markA1DoneCalls = 0;

  @override
  final Map<String, dynamic>? levelResult;

  @override
  String get cefrLevel => _cefrLevel;

  @override
  bool get a1Done => _a1Done;

  @override
  void markA1Done() {
    markA1DoneCalls++;
    _a1Done = true;
    if (_cefrLevel == 'A1') {
      _cefrLevel = 'A2';
    }
  }
}

void main() {
  group('FlushableProgressStore and ProgressFlush', () {
    test('flush is a no-op on a legacy ProgressStore', () {
      final ProgressStore store = _LegacyProgressStore();
      expect(() => store.flush(), returnsNormally);
    });

    test('flush delegates once per call when implemented', () {
      final flushable = _FlushableStore();
      final ProgressStore store = flushable;
      store.flush();
      expect(flushable.flushes, 1);
      store.flush();
      expect(flushable.flushes, 2);
    });
  });

  group('StreakDayProgressStore and StreakDayProgress', () {
    test('delegates to the capability and never calls addMinutes', () {
      final streakStore = _StreakDayStore();
      final ProgressStore store = streakStore;
      store.addLearningMinutes(2.5);
      store.addLearningMinutes(1);
      store.recordStreakDay();
      expect(streakStore.learning, [2.5, 1]);
      expect(streakStore.streakDays, 1);
      expect(streakStore.addMinutesCalls, 0);
    });

    test('addLearningMinutes falls back to addMinutes on a legacy store', () {
      final legacy = _MinutesRecordingStore();
      final ProgressStore store = legacy;
      store.addLearningMinutes(3.5);
      expect(legacy.calls, [3.5]);
    });

    test('recordStreakDay falls back to exactly one addMinutes(0)', () {
      final legacy = _MinutesRecordingStore();
      final ProgressStore store = legacy;
      store.recordStreakDay();
      expect(legacy.calls, [0]);
    });
  });

  group('LanguageProgressStore and LanguageProgress', () {
    test('returns backward-compatible defaults on legacy ProgressStore', () {
      final ProgressStore store = _LegacyProgressStore();
      expect(store.language, Language.spanish);
      expect(store.minutesOn(DateTime.utc(2026, 11, 25)), 0);
      expect(store.stageMax, 4);
      expect(store.streakFreezes, isNull);
    });

    test('delegates to LanguageProgressStore when implemented', () {
      final ProgressStore store = _LanguageAwareProgressStore(
        language: _arabic,
        byDay: const {'2026-11-25': 14.5},
        stageMax: 5,
        streakFreezes: 2,
      );
      expect(store.language, _arabic);
      expect(store.minutesOn(DateTime.utc(2026, 11, 25, 18, 30)), 14.5);
      expect(store.minutesOn(DateTime.utc(2026, 11, 24)), 0);
      expect(
        store.minutesOn(DateTime(2026, 11, 25, 23, 30)),
        store.minutesOn(DateTime.utc(2026, 11, 25)),
      );
      expect(store.minutesOn(DateTime(2026, 11, 25, 23, 30)), 14.5);
      expect(store.stageMax, 5);
      expect(store.streakFreezes, 2);
    });
  });

  group('ProgressStoreCollection', () {
    test('supports per-language stores and shared metrics', () async {
      final raw = _FakeCollection();
      addTearDown(raw.close);
      final ProgressStoreCollection collection = raw;

      final events = <void>[];
      final sub = collection.changes.listen(events.add);
      addTearDown(sub.cancel);

      expect(collection.languagesWithProgress, isEmpty);
      expect(collection.hasProgress('ar'), isFalse);
      expect(collection.currentLanguageCode, 'es');

      final arStore = collection.forLanguage(_arabic);
      expect(collection.forLanguage(_arabic), same(arStore));
      expect(collection.hasProgress('ar'), isTrue);
      expect(collection.languagesWithProgress, ['ar']);

      collection.currentLanguageCode = 'ar';
      await Future<void>.delayed(Duration.zero);
      expect(collection.currentLanguageCode, 'ar');
      expect(events, hasLength(1));

      expect(collection.streak, 7);
      expect(collection.minutes, 42.5);
      expect(collection.minutesOn(DateTime.utc(2026, 11, 25)), 12.5);
      expect(collection.minutesOn(DateTime.utc(2026, 11, 24)), 0);
      expect(
        collection.minutesOn(DateTime(2026, 11, 25, 23, 30)),
        collection.minutesOn(DateTime.utc(2026, 11, 25)),
      );
    });
  });

  group('VariableSpeedClipPlayer and ClipPlayerSpeed', () {
    test('falls back to ClipPlayer.play when player omits interface', () async {
      final legacy = _LegacyClipPlayer()..nextResult = false;
      final ClipPlayer player = legacy;
      const limit = Duration(milliseconds: 800);

      final ok = await player.playAtRate('clip_1', rate: 0.75, limit: limit);
      expect(ok, isFalse);
      expect(legacy.plays, [('clip_1', limit)]);
    });

    test('delegates playAtRate with default and custom rates', () async {
      final speed = _VariableSpeedPlayer()..nextResult = true;
      final ClipPlayer player = speed;
      const limit = Duration(milliseconds: 500);

      expect(await player.playAtRate('c1'), isTrue);
      expect(await player.playAtRate('c2', rate: 0.9, limit: limit), isTrue);

      expect(speed.plays, isEmpty);
      expect(speed.ratePlays, [('c1', 1.0, null), ('c2', 0.9, limit)]);
    });
  });

  group('DeletableKeyValueStore and KeyValueStoreDelete', () {
    test(
      'fails with UnsupportedError when store omits DeletableKeyValueStore',
      () async {
        final legacy = _LegacyKeyValueStore();
        await legacy.write('k', 'v');
        final KeyValueStore store = legacy;

        await expectLater(store.delete('k'), throwsUnsupportedError);
        expect(store.read('k'), 'v');
      },
    );

    test('delegates delete asynchronously when implemented', () async {
      final deletable = _DeletableStore();
      await deletable.write('k1', 'v1');
      await deletable.write('k2', 'v2');
      final KeyValueStore store = deletable;

      await store.delete('k1');
      await store.delete('missing');
      expect(store.read('k1'), isNull);
      expect(store.read('k2'), 'v2');
    });
  });

  group('LevelProgressStore and LevelProgress', () {
    test(
      'defaults to A1 and a1Done false when levelResult is null or empty',
      () {
        for (final raw in [null, <String, dynamic>{}]) {
          final ProgressStore store = _PlainLevelResultStore(raw);
          expect(store.cefrLevel, 'A1');
          expect(store.a1Done, isFalse);
          expect(() => store.markA1Done(), returnsNormally);
        }
      },
    );

    test('reads valid CEFR levels A1..C2 from levelResult', () {
      for (final level in ['A1', 'A2', 'B1', 'B2', 'C1', 'C2']) {
        final ProgressStore store = _PlainLevelResultStore({'cefr': level});
        expect(store.cefrLevel, level);
        expect(store.a1Done, level != 'A1');
      }
    });

    test('normalizes whitespace and case for CEFR levels', () {
      const cases = [
        (' a1 ', 'A1', false),
        ('a2', 'A2', true),
        (' b1\t', 'B1', true),
        (' c2 ', 'C2', true),
      ];
      for (final (input, expectedLevel, expectedDone) in cases) {
        final ProgressStore store = _PlainLevelResultStore({'cefr': input});
        expect(store.cefrLevel, expectedLevel);
        expect(store.a1Done, expectedDone);
      }
    });

    test('falls back to A1 for invalid or non-string cefr values', () {
      for (final bad in ['', '   ', 'Z9', 'A0', 123, true, null]) {
        final ProgressStore store = _PlainLevelResultStore({'cefr': bad});
        expect(store.cefrLevel, 'A1');
        expect(store.a1Done, isFalse);
      }
    });

    test('handles truthy a1Done values in levelResult', () {
      for (final truthy in [true, 1, 1795104000000, 'yes']) {
        final missingCefr = _PlainLevelResultStore({'a1Done': truthy});
        expect(missingCefr.a1Done, isTrue);
        expect(missingCefr.cefrLevel, 'A2');

        final a1Cefr = _PlainLevelResultStore({'cefr': 'A1', 'a1Done': truthy});
        expect(a1Cefr.a1Done, isTrue);
        expect(a1Cefr.cefrLevel, 'A2');

        final invalidCefr = _PlainLevelResultStore({
          'cefr': 'Z9',
          'a1Done': truthy,
        });
        expect(invalidCefr.a1Done, isTrue);
        expect(invalidCefr.cefrLevel, 'A2');

        final b1Cefr = _PlainLevelResultStore({'cefr': 'B1', 'a1Done': truthy});
        expect(b1Cefr.a1Done, isTrue);
        expect(b1Cefr.cefrLevel, 'B1');

        final c2Cefr = _PlainLevelResultStore({
          'cefr': ' c2 ',
          'a1Done': truthy,
        });
        expect(c2Cefr.a1Done, isTrue);
        expect(c2Cefr.cefrLevel, 'C2');
      }
    });

    test('handles falsy a1Done values in levelResult', () {
      for (final falsy in [null, false, 0, 0.0, double.nan, '']) {
        final missingCefr = _PlainLevelResultStore({'a1Done': falsy});
        expect(missingCefr.cefrLevel, 'A1');
        expect(missingCefr.a1Done, isFalse);

        final a1Cefr = _PlainLevelResultStore({'cefr': 'A1', 'a1Done': falsy});
        expect(a1Cefr.cefrLevel, 'A1');
        expect(a1Cefr.a1Done, isFalse);

        final a2Cefr = _PlainLevelResultStore({'cefr': 'A2', 'a1Done': falsy});
        expect(a2Cefr.cefrLevel, 'A2');
        expect(a2Cefr.a1Done, isTrue);
      }
    });

    test(
      'markA1Done is a no-op and does not mutate levelResult on plain store',
      () {
        final raw = <String, dynamic>{'cefr': 'A1'};
        final ProgressStore store = _PlainLevelResultStore(raw);

        store.markA1Done();

        expect(raw, {'cefr': 'A1'});
        expect(store.cefrLevel, 'A1');
        expect(store.a1Done, isFalse);
      },
    );

    test('delegates cefrLevel, a1Done, and markA1Done when LevelProgressStore is implemented', () {
      final contradictingNull = _LevelAwareProgressStore(
        cefrLevel: 'B2',
        a1Done: true,
        levelResult: null,
      );
      final ProgressStore storeNull = contradictingNull;
      expect(storeNull.cefrLevel, 'B2');
      expect(storeNull.a1Done, isTrue);

      final aware = _LevelAwareProgressStore(
        cefrLevel: 'A1',
        a1Done: false,
        levelResult: const {'cefr': 'C1', 'a1Done': true},
      );
      final ProgressStore store = aware;

      // Delegation bypasses the contradicting levelResult fallback.
      expect(store.cefrLevel, 'A1');
      expect(store.a1Done, isFalse);

      store.markA1Done();
      expect(aware.markA1DoneCalls, 1);
      expect(store.cefrLevel, 'A2');
      expect(store.a1Done, isTrue);

      store.markA1Done();
      expect(aware.markA1DoneCalls, 2);
      expect(store.cefrLevel, 'A2');
      expect(store.a1Done, isTrue);
    });
  });
}
