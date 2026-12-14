import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/reader_chrome.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_page.dart';
import 'package:feature_library/src/reader_pagination.dart';
import 'package:feature_library/src/reader_playback.dart';
import 'package:feature_library/src/reader_settings_sheet.dart';
import 'package:feature_library/src/reader_word_keeper.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_audio.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// The reader's own words (menus may be English).
abstract final class ReaderTexts {
  static const close = 'Close';
  static const audioUnavailable = 'No recording for this yet.';
  static const textUnavailable = 'This text is not available.';
  static const previousPage = 'Previous page';
  static const nextPage = 'Next page';
  static const finishBook = 'Finish book';
  static const textSize = 'Text and page';
}

class TextReader extends StatefulWidget {
  static const int silentPageIdleCapMs = 2 * 60 * 1000;

  const TextReader({
    super.key,
    required this.services,
    required this.id,
    this.initialSettings,
    this.onOpenSettings,
    this.stageMax,
  });

  final Services services;
  final String id;
  final ReaderSettings? initialSettings;
  final Future<void> Function(
    ReaderSettings current,
    ValueChanged<ReaderSettings> onChanged,
  )?
  onOpenSettings;
  final int? stageMax;

  @override
  State<TextReader> createState() => _TextReaderState();
}

class _TextReaderState extends State<TextReader>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  Services get _s => widget.services;
  late final _store = ReadingStore(
    _s.storage(ReadingStore.space),
    bookFiles: _s.bookFiles,
  );
  late final _audio = ReadingAudio(_s.course);
  late final _meanings = ReaderWordMeanings(
    _s.course,
    progress: _s.progress,
    dictionary: _s.dictionary,
  );
  late final _wordKeeper = ReaderWordKeeper(
    progress: _s.progress,
    course: _s.course,
    nowMs: _s.clock.nowMs,
  );
  late final _playbackController = ReaderPlaybackController(
    services: _s,
    audio: _audio,
    silentPageIdleCapMs: TextReader.silentPageIdleCapMs,
    isMounted: () => mounted,
    getDocument: () => _doc,
    getPages: () => _pages,
    getPageIndex: () => _pageIndex,
    isShowingFin: () => _showingFin,
    isClosing: () => _closing,
    getSpeed: () => _settings.speed,
    onStateChanged: ({int? turnToPage, bool clearSelectedWord = false}) {
      if (!mounted) return;
      setState(() {
        if (clearSelectedWord) _clearSelectedWord();
        if (turnToPage != null) _setPageWithTurn(turnToPage);
      });
    },
    onSavePlace: _savePlace,
  );
  late final _settingsStore = _s.storage('leer');
  final _viewportKey = GlobalKey();
  final _met = <String>{};

  late ReaderSettings _settings;
  late final ValueNotifier<ReaderSettings> _settingsNotifier;
  late final AnimationController _paletteController = AnimationController(
    vsync: this,
    value: 1.0,
  );
  late ReaderPalette _fromPalette;
  late ReaderPalette _toPalette;
  late final AnimationController _aaController = AnimationController(
    vsync: this,
    value: 0.0,
  );
  bool _settingsOpen = false;
  ReaderDocument? _doc;
  List<ReaderPage> _pages = const [];
  int _pageIndex = 0;
  int _pageTurnId = 0;
  NocheFollowSide _pageTurnSide = NocheFollowSide.end;
  int? _pendingSavedPage;
  ({int chapterIndex, int paragraphIndex, int charOffset})? _pendingSavedAnchor;
  double? _lastWidth;
  double? _lastHeight;
  TextScaler? _lastScaler;
  ReaderSettings? _lastPaginatedSettings;

  SelectedWord? _selectedWord;
  int _wordTapSeq = 0;
  VoidCallback? _dismissSettingsSheet;
  bool _missing = false;

  void _clearSelectedWord() {
    _selectedWord = null;
    _wordTapSeq++;
  }

  bool _loading = true;
  bool _finished = false;
  bool _showingFin = false;
  bool _closing = false;
  Future<void> _settingsWrites = Future.value();
  StreamSubscription<void>? _changes;

  ReaderPalette _currentPalette(NocheMotionData motion) {
    final curve = motion.reduced ? motion.enter : motion.travel;
    final t = curve.transform(_paletteController.value);
    return ReaderPalette.lerp(_fromPalette, _toPalette, t);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _settings =
        widget.initialSettings ?? ReaderSettings.loadFrom(_settingsStore);
    _fromPalette = _settings.palette;
    _toPalette = _settings.palette;
    _settingsNotifier = ValueNotifier<ReaderSettings>(_settings);
    _changes = _s.progress.changes.listen((_) {
      if (mounted) setState(() {});
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final id = widget.id;
    ReaderDocument? doc;
    if (id.startsWith(personalBookPrefix)) {
      ReadingText? saved = _store.text(id);
      if (saved == null && _s.bookFiles != null) {
        try {
          saved = await _store.loadText(id);
        } on Object {
          if (mounted) {
            setState(() {
              _missing = true;
              _loading = false;
            });
          }
          return;
        }
        if (!mounted) return;
      }
      if (saved == null) {
        if (mounted) {
          setState(() {
            _missing = true;
            _loading = false;
          });
        }
        return;
      }
      doc = ReaderDocument.fromPersonal(saved);
    } else {
      final Book? book;
      final Map<String, dynamic> story;
      try {
        book = await _s.course.book(id);
        story = await _s.course.story(id);
      } on Object {
        if (mounted) {
          setState(() {
            _missing = true;
            _loading = false;
          });
        }
        return;
      }
      if (!mounted) return;
      if (book == null || !book.readable) {
        setState(() {
          _missing = true;
          _loading = false;
        });
        return;
      }
      doc = ReaderDocument.fromCourseBook(book, story, _s.course);
    }

    final hasContent = doc.chapters.any((c) => c.paragraphs.isNotEmpty);
    if (!hasContent) {
      if (mounted) {
        setState(() {
          _missing = true;
          _loading = false;
        });
      }
      return;
    }

    final place = _store.place(id);
    if (!mounted) return;
    setState(() {
      _doc = doc;
      _finished = place.finished;
      _pendingSavedPage = place.page;
      _pendingSavedAnchor =
          place.chapterIndex != null &&
              place.paragraphIndex != null &&
              place.charOffset != null
          ? (
              chapterIndex: place.chapterIndex!,
              paragraphIndex: place.paragraphIndex!,
              charOffset: place.charOffset!,
            )
          : null;
      _met.addAll(place.words);
      _loading = false;
      _lastWidth = null;
      _lastHeight = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _playbackController.onAppLifecycleChanged(state);
  }

  @override
  void dispose() {
    final dismiss = _dismissSettingsSheet;
    _dismissSettingsSheet = null;
    if (dismiss != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => dismiss());
    }
    WidgetsBinding.instance.removeObserver(this);
    _paletteController.dispose();
    _aaController.dispose();
    _settingsNotifier.dispose();
    unawaited(_changes?.cancel());
    _changes = null;
    _playbackController.dispose();
    super.dispose();
  }

  void _ensurePaginated(double width, double height, TextScaler textScaler) {
    final doc = _doc;
    if (doc == null || width <= 0 || height <= 0) return;
    final contentWidth = math.max(40.0, width - 56.0);
    final contentHeight = height;

    final unchanged =
        _lastWidth == contentWidth &&
        _lastHeight == contentHeight &&
        _lastScaler == textScaler &&
        _lastPaginatedSettings != null &&
        _lastPaginatedSettings!.samePaginationAs(_settings) &&
        _pages.isNotEmpty;
    if (unchanged) return;

    if (_selectedWord != null) {
      _clearSelectedWord();
    }

    final previousAnchor =
        _pages.isNotEmpty &&
            _pageIndex < _pages.length &&
            _pages[_pageIndex].slices.isNotEmpty
        ? _pages[_pageIndex].slices.first
        : null;

    final newPages = paginateDocument(
      doc: doc,
      contentWidth: contentWidth,
      contentHeight: contentHeight,
      settings: _settings,
      language: _s.course.language,
      textScaler: textScaler,
    );

    _lastWidth = contentWidth;
    _lastHeight = contentHeight;
    _lastScaler = textScaler;
    _lastPaginatedSettings = _settings;
    _pages = newPages;

    final activeSentenceId = _playbackController.activeSentenceId;
    final activeSentencePage =
        !_playbackController.playing ||
            activeSentenceId == null ||
            newPages.isEmpty
        ? null
        : recordedReaderSentences(
            doc,
            newPages,
          ).where((e) => e.sentence.id == activeSentenceId).firstOrNull;

    if (newPages.isEmpty) {
      _pageIndex = 0;
    } else if (_pendingSavedAnchor != null) {
      final anchor = _pendingSavedAnchor!;
      _pageIndex = pageForAnchor(
        newPages,
        chapterIndex: anchor.chapterIndex,
        paragraphIndex: anchor.paragraphIndex,
        charOffset: anchor.charOffset,
      );
      _pendingSavedAnchor = null;
      _pendingSavedPage = null;
    } else if (_pendingSavedPage != null) {
      _pageIndex = _pendingSavedPage!.clamp(0, newPages.length - 1);
      _pendingSavedPage = null;
    } else if (activeSentencePage != null) {
      _pageIndex = activeSentencePage.firstPage.clamp(0, newPages.length - 1);
    } else if (previousAnchor != null) {
      _pageIndex = pageForAnchor(
        newPages,
        chapterIndex: previousAnchor.chapterIndex,
        paragraphIndex: previousAnchor.paragraphIndex,
        charOffset: previousAnchor.charStart,
      );
    } else {
      _pageIndex = _pageIndex.clamp(0, newPages.length - 1);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {});
      _savePlace();
      _playbackController.beginSilentTiming();
    });
  }

  void _savePlace({bool finished = false}) {
    final doc = _doc;
    if (doc == null || _pages.isEmpty) return;
    final clampedPage = _pageIndex.clamp(0, _pages.length - 1);
    final currentPage = _pages[clampedPage];

    if (tracksReading(_s.progress)) {
      final chapter = doc.chapters[currentPage.chapterIndex];
      for (final slice in currentPage.slices) {
        final sliceText = chapter.paragraphs[slice.paragraphIndex].text
            .substring(slice.charStart, slice.charEnd);
        _met.addAll(readingWords(sliceText, language: _s.course.language));
      }
    }

    final anchorSlice = currentPage.slices.isNotEmpty
        ? currentPage.slices.first
        : null;
    final place = ReadingPlace(
      page: clampedPage,
      words: Set.of(_met),
      openedAt: _s.clock.nowMs(),
      finished: finished || _finished,
      totalPages: _pages.length,
      chapterIndex: currentPage.chapterIndex,
      paragraphIndex: anchorSlice?.paragraphIndex,
      charOffset: anchorSlice?.charStart,
    );
    unawaited(_store.savePlace(widget.id, place).catchError((Object _) {}));
  }

  void _updateSettings(ReaderSettings next) {
    if (!mounted || next == _settings) return;
    if (next.page != _settings.page) {
      final motion = NocheMotion.of(context);
      _fromPalette = _currentPalette(motion);
      _toPalette = next.palette;
      _paletteController.duration = motion.move;
      _paletteController.forward(from: 0.0);
    }
    setState(() {
      _settings = next;
      _clearSelectedWord();
    });
    _settingsNotifier.value = next;
    _settingsWrites = _settingsWrites
        .then<void>((_) => next.saveTo(_settingsStore))
        .catchError((Object _) {});
  }

  void _setPageWithTurn(int nextIndex) {
    if (_pages.isEmpty) return;
    final clamped = nextIndex.clamp(0, _pages.length - 1);
    if (clamped != _pageIndex) {
      _pageTurnSide = clamped > _pageIndex
          ? NocheFollowSide.end
          : NocheFollowSide.start;
      _pageTurnId++;
      _pageIndex = clamped;
    }
  }

  void _turnToPage(int nextIndex) {
    if (_pages.isEmpty) return;
    _playbackController.stopNarration();
    setState(() {
      _showingFin = false;
      _clearSelectedWord();
      _playbackController.clearActiveSentence();
      _setPageWithTurn(nextIndex);
    });
    _savePlace();
    _playbackController.beginSilentTiming();
  }

  void _turnForward() {
    if (_pages.isEmpty || _showingFin) return;
    if (_pageIndex >= _pages.length - 1) {
      _enterFinPage();
      return;
    }
    _turnToPage(_pageIndex + 1);
  }

  void _turnBackward() {
    if (_pages.isEmpty) return;
    if (_showingFin) {
      setState(() {
        _showingFin = false;
        _clearSelectedWord();
        _playbackController.clearActiveSentence();
        _pageTurnSide = NocheFollowSide.start;
        _pageTurnId++;
      });
      _savePlace();
      _playbackController.beginSilentTiming();
      return;
    }
    if (_pageIndex <= 0) return;
    _turnToPage(_pageIndex - 1);
  }

  void _enterFinPage() {
    if (_showingFin || _pages.isEmpty) return;
    _playbackController.stopNarration();
    setState(() {
      _finished = true;
      _showingFin = true;
      _clearSelectedWord();
      _playbackController.clearActiveSentence();
      _pageTurnSide = NocheFollowSide.end;
      _pageTurnId++;
    });
    _s.progress.markRead(widget.id);
    _savePlace(finished: true);
  }

  void _readAgain() {
    if (_pages.isEmpty) return;
    _playbackController.stopNarration();
    setState(() {
      _showingFin = false;
      _clearSelectedWord();
      _playbackController.clearActiveSentence();
      _playbackController.resetLastSentence();
      _pageTurnSide = NocheFollowSide.start;
      _pageTurnId++;
      _pageIndex = 0;
    });
    _savePlace();
    _playbackController.beginSilentTiming();
  }

  void _leaveReader(VoidCallback navigate) {
    if (_closing) return;
    _closing = true;
    _dismissSettingsSheet?.call();
    _dismissSettingsSheet = null;
    _playbackController.stopNarration();
    _savePlace();
    navigate();
  }

  void _close() => _leaveReader(_s.nav.back);

  void _goToLibrary() =>
      _leaveReader(() => _s.nav.go(const TabRoute('library')));

  Future<void> _resolveDictionaryMeaning(int seq, String token) async {
    final found = await _meanings.lookupMeaning(token);
    if (!mounted || seq != _wordTapSeq || _selectedWord == null) return;
    setState(() {
      _selectedWord = _selectedWord!.copyWith(
        meaning: found,
        meaningPending: false,
      );
    });
  }

  Future<void> _handleWordTap(
    int chapterIndex,
    int paragraphIndex,
    int charOffset,
    String token,
    Rect rectInViewport, {
    Rect? avoidRect,
  }) async {
    final seq = ++_wordTapSeq;
    final wordMatch = _audio.word(token);
    final syncMeaning = _meanings.syncMeaningOf(token);
    final pendingDict = syncMeaning == null && _meanings.hasDictionary;
    final doc = _doc;
    final paragraph =
        doc != null &&
            chapterIndex >= 0 &&
            chapterIndex < doc.chapters.length &&
            paragraphIndex >= 0 &&
            paragraphIndex < doc.chapters[chapterIndex].paragraphs.length
        ? doc.chapters[chapterIndex].paragraphs[paragraphIndex]
        : null;
    final extracted = paragraph != null
        ? extractReaderSentence(paragraph, charOffset)
        : (sentence: '', opensSentence: false);

    _playbackController.prepareForWordTap();
    setState(() {
      _selectedWord = SelectedWord(
        chapterIndex: chapterIndex,
        paragraphIndex: paragraphIndex,
        charOffset: charOffset,
        token: token,
        rectInViewport: rectInViewport,
        clipId: wordMatch?.clip,
        audioWord: wordMatch?.word,
        meaning: syncMeaning,
        meaningPending: pendingDict,
        sentence: extracted.sentence,
        opensSentence: extracted.opensSentence,
        avoidRect: avoidRect,
      );
    });

    if (pendingDict) {
      unawaited(_resolveDictionaryMeaning(seq, token));
    }

    await _playbackController.playWordClip(wordMatch);
  }

  Future<void> _learnSelectedWord(SelectedWord selected) async {
    if (selected.meaningPending) return;
    if (!_wordKeeper.canKeep ||
        _wordKeeper.stateOf(selected.token) != ReaderKeepState.notKept) {
      return;
    }
    if (!_wordKeeper.needsMeaning(selected.token, meaning: selected.meaning)) {
      final added = _wordKeeper.keep(
        word: selected.token,
        meaning: selected.meaning,
        sentence: selected.sentence,
        opensSentence: selected.opensSentence,
        sourceTitle: _doc?.title,
      );
      if (added) {
        _s.haptics.tick();
        if (mounted) setState(() {});
      }
      return;
    }

    final lang = _s.course.language;
    await showNocheSheet<void>(
      context,
      title: selected.token,
      closeLabel: NocheA11y.label(
        NocheA11y.closeSheet,
        courseWords: lang.a11yWords,
      ),
      builder: (context, close) => ReaderLearnWordMeaningSheet(
        onSubmit: (typedMeaning) {
          final added = _wordKeeper.keep(
            word: selected.token,
            meaning: selected.meaning,
            sentence: selected.sentence,
            opensSentence: selected.opensSentence,
            sourceTitle: _doc?.title,
            typedMeaning: typedMeaning,
          );
          if (added) {
            _wordTapSeq++;
            _s.haptics.tick();
            if (mounted) {
              setState(() {
                if (_selectedWord != null &&
                    _selectedWord!.token == selected.token &&
                    _selectedWord!.charOffset == selected.charOffset) {
                  _selectedWord = _selectedWord!.copyWith(
                    meaning: typedMeaning.trim(),
                    meaningPending: false,
                  );
                }
              });
            }
          }
          close();
        },
      ),
    );
  }

  void _handleBodyTapUp(
    TapUpDetails details,
    double width,
    TextDirection textDirection,
  ) {
    if (_selectedWord != null) {
      setState(_clearSelectedWord);
      return;
    }
    if (_showingFin) return;
    final fifth = width * 0.2;
    final x = details.localPosition.dx;
    if (x < fifth) {
      if (textDirection == TextDirection.rtl) {
        _turnForward();
      } else {
        _turnBackward();
      }
    } else if (x > width - fifth) {
      if (textDirection == TextDirection.rtl) {
        _turnBackward();
      } else {
        _turnForward();
      }
    }
  }

  void _handleHorizontalDragEnd(
    DragEndDetails details,
    TextDirection textDirection,
  ) {
    final vx = details.primaryVelocity ?? 0;
    if (vx.abs() < 150) return;
    final swipedLeft = vx < 0;
    final forward = textDirection == TextDirection.rtl
        ? !swipedLeft
        : swipedLeft;
    if (forward) {
      _turnForward();
    } else {
      _turnBackward();
    }
  }

  Future<void> _openSettings() async {
    if (_settingsOpen) return;
    final motion = NocheMotion.of(context);
    setState(() {
      _settingsOpen = true;
      _clearSelectedWord();
    });
    unawaited(
      _aaController.animateTo(1.0, duration: motion.quick, curve: motion.enter),
    );
    try {
      if (widget.onOpenSettings != null) {
        await widget.onOpenSettings!(_settings, _updateSettings);
        return;
      }
      final lang = _s.course.language;
      await showReaderSettingsSheet<void>(
        context,
        closeLabel: NocheA11y.label(
          NocheA11y.closeTextAndPage,
          courseWords: lang.a11yWords,
        ),
        onDismissReady: (dismiss) => _dismissSettingsSheet = dismiss,
        builder: (context, close) => ValueListenableBuilder<ReaderSettings>(
          valueListenable: _settingsNotifier,
          builder: (context, current, _) => ReaderSettingsSheet(
            settings: current,
            language: lang,
            onChanged: _updateSettings,
          ),
        ),
      );
    } finally {
      _dismissSettingsSheet = null;
      if (mounted) {
        final closeMotion = NocheMotion.of(context);
        setState(() => _settingsOpen = false);
        unawaited(
          _aaController.animateTo(
            0.0,
            duration: closeMotion.quick,
            curve: closeMotion.enter,
          ),
        );
      }
    }
  }

  Future<void> _openChapters() async {
    final doc = _doc;
    if (doc == null || _pages.isEmpty) return;
    await showReaderChaptersSheet(
      context,
      doc: doc,
      currentPages: () => _pages,
      pageIndex: _pageIndex,
      language: _s.course.language,
      onSelectPage: _turnToPage,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = _s.course.language;
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final locale = Locale(lang.code);

    return AnimatedBuilder(
      animation: _paletteController,
      builder: (context, _) {
        final motion = NocheMotion.of(context);
        final palette = _currentPalette(motion);

        final backButton = Tooltip(
          message: ReaderTexts.close,
          child: Pressable(
            key: const Key('reader-close-button'),
            disc: true,
            onPressed: _close,
            semanticLabel: NocheA11y.label(
              NocheA11y.back,
              courseWords: lang.a11yWords,
            ),
            builder: (context, _) => SizedBox(
              width: NocheSize.touch,
              height: NocheSize.touch,
              child: Center(
                child: NocheIcon(
                  NocheIcons.back,
                  size: 24,
                  strokeWidth: 2.2,
                  color: palette.chromeIcon,
                ),
              ),
            ),
          ),
        );

        if (_missing) {
          return ReaderMissingView(
            backButton: backButton,
            palette: palette,
            textDirection: textDirection,
            message: ReaderTexts.textUnavailable,
          );
        }

        if (_loading || _doc == null) {
          return Directionality(
            textDirection: textDirection,
            child: Material(
              color: palette.ground,
              child: const SizedBox.expand(),
            ),
          );
        }

        final doc = _doc!;
        final earIndex = ReaderEarIndex(
          _s.progress.words,
          lang,
          stageMax: widget.stageMax ?? _s.progress.stageMax,
          addedWords: _s.progress.addedWords,
        );

        return Directionality(
          textDirection: textDirection,
          child: Material(
            color: palette.ground,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 56,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          backButton,
                          Expanded(
                            child: Text(
                              doc.title.toUpperCase(),
                              key: const Key('reader-book-title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              locale: locale,
                              style:
                                  NocheType.forScript(
                                    NocheType.label,
                                    lang.script,
                                  ).copyWith(
                                    color: palette.label,
                                    letterSpacing: lang.script == 'Latn'
                                        ? 1.2
                                        : 0,
                                  ),
                            ),
                          ),
                          Pressable(
                            key: const Key('reader-aa-button'),
                            disc: true,
                            onPressed: _openSettings,
                            semanticLabel: NocheA11y.label(
                              NocheA11y.textAndPage,
                              courseWords: lang.a11yWords,
                            ),
                            selected: _settingsOpen ? true : null,
                            builder: (context, _) => AnimatedBuilder(
                              animation: _aaController,
                              builder: (context, _) {
                                final openT = _aaController.value;
                                return Container(
                                  key: const Key('reader-aa-button-surface'),
                                  width: NocheSize.touch,
                                  height: NocheSize.touch,
                                  alignment: AlignmentDirectional.center,
                                  decoration: BoxDecoration(
                                    color: palette.chromeIcon.withValues(
                                      alpha: palette.chromeIcon.a * openT,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    'Aa',
                                    key: const Key('reader-aa-button-label'),
                                    style: NocheType.bookTitle.copyWith(
                                      fontWeight: FontWeight.w500,
                                      fontSize: 20,
                                      height: 1,
                                      color: Color.lerp(
                                        palette.chromeIcon,
                                        palette.ground,
                                        openT,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          Pressable(
                            disc: true,
                            onPressed: _openChapters,
                            semanticLabel: NocheA11y.label(
                              NocheA11y.chapters,
                              courseWords: lang.a11yWords,
                            ),
                            builder: (context, _) => SizedBox(
                              width: NocheSize.touch,
                              height: NocheSize.touch,
                              child: Center(
                                child: NocheIcon(
                                  NocheIcons.chapters,
                                  size: 24,
                                  strokeWidth: 2.2,
                                  color: palette.chromeIcon,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final textScaler = MediaQuery.textScalerOf(context);
                        _ensurePaginated(
                          constraints.maxWidth,
                          constraints.maxHeight,
                          textScaler,
                        );
                        if (_pages.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final currentPage = _pages[_pageIndex];
                        final viewportSize = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final isLastPage = _pageIndex >= _pages.length - 1;
                        final canGoBack = _showingFin || _pageIndex > 0;
                        final selected = _showingFin ? null : _selectedWord;
                        final keepState =
                            _wordKeeper.canKeep && selected != null
                            ? _wordKeeper.stateOf(selected.token)
                            : null;
                        return Semantics(
                          container: true,
                          onIncrease: _showingFin ? null : _turnForward,
                          onDecrease: canGoBack ? _turnBackward : null,
                          customSemanticsActions: {
                            if (canGoBack)
                              const CustomSemanticsAction(
                                label: ReaderTexts.previousPage,
                              ): _turnBackward,
                            if (!_showingFin)
                              CustomSemanticsAction(
                                label: isLastPage
                                    ? ReaderTexts.finishBook
                                    : ReaderTexts.nextPage,
                              ): _turnForward,
                          },
                          child: GestureDetector(
                            key: _viewportKey,
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) => _handleBodyTapUp(
                              details,
                              constraints.maxWidth,
                              textDirection,
                            ),
                            onHorizontalDragEnd: (details) =>
                                _handleHorizontalDragEnd(
                                  details,
                                  textDirection,
                                ),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned.fill(
                                  child: NocheFollow(
                                    key: const Key('reader-page-follow'),
                                    contentKey: _pageTurnId,
                                    side: _pageTurnSide,
                                    distance: NocheMotion.page,
                                    child: SizedBox.expand(
                                      child: _showingFin
                                          ? ReaderFinPage(
                                              doc: doc,
                                              lang: lang,
                                              palette: palette,
                                              onGoToLibrary: _goToLibrary,
                                              onReadAgain: _readAgain,
                                            )
                                          : ReaderPageView(
                                              document: doc,
                                              page: currentPage,
                                              settings: _settings,
                                              palette: palette,
                                              language: lang,
                                              earIndex: earIndex,
                                              activeSentenceId:
                                                  _playbackController
                                                      .activeSentenceId,
                                              selectedWord: selected,
                                              viewportKey: _viewportKey,
                                              onWordTap:
                                                  (
                                                    c,
                                                    p,
                                                    offset,
                                                    tok,
                                                    rect, {
                                                    avoidRect,
                                                  }) => unawaited(
                                                    _handleWordTap(
                                                      c,
                                                      p,
                                                      offset,
                                                      tok,
                                                      rect,
                                                      avoidRect: avoidRect,
                                                    ),
                                                  ),
                                            ),
                                    ),
                                  ),
                                ),
                                ReaderWordBubbleOverlay(
                                  selected: selected,
                                  viewportSize: viewportSize,
                                  settings: _settings,
                                  palette: palette,
                                  language: lang,
                                  onReplay: (selected) => unawaited(
                                    _playbackController.replaySelectedWord(
                                      selected,
                                    ),
                                  ),
                                  keepState: keepState,
                                  onLearnWord: keepState != null
                                      ? () => unawaited(
                                          _learnSelectedWord(selected!),
                                        )
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  ReaderFooter(
                    doc: doc,
                    lang: lang,
                    palette: palette,
                    pages: _pages,
                    pageIndex: _pageIndex,
                    showingFin: _showingFin,
                    playing: _playbackController.playing,
                    speedLabel: _settings.speedLabel,
                    onTurnBackward: _turnBackward,
                    onTurnForward: _turnForward,
                    onRepeatSentence: () =>
                        unawaited(_playbackController.repeatSentence()),
                    onToggleListen: () =>
                        unawaited(_playbackController.toggleListen()),
                    onCycleSpeed: () => _updateSettings(_settings.cycleSpeed()),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
