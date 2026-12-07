import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Spanish-to-English meanings from the app's offline dictionary text.
final class OfflineDictionary implements WordDictionary {
  /// Parses the text immediately. A malformed file gives an empty dictionary.
  OfflineDictionary.parse(String text)
    : _read = null,
      _initialization = Future.value(_DictionaryIndex.parse(text));

  /// Reads and parses once, on the first [lookup] or [warm] call.
  OfflineDictionary.load(Future<String> Function() read) : _read = read;

  Future<String> Function()? _read;
  Future<_DictionaryIndex?>? _initialization;

  @override
  String get languageCode => Language.spanish.code;

  /// Waits for the initial read without looking up a word.
  Future<void> warm() async {
    await _initialize();
  }

  @override
  Future<List<DictionaryMeaning>> lookup(String word) async {
    final index = await _initialize();
    return index?.lookup(word) ?? const [];
  }

  Future<_DictionaryIndex?> _initialize() =>
      // Store the shared future before invoking the caller's reader.
      _initialization ??= Future.microtask(() async {
        final read = _read!;
        _read = null;
        try {
          return _DictionaryIndex.parse(await read());
        } catch (_) {
          return null;
        }
      });
}

final _wordEdges = RegExp(r'^[^\p{L}]+|[^\p{L}]+$', unicode: true);

String _accentFreeKey(String spelling) =>
    Language.spanish.normalize(spelling).trim();

final class _DictionaryIndex {
  _DictionaryIndex(this._headwords, this._forms, this._firstSpellingByKey);

  final Map<String, DictionaryMeaning> _headwords;
  final Map<String, List<DictionaryMeaning>> _forms;
  final Map<String, String> _firstSpellingByKey;

  static _DictionaryIndex? parse(String text) {
    final headwords = <String, DictionaryMeaning>{};
    final forms = <String, List<DictionaryMeaning>>{};
    final firstSpellingByKey = <String, String>{};

    for (final line in LineSplitter.split(text)) {
      if (line.startsWith('#')) continue;
      final fields = line.split('\t');
      final kind = fields.first;
      if (kind != 'L' && kind != 'F') continue;
      if (fields.length != 3 ||
          fields[1].trim().isEmpty ||
          fields[2].trim().isEmpty) {
        return null;
      }

      final spelling = fields[1];
      final value = fields[2];
      if (kind == 'L') {
        if (forms.isNotEmpty ||
            headwords.containsKey(spelling) ||
            value.runes.length > 80) {
          return null;
        }
        headwords[spelling] = DictionaryMeaning(
          headword: spelling,
          meaning: value,
        );
      } else {
        final targets = value.split('|');
        if (targets.length > 2 || forms.containsKey(spelling)) return null;
        final meanings = <DictionaryMeaning>[];
        for (final target in targets) {
          final meaning = headwords[target];
          if (meaning == null) return null;
          meanings.add(meaning);
        }
        forms[spelling] = meanings;
      }

      final key = _accentFreeKey(spelling);
      if (key.isNotEmpty) firstSpellingByKey.putIfAbsent(key, () => spelling);
    }

    return _DictionaryIndex(headwords, forms, firstSpellingByKey);
  }

  List<DictionaryMeaning> lookup(String input) {
    final word = input.trim().replaceAll(_wordEdges, '').toLowerCase();
    if (word.isEmpty) return const [];

    final spelling = _headwords.containsKey(word) || _forms.containsKey(word)
        ? word
        : _firstSpellingByKey[_accentFreeKey(word)];
    if (spelling == null) return const [];

    final meanings = {?_headwords[spelling], ...?_forms[spelling]};
    return List.unmodifiable(meanings.take(2));
  }
}
