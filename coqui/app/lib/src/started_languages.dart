/// The languages the learner has started, for the languages sheet: a language with saved progress, or one whose Town
/// has a character made, though no word is saved yet.
library;

import 'dart:convert';

import 'package:app/src/town_runtime.dart';
import 'package:coqui_contracts/coqui_contracts.dart';

/// [inner] with one more way for a language to count as started: its Town save records a made character. Everything
/// else is [inner]'s. The languages sheet lists a language that is not the current one under "Your languages" only when
/// [hasProgress] says so, so a learner who made a Spanish character but saved no word yet keeps Spanish there after
/// switching to French.
class StartedLanguageStores implements ProgressStoreCollection {
  /// [_storage] gives a storage space by name (the Town's save is in `town_<pack>`); [_shellLanguageCodes] are the
  /// languages the shell offers, whose saves are looked at for a made character.
  StartedLanguageStores(this._inner, this._storage, this._shellLanguageCodes);

  final ProgressStoreCollection _inner;
  final KeyValueStore Function(String space) _storage;
  final Iterable<String> Function() _shellLanguageCodes;

  /// Whether the Town save of [code]'s pack records a made character. Never throws: no pack, no save, an unreadable
  /// save or a storage that cannot be read is false.
  bool townCharacterMade(String code) {
    final pack = tryNormalizeTownPackCode(code);
    if (pack == null) return false;
    try {
      final raw = _storage(townPackStorageSpace(pack))
          .read(AppTownEngine.saveKey);
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      return TownSave.fromJson(decoded).worldFlags['characterCreated'] == true;
    } on Object {
      return false;
    }
  }

  @override
  bool hasProgress(String languageCode) =>
      _inner.hasProgress(languageCode) || townCharacterMade(languageCode);

  @override
  List<String> get languagesWithProgress {
    final codes = <String>{..._inner.languagesWithProgress};
    for (final code in _shellLanguageCodes()) {
      if (townCharacterMade(code)) codes.add(code);
    }
    return codes.toList();
  }

  @override
  ProgressStore forLanguage(Language language) => _inner.forLanguage(language);

  @override
  String get currentLanguageCode => _inner.currentLanguageCode;

  @override
  set currentLanguageCode(String code) => _inner.currentLanguageCode = code;

  @override
  int get streak => _inner.streak;

  @override
  double get minutes => _inner.minutes;

  @override
  double minutesOn(DateTime day) => _inner.minutesOn(day);

  @override
  Stream<void> get changes => _inner.changes;
}
