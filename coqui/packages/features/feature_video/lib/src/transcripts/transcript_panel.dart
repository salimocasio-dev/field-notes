/// The transcript under the player: lines that follow the video, words the
/// learner can tap, the learner's own subtitle track, and the seam for
/// generated subtitles. It never draws over the player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/cue_parser.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/transcript_store.dart';
import 'package:feature_video/src/transcripts/word_lookup.dart';
import 'package:feature_video/src/video_shelf.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Reads a bundled transcript asset; null when there is none.
typedef TranscriptAssetLoader = Future<String?> Function(String path);

/// Height of the scrolling list of lines.
const double _listHeight = 260;

enum _Auto { idle, loading, failed, capReached }

final _infoIcon = NocheIconData([
  NocheIconShape(nocheSvgCircle(12, 12, 9)),
  const NocheIconShape('M12 7.5v5.5M12 16.5h.01'),
], strokeWidth: 2);

const _fileIcon = NocheIconData([
  NocheIconShape(
    'M7 3h7l5 5v12a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z',
  ),
  NocheIconShape('M14 3v5h5'),
], strokeWidth: 2);

/// What lies between the meaning field's caret and the card's foot, the button
/// aside: the field's foot (14), the gap above the button (12) and the card's
/// foot (13).
const double _aroundButton = 14 + 12 + 13;

/// The open card: the word, the one line it was tapped in, whether it
/// opens a sentence there, and its position in the transcript.
typedef _OpenCard = ({
  WordInfo info,
  String line,
  bool opensSentence,
  int lineIndex,
  int wordIndex,
});

class TranscriptPanel extends StatefulWidget {
  const TranscriptPanel({
    super.key,
    required this.services,
    required this.videoId,
    required this.position,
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
  _OpenCard? _card;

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
    widget.position.addListener(_onPosition);
    _load();
  }

  @override
  void didUpdateWidget(TranscriptPanel old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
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
  void _showCard(_OpenCard card) {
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

  String _time(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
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
            _editor(),
            const SizedBox(height: 16),
          ] else if (cues.isNotEmpty) ...[
            _list(cues),
            if (_card != null)
              KeyedSubtree(key: _cardKey, child: _wordCard(_card!.info)),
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
                    const _LoadingDots(),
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
            _statusRow(
              key: const Key('transcript-generate-error'),
              text: VideoWording.generateFailed,
            ),
            if (canGenerate) ...[
              const SizedBox(height: 14),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _OutlinePill(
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
            _statusRow(
              key: const Key('transcript-generate-cap'),
              text: VideoWording.generateCapReached,
            ),
            const SizedBox(height: 14),
            const _OutlinePill(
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
              _OutlinePill(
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

  Widget _statusRow({required Key key, required String text}) => Semantics(
    liveRegion: true,
    container: true,
    child: Row(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NocheIcon(_infoIcon, size: 22, color: NocheColors.label),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: NocheType.body.copyWith(color: NocheColors.text),
          ),
        ),
      ],
    ),
  );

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
      final replaceButton = _OutlinePill(
        key: const Key('transcript-add'),
        label: VideoWording.replaceSubtitles,
        borderColor: NocheColors.lessonLine,
        expand: true,
        onPressed: () => setState(() {
          _editing = true;
          _editorNote = null;
        }),
      );
      final removeButton = _OutlinePill(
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

  TextStyle _fieldStyle(TextStyle base, Color color) =>
      base.copyWith(color: color, textBaseline: TextBaseline.alphabetic);

  /// The look of the panel's text fields.
  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    Color fillColor = NocheColors.panel,
    Color borderColor = NocheColors.line,
    Color focusedColor = NocheColors.text,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: BorderSide(color: borderColor),
    );
    return InputDecoration(
      filled: true,
      fillColor: fillColor,
      labelText: label,
      labelStyle: _fieldStyle(NocheType.body, NocheColors.label),
      floatingLabelStyle: _fieldStyle(NocheType.label, NocheColors.text),
      hintText: hint,
      hintStyle: _fieldStyle(NocheType.body, NocheColors.label),
      contentPadding: const EdgeInsetsDirectional.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NocheSize.tileRadius),
        borderSide: BorderSide(color: focusedColor),
      ),
    );
  }

  Widget _editor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('transcript-text'),
          controller: _field,
          minLines: 4,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          autocorrect: false,
          enableSuggestions: false,
          cursorColor: NocheColors.next,
          style: _fieldStyle(NocheType.body, NocheColors.text),
          decoration: _fieldDecoration(
            label: VideoWording.subtitlesLabel,
            hint: VideoWording.subtitlesHint,
            fillColor: NocheColors.lessonPanel,
            borderColor: NocheColors.lessonLine,
            focusedColor: NocheColors.listening,
          ),
        ),
        if (_editorNote != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            container: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NocheIcon(_infoIcon, size: 20, color: NocheColors.label),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _editorNote!,
                    key: const Key('transcript-editor-note'),
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_s.filePicker != null)
              _OutlinePill(
                key: const Key('transcript-file'),
                label: VideoWording.loadFile,
                icon: _fileIcon,
                borderColor: NocheColors.lessonLine,
                onPressed: () => unawaited(_loadFile()),
              ),
            Pressable(
              key: const Key('transcript-cancel'),
              semanticLabel: VideoWording.cancel,
              onPressed: () => setState(() {
                _editing = false;
                _editorNote = null;
                _field.clear();
              }),
              builder: (context, _) => Container(
                constraints: const BoxConstraints(minHeight: NocheSize.touch),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    VideoWording.cancel,
                    style: NocheType.button.copyWith(
                      color: NocheColors.text,
                      decoration: TextDecoration.underline,
                      decorationColor: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ),
            Pressable(
              key: const Key('transcript-save'),
              semanticLabel: VideoWording.addSubtitles,
              onPressed: () => unawaited(_commit(_field.text)),
              builder: (context, _) => Container(
                constraints: const BoxConstraints(minHeight: NocheSize.touch),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: NocheColors.next,
                  borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                ),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    VideoWording.addSubtitles,
                    textAlign: TextAlign.center,
                    style: NocheType.buttonStrong.copyWith(
                      color: NocheColors.onAccent,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _list(List<Cue> cues) => Container(
    height: _listHeight,
    decoration: BoxDecoration(
      color: NocheColors.lessonPanel,
      border: Border.all(color: NocheColors.lessonLine),
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
    ),
    child: SingleChildScrollView(
      key: const Key('transcript-list'),
      controller: _scroll,
      padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < cues.length; i++) _line(i, cues[i])],
      ),
    ),
  );

  Widget _line(int i, Cue cue) {
    final on = i == _current;
    final time = _time(cue.start);
    final words = cue.text.split(RegExp(r'\s+'));
    return GestureDetector(
      key: on ? _currentKey : Key('transcript-line-$i'),
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onSeek(cue.start.inMilliseconds / 1000),
      child: Semantics(
        container: true,
        label: VideoWording.lineLabel(time, cue.text),
        selected: on,
        child: Container(
          key: on ? Key('transcript-line-$i') : null,
          color: on ? NocheColors.litSentence : null,
          padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 12, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 40,
                child: Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Text(
                    time,
                    key: Key('transcript-time-$i'),
                    style: NocheType.bodySmall.copyWith(
                      color: on ? NocheColors.text : NocheColors.label,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Wrap(
                  children: [
                    for (var j = 0; j < words.length; j++)
                      _word(i, j, words, cue.text, on),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _word(int i, int j, List<String> words, String line, bool on) {
    final written = words[j];
    final baseColor = on ? NocheColors.text : NocheColors.dimLine;
    final weight = on ? FontWeight.w700 : null;
    if (_lookup.keyOf(written).isEmpty) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
        child: Text(
          '$written ',
          style: NocheType.body.copyWith(
            color: baseColor,
            fontWeight: weight,
            height: 1.3,
          ),
        ),
      );
    }
    final info = _lookup.infoFor(written);
    final selected =
        _card != null && _card!.lineIndex == i && _card!.wordIndex == j;
    final textStyle = NocheType.body.copyWith(
      color: selected ? NocheColors.lessonGround : baseColor,
      fontWeight: weight,
      height: 1.3,
    );
    return GestureDetector(
      key: Key('transcript-word-$i-$j'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _showCard((
        info: info,
        line: line,
        opensSentence: WordKeeper.opensSentence(words, j),
        lineIndex: i,
        wordIndex: j,
      )),
      child: Semantics(
        button: true,
        label: VideoWording.wordLabel(info.word),
        excludeSemantics: true,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(vertical: selected ? 6 : 8),
          child: selected
              ? Container(
                  margin: const EdgeInsetsDirectional.only(end: 4),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: NocheColors.listening,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(written, style: textStyle),
                )
              : Text('$written ', style: textStyle),
        ),
      ),
    );
  }

  /// The word card sits under the lines, never over the player. Its meaning is
  /// the course's, else the one the learner typed when keeping the word.
  Widget _wordCard(WordInfo info) {
    final meaning = info.meaning ?? _s.progress.addedWord(info.word)?.meaning;
    return Container(
      key: const Key('transcript-card'),
      margin: const EdgeInsetsDirectional.only(top: 8),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 12),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonBorder),
        borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.word,
                      key: const Key('transcript-card-word'),
                      style: NocheType.row.copyWith(color: NocheColors.text),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meaning ?? VideoWording.noMeaning,
                      key: const Key('transcript-card-meaning'),
                      style: NocheType.body.copyWith(
                        color: meaning == null
                            ? NocheColors.label
                            : NocheColors.text,
                      ),
                    ),
                  ],
                ),
              ),
              Pressable(
                key: const Key('transcript-card-close'),
                onPressed: _closeCard,
                semanticLabel: VideoWording.closeCard,
                builder: (context, _) => const SizedBox(
                  width: NocheSize.touch,
                  height: NocheSize.touch,
                  child: Center(
                    child: NocheIcon(
                      NocheIcons.close,
                      size: 20,
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          ..._repasoRows(info.word),
        ],
      ),
    );
  }

  /// Under the card's own row: the button that keeps the word (below the meaning
  /// field and its note, once asked for), or where the word already stands with
  /// Repaso. Nothing when it can be neither.
  List<Widget> _repasoRows(String word) {
    final state = _keeper.stateOf(word);
    final Widget row;
    if (state == KeepState.notKept) {
      if (!_keeper.canKeep) return const [];
      // A tap on the button is not a tap away from the meaning field.
      row = TextFieldTapRegion(
        key: _keepKey,
        child: Pressable(
          key: const Key('transcript-card-keep'),
          onPressed: _keep,
          semanticLabel: VideoWording.keepWord,
          builder: (context, _) => const _CardPill(
            icon: NocheIcons.plus,
            label: VideoWording.keepWord,
            color: NocheColors.lessonGround,
            fill: NocheColors.text,
          ),
        ),
      );
    } else {
      final text = state == KeepState.inRepasoToday
          ? VideoWording.inRepasoToday
          : VideoWording.inRepaso;
      row = Semantics(
        key: const Key('transcript-card-kept'),
        container: true,
        liveRegion: true,
        label: text,
        excludeSemantics: true,
        child: _CardPill(
          icon: NocheIcons.check,
          label: text,
          color: NocheColors.text,
          outline: NocheColors.lessonBorder,
        ),
      );
    }
    final asking = _askingMeaning && state == KeepState.notKept;
    return [
      if (asking) _footRow('meaning', 12, _meaningField()),
      if (asking && _meaningMissing) _footRow('note', 8, _meaningNote()),
      _footRow('repaso', 12, row),
    ];
  }

  /// The card is inset 16 at its start and 4 at its end; its foot rows are 16 at
  /// both.
  Widget _footRow(String name, double above, Widget child) => Padding(
    key: ValueKey(name),
    padding: EdgeInsetsDirectional.only(top: above, end: 12),
    child: child,
  );

  Widget _meaningField() => TextField(
    key: const Key('transcript-card-meaning-field'),
    controller: _meaning,
    focusNode: _meaningFocus,
    maxLines: 1,
    textInputAction: TextInputAction.done,
    textCapitalization: TextCapitalization.none,
    cursorColor: NocheColors.next,
    scrollPadding: const EdgeInsets.all(20)
        .copyWith(bottom: _aroundButton + _buttonHeight),
    style: _fieldStyle(NocheType.body, NocheColors.text),
    decoration: _fieldDecoration(
      label: VideoWording.meaningLabel,
      hint: VideoWording.meaningHint,
    ),
    onChanged: (_) {
      if (_meaningMissing) setState(() => _meaningMissing = false);
    },
    // Done keeps the word. A blank field must not lose focus, so the default
    // (which unfocuses) is replaced.
    onEditingComplete: _meaning.clearComposing,
    onSubmitted: (_) => _keep(),
  );

  Widget _meaningNote() => Semantics(
    key: const Key('transcript-card-need-meaning'),
    container: true,
    liveRegion: true,
    child: Text(
      VideoWording.needMeaning,
      style: NocheType.bodySmall.copyWith(color: NocheColors.label),
    ),
  );
}

/// The full-width pill at the foot of the word card: an icon and a label that
/// may wrap, at least 48 high.
class _CardPill extends StatelessWidget {
  const _CardPill({
    required this.icon,
    required this.label,
    required this.color,
    this.fill,
    this.outline,
  });

  final NocheIconData icon;
  final String label;
  final Color color;
  final Color? fill;
  final Color? outline;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 8),
    decoration: BoxDecoration(
      color: fill,
      border: outline == null ? null : Border.all(color: outline!, width: 1.5),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        NocheIcon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: NocheType.button.copyWith(color: color),
          ),
        ),
      ],
    ),
  );
}

/// Confirmation sheet for removing user-added subtitles.
class RemoveSubtitlesSheet extends StatelessWidget {
  const RemoveSubtitlesSheet({
    super.key,
    required this.onConfirm,
    required this.onCancel,
    this.inline = false,
  });

  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final bool inline;

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: !inline,
    explicitChildNodes: true,
    label: VideoWording.removeSubtitlesTitle,
    child: Container(
      key: const Key('transcript-remove-sheet'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.lessonLine),
        borderRadius: inline
            ? BorderRadius.circular(NocheSize.cardRadius)
            : const BorderRadius.vertical(
                top: Radius.circular(NocheSize.primaryRadius),
              ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.fromSTEB(
          16,
          inline ? 16 : 8,
          16,
          inline ? 16 : 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!inline) ...[
              Center(
                child: ExcludeSemantics(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: NocheColors.lessonLine,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
            Semantics(
              header: true,
              child: Text(
                VideoWording.removeSubtitlesTitle,
                style: NocheType.sheetTitle.copyWith(color: NocheColors.text),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              VideoWording.removeSubtitlesBody,
              style: NocheType.body.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 20),
            NochePrimaryButton.text(
              key: const Key('transcript-remove-confirm'),
              label: VideoWording.remove,
              onPressed: onConfirm,
            ),
            const SizedBox(height: 10),
            Pressable(
              key: const Key('transcript-remove-cancel'),
              semanticLabel: VideoWording.cancel,
              onPressed: onCancel,
              builder: (context, _) => Container(
                constraints: const BoxConstraints(
                  minHeight: NocheSize.primaryHeight,
                ),
                width: double.infinity,
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  border: Border.all(color: NocheColors.line),
                  borderRadius: BorderRadius.circular(NocheSize.primaryRadius),
                ),
                child: Text(
                  VideoWording.cancel,
                  textAlign: TextAlign.center,
                  style: NocheType.bodyLarge.copyWith(
                    color: NocheColors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LoadingDots extends StatefulWidget {
  const _LoadingDots();

  @override
  State<_LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<_LoadingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: NocheMotion.thinkingCycle,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (NocheMotion.of(context).loops) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating || _controller.value != 0.0) {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _opacityFor(int index, double phase) {
    final angle = 2 * math.pi * (phase - index / 3);
    final wave = 0.5 * (1 + math.cos(angle));
    return 0.25 + 0.75 * wave;
  }

  @override
  Widget build(BuildContext context) {
    final loops = NocheMotion.of(context).loops;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Opacity(
                opacity: loops ? _opacityFor(i, _controller.value) : 1.0,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: NocheColors.text,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OutlinePill extends StatelessWidget {
  const _OutlinePill({
    super.key,
    required this.label,
    required this.onPressed,
    required this.borderColor,
    this.fill,
    this.icon,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color borderColor;
  final Color? fill;
  final NocheIconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final fg = enabled ? NocheColors.text : NocheColors.label;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => Container(
        width: expand ? double.infinity : null,
        constraints: const BoxConstraints(minHeight: NocheSize.touch),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(NocheSize.pillRadius),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              NocheIcon(icon!, size: 18, color: fg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: NocheType.button.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
