/// Sideways (phone landscape) video layout: the 16:9 player on the start side
/// with the active subtitle line centered underneath it, and controls or the
/// tapped-word card in the side column (`Noche-Video-Apaisado.dc.html`).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_video/src/playlists/playlist_registry.dart';
import 'package:feature_video/src/transcripts/keep_word.dart';
import 'package:feature_video/src/transcripts/transcript_chrome.dart';
import 'package:feature_video/src/transcripts/transcript_controller.dart';
import 'package:feature_video/src/transcripts/transcript_editor.dart';
import 'package:feature_video/src/transcripts/transcript_word_card.dart';
import 'package:feature_video/src/video_landscape_controls.dart';
import 'package:feature_video/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The player's smallest side, in points (YouTube's rule for embeds).
const double minPlayerSide = 200;

/// Geometry for the sideways video layout.
@immutable
class VideoSidewaysMetrics {
  const VideoSidewaysMetrics({
    required this.playerWidth,
    required this.playerHeight,
  });

  final double playerWidth;
  final double playerHeight;
}

/// Computes the 16:9 player size when the viewport is a sideways phone
/// (`maxWidth > maxHeight && maxHeight <= 600`) with room for a >= 64pt
/// subtitle strip below the player and a >= 240pt side column. Returns null
/// for upright or tablet viewports.
VideoSidewaysMetrics? computeSidewaysMetrics(
  double maxWidth,
  double maxHeight,
) {
  if (maxWidth <= maxHeight || maxHeight > 600) return null;
  const minStripHeight = 64.0;
  const minPanelWidth = 240.0;
  final maxPlayerHeight = maxHeight - minStripHeight;
  final maxPlayerWidth = maxWidth - minPanelWidth;
  if (maxPlayerHeight < minPlayerSide || maxPlayerWidth < minPlayerSide) {
    return null;
  }
  final candidateHeight = math.min(maxPlayerHeight, maxPlayerWidth * 9 / 16);
  if (candidateHeight < minPlayerSide) return null;
  final playerWidth = (candidateHeight * 16 / 9).roundToDouble().clamp(
    minPlayerSide,
    maxPlayerWidth,
  );
  final playerHeight = (playerWidth * 9 / 16).roundToDouble().clamp(
    minPlayerSide,
    maxPlayerHeight,
  );
  if (playerWidth < minPlayerSide || playerHeight < minPlayerSide) {
    return null;
  }
  return VideoSidewaysMetrics(
    playerWidth: playerWidth,
    playerHeight: playerHeight,
  );
}

class VideoLandscapeLayout extends StatefulWidget {
  const VideoLandscapeLayout({
    super.key,
    required this.metrics,
    required this.playerBox,
    required this.transcript,
    required this.playing,
    required this.failed,
    required this.rate,
    required this.loop,
    required this.videoSaved,
    required this.title,
    required this.author,
    required this.totalMinutes,
    required this.playlist,
    required this.currentIndex,
    required this.backSemanticLabel,
    required this.saveFeedback,
    required this.keyboard,
    required this.onBack,
    required this.onOpenInYouTube,
    required this.onPlayOrPause,
    required this.onBack5,
    required this.onNextSpeed,
    required this.onToggleLoop,
    required this.onToggleSaveVideo,
    required this.onRetry,
    required this.onSelectIndex,
    required this.onSelectWord,
    required this.onCloseCard,
    required this.onReplayLine,
    required this.onGenerate,
    required this.confirmingRemove,
    required this.onRequestRemoveSubtitles,
    required this.onConfirmRemoveSubtitles,
    required this.onCancelRemoveSubtitles,
  });

  final VideoSidewaysMetrics metrics;
  final Widget playerBox;
  final TranscriptController transcript;
  final bool playing;
  final bool failed;
  final double rate;
  final bool loop;
  final bool videoSaved;
  final String title;
  final String author;
  final int? totalMinutes;
  final Playlist? playlist;
  final int currentIndex;
  final String backSemanticLabel;
  final String? saveFeedback;
  final double keyboard;
  final VoidCallback onBack;
  final VoidCallback onOpenInYouTube;
  final VoidCallback onPlayOrPause;
  final VoidCallback onBack5;
  final VoidCallback onNextSpeed;
  final VoidCallback onToggleLoop;
  final VoidCallback onToggleSaveVideo;
  final VoidCallback onRetry;
  final ValueChanged<int> onSelectIndex;
  final ValueChanged<TranscriptOpenCard> onSelectWord;
  final VoidCallback onCloseCard;
  final ValueChanged<double> onReplayLine;
  final VoidCallback onGenerate;
  final bool confirmingRemove;
  final VoidCallback onRequestRemoveSubtitles;
  final VoidCallback onConfirmRemoveSubtitles;
  final VoidCallback onCancelRemoveSubtitles;

  @override
  State<VideoLandscapeLayout> createState() => _VideoLandscapeLayoutState();
}

class _VideoLandscapeLayoutState extends State<VideoLandscapeLayout> {
  final _keepKey = GlobalKey();
  final _cardKey = GlobalKey();

  bool _lastAskingMeaning = false;
  bool _lastMeaningMissing = false;

  @override
  void initState() {
    super.initState();
    _syncTrackedState();
    widget.transcript.addListener(_onTranscriptChanged);
  }

  @override
  void didUpdateWidget(VideoLandscapeLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transcript != widget.transcript) {
      oldWidget.transcript.removeListener(_onTranscriptChanged);
      _syncTrackedState();
      widget.transcript.addListener(_onTranscriptChanged);
    }
  }

  @override
  void dispose() {
    widget.transcript.removeListener(_onTranscriptChanged);
    super.dispose();
  }

  void _syncTrackedState() {
    _lastAskingMeaning = widget.transcript.askingMeaning;
    _lastMeaningMissing = widget.transcript.meaningMissing;
  }

  void _onTranscriptChanged() {
    if (!mounted) return;
    final asking = widget.transcript.askingMeaning;
    final missing = widget.transcript.meaningMissing;
    final needsFocus =
        (asking && !_lastAskingMeaning) || (missing && !_lastMeaningMissing);
    _lastAskingMeaning = asking;
    _lastMeaningMissing = missing;
    if (needsFocus) {
      _focusMeaningAfterFrame();
    }
  }

  void _focusMeaningAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.transcript.askingMeaning) return;
      widget.transcript.meaningFocus.requestFocus();
      _revealCard();
    });
  }

  void _revealCard() {
    final ctx = _cardKey.currentContext;
    if (!mounted || ctx == null) return;
    unawaited(
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: widget.transcript.services.reduceMotion
            ? Duration.zero
            : NocheMotion.move,
        curve: NocheMotion.travel,
      ),
    );
  }

  void _handleKeep() {
    final button = _keepKey.currentContext?.findRenderObject();
    final needsFocus = widget.transcript.keepWord(
      buttonHeight: button is RenderBox ? button.size.height : 0,
    );
    if (needsFocus) {
      _focusMeaningAfterFrame();
    }
  }

  String _formatTime(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const Key('video-landscape'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: widget.metrics.playerWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.playerBox,
              Expanded(child: _buildStrip(context)),
            ],
          ),
        ),
        Expanded(child: _buildSidePanel(context)),
      ],
    );
  }

  Widget _buildStrip(BuildContext context) {
    final transcript = widget.transcript;
    final cues = transcript.cues;
    final autoState = transcript.autoState;
    final Widget content;
    if (cues.isNotEmpty) {
      final displayIdx = transcript.displayCueIndex;
      if (displayIdx >= 0) {
        final cue = cues[displayIdx];
        final time = _formatTime(cue.start);
        final words = cue.text.split(RegExp(r'\s+'));
        final card = transcript.card;
        content = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Pressable(
              key: const Key('video-landscape-line-time'),
              semanticLabel: VideoWording.playLineAgain,
              onPressed: () =>
                  widget.onReplayLine(cue.start.inMilliseconds / 1000),
              builder: (context, _) => Container(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                alignment: AlignmentDirectional.center,
                child: Text(
                  time,
                  style: NocheType.bodySmall.copyWith(
                    color: NocheColors.listening,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var j = 0; j < words.length; j++)
                    _buildStripWord(
                      displayIdx: displayIdx,
                      wordIndex: j,
                      words: words,
                      line: cue.text,
                      card: card,
                    ),
                ],
              ),
            ),
          ],
        );
      } else {
        content = const SizedBox.shrink();
      }
    } else if (autoState == TranscriptAutoState.loading) {
      content = Semantics(
        liveRegion: true,
        container: true,
        child: Row(
          key: const Key('transcript-generate-loading'),
          mainAxisSize: MainAxisSize.min,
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
      );
    } else if (autoState == TranscriptAutoState.failed) {
      content = Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          Text(
            VideoWording.generateFailed,
            key: const Key('transcript-generate-error'),
            textAlign: TextAlign.center,
            style: NocheType.bodySmall.copyWith(color: NocheColors.text),
          ),
          if (transcript.canGenerate)
            TranscriptOutlinePill(
              key: const Key('transcript-generate-retry'),
              label: VideoWording.tryAgain,
              icon: NocheIcons.sentenceAgain,
              fill: NocheColors.panel,
              borderColor: NocheColors.line,
              onPressed: widget.onGenerate,
            ),
          _buildAddHereInline(transcript),
        ],
      );
    } else if (autoState == TranscriptAutoState.capReached) {
      content = Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          Text(
            VideoWording.generateCapReached,
            key: const Key('transcript-generate-cap'),
            textAlign: TextAlign.center,
            style: NocheType.bodySmall.copyWith(color: NocheColors.text),
          ),
          _buildAddHereInline(transcript),
        ],
      );
    } else {
      content = Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          Text(
            VideoWording.noTranscript,
            key: const Key('transcript-empty'),
            style: NocheType.body.copyWith(color: NocheColors.text),
          ),
          if (transcript.canGenerate)
            TranscriptOutlinePill(
              key: const Key('transcript-generate'),
              label: VideoWording.generateSubtitles,
              fill: NocheColors.panel,
              borderColor: NocheColors.line,
              onPressed: widget.onGenerate,
            ),
          _buildAddHereInline(transcript),
        ],
      );
    }

    return Container(
      key: const Key('video-landscape-strip'),
      color: NocheColors.lessonGround,
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
      child: Center(child: SingleChildScrollView(child: content)),
    );
  }

  Widget _buildAddHereInline(TranscriptController transcript) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 2,
    children: [
      Text(
        VideoWording.haveYourOwn,
        style: NocheType.bodySmall.copyWith(color: NocheColors.label),
      ),
      _buildQuietLink(
        key: const Key('transcript-add'),
        label: VideoWording.addHere,
        onPressed: transcript.startEditing,
        horizontalPadding: 6,
      ),
    ],
  );

  Widget _buildQuietLink({
    required Key key,
    required String label,
    required VoidCallback onPressed,
    double horizontalPadding = 0,
  }) => Pressable(
    key: key,
    semanticLabel: label,
    onPressed: onPressed,
    builder: (context, _) => Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: horizontalPadding > 0
          ? EdgeInsetsDirectional.symmetric(horizontal: horizontalPadding)
          : null,
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          style: NocheType.bodySmall.copyWith(
            color: NocheColors.text,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.underline,
            decorationColor: NocheColors.text,
          ),
        ),
      ),
    ),
  );

  Widget _buildStripWord({
    required int displayIdx,
    required int wordIndex,
    required List<String> words,
    required String line,
    required TranscriptOpenCard? card,
  }) {
    final written = words[wordIndex];
    final trailing = wordIndex < words.length - 1 ? '$written ' : written;
    final lookup = widget.transcript.lookup;
    if (lookup.keyOf(written).isEmpty) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
        child: Text(
          trailing,
          style: NocheType.row.copyWith(
            color: NocheColors.text,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    final info = lookup.infoFor(written);
    final selected =
        card?.lineIndex == displayIdx && card?.wordIndex == wordIndex;
    final textStyle = NocheType.row.copyWith(
      color: selected ? NocheColors.lessonGround : NocheColors.text,
      fontWeight: FontWeight.w700,
    );
    return GestureDetector(
      key: Key('transcript-word-$displayIdx-$wordIndex'),
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onSelectWord((
        info: info,
        line: line,
        opensSentence: WordKeeper.opensSentence(words, wordIndex),
        lineIndex: displayIdx,
        wordIndex: wordIndex,
      )),
      child: Semantics(
        button: true,
        label: VideoWording.wordLabel(info.word),
        excludeSemantics: true,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(vertical: selected ? 4 : 6),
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
              : Text(trailing, style: textStyle),
        ),
      ),
    );
  }

  Widget _buildSidePanel(BuildContext context) {
    return Container(
      key: const Key('video-landscape-panel'),
      decoration: const BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: NocheColors.litSentence),
        ),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopBar(),
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(bottom: widget.keyboard),
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildBodyColumn(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() => SizedBox(
    height: NocheSize.touch,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Pressable(
          key: const Key('video-back'),
          disc: true,
          onPressed: widget.onBack,
          semanticLabel: widget.backSemanticLabel,
          builder: (context, _) => const SizedBox(
            width: NocheSize.touch,
            height: NocheSize.touch,
            child: Center(
              child: NocheIcon(
                NocheIcons.back,
                size: 24,
                strokeWidth: 2.2,
                color: NocheColors.text,
              ),
            ),
          ),
        ),
        Flexible(
          child: Pressable(
            key: const Key('video-open-youtube'),
            onPressed: widget.onOpenInYouTube,
            semanticLabel: VideoWording.openInYouTube,
            builder: (context, _) => Container(
              constraints: const BoxConstraints(minHeight: NocheSize.touch),
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      VideoWording.onYouTube,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NocheType.button.copyWith(color: NocheColors.text),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const NocheIcon(
                    NocheIcons.externalLink,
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
  );

  Widget _buildBodyColumn(BuildContext context) {
    final transcript = widget.transcript;
    if (widget.confirmingRemove) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RemoveSubtitlesSheet(
            inline: true,
            onConfirm: widget.onConfirmRemoveSubtitles,
            onCancel: widget.onCancelRemoveSubtitles,
          ),
        ],
      );
    }
    if (transcript.editing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TranscriptEditor(
            controller: transcript.field,
            note: transcript.editorNote,
            canLoadFile: transcript.services.filePicker != null,
            onLoadFile: () => unawaited(transcript.loadFile()),
            onCancel: transcript.cancelEditing,
            onSave: () => unawaited(transcript.commit(transcript.field.text)),
          ),
        ],
      );
    }
    final card = transcript.card;
    if (card != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyedSubtree(
            key: _cardKey,
            child: TranscriptWordCard(
              margin: EdgeInsets.zero,
              word: card.info.word,
              meaning:
                  card.info.meaning ??
                  transcript.services.progress
                      .addedWord(card.info.word)
                      ?.meaning,
              keepState: transcript.keeper.stateOf(card.info.word),
              canKeep: transcript.keeper.canKeep,
              askingMeaning: transcript.askingMeaning,
              meaningMissing: transcript.meaningMissing,
              buttonHeight: transcript.buttonHeight,
              keepButtonKey: _keepKey,
              meaningController: transcript.meaning,
              meaningFocusNode: transcript.meaningFocus,
              onClose: widget.onCloseCard,
              onKeep: _handleKeep,
              onMeaningChanged: (_) => transcript.clearMeaningMissing(),
            ),
          ),
          const SizedBox(height: 12),
          const Spacer(),
          SidewaysPlayButton(
            playing: widget.playing,
            onPressed: widget.onPlayOrPause,
          ),
        ],
      );
    }

    final p = widget.playlist;
    final meta = p != null && widget.currentIndex >= 0
        ? [
            VideoWording.position(widget.currentIndex, p.items.length),
            if (widget.author.isNotEmpty) widget.author,
          ].join(' · ')
        : [
            if (widget.author.isNotEmpty) widget.author,
            if (widget.totalMinutes != null) '${widget.totalMinutes} min',
          ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.title.isNotEmpty)
          Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: NocheType.rowTitle.copyWith(color: NocheColors.text),
          ),
        if (meta.isNotEmpty) ...[
          if (widget.title.isNotEmpty) const SizedBox(height: 2),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
        ],
        if (widget.failed) ...[
          const SizedBox(height: 8),
          Container(
            key: const Key('video-player-failed'),
            padding: const EdgeInsetsDirectional.all(12),
            decoration: BoxDecoration(
              color: NocheColors.lessonPanel,
              border: Border.all(color: NocheColors.lessonLine),
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  VideoWording.playerLoadFailed,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 8),
                TranscriptOutlinePill(
                  key: const Key('video-retry'),
                  label: VideoWording.tryAgain,
                  icon: NocheIcons.sentenceAgain,
                  fill: NocheColors.panel,
                  borderColor: NocheColors.line,
                  expand: true,
                  onPressed: widget.onRetry,
                ),
              ],
            ),
          ),
        ],
        if (widget.saveFeedback != null) ...[
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(
              widget.saveFeedback!,
              key: const Key('video-save-status'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ),
        ],
        if (transcript.userRaw != null && transcript.cues.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _buildQuietLink(
                key: const Key('transcript-add'),
                label: VideoWording.replaceSubtitles,
                onPressed: transcript.startEditing,
              ),
              _buildQuietLink(
                key: const Key('transcript-remove'),
                label: VideoWording.removeSubtitles,
                onPressed: widget.onRequestRemoveSubtitles,
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        const Spacer(),
        SidewaysPlayButton(
          playing: widget.playing,
          onPressed: widget.onPlayOrPause,
        ),
        const SizedBox(height: 10),
        SidewaysControlsBar(
          rate: widget.rate,
          loop: widget.loop,
          videoSaved: widget.videoSaved,
          onBack5: widget.onBack5,
          onNextSpeed: widget.onNextSpeed,
          onToggleLoop: widget.onToggleLoop,
          onToggleSaveVideo: widget.onToggleSaveVideo,
        ),
        if (p != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SidewaysQueueButton(
                  key: const Key('video-prev'),
                  label: VideoWording.previous,
                  leadingIcon: NocheIcons.back,
                  enabled: widget.currentIndex > 0,
                  onPressed: () =>
                      widget.onSelectIndex(widget.currentIndex - 1),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SidewaysQueueButton(
                  key: const Key('video-next'),
                  label: VideoWording.next,
                  trailingIcon: forwardChevronIcon,
                  enabled:
                      widget.currentIndex >= 0 &&
                      widget.currentIndex < p.items.length - 1,
                  onPressed: () =>
                      widget.onSelectIndex(widget.currentIndex + 1),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
