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

/// The open card: the word, the one line it was tapped in, and whether it
/// opens a sentence there.
typedef _OpenCard = ({WordInfo info, String line, bool opensSentence});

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

  @override
  State<TranscriptPanel> createState() => _TranscriptPanelState();
}

class _TranscriptPanelState extends State<TranscriptPanel> {
  late TranscriptStore _store;
  late WordLookup _lookup;
  late WordKeeper _keeper;
  final _field = TextEditingController();
  final _scroll = ScrollController();
  final _currentKey = GlobalKey();
  final _cardKey = GlobalKey();

  String? _userRaw;
  List<Cue> _bundled = const [];
  List<Cue> _user = const [];
  int _current = -1;
  bool _editing = false;
  String? _editorNote;
  _OpenCard? _card;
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
      _editing = false;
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

  /// Opens or changes the card, then brings all of it into view.
  void _showCard(_OpenCard card) {
    setState(() => _card = card);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealCard());
  }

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
  /// card agree with it. The card's meaning stays as it was.
  void _keep() {
    final card = _card;
    if (card == null) return;
    _keeper.keep(card.info, line: card.line, opensSentence: card.opensSentence);
    _lookup = WordLookup.fromServices(_s.progress, _s.course);
    _showCard((
      info: WordInfo(
        word: card.info.word,
        status: _lookup.statusOf(card.info.word),
        meaning: card.info.meaning,
      ),
      line: card.line,
      opensSentence: card.opensSentence,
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
      _editorNote = null;
      _field.clear();
      _auto = _Auto.idle;
      _current = _indexAt(widget.position.value);
    });
    return true;
  }

  Future<void> _remove() async {
    await _store.remove(widget.videoId);
    if (!mounted) return;
    setState(() {
      _userRaw = null;
      _user = const [];
      _card = null;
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
          Text(
            VideoWording.transcript,
            style: NocheType.row.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 8),
          if (cues.isNotEmpty)
            _list(cues)
          else
            Text(
              VideoWording.noTranscript,
              key: const Key('transcript-empty'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          if (_card != null)
            KeyedSubtree(key: _cardKey, child: _wordCard(_card!.info)),
          const SizedBox(height: 12),
          if (_editing)
            _editor()
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _PanelButton(
                  key: const Key('transcript-add'),
                  label: _userRaw == null
                      ? VideoWording.addSubtitles
                      : VideoWording.replaceSubtitles,
                  onPressed: () => setState(() {
                    _editing = true;
                    _editorNote = null;
                  }),
                ),
                if (_userRaw != null)
                  _PanelButton(
                    key: const Key('transcript-remove'),
                    label: VideoWording.removeSubtitles,
                    onPressed: () => unawaited(_remove()),
                  ),
                if (canGenerate) _generateButton(),
              ],
            ),
          if (canGenerate && _auto == _Auto.failed) ...[
            const SizedBox(height: 8),
            Text(
              VideoWording.generateFailed,
              key: const Key('transcript-generate-error'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
          if (canGenerate && _auto == _Auto.capReached) ...[
            const SizedBox(height: 8),
            Text(
              VideoWording.generateCapReached,
              key: const Key('transcript-generate-cap'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _generateButton() => switch (_auto) {
    _Auto.loading => const _PanelButton(
      key: Key('transcript-generate-loading'),
      label: VideoWording.generatingSubtitles,
      onPressed: null,
    ),
    _Auto.failed => _PanelButton(
      key: const Key('transcript-generate-retry'),
      label: VideoWording.tryAgain,
      onPressed: () => unawaited(_generate()),
    ),
    _Auto.capReached => const _PanelButton(
      key: Key('transcript-generate-cap-button'),
      label: VideoWording.generateSubtitles,
      onPressed: null,
    ),
    _Auto.idle => _PanelButton(
      key: const Key('transcript-generate'),
      label: VideoWording.generateSubtitles,
      onPressed: () => unawaited(_generate()),
    ),
  };

  Widget _editor() {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      borderSide: const BorderSide(color: NocheColors.line),
    );
    TextStyle field(TextStyle base, Color c) =>
        base.copyWith(color: c, textBaseline: TextBaseline.alphabetic);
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
          style: field(NocheType.body, NocheColors.text),
          decoration: InputDecoration(
            filled: true,
            fillColor: NocheColors.panel,
            labelText: VideoWording.subtitlesLabel,
            labelStyle: field(NocheType.body, NocheColors.label),
            floatingLabelStyle: field(NocheType.label, NocheColors.text),
            hintText: VideoWording.subtitlesHint,
            hintStyle: field(NocheType.body, NocheColors.label),
            contentPadding: const EdgeInsetsDirectional.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: border,
            enabledBorder: border,
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              borderSide: const BorderSide(color: NocheColors.text),
            ),
          ),
        ),
        if (_editorNote != null) ...[
          const SizedBox(height: 8),
          Text(
            _editorNote!,
            key: const Key('transcript-editor-note'),
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _PanelButton(
              key: const Key('transcript-save'),
              label: VideoWording.save,
              primary: true,
              onPressed: () => unawaited(_commit(_field.text)),
            ),
            if (_s.filePicker != null)
              _PanelButton(
                key: const Key('transcript-file'),
                label: VideoWording.loadFile,
                onPressed: () => unawaited(_loadFile()),
              ),
            _PanelButton(
              key: const Key('transcript-cancel'),
              label: VideoWording.cancel,
              onPressed: () => setState(() {
                _editing = false;
                _editorNote = null;
              }),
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
                      _word(i, j, words, cue.text),
                  ],
                ),
              ),
              SizedBox(
                width: 14,
                child: _lookup.isIPlusOne(cue.text)
                    ? Padding(
                        padding: const EdgeInsets.only(top: 15),
                        child: Semantics(
                          label: VideoWording.oneNewWord,
                          child: Container(
                            key: Key('transcript-i1-$i'),
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: NocheColors.right,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _word(int i, int j, List<String> words, String line) {
    final written = words[j];
    if (_lookup.keyOf(written).isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          '$written ',
          style: NocheType.body.copyWith(color: NocheColors.label, height: 1.3),
        ),
      );
    }
    // One lookup gives the colour and the card, so they always agree.
    final info = _lookup.infoFor(written);
    final status = info.status;
    final color = switch (status) {
      WordStatus.known => NocheColors.text,
      WordStatus.learning => NocheColors.next,
      WordStatus.unknown => NocheColors.listening,
    };
    return GestureDetector(
      key: Key('transcript-word-$i-$j'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _showCard((
        info: info,
        line: line,
        opensSentence: WordKeeper.opensSentence(words, j),
      )),
      child: Semantics(
        button: true,
        label: VideoWording.wordLabel(written, _statusLabel(status)),
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            '$written ',
            style: NocheType.body.copyWith(
              color: color,
              height: 1.3,
              decoration: status == WordStatus.unknown
                  ? TextDecoration.underline
                  : null,
              decorationColor: color,
            ),
          ),
        ),
      ),
    );
  }

  String _statusLabel(WordStatus s) => switch (s) {
    WordStatus.known => VideoWording.statusKnown,
    WordStatus.learning => VideoWording.statusLearning,
    WordStatus.unknown => VideoWording.statusNew,
  };

  /// The word card sits under the lines, never over the player.
  Widget _wordCard(WordInfo info) => Container(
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
                    info.meaning ?? VideoWording.noMeaning,
                    key: const Key('transcript-card-meaning'),
                    style: NocheType.body.copyWith(
                      color: info.meaning == null
                          ? NocheColors.label
                          : NocheColors.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _statusLabel(info.status),
                    key: const Key('transcript-card-status'),
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ],
              ),
            ),
            Pressable(
              key: const Key('transcript-card-close'),
              onPressed: () => setState(() => _card = null),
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
        ..._repasoRow(info.word),
      ],
    ),
  );

  /// Under the card's own row: the button that keeps the word, or where the word
  /// already stands with Repaso. Nothing when it can be neither.
  List<Widget> _repasoRow(String word) {
    final state = _keeper.stateOf(word);
    final Widget row;
    if (state == KeepState.notKept) {
      if (!_keeper.canKeep) return const [];
      row = Pressable(
        key: const Key('transcript-card-keep'),
        onPressed: _keep,
        semanticLabel: VideoWording.keepWord,
        builder: (context, _) => const _CardPill(
          icon: NocheIcons.plus,
          label: VideoWording.keepWord,
          color: NocheColors.lessonGround,
          fill: NocheColors.text,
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
    // The card is inset 16 at its start and 4 at its end; this row 16 at both.
    return [
      Padding(
        padding: const EdgeInsetsDirectional.only(top: 12, end: 12),
        child: row,
      ),
    ];
  }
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

/// A small pill: orange when primary, panel otherwise; grey when off.
class _PanelButton extends StatelessWidget {
  const _PanelButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final on = onPressed != null;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => Container(
        height: math.max(NocheSize.touch, 48),
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          color: primary && on ? NocheColors.next : NocheColors.panel,
          border: Border.all(color: NocheColors.line),
          borderRadius: BorderRadius.circular(NocheSize.touch / 2),
        ),
        child: Text(
          label,
          style: NocheType.button.copyWith(
            color: !on
                ? NocheColors.label
                : primary
                ? NocheColors.onAccent
                : NocheColors.text,
          ),
        ),
      ),
    );
  }
}
