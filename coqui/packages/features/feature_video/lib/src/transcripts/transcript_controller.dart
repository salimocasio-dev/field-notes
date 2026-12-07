/// Shared transcript, word-card, and heard-word state for portrait and
/// sideways [VideoScreen] layouts.
library;

import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/heard_words.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/transcripts/transcript_word_card.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Reads a bundled transcript asset; null when there is none.
typedef TranscriptAssetLoader = Future<String?> Function(String path);

/// State of on-demand subtitle generation.
enum TranscriptAutoState { idle, loading, failed, capReached }

/// Owns the active subtitle cues, open word card, editor state, and
/// continuous-playback heard-word tracker for one [VideoScreen] session so
/// rotating between upright and sideways preserves all transcript state.
class TranscriptController extends ChangeNotifier {
  TranscriptController({
    required this._services,
    required this._videoId,
    required this._position,
    this._playback,
    this._bundledAsset,
    this._loadAsset,
    this._provider,
    this._autoEnabled = kEnableAutoTranscripts,
    this._autoFetch = false,
  }) {
    _store = TranscriptStore(_services.storage(videoStorageSpace));
    _lookup = WordLookup.fromServices(_services.progress, _services.course);
    _keeper = WordKeeper(
      progress: _services.progress,
      course: _services.course,
      nowMs: _services.clock.nowMs,
    );
    _heardTracker = SubtitleHeardTracker(
      course: _services.course,
      progress: _services.progress,
    );
    _position.addListener(_onPosition);
    _playback?.addListener(_onPlaybackSample);
    _load();
  }

  Services _services;
  String _videoId;
  ValueListenable<double> _position;
  ValueListenable<PlaybackSample?>? _playback;
  String? _bundledAsset;
  TranscriptAssetLoader? _loadAsset;
  AutoTranscriptProvider? _provider;
  bool _autoEnabled;
  bool _autoFetch;

  late TranscriptStore _store;
  late WordLookup _lookup;
  late WordKeeper _keeper;
  late SubtitleHeardTracker _heardTracker;

  final TextEditingController field = TextEditingController();
  final TextEditingController meaning = TextEditingController();
  final FocusNode meaningFocus = FocusNode();

  String? _userRaw;
  List<Cue> _bundled = const [];
  List<Cue> _user = const [];
  int _current = -1;
  bool _editing = false;
  bool _confirmingRemove = false;
  String? _editorNote;
  TranscriptOpenCard? _card;
  bool _askingMeaning = false;
  bool _meaningMissing = false;
  double _buttonHeight = 0;
  TranscriptAutoState _auto = TranscriptAutoState.idle;
  int _loadToken = 0;
  bool _disposed = false;

  Services get services => _services;
  String get videoId => _videoId;
  List<Cue> get cues => _user.isNotEmpty ? _user : _bundled;
  String? get userRaw => _userRaw;
  int get currentIndex => _current;

  /// The cue index to display in sideways mode: prefers the currently playing
  /// cue, falling back to the open word card's line when playback is paused
  /// outside an active cue.
  int get displayCueIndex {
    final active = cues;
    if (_current >= 0 && _current < active.length) {
      return _current;
    }
    final open = _card;
    if (open != null && open.lineIndex >= 0 && open.lineIndex < active.length) {
      return open.lineIndex;
    }
    return -1;
  }

  TranscriptOpenCard? get card => _card;
  WordLookup get lookup => _lookup;
  WordKeeper get keeper => _keeper;
  bool get editing => _editing;
  bool get confirmingRemove => _confirmingRemove;
  String? get editorNote => _editorNote;
  bool get askingMeaning => _askingMeaning;
  bool get meaningMissing => _meaningMissing;
  double get buttonHeight => _buttonHeight;
  TranscriptAutoState get autoState => _auto;
  bool get canGenerate => _autoEnabled && _provider != null && cues.isEmpty;

  /// Updates controller inputs when the owning widget updates without
  /// disposing loaded state unless the video or bundled track changed.
  void configure({
    required Services services,
    required String videoId,
    required ValueListenable<double> position,
    ValueListenable<PlaybackSample?>? playback,
    String? bundledAsset,
    TranscriptAssetLoader? loadAsset,
    AutoTranscriptProvider? provider,
    bool autoEnabled = kEnableAutoTranscripts,
    bool autoFetch = false,
  }) {
    final oldServices = _services;
    final oldVideoId = _videoId;
    final oldPosition = _position;
    final oldPlayback = _playback;
    final oldBundledAsset = _bundledAsset;
    final oldProvider = _provider;
    final oldAutoEnabled = _autoEnabled;
    final oldAutoFetch = _autoFetch;

    _services = services;
    _videoId = videoId;
    _position = position;
    _playback = playback;
    _bundledAsset = bundledAsset;
    _loadAsset = loadAsset;
    _provider = provider;
    _autoEnabled = autoEnabled;
    _autoFetch = autoFetch;

    if (oldPosition != _position) {
      oldPosition.removeListener(_onPosition);
      _position.addListener(_onPosition);
    }
    if (oldPlayback != _playback) {
      oldPlayback?.removeListener(_onPlaybackSample);
      _playback?.addListener(_onPlaybackSample);
    }
    if (oldServices.course != _services.course ||
        oldServices.progress != _services.progress) {
      _lookup = WordLookup.fromServices(_services.progress, _services.course);
      _keeper = WordKeeper(
        progress: _services.progress,
        course: _services.course,
        nowMs: _services.clock.nowMs,
      );
      _heardTracker = SubtitleHeardTracker(
        course: _services.course,
        progress: _services.progress,
      )..reset(cues);
    }
    if (oldVideoId != _videoId || oldBundledAsset != _bundledAsset) {
      _card = null;
      _clearMeaning();
      _editing = false;
      _confirmingRemove = false;
      _editorNote = null;
      _auto = TranscriptAutoState.idle;
      _load();
    } else if ((!oldAutoFetch && _autoFetch) ||
        (!oldAutoEnabled && _autoEnabled) ||
        (oldProvider == null && _provider != null)) {
      _maybeAutoFetch(_loadToken);
    }
  }

  /// Opens or updates the tapped-word card; clears typed meaning when the word
  /// or line changes.
  void showCard(TranscriptOpenCard card) {
    final old = _card;
    if (old == null ||
        old.info.word != card.info.word ||
        old.line != card.line) {
      _clearMeaning();
    }
    _card = card;
    _notify();
  }

  /// Closes the open word card and resets any typed meaning state.
  void closeCard() {
    _card = null;
    _clearMeaning();
    _notify();
  }

  /// Keeps the open card's word in Repaso, entering meaning-entry mode first if
  /// the course has no meaning for it. Returns true when callers should focus
  /// [meaningFocus] after the next frame.
  bool keepWord({double buttonHeight = 0}) {
    final open = _card;
    if (open == null || _keeper.stateOf(open.info.word) != KeepState.notKept) {
      return false;
    }
    final needsMeaning = _keeper.needsMeaning(open.info);
    if (needsMeaning && !_askingMeaning) {
      _askingMeaning = true;
      _buttonHeight = buttonHeight;
      _notify();
      return true;
    }
    final kept = _keeper.keep(
      open.info,
      line: open.line,
      opensSentence: open.opensSentence,
      typedMeaning: needsMeaning ? meaning.text : null,
    );
    if (!kept) {
      if (needsMeaning && meaning.text.trim().isEmpty) {
        _meaningMissing = true;
        _notify();
        return true;
      }
      return false;
    }
    meaningFocus.unfocus();
    _clearMeaning();
    _lookup = WordLookup.fromServices(_services.progress, _services.course);
    showCard((
      info: WordInfo(
        word: open.info.word,
        status: _lookup.statusOf(open.info.word),
        meaning: open.info.meaning,
      ),
      line: open.line,
      opensSentence: open.opensSentence,
      lineIndex: open.lineIndex,
      wordIndex: open.wordIndex,
    ));
    return false;
  }

  void clearMeaningMissing() {
    if (!_meaningMissing) return;
    _meaningMissing = false;
    _notify();
  }

  void startEditing() {
    _editing = true;
    _editorNote = null;
    _notify();
  }

  void cancelEditing() {
    _editing = false;
    _editorNote = null;
    field.clear();
    _notify();
  }

  void cancelConfirmRemove() {
    if (!_confirmingRemove) return;
    _confirmingRemove = false;
    _notify();
  }

  /// Parses [raw] and, when it holds cues, keeps it as the learner's track.
  /// The "no subtitles found" note is for what the learner pasted or loaded
  /// ([note]); generated text that fails says so on its own line instead.
  Future<bool> commit(String raw, {bool note = true}) async {
    final parsed = parseSubtitles(raw);
    if (parsed.isEmpty) {
      if (note) {
        _editorNote = VideoWording.noSubtitlesFound;
        _notify();
      }
      return false;
    }
    final id = _videoId;
    final token = _loadToken;
    await _store.save(id, raw);
    if (_disposed || id != _videoId || token != _loadToken) return true;
    _userRaw = raw;
    _user = parsed;
    _editing = false;
    _confirmingRemove = false;
    _editorNote = null;
    field.clear();
    _card = null;
    _clearMeaning();
    _auto = TranscriptAutoState.idle;
    _current = _indexAt(_position.value);
    _heardTracker.reset(cues);
    _notify();
    return true;
  }

  Future<void> loadFile() async {
    final picker = _services.filePicker;
    if (picker == null) return;
    final id = _videoId;
    final token = _loadToken;
    try {
      final file = await picker.pick(allowedExtensions: const ['srt', 'vtt']);
      if (file == null || _disposed || id != _videoId || token != _loadToken) {
        return;
      }
      await commit(utf8.decode(file.bytes, allowMalformed: true));
    } on Object {
      if (!_disposed && id == _videoId && token == _loadToken) {
        _editorNote = VideoWording.fileUnreadable;
        _notify();
      }
    }
  }

  Future<void> requestRemove({Future<bool> Function()? confirmRemove}) async {
    if (_userRaw == null) return;
    if (confirmRemove != null) {
      final id = _videoId;
      final token = _loadToken;
      final confirmed = await confirmRemove();
      if (!confirmed || _disposed || id != _videoId || token != _loadToken) {
        return;
      }
      await remove();
      return;
    }
    _confirmingRemove = true;
    _notify();
  }

  Future<void> remove() async {
    final id = _videoId;
    final token = _loadToken;
    await _store.remove(id);
    if (_disposed || id != _videoId || token != _loadToken) return;
    _userRaw = null;
    _user = const [];
    _confirmingRemove = false;
    _card = null;
    _clearMeaning();
    _current = _indexAt(_position.value);
    _heardTracker.reset(cues);
    _notify();
  }

  Future<void> generate() async {
    final provider = _provider;
    if (provider == null || _auto == TranscriptAutoState.loading) return;
    final id = _videoId;
    final token = _loadToken;
    _auto = TranscriptAutoState.loading;
    _notify();
    try {
      final raw = await provider.generate(
        id,
        languageCode: _services.course.language.code,
      );
      if (_disposed || id != _videoId || token != _loadToken) return;
      // The learner added a track while this ran: theirs stays.
      if (_userRaw != null) {
        _auto = TranscriptAutoState.idle;
        _notify();
        return;
      }
      if (!await commit(raw, note: false)) {
        if (!_disposed && id == _videoId && token == _loadToken) {
          _auto = TranscriptAutoState.failed;
          _notify();
        }
      }
    } on AutoTranscriptException catch (e) {
      if (_disposed || id != _videoId || token != _loadToken) return;
      if (e.kind == AutoTranscriptErrorKind.cancelled ||
          e.kind == AutoTranscriptErrorKind.disabled) {
        _auto = TranscriptAutoState.idle;
      } else if (e.kind == AutoTranscriptErrorKind.capReached) {
        _auto = TranscriptAutoState.capReached;
      } else {
        _auto = TranscriptAutoState.failed;
      }
      _notify();
    } on Object {
      if (!_disposed && id == _videoId && token == _loadToken) {
        _auto = TranscriptAutoState.failed;
        _notify();
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Takes away the meaning field, what was typed in it and its note.
  void _clearMeaning() {
    _askingMeaning = false;
    _meaningMissing = false;
    meaning.clear();
  }

  /// Reads the learner's track, then the bundled one if the registry has it,
  /// and optionally auto-fetches via [_provider] when neither has cues.
  void _load() {
    final token = ++_loadToken;
    _userRaw = _store.read(_videoId);
    _user = _userRaw == null ? const [] : parseSubtitles(_userRaw!);
    _bundled = const [];
    _heardTracker.reset(cues);
    _current = _indexAt(_position.value);
    final path = _bundledAsset;
    final load = _loadAsset;
    if (path == null || load == null) {
      _maybeAutoFetch(token);
      return;
    }
    unawaited(() async {
      String? raw;
      try {
        raw = await load(path);
      } on Object {
        raw = null;
      }
      if (_disposed || token != _loadToken) return;
      if (raw != null) {
        final parsed = parseSubtitles(raw);
        if (parsed.isNotEmpty) {
          _bundled = parsed;
          _current = _indexAt(_position.value);
          if (_user.isEmpty) {
            _heardTracker.setCues(cues);
          }
          _notify();
          return;
        }
      }
      _maybeAutoFetch(token);
    }());
  }

  void _maybeAutoFetch(int token) {
    if (!_autoFetch ||
        !_autoEnabled ||
        _provider == null ||
        cues.isNotEmpty ||
        _editing ||
        _auto != TranscriptAutoState.idle) {
      return;
    }
    unawaited(
      Future<void>.microtask(() async {
        if (_disposed ||
            token != _loadToken ||
            !_autoFetch ||
            !_autoEnabled ||
            _provider == null ||
            cues.isNotEmpty ||
            _editing ||
            _auto != TranscriptAutoState.idle) {
          return;
        }
        await generate();
      }),
    );
  }

  /// The cue playing at [seconds]: of the cues showing now, the one that
  /// started last (cues are sorted by start). With overlapping cues an earlier
  /// one still showing is found once a later, shorter one has ended.
  int _indexAt(double seconds) {
    final at = Duration(milliseconds: (seconds * 1000).round()); // non-motion
    final active = cues;
    for (var i = active.length - 1; i >= 0; i--) {
      if (active[i].start <= at && at < active[i].end) return i;
    }
    return -1;
  }

  void _onPosition() {
    final i = _indexAt(_position.value);
    if (i == _current) return;
    _current = i;
    _notify();
  }

  void _onPlaybackSample() {
    final sample = _playback?.value;
    if (sample == null) return;
    _heardTracker.record(sample);
  }

  @override
  void dispose() {
    _disposed = true;
    _loadToken++;
    _position.removeListener(_onPosition);
    _playback?.removeListener(_onPlaybackSample);
    field.dispose();
    meaning.dispose();
    meaningFocus.dispose();
    super.dispose();
  }
}
