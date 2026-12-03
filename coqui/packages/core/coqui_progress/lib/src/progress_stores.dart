import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/src/palabras_store.dart';
import 'package:coqui_progress/src/shared_progress.dart';
import 'package:coqui_progress/src/study_calendar.dart';

/// Holds per-language [PalabrasStore] instances on one [KeyValueStore] and
/// [Clock], sharing cross-language streak, total minutes, minutes by day,
/// recorded progress languages, and active language code under
/// [PalabrasStore.sharedStorageKey].
class ProgressStores implements ProgressStoreCollection {
  /// Creates a multi-language store collection, migrating any legacy
  /// `coqui.palabras.v1` Spanish record into `coqui.es.palabras.v1` and
  /// seeding `coqui.shared.v1` on first startup without overwriting existing
  /// data or deleting the legacy key. An omitted [utcOffset] uses the device
  /// calendar. An explicit offset, including zero, uses a fixed-offset calendar.
  ProgressStores(
    this._kv,
    this._clock, {
    Iterable<Language> languages = const [],
    Duration? utcOffset,
  }) : _calendar = StudyCalendar(utcOffset),
       _shared = SharedProgress.forStorage(_kv) {
    migrateLegacySpanish(_kv, _shared);
    _knownCodes.add(Language.spanish.code);
    for (final language in languages) {
      languageStorageKey(language.code);
      _knownCodes.add(language.code);
    }
    _shared.addListener(_onSharedChanged);
  }

  final KeyValueStore _kv;
  final Clock _clock;
  final SharedProgress _shared;
  final StudyCalendar _calendar;
  final Map<String, PalabrasStore> _stores = <String, PalabrasStore>{};
  final Set<String> _knownCodes = <String>{};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _onSharedChanged(Object? source) {
    final fromOwnStore =
        source != null && _stores.values.any((s) => identical(s, source));
    if (!fromOwnStore && !_changes.isClosed) {
      _changes.add(null);
    }
  }

  void _onStoreSaved() {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  /// Returns the cached [PalabrasStore] for [language], creating it on first
  /// access.
  @override
  PalabrasStore forLanguage(Language language) {
    languageStorageKey(language.code);
    _knownCodes.add(language.code);
    return _stores.putIfAbsent(
      language.code,
      () => PalabrasStore.withShared(
        _kv,
        _clock,
        language,
        _shared,
        onSaved: _onStoreSaved,
        utcOffset: _calendar.utcOffset,
      ),
    );
  }

  /// Whether [languageCode] has a saved word, story, or level check record.
  @override
  bool hasProgress(String languageCode) {
    final key = languageStorageKey(languageCode);
    final cached = _stores[languageCode];
    if (cached != null) return cached.hasProgress;
    return storedJsonHasProgress(safeRead(_kv, key));
  }

  /// Language codes with saved progress, deduplicated and ordered by recorded
  /// languages then known codes.
  @override
  List<String> get languagesWithProgress {
    final candidates = <String>{..._shared.recordedLanguages, ..._knownCodes};
    return [
      for (final code in candidates)
        if (hasProgress(code)) code,
    ];
  }

  /// The last selected language code, defaulting to `'es'`.
  @override
  String get currentLanguageCode => _shared.currentLanguageCode;

  /// Updates and persists the selected language code, firing [changes].
  @override
  set currentLanguageCode(String code) => _shared.currentLanguageCode = code;

  /// Shared day streak across all languages.
  @override
  int get streak => _shared.streak(_calendar.dateAt(_clock.nowMs()));

  /// Shared total minutes across all languages.
  @override
  double get minutes => _shared.minutes;

  /// Shared minutes logged on the local calendar date containing [day]'s
  /// instant (or the fixed-offset date when configured).
  @override
  double minutesOn(DateTime day) =>
      _shared.minutesOn(_calendar.dayKey(day.millisecondsSinceEpoch));

  /// Fires after any store save or shared-state change (such as changing
  /// [currentLanguageCode]).
  @override
  Stream<void> get changes => _changes.stream;

  /// Disposes cached stores, unsubscribes from shared updates, and closes [changes].
  void dispose() {
    _shared.removeListener(_onSharedChanged);
    for (final store in _stores.values) {
      store.dispose();
    }
    _stores.clear();
    if (!_changes.isClosed) {
      unawaited(_changes.close());
    }
  }
}
