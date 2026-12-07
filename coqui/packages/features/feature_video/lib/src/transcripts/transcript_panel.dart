/// The transcript under the player: lines that follow the video, words the
/// learner can tap, the learner's own subtitle track, and the seam for
/// generated subtitles. It never draws over the player.
library;

import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/heard_words.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/transcript_chrome.dart';
import 'package:feature_video/src/transcripts/transcript_cue_list.dart';
import 'package:feature_video/src/transcripts/transcript_editor.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/transcripts/transcript_word_card.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_video/src/transcripts/transcript_chrome.dart'
    show RemoveSubtitlesSheet;

/// Reads a bundled transcript asset; null when there is none.
typedef TranscriptAssetLoader = Future<String?> Function(String path);

enum _Auto { idle, loading, failed, capReached }

class TranscriptPanel extends StatefulWidget {
  const TranscriptPanel({
    super.key,
    required this.services,
    required this.videoId,
    required this.position,
    this.playback,
    required this.onSeek,
    this.bundledAsset,
    this.loadAsset,
    this.provider,
    this.autoEnabled = kEnableAutoTranscripts,
    this.autoFetch = false,
    this.confirmRemove,
  });

  final Services services;
  final String videoId;

  /// Where the video is now, in seconds.
  final ValueListenable<double> position;

  /// Continuous playback samples used to credit heard course words.
  final ValueListenable<PlaybackSample?>? playback;

  /// Seeks the player to a second.
  final ValueChanged<double> onSeek;

  /// A transcript the registry ships for this video, already cleared by the
  /// playlist kill switch; null: none. The learner's own track wins over it.
  final String? bundledAsset;
  final TranscriptAssetLoader? loadAsset;

  /// Makes subtitles on request; the button shows only with [autoEnabled].
  final AutoTranscriptProvider? provider;
  final bool autoEnabled;

  /// When true, automatically calls [provider] once on load if neither a saved
  /// nor a bundled transcript is available. Off by default so paid or
  /// file-picker providers always wait for an explicit tap.
  final bool autoFetch;

  /// Optional confirmation prompt before removing user-added subtitles. When
  /// null, [TranscriptPanel] renders an inline [RemoveSubtitlesSheet].
  final Future<bool> Function()? confirmRemove;

  @override
  State<TranscriptPanel> createState() => _TranscriptPanelState();
}

class _TranscriptPanelState extends State<TranscriptPanel> {
  late TranscriptStore _store;
  late WordLookup _lookup;
  late WordKeeper _keeper;
  late SubtitleHeardTracker _heardTracker;
  final _field = TextEditingController();
  final _meaning = TextEditingController();
  final _meaningFocus = FocusNode();
  final _scroll = ScrollController();
  final _currentKey = GlobalKey();
  final _cardKey = GlobalKey();
  final _keepKey = GlobalKey();

  String? _userRaw;
  List<Cue> _bundled = const [];
  List<Cue> _user = const [];
  int _current = -1;
  bool _editing = false;
  bool _confirmingRemove = false;
  String? _editorNote;
  TranscriptOpenCard? _card;

  /// Whether the card shows its meaning field, and the note under it.
  bool _askingMeaning = false;
  bool _meaningMissing = false;

  /// The keep button's height when the field was asked for: it grows with the
  /// text size, and the field has to clear all of it above the keyboard.
  double _buttonHeight = 0;
  _Auto _auto = _Auto.idle;
  int _loadToken = 0;

  Services get _s => widget.services;
  List<Cue> get _cues => _user.isNotEmpty ? _user : _bundled;

  @override
  void initState() {
    super.initState();
    _store = TranscriptStore(_s.storage(videoStorageSpace));
    _lookup = WordLookup.fromServices(_s.progress, _s.course);
    _keeper = WordKeeper(
      progress: _s.progress,
      course: _s.course,
      nowMs: _s.clock.nowMs,
    );
    _heardTracker = SubtitleHeardTracker(
      course: _s.course,
      progress: _s.progress,
    );
    widget.position.addListener(_onPosition);
    widget.playback?.addListener(_onPlaybackSample);
    _load();
  }

  @override
  void didUpdateWidget(TranscriptPanel old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
    if (old.playback != widget.playback) {
      old.playback?.removeListener(_onPlaybackSample);
      widget.playback?.addListener(_onPlaybackSample);
    }
    if (old.services.course != widget.services.course ||
        old.services.progress != widget.services.progress) {
      _lookup = WordLookup.fromServices(_s.progress, _s.course);
      _keeper = WordKeeper(
        progress: _s.progress,
        course: _s.course,
        nowMs: _s.clock.nowMs,
      );
      _heardTracker = SubtitleHeardTracker(
        course: _s.course,
        progress: _s.progress,
      )..reset(_cues);
    }
    if (old.videoId != widget.videoId ||
        old.bundledAsset != widget.bundledAsset) {
      _card = null;
      _clearMeaning();
      _editing = false;
      _confirmingRemove = false;
      _editorNote = null;
      _auto = _Auto.idle;
      _load();
    } else if ((!old.autoFetch && widget.autoFetch) ||
        (!old.autoEnabled && widget.autoEnabled) ||
        (old.provider == null && widget.provider != null)) {
      _maybeAutoFetch(_loadToken);
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    widget.playback?.removeListener(_onPlaybackSample);
    _field.dispose();
    _meaning.dispose();
    _meaningFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Reads the learner's track, then the bundled one if the registry has it,
  /// and optionally auto-fetches via [widget.provider] when neither has cues.
  void _load() {
    final token = ++_loadToken;
    _userRaw = _store.read(widget.videoId);
    _user = _userRaw == null ? const [] : parseSubtitles(_userRaw!);
    _bundled = const [];
    _heardTracker.reset(_cues);
    _current = _indexAt(widget.position.value);
    final path = widget.bundledAsset;
    final load = widget.loadAsset;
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
      if (!mounted || token != _loadToken) return;
      if (raw != null) {
        final parsed = parseSubtitles(raw);
        if (parsed.isNotEmpty) {
          setState(() {
            _bundled = parsed;
            _current = _indexAt(widget.position.value);
          });
          if (_user.isEmpty) {
            _heardTracker.setCues(_cues);
          }
          return;
        }
      }
      _maybeAutoFetch(token);
    }());
  }

  void _maybeAutoFetch(int token) {
    if (!widget.autoFetch ||
        !widget.autoEnabled ||
        widget.provider == null ||
        _cues.isNotEmpty ||
        _editing ||
        _auto != _Auto.idle) {
      return;
    }
    unawaited(
      Future<void>.microtask(() async {
        if (!mounted ||
            token != _loadToken ||
            !widget.autoFetch ||
            !widget.autoEnabled ||
            widget.provider == null ||
            _cues.isNotEmpty ||
            _editing ||
            _auto != _Auto.idle) {
          return;
        }
        await _generate();
      }),
    );
  }

  /// The cue playing at [seconds]: of the cues showing now, the one that
  /// started last (cues are sorted by start). With overlapping cues an earlier
  /// one still showing is found once a later, shorter one has ended.
  int _indexAt(double seconds) {
    final at = Duration(milliseconds: (seconds * 1000).round()); // non-motion
    final cues = _cues;
    for (var i = cues.length - 1; i >= 0; i--) {
      if (cues[i].start <= at && at < cues[i].end) return i;
    }
    return -1;
  }

  void _onPosition() {
    final i = _indexAt(widget.position.value);
    if (i == _current) return;
    setState(() => _current = i);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  void _onPlaybackSample() {
    final sample = widget.playback?.value;
    if (sample == null) return;
    _heardTracker.record(sample);
  }

  /// Scrolls only the transcript list, never the page.
  void _reveal() {
    final ctx = _currentKey.currentContext;
    if (!mounted || ctx == null || !_scroll.hasClients) return;
    final box = ctx.findRenderObject();
    if (box is! RenderBox) return;
    final target = RenderAbstractViewport.of(box)
        .getOffsetToReveal(box, 0.3)
        .offset;
    final to = target.clamp(0.0, _scroll.position.maxScrollExtent);
    if (_s.reduceMotion) {
      _scroll.jumpTo(to);
    } else {
      unawaited(
        _scroll.animateTo(
          to,
          duration: NocheMotion.move,
          curve: NocheMotion.travel,
        ),
      );
    }
  }

  /// Opens or changes the card, then brings all of it into view. Another word
  /// starts with no meaning field.
  void _showCard(TranscriptOpenCard card) {
    final old = _card;
    setState(() {
      if (old == null ||
          old.info.word != card.info.word ||
          old.line != card.line) {
        _clearMeaning();
      }
      _card = card;
    });
    _revealAfterFrame();
  }

  void _closeCard() => setState(() {
    _card = null;
    _clearMeaning();
  });

  /// Takes away the meaning field, what was typed in it and its note.
  void _clearMeaning() {
    _askingMeaning = false;
    _meaningMissing = false;
    _meaning.clear();
  }

  void _revealAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealCard());

  /// Scrolls the page no further than it takes to show the whole card.
  void _revealCard() {
    final ctx = _cardKey.currentContext;
    if (!mounted || ctx == null) return;
    unawaited(
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: _s.reduceMotion ? Duration.zero : NocheMotion.move,
        curve: NocheMotion.travel,
      ),
    );
  }

  /// Keeps the card's word, then reads progress again so that the lines and the
  /// card agree with it. A word with no meaning first gets a field to type one
  /// in, and is kept only with what is in it.
  void _keep() {
    final card = _card;
    if (card == null || _keeper.stateOf(card.info.word) != KeepState.notKept) {
      return;
    }
    final needsMeaning = _keeper.needsMeaning(card.info);
    if (needsMeaning && !_askingMeaning) {
      final button = _keepKey.currentContext?.findRenderObject();
      setState(() {
        _askingMeaning = true;
        _buttonHeight = button is RenderBox ? button.size.height : 0;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_askingMeaning) return;
        _meaningFocus.requestFocus();
        _revealCard();
      });
      return;
    }
    final kept = _keeper.keep(
      card.info,
      line: card.line,
      opensSentence: card.opensSentence,
      typedMeaning: needsMeaning ? _meaning.text : null,
    );
    if (!kept) {
      if (needsMeaning && _meaning.text.trim().isEmpty) {
        setState(() => _meaningMissing = true);
        _meaningFocus.requestFocus();
        _revealAfterFrame();
      }
      return;
    }
    _meaningFocus.unfocus();
    _clearMeaning();
    _lookup = WordLookup.fromServices(_s.progress, _s.course);
    _showCard((
      info: WordInfo(
        word: card.info.word,
        status: _lookup.statusOf(card.info.word),
        meaning: card.info.meaning,
      ),
      line: card.line,
      opensSentence: card.opensSentence,
      lineIndex: card.lineIndex,
      wordIndex: card.wordIndex,
    ));
  }

  /// Parses [raw] and, when it holds cues, keeps it as the learner's track.
  /// The "no subtitles found" note is for what the learner pasted or loaded
  /// ([note]); generated text that fails says so on its own line instead.
  Future<bool> _commit(String raw, {bool note = true}) async {
    final cues = parseSubtitles(raw);
    if (cues.isEmpty) {
      if (note) setState(() => _editorNote = VideoWording.noSubtitlesFound);
      return false;
    }
    await _store.save(widget.videoId, raw);
    if (!mounted) return true;
    setState(() {
      _userRaw = raw;
      _user = cues;
      _editing = false;
      _confirmingRemove = false;
      _editorNote = null;
      _field.clear();
      _card = null;
      _clearMeaning();
      _auto = _Auto.idle;
      _current = _indexAt(widget.position.value);
    });
    _heardTracker.reset(_cues);
    return true;
  }

  Future<void> _requestRemove() async {
    if (_userRaw == null) return;
    final confirm = widget.confirmRemove;
    if (confirm != null) {
      final id = widget.videoId;
      final token = _loadToken;
      final confirmed = await confirm();
      if (!confirmed ||
          !mounted ||
          id != widget.videoId ||
          token != _loadToken) {
        return;
      }
      await _remove();
      return;
    }
    setState(() => _confirmingRemove = true);
  }

  Future<void> _remove() async {
    await _store.remove(widget.videoId);
    if (!mounted) return;
    setState(() {
      _userRaw = null;
      _user = const [];
      _confirmingRemove = false;
      _card = null;
      _clearMeaning();
      _current = _indexAt(widget.position.value);
    });
    _heardTracker.reset(_cues);
  }

  Future<void> _loadFile() async {
    final picker = _s.filePicker;
    if (picker == null) return;
    try {
      final file = await picker.pick(allowedExtensions: const ['srt', 'vtt']);
      if (file == null || !mounted) return;
      await _commit(utf8.decode(file.bytes, allowMalformed: true));
    } on Object {
      if (mounted) setState(() => _editorNote = VideoWording.fileUnreadable);
    }
  }

  Future<void> _generate() async {
    final provider = widget.provider;
    if (provider == null || _auto == _Auto.loading) return;
    final id = widget.videoId;
    final token = _loadToken;
    setState(() => _auto = _Auto.loading);
    try {
      final raw = await provider.generate(
        id,
        languageCode: _s.course.language.code,
      );
      if (!mounted || id != widget.videoId || token != _loadToken) return;
      // The learner added a track while this ran: theirs stays.
      if (_userRaw != null) {
        setState(() => _auto = _Auto.idle);
        return;
      }
      if (!await _commit(raw, note: false)) {
        if (mounted && id == widget.videoId && token == _loadToken) {
          setState(() => _auto = _Auto.failed);
        }
      }
    } on AutoTranscriptException catch (e) {
      if (!mounted || id != widget.videoId || token != _loadToken) return;
      if (e.kind == AutoTranscriptErrorKind.cancelled ||
          e.kind == AutoTranscriptErrorKind.disabled) {
        setState(() => _auto = _Auto.idle);
      } else if (e.kind == AutoTranscriptErrorKind.capReached) {
        setState(() => _auto = _Auto.capReached);
      } else {
        setState(() => _auto = _Auto.failed);
      }
    } on Object {
      if (mounted && id == widget.videoId && token == _loadToken) {
        setState(() => _auto = _Auto.failed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cues = _cues;
    final canGenerate =
        widget.autoEnabled && widget.provider != null && cues.isEmpty;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
      child: Column(
        key: const Key('transcript-panel'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            label: VideoWording.transcript,
            excludeSemantics: true,
            child: Text(
              VideoWording.transcript.toUpperCase(),
              style: NocheType.label.copyWith(color: NocheColors.label),
            ),
          ),
          const SizedBox(height: 8),
          if (_editing) ...[
            TranscriptEditor(
              controller: _field,
              note: _editorNote,
              canLoadFile: _s.filePicker != null,
              onLoadFile: () => unawaited(_loadFile()),
              onCancel: () => setState(() {
                _editing = false;
                _editorNote = null;
                _field.clear();
              }),
              onSave: () => unawaited(_commit(_field.text)),
            ),
            const SizedBox(height: 16),
          ] else if (cues.isNotEmpty) ...[
            TranscriptCueList(
              cues: cues,
              currentIndex: _current,
              scrollController: _scroll,
              currentLineKey: _currentKey,
              lookup: _lookup,
              selectedLineIndex: _card?.lineIndex,
              selectedWordIndex: _card?.wordIndex,
              onSeek: widget.onSeek,
              onSelectWord: _showCard,
            ),
            if (_card != null)
              KeyedSubtree(
                key: _cardKey,
                child: TranscriptWordCard(
                  word: _card!.info.word,
                  meaning:
                      _card!.info.meaning ??
                      _s.progress.addedWord(_card!.info.word)?.meaning,
                  keepState: _keeper.stateOf(_card!.info.word),
                  canKeep: _keeper.canKeep,
                  askingMeaning: _askingMeaning,
                  meaningMissing: _meaningMissing,
                  buttonHeight: _buttonHeight,
                  keepButtonKey: _keepKey,
                  meaningController: _meaning,
                  meaningFocusNode: _meaningFocus,
                  onClose: _closeCard,
                  onKeep: _keep,
                  onMeaningChanged: (_) {
                    if (_meaningMissing) {
                      setState(() => _meaningMissing = false);
                    }
                  },
                ),
              ),
            if (_userRaw != null) ...[
              const SizedBox(height: 12),
              _userTrackActions(),
              if (widget.confirmRemove == null && _confirmingRemove) ...[
                const SizedBox(height: 12),
                RemoveSubtitlesSheet(
                  inline: true,
                  onConfirm: () => unawaited(_remove()),
                  onCancel: () => setState(() => _confirmingRemove = false),
                ),
              ],
            ],
            const SizedBox(height: 16),
          ] else if (_auto == _Auto.loading) ...[
            Semantics(
              liveRegion: true,
              container: true,
              child: ConstrainedBox(
                key: const Key('transcript-generate-loading'),
                constraints: const BoxConstraints(minHeight: NocheSize.touch),
                child: Row(
                  children: [
                    const TranscriptLoadingDots(),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        VideoWording.generatingSubtitles,
                        style: NocheType.body.copyWith(color: NocheColors.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ] else if (_auto == _Auto.failed) ...[
            const TranscriptStatusRow(
              rowKey: Key('transcript-generate-error'),
              text: VideoWording.generateFailed,
            ),
            if (canGenerate) ...[
              const SizedBox(height: 14),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TranscriptOutlinePill(
                  key: const Key('transcript-generate-retry'),
                  label: VideoWording.tryAgain,
                  icon: NocheIcons.sentenceAgain,
                  fill: NocheColors.panel,
                  borderColor: NocheColors.line,
                  onPressed: () => unawaited(_generate()),
                ),
              ),
            ],
            const SizedBox(height: 4),
            _addHereRow(),
            const SizedBox(height: 16),
          ] else if (_auto == _Auto.capReached) ...[
            const TranscriptStatusRow(
              rowKey: Key('transcript-generate-cap'),
              text: VideoWording.generateCapReached,
            ),
            const SizedBox(height: 14),
            const TranscriptOutlinePill(
              key: Key('transcript-generate-cap-button'),
              label: VideoWording.generateSubtitles,
              fill: NocheColors.panel,
              borderColor: NocheColors.line,
              expand: true,
              onPressed: null,
            ),
            const SizedBox(height: 4),
            _addHereRow(),
            const SizedBox(height: 16),
          ] else ...[
            Text(
              VideoWording.noTranscript,
              key: const Key('transcript-empty'),
              style: NocheType.body.copyWith(color: NocheColors.text),
            ),
            if (canGenerate) ...[
              const SizedBox(height: 14),
              TranscriptOutlinePill(
                key: const Key('transcript-generate'),
                label: VideoWording.generateSubtitles,
                fill: NocheColors.panel,
                borderColor: NocheColors.line,
                expand: true,
                onPressed: () => unawaited(_generate()),
              ),
            ],
            const SizedBox(height: 4),
            _addHereRow(),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _addHereRow() => Center(
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      children: [
        Text(
          VideoWording.haveYourOwn,
          style: NocheType.bodySmall.copyWith(color: NocheColors.label),
        ),
        Pressable(
          key: const Key('transcript-add'),
          semanticLabel: VideoWording.addHere,
          onPressed: () => setState(() {
            _editing = true;
            _editorNote = null;
          }),
          builder: (context, _) => Container(
            constraints: const BoxConstraints(minHeight: NocheSize.touch),
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
            child: Center(
              widthFactor: 1,
              child: Text(
                VideoWording.addHere,
                style: NocheType.bodySmall.copyWith(
                  color: NocheColors.text,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: NocheColors.text,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _userTrackActions() => LayoutBuilder(
    builder: (context, constraints) {
      final replaceButton = TranscriptOutlinePill(
        key: const Key('transcript-add'),
        label: VideoWording.replaceSubtitles,
        borderColor: NocheColors.lessonLine,
        expand: true,
        onPressed: () => setState(() {
          _editing = true;
          _editorNote = null;
        }),
      );
      final removeButton = TranscriptOutlinePill(
        key: const Key('transcript-remove'),
        label: VideoWording.removeSubtitles,
        borderColor: NocheColors.lessonLine,
        expand: true,
        onPressed: () => unawaited(_requestRemove()),
      );
      final stackVertically =
          constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(14) > 20;
      if (stackVertically) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [replaceButton, const SizedBox(height: 8), removeButton],
        );
      }
      return Row(
        children: [
          Expanded(child: replaceButton),
          const SizedBox(width: 8),
          Expanded(child: removeButton),
        ],
      );
    },
  );
}
