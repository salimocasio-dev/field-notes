import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/book_coverage.dart';
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/entry_screen.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/web_page_parser.dart';
import 'package:feature_library/src/web_page_screen.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Full-screen importer for adding the learner's own books and texts (`ImportRoute`).
class ImportScreen extends StatefulWidget {
  const ImportScreen({
    super.key,
    required this.services,
    this.filePicker,
    this.bookFiles,
    this.scannedPageReader,
    this.webPageFetcher,
    this.shareInbox,
    this.isWeb,
    this.stepYield,
    this.initialJobs = const [],
    this.initialErrors = const [],
  });

  final Services services;
  final ImportFilePicker? filePicker;

  /// Where imported book bodies live; null falls back to [Services.bookFiles].
  final BookFileStore? bookFiles;

  /// Reads scanned PDF pages; null where that is not built (always on the web).
  final ScannedPageReader? scannedPageReader;

  /// Fetches web pages; null falls back to [Services.webPages].
  final WebPageFetcher? webPageFetcher;

  /// What other apps shared into Coquí; null where sharing is not built.
  final ShareInbox? shareInbox;

  /// Whether this is the web build; null asks the platform.
  final bool? isWeb;
  final Future<void> Function()? stepYield;
  final List<ImportJobState> initialJobs;
  final List<ImportErrorItem> initialErrors;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  Services get _s => widget.services;
  ImportFilePicker? get _filePicker => widget.filePicker ?? _s.filePicker;
  BookFileStore? get _bookFiles => widget.bookFiles ?? _s.bookFiles;
  WebPageFetcher? get _webPageFetcher => widget.webPageFetcher ?? _s.webPages;
  ReadingStore _makeStore() =>
      ReadingStore(_s.storage(ReadingStore.space), bookFiles: _bookFiles);
  late ReadingStore _store = _makeStore();
  late List<ReadingText> _books = _loadBooks();
  late final List<ImportJobState> _jobs = List<ImportJobState>.of(
    widget.initialJobs,
  );
  late final List<ImportErrorItem> _errors = List<ImportErrorItem>.of(
    widget.initialErrors,
  );
  final Map<String, BookCoverage> _coverageCache = {};
  StreamSubscription<void>? _changes;
  StreamSubscription<void>? _shares;
  Future<void> _shareQueue = Future<void>.value();
  int _jobCounter = 0;
  int _loadVersion = 0;
  bool _picking = false;

  bool get _isWeb => widget.isWeb ?? kIsWeb;

  BookCoverage _coverageFor(ReadingText book, Language lang) =>
      _coverageCache.putIfAbsent(
        book.id,
        () => coverageOfText(book, _s.progress.words, lang),
      );

  List<ReadingText> _sortBooks(List<ReadingText> all) {
    final raw = all.where((t) => !t.generated).toList();
    final indexed = [
      for (var i = 0; i < raw.length; i++)
        (index: i, book: raw[i], importedAt: raw[i].importedAt ?? 0),
    ];
    indexed.sort((a, b) {
      final byTime = b.importedAt.compareTo(a.importedAt);
      return byTime != 0 ? byTime : a.index.compareTo(b.index);
    });
    return [for (final item in indexed) item.book];
  }

  List<ReadingText> _loadBooks() => _sortBooks(_store.texts());

  Future<void> _refreshBooksAsync() async {
    if (_bookFiles == null) return;
    final version = ++_loadVersion;
    final store = _store;
    final loaded = await store.loadTexts();
    if (!mounted || version != _loadVersion || !identical(store, _store)) {
      return;
    }
    setState(() {
      _books = _sortBooks(loaded);
    });
  }

  void _listenProgress() {
    unawaited(_changes?.cancel());
    _changes = _s.progress.changes.listen((_) {
      if (mounted) {
        ++_loadVersion;
        setState(() {
          _coverageCache.clear();
          _books = _loadBooks();
        });
        unawaited(_refreshBooksAsync());
      }
    });
  }

  /// Imports what is waiting in the share inbox, and what arrives later.
  void _listenShares() {
    unawaited(_shares?.cancel());
    final inbox = widget.shareInbox;
    _shares = inbox?.arrived.listen((_) => _takeShared(inbox));
    if (inbox != null) _takeShared(inbox);
  }

  /// Taking empties the inbox, so each item is imported even if the screen
  /// closes meanwhile; one at a time, in the order shared. An item that fails
  /// never stops the ones after it.
  void _takeShared(ShareInbox inbox) {
    for (final item in inbox.takePending()) {
      _shareQueue = _shareQueue
          .then((_) => _importShared(item))
          .catchError((Object _) {});
    }
  }

  Future<void> _importShared(SharedImport item) async {
    switch (item) {
      case SharedFile(:final file):
        await _importFile(file);
      case SharedText(:final text, :final subject):
        final address = sharedWebAddress(text);
        if (address != null) {
          await _importWebPage(address);
        } else {
          await _importPasted(text: text, title: subject);
        }
    }
  }

  @override
  void initState() {
    super.initState();
    _listenProgress();
    _listenShares();
    unawaited(_refreshBooksAsync());
  }

  @override
  void didUpdateWidget(ImportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final servicesChanged = widget.services != oldWidget.services;
    final bookFilesChanged = widget.bookFiles != oldWidget.bookFiles;
    if (servicesChanged || bookFilesChanged) {
      _store = _makeStore();
      ++_loadVersion;
      _coverageCache.clear();
      _books = _loadBooks();
      if (servicesChanged) _listenProgress();
      unawaited(_refreshBooksAsync());
    }
    if (widget.shareInbox != oldWidget.shareInbox) {
      _listenShares();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      ++_loadVersion;
      _books = _loadBooks();
      unawaited(_refreshBooksAsync());
    }
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    unawaited(_shares?.cancel());
    super.dispose();
  }

  BookImporter _makeImporter() => BookImporter(
    store: _store,
    progress: _s.progress,
    language: _s.course.language,
    clock: _s.clock,
    scannedPageReader: widget.scannedPageReader,
    isWeb: _isWeb,
    stepYield: widget.stepYield,
  );

  String _nextJobId() => 'import-job-${++_jobCounter}';

  void _upsertJob(ImportJobState state) {
    if (!mounted) return;
    setState(() {
      final idx = _jobs.indexWhere((j) => j.id == state.id);
      if (idx >= 0) {
        _jobs[idx] = state;
      } else {
        _jobs.insert(0, state);
      }
    });
  }

  void _finishJobSuccess(
    String jobId, {
    required String bookId,
    required BookCoverage coverage,
  }) {
    if (!mounted) return;
    ++_loadVersion;
    setState(() {
      _jobs.removeWhere((j) => j.id == jobId);
      _coverageCache[bookId] = coverage;
      _books = _loadBooks();
    });
    unawaited(_refreshBooksAsync());
  }

  void _finishJobError(
    String jobId, {
    required String fileName,
    required String reason,
    bool locked = false,
  }) {
    if (!mounted) return;
    setState(() {
      _jobs.removeWhere((j) => j.id == jobId);
      _errors.insert(
        0,
        ImportErrorItem(
          id: jobId,
          fileName: fileName,
          reason: reason,
          locked: locked,
        ),
      );
    });
  }

  Future<void> _chooseFile() async {
    if (_picking) return;
    final picker = _filePicker;
    if (picker == null) {
      setState(() {
        _errors.removeWhere(
          (e) => e.reason == LibraryWording.errorPickerUnavailable,
        );
        _errors.insert(
          0,
          ImportErrorItem(
            id: _nextJobId(),
            fileName: LibraryWording.chooseFileButton,
            reason: LibraryWording.errorPickerUnavailable,
          ),
        );
      });
      return;
    }

    _picking = true;
    final PickedImportFile? picked;
    try {
      picked = await picker.pick(allowedExtensions: supportedImportExtensions);
    } on Object {
      _picking = false;
      if (!mounted) return;
      _finishJobError(
        _nextJobId(),
        fileName: LibraryWording.chooseFileButton,
        reason: LibraryWording.errorCouldNotOpen,
      );
      return;
    }
    _picking = false;
    if (picked == null || !mounted) return;
    await _importFile(picked);
  }

  Future<void> _importFile(PickedImportFile picked) async {
    final jobId = _nextJobId();
    final importer = _makeImporter();
    try {
      final result = await importer.importFile(
        picked,
        jobId: jobId,
        onProgress: _upsertJob,
      );
      _finishJobSuccess(
        jobId,
        bookId: result.book.id,
        coverage: result.coverage,
      );
    } on ImportFailure catch (e) {
      _finishJobError(
        jobId,
        fileName: picked.name,
        reason: e.reason,
        locked: e.locked,
      );
    } on Object {
      _finishJobError(
        jobId,
        fileName: picked.name,
        reason: LibraryWording.errorCouldNotOpen,
      );
    }
  }

  Future<void> _openPasteScreen() async {
    final result = await Navigator.of(context).push<PasteTextResult>(
      MaterialPageRoute<PasteTextResult>(
        builder: (_) => PasteTextScreen(language: _s.course.language),
      ),
    );
    if (result == null || !mounted) return;
    await _importPasted(text: result.text, title: result.title);
  }

  Future<void> _importPasted({required String text, String? title}) async {
    final jobId = _nextJobId();
    final displayName = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : LibraryWording.pasteTextTile;
    final importer = _makeImporter();
    try {
      final imported = await importer.importPastedText(
        rawText: text,
        title: title,
        jobId: jobId,
        onProgress: _upsertJob,
      );
      _finishJobSuccess(
        jobId,
        bookId: imported.book.id,
        coverage: imported.coverage,
      );
    } on ImportFailure catch (e) {
      _finishJobError(
        jobId,
        fileName: displayName,
        reason: e.reason,
        locked: e.locked,
      );
    } on Object {
      _finishJobError(
        jobId,
        fileName: displayName,
        reason: LibraryWording.errorCouldNotAdd,
      );
    }
  }

  Future<void> _openWebPageScreen() async {
    final typed = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => WebPageScreen(language: _s.course.language),
      ),
    );
    if (typed == null || !mounted) return;
    await _importWebPage(typed);
  }

  // The tile hands off to the video module's own screen (`VideosRoute`), which
  // owns link pasting, playlists and suggestions. The Library knows nothing
  // else about YouTube.
  void _openVideos() => _s.nav.go(const VideosRoute());

  Future<void> _importWebPage(String typed) async {
    final url = parseWebPageAddress(typed);
    if (url == null) {
      _finishJobError(
        _nextJobId(),
        fileName: typed.trim(),
        reason: LibraryWording.errorWebPageAddress,
      );
      return;
    }
    final fetcher = _webPageFetcher;
    if (fetcher == null) {
      _finishJobError(
        _nextJobId(),
        fileName: url.host,
        reason: _isWeb
            ? LibraryWording.errorWebPageOnWeb
            : LibraryWording.errorWebPageUnavailable,
      );
      return;
    }

    final jobId = _nextJobId();
    final importer = _makeImporter();
    try {
      final result = await importer.importWebPage(
        url,
        fetcher: fetcher,
        jobId: jobId,
        onProgress: _upsertJob,
      );
      _finishJobSuccess(
        jobId,
        bookId: result.book.id,
        coverage: result.coverage,
      );
    } on ImportFailure catch (e) {
      _finishJobError(
        jobId,
        fileName: url.host,
        reason: e.reason,
        locked: e.locked,
      );
    } on Object {
      _finishJobError(
        jobId,
        fileName: url.host,
        reason: LibraryWording.errorWebPageCouldNotOpen,
      );
    }
  }

  Future<void> _openBook(ReadingText book) async {
    _s.haptics.tick();
    unawaited(_s.clips.unlock());
    await _store
        .markOpened(book.id, _s.clock.nowMs())
        .catchError((Object _) {});
    if (!mounted) return;
    _s.nav.go(BookRoute(book.id));
  }

  @override
  Widget build(BuildContext context) {
    final lang = _s.course.language;
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final pad = MediaQuery.paddingOf(context);
    final locale = Locale(lang.code);

    final header = Padding(
      padding: EdgeInsetsDirectional.only(top: pad.top),
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 16, 0),
          child: Row(
            children: [
              Pressable(
                onPressed: () => _s.nav.back(),
                semanticLabel: LibraryWording.importClose,
                disc: true,
                builder: (context, _) => const SizedBox(
                  width: NocheSize.touch,
                  height: NocheSize.touch,
                  child: Center(
                    child: NocheIcon(
                      NocheIcons.close,
                      size: 24,
                      strokeWidth: 2.4,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    LibraryWording.importTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.pageTitle.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final body = SingleChildScrollView(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            LibraryWording.importIntro(supportedImportFormats),
            style: NocheType.body.copyWith(color: NocheColors.label),
          ),
          if (_jobs.isNotEmpty) ...[
            const SizedBox(height: 24),
            const NocheSectionLabel(
              LibraryWording.addingNowHeading,
              bottomGap: 12,
            ),
            for (var i = 0; i < _jobs.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _AddingNowCard(job: _jobs[i]),
            ],
          ],
          if (_books.isNotEmpty) ...[
            const SizedBox(height: 24),
            const NocheSectionLabel(LibraryWording.readyHeading, bottomGap: 12),
            for (var i = 0; i < _books.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _ReadyBookCard(
                book: _books[i],
                place: _store.place(_books[i].id),
                coverage: _coverageFor(_books[i], lang),
                language: lang,
                locale: locale,
                isWeb: _isWeb,
                onPressed: () => _openBook(_books[i]),
              ),
            ],
          ],
          if (_errors.isNotEmpty) ...[
            SizedBox(height: _books.isNotEmpty || _jobs.isNotEmpty ? 12 : 24),
            for (var i = 0; i < _errors.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _ImportErrorCard(error: _errors[i]),
            ],
          ],
        ],
      ),
    );

    final foot = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 12, 16, 24 + pad.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _SourceTile(
                  icon: NocheIcons.clipboard,
                  label: LibraryWording.pasteTextTile,
                  onPressed: _openPasteScreen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SourceTile(
                  icon: NocheIcons.link,
                  label: LibraryWording.webPageTile,
                  onPressed: _openWebPageScreen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SourceTile(
                  icon: NocheIcons.video,
                  label: LibraryWording.youTubeTile,
                  onPressed: _openVideos,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          NochePrimaryButton(
            label: LibraryWording.chooseFileButton,
            small: true,
            onPressed: _chooseFile,
          ),
          if (widget.shareInbox != null) ...[
            const SizedBox(height: 12),
            Text(
              LibraryWording.shareLine,
              textAlign: TextAlign.center,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
        ],
      ),
    );

    return Directionality(
      textDirection: textDirection,
      child: ColoredBox(
        color: NocheColors.ground,
        child: DefaultTextStyle.merge(
          style: NocheType.body.copyWith(color: NocheColors.text),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: body),
              foot,
            ],
          ),
        ),
      ),
    );
  }
}

class _AddingNowCard extends StatelessWidget {
  const _AddingNowCard({required this.job});

  final ImportJobState job;

  double _dashValue(int index) {
    final stepNumber = index + 1;
    if (stepNumber < job.step) return 1.0;
    if (stepNumber == job.step) return job.stepProgress.clamp(0.0, 1.0);
    return 0.0;
  }

  String _stepDetail() {
    switch (job.step) {
      case 1:
        return job.webPage
            ? LibraryWording.stepOpeningPageDetail
            : LibraryWording.stepOpeningDetail;
      case 2:
        if (job.pagesDone != null &&
            job.pagesTotal != null &&
            job.pagesTotal! > 0) {
          if (job.scannedPages) {
            return LibraryWording.stepReadingScannedPagesDetail(
              job.pagesDone!,
              job.pagesTotal!,
            );
          }
          return LibraryWording.stepReadingPagesDetail(
            job.pagesDone!,
            job.pagesTotal!,
          );
        }
        return LibraryWording.stepReadingDetail;
      default:
        return LibraryWording.stepCheckingDetail;
    }
  }

  @override
  Widget build(BuildContext context) {
    return NocheCard(
      padding: const EdgeInsetsDirectional.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  job.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                ),
              ),
              // A web page has no size until it has arrived.
              if (job.byteSize > 0) ...[
                const SizedBox(width: 16),
                Text(
                  LibraryWording.formatFileSize(job.byteSize),
                  maxLines: 1,
                  softWrap: false,
                  style: NocheType.label.copyWith(
                    letterSpacing: 0,
                    height: 20 / 12,
                    color: NocheColors.label,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: LibraryWording.stepSemanticLabel(job.step),
            readOnly: true,
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: NocheProgressBar(
                        value: _dashValue(i),
                        color: NocheColors.text,
                        trackColor: NocheColors.line,
                        height: 8,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              style: NocheType.body.copyWith(color: NocheColors.label),
              children: [
                TextSpan(
                  text: '${LibraryWording.stepOfTotal(job.step)} ',
                  style: NocheType.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: NocheColors.text,
                  ),
                ),
                TextSpan(text: _stepDetail()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadyBookCard extends StatelessWidget {
  const _ReadyBookCard({
    required this.book,
    required this.place,
    required this.coverage,
    required this.language,
    required this.locale,
    required this.isWeb,
    required this.onPressed,
  });

  final ReadingText book;
  final ReadingPlace place;
  final BookCoverage coverage;
  final Language language;
  final Locale locale;
  final bool isWeb;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final pages =
        place.totalPages ??
        book.estimatedPages ??
        estimateBookPagesFromText(book, language);
    final metaLine = LibraryWording.bookMetaLine(
      format: book.format ?? LibraryWording.formatTxt,
      pages: pages,
      chapters: book.chapters?.length,
    );
    final skippedCount = book.skippedScannedPages ?? 0;
    final warningText = skippedCount > 0
        ? LibraryWording.skippedScannedPagesWarning(skippedCount, isWeb: isWeb)
        : null;
    final semanticBase =
        '${book.title}. $metaLine. ${coverage.headline} ${coverage.phrase}';

    return NocheCard(
      padding: const EdgeInsetsDirectional.all(16),
      onPressed: onPressed,
      semanticLabel: warningText == null
          ? semanticBase
          : '$semanticBase $warningText',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NocheCover(
            bookId: book.id,
            title: book.title,
            size: NocheCoverSize.small,
            script: language.script,
            locale: locale,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  locale: locale,
                  style: NocheType.forScript(
                    NocheType.rowTitle,
                    language.script,
                  ).copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 4),
                Text(
                  metaLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
                const SizedBox(height: 12),
                BookCoverageSummary(coverage: coverage),
                if (warningText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    warningText,
                    key: Key('import-skipped-scanned-warning:${book.id}'),
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportErrorCard extends StatelessWidget {
  const _ImportErrorCard({required this.error});

  final ImportErrorItem error;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: NocheColors.text, width: 1),
        borderRadius: BorderRadius.circular(NocheSize.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          NocheIcon(
            error.locked ? NocheIcons.lock : NocheIcons.library,
            size: 24,
            color: NocheColors.text,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.rowTitle.copyWith(
                    fontSize: 15,
                    height: 20 / 15,
                    color: NocheColors.text,
                  ),
                ),
                Text(
                  error.reason,
                  style: NocheType.bodySmall.copyWith(
                    height: 18 / 13,
                    color: NocheColors.label,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One of the tiles above "Choose a file": another way to add a text.
class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final NocheIconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => Container(
        height: 64,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: NocheColors.panel,
          border: Border.all(color: NocheColors.line, width: 1),
          borderRadius: BorderRadius.circular(NocheSize.tileRadius),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NocheIcon(icon, size: 22, color: NocheColors.text),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
                height: 1,
                color: NocheColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Value returned from [PasteTextScreen] when the learner confirms pasting text.
typedef PasteTextResult = ({String? title, String text});

/// Full-screen input opened from the "Paste text" tile on [ImportScreen].
class PasteTextScreen extends StatefulWidget {
  const PasteTextScreen({super.key, required this.language});

  final Language language;

  @override
  State<PasteTextScreen> createState() => _PasteTextScreenState();
}

class _PasteTextScreenState extends State<PasteTextScreen> {
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _bodyController.addListener(_onBodyChanged);
  }

  void _onBodyChanged() {
    final next = _bodyController.text.trim().isNotEmpty;
    if (next != _hasText) {
      setState(() => _hasText = next);
    }
  }

  @override
  void dispose() {
    _bodyController.removeListener(_onBodyChanged);
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _bodyController.text;
    if (text.trim().isEmpty) return;
    final rawTitle = _titleController.text.trim();
    Navigator.of(context).pop<PasteTextResult>((
      title: rawTitle.isEmpty ? null : rawTitle,
      text: text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final courseDirection = widget.language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final inputTextStyle = entryFieldStyle(
      NocheType.forScript(NocheType.body, widget.language.script),
      NocheColors.text,
    );

    return EntryScreen(
      language: widget.language,
      title: LibraryWording.pasteScreenTitle,
      buttonLabel: LibraryWording.pasteAddButton,
      onSubmit: _hasText ? _submit : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _titleController,
            cursorColor: NocheColors.next,
            textDirection: courseDirection,
            style: inputTextStyle,
            textInputAction: TextInputAction.next,
            decoration: entryDecoration(
              labelText: LibraryWording.pasteTitleLabel,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TextField(
              controller: _bodyController,
              expands: true,
              maxLines: null,
              minLines: null,
              textAlignVertical: TextAlignVertical.top,
              cursorColor: NocheColors.next,
              textDirection: courseDirection,
              style: inputTextStyle,
              decoration: entryDecoration(
                hintText: LibraryWording.pasteBodyHint,
                alignLabelWithHint: true,
                contentPadding: const EdgeInsetsDirectional.all(16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
