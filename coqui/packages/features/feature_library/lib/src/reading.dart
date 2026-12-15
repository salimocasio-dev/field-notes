import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';

List<String> readingWords(String text, {Language? language}) {
  final lang = language ?? Language.spanish;
  if (lang.script == 'Latn') {
    return [for (final token in lang.tokens(text)) token.text.toLowerCase()];
  }
  final out = <String>[];
  for (final token in lang.tokens(text)) {
    final normalized = lang.normalize(token.text).trim();
    if (normalized.isNotEmpty) out.add(normalized);
  }
  return out;
}

String readingKey(String text, {Language? language}) =>
    readingWords(text, language: language).join(' ');

/// Language-tokenized key that preserves diacritics and accents (for exact
/// audio matching before falling back to [Language.normalize]).
String readingExactKey(String text, {Language? language}) {
  final lang = language ?? Language.spanish;
  return [for (final token in lang.tokens(text)) token.text.toLowerCase()]
      .join(' ');
}

final _lineBreak = RegExp(r'\r\n?|\n|(?<=[.!?؟…])[^\S\r\n]+');

List<String> readingLines(String body) => [
  for (final line in body.split(_lineBreak))
    if (line.trim().isNotEmpty) line.trim(),
];

const int readingPageSize = 3;

/// Fallback ear stage threshold until request 87 (`LanguageProgressStore.stageMax`)
/// lands in `coqui_contracts`.
const int defaultStageMax = 4;

const personalBookPrefix = 'biblioteca-';

class ReaderSentence {
  const ReaderSentence({required this.id, required this.text, this.clipId});

  final String id;
  final String text;
  final String? clipId;
}

class ReaderParagraph {
  const ReaderParagraph(this.sentences);

  final List<ReaderSentence> sentences;

  String get text => sentences.map((s) => s.text).join(' ');

  List<({ReaderSentence sentence, int start, int end})> get sentenceRanges {
    final ranges = <({ReaderSentence sentence, int start, int end})>[];
    var offset = 0;
    for (var i = 0; i < sentences.length; i++) {
      if (i > 0) offset += 1;
      final s = sentences[i];
      final end = offset + s.text.length;
      ranges.add((sentence: s, start: offset, end: end));
      offset = end;
    }
    return ranges;
  }
}

class ReadingChapter {
  const ReadingChapter({
    this.label,
    required this.title,
    required this.paragraphs,
  });

  /// Only when the book itself has a chapter label; never invented.
  final String? label;
  final String title;
  final List<String> paragraphs;

  Map<String, Object> toJson() => {
    if (label != null && label!.isNotEmpty) 'label': label!,
    'title': title,
    'paragraphs': paragraphs,
  };

  static ReadingChapter? fromJson(Object? value) {
    if (value case {
      'title': final String title,
      'paragraphs': final List rawParagraphs,
    }) {
      final rawLabel = value['label'];
      return ReadingChapter(
        label: rawLabel is String && rawLabel.isNotEmpty ? rawLabel : null,
        title: title,
        paragraphs: rawParagraphs.whereType<String>().toList(),
      );
    }
    return null;
  }
}

String joinChapterParagraphs(List<ReadingChapter> chapters) =>
    [for (final c in chapters) ...c.paragraphs].join('\n\n');

/// Thrown when writing a personal text or book to local storage fails or is
/// dropped (for example, when browser storage quota is exceeded).
class ReadingStorageFullException implements Exception {
  const ReadingStorageFullException();
}

class ReadingText {
  const ReadingText({
    required this.id,
    required this.title,
    required this.body,
    required this.generated,
    this.isNew = false,
    this.author,
    this.chapters,
    this.format,
    this.byteSize,
    this.importedAt,
    this.estimatedPages,
    this.skippedScannedPages,
  });

  final String id;
  final String title;
  final String body;
  final bool generated;
  final bool isNew;
  final String? author;
  final List<ReadingChapter>? chapters;
  final String? format;
  final int? byteSize;
  final int? importedAt;
  final int? estimatedPages;
  final int? skippedScannedPages;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    if (author != null && author!.isNotEmpty) 'author': author!,
    'body': body,
    'generated': generated,
    if (isNew) 'isNew': true,
    if (chapters != null)
      'chapters': [for (final chapter in chapters!) chapter.toJson()],
    if (format != null && format!.isNotEmpty) 'format': format!,
    'byteSize': ?byteSize,
    'importedAt': ?importedAt,
    'estimatedPages': ?estimatedPages,
    if (skippedScannedPages != null && skippedScannedPages! > 0)
      'skippedScannedPages': skippedScannedPages!,
  };

  static ReadingText? fromJson(
    Object? value, {
    String? Function(String key)? readBody,
    String? bodyOverride,
    List<ReadingChapter>? chaptersOverride,
  }) {
    if (value
        case {
          'id': final String id,
          'title': final String title,
          'generated': final bool generated,
        }
        when id.startsWith(personalBookPrefix)) {
      List<ReadingChapter>? parsedChapters = chaptersOverride;
      if (parsedChapters == null) {
        final rawChaptersKey = value['chaptersKey'];
        if (rawChaptersKey is String &&
            rawChaptersKey.isNotEmpty &&
            readBody != null) {
          final encodedChapters = readBody(rawChaptersKey);
          if (encodedChapters != null && encodedChapters.isNotEmpty) {
            try {
              final decoded = jsonDecode(encodedChapters);
              if (decoded is List) {
                parsedChapters = decoded
                    .map(ReadingChapter.fromJson)
                    .nonNulls
                    .toList();
              }
            } on FormatException {
              parsedChapters = null;
            }
          }
        }
      }
      if (parsedChapters == null) {
        final rawChapters = value['chapters'];
        if (rawChapters is List) {
          parsedChapters = rawChapters
              .map(ReadingChapter.fromJson)
              .nonNulls
              .toList();
        }
      }

      String? body = bodyOverride;
      if (body == null) {
        final rawBodyKey = value['bodyKey'];
        if (rawBodyKey is String && rawBodyKey.isNotEmpty && readBody != null) {
          body = readBody(rawBodyKey);
        }
      }
      if (body == null) {
        final rawBody = value['body'];
        if (rawBody is String) body = rawBody;
      }
      if (body == null &&
          parsedChapters != null &&
          value['bodyFile'] != true &&
          value['chaptersFile'] != true) {
        body = joinChapterParagraphs(parsedChapters);
      }
      if (body == null) return null;

      final rawAuthor = value['author'];
      final author = rawAuthor is String && rawAuthor.trim().isNotEmpty
          ? rawAuthor.trim()
          : null;

      final rawFormat = value['format'];
      final format = rawFormat is String && rawFormat.isNotEmpty
          ? rawFormat
          : null;
      final rawByteSize = value['byteSize'];
      final byteSize = rawByteSize is int && rawByteSize >= 0
          ? rawByteSize
          : null;
      final rawImportedAt = value['importedAt'];
      final importedAt = rawImportedAt is int && rawImportedAt >= 0
          ? rawImportedAt
          : null;
      final rawEstimatedPages = value['estimatedPages'];
      final estimatedPages = rawEstimatedPages is int && rawEstimatedPages > 0
          ? rawEstimatedPages
          : null;
      final rawSkippedScannedPages = value['skippedScannedPages'];
      final skippedScannedPages =
          rawSkippedScannedPages is int && rawSkippedScannedPages > 0
          ? rawSkippedScannedPages
          : null;

      return ReadingText(
        id: id,
        title: title,
        body: body,
        generated: generated,
        isNew: value['isNew'] == true,
        author: author,
        chapters: parsedChapters,
        format: format,
        byteSize: byteSize,
        importedAt: importedAt,
        estimatedPages: estimatedPages,
        skippedScannedPages: skippedScannedPages,
      );
    }
    return null;
  }
}

class ReadingPlace {
  const ReadingPlace({
    this.page = 0,
    this.words = const {},
    this.openedAt = 0,
    this.finished = false,
    this.totalPages,
    this.chapterIndex,
    this.paragraphIndex,
    this.charOffset,
  });

  final int page;
  final Set<String> words;
  final int openedAt;
  final bool finished;
  final int? totalPages;
  final int? chapterIndex;
  final int? paragraphIndex;
  final int? charOffset;
}

class ReadingStore {
  ReadingStore(this.storage, {this.bookFiles});

  final KeyValueStore storage;
  final BookFileStore? bookFiles;
  static const space = 'biblioteca';

  static String bodyKeyFor(String id) => 'body:$id';

  static String chaptersKeyFor(String id) => 'chapters:$id';

  static final Expando<
    Map<String, ({String body, List<ReadingChapter>? chapters})>
  >
  _bookFileCache =
      Expando<Map<String, ({String body, List<ReadingChapter>? chapters})>>(
        'ReadingStore.bookFileCache',
      );

  ({String body, List<ReadingChapter>? chapters})? _cachedBook(String id) {
    final files = bookFiles;
    if (files == null) return null;
    return _bookFileCache[files]?[id];
  }

  void _cacheBook(String id, String body, List<ReadingChapter>? chapters) {
    final files = bookFiles;
    if (files == null) return;
    (_bookFileCache[files] ??=
        <String, ({String body, List<ReadingChapter>? chapters})>{})[id] = (
      body: body,
      chapters: chapters,
    );
  }

  void _evictCachedBook(String id) {
    final files = bookFiles;
    if (files == null) return;
    _bookFileCache[files]?.remove(id);
  }

  static ({String body, List<ReadingChapter>? chapters})?
  _decodeBookFilePayload(String raw, {required bool chaptersFile}) {
    if (!chaptersFile) {
      return (body: raw, chapters: null);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final rawChapters = decoded['chapters'];
    if (rawChapters is! List) return null;
    final chapters = rawChapters.map(ReadingChapter.fromJson).nonNulls.toList();
    final rawBody = decoded['body'];
    final body = rawBody is String ? rawBody : joinChapterParagraphs(chapters);
    return (body: body, chapters: chapters);
  }

  Future<void> _bestEffortDeleteBookFile(String id) async {
    final files = bookFiles;
    if (files == null) return;
    try {
      await files.deleteBook(id);
    } on Object {
      // Best-effort cleanup after a failed write or removal.
    }
  }

  Object? _read(String key) {
    final text = storage.read(key);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  Map<String, Object> _indexEntry(
    ReadingText item, {
    bool bodyInFile = false,
    bool chaptersInFile = false,
  }) {
    final bodyKey = bodyKeyFor(item.id);
    final hasSeparateBody =
        !bodyInFile && !chaptersInFile && storage.read(bodyKey) != null;
    final chaptersKey = chaptersKeyFor(item.id);
    final storedChapters = !chaptersInFile ? storage.read(chaptersKey) : null;
    final hasSeparateChapters =
        !chaptersInFile &&
        item.chapters != null &&
        item.chapters!.isNotEmpty &&
        storedChapters != null &&
        storedChapters.isNotEmpty;
    return {
      'id': item.id,
      'title': item.title,
      if (item.author != null && item.author!.isNotEmpty)
        'author': item.author!,
      if (chaptersInFile) ...{
        'bodyFile': true,
        'chaptersFile': true,
      } else if (bodyInFile)
        'bodyFile': true
      else if (hasSeparateBody)
        'bodyKey': bodyKey
      else if (!hasSeparateChapters)
        'body': item.body,
      'generated': item.generated,
      if (item.isNew) 'isNew': true,
      if (!chaptersInFile) ...{
        if (hasSeparateChapters)
          'chaptersKey': chaptersKey
        else if (item.chapters != null)
          'chapters': [for (final chapter in item.chapters!) chapter.toJson()],
      },
      if (item.format != null && item.format!.isNotEmpty)
        'format': item.format!,
      'byteSize': ?item.byteSize,
      'importedAt': ?item.importedAt,
      'estimatedPages': ?item.estimatedPages,
      if (item.skippedScannedPages != null && item.skippedScannedPages! > 0)
        'skippedScannedPages': item.skippedScannedPages!,
    };
  }

  Future<void> _bestEffortDelete(String key) async {
    try {
      await storage.delete(key);
    } on Object {
      // Best-effort cleanup after a failed write.
    }
    // Production `SpaceStore` currently omits `implements DeletableKeyValueStore`,
    // making `KeyValueStoreDelete.delete` a no-op. Shrink any surviving key to
    // empty string so an orphaned multi-MB body cannot consume storage quota.
    if (storage.read(key) != null) {
      try {
        await storage.write(key, '');
      } on Object {
        // Best-effort cleanup after a failed write.
      }
    }
  }

  ReadingText? _parseSyncEntry(Object? entry) {
    ({String body, List<ReadingChapter>? chapters})? cached;
    if (entry is Map &&
        entry['id'] is String &&
        (entry['bodyFile'] == true || entry['chaptersFile'] == true)) {
      cached = _cachedBook(entry['id'] as String);
    }
    return ReadingText.fromJson(
      entry,
      readBody: storage.read,
      bodyOverride: cached?.body,
      chaptersOverride: cached?.chapters,
    );
  }

  bool hasBookEntries() {
    final saved = _read('texts');
    if (saved is! List) return false;
    for (final entry in saved) {
      if (entry is Map &&
          entry['generated'] == false &&
          entry['id'] is String &&
          (entry['id'] as String).startsWith(personalBookPrefix)) {
        return true;
      }
    }
    return false;
  }

  List<ReadingText> texts() {
    final saved = _read('texts');
    if (saved is! List) return [];
    return [for (final entry in saved) ?_parseSyncEntry(entry)];
  }

  ReadingText? text(String id) {
    final saved = _read('texts');
    if (saved is! List) return null;
    for (final entry in saved) {
      if (entry is Map && entry['id'] == id) {
        return _parseSyncEntry(entry);
      }
    }
    return null;
  }

  Future<ReadingText?> loadText(String id) async {
    final saved = _read('texts');
    if (saved is! List) return null;
    for (final entry in saved) {
      if (entry is Map && entry['id'] == id) {
        final files = bookFiles;
        final isFileBacked =
            entry['bodyFile'] == true || entry['chaptersFile'] == true;
        if (isFileBacked && files != null) {
          final fileContent = await files.readBook(id);
          if (fileContent != null) {
            final payload = _decodeBookFilePayload(
              fileContent,
              chaptersFile: entry['chaptersFile'] == true,
            );
            if (payload != null) {
              _cacheBook(id, payload.body, payload.chapters);
              return ReadingText.fromJson(
                entry,
                readBody: storage.read,
                bodyOverride: payload.body,
                chaptersOverride: payload.chapters,
              );
            }
          }
          _evictCachedBook(id);
        }
        return ReadingText.fromJson(entry, readBody: storage.read);
      }
    }
    return null;
  }

  Future<List<ReadingText>> loadTexts() async {
    final saved = _read('texts');
    if (saved is! List) return [];
    final files = bookFiles;
    final out = <ReadingText>[];
    for (final entry in saved) {
      final ReadingText? parsed;
      if (entry is Map &&
          entry['id'] is String &&
          (entry['bodyFile'] == true || entry['chaptersFile'] == true) &&
          files != null) {
        final id = entry['id'] as String;
        final cached = _cachedBook(id);
        if (cached != null) {
          parsed = ReadingText.fromJson(
            entry,
            readBody: storage.read,
            bodyOverride: cached.body,
            chaptersOverride: cached.chapters,
          );
        } else {
          final String? fileContent;
          try {
            fileContent = await files.readBook(id);
          } on Object {
            continue;
          }
          if (fileContent != null) {
            final payload = _decodeBookFilePayload(
              fileContent,
              chaptersFile: entry['chaptersFile'] == true,
            );
            if (payload != null) {
              _cacheBook(id, payload.body, payload.chapters);
              parsed = ReadingText.fromJson(
                entry,
                readBody: storage.read,
                bodyOverride: payload.body,
                chaptersOverride: payload.chapters,
              );
            } else {
              _evictCachedBook(id);
              parsed = ReadingText.fromJson(entry, readBody: storage.read);
            }
          } else {
            _evictCachedBook(id);
            parsed = ReadingText.fromJson(entry, readBody: storage.read);
          }
        }
      } else {
        parsed = ReadingText.fromJson(entry, readBody: storage.read);
      }
      if (parsed != null) out.add(parsed);
    }
    return out;
  }

  static final Expando<Future<void>> _writeQueues = Expando<Future<void>>(
    'ReadingStore.writeQueue',
  );

  static final Expando<Map<String, ReadingPlace>> _unsavedPlaces =
      Expando<Map<String, ReadingPlace>>('ReadingStore.unsavedPlaces');
  static final Expando<StreamController<String>> _changeControllers =
      Expando<StreamController<String>>('ReadingStore.changes');

  /// Fires the id of a text whose place was saved, as soon as [savePlace] is
  /// called (before the write lands), and again if that write fails.
  Stream<String> get changes =>
      (_changeControllers[storage] ??= StreamController<String>.broadcast())
          .stream;

  Future<ReadingText> add({
    required int now,
    required String title,
    required String body,
    required bool generated,
    bool isNew = false,
    String? author,
    List<ReadingChapter>? chapters,
    String? format,
    int? byteSize,
    int? importedAt,
    int? estimatedPages,
    int? skippedScannedPages,
  }) {
    final prev = _writeQueues[storage] ?? Future<void>.value();
    final next = prev.catchError((Object _) {}).then((_) {
      return _addSerialized(
        now: now,
        title: title,
        body: body,
        generated: generated,
        isNew: isNew,
        author: author,
        chapters: chapters,
        format: format,
        byteSize: byteSize,
        importedAt: importedAt,
        estimatedPages: estimatedPages,
        skippedScannedPages: skippedScannedPages,
      );
    });
    _writeQueues[storage] = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<ReadingText> _addSerialized({
    required int now,
    required String title,
    required String body,
    required bool generated,
    bool isNew = false,
    String? author,
    List<ReadingChapter>? chapters,
    String? format,
    int? byteSize,
    int? importedAt,
    int? estimatedPages,
    int? skippedScannedPages,
  }) async {
    final rawSaved = _read('texts');
    final existingEntries = rawSaved is List ? rawSaved : const <Object?>[];
    final existingIds = <String>{
      for (final entry in existingEntries)
        if (entry is Map && entry['id'] is String) entry['id'] as String,
    };
    var suffix = existingEntries.length;
    var id = '$personalBookPrefix$now-$suffix';
    while (existingIds.contains(id)) {
      suffix++;
      id = '$personalBookPrefix$now-$suffix';
    }

    final files = bookFiles;
    final bodyKey = bodyKeyFor(id);
    final chaptersKey = chaptersKeyFor(id);
    final hasChapters = chapters != null && chapters.isNotEmpty;
    final bodyMatchesJoined =
        hasChapters && body == joinChapterParagraphs(chapters);
    final wroteSeparateBody = files == null && !bodyMatchesJoined;

    if (files != null) {
      // BookFileStore.writeBook guarantees atomic failure without half-writing,
      // so BookStorageFullException and other write errors propagate directly
      // without calling deleteBook.
      final filePayload = hasChapters
          ? jsonEncode({
              'v': 1,
              'chapters': [for (final chapter in chapters) chapter.toJson()],
              if (!bodyMatchesJoined) 'body': body,
            })
          : body;
      await files.writeBook(id, filePayload);
    } else {
      if (hasChapters) {
        final encodedChapters = jsonEncode([
          for (final chapter in chapters) chapter.toJson(),
        ]);
        try {
          await storage.write(chaptersKey, encodedChapters);
        } on Object {
          await _bestEffortDelete(chaptersKey);
          throw const ReadingStorageFullException();
        }
        if (storage.read(chaptersKey) != encodedChapters) {
          await _bestEffortDelete(chaptersKey);
          throw const ReadingStorageFullException();
        }
      }
      if (wroteSeparateBody) {
        try {
          await storage.write(bodyKey, body);
        } on Object {
          await _bestEffortDelete(bodyKey);
          if (hasChapters) await _bestEffortDelete(chaptersKey);
          throw const ReadingStorageFullException();
        }
        if (storage.read(bodyKey) != body) {
          await _bestEffortDelete(bodyKey);
          if (hasChapters) await _bestEffortDelete(chaptersKey);
          throw const ReadingStorageFullException();
        }
      }
    }

    Future<void> cleanupStoredPayloads() async {
      if (files != null) {
        await _bestEffortDeleteBookFile(id);
      } else {
        if (wroteSeparateBody) await _bestEffortDelete(bodyKey);
        if (hasChapters) await _bestEffortDelete(chaptersKey);
      }
    }

    final trimmedAuthor = author?.trim();
    final resolvedAuthor = trimmedAuthor != null && trimmedAuthor.isNotEmpty
        ? trimmedAuthor
        : null;
    final resolvedSkipped =
        skippedScannedPages != null && skippedScannedPages > 0
        ? skippedScannedPages
        : null;

    final text = ReadingText(
      id: id,
      title: title,
      body: body,
      generated: generated,
      isNew: isNew,
      author: resolvedAuthor,
      chapters: chapters,
      format: format,
      byteSize: byteSize,
      importedAt: importedAt,
      estimatedPages: estimatedPages,
      skippedScannedPages: resolvedSkipped,
    );

    final encoded = jsonEncode([
      _indexEntry(
        text,
        bodyInFile: files != null,
        chaptersInFile: files != null && hasChapters,
      ),
      ...existingEntries,
    ]);
    try {
      await storage.write('texts', encoded);
    } on Object {
      await cleanupStoredPayloads();
      throw const ReadingStorageFullException();
    }
    if (storage.read('texts') != encoded) {
      await cleanupStoredPayloads();
      throw const ReadingStorageFullException();
    }

    if (files != null) {
      _cacheBook(id, body, hasChapters ? chapters : null);
    }
    return text;
  }

  /// Takes the text [id] off the shelf: its index entry first, then its body,
  /// chapters and place. Returns false when no text has that id. Throws
  /// [ReadingStorageFullException] when the index cannot be rewritten, or
  /// rethrows if deleting from [bookFiles] fails (restoring the index).
  Future<bool> remove(String id) {
    final prev = _writeQueues[storage] ?? Future<void>.value();
    final next = prev
        .catchError((Object _) {})
        .then((_) => _removeSerialized(id));
    _writeQueues[storage] = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<bool> _removeSerialized(String id) async {
    final saved = _read('texts');
    if (saved is! List) return false;
    // Keep raw JSON entries verbatim so uncached bodyFile: true and legacy
    // entries are preserved intact without needing synchronous re-serialization.
    final kept = [
      for (final entry in saved)
        if (!(entry is Map && entry['id'] == id)) entry,
    ];
    if (kept.length == saved.length) return false;
    final originalTexts = storage.read('texts');
    final encoded = jsonEncode(kept);
    try {
      await storage.write('texts', encoded);
    } on Object {
      throw const ReadingStorageFullException();
    }
    if (storage.read('texts') != encoded) {
      throw const ReadingStorageFullException();
    }
    final files = bookFiles;
    if (files != null) {
      try {
        await files.deleteBook(id);
      } on Object {
        if (originalTexts != null) {
          try {
            await storage.write('texts', originalTexts);
          } on Object {
            // Best-effort restore of index if file deletion fails.
          }
        }
        rethrow;
      }
      _evictCachedBook(id);
    }
    for (final key in [bodyKeyFor(id), chaptersKeyFor(id), 'place:$id']) {
      if (storage.read(key) != null) await _bestEffortDelete(key);
    }
    return true;
  }

  Future<void> clearNew(String id) {
    final prev = _writeQueues[storage] ?? Future<void>.value();
    final next = prev
        .catchError((Object _) {})
        .then((_) => _clearNewSerialized(id));
    _writeQueues[storage] = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _clearNewSerialized(String id) async {
    final saved = _read('texts');
    if (saved is! List) return;
    var changed = false;
    final updated = <Object?>[];
    for (final entry in saved) {
      if (entry is Map && entry['id'] == id && entry['isNew'] == true) {
        final copy = Map<String, Object?>.from(entry)..remove('isNew');
        updated.add(copy);
        changed = true;
      } else {
        updated.add(entry);
      }
    }
    if (!changed) return;
    await storage.write('texts', jsonEncode(updated));
  }

  ReadingPlace place(String id) {
    final unsaved = _unsavedPlaces[storage]?[id];
    if (unsaved != null) return unsaved;
    final saved = _read('place:$id');
    if (saved case {'page': final int page, 'words': final List words}) {
      final rawOpened = saved['openedAt'];
      final openedAt = rawOpened is int ? rawOpened : 0;
      final finished = saved['finished'] == true;
      final rawTotal = saved['totalPages'];
      final totalPages = rawTotal is int && rawTotal > 0 ? rawTotal : null;
      final rawChapter = saved['chapterIndex'];
      final chapterIndex = rawChapter is int && rawChapter >= 0
          ? rawChapter
          : null;
      final rawParagraph = saved['paragraphIndex'];
      final paragraphIndex = rawParagraph is int && rawParagraph >= 0
          ? rawParagraph
          : null;
      final rawCharOffset = saved['charOffset'];
      final charOffset = rawCharOffset is int && rawCharOffset >= 0
          ? rawCharOffset
          : null;
      return ReadingPlace(
        page: page,
        words: words.whereType<String>().toSet(),
        openedAt: openedAt,
        finished: finished,
        totalPages: totalPages,
        chapterIndex: chapterIndex,
        paragraphIndex: paragraphIndex,
        charOffset: charOffset,
      );
    }
    return const ReadingPlace();
  }

  /// From the moment this is called, [place] returns [place] for [id], before
  /// the write lands. Writes land in the order asked, after any [add],
  /// [remove] or [clearNew] asked first.
  Future<void> savePlace(String id, ReadingPlace place) {
    final unsaved = _unsavedPlaces[storage] ??= <String, ReadingPlace>{};
    unsaved[id] = place;
    _changeControllers[storage]?.add(id);
    final encoded = jsonEncode({
      'page': place.page,
      'words': place.words.toList(),
      if (place.openedAt > 0) 'openedAt': place.openedAt,
      if (place.finished) 'finished': true,
      if (place.totalPages != null) 'totalPages': place.totalPages,
      if (place.chapterIndex != null) 'chapterIndex': place.chapterIndex,
      if (place.paragraphIndex != null) 'paragraphIndex': place.paragraphIndex,
      if (place.charOffset != null) 'charOffset': place.charOffset,
    });
    final prev = _writeQueues[storage] ?? Future<void>.value();
    final next = prev
        .catchError((Object _) {})
        .then<void>((_) => storage.write('place:$id', encoded))
        .then<void>(
          (_) {
            if (identical(unsaved[id], place)) unsaved.remove(id);
          },
          onError: (Object error, StackTrace stack) {
            if (identical(unsaved[id], place)) unsaved.remove(id);
            _changeControllers[storage]?.add(id);
            Error.throwWithStackTrace(error, stack);
          },
        );
    _writeQueues[storage] = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> markOpened(String id, int now) async {
    final existing = place(id);
    final restartFromBeginning =
        existing.finished &&
        existing.totalPages != null &&
        existing.page >= existing.totalPages! - 1;
    await savePlace(
      id,
      ReadingPlace(
        page: restartFromBeginning ? 0 : existing.page,
        words: existing.words,
        openedAt: now,
        finished: existing.finished,
        totalPages: existing.totalPages,
        chapterIndex: restartFromBeginning ? null : existing.chapterIndex,
        paragraphIndex: restartFromBeginning ? null : existing.paragraphIndex,
        charOffset: restartFromBeginning ? null : existing.charOffset,
      ),
    );
    await clearNew(id);
  }
}

/// Stage three (`etapa >= 3`) covers Level Check placed words (`presume`),
/// review-confirmed words, and stage 4 mastered words, while untouched,
/// heard-only, or missed (`etapa < 3`) words remain unknown.
class ReadingVocabulary {
  static const int knownStage = 3;

  ReadingVocabulary(Iterable<WordRecord> records, {Language? language})
    : language = language ?? Language.spanish {
    for (final record in records) {
      final words = readingWords(record.w, language: this.language);
      if (words.isEmpty) continue;
      final key = words.join(' ');
      final stage = record.ear.etapa;
      if (stage > (_stages[key] ?? 0)) _stages[key] = stage;
      if (stage >= knownStage && words.length > 1) {
        (_phrases[words.first] ??= []).add(words);
      }
    }
    for (final phrases in _phrases.values) {
      phrases.sort((a, b) => b.length.compareTo(a.length));
    }
  }

  final Language language;
  final Map<String, int> _stages = {};
  final Map<String, List<List<String>>> _phrases = {};

  int stage(String key) => _stages[key] ?? 0;

  bool _matches(List<String> words, int start, List<String> phrase) {
    if (start + phrase.length > words.length) return false;
    for (var i = 0; i < phrase.length; i++) {
      if (words[start + i] != phrase[i]) return false;
    }
    return true;
  }

  Map<String, int> unknownCounts(List<String> words) =>
      classifyWords(words).unknown;

  ({Set<String> known, Map<String, int> unknown}) classifyWords(
    List<String> words,
  ) {
    final known = <String>{};
    final unknown = <String, int>{};
    var i = 0;
    while (i < words.length) {
      final word = words[i];
      final phrase = _phrases[word]
          ?.where((phrase) => _matches(words, i, phrase))
          .firstOrNull;
      if (phrase != null) {
        known.add(phrase.join(' '));
        i += phrase.length;
        continue;
      }
      if (stage(word) >= knownStage) {
        known.add(word);
      } else {
        unknown.update(word, (count) => count + 1, ifAbsent: () => 1);
      }
      i++;
    }
    return (known: known, unknown: unknown);
  }
}

/// Maximum number of unique unknown target words a generated story may introduce.
const int maxStoryNewWords = 3;

/// Unique known vs. unique unknown word coverage for a text.
class ReadingCoverage {
  const ReadingCoverage({required this.known, required this.unknown});

  /// Number of unique known words and phrases matched in the text.
  final int known;

  /// Unique unknown words mapped to how many times each appears in the text.
  final Map<String, int> unknown;

  /// Total unique words (known + unknown) in the text.
  int get total => known + unknown.length;
}

/// Coverage is checked within utterances so a known phrase can't match
/// across sentence boundaries.
ReadingCoverage readingCoverage(String body, ReadingVocabulary vocabulary) {
  final known = <String>{};
  final unknown = <String, int>{};
  for (final line in readingLines(body)) {
    final words = readingWords(line, language: vocabulary.language);
    final result = vocabulary.classifyWords(words);
    known.addAll(result.known);
    result.unknown.forEach((word, count) {
      unknown.update(word, (n) => n + count, ifAbsent: () => count);
    });
  }
  return ReadingCoverage(
    known: known.length,
    unknown: Map.unmodifiable(unknown),
  );
}

/// Evaluates unique known vs. unique unknown words so repeating a target new
/// word does not penalize short stories.
///
/// Passes when the text has at least one word and either:
/// - at least 98% of unique words are known (`unknown * 100 <= total * 2`), or
/// - a short story introduces at most [maxStoryNewWords] (3) unique unknown
///   words while keeping at least 90% of unique words known
///   (`unknown * 100 <= total * 10`).
bool meetsReadingCoverage(ReadingCoverage coverage) {
  if (coverage.known < 0) return false;
  final total = coverage.total;
  if (total <= 0) return false;
  final unknownCount = coverage.unknown.length;
  if (unknownCount == 0) return true;
  if (unknownCount * 100 <= total * 2) return true;
  return unknownCount <= maxStoryNewWords && unknownCount * 100 <= total * 10;
}

bool tracksReading(ProgressStore progress) {
  final band = progress.levelResult?['cefr'];
  return const ['A2', 'B1', 'B2', 'C1', 'C2'].contains(band);
}

({int page, int totalPages, int minutesLeft}) readingProgress(
  ReadingText text,
  ReadingPlace place, {
  Language? language,
}) {
  final savedTotal = place.totalPages;
  if (savedTotal != null && savedTotal > 0) {
    final clampedIndex = place.page.clamp(0, savedTotal - 1);
    final totalWords = readingWords(text.body, language: language).length;
    final remainingWords = totalWords <= 0
        ? 0
        : ((totalWords * (savedTotal - clampedIndex)) / savedTotal).ceil();
    final minutesLeft = remainingWords <= 0 ? 1 : (remainingWords + 119) ~/ 120;
    return (
      page: clampedIndex + 1,
      totalPages: savedTotal,
      minutesLeft: minutesLeft,
    );
  }
  final lines = readingLines(text.body);
  final totalPages = lines.isEmpty
      ? 1
      : (lines.length + readingPageSize - 1) ~/ readingPageSize;
  final clampedIndex = place.page.clamp(0, totalPages - 1);
  var remainingWords = 0;
  for (final line in lines.skip(clampedIndex * readingPageSize)) {
    remainingWords += readingWords(line, language: language).length;
  }
  final minutesLeft = remainingWords <= 0 ? 1 : (remainingWords + 119) ~/ 120;
  return (
    page: clampedIndex + 1,
    totalPages: totalPages,
    minutesLeft: minutesLeft,
  );
}

List<ReadingText> sortShelfByRecent(
  List<ReadingText> texts,
  ReadingPlace Function(String id) placeOf,
) {
  final indexed = [
    for (var i = 0; i < texts.length; i++)
      (index: i, text: texts[i], openedAt: placeOf(texts[i].id).openedAt),
  ];
  indexed.sort((a, b) {
    final byTime = b.openedAt.compareTo(a.openedAt);
    return byTime != 0 ? byTime : a.index.compareTo(b.index);
  });
  return [for (final item in indexed) item.text];
}

ReadingText? keepReadingBook(
  List<ReadingText> texts,
  ReadingPlace Function(String id) placeOf,
  bool Function(String id) hasRead,
) {
  for (final text in sortShelfByRecent(texts, placeOf)) {
    if (text.generated) continue;
    final place = placeOf(text.id);
    if (place.openedAt > 0) {
      if (!place.finished) return text;
    } else if (place.page > 0 && !place.finished && !hasRead(text.id)) {
      return text;
    }
  }
  return null;
}

String keepReadingEyebrow({int chapter = 1, int chapterCount = 1}) =>
    chapterCount > 1 ? 'Keep reading · Chapter $chapter' : 'Keep reading';
