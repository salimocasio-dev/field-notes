import 'dart:async';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/motion.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/story_generator.dart';
import 'package:feature_library/src/video_shelf.dart';
import 'package:feature_library/src/wording.dart';
import 'package:feature_library/src/write_story_sheet.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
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

  LibraryVideoShelfData _resolveVideoShelf() =>
      widget.videoShelf ??
      widget.videoShelfSource?.call(_s) ??
      LibraryVideoShelfData.empty;

  @override
  void initState() {
    super.initState();
    _subscribePlaces();
    _texts = _store.texts();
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
        builder: (context, close) => _RemoveSheetBody(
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

    final storiesShelf = Padding(
      key: const Key('library-stories-shelf'),
      padding: EdgeInsetsDirectional.only(
        start: 16,
        top: keepBook != null ? 24 : 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NocheSectionLabel(LibraryWording.storiesSection, bottomGap: 12),
          Stack(
            alignment: AlignmentDirectional.topStart,
            children: [
              const PositionedDirectional(
                start: 0,
                end: 0,
                top: 120,
                child: _ShelfPlank(),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 132,
                ),
                child: SingleChildScrollView(
                  controller: _storiesScrollController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _NewStorySlot(
                        canWrite: _canWrite,
                        onPressed: _busy ? null : _generate,
                      ),
                      for (final story in stories)
                        if (story.id == _insertingStoryId)
                          _InsertingStoryShelfItem(
                            controller: _insertController,
                            motion: _insertMotion,
                            storyId: story.id,
                            child: _StoryShelfItem(
                              text: story,
                              lang: lang,
                              pair: _storyPair(story),
                              pictures: _s.pictures,
                              isRead: _isRead(story.id),
                              onPressed: _busy ? null : () => _open(story),
                              onLongPress: null,
                            ),
                          )
                        else ...[
                          const SizedBox(width: 12),
                          _StoryShelfItem(
                            text: story,
                            lang: lang,
                            pair: _storyPair(story),
                            pictures: _s.pictures,
                            isRead: _isRead(story.id),
                            onPressed: _busy ? null : () => _open(story),
                            onLongPress: _busy
                                ? null
                                : () => _confirmRemove(story),
                          ),
                        ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final booksShelf = Padding(
      key: const Key('library-books-shelf'),
      padding: const EdgeInsetsDirectional.only(start: 16, top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NocheSectionLabel(LibraryWording.booksSection, bottomGap: 12),
          if (books.isEmpty) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 16, 16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: NocheLtr(
                  child: Text(
                    LibraryWording.emptyShelfBooks,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ),
              ),
            ),
            const _ShelfPlank(),
          ] else ...[
            SizedBox(
              height: 132,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < books.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      _BookShelfItem(
                        book: books[i],
                        lang: lang,
                        isRead: _isRead(books[i].id),
                        onPressed: _busy ? null : () => _open(books[i]),
                        onLongPress: _busy
                            ? null
                            : () => _confirmRemove(books[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const _ShelfPlank(),
          ],
        ],
      ),
    );

    final videosShelf = Padding(
      key: const Key('library-videos-shelf'),
      padding: const EdgeInsetsDirectional.only(start: 16, top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    LibraryWording.videosSection.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                ),
              ),
              Pressable(
                key: const Key('library-videos-entry'),
                onPressed: _busy ? null : () => _s.nav.go(const VideosRoute()),
                semanticLabel: LibraryWording.allVideos,
                builder: (context, _) => SizedBox(
                  height: NocheSize.touch,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 12,
                      end: 16,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NocheLtr(
                          child: Text(
                            LibraryWording.allVideos,
                            maxLines: 1,
                            softWrap: false,
                            style: NocheType.buttonStrong.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const NocheIcon(
                          _forwardChevronIcon,
                          size: 16,
                          color: NocheColors.text,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!videoShelf.hasSaved) ...[
            if (videoShelf.cards.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16, bottom: 10),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: NocheLtr(
                    child: Text(
                      LibraryWording.videosEmptyPrompt,
                      style: NocheType.body.copyWith(color: NocheColors.label),
                    ),
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 16, 16),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: NocheLtr(
                    child: Text(
                      LibraryWording.videosEmptyNoSuggestions,
                      style: NocheType.body.copyWith(color: NocheColors.label),
                    ),
                  ),
                ),
              ),
              const _ShelfPlank(),
            ],
          ],
          if (videoShelf.cards.isNotEmpty)
            Stack(
              alignment: AlignmentDirectional.topStart,
              children: [
                const PositionedDirectional(
                  start: 0,
                  end: 0,
                  top: 120,
                  child: _ShelfPlank(),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 132,
                  ),
                  child: SingleChildScrollView(
                    key: const Key('library-videos-scroll'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsetsDirectional.only(end: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < videoShelf.cards.length; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          _VideoShelfCard(
                            card: videoShelf.cards[i],
                            lang: lang,
                            onPressed: _busy
                                ? null
                                : () {
                                    _s.haptics.tick();
                                    _s.nav.go(videoShelf.cards[i].route);
                                  },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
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
                        storiesShelf,
                        booksShelf,
                        videosShelf,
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

/// Bookcase shelf plank (`Noche-Biblioteca-Cerrado.dc.html`): 4 of `line` with
/// top-start radius 2 on 8 of `chip` with bottom-start radius 4, running from
/// 16 at the start to the screen's end edge.
class _ShelfPlank extends StatelessWidget {
  const _ShelfPlank();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 4,
          decoration: const BoxDecoration(
            color: NocheColors.line,
            borderRadius: BorderRadiusDirectional.only(
              topStart: Radius.circular(2),
            ),
          ),
        ),
        Container(
          height: 8,
          decoration: const BoxDecoration(
            color: NocheColors.chip,
            borderRadius: BorderRadiusDirectional.only(
              bottomStart: Radius.circular(4),
            ),
          ),
        ),
      ],
    ),
  );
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
          const _ShelfPlank(),
        ],
      ),
    );
  }
}

class _DashedSlotBorderPainter extends CustomPainter {
  const _DashedSlotBorderPainter({
    required this.color,
    required this.textDirection,
  });

  static const double _strokeWidth = 1;
  static const double _dashLength = 4;
  static const double _gapLength = 3;

  final Color color;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = _strokeWidth / 2;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      (size.width - _strokeWidth).clamp(0, double.infinity),
      (size.height - _strokeWidth).clamp(0, double.infinity),
    );
    const radius = BorderRadiusDirectional.only(
      topStart: Radius.circular(12),
      topEnd: Radius.circular(12),
      bottomStart: Radius.circular(2),
      bottomEnd: Radius.circular(2),
    );
    final rrect = radius.resolve(textDirection).toRRect(rect);
    final source = Path()..addRRect(rrect);
    final dashed = Path();
    for (final ui.PathMetric metric in source.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + _dashLength).clamp(0.0, metric.length);
        dashed.addPath(metric.extractPath(dist, next), Offset.zero);
        dist += _dashLength + _gapLength;
      }
    }
    canvas.drawPath(
      dashed,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _strokeWidth,
    );
  }

  @override
  bool shouldRepaint(_DashedSlotBorderPainter old) =>
      old.color != color || old.textDirection != textDirection;
}

class _NewStorySlot extends StatefulWidget {
  const _NewStorySlot({required this.canWrite, required this.onPressed});

  /// `null` while the initial `StoryGenerator` load is pending (rendered locked
  /// and snaps directly without animation once resolved).
  final bool? canWrite;
  final VoidCallback? onPressed;

  @override
  State<_NewStorySlot> createState() => _NewStorySlotState();
}

class _NewStorySlotState extends State<_NewStorySlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_handleStatus);

  bool _transitioning = false;
  bool _fromOpen = false;
  bool _toOpen = false;
  NocheMotionData _activeMotion = NocheMotion.normal;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _transitioning && mounted) {
      setState(() => _transitioning = false);
    }
  }

  @override
  void didUpdateWidget(_NewStorySlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prev = oldWidget.canWrite;
    final next = widget.canWrite;
    if (prev != null && next != null && prev != next) {
      _activeMotion = NocheMotion.of(context);
      _fromOpen = prev;
      _toOpen = next;
      _transitioning = true;
      _controller.duration = LibraryMotion.slotFade(_activeMotion);
      _controller.forward(from: 0.0);
    } else if (prev == null && next != null) {
      _transitioning = false;
      _fromOpen = next;
      _toOpen = next;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  Widget _buildLocked(TextDirection textDirection) => SizedBox(
    key: const Key('library-slot-locked'),
    width: 132,
    height: 120,
    child: CustomPaint(
      painter: _DashedSlotBorderPainter(
        color: NocheColors.line,
        textDirection: textDirection,
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: NocheIcon(
                NocheIcons.lock,
                size: 22,
                color: NocheColors.label,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: NocheLtr(
                child: Text(
                  LibraryWording.newStoryLocked,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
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

  Widget _buildOpen(TextDirection textDirection) => Pressable(
    key: const Key('library-write-story'),
    onPressed: widget.onPressed,
    semanticLabel: LibraryWording.newStoryOpen,
    builder: (context, _) => SizedBox(
      width: 132,
      height: 120,
      child: CustomPaint(
        painter: _DashedSlotBorderPainter(
          color: NocheColors.label,
          textDirection: textDirection,
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const ExcludeSemantics(
                child: NocheIcon(
                  NocheIcons.plus,
                  size: 22,
                  strokeWidth: 2.5,
                  color: NocheColors.text,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: NocheLtr(
                  child: Text(
                    LibraryWording.newStoryOpen,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final isOpen = widget.canWrite ?? false;

    if (!_transitioning) {
      return SizedBox(
        width: 132,
        height: 120,
        child: isOpen
            ? Opacity(
                key: const ValueKey('library-slot-open-opacity'),
                opacity: 1.0,
                child: _buildOpen(textDirection),
              )
            : Opacity(
                key: const ValueKey('library-slot-locked-opacity'),
                opacity: 1.0,
                child: _buildLocked(textDirection),
              ),
      );
    }

    return SizedBox(
      width: 132,
      height: 120,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value.clamp(0.0, 1.0);
          final outOpacity = (1.0 - _activeMotion.exit.transform(t)).clamp(
            0.0,
            1.0,
          );
          final inOpacity = _activeMotion.enter.transform(t).clamp(0.0, 1.0);

          final lockedOpacity = _toOpen ? outOpacity : inOpacity;
          final openOpacity = _toOpen ? inOpacity : outOpacity;

          final lockedLayer = Positioned.fill(
            child: IgnorePointer(
              ignoring: _toOpen,
              child: ExcludeSemantics(
                excluding: _toOpen,
                child: Opacity(
                  key: const ValueKey('library-slot-locked-opacity'),
                  opacity: lockedOpacity,
                  child: _buildLocked(textDirection),
                ),
              ),
            ),
          );

          final openLayer = Positioned.fill(
            child: IgnorePointer(
              ignoring: !_toOpen,
              child: ExcludeSemantics(
                excluding: !_toOpen,
                child: Opacity(
                  key: const ValueKey('library-slot-open-opacity'),
                  opacity: openOpacity,
                  child: _buildOpen(textDirection),
                ),
              ),
            ),
          );

          return Stack(
            children: _fromOpen
                ? [openLayer, lockedLayer]
                : [lockedLayer, openLayer],
          );
        },
      ),
    );
  }
}

class _InsertingStoryShelfItem extends StatelessWidget {
  const _InsertingStoryShelfItem({
    required this.controller,
    required this.motion,
    required this.storyId,
    required this.child,
  });

  final Animation<double> controller;
  final NocheMotionData motion;
  final String storyId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, builtChild) {
        final double widthFactor;
        final double opacity;
        final t = controller.value.clamp(0.0, 1.0);

        if (motion.reduced) {
          widthFactor = 1.0;
          opacity = motion.enter.transform(t).clamp(0.0, 1.0);
        } else {
          final totalUs = (LibraryMotion.shelfInsertFadeDelay + motion.move)
              .inMicroseconds
              .toDouble();
          final elapsedUs = t * totalUs;
          final moveUs = motion.move.inMicroseconds.toDouble();
          final fadeDelayUs = LibraryMotion.shelfInsertFadeDelay.inMicroseconds
              .toDouble();

          final rawWidth = moveUs <= 0
              ? 1.0
              : (elapsedUs / moveUs).clamp(0.0, 1.0);
          widthFactor = motion.travel.transform(rawWidth).clamp(0.0, 1.0);

          if (elapsedUs <= fadeDelayUs) {
            opacity = 0.0;
          } else if (moveUs <= 0) {
            opacity = 1.0;
          } else {
            final rawOpacity = ((elapsedUs - fadeDelayUs) / moveUs).clamp(
              0.0,
              1.0,
            );
            opacity = motion.enter.transform(rawOpacity).clamp(0.0, 1.0);
          }
        }

        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: widthFactor,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Opacity(
                key: ValueKey('library-story-insert-opacity:$storyId'),
                opacity: opacity,
                child: builtChild,
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

class _ReadBadge extends StatelessWidget {
  const _ReadBadge({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) => Container(
    key: Key('library-read-badge:$id'),
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: NocheColors.ground,
      border: Border.all(color: NocheColors.line, width: 1),
      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
    ),
    child: NocheLtr(
      child: Text(
        LibraryWording.readBadge,
        maxLines: 1,
        softWrap: false,
        style: NocheType.labelStrong.copyWith(color: NocheColors.text),
      ),
    ),
  );
}

class _StoryShelfItem extends StatelessWidget {
  const _StoryShelfItem({
    required this.text,
    required this.lang,
    required this.pair,
    required this.pictures,
    required this.isRead,
    required this.onPressed,
    required this.onLongPress,
  });

  final ReadingText text;
  final Language lang;
  final ReviewPair? pair;
  final PictureSource pictures;
  final bool isRead;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  static const _pictureRadius = BorderRadiusDirectional.only(
    topStart: Radius.circular(12),
    topEnd: Radius.circular(12),
    bottomStart: Radius.circular(2),
    bottomEnd: Radius.circular(2),
  );

  @override
  Widget build(BuildContext context) {
    final locale = Locale(lang.code);
    final titleStyle = NocheType.forScript(
      NocheType.button.copyWith(height: 18 / 14),
      lang.script,
    ).copyWith(color: NocheColors.text);

    final Widget visual;
    final matchedPair = pair;
    if (matchedPair != null) {
      visual = ExcludeSemantics(
        child: NocheLtr(
          child: SizedBox(
            width: 104,
            height: 120,
            child: ClipRRect(
              borderRadius: _pictureRadius,
              child: ColoredBox(
                color: NocheColors.panel,
                child: OverflowBox(
                  minWidth: 226,
                  maxWidth: 226,
                  minHeight: 120,
                  maxHeight: 120,
                  child: pictures.of(
                    PictureRef.of(matchedPair, matchedPair.yes),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      visual = ExcludeSemantics(
        child: Container(
          width: 104,
          height: 120,
          decoration: const BoxDecoration(
            color: NocheColors.panel,
            border: Border.fromBorderSide(
              BorderSide(color: NocheColors.line, width: 1),
            ),
            borderRadius: _pictureRadius,
          ),
          alignment: AlignmentDirectional.center,
          child: const NocheIcon(
            NocheIcons.library,
            size: 28,
            color: NocheColors.label,
          ),
        ),
      );
    }

    final tileVisual = Stack(
      children: [
        visual,
        if (text.isNew)
          PositionedDirectional(
            start: 8,
            top: 8,
            child: ExcludeSemantics(
              child: Container(
                key: Key('library-story-new-tag:${text.id}'),
                height: 24,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 8),
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  color: NocheColors.ground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: NocheLtr(
                  child: Text(
                    LibraryWording.newStoryTag.toUpperCase(),
                    maxLines: 1,
                    softWrap: false,
                    style: NocheType.labelStrong.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (isRead)
          PositionedDirectional(
            start: 8,
            bottom: 8,
            child: ExcludeSemantics(child: _ReadBadge(id: text.id)),
          ),
      ],
    );

    final semanticParts = <String>[
      text.title,
      if (text.isNew) LibraryWording.newStoryTag,
      if (isRead) LibraryWording.readBadge,
    ];

    return _RemovableShelfItem(
      onLongPress: onLongPress,
      child: Pressable(
        key: ValueKey('library-book:${text.id}'),
        onPressed: onPressed,
        semanticLabel: semanticParts.join(', '),
        builder: (context, _) => SizedBox(
          width: 104,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              tileVisual,
              const SizedBox(height: 20),
              Text(
                text.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                locale: locale,
                style: titleStyle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookShelfItem extends StatelessWidget {
  const _BookShelfItem({
    required this.book,
    required this.lang,
    required this.isRead,
    required this.onPressed,
    required this.onLongPress,
  });

  final ReadingText book;
  final Language lang;
  final bool isRead;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tall = nocheStableHash(book.id).isEven;
    final width = tall ? 96.0 : 90.0;
    final height = tall ? 132.0 : 120.0;
    final locale = Locale(lang.code);

    return _RemovableShelfItem(
      onLongPress: onLongPress,
      child: Pressable(
        key: ValueKey('library-book:${book.id}'),
        onPressed: onPressed,
        semanticLabel: isRead
            ? '${book.title}, ${LibraryWording.readBadge}'
            : book.title,
        builder: (context, _) => SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: NocheCover(
                  bookId: book.id,
                  title: book.title,
                  size: NocheCoverSize.regular,
                  script: lang.script,
                  locale: locale,
                ),
              ),
              if (isRead)
                PositionedDirectional(
                  start: 6,
                  bottom: 6,
                  child: ExcludeSemantics(child: _ReadBadge(id: book.id)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Holding a shelf item opens the remove sheet; a screen reader gets the same
/// as a "Remove from library" action on the item.
class _RemovableShelfItem extends StatelessWidget {
  const _RemovableShelfItem({required this.onLongPress, required this.child});

  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final action = onLongPress;
    if (action == null) return child;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: LibraryWording.removeFromLibrary):
            action,
      },
      child: GestureDetector(onLongPress: action, child: child),
    );
  }
}

/// The remove sheet's body: what goes, then Cancel and Remove. Remove waits
/// for the store; a failure keeps the sheet open with one line saying so.
class _RemoveSheetBody extends StatefulWidget {
  const _RemoveSheetBody({
    super.key,
    required this.title,
    required this.lang,
    required this.dismissible,
    required this.onRemove,
    required this.onRemoved,
    required this.onCancel,
  });

  final String title;
  final Language lang;

  /// Set false while removing, so the sheet cannot be closed mid-removal.
  final ValueNotifier<bool> dismissible;
  final Future<bool> Function() onRemove;
  final VoidCallback onRemoved;
  final VoidCallback onCancel;

  @override
  State<_RemoveSheetBody> createState() => _RemoveSheetBodyState();
}

class _RemoveSheetBodyState extends State<_RemoveSheetBody> {
  bool _removing = false;
  String? _error;

  Future<void> _remove() async {
    if (_removing) return;
    setState(() {
      _removing = true;
      _error = null;
    });
    widget.dismissible.value = false;
    try {
      await widget.onRemove();
      if (!mounted) return;
      widget.dismissible.value = true;
      widget.onRemoved();
    } on Object {
      if (!mounted) return;
      widget.dismissible.value = true;
      setState(() {
        _removing = false;
        _error = LibraryWording.removeFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleStyle = NocheType.forScript(
      NocheType.cardTitle,
      widget.lang.script,
    ).copyWith(color: NocheColors.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          locale: Locale(widget.lang.code),
          style: titleStyle,
        ),
        const SizedBox(height: 8),
        NocheLtr(
          child: Semantics(
            liveRegion: _error != null,
            child: Text(
              _error ?? LibraryWording.removeBody,
              style: NocheType.body.copyWith(
                color: _error == null ? NocheColors.label : NocheColors.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        NocheLtr(
          child: Row(
            children: [
              NocheOutlineButton(
                key: const Key('library-remove-cancel'),
                label: LibraryWording.cancel,
                expand: false,
                onPressed: _removing ? null : widget.onCancel,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NochePrimaryButton(
                  key: const Key('library-remove-confirm'),
                  label: LibraryWording.removeButton,
                  small: true,
                  onPressed: _removing ? null : () => unawaited(_remove()),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

const NocheIconData _forwardChevronIcon = NocheIconData(
  [NocheIconShape('M9 5l7 7-7 7')],
  strokeWidth: 2.4,
  matchTextDirection: true,
);

const NocheIconData _playlistIcon = NocheIconData([
  NocheIconShape('M4 7h11M4 12h11M4 17h7'),
  NocheIconShape('M17 14v6l4-3z', fill: true, stroke: false),
], strokeWidth: 2);

class _VideoShelfCard extends StatelessWidget {
  const _VideoShelfCard({
    required this.card,
    required this.lang,
    required this.onPressed,
  });

  final LibraryVideoCard card;
  final Language lang;
  final VoidCallback? onPressed;

  static const _thumbRadius = BorderRadiusDirectional.only(
    topStart: Radius.circular(10),
    topEnd: Radius.circular(10),
    bottomStart: Radius.circular(3),
    bottomEnd: Radius.circular(3),
  );

  @override
  Widget build(BuildContext context) {
    final isVideo = card.kind == LibraryVideoKind.video;
    final showPlaylistCount =
        !isVideo && card.videoCount != null && card.videoCount! > 0;
    final durationText = isVideo
        ? LibraryWording.videoDurationBadge(
            durationSeconds: card.durationSeconds,
            totalMinutes: card.effectiveTotalMinutes,
          )
        : '';
    final progressFraction = card.progressFraction;
    final thumbnailUrl = card.thumbnailUrl;
    final metaLine = isVideo
        ? LibraryWording.videoMeta(
            watchedMinutes: card.effectiveWatchedMinutes,
            totalMinutes: card.effectiveTotalMinutes,
          )
        : card.suggested
        ? LibraryWording.suggestedPlaylistMeta(
            cefrLevel: card.cefrLevel,
            accent: card.accent,
          )
        : LibraryWording.savedPlaylistMeta(
            watchedCount: card.watchedCount,
            videoCount: card.videoCount,
          );
    final locale = Locale(lang.code);
    final fallbackTitle = isVideo
        ? LibraryWording.savedVideoFallbackTitle
        : LibraryWording.savedPlaylistFallbackTitle;
    final effectiveTitle = card.hasTitle ? card.title.trim() : fallbackTitle;

    return Pressable(
      key: ValueKey('library-video:${card.id}'),
      onPressed: onPressed,
      semanticLabel: '$effectiveTitle, $metaLine',
      builder: (context, _) => SizedBox(
        width: 213,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: LibraryWording.videoThumbnailSemantic,
              image: true,
              child: SizedBox(
                width: 213,
                height: 120,
                child: ClipRRect(
                  borderRadius: _thumbRadius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: NocheColors.panel),
                      if (thumbnailUrl != null)
                        Image.network(
                          thumbnailUrl,
                          key: ValueKey('library-video-thumb:${card.id}'),
                          width: 213,
                          height: 120,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              _VideoThumbnailFallback(
                                cardId: card.id,
                                showPlayMark: !isVideo,
                                playlistOverlayWidth: showPlaylistCount
                                    ? 66
                                    : 0,
                              ),
                        )
                      else
                        _VideoThumbnailFallback(
                          cardId: card.id,
                          showPlayMark: !isVideo,
                          playlistOverlayWidth: showPlaylistCount ? 66 : 0,
                        ),
                      if (isVideo)
                        Center(child: _VideoPlayMark(cardId: card.id)),
                      if (isVideo && durationText.isNotEmpty)
                        PositionedDirectional(
                          end: 6,
                          bottom: 9,
                          child: Container(
                            key: ValueKey('library-video-duration:${card.id}'),
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: NocheColors.ground.withValues(alpha: 0.86),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: NocheLtr(
                              child: Text(
                                durationText,
                                maxLines: 1,
                                softWrap: false,
                                style: NocheType.label.copyWith(
                                  letterSpacing: 0,
                                  color: NocheColors.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (isVideo &&
                          progressFraction != null &&
                          progressFraction > 0)
                        PositionedDirectional(
                          start: 0,
                          end: 0,
                          bottom: 0,
                          height: 4,
                          child: ColoredBox(
                            key: ValueKey('library-video-progress:${card.id}'),
                            color: NocheColors.text.withValues(alpha: 0.28),
                            child: FractionallySizedBox(
                              alignment: AlignmentDirectional.centerStart,
                              widthFactor: progressFraction,
                              child: const ColoredBox(color: NocheColors.next),
                            ),
                          ),
                        ),
                      if (showPlaylistCount)
                        PositionedDirectional(
                          top: 0,
                          bottom: 0,
                          end: 0,
                          width: 66,
                          child: ColoredBox(
                            key: ValueKey(
                              'library-video-playlist-count:${card.id}',
                            ),
                            color: NocheColors.ground.withValues(alpha: 0.80),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                NocheLtr(
                                  child: Text(
                                    '${card.videoCount}',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: NocheType.rowTitle.copyWith(
                                      color: NocheColors.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const NocheIcon(
                                  _playlistIcon,
                                  size: 20,
                                  color: NocheColors.text,
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: NocheColors.line,
                                width: 1,
                              ),
                              borderRadius: _thumbRadius,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (card.hasTitle)
              Text(
                card.title.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                locale: locale,
                style: NocheType.forScript(
                  NocheType.button.copyWith(height: 18 / 14),
                  lang.script,
                ).copyWith(color: NocheColors.text),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: NocheLtr(
                  child: Text(
                    fallbackTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.button.copyWith(
                      height: 18 / 14,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: NocheLtr(
                child: Text(
                  metaLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.label.copyWith(
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                    color: NocheColors.label,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoPlayMark extends StatelessWidget {
  const _VideoPlayMark({required this.cardId});

  final String cardId;

  @override
  Widget build(BuildContext context) => Container(
    key: ValueKey('library-video-play-mark:$cardId'),
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: NocheColors.ground.withValues(alpha: 0.74),
      shape: BoxShape.circle,
    ),
    alignment: AlignmentDirectional.center,
    child: const NocheIcon(NocheIcons.play, size: 16, color: NocheColors.text),
  );
}

class _VideoThumbnailFallback extends StatelessWidget {
  const _VideoThumbnailFallback({
    required this.cardId,
    required this.showPlayMark,
    required this.playlistOverlayWidth,
  });

  final String cardId;
  final bool showPlayMark;
  final double playlistOverlayWidth;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: ValueKey('library-video-thumb-fallback:$cardId'),
    color: NocheColors.panel,
    child: showPlayMark
        ? Padding(
            padding: EdgeInsetsDirectional.only(end: playlistOverlayWidth),
            child: Center(child: _VideoPlayMark(cardId: cardId)),
          )
        : const SizedBox.expand(),
  );
}
