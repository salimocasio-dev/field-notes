import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/feature_profile.dart';
import 'package:feature_profile/src/language_chip.dart';
import 'package:feature_profile/src/languages_data.dart';
import 'package:feature_profile/src/languages_sheet.dart';
import 'package:feature_profile/src/motion.dart';
import 'package:feature_profile/src/town_place_progress.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/dev_app.dart';

const String _expectedFootLine =
    'Each language keeps its own map and its own words. Your streak and your minutes count across all of them.';

/// Test-only multi-place course wrapper for any [Language] (e.g. Arabic) using
/// the same 10-place structure as [DevCourse].
class _TenPlaceCourse extends FakeCourseCatalog {
  _TenPlaceCourse({required super.language, super.fetch})
    : _places = DevCourse().places;

  final List<Place> _places;

  @override
  List<Place> get places => _places;
}

class _TestProgressStoreCollection implements ProgressStoreCollection {
  _TestProgressStoreCollection({
    required Map<String, FakeProgressStore> stores,
    this._currentLanguageCode = 'es',
    this.hasProgressOverride,
  }) : _stores = Map<String, FakeProgressStore>.from(stores) {
    for (final store in _stores.values) {
      _listenTo(store);
    }
  }

  final Map<String, FakeProgressStore> _stores;
  final bool Function(String code)? hasProgressOverride;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  final List<StreamSubscription<void>> _subscriptions = [];
  String _currentLanguageCode;

  void _listenTo(FakeProgressStore store) {
    _subscriptions.add(
      store.changes.listen((_) {
        if (!_changes.isClosed) _changes.add(null);
      }),
    );
  }

  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await _changes.close();
  }

  @override
  ProgressStore forLanguage(Language language) =>
      _stores.putIfAbsent(language.code, () {
        final store = FakeProgressStore(language: language);
        _listenTo(store);
        return store;
      });

  @override
  bool hasProgress(String languageCode) {
    final override = hasProgressOverride;
    if (override != null) return override(languageCode);
    final store = _stores[languageCode];
    if (store == null) return false;
    return progressHasActivity(
      store,
      FakeCourseCatalog(language: store.language),
    );
  }

  @override
  List<String> get languagesWithProgress => [
    for (final code in _stores.keys)
      if (hasProgress(code)) code,
  ];

  @override
  String get currentLanguageCode => _currentLanguageCode;

  @override
  set currentLanguageCode(String code) {
    if (_currentLanguageCode == code) return;
    _currentLanguageCode = code;
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  int get streak => 0;

  @override
  double get minutes => 0;

  @override
  double minutesOn(DateTime day) => 0;

  @override
  Stream<void> get changes => _changes.stream;
}

class _LegacyOnlyProgressStore implements ProgressStore {
  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  Map<String, dynamic> get raw => const {};

  @override
  Iterable<WordRecord> get words => const [];

  @override
  WordRecord? word(String w) => null;

  @override
  StoryRecord? story(String id) => null;

  @override
  bool played(String id) => false;

  @override
  List<String> due(Skill skill, {int? at}) => const [];

  @override
  WordRecord heard(String w) => throw UnimplementedError();

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) => throw UnimplementedError();

  @override
  void storyFinished(StoryResult r) => throw UnimplementedError();

  @override
  void presume(List<String> words, List<String> stories, List<Object?> log) =>
      throw UnimplementedError();

  @override
  void listened(String id) => throw UnimplementedError();

  @override
  bool hasRead(String id) => false;

  @override
  void markRead(String id) => throw UnimplementedError();

  @override
  void addMinutes(double m) => throw UnimplementedError();

  @override
  double get minutes => 0;

  @override
  int get streak => 0;

  @override
  bool openForSpeaking(String w) => false;

  @override
  Object? setting(String key) => null;

  @override
  void setSetting(String key, Object value) => throw UnimplementedError();

  @override
  List<String> get added => const [];

  @override
  void add(String wordOrGoal) => throw UnimplementedError();

  @override
  Map<String, dynamic>? get levelResult => null;

  @override
  String export() => '{}';

  @override
  void import(String json) => throw UnimplementedError();

  @override
  void reset() => throw UnimplementedError();
}

class _MemoryCheckOnlyProgressStore extends _LegacyOnlyProgressStore
    implements CheckProgressStore {
  final Map<CheckSkill, SkillCheckResult> _skillCheckResults = {};
  final Map<CheckSkill, SkillCheckInProgress> _inProgress = {};
  final List<StageExamResult> _stageExamResults = [];

  @override
  Map<CheckSkill, SkillCheckResult> get skillCheckResults =>
      Map<CheckSkill, SkillCheckResult>.unmodifiable(_skillCheckResults);

  @override
  SkillCheckResult? skillCheckResult(CheckSkill skill) =>
      _skillCheckResults[skill];

  @override
  void saveSkillCheckResult(SkillCheckResult result) {
    _skillCheckResults[result.skill] = result;
    _inProgress.remove(result.skill);
  }

  @override
  SkillCheckInProgress? skillCheckInProgress(CheckSkill skill) =>
      _inProgress[skill];

  @override
  void saveSkillCheckInProgress(SkillCheckInProgress progress) {
    _inProgress[progress.skill] = progress;
  }

  @override
  void clearSkillCheckInProgress(CheckSkill skill) {
    _inProgress.remove(skill);
  }

  @override
  List<StageExamResult> get stageExamResults =>
      List<StageExamResult>.unmodifiable(_stageExamResults);

  @override
  StageExamResult? latestStageExamResult(CheckLevel stage) {
    StageExamResult? latest;
    for (final result in _stageExamResults) {
      if (result.stage != stage) continue;
      if (latest == null || result.completedAtMs >= latest.completedAtMs) {
        latest = result;
      }
    }
    return latest;
  }

  @override
  bool stageExamPassed(CheckLevel stage) =>
      _stageExamResults.any((r) => r.stage == stage && r.passed);

  @override
  void saveStageExamResult(StageExamResult result) {
    _stageExamResults.add(result);
  }
}

StageExamResult _failedStageExam({int completedAtMs = 1000}) => StageExamResult(
  stage: CheckLevel.a1,
  reading: StageExamPaperResult(skill: CheckSkill.reading, points: 5),
  writing: StageExamPaperResult(skill: CheckSkill.writing, points: 5),
  listening: StageExamPaperResult(skill: CheckSkill.listening, points: 5),
  speaking: StageExamPaperResult(skill: CheckSkill.speaking, points: 5),
  completedAtMs: completedAtMs,
);

void _setPhone(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double dpr = 3.0,
}) {
  tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

void _seedWords(FakeProgressStore store, int count, {String prefix = 'w'}) {
  for (var i = 0; i < count; i++) {
    store.heard('$prefix$i');
  }
}

void _finishPlaces(FakeProgressStore store, CourseCatalog course, int count) {
  for (final place in course.places.take(count)) {
    for (final storyId in place.stories) {
      store.storyFinished(StoryResult(id: storyId));
    }
  }
}

FakeTownPack _buildSpanishTownPack() {
  const specs = [
    (id: 'home', level: CefrLevel.a2, sign: 'Apartamento 2B — Casa'),
    (id: 'grocery_store', level: CefrLevel.a1, sign: 'El colmado'),
    (id: 'town_square', level: CefrLevel.a1, sign: 'La plaza'),
    (id: 'diner', level: CefrLevel.a1, sign: 'La fonda'),
    (id: 'clothing_shop', level: CefrLevel.a2, sign: 'La tienda de ropa'),
    (id: 'bus_stop', level: CefrLevel.a2, sign: 'La parada'),
    (id: 'garage', level: CefrLevel.b1, sign: 'El taller'),
    (id: 'bank', level: CefrLevel.b1, sign: 'El banco'),
    (id: 'clinic', level: CefrLevel.b1, sign: 'La clínica'),
    (id: 'pharmacy', level: CefrLevel.b1, sign: 'La farmacia'),
    (id: 'workplace', level: CefrLevel.b2, sign: 'La oficina'),
    (id: 'family_house', level: CefrLevel.a1, sign: 'Casa de la Familia'),
    (id: 'town_park', level: CefrLevel.a1, sign: 'El parque'),
    (id: 'town_beach', level: CefrLevel.a2, sign: 'La playa'),
    (id: retiredTownBuildingId, level: CefrLevel.b2, sign: 'El fuerte'),
  ];
  return FakeTownPack(
    language: Language.spanish,
    layout: TownLayout(
      nodes: [
        for (var i = 0; i < specs.length; i++)
          TownNode(id: 'node_${specs[i].id}', x: 40.0 + i * 20.0, y: 120.0),
      ],
      buildings: [
        for (final s in specs)
          TownBuilding(
            id: s.id,
            nodeId: 'node_${s.id}',
            lockedUntilLevel: s.level,
            entryRoomId: '${s.id}_room',
          ),
      ],
    ),
    rooms: {
      for (final s in specs)
        '${s.id}_room': TownRoomLayout(
          id: '${s.id}_room',
          buildingId: s.id,
          level: s.level,
          sizeW: 216,
          sizeH: 384,
        ),
    },
    signs: {for (final s in specs) 'sign_${s.id}': s.sign},
  );
}

FakeTownEngine _buildSpanishTownEngine({
  String currentBuildingId = 'family_house',
  Set<String> unlockedBuildingIds = const {'family_house'},
}) => FakeTownEngine(
  initialState: TownSnapshot(
    currentBuildingId: currentBuildingId,
    currentRoomId: '${currentBuildingId}_room',
    timeBlock: TownTimeBlock.morning,
    townDay: 1,
    money: 20,
    appearance: FakeTownPack.defaultPlayerAppearance,
    unlockedBuildingIds: unlockedBuildingIds,
  ),
);

Future<void> _pumpSheet(
  WidgetTester tester, {
  required Services services,
  LanguagesSource? source,
  VoidCallback? onClose,
  TextDirection textDirection = TextDirection.ltr,
  bool disableAnimations = false,
  TextScaler textScaler = TextScaler.noScaling,
  Size size = const Size(390, 844),
  double dpr = 3.0,
  Widget? backdrop,
  Key? boundaryKey,
}) async {
  _setPhone(tester, size: size, dpr: dpr);
  Widget body = Stack(
    fit: StackFit.expand,
    children: [
      backdrop ??
          const ColoredBox(
            color: NocheColors.ground,
            child: Center(child: Text('underlying-screen')),
          ),
      LanguagesSheet(
        services: services,
        source: source,
        onClose: onClose,
        respectSafeArea: false,
      ),
    ],
  );
  if (boundaryKey != null) {
    body = RepaintBoundary(key: boundaryKey, child: body);
  }
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: coquiTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            textScaler: textScaler,
          ),
          child: Directionality(
            textDirection: textDirection,
            child: Scaffold(backgroundColor: NocheColors.ground, body: body),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  group('languages_data unit tests', () {
    test(
      'LanguageEntry.summaryLine formats singular, plural, and 0 places',
      () {
        final oneWord = LanguageEntry(
          language: Language.spanish,
          hasProgress: true,
          wordCount: 1,
          placeNumber: 1,
          placeTotal: 10,
        );
        expect(oneWord.summaryLine, 'A1 · place 1 of 10 · 1 word');

        final manyWords = LanguageEntry(
          language: Language.spanish,
          hasProgress: true,
          wordCount: 96,
          placeNumber: 3,
          placeTotal: 10,
        );
        expect(manyWords.summaryLine, 'A1 · place 3 of 10 · 96 words');

        final zeroWords = LanguageEntry(
          language: Language.spanish,
          hasProgress: false,
          wordCount: 0,
          placeNumber: 1,
          placeTotal: 1,
        );
        expect(zeroWords.summaryLine, 'A1 · place 1 of 1 · 0 words');

        final noPlaces = LanguageEntry(
          language: Language.spanish,
          hasProgress: true,
          wordCount: 5,
          placeNumber: 0,
          placeTotal: 0,
        );
        expect(noPlaces.summaryLine, 'A1 · 5 words');
      },
    );

    test('LanguageEntry.summaryLine prefers currentPlaceName when non-empty and placeTotal > 0, and falls back to words otherwise', () {
      final withPlaceName = LanguageEntry(
        language: Language.spanish,
        hasProgress: true,
        wordCount: 96,
        placeNumber: 2,
        placeTotal: 14,
        currentPlaceName: '  El colmado  ',
      );
      expect(withPlaceName.summaryLine, 'A1 · place 2 of 14 · El colmado');

      final blankPlaceName = LanguageEntry(
        language: Language.spanish,
        hasProgress: true,
        wordCount: 1,
        placeNumber: 2,
        placeTotal: 14,
        currentPlaceName: '   ',
      );
      expect(blankPlaceName.summaryLine, 'A1 · place 2 of 14 · 1 word');

      final noPlacesWithName = LanguageEntry(
        language: Language.spanish,
        hasProgress: true,
        wordCount: 5,
        placeNumber: 0,
        placeTotal: 0,
        currentPlaceName: 'El colmado',
      );
      expect(noPlacesWithName.summaryLine, 'A1 · 5 words');
    });

    test('partitionLanguages puts current first, separates addable, deduplicates', () {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      final shared = FakeProgressStore(clock: clock);
      final esStore = FakeProgressStore(clock: clock);
      final arStore = FakeProgressStore(clock: clock);
      _seedWords(esStore, 12);

      final source = CatalogLanguagesSource(
        courses: [esCourse, arCourse, esCourse],
        storeFor: (l) => l.code == 'ar' ? arStore : esStore,
        sharedStore: shared,
      );

      final first = partitionLanguages(source);
      expect(first.currentCode, 'es');
      expect(first.yourLanguages.map((e) => e.language.code), ['es']);
      expect(first.addableLanguages.map((e) => e.language.code), ['ar']);

      // Giving Arabic progress moves it into "Your languages" (after current).
      _seedWords(arStore, 4, prefix: 'a');
      final both = partitionLanguages(source);
      expect(both.yourLanguages.map((e) => e.language.code), ['es', 'ar']);
      expect(both.addableLanguages, isEmpty);

      // Switching active language to Arabic puts Arabic first.
      source.selectLanguage('ar');
      expect(shared.setting(currentLanguageSettingKey), 'ar');
      final arabicFirst = partitionLanguages(source);
      expect(arabicFirst.currentCode, 'ar');
      expect(arabicFirst.yourLanguages.map((e) => e.language.code), [
        'ar',
        'es',
      ]);
      expect(arabicFirst.addableLanguages, isEmpty);
    });

    test('selectLanguage rejects invalid codes', () {
      final f = fixture(seed: 'vacio');
      final source = ServicesLanguagesSource(f.services);
      expect(() => source.selectLanguage(''), throwsArgumentError);
      expect(() => source.selectLanguage('es.pr'), throwsArgumentError);
      expect(() => source.selectLanguage('es pr'), throwsArgumentError);
    });

    test(
      'ServicesLanguagesSource and CatalogLanguagesSource read store cefrLevel',
      () {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(
          clock: clock,
          json: jsonEncode({
            'nivel': {'a1Done': 1},
          }),
        );
        final arStore = FakeProgressStore(
          clock: clock,
          json: jsonEncode({
            'nivel': {'cefr': 'B1'},
          }),
        );

        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
        );
        final singleSource = ServicesLanguagesSource(services);
        expect(singleSource.entries.single.level, 'A2');
        expect(
          singleSource.entries.single.summaryLine,
          'A2 · place 1 of 10 · 0 words',
        );

        final multiSource = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );
        expect(multiSource.entries.map((e) => e.level).toList(), ['A2', 'B1']);
      },
    );

    test('languageEntryFrom delegates hasProgress to ProgressStoreCollection when provided', () {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      final esStore = FakeProgressStore(clock: clock);
      _seedWords(esStore, 3);
      final arStore = FakeProgressStore(
        clock: clock,
        language: arabicTestLanguage,
      );
      final collection = _TestProgressStoreCollection(
        stores: {'es': esStore, 'ar': arStore},
        hasProgressOverride: (code) => code == 'ar',
      );
      addTearDown(collection.dispose);

      final arEntry = languageEntryFrom(
        course: arCourse,
        progress: arStore,
        progressStores: collection,
      );
      expect(arEntry.hasProgress, isTrue);

      final esEntry = languageEntryFrom(
        course: esCourse,
        progress: esStore,
        progressStores: collection,
      );
      expect(esEntry.hasProgress, isFalse);
    });

    test('languageEntryFrom excludes markMet-only (etapa 0) words from wordCount while keeping hasProgress true', () {
      final clock = FakeClock(referenceNowMs);
      final course = DevCourse();
      final store = FakeProgressStore(
        clock: clock,
        json: jsonEncode({
          'palabras': {
            'puerta': {
              'w': 'puerta',
              'primera': referenceNowMs,
              'oida': 0,
              'ear': {'etapa': 0},
              'mouth': {'etapa': 0},
              'met': true,
              'recheck': true,
            },
          },
        }),
      );

      final before = languageEntryFrom(course: course, progress: store);
      expect(before.hasProgress, isTrue);
      expect(before.wordCount, 0);

      final earAfter = store.answer('puerta', Skill.ear, ok: true);
      expect(earAfter.etapa, 2);

      final after = languageEntryFrom(course: course, progress: store);
      expect(after.hasProgress, isTrue);
      expect(after.wordCount, 1);
    });

    test('ServicesLanguagesSource uses services.progressStores and services.availableCourses when provided', () async {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      final esStore = FakeProgressStore(clock: clock);
      final arStore = FakeProgressStore(
        clock: clock,
        language: arabicTestLanguage,
      );
      final collection = _TestProgressStoreCollection(
        stores: {'es': esStore, 'ar': arStore},
        hasProgressOverride: (code) => code == 'ar',
      );
      addTearDown(collection.dispose);

      final services = fakeServices(
        progress: esStore,
        course: esCourse,
        clock: clock,
        progressStores: collection,
        availableCourses: [esCourse, arCourse],
      );
      final source = ServicesLanguagesSource(services);

      final initial = partitionLanguages(source);
      expect(initial.currentCode, 'es');
      expect(initial.yourLanguages.map((e) => e.language.code), ['es', 'ar']);
      expect(initial.addableLanguages, isEmpty);

      final emitted = expectLater(source.changes, emits(null));
      source.selectLanguage('ar');
      expect(collection.currentLanguageCode, 'ar');
      await emitted;
    });

    test('ServicesLanguagesSource scopes townPack/townEngine to active language across multiple started languages', () async {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      await arCourse.load();
      final esStore = FakeProgressStore(clock: clock);
      final arStore = FakeProgressStore(
        clock: clock,
        language: arabicTestLanguage,
      );
      _seedWords(esStore, 12);
      _seedWords(arStore, 7, prefix: 'ar');

      final collection = _TestProgressStoreCollection(
        stores: {'es': esStore, 'ar': arStore},
        currentLanguageCode: 'es',
      );
      addTearDown(collection.dispose);

      final townPack = _buildSpanishTownPack();
      final townEngine = _buildSpanishTownEngine();
      addTearDown(townEngine.dispose);

      final services = fakeServices(
        progress: esStore,
        course: esCourse,
        clock: clock,
        progressStores: collection,
        availableCourses: [esCourse, arCourse],
        townPack: townPack,
        townEngine: townEngine,
      );
      final source = ServicesLanguagesSource(services);

      final esActiveEntries = source.entries;
      final esEntry = esActiveEntries.firstWhere(
        (e) => e.language.code == 'es',
      );
      final arEntry = esActiveEntries.firstWhere(
        (e) => e.language.code == 'ar',
      );
      expect(esEntry.currentPlaceName, 'Casa de la Familia');
      expect(esEntry.summaryLine, 'A1 · place 1 of 14 · Casa de la Familia');
      expect(arEntry.currentPlaceName, isNull);
      expect(arEntry.summaryLine, 'A1 · place 1 of 10 · 7 words');

      // When Arabic is active and a stale Spanish townPack is still present,
      // Spanish must NOT receive the Town building name.
      collection.currentLanguageCode = 'ar';
      final arActiveEntries = source.entries;
      final staleEsEntry = arActiveEntries.firstWhere(
        (e) => e.language.code == 'es',
      );
      final activeArEntry = arActiveEntries.firstWhere(
        (e) => e.language.code == 'ar',
      );
      expect(staleEsEntry.currentPlaceName, isNull);
      expect(staleEsEntry.summaryLine, 'A1 · place 1 of 10 · 12 words');
      expect(activeArEntry.currentPlaceName, isNull);
      expect(activeArEntry.summaryLine, 'A1 · place 1 of 10 · 7 words');
    });

    test('CatalogLanguagesSource delegates hasProgress, currentLanguageCode, selectLanguage, and changes to progressStores', () async {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      final shared = FakeProgressStore(clock: clock);
      final esStore = FakeProgressStore(clock: clock);
      final arStore = FakeProgressStore(
        clock: clock,
        language: arabicTestLanguage,
      );
      final collection = _TestProgressStoreCollection(
        stores: {'es': esStore, 'ar': arStore},
        currentLanguageCode: 'es',
        hasProgressOverride: (code) => code == 'ar',
      );
      addTearDown(collection.dispose);

      final source = CatalogLanguagesSource(
        courses: [esCourse, arCourse],
        storeFor: collection.forLanguage,
        sharedStore: shared,
        progressStores: collection,
      );

      final partition = partitionLanguages(source);
      expect(partition.currentCode, 'es');
      expect(partition.yourLanguages.map((e) => e.language.code), ['es', 'ar']);
      expect(partition.addableLanguages, isEmpty);

      final emitted = expectLater(source.changes, emits(null));
      source.selectLanguage('ar');
      expect(collection.currentLanguageCode, 'ar');
      expect(source.currentLanguageCode, 'ar');
      expect(shared.setting(currentLanguageSettingKey), isNull);
      await emitted;
    });

    group('progressHasActivity check-record fallback', () {
      test('treats completed skill check (including explicit points: 0), resumable checkpoint, and failed stage exam as activity', () {
        final clock = FakeClock(referenceNowMs);
        final course = DevCourse();

        final zeroPointStore = FakeProgressStore(clock: clock);
        zeroPointStore.saveSkillCheckResult(
          SkillCheckResult(
            skill: CheckSkill.reading,
            points: 0,
            level: CheckLevel.belowA1,
            completedAtMs: 1000,
          ),
        );
        expect(progressHasActivity(zeroPointStore, course), isTrue);

        final checkpointStore = FakeProgressStore(clock: clock);
        checkpointStore.saveSkillCheckInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.listening,
            testId: 'check-listening-1',
            taskIndex: 1,
            startedAtMs: 1000,
            updatedAtMs: 2000,
          ),
        );
        expect(progressHasActivity(checkpointStore, course), isTrue);
        checkpointStore.clearSkillCheckInProgress(CheckSkill.listening);
        expect(progressHasActivity(checkpointStore, course), isFalse);

        final failedExamStore = FakeProgressStore(clock: clock);
        final exam = _failedStageExam();
        expect(exam.passed, isFalse);
        failedExamStore.saveStageExamResult(exam);
        expect(progressHasActivity(failedExamStore, course), isTrue);
      });

      test('ignores empty, malformed, and incomplete check entries', () {
        final clock = FakeClock(referenceNowMs);
        final course = DevCourse();

        final malformedPayloads = <Map<String, dynamic>>[
          {
            'checks': {
              'skills': <String, dynamic>{},
              'inProgress': <String, dynamic>{},
              'stageExams': <Object?>[],
            },
          },
          {
            'checks': {
              'skills': {
                'reading': {
                  'skill': 'reading',
                  'level': 'a1',
                  'completedAtMs': 1000,
                },
              },
            },
          },
          {
            'checks': {
              'skills': {
                'reading': {'skill': 'reading', 'points': 10, 'level': 'a1'},
              },
            },
          },
          {
            'checks': {
              'skills': {
                'reading': {
                  'skill': 'writing',
                  'points': 10,
                  'level': 'a1',
                  'completedAtMs': 1000,
                },
              },
            },
          },
          {
            'checks': {
              'skills': {
                'reading': {
                  'skill': 'reading',
                  'points': -1,
                  'level': 'a1',
                  'completedAtMs': 1000,
                },
              },
            },
          },
          {
            'checks': {
              'inProgress': {
                'reading': {
                  'skill': 'reading',
                  'testId': '   ',
                  'taskIndex': 0,
                  'startedAtMs': 1000,
                  'updatedAtMs': 2000,
                },
              },
            },
          },
          {
            'checks': {
              'inProgress': {
                'reading': {
                  'skill': 'writing',
                  'testId': 't1',
                  'taskIndex': 0,
                  'startedAtMs': 1000,
                  'updatedAtMs': 2000,
                },
              },
            },
          },
          {
            'checks': {
              'stageExams': [
                {
                  'stage': 'a1',
                  'reading': {'skill': 'reading', 'points': 10},
                  'writing': {'skill': 'writing', 'points': 10},
                  'listening': {'skill': 'listening', 'points': 10},
                  'speaking': {'skill': 'speaking', 'points': 10},
                },
              ],
            },
          },
          {
            'checks': {
              'stageExams': [
                {
                  'stage': 'a1',
                  'reading': {'skill': 'reading'},
                  'writing': {'skill': 'writing', 'points': 10},
                  'listening': {'skill': 'listening', 'points': 10},
                  'speaking': {'skill': 'speaking', 'points': 10},
                  'completedAtMs': 1000,
                },
              ],
            },
          },
          {
            'checks': {'unrelated': true},
          },
        ];

        for (final payload in malformedPayloads) {
          final store = FakeProgressStore(
            clock: clock,
            json: jsonEncode(payload),
          );
          expect(
            progressHasActivity(store, course),
            isFalse,
            reason: 'Expected false for payload: $payload',
          );
        }
      });

      test('supports pure in-memory CheckProgressStore without raw checks and non-CheckProgressStore', () {
        final course = DevCourse();
        final memoryStore = _MemoryCheckOnlyProgressStore();
        expect(progressHasActivity(memoryStore, course), isFalse);

        memoryStore.saveSkillCheckInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.reading,
            testId: 'mem-read-1',
            taskIndex: 0,
            startedAtMs: 1000,
            updatedAtMs: 1500,
          ),
        );
        expect(progressHasActivity(memoryStore, course), isTrue);

        memoryStore.clearSkillCheckInProgress(CheckSkill.reading);
        expect(progressHasActivity(memoryStore, course), isFalse);

        memoryStore.saveSkillCheckResult(
          SkillCheckResult(
            skill: CheckSkill.writing,
            points: 0,
            level: CheckLevel.belowA1,
            completedAtMs: 2000,
          ),
        );
        expect(progressHasActivity(memoryStore, course), isTrue);

        final examOnlyStore = _MemoryCheckOnlyProgressStore();
        examOnlyStore.saveStageExamResult(_failedStageExam());
        expect(progressHasActivity(examOnlyStore, course), isTrue);

        final legacyStore = _LegacyOnlyProgressStore();
        expect(progressHasActivity(legacyStore, course), isFalse);
      });
    });
  });

  group('LanguagesSheet — Spanish only', () {
    testWidgets(
      'opens on LanguagesRoute dimmed with scrim, shows Spanish card, hides Add a language, no sample languages',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final esStore = FakeProgressStore(clock: clock);
        _finishPlaces(esStore, esCourse, 2);
        _seedWords(esStore, 96);
        final nav = FakeNavigator();
        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          nav: nav,
        );

        final widget = const ProfileModule().screenFor(
          const LanguagesRoute(),
          services,
        );
        expect(widget, isA<LanguagesSheet>());

        _setPhone(tester);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(
                    color: NocheColors.ground,
                    child: Center(child: Text('map-behind')),
                  ),
                  widget!,
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // Underlying screen stays behind, dimmed by NocheColors.scrim.
        expect(find.text('map-behind'), findsOneWidget);
        expect(find.byType(NocheSheetOverlay), findsOneWidget);
        final scrimBox = tester
            .widgetList<ColoredBox>(find.byType(ColoredBox))
            .where((b) => b.color == NocheColors.scrim);
        expect(scrimBox, isNotEmpty);

        // Title and Spanish radio card.
        expect(find.byKey(const Key('languages-sheet')), findsOneWidget);
        expect(find.text('Your languages'), findsOneWidget);
        expect(find.text('Spanish'), findsOneWidget);
        expect(find.text('A1 · place 3 of 10 · 96 words'), findsOneWidget);

        // Card metrics: 72 high, 1 px line border on card, 2 px text outline
        // mark painted over the active card by NocheOutlineGroup, ground fill,
        // 32 check disc.
        final cardFinder = find.byKey(const ValueKey('language-card-es'));
        expect(cardFinder, findsOneWidget);
        expect(tester.getSize(cardFinder).height, 72);

        final cardContainer = tester
            .widgetList<Container>(
              find.descendant(of: cardFinder, matching: find.byType(Container)),
            )
            .first;
        final decoration = cardContainer.decoration! as BoxDecoration;
        expect(decoration.color, NocheColors.ground);
        expect(
          decoration.border,
          Border.all(color: NocheColors.line, width: 1),
        );

        final markFinder = find.byKey(
          const ValueKey('noche_outline_group_mark'),
        );
        expect(markFinder, findsOneWidget);
        final markBox = tester.widget<DecoratedBox>(markFinder);
        final markDeco = markBox.decoration as BoxDecoration;
        expect(markDeco.border, Border.all(color: NocheColors.text, width: 2));
        expect(tester.getRect(markFinder), tester.getRect(cardFinder));

        // 32 check disc with check icon.
        final checkDisc = tester
            .widgetList<Container>(
              find.descendant(of: cardFinder, matching: find.byType(Container)),
            )
            .where((c) {
              final d = c.decoration;
              return d is BoxDecoration &&
                  d.shape == BoxShape.circle &&
                  d.color == NocheColors.text;
            })
            .single;
        expect(checkDisc.constraints?.minWidth, 32);
        expect(checkDisc.constraints?.minHeight, 32);

        // Line 1 uses NocheType.row (18/24).
        final nameText = tester.widget<Text>(find.text('Spanish'));
        expect(nameText.style?.fontSize, NocheType.row.fontSize);
        expect(nameText.style?.height, NocheType.row.height);

        // Line 2 uses NocheType.body with NocheColors.label.
        final summaryText = tester.widget<Text>(
          find.text('A1 · place 3 of 10 · 96 words'),
        );
        expect(summaryText.style?.fontSize, NocheType.body.fontSize);
        expect(summaryText.style?.color, NocheColors.label);

        // "Add a language" heading & rows hidden; never show sample languages.
        expect(find.text('ADD A LANGUAGE'), findsNothing);
        expect(find.text('Add a language'), findsNothing);
        expect(find.text('Switch'), findsNothing);
        for (final sample in const [
          'French',
          'Arabic',
          'Portuguese',
          'Italian',
        ]) {
          expect(find.text(sample), findsNothing);
        }

        // Exact foot line.
        expect(find.text(_expectedFootLine), findsOneWidget);
      },
    );

    testWidgets(
      'brand-new learner with 0 words still sees current Spanish card',
      (tester) async {
        final f = fixture(seed: 'vacio');
        await _pumpSheet(tester, services: f.services);

        expect(find.text('Spanish'), findsOneWidget);
        expect(find.text('A1 · place 1 of 10 · 0 words'), findsOneWidget);
        expect(find.text('ADD A LANGUAGE'), findsNothing);
        expect(find.text(_expectedFootLine), findsOneWidget);
      },
    );

    testWidgets(
      'displays each language store cefrLevel instead of hardcoded A1',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(
          clock: clock,
          json: jsonEncode({
            'nivel': {'a1Done': 1},
          }),
        );
        final arStore = FakeProgressStore(
          clock: clock,
          json: jsonEncode({
            'nivel': {'cefr': 'B1'},
          }),
        );
        _finishPlaces(esStore, esCourse, 2);
        _seedWords(esStore, 10);
        _seedWords(arStore, 5, prefix: 'ar');

        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );

        await _pumpSheet(tester, services: services, source: source);
        expect(find.text('A2 · place 3 of 10 · 10 words'), findsOneWidget);
        expect(find.text('B1 · place 1 of 10 · 5 words'), findsOneWidget);
      },
    );
  });

  group('LanguagesSheet — Spanish + Arabic fake course (LTR & RTL)', () {
    testWidgets(
      'shows Arabic under Add a language with native name in label colour, script font, locale, RTL direction, and plus icon; tapping adds/switches and returns to map',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(clock: clock);
        _finishPlaces(esStore, esCourse, 2);
        _seedWords(esStore, 96);

        final nav = FakeNavigator();
        final haptics = FakeHaptics();
        final services = fakeServices(
          progress: shared,
          course: esCourse,
          clock: clock,
          nav: nav,
          haptics: haptics,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );

        await _pumpSheet(tester, services: services, source: source);

        expect(find.text('Spanish'), findsOneWidget);
        expect(find.text('A1 · place 3 of 10 · 96 words'), findsOneWidget);
        expect(find.text('ADD A LANGUAGE'), findsOneWidget);

        final addRow = find.byKey(const ValueKey('add-language-ar'));
        expect(addRow, findsOneWidget);
        expect(tester.getSize(addRow).height, greaterThanOrEqualTo(56));

        expect(find.text('Arabic'), findsOneWidget);
        final nativeFinder = find.text(arabicTestLanguage.nativeName);
        expect(nativeFinder, findsOneWidget);
        final nativeText = tester.widget<Text>(nativeFinder);
        expect(nativeText.locale, const Locale('ar'));
        expect(nativeText.textDirection, TextDirection.rtl);
        expect(nativeText.style?.color, NocheColors.label);
        expect(
          nativeText.style?.fontFamily,
          NocheType.forScript(NocheType.bodyLarge, 'Arab').fontFamily,
        );

        // Plus icon present at end of row.
        final plusIcons = tester
            .widgetList<NocheIcon>(
              find.descendant(of: addRow, matching: find.byType(NocheIcon)),
            )
            .where((icon) => icon.data == NocheIcons.plus);
        expect(plusIcons, hasLength(1));

        // Tap Arabic to add & switch: updates shared setting and returns to map.
        await tester.tap(addRow);
        await tester.pump();
        expect(shared.setting(currentLanguageSettingKey), 'ar');
        expect(haptics.ticks, 1);
        expect(nav.routes, [const TabRoute(NocheTabs.map)]);
      },
    );

    testWidgets(
      'both Spanish and Arabic with progress: current first (2px border + check disc), other has 1px line border + Switch; tapping Switch changes setting and returns to map',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(clock: clock);
        _finishPlaces(esStore, esCourse, 2);
        _seedWords(esStore, 96);
        _seedWords(arStore, 12, prefix: 'ar');

        final nav = FakeNavigator();
        final haptics = FakeHaptics();
        final services = fakeServices(
          progress: shared,
          course: esCourse,
          clock: clock,
          nav: nav,
          haptics: haptics,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );

        await _pumpSheet(tester, services: services, source: source);

        final esCard = find.byKey(const ValueKey('language-card-es'));
        final arCard = find.byKey(const ValueKey('language-card-ar'));
        expect(esCard, findsOneWidget);
        expect(arCard, findsOneWidget);
        expect(find.text('ADD A LANGUAGE'), findsNothing);

        // Current (Spanish) is above Arabic.
        expect(
          tester.getTopLeft(esCard).dy,
          lessThan(tester.getTopLeft(arCard).dy),
        );
        expect(tester.getSize(esCard).height, 72);
        expect(tester.getSize(arCard).height, 72);

        // Non-current card has 1 px line border and "Switch".
        final arBox = tester
            .widgetList<Container>(
              find.descendant(of: arCard, matching: find.byType(Container)),
            )
            .first;
        final arDeco = arBox.decoration! as BoxDecoration;
        expect(arDeco.border, Border.all(color: NocheColors.line, width: 1));
        expect(
          find.descendant(of: arCard, matching: find.text('Switch')),
          findsOneWidget,
        );
        expect(find.text('A1 · place 1 of 10 · 12 words'), findsOneWidget);

        // Tap Arabic to switch: haptics fire immediately, while the outline
        // slides and switch/navigation happen after ProfileMotion.languageSwitchDelay.
        await tester.tap(arCard);
        await tester.pump();
        expect(haptics.ticks, 1);
        expect(shared.setting(currentLanguageSettingKey), isNull);
        expect(nav.routes, isEmpty);

        await tester.pump(ProfileMotion.languageSwitchDelay);
        expect(shared.setting(currentLanguageSettingKey), 'ar');
        expect(nav.routes, [const TabRoute(NocheTabs.map)]);
      },
    );

    testWidgets(
      'works in both LTR and RTL directions; directional layout mirrors cleanly and preserves native name direction',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final shared = FakeProgressStore(clock: clock);
        shared.setSetting(currentLanguageSettingKey, 'ar');
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(clock: clock);
        _seedWords(arStore, 24, prefix: 'ar');

        final services = fakeServices(
          progress: shared,
          course: arCourse,
          clock: clock,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );

        // LTR: title on the left, check disc on the right.
        await _pumpSheet(
          tester,
          services: services,
          source: source,
          textDirection: TextDirection.ltr,
        );
        expect(tester.takeException(), isNull);
        final ltrNameX = tester.getTopLeft(find.text('Arabic')).dx;
        final ltrCheckX = tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(const ValueKey('language-card-ar')),
                matching: find.byType(NocheIcon),
              ),
            )
            .dx;
        expect(ltrNameX, lessThan(ltrCheckX));

        // Spanish is addable and preserves LTR native name + locale 'es'.
        final esNativeLtr = tester.widget<Text>(
          find.text(Language.spanish.nativeName),
        );
        expect(esNativeLtr.locale, const Locale('es'));
        expect(esNativeLtr.textDirection, TextDirection.ltr);

        // RTL: mirrors so check disc sits to the left of the text.
        await _pumpSheet(
          tester,
          services: services,
          source: source,
          textDirection: TextDirection.rtl,
        );
        expect(tester.takeException(), isNull);
        final rtlNameX = tester.getTopLeft(find.text('Arabic')).dx;
        final rtlCheckX = tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(const ValueKey('language-card-ar')),
                matching: find.byType(NocheIcon),
              ),
            )
            .dx;
        expect(rtlCheckX, lessThan(rtlNameX));

        // Spanish native name still declares LTR + locale 'es' even in RTL sheet.
        final esNativeRtl = tester.widget<Text>(
          find.text(Language.spanish.nativeName),
        );
        expect(esNativeRtl.locale, const Locale('es'));
        expect(esNativeRtl.textDirection, TextDirection.ltr);
      },
    );

    testWidgets(
      'close button, scrim tap, and tapping already-current card close via nav.back without changing language',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(clock: clock);
        _seedWords(esStore, 10);

        final nav = FakeNavigator();
        final services = fakeServices(
          progress: shared,
          course: esCourse,
          clock: clock,
          nav: nav,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );

        await _pumpSheet(tester, services: services, source: source);

        // Close button (X).
        final closeButton = find.bySemanticsLabel('Close');
        expect(closeButton, findsOneWidget);
        expect(tester.getSize(closeButton).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(closeButton).height, greaterThanOrEqualTo(48));
        await tester.tap(closeButton);
        await tester.pump();
        expect(nav.backs, 1);
        expect(nav.routes, isEmpty);
        expect(shared.setting(currentLanguageSettingKey), isNull);

        // Scrim tap above the sheet.
        await tester.tapAt(const Offset(195, 40));
        await tester.pump();
        expect(nav.backs, 2);
        expect(nav.routes, isEmpty);

        // Tapping already-current language card closes without changing setting.
        await tester.tap(find.byKey(const ValueKey('language-card-es')));
        await tester.pump();
        expect(nav.backs, 3);
        expect(nav.routes, isEmpty);
        expect(shared.setting(currentLanguageSettingKey), isNull);
      },
    );

    testWidgets('rebuilds live when source.changes emits', (tester) async {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      final shared = FakeProgressStore(clock: clock);
      final esStore = FakeProgressStore(clock: clock);
      final arStore = FakeProgressStore(clock: clock);
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);

      final services = fakeServices(
        progress: shared,
        course: esCourse,
        clock: clock,
      );
      final source = CatalogLanguagesSource(
        courses: [esCourse, arCourse],
        storeFor: (l) => l.code == 'ar' ? arStore : esStore,
        sharedStore: shared,
        changes: changes.stream,
      );

      await _pumpSheet(tester, services: services, source: source);
      expect(find.byKey(const ValueKey('add-language-ar')), findsOneWidget);

      _seedWords(arStore, 3, prefix: 'ar');
      changes.add(null);
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('add-language-ar')), findsNothing);
      expect(find.byKey(const ValueKey('language-card-ar')), findsOneWidget);
      expect(find.text('A1 · place 1 of 10 · 3 words'), findsOneWidget);
    });

    testWidgets(
      'ServicesLanguagesSource live-updates mounted LanguagesSheet when townEngine emits a snapshot without progress store mutation',
      (tester) async {
        final townPack = _buildSpanishTownPack();
        final townEngine = _buildSpanishTownEngine();
        addTearDown(townEngine.dispose);

        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final esStore = FakeProgressStore(clock: clock);
        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          townPack: townPack,
          townEngine: townEngine,
        );

        await _pumpSheet(tester, services: services);
        expect(
          find.text('A1 · place 1 of 14 · Casa de la Familia'),
          findsOneWidget,
        );

        townEngine.emitSnapshot(
          TownSnapshot(
            currentBuildingId: 'grocery_store',
            currentRoomId: 'grocery_store_room',
            timeBlock: TownTimeBlock.midday,
            townDay: 1,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {'family_house', 'grocery_store'},
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('A1 · place 2 of 14 · El colmado'), findsOneWidget);

        // Dispose sheet cleanly and verify emitting after dispose causes no error.
        await tester.pumpWidget(const SizedBox.shrink());
        townEngine.emitSnapshot(
          TownSnapshot(
            currentBuildingId: 'town_square',
            currentRoomId: 'town_square_room',
            timeBlock: TownTimeBlock.evening,
            townDay: 1,
            money: 20,
            appearance: FakeTownPack.defaultPlayerAppearance,
            unlockedBuildingIds: const {
              'family_house',
              'grocery_store',
              'town_square',
            },
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'collection path shows check-only Arabic under Your languages and updates live when last checkpoint is cleared',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        arStore.saveSkillCheckInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.reading,
            testId: 'ar-read-1',
            taskIndex: 0,
            startedAtMs: 1000,
            updatedAtMs: 2000,
          ),
        );
        final collection = _TestProgressStoreCollection(
          stores: {'es': esStore, 'ar': arStore},
          currentLanguageCode: 'es',
        );
        addTearDown(collection.dispose);

        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
        );

        await _pumpSheet(tester, services: services);
        expect(find.byKey(const ValueKey('language-card-es')), findsOneWidget);
        expect(find.byKey(const ValueKey('language-card-ar')), findsOneWidget);
        expect(find.text('ADD A LANGUAGE'), findsNothing);

        arStore.clearSkillCheckInProgress(CheckSkill.reading);
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const ValueKey('language-card-ar')), findsNothing);
        expect(find.byKey(const ValueKey('add-language-ar')), findsOneWidget);
      },
    );

    testWidgets(
      'fallback path shows Arabic with only a failed stage exam under Your languages and hides Add a language',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        final exam = _failedStageExam();
        expect(exam.passed, isFalse);
        arStore.saveStageExamResult(exam);

        final services = fakeServices(
          progress: shared,
          course: esCourse,
          clock: clock,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
        );

        await _pumpSheet(tester, services: services, source: source);
        expect(find.byKey(const ValueKey('language-card-ar')), findsOneWidget);
        expect(find.byKey(const ValueKey('add-language-ar')), findsNothing);
        expect(find.text('ADD A LANGUAGE'), findsNothing);
      },
    );

    testWidgets(
      'fallback path shows Arabic with resumable checkpoint under Your languages and moves it back to Add a language when cleared',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        arStore.saveSkillCheckInProgress(
          SkillCheckInProgress(
            skill: CheckSkill.reading,
            testId: 'ar-read-1',
            taskIndex: 0,
            startedAtMs: 1000,
            updatedAtMs: 2000,
          ),
        );

        final services = fakeServices(
          progress: shared,
          course: esCourse,
          clock: clock,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse],
          storeFor: (l) => l.code == 'ar' ? arStore : esStore,
          sharedStore: shared,
          changes: arStore.changes,
        );

        await _pumpSheet(tester, services: services, source: source);
        expect(find.byKey(const ValueKey('language-card-ar')), findsOneWidget);
        expect(find.byKey(const ValueKey('add-language-ar')), findsNothing);

        arStore.clearSkillCheckInProgress(CheckSkill.reading);
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const ValueKey('language-card-ar')), findsNothing);
        expect(find.byKey(const ValueKey('add-language-ar')), findsOneWidget);
      },
    );

    testWidgets(
      'renders without overflow across phone widths at 2.0x text scaling with started and addable languages',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final frLanguage = Language(
          code: 'fr',
          englishName: 'French',
          nativeName: 'Français',
          recognitionLocale: 'fr-FR',
          direction: LanguageDirection.ltr,
          script: 'Latn',
          partnerName: 'Camille',
          callAgentId: 'agent_fr',
          micWords: Language.spanish.micWords,
          tabNames: Language.spanish.tabNames,
        );
        final frCourse = _TenPlaceCourse(language: frLanguage);

        final shared = FakeProgressStore(clock: clock);
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(clock: clock);
        final frStore = FakeProgressStore(clock: clock, language: frLanguage);
        _finishPlaces(esStore, esCourse, 2);
        _seedWords(esStore, 96);
        _seedWords(arStore, 12, prefix: 'ar');

        final services = fakeServices(
          progress: shared,
          course: esCourse,
          clock: clock,
        );
        final source = CatalogLanguagesSource(
          courses: [esCourse, arCourse, frCourse],
          storeFor: (l) => switch (l.code) {
            'ar' => arStore,
            'fr' => frStore,
            _ => esStore,
          },
          sharedStore: shared,
        );

        for (final size in const [
          Size(320, 844),
          Size(390, 844),
          Size(412, 915),
        ]) {
          await _pumpSheet(
            tester,
            services: services,
            source: source,
            size: size,
            textScaler: const TextScaler.linear(2.0),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'LanguagesSheet overflowed at $size with 2.0x text scale',
          );
          expect(
            find.byKey(const ValueKey('language-card-es')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('language-card-ar')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('add-language-fr')), findsOneWidget);

          final summaryText = tester.widget<Text>(
            find.text('A1 · place 3 of 10 · 96 words'),
          );
          expect(summaryText.style?.fontSize, NocheType.body.fontSize);
          expect(summaryText.style?.color, NocheColors.label);
        }
      },
    );
  });

  group('LanguagesSheet — N8.16 motion', () {
    Future<
      ({
        FakeProgressStore shared,
        FakeNavigator nav,
        FakeHaptics haptics,
        Services services,
        LanguagesSource source,
      })
    >
    buildTwoLanguageFixture({String activeCode = 'es'}) async {
      final clock = FakeClock(referenceNowMs);
      final esCourse = DevCourse();
      final arCourse = _TenPlaceCourse(
        language: arabicTestLanguage,
        fetch: arabicSampleFile,
      );
      await arCourse.load();
      final shared = FakeProgressStore(clock: clock);
      if (activeCode != 'es') {
        shared.setSetting(currentLanguageSettingKey, activeCode);
      }
      final esStore = FakeProgressStore(clock: clock);
      final arStore = FakeProgressStore(clock: clock);
      _finishPlaces(esStore, esCourse, 2);
      _seedWords(esStore, 96);
      _seedWords(arStore, 12, prefix: 'ar');

      final nav = FakeNavigator();
      final haptics = FakeHaptics();
      final services = fakeServices(
        progress: shared,
        course: activeCode == 'ar' ? arCourse : esCourse,
        clock: clock,
        nav: nav,
        haptics: haptics,
      );
      final source = CatalogLanguagesSource(
        courses: [esCourse, arCourse],
        storeFor: (l) => l.code == 'ar' ? arStore : esStore,
        sharedStore: shared,
      );
      return (
        shared: shared,
        nav: nav,
        haptics: haptics,
        services: services,
        source: source,
      );
    }

    testWidgets(
      'sliding outline travels on move/travel, tick and Switch crossfade in quick, close is locked during switch, and course switches at 420 ms',
      (tester) async {
        final f = await buildTwoLanguageFixture();
        await _pumpSheet(tester, services: f.services, source: f.source);

        final esCard = find.byKey(const ValueKey('language-card-es'));
        final arCard = find.byKey(const ValueKey('language-card-ar'));
        final markFinder = find.byKey(
          const ValueKey('noche_outline_group_mark'),
        );
        final esRect = tester.getRect(esCard);
        final arRect = tester.getRect(arCard);

        expect(tester.getRect(markFinder), esRect);

        // Tap Arabic: switch begins; outline starts at Spanish rect.
        await tester.tap(arCard);
        await tester.pump();
        expect(tester.getRect(markFinder).top, closeTo(esRect.top, 0.1));
        expect(f.haptics.ticks, 1);
        expect(f.shared.setting(currentLanguageSettingKey), isNull);
        expect(f.nav.routes, isEmpty);

        // Close button and scrim taps are ignored while switching.
        await tester.tap(find.bySemanticsLabel('Close'));
        await tester.tapAt(const Offset(195, 40));
        await tester.pump();
        expect(f.nav.backs, 0);
        expect(f.haptics.ticks, 1);

        // Midpoint of quick (70 ms): tick and Switch are mid-crossfade on both rows.
        final halfQuick = NocheMotion.quick ~/ 2;
        await tester.pump(halfQuick);
        final arCheckMid = tester
            .widget<Opacity>(find.byKey(const ValueKey('language-check-ar')))
            .opacity;
        final arSwitchMid = tester
            .widget<Opacity>(find.byKey(const ValueKey('language-switch-ar')))
            .opacity;
        final esCheckMid = tester
            .widget<Opacity>(find.byKey(const ValueKey('language-check-es')))
            .opacity;
        final esSwitchMid = tester
            .widget<Opacity>(find.byKey(const ValueKey('language-switch-es')))
            .opacity;
        expect(arCheckMid, greaterThan(0.0));
        expect(arCheckMid, lessThan(1.0));
        expect(arSwitchMid, greaterThan(0.0));
        expect(arSwitchMid, lessThan(1.0));
        expect(esCheckMid, greaterThan(0.0));
        expect(esCheckMid, lessThan(1.0));
        expect(esSwitchMid, greaterThan(0.0));
        expect(esSwitchMid, lessThan(1.0));

        // Midpoint of move (110 ms): outline mark sits on travel(0.5) between cards.
        final halfMove = NocheMotion.move ~/ 2;
        await tester.pump(halfMove - halfQuick);
        final expectedMidTop =
            esRect.top +
            (arRect.top - esRect.top) * NocheMotion.travel.transform(0.5);
        expect(tester.getRect(markFinder).top, closeTo(expectedMidTop, 0.5));
        expect(f.shared.setting(currentLanguageSettingKey), isNull);
        expect(f.nav.routes, isEmpty);

        // End of move (220 ms): outline reaches Arabic card, check/Switch swap is
        // complete, but switch and close have NOT fired yet (< 420 ms).
        await tester.pump(NocheMotion.move - halfMove);
        expect(tester.getRect(markFinder).top, closeTo(arRect.top, 0.1));
        expect(
          tester
              .widget<Opacity>(find.byKey(const ValueKey('language-check-ar')))
              .opacity,
          1.0,
        );
        expect(find.byKey(const ValueKey('language-switch-ar')), findsNothing);
        expect(
          tester
              .widget<Opacity>(find.byKey(const ValueKey('language-switch-es')))
              .opacity,
          1.0,
        );
        expect(find.byKey(const ValueKey('language-check-es')), findsNothing);
        expect(f.shared.setting(currentLanguageSettingKey), isNull);
        expect(f.nav.routes, isEmpty);

        // Still not fired 1 ms before 420 ms.
        await tester.pump(
          ProfileMotion.languageSwitchDelay -
              NocheMotion.move -
              const Duration(milliseconds: 1),
        );
        expect(f.shared.setting(currentLanguageSettingKey), isNull);
        expect(f.nav.routes, isEmpty);

        // At 420 ms total: course switches and navigates to map.
        await tester.pump(const Duration(milliseconds: 1));
        expect(f.shared.setting(currentLanguageSettingKey), 'ar');
        expect(f.nav.routes, [const TabRoute(NocheTabs.map)]);
      },
    );

    testWidgets(
      'under reduced motion, outline snaps immediately to target and fades in quick without scaling check disc, switching at 420 ms',
      (tester) async {
        final f = await buildTwoLanguageFixture();
        await _pumpSheet(
          tester,
          services: f.services,
          source: f.source,
          disableAnimations: true,
        );

        final arCard = find.byKey(const ValueKey('language-card-ar'));
        final markFinder = find.byKey(
          const ValueKey('noche_outline_group_mark'),
        );
        final arRect = tester.getRect(arCard);

        await tester.tap(arCard);
        await tester.pump();

        // Mark snaps immediately to Arabic rect (never at an intermediate y).
        expect(tester.getRect(markFinder), arRect);
        final markOpacityAtStart = tester
            .widget<Opacity>(
              find
                  .ancestor(of: markFinder, matching: find.byType(Opacity))
                  .first,
            )
            .opacity;
        expect(markOpacityAtStart, 0.0);

        // Midpoint of quick: mark stays at arRect and fades in; check disc never scales.
        final halfQuick = NocheMotion.quick ~/ 2;
        await tester.pump(halfQuick);
        expect(tester.getRect(markFinder), arRect);
        final markOpacityMid = tester
            .widget<Opacity>(
              find
                  .ancestor(of: markFinder, matching: find.byType(Opacity))
                  .first,
            )
            .opacity;
        expect(markOpacityMid, closeTo(NocheMotion.enter.transform(0.5), 0.05));
        final checkTransform = tester.widget<Transform>(
          find.descendant(
            of: find.byKey(const ValueKey('language-check-ar')),
            matching: find.byType(Transform),
          ),
        );
        expect(checkTransform.transform.storage[0], 1.0);
        expect(checkTransform.transform.storage[5], 1.0);

        // End of quick: mark fully opaque.
        await tester.pump(NocheMotion.quick - halfQuick);
        final markOpacityEnd = tester
            .widget<Opacity>(
              find
                  .ancestor(of: markFinder, matching: find.byType(Opacity))
                  .first,
            )
            .opacity;
        expect(markOpacityEnd, 1.0);
        expect(f.shared.setting(currentLanguageSettingKey), isNull);

        // At 420 ms total: course switches and navigates to map.
        await tester.pump(
          ProfileMotion.languageSwitchDelay - NocheMotion.quick,
        );
        expect(f.shared.setting(currentLanguageSettingKey), 'ar');
        expect(f.nav.routes, [const TabRoute(NocheTabs.map)]);
      },
    );

    testWidgets(
      'in Arabic RTL course, outline slides cleanly from Arabic to Spanish, summaries stay LTR via NocheLtr, and switch fires at 420 ms',
      (tester) async {
        final f = await buildTwoLanguageFixture(activeCode: 'ar');
        await _pumpSheet(
          tester,
          services: f.services,
          source: f.source,
          textDirection: TextDirection.rtl,
        );

        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('languages-sheet'))),
          ),
          TextDirection.rtl,
        );
        for (final summary in const [
          'A1 · place 1 of 10 · 12 words',
          'A1 · place 3 of 10 · 96 words',
        ]) {
          expect(
            Directionality.of(tester.element(find.text(summary))),
            TextDirection.ltr,
            reason: '$summary should stay LTR via NocheLtr in RTL',
          );
        }

        final arCard = find.byKey(const ValueKey('language-card-ar'));
        final esCard = find.byKey(const ValueKey('language-card-es'));
        final markFinder = find.byKey(
          const ValueKey('noche_outline_group_mark'),
        );
        final arRect = tester.getRect(arCard);
        final esRect = tester.getRect(esCard);
        expect(tester.getRect(markFinder), arRect);

        await tester.tap(esCard);
        await tester.pump();
        expect(tester.getRect(markFinder).top, closeTo(arRect.top, 0.1));

        final halfMove = NocheMotion.move ~/ 2;
        await tester.pump(halfMove);
        final expectedMidTop =
            arRect.top +
            (esRect.top - arRect.top) * NocheMotion.travel.transform(0.5);
        expect(tester.getRect(markFinder).top, closeTo(expectedMidTop, 0.5));

        await tester.pump(NocheMotion.move - halfMove);
        expect(tester.getRect(markFinder).top, closeTo(esRect.top, 0.1));
        expect(f.shared.setting(currentLanguageSettingKey), 'ar');
        expect(f.nav.routes, isEmpty);

        await tester.pump(ProfileMotion.languageSwitchDelay - NocheMotion.move);
        expect(f.shared.setting(currentLanguageSettingKey), 'es');
        expect(f.nav.routes, [const TabRoute(NocheTabs.map)]);
      },
    );

    testWidgets(
      'pending language switch survives same-language Services rebuild carrying TownPack/TownEngine and completes at 420 ms',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        _seedWords(esStore, 24);
        _seedWords(arStore, 12, prefix: 'ar');

        final collection = _TestProgressStoreCollection(
          stores: {'es': esStore, 'ar': arStore},
          currentLanguageCode: 'es',
        );
        addTearDown(collection.dispose);
        final nav = FakeNavigator();
        final haptics = FakeHaptics();

        final initialServices = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          nav: nav,
          haptics: haptics,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
        );

        await _pumpSheet(tester, services: initialServices);
        expect(find.text('A1 · place 1 of 10 · 24 words'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('language-card-ar')));
        await tester.pump();
        expect(haptics.ticks, 1);
        expect(collection.currentLanguageCode, 'es');
        expect(nav.routes, isEmpty);

        const elapsed = Duration(milliseconds: 150);
        await tester.pump(elapsed);

        final townPack = _buildSpanishTownPack();
        final townEngine = _buildSpanishTownEngine();
        addTearDown(townEngine.dispose);
        final refreshedServices = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          nav: nav,
          haptics: haptics,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
          townPack: townPack,
          townEngine: townEngine,
        );

        await _pumpSheet(tester, services: refreshedServices);
        expect(
          find.text('A1 · place 1 of 14 · Casa de la Familia'),
          findsOneWidget,
        );
        expect(collection.currentLanguageCode, 'es');
        expect(nav.routes, isEmpty);

        final remaining = ProfileMotion.languageSwitchDelay - elapsed;
        await tester.pump(remaining - const Duration(milliseconds: 1));
        expect(collection.currentLanguageCode, 'es');
        expect(nav.routes, isEmpty);

        await tester.pump(const Duration(milliseconds: 1));
        expect(collection.currentLanguageCode, 'ar');
        expect(nav.routes, [const TabRoute(NocheTabs.map)]);
      },
    );

    testWidgets(
      'pending language switch is cancelled when course language changes mid-flight',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        _seedWords(esStore, 24);
        _seedWords(arStore, 12, prefix: 'ar');

        final collection = _TestProgressStoreCollection(
          stores: {'es': esStore, 'ar': arStore},
          currentLanguageCode: 'es',
        );
        addTearDown(collection.dispose);
        final nav = FakeNavigator();

        final initialServices = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          nav: nav,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
        );

        await _pumpSheet(tester, services: initialServices);
        await tester.tap(find.byKey(const ValueKey('language-card-ar')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        final changedCourseServices = fakeServices(
          progress: esStore,
          course: arCourse,
          clock: clock,
          nav: nav,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
        );
        await _pumpSheet(tester, services: changedCourseServices);

        await tester.pump(ProfileMotion.languageSwitchDelay);
        expect(collection.currentLanguageCode, 'es');
        expect(nav.routes, isEmpty);
      },
    );

    testWidgets(
      'pending language switch is cancelled when progressStores.currentLanguageCode mutates mid-flight',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        _seedWords(esStore, 24);
        _seedWords(arStore, 12, prefix: 'ar');

        final collection = _TestProgressStoreCollection(
          stores: {'es': esStore, 'ar': arStore},
          currentLanguageCode: 'es',
        );
        addTearDown(collection.dispose);
        final nav = FakeNavigator();

        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          nav: nav,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
        );

        await _pumpSheet(tester, services: services);
        await tester.tap(find.byKey(const ValueKey('language-card-ar')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        collection.currentLanguageCode = 'fr';
        await _pumpSheet(tester, services: services);

        await tester.pump(ProfileMotion.languageSwitchDelay);
        expect(collection.currentLanguageCode, 'fr');
        expect(nav.routes, isEmpty);
      },
    );

    testWidgets(
      'pending language switch is cancelled when progress or progressStores instance changes mid-flight',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();

        Future<void> verifyCancelOnChange({
          required bool swapCollection,
        }) async {
          final esStore = FakeProgressStore(clock: clock);
          final arStore = FakeProgressStore(
            clock: clock,
            language: arabicTestLanguage,
          );
          _seedWords(esStore, 24);
          _seedWords(arStore, 12, prefix: 'ar');

          final collection = _TestProgressStoreCollection(
            stores: {'es': esStore, 'ar': arStore},
            currentLanguageCode: 'es',
          );
          addTearDown(collection.dispose);
          final nav = FakeNavigator();

          await _pumpSheet(
            tester,
            services: fakeServices(
              progress: esStore,
              course: esCourse,
              clock: clock,
              nav: nav,
              progressStores: collection,
              availableCourses: [esCourse, arCourse],
            ),
          );
          await tester.tap(find.byKey(const ValueKey('language-card-ar')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));

          final replacementStore = FakeProgressStore(clock: clock);
          final replacementCollection = _TestProgressStoreCollection(
            stores: {'es': esStore, 'ar': arStore},
            currentLanguageCode: 'es',
          );
          addTearDown(replacementCollection.dispose);

          await _pumpSheet(
            tester,
            services: fakeServices(
              progress: swapCollection ? esStore : replacementStore,
              course: esCourse,
              clock: clock,
              nav: nav,
              progressStores: swapCollection
                  ? replacementCollection
                  : collection,
              availableCourses: [esCourse, arCourse],
            ),
          );

          await tester.pump(ProfileMotion.languageSwitchDelay);
          expect(collection.currentLanguageCode, 'es');
          expect(replacementCollection.currentLanguageCode, 'es');
          expect(nav.routes, isEmpty);
        }

        await verifyCancelOnChange(swapCollection: false);
        await verifyCancelOnChange(swapCollection: true);
      },
    );

    testWidgets(
      'active card shows Town building name and semantics while non-active started language keeps word-count summary',
      (tester) async {
        final clock = FakeClock(referenceNowMs);
        final esCourse = DevCourse();
        final arCourse = _TenPlaceCourse(
          language: arabicTestLanguage,
          fetch: arabicSampleFile,
        );
        await arCourse.load();
        final esStore = FakeProgressStore(clock: clock);
        final arStore = FakeProgressStore(
          clock: clock,
          language: arabicTestLanguage,
        );
        _seedWords(esStore, 24);
        _seedWords(arStore, 12, prefix: 'ar');

        final collection = _TestProgressStoreCollection(
          stores: {'es': esStore, 'ar': arStore},
          currentLanguageCode: 'es',
        );
        addTearDown(collection.dispose);

        final townPack = _buildSpanishTownPack();
        final townEngine = _buildSpanishTownEngine();
        addTearDown(townEngine.dispose);

        final services = fakeServices(
          progress: esStore,
          course: esCourse,
          clock: clock,
          progressStores: collection,
          availableCourses: [esCourse, arCourse],
          townPack: townPack,
          townEngine: townEngine,
        );

        await _pumpSheet(tester, services: services);
        expect(
          find.text('A1 · place 1 of 14 · Casa de la Familia'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Spanish, A1 · place 1 of 14 · Casa de la Familia, current language',
          ),
          findsOneWidget,
        );
        expect(find.text('A1 · place 1 of 10 · 12 words'), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            'Arabic, A1 · place 1 of 10 · 12 words, Switch',
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('LanguageChip', () {
    testWidgets(
      '48-high pill shows English name, optional level, chevronDown, opens LanguagesRoute, works LTR & RTL',
      (tester) async {
        final nav = FakeNavigator();
        for (final dir in const [TextDirection.ltr, TextDirection.rtl]) {
          nav.routes.clear();
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Directionality(
                textDirection: dir,
                child: Scaffold(
                  backgroundColor: NocheColors.ground,
                  body: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LanguageChip(
                        key: const Key('chip-map'),
                        language: Language.spanish,
                        level: 'A1',
                        onPressed: () => nav.go(const LanguagesRoute()),
                      ),
                      LanguageChip(
                        key: const Key('chip-me'),
                        language: arabicTestLanguage,
                        onPanel: true,
                        onPressed: () => nav.go(const LanguagesRoute()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final mapChip = find.byKey(const Key('chip-map'));
          final meChip = find.byKey(const Key('chip-me'));
          expect(tester.getSize(mapChip).height, NocheSize.touch);
          expect(tester.getSize(meChip).height, NocheSize.touch);
          expect(find.text('Spanish'), findsOneWidget);
          expect(find.text('A1'), findsOneWidget);
          expect(find.text('Arabic'), findsOneWidget);

          final mapBox = tester.widget<Container>(
            find.descendant(of: mapChip, matching: find.byType(Container)),
          );
          expect(
            (mapBox.decoration! as BoxDecoration).color,
            NocheColors.panel,
          );
          final meBox = tester.widget<Container>(
            find.descendant(of: meChip, matching: find.byType(Container)),
          );
          expect(
            (meBox.decoration! as BoxDecoration).color,
            NocheColors.ground,
          );

          await tester.tap(mapChip);
          await tester.pump();
          expect(nav.routes, [const LanguagesRoute()]);
        }
      },
    );
  });

  if (Platform.environment['COQUI_CAPTURE_SHOTS'] == '1') {
    testWidgets('capture N2.10 Part 1.6 screenshots', (tester) async {
      for (final entry in nocheFontFiles.entries) {
        for (final prefix in ['', 'packages/coqui_ui/']) {
          final loader = FontLoader('$prefix${entry.key}');
          for (final path in entry.value.values) {
            loader.addFont(
              Future.value(
                ByteData.sublistView(
                  File('../../core/coqui_ui/$path').readAsBytesSync(),
                ),
              ),
            );
          }
          await loader.load();
        }
      }

      final dir = Directory('test/screenshots')..createSync(recursive: true);

      for (final screen in [
        (tag: '390x844', size: const Size(390, 844), dpr: 3.0),
        (tag: '412x915', size: const Size(412, 915), dpr: 2.625),
      ]) {
        for (final variant in const [
          'es_only',
          'es_ar_add_ltr',
          'es_ar_both_ltr',
          'ar_es_rtl',
        ]) {
          final clock = FakeClock(referenceNowMs);
          final esCourse = DevCourse();
          final arCourse = _TenPlaceCourse(
            language: arabicTestLanguage,
            fetch: arabicSampleFile,
          );
          await arCourse.load();
          final shared = FakeProgressStore(clock: clock);
          final esStore = FakeProgressStore(clock: clock);
          final arStore = FakeProgressStore(clock: clock);
          _finishPlaces(esStore, esCourse, 2);
          _seedWords(esStore, 96);

          final bool isRtl = variant == 'ar_es_rtl';
          final List<CourseCatalog> courses;
          if (variant == 'es_only') {
            courses = [esCourse];
          } else {
            courses = [esCourse, arCourse];
          }
          if (variant == 'es_ar_both_ltr' || variant == 'ar_es_rtl') {
            _seedWords(arStore, 12, prefix: 'ar');
          }
          if (isRtl) {
            shared.setSetting(currentLanguageSettingKey, 'ar');
          }

          final activeCourse = isRtl ? arCourse : esCourse;
          final services = fakeServices(
            progress: shared,
            course: activeCourse,
            clock: clock,
          );
          final source = CatalogLanguagesSource(
            courses: courses,
            storeFor: (l) => l.code == 'ar' ? arStore : esStore,
            sharedStore: shared,
          );

          final boundaryKey = GlobalKey();
          await _pumpSheet(
            tester,
            services: services,
            source: source,
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            size: screen.size,
            dpr: screen.dpr,
            backdrop: ColoredBox(
              color: NocheColors.ground,
              child: SafeArea(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.all(16),
                    child: LanguageChip(
                      language: activeCourse.language,
                      level: defaultLanguageLevel,
                      onPressed: () {},
                    ),
                  ),
                ),
              ),
            ),
            boundaryKey: boundaryKey,
          );

          final bytes = await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: screen.dpr);
            final byteData = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            return byteData!.buffer.asUint8List();
          });
          File('${dir.path}/languages_${variant}_${screen.tag}.png')
              .writeAsBytesSync(bytes!);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    });
  }
}
