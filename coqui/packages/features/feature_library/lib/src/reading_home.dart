import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/library_shelf_widgets.dart';
import 'package:feature_library/src/library_story_book_shelves.dart';
import 'package:feature_library/src/library_videos_shelf.dart';
import 'package:feature_library/src/motion.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/video_shelf.dart';
import 'package:feature_library/src/wording.dart';
import 'package:feature_library/src/write_story_sheet.dart';
import 'package:material_ui/material_ui.dart';

class ReadingHome extends StatefulWidget {
  const ReadingHome({
    super.key,
    required this.services,
    this.controller,
    this.showAddYourOwn = true,
    this.bottomClearance,
    this.generator,
    this.videoShelf,
    this.videoShelfSource,
  });

  final Services services;
  final ScrollController? controller;
  final bool showAddYourOwn;
  final double? bottomClearance;

  /// Optional pre-loaded generator (used in tests to inject deterministic plots).
  final StoryGenerator? generator;

  /// Optional pre-loaded Videos shelf data (used in tests to inject cards).
  final LibraryVideoShelfData? videoShelf;

  /// Optional contract/adapter callback supplying Videos shelf data outside `build()`.
  final LibraryVideoShelfSource? videoShelfSource;

  @override
  State<ReadingHome> createState() => _ReadingHomeState();
}

class _ReadingHomeState extends State<ReadingHome>
    with SingleTickerProviderStateMixin {
  Services get _s => widget.services;
  ReadingStore get _store =>
      ReadingStore(_s.storage(ReadingStore.space), bookFiles: _s.bookFiles);

  late List<ReadingText> _texts;
  late LibraryVideoShelfData _videoShelf;
  bool? _lastTickerEnabled;
  StreamSubscription<void>? _changes;
  StreamSubscription<String>? _placeChanges;
  StreamSubscription<void>? _videoShelfChanges;
  VideoShelfSource? _subscribedVideoShelf;
  StoryGenerator? _generator;
  bool? _canWrite;
  int _loadVersion = 0;
  bool _busy = false;
  bool _sheetOpen = false;
  String? _pendingInsertStoryId;
  String? _insertingStoryId;
  Timer? _insertTimer;
  late final AnimationController _insertController = AnimationController(
    vsync: this,
  )..addStatusListener(_handleInsertStatus);
  final ScrollController _storiesScrollController = ScrollController();
  NocheMotionData _insertMotion = NocheMotion.normal;

  void _handleInsertStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _insertingStoryId != null &&
        mounted) {
      setState(() => _insertingStoryId = null);
    }
  }

  void _subscribePlaces() {
    unawaited(_placeChanges?.cancel());
    _placeChanges = _store.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  LibraryVideoShelfData _resolveVideoShelf() {
    final explicit = widget.videoShelf;
    if (explicit != null) return explicit;
    final callback = widget.videoShelfSource;
    if (callback != null) return callback(_s);
    final source = _s.videoShelf;
    if (source == null) return LibraryVideoShelfData.empty;
    try {
      return LibraryVideoShelfData.fromContract(source.shelf);
    } on Object {
      return LibraryVideoShelfData.empty;
    }
  }

  void _syncVideoShelfSubscription() {
    final target = widget.videoShelf == null && widget.videoShelfSource == null
        ? _s.videoShelf
        : null;
    if (identical(target, _subscribedVideoShelf)) return;
    unawaited(_videoShelfChanges?.cancel());
    _videoShelfChanges = null;
    _subscribedVideoShelf = target;
    if (target != null) {
      _videoShelfChanges = target.changes.listen((_) {
        if (!mounted) return;
        _refreshVideoShelf();
      }, onError: (Object _, StackTrace _) {});
    }
  }

  void _refreshVideoShelf() {
    final nextVideoShelf = _resolveVideoShelf();
    setState(() => _videoShelf = nextVideoShelf);
  }

  @override
  void initState() {
    super.initState();
    _subscribePlaces();
    _texts = _store.texts();
    _syncVideoShelfSubscription();
    _videoShelf = _resolveVideoShelf();
    _generator = widget.generator;
    if (_generator != null) {
      _canWrite = _evaluateCanWrite(_generator!);
    } else {
      unawaited(_loadGenerator());
    }
    _subscribeProgress();
    unawaited(_refreshTextsAsync());
  }

  void _subscribeProgress() {
    unawaited(_changes?.cancel());
    _changes = _s.progress.changes.listen((_) {
      if (!mounted) return;
      _refreshState();
    });
  }

  Future<void> _loadGenerator() async {
    try {
      final loaded = await StoryGenerator.load();
      if (!mounted) return;
      // Ignore stale load if a newer generator was injected while loading.
      if (_generator != null) return;
      setState(() {
        _generator = loaded;
        _canWrite = _evaluateCanWrite(loaded);
      });
    } on Object {
      if (!mounted) return;
      setState(() => _canWrite ??= false);
    }
  }

  bool _evaluateCanWrite(StoryGenerator generator) {
    final lang = _s.course.language;
    return generator.canWrite(
      vocabulary: ReadingVocabulary(_s.progress.words, language: lang),
      due: _s.progress.due(Skill.ear),
      previous: {
        for (final text in _texts.where((t) => t.generated)) text.body,
      },
    );
  }

  Future<void> _refreshTextsAsync() async {
    if (_s.bookFiles == null) return;
    final version = ++_loadVersion;
    final loaded = await _store.loadTexts();
    if (!mounted || version != _loadVersion) return;
    final gen = _generator;
    setState(() {
      _texts = loaded;
      if (gen != null) {
        _canWrite = _evaluateCanWrite(gen);
      }
    });
  }

  void _refreshState() {
    ++_loadVersion;
    final nextTexts = _store.texts();
    final nextVideoShelf = _resolveVideoShelf();
    final gen = _generator;
    setState(() {
      _texts = nextTexts;
      _videoShelf = nextVideoShelf;
      if (gen != null) {
        _canWrite = _evaluateCanWrite(gen);
      }
    });
    unawaited(_refreshTextsAsync());
  }

  @override
  void didUpdateWidget(ReadingHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    final servicesChanged = oldWidget.services != widget.services;
    final generatorChanged = oldWidget.generator != widget.generator;
    final videoShelfChanged =
        oldWidget.videoShelf != widget.videoShelf ||
        oldWidget.videoShelfSource != widget.videoShelfSource;
    if (servicesChanged) {
      _subscribePlaces();
      _subscribeProgress();
    }
    if (generatorChanged) {
      _generator = widget.generator;
      if (_generator == null) {
        _canWrite = null;
        unawaited(_loadGenerator());
      }
    }
    if (servicesChanged || generatorChanged) {
      ++_loadVersion;
      _texts = _store.texts();
      final gen = _generator;
      if (gen != null) {
        _canWrite = _evaluateCanWrite(gen);
      }
      unawaited(_refreshTextsAsync());
    }
    if (servicesChanged || videoShelfChanged) {
      _syncVideoShelfSubscription();
      _videoShelf = _resolveVideoShelf();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final wasFirstCall = _lastTickerEnabled == null;
    final becameEnabled = _lastTickerEnabled == false && tickerEnabled;
    _lastTickerEnabled = tickerEnabled;
    if (!wasFirstCall && becameEnabled) {
      ++_loadVersion;
      _texts = _store.texts();
      _videoShelf = _resolveVideoShelf();
      final gen = _generator;
      if (gen != null) {
        _canWrite = _evaluateCanWrite(gen);
      }
      unawaited(_refreshTextsAsync());
    }
  }

  @override
  void dispose() {
    _insertTimer?.cancel();
    _insertController
      ..removeStatusListener(_handleInsertStatus)
      ..dispose();
    _storiesScrollController.dispose();
    unawaited(_changes?.cancel());
    unawaited(_placeChanges?.cancel());
    unawaited(_videoShelfChanges?.cancel());
    _videoShelfChanges = null;
    _subscribedVideoShelf = null;
    super.dispose();
  }

  Future<void> _open(ReadingText text) async {
    _s.haptics.tick();
    unawaited(_s.clips.unlock());
    await _store
        .markOpened(text.id, _s.clock.nowMs())
        .catchError((Object _) {});
    if (!mounted) return;
    _refreshState();
    _s.nav.go(BookRoute(text.id));
  }

  Future<void> _confirmRemove(ReadingText text) async {
    if (_busy ||
        _sheetOpen ||
        _pendingInsertStoryId != null ||
        _insertingStoryId != null) {
      return;
    }
    _s.haptics.tick();
    _sheetOpen = true;
    // Locked while the store works, so the sheet cannot close mid-removal.
    final dismissible = ValueNotifier<bool>(true);
    Future<bool>? removal;
    try {
      await showNocheSheet<void>(
        context,
        title: text.generated
            ? LibraryWording.removeStoryTitle
            : LibraryWording.removeBookTitle,
        dismissibleListenable: dismissible,
        builder: (context, close) => LibraryRemoveSheetBody(
          key: Key('library-remove-sheet:${text.id}'),
          title: text.title,
          lang: _s.course.language,
          dismissible: dismissible,
          onRemove: () => removal = _store.remove(text.id),
          onRemoved: close,
          onCancel: close,
        ),
      );
    } finally {
      _sheetOpen = false;
    }
    // Whatever closed the sheet, the shelf follows the store once a removal
    // was asked for: it may have finished after the sheet went.
    final pending = removal;
    if (pending != null) {
      try {
        await pending;
      } on Object {
        // The sheet already said so; the shelf reloads either way.
      }
    }
    dismissible.dispose();
    if (!mounted || pending == null) return;
    _refreshState();
  }

  Future<WriteStoryResult> _submitStoryPrompt(
    String input,
    Language lang,
  ) async {
    if (_busy) return (text: null, error: null, close: false);
    setState(() => _busy = true);
    try {
      final StoryGenerator generator;
      final StoryDraft? story;
      final trimmed = input.trim();
      try {
        generator = _generator ??= await StoryGenerator.load();
        if (!mounted) return (text: null, error: null, close: true);
        story = await generator.writeStory(
          vocabulary: ReadingVocabulary(_s.progress.words, language: lang),
          focus: trimmed.isEmpty ? const [] : trimmed.split(RegExp(r'[,،]')),
          due: _s.progress.due(Skill.ear),
          previous: {
            for (final text in _texts.where((t) => t.generated)) text.body,
          },
          rng: _s.rng,
        );
      } on Object {
        return (
          text: null,
          error: LibraryWording.storyWriteFailed,
          close: false,
        );
      }
      if (!mounted) return (text: null, error: null, close: true);
      if (story == null) {
        if (trimmed.isNotEmpty) {
          return (
            text: null,
            error: LibraryWording.noStoryMatchFocused,
            close: false,
          );
        }
        if (mounted) _refreshState();
        return (
          text: null,
          error: LibraryWording.storyWriteFailed,
          close: false,
        );
      }
      final saved = await _store.add(
        now: _s.clock.nowMs(),
        title: story.title,
        body: story.body,
        generated: true,
        isNew: true,
      );
      if (!mounted) return (text: saved, error: null, close: true);
      _pendingInsertStoryId = saved.id;
      return (text: saved, error: null, close: true);
    } on Object {
      return (text: null, error: LibraryWording.storySaveFailed, close: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _beginStoryInsertion() {
    if (!mounted) return;
    final id = _pendingInsertStoryId;
    _pendingInsertStoryId = null;
    if (id == null) return;
    if (_storiesScrollController.hasClients &&
        _storiesScrollController.offset != 0) {
      _storiesScrollController.jumpTo(0);
    }
    _insertMotion = NocheMotion.of(context);
    final totalDuration = _insertMotion.reduced
        ? _insertMotion.quick
        : LibraryMotion.shelfInsertFadeDelay + _insertMotion.move;
    setState(() {
      _insertingStoryId = id;
      ++_loadVersion;
      _texts = _store.texts();
      final gen = _generator;
      if (gen != null) {
        _canWrite = _evaluateCanWrite(gen);
      }
      _insertController.duration = totalDuration;
    });
    unawaited(_refreshTextsAsync());
    _insertController.forward(from: 0.0);
  }

  Future<void> _generate() async {
    if (_busy ||
        _sheetOpen ||
        _pendingInsertStoryId != null ||
        _insertingStoryId != null ||
        _canWrite != true) {
      return;
    }
    final lang = _s.course.language;
    _sheetOpen = true;
    final ReadingText? created;
    try {
      created = await showWriteStorySheet<ReadingText>(
        context,
        language: lang,
        onSubmit: (words) => _submitStoryPrompt(words, lang),
      );
    } finally {
      _sheetOpen = false;
    }
    if (!mounted) return;
    if (created == null) {
      _pendingInsertStoryId = null;
      return;
    }
    _insertTimer?.cancel();
    _insertTimer = Timer(LibraryMotion.shelfInsertAfter, _beginStoryInsertion);
  }

  bool _isRead(String id) =>
      _store.place(id).finished || _s.progress.hasRead(id);

  ReviewPair? _storyPair(ReadingText text) {
    final lang = _s.course.language;
    ReviewPair? fallback;
    for (final word in [
      ...readingWords(text.title, language: lang),
      ...readingWords(text.body, language: lang),
    ]) {
      final pair = _s.course.pairFor(word);
      if (pair == null) continue;
      if (word.length >= 3) return pair;
      fallback ??= pair;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final lang = _s.course.language;
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final pad = MediaQuery.paddingOf(context);
    final stories = _texts
        .where((t) => t.generated && t.id != _pendingInsertStoryId)
        .toList();
    final books = sortShelfByRecent(
      _texts.where((t) => !t.generated).toList(),
      _store.place,
    );
    final keepBook = keepReadingBook(_texts, _store.place, _s.progress.hasRead);
    final videoShelf = _videoShelf;

    final header = SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lang.englishName.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  const SizedBox(height: 4),
                  Semantics(
                    header: true,
                    child: Text(
                      LibraryWording.libraryTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NocheType.pageTitle.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.showAddYourOwn) ...[
              const SizedBox(width: 12),
              NocheLtr(
                child: NochePill.outline(
                  label: LibraryWording.addYourOwnPill,
                  onPressed: _busy
                      ? null
                      : () => _s.nav.go(const ImportRoute()),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Directionality(
      key: const Key('library-home'),
      textDirection: textDirection,
      child: ColoredBox(
        color: NocheColors.ground,
        child: DefaultTextStyle.merge(
          style: NocheType.body.copyWith(color: NocheColors.text),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              top: pad.top,
              bottom:
                  (widget.bottomClearance ?? NocheSize.aboveTabBar) +
                  pad.bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    controller: widget.controller,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        if (keepBook != null)
                          _ReadingNowShelf(
                            book: keepBook,
                            place: _store.place(keepBook.id),
                            lang: lang,
                            onContinue: _busy ? null : () => _open(keepBook),
                          ),
                        LibraryStoriesShelf(
                          hasKeepBook: keepBook != null,
                          scrollController: _storiesScrollController,
                          canWrite: _canWrite,
                          stories: stories,
                          insertingStoryId: _insertingStoryId,
                          insertController: _insertController,
                          insertMotion: _insertMotion,
                          lang: lang,
                          pictures: _s.pictures,
                          storyPair: _storyPair,
                          isRead: _isRead,
                          onGenerate: _busy ? null : _generate,
                          onOpen: _busy ? null : _open,
                          onRemove: _busy ? null : _confirmRemove,
                        ),
                        LibraryBooksShelf(
                          books: books,
                          lang: lang,
                          isRead: _isRead,
                          onOpen: _busy ? null : _open,
                          onRemove: _busy ? null : _confirmRemove,
                        ),
                        LibraryVideosShelf(
                          videoShelf: videoShelf,
                          lang: lang,
                          onOpenAllVideos: _busy
                              ? null
                              : () => _s.nav.go(const VideosRoute()),
                          onOpenVideo: _busy
                              ? null
                              : (card) {
                                  _s.haptics.tick();
                                  _s.nav.go(card.route);
                                },
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
                if (keepBook != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      12,
                      16,
                      0,
                    ),
                    child: NochePrimaryButton(
                      label: LibraryWording.continueReading,
                      small: true,
                      onPressed: _busy ? null : () => _open(keepBook),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadingNowShelf extends StatelessWidget {
  const _ReadingNowShelf({
    required this.book,
    required this.place,
    required this.lang,
    required this.onContinue,
  });

  final ReadingText book;
  final ReadingPlace place;
  final Language lang;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final prog = readingProgress(book, place, language: lang);
    final locale = Locale(lang.code);
    final chapters = book.chapters;
    final chapterCount = chapters != null && chapters.isNotEmpty
        ? chapters.length
        : 1;
    final chapterNumber = chapterCount > 1
        ? (place.chapterIndex ?? 0).clamp(0, chapterCount - 1) + 1
        : 1;
    final eyebrow = keepReadingEyebrow(
      chapter: chapterNumber,
      chapterCount: chapterCount,
    );

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: Pressable(
              onPressed: onContinue,
              builder: (context, _) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 126),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 90,
                      height: 126,
                      child: NocheCover(
                        bookId: book.id,
                        title: book.title,
                        size: NocheCoverSize.regular,
                        script: lang.script,
                        locale: locale,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: NocheLtr(
                                child: Text(
                                  eyebrow.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NocheType.label.copyWith(
                                    color: NocheColors.label,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              book.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              locale: locale,
                              style: NocheType.forScript(
                                NocheType.cardTitle.copyWith(
                                  fontSize: 20,
                                  height: 24 / 20,
                                ),
                                lang.script,
                              ).copyWith(color: NocheColors.text),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: NocheLtr(
                                child: Text(
                                  LibraryWording.keepReadingPageProgress(
                                    page: prog.page,
                                    totalPages: prog.totalPages,
                                    minutesLeft: prog.minutesLeft,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NocheType.bodySmall.copyWith(
                                    color: NocheColors.label,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            NocheProgressBar(
                              value: prog.totalPages <= 1
                                  ? 0.0
                                  : (prog.page - 1) / prog.totalPages,
                              color: NocheColors.text,
                              semanticLabel:
                                  LibraryWording.keepReadingPageSemantic(
                                    page: prog.page,
                                    totalPages: prog.totalPages,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const LibraryShelfPlank(),
        ],
      ),
    );
  }
}
