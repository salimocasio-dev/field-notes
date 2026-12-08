import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_page.dart';
import 'package:feature_library/src/reader_pagination.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/reading_audio.dart';
import 'package:material_ui/material_ui.dart';

typedef RecordedReaderSentence = ({
  int firstPage,
  int lastPage,
  ReaderSentence sentence,
});

List<RecordedReaderSentence> recordedReaderSentences(
  ReaderDocument doc,
  List<ReaderPage> pages,
) {
  if (pages.isEmpty) return const [];
  final out = <RecordedReaderSentence>[];
  final byId = <String, int>{};
  for (final page in pages) {
    final chapter = doc.chapters[page.chapterIndex];
    for (final slice in page.slices) {
      final paragraph = chapter.paragraphs[slice.paragraphIndex];
      for (final r in paragraph.sentenceRanges) {
        if (r.sentence.clipId == null) continue;
        if (r.end <= slice.charStart || r.start >= slice.charEnd) continue;
        final existingIndex = byId[r.sentence.id];
        if (existingIndex == null) {
          byId[r.sentence.id] = out.length;
          out.add((
            firstPage: page.pageIndex,
            lastPage: page.pageIndex,
            sentence: r.sentence,
          ));
        } else {
          final prev = out[existingIndex];
          out[existingIndex] = (
            firstPage: prev.firstPage,
            lastPage: math.max(prev.lastPage, page.pageIndex),
            sentence: prev.sentence,
          );
        }
      }
    }
  }
  return out;
}

typedef _WordIndex = ({
  Map<String, String> exact,
  Map<String, String> normalized,
});

class ReaderWordResolver {
  ReaderWordResolver({
    required this._course,
    required this._progress,
    required this._audio,
    required this._onEarCredit,
  });

  final CourseCatalog _course;
  final ProgressStore _progress;
  final ReadingAudio _audio;
  final VoidCallback _onEarCredit;
  late final _WordIndex _courseWordIndex = _buildCourseWordIndex();

  static void _addToWordIndex(
    String word,
    Language lang,
    Map<String, String> exact,
    Map<String, String> normalized,
  ) {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return;
    exact.putIfAbsent(trimmed.toLowerCase(), () => word);
    final exactKey = readingExactKey(trimmed, language: lang);
    if (exactKey.isNotEmpty) {
      exact.putIfAbsent(exactKey, () => word);
    }
    final norm = lang.normalize(trimmed).trim();
    if (norm.isNotEmpty) {
      normalized.putIfAbsent(norm, () => word);
    }
  }

  _WordIndex _buildCourseWordIndex() {
    final lang = _course.language;
    final exact = <String, String>{};
    final normalized = <String, String>{};
    final catalog = _course as Object;
    final review = catalog is RepasoCatalog ? catalog.repaso : null;
    for (final word in review?.words ?? const <RepasoWord>[]) {
      _addToWordIndex(word.word, lang, exact, normalized);
    }
    for (final pair in _course.pairs) {
      _addToWordIndex(pair.word, lang, exact, normalized);
    }
    for (final item in _course.levelItems) {
      _addToWordIndex(item.word, lang, exact, normalized);
    }
    return (exact: exact, normalized: normalized);
  }

  _WordIndex _progressWordIndex() {
    final lang = _course.language;
    final exact = <String, String>{};
    final normalized = <String, String>{};
    for (final existing in _progress.words) {
      _addToWordIndex(existing.w, lang, exact, normalized);
    }
    return (exact: exact, normalized: normalized);
  }

  String? _resolveFromIndex(String rawToken, _WordIndex index) {
    final lower = rawToken.toLowerCase();
    final exactHit = index.exact[lower];
    if (exactHit != null) return exactHit;
    final exactKey = readingExactKey(rawToken, language: _course.language);
    if (exactKey.isNotEmpty) {
      final keyHit = index.exact[exactKey];
      if (keyHit != null) return keyHit;
    }
    final norm = _course.language.normalize(rawToken).trim();
    if (norm.isNotEmpty) {
      final normHit = index.normalized[norm];
      if (normHit != null) return normHit;
    }
    return null;
  }

  String? _resolveKnownWordWith(String rawToken, _WordIndex progressIndex) {
    final audioWord = _audio.word(rawToken)?.word;
    if (audioWord != null && audioWord.isNotEmpty) return audioWord;
    final progressWord = _resolveFromIndex(rawToken, progressIndex);
    if (progressWord != null && progressWord.isNotEmpty) return progressWord;
    return _resolveFromIndex(rawToken, _courseWordIndex);
  }

  String? resolveKnownWord(String rawToken) =>
      _resolveKnownWordWith(rawToken, _progressWordIndex());

  void creditWord(String word) {
    _progress.heard(word);
    _onEarCredit();
  }

  void creditSentenceWords(ReaderSentence sentence) {
    final lang = _course.language;
    final index = _progressWordIndex();
    final keys = <String>{};
    for (final token in lang.tokens(sentence.text)) {
      final resolved = _resolveKnownWordWith(token.text, index);
      if (resolved != null && resolved.isNotEmpty) keys.add(resolved);
    }
    for (final key in keys) {
      creditWord(key);
    }
  }
}

class ReaderPlaybackController {
  ReaderPlaybackController({
    required this._services,
    required ReadingAudio audio,
    required this._silentPageIdleCapMs,
    required this._isMounted,
    required this._getDocument,
    required this._getPages,
    required this._getPageIndex,
    required this._isShowingFin,
    required this._isClosing,
    required this._getSpeed,
    required this._onStateChanged,
    required this._onSavePlace,
  }) {
    _wordResolver = ReaderWordResolver(
      course: _services.course,
      progress: _services.progress,
      audio: audio,
      onEarCredit: () => _hasUnsavedEarCredits = true,
    );
  }

  final Services _services;
  final int _silentPageIdleCapMs;
  final bool Function() _isMounted;
  final ReaderDocument? Function() _getDocument;
  final List<ReaderPage> Function() _getPages;
  final int Function() _getPageIndex;
  final bool Function() _isShowingFin;
  final bool Function() _isClosing;
  final double Function() _getSpeed;
  final void Function({int? turnToPage, bool clearSelectedWord})
  _onStateChanged;
  final VoidCallback _onSavePlace;

  late final ReaderWordResolver _wordResolver;

  int _playback = 0;
  bool _playing = false;
  int? _audioStartedAtMs;
  int? _silentStartedAtMs;
  int _pendingListenedMs = 0;
  bool _hasUnsavedEarCredits = false;
  String? _activeSentenceId;
  String? _lastSentenceId;
  bool _appPaused = false;

  bool get playing => _playing;
  String? get activeSentenceId => _activeSentenceId;
  String? get lastSentenceId => _lastSentenceId;

  void beginSilentTiming() {
    if (_getDocument() == null ||
        _getPages().isEmpty ||
        _playing ||
        _audioStartedAtMs != null ||
        _isShowingFin() ||
        _isClosing() ||
        _appPaused ||
        _silentStartedAtMs != null) {
      return;
    }
    _silentStartedAtMs = _services.clock.nowMs();
  }

  void stopSilentTiming() {
    final startedAt = _silentStartedAtMs;
    _silentStartedAtMs = null;
    if (startedAt == null) return;
    final elapsedMs = math.min(
      math.max(0, _services.clock.nowMs() - startedAt),
      _silentPageIdleCapMs,
    );
    if (elapsedMs > 0) {
      _pendingListenedMs += elapsedMs;
    }
  }

  void _beginAudioTiming() {
    if (_services.clips.muted) {
      _audioStartedAtMs = null;
      return;
    }
    _audioStartedAtMs = _services.clock.nowMs();
  }

  void _stopAudioTiming() {
    final startedAt = _audioStartedAtMs;
    _audioStartedAtMs = null;
    if (startedAt == null || _services.clips.muted) return;
    final elapsedMs = math.max(0, _services.clock.nowMs() - startedAt);
    if (elapsedMs > 0) {
      _pendingListenedMs += elapsedMs;
    }
  }

  void _finishAudioTiming(String clipId, {required bool played}) {
    final startedAt = _audioStartedAtMs;
    _audioStartedAtMs = null;
    if (!played || startedAt == null || _services.clips.muted) return;
    final elapsedMs = math.max(0, _services.clock.nowMs() - startedAt);
    if (elapsedMs > 0) {
      _pendingListenedMs += elapsedMs;
    } else {
      final clip = _services.course.clip(clipId);
      if (clip != null && clip.endMs > clip.startMs) {
        _pendingListenedMs += clip.endMs - clip.startMs;
      }
    }
  }

  void flushListeningProgress() {
    stopSilentTiming();
    _stopAudioTiming();
    if (_pendingListenedMs <= 0 && !_hasUnsavedEarCredits) return;
    final minutes = _pendingListenedMs / 6e4;
    _pendingListenedMs = 0;
    _hasUnsavedEarCredits = false;
    _services.progress.addLearningMinutes(minutes);
  }

  void stopNarration({bool clearActive = true}) {
    _playback++;
    if (_playing || (clearActive && _activeSentenceId != null)) {
      _playing = false;
      if (clearActive) _activeSentenceId = null;
    }
    flushListeningProgress();
    unawaited(_services.clips.stop().catchError((Object _) {}));
  }

  void clearActiveSentence() {
    _activeSentenceId = null;
  }

  void resetLastSentence() {
    _lastSentenceId = null;
  }

  void onAppLifecycleChanged(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appPaused = true;
      final wasPlaying = _playing || _activeSentenceId != null;
      stopNarration();
      if (wasPlaying && _isMounted()) {
        _onStateChanged(clearSelectedWord: false);
      }
    } else if (state == AppLifecycleState.resumed) {
      _appPaused = false;
      beginSilentTiming();
    }
  }

  Future<bool> _playPreparedClip(String clipId, int request) async {
    final missing = await _services.clips.preload([clipId]);
    if (!_isMounted() || request != _playback) return false;
    if (missing.contains(clipId)) return false;
    _beginAudioTiming();
    final played = await _services.clips.playAtRate(clipId, rate: _getSpeed());
    if (!_isMounted() || request != _playback) return false;
    _finishAudioTiming(clipId, played: played);
    return played;
  }

  Future<void> toggleListen() async {
    final doc = _getDocument();
    if (doc == null || !doc.hasAudio || _isShowingFin()) return;
    if (_playing) {
      _playback++;
      flushListeningProgress();
      unawaited(_services.clips.stop().catchError((Object _) {}));
      _playing = false;
      _onStateChanged(clearSelectedWord: false);
      beginSilentTiming();
      return;
    }

    final list = recordedReaderSentences(doc, _getPages());
    if (list.isEmpty) return;

    final pageIndex = _getPageIndex();
    var startIdx = -1;
    if (_lastSentenceId != null) {
      final idx = list.indexWhere((e) => e.sentence.id == _lastSentenceId);
      if (idx >= 0 &&
          list[idx].firstPage <= pageIndex &&
          pageIndex <= list[idx].lastPage) {
        startIdx = idx;
      }
    }
    if (startIdx < 0) {
      startIdx = list.indexWhere((e) => e.lastPage >= pageIndex);
    }
    if (startIdx < 0) startIdx = 0;

    final request = ++_playback;
    flushListeningProgress();
    _playing = true;
    _onStateChanged(clearSelectedWord: true);

    try {
      await _services.clips.unlock();
      if (!_isMounted() || request != _playback) return;
      await _services.clips.stop();
      if (!_isMounted() || request != _playback) return;

      final sentenceIds = [for (final e in list) e.sentence.id];
      for (var i = startIdx; i < sentenceIds.length; i++) {
        if (!_isMounted() || request != _playback) return;
        final currentDoc = _getDocument();
        final currentPages = _getPages();
        if (currentDoc == null) return;
        final item = recordedReaderSentences(
          currentDoc,
          currentPages,
        ).where((e) => e.sentence.id == sentenceIds[i]).firstOrNull;
        if (item == null) continue;
        final currentPageIndex = _getPageIndex();
        final nextPage =
            currentPages.isNotEmpty &&
                (currentPageIndex < item.firstPage ||
                    currentPageIndex > item.lastPage)
            ? item.firstPage
            : null;
        _activeSentenceId = item.sentence.id;
        _lastSentenceId = item.sentence.id;
        _onStateChanged(turnToPage: nextPage, clearSelectedWord: false);
        _onSavePlace();

        var played = false;
        try {
          played = await _playPreparedClip(item.sentence.clipId!, request);
        } on Object {
          _audioStartedAtMs = null;
        }
        if (!_isMounted() || request != _playback) return;
        if (played && !_services.clips.muted) {
          _wordResolver.creditSentenceWords(item.sentence);
        }
      }
    } on Object {
      // Playback failure must not count as an ear meeting or listening time.
      _audioStartedAtMs = null;
    }

    if (!_isMounted() || request != _playback) return;
    flushListeningProgress();
    _playing = false;
    _activeSentenceId = null;
    _onStateChanged(clearSelectedWord: false);
    beginSilentTiming();
  }

  Future<void> repeatSentence() async {
    final doc = _getDocument();
    if (doc == null || !doc.hasAudio || _isShowingFin()) return;
    final list = recordedReaderSentences(doc, _getPages());
    if (list.isEmpty) return;

    final pageIndex = _getPageIndex();
    var target = list
        .where((e) => e.sentence.id == _lastSentenceId)
        .firstOrNull;
    target ??= list
        .where((e) => e.firstPage <= pageIndex && pageIndex <= e.lastPage)
        .firstOrNull;
    target ??= list.where((e) => e.lastPage >= pageIndex).firstOrNull;
    target ??= list.first;

    final request = ++_playback;
    flushListeningProgress();
    _playing = true;
    final nextPage = pageIndex < target.firstPage || pageIndex > target.lastPage
        ? target.firstPage
        : null;
    _activeSentenceId = target.sentence.id;
    _lastSentenceId = target.sentence.id;
    _onStateChanged(turnToPage: nextPage, clearSelectedWord: true);
    _onSavePlace();

    try {
      await _services.clips.unlock();
      if (!_isMounted() || request != _playback) return;
      await _services.clips.stop();
      if (!_isMounted() || request != _playback) return;
      final played = await _playPreparedClip(target.sentence.clipId!, request);
      if (!_isMounted() || request != _playback) return;
      if (played && !_services.clips.muted) {
        _wordResolver.creditSentenceWords(target.sentence);
      }
    } on Object {
      // Ignore playback failures.
      _audioStartedAtMs = null;
    }

    if (!_isMounted() || request != _playback) return;
    flushListeningProgress();
    _playing = false;
    _activeSentenceId = null;
    _onStateChanged(clearSelectedWord: false);
    beginSilentTiming();
  }

  void prepareForWordTap() {
    _playback++;
    flushListeningProgress();
    _playing = false;
  }

  Future<void> playWordClip(({String clip, String? word})? wordMatch) async {
    final request = _playback;
    if (wordMatch == null) {
      await _services.clips.stop().catchError((Object _) {});
      if (_isMounted() && request == _playback) {
        beginSilentTiming();
      }
      return;
    }
    var played = false;
    try {
      await _services.clips.unlock();
      if (!_isMounted() || request != _playback) return;
      await _services.clips.stop();
      if (!_isMounted() || request != _playback) return;
      played = await _playPreparedClip(wordMatch.clip, request);
    } on Object {
      // Ignore playback failures.
      _audioStartedAtMs = null;
    }
    if (!_isMounted() || request != _playback) return;
    if (played && !_services.clips.muted) {
      final word = wordMatch.word;
      if (word != null && word.isNotEmpty) {
        _wordResolver.creditWord(word);
      }
    }
    flushListeningProgress();
    if (_isMounted() && request == _playback) {
      beginSilentTiming();
    }
  }

  Future<void> replaySelectedWord(SelectedWord selected) async {
    final clipId = selected.clipId;
    if (clipId == null) return;
    _playback++;
    flushListeningProgress();
    _playing = false;
    _onStateChanged(clearSelectedWord: false);
    await playWordClip((
      clip: clipId,
      word:
          selected.audioWord ?? _wordResolver.resolveKnownWord(selected.token),
    ));
  }

  void dispose() {
    _playback++;
    flushListeningProgress();
    unawaited(_services.clips.stop().catchError((Object _) {}));
  }
}
