import 'dart:convert';
import 'dart:typed_data';

// dart format off
import 'package:coqui_contracts/coqui_contracts.dart'
    hide FetchedWebPage, ScannedPageReader, WebPageBlockedException, WebPageFetcher;
// dart format on
import 'package:feature_library/src/book_coverage.dart';
import 'package:feature_library/src/docx_parser.dart';
import 'package:feature_library/src/epub_parser.dart';
import 'package:feature_library/src/import_sources.dart';
import 'package:feature_library/src/pdf_parser.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/web_page_parser.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

/// File formats accepted by the importer.
const List<String> supportedImportFormats = [
  LibraryWording.formatEpub,
  LibraryWording.formatPdf,
  LibraryWording.formatTxt,
  LibraryWording.formatWord,
];

/// File extensions accepted by the importer.
const List<String> supportedImportExtensions = ['epub', 'pdf', 'txt', 'docx'];

const Set<String> _lockedStoreExtensions = {'azw', 'azw3', 'kfx', 'acsm'};

/// A file chosen by the learner for import.
class PickedImportFile {
  const PickedImportFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  int get byteSize => bytes.length;
}

/// Platform-provided file picker seam for importing learner files.
///
/// Pending `coqui/requests/115-feature-library-needs-coqui-platform-file-picker.md`.
abstract interface class ImportFilePicker {
  Future<PickedImportFile?> pick({required List<String> allowedExtensions});
}

/// Progress snapshot for a book or text currently being imported.
class ImportJobState {
  const ImportJobState({
    required this.id,
    required this.fileName,
    required this.byteSize,
    required this.step,
    required this.stepProgress,
    this.pagesDone,
    this.pagesTotal,
    this.webPage = false,
    this.scannedPages = false,
  });

  final String id;
  final String fileName;
  final int byteSize;

  /// 1-based step index in `1..3`.
  final int step;

  /// Fractional progress within [step], in `0.0..1.0`.
  final double stepProgress;
  final int? pagesDone;
  final int? pagesTotal;

  /// The job is a web address being added, not a file.
  final bool webPage;

  /// [pagesDone] and [pagesTotal] count scanned pages being read off their
  /// pictures.
  final bool scannedPages;

  /// This progress shown as the web address at [host].
  ImportJobState asWebPage(String host) => ImportJobState(
    id: id,
    fileName: host,
    byteSize: byteSize,
    step: step,
    stepProgress: stepProgress,
    pagesDone: pagesDone,
    pagesTotal: pagesTotal,
    webPage: true,
    scannedPages: scannedPages,
  );
}

/// A failed import displayed as a calm error card on the import screen.
class ImportErrorItem {
  const ImportErrorItem({
    required this.id,
    required this.fileName,
    required this.reason,
    this.locked = false,
  });

  final String id;
  final String fileName;
  final String reason;
  final bool locked;
}

/// Exception thrown when an import cannot proceed for a user-reportable reason.
class ImportFailure implements Exception {
  const ImportFailure(this.reason, {this.locked = false});

  final String reason;
  final bool locked;
}

/// Book or document content parsed and ready to persist.
class ParsedBook {
  const ParsedBook({
    required this.title,
    this.author,
    required this.paragraphs,
    required this.body,
    this.chapters,
    required this.format,
    required this.byteSize,
    required this.estimatedPages,
  });

  final String title;
  final String? author;
  final List<String> paragraphs;
  final String body;
  final List<ReadingChapter>? chapters;
  final String format;
  final int byteSize;
  final int estimatedPages;
}

final RegExp _blankLineSplitRe = RegExp(r'\n[ \t]*\n+');
final RegExp _horizontalSpacesRe = RegExp(r'[ \t]+');
final RegExp _whitespaceSplitRe = RegExp(r'\s+');
final RegExp _pathSeparatorRe = RegExp(r'[/\\]');

/// Splits plain text into paragraphs strictly on blank lines, folding wrapped
/// lines within each paragraph into a single line separated by spaces.
///
/// Never guesses or invents chapter boundaries; heading-like lines stay normal
/// paragraphs.
List<String> parsePlainTextParagraphs(String rawText) {
  var normalized = rawText.startsWith('\uFEFF')
      ? rawText.substring(1)
      : rawText;
  normalized = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  final blocks = normalized.split(_blankLineSplitRe);
  final paragraphs = <String>[];
  for (final block in blocks) {
    final lines = <String>[];
    for (final rawLine in block.split('\n')) {
      final cleaned = rawLine.trim().replaceAll(_horizontalSpacesRe, ' ');
      if (cleaned.isNotEmpty) {
        lines.add(cleaned);
      }
    }
    if (lines.isNotEmpty) {
      paragraphs.add(lines.join(' '));
    }
  }
  return paragraphs;
}

/// Derives a display title from a `.txt`, `.epub`, `.docx`, or `.pdf` file name.
String deriveBookTitleFromFileName(String fileName) {
  var name = fileName.trim();
  final slash = name.lastIndexOf(_pathSeparatorRe);
  if (slash >= 0 && slash + 1 < name.length) {
    name = name.substring(slash + 1).trim();
  }
  final lower = name.toLowerCase();
  for (final suffix in const ['.txt', '.epub', '.docx', '.pdf']) {
    if (lower.endsWith(suffix)) {
      name = name.substring(0, name.length - suffix.length).trim();
      break;
    }
  }
  return name.isEmpty ? LibraryWording.untitledBook : name;
}

/// Uses [explicitTitle] when non-empty, or derives a short title (up to 6 words
/// / 48 characters) from the first paragraph.
String deriveBookTitleFromText(String? explicitTitle, List<String> paragraphs) {
  final trimmedExplicit = explicitTitle?.trim() ?? '';
  if (trimmedExplicit.isNotEmpty) return trimmedExplicit;
  if (paragraphs.isEmpty) return LibraryWording.untitledBook;

  final first = paragraphs.first.trim();
  if (first.isEmpty) return LibraryWording.untitledBook;

  final words = first.split(_whitespaceSplitRe);
  final buffer = StringBuffer();
  var count = 0;
  for (final word in words) {
    if (word.isEmpty) continue;
    if (count >= 6) break;
    final candidate = buffer.isEmpty ? word : '$buffer $word';
    if (candidate.length > 48) {
      if (buffer.isEmpty) {
        return String.fromCharCodes(word.runes.take(48)).trim();
      }
      break;
    }
    if (buffer.isNotEmpty) buffer.write(' ');
    buffer.write(word);
    count++;
  }
  final derived = buffer.toString().trim();
  return derived.isEmpty ? LibraryWording.untitledBook : derived;
}

/// Estimates reader page count for [doc] before the reader has paginated it at
/// a specific viewport size.
int estimateBookPages(ReaderDocument doc, Language language) {
  var words = 0;
  var paragraphs = 0;
  for (final chapter in doc.chapters) {
    for (final paragraph in chapter.paragraphs) {
      paragraphs++;
      for (final sentence in paragraph.sentences) {
        words += language.tokens(sentence.text).length;
      }
    }
  }
  final pages = ((words + paragraphs * 12) / 180).ceil();
  return pages < 1 ? 1 : pages;
}

/// Convenience wrapper estimating page count for a personal [ReadingText].
int estimateBookPagesFromText(ReadingText text, Language language) =>
    estimateBookPages(ReaderDocument.fromPersonal(text), language);

String _extensionOf(String fileName) {
  var base = fileName.trim();
  final slash = base.lastIndexOf(_pathSeparatorRe);
  if (slash >= 0 && slash + 1 < base.length) {
    base = base.substring(slash + 1);
  }
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return '';
  return base.substring(dot + 1).toLowerCase();
}

/// Validates extension, rejects binary NUL bytes, and decodes UTF-8 text.
String decodeTxtBytes(PickedImportFile file) {
  final ext = _extensionOf(file.name);
  if (_lockedStoreExtensions.contains(ext)) {
    throw const ImportFailure(LibraryWording.errorLockedBook, locked: true);
  }
  if (ext != 'txt') {
    throw ImportFailure(
      LibraryWording.errorUnsupportedFormat(supportedImportFormats),
    );
  }
  if (file.bytes.contains(0)) {
    throw const ImportFailure(LibraryWording.errorInvalidText);
  }
  try {
    return utf8.decode(file.bytes, allowMalformed: false);
  } on FormatException {
    throw const ImportFailure(LibraryWording.errorInvalidText);
  }
}

/// Validates and decodes a plain-text `.txt` file into a [ParsedBook].
ParsedBook decodeTxtFile(PickedImportFile file, Language language) {
  final decoded = decodeTxtBytes(file);
  final paragraphs = parsePlainTextParagraphs(decoded);
  if (paragraphs.isEmpty) {
    throw const ImportFailure(LibraryWording.errorEmptyText);
  }

  final title = deriveBookTitleFromFileName(file.name);
  final body = paragraphs.join('\n\n');
  final estimatedPages = estimateBookPagesFromText(
    ReadingText(
      id: '${personalBookPrefix}preview',
      title: title,
      body: body,
      generated: false,
    ),
    language,
  );
  return ParsedBook(
    title: title,
    paragraphs: paragraphs,
    body: body,
    format: LibraryWording.formatTxt,
    byteSize: file.byteSize,
    estimatedPages: estimatedPages,
  );
}

/// Parses pasted text into a [ParsedBook].
ParsedBook parsePastedBook({
  required String rawText,
  String? title,
  required Language language,
}) {
  final paragraphs = parsePlainTextParagraphs(rawText);
  if (paragraphs.isEmpty) {
    throw const ImportFailure(LibraryWording.errorEmptyText);
  }

  final resolvedTitle = deriveBookTitleFromText(title, paragraphs);
  final body = paragraphs.join('\n\n');
  final byteSize = utf8.encode(rawText).length;
  final estimatedPages = estimateBookPagesFromText(
    ReadingText(
      id: '${personalBookPrefix}preview',
      title: resolvedTitle,
      body: body,
      generated: false,
    ),
    language,
  );
  return ParsedBook(
    title: resolvedTitle,
    paragraphs: paragraphs,
    body: body,
    format: LibraryWording.formatPasted,
    byteSize: byteSize,
    estimatedPages: estimatedPages,
  );
}

/// Runs the three-step import pipeline (open, read pages, check words and save).
class BookImporter {
  BookImporter({
    required this.store,
    required this.progress,
    required this.language,
    required this.clock,
    this.scannedPageReader,
    this.isWeb = kIsWeb,
    Future<void> Function()? stepYield,
  }) : _stepYield = stepYield ?? _defaultYield;

  final ReadingStore store;
  final ProgressStore progress;
  final Language language;
  final Clock clock;

  /// Reads scanned PDF pages; null where that is not built.
  final ScannedPageReader? scannedPageReader;
  final bool isWeb;
  final Future<void> Function() _stepYield;

  static Future<void> _defaultYield() => Future<void>.delayed(Duration.zero);

  Future<({ReadingText book, BookCoverage coverage})> importFile(
    PickedImportFile file, {
    required String jobId,
    void Function(ImportJobState state)? onProgress,
  }) async {
    onProgress?.call(
      ImportJobState(
        id: jobId,
        fileName: file.name,
        byteSize: file.byteSize,
        step: 1,
        stepProgress: 0.5,
      ),
    );
    await _stepYield();

    final ext = _extensionOf(file.name);
    if (_lockedStoreExtensions.contains(ext)) {
      throw const ImportFailure(LibraryWording.errorLockedBook, locked: true);
    }

    final ParsedBook parsed;
    switch (ext) {
      case 'txt':
        final decoded = decodeTxtBytes(file);
        onProgress?.call(
          ImportJobState(
            id: jobId,
            fileName: file.name,
            byteSize: file.byteSize,
            step: 2,
            stepProgress: 0.5,
          ),
        );
        await _stepYield();

        final paragraphs = parsePlainTextParagraphs(decoded);
        if (paragraphs.isEmpty) {
          throw const ImportFailure(LibraryWording.errorEmptyText);
        }
        final title = deriveBookTitleFromFileName(file.name);
        final body = paragraphs.join('\n\n');
        final estimatedPages = estimateBookPagesFromText(
          ReadingText(
            id: '${personalBookPrefix}preview',
            title: title,
            body: body,
            generated: false,
          ),
          language,
        );
        parsed = ParsedBook(
          title: title,
          paragraphs: paragraphs,
          body: body,
          format: LibraryWording.formatTxt,
          byteSize: file.byteSize,
          estimatedPages: estimatedPages,
        );
      case 'epub':
        final opened = openEpubArchive(file);
        onProgress?.call(
          ImportJobState(
            id: jobId,
            fileName: file.name,
            byteSize: file.byteSize,
            step: 2,
            stepProgress: 0.5,
          ),
        );
        await _stepYield();

        parsed = parseOpenedEpub(
          opened,
          language,
          onPageProgress: (done, total) {
            onProgress?.call(
              ImportJobState(
                id: jobId,
                fileName: file.name,
                byteSize: file.byteSize,
                step: 2,
                stepProgress: total > 0 ? done / total : 1.0,
                pagesDone: done,
                pagesTotal: total,
              ),
            );
          },
        );
      case 'docx':
        final opened = openDocxArchive(file);
        onProgress?.call(
          ImportJobState(
            id: jobId,
            fileName: file.name,
            byteSize: file.byteSize,
            step: 2,
            stepProgress: 0.5,
          ),
        );
        await _stepYield();

        parsed = parseOpenedDocx(opened, language);
      case 'pdf':
        parsed = await _readPdf(file, jobId: jobId, onProgress: onProgress);
      default:
        throw ImportFailure(
          LibraryWording.errorUnsupportedFormat(supportedImportFormats),
        );
    }

    return _checkAndSave(
      parsed: parsed,
      jobId: jobId,
      displayName: file.name,
      onProgress: onProgress,
    );
  }

  /// Opens a PDF, reads the words of its pages and, where there is a reader
  /// for them, the words of its scanned pages.
  Future<ParsedBook> _readPdf(
    PickedImportFile file, {
    required String jobId,
    void Function(ImportJobState state)? onProgress,
  }) async {
    final opened = openPdfDocument(file);
    void step2(double stepProgress, {int? done, int? total, bool? scanned}) {
      onProgress?.call(
        ImportJobState(
          id: jobId,
          fileName: file.name,
          byteSize: file.byteSize,
          step: 2,
          stepProgress: stepProgress,
          pagesDone: done,
          pagesTotal: total,
          scannedPages: scanned ?? false,
        ),
      );
    }

    step2(0.5);
    await _stepYield();

    final extraction = await extractPdfPages(
      opened,
      stepYield: _stepYield,
      onPageProgress: (done, total) =>
          step2(total > 0 ? done / total : 1.0, done: done, total: total),
    );
    final scanned = extraction.scannedPageIndexes;
    final reader = scannedPageReader;
    if (scanned.isEmpty || (reader == null && extraction.hasTextPages)) {
      return buildPdfBook(opened, extraction, language);
    }
    if (reader == null) {
      throw ImportFailure(
        isWeb
            ? LibraryWording.errorScannedOnWeb
            : LibraryWording.errorScannedUnavailable,
      );
    }

    var reading = true;
    void scannedProgress(int done) {
      final count = done.clamp(0, scanned.length);
      step2(
        count / scanned.length,
        done: count,
        total: scanned.length,
        scanned: true,
      );
    }

    scannedProgress(0);
    await _stepYield();
    final List<String> texts;
    try {
      texts = await reader.readPages(
        file.bytes,
        scanned,
        onPage: (done, total) {
          // A late report must not bring a finished job back.
          if (reading) scannedProgress(done);
        },
      );
    } on Object {
      throw const ImportFailure(LibraryWording.errorScannedFailed);
    } finally {
      reading = false;
    }
    if (texts.length != scanned.length) {
      throw const ImportFailure(LibraryWording.errorScannedFailed);
    }
    return buildPdfBook(
      opened,
      extraction,
      language,
      scannedText: {
        for (var i = 0; i < scanned.length; i++) scanned[i]: texts[i],
      },
    );
  }

  /// Fetches the page at [url] and imports what it answers with: an HTML page,
  /// a PDF, or plain text.
  Future<({ReadingText book, BookCoverage coverage})> importWebPage(
    Uri url, {
    required WebPageFetcher fetcher,
    required String jobId,
    void Function(ImportJobState state)? onProgress,
  }) async {
    void report(int step, int byteSize) {
      onProgress?.call(
        ImportJobState(
          id: jobId,
          fileName: url.host,
          byteSize: byteSize,
          step: step,
          stepProgress: 0.5,
          webPage: true,
        ),
      );
    }

    report(1, 0);
    await _stepYield();

    final FetchedWebPage page;
    try {
      page = await fetcher.fetch(url);
    } on WebPageBlockedException {
      throw const ImportFailure(LibraryWording.errorWebPageOnWeb);
    } on Object {
      throw const ImportFailure(LibraryWording.errorWebPageCouldNotOpen);
    }
    if (page.bytes.length > maxWebPageBytes) {
      throw const ImportFailure(LibraryWording.errorWebPageCouldNotOpen);
    }

    // A document fetched from the web stays under its address while it goes
    // through the file steps.
    void fileProgress(ImportJobState state) =>
        onProgress?.call(state.asWebPage(url.host));

    switch (webContentKind(page.contentType, page.bytes)) {
      case WebContentKind.pdf:
        return importFile(
          PickedImportFile(
            name: webFileName(page.url, 'pdf'),
            bytes: page.bytes,
          ),
          jobId: jobId,
          onProgress: fileProgress,
        );
      case WebContentKind.text:
        // The text file flow reads UTF-8: another named charset is turned
        // into it first.
        final charset = headerCharset(page.contentType);
        final bytes = charset == null || charset == 'utf-8' || charset == 'utf8'
            ? page.bytes
            : utf8.encode(decodeCharset(page.bytes, charset));
        return importFile(
          PickedImportFile(name: webFileName(page.url, 'txt'), bytes: bytes),
          jobId: jobId,
          onProgress: fileProgress,
        );
      case WebContentKind.html:
        report(2, page.bytes.length);
        await _stepYield();
        final parsed = parseWebPage(
          bytes: page.bytes,
          contentType: page.contentType,
          url: page.url,
          language: language,
        );
        return _checkAndSave(
          parsed: parsed,
          jobId: jobId,
          displayName: url.host,
          onProgress: onProgress,
        );
      case WebContentKind.unsupported:
        throw const ImportFailure(LibraryWording.errorWebPageUnsupported);
    }
  }

  Future<({ReadingText book, BookCoverage coverage})> importPastedText({
    required String rawText,
    String? title,
    required String jobId,
    void Function(ImportJobState state)? onProgress,
  }) async {
    final byteSize = utf8.encode(rawText).length;
    final initialName = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : LibraryWording.pasteTextTile;
    onProgress?.call(
      ImportJobState(
        id: jobId,
        fileName: initialName,
        byteSize: byteSize,
        step: 1,
        stepProgress: 0.5,
      ),
    );
    await _stepYield();

    onProgress?.call(
      ImportJobState(
        id: jobId,
        fileName: initialName,
        byteSize: byteSize,
        step: 2,
        stepProgress: 0.5,
      ),
    );
    await _stepYield();

    final parsed = parsePastedBook(
      rawText: rawText,
      title: title,
      language: language,
    );
    return _checkAndSave(
      parsed: parsed,
      jobId: jobId,
      displayName: parsed.title,
      onProgress: onProgress,
    );
  }

  Future<({ReadingText book, BookCoverage coverage})> _checkAndSave({
    required ParsedBook parsed,
    required String jobId,
    required String displayName,
    void Function(ImportJobState state)? onProgress,
  }) async {
    onProgress?.call(
      ImportJobState(
        id: jobId,
        fileName: displayName,
        byteSize: parsed.byteSize,
        step: 3,
        stepProgress: 0.5,
      ),
    );
    await _stepYield();

    final now = clock.nowMs();
    final ReadingText book;
    try {
      book = await store.add(
        now: now,
        title: parsed.title,
        author: parsed.author,
        body: parsed.body,
        chapters: parsed.chapters,
        generated: false,
        format: parsed.format,
        byteSize: parsed.byteSize,
        importedAt: now,
        estimatedPages: parsed.estimatedPages,
      );
    } on ReadingStorageFullException {
      throw const ImportFailure(LibraryWording.errorStorageFull);
    }

    final cov = coverageOfText(book, progress.words, language);
    return (book: book, coverage: cov);
  }
}
