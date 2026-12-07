/// The transcript under the player: lines that follow the video, words the
/// learner can tap, the learner's own subtitle track, and the seam for
/// generated subtitles. It never draws over the player.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_video/src/transcripts/auto_transcript.dart';
import 'package:feature_video/src/transcripts/heard_words.dart';
import 'package:feature_video/src/transcripts/transcript_chrome.dart';
import 'package:feature_video/src/transcripts/transcript_controller.dart';
import 'package:feature_video/src/transcripts/transcript_cue_list.dart';
import 'package:feature_video/src/transcripts/transcript_editor.dart';
import 'package:feature_video/src/transcripts/transcript_word_card.dart';
import 'package:feature_video/src/wording.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_video/src/transcripts/transcript_chrome.dart'
    show RemoveSubtitlesSheet;
export 'package:feature_video/src/transcripts/transcript_controller.dart'
    show TranscriptAssetLoader, TranscriptAutoState, TranscriptController;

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
    this.controller,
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

  /// Optional shared controller owned by [VideoScreen] so state survives
  /// orientation changes. When null, [TranscriptPanel] owns its own.
  final TranscriptController? controller;

  @override
  State<TranscriptPanel> createState() => _TranscriptPanelState();
}

class _TranscriptPanelState extends State<TranscriptPanel> {
  final _scroll = ScrollController();
  final _currentKey = GlobalKey();
  final _cardKey = GlobalKey();
  final _keepKey = GlobalKey();

  TranscriptController? _ownedController;
  int _lastCurrent = -1;
  TranscriptOpenCard? _lastCard;
  bool _lastAskingMeaning = false;
  bool _lastMeaningMissing = false;

  TranscriptController get _controller =>
      widget.controller ?? _ownedController!;
  Services get _s => _controller.services;

  TranscriptController _createOwnedController() => TranscriptController(
    services: widget.services,
    videoId: widget.videoId,
    position: widget.position,
    playback: widget.playback,
    bundledAsset: widget.bundledAsset,
    loadAsset: widget.loadAsset,
    provider: widget.provider,
    autoEnabled: widget.autoEnabled,
    autoFetch: widget.autoFetch,
  );

  void _syncTrackedState() {
    _lastCurrent = _controller.currentIndex;
    _lastCard = _controller.card;
    _lastAskingMeaning = _controller.askingMeaning;
    _lastMeaningMissing = _controller.meaningMissing;
  }

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = _createOwnedController();
    }
    _syncTrackedState();
    _controller.addListener(_onControllerChanged);
    if (_controller.currentIndex >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void didUpdateWidget(TranscriptPanel old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      final prev = old.controller ?? _ownedController;
      prev?.removeListener(_onControllerChanged);
      if (old.controller == null && widget.controller != null) {
        _ownedController?.dispose();
        _ownedController = null;
      } else if (old.controller != null && widget.controller == null) {
        _ownedController = _createOwnedController();
      }
      _syncTrackedState();
      _controller.addListener(_onControllerChanged);
      return;
    }
    if (widget.controller == null) {
      _ownedController?.configure(
        services: widget.services,
        videoId: widget.videoId,
        position: widget.position,
        playback: widget.playback,
        bundledAsset: widget.bundledAsset,
        loadAsset: widget.loadAsset,
        provider: widget.provider,
        autoEnabled: widget.autoEnabled,
        autoFetch: widget.autoFetch,
      );
      _syncTrackedState();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _ownedController?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final current = _controller.currentIndex;
    final card = _controller.card;
    final asking = _controller.askingMeaning;
    final missing = _controller.meaningMissing;

    final currentChanged = current != _lastCurrent;
    final cardChanged = card != _lastCard;
    final needsMeaningFocus =
        (asking && !_lastAskingMeaning) || (missing && !_lastMeaningMissing);

    _lastCurrent = current;
    _lastCard = card;
    _lastAskingMeaning = asking;
    _lastMeaningMissing = missing;

    setState(() {});

    if (currentChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
    if (cardChanged && card != null) {
      _revealAfterFrame();
    }
    if (needsMeaningFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.askingMeaning) return;
        _controller.meaningFocus.requestFocus();
        _revealCard();
      });
    }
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

  void _keep() {
    final button = _keepKey.currentContext?.findRenderObject();
    final needsFocus = _controller.keepWord(
      buttonHeight: button is RenderBox ? button.size.height : 0,
    );
    if (needsFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controller.askingMeaning) return;
        _controller.meaningFocus.requestFocus();
        _revealCard();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cues = _controller.cues;
    final card = _controller.card;
    final auto = _controller.autoState;
    final canGenerate = _controller.canGenerate;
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
          if (_controller.editing) ...[
            TranscriptEditor(
              controller: _controller.field,
              note: _controller.editorNote,
              canLoadFile: _s.filePicker != null,
              onLoadFile: () => unawaited(_controller.loadFile()),
              onCancel: _controller.cancelEditing,
              onSave: () =>
                  unawaited(_controller.commit(_controller.field.text)),
            ),
            const SizedBox(height: 16),
          ] else if (cues.isNotEmpty) ...[
            TranscriptCueList(
              cues: cues,
              currentIndex: _controller.currentIndex,
              scrollController: _scroll,
              currentLineKey: _currentKey,
              lookup: _controller.lookup,
              selectedLineIndex: card?.lineIndex,
              selectedWordIndex: card?.wordIndex,
              onSeek: widget.onSeek,
              onSelectWord: _controller.showCard,
            ),
            if (card != null)
              KeyedSubtree(
                key: _cardKey,
                child: TranscriptWordCard(
                  word: card.info.word,
                  meaning:
                      card.info.meaning ??
                      _s.progress.addedWord(card.info.word)?.meaning,
                  keepState: _controller.keeper.stateOf(card.info.word),
                  canKeep: _controller.keeper.canKeep,
                  askingMeaning: _controller.askingMeaning,
                  meaningMissing: _controller.meaningMissing,
                  buttonHeight: _controller.buttonHeight,
                  keepButtonKey: _keepKey,
                  meaningController: _controller.meaning,
                  meaningFocusNode: _controller.meaningFocus,
                  onClose: _controller.closeCard,
                  onKeep: _keep,
                  onMeaningChanged: (_) => _controller.clearMeaningMissing(),
                ),
              ),
            if (_controller.userRaw != null) ...[
              const SizedBox(height: 12),
              _userTrackActions(),
              if (widget.confirmRemove == null &&
                  _controller.confirmingRemove) ...[
                const SizedBox(height: 12),
                RemoveSubtitlesSheet(
                  inline: true,
                  onConfirm: () => unawaited(_controller.remove()),
                  onCancel: _controller.cancelConfirmRemove,
                ),
              ],
            ],
            const SizedBox(height: 16),
          ] else if (auto == TranscriptAutoState.loading) ...[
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
          ] else if (auto == TranscriptAutoState.failed) ...[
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
                  onPressed: () => unawaited(_controller.generate()),
                ),
              ),
            ],
            const SizedBox(height: 4),
            _addHereRow(),
            const SizedBox(height: 16),
          ] else if (auto == TranscriptAutoState.capReached) ...[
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
                onPressed: () => unawaited(_controller.generate()),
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
          onPressed: _controller.startEditing,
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
        onPressed: _controller.startEditing,
      );
      final removeButton = TranscriptOutlinePill(
        key: const Key('transcript-remove'),
        label: VideoWording.removeSubtitles,
        borderColor: NocheColors.lessonLine,
        expand: true,
        onPressed: () => unawaited(
          _controller.requestRemove(confirmRemove: widget.confirmRemove),
        ),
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
