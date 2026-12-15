/// Data model and local adapters for the "Your languages" sheet (N2.10).
///
/// [ServicesLanguagesSource] uses [Services.progressStores] and
/// [Services.availableCourses] when provided, falling back to the single active
/// [Services.course]/[Services.progress] pair. [languageEntryFrom] and
/// [CatalogLanguagesSource] use [ProgressStoreCollection.hasProgress] when
/// provided, falling back to [progressHasActivity].
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/src/js.dart';
import 'package:feature_profile/src/texts.dart';
import 'package:feature_profile/src/town_place_progress.dart';

/// Shared setting key holding the active language code, matching
/// `coqui.shared.v1`'s `'idioma'` field in `coqui_progress`.
const String currentLanguageSettingKey = 'idioma';

/// Default CEFR level label until `coqui_contracts` exposes course/progress
/// level metadata
/// (`coqui/requests/101-feature-map-needs-coqui-contracts-story-scene-and-level.md`).
const String defaultLanguageLevel = 'A1';

final RegExp _whitespace = RegExp(r'\s');

bool _isValidLanguageCode(String code) =>
    code.isNotEmpty && !code.contains('.') && !_whitespace.hasMatch(code);

Map<dynamic, dynamic>? _checkSubMap(Object? checks, String key) {
  final value = checks is Map ? checks[key] : null;
  return value is Map ? value : null;
}

Iterable<Object?> _stageExamEntries(Object? checks) {
  final value = checks is Map ? checks['stageExams'] : null;
  return value is List ? value : const [];
}

T? _decodeCheck<T>(Object? raw, T Function(Map<String, dynamic>) fromJson) {
  if (raw is! Map) return null;
  try {
    return fromJson(Map<String, dynamic>.from(raw));
  } catch (_) {
    return null;
  }
}

T? _decodeCheckForSkill<T>(
  CheckSkill skill,
  Object? raw,
  T Function(Map<String, dynamic>) fromJson,
  CheckSkill Function(T) skillOf,
) {
  final decoded = _decodeCheck(raw, fromJson);
  return decoded != null && skillOf(decoded) == skill ? decoded : null;
}

bool _rawHasSavedChecks(Object? checks) {
  final skills = _checkSubMap(checks, 'skills');
  final inProgress = _checkSubMap(checks, 'inProgress');
  for (final skill in CheckSkill.values) {
    final result = skills?[skill.name];
    if (result is Map &&
        result['points'] is num &&
        result['completedAtMs'] is num &&
        _decodeCheckForSkill(
              skill,
              result,
              SkillCheckResult.fromJson,
              (r) => r.skill,
            ) !=
            null) {
      return true;
    }

    final checkpoint = inProgress?[skill.name];
    if (checkpoint is Map &&
        checkpoint['taskIndex'] is num &&
        checkpoint['startedAtMs'] is num &&
        checkpoint['updatedAtMs'] is num) {
      final decoded = _decodeCheckForSkill(
        skill,
        checkpoint,
        SkillCheckInProgress.fromJson,
        (r) => r.skill,
      );
      if (decoded != null && decoded.testId.trim().isNotEmpty) return true;
    }
  }

  return _stageExamEntries(checks).any(
    (entry) =>
        entry is Map &&
        entry['completedAtMs'] is num &&
        CheckSkill.values.every((skill) {
          final paper = entry[skill.name];
          return paper is Map && paper['points'] is num;
        }) &&
        _decodeCheck(entry, StageExamResult.fromJson) != null,
  );
}

bool _progressHasSavedChecks(ProgressStore progress) {
  final raw = progress.raw;
  if (raw.containsKey('checks')) {
    return _rawHasSavedChecks(raw['checks']);
  }
  if (progress is! CheckProgressStore) return false;
  if (progress.skillCheckResults.isNotEmpty) return true;
  for (final skill in CheckSkill.values) {
    final checkpoint = progress.skillCheckInProgress(skill);
    if (checkpoint != null &&
        checkpoint.skill == skill &&
        checkpoint.testId.trim().isNotEmpty) {
      return true;
    }
  }
  return progress.stageExamResults.isNotEmpty;
}

/// Whether [word] has progressed past initial exposure (`etapa > 0` on any
/// skill), matching `Palabras` (`feature_words/lib/src/words_view.dart`) and
/// `Biblioteca` (`feature_library/lib/src/book_coverage.dart`).
///
/// Excludes unverified `markMet` records whose skills are all still at
/// `etapa == 0` until a delayed check passes (advancing `etapa` from `0` to
/// `2`), while still counting `etapa >= 1` words from classic stories
/// (`heard`) and learner-added words (`addAddedWord`).
bool isCountedWord(WordRecord word) =>
    word.ear.etapa > 0 || word.mouth.etapa > 0 || (word.read?.etapa ?? 0) > 0;

/// Whether [progress] has at least one recorded word, story, or valid saved
/// check record (completed level-check results, resumable checkpoints, and
/// completed/failed stage exams), matching `ProgressStores.hasProgress` in
/// `coqui_progress`.
bool progressHasActivity(ProgressStore progress, CourseCatalog course) {
  if (progress.words.isNotEmpty) return true;
  final rawStories = progress.raw['cuentos'];
  if (rawStories is Map && rawStories.values.any(jsTruthy)) return true;
  for (final place in course.places) {
    if (place.stories.any(progress.played)) return true;
  }
  if (_progressHasSavedChecks(progress)) return true;
  return false;
}

/// Index of the learner's current place in [places] (`app.html: aqui`): the
/// first place with stories that are not all played, or index 0 when all are
/// played or none have stories.
int currentPlaceIndex(ProgressStore progress, List<Place> places) => math.max(
  0,
  places.indexWhere(
    (place) =>
        place.stories.isNotEmpty && !place.stories.every(progress.played),
  ),
);

/// Snapshot of one language's status for the "Your languages" sheet.
class LanguageEntry {
  const LanguageEntry({
    required this.language,
    required this.hasProgress,
    required this.wordCount,
    required this.placeNumber,
    required this.placeTotal,
    this.level = defaultLanguageLevel,
    this.currentPlaceName,
  });

  final Language language;
  final bool hasProgress;
  final int wordCount;
  final int placeNumber;
  final int placeTotal;
  final String level;
  final String? currentPlaceName;

  /// Line 2 of a language radio card:
  /// `"<level> · place <N> of <M> · <currentPlaceName>"` when the live Town
  /// building name is known for the active language, otherwise
  /// `"<level> · place <N> of <M> · <K> words"` (or `"<level> · <K> words"`
  /// when `placeTotal <= 0`).
  String get summaryLine => languageSummaryLine(
    level: level,
    placeNumber: placeNumber,
    placeTotal: placeTotal,
    wordCount: wordCount,
    wordUnit: plural(wordCount, 'word'),
    placeName: currentPlaceName,
  );
}

/// Builds a [LanguageEntry] from a [CourseCatalog] and its [ProgressStore].
LanguageEntry languageEntryFrom({
  required CourseCatalog course,
  required ProgressStore progress,
  ProgressStoreCollection? progressStores,
  String? level,
  TownPack? townPack,
  TownEngine? townEngine,
}) {
  final resolvedLevel = level != null && level.isNotEmpty
      ? level
      : progress.cefrLevel;
  final townPlaces = resolveTownPlaceProgress(
    townPack: townPack,
    townEngine: townEngine,
    progress: progress,
    resolvedLevel: resolvedLevel,
    courseLanguageCode: course.language.code,
  );
  final int placeTotal;
  final int placeNumber;
  final String? currentPlaceName;
  if (townPlaces != null) {
    placeTotal = townPlaces.placeTotal;
    placeNumber = townPlaces.currentPlace.n;
    currentPlaceName = townPlaces.currentPlace.name;
  } else {
    final places = course.places;
    placeTotal = places.length;
    placeNumber = placeTotal == 0
        ? 0
        : places[currentPlaceIndex(progress, places)].n;
    currentPlaceName = null;
  }
  final hasProgress =
      progressStores != null && _isValidLanguageCode(course.language.code)
      ? progressStores.hasProgress(course.language.code)
      : progressHasActivity(progress, course);
  return LanguageEntry(
    language: course.language,
    hasProgress: hasProgress,
    wordCount: progress.words.where(isCountedWord).length,
    placeNumber: placeNumber,
    placeTotal: placeTotal,
    level: resolvedLevel,
    currentPlaceName: currentPlaceName,
  );
}

/// Abstraction over available catalog languages, their per-language progress,
/// and the active language setting in the shared store.
abstract interface class LanguagesSource {
  String get currentLanguageCode;
  List<LanguageEntry> get entries;
  Stream<void> get changes;
  void selectLanguage(String code);
}

/// Partitioned view rendered by the "Your languages" sheet.
class LanguagesPartition {
  const LanguagesPartition({
    required this.currentCode,
    required this.yourLanguages,
    required this.addableLanguages,
  });

  final String currentCode;

  /// Started languages (plus the active language), current one first.
  final List<LanguageEntry> yourLanguages;

  /// Catalog languages that are not active and have no progress yet.
  final List<LanguageEntry> addableLanguages;
}

/// Splits [source.entries] into "Your languages" (current first, then any
/// other language with progress) and "Add a language" (catalog languages with
/// no progress yet). Entries are deduplicated by `language.code`.
LanguagesPartition partitionLanguages(LanguagesSource source) {
  final seen = <String>{};
  final unique = <LanguageEntry>[];
  for (final entry in source.entries) {
    if (seen.add(entry.language.code)) {
      unique.add(entry);
    }
  }
  if (unique.isEmpty) {
    return LanguagesPartition(
      currentCode: source.currentLanguageCode,
      yourLanguages: const [],
      addableLanguages: const [],
    );
  }

  final requestedCode = source.currentLanguageCode;
  LanguageEntry? current;
  for (final entry in unique) {
    if (entry.language.code == requestedCode) {
      current = entry;
      break;
    }
  }
  current ??= unique.first;
  final effectiveCurrentCode = current.language.code;

  final yourLanguages = <LanguageEntry>[
    current,
    for (final entry in unique)
      if (entry.language.code != effectiveCurrentCode && entry.hasProgress)
        entry,
  ];
  final addableLanguages = <LanguageEntry>[
    for (final entry in unique)
      if (entry.language.code != effectiveCurrentCode && !entry.hasProgress)
        entry,
  ];

  return LanguagesPartition(
    currentCode: effectiveCurrentCode,
    yourLanguages: yourLanguages,
    addableLanguages: addableLanguages,
  );
}

/// Default adapter backed by [Services], using [Services.progressStores] and
/// [Services.availableCourses] when provided and falling back to the single
/// active [Services.course]/[Services.progress] pair.
class ServicesLanguagesSource implements LanguagesSource {
  ServicesLanguagesSource(this.services);

  final Services services;
  StreamController<void>? _changesController;
  StreamSubscription<void>? _progressSub;
  StreamSubscription<TownSnapshot>? _townSub;

  Stream<void> _progressChanges() =>
      services.progressStores?.changes ?? services.progress.changes;

  void _startListening() {
    _progressSub ??= _progressChanges().listen((_) {
      _changesController?.add(null);
    });
    final townEngine = services.townEngine;
    if (townEngine != null) {
      _townSub ??= townEngine.changes.listen((_) {
        _changesController?.add(null);
      });
    }
  }

  void _stopListening() {
    _progressSub?.cancel();
    _progressSub = null;
    _townSub?.cancel();
    _townSub = null;
  }

  @override
  String get currentLanguageCode {
    final stores = services.progressStores;
    if (stores != null && _isValidLanguageCode(stores.currentLanguageCode)) {
      return stores.currentLanguageCode;
    }
    final stored = services.progress.setting(currentLanguageSettingKey);
    if (stored is String && _isValidLanguageCode(stored)) {
      return stored;
    }
    return services.course.language.code;
  }

  @override
  List<LanguageEntry> get entries {
    final stores = services.progressStores;
    if (stores != null) {
      final courses = services.availableCourses.isNotEmpty
          ? <CourseCatalog>[
              if (!services.availableCourses.any(
                (c) => c.language.code == services.course.language.code,
              ))
                services.course,
              ...services.availableCourses,
            ]
          : <CourseCatalog>[services.course];
      final activeCode = currentLanguageCode;
      final hasActiveMatch = courses.any(
        (c) => samePrimaryLanguageCode(c.language.code, activeCode),
      );
      return [
        for (final course in courses)
          () {
            final store = stores.forLanguage(course.language);
            final isActive = hasActiveMatch
                ? samePrimaryLanguageCode(course.language.code, activeCode)
                : identical(course, courses.first);
            return languageEntryFrom(
              course: course,
              progress: store,
              progressStores: stores,
              level: store.cefrLevel,
              townPack: isActive ? services.townPack : null,
              townEngine: isActive ? services.townEngine : null,
            );
          }(),
      ];
    }
    return [
      languageEntryFrom(
        course: services.course,
        progress: services.progress,
        level: services.progress.cefrLevel,
        townPack: services.townPack,
        townEngine: services.townEngine,
      ),
    ];
  }

  @override
  Stream<void> get changes {
    if (services.townEngine == null) {
      return _progressChanges();
    }
    return (_changesController ??= StreamController<void>.broadcast(
      onListen: _startListening,
      onCancel: _stopListening,
    )).stream;
  }

  @override
  void selectLanguage(String code) {
    if (!_isValidLanguageCode(code)) {
      throw ArgumentError.value(code, 'code', 'invalid language code');
    }
    final stores = services.progressStores;
    if (stores != null) {
      stores.currentLanguageCode = code;
      return;
    }
    services.progress.setSetting(currentLanguageSettingKey, code);
  }
}

/// Multi-course adapter over a catalog of [CourseCatalog]s, a per-language
/// store lookup, and a shared store (or [ProgressStoreCollection]) holding the
/// current language setting.
class CatalogLanguagesSource implements LanguagesSource {
  CatalogLanguagesSource({
    required this.courses,
    required this.storeFor,
    required this.sharedStore,
    this.progressStores,
    this.readCurrentLanguage,
    this.writeCurrentLanguage,
    this.levelOf,
    Stream<void>? changes,
  }) : _changesStream = changes;

  final List<CourseCatalog> courses;
  final ProgressStore Function(Language language) storeFor;
  final ProgressStore sharedStore;
  final ProgressStoreCollection? progressStores;
  final String Function()? readCurrentLanguage;
  final void Function(String code)? writeCurrentLanguage;
  final String Function(CourseCatalog course, ProgressStore progress)? levelOf;
  final Stream<void>? _changesStream;

  @override
  String get currentLanguageCode {
    final fromCallback = readCurrentLanguage?.call();
    if (fromCallback != null && _isValidLanguageCode(fromCallback)) {
      return fromCallback;
    }
    final stores = progressStores;
    if (stores != null && _isValidLanguageCode(stores.currentLanguageCode)) {
      return stores.currentLanguageCode;
    }
    final stored = sharedStore.setting(currentLanguageSettingKey);
    if (stored is String && _isValidLanguageCode(stored)) {
      return stored;
    }
    if (courses.isNotEmpty) {
      return courses.first.language.code;
    }
    return Language.spanish.code;
  }

  @override
  List<LanguageEntry> get entries => [
    for (final course in courses)
      () {
        final store = storeFor(course.language);
        return languageEntryFrom(
          course: course,
          progress: store,
          progressStores: progressStores,
          level: levelOf?.call(course, store) ?? store.cefrLevel,
        );
      }(),
  ];

  @override
  Stream<void> get changes =>
      _changesStream ?? progressStores?.changes ?? sharedStore.changes;

  @override
  void selectLanguage(String code) {
    if (!_isValidLanguageCode(code)) {
      throw ArgumentError.value(code, 'code', 'invalid language code');
    }
    final write = writeCurrentLanguage;
    if (write != null) {
      write(code);
      return;
    }
    final stores = progressStores;
    if (stores != null) {
      stores.currentLanguageCode = code;
      return;
    }
    sharedStore.setSetting(currentLanguageSettingKey, code);
  }
}
