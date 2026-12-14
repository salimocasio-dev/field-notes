/// Repaso as games on screen (docs/proyecto/15-repaso-juegos.md): the start, each game, the end. The session
/// (logic/repaso_session.dart) decides everything; this draws it and passes touches on.
///
/// The Noche lesson frame: dark lesson ground, the close X, the dashes (one for each word of the session), the sound
/// button. Each game has one fixed layout from the moment it is asked, and nothing moves when he touches: (1) the
/// English line saying what to do, and the place of the "N in a row" chip (kept whether it shows or not); (2) the
/// round speaker, the same size and place in every game that plays a sentence; (3) the game's own area; (4) the
/// reveal, a place of its own where the sentence appears after the answer; (5) the Next button's place at the bottom,
/// empty until Next shows. The content starts under the top bar.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/phone_voice.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:feature_review/src/logic/review_options.dart'
    show ReviewOptions;
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/motion.dart';
import 'package:feature_review/src/ui/book_image.dart';
import 'package:feature_review/src/ui/host_wait.dart';
import 'package:feature_review/src/ui/lesson_parts.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/ui/repaso_added.dart';
import 'package:feature_review/src/ui/repaso_end_view.dart';
import 'package:feature_review/src/ui/repaso_game_areas.dart';
import 'package:feature_review/src/ui/repaso_layout.dart';
import 'package:feature_review/src/ui/repaso_snapshot.dart';
import 'package:feature_review/src/ui/repaso_text.dart';
import 'package:material_ui/material_ui.dart';

export 'repaso_end_view.dart' show RepasoEndView;

/// The feature's own storage space (the last sentence each word was asked in).
const String reviewSpace = 'review';

class RepasoScreen extends StatefulWidget {
  const RepasoScreen({
    super.key,
    required this.services,
    required this.data,
    this.imageUrl = defaultBookImageUrl,
    this.imageProvider = networkBookImage,
    this.options = const ReviewOptions(),
    this.wordAssets = const {},
    this.wait,
    this.endScroll,
    this.speakText,
    this.stopSpeaking,
    this.canSpeakText,
  });

  final Services services;
  final RepasoData data;
  final BookImageUrl imageUrl;
  final BookImageProvider imageProvider;
  final ReviewOptions options;
  final Map<String, WordPictureAsset> wordAssets;

  /// The host's wait. Left out, a timer is used; tests give a virtual clock's.
  final Wait? wait;
  final ScrollController? endScroll;

  /// The phone's voice, which says the words he added that have no recording (see phone_voice.dart). Left out,
  /// there is none.
  final SpeakText? speakText;
  final StopSpeaking? stopSpeaking;
  final CanSpeakText? canSpeakText;

  @override
  State<RepasoScreen> createState() => RepasoScreenState();
}

/// What the reveal shows once an item is answered: its sentence (with [word] lit).
class _Reveal {
  const _Reveal(this.text, this.word);
  final String? text;
  final String? word;
}

class RepasoScreenState extends State<RepasoScreen> {
  late final RepasoSession session;
  HostWait? _host;
  QueueEntry? _pictureEntry;
  final Set<String> _pendingPictures = {};
  Map<String, ImageProvider> _pictureProviders = const {};
  Completer<bool>? _pictureResult;

  Future<bool> _resolvePictures(QueueEntry entry, List<String> paths) {
    _pictureEntry = entry;
    _pendingPictures
      ..clear()
      ..addAll(paths);
    final result = _pictureResult = Completer<bool>();
    try {
      _pictureProviders = {for (final path in paths) path: _book(path)};
    } catch (_) {
      _pictureProviders = const {};
      result.complete(false);
    }
    return result.future;
  }

  void _pictureResolved(QueueEntry entry, String path, bool ok) {
    final result = _pictureResult;
    if (!identical(entry, _pictureEntry) ||
        !identical(entry, session.entry) ||
        !session.running ||
        result == null ||
        result.isCompleted ||
        !_pendingPictures.remove(path)) {
      return;
    }
    if (!ok || _pendingPictures.isEmpty) result.complete(ok);
  }

  void _touchPicture(QueueEntry entry, int index) {
    if (identical(entry, session.entry)) session.touch(index);
  }

  /// The player of the session: the recordings, and the phone's voice for the words that have none.
  late final PhoneVoiceClips _clips;

  Services get _s => widget.services;
  Language get _lang => _s.course.language;
  TextStyle _courseStyle(TextStyle style) =>
      NocheType.forScript(style, _lang.script);

  static const double _topPad = 8.0;
  static const double _bottomPad = 16.0;

  /// The Next button's place: 56 px high, 24 under it and 16 above it. It is the same whether Next shows or not.
  static const double _foot = 56 + 24 + 16;

  static final TextStyle _instructionStyle = NocheType.bodyLarge.copyWith(
    color: NocheColors.label,
  );
  static final TextStyle _revealStyle = NocheType.lessonPrompt.copyWith(
    color: NocheColors.text,
  );

  @override
  void initState() {
    super.initState();
    final wait = widget.wait ?? (_host = HostWait()).call;
    KeyValueStore? space;
    try {
      space = _s.storage(reviewSpace);
    } catch (_) {
      space = null;
    }
    _clips = PhoneVoiceClips(
      inner: _s.clips,
      locale: _s.course.language.recognitionLocale,
      wait: wait,
      speakText: widget.speakText,
      stopSpeaking: widget.stopSpeaking,
      canSpeakText: widget.canSpeakText,
    );
    session = RepasoSession(
      data: widget.data,
      rng: _s.rng,
      clock: _s.clock,
      course: _s.course,
      progress: _s.progress,
      clips: _clips,
      phoneVoice: _clips.hasVoice,
      wait: wait,
      speech: _s.speech,
      storage: space,
      options: widget.options,
      wordAssets: widget.wordAssets,
      resolvePictures: _resolvePictures,
    );
    session.prepare();
    session.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    session.removeListener(_changed);
    session.dispose();
    _host?.cancelAll();
    super.dispose();
  }

  void _start() {
    if (session.screen != LessonScreen.start || session.queue.isEmpty) return;
    unawaited(_clips.unlock());
    unawaited(session.run());
  }

  /// The start disc pressed, for a test or a tool that cannot reach it by touch.
  Future<void> pressStart() async => _start();

  void _close() {
    session.leave();
    _s.nav.back();
  }

  void _leaveTo(AppRoute route) {
    session.leave();
    _s.nav.go(route);
  }

  void _toggleSound() => setState(() => _clips.muted = !_clips.muted);

  bool get _still => _s.reduceMotion || MediaQuery.disableAnimationsOf(context);

  ImageProvider _book(String img) => widget.imageProvider(widget.imageUrl(img));

  // ---- the bottom zone: Next's place, kept whether Next shows or not

  Widget _next() {
    final s = session;
    Widget? button;
    if (s.canNext) {
      button = NochePrimaryButton(
        key: const Key('review-next-button'),
        label: RepasoStrings.next,
        onPressed: s.pressNext,
      );
    } else if (s.item is SayItem &&
        !s.showText &&
        s.mic != MicState.ok &&
        s.mic != MicState.missed) {
      // "Can't speak now" stands where Next will: the one button of the bottom of the screen (not once the turn is
      // over: heard right, or the two tries not heard)
      button = Align(
        child: NocheOutlineButton(
          label: RepasoStrings.cantSpeak,
          expand: false,
          onPressed: s.cantSpeak,
        ),
      );
    }
    return SizedBox(
      key: const ValueKey('next-slot'),
      width: double.infinity,
      height: NocheSize.primaryHeight,
      child: button,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = LessonBox.of(context, constraints);
      final s = session;
      final start = s.screen == LessonScreen.start;
      final end = s.screen == LessonScreen.end;
      final play = s.screen == LessonScreen.play && s.item != null;
      final motion = NocheMotion.of(context);
      final endSchedule = end
          ? ReviewEndSchedule(motion, [
              for (final g in s.end!.groups) g.rows.length,
            ])
          : null;
      // before the first item is asked: how many pictures a ¿Dónde? item can have on this screen
      s.wherePictures = _whereChoiceCount(context, box);
      final Object contentKey = start
          ? LessonScreen.start
          : end
          ? LessonScreen.end
          : play
          ? s.entry!
          : 'empty';
      final card = start ? s.startCard : null;
      // nothing to review, and a store a word can be added to: the button adds one
      final canAdd = start && s.queue.isEmpty && _s.progress.supportsAddedWords;
      final Widget overlayChild = start
          ? Stack(
              fit: StackFit.expand,
              children: [
                LessonTextScreen(
                  box: box,
                  title: s.screenTitle,
                  lines: s.screenLines,
                  extra: card == null
                      ? null
                      : RepasoStartCardView(card: card, language: _lang),
                  // higher with the card, which must end clear of the start disc
                  portraitTopFactor: card == null ? 0.35 : 0.12,
                  bottomRoom: canAdd
                      ? _addRoom(context, box, constraints)
                      : 160,
                ),
              ],
            )
          : end
          ? Stack(
              fit: StackFit.expand,
              children: [
                RepasoEndView(
                  box: box,
                  end: s.end!,
                  onRow: s.playRow,
                  language: _lang,
                  controller: widget.endScroll,
                  schedule: endSchedule,
                ),
              ],
            )
          : play
          ? Padding(
              padding: const EdgeInsetsDirectional.only(bottom: _foot),
              child: _game(
                context,
                box,
                GameSnap.from(
                  s,
                  identical(_pictureEntry, s.entry)
                      ? _pictureProviders
                      : const {},
                ),
              ),
            )
          : const SizedBox.shrink();
      return NocheLessonFrame(
        onClose: _close,
        showClose: !end,
        showSound: !end,
        onSound: _toggleSound,
        muted: _clips.muted,
        textDirection: _lang.uiTextDirection,
        script: _lang.script,
        locale: _lang.uiLocale,
        progress: NocheReviewDashes(
          segments: s.barSegments,
          marks: s.barMarks,
          current: s.barCurrent,
          dense: s.barSegments > 24,
        ),
        overlay: Positioned.fill(
          child: NocheItemTransition(
            contentKey: contentKey,
            expand: true,
            child: overlayChild,
          ),
        ),
        bottom: [
          if (start && s.queue.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 16),
              child: NochePlayDisc(
                key: const Key('review-start-disc'),
                size: NocheLessonFrame.startDisc,
                icon: NocheIcons.play,
                semanticLabel: 'Start',
                onPressed: _start,
              ),
            ),
          if (canAdd)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NochePrimaryButton(
                  key: const Key('review-empty-back-button'),
                  label: RepasoStrings.addWord,
                  onPressed: () => _leaveTo(const AddWordRoute()),
                ),
                const SizedBox(height: repasoGap),
                Text(
                  RepasoStrings.addWordNote,
                  textAlign: TextAlign.center,
                  style: _addNoteStyle,
                ),
              ],
            )
          else if (start && s.queue.isEmpty)
            NochePrimaryButton(
              key: const Key('review-empty-back-button'),
              label: ReviewStrings.backToWords(
                _lang.tabNames['words'] ?? CoquiLabels.words,
              ),
              onPressed: () => _leaveTo(const TabRoute('words')),
            ),
          if (end)
            NocheRiseIn(
              key: const ValueKey('review_end_action_rise'),
              delay: endSchedule!.nextButtonStart,
              child: NochePrimaryButton(
                key: const Key('review-end-action'),
                label: ReviewStrings.backToWords(
                  _lang.tabNames['words'] ?? CoquiLabels.words,
                ),
                onPressed: () => _leaveTo(const TabRoute('words')),
              ),
            ),
          if (play) _next(),
        ],
        // on its side the frame centres the start button over the words: under them when there is a card or the
        // "Add a word" line, which it would cover
        startState: start && card == null && !canAdd,
      );
    },
  );

  static final TextStyle _addNoteStyle = NocheType.body.copyWith(
    color: NocheColors.label,
  );

  // ---- the arithmetic

  /// The room "Add a word" and its line take at the bottom of the empty start screen.
  double _addRoom(BuildContext context, LessonBox box, BoxConstraints c) =>
      NocheSize.primaryHeight +
      repasoGap +
      _textH(
        context,
        RepasoStrings.addWordNote,
        _addNoteStyle,
        _width(box, c.maxWidth),
      ) +
      24 +
      repasoGap;

  double _width(LessonBox box, double availableWidth) {
    final side = box.landscape ? 0.0 : 16.0;
    return (availableWidth - 2 * side).clamp(0.0, NocheLessonFrame.columnMax);
  }

  double _textH(
    BuildContext context,
    String text,
    TextStyle style,
    double w, {
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: w);
    final height = tp.size.height;
    tp.dispose();
    return height;
  }

  /// The line that says what to do, with the chip's place at its end: as high as the tallest of the six lines, so that
  /// what stands under it (the round speaker) is in the same place in every game.
  static const double _streakRoom = NocheStreakChip.reservedWidth + 12;

  double _headerH(BuildContext context, double width, {required bool wide}) => [
    NocheStreakChip.height,
    for (final line in [
      for (final k in GameKind.values) gameInstruction(k),
      RepasoStrings.sayWordInstruction,
    ])
      _textH(
        context,
        line,
        _instructionStyle,
        math.max(0, width - _streakRoom * (wide ? 2 : 1)),
      ),
  ].reduce(math.max);

  bool _hasRound(GameItem it) => it is! MatchItem;

  /// What stands above the game's own area: the top, the line and its chip, the round speaker.
  double _above(
    BuildContext context,
    double width, {
    required bool hasRound,
    required bool wide,
  }) =>
      _topPad +
      _headerH(context, width, wide: wide) +
      repasoGap +
      (hasRound ? NocheRoundSpeaker.size + repasoGap : 0);

  _Reveal _reveal(GameItem it) => switch (it) {
    CualItem() => _Reveal(it.text, it.word),
    HearItem() => _Reveal(it.text, it.word),
    MeaningItem() => const _Reveal(null, null),
    BuildItem() => _Reveal(it.text, null),
    MatchItem() => const _Reveal(null, null),
    WhereItem() => _Reveal(it.text, null),
    SayItem() => const _Reveal(null, null),
  };

  /// How many ¿Dónde? pictures fit when the reveal has three lines of text.
  int _whereChoiceCount(BuildContext context, LessonBox box) {
    // The landscape lesson frame takes 32 px at the start and 16 at the end.
    final available = box.mainWidth - (box.landscape ? 48 : 0);
    final wide = available >= repasoWideBreakpoint;
    final width = wide ? repasoWideColumn : _width(box, box.mainWidth);
    final above = _above(context, width, hasRound: true, wide: wide);
    final text =
        3 *
        _textH(
          context,
          'x',
          _courseStyle(_revealStyle),
          width,
          textDirection: _lang.uiTextDirection,
        );
    final height =
        box.mainHeight - (wide && box.landscape ? NocheLessonFrame.topBar : 0);
    final room = height - _foot - above - repasoGap - text - _bottomPad;
    return whereChoiceCount(width: width, height: room, sideBySide: wide);
  }

  // ---- a game

  Widget _game(BuildContext context, LessonBox box, GameSnap snap) =>
      LayoutBuilder(
        builder: (context, c) {
          final it = snap.item;
          final side = box.landscape ? 0.0 : 16.0;
          final wide = c.maxWidth >= repasoWideBreakpoint;
          final sideBySide = wide && (it is CualItem || it is WhereItem);
          final width = sideBySide ? repasoWideColumn : _width(box, c.maxWidth);
          final headerWidth = wide ? repasoWideColumn : width;
          final reveal = _reveal(it);
          final textH = reveal.text == null
              ? 0.0
              : _textH(
                  context,
                  reveal.text!,
                  _courseStyle(_revealStyle),
                  width,
                  textDirection: _lang.uiTextDirection,
                );
          final motion = NocheMotion.of(context);
          final hasRound = _hasRound(it);
          final above = _above(
            context,
            headerWidth,
            hasRound: hasRound,
            wide: wide,
          );
          final areaStartIdx = hasRound ? 2 : 1;
          Duration rowDelay(int idx) =>
              ReviewMotion.itemRowsDelay + motion.stagger * math.min(idx, 4);
          // the game's own area gets what is left when the reveal has its text
          final budget = c.maxHeight - above - repasoGap - textH - _bottomPad;
          final area = RepasoGameArea(
            snap: snap,
            language: _lang,
            still: _still,
            motion: motion,
            startIdx: areaStartIdx,
            width: width,
            budget: budget,
            sideBySide: sideBySide,
            onChoice: session.touch,
            onPictureChoice: _touchPicture,
            onSpeaker: session.touchSpeaker,
            onMic: session.pressMic,
            bookProvider: _book,
            onPictureResolved: _pictureResolved,
          );
          final areaHasOwnRows =
              it is CualItem ||
              it is HearItem ||
              it is MeaningItem ||
              it is MatchItem;
          final revealIdx = switch (it) {
            CualItem() => areaStartIdx + snap.choices.length,
            HearItem() => areaStartIdx + snap.choices.length,
            MeaningItem() => areaStartIdx + 1 + snap.choices.length,
            MatchItem() => areaStartIdx + snap.speakers.length,
            _ => areaStartIdx + 1,
          };
          Widget centered(Widget child) => Center(
            child: SizedBox(width: width, child: child),
          );
          return SingleChildScrollView(
            padding: EdgeInsetsDirectional.fromSTEB(
              side,
              _topPad,
              side,
              _bottomPad,
            ),
            child: Center(
              child: SizedBox(
                width: headerWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // (1) the line saying what to do, and the chip's place: as high as the tallest of the six lines, so
                    // that what is under it is in the same place in every game
                    NocheRiseIn(
                      key: const ValueKey('review_item_row_0'),
                      delay: rowDelay(0),
                      child: SizedBox(
                        height: _headerH(context, headerWidth, wide: wide),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (wide) const SizedBox(width: _streakRoom),
                            Expanded(
                              child: Text(
                                itemInstruction(it),
                                key: const ValueKey('game-instruction'),
                                style: _instructionStyle,
                                textAlign: wide ? TextAlign.center : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            NocheStreakChip(
                              count: snap.streak,
                              from: repasoStreakFrom,
                              reserve: true,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: repasoGap),
                    // (2) the round speaker
                    if (hasRound) ...[
                      NocheRiseIn(
                        key: const ValueKey('review_item_row_1'),
                        delay: rowDelay(1),
                        child: _speaker(snap),
                      ),
                      const SizedBox(height: repasoGap),
                    ],
                    // (3) the game's own area
                    centered(
                      areaHasOwnRows
                          ? area
                          : NocheRiseIn(
                              key: ValueKey('review_item_row_$areaStartIdx'),
                              delay: rowDelay(areaStartIdx),
                              animate: it is SayItem,
                              child: area,
                            ),
                    ),
                    const SizedBox(height: repasoGap),
                    // (4) the reveal
                    NocheRiseIn(
                      key: const ValueKey('review_item_row_reveal'),
                      delay: rowDelay(revealIdx),
                      child: centered(
                        KeyedSubtree(
                          key: const ValueKey('reveal'),
                          child: _revealArea(snap, reveal, textH),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );

  Widget _speaker(GameSnap snap) {
    const room = NocheRoundSpeaker.size + 2 * NocheRoundSpeaker.pulse;
    return SizedBox(
      height: NocheRoundSpeaker.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: AlignmentDirectional.center,
        children: [
          OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxWidth: room,
            maxHeight: room,
            child: NocheRoundSpeaker(
              onTap: snap.canReplay
                  ? () {
                      if (identical(session.entry, snap.entry)) {
                        session.replay();
                      }
                    }
                  : null,
              playing: snap.sentencePlaying,
              replayCount: snap.replayCount,
              still: _still,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.center,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: room + 24),
              child: NocheSmallLevelBars(
                playing: snap.sentencePlaying,
                still: _still,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// (4) The reveal: a place of its own, as high as the sentence it will show, kept empty until the item is
  /// answered. Nothing round it moves when its content comes (no story-book screenshots under #10).
  Widget _revealArea(GameSnap snap, _Reveal r, double textH) {
    final text = r.text;
    if (text == null) return const SizedBox.shrink();
    return SizedBox(
      height: textH,
      child: snap.showText
          ? OverflowBox(
              alignment: AlignmentDirectional.topCenter,
              minHeight: 0,
              maxHeight: double.infinity,
              child: repasoLitText(
                text,
                r.word,
                language: _lang,
                style: _revealStyle,
              ),
            )
          : null,
    );
  }
}
